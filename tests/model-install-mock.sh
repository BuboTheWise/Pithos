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
for d in /usr/bin /bin; do
  for f in "$d"/*; do
    [[ -e "$f" ]] && ln -sf "$f" "$CLEANBIN/$(basename "$f")" 2>/dev/null || true
  done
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
for d in /usr/bin /bin; do
  for f in "$d"/*; do
    [[ -e "$f" ]] && ln -sf "$f" "$NODEL/$(basename "$f")" 2>/dev/null || true
  done
done
rm -f "$NODEL/hf" "$NODEL/curl" "$NODEL/wget" "$NODEL/ollama" "$NODEL/llama-gguf-split"
if env -u MODEL_INSTALL_FIXTURE_DIR PATH="$NODEL" \
  "$SCRIPT" --archive "$TMP/need-dl" pull "unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M" 2>"$TMP/need-dl-err"; then
  fail "pull without curl and wget should stop"
fi
grep -q 'neither `curl` nor `wget`' "$TMP/need-dl-err" || fail "missing no-downloader hint"
grep -q 'pacman -S curl' "$TMP/need-dl-err" || fail "missing curl install hint"
grep -q 'pacman -S wget' "$TMP/need-dl-err" || fail "missing wget install hint"

# --- MI-2: CLI surface ---

# --version and --help work standalone (empty cwd)
out=$(cd /tmp && "$SCRIPT" --version)
[[ "$out" == "model-install 1.1.0" ]] || fail "--version: got: $out"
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
out=$(cd /tmp && "$SCRIPT" 2>&1 || true)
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

printf 'ok\n'
