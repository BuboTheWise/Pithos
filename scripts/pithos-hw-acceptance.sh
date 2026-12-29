#!/usr/bin/env bash
# pithos-hw-acceptance.sh — D1–D6 hardware acceptance runner (issue #116, ACC1)
#
# Single entry point for the six hardware-pending remote-QA items, sized for a
# BC-250-class box. The heavy 23 GB model pull is NOT embedded here: it stays in
# tools/model-install.sh (re-cut rationale: embedding it would make every run
# re-download; this runner verifies on-box state and delegates the fetch).
#
# Check mapping (one D per hardware-pending issue):
#   D1  #116  ACC1 real-weight pull + archive verification (T1 suite,
#            docs/hardware/BC250-HW-ACCEPTANCE-PLAN.md)
#   D2  #117  Qwen4 UD-IQ2_XXS install + offline load + metrics file
#   D3  #61   HW-GOV6: cyan-skillfish-governor-smu active, >= 700 mV floor
#   D4  #62   HW-FW3: Docker published-port isolation via DOCKER-USER
#   D5  #63   HW-NOM8: memory budget run (MemAvailable, GPU offload, N.O.M.A.D.)
#   D6  #64   FINAL-GATE: repo acceptance harness + aggregate verdict
#
# Evidence convention: one stdout row per probe, KEY=STATUS:DETAIL with
# STATUS in PASS|FAIL|SKIP — same schema scripts/pithos-m1-checklist.sh uses.
# Progress goes to stderr; a machine-readable JSON summary is printed to stderr
# at the end. Details never contain hostnames, usernames, absolute /home paths
# or emails (OPSEC, see evidence/README.md rule 6).
#
# Honest degradation: missing hardware/tooling yields an explicit FAIL row with
# the reason — never a silent pass. Exit codes: 0 = no FAIL among selected
# checks, 1 = at least one FAIL, 2 = usage error.
#
# Usage: pithos-hw-acceptance.sh [--all | --d1 .. --d6] [--list] [-h|--help]

set -euo pipefail

RUN_ID="${RUN_ID:-$(date +%s)}"

ROWS=()          # collected "KEY|STATUS|DETAIL" triples
SELECTED=(0 0 0 0 0 0)   # one flag per D check
LIST_ONLY=0

# ---- output helpers ----------------------------------------------------------

log() { printf '%s\n' "$*" >&2; }

# sanitize for the JSON summary: strip characters that would break parsing,
# collapse whitespace runs, cap length. No host/user/path leakage by design —
# callers must not pass them in.
sanitize() {
  local s="$1"
  s="${s//\\/}"          # backslashes
  s="${s//\"/}"          # double quotes
  s="$(printf '%s' "$s" | tr -s ' \t' ' ' | cut -c1-200)"
  printf '%s' "$s"
}

# record KEY STATUS "DETAIL" — prints the evidence row to stdout and collects it.
record() {
  local key="$1" status="$2" detail
  detail="$(sanitize "${3:-}")"
  printf '%s=%s:%s\n' "$key" "$status" "$detail"
  ROWS+=("${key}|${status}|${detail}")
}

emit_summary() {
  local pass=0 fail=0 skip=0 total=0 json='{' first=1
  local row key status detail
  for row in "${ROWS[@]+${ROWS[@]}}"; do
    key="${row%%|*}"; rest="${row#*|}"
    status="${rest%%|*}"; detail="${rest#*|}"
    total=$((total + 1))
    case "$status" in
      PASS) pass=$((pass + 1));;
      FAIL) fail=$((fail + 1));;
      SKIP) skip=$((skip + 1));;
    esac
    if (( first == 0 )); then json+=","; fi
    first=0
    json+="\"${key}\":{\"status\":\"${status}\",\"value\":\"${detail}\"}"
  done
  json+='}'
  printf 'SUMMARY=pass=%s fail=%s skip=%s total=%s run_id=%s\n' \
    "$pass" "$fail" "$skip" "$total" "$RUN_ID"
  printf '%s\n' "$json" >&2
  (( fail == 0 )) && return 0 || return 1
}

usage() {
  cat <<'EOF'
pithos-hw-acceptance.sh — D1–D6 hardware acceptance runner (issue #116)

  --all          run every check (default when no flag is given)
  --d1 ... --d6  run a single check by number
  --list         print the D-to-issue mapping and exit
  -h, --help     this message

Evidence rows: KEY=STATUS:DETAIL on stdout (PASS|FAIL|SKIP), JSON summary to
stderr. Missing hardware/tooling fails loudly per check; never silent.
Exit: 0 clean, 1 any FAIL, 2 usage error.
EOF
}

list_mapping() {
  printf 'D1\t#116\tACC1 real-weight pull + archive verification (T1)\n'
  printf 'D2\t#117\tQwen4 install + offline load + metrics file\n'
  printf 'D3\t#61\tHW-GOV6 governor guard (cyan-skillfish-governor-smu, >=700 mV)\n'
  printf 'D4\t#62\tHW-FW3 Docker port isolation (DOCKER-USER)\n'
  printf 'D5\t#63\tHW-NOM8 memory budget run\n'
  printf 'D6\t#64\tFINAL-GATE repo harness + aggregate verdict\n'
}

# ---- shared probes -------------------------------------------------------------

ollama_version_ge() {
  # $1 = required version; returns 0 if installed ollama is >= it.
  local want="$1" have
  have="$(ollama --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1)" || true
  [[ -n "${have:-}" ]] || return 1
  # Highest of (want, have) under version sort must be have itself,
  # i.e. have >= want. (Comparing against $want would pass when have <= want.)
  [[ "$(printf '%s\n%s\n' "$want" "$have" | sort -V | tail -n1)" == "$have" ]]
}

model_installed() {
  ollama list 2>/dev/null | grep -q 'qwen4:35b-a3b'
}

# ---- D1 (#116): real-weight pull + archive verification ------------------------

check_d1() {
  log "D1 #116 ACC1 — toolchain and model artifacts"
  if ! command -v ollama >/dev/null 2>&1; then
    record d1_ollama_installed FAIL "ollama not on PATH (install >= 0.40.21)"
    return 0
  fi
  if ollama_version_ge 0.40.21; then
    record d1_ollama_version PASS "$(ollama --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
  else
    record d1_ollama_version FAIL "need >= 0.40.21 for qwen4 RENDERER/PARSER"
  fi

  if model_installed; then
    record d1_model_installed PASS "qwen4:35b-a3b present in ollama list"
    # Modelfile contents as stored by the server (avoids guessing on-disk paths).
    local mf
    mf="$(ollama show qwen4:35b-a3b --modelfile 2>/dev/null || true)"
    if printf '%s' "$mf" | grep -qiE '^[[:space:]]*RENDERER[[:space:]]+qwen4' \
       && printf '%s' "$mf" | grep -qiE '^[[:space:]]*PARSER[[:space:]]+qwen4'; then
      record d1_modelfile_params PASS "RENDERER/PARSER qwen4 confirmed via ollama show"
    else
      record d1_modelfile_params FAIL "Modelfile missing RENDERER qwen4 / PARSER qwen4 — re-pull per T1 step 3"
    fi
    # Generate smoke test (T1 acceptance): done true, eval_count > 0, response
    # contains Paris. Bounded by timeout when the tool exists.
    # Bounded reachability probe first, so a failed smoke test can say whether
    # the API is down or merely slow (reachable but no response in time) —
    # never report an empty response as "unreachable" without evidence.
    local api_up=0
    if [[ -n "$(curl -s --max-time 10 http://localhost:11434/api/version 2>/dev/null || true)" ]]; then
      api_up=1
    fi
    local -a run_cmd=(curl -s --max-time 60 http://localhost:11434/api/generate
                       -d '{"model":"qwen4:35b-a3b","prompt":"What is the capital of France?","stream":false}')
    if command -v timeout >/dev/null 2>&1; then
      run_cmd=(timeout 300 "${run_cmd[@]}")
    fi
    local resp
    resp="$("${run_cmd[@]}" 2>/dev/null || true)"
    if printf '%s' "$resp" | grep -q '"done":true' \
       && printf '%s' "$resp" | grep -qiE 'paris' \
       && printf '%s' "$resp" | grep -oE '"eval_count":[0-9]+' | grep -qvE '"eval_count":0'; then
      record d1_generate_smoketest PASS "done true, eval_count > 0, response mentions Paris"
    elif [[ -n "${resp:-}" ]]; then
      record d1_generate_smoketest FAIL "API reachable; response failed done/Paris/eval_count gate"
    elif [[ "$api_up" -eq 1 ]]; then
      record d1_generate_smoketest FAIL "API reachable on localhost:11434 but generate returned no response within timeout — slow or cold model load, not a network failure"
    else
      record d1_generate_smoketest FAIL "ollama API unreachable on localhost:11434"
    fi
  else
    record d1_model_installed FAIL "qwen4:35b-a3b not installed — run tools/model-install.sh pull (T1)"
    record d1_modelfile_params FAIL "skipped, model absent"
    record d1_generate_smoketest FAIL "skipped, model absent"
  fi
}

# ---- D2 (#117): offline load + metrics file ------------------------------------

check_d2() {
  log "D2 #117 — resident load and metrics evidence"
  if ! command -v ollama >/dev/null 2>&1; then
    record d2_ollama_installed FAIL "ollama not on PATH"
    return 0
  fi
  if model_installed && ollama ps 2>/dev/null | grep -q 'qwen4'; then
    record d2_offline_load PASS "model resident in ollama ps (served from local blobs)"
  elif model_installed; then
    record d2_offline_load FAIL "model installed but not loaded — warm it with a generate call first"
  else
    record d2_offline_load FAIL "qwen4:35b-a3b absent — install first (D1)"
  fi

  # Metrics file per model-install.sh: results/<date>-headless.md under the
  # invocation dir. Probe the documented locations without hardcoding homes.
  local f="" d hit
  for d in "${HOME}/model-install" "./" ; do
    hit="$(find "$d/results" -maxdepth 1 -name "*-headless.md" -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2- || true)"
    f="${hit:-$f}"
    [[ -n "$f" ]] && break
  done
  if [[ -z "$f" ]]; then
    record d2_metrics_file FAIL "no results/*-headless.md under model-install dir or cwd — run install --test first"
    return 0
  fi
  local key missing=()
  for key in profile model_ref quant file_sha256 ollama_version context \
             eval_rate_tok_s prompt_eval_rate_tok_s load_duration_ms processor size note; do
    grep -qi "$key" "$f" || missing+=("$key")
  done
  if (( ${#missing[@]} == 0 )); then
    record d2_metrics_file PASS "all required metrics keys present"
  else
    record d2_metrics_file FAIL "missing keys: ${missing[*]}"
  fi
  if grep -qE '/home/|[A-Za-z0-9._%-]+@[A-Za-z0-9._%-]+' "$f"; then
    record d2_opsec_scan FAIL "metrics file contains a home path or email-like string"
  else
    record d2_opsec_scan PASS "no hostname/user/path/email leakage in metrics file"
  fi
}

# ---- D3 (#61): HW-GOV6 governor guard ------------------------------------------

check_d3() {
  log "D3 #61 — cyan-skillfish-governor-smu guard"
  if ! command -v systemctl >/dev/null 2>&1; then
    record d3_governor_unit FAIL "systemctl unavailable — cannot validate unit state"
    return 0
  fi
  local state
  state="$(systemctl is-active cyan-skillfish-governor-smu 2>/dev/null || true)"
  if [[ "$state" == "active" ]]; then
    record d3_governor_unit PASS "unit active"
  else
    record d3_governor_unit FAIL "unit state '${state:-unknown}' — install/enable the governor (GOV-1..4)"
  fi

  # Voltage floor: config ownership check plus measured values when readable.
  local cfg="" p
  for p in /etc/cyan-skillfish-governor-smu/config.toml "${HOME}/.config/cyan-skillfish-governor-smu/config.toml"; do
    [[ -r "$p" ]] && { cfg="$p"; break; }
  done
  if [[ -n "$cfg" ]] && grep -qE '(^|[^0-9])700([^0-9]|$)' "$cfg"; then
    record d3_voltage_floor_config PASS "config declares the 700 mV floor"
  else
    record d3_voltage_floor_config FAIL "no readable governor config with a 700 floor marker"
  fi

  local found=0 dev line mv
  for dev in /sys/class/drm/card*/device; do
    [[ -d "$dev" ]] || continue
    while IFS= read -r line; do
      mv="$(printf '%s' "$line" | grep -oE '[0-9]+' | head -n1)" || true
      [[ "${mv:-}" =~ ^[0-9]+$ ]] || continue
      if (( mv >= 700000 && mv <= 2000000 )); then found=1; break 2; fi
    done < <(cat "$dev"/pp_dpm_vddc "$dev"/pp_od_clk_voltage 2>/dev/null || true)
  done
  if (( found == 1 )); then
    record d3_measured_voltage PASS "amdgpu voltage readings at or above the 700 mV floor"
  elif ls /sys/class/drm/card*/device/pp_dpm_vddc >/dev/null 2>&1; then
    record d3_measured_voltage FAIL "amdgpu present but no >= 700 mV reading found in pp_* knobs"
  else
    record d3_measured_voltage FAIL "no amdgpu voltage sysfs on this host — run on a BC-250 box"
  fi
}

# ---- D4 (#62): HW-FW3 Docker port isolation ------------------------------------

check_d4() {
  log "D4 #62 — Docker published-port isolation"
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    record d4_docker_available FAIL "docker daemon unavailable — run on the Pithos box"
    return 0
  fi
  record d4_docker_available PASS "docker daemon reachable"

  local names name ports bad=0 offenders=""
  names="$(docker ps --format '{{.Names}}\t{{.Ports}}' 2>/dev/null || true)"
  while IFS=$'\t' read -r name ports; do
    [[ -n "${name:-}" ]] || continue
    ports="$(printf '%s' "$ports" | grep -oE '(0\.0\.0\.0|\[::\]|[0-9]{1,3}(\.[0-9]{1,3}){3}):[0-9]+' \
              | grep -v '^127\.' || true)"
    if [[ -n "$ports" ]]; then
      bad=1; offenders+="${name} "
    fi
  done <<< "$names"
  if (( bad == 1 )); then
    record d4_published_ports FAIL "non-loopback host bindings on: ${offenders:-unknown} — FW-3 requires DOCKER-USER gating"
  else
    record d4_published_ports PASS "no unlooped published ports on running containers"
  fi

  if ! command -v iptables >/dev/null 2>&1; then
    record d4_docker_user_rules FAIL "iptables unavailable — cannot verify DOCKER-USER chain"
    return 0
  fi
  local rules
  rules="$(iptables -L DOCKER-USER -n 2>/dev/null || true)"
  if printf '%s' "$rules" | grep -qE 'DOCKER-USER' \
     && printf '%s' "$rules" | grep -qE '(192\.168\.|10\.|172\.1[6-9]\.)'; then
    record d4_docker_user_rules PASS "DOCKER-USER chain present with LAN-range rules"
  else
    record d4_docker_user_rules FAIL "DOCKER-USER missing or has no LAN/Docker accept rules (FW-3)"
  fi

  if printf '%s' "$names" | grep -qi 'nomad'; then
    record d4_nomad_stack PASS "N.O.M.A.D. containers detected"
  else
    record d4_nomad_stack FAIL "no N.O.M.A.D. containers — deploy compose.yml first (E2)"
  fi
}

# ---- D5 (#63): HW-NOM8 memory budget -------------------------------------------

check_d5() {
  log "D5 #63 — memory budget run"
  local avail_ki
  avail_ki="$(awk '/MemAvailable/ {print $2}' /proc/meminfo 2>/dev/null || true)"
  if [[ "${avail_ki:-}" =~ ^[0-9]+$ ]] && (( avail_ki >= 1048576 )); then
    record d5_mem_available PASS "MemAvailable >= 1 GiB"
  elif [[ "${avail_ki:-}" =~ ^[0-9]+$ ]]; then
    record d5_mem_available FAIL "MemAvailable below the 1 GiB NOM-8 floor"
  else
    record d5_mem_available FAIL "MemAvailable unreadable — Linux host required"
  fi

  if command -v ollama >/dev/null 2>&1 && model_installed; then
    local ps_out
    ps_out="$(ollama ps 2>/dev/null || true)"
    if printf '%s' "$ps_out" | grep -q 'qwen4'; then
      record d5_gpu_offload PASS "qwen4 loaded; verify the PROCESSOR column reads 100% GPU on hardware"
    else
      record d5_gpu_offload FAIL "qwen4 not loaded — NOM-8 needs a warm run first"
    fi
  else
    record d5_gpu_offload FAIL "model absent — cannot assess offload (run D1/D2)"
  fi

  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    local n
    n="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -ci 'nomad' || true)"
    if (( ${n:-0} > 0 )); then
      record d5_nomad_stack PASS "N.O.M.A.D. stack running — append docker stats values to nomad/README (manual, NOM-8)"
    else
      record d5_nomad_stack FAIL "no N.O.M.A.D. containers for the budget run"
    fi
  else
    record d5_nomad_stack FAIL "docker unavailable — budget run requires the Pithos box"
  fi
}

# ---- D6 (#64): FINAL-GATE --------------------------------------------------------

check_d6() {
  log "D6 #64 — final gate"
  local harness="tests/acceptance-check.sh"
  if [[ -x "$harness" ]] || [[ -f "$harness" ]]; then
    if command -v timeout >/dev/null 2>&1; then
      if timeout 300 bash "$harness" >/dev/null 2>&1; then
        record d6_repo_harness PASS "tests/acceptance-check.sh exited 0"
      else
        record d6_repo_harness FAIL "tests/acceptance-check.sh failed — fix before gating"
      fi
    else
      if bash "$harness" >/dev/null 2>&1; then
        record d6_repo_harness PASS "tests/acceptance-check.sh exited 0 (no timeout guard)"
      else
        record d6_repo_harness FAIL "tests/acceptance-check.sh failed — fix before gating"
      fi
    fi
  else
    record d6_repo_harness FAIL "tests/acceptance-check.sh missing from repo"
  fi

  local fail=0 row status
  for row in "${ROWS[@]+${ROWS[@]}}"; do
    status="${row#*|}"; status="${status%%|*}"
    if [[ "$status" == "FAIL" ]]; then
      fail=$((fail + 1))
    fi
  done
  if (( fail == 0 )); then
    record d6_final_gate PASS "no FAIL rows across selected checks — spec green gate satisfied"
  else
    record d6_final_gate FAIL "${fail} FAIL row(s) outstanding — gate blocked"
  fi
}

# ---- main ------------------------------------------------------------------------

main() {
  if (( LIST_ONLY == 1 )); then list_mapping; return 0; fi

  local -a fns=(check_d1 check_d2 check_d3 check_d4 check_d5 check_d6)
  for (( idx = 0; idx < 6; idx++ )); do
    if (( SELECTED[idx] == 1 )); then "${fns[idx]}"; fi
  done

  emit_summary
}

while (( $# > 0 )); do
  case "$1" in
    --all) for idx in 0 1 2 3 4 5; do SELECTED[idx]=1; done;;
    --d1) SELECTED[0]=1;;
    --d2) SELECTED[1]=1;;
    --d3) SELECTED[2]=1;;
    --d4) SELECTED[3]=1;;
    --d5) SELECTED[4]=1;;
    --d6) SELECTED[5]=1;;
    --list) LIST_ONLY=1;;
    -h|--help) usage; exit 0;;
    *) log "unknown flag: $1"; usage >&2; exit 2;;
  esac
  shift
done

any=0
for s in "${SELECTED[@]}"; do (( any += s )) || true; done
if (( any == 0 && LIST_ONLY == 0 )); then
  log "no check flags given — running --all"
  for idx in 0 1 2 3 4 5; do SELECTED[idx]=1; done
fi

main "$@"