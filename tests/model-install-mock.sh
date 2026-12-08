#!/usr/bin/env bash
# Mocked dry-run and local-file checks for tools/model-install.sh. No network.
set -euo pipefail

unset MODEL_INSTALL_FIXTURE_DIR
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$ROOT/tools/model-install.sh"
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
if [[ "${1:-}" == "create" ]]; then
  printf '%s\n' "$*" >>"${MOCK_LOG:?}"
  exit 0
fi
exit 0
EOF

cat >"$MOCK/llama-gguf-split" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out=""
prev=""
for arg in "$@"; do
  if [[ "$prev" == "--merge" ]]; then
    :
  fi
  prev="$arg"
  out="$arg"
done
printf 'merged\n' >"$out"
EOF

cat >"$MOCK/hf" <<'EOF'
#!/usr/bin/env bash
printf 'hf should not run during fixture downloads\n' >>"${MOCK_LOG:?}"
exit 1
EOF

chmod +x "$MOCK/ollama" "$MOCK/llama-gguf-split" "$MOCK/hf"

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
printf '%s\n' "$out" | grep -q 'ollama-run: ollama run qwen3.6-35b-a3b-gguf:ud-iq2_m' || fail "dry-run missing ollama run line"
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
printf '%s\n' "$out" | grep -q 'ollama-run: ollama run qwen4-35b-a3b-gguf:ud-iq2_xxs' || fail "missing run line"
printf '%s\n' "$out" | grep -q 'n-gram/engram' || fail "missing CPU split note"
grep -q '^create qwen4-35b-a3b-gguf:ud-iq2_xxs -f Modelfile$' "$MOCK_LOG" || fail "ollama create was not called"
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
printf '%s\n' "$out" | grep -q 'ollama-create: qwen4-35b-a3b-gguf:ud-iq2_xxs' || fail "load did not create"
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

# missing hf on a real download path
NOHF="$TMP/nohf"
mkdir -p "$NOHF"
cat >"$NOHF/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out="${@: -1}"
url="${@: -3:1}"
fix="${FIXTURE_FOR_CURL:?}"
if [[ "$url" == *"/tree/"* ]]; then
  cp "$fix/tree.json" "$out"
else
  cp "$fix/model.json" "$out"
fi
EOF
chmod +x "$NOHF/curl"
# Build a PATH that has every runtime tool the script needs (coreutils,
# python3, curl) but NOT hf, ollama, or llama-gguf-split. A bare
# "$NOHF:/usr/bin:/bin" breaks on hosts where /usr/bin/hf or /bin/ollama
# exist (a system huggingface_hub / ollama install): then `command -v hf`
# succeeds, so the script runs the real `hf download` instead of printing
# the install hint, and the "pacman hint" grep below fails.
CLEANBIN="$TMP/nohf-bin"
mkdir -p "$CLEANBIN"
for d in /usr/bin /bin; do
  for f in "$d"/*; do
    [[ -e "$f" ]] && ln -sf "$f" "$CLEANBIN/$(basename "$f")" 2>/dev/null || true
  done
done
rm -f "$CLEANBIN/hf" "$CLEANBIN/ollama" "$CLEANBIN/llama-gguf-split"
rm -f "$CLEANBIN/curl"
cp "$NOHF/curl" "$CLEANBIN/curl"
chmod +x "$CLEANBIN/curl"
# PATH is the clean dir only: no hf, no ollama, no llama-gguf-split
if env -u MODEL_INSTALL_FIXTURE_DIR PATH="$CLEANBIN" FIXTURE_FOR_CURL="$SINGLE" \
  "$SCRIPT" --archive "$TMP/need-hf" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" >"$TMP/hf-out" 2>"$TMP/hf-err"; then
  fail "pull without hf should fail"
fi
grep -q 'pacman -S python-huggingface-hub' "$TMP/hf-err" || fail "missing pacman hint"

printf 'ok\n'
