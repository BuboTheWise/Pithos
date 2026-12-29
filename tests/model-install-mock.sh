#!/usr/bin/env bash
# Mocked dry-run and local-file checks for tools/model-install.sh. No network.
set -euo pipefail

unset MODEL_INSTALL_FIXTURE_DIR
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# MI-8: override lets the standalone acceptance pass (and ad-hoc runs)
# point the suite at a copy of the script outside the repo.
SCRIPT="${MODEL_INSTALL_SCRIPT:-$ROOT/tools/model-install.sh}"
# Existing cases test the built-in implementation even when Kryptos is installed;
# the Kryptos delegation cases below set MODEL_INSTALL_ENGINE themselves.
export MODEL_INSTALL_ENGINE=builtin
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

MOCK="$TMP/bin"
mkdir -p "$MOCK"

cat >"$MOCK/ollama" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--version" ]]; then
  printf 'ollama version is %s\n' "${MOCK_OLLAMA_VERSION:-0.40.21}"
  exit 0
fi
if [[ "${1:-}" == "list" ]]; then
  printf 'NAME ID SIZE MODIFIED\n'
  if [[ -n "${MOCK_OLLAMA_LIST:-}" ]]; then
    printf '%s\n' "$MOCK_OLLAMA_LIST"
  fi
  exit 0
fi
if [[ "${1:-}" == "create" ]]; then
  printf '%s\n' "$*" >>"${MOCK_LOG:?}"
  exit 0
fi
if [[ "${1:-}" == "show" ]]; then
  [[ -n "${MOCK_OLLAMA_SHOW:-}" ]] && printf '%s\n' "$MOCK_OLLAMA_SHOW"
  exit 0
fi
if [[ "${1:-}" == "ps" ]]; then
  printf 'NAME ID SIZE PROCESSOR CONTEXT UNTIL\n'
  [[ -n "${MOCK_OLLAMA_PS:-}" ]] && printf '%s\n' "$MOCK_OLLAMA_PS"
  exit 0
fi
if [[ "${1:-}" == "run" ]]; then
  printf '%s\n' "$*" >>"${MOCK_LOG:?}"
  printf '2 + 2 is 4.\n'
  printf 'eval rate:            %s tokens/s\n' "${MOCK_EVAL_RATE:-21.50}" >&2
  exit "${MOCK_RUN_RC:-0}"
fi
if [[ "${1:-}" == "stop" ]]; then
  printf '%s\n' "$*" >>"${MOCK_LOG:?}"
  exit 0
fi
exit 0
EOF

# journalctl: recent-window queries ("... ago") read MOCK_JOURNAL_RECENT,
# -k reads MOCK_JOURNAL_KERNEL, everything else MOCK_JOURNAL_SMOKE.
cat >"$MOCK/journalctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *ago*) f="${MOCK_JOURNAL_RECENT:-}" ;;
  *" -k "*|-k*) f="${MOCK_JOURNAL_KERNEL:-}" ;;
  *) f="${MOCK_JOURNAL_SMOKE:-}" ;;
esac
[[ -n "$f" && -f "$f" ]] && cat "$f"
exit 0
EOF
# systemctl: show prints MOCK_SYSTEMCTL_ENV; is-active follows MOCK_OLLAMA_ACTIVE;
# start/stop are logged.
cat >"$MOCK/systemctl" <<'EOF'
#!/usr/bin/env bash
args="$*"
case "$args" in
  *show*) printf '%s\n' "${MOCK_SYSTEMCTL_ENV:-}"; exit 0 ;;
  *--user*is-active*) exit 3 ;;
  *is-active*) [[ "${MOCK_OLLAMA_ACTIVE:-0}" == 1 ]] && exit 0; exit 3 ;;
  *stop*|*start*) printf 'systemctl %s\n' "$args" >>"${MOCK_LOG:?}"; exit 0 ;;
esac
exit 0
EOF
# ss: MOCK_SS_LINES established connections.
cat >"$MOCK/ss" <<'EOF'
#!/usr/bin/env bash
[[ -n "${MOCK_SS_LINES:-}" ]] && printf '%s\n' "$MOCK_SS_LINES"
exit 0
EOF
chmod +x "$MOCK/journalctl" "$MOCK/systemctl" "$MOCK/ss"
export MODEL_INSTALL_GPU_BUSY_GLOB="$TMP/no-gpu/gpu_busy_percent"
export MODEL_INSTALL_SPLIT_SEARCH=""
export MODEL_INSTALL_SMOKE_SETTLE=0
export MODEL_INSTALL_API_BASE="http://127.0.0.1:9"

cat >"$MOCK/llama-gguf-split" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${MI_SPLIT_LOG:-}" ]]; then
  printf '%s\n' "$*" >>"$MI_SPLIT_LOG"
fi
first=""
prev=""
out=""
for arg in "$@"; do
  if [[ "$prev" == "--merge" ]]; then
    first="$arg"
  fi
  prev="$arg"
  out="$arg"
done
if [[ "${MOCK_MERGE_FAIL:-}" == 1 ]]; then
  printf 'partial\n' >"$out"
  exit 1
fi
if [[ "${MOCK_MERGE_TINY:-}" == 1 ]]; then
  printf 'x' >"$out"
  exit 0
fi
bytes=0
if [[ -n "$first" ]]; then
  dir=$(dirname "$first")
  shopt -s nullglob
  for f in "$dir"/*-of-*.gguf; do
    s=$(stat -c '%s' "$f")
    bytes=$((bytes + s))
  done
  shopt -u nullglob
fi
(( bytes > 0 )) || bytes=1
truncate -s "$bytes" "$out"
EOF

cat >"$MOCK/hf" <<'EOF'
#!/usr/bin/env bash
printf 'hf should not run during fixture downloads\n' >>"${MOCK_LOG:?}"
exit 1
EOF

chmod +x "$MOCK/ollama" "$MOCK/llama-gguf-split" "$MOCK/hf"
cp "$MOCK/llama-gguf-split" "$TMP/llama-gguf-split.good"

write_fixture() {
  local dest="$1" tree="$2" model="$3"
  mkdir -p "$dest"
  printf '%s\n' "$tree" >"$dest/tree.json"
  printf '%s\n' "$model" >"$dest/model.json"
}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_file() {
  [[ -f "$1" ]] || fail "missing file $1"
}

assert_grep() {
  local file="$1" pattern="$2"
  grep -qE "$pattern" "$file" || fail "pattern not in $file: $pattern"
}

# --- single-file quant ---
SINGLE="$TMP/fix-single"
write_fixture "$SINGLE" \
  '[{"path":"Qwen3.6-35B-A3B-UD-IQ2_M.gguf","size":32,"type":"file"}]' \
  '{"sha":"abc123","cardData":{"license":"apache-2.0"}}'

ARCH="$TMP/archive"
export PATH="$MOCK:$PATH"
export MOCK_LOG="$TMP/log"
export MOCK_OLLAMA_VERSION="0.40.21"
: >"$MOCK_LOG"

out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$ARCH" pull "hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "dry-run did not resolve the single file"
printf '%s\n' "$out" | grep -q 'ollama-run: ollama run qwen3.6-35b-a3b:ud-iq2_m' || fail "dry-run missing ollama run line"
[[ ! -d "$ARCH" ]] || fail "dry-run created the archive"

MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$ARCH" archive "unsloth/Qwen3.6-35B-A3B-GGUF:Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
MODEL="$ARCH/unsloth/Qwen3.6-35B-A3B-GGUF"
assert_file "$MODEL/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
assert_file "$MODEL/SHA256SUMS"
assert_file "$MODEL/Modelfile"
assert_grep "$MODEL/Modelfile" '^FROM \./Qwen3\.6-35B-A3B-UD-IQ2_M\.gguf$'
assert_grep "$MODEL/Modelfile" '^PARAMETER num_ctx 65536$'
if grep -q '^RENDERER ' "$MODEL/Modelfile"; then
  fail "single-file Qwen3.6 Modelfile should not set RENDERER"
fi
if grep -q 'ollama create' "$MOCK_LOG"; then
  fail "archive must not call ollama create"
fi
(cd "$MODEL" && sha256sum -c SHA256SUMS >/dev/null)

# idempotent second archive
before=$(sha256sum "$MODEL/Qwen3.6-35B-A3B-UD-IQ2_M.gguf")
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$ARCH" archive "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'skip-download: Qwen3.6-35B-A3B-UD-IQ2_M.gguf' || fail "second archive did not skip"
after=$(sha256sum "$MODEL/Qwen3.6-35B-A3B-UD-IQ2_M.gguf")
[[ "$before" == "$after" ]] || fail "skip rewrote the file"

# --- split Qwen4 ---
SPLIT="$TMP/fix-split"
write_fixture "$SPLIT" \
  '[{"path":"UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf","size":4,"type":"file"},{"path":"UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf","size":8,"type":"file"}]' \
  '{"sha":"def456","cardData":{"license":"apache-2.0"}}'

: >"$MOCK_LOG"
export MOCK_OLLAMA_VERSION="0.40.0"
out=$(MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$ARCH" pull "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS")
printf '%s\n' "$out" | grep -q 'Ollama 0.40.0 is older than 0.40.21' || fail "missing Qwen4 version warning"
printf '%s\n' "$out" | grep -q 'Qwen4 on a BC-250 is untested' || fail "missing untested note"
printf '%s\n' "$out" | grep -q 'ollama-run: ollama run qwen4-35b-a3b:ud-iq2_xxs' || fail "missing run line"
printf '%s\n' "$out" | grep -q 'n-gram/engram' || fail "missing CPU split note"
grep -q '^create qwen4-35b-a3b:ud-iq2_xxs -f Modelfile$' "$MOCK_LOG" || fail "ollama create was not called"
Q4="$ARCH/unsloth/Qwen4-35B-A3B-GGUF"
assert_file "$Q4/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf"
assert_file "$Q4/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf"
assert_grep "$Q4/Modelfile" '^FROM \./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS\.gguf$'
assert_grep "$Q4/Modelfile" '^RENDERER qwen4$'
assert_grep "$Q4/Modelfile" '^PARSER qwen4$'
(cd "$Q4" && sha256sum -c SHA256SUMS >/dev/null)

# second pull skips download and merge
out=$(MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$ARCH" pull "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS")
printf '%s\n' "$out" | grep -q 'skip-download: UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf' || fail "no skip-download"
printf '%s\n' "$out" | grep -q 'skip-merge:' || fail "no skip-merge"

# offline load does not need hf
rm -f "$MOCK/hf"
out=$("$SCRIPT" --archive "$ARCH" load "$Q4")
printf '%s\n' "$out" | grep -q 'ollama-create: qwen4-35b-a3b:ud-iq2_xxs' || fail "load did not create"
if printf '%s\n' "$out" | grep -q 'hf should not run'; then
  fail "load called hf"
fi

# archive of a split without the merge tool still writes a commented Modelfile
rm -f "$MOCK/llama-gguf-split"
ARCH2="$TMP/archive2"
out=$(MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$ARCH2" archive "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" 2>&1)
Q4B="$ARCH2/unsloth/Qwen4-35B-A3B-GGUF"
assert_grep "$Q4B/Modelfile" '^# FROM \./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS\.gguf$'
assert_grep "$Q4B/Modelfile" 'llama-gguf-split --merge'
if grep -q '^FROM ' "$Q4B/Modelfile"; then
  fail "unmerged archive must not have a live FROM"
fi
printf '%s\n' "$out" | grep -q 'llama-gguf-split' || fail "archive did not explain the merge tool"

# --- MI-3: hf is no longer a dependency (acceptance 15) ---
# Real (non-fixture) path: curl does the listing AND the download; hf absent.
NOHF="$TMP/nohf"
mkdir -p "$NOHF"
cat >"$NOHF/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
case "$url" in
  */tree/*)
    cp "$fix/tree.json" "$out"
    ;;
  *.gguf*)
    head -c 32 /dev/zero | tr '\0' 'x' >"$out"
    ;;
  *)
    cp "$fix/model.json" "$out"
    ;;
esac
EOF
chmod +x "$NOHF/curl"
# PATH: every system tool (hf removed), the fake curl, and the mocked ollama
# from $MOCK so the post-download `ollama create` step is deterministic.
CLEANBIN="$TMP/nohf-bin"
mkdir -p "$CLEANBIN"
for f in /usr/bin/*; do
  if [[ -e "$f" ]]; then
    ln -sf "$f" "$CLEANBIN/${f##*/}" 2>/dev/null || true
  fi
done
rm -f "$CLEANBIN/hf" "$CLEANBIN/curl" "$CLEANBIN/ollama" "$CLEANBIN/llama-gguf-split"
ln -sf "$NOHF/curl" "$CLEANBIN/curl"
ln -sf "$MOCK/ollama" "$CLEANBIN/ollama"
# pull without hf succeeds: curl lists + downloads, size check passes
if ! out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$CLEANBIN" FIXTURE_FOR_CURL="$SINGLE" \
  "$SCRIPT" --archive "$TMP/no-hf" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/nohf-err"); then
  cat "$TMP/nohf-err"; fail "pull without hf should succeed via curl"
fi
assert_file "$TMP/no-hf/unsloth/Qwen3.6-35B-A3B-GGUF/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
assert_file "$TMP/no-hf/unsloth/Qwen3.6-35B-A3B-GGUF/SHA256SUMS"
if grep -q 'python-huggingface-hub' "$TMP/nohf-err"; then
  fail "hf install hint should not appear when curl is present"
fi

# neither curl nor wget: stop with install hints for both (MI-3 success #4)
NODEL="$TMP/no-curl-wget"
mkdir -p "$NODEL"
for f in /usr/bin/*; do
  if [[ -e "$f" ]]; then
    ln -sf "$f" "$NODEL/${f##*/}" 2>/dev/null || true
  fi
done
rm -f "$NODEL/hf" "$NODEL/curl" "$NODEL/wget" "$NODEL/ollama" "$NODEL/llama-gguf-split"
if env -u MODEL_INSTALL_FIXTURE_DIR PATH="$NODEL" \
  "$SCRIPT" --archive "$TMP/need-dl" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/need-dl-err"; then
  fail "pull without curl and wget should stop"
fi
grep -q 'neither .curl. nor .wget.' "$TMP/need-dl-err" || fail "missing no-downloader hint"
grep -q 'pacman -S curl' "$TMP/need-dl-err" || fail "missing curl install hint"
grep -q 'pacman -S wget' "$TMP/need-dl-err" || fail "missing wget install hint"

# --- MI-3: lfs.oid verification + .part resume (acceptance: verify, .part) ---

# Build a clean-bin PATH (no python3, no hf) with the system tools + the mocked
# ollama; the caller then overwrites $bin/curl with a test fake.
build_bin() {
  local bin="$1" f
  mkdir -p "$bin"
  for f in /usr/bin/*; do
    if [[ -e "$f" ]]; then
      ln -sf "$f" "$bin/${f##*/}" 2>/dev/null || true
    fi
  done
  rm -f "$bin/hf" "$bin/python3" "$bin/python" "$bin/ollama" "$bin/llama-gguf-split"
  rm -f "$bin/curl" "$bin/wget"   # caller installs a fake curl in their place
  ln -sf "$MOCK/ollama" "$bin/ollama"
  ln -sf "$MOCK/journalctl" "$bin/journalctl"
  ln -sf "$MOCK/systemctl" "$bin/systemctl"
  ln -sf "$MOCK/ss" "$bin/ss"
}

# (1) lfs.oid MATCH: the download is verified against lfs.oid, renamed to final,
# .part is gone, and it records a good SHA256SUMS entry.
VFIX="$TMP/fix-verify"
write_fixture "$VFIX" \
  '[{"path":"Qwen3.6-35B-A3B-UD-IQ2_M.gguf","size":18,"type":"file","lfs":{"oid":"1435f99ccfb2306ec9510dcda791805169bc4fdd9e8d939bd94959fde6977398","size":18,"pointerSize":135}}]' \
  '{"sha":"abc123","cardData":{"license":"apache-2.0"}}'
build_bin "$TMP/bin-match"
cat >"$TMP/bin-match/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
printf '%s' 'model-file-content' >"$out"
EOF
chmod +x "$TMP/bin-match/curl"
if ! out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-match" FIXTURE_FOR_CURL="$VFIX" \
  "$SCRIPT" --archive "$TMP/verify-match" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/verify-match-err"); then
  cat "$TMP/verify-match-err"; fail "lfs.oid match pull should succeed"
fi
VM="$TMP/verify-match/unsloth/Qwen3.6-35B-A3B-GGUF"
assert_file "$VM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
[[ ! -e "$VM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part" ]] || fail "match: .part should be renamed to final"
(cd "$VM" && sha256sum -c SHA256SUMS >/dev/null)

# (2) lfs.oid MISMATCH: verified hash differs from lfs.oid -> stop, name the file,
# delete the .part, leave no final file.
MFIX="$TMP/fix-mismatch"
write_fixture "$MFIX" \
  '[{"path":"Qwen3.6-35B-A3B-UD-IQ2_M.gguf","size":18,"type":"file","lfs":{"oid":"0000000000000000000000000000000000000000000000000000000000000000","size":18,"pointerSize":135}}]' \
  '{"sha":"abc123"}'
build_bin "$TMP/bin-mismatch"
cat >"$TMP/bin-mismatch/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
printf '%s' 'model-file-content' >"$out"
EOF
chmod +x "$TMP/bin-mismatch/curl"
if env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mismatch" FIXTURE_FOR_CURL="$MFIX" \
  "$SCRIPT" --archive "$TMP/verify-mismatch" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/verify-mismatch-err"; then
  fail "lfs.oid mismatch should stop"
fi
VM2="$TMP/verify-mismatch/unsloth/Qwen3.6-35B-A3B-GGUF"
[[ ! -e "$VM2/Qwen3.6-35B-A3B-UD-IQ2_M.gguf" ]] || fail "mismatch must not leave a final file"
[[ ! -e "$VM2/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part" ]] || fail "mismatch .part should be deleted"
grep -q 'Qwen3.6-35B-A3B-UD-IQ2_M.gguf' "$TMP/verify-mismatch-err" || fail "mismatch must name the file"
grep -q 'lfs.oid is 0000' "$TMP/verify-mismatch-err" || fail "mismatch must show the lfs.oid"

# (3) resume from .part: first pass leaves a partial .part and stops; second pass
# resumes and the combined file verifies against lfs.oid.
RFIX="$TMP/fix-resume"
write_fixture "$RFIX" \
  '[{"path":"Qwen3.6-35B-A3B-UD-IQ2_M.gguf","size":10,"type":"file","lfs":{"oid":"efe8741ae515a0e140e6b0e8e49085c8c6d16b60cdab231e1d378b0f03fb6345","size":10,"pointerSize":135}}]' \
  '{"sha":"abc123"}'
build_bin "$TMP/bin-resume"
cat >"$TMP/bin-resume/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
if [[ -e "$out" ]]; then printf '%s' 'PART2' >>"$out"; else printf '%s' 'PART1' >"$out"; exit 1; fi
EOF
chmod +x "$TMP/bin-resume/curl"
ARCH3="$TMP/verify-resume"
env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-resume" FIXTURE_FOR_CURL="$RFIX" \
  "$SCRIPT" --archive "$ARCH3" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/resume1-err" || true
RM="$ARCH3/unsloth/Qwen3.6-35B-A3B-GGUF"
if [[ ! -f "$RM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf" ]]; then
  [[ -e "$RM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part" ]] || { cat "$TMP/resume1-err"; fail "resume: expected a partial .part after first pass"; }
  env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-resume" FIXTURE_FOR_CURL="$RFIX" \
    "$SCRIPT" --archive "$ARCH3" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/resume2-err" \
    || { cat "$TMP/resume2-err"; fail "resume: second pass should complete the download"; }
fi
assert_file "$RM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
[[ ! -e "$RM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part" ]] || fail "resume .part should be renamed to final"
(cd "$RM" && sha256sum -c SHA256SUMS >/dev/null)

# --- MI-2: CLI surface ---

# --version and --help work standalone (empty cwd)
out=$(cd /tmp && "$SCRIPT" --version)
[[ "$out" == "model-install 1.8.0" ]] || fail "--version: got: $out"
out=$(cd /tmp && "$SCRIPT" --help)
for word in pull archive load "Reference format" "--profile" "--test" "--archive" "Dependencies" "raw.githubusercontent.com"; do
  printf '%s\n' "$out" | grep -qF -- "$word" || fail "--help missing: $word"
done
printf '%s\n' "$out" | grep -qF "headless" || fail "--help missing profile values"

# no subcommand: usage, exit 1
if out=$(cd /tmp && "$SCRIPT" 2>"$TMP/no-cmd-err"); then
  fail "no subcommand should exit 1"
fi
grep -q 'model-install' "$TMP/no-cmd-err" || true
out=$(cd /tmp && "$SCRIPT" 2>&1) || true
printf '%s\n' "$out" | grep -q 'model-install' || fail "no subcommand should show usage"

# ref parsing: acceptance 2 — all three forms resolve to the same files
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/p1" pull "hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "ref form hf.co/ did not resolve"
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/p2" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "ref form bare did not resolve"
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/p3" pull "https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "ref form https URL did not resolve"

# bad ref shapes: stop and show the expected form
for badref in "unsloth/Qwen3.6-35B-A3B-GGUF" "unsloth:UD-IQ2_M" "unsloth/Qwen3.6-35B-A3B-GGUF:"; do
  if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
    "$SCRIPT" --dry-run --archive "$TMP/badr" pull "$badref" 2>"$TMP/badr-err"); then
    fail "bad ref should stop: $badref"
  fi
  grep -qF -- 'org>/<repo>:<tag>' "$TMP/badr-err" || fail "bad ref should show expected form: $badref"
done

# tag resolution: acceptance 3 — exact file, quant tag, quant subfolder
# restore the merge tool (removed by the earlier unmerged-split section)
cat >"$MOCK/llama-gguf-split" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${MI_SPLIT_LOG:-}" ]]; then
  printf '%s\n' "$*" >>"$MI_SPLIT_LOG"
fi
first=""
prev=""
out=""
for arg in "$@"; do
  if [[ "$prev" == "--merge" ]]; then
    first="$arg"
  fi
  prev="$arg"
  out="$arg"
done
if [[ "${MOCK_MERGE_FAIL:-}" == 1 ]]; then
  printf 'partial\n' >"$out"
  exit 1
fi
if [[ "${MOCK_MERGE_TINY:-}" == 1 ]]; then
  printf 'x' >"$out"
  exit 0
fi
bytes=0
if [[ -n "$first" ]]; then
  dir=$(dirname "$first")
  shopt -s nullglob
  for f in "$dir"/*-of-*.gguf; do
    s=$(stat -c '%s' "$f")
    bytes=$((bytes + s))
  done
  shopt -u nullglob
fi
(( bytes > 0 )) || bytes=1
truncate -s "$bytes" "$out"
EOF
chmod +x "$MOCK/llama-gguf-split"
# exact .gguf file name
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/t1" pull "unsloth/Qwen3.6-35B-A3B-GGUF:Qwen3.6-35B-A3B-UD-IQ2_M.gguf")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "exact .gguf tag did not resolve"
# quant tag (loose/-suffix match)
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/t2" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M")
printf '%s\n' "$out" | grep -q 'resolve: Qwen3.6-35B-A3B-UD-IQ2_M.gguf 32' || fail "quant tag did not resolve"

# quant subfolder match: split set selected as a whole (both shards)
out=$(MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --dry-run --archive "$TMP/t3" pull "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS")
printf '%s\n' "$out" | grep -q 'resolve: UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf 4' || fail "subfolder split shard 1 did not resolve"
printf '%s\n' "$out" | grep -q 'resolve: UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf 8' || fail "subfolder split shard 2 did not resolve"

# missing shard in the listing: stop and name the missing shard (spec L70)
MISSING="$TMP/fix-missing"
write_fixture "$MISSING" \
  '[{"path":"UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf","size":8,"type":"file"}]' \
  '{"sha":"def456"}'
if out=$(MODEL_INSTALL_FIXTURE_DIR="$MISSING" \
  "$SCRIPT" --dry-run --archive "$TMP/m1" pull "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" 2>&1); then
  fail "missing shard should stop"
fi
printf '%s\n' "$out" | grep -q 'incomplete split set' || fail "missing shard should say incomplete split set"
printf '%s\n' "$out" | grep -q 'UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf' || fail "missing shard should be named"

# tag matching several quants stops and lists the candidates (never guesses)
AMBIG="$TMP/fix-ambig"
write_fixture "$AMBIG" \
  '[{"path":"Qwen4-35B-A3B-IQ2_XXS.gguf","size":4,"type":"file"},{"path":"Qwen4-35B-A3B-Abliterated-IQ2_XXS.gguf","size":4,"type":"file"}]' \
  '{"sha":"def456"}'
if out=$(MODEL_INSTALL_FIXTURE_DIR="$AMBIG" \
  "$SCRIPT" --dry-run --archive "$TMP/t4" pull "unsloth/Qwen4-35B-A3B-GGUF:IQ2_XXS" 2>"$TMP/amb-err"); then
  fail "ambiguous tag should stop"
fi
grep -q 'Qwen4-35B-A3B-IQ2_XXS.gguf' "$TMP/amb-err" || fail "ambiguous error should list the first candidate"
grep -q 'Qwen4-35B-A3B-Abliterated-IQ2_XXS.gguf' "$TMP/amb-err" || fail "ambiguous error should list the second candidate"

# unknown tag: stop and list the repo's GGUF files
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/t5" pull "unsloth/Qwen3.6-35B-A3B-GGUF:Q8" 2>"$TMP/no-err"); then
  fail "unknown tag should stop"
fi
grep -q 'Qwen3.6-35B-A3B-UD-IQ2_M.gguf' "$TMP/no-err" || fail "unknown tag should list repo files"

# error rows
# --profile not headless|gui: stop, list the two names
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/e1" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --profile turbo 2>"$TMP/e1-err"); then
  fail "bad --profile should stop"
fi
grep -q 'headless' "$TMP/e1-err" || fail "bad --profile should list headless"
grep -q 'gui' "$TMP/e1-err" || fail "bad --profile should list gui"

# --test on archive: stop
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/e2" archive "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --test 2>"$TMP/e2-err"); then
  fail "--test on archive should stop"
fi
grep -q 'pull' "$TMP/e2-err" || fail "--test on archive error should name pull"
grep -q 'load' "$TMP/e2-err" || fail "--test on archive error should name load"

# --note with / or @: stop, ask for a short label
for badnote in "a/b" "user@host"; do
  if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
    "$SCRIPT" --dry-run --archive "$TMP/e3" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --test --note "$badnote" 2>"$TMP/e3-err"); then
    fail "bad --note should stop: $badnote"
  fi
  grep -q 'label' "$TMP/e3-err" || fail "--note error should ask for a short label"
done

# --test on pull and load is accepted (validated, passes through in v1)
out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/e4" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --test --note "ollama only")
[[ -n "$out" ]] || fail "pull --test should pass validation"

# --- MI-4: idempotency (spec L218-224, acceptance 9) ---

MI4_REF="unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M"

# counting curl mock: logs every invocation, then serves the fixture
counting_curl() {
  local bin="$1"
  cat >"$bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${MI_CURL_LOG:?}"
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
printf '%s' 'model-file-content' >"$out"
EOF
  chmod +x "$bin/curl"
}

# (a) complete, verified archive -> re-run makes zero network calls (spec L221)
build_bin "$TMP/bin-mi4a"
counting_curl "$TMP/bin-mi4a"
export MI_CURL_LOG="$TMP/mi4a-curl.log"
: >"$MI_CURL_LOG"
if ! env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4a" FIXTURE_FOR_CURL="$VFIX" \
  "$SCRIPT" --archive "$TMP/mi4a" pull "$MI4_REF" 2>"$TMP/mi4a-r1-err"; then
  cat "$TMP/mi4a-r1-err"; fail "MI4a: first pull should succeed"
fi
AM="$TMP/mi4a/unsloth/Qwen3.6-35B-A3B-GGUF"
assert_file "$AM/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
(cd "$AM" && sha256sum -c SHA256SUMS >/dev/null)
n1=$(wc -l <"$MI_CURL_LOG")
[[ "$n1" -ge 1 ]] || fail "MI4a: first pull should use the network (got $n1 calls)"
: >"$MI_CURL_LOG"
if ! out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4a" FIXTURE_FOR_CURL="$VFIX" \
  "$SCRIPT" --archive "$TMP/mi4a" pull "$MI4_REF" 2>&1); then
  printf '%s\n' "$out"; fail "MI4a: second pull should succeed offline"
fi
n2=$(wc -l <"$MI_CURL_LOG")
[[ "$n2" -eq 0 ]] || { cat "$MI_CURL_LOG"; fail "MI4a: second pull made $n2 network call(s)"; }
printf '%s\n' "$out" | grep -q 'offline: local archive passed SHA256SUMS' || fail "MI4a: missing offline message"
printf '%s\n' "$out" | grep -q 'skip-download: Qwen3.6-35B-A3B-UD-IQ2_M.gguf' || fail "MI4a: missing skip-download"
printf 'MI4(a) ok: verified archive re-runs with zero network calls\n'

# (b) truncated file with size-only match -> refused, names the file, no network
MB="$TMP/mi4b/unsloth/Qwen3.6-35B-A3B-GGUF"
mkdir -p "$MB"
head -c 18 /dev/zero | tr '\0' 'x' >"$MB/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
good=$(printf '%s' 'model-file-content' | sha256sum | awk '{print $1}')
printf '%s  %s\n' "$good" "Qwen3.6-35B-A3B-UD-IQ2_M.gguf" >"$MB/SHA256SUMS"
printf 'FROM ./Qwen3.6-35B-A3B-UD-IQ2_M.gguf\n# ollama name: qwen3.6-35b-a3b:ud-iq2_m\n' >"$MB/Modelfile"
: >"$MI_CURL_LOG"
if out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4a" FIXTURE_FOR_CURL="$VFIX" \
  "$SCRIPT" --archive "$TMP/mi4b" pull "$MI4_REF" 2>&1); then
  printf '%s\n' "$out"; fail "MI4b: corrupt archive should be refused"
fi
printf '%s\n' "$out" | grep -q 'Qwen3.6-35B-A3B-UD-IQ2_M.gguf: FAILED' || fail "MI4b: missing sha256sum -c FAILED line"
printf '%s\n' "$out" | grep -q 'corrupt or truncated' || fail "MI4b: error must say corrupt or truncated"
[[ -s "$MI_CURL_LOG" ]] && { cat "$MI_CURL_LOG"; fail "MI4b: refused run must not touch the network"; }
printf 'MI4(b) ok: size-matching but corrupted file refused (sha256sum -c FAILED)\n'

# (c) sha mismatch with no Modelfile -> listing allowed, file refused by name
MC="$TMP/mi4c/unsloth/Qwen3.6-35B-A3B-GGUF"
mkdir -p "$MC"
head -c 18 /dev/zero | tr '\0' 'x' >"$MC/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
printf '%s  %s\n' "$good" "Qwen3.6-35B-A3B-UD-IQ2_M.gguf" >"$MC/SHA256SUMS"
: >"$MI_CURL_LOG"
if out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4a" FIXTURE_FOR_CURL="$VFIX" \
  "$SCRIPT" --archive "$TMP/mi4c" pull "$MI4_REF" 2>&1); then
  printf '%s\n' "$out"; fail "MI4c: mismatched file should be refused"
fi
printf '%s\n' "$out" | grep -q 'Qwen3.6-35B-A3B-UD-IQ2_M.gguf' || fail "MI4c: error must name the file"
printf '%s\n' "$out" | grep -q 'corrupt or truncated' || fail "MI4c: error must say corrupt or truncated"
n=$(wc -l <"$MI_CURL_LOG")
[[ "$n" -le 1 ]] || fail "MI4c: expected at most the listing call, got $n"   # v1.7 refuses before any network call
printf 'MI4(c) ok: sha mismatch refused, naming the file\n'

# (d) .part present -> never recorded in SHA256SUMS; resume completes
build_bin "$TMP/bin-mi4d"
cat >"$TMP/bin-mi4d/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${MI_CURL_LOG:?}"
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
if [[ -e "$out" ]]; then printf '%s' 'PART2' >>"$out"; else printf '%s' 'PART1' >"$out"; exit 1; fi
EOF
chmod +x "$TMP/bin-mi4d/curl"
MD="$TMP/mi4d/unsloth/Qwen3.6-35B-A3B-GGUF"
env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4d" FIXTURE_FOR_CURL="$RFIX" \
  "$SCRIPT" --archive "$TMP/mi4d" pull "$MI4_REF" 2>"$TMP/mi4d-r1-err" || true
assert_file "$MD/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part"
[[ ! -e "$MD/Qwen3.6-35B-A3B-UD-IQ2_M.gguf" ]] || fail "MI4d: partial pass left a final file"
if [[ -f "$MD/SHA256SUMS" ]]; then
  grep -q '\.part' "$MD/SHA256SUMS" && fail "MI4d: .part recorded in SHA256SUMS"
fi
env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4d" FIXTURE_FOR_CURL="$RFIX" \
  "$SCRIPT" --archive "$TMP/mi4d" pull "$MI4_REF" 2>"$TMP/mi4d-r2-err" \
  || { cat "$TMP/mi4d-r2-err"; fail "MI4d: resume should complete"; }
assert_file "$MD/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
[[ ! -e "$MD/Qwen3.6-35B-A3B-UD-IQ2_M.gguf.part" ]] || fail "MI4d: .part should be renamed to final"
grep -q '\.part' "$MD/SHA256SUMS" && fail "MI4d: .part recorded in SHA256SUMS"
(cd "$MD" && sha256sum -c SHA256SUMS >/dev/null)
printf 'MI4(d) ok: .part never recorded in SHA256SUMS; resume completes\n'

# (e) an existing valid merged file is never re-merged (spec L224)
build_bin "$TMP/bin-mi4e"
cat >"$TMP/bin-mi4e/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${MI_CURL_LOG:?}"
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == */tree/* ]]; then cp "$fix/tree.json" "$out"; exit 0; fi
base="${url##*/}"
size=$(awk -v b="$base" 'BEGIN{RS="\\}\\,"} index($0,b){ if (match($0, /"size":[0-9]+/)) { print substr($0, RSTART+7, RLENGTH-7); exit } }' "$fix/tree.json")
head -c "$size" /dev/zero >"$out"
EOF
chmod +x "$TMP/bin-mi4e/curl"
cat >"$TMP/bin-mi4e/llama-gguf-split" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${MI_SPLIT_LOG:-}" ]]; then
  printf '%s\n' "$*" >>"$MI_SPLIT_LOG"
fi
first=""
prev=""
out=""
for arg in "$@"; do
  if [[ "$prev" == "--merge" ]]; then
    first="$arg"
  fi
  prev="$arg"
  out="$arg"
done
if [[ "${MOCK_MERGE_FAIL:-}" == 1 ]]; then
  printf 'partial\n' >"$out"
  exit 1
fi
if [[ "${MOCK_MERGE_TINY:-}" == 1 ]]; then
  printf 'x' >"$out"
  exit 0
fi
bytes=0
if [[ -n "$first" ]]; then
  dir=$(dirname "$first")
  shopt -s nullglob
  for f in "$dir"/*-of-*.gguf; do
    s=$(stat -c '%s' "$f")
    bytes=$((bytes + s))
  done
  shopt -u nullglob
fi
(( bytes > 0 )) || bytes=1
truncate -s "$bytes" "$out"
EOF
chmod +x "$TMP/bin-mi4e/llama-gguf-split"
export MI_SPLIT_LOG="$TMP/mi4e-split.log"
: >"$MI_CURL_LOG"; : >"$MI_SPLIT_LOG"
Q4REF="unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS"
if ! env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4e" FIXTURE_FOR_CURL="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi4e" pull "$Q4REF" 2>"$TMP/mi4e-r1-err"; then
  cat "$TMP/mi4e-r1-err"; fail "MI4e: first split pull should succeed"
fi
EM="$TMP/mi4e/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS"
assert_file "$EM/Qwen4-35B-A3B-UD-IQ2_XXS.gguf"
n=$(wc -l <"$MI_SPLIT_LOG")
[[ "$n" -eq 1 ]] || fail "MI4e: expected exactly one merge on first pull, got $n"
: >"$MI_CURL_LOG"; : >"$MI_SPLIT_LOG"
if ! out=$(env -u MODEL_INSTALL_FIXTURE_DIR PATH="$TMP/bin-mi4e" FIXTURE_FOR_CURL="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi4e" pull "$Q4REF" 2>&1); then
  printf '%s\n' "$out"; fail "MI4e: second split pull should succeed offline"
fi
n=$(wc -l <"$MI_SPLIT_LOG")
[[ "$n" -eq 0 ]] || { cat "$MI_SPLIT_LOG"; fail "MI4e: valid merged file was re-merged"; }
n2=$(wc -l <"$MI_CURL_LOG")
[[ "$n2" -eq 0 ]] || fail "MI4e: second pull made $n2 network call(s)"
printf 'MI4(e) ok: valid merged file not re-merged; zero network on re-run\n'

unset MI_CURL_LOG MI_SPLIT_LOG

# --- MI-5: --profile presets + Modelfile generation (spec L124-140, L178-216, acceptance 16) ---

MI5_REF="unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS"

# (a) pull --profile headless: golden Modelfile (name comment, relative FROM,
# preset line, profile comment, Qwen4 family lines)
MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi5a" pull "$MI5_REF" --profile headless >/dev/null
MF5A="$TMP/mi5a/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5A" '^# ollama name: qwen4-35b-a3b:ud-iq2_xxs$'
assert_grep "$MF5A" '^FROM \./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS\.gguf$'
assert_grep "$MF5A" '^PARAMETER num_ctx 65536$'
assert_grep "$MF5A" '^# profile: headless$'
assert_grep "$MF5A" '^RENDERER qwen4$'
assert_grep "$MF5A" '^PARSER qwen4$'
if grep -q 'shares memory' "$MF5A"; then
  fail "MI5a: headless must not carry the gui note"
fi
printf 'MI5(a) ok: headless Modelfile has preset lines + Qwen4 family lines\n'

# (b) pull --profile gui: gui preset + shared-memory note, no headless trace
MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi5b" pull "$MI5_REF" --profile gui >/dev/null
MF5B="$TMP/mi5b/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5B" '^# profile: gui$'
assert_grep "$MF5B" '^# shares memory with the desktop$'
assert_grep "$MF5B" '^PARAMETER num_ctx 65536$'
if grep -q '# profile: headless' "$MF5B"; then
  fail "MI5b: gui Modelfile must not say headless"
fi
printf 'MI5(b) ok: gui Modelfile has gui preset + shared-memory note\n'

# (c) no --profile: today's behavior — preset num_ctx, no profile comment,
# non-Qwen4 family keeps Ollama defaults (no RENDERER/PARSER)
MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/mi5c" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" >/dev/null
MF5C="$TMP/mi5c/unsloth/Qwen3.6-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5C" '^PARAMETER num_ctx 65536$'
if grep -q '# profile:' "$MF5C"; then
  fail "MI5c: no --profile, so no profile comment"
fi
if grep -qE '^RENDERER |^PARSER ' "$MF5C"; then
  fail "MI5c: non-Qwen4 family keeps Ollama defaults"
fi
printf 'MI5(c) ok: no --profile keeps today behavior (no profile comment, no family lines)\n'

# (d) --num-ctx overrides the profile preset; standalone --num-ctx adds no comment
MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi5d" pull "$MI5_REF" --profile headless --num-ctx 32768 >/dev/null
MF5D="$TMP/mi5d/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5D" '^PARAMETER num_ctx 32768$'
assert_grep "$MF5D" '^# profile: headless$'
MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/mi5d2" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --num-ctx 4096 >/dev/null
MF5D2="$TMP/mi5d2/unsloth/Qwen3.6-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5D2" '^PARAMETER num_ctx 4096$'
if grep -q '# profile:' "$MF5D2"; then
  fail "MI5d: standalone --num-ctx must not add a profile comment"
fi
printf 'MI5(d) ok: --num-ctx overrides the profile preset value\n'

# (e) --renderer/--parser override the family lines (and work on other families)
MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi5e" pull "$MI5_REF" --profile headless --renderer llama --parser llama >/dev/null
MF5E="$TMP/mi5e/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5E" '^RENDERER llama$'
assert_grep "$MF5E" '^PARSER llama$'
MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/mi5e2" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --renderer llama >/dev/null
MF5E2="$TMP/mi5e2/unsloth/Qwen3.6-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5E2" '^RENDERER llama$'
if grep -qE '^PARSER ' "$MF5E2"; then
  fail "MI5e: unset --parser must stay unset"
fi
printf 'MI5(e) ok: --renderer/--parser override (Qwen4 defaults and non-Qwen4)\n'

# (f) --profile on archive: stop, naming pull and load
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --dry-run --archive "$TMP/e5" archive "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" --profile headless 2>"$TMP/e5-err"); then
  fail "MI5f: --profile on archive should stop"
fi
grep -q 'pull' "$TMP/e5-err" || fail "MI5f: error should name pull"
grep -q 'load' "$TMP/e5-err" || fail "MI5f: error should name load"
printf 'MI5(f) ok: --profile on archive rejected (pull and load only)\n'

# (g) load --profile headless rewrites the folder Modelfile (offline path)
out=$("$SCRIPT" --archive "$TMP/mi5c" load "$TMP/mi5c/unsloth/Qwen3.6-35B-A3B-GGUF" --profile headless)
printf '%s\n' "$out" | grep -q 'ollama-create: qwen3.6-35b-a3b:ud-iq2_m' || fail "MI5g: load did not create"
MF5G="$TMP/mi5c/unsloth/Qwen3.6-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5G" '^# profile: headless$'
assert_grep "$MF5G" '^PARAMETER num_ctx 65536$'
printf 'MI5(g) ok: load --profile rewrites the Modelfile with the preset\n'

# (h) load --num-ctx rewrites the num_ctx line; profile comment is preserved
out=$("$SCRIPT" --archive "$TMP/mi5a" load "$TMP/mi5a/unsloth/Qwen4-35B-A3B-GGUF" --num-ctx 131072)
MF5H="$TMP/mi5a/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5H" '^PARAMETER num_ctx 131072$'
assert_grep "$MF5H" '^# profile: headless$'
printf 'MI5(h) ok: load --num-ctx overrides the preset line\n'

# (i) unmerged split with --profile: commented FROM + merge command + profile preset
rm -f "$MOCK/llama-gguf-split"
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi5i" pull "$MI5_REF" --profile headless 2>&1); then
  fail "MI5i: unmerged pull should stop until the shards are merged"
fi
MF5I="$TMP/mi5i/unsloth/Qwen4-35B-A3B-GGUF/Modelfile"
assert_grep "$MF5I" '^# FROM \./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS\.gguf$'
assert_grep "$MF5I" 'llama-gguf-split --merge'
assert_grep "$MF5I" '^# profile: headless$'
assert_grep "$MF5I" '^RENDERER qwen4$'
if grep -q '^FROM ' "$MF5I"; then
  fail "MI5i: unmerged Modelfile must not have a live FROM"
fi
printf '%s\n' "$out" | grep -q 'llama-gguf-split' || fail "MI5i: error should name the merge tool"
printf 'MI5(i) ok: unmerged split keeps commented FROM + profile preset + merge instructions\n'

# --- MI-6: --test end-to-end metrics flow (spec "Metrics test"; error table rows) ---
# Fake curl for the local API: serves /api/generate (POST, -o) and /api/ps
# (GET, stdout); anything else fails like a server that is down.
mi6_curl_ok() { # bin
  cat >"$1" <<'EOF'
#!/usr/bin/env bash
set -u
out=""
url=""
prev=""
for a in "$@"; do
  if [[ "$prev" == "-o" ]]; then
    out="$a"
  fi
  case "$a" in
    http*) url="$a" ;;
  esac
  prev="$a"
done
if [[ -n "$out" && -n "${MODEL_INSTALL_TEST_JSON:-}" && "$url" == */api/generate ]]; then
  cp "${MODEL_INSTALL_TEST_JSON}" "$out"
  exit 0
fi
if [[ -z "$out" && -n "${MODEL_INSTALL_PS_JSON:-}" && "$url" == */api/ps ]]; then
  cat "${MODEL_INSTALL_PS_JSON}"
  exit 0
fi
printf 'curl: (7) Failed to connect to localhost\n' >&2
exit 7
EOF
  chmod +x "$1"
}

mi6_curl_down() { # bin
  cat >"$1" <<'EOF'
#!/usr/bin/env bash
printf 'curl: (7) Failed to connect to localhost\n' >&2
exit 7
EOF
  chmod +x "$1"
}

MI6_MODEL="qwen3.6-35b-a3b:ud-iq2_m"
MI6_REF="unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M"
MI6_MODEL_DIR="unsloth/Qwen3.6-35B-A3B-GGUF"
GOK="$TMP/gen-ok.json"
printf '{"model":"%s","response":"The capital of France is Paris.","done":true,"eval_count":27,"prompt_eval_count":9,"prompt_eval_duration":500000000,"eval_duration":1350000000,"load_duration":25000000}\n' "$MI6_MODEL" >"$GOK"
PSOK="$TMP/ps-ok.json"
printf '{"models":[{"name":"%s","size":32212254720},{"name":"%s","processor":"100%% GPU"}]}\n' "$MI6_MODEL" "$MI6_MODEL" >"$PSOK"

# (a) pull --test: probe, validation, results file (12 keys, OPSEC), note written
# Qwen4 downgrade test (MI4) left the mock at 0.40.0 — MI6 asserts the full
# version, so restore it here.
export MOCK_OLLAMA_VERSION="0.40.21"
T6A="$TMP/t6a-bin"
mkdir -p "$T6A"
cp -a "$MOCK/ollama" "$T6A/"
mi6_curl_ok "$T6A/curl"
M6A="$TMP/m6a"
if ! out=$(PATH="$T6A:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" MODEL_INSTALL_TEST_JSON="$GOK" MODEL_INSTALL_PS_JSON="$PSOK" \
  "$SCRIPT" --archive "$M6A" pull "$MI6_REF" --test --note "ollama only" 2>"$TMP/m6a-err"); then
  cat "$TMP/m6a-err"
  fail "MI6a: pull --test should pass"
fi
printf '%s\n' "$out" | grep -q 'metrics test: PASS' || fail "MI6a: expected a PASS line"
RF6A=$(find "$M6A/$MI6_MODEL_DIR/results/" -maxdepth 1 -type f 2>/dev/null | head -n 1)
RF6A="${RF6A##*/}"
F6A="$M6A/$MI6_MODEL_DIR/results/$RF6A"
[[ -n "$RF6A" && -f "$F6A" ]] || fail "MI6a: results file missing in $M6A/$MI6_MODEL_DIR/results/"
[[ $(grep -c '^[a-z0-9_]*=' "$F6A") -eq 12 ]] || fail "MI6a: results file should have exactly 12 keys"
assert_grep "$F6A" '^model_ref=unsloth/Qwen3\.6-35B-A3B-GGUF:UD-IQ2_M$'
assert_grep "$F6A" '^quant=UD-IQ2_M$'
assert_grep "$F6A" '^ollama_version=0\.40\.21$'
assert_grep "$F6A" '^context=65536$'
assert_grep "$F6A" '^eval_rate_tok_s=20\.0$'
assert_grep "$F6A" '^prompt_eval_rate_tok_s=18\.0$'
assert_grep "$F6A" '^load_duration_ms=25$'
assert_grep "$F6A" '^processor=100% GPU$'
assert_grep "$F6A" '^size=30\.0 GB$'
assert_grep "$F6A" '^note=ollama only$'
assert_grep "$F6A" '^profile='
assert_grep "$F6A" '^file_sha256=[0-9a-f]{64}$'
if grep -qE '/home/|~/|/Users/' "$F6A"; then
  fail "MI6a: OPSEC — a home directory appeared in the results file"
fi
if grep -qiE 'http' "$F6A"; then
  fail "MI6a: OPSEC — a URL appeared in the results file"
fi
assert_file "$M6A/$MI6_MODEL_DIR/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
printf 'MI6(a) ok: pull --test writes a 12-key OPSEC results file\n'

# (b) generate request fails (server down): stop, archive kept, no results file
T6B="$TMP/t6b-bin"
mkdir -p "$T6B"
cp -a "$MOCK/ollama" "$T6B/"
mi6_curl_down "$T6B/curl"
M6B="$TMP/m6b"
if out=$(PATH="$T6B:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$M6B" pull "$MI6_REF" --test 2>"$TMP/m6b-err"); then
  fail "MI6b: pull --test should stop when the API is unreachable"
fi
grep -q 'generate request' "$TMP/m6b-err" || fail "MI6b: error should name the generate request"
grep -q 'archive is kept' "$TMP/m6b-err" || fail "MI6b: error should say the archive is kept"
printf '%s\n' "$out" | grep -q 'ollama serve' || fail "MI6b: should say to start the server"
[[ ! -e "$M6B/$MI6_MODEL_DIR/results" ]] || fail "MI6b: no results file when the test fails"
assert_file "$M6B/$MI6_MODEL_DIR/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
printf 'MI6(b) ok: unreachable API keeps the archive and names the fix\n'

# (c) done != true: stop, archive kept, no results file
GNOTDONE="$TMP/gen-notdone.json"
printf '{"model":"%s","response":"","done":false,"eval_count":0}\n' "$MI6_MODEL" >"$GNOTDONE"
T6C="$TMP/t6c-bin"
mkdir -p "$T6C"
cp -a "$MOCK/ollama" "$T6C/"
mi6_curl_ok "$T6C/curl"
M6C="$TMP/m6c"
if out=$(PATH="$T6C:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" MODEL_INSTALL_TEST_JSON="$GNOTDONE" \
  "$SCRIPT" --archive "$M6C" pull "$MI6_REF" --test 2>"$TMP/m6c-err"); then
  fail "MI6c: done=false should stop the test"
fi
grep -q 'done is false' "$TMP/m6c-err" || fail "MI6c: error should report the done value"
grep -q 'archive is kept' "$TMP/m6c-err" || fail "MI6c: error should say the archive is kept"
[[ ! -e "$M6C/$MI6_MODEL_DIR/results" ]] || fail "MI6c: no results file when done=false"
assert_file "$M6C/$MI6_MODEL_DIR/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
printf 'MI6(c) ok: done=false stops and keeps the archive\n'

# (d) response misses the expected answer: stop, archive kept, no results file
GWRONG="$TMP/gen-wrong.json"
printf '{"model":"%s","response":"The capital of France is Berlin.","done":true,"eval_count":5,"eval_duration":1000000000}\n' "$MI6_MODEL" >"$GWRONG"
T6D="$TMP/t6d-bin"
mkdir -p "$T6D"
cp -a "$MOCK/ollama" "$T6D/"
mi6_curl_ok "$T6D/curl"
M6D="$TMP/m6d"
if out=$(PATH="$T6D:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" MODEL_INSTALL_TEST_JSON="$GWRONG" \
  "$SCRIPT" --archive "$M6D" pull "$MI6_REF" --test 2>"$TMP/m6d-err"); then
  fail "MI6d: a wrong answer should fail the test"
fi
grep -q 'Paris' "$TMP/m6d-err" || fail "MI6d: error should name the expected answer"
grep -q 'archive is kept' "$TMP/m6d-err" || fail "MI6d: error should say the archive is kept"
[[ ! -e "$M6D/$MI6_MODEL_DIR/results" ]] || fail "MI6d: no results file on failure"
printf 'MI6(d) ok: wrong answer fails the test, archive kept\n'

# --- MI-7: full error-case table coverage (spec "Error cases") ---
# Each test below maps to one row of the spec error table.

# (a) Repo not found (404): stops, names the repo, hints to check it
mkdir -p "$TMP/t7a-bin"
cp -a "$MOCK/ollama" "$TMP/t7a-bin/"
cat >"$TMP/t7a-bin/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl: (22) The requested URL returned error: 404\n' >&2
exit 22
EOF
chmod +x "$TMP/t7a-bin/curl"
if out=$(PATH="$TMP/t7a-bin:$PATH" \
  "$SCRIPT" --archive "$TMP/m7a" pull "unsloth/NoSuchRepo-404:Q4_K_M" 2>"$TMP/m7a-err"); then
  fail "MI7a: a 404 repo should stop"
fi
grep -q 'could not list' "$TMP/m7a-err" || fail "MI7a: error should report the failed listing"
grep -q 'huggingface.co/api/models/unsloth/NoSuchRepo-404' "$TMP/m7a-err" || fail "MI7a: error should name the repo in the URL"
[[ ! -d "$TMP/m7a/unsloth/NoSuchRepo-404" ]] || fail "MI7a: no archive folder on a 404"
printf 'MI7(a) ok: repo 404 stops, names the repo\n'

# (b) ollama not on PATH: pull stops with the exact create command; the
# archive is kept and a re-run after installing ollama completes it.
# Clean bin dir (like the no-curl test): /usr/bin may have a real ollama.
NODEL2="$TMP/t7b-bin"
mkdir -p "$NODEL2"
for f in /usr/bin/*; do
  if [[ -e "$f" ]]; then
    ln -sf "$f" "$NODEL2/${f##*/}" 2>/dev/null || true
  fi
done
rm -f "$NODEL2/ollama"
if out=$(env PATH="$NODEL2" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/m7b" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/m7b-err"); then
  fail "MI7b: pull without ollama should stop"
fi
grep -q 'ollama is not on PATH' "$TMP/m7b-err" || fail "MI7b: error should say ollama is missing"
grep -q 'ollama create qwen3.6-35b-a3b:ud-iq2_m -f Modelfile' "$TMP/m7b-err" || fail "MI7b: error should give the create command"
assert_file "$TMP/m7b/unsloth/Qwen3.6-35B-A3B-GGUF/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
assert_file "$TMP/m7b/unsloth/Qwen3.6-35B-A3B-GGUF/Modelfile"
MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/m7b" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" >/dev/null \
  || fail "MI7b: re-run with ollama present should complete"
printf 'MI7(b) ok: pull without ollama stops; archive kept; re-run works\n'

# (c) Insufficient disk space: stops BEFORE the download, names the
# folder and both numbers (v1)
mkdir -p "$TMP/t7c-bin"
cp -a "$MOCK/ollama" "$TMP/t7c-bin/"
cat >"$TMP/t7c-bin/df" <<'EOF'
#!/usr/bin/env bash
printf '0\n'
EOF
chmod +x "$TMP/t7c-bin/df"
if out=$(PATH="$TMP/t7c-bin:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/m7c" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/m7c-err"); then
  fail "MI7c: insufficient disk space should stop before the download"
fi
grep -q 'not enough disk space' "$TMP/m7c-err" || fail "MI7c: error should name the problem"
grep -q 'unsloth/Qwen3.6-35B-A3B-GGUF' "$TMP/m7c-err" || fail "MI7c: error should name the archive folder"
grep -q 'GiB' "$TMP/m7c-err" || fail "MI7c: error should give both numbers in GiB"
[[ ! -f "$TMP/m7c/unsloth/Qwen3.6-35B-A3B-GGUF/Qwen3.6-35B-A3B-UD-IQ2_M.gguf" ]] \
  || fail "MI7c: no download may have started when space is short"
printf 'MI7(c) ok: insufficient disk space stops before download\n'

# (d) Fit warning: one line, non-fatal, on pull (and load); not on archive
FIXBIG="$TMP/fix-big"
write_fixture "$FIXBIG" \
  '[{"path":"Qwen3.6-35B-A3B-UD-IQ2_M.gguf","size":21474836480,"type":"file"}]' \
  '{"sha":"abc123","cardData":{"license":"apache-2.0"}}'
out=$(MODEL_INSTALL_FIXTURE_DIR="$FIXBIG" \
  "$SCRIPT" --archive "$TMP/m7d" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M") \
  || fail "MI7d: the fit warning must not stop the pull"
printf '%s\n' "$out" | grep -q 'over about 13 GiB' || fail "MI7d: pull should warn about the BC-250"
printf '%s\n' "$out" | grep -q 'may not run them' || fail "MI7d: warning should say the box may not run them"
assert_file "$TMP/m7d/unsloth/Qwen3.6-35B-A3B-GGUF/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
out=$(MODEL_INSTALL_FIXTURE_DIR="$FIXBIG" \
  "$SCRIPT" --archive "$TMP/m7d2" archive "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M") \
  || fail "MI7d: the fit warning must not stop the archive"
if printf '%s\n' "$out" | grep -q 'over about 13 GiB'; then
  fail "MI7d: archive has no ollama load — no fit warning there"
fi
printf 'MI7(d) ok: fit warning on pull (non-fatal), silent on archive\n'

# (e) load against a folder with no Modelfile: not an archive folder
mkdir -p "$TMP/m7e/unsloth/Repo"
printf 'x' >"$TMP/m7e/unsloth/Repo/model.gguf"
if out=$(MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  "$SCRIPT" --archive "$TMP/m7e" load "$TMP/m7e/unsloth/Repo" 2>"$TMP/m7e-err"); then
  fail "MI7e: load without a Modelfile should stop"
fi
grep -q 'no Modelfile' "$TMP/m7e-err" || fail "MI7e: error should name the missing Modelfile"
grep -q 'not an archive folder' "$TMP/m7e-err" || fail "MI7e: error should say it is not an archive folder"
printf 'MI7(e) ok: load without Modelfile stops\n'

# (f) --test failure: eval_count is 0/missing — the test fails, archive kept
GNOEC="$TMP/gen-noevalcount.json"
printf '{"model":"%s","response":"The capital of France is Paris.","done":true}\n' \
  "qwen3.6-35b-a3b:ud-iq2_m" >"$GNOEC"
mkdir -p "$TMP/t7f-bin"
cp -a "$MOCK/ollama" "$TMP/t7f-bin/"
mi6_curl_ok "$TMP/t7f-bin/curl"
if out=$(PATH="$TMP/t7f-bin:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SINGLE" \
  MODEL_INSTALL_TEST_JSON="$GNOEC" MODEL_INSTALL_PS_JSON="$PSOK" \
  "$SCRIPT" --archive "$TMP/m7f" --test --note "no eval_count" \
  pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/m7f-err"); then
  fail "MI7f: eval_count=0 must fail the metrics test"
fi
grep -q 'eval_count is 0' "$TMP/m7f-err" || fail "MI7f: error should report eval_count"
grep -q 'The archive is kept' "$TMP/m7f-err" || fail "MI7f: error should say the archive is kept"
assert_file "$TMP/m7f/unsloth/Qwen3.6-35B-A3B-GGUF/Qwen3.6-35B-A3B-UD-IQ2_M.gguf"
[[ ! -e "$TMP/m7f/unsloth/Qwen3.6-35B-A3B-GGUF/results" ]] || fail "MI7f: no results file when eval_count=0"
printf 'MI7(f) ok: eval_count=0 fails the test, archive kept\n'

# --- MI-9: safe split merge (acceptance 18) ---
# MI5(i) removes the merge tool. Put the saved copy back.
cp "$TMP/llama-gguf-split.good" "$MOCK/llama-gguf-split"
chmod +x "$MOCK/llama-gguf-split"
: >"$MOCK_LOG"
unset MOCK_OLLAMA_LIST || true
export MOCK_MERGE_FAIL=1
if MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi9-fail" pull "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" \
  >"$TMP/mi9-fail.out" 2>"$TMP/mi9-fail.err"; then
  fail "MI9a: a killed merge must not succeed"
fi
merged9="$TMP/mi9-fail/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf"
[[ ! -e "$merged9" ]] || fail "MI9a: partial merged file must be deleted"
if [[ -f "$TMP/mi9-fail/unsloth/Qwen4-35B-A3B-GGUF/SHA256SUMS" ]] && grep -q 'UD-IQ2_XXS.gguf$' "$TMP/mi9-fail/unsloth/Qwen4-35B-A3B-GGUF/SHA256SUMS"; then
  fail "MI9a: partial merge must not be recorded in SHA256SUMS"
fi
grep -q 'does not run ollama pull' "$TMP/mi9-fail.err" || fail "MI9a: error should say ollama pull is not used"
if grep -q '^create ' "$MOCK_LOG"; then
  fail "MI9a: ollama create must not run after a failed merge"
fi
printf 'MI9(a) ok: failed merge deletes the partial and does not create\n'

: >"$MOCK_LOG"
export MOCK_MERGE_FAIL=0
export MOCK_MERGE_TINY=1
if MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi9-tiny" pull "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" \
  >"$TMP/mi9-tiny.out" 2>"$TMP/mi9-tiny.err"; then
  fail "MI9b: a too-small merged file must not succeed"
fi
[[ ! -e "$TMP/mi9-tiny/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf" ]] || fail "MI9b: undersized merge must be deleted"
grep -q '1%' "$TMP/mi9-tiny.err" || fail "MI9b: error should name the size check"
printf 'MI9(b) ok: undersized merge is deleted and not checksummed\n'

unset MOCK_MERGE_TINY || true
: >"$MOCK_LOG"
export MOCK_OLLAMA_LIST='qwen4:35b-a3b abcdef123456 36 GB now'
if MODEL_INSTALL_FIXTURE_DIR="$SPLIT" \
  "$SCRIPT" --archive "$TMP/mi9-lib" --name qwen4:35b-a3b \
  pull "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" \
  >"$TMP/mi9-lib.out" 2>"$TMP/mi9-lib.err"; then
  fail "MI9c: a much larger library tag must be refused"
fi
grep -q 'library model' "$TMP/mi9-lib.err" || fail "MI9c: error should name the library model"
if grep -q 'create qwen4:35b-a3b' "$MOCK_LOG"; then
  fail "MI9c: ollama create must not reuse the library tag"
fi
assert_file "$TMP/mi9-lib/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf"
printf 'MI9(c) ok: library tag is refused and the archive is kept\n'
unset MOCK_OLLAMA_LIST || true

if MODEL_INSTALL_FIXTURE_DIR="$SPLIT" MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 MODEL_INSTALL_SUDO_CMD=false \
  "$SCRIPT" --archive "$TMP/mi9-mem" pull "hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS" \
  >"$TMP/mi9-mem.out" 2>"$TMP/mi9-mem.err"; then
  fail "MI9d: short memory without sudo must stop"
fi
grep -q 'sudo is required' "$TMP/mi9-mem.err" || fail "MI9d: error should explain sudo"
grep -q 'swapon' "$TMP/mi9-mem.err" || fail "MI9d: hand steps should include swapon"
[[ ! -e "$TMP/mi9-mem/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf" ]] || fail "MI9d: merge must not run when swap cannot be added"
printf 'MI9(d) ok: short memory without sudo stops before the merge\n'
unset MODEL_INSTALL_MEM_AVAILABLE_BYTES || true
unset MODEL_INSTALL_SUDO_CMD || true

# Largest tensor from a tiny GGUF header: F32, 64 x 32 = 8192 bytes.
python3 - "$TMP/mi9-tensor.gguf" <<'PY'
import struct, sys
name = b"blk.0.weight"
def s(b):
    return struct.pack("<Q", len(b)) + b
body = b"GGUF" + struct.pack("<I", 3) + struct.pack("<Q", 1) + struct.pack("<Q", 1)
body += s(b"general.architecture") + struct.pack("<I", 8) + s(b"qwen")
body += s(name) + struct.pack("<I", 2) + struct.pack("<QQ", 64, 32)
body += struct.pack("<I", 0) + struct.pack("<Q", 0)
open(sys.argv[1], "wb").write(body)
PY
tensor_out=$(MODEL_INSTALL_GGUF_TENSOR="$TMP/mi9-tensor.gguf" "$SCRIPT")
[[ "$tensor_out" == "8192" ]] || fail "MI9e: largest tensor should be 8192, got ${tensor_out}"
printf 'MI9(e) ok: GGUF header reports the largest tensor\n'

# --- MI-10: v1.7 busy-box workflow (items 1-8 of the v1.7 change) ---
cp "$TMP/llama-gguf-split.good" "$MOCK/llama-gguf-split"
chmod +x "$MOCK/llama-gguf-split"
unset MOCK_MERGE_FAIL MOCK_MERGE_TINY MOCK_OLLAMA_LIST || true
export MOCK_OLLAMA_VERSION="0.40.21"
SPLITXS="$TMP/fix-split-xs"
write_fixture "$SPLITXS" \
  '[{"path":"UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf","size":6,"type":"file"},{"path":"UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf","size":10,"type":"file"},{"path":"UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf","size":4,"type":"file"},{"path":"UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf","size":8,"type":"file"}]' \
  '{"sha":"x"}'
XSREF="hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS"
XSM="UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS.gguf"
# A sudo stand-in: logs the command, refuses "true" when MI_SUDO_DENY_SWAP=1.
cat >"$TMP/sudo-stub" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${MI_SUDO_LOG:?}"
if [[ "${MI_SUDO_DENY_SWAP:-0}" == 1 && "$1" == "true" ]]; then exit 1; fi
exit 0
EOS
chmod +x "$TMP/sudo-stub"
export MI_SUDO_LOG="$TMP/sudo.log"

# (a) item 5 + 3: default name has the quant; Qwen4 family defaults; --param
: >"$MOCK_LOG"
MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --profile headless \
  --param draft_num_predict=2 --param presence_penalty=1.2 --param min_p= >"$TMP/m10a.out" 2>&1 \
  || { cat "$TMP/m10a.out"; fail "MI10a: pull failed"; }
R10="$TMP/m10/unsloth/Qwen4-35B-A3B-GGUF"
grep -q '^create qwen4-35b-a3b:ud-iq2_xs -f Modelfile$' "$MOCK_LOG" || fail "MI10a: default name must be qwen4-35b-a3b:ud-iq2_xs"
for l in '^FROM \./UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS\.gguf$' '^RENDERER qwen4$' '^PARSER qwen4$' '^PARAMETER num_ctx 65536$' \
  '^PARAMETER temperature 1\.0$' '^PARAMETER top_p 0\.95$' '^PARAMETER top_k 20$' '^PARAMETER presence_penalty 1\.2$' \
  '^PARAMETER draft_num_predict 2$' '^# source: hf\.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS$'; do
  assert_grep "$R10/Modelfile" "$l"
done
grep -q 'min_p' "$R10/Modelfile" && fail "MI10a: --param min_p= must drop the default"
grep -c 'presence_penalty' "$R10/Modelfile" | grep -qx 1 || fail "MI10a: --param must replace, not duplicate"
assert_file "$R10/Modelfile.ud-iq2_xs"
MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10x" pull "$XSREF" >/dev/null 2>&1
grep -q '^PARAMETER min_p 0\.01$' "$TMP/m10x/unsloth/Qwen4-35B-A3B-GGUF/Modelfile" || fail "MI10a: default min_p missing"
grep -q 'draft_num_predict' "$TMP/m10x/unsloth/Qwen4-35B-A3B-GGUF/Modelfile" && fail "MI10a: draft_num_predict must not be hardcoded"
if "$SCRIPT" --archive "$TMP/m10x" pull "$XSREF" --param 'Bad Key=1' >/dev/null 2>&1; then fail "MI10a: bad --param accepted"; fi
printf 'MI10(a) ok: quant in default name, Qwen4 sampling defaults, --param replace/drop/add\n'

# (b) item 2: second quant in the same folder, and resume after a killed merge
: >"$MOCK_LOG"
MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10" pull hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS >/dev/null 2>&1 || fail "MI10b: XXS pull failed"
assert_file "$R10/Modelfile.ud-iq2_xxs"; assert_file "$R10/Modelfile.ud-iq2_xs"
assert_grep "$R10/Modelfile.ud-iq2_xs" 'UD-IQ2_XS\.gguf$'
out=$("$SCRIPT" --archive "$TMP/m10" pull "$XSREF" 2>&1) || { printf '%s\n' "$out"; fail "MI10b: offline re-run failed"; }
printf '%s\n' "$out" | grep -q 'offline: local archive passed' || fail "MI10b: re-run should be offline"
printf '%s\n' "$out" | grep -q 'name: reusing qwen4-35b-a3b:ud-iq2_xs' || fail "MI10b: re-run should reuse the recorded name"
printf '%s\n' "$out" | grep -q 'skip-merge' || fail "MI10b: re-run should skip the merge"
: >"$MOCK_LOG"
if MOCK_MERGE_FAIL=1 MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10r" pull "$XSREF" >"$TMP/m10r1" 2>&1; then fail "MI10b: failed merge must fail"; fi
R10R="$TMP/m10r/unsloth/Qwen4-35B-A3B-GGUF"
[[ ! -e "$R10R/$XSM" && ! -e "$R10R/$XSM.merging" ]] || fail "MI10b: partial merge left behind"
grep -q '^create' "$MOCK_LOG" && fail "MI10b: create ran after a failed merge"
out=$("$SCRIPT" --archive "$TMP/m10r" pull "$XSREF" 2>&1) || { printf '%s\n' "$out"; fail "MI10b: resume failed"; }
printf '%s\n' "$out" | grep -q 'offline:' || fail "MI10b: resume must reuse the verified shards with no network"
assert_file "$R10R/$XSM"; assert_file "$R10R/Modelfile"
grep -q '^create qwen4-35b-a3b:ud-iq2_xs' "$MOCK_LOG" || fail "MI10b: resume must continue to Modelfile and create"
printf 'MI10(b) ok: two quants share a folder; killed merge resumes offline to Modelfile and create\n'

# (c) item 1/8: an unrecorded merged file is never deleted; a complete one is adopted
R10H="$TMP/m10h/unsloth/Qwen4-35B-A3B-GGUF"
MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10h" archive "$XSREF" >/dev/null 2>&1
rm -f "$R10H/$XSM"; sums_tmp=$(mktemp); grep -v 'UD-IQ2_XS.gguf$' "$R10H/SHA256SUMS" >"$sums_tmp"; cp "$sums_tmp" "$R10H/SHA256SUMS"
printf 'GGUFpart' >"$R10H/$XSM"
if "$SCRIPT" --archive "$TMP/m10h" pull "$XSREF" >"$TMP/m10c.out" 2>&1; then fail "MI10c: truncated unrecorded merge must stop"; fi
assert_file "$R10H/$XSM"; grep -q 'deletes nothing it did not create' "$TMP/m10c.out" || fail "MI10c: should explain and not delete"
{ printf 'GGUF'; head -c 12 /dev/zero; } >"$R10H/$XSM"
"$SCRIPT" --archive "$TMP/m10h" pull "$XSREF" >"$TMP/m10c2.out" 2>&1 || { cat "$TMP/m10c2.out"; fail "MI10c: complete hand merge should be adopted"; }
grep -q 'adopting existing' "$TMP/m10c2.out" || fail "MI10c: adoption not logged"
printf 'MI10(c) ok: unrecorded partial kept and reported; complete hand merge adopted\n'

# (d) item 1: short memory -> btrfs temp swap, ollama untouched, swap removed
: >"$MOCK_LOG"; : >"$MI_SUDO_LOG"
MOCK_OLLAMA_ACTIVE=1 MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 MODEL_INSTALL_SUDO_CMD="$TMP/sudo-stub" MODEL_INSTALL_FSTYPE=btrfs \
  MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10d" pull "$XSREF" >"$TMP/m10d.out" 2>&1 \
  || { cat "$TMP/m10d.out"; fail "MI10d: swap merge failed"; }
grep -q '^btrfs filesystem mkswapfile --size [0-9]*M .*model-install\.[0-9]*\.swap$' "$MI_SUDO_LOG" || { cat "$MI_SUDO_LOG"; fail "MI10d: btrfs mkswapfile not used"; }
{ grep -q '^swapon ' "$MI_SUDO_LOG" && grep -q '^swapoff ' "$MI_SUDO_LOG" && grep -q '^rm -f -- .*\.swap$' "$MI_SUDO_LOG"; } || fail "MI10d: swap not added and removed"
grep -q 'systemctl stop' "$MI_SUDO_LOG" "$MOCK_LOG" && fail "MI10d: ollama must keep running when swap works"
grep -q 'fallocate' "$MI_SUDO_LOG" && fail "MI10d: btrfs must not use fallocate"
: >"$MI_SUDO_LOG"
MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 MODEL_INSTALL_SUDO_CMD="$TMP/sudo-stub" MODEL_INSTALL_FSTYPE=ext4 \
  MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10d2" archive "$XSREF" >/dev/null 2>&1 || fail "MI10d: ext4 swap merge failed"
{ grep -q '^fallocate -l' "$MI_SUDO_LOG" && grep -q '^mkswap ' "$MI_SUDO_LOG" && grep -q '^swapoff ' "$MI_SUDO_LOG"; } || fail "MI10d: ext4 path wrong"
printf 'MI10(d) ok: short memory adds btrfs mkswapfile (or fallocate+mkswap) swap, ollama untouched, swap removed\n'

# (e) item 1/4: no swap possible -> stop ollama only when idle, always restart; busy -> abort
: >"$MOCK_LOG"; : >"$MI_SUDO_LOG"
if MI_SUDO_DENY_SWAP=1 MOCK_OLLAMA_ACTIVE=1 MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 MODEL_INSTALL_SUDO_CMD="$TMP/sudo-stub" \
  MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10e" pull "$XSREF" >"$TMP/m10e.out" 2>&1; then fail "MI10e: still short after stop must fail"; fi
grep -q '^systemctl stop ollama$' "$MI_SUDO_LOG" || { cat "$TMP/m10e.out"; fail "MI10e: idle ollama should be stopped"; }
grep -q '^systemctl start ollama$' "$MI_SUDO_LOG" || fail "MI10e: ollama must be started again on failure"
grep -q 'swapon' "$TMP/m10e.out" || fail "MI10e: hand steps missing"
: >"$MI_SUDO_LOG"
if MOCK_SS_LINES="ESTAB 0 0 127.0.0.1:11434 127.0.0.1:50000" MI_SUDO_DENY_SWAP=1 MOCK_OLLAMA_ACTIVE=1 MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 \
  MODEL_INSTALL_SUDO_CMD="$TMP/sudo-stub" MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10e2" pull "$XSREF" >"$TMP/m10e2.out" 2>&1; then
  fail "MI10e: busy box must not stop ollama"; fi
grep -q 'systemctl stop' "$MI_SUDO_LOG" && fail "MI10e: ollama stopped while busy"
grep -q 'looks busy' "$TMP/m10e2.out" || fail "MI10e: busy message missing"
printf 'MI10(e) ok: ollama stopped only when idle and always restarted; busy box aborts\n'

# (f) item 1: Ctrl-C during the merge removes the partial and the swap, exits 130
cat >"$TMP/slow-split" <<'EOS'
#!/usr/bin/env bash
out="${@: -1}"; printf 'GGUFpartial' >"$out"; sleep 30
EOS
chmod +x "$TMP/slow-split"; : >"$MI_SUDO_LOG"
MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10f" archive "$XSREF" --gguf-split "$TMP/llama-gguf-split.good" >/dev/null 2>&1
rm -f "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/$XSM"; grep -v 'UD-IQ2_XS.gguf$' "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/SHA256SUMS" >"$sums_tmp"; cp "$sums_tmp" "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/SHA256SUMS"
rc=$(MODEL_INSTALL_MEM_AVAILABLE_BYTES=1 MODEL_INSTALL_SUDO_CMD="$TMP/sudo-stub" MODEL_INSTALL_FSTYPE=btrfs python3 - "$SCRIPT" "$TMP/m10f" "$XSREF" "$TMP/slow-split" "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/$XSM.merging" <<'PY'
import os, signal, subprocess, sys, time
script, arch, ref, split, tmp = sys.argv[1:]
p = subprocess.Popen([script, "--archive", arch, "pull", ref, "--gguf-split", split],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
for _ in range(200):
    if os.path.exists(tmp): break
    time.sleep(0.05)
time.sleep(0.3)
p.send_signal(signal.SIGINT)
print(p.wait(timeout=20))
PY
)
[[ "$rc" == 130 ]] || fail "MI10f: Ctrl-C should exit 130, got $rc"
[[ ! -e "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/$XSM.merging" && ! -e "$TMP/m10f/unsloth/Qwen4-35B-A3B-GGUF/$XSM" ]] || fail "MI10f: partial merge left after Ctrl-C"
{ grep -q '^swapoff ' "$MI_SUDO_LOG" && grep -q '^rm -f -- .*\.swap$' "$MI_SUDO_LOG"; } || fail "MI10f: swap not removed after Ctrl-C"
printf 'MI10(f) ok: Ctrl-C kills the merge, deletes the partial, removes the swap, exits 130\n'

# (g) item 3: name clash with other blobs refused unless --force; same blobs fine
: >"$MOCK_LOG"
if MOCK_OLLAMA_LIST='qwen4:35b-a3b abc 36 GB now' MOCK_OLLAMA_SHOW="FROM /var/lib/ollama/blobs/sha256-$(printf 'b%.0s' {1..64})" \
  "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --name qwen4:35b-a3b >"$TMP/m10g.out" 2>&1; then fail "MI10g: clash must be refused"; fi
grep -q 'different blobs' "$TMP/m10g.out" || fail "MI10g: clash message"
grep -q '^create' "$MOCK_LOG" && fail "MI10g: create ran on a clash"
xs_sha=$(awk -v p="$XSM" '$2 == p { print $1 }' "$R10/SHA256SUMS")
MOCK_OLLAMA_LIST='qwen4-35b-a3b:ud-iq2_xs abc 16 GB now' MOCK_OLLAMA_SHOW="FROM /var/lib/ollama/blobs/sha256-${xs_sha}" \
  "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --name qwen4-35b-a3b:ud-iq2_xs >"$TMP/m10g2.out" 2>&1 || fail "MI10g: same blobs must be allowed"
grep -q 'from this same GGUF' "$TMP/m10g2.out" || fail "MI10g: same-blob note missing"
MOCK_OLLAMA_LIST='qwen4:35b-a3b abc 36 GB now' "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --name qwen4:35b-a3b --force >/dev/null 2>&1 || fail "MI10g: --force must override"
"$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --name qwen4-35b-a3b:ud-iq2_xs >/dev/null 2>&1 || fail "MI10g: restore name"
printf 'MI10(g) ok: different-blob name refused, same blob allowed, --force overrides\n'

# (h) item 4: busy signals block create; --wait gives up; --force continues
printf '[GIN] 2026/12/11 - 10:00:00 | 200 | 5.1s | 127.0.0.1 | POST "/v1/chat/completions"\n' >"$TMP/j-busy"
: >"$MOCK_LOG"
if MOCK_JOURNAL_RECENT="$TMP/j-busy" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" >"$TMP/m10h.out" 2>&1; then fail "MI10h: busy journal must block create"; fi
grep -q 'journal: 1 API request' "$TMP/m10h.out" || fail "MI10h: journal signal not reported"
grep -q '^create' "$MOCK_LOG" && fail "MI10h: create ran while busy"
mkdir -p "$TMP/gpu"; printf '85\n' >"$TMP/gpu/gpu_busy_percent"
if MODEL_INSTALL_GPU_SAMPLE_SLEEP=0 MODEL_INSTALL_GPU_BUSY_GLOB="$TMP/gpu/gpu_busy_percent" MODEL_INSTALL_WAIT_STEP=1 \
  "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --wait 2 >"$TMP/m10h2.out" 2>&1; then fail "MI10h: busy GPU must block"; fi
{ grep -q 'gpu: busy 85%' "$TMP/m10h2.out" && grep -q 'waiting 1s' "$TMP/m10h2.out"; } || fail "MI10h: gpu signal / wait not reported"
MOCK_JOURNAL_RECENT="$TMP/j-busy" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --force >/dev/null 2>&1 || fail "MI10h: --force must continue"
printf 'MI10(h) ok: journal and GPU busy signals block create; --wait polls; --force overrides\n'

# (i) item 6: smoke test pass, partial offload fail, OOM fail
printf '%s\n' 'load_tensors: offloaded 41/41 layers to GPU' 'load_tensors: CPU_Mapped model buffer size = 10946.00 MiB' \
  'level=INFO msg="new model will fit in available VRAM" predicted="13.1 GiB"' >"$TMP/j-ok"
: >"$MOCK_LOG"
MOCK_JOURNAL_SMOKE="$TMP/j-ok" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --smoke-test >"$TMP/m10i.out" 2>&1 || { cat "$TMP/m10i.out"; fail "MI10i: smoke test should pass"; }
for l in 'eval rate: 21.50 tokens/s' 'offloaded 41/41 layers' 'CPU_Mapped buffers: 10946.00 MiB' 'predicted=' 'smoke-test: PASS'; do
  grep -qF "$l" "$TMP/m10i.out" || fail "MI10i: missing '$l'"; done
grep -q '^stop qwen4-35b-a3b:ud-iq2_xs' "$MOCK_LOG" || fail "MI10i: smoke test should unload the model"
sed 's#41/41#30/41#' "$TMP/j-ok" >"$TMP/j-part"
if MOCK_JOURNAL_SMOKE="$TMP/j-part" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --smoke-test >"$TMP/m10i2.out" 2>&1; then fail "MI10i: partial offload must fail"; fi
grep -q 'only 30 of 41 layers' "$TMP/m10i2.out" || fail "MI10i: partial offload message"
{ cat "$TMP/j-ok"; printf 'ggml_vulkan: Device memory allocation of size 123 failed: ErrorOutOfDeviceMemory\n'; } >"$TMP/j-oom"
if MOCK_JOURNAL_SMOKE="$TMP/j-oom" "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --smoke-test >"$TMP/m10i3.out" 2>&1; then fail "MI10i: OOM must fail"; fi
grep -q 'smoke-test: OOM' "$TMP/m10i3.out" || fail "MI10i: OOM not reported"
: >"$MOCK_LOG"
if MOCK_SS_LINES="ESTAB x" MOCK_JOURNAL_SMOKE="$TMP/j-ok" "$SCRIPT" --archive "$TMP/m10" load "$R10" --smoke-test >/dev/null 2>&1; then fail "MI10i: busy must block the smoke test"; fi
grep -q '^run ' "$MOCK_LOG" && fail "MI10i: model was loaded while busy"
printf 'MI10(i) ok: smoke test reports rate/offload/CPU_Mapped/predicted; fails on partial offload or OOM; skipped when busy\n'

# (j) item 7: --prune-shards deletes only after verified merge+create; re-run needs no shards
"$SCRIPT" --archive "$TMP/m10" pull "$XSREF" >/dev/null 2>&1
assert_file "$R10/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf"
"$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --prune-shards >"$TMP/m10j.out" 2>&1 || { cat "$TMP/m10j.out"; fail "MI10j: prune run failed"; }
[[ ! -e "$R10/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf" && ! -e "$R10/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf" ]] || fail "MI10j: shards not pruned"
assert_file "$R10/$XSM"; assert_file "$R10/UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf"
grep -q 'UD-IQ2_XS-0000' "$R10/SHA256SUMS" && fail "MI10j: pruned shards still in SHA256SUMS"
out=$("$SCRIPT" --archive "$TMP/m10" pull "$XSREF" 2>&1) || { printf '%s\n' "$out"; fail "MI10j: re-run after prune failed"; }
printf '%s\n' "$out" | grep -q 'offline:' || fail "MI10j: re-run after prune must not download"
printf 'MI10(j) ok: --prune-shards frees only this quant after create; re-run uses the merged file offline\n'

# (k) item 8: disk check on a finished archive counts nothing; missing tool message
cat >"$TMP/df-small" <<'EOS'
#!/usr/bin/env bash
printf 'Avail\n100\n'
EOS
mkdir -p "$TMP/dfbin"; cp "$TMP/df-small" "$TMP/dfbin/df"; chmod +x "$TMP/dfbin/df"
PATH="$TMP/dfbin:$PATH" "$SCRIPT" --archive "$TMP/m10" pull hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS >"$TMP/m10k.out" 2>&1 \
  || { cat "$TMP/m10k.out"; fail "MI10k: finished archive must not fail the disk check"; }
mkdir -p "$TMP/df0bin"; printf '#!/usr/bin/env bash\nprintf "Avail\\n0\\n"\n' >"$TMP/df0bin/df"; chmod +x "$TMP/df0bin/df"
if PATH="$TMP/df0bin:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --archive "$TMP/m10k2" pull "$XSREF" >"$TMP/m10k2.out" 2>&1; then fail "MI10k: real shortage must still stop"; fi
grep -q 'not enough disk space' "$TMP/m10k2.out" || { cat "$TMP/m10k2.out"; fail "MI10k: shortage message missing"; }
if "$SCRIPT" --archive "$TMP/m10" pull "$XSREF" --gguf-split /nonexistent/llama-gguf-split >"$TMP/m10k3.out" 2>&1; then fail "MI10k: bad --gguf-split accepted"; fi
grep -q 'not an executable' "$TMP/m10k3.out" || fail "MI10k: --gguf-split message missing"
if command -v mawk >/dev/null 2>&1; then
  mkdir -p "$TMP/mawkbin"; ln -sf "$(command -v mawk)" "$TMP/mawkbin/awk"
  PATH="$TMP/mawkbin:$PATH" MODEL_INSTALL_FIXTURE_DIR="$SPLITXS" "$SCRIPT" --dry-run --archive "$TMP/m10m" pull "$XSREF" >"$TMP/m10m.out" 2>&1 \
    || { cat "$TMP/m10m.out"; fail "MI10k: listing must parse with mawk"; }
  grep -q 'resolve: UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf 10' "$TMP/m10m.out" || fail "MI10k: mawk parse wrong"
fi
printf 'MI10(k) ok: re-run disk check, real shortage, POSIX awk listing\n'
unset MOCK_OLLAMA_LIST MOCK_OLLAMA_SHOW || true

# The standalone re-run inherits PATH. Do not leave a merge tool on it:
# the inner suite deletes its own copy and expects the command to be gone.
rm -f "$MOCK/llama-gguf-split"
unset MOCK_MERGE_FAIL MOCK_MERGE_TINY MOCK_OLLAMA_LIST || true

# --- Kryptos delegation (model-install 1.8.0) ---
# Fake kryptos records its arguments and writes a minimal archive, so the
# delegation path is tested with no network and no real Kryptos install.
unset MODEL_INSTALL_ENGINE
KBIN="$TMP/kbin"
mkdir -p "$KBIN"
cat >"$KBIN/kryptos" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == install-gguf && "${2:-}" == --help ]]; then exit 0; fi
[[ "${1:-}" == install-gguf ]] || exit 2
shift
printf '%s\n' "$@" >"$FAKE_KRYPTOS_LOG"
src="$1"; shift
archive=""; dry=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --archive-dir) archive="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --name|--num-ctx|--profile|--renderer|--parser|--param|--gguf-split) shift 2 ;;
    *) shift ;;
  esac
done
repo="${src#hf.co/}"; repo="${repo%%:*}"
dir="$archive/$repo"
if [[ "$dry" -eq 0 ]]; then
  mkdir -p "$dir"
  printf 'model-file-content' >"$dir/Fake-Q4_K_M.gguf"
  (cd "$dir" && sha256sum Fake-Q4_K_M.gguf >SHA256SUMS)
  printf '# ollama name: fake:q4_k_m\nFROM ./Fake-Q4_K_M.gguf\nPARAMETER num_ctx 65536\n' >"$dir/Modelfile"
fi
printf '{\n  "model_dir": "%s",\n  "name": "fake:q4_k_m",\n  "files": [\n    "Fake-Q4_K_M.gguf"\n  ],\n  "split": false,\n  "modelfile_text": "FROM ./Fake-Q4_K_M.gguf\\nPARAMETER num_ctx 65536\\n",\n  "status": "archived"\n}\n' "$dir"
EOF
chmod +x "$KBIN/kryptos"
KLOG="$TMP/kryptos-args.log"
KA="$TMP/karchive"

# archive delegates to kryptos install-gguf --no-create with mapped options
if ! out=$(PATH="$KBIN:$MOCK:$PATH" FAKE_KRYPTOS_LOG="$KLOG" "$SCRIPT" archive hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M \
    --archive "$KA" --name custom:name --num-ctx 32768 2>&1); then
  printf '%s\n' "$out" >&2; fail "K1: archive with fake kryptos failed"
fi
printf '%s\n' "$out" | grep -q 'engine: kryptos install-gguf' || fail "K1: delegation not announced"
for want in hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M --archive-dir "$KA" --num-ctx 32768 --no-create --json --name custom:name; do
  grep -qxF -- "$want" "$KLOG" || fail "K1: kryptos args missing: $want"
done
[[ -f "$KA/unsloth/Qwen3.6-35B-A3B-GGUF/SHA256SUMS" ]] || fail "K1: archive not written by kryptos"
printf 'K1 ok: archive delegates to kryptos install-gguf with mapped options\n'

# pull delegates the archive step, then runs ollama create here
: >"$TMP/ollama-create.log"
if ! out=$(PATH="$KBIN:$MOCK:$PATH" FAKE_KRYPTOS_LOG="$KLOG" "$SCRIPT" pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M \
    --archive "$KA" --force 2>&1); then
  printf '%s\n' "$out" >&2; fail "K2: pull with fake kryptos failed"
fi
printf '%s\n' "$out" | grep -q 'engine: kryptos install-gguf' || fail "K2: delegation not announced"
printf '%s\n' "$out" | grep -q 'ollama-create: fake:q4_k_m' || fail "K2: ollama create not run for the kryptos name"
printf 'K2 ok: pull delegates archive to kryptos, then ollama create\n'

# --dry-run is passed through
PATH="$KBIN:$MOCK:$PATH" FAKE_KRYPTOS_LOG="$KLOG" "$SCRIPT" archive hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M \
  --archive "$TMP/kdry" --dry-run >/dev/null 2>&1 || fail "K3: dry-run with fake kryptos failed"
grep -qxF -- '--dry-run' "$KLOG" || fail "K3: --dry-run not passed to kryptos"
[[ ! -e "$TMP/kdry" ]] || fail "K3: dry-run wrote the archive"
printf 'K3 ok: --dry-run delegated and writes nothing\n'

# MODEL_INSTALL_ENGINE=builtin ignores kryptos
out=$(PATH="$KBIN:$MOCK:$PATH" FAKE_KRYPTOS_LOG="$KLOG" MODEL_INSTALL_ENGINE=builtin "$SCRIPT" archive \
  hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M --archive "$TMP/kbuiltin" 2>&1) || { printf '%s\n' "$out" >&2; fail "K4: builtin engine failed"; }
printf '%s\n' "$out" | grep -q 'engine: kryptos' && fail "K4: builtin engine still delegated"
printf 'K4 ok: MODEL_INSTALL_ENGINE=builtin uses the built-in implementation\n'

# Without kryptos: built-in implementation plus install hint
out=$(PATH="$MOCK:$PATH" MODEL_INSTALL_ENGINE=auto "$SCRIPT" archive \
  hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M --archive "$TMP/knok" 2>&1) || { printf '%s\n' "$out" >&2; fail "K5: fallback failed"; }
if ! PATH="$KBIN:$PATH" command -v kryptos >/dev/null || ! command -v kryptos >/dev/null 2>&1; then
  printf '%s\n' "$out" | grep -q 'kryptos not found: using the built-in' || fail "K5: missing install hint"
  printf '%s\n' "$out" | grep -q 'BuboTheWise/Kryptos' || fail "K5: hint lacks the Kryptos install source"
fi
printf 'K5 ok: without kryptos the built-in implementation runs with an install hint\n'

# MODEL_INSTALL_ENGINE=kryptos without kryptos stops with the hint
if ! command -v kryptos >/dev/null 2>&1; then
  if out=$(PATH="$MOCK:$PATH" MODEL_INSTALL_ENGINE=kryptos "$SCRIPT" archive \
      hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M --archive "$TMP/kreq" 2>&1); then
    fail "K6: MODEL_INSTALL_ENGINE=kryptos succeeded without kryptos"
  fi
  printf '%s\n' "$out" | grep -q 'pip install git+https://github.com/BuboTheWise/Kryptos' || fail "K6: missing install hint"
  printf 'K6 ok: MODEL_INSTALL_ENGINE=kryptos without kryptos stops with the install hint\n'
fi

# --- MI-8: acceptance 14 — standalone copy, zero repo context ---
# This top-level pass exercised the in-repo copy. Copy ONLY the script
# into an empty directory outside the repo and re-run the whole suite
# against that copy; --help and --version are covered by the suite's
# CLI-surface tests in the inner pass. The guard on MODEL_INSTALL_SCRIPT
# stops the inner run from recursing.
if [[ -z "${MODEL_INSTALL_SCRIPT:-}" ]]; then
  STANDALONE_DIR=$(mktemp -d)
  cp -p "$ROOT/tools/model-install.sh" "$STANDALONE_DIR/model-install.sh"
  chmod +x "$STANDALONE_DIR/model-install.sh"
  out=$(cd "$STANDALONE_DIR" && ./model-install.sh --version)
  [[ "$out" == model-install\ * ]] || fail "MI8(a): standalone --version from empty dir: $out"
  out=$(cd "$STANDALONE_DIR" && ./model-install.sh --help)
  printf '%s\n' "$out" | grep -qF 'raw.githubusercontent.com' || fail "MI8(b): standalone --help missing the download URL"
  MODEL_INSTALL_SCRIPT="$STANDALONE_DIR/model-install.sh" bash "$0" >"$TMP/mi8-standalone.out" 2>&1 \
    || { cat "$TMP/mi8-standalone.out" >&2; fail "MI8(c): suite failed against the standalone copy"; }
  grep -q '^ok$' "$TMP/mi8-standalone.out" || fail "MI8(c): standalone suite missing the final ok"
  printf 'MI8 ok: standalone copy in an empty dir passes --version, --help and the full suite\n'
  rm -rf "$STANDALONE_DIR"
fi
printf 'ok\n'
