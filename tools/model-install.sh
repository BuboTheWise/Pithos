#!/usr/bin/env bash
# model-install.sh — archive a Hugging Face GGUF and load it into Ollama.
#
# Standalone tool: https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
#
# The archive is a plain directory of the files as published, plus SHA256SUMS
# and a Modelfile. Copy that folder to another machine (rsync, USB). The
# recipient checks hashes with sha256sum -c and runs ollama create -f Modelfile.
#
# Idempotent: re-running pull or archive on a complete, checksum-verified
# archive makes no network calls. A local file that fails its recorded
# SHA256 is corrupt or truncated and is named in the error. A merged GGUF
# that already exists and passes SHA256SUMS is never re-merged.
#
#   ./model-install.sh --help
#   ./model-install.sh pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M
#   ./model-install.sh archive hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS
#   ./model-install.sh load ~/models/archive/unsloth/Qwen3.6-35B-A3B-GGUF
#
# Archive root: --archive, or $PITHOS_MODEL_ARCHIVE, default ~/models/archive.
# Needs bash, awk, curl (or wget), and sha256sum. The Hugging Face file
# listing is read with curl + awk (no python3); downloads use curl over plain
# HTTPS, with a wget fallback. Split files need llama-gguf-split.
set -euo pipefail

VERSION="1.5.0"
ARCHIVE_ROOT="${PITHOS_MODEL_ARCHIVE:-${HOME}/models/archive}"
NUM_CTX="65536"
NUM_CTX_SET=0
RENDERER=""
PARSER=""
RENDERER_SET=0
PARSER_SET=0
NAME=""
PROFILE=""
TEST=0
NOTE=""
DRY_RUN=0
DELETE_SHARDS=0
CMD=""
REFS=()
FIT_BYTES=$((13 * 1024 * 1024 * 1024))

usage() {
  cat <<'EOF'
model-install — archive a Hugging Face GGUF and load it into Ollama.

Usage:
  model-install.sh <pull|archive|load> [options] <ref-or-path>
  model-install.sh --help
  model-install.sh --version

Subcommands:
  pull <ref>      Download into the archive, merge split GGUFs, write the
                  Modelfile, then ollama create. Installing is the main job.
  archive <ref>   Download and hash only (still writes the Modelfile).
                  Never calls ollama create, never warns about fit.
  load <path>     ollama create from an existing archive folder (no network).
                  A ref works too, under the archive root.

Reference format:
  [hf.co/]<org>/<repo>:<tag>
  [hf.co/]<org>/<repo>:<exact-file>.gguf
  The hf.co/ prefix is optional; an https://huggingface.co/ URL is stripped.
  Tags match the repo file listing: an exact .gguf file, a quant subfolder
  (UD-IQ2_XXS/), a <stem>-<tag>.gguf split set, or a single loose name match.
  Split sets are selected as a whole; an ambiguous tag lists the candidates
  and never guesses.

Idempotency:
  Re-running pull or archive on a complete, checksum-verified archive makes
  no network calls (no file listing, no download, no sidecar fetch). The
  skip is gated on SHA256SUMS, not file size: a local file that fails
  sha256sum -c is corrupt or truncated — the tool names it and stops.
  A merged GGUF that already exists and passes SHA256SUMS is never
  re-merged. Partial downloads stay as <file>.part and are never recorded
  in SHA256SUMS; re-run to resume.

Options:
  --name <name>       Ollama model name (default: repo plus tag, lowercased)
  --num-ctx <n>       PARAMETER num_ctx (default 65536); overrides --profile
  --profile <p>       headless | gui — pull and load only; writes that
                      profile's preset lines into the Modelfile
  --test              pull and load only; run the built-in metrics test after
                      ollama create and write results/<date>-<profile>.md
  --note <text>       Short label recorded by --test. No path, hostname, or
                      username (no / or @)
  --renderer <name>   Override the Modelfile RENDERER line
  --parser <name>     Override the Modelfile PARSER line
  --archive <dir>     Archive root. Precedence: --archive > $PITHOS_MODEL_ARCHIVE
                      > ~/models/archive
  --dry-run           Print the plan and write nothing
  -h, --help
  --version           Print the version

Dependencies:
  bash (4+), awk, curl or wget, sha256sum — required
  ollama — pull and load only (Qwen4 needs >= 0.40.21)
  llama-gguf-split — split quants only (merge shards)
  No python3, no `hf` CLI: the listing is read with curl + awk and downloads
  use curl (or wget) over plain HTTPS.

Archive root:
  First of: --archive, $PITHOS_MODEL_ARCHIVE, ~/models/archive.
  Put it on any disk or USB drive.

Download (standalone, public repo main branch):
  https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
EOF
}

die() {
  printf 'model-install: %s\n' "$*" >&2
  exit 1
}

log() {
  printf 'model-install: %s\n' "$*"
}

download_hint() {
  cat >&2 <<'EOF'
model-install: neither `curl` nor `wget` is on PATH. Install one, then retry:
  curl  (Arch: sudo pacman -S curl   | Debian/Ubuntu: sudo apt install curl)
  wget  (Arch: sudo pacman -S wget   | Debian/Ubuntu: sudo apt install wget)
The script lists the repo and downloads over plain HTTPS with whichever is present.
EOF
}

split_hint() {
  cat >&2 <<'EOF'
model-install: `llama-gguf-split` is not on PATH.
Ollama needs one GGUF. Merge the shards with: llama-gguf-split --merge <first-shard> <output>
Get the binary from the official llama.cpp GitHub releases
(https://github.com/ggml-org/llama.cpp/releases). The ubuntu-vulkan-x64
tarball contains llama-gguf-split. On Arch, check the llama.cpp package
(`pacman -F llama-gguf-split`).
EOF
}

version_lt() {
  local a="$1" b="$2" first
  first=$(printf '%s\n%s\n' "$a" "$b" | sort -V | head -n 1)
  [[ "$first" == "$a" && "$a" != "$b" ]]
}

expand_path() {
  local path="$1" rest
  if [[ "$path" == "~" ]]; then
    printf '%s\n' "$HOME"
    return 0
  fi
  rest="${path#"~/"}"
  if [[ "$rest" != "$path" ]]; then
    printf '%s/%s\n' "$HOME" "$rest"
    return 0
  fi
  printf '%s\n' "$path"
}

parse_ref() {
  local ref="$1"
  ref="${ref#hf.co/}"
  ref="${ref#https://huggingface.co/}"
  ref="${ref#http://huggingface.co/}"
  ref="${ref%/}"
  [[ "$ref" == *:* ]] || die "expected <org>/<repo>:<tag>, got: $1"
  REF_REPO="${ref%%:*}"
  REF_TAG="${ref#*:}"
  [[ "$REF_REPO" == */* && "$REF_REPO" != */*/* && -n "$REF_TAG" ]] || die "expected <org>/<repo>:<tag>, got: $1"
}

default_name() {
  local repo="$1" tag="$2" base stem
  base=$(basename "$repo")
  stem="${tag%.gguf}"
  stem="${stem%.GGUF}"
  printf '%s:%s' \
    "$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-')" \
    "$(printf '%s' "$stem" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-')"
}

repo_dir() {
  printf '%s/%s' "$ARCHIVE_ROOT" "$1"
}

is_qwen4() {
  [[ "$1" =~ [Qq][Ww][Ee][Nn]4 ]]
}

warn_qwen4() {
  local blob="$1" ver line
  is_qwen4 "$blob" || return 0
  log "Qwen4 on a BC-250 is untested."
  if ! command -v ollama >/dev/null 2>&1; then
    log "warning: Qwen4 needs Ollama >= 0.40.21. ollama is not on PATH, so the version was not checked."
    return 0
  fi
  line=$(ollama --version 2>/dev/null || true)
  ver=$(printf '%s\n' "$line" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
  if [[ -z "$ver" ]]; then
    log "warning: could not read the Ollama version. Qwen4 needs Ollama >= 0.40.21."
    return 0
  fi
  if version_lt "$ver" "0.40.21"; then
    log "warning: Ollama ${ver} is older than 0.40.21. Qwen4 needs Ollama >= 0.40.21."
  fi
}

warn_fit() {
  local bytes="$1"
  if (( bytes > FIT_BYTES )); then
    log "warning: these weights are over about 13 GiB, so a Pithos BC-250 may not run them. The archive is kept so a larger offline machine can load them."
  fi
}

# --- metrics test (--test) ---
# Spec: docs/specs/model-install.md, "Metrics test". The fixed prompt and the
# field list live here, next to the profile presets. Timing comes from the
# local HTTP API, not from scraping `ollama run --verbose`.
TEST_API_BASE="${MODEL_INSTALL_TEST_API_BASE:-http://localhost:11434}"
TEST_PROMPT="What is the capital of France?"
TEST_EXPECT="Paris"

# Read a single JSON field from a one-line object (the Ollama API shape).
# String values only; use read_json_number for numbers. No jq, no python3.
read_json_field() {
  local field="$1" text
  text=$(printf '%s' "${2:-}")
  if [[ -n "${MODEL_INSTALL_TEST_JSON:-}" ]]; then
    text=$(cat "$MODEL_INSTALL_TEST_JSON")
  fi
  if [[ -n "$text" ]]; then
    local v
    v=$(printf '%s' "$text" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\\)\".*/\1/p" | head -n 1)
    if [[ -z "$v" ]]; then
      # Ollama reports booleans and numbers unquoted ("done":true).
      v=$(printf '%s' "$text" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\([A-Za-z0-9._+-]\{1,\}\).*/\1/p" | head -n 1)
    fi
    if [[ -n "$v" ]]; then
      printf '%s\n' "$v"
      return 0
    fi
  fi
  return 1
}

# Same, for numeric fields (Ollama numbers never carry quotes).
read_json_number() {
  local field="$1" text
  text=$(printf '%s' "${2:-}")
  if [[ -n "${MODEL_INSTALL_TEST_JSON:-}" ]]; then
    text=$(cat "$MODEL_INSTALL_TEST_JSON")
  fi
  if [[ -n "$text" ]]; then
    local v
    v=$(printf '%s' "$text" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\([-0-9.]\{1,\}\).*/\1/p" | head -n 1)
    if [[ -n "$v" ]]; then
      printf '%s\n' "$v"
      return 0
    fi
  fi
  return 1
}

test_api_call() { # url body dest — POST via curl (or wget); returns curl's status.
  local url="$1" body="$2" dest="$3"
  local tmp rc
  if command -v curl >/dev/null 2>&1; then
    tmp=$(mktemp)
    rc=0
    curl -fsS -X POST -H 'Content-Type: application/json' -d "$body" -o "$tmp" "$url" || rc=$?
    if [[ $rc -eq 0 ]]; then
      mv "$tmp" "$dest"
    else
      rm -f "$tmp"
    fi
    return "$rc"
  elif command -v wget >/dev/null 2>&1; then
    tmp=$(mktemp)
    rc=0
    wget -q -O "$tmp" --post-data="$body" --header='Content-Type: application/json' "$url" || rc=$?
    if [[ $rc -eq 0 ]]; then
      mv "$tmp" "$dest"
    else
      rm -f "$tmp"
    fi
    return "$rc"
  else
    download_hint
    return 1
  fi
}

# Processor split and size: GET /api/ps when the local server is reachable,
# otherwise the `ollama ps` table. Neither feeds the request URL to the file.
test_processor_size() {
  local name="$1" processor size
  local psfile
  if psfile=$(curl -fsS "$TEST_API_BASE/api/ps" 2>/dev/null); then
    processor=$(printf '%s\n' "$psfile" | sed -n "s/.*\"name\"[[:space:]]*:[[:space:]]*\"${name}\"[[:space:]]*,\{0,2\}\"processor\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1)
    size=$(printf '%s\n' "$psfile" | sed -n "s/.*\"name\"[[:space:]]*:[[:space:]]*\"${name}\"[[:space:]]*,\{0,2\}\"size\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1)
  fi
  if [[ -z "${processor:-}" || -z "${size:-}" ]]; then
    local row
    row=$(ollama ps 2>/dev/null | awk -v n="$name" '$1 == n { print; exit }')
    if [[ -n "$row" ]]; then
      size="${size:-$(printf '%s\n' "$row" | awk '{ print $2 }')}"
      # PROCESSOR is the last column and may hold two words (e.g. "100% GPU").
      processor="${processor:-$(printf '%s\n' "$row" | awk '{ $1 = ""; $2 = ""; sub(/^[[:space:]]+/, ""); print }')}"
    fi
  fi
  # /api/ps reports bytes; the results file shows a human figure, like `ollama ps`.
  if [[ "${size:-}" =~ ^[0-9]+$ ]]; then
    size=$(awk -v b="$size" 'BEGIN { printf "%.1f GB", b / (1024^3) }')
  fi
  PROCESSOR_SPLIT="${processor:-}"
  PROCESSOR_SIZE="${size:-}"
}

results_file_path() { # dir — unique results/<UTC-date>-<profile>.md inside the archive folder
  local dir="$1" prof date base i=1
  prof="${PROFILE:-unset}"
  date=$(date -u +%Y-%m-%d)
  mkdir -p "$dir/results"
  base="$dir/results/${date}-${prof}.md"
  if [[ -e "$base" ]]; then
    while [[ -e "$dir/results/${date}-${prof}-${i}.md" ]]; do
      i=$((i + 1))
    done
    base="$dir/results/${date}-${prof}-${i}.md"
  fi
  printf '%s\n' "$base"
}

metrics_test() { # name dir — run the probe, verify it, write the results file.
  local name="$1" dir="$2"
  local mf from_rel rel quant sha256 ctx ver model_ref mfname
  mf="$dir/Modelfile"
  from_rel=$(sed -n 's/^FROM \.\/\?//p' "$mf" | head -n 1)
  [[ -n "$from_rel" ]] || die "cannot find the FROM line in ${mf}"
  rel="${from_rel#./}"
  # quant and model_ref: prefer the ref's tag (pull/load by ref); for
  # `load <dir>` fall back to the FROM file's parent folder (unsloth layout:
  # QUANT/file.gguf) and the recorded ollama name.
  mfname=$(sed -n 's/^# ollama name: //p' "$mf" | head -n 1)
  if [[ -n "${REF_TAG:-}" ]]; then
    quant="$REF_TAG"
  else
    quant="${rel%/*}"
    [[ "$quant" == "$rel" ]] && quant=""
  fi
  if [[ -n "${REF_REPO:-}" && -n "${REF_TAG:-}" ]]; then
    model_ref="$REF_REPO:$REF_TAG"
  else
    model_ref="${mfname:-$name}"
  fi
  sha256=$(sums_entry "$dir" "$rel" | awk '{print $1}')
  if [[ -z "$sha256" && -f "$dir/$rel" ]]; then
    sha256=$(sha256sum -- "$dir/$rel" | awk '{print $1}')
  fi
  ctx=$(sed -n 's/^PARAMETER num_ctx //p' "$mf" | head -n 1)
  [[ -n "$ctx" ]] || ctx="$NUM_CTX"
  ver=$(ollama --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
  [[ -n "$ver" ]] || die "could not read the ollama version (ollama --version)"
  if [[ "$PROFILE" == "" ]]; then
    local existing
    existing=$(sed -n 's/^# profile: //p' "$mf" | head -n 1)
    case "$existing" in
      headless|gui) PROFILE="$existing" ;;
    esac
  fi
  local body out done_val eval_count prompt_eval_count prompt_eval_duration eval_duration load_duration
  body=$(printf '{"model":"%s","prompt":"%s","stream":false}' "$name" "$TEST_PROMPT")
  out=$(mktemp)
  local rc response_value
  rc=0
  response_value=$(test_api_call "$TEST_API_BASE/api/generate" "$body" "$out") || rc=$?
  if [[ $rc -ne 0 ]]; then
    log "metrics test: FAIL — the generate request did not complete (transfer exit ${rc})"
    log "metrics test: is the local Ollama server running? Start it with \`ollama serve\`, then re-run with --test"
    rm -f "$out"
    die "metrics test failed: the generate request failed. The archive is kept."
  fi
  MODEL_INSTALL_TEST_JSON="$out"
  done_val=$(read_json_field "done" || true)
  response_value=$(read_json_field response || true)
  eval_count=$(read_json_number eval_count || true)
  prompt_eval_count=$(read_json_number prompt_eval_count || true)
  prompt_eval_duration=$(read_json_number prompt_eval_duration || true)
  eval_duration=$(read_json_number eval_duration || true)
  load_duration=$(read_json_number load_duration || true)
  rm -f "$out"
  unset MODEL_INSTALL_TEST_JSON
  if [[ "$done_val" != "true" ]]; then
    die "metrics test failed: done is ${done_val:-missing} (expected true). The archive is kept."
  fi
  if [[ "${eval_count:-0}" -le 0 ]]; then
    die "metrics test failed: eval_count is ${eval_count:-0} (expected > 0). The archive is kept."
  fi
  if [[ -z "$response_value" || "$response_value" != *"$TEST_EXPECT"* ]]; then
    die "metrics test failed: response is empty or does not contain ${TEST_EXPECT}. The archive is kept."
  fi
  local eval_rate prompt_eval_rate load_ms
  eval_rate=$(awk -v c="${eval_count:-0}" -v d="${eval_duration:-0}" 'BEGIN { if (d > 0) printf "%.1f", c / (d / 1e9); else printf "0.0" }')
  prompt_eval_rate=$(awk -v c="${prompt_eval_count:-0}" -v d="${prompt_eval_duration:-0}" 'BEGIN { if (d > 0) printf "%.1f", c / (d / 1e9); else printf "0.0" }')
  load_ms=$(awk -v d="${load_duration:-0}" 'BEGIN { printf "%.0f", d / 1e6 }')
  test_processor_size "$name"
  local dest
  dest=$(results_file_path "$dir")
  {
    printf '# model-install test\n\n'
    printf 'profile=%s\n' "${PROFILE:-unset}"
    printf 'model_ref=%s\n' "$model_ref"
    printf 'quant=%s\n' "$quant"
    printf 'file_sha256=%s\n' "${sha256:-}"
    printf 'ollama_version=%s\n' "$ver"
    printf 'context=%s\n' "$ctx"
    printf 'eval_rate_tok_s=%s\n' "$eval_rate"
    printf 'prompt_eval_rate_tok_s=%s\n' "$prompt_eval_rate"
    printf 'load_duration_ms=%s\n' "$load_ms"
    printf 'processor=%s\n' "${PROCESSOR_SPLIT:-}"
    printf 'size=%s\n' "${PROCESSOR_SIZE:-}"
    printf 'note=%s\n' "$NOTE"
  } >"$dest"
  log "metrics test: PASS (${name}) — results: $dest"
}

validate_profile() {
  [[ -n "$PROFILE" ]] || return 0
  case "$PROFILE" in
    headless|gui) ;;
    *) die "--profile must be headless or gui, got: $PROFILE" ;;
  esac
  case "$CMD" in
    pull|load) return 0 ;;
  esac
  die "--profile is only for pull and load, not for $CMD"
}

validate_note() {
  [[ -n "$NOTE" ]] || return 0
  case "$NOTE" in
    */*|*@*) die "--note must be a short label with no path, hostname, or username (no / or @), got: $NOTE" ;;
  esac
  return 0
}

validate_test() {
  [[ "$TEST" -eq 0 ]] && return 0
  case "$CMD" in
    pull|load) return 0 ;;
  esac
  die "--test is only for pull and load, after a model exists, not for $CMD"
}

validate_options() {
  validate_profile
  validate_note
  validate_test
}

next_checks() {
  local blob="$1"
  cat <<'EOF'
model-install: next checks:
  ollama ps
The PROCESSOR column is the CPU/GPU split. Compute layers on the CPU are not what you want.
EOF
  if is_qwen4 "$blob"; then
    log "On Qwen4, a CPU slice that is only the n-gram/engram lookup table (about 10.7 GiB) is expected. That figure is not a Pithos measurement."
  fi
}

fetch_to() { # url dest — one-shot plain-HTTPS download with curl (or wget).
  local url="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$dest"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$dest" "$url"
  else
    download_hint
    return 1
  fi
}

fetch_json() {
  local url="$1" out="$2"
  if [[ -n "${MODEL_INSTALL_FIXTURE_DIR:-}" ]]; then
    if [[ "$url" == *"/tree/"* ]]; then
      cp "$MODEL_INSTALL_FIXTURE_DIR/tree.json" "$out"
    else
      cp "$MODEL_INSTALL_FIXTURE_DIR/model.json" "$out"
    fi
    return 0
  fi
  fetch_to "$url" "$out" || die "could not list ${url}"
}

# --- parse the HF tree JSON (public /tree/ endpoint) with awk; no python3 ---
# Emits TSV: path<TAB>size<TAB>oid. LFS files carry lfs.oid (the upstream
# SHA256 we verify against); non-LFS files may carry a top-level oid. We prefer
# lfs.oid, then top-level oid, then blank (no upstream hash to verify against).
parse_tree_json() {
  awk '
    { s = s $0 "\n" }
    END {
      # Split on top-level array-element boundaries: a `}` closing an object, a
      # `,`, then a `{` opening the next. Nested objects (e.g. "lfs":{...}) are
      # followed by `,"key"` — never `,{` — so they are not split. Tolerates
      # pretty-printed JSON.
      n = split(s, parts, /}[ \t\r\n]*,[ \t\r\n]*\{/)
      for (i = 1; i <= n; i++) {
        o = parts[i]
        if (o !~ /"type"[ \t\r\n]*:[ \t\r\n]*"file"/) continue
        path=""; size=""; oid=""
        if (match(o, /"path"[ \t\r\n]*:[ \t\r\n]*"([^"\\]*)"/, m)) path=m[1]
        if (match(o, /"lfs"[ \t\r\n]*:[ \t\r\n]*\{[^}]*"oid"[ \t\r\n]*:[ \t\r\n]*"([0-9a-fA-F]+)"/, m)) oid=m[1]
        if (oid=="" && match(o, /"oid"[ \t\r\n]*:[ \t\r\n]*"([0-9a-fA-F]+)"/, m)) oid=m[1]
        if (match(o, /"size"[ \t\r\n]*:[ \t\r\n]*([0-9]+)[,}]/, m)) size=m[1]
        if (path=="") continue
        if (size=="") size="0"
        printf "%s\t%s\t%s\n", path, size, oid
      }
    }
  ' "$1"
}

# Pick which GGUF(s) to fetch for a tag, in the spec's 4 orders:
#   1 exact filename (ends in .gguf)   2 folder match
#   3 exact_name                        4 loose
# Split sets: select the whole set; if a shard is missing, stop and name it.
# Reads a TSV (path<TAB>size<TAB>oid) into arrays; emits the selected TSV.
# Returns 0 on success, 2 on no/ambiguous match, 3 on an incomplete split set.
pick_ggufs() {
  local tag="$1"
  local -a P=() S=() O=()
  local path size oid
  while IFS=$'\t' read -r path size oid; do
    [[ -n "$path" ]] || continue
    P+=("$path"); S+=("$size"); O+=("${oid:-}")
  done
  local -a UP=() US=() UO=()
  local i
  for i in "${!P[@]}"; do
    local blc="${P[$i]##*/}"; blc="${blc,,}"
    if [[ "$blc" == *.gguf ]]; then
      UP+=("${P[$i]}"); US+=("${S[$i]}"); UO+=("${O[$i]}")
    fi
  done
  local m=${#UP[@]}
  if (( m == 0 )); then
    printf 'model-install: no GGUF matched %s\n' "$tag" >&2
    local u
    for u in "${!P[@]}"; do printf '  %s\n' "${P[$u]}" >&2; done
    return 2
  fi
  local tag_l="${tag,,}"
  local -a LB=() SP=() ST=() OPRE=() OTOT=()
  for i in "${!UP[@]}"; do
    local b="${UP[$i]##*/}"; local olc="${b,,}"
    LB+=("$olc")
    if [[ "$olc" =~ ^(.*)-([0-9]{5})-of-([0-9]{5})\.gguf$ ]]; then
      SP+=("${BASH_REMATCH[1]}"); ST+=("${BASH_REMATCH[3]}")
      OPRE+=("${b:0:$(( ${#b} - 20 ))}"); OTOT+=("${BASH_REMATCH[3]}")
    else
      SP+=(""); ST+=(""); OPRE+=(""); OTOT+=("")
    fi
  done
  emit(){ printf '%s\t%s\t%s\n' "${UP[$1]}" "${US[$1]}" "${UO[$1]}"; }
  emit_fam(){
    local f0="$1"
    if [[ -z "${SP[$f0]}" ]]; then emit "$f0"; return 0; fi
    local d0="${UP[$f0]%/*}"; [[ "$d0" == "${UP[$f0]}" ]] && d0=""
    local -a have=()
    local j di
    for j in "${!UP[@]}"; do
      if [[ -n "${SP[$j]}" && "${SP[$j]}" == "${SP[$f0]}" && "${ST[$j]}" == "${ST[$f0]}" ]]; then
        di="${UP[$j]%/*}"; [[ "$di" == "${UP[$j]}" ]] && di=""
        [[ "$di" == "$d0" ]] && have+=("${LB[$j]}")
      fi
    done
    local -a missing=()
    local x z found h
    for ((x=1; x<=10#${ST[$f0]}; x++)); do
      z=$(printf '%05d' "$x"); found=0
      for h in "${have[@]}"; do
        if [[ "$h" =~ ^.*-([0-9]{5})-of-[0-9]{5}\.gguf$ ]] && [[ "${BASH_REMATCH[1]}" == "$z" ]]; then
          found=1; break
        fi
      done
      (( found )) || missing+=("$d0/${OPRE[$f0]}-$z-of-${OTOT[$f0]}.gguf")
    done
    if (( ${#missing[@]} > 0 )); then
      printf 'model-install: incomplete split set for %s; missing from the listing:\n' "${UP[$f0]}" >&2
      local mm
      for mm in "${missing[@]}"; do printf '  %s\n' "$mm" >&2; done
      return 3
    fi
    for j in "${!UP[@]}"; do
      if [[ -n "${SP[$j]}" && "${SP[$j]}" == "${SP[$f0]}" && "${ST[$j]}" == "${ST[$f0]}" ]]; then
        di="${UP[$j]%/*}"; [[ "$di" == "${UP[$j]}" ]] && di=""
        [[ "$di" == "$d0" ]] && emit "$j"
      fi
    done
    return 0
  }
  local rc=0
  # 1) exact filename
  if [[ "$tag_l" == *.gguf ]]; then
    local -a hits=()
    for i in "${!UP[@]}"; do
      if [[ "${UP[$i]}",,, == "$tag_l" || "${LB[$i]}" == "$tag_l" ]]; then hits+=("$i"); fi
    done
    if (( ${#hits[@]} == 1 )); then
      emit_fam "${hits[0]}"; return $?
    fi
    if (( ${#hits[@]} > 1 )); then
      printf 'model-install: filename match for %s was %d file(s)\n' "$tag" "${#hits[@]}" >&2
      local h
      for h in "${hits[@]}"; do printf '  %s\n' "${UP[$h]}" >&2; done
      return 2
    fi
  fi
  # 2) folder match
  local -A fk=()
  local -a order=()
  for i in "${!UP[@]}"; do
    local f="${UP[$i]%/*}"; [[ "$f" == "${UP[$i]}" ]] && f=""
    local IFS=/
    local comp
    for comp in $f; do
      if [[ "${comp,,}" == "$tag_l" ]]; then
        local key
        if [[ -n "${SP[$i]}" ]]; then key="split:${SP[$i]}:${ST[$i]}"; else key="solo:${UP[$i]}"; fi
        if [[ -z "${fk[$key]:-}" ]]; then fk[$key]=1; order+=("$i"); fi
        break
      fi
    done
    IFS=$' \t\n'
  done
  if (( ${#order[@]} > 0 )); then
    local o
    local emitted=0
    for o in "${order[@]}"; do
      rc=0
      emit_fam "$o" || rc=$?
      if (( rc != 0 )); then return "$rc"; fi
      emitted=1
    done
    if (( emitted == 0 )); then emit_fam "${order[0]}"; fi
    return 0
  fi
  # 3) exact_name
  local -A en=()
  local -a eno=()
  for i in "${!UP[@]}"; do
    local ok=0
    if [[ "${LB[$i]}" == "$tag_l.gguf" || "${LB[$i]}" == *-"$tag_l.gguf" ]]; then ok=1; fi
    if [[ -n "${SP[$i]}" && "${SP[$i]}" == *-"$tag_l" ]]; then ok=1; fi
    if (( ok )); then
      local key
      if [[ -n "${SP[$i]}" ]]; then key="split:${SP[$i]}:${ST[$i]}"; else key="solo:${UP[$i]}"; fi
      if [[ -z "${en[$key]:-}" ]]; then en[$key]=1; eno+=("$i"); fi
    fi
  done
  if (( ${#eno[@]} == 1 )); then
    emit_fam "${eno[0]}"; return $?
  fi
  if (( ${#eno[@]} > 1 )); then
    printf 'model-install: ambiguous quant %s\n' "$tag" >&2
    local e
    for e in "${eno[@]}"; do printf '  %s\n' "${UP[$e]}" >&2; done
    return 2
  fi
  # 4) loose
  local -A ls=()
  local -a lso=()
  for i in "${!UP[@]}"; do
    if [[ "${LB[$i]}" == *"$tag_l"* ]]; then
      local key
      if [[ -n "${SP[$i]}" ]]; then key="split:${SP[$i]}:${ST[$i]}"; else key="solo:${UP[$i]}"; fi
      if [[ -z "${ls[$key]:-}" ]]; then ls[$key]=1; lso+=("$i"); fi
    fi
  done
  if (( ${#lso[@]} == 1 )); then
    emit_fam "${lso[0]}"; return $?
  fi
  if (( ${#lso[@]} > 1 )); then
    printf 'model-install: ambiguous quant %s\n' "$tag" >&2
    local l
    for l in "${lso[@]}"; do printf '  %s\n' "${UP[$l]}" >&2; done
    return 2
  fi
  printf 'model-install: no GGUF matched %s\n' "$tag" >&2
  for u in "${!UP[@]}"; do printf '  %s\n' "${UP[$u]}" >&2; done
  return 2
}

# Drive the whole listing+selection path: fetch (or fixture) the tree JSON,
# parse it with awk (no python3), then pick the GGUF(s). Emits the selected
# TSV (path<TAB>size<TAB>oid) on stdout.
select_ggufs() {
  local tree="$1" tag="$2" tsv
  if ! tsv=$(parse_tree_json "$tree" 2>/dev/null) || [[ -z "$tsv" ]]; then
    die "could not parse the Hugging Face file list (${tree})"
  fi
  local rc=0
  pick_ggufs "$tag" <<<"$tsv" || rc=$?
  return "$rc"
}


file_size() {
  stat -c '%s' "$1"
}

sums_drop() {
  local sums="$1" rel="$2" tmp
  [[ -f "$sums" ]] || return 0
  tmp=$(mktemp)
  awk -v p="$rel" '{
    n = index($0, "  ")
    if (n == 0 || substr($0, n + 2) != p) print
  }' "$sums" >"$tmp"
  mv "$tmp" "$sums"
}

record_sum() {
  local dir="$1" rel="$2" hash sums
  sums="$dir/SHA256SUMS"
  hash=$(cd "$dir" && sha256sum -- "$rel")
  sums_drop "$sums" "$rel"
  printf '%s\n' "$hash" >>"$sums"
}

sum_ok() {
  local dir="$1" rel="$2" line
  [[ -f "$dir/SHA256SUMS" && -f "$dir/$rel" ]] || return 1
  line=$(awk -v p="$rel" '{
    n = index($0, "  ")
    if (n > 0 && substr($0, n + 2) == p) { print; exit }
  }' "$dir/SHA256SUMS")
  [[ -n "${line}" ]] || return 1
  printf '%s\n' "$line" | (cd "$dir" && sha256sum -c - >/dev/null)
}

sums_entry() {
  # Print the SHA256SUMS entry for $2, if any (no output otherwise).
  local dir="$1" rel="$2"
  [[ -f "$dir/SHA256SUMS" ]] || return 0
  awk -v p="$rel" '{
    n = index($0, "  ")
    if (n > 0 && substr($0, n + 2) == p) { print; exit }
  }' "$dir/SHA256SUMS"
}

sums_has() {
  local entry
  entry=$(sums_entry "$1" "$2")
  [[ -n "${entry}" ]]
}

download_one() {
  # Skip is gated on SHA256SUMS, not file size (spec L218-224). A file that
  # is recorded but no longer matches its hash is corrupt or truncated:
  # name it and stop (acceptance 9). A file that is not yet recorded is
  # verified against the upstream lfs.oid when one is available, otherwise
  # re-downloaded; a checksum is always recorded after success so the next
  # run can skip.
  local repo="$1" rel="$2" expect="$3" oid="${4:-}"
  local dir dest
  dir=$(repo_dir "$repo")
  dest="$dir/$rel"
  if [[ -f "$dest" ]]; then
    if sum_ok "$dir" "$rel"; then
      log "skip-download: $rel (verified by SHA256SUMS)"
      return 0
    fi
    if sums_has "$dir" "$rel"; then
      log "checksum: ${rel}: FAILED"
      die "local ${rel} failed its recorded SHA256 (corrupt or truncated). Delete ${rel} and its SHA256SUMS line, then re-run to re-download."
    fi
    if [[ -n "$oid" && "$oid" =~ ^[0-9a-fA-F]{64}$ ]]; then
      local h
      h=$(sha256sum -- "$dest" | awk '{print $1}')
      if [[ "$h" == "$oid" ]]; then
        if [[ "$DRY_RUN" -eq 0 ]]; then
          record_sum "$dir" "$rel"
        fi
        log "skip-download: $rel (verified against upstream lfs.oid)"
        return 0
      fi
      log "re-download: $rel (local copy does not match upstream lfs.oid)"
    fi
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "download: ${repo} ${rel} (${expect} bytes)"
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  local fixture_download=1
  [[ -z "${MODEL_INSTALL_FIXTURE_DIR:-}" ]] && fixture_download=0
  [[ -n "${MODEL_INSTALL_FORCE_REAL_DOWNLOAD:-}" ]] && fixture_download=0
  if (( fixture_download )); then
    : >"$dest"
    [[ "$expect" -gt 0 ]] && truncate -s "$expect" "$dest"
  else
    _download_real "$repo" "$rel" "$expect" "$dir" "$dest" "$oid"
  fi
  if [[ "$expect" -gt 0 && "$(file_size "$dest")" -ne "$expect" ]]; then
    die "size of ${rel} is $(file_size "$dest"), expected ${expect}"
  fi
  record_sum "$dir" "$rel"
}

# Real (non-fixture) download: to <dest>.part via `curl -C -` (or `wget -c`),
# then verify against the upstream SHA256 (lfs.oid) before renaming to the
# final path. A failed download keeps the .part for resume; a checksum mismatch
# deletes the bad file and stops, naming which file failed.
_download_real() {
  local repo="$1" rel="$2" expect="$3" dir="$4" dest="$5" oid="${6:-}"
  local url="https://huggingface.co/${repo}/resolve/main/${rel}"
  local part="$dest.part"
  if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    download_hint
    die "curl or wget is required to download ${rel}"
  fi
  local rc=0
  if command -v curl >/dev/null 2>&1; then
    curl -fL -C - "$url" -o "$part" || rc=$?
  else
    wget -c -O "$part" "$url" || rc=$?
  fi
  if (( rc != 0 )); then
    if [[ -f "$part" ]]; then
      die "download of ${rel} stopped (partial kept as ${part##*/}); re-run to resume"
    fi
    die "download of ${rel} failed"
  fi
  if [[ -n "$oid" && "$oid" =~ ^[0-9a-fA-F]{64}$ ]]; then
    local h
    h=$(sha256sum -- "$part" | awk '{print $1}')
    if [[ "$h" != "$oid" ]]; then
      rm -f "$part"
      die "checksum of ${rel} is ${h}, upstream lfs.oid is ${oid}; ${rel} was deleted"
    fi
  fi
  mv -f "$part" "$dest"
}

copy_sidecars() {
  local repo="$1" dir="$2" name
  [[ "$DRY_RUN" -eq 1 ]] && return 0
  [[ -n "${MODEL_INSTALL_FIXTURE_DIR:-}" ]] && return 0
  for name in README.md LICENSE LICENSE.md; do
    if [[ -f "$dir/$name" ]]; then
      continue
    fi
    fetch_to "https://huggingface.co/${repo}/resolve/main/${name}" "$dir/$name" >/dev/null 2>&1 || true
  done
}

resolve_files() {
  local repo="$1" tag="$2" work
  work=$(mktemp -d)
  fetch_json "https://huggingface.co/api/models/${repo}/tree/main?recursive=1" "$work/tree.json"
  if ! select_ggufs "$work/tree.json" "$tag" >"$work/files.tsv"; then
    rm -rf "$work"
    die "could not match ${tag} in ${repo}"
  fi
  RESOLVED=$(cat "$work/files.tsv")
  rm -rf "$work"
}

merged_name_for() {
  # first shard basename -> combined name
  printf '%s\n' "$1" | sed -E 's/-00001-of-[0-9]{5}\.gguf$/.gguf/'
}

write_modelfile() {
  local dir="$1" rel="$2" ready="$3" name="$4" blob="$5"
  local mf r p
  mf="$dir/Modelfile"
  r="$RENDERER"
  p="$PARSER"
  if [[ "$RENDERER_SET" -eq 0 && "$PARSER_SET" -eq 0 ]] && is_qwen4 "$blob"; then
    r="qwen4"
    p="qwen4"
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ "$ready" -eq 1 ]]; then
      log "modelfile: ${mf} FROM ./${rel}"
    else
      log "modelfile: ${mf} FROM commented until shards are merged"
    fi
    if [[ -n "$PROFILE" ]]; then
      log "modelfile: profile preset: ${PROFILE} (PARAMETER num_ctx ${NUM_CTX})"
    fi
    return 0
  fi
  {
    printf '# ollama name: %s\n' "$name"
    if [[ "$ready" -eq 0 ]]; then
      printf '# Split GGUF. Merge the shards, then uncomment FROM:\n'
      printf '#   llama-gguf-split --merge <first-shard> %s\n' "$rel"
      printf '# FROM ./%s\n' "$rel"
    else
      printf 'FROM ./%s\n' "$rel"
    fi
    # Profile preset line (spec table): headless and gui both pin num_ctx 65536;
    # --num-ctx overrides the preset value. The comment records which preset wrote it.
    printf 'PARAMETER num_ctx %s\n' "$NUM_CTX"
    case "$PROFILE" in
      headless)
        printf '# profile: headless\n'
        ;;
      gui)
        printf '# profile: gui\n'
        printf '# shares memory with the desktop\n'
        ;;
    esac
    if [[ -n "$r" ]]; then
      printf 'RENDERER %s\n' "$r"
    fi
    if [[ -n "$p" ]]; then
      printf 'PARSER %s\n' "$p"
    fi
  } >"$mf"
  log "modelfile: $mf"
}

do_merge() {
  # sets MERGED_REL (path relative to repo dir) and MERGE_READY=1 when the file exists
  local dir="$1"
  local -a paths=("$@")
  unset 'paths[0]'
  local count=0 p first base out_rel out
  for p in "${paths[@]}"; do
    count=$((count + 1))
  done
  first=""
  for p in "${paths[@]}"; do
    if [[ "$(basename "$p")" =~ -00001-of-[0-9]{5}\.gguf$ ]]; then
      first="$p"
    fi
  done
  if [[ -z "$first" && "$count" -eq 1 ]]; then
    MERGED_REL="${paths[1]}"
    MERGE_READY=1
    log "runnable: ${dir}/${MERGED_REL}"
    return 0
  fi
  [[ -n "$first" ]] || die "split set has no -00001-of- shard"
  base=$(basename "$first")
  out_rel="$(dirname "$first")/$(merged_name_for "$base")"
  out_rel="${out_rel#./}"
  MERGED_REL="$out_rel"
  out="$dir/$out_rel"
  if [[ -f "$out" ]]; then
    # An existing merged file is never re-merged (spec L223).
    if sum_ok "$dir" "$out_rel"; then
      log "skip-merge: $out_rel (verified by SHA256SUMS)"
      MERGE_READY=1
      return 0
    fi
    if sums_has "$dir" "$out_rel"; then
      log "checksum: ${out_rel}: FAILED"
      die "merged file ${out_rel} failed its recorded SHA256 (corrupt or truncated). Delete it (the shards remain), then re-run to merge."
    fi
    log "skip-merge: $out_rel (existing file kept; checksum recorded)"
    if [[ "$DRY_RUN" -eq 0 ]]; then
      record_sum "$dir" "$out_rel"
    fi
    MERGE_READY=1
    return 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if command -v llama-gguf-split >/dev/null 2>&1; then
      log "merge: $out_rel"
      MERGE_READY=1
    else
      log "merge: skipped, llama-gguf-split is not on PATH"
      MERGE_READY=0
    fi
    return 0
  fi
  if ! command -v llama-gguf-split >/dev/null 2>&1; then
    MERGE_READY=0
    return 0
  fi
  # Error table "insufficient disk space": the merge output lands next to
  # the shards and is roughly their sum — check before it is written.
  local mb sp shard_bytes=0
  for sp in "${paths[@]}"; do
    if [[ -f "$dir/$sp" ]]; then
      mb=$(stat -c '%s' "$dir/$sp")
      shard_bytes=$((shard_bytes + mb))
    fi
  done
  if (( shard_bytes > 0 )); then
    check_disk_space "$dir" "$shard_bytes"
  fi
  mkdir -p "$(dirname "$out")"
  log "merge: $out_rel"
  llama-gguf-split --merge "$dir/$first" "$out"
  [[ -s "$out" ]] || die "llama-gguf-split did not write $out"
  record_sum "$dir" "$out_rel"
  MERGE_READY=1
  if [[ "$DELETE_SHARDS" -eq 1 ]]; then
    log "warning: deleting published shards. The folder will no longer match the upstream files."
    for p in "${paths[@]}"; do
      rm -f "$dir/$p"
      sums_drop "$dir/SHA256SUMS" "$p"
    done
  fi
}

modelfile_mentions_tag() {
  # Guard: only treat a local archive as this ref's when its Modelfile
  # mentions the ref tag (case-insensitive). Otherwise the folder holds a
  # different quant and must not be used for this ref.
  local dir="$1" tag="$2"
  [[ -n "$tag" ]] || return 0
  grep -q -i -F -- "$tag" "$dir/Modelfile"
}

build_resolved_from_sums() {
  # Rebuild the resolved TSV (path<TAB>size<TAB>oid) from SHA256SUMS for
  # GGUF entries (shards and merged file). Sizes come from the local
  # files; the hash is the recorded entry. No network.
  local dir="$1" line rel
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rel="${line#*  }"
    case "$rel" in
      *.gguf) ;;
      *) continue ;;
    esac
    [[ -f "$dir/$rel" ]] || continue
    printf '%s\t%s\t%s\n' "$rel" "$(stat -c '%s' "$dir/$rel")" "${line%%  *}"
  done <"$dir/SHA256SUMS"
}

check_disk_space() { # dir needed_bytes
  # Error table "insufficient disk space": stop BEFORE the download or
  # merge, naming the archive folder and both numbers (v1). ~10% headroom
  # over the counted bytes for temp files and the merge output.
  local dir="$1" probe="$1" needed_bytes="$2" needed_kb avail_kb
  while [[ ! -e "$probe" && "$probe" != "/" ]]; do
    probe=$(dirname "$probe")
  done
  needed_kb=$(( (needed_bytes / 1024 + 1) * 11 / 10 ))
  avail_kb=$(df --output=avail -k -- "$probe" 2>/dev/null | tail -n 1 | tr -d '[:space:]' || true)
  # Free space unreadable (no df, exotic fs): do not block the download.
  [[ "$avail_kb" =~ ^[0-9]+$ ]] || return 0
  if (( avail_kb < needed_kb )); then
    die "not enough disk space in ${dir}: the model needs about $(awk -v k="$needed_kb" 'BEGIN { printf "%.1f", k / 1048576 }') GiB of free space, only $(awk -v k="$avail_kb" 'BEGIN { printf "%.1f", k / 1048576 }') GiB is free. Pick a smaller quant or free up space, then re-run."
  fi
}

store_ref() {
  # download + checksum + sidecar + merge attempt + Modelfile
  # sets MODEL_NAME, MODEL_DIR, MERGE_READY, MERGED_REL, TOTAL_BYTES
  local ref="$1" repo tag dir path size total files shard_bytes
  parse_ref "$ref"
  repo="$REF_REPO"
  tag="$REF_TAG"
  if [[ -n "$NAME" ]]; then
    MODEL_NAME="$NAME"
  else
    MODEL_NAME=$(default_name "$repo" "$tag")
  fi
  dir=$(repo_dir "$repo")
  MODEL_DIR="$dir"
  # Idempotency (spec L218-224): if the local archive carries checksums,
  # passes sha256sum -c, and its Modelfile is for this ref, use no network
  # at all — no listing, no download, no sidecar fetch. A local file that
  # fails its recorded hash is corrupt or truncated: name it and stop
  # (acceptance 9).
  local offline=0 check_out check_rc
  if [[ -d "$dir" && -f "$dir/SHA256SUMS" && -s "$dir/SHA256SUMS" && -f "$dir/Modelfile" ]]; then
    check_rc=0
    check_out=$(cd "$dir" && sha256sum -c -- SHA256SUMS 2>&1) || check_rc=$?
    if (( check_rc != 0 )); then
      local l
      while IFS= read -r l; do
        [[ -n "$l" ]] && log "checksum: $l"
      done <<<"$check_out"
      die "local archive failed SHA256SUMS (the line above is corrupt or truncated). Delete that file and its SHA256SUMS line, then re-run to re-download it."
    fi
    if modelfile_mentions_tag "$dir" "$tag"; then
      offline=1
      RESOLVED=$(build_resolved_from_sums "$dir")
      log "offline: local archive passed SHA256SUMS — no network calls (no listing, no download)"
    fi
  fi
  if (( offline == 0 )); then
    resolve_files "$repo" "$tag"
  fi
  files="$RESOLVED"
  total=0
  shard_bytes=0
  while IFS=$'\t' read -r path size oid; do
    [[ -n "$path" ]] || continue
    total=$((total + size))
    # Split-set shards (…-NNNNN-of-MMMM.gguf): the merge output will
    # roughly equal their sum, so count that against free space too.
    if [[ "$(basename "$path")" =~ -of-[0-9]{5}\.gguf$ ]]; then
      shard_bytes=$((shard_bytes + size))
    fi
  done <<<"$files"
  # Error table "insufficient disk space": count the full download (plus
  # the merge output for split sets) against free space BEFORE any
  # download starts. ~10% headroom for temp files.
  if [[ "$DRY_RUN" -eq 0 ]] && (( total > 0 )); then
    check_disk_space "$dir" $(( total + shard_bytes ))
  fi
  while IFS=$'\t' read -r path size oid; do
    [[ -n "$path" ]] || continue
    log "resolve: ${path} ${size}${oid:+ sha256 ${oid}}"
    download_one "$repo" "$path" "$size" "${oid:-}"
  done <<<"$files"
  TOTAL_BYTES="$total"
  if [[ "$DRY_RUN" -eq 0 ]]; then
    mkdir -p "$dir"
    if (( offline == 0 )); then
      copy_sidecars "$repo" "$dir"
    fi
  else
    log "archive-dir: $dir"
  fi
  local -a paths=()
  while IFS=$'\t' read -r path size; do
    [[ -n "$path" ]] || continue
    paths+=("$path")
  done <<<"$files"
  # shellcheck disable=SC2068
  do_merge "$dir" ${paths[@]+"${paths[@]}"}
  write_modelfile "$dir" "$MERGED_REL" "$MERGE_READY" "$MODEL_NAME" "${repo}:${tag}"
}

create_model() {
  local name="$1" dir="$2" blob="$3"
  if [[ "$MERGE_READY" -ne 1 ]]; then
    split_hint
    die "archived the shards and wrote a Modelfile comment. Merge them, then: ollama create ${name} -f Modelfile"
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "ollama-create: ${name}"
    log "ollama-run: ollama run ${name}"
    if [[ "$TEST" -eq 1 ]]; then
      log "metrics test: would run (dry-run — nothing written)"
    fi
    return 0
  fi
  if ! command -v ollama >/dev/null 2>&1; then
    die "ollama is not on PATH. The archive is at ${dir}. From that folder: ollama create ${name} -f Modelfile"
  fi
  log "ollama-create: ${name}"
  (cd "$dir" && ollama create "$name" -f Modelfile)
  log "ollama-run: ollama run ${name}"
  next_checks "$blob"
  # --test runs only after `ollama create` succeeds (spec "Metrics test").
  if [[ "$TEST" -eq 1 ]]; then
    metrics_test "$name" "$dir"
  fi
}

cmd_archive() {
  local ref
  [[ ${#REFS[@]} -eq 1 ]] || die "archive takes one ref"
  validate_test
  ref="${REFS[0]}"
  store_ref "$ref"
  log "archived: ${MODEL_DIR}"
  log "share the folder as-is. A recipient runs: sha256sum -c SHA256SUMS"
  if [[ "$MERGE_READY" -eq 1 ]]; then
    log "from that folder: ollama create ${MODEL_NAME} -f Modelfile"
  else
    split_hint
    log "Modelfile notes the merge. After merging, ollama create ${MODEL_NAME} -f Modelfile"
  fi
}

cmd_pull() {
  local ref
  [[ ${#REFS[@]} -eq 1 ]] || die "pull takes one ref"
  [[ -z "$NAME" || ${#REFS[@]} -eq 1 ]] || die "--name applies to one ref"
  ref="${REFS[0]}"
  warn_qwen4 "$ref"
  store_ref "$ref"
  warn_fit "$TOTAL_BYTES"
  create_model "$MODEL_NAME" "$MODEL_DIR" "$ref"
}

cmd_load() {
  local target dir name blob line
  [[ ${#REFS[@]} -eq 1 ]] || die "load takes one archive directory or ref"
  target="${REFS[0]}"
  if [[ -d "$target" ]]; then
    dir=$(cd "$target" && pwd)
  else
    parse_ref "$target"
    dir=$(repo_dir "$REF_REPO")
    [[ -d "$dir" ]] || die "no archive at ${dir}"
  fi
  [[ -f "$dir/Modelfile" ]] || die "no Modelfile in ${dir} — that folder is not an archive folder (run pull or archive first)"
  # Warn (do not stop) if the model file does not even carry GGUF magic
  # bytes: a file with no GGUF metadata cannot be loaded by ollama.
  local mfile magic
  mfile=$(sed -n 's/^FROM \.\/\?//p' "$dir/Modelfile" | head -n 1)
  if [[ -n "$mfile" && -f "$dir/$mfile" ]]; then
    [[ -s "$dir/$mfile" ]] || die "model file ${mfile} is empty; re-run to re-merge or re-download it"
    magic=$(head -c 4 -- "$dir/$mfile" 2>/dev/null | tr -d '\000') || magic=""
    if [[ -n "$magic" && "$magic" != "GGUF" ]]; then
      log "warning: ${mfile} does not start with the GGUF magic bytes; without GGUF metadata, ollama load will fail"
    fi
  fi
  if [[ -n "$NAME" ]]; then
    name="$NAME"
  else
    line=$(awk -F': ' '$1 == "# ollama name" { print $2; exit }' "$dir/Modelfile")
    # The comment is "# ollama name: foo". awk -F': ' splits off the value.
    name=$(sed -n 's/^# ollama name: //p' "$dir/Modelfile" | head -n 1)
  fi
  [[ -n "$name" ]] || die "pass --name (the Modelfile has no ollama name comment)"
  blob=$(cat "$dir/Modelfile")
  warn_qwen4 "$blob"
  # If load carries --profile / --num-ctx / --renderer / --parser, the Modelfile
  # is rewritten; preserve the recorded preset when this invocation has no
  # --profile, so the provenance comment survives override rewrites.
  if [[ -n "$PROFILE" || "$NUM_CTX_SET" -eq 1 || "$RENDERER_SET" -eq 1 || "$PARSER_SET" -eq 1 ]]; then
    local existing
    if [[ -z "$PROFILE" ]]; then
      existing=$(sed -n 's/^# profile: //p' "$dir/Modelfile" | head -n 1)
      case "$existing" in
        headless|gui) PROFILE="$existing" ;;
      esac
    fi
  fi
  if grep -q '^# FROM \./' "$dir/Modelfile"; then
    local first rel
    first=$(find "$dir" -name '*-00001-of-*.gguf' -printf '%P\n' | head -n 1)
    [[ -n "$first" ]] || die "Modelfile is waiting on a merge, and no -00001-of- shard is in ${dir}"
    rel="$(dirname "$first")/$(merged_name_for "$(basename "$first")")"
    rel="${rel#./}"
    if [[ ! -s "$dir/$rel" ]]; then
      if [[ "$DRY_RUN" -eq 1 ]]; then
        log "merge: $rel"
      elif command -v llama-gguf-split >/dev/null 2>&1; then
        llama-gguf-split --merge "$dir/$first" "$dir/$rel"
        record_sum "$dir" "$rel"
      else
        split_hint
        die "cannot load until the shards are merged"
      fi
    fi
    MERGE_READY=1
    write_modelfile "$dir" "$rel" 1 "$name" "$blob"
  else
    # `load` may carry --profile / --num-ctx / --renderer / --parser: apply the
    # preset and overrides to the folder's Modelfile before creating the model
    # (spec: the profile writes its preset lines into the generated Modelfile).
    if [[ -n "$PROFILE" || "$NUM_CTX_SET" -eq 1 || "$RENDERER_SET" -eq 1 || "$PARSER_SET" -eq 1 ]]; then
      local rel
      rel=$(sed -n 's/^FROM \.\/\?//p' "$dir/Modelfile" | head -n 1)
      [[ -n "$rel" ]] || die "cannot rewrite the Modelfile: no live FROM line in ${dir}/Modelfile"
      write_modelfile "$dir" "$rel" 1 "$name" "$blob"
    fi
  fi
  if [[ -f "$dir/Modelfile" ]]; then
    rel=$(sed -n 's/^FROM \.\///p' "$dir/Modelfile" | head -n 1)
    if [[ -n "$rel" && -f "$dir/$rel" ]]; then
      warn_fit "$(file_size "$dir/$rel")"
    fi
  fi
  MERGE_READY=1
  create_model "$name" "$dir" "$blob"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --version) printf 'model-install %s\n' "$VERSION"; exit 0 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --profile)
      [[ $# -ge 2 ]] || die "--profile needs a value (headless | gui)"
      PROFILE="$2"; shift 2 ;;
    --test) TEST=1; shift ;;
    --note)
      [[ $# -ge 2 ]] || die "--note needs a value"
      NOTE="$2"; shift 2 ;;
    --delete-shards) DELETE_SHARDS=1; shift ;;
    --name)
      [[ $# -ge 2 ]] || die "--name needs a value"
      NAME="$2"; shift 2 ;;
    --num-ctx)
      [[ $# -ge 2 ]] || die "--num-ctx needs a value"
      NUM_CTX="$2"; NUM_CTX_SET=1; shift 2 ;;
    --renderer)
      [[ $# -ge 2 ]] || die "--renderer needs a value"
      RENDERER="$2"; RENDERER_SET=1; shift 2 ;;
    --parser)
      [[ $# -ge 2 ]] || die "--parser needs a value"
      PARSER="$2"; PARSER_SET=1; shift 2 ;;
    --archive)
      [[ $# -ge 2 ]] || die "--archive needs a directory"
      ARCHIVE_ROOT=$(expand_path "$2"); shift 2 ;;
    pull|archive|load)
      [[ -z "$CMD" ]] || die "unexpected extra command: $1"
      CMD="$1"; shift ;;
    --) shift; REFS+=("$@"); break ;;
    -*) die "unknown option: $1" ;;
    *) REFS+=("$1"); shift ;;
  esac
done

[[ -n "$CMD" ]] || { usage; exit 1; }
[[ ${#REFS[@]} -gt 0 ]] || die "${CMD} needs a ref or path"
validate_options
ARCHIVE_ROOT=$(expand_path "$ARCHIVE_ROOT")

case "$CMD" in
  archive) cmd_archive ;;
  pull) cmd_pull ;;
  load) cmd_load ;;
esac
