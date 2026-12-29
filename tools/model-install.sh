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
# that already exists and passes SHA256SUMS is never re-merged. A partial
# merge is deleted. The tool never runs `ollama pull`.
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

VERSION="1.8.0"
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
PRUNE=0
FORCE=0
WAIT_IDLE=0
SMOKE=0
PARAMS=()
GGUF_SPLIT=""
PRUNE_LIST=()
MERGE_PID=""
MERGE_TMP_OUT=""
SWAP_FAIL=""
SWAP_MIB=0
MODEL_DIR_FOR_SMOKE=""
REF_TAG=""
REF_REPO=""
CMD=""
REFS=()
FIT_BYTES=$((13 * 1024 * 1024 * 1024))
# Set while a merge is holding a temp swap file or a stopped ollama service.
MERGE_SWAP_FILE=""
MERGE_OLLAMA_RESTART=0
MERGE_OLLAMA_USER_UNIT=0

usage() {
  cat <<'EOF'
model-install — archive a Hugging Face GGUF and load it into Ollama.

Kryptos engine: when base `kryptos` (https://github.com/BuboTheWise/Kryptos) is on
PATH, pull and archive hand the download, SHA256SUMS and Modelfile steps to
`kryptos install-gguf`; the Pithos checks, ollama create, --test, --smoke-test
and --prune-shards stay here. Without kryptos the built-in implementation runs
and prints an install hint. MODEL_INSTALL_ENGINE=builtin|kryptos|auto (default auto).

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
  --name <name>       Ollama model name (default: repo without -GGUF, then the
                      quant, lowercased, e.g. qwen4-35b-a3b:ud-iq2_xs, so it
                      never collides with an Ollama library tag)
  --num-ctx <n>       PARAMETER num_ctx (default 65536); overrides --profile
  --profile <p>       headless | gui — pull and load only; writes that
                      profile's preset lines into the Modelfile
  --test              pull and load only; run the built-in metrics test after
                      ollama create and write results/<date>-<profile>.md
  --note <text>       Short label recorded by --test. No path, hostname, or
                      username (no / or @)
  --renderer <name>   Override the Modelfile RENDERER line
  --parser <name>     Override the Modelfile PARSER line
  --param key=value   Extra Modelfile PARAMETER (repeatable). Replaces a family
                      default with the same key; key= (empty) drops a default.
                      Example: --param draft_num_predict=2
  --force             Replace an existing Ollama model built from other blobs,
                      and continue even when the server looks busy
  --wait <seconds>    When the server is busy, poll until idle for this long
                      before giving up (default 0: stop at once)
  --smoke-test        pull and load only, when idle: one short prompt with
                      --verbose; report eval rate, offloaded layers, CPU_Mapped
                      buffers, the scheduler predicted-memory line, any OOM.
                      Fails unless every layer is on the GPU and no OOM
  --prune-shards      After a verified merge and a successful create, delete
                      this quant's downloaded shards (saves 12-24 GB). Nothing
                      is ever deleted without this flag
  --gguf-split <path> llama-gguf-split to use (or $LLAMA_GGUF_SPLIT). Default:
                      PATH, then /usr/bin, /usr/local/bin, /opt/llama.cpp/bin
  --archive <dir>     Archive root. Precedence: --archive > $PITHOS_MODEL_ARCHIVE
                      > ~/models/archive
  --dry-run           Print the plan and write nothing
  -h, --help
  --version           Print the version

Busy box:
  Before ollama create, a model load (--test, --smoke-test) or stopping
  ollama, the tool checks for active work: open connections to the ollama
  port (ss), API requests in the last 120 s (journalctl -u ollama, for
  example /v1/chat/completions), and GPU load. `ollama ps` and /api/ps are
  shown for information only. Busy: stop (or --wait / --force). Downloads
  and merges never touch ollama. A merge that needs more memory adds a
  temporary swap file (btrfs: btrfs filesystem mkswapfile) and removes it
  afterwards, also on failure or Ctrl-C. Ollama is stopped only when swap
  cannot be added and the box is idle, and it is always started again.

Modelfile:
  Qwen4: RENDERER qwen4, PARSER qwen4, num_ctx 65536, temperature 1.0,
  top_p 0.95, top_k 20, min_p 0.01, presence_penalty 1.5. Also written as
  Modelfile.<quant> so several quants can live in one repo folder.

Dependencies:
  bash (4+), awk (any POSIX awk), curl or wget, sha256sum — required
  ollama — pull and load only (Qwen4 needs >= 0.40.21)
  llama-gguf-split — split quants only (merge shards; CachyOS/Arch package
                     llama.cpp puts it at /usr/bin/llama-gguf-split)
  sudo — only for a temporary swap file or stopping ollama during a merge
  ss, journalctl — busy checks (optional; without any signal, use --force)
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
model-install: `llama-gguf-split` was not found (PATH, /usr/bin, /usr/local/bin,
/opt/llama.cpp/bin). Point to it with --gguf-split <path> or LLAMA_GGUF_SPLIT.
On CachyOS/Arch: sudo pacman -S llama.cpp   (installs /usr/bin/llama-gguf-split)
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
  base="${base%-GGUF}"; base="${base%-gguf}"
  stem="${tag##*/}"
  stem="${stem%.gguf}"
  stem="${stem%.GGUF}"
  # An exact file name repeats the repo stem: keep only the quant part.
  local bl sl
  bl=$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]'); sl=$(printf '%s' "$stem" | tr '[:upper:]' '[:lower:]')
  [[ "$sl" == "$bl"-* ]] && stem="${stem:$(( ${#base} + 1 ))}"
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
  # POSIX awk only (mawk, busybox, gawk): match() + substr, no capture arrays.
  awk '
    function grab(str, re) { if (match(str, re)) return substr(str, RSTART, RLENGTH); return "" }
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
        path = grab(o, "\"path\"[ \t\r\n]*:[ \t\r\n]*\"[^\"\\\\]*\"")
        sub(/^"path"[ \t\r\n]*:[ \t\r\n]*"/, "", path); sub(/"$/, "", path)
        l = grab(o, "\"lfs\"[ \t\r\n]*:[ \t\r\n]*[{][^}]*")
        oid = grab(l, "\"oid\"[ \t\r\n]*:[ \t\r\n]*\"[0-9a-fA-F]+\"")
        if (oid == "") oid = grab(o, "\"oid\"[ \t\r\n]*:[ \t\r\n]*\"[0-9a-fA-F]+\"")
        sub(/^"oid"[ \t\r\n]*:[ \t\r\n]*"/, "", oid); sub(/"$/, "", oid)
        size = grab(o, "\"size\"[ \t\r\n]*:[ \t\r\n]*[0-9]+")
        sub(/^"size"[ \t\r\n]*:[ \t\r\n]*/, "", size)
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
      if [[ "${UP[$i],,}" == "$tag_l" || "${LB[$i]}" == "$tag_l" ]]; then hits+=("$i"); fi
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

declare -A VERIFIED=()
sum_ok() {
  local dir="$1" rel="$2" line key
  [[ -f "$dir/SHA256SUMS" && -f "$dir/$rel" ]] || return 1
  # Hash a 20 GB file once per run, not three times.
  key="$(stat -c '%s:%Y' -- "$dir/$rel"):$(sums_entry "$dir" "$rel")"
  [[ "${VERIFIED["$dir/$rel"]:-}" == "$key" ]] && return 0
  if sum_ok_hash "$dir" "$rel"; then
    VERIFIED["$dir/$rel"]="$key"
    return 0
  fi
  return 1
}
sum_ok_hash() {
  local dir="$1" rel="$2" line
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
    local pl
    while IFS= read -r pl; do [[ -n "$pl" ]] && log "modelfile: ${pl}"; done < <(modelfile_params "$blob")
    return 0
  fi
  {
    printf '# ollama name: %s\n' "$name"
    if [[ -n "${REF_REPO:-}" && -n "${REF_TAG:-}" ]]; then
      printf '# source: hf.co/%s:%s\n' "$REF_REPO" "$REF_TAG"
    fi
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
    modelfile_params "$blob"
  } >"$mf"
  log "modelfile: $mf"
  if [[ -n "${REF_TAG:-}" ]]; then
    cp -f -- "$mf" "$dir/Modelfile.$(tag_slug "${REF_TAG##*/}")"
  fi
}

run_privileged() {
  if [[ -n "${MODEL_INSTALL_SUDO_CMD:-}" ]]; then
    # shellcheck disable=SC2086
    $MODEL_INSTALL_SUDO_CMD "$@"
    return
  fi
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
    return
  fi
  if sudo -n true 2>/dev/null; then
    sudo -n "$@"
    return
  fi
  # Interactive terminal: let sudo ask for the password once.
  if [[ -t 0 && -t 2 ]]; then
    sudo "$@"
    return
  fi
  return 1
}

merge_release() {
  # Idempotent. Drop the temp swap and bring ollama back if this run stopped it.
  if [[ -n "$MERGE_SWAP_FILE" ]]; then
    local swap="$MERGE_SWAP_FILE"
    MERGE_SWAP_FILE=""
    run_privileged swapoff "$swap" >/dev/null 2>&1 || true
    run_privileged rm -f -- "$swap" >/dev/null 2>&1 || true
  fi
  if [[ "$MERGE_OLLAMA_RESTART" -eq 1 ]]; then
    MERGE_OLLAMA_RESTART=0
    if [[ "$MERGE_OLLAMA_USER_UNIT" -eq 1 ]]; then
      systemctl --user start ollama >/dev/null 2>&1 || true
    else
      run_privileged systemctl start ollama >/dev/null 2>&1 || true
    fi
  fi
}

merge_cleanup_trap() {
  local st=$? sig="${1:-EXIT}"
  trap - EXIT INT TERM
  if [[ -n "$MERGE_PID" ]]; then
    kill "$MERGE_PID" 2>/dev/null || true
    wait "$MERGE_PID" 2>/dev/null || true
    MERGE_PID=""
  fi
  if [[ -n "$MERGE_TMP_OUT" ]]; then
    rm -f -- "$MERGE_TMP_OUT"
    printf 'model-install: cleanup: removed the unfinished merge %s\n' "$MERGE_TMP_OUT" >&2
    MERGE_TMP_OUT=""
  fi
  merge_release
  case "$sig" in
    INT) exit 130 ;;
    TERM) exit 143 ;;
  esac
  exit "$st"
}

mem_available_bytes() {
  # MemAvailable plus real disk swap. zram is RAM, so it does not count.
  if [[ -n "${MODEL_INSTALL_MEM_AVAILABLE_BYTES:-}" ]]; then
    printf '%s\n' "$MODEL_INSTALL_MEM_AVAILABLE_BYTES"
    return 0
  fi
  local kb=0 name _typ size _rest
  kb=$(awk '/^MemAvailable:/ { print $2; exit }' /proc/meminfo 2>/dev/null || true)
  [[ "$kb" =~ ^[0-9]+$ ]] || kb=0
  if [[ -r /proc/swaps ]]; then
    while read -r name _typ size _rest; do
      [[ "$name" == "Filename" ]] && continue
      [[ "$name" == *zram* ]] && continue
      [[ "$size" =~ ^[0-9]+$ ]] || continue
      kb=$((kb + size))
    done < /proc/swaps
  fi
  printf '%s\n' $((kb * 1024))
}

# Largest tensor in one GGUF, from the header. Prints bytes on stdout.
# Unknown types or a truncated header return non-zero so the caller can
# fall back to the shard's file size (never a too-small guess).
gguf_largest_tensor() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  local bytes rc=0
  set +e
  set +o pipefail
  bytes=$(od -An -tu1 -v -- "$file" | awk '
function absorb(   i, k) {
  k = split($0, raw, /[[:space:]]+/)
  for (i = 1; i <= k; i++) if (raw[i] != "") b[++n] = raw[i] + 0
}
function nb() {
  if (!primed) { primed = 1; absorb() }
  while (bi > n) {
    if (getline <= 0) return -1
    absorb()
  }
  return b[bi++]
}
function u32(   i, x, s) {
  x = 0; s = 1
  for (i = 0; i < 4; i++) { v = nb(); if (v < 0) return -1; x += v * s; s *= 256 }
  return x
}
function u64(   lo, hi) {
  lo = u32(); hi = u32(); if (lo < 0 || hi < 0) return -1
  return lo + hi * 4294967296
}
function skip_n(k,   i) { for (i = 0; i < k; i++) if (nb() < 0) return 0; return 1 }
function skip_string(   len) { len = u64(); if (len < 0) return 0; return skip_n(len) }
function skip_value(t,   st, cnt, i) {
  if (t == 8) return skip_string()
  if (t == 9) {
    st = u32(); cnt = u64(); if (st < 0 || cnt < 0) return 0
    for (i = 0; i < cnt; i++) if (!skip_value(st)) return 0
    return 1
  }
  if (t == 0 || t == 1 || t == 7) return skip_n(1)
  if (t == 2 || t == 3) return skip_n(2)
  if (t == 4 || t == 5 || t == 6) return skip_n(4)
  if (t == 10 || t == 11 || t == 12) return skip_n(8)
  return 0
}
function type_bytes(id, n_elems,   ts, bl, blocks) {
  ts = -1; bl = 1
  if (id == 0) { ts = 4; bl = 1 }
  else if (id == 1 || id == 30) { ts = 2; bl = 1 }
  else if (id == 2 || id == 20) { ts = 18; bl = 32 }
  else if (id == 3) { ts = 20; bl = 32 }
  else if (id == 6) { ts = 22; bl = 32 }
  else if (id == 7) { ts = 24; bl = 32 }
  else if (id == 8) { ts = 34; bl = 32 }
  else if (id == 9) { ts = 36; bl = 32 }
  else if (id == 10) { ts = 84; bl = 256 }
  else if (id == 11) { ts = 110; bl = 256 }
  else if (id == 12) { ts = 144; bl = 256 }
  else if (id == 13) { ts = 176; bl = 256 }
  else if (id == 14) { ts = 210; bl = 256 }
  else if (id == 15) { ts = 292; bl = 256 }
  else if (id == 16) { ts = 66; bl = 256 }
  else if (id == 17) { ts = 74; bl = 256 }
  else if (id == 18) { ts = 98; bl = 256 }
  else if (id == 19) { ts = 50; bl = 256 }
  else if (id == 24) { ts = 1; bl = 1 }
  else if (id == 25) { ts = 2; bl = 1 }
  else if (id == 26) { ts = 4; bl = 1 }
  else if (id == 27 || id == 28) { ts = 8; bl = 1 }
  else return -1
  if (n_elems <= 0) return 0
  blocks = int((n_elems + bl - 1) / bl)
  return blocks * ts
}
BEGIN { bi = 1; n = 0; primed = 0; maxb = -1 }
{
  if (!done) {
    done = 1
    magic = sprintf("%c%c%c%c", nb(), nb(), nb(), nb())
    if (magic != "GGUF") exit 1
    ver = u32(); if (ver != 2 && ver != 3) exit 1
    nt = u64(); nkv = u64()
    if (nt < 0 || nkv < 0) exit 1
    for (k = 0; k < nkv; k++) {
      if (!skip_string()) exit 1
      vt = u32(); if (vt < 0) exit 1
      if (!skip_value(vt)) exit 1
    }
    for (t = 0; t < nt; t++) {
      if (!skip_string()) exit 1
      nd = u32(); if (nd < 0 || nd > 8) exit 1
      ne = 1
      for (d = 0; d < nd; d++) {
        dim = u64(); if (dim < 0) exit 1
        ne = ne * dim
      }
      tid = u32(); if (u64() < 0) exit 1
      tb = type_bytes(tid, ne)
      if (tb < 0) exit 1
      if (tb > maxb) maxb = tb
    }
    if (maxb < 0) exit 1
    printf "%d\n", maxb
    exit 0
  }
}
') || rc=$?
  set -o pipefail
  set -e
  [[ "$rc" -eq 0 && "$bytes" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "$bytes"
}

merge_need_bytes() {
  # Largest tensor across the shards, or the largest shard if a header
  # cannot be read. One number on stdout. A failed parse never lowers the
  # number: the largest shard is the safe floor.
  local dir="$1"
  shift
  local p sz need=0 max_shard=0 one failed=0
  for p in "$@"; do
    [[ -f "$dir/$p" ]] || continue
    sz=$(stat -c '%s' "$dir/$p")
    (( sz > max_shard )) && max_shard=$sz
    one=$(gguf_largest_tensor "$dir/$p" 2>/dev/null || true)
    if [[ "$one" =~ ^[0-9]+$ ]]; then
      (( one > need )) && need=$one
    else
      failed=1
    fi
  done
  if (( failed || need == 0 )); then
    need=$max_shard
  fi
  printf '%s\n' "$need"
}

merge_hand_message() {
  local swap_mib="$1"
  cat >&2 <<EOF
model-install: the merge needs more memory than this machine has free, and sudo
is unavailable or was declined. Stop here. Do this by hand, then re-run:

  sudo systemctl stop ollama
  # on btrfs:
  sudo btrfs filesystem mkswapfile --size ${swap_mib}M /var/tmp/model-install.swap
  # otherwise:
  sudo fallocate -l ${swap_mib}M /var/tmp/model-install.swap
  sudo chmod 600 /var/tmp/model-install.swap
  sudo mkswap /var/tmp/model-install.swap
  sudo swapon /var/tmp/model-install.swap

Re-run this command. When it finishes:

  sudo swapoff /var/tmp/model-install.swap
  sudo rm -f /var/tmp/model-install.swap
  sudo systemctl start ollama

This tool does not run ollama pull.
EOF
}

ensure_merge_memory() {
  local dir="$1"
  shift
  local need avail
  need=$(merge_need_bytes "$dir" "$@")
  avail=$(mem_available_bytes)
  [[ "$need" =~ ^[0-9]+$ ]] || need=0
  [[ "$avail" =~ ^[0-9]+$ ]] || avail=0
  if (( need == 0 )); then
    log "merge-memory: could not size the shards; continuing"
    return 0
  fi
  if (( avail == 0 )); then
    log "merge-memory: could not read MemAvailable; continuing without a swap file"
    return 0
  fi
  log "merge-memory: largest tensor or shard ${need} bytes, available ${avail} bytes (MemAvailable plus disk swap, not zram)"
  if (( avail >= need )); then
    return 0
  fi
  local gap=$(( need - avail ))
  local margin=$(( need / 10 + 1024 * 1024 * 1024 ))
  local swap_bytes=$(( gap + margin ))
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "merge-memory: would add a temporary swap file of about $(( swap_bytes / 1048576 )) MiB (ollama keeps running)"
    return 0
  fi
  # 1) Temporary swap: quiet, ollama and its clients keep running.
  if add_temp_swap "$dir" "$swap_bytes"; then
    return 0
  fi
  log "merge-memory: no temporary swap: ${SWAP_FAIL}"
  # 2) Last resort: stop ollama, only when the box is idle (or --force).
  local unit=""
  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet ollama 2>/dev/null; then unit=system
    elif systemctl --user is-active --quiet ollama 2>/dev/null; then unit=user
    fi
  fi
  if [[ -n "$unit" ]]; then
    require_idle "stopping ollama for the merge"
    if [[ "$unit" == system ]]; then
      run_privileged systemctl stop ollama || { merge_hand_message "$SWAP_MIB"; die "could not stop the ollama service (${SWAP_FAIL})"; }
      MERGE_OLLAMA_USER_UNIT=0
    else
      systemctl --user stop ollama || { merge_hand_message "$SWAP_MIB"; die "could not stop the user ollama service"; }
      MERGE_OLLAMA_USER_UNIT=1
    fi
    MERGE_OLLAMA_RESTART=1
    log "merge-memory: stopped ollama (it is started again when the merge ends, also on failure or Ctrl-C)"
    avail=$(mem_available_bytes)
    if (( avail >= need )); then
      log "merge-memory: enough memory after stopping ollama"
      return 0
    fi
  elif command -v pgrep >/dev/null 2>&1 && pgrep -x ollama >/dev/null 2>&1; then
    merge_hand_message "$SWAP_MIB"
    die "ollama is running but not as a systemd service this script can stop, and ${SWAP_FAIL}. The merge was not started."
  fi
  merge_release
  merge_hand_message "$SWAP_MIB"
  die "not enough memory for the merge: ${SWAP_FAIL}. The merge was not started; the shards are kept."
}

merged_size_ok() {
  # 0 when got is within 1% of the shard sum (at least 1 byte).
  local got="$1" sum="$2" diff tol
  (( sum > 0 )) || return 0
  if (( got > sum )); then diff=$((got - sum)); else diff=$((sum - got)); fi
  tol=$(( sum / 100 ))
  (( tol < 1 )) && tol=1
  (( diff <= tol ))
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
  local mb sp shard_bytes=0
  for sp in "${paths[@]}"; do
    [[ "$(basename "$sp")" =~ -of-[0-9]{5}\.gguf$ ]] || continue
    [[ -f "$dir/$sp" ]] || continue
    mb=$(stat -c '%s' "$dir/$sp")
    shard_bytes=$((shard_bytes + mb))
  done
  PRUNE_LIST=()
  for sp in "${paths[@]}"; do
    [[ "$(basename "$sp")" =~ -[0-9]{5}-of-[0-9]{5}\.gguf$ ]] && PRUNE_LIST+=("$sp")
  done
  if [[ -f "$out" ]]; then
    # Skip only a merged file that passes SHA256SUMS and is the size of the shards.
    if sum_ok "$dir" "$out_rel"; then
      if merged_size_ok "$(stat -c '%s' "$out")" "$shard_bytes"; then
        log "skip-merge: $out_rel (verified by SHA256SUMS)"
        MERGE_READY=1
        return 0
      fi
      die "merged file ${out_rel} matches SHA256SUMS but its size is not the sum of the shards. It is truncated. Delete ${out_rel} and its SHA256SUMS line (the shards remain), then re-run."
    fi
    if sums_has "$dir" "$out_rel"; then
      log "checksum: ${out_rel}: FAILED"
      die "merged file ${out_rel} failed its recorded SHA256 (corrupt or truncated). Delete it (the shards remain), then re-run to merge."
    fi
    # Not recorded by this tool: a hand merge, or an older version's partial.
    local magic
    magic=$(head -c 4 -- "$out" 2>/dev/null || true)
    if (( shard_bytes > 0 )) && [[ "$magic" == "GGUF" ]] && merged_size_ok "$(stat -c '%s' "$out")" "$shard_bytes"; then
      log "merge: adopting existing ${out_rel} (size matches the shards, GGUF header present); recording its checksum"
      [[ "$DRY_RUN" -eq 1 ]] || record_sum "$dir" "$out_rel"
      MERGE_READY=1
      return 0
    fi
    die "${out_rel} exists but is not a complete merge (wrong size or no GGUF header) and has no SHA256SUMS entry. This tool deletes nothing it did not create. Remove it, then re-run: rm '${out}'"
  fi
  if [[ -e "$out.merging" ]]; then
    # This tool's own temp file from a killed run.
    log "merge: removing ${out_rel}.merging left by an interrupted run"
    [[ "$DRY_RUN" -eq 1 ]] || rm -f -- "$out.merging"
  fi
  find_gguf_split || true
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -n "$GGUF_SPLIT" ]]; then
      log "merge: $out_rel (via ${GGUF_SPLIT})"
      ensure_merge_memory "$dir" "${paths[@]}"
      MERGE_READY=1
    else
      log "merge: skipped, llama-gguf-split was not found"
      MERGE_READY=0
    fi
    return 0
  fi
  if [[ -z "$GGUF_SPLIT" ]]; then
    MERGE_READY=0
    return 0
  fi
  if (( shard_bytes > 0 )); then
    check_disk_space "$dir" "$shard_bytes"
  fi
  ensure_merge_memory "$dir" "${paths[@]}"
  mkdir -p "$(dirname "$out")"
  # Write to <merged>.merging and rename only after the checks pass, so a
  # killed merge can never look like a finished file.
  MERGE_TMP_OUT="$out.merging"
  log "merge: $out_rel (via ${GGUF_SPLIT})"
  local rc=0
  "$GGUF_SPLIT" --merge "$dir/$first" "$MERGE_TMP_OUT" &
  MERGE_PID=$!
  wait "$MERGE_PID" || rc=$?
  MERGE_PID=""
  if (( rc != 0 )); then
    rm -f -- "$MERGE_TMP_OUT"; MERGE_TMP_OUT=""
    merge_release
    local why=""
    (( rc == 137 )) && why=" (killed, most likely by the kernel OOM killer)"
    die "llama-gguf-split --merge failed (exit ${rc})${why}. The partial merged file was deleted. The shards were kept. Re-run to resume. This tool does not run ollama pull."
  fi
  if [[ ! -s "$MERGE_TMP_OUT" ]]; then
    rm -f -- "$MERGE_TMP_OUT"; MERGE_TMP_OUT=""
    merge_release
    die "llama-gguf-split --merge wrote no output. The shards were kept. This tool does not run ollama pull."
  fi
  local got_bytes
  got_bytes=$(stat -c '%s' "$MERGE_TMP_OUT")
  if ! merged_size_ok "$got_bytes" "$shard_bytes"; then
    rm -f -- "$MERGE_TMP_OUT"; MERGE_TMP_OUT=""
    merge_release
    die "merged file ${out_rel} is not within 1% of the shard sizes (${got_bytes} bytes vs ${shard_bytes}). The partial file was deleted. The shards were kept."
  fi
  mv -f -- "$MERGE_TMP_OUT" "$out"
  MERGE_TMP_OUT=""
  record_sum "$dir" "$out_rel"
  merge_release
  MERGE_READY=1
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
  dir=$(repo_dir "$repo")
  MODEL_DIR="$dir"
  MODEL_DIR_FOR_SMOKE="$dir"
  local slug prev_name=""
  slug=$(tag_slug "${tag##*/}")
  if [[ -f "$dir/Modelfile.$slug" ]]; then
    prev_name=$(sed -n 's/^# ollama name: //p' "$dir/Modelfile.$slug" | head -n 1)
  fi
  if [[ -n "$NAME" ]]; then
    MODEL_NAME="$NAME"
  elif [[ -n "$prev_name" ]]; then
    # Re-run without --name: keep the name this quant was created under.
    MODEL_NAME="$prev_name"
    log "name: reusing ${MODEL_NAME} from Modelfile.${slug}"
  else
    MODEL_NAME=$(default_name "$repo" "$tag")
  fi
  # Idempotency: when this ref's files are already in the archive and pass
  # SHA256SUMS, use no network at all. Only this quant's files are checked,
  # so other quants in the same folder do not matter.
  local offline=0 local_tsv sel sel_rc rel
  local_tsv=$(local_gguf_tsv "$dir")
  if [[ -n "$local_tsv" ]]; then
    sel_rc=0
    sel=$(pick_ggufs "$tag" <<<"$local_tsv" 2>/dev/null) || sel_rc=$?
    if (( sel_rc == 0 )) && [[ -n "$sel" ]]; then
      while IFS=$'\t' read -r rel _ _; do
        [[ -n "$rel" ]] || continue
        if ! sum_ok "$dir" "$rel"; then
          log "checksum: ${rel}: FAILED"
          die "local ${rel} failed its recorded SHA256 (corrupt or truncated). Delete ${rel} and its SHA256SUMS line, then re-run to re-download it."
        fi
      done <<<"$sel"
      offline=1
      RESOLVED="$sel"
      log "offline: local archive passed SHA256SUMS — no network calls (no listing, no download)"
    fi
  fi
  if (( offline == 0 )); then
    resolve_files "$repo" "$tag"
  fi
  files="$RESOLVED"
  total=0
  shard_bytes=0
  local need=0 have part first_shard="" merged_rel=""
  while IFS=$'\t' read -r path size oid; do
    [[ -n "$path" ]] || continue
    total=$((total + size))
    if [[ "$(basename "$path")" =~ -[0-9]{5}-of-[0-9]{5}\.gguf$ ]]; then
      shard_bytes=$((shard_bytes + size))
      [[ "$(basename "$path")" =~ -00001-of- ]] && first_shard="$path"
    fi
    # Disk need counts only what is still missing: a file already recorded
    # at its full size costs nothing, a .part only its remainder.
    have=0
    if [[ -f "$dir/$path" ]] && sums_has "$dir" "$path" && [[ "$(stat -c '%s' "$dir/$path")" -eq "$size" ]]; then
      have=$size
    elif [[ -f "$dir/$path.part" ]]; then
      part=$(stat -c '%s' "$dir/$path.part")
      (( part <= size )) && have=$part
    fi
    need=$((need + size - have))
  done <<<"$files"
  if [[ -n "$first_shard" ]]; then
    merged_rel="$(dirname "$first_shard")/$(merged_name_for "$(basename "$first_shard")")"
    merged_rel="${merged_rel#./}"
    if ! { [[ -f "$dir/$merged_rel" ]] && sums_has "$dir" "$merged_rel"; }; then
      need=$((need + shard_bytes))
    fi
  fi
  if [[ "$DRY_RUN" -eq 0 ]] && (( need > 0 )); then
    check_disk_space "$dir" "$need"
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

require_local_from() {
  local dir="$1" name="$2" from
  from=$(sed -n 's/^FROM \.\/\?//p' "$dir/Modelfile" | head -n 1)
  if [[ -z "$from" || "$from" != *.gguf || ! -s "$dir/$from" ]]; then
    die "Modelfile FROM is not a local .gguf. Refusing to create ${name}. This tool does not run ollama pull."
  fi
  printf '%s\n' "$from"
}

create_model() {
  local name="$1" dir="$2" blob="$3"
  if [[ "$MERGE_READY" -ne 1 ]]; then
    split_hint
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log "dry-run: a real run would stop here until the shards are merged"
      return 0
    fi
    die "archived the shards and wrote a Modelfile comment. Merge them, then: ollama create ${name} -f Modelfile"
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if command -v ollama >/dev/null 2>&1 && ollama_has_model "$name"; then
      log "name-check: ${name} already exists in ollama; a real run compares its blobs and refuses a different model without --force"
    fi
    require_idle "ollama create"
    log "ollama-create: ${name}"
    log "ollama-run: ollama run ${name}"
    [[ "$TEST" -eq 1 ]] && log "metrics test: would run (dry-run — nothing written)"
    [[ "$SMOKE" -eq 1 ]] && log "smoke-test: would run after create"
    [[ "$PRUNE" -eq 1 ]] && log "prune-shards: would delete this quant's shards after a verified create"
    return 0
  fi
  if ! command -v ollama >/dev/null 2>&1; then
    die "ollama is not on PATH. The archive is at ${dir}. From that folder: ollama create ${name} -f Modelfile"
  fi
  local from sha
  from=$(require_local_from "$dir" "$name")
  sha=$(sums_entry "$dir" "$from" | awk '{print $1}')
  [[ -n "$sha" ]] || sha=$(sha256sum -- "$dir/$from" | awk '{print $1}')
  check_name_clash "$name" "$sha"
  ollama_env_hint
  require_idle "ollama create"
  log "ollama-create: ${name}"
  if ! (cd "$dir" && ollama create "$name" -f Modelfile); then
    die "ollama create ${name} failed. The archive was kept. Re-run to retry. This tool does not run ollama pull."
  fi
  local d
  d=$(ollama_model_digest "$name" || true)
  if [[ -n "$d" && "$d" != "$sha" ]]; then
    die "ollama create finished, but ${name} points at blob ${d:0:12}, not ${from} (${sha:0:12}). That is a library model or another file. Run: ollama rm ${name}   then re-run. This tool does not run ollama pull."
  fi
  log "ollama-run: ollama run ${name}"
  next_checks "$blob"
  if [[ "$TEST" -eq 1 ]]; then
    require_idle "the metrics test (it loads ${name})"
    metrics_test "$name" "$dir"
  fi
  if [[ "$SMOKE" -eq 1 ]]; then
    MODEL_DIR_FOR_SMOKE="$dir"
    smoke_test "$name"
  fi
  if [[ "$PRUNE" -eq 1 ]]; then
    prune_shards "$dir"
  fi
}

# --- Kryptos delegation -----------------------------------------------------
# Kryptos (https://github.com/BuboTheWise/Kryptos) is the canonical model-lifecycle
# tool. When base `kryptos` is on PATH, the archive + SHA256SUMS + Modelfile step
# (store_ref) is done by `kryptos install-gguf ... --no-create`, and the Pithos
# steps around it stay here: busy-box checks, name-clash check, ollama create,
# --test, --smoke-test, --prune-shards. Without kryptos, the built-in bash
# implementation below runs unchanged (standalone use), with a one-line hint.
# MODEL_INSTALL_ENGINE=builtin forces the built-in implementation;
# MODEL_INSTALL_ENGINE=kryptos requires kryptos and stops if it is missing.
KRYPTOS_HINT="kryptos not found: using the built-in model-install implementation. Kryptos is the canonical model-lifecycle tool; install the base package (no PyTorch/ML deps): pip install git+https://github.com/BuboTheWise/Kryptos"

kryptos_available() {
  command -v kryptos >/dev/null 2>&1 || return 1
  kryptos install-gguf --help >/dev/null 2>&1
}

json_str() { # json key -> string value (flat kryptos --json output)
  printf '%s' "$1" | tr '\n' ' ' | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}

json_list() { # json key -> list items, one per line
  printf '%s' "$1" | tr '\n' ' ' | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p" \
    | tr ',' '\n' | sed 's/^[[:space:]]*"//; s/"[[:space:]]*$//' | sed '/^$/d'
}

kryptos_store_ref() {
  # Same contract as store_ref: sets MODEL_NAME, MODEL_DIR, MERGE_READY, MERGED_REL, TOTAL_BYTES
  local ref="$1" out rc=0 a f
  local -a args=()
  parse_ref "$ref"
  args=(install-gguf "$ref" --archive-dir "$ARCHIVE_ROOT" --num-ctx "$NUM_CTX" --no-create --json)
  [[ -n "$NAME" ]] && args+=(--name "$NAME")
  [[ -n "$PROFILE" ]] && args+=(--profile "$PROFILE")
  [[ "$RENDERER_SET" -eq 1 ]] && args+=(--renderer "$RENDERER")
  [[ "$PARSER_SET" -eq 1 ]] && args+=(--parser "$PARSER")
  [[ -n "${LLAMA_GGUF_SPLIT:-}" ]] && args+=(--gguf-split "$LLAMA_GGUF_SPLIT")
  for a in ${PARAMS[@]+"${PARAMS[@]}"}; do args+=(--param "$a"); done
  [[ "$DRY_RUN" -eq 1 ]] && args+=(--dry-run)
  log "engine: kryptos install-gguf (Kryptos is the canonical model-lifecycle tool)"
  out=$(kryptos "${args[@]}" 2>&1) || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    printf '%s\n' "$out" >&2
    die "kryptos install-gguf failed (exit ${rc}). Set MODEL_INSTALL_ENGINE=builtin to use the built-in implementation."
  fi
  MODEL_DIR=$(json_str "$out" model_dir)
  MODEL_NAME=$(json_str "$out" name)
  [[ -n "$MODEL_DIR" && -n "$MODEL_NAME" ]] || die "could not read model_dir/name from kryptos install-gguf --json output"
  MODEL_DIR_FOR_SMOKE="$MODEL_DIR"
  MERGED_REL=""
  MERGE_READY=1
  if printf '%s' "$out" | grep -q '"split"[[:space:]]*:[[:space:]]*true'; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '%s' "$out" | grep -q '# FROM' && MERGE_READY=0
    elif grep -q '^# FROM \./' "$MODEL_DIR/Modelfile" 2>/dev/null; then
      MERGE_READY=0
    fi
    local first
    first=$(json_list "$out" files | head -n 1)
    [[ -n "$first" ]] && MERGED_REL=$(merged_name_for "$first"); [[ "$(dirname "$first")" == . ]] || MERGED_REL="$(dirname "$first")/$MERGED_REL"
  fi
  TOTAL_BYTES=0
  if [[ "$DRY_RUN" -eq 0 && -d "$MODEL_DIR" ]]; then
    while IFS= read -r f; do
      [[ -n "$f" && -f "$MODEL_DIR/$f" ]] && TOTAL_BYTES=$((TOTAL_BYTES + $(stat -c '%s' -- "$MODEL_DIR/$f")))
    done < <(json_list "$out" files)
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "dry-run: kryptos plan for ${MODEL_NAME} in ${MODEL_DIR}"
    printf '%s\n' "$out" | sed -n '/"modelfile_text"/s/.*"modelfile_text"[[:space:]]*:[[:space:]]*"\(.*\)",\{0,1\}$/\1/p' \
      | sed 's/\\n/\n/g; s/^/model-install:   /'
  else
    log "archive: ${MODEL_DIR} (SHA256SUMS verified by kryptos)"
  fi
}

store_ref_dispatch() {
  local engine="${MODEL_INSTALL_ENGINE:-auto}"
  case "$engine" in
    builtin) store_ref "$1"; return ;;
    kryptos|auto) ;;
    *) die "MODEL_INSTALL_ENGINE must be auto, builtin or kryptos" ;;
  esac
  if kryptos_available; then
    kryptos_store_ref "$1"
    return
  fi
  if [[ "$engine" == kryptos ]]; then
    die "MODEL_INSTALL_ENGINE=kryptos, but kryptos (with install-gguf) is not on PATH. Install base Kryptos: pip install git+https://github.com/BuboTheWise/Kryptos"
  fi
  log "$KRYPTOS_HINT"
  store_ref "$1"
}

cmd_archive() {
  local ref
  [[ ${#REFS[@]} -eq 1 ]] || die "archive takes one ref"
  validate_test
  ref="${REFS[0]}"
  store_ref_dispatch "$ref"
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
  store_ref_dispatch "$ref"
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
    local qmf
    qmf="$dir/Modelfile.$(tag_slug "${REF_TAG##*/}")"
    if [[ -f "$qmf" ]]; then
      cp -f -- "$qmf" "$dir/Modelfile"
      log "load: using $(basename "$qmf")"
    fi
  fi
  MODEL_DIR_FOR_SMOKE="$dir"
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
    local -a shards=()
    while IFS= read -r first; do
      [[ -n "$first" ]] && shards+=("$first")
    done < <(find "$dir" -name '*-of-*.gguf' -printf '%P\n')
    [[ ${#shards[@]} -gt 0 ]] || die "Modelfile is waiting on a merge, and no split shard is in ${dir}"
    # shellcheck disable=SC2068
    do_merge "$dir" ${shards[@]+"${shards[@]}"}
    if [[ "$MERGE_READY" -ne 1 ]]; then
      split_hint
      die "cannot load until the shards are merged"
    fi
    rel="$MERGED_REL"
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

# --- v1.7: busy-box safety, name clash, env hint, smoke test, prune ---
BUSY_WINDOW="${MODEL_INSTALL_BUSY_WINDOW:-120}"
WAIT_STEP="${MODEL_INSTALL_WAIT_STEP:-15}"
API_BASE="${MODEL_INSTALL_API_BASE:-${MODEL_INSTALL_TEST_API_BASE:-http://localhost:11434}}"
GPU_BUSY_GLOB="${MODEL_INSTALL_GPU_BUSY_GLOB:-/sys/class/drm/card*/device/gpu_busy_percent}"
GPU_BUSY_PCT="${MODEL_INSTALL_GPU_BUSY_PCT:-30}"
SMOKE_PROMPT="${MODEL_INSTALL_SMOKE_PROMPT:-Answer in one short sentence: what is 2 + 2?}"

# One line per sign of active work on the ollama server. Empty = idle.
# A line starting "unknown:" means no signal could be read at all.
busy_reasons() {
  local port readable=0 n j f v max=0 k
  port="${API_BASE##*:}"; port="${port%%/*}"
  [[ "$port" =~ ^[0-9]+$ ]] || port=11434
  # 1) Requests in flight: established TCP connections to the server port.
  if command -v ss >/dev/null 2>&1; then
    readable=1
    n=$(ss -Htn state established "( sport = :${port} )" 2>/dev/null | grep -c . || true)
    [[ "$n" =~ ^[0-9]+$ ]] || n=0
    (( n > 0 )) && printf 'ss: %s open client connection(s) on port %s (a request is in flight)\n' "$n" "$port"
  fi
  # 2) Recent API requests in the ollama journal (Hermes uses /v1/chat/completions).
  # GIN logs a request when it finishes, so this catches an agent mid-session.
  if command -v journalctl >/dev/null 2>&1; then
    j=$(journalctl -u ollama --since "${BUSY_WINDOW} seconds ago" --no-pager -o cat 2>/dev/null || true)
    if [[ -n "$j" ]] && ! printf '%s\n' "$j" | grep -q -- '-- No entries --\|No journal files'; then
      readable=1
    elif journalctl -u ollama -n 1 --no-pager -o cat >/dev/null 2>&1; then
      readable=1
    fi
    n=$(printf '%s\n' "$j" | grep -cE '"/(v1/chat/completions|v1/completions|v1/responses|v1/embeddings|api/chat|api/generate|api/embed)"' || true)
    [[ "$n" =~ ^[0-9]+$ ]] || n=0
    (( n > 0 )) && printf 'journal: %s API request(s) in the last %ss (journalctl -u ollama)\n' "$n" "$BUSY_WINDOW"
  fi
  # 3) GPU load (amdgpu exposes gpu_busy_percent). Sampled three times.
  for f in $GPU_BUSY_GLOB; do
    [[ -r "$f" ]] || continue
    readable=1
    for k in 1 2 3; do
      v=$(cat "$f" 2>/dev/null || echo 0)
      [[ "$v" =~ ^[0-9]+$ ]] && (( v > max )) && max=$v
      [[ "$k" -lt 3 ]] && sleep "${MODEL_INSTALL_GPU_SAMPLE_SLEEP:-0.5}"
    done
  done
  (( max >= GPU_BUSY_PCT )) && printf 'gpu: busy %s%% (threshold %s%%)\n' "$max" "$GPU_BUSY_PCT"
  if (( readable == 0 )); then
    printf 'unknown: could not read ss, the ollama journal, or GPU load, so idle cannot be confirmed\n'
  fi
  return 0
}

# Loaded models, for information. `ollama ps` can show nothing while a
# request is being served, so it never decides idle on its own.
loaded_models_info() {
  local ps rows
  if ps=$(curl -fsS --max-time 3 "$API_BASE/api/ps" 2>/dev/null); then
    rows=$(printf '%s\n' "$ps" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/.*"\([^"]*\)"$/\1/' | sort -u | tr '\n' ' ')
    log "busy-check: /api/ps loaded: ${rows:-none}"
  fi
  if command -v ollama >/dev/null 2>&1; then
    rows=$(ollama ps 2>/dev/null | awk 'NR > 1 && NF { print $1 }' | tr '\n' ' ')
    log "busy-check: ollama ps loaded: ${rows:-none}"
  fi
}

# Stop unless the box is idle. --force continues, --wait <s> polls.
require_idle() {
  local what="$1" r waited=0 line
  while :; do
    r=$(busy_reasons)
    if [[ -z "$r" ]]; then
      log "busy-check: idle, continuing with ${what}"
      return 0
    fi
    while IFS= read -r line; do
      [[ -n "$line" ]] && log "busy-check: $line"
    done <<<"$r"
    loaded_models_info
    if [[ "$FORCE" -eq 1 ]]; then
      log "busy-check: --force given, continuing with ${what} anyway"
      return 0
    fi
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log "busy-check: a real run would stop before ${what}"
      return 0
    fi
    if (( waited >= WAIT_IDLE )); then
      die "the ollama server looks busy, so ${what} did not run (rule: never load or test models while an agent is using the box). Re-run when it is idle (downloads and merges already done are kept), add --wait <seconds>, or pass --force."
    fi
    log "busy-check: waiting ${WAIT_STEP}s (waited ${waited}s of ${WAIT_IDLE}s)"
    sleep "$WAIT_STEP"
    waited=$((waited + WAIT_STEP))
  done
}

norm_model_name() {
  if [[ "$1" == *:* ]]; then printf '%s\n' "$1"; else printf '%s:latest\n' "$1"; fi
}

ollama_has_model() {
  local n
  n=$(norm_model_name "$1")
  ollama list 2>/dev/null | awk -v n="$n" 'NR > 1 { m = $1; if (m !~ /:/) m = m ":latest"; if (m == n) f = 1 } END { exit !f }'
}

ollama_model_digest() {
  ollama show --modelfile "$1" 2>/dev/null | sed -n 's/^FROM .*sha256[-:]\([0-9a-f]\{64\}\).*/\1/p' | head -n 1
}

# Refuse to replace an existing Ollama model that was built from other blobs
# (for example the Ollama library build with the same tag) unless --force.
check_name_clash() {
  local name="$1" sha="$2" d
  ollama_has_model "$name" || return 0
  d=$(ollama_model_digest "$name" || true)
  if [[ -n "$d" && "$d" == "$sha" ]]; then
    log "name-check: ${name} already exists from this same GGUF (sha256 ${sha:0:12}); re-creating it updates the Modelfile settings"
    return 0
  fi
  if [[ "$FORCE" -eq 1 ]]; then
    log "warning: ${name} exists from different blobs (${d:-unknown digest}); --force given, replacing it"
    return 0
  fi
  die "ollama already has a model named ${name} built from different blobs (${d:-digest unknown}), for example an Ollama library model with the same tag. Refusing to replace it. Use another --name (the default includes the quant), run: ollama rm ${name}, or pass --force."
}

# Print a hint (never edit systemd) when the service lacks the BC-250 settings.
ollama_env_hint() {
  command -v systemctl >/dev/null 2>&1 || return 0
  local env
  env=$(systemctl show ollama -p Environment --value 2>/dev/null || true)
  [[ -n "$env" ]] || env=$(systemctl --user show ollama -p Environment --value 2>/dev/null || true)
  local -a miss=()
  [[ "$env" == *OLLAMA_FLASH_ATTENTION=1* ]] || miss+=("OLLAMA_FLASH_ATTENTION=1")
  [[ "$env" == *OLLAMA_KV_CACHE_TYPE=q8_0* ]] || miss+=("OLLAMA_KV_CACHE_TYPE=q8_0")
  if (( ${#miss[@]} == 0 )); then
    log "ollama-env: flash attention and the q8_0 KV cache are set"
    return 0
  fi
  log "hint: the ollama service environment does not show ${miss[*]}. At 64k context that costs about 1 GiB. To set them (this tool never edits systemd):"
  log "hint:   sudo systemctl edit ollama   # add under [Service]:"
  log "hint:   Environment=\"OLLAMA_FLASH_ATTENTION=1\""
  log "hint:   Environment=\"OLLAMA_KV_CACHE_TYPE=q8_0\""
  log "hint:   then: sudo systemctl restart ollama   (only when the box is idle)"
}

family_defaults() { # blob -> "key value" lines
  if is_qwen4 "$1"; then
    # Known-good BC-250 settings; Unsloth recommends min_p and presence_penalty
    # for low-bit quants to stop loops. draft_num_predict is left to --param.
    printf '%s\n' "temperature 1.0" "top_p 0.95" "top_k 20" "min_p 0.01" "presence_penalty 1.5"
  fi
}

modelfile_params() { # blob -> PARAMETER lines (family defaults, then --param)
  local blob="$1" kv k v
  local -A over=()
  for kv in ${PARAMS[@]+"${PARAMS[@]}"}; do
    over["${kv%%=*}"]=1
  done
  while read -r k v; do
    [[ -n "$k" ]] || continue
    [[ -n "${over[$k]:-}" ]] && continue
    printf 'PARAMETER %s %s\n' "$k" "$v"
  done < <(family_defaults "$blob")
  for kv in ${PARAMS[@]+"${PARAMS[@]}"}; do
    k="${kv%%=*}"; v="${kv#*=}"
    [[ -n "$v" ]] || continue
    printf 'PARAMETER %s %s\n' "$k" "$v"
  done
}

tag_slug() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-'
}

find_gguf_split() {
  GGUF_SPLIT=""
  local c
  if [[ -n "${LLAMA_GGUF_SPLIT:-}" ]]; then
    [[ -x "$LLAMA_GGUF_SPLIT" ]] || die "llama-gguf-split was set to ${LLAMA_GGUF_SPLIT} (--gguf-split or LLAMA_GGUF_SPLIT), but that is not an executable file"
    GGUF_SPLIT="$LLAMA_GGUF_SPLIT"
    return 0
  fi
  c=$(command -v llama-gguf-split 2>/dev/null || true)
  if [[ -n "$c" ]]; then GGUF_SPLIT="$c"; return 0; fi
  for c in ${MODEL_INSTALL_SPLIT_SEARCH-/usr/bin/llama-gguf-split /usr/local/bin/llama-gguf-split /opt/llama.cpp/bin/llama-gguf-split}; do
    if [[ -x "$c" ]]; then GGUF_SPLIT="$c"; return 0; fi
  done
  return 1
}

smoke_journal() { # since -> journal text for the ollama unit
  journalctl -u ollama --since "$1" --no-pager -o cat 2>/dev/null || true
}

# --smoke-test: one short prompt with --verbose, then read the server log.
smoke_test() {
  local name="$1" since out err rc=0 j eval_rate offl n m cpu_mapped predicted oom koom row fail=0
  require_idle "the smoke test (it loads ${name})"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "smoke-test: would run: ollama run ${name} --verbose"
    return 0
  fi
  since=$(date '+%Y-%m-%d %H:%M:%S')
  out=$(mktemp); err=$(mktemp)
  log "smoke-test: ollama run ${name} --verbose (prompt: ${SMOKE_PROMPT})"
  if command -v timeout >/dev/null 2>&1; then
    timeout "${MODEL_INSTALL_SMOKE_TIMEOUT:-900}" ollama run "$name" --verbose "$SMOKE_PROMPT" >"$out" 2>"$err" </dev/null || rc=$?
  else
    ollama run "$name" --verbose "$SMOKE_PROMPT" >"$out" 2>"$err" </dev/null || rc=$?
  fi
  sleep "${MODEL_INSTALL_SMOKE_SETTLE:-2}"
  j=$(smoke_journal "$since")
  eval_rate=$(grep -E '^[[:space:]]*eval rate:' "$err" | tail -n 1 | sed 's/^[[:space:]]*eval rate:[[:space:]]*//')
  offl=$(printf '%s\n' "$j" | grep -oE 'offloaded [0-9]+/[0-9]+ layers to GPU' | tail -n 1)
  cpu_mapped=$(printf '%s\n' "$j" | grep -E 'CPU_Mapped' | sed -n 's/.*CPU_Mapped[^=]*=[[:space:]]*\([0-9.]* [KMG]iB\).*/\1/p' | tr '\n' ' ')
  predicted=$(printf '%s\n' "$j" | grep -i 'predicted' | tail -n 3)
  oom=$(printf '%s\n%s\n' "$j" "$(cat "$err")" | grep -iE 'out of memory|OutOfDeviceMemory|oom-kill|failed to allocate|unable to allocate|cudaMalloc failed' | tail -n 3 || true)
  koom=$(journalctl -k --since "$since" --no-pager -o cat 2>/dev/null | grep -iE 'Out of memory: Killed process|oom-kill' | tail -n 3 || true)
  row=$(ollama ps 2>/dev/null | awk -v n="$name" '$1 == n { print; exit }')
  log "smoke-test: exit ${rc}; eval rate: ${eval_rate:-not reported}"
  log "smoke-test: ${offl:-offload line not found in journalctl -u ollama}"
  log "smoke-test: CPU_Mapped buffers: ${cpu_mapped:-none}"
  if is_qwen4 "$name $(cat "$MODEL_DIR_FOR_SMOKE/Modelfile" 2>/dev/null)"; then
    log "smoke-test: (Qwen4: a CPU_Mapped engram table of about 11 GB is expected and is not a failure)"
  fi
  if [[ -n "$predicted" ]]; then
    while IFS= read -r m; do log "smoke-test: scheduler: ${m}"; done <<<"$predicted"
  else
    log "smoke-test: scheduler predicted-memory line not found"
  fi
  [[ -n "$row" ]] && log "smoke-test: ollama ps: ${row}"
  if [[ -n "$oom$koom" ]]; then
    while IFS= read -r m; do [[ -n "$m" ]] && log "smoke-test: OOM: ${m}"; done <<<"$oom
$koom"
    fail=1
  fi
  if [[ -n "$offl" ]]; then
    n=$(printf '%s\n' "$offl" | sed -E 's/offloaded ([0-9]+)\/([0-9]+).*/\1/')
    m=$(printf '%s\n' "$offl" | sed -E 's/offloaded ([0-9]+)\/([0-9]+).*/\2/')
    if [[ "$n" != "$m" ]]; then
      log "smoke-test: FAIL: only ${n} of ${m} layers are on the GPU"
      fail=1
    fi
  else
    log "smoke-test: FAIL: could not confirm the layer offload (is journalctl -u ollama readable? join the systemd-journal group)"
    fail=1
  fi
  (( rc == 0 )) || { log "smoke-test: FAIL: ollama run exited ${rc}: $(tail -n 2 "$err" | tr '\n' ' ')"; fail=1; }
  rm -f "$out" "$err"
  if ollama stop "$name" >/dev/null 2>&1; then
    log "smoke-test: unloaded ${name} (ollama stop) so the serving model can load again"
  fi
  (( fail == 0 )) || die "smoke test failed for ${name}. The archive and the Ollama model were kept."
  log "smoke-test: PASS (${name})"
}

# --prune-shards: delete this quant's published shards after a verified
# merge and a successful create. Nothing is deleted without the flag.
prune_shards() {
  local dir="$1" p sz freed=0
  if (( ${#PRUNE_LIST[@]} == 0 )); then
    log "prune-shards: no shards to delete"
    return 0
  fi
  if [[ -z "${MERGED_REL:-}" ]] || ! sum_ok "$dir" "$MERGED_REL"; then
    die "prune-shards: the merged file is not verified by SHA256SUMS, so nothing was deleted"
  fi
  for p in "${PRUNE_LIST[@]}"; do
    [[ "$p" == "$MERGED_REL" ]] && continue
    [[ "$(basename "$p")" =~ -[0-9]{5}-of-[0-9]{5}\.gguf$ ]] || continue
    [[ -f "$dir/$p" ]] || continue
    sz=$(stat -c '%s' "$dir/$p")
    rm -f -- "$dir/$p"
    sums_drop "$dir/SHA256SUMS" "$p"
    freed=$((freed + sz))
    log "prune-shards: deleted ${p}"
  done
  log "prune-shards: freed about $(awk -v b="$freed" 'BEGIN { printf "%.1f", b / 1073741824 }') GiB. The merged file stays in the archive; re-runs reuse it with no download."
}

# Local GGUF entries in SHA256SUMS (path<TAB>size<TAB>sha) whose files exist,
# minus merged outputs of shards that are also listed. No network.
local_gguf_tsv() {
  local dir="$1" line rel
  local -A merged=()
  [[ -f "$dir/SHA256SUMS" ]] || return 0
  while IFS= read -r line; do
    rel="${line#*  }"
    if [[ "$(basename "$rel")" =~ -00001-of-[0-9]{5}\.gguf$ ]]; then
      merged["$(dirname "$rel")/$(merged_name_for "$(basename "$rel")")"]=1
    fi
  done <"$dir/SHA256SUMS"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rel="${line#*  }"
    case "$rel" in *.gguf) ;; *) continue ;; esac
    [[ -f "$dir/$rel" ]] || continue
    [[ -n "${merged["$(dirname "$rel")/$(basename "$rel")"]:-}" ]] && continue
    printf '%s\t%s\t%s\n' "$rel" "$(stat -c '%s' "$dir/$rel")" "${line%%  *}"
  done <"$dir/SHA256SUMS"
}

add_temp_swap() { # dir need_bytes -> 0 when a temp swap is on
  local dir="$1" swap_bytes="$2" swap_mib cand free_b swapdir="" fst
  swap_mib=$(( (swap_bytes + 1048575) / 1048576 ))
  SWAP_MIB="$swap_mib"
  for cand in /var/tmp "$dir" "${TMPDIR:-/tmp}"; do
    [[ -d "$cand" ]] || continue
    fst="${MODEL_INSTALL_FSTYPE:-$(stat -f -c '%T' -- "$cand" 2>/dev/null || true)}"
    [[ "$fst" == "tmpfs" || "$fst" == "ramfs" ]] && continue
    free_b=$(df -B1 --output=avail -- "$cand" 2>/dev/null | tail -n 1 | tr -d '[:space:]' || true)
    [[ "$free_b" =~ ^[0-9]+$ ]] || continue
    if (( free_b > swap_bytes + 1073741824 )); then swapdir="$cand"; break; fi
  done
  if [[ -z "$swapdir" ]]; then
    SWAP_FAIL="no directory has enough free space for a ${swap_mib} MiB swap file"
    return 1
  fi
  if ! run_privileged true; then
    SWAP_FAIL="sudo is required to add temporary swap"
    return 1
  fi
  local swap="${swapdir}/model-install.$$.swap" fstype
  fstype="${MODEL_INSTALL_FSTYPE:-$(stat -f -c '%T' -- "$swapdir" 2>/dev/null || true)}"
  MERGE_SWAP_FILE="$swap"
  if [[ "$fstype" == "btrfs" ]]; then
    # mkswapfile makes the file NOCOW and uncompressed, which btrfs needs.
    run_privileged btrfs filesystem mkswapfile --size "${swap_mib}M" "$swap" || { SWAP_FAIL="btrfs filesystem mkswapfile failed"; merge_release; return 1; }
  else
    run_privileged fallocate -l "${swap_mib}M" "$swap" || { SWAP_FAIL="fallocate failed"; merge_release; return 1; }
    run_privileged chmod 600 "$swap" || true
    run_privileged mkswap "$swap" || { SWAP_FAIL="mkswap failed"; merge_release; return 1; }
  fi
  run_privileged chmod 600 "$swap" || true
  if ! run_privileged swapon "$swap"; then
    SWAP_FAIL="swapon failed"
    merge_release
    return 1
  fi
  log "merge-memory: temporary swap ${swap_mib} MiB at ${swap} (${fstype:-unknown fs}); ollama keeps running"
  return 0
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
    --delete-shards|--prune-shards) PRUNE=1; shift ;;
    --force) FORCE=1; shift ;;
    --smoke-test) SMOKE=1; shift ;;
    --wait)
      [[ $# -ge 2 && "$2" =~ ^[0-9]+$ ]] || die "--wait needs a number of seconds"
      WAIT_IDLE="$2"; shift 2 ;;
    --gguf-split)
      [[ $# -ge 2 ]] || die "--gguf-split needs a path"
      LLAMA_GGUF_SPLIT=$(expand_path "$2")
      [[ -f "$LLAMA_GGUF_SPLIT" && -x "$LLAMA_GGUF_SPLIT" ]] || die "--gguf-split: ${LLAMA_GGUF_SPLIT} is not an executable file (on CachyOS/Arch: sudo pacman -S llama.cpp gives /usr/bin/llama-gguf-split)"
      shift 2 ;;
    --param)
      [[ $# -ge 2 ]] || die "--param needs key=value"
      [[ "$2" =~ ^[a-z_][a-z0-9_]*=[^[:cntrl:]]*$ ]] || die "--param must be key=value (lowercase key, one line), got: $2"
      if [[ "${2%%=*}" == num_ctx ]]; then
        [[ "${2#*=}" =~ ^[0-9]+$ ]] || die "--param num_ctx needs a number"
        NUM_CTX="${2#*=}"; NUM_CTX_SET=1
      else
        PARAMS+=("$2")
      fi
      shift 2 ;;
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

# Test hook: print the largest tensor and exit. Not a user command.
if [[ -n "${MODEL_INSTALL_GGUF_TENSOR:-}" ]]; then
  gguf_largest_tensor "$MODEL_INSTALL_GGUF_TENSOR"
  exit $?
fi
trap 'merge_cleanup_trap EXIT' EXIT
trap 'merge_cleanup_trap INT' INT
trap 'merge_cleanup_trap TERM' TERM
[[ -n "$CMD" ]] || { usage; exit 1; }
if [[ "$(id -u)" -eq 0 && -z "${MODEL_INSTALL_ALLOW_ROOT:-}" ]]; then
  die "run this as your normal user, not root or sudo. It writes under your home and asks sudo itself only for a temporary swap file or to stop ollama during a merge."
fi
if [[ "$SMOKE" -eq 1 && "$CMD" == archive ]]; then die "--smoke-test is only for pull and load"; fi
[[ ${#REFS[@]} -gt 0 ]] || die "${CMD} needs a ref or path"
validate_options
ARCHIVE_ROOT=$(expand_path "$ARCHIVE_ROOT")

case "$CMD" in
  archive) cmd_archive ;;
  pull) cmd_pull ;;
  load) cmd_load ;;
esac
