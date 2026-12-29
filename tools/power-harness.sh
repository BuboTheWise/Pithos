#!/usr/bin/env bash
# power-harness.sh — power + Ollama throughput measurement for BC-250-class boxes
#
# Phase-1 harness for the #107 power-tuning work (lower idle draw without
# hurting Ollama/llama.cpp inference). Companion doc: docs/POWER-TUNING.md
# (tuning matrix + measurement protocol). Repo convention: bash + curl + jq,
# no sudo, Ollama REST API only.
#
# Subcommands:
#   state                            JSON snapshot of the current power/clock/
#                                    governor/PSU-adjacent state (record before
#                                    AND after every lever you change)
#   idle [--secs N] [--unloaded]     idle power sample (N s, default 60).
#                                    --unloaded forces the model off first
#                                    (keep_alive=0) — the keep_alive lever.
#   bench [--model M] [--rounds N] [--predict N] [--prompt-file F]
#                                    15 s idle baseline, warmup, then N rounds:
#                                    TTFT, prefill tok/s, decode tok/s, plus
#                                    power avg in the prefill and decode windows
#   longrun [--model M] [--iters N] [--predict N]
#                                    stability loop: one generation per
#                                    iteration, per-iteration CSV, flags a
#                                    decode tok/s drop of >3% vs the first iter
#
# Power sources (--power MODE, or POWER_HARNESS_SOURCE / POWER_URL env):
#   auto       (default) wall endpoint when POWER_URL is set, else in-box hwmon
#   wall:URL   GET must return JSON; first present of .watts .Power .power
#              .power_w .value, or a bare number = watts (Tasmota, Victron
#              proxy, Tuya, anything). This is the only source that measures
#              WATTS AT THE WALL (PSU losses, NVMe, fans included).
#   hwmon      amdgpu power1_input (iGPU package watts; mW sysfs). Excludes
#              CPU/RAM/PSU — on this APU board it is the dominant consumer but
#              it is NOT the wall figure.
#   powercap   /sys/class/powercap RAPL zone (µW sysfs)
#   none       no power sampling; power fields come back null
#
# Outputs: JSON summary on stdout. Sample CSVs under --csv-dir DIR (default
# ~/pithos-power-harness/). CSV columns: t(epoch), watts, temp_c (blank where
# unavailable).
#
# Protocol (see docs/POWER-TUNING.md): one fixed model + one fixed prompt
# (defaults below; override with --model / --prompt-file, same for every
# before/after run), one lever at a time, `state` before and after.
set -euo pipefail

HOST="${OLLAMA_HOST:-http://localhost:11434}"
PREDICT_DEFAULT=256
ROUNDS_DEFAULT=3
IDLE_SECS_DEFAULT=60
ITERS_DEFAULT=20
MODEL=""
CSV_DIR="${PITHOS_POWER_HARNESS_DIR:-$HOME/pithos-power-harness}"
SOURCE="${POWER_HARNESS_SOURCE:-auto}"
PROMPT_FILE=""
UNLOADED=0
NOW_TS="$(date -u +%Y%m%dT%H%M%SZ)"
# Fixed default prompt — the "one fixed prompt set" of #107. Same for all runs.
DEFAULT_PROMPT="Write a 200-word explanation of how a VLAN isolates network traffic."

die() { echo "power-harness: $*" >&2; exit 1; }
usage() { sed -n '3,38p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

command -v curl >/dev/null || die "curl is required"
command -v jq >/dev/null   || die "jq is required"
curl -sf -m 5 "$HOST/api/version" >/dev/null 2>&1 || die "Ollama not reachable at $HOST"

# ---- arg parsing ----
CMD=""
SECS="$IDLE_SECS_DEFAULT"
ROUNDS="$ROUNDS_DEFAULT"
PREDICT="$PREDICT_DEFAULT"
ITERS="$ITERS_DEFAULT"
while [[ $# -gt 0 ]]; do
  case "$1" in
    state|idle|bench|longrun) CMD="$1"; shift ;;
    --secs)    SECS="$2"; shift 2 ;;
    --rounds)  ROUNDS="$2"; shift 2 ;;
    --iters)   ITERS="$2"; shift 2 ;;
    --predict) PREDICT="$2"; shift 2 ;;
    --model)   MODEL="$2"; shift 2 ;;
    --power)   SOURCE="$2"; shift 2 ;;
    --prompt-file) PROMPT_FILE="$2"; shift 2 ;;
    --csv-dir) CSV_DIR="$2"; shift 2 ;;
    --unloaded) UNLOADED=1; shift ;;
    -h|--help|help) usage ;;
    *) die "unknown argument: $1 (try --help)" ;;
  esac
done
[[ -n "$CMD" ]] || usage
case "$SOURCE" in
  auto|none|hwmon|powercap|wall:*) : ;;
  *) die "bad --power '$SOURCE' (auto | none | hwmon | powercap | wall:URL)" ;;
esac
mkdir -p "$CSV_DIR"

resolve_model() {
  if [[ -z "$MODEL" ]]; then
    MODEL="$(curl -sf "$HOST/api/tags" | jq -r '.models[0].name // empty')"
  fi
  [[ -n "$MODEL" ]] || die "no model at $HOST and no --model given"
}
case "$CMD" in state) : ;; *) resolve_model ;; esac

# ---- power source ----
# POWER_FILE: sysfs path or URL; POWER_UNIT: mW | uW | W
POWER_FILE="" POWER_UNIT=""
first_match() { # $1 = glob pattern; prints first existing match or nothing
  local -a m=()
  mapfile -t m < <(compgen -G "$1")
  if [[ ${#m[@]} -gt 0 ]]; then printf '%s\n' "${m[0]}"; fi
  return 0
}
resolve_power() {
  local src="$SOURCE" auto=0
  if [[ "$src" == auto ]]; then
    auto=1
    if [[ -n "${POWER_URL:-}" ]]; then src="wall:${POWER_URL}"; else src="hwmon"; fi
  fi
  case "$src" in
    none) ;;
    wall:*)
      POWER_FILE="${src#wall:}"
      [[ "$POWER_FILE" =~ ^https?:// ]] || die "wall source needs an http(s) URL: $POWER_FILE"
      POWER_UNIT="W"
      local probe; probe="$(curl -sfm 5 "$POWER_FILE" | tr -d '\n')"
      echo "$probe" | jq -e 'type=="object" or type=="number"' >/dev/null 2>&1 \
        || die "wall endpoint $POWER_FILE did not return JSON (got: ${probe:0:120})"
      ;;
    hwmon)
      local d; d="$(first_match '/sys/class/drm/card*/device/hwmon/hwmon*')"
      if [[ -n "$d" && -r "$d/power1_input" ]]; then
        POWER_FILE="$d/power1_input"; POWER_UNIT="mW"
      elif [[ "$auto" == 1 ]]; then
        return 1
      else
        die "hwmon: no amdgpu power1_input (try --power powercap|wall:URL|none)"
      fi ;;
    powercap)
      local p; p="$(first_match '/sys/class/powercap/*0/power')"
      if [[ -n "$p" && -r "$p" ]]; then
        POWER_FILE="$p"; POWER_UNIT="uW"
      elif [[ "$auto" == 1 ]]; then
        return 1
      else
        die "powercap: no RAPL zone (try --power hwmon|wall:URL|none)"
      fi ;;
  esac
}
if ! resolve_power; then
  if [[ "$SOURCE" == auto ]]; then
    POWER_SOURCE_LABEL="none"
    echo "power-harness: no in-box power sensor found; power fields will be null." \
         "For wall watts point POWER_URL at a wattmeter (or --power wall:URL)." >&2
  else
    exit 1
  fi
else
  POWER_SOURCE_LABEL="${POWER_FILE}"
fi

read_power() { # -> watts on stdout; empty on failure (never fails under set -e)
  local v=""
  case "$POWER_UNIT" in
    W)  v="$(curl -sfm 5 "$POWER_FILE" 2>/dev/null | jq -r '
             if type=="number" then .
             else (.watts // .Power // .power // .power_w // .value // empty)
             end' 2>/dev/null || true)" ;;
    mW) v="$(awk '{printf "%.3f", $1/1000}' "$POWER_FILE" 2>/dev/null || true)" ;;
    uW) v="$(awk '{printf "%.3f", $1/1000000}' "$POWER_FILE" 2>/dev/null || true)" ;;
  esac
  if [[ -n "$v" ]]; then
    awk -v w="$v" 'BEGIN{ if (w+0 >= 0) print w }' || true
  fi
}
read_temp() { # amdgpu edge °C, empty if unavailable
  local d; d="$(first_match '/sys/class/drm/card*/device/hwmon/hwmon*')"
  if [[ -n "$d" && -r "$d/temp1_input" ]]; then
    awk '{printf "%.1f", $1/1000}' "$d/temp1_input" || true
  fi
}

# ---- sampler: 2 Hz, lines "epoch.ms watts temp" (watts/temp may be empty) ----
SAMPLER_PID=""
start_sampler() { # $1 = output csv
  (
    while :; do
      w="$(read_power)" || w=""
      t="$(read_temp)" || t=""
      printf '%s %s %s\n' "$(date +%s.%3N)" "${w:-}" "${t:-}"
      sleep 0.5
    done
  ) > "$1" &
  SAMPLER_PID=$!
}
stop_sampler() {
  if [[ -n "$SAMPLER_PID" ]]; then
    kill "$SAMPLER_PID" 2>/dev/null || true
    wait "$SAMPLER_PID" 2>/dev/null || true
    SAMPLER_PID=""
  fi
}
# summarize <csv> <start_epoch> <end_epoch> -> "n avg_w max_w max_temp"
summarize() {
  awk -v s="$2" -v e="$3" '
    { t=$1+0; if (t < s || t > e) next
      if ($2 != "") { w=$2+0; if (w >= 0) { n++; sum += w; if (w > mx) mx = w } }
      if ($3 != "" && $3+0 > mt) mt = $3+0 }
    END {
      if (n) printf "%d %.2f %.2f %s", n, sum/n, mx, (mt > 0 ? mt : "")
      else printf "0 0 0 "
    }' "$1"
}

# ---- Ollama helpers ----
# do_generate <prompt> <predict> <stream true|false>
# sets: TTFT_S PREFILL_TPS DECODE_TPS PREFILL_TOKENS GEN_TOKENS LOAD_S (returns 0/1)
do_generate() {
  local prompt="$1" predict="$2" stream="$3"
  local body
  body="$(jq -n --arg m "$MODEL" --arg p "$prompt" --argjson n "$predict" --argjson s "$stream" \
    '{model:$m, prompt:$p, stream:$s, think:false, temperature:0,
      options:{num_predict:$n, temperature:0}}')"
  TTFT_S="" PREFILL_TPS="" DECODE_TPS="" PREFILL_TOKENS=0 GEN_TOKENS=0 LOAD_S=0
  local last="" first_ts="" t0
  t0="$(date +%s.%3N)"
  if [[ "$stream" == true ]]; then
    # TTFT = time to first non-empty body line (first token). Headers are not
    # counted: Ollama flushes response headers before the first token arrives,
    # so time_starttransfer understates TTFT. Line-by-line read captures it.
    local line
    while IFS= read -r line; do
      [[ -z "${line// /}" ]] && continue
      [[ -z "$first_ts" ]] && first_ts="$(date +%s.%3N)"
      last="$line"
    done < <(curl -sN -m 3600 "$HOST/api/generate" -d "$body" 2>/dev/null)
  else
    local r
    r="$(curl -sm 3600 "$HOST/api/generate" -d "$body" 2>/dev/null)" || return 1
    last="$r"
  fi
  [[ -n "$last" ]] || return 1
  if [[ -n "$first_ts" ]]; then
    TTFT_S="$(awk -v a="$t0" -v b="$first_ts" 'BEGIN{d=b-a; if (d<0) d=0; printf "%.4f", d}')"
  fi
  PREFILL_TOKENS="$(echo "$last" | jq -r '.prompt_eval_count // 0' 2>/dev/null || echo 0)"
  local pd ec ed
  pd="$(echo "$last" | jq -r '.prompt_eval_duration // 0' 2>/dev/null || echo 0)"
  ec="$(echo "$last" | jq -r '.eval_count // 0' 2>/dev/null || echo 0)"
  ed="$(echo "$last" | jq -r '.eval_duration // 0' 2>/dev/null || echo 0)"
  GEN_TOKENS="$ec"
  LOAD_S="$(echo "$last" | jq -r '.load_duration // 0' 2>/dev/null || echo 0)"
  [[ "$ec" -gt 0 && "$ed" -gt 0 ]] && DECODE_TPS="$(awk -v c="$ec" -v d="$ed" 'BEGIN{printf "%.2f", c/(d/1e9)}')"
  [[ "$PREFILL_TOKENS" -gt 0 && "$pd" -gt 0 ]] && PREFILL_TPS="$(awk -v c="$PREFILL_TOKENS" -v d="$pd" 'BEGIN{printf "%.2f", c/(d/1e9)}')"
  return 0
}
# warm the model (keeps it resident under the Pithos default keep_alive=-1)
warm() {
  local body
  body="$(jq -n --arg m "$MODEL" '{model:$m, prompt:"warm", stream:false,
         options:{num_predict:1, temperature:0}}')"
  curl -sm 300 "$HOST/api/generate" -d "$body" >/dev/null 2>&1 || true
}
# force-unload the model (keep_alive=0 → unloaded after this request)
unload() {
  local body
  body="$(jq -n --arg m "$MODEL" '{model:$m, prompt:"warm", stream:false,
         keep_alive:0, options:{num_predict:1, temperature:0}}')"
  curl -sm 300 "$HOST/api/generate" -d "$body" >/dev/null 2>&1 || true
}

# ---- state ----
cmd_state() {
  local active_units
  active_units="$(systemctl list-units --type=service --state=running --no-legend --no-pager 2>/dev/null \
    | awk '{print $1}' | grep -Ei 'governor' | sort | jq -R . | jq -s -c .)" || true
  [[ -n "$active_units" ]] || active_units='[]'
  local dev; dev="$(first_match '/sys/class/drm/card*/device')"
  local sclk
  sclk="$(head -n1 "$dev/pp_dpm_sclk" 2>/dev/null || true)"
  local cmdline
  cmdline="$(tr ' ' '\n' < /proc/cmdline 2>/dev/null | jq -R . | jq -s -c .)" || true
  [[ -n "$cmdline" ]] || cmdline='[]'
  local pw; pw="$(read_power || true)"; [[ -n "$pw" ]] || pw="null"
  local tp; tp="$(read_temp || true)"; [[ -n "$tp" ]] || tp="null"
  local loaded
  loaded="$(curl -sf "$HOST/api/ps" | jq -c '.processes // []' 2>/dev/null || echo '[]')"
  cat <<EOF
{
  "ts": "$NOW_TS",
  "host": "$HOST",
  "ollama_version": "$(curl -sf "$HOST/api/version" | jq -r '.version')",
  "model": "${MODEL:-}",
  "loaded": $loaded,
  "power_source": "$POWER_SOURCE_LABEL",
  "power_now_w": $pw,
  "gpu_edge_temp_c": $tp,
  "cpu": {
    "governor": "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo n/a)",
    "driver": "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null || echo n/a)",
    "epp": "$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo n/a)"
  },
  "gpu_sclk": "${sclk:-n/a}",
  "kernel_cmdline": $cmdline,
  "governor_units_active": $active_units
}
EOF
}

# ---- idle ----
cmd_idle() {
  local tag="idle"; [[ "$UNLOADED" == 1 ]] && tag="idle_unloaded"
  local csv="$CSV_DIR/$NOW_TS-$tag.csv"
  local load_note
  if [[ "$UNLOADED" == 1 && -n "$MODEL" ]]; then
    unload; load_note="unloaded"
  else
    warm; load_note="loaded"
  fi
  local t0; t0="$(date +%s.%3N)"
  : > "$csv"
  if [[ -n "$POWER_FILE" ]]; then
    start_sampler "$csv"
    sleep "$SECS"
    stop_sampler
  else
    sleep "$SECS"
  fi
  local t1; t1="$(date +%s.%3N)"
  local sum n avg mx mt
  sum="$(summarize "$csv" "$t0" "$t1")"
  n="$(awk '{print $1}' <<<"$sum")"
  avg="$(awk '{print $2}' <<<"$sum")"
  mx="$(awk '{print $3}' <<<"$sum")"
  mt="$(awk '{print $4}' <<<"$sum")"
  [[ "$n" == "0" ]] && { avg=null; mx=null; }
  cat <<EOF
{
  "cmd": "idle",
  "ts": "$NOW_TS",
  "model": "${MODEL:-}",
  "model_state": "$load_note",
  "duration_s": $SECS,
  "power_source": "$POWER_SOURCE_LABEL",
  "power_w": {"samples": $n, "avg": ${avg:-null}, "max": ${mx:-null}},
  "gpu_edge_temp_c_max": $( [[ -n "$mt" ]] && jq -n "$mt" || echo null ),
  "csv": "$csv"
}
EOF
}

# ---- bench ----
cmd_bench() {
  local prompt
  if [[ -n "$PROMPT_FILE" ]]; then prompt="$(cat "$PROMPT_FILE")"; else prompt="$DEFAULT_PROMPT"; fi
  local src_note; src_note="$( [[ -n "$POWER_FILE" ]] && echo "$POWER_SOURCE_LABEL" || echo none )"

  # 1) idle baseline, model loaded (Pithos default keep_alive=-1)
  local idle_avg=null t0
  local idle_csv="$CSV_DIR/$NOW_TS-idle-baseline.csv"
  if [[ -n "$POWER_FILE" ]]; then
    t0="$(date +%s.%3N)"
    start_sampler "$idle_csv"
    sleep 15
    stop_sampler
    local sum; sum="$(summarize "$idle_csv" "$t0" "$(date +%s.%3N)")"
    idle_avg="$(awk '{print $2}' <<<"$sum")"
    [[ "$idle_avg" == "0" ]] && idle_avg=null
  fi

  # 2) warmup (cold load if needed; its load time is excluded from the rounds)
  warm
  sleep 3

  # 3) measured rounds, each with a power window split at the TTFT boundary
  local rows=() i rt0 rt1 sum n avg mx pfx_avg pfx_mx dec_avg dec_mx rcsv
  for i in $(seq 1 "$ROUNDS"); do
    rt0="$(date +%s.%3N)"
    rcsv="$CSV_DIR/$NOW_TS-bench-r$i.csv"
    : > "$rcsv"
    if [[ -n "$POWER_FILE" ]]; then start_sampler "$rcsv"; fi
    if do_generate "$prompt" "$PREDICT" true; then
      rt1="$(date +%s.%3N)"
      [[ -n "$SAMPLER_PID" ]] && stop_sampler
      local tt_ms; tt_ms="$(awk -v t="$TTFT_S" 'BEGIN{printf "%.3f", t*1000}')"
      local tt_epoch; tt_epoch="$(awk -v a="$rt0" -v b="$tt_ms" 'BEGIN{printf "%.3f", a+b/1000}')"
      local pf; pf="$(summarize "$rcsv" "$rt0" "$tt_epoch")"
      pfx_avg="$(awk '{print $2}' <<<"$pf")"; pfx_mx="$(awk '{print $3}' <<<"$pf")"
      local dc; dc="$(summarize "$rcsv" "$tt_epoch" "$rt1")"
      dec_avg="$(awk '{print $2}' <<<"$dc")"; dec_mx="$(awk '{print $3}' <<<"$dc")"
      rows+=("$(jq -cn \
        --argjson i "$i" \
        --arg tt "${TTFT_S:-}" --arg pt "${PREFILL_TPS:-}" --arg dt "${DECODE_TPS:-}" \
        --argjson ptok "${PREFILL_TOKENS:-0}" --argjson gtok "${GEN_TOKENS:-0}" \
        --arg lds "${LOAD_S:-0}" \
        --arg pa "${pfx_avg:-}" --arg pm "${pfx_mx:-}" \
        --arg da "${dec_avg:-}" --arg dm "${dec_mx:-}" \
        '{round:($i|tonumber),
          ttft_s:(if $tt=="" then null else ($tt|tonumber) end),
          prefill_tok_s:(if $pt=="" then null else ($pt|tonumber) end),
          decode_tok_s:(if $dt=="" then null else ($dt|tonumber) end),
          prefill_tokens:($ptok|tonumber), decode_tokens:($gtok|tonumber),
          load_s:(($lds|tonumber)/1000000000),
          prefill_w_avg:(if $pa=="" or $pa=="0" then null else ($pa|tonumber) end),
          prefill_w_max:(if $pm=="" or $pm=="0" then null else ($pm|tonumber) end),
          decode_w_avg:(if $da=="" or $da=="0" then null else ($da|tonumber) end),
          decode_w_max:(if $dm=="" or $dm=="0" then null else ($dm|tonumber) end)}')")
    else
      [[ -n "$SAMPLER_PID" ]] && stop_sampler
      rows+=("$(jq -cn --argjson i "$i" '{round:($i|tonumber), error:"request failed"}')")
    fi
  done

  local out_csv="$CSV_DIR/$NOW_TS-bench.csv"
  printf 'round,ttft_s,prefill_tok_s,decode_tok_s,prefill_tokens,decode_tokens,prefill_w_avg,prefill_w_max,decode_w_avg,decode_w_max,error\n' > "$out_csv"
  local r
  for r in "${rows[@]}"; do
    echo "$r" | jq -r '[.round, .ttft_s, .prefill_tok_s, .decode_tok_s, .prefill_tokens, .decode_tokens,
                       .prefill_w_avg, .prefill_w_max, .decode_w_avg, .decode_w_max, .error]
                       | map(if . == null then "n/a" else tostring end) | @csv' | sed 's/"//g' >> "$out_csv"
  done
  local rows_json
  rows_json="$(printf '%s\n' "${rows[@]}" | jq -s -c .)"
  jq -cn \
    --argjson rows "$rows_json" \
    --argjson ia "${idle_avg:-null}" \
    --arg model "$MODEL" --arg ts "$NOW_TS" --arg csv "$out_csv" \
    --arg promptfile "${PROMPT_FILE:-built-in default prompt}" \
    --arg src "$src_note" \
    '{cmd:"bench", ts:$ts, model:$model, prompt:($promptfile),
      power_source: $src,
      idle_baseline_w_avg: $ia,
      rounds: $rows,
      medians: {
        ttft_s: ([$rows[].ttft_s | select(.!=null)] | sort | .[(length/2)|floor]),
        prefill_tok_s: ([$rows[].prefill_tok_s | select(.!=null)] | sort | .[(length/2)|floor]),
        decode_tok_s: ([$rows[].decode_tok_s | select(.!=null)] | sort | .[(length/2)|floor])
      }}'
}

# ---- longrun ----
cmd_longrun() {
  local prompt
  if [[ -n "$PROMPT_FILE" ]]; then prompt="$(cat "$PROMPT_FILE")"; else prompt="$DEFAULT_PROMPT"; fi
  warm
  local out_csv="$CSV_DIR/$NOW_TS-longrun.csv"
  printf 'iter,ttft_s,prefill_tok_s,decode_tok_s,decode_tokens,error\n' > "$out_csv"
  local i ok=0 fail=0
  for i in $(seq 1 "$ITERS"); do
    if do_generate "$prompt" "$PREDICT" true; then
      ok=$((ok+1))
      echo "$i,${TTFT_S:-},${PREFILL_TPS:-},${DECODE_TPS:-},${GEN_TOKENS:-0}," >> "$out_csv"
    else
      fail=$((fail+1))
      echo "$i,,,,,request failed" >> "$out_csv"
    fi
    sleep 2
  done
  # degradation: any decode tok/s >3% below the first successful iteration's
  local degraded
  degraded="$(awk -F, 'f=0; NR>1 && $4 ~ /^[0-9.]+$/ {
      if (base == "") base = $4
      else if (base > 0 && $4 < base * 0.97) { f=1; print 1; exit } }
    END { if (f != 1) print 0 }' "$out_csv")"
  [[ -n "$degraded" ]] || degraded=0
  local first_dt last_dt
  first_dt="$(awk -F, 'NR>1 && $4 ~ /^[0-9.]+$/ { print $4; exit }' "$out_csv")"
  last_dt="$(awk -F, 'NR>1 && $4 ~ /^[0-9.]+$/ { v=$4 } END { print v }' "$out_csv")"
  jq -cn \
    --arg ts "$NOW_TS" --arg model "$MODEL" --arg csv "$out_csv" \
    --argjson iters "$ITERS" --argjson ok "$ok" --argjson fail "$fail" \
    --arg first "${first_dt:-}" --arg last "${last_dt:-}" --argjson dep "$degraded" \
    '{cmd:"longrun", ts:$ts, model:$model, iterations:($iters|tonumber),
      ok:($ok|tonumber), failed:($fail|tonumber),
      decode_tok_s_first:(if $first=="" then null else ($first|tonumber) end),
      decode_tok_s_last:(if $last=="" then null else ($last|tonumber) end),
      degradation_gt3pct: ($dep|tonumber == 1),
      csv: $csv}'
}

case "$CMD" in
  state)   cmd_state ;;
  idle)    cmd_idle ;;
  bench)   cmd_bench ;;
  longrun) cmd_longrun ;;
esac
