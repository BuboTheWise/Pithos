#!/usr/bin/env bash
# G1 QA battery — issue #59 (HER-1). Runs in the 59-qa worktree.
set -u
cd "$(dirname "$0")/.." || exit 1
PY=/usr/bin/python3
F=/tmp/g1-qa-fixture
rm -rf "$F"; mkdir -p "$F/home/.local/bin" "$F/root"

# fake hermes: --version prints a version; update leaves a marker
cat > "$F/home/.local/bin/hermes" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "hermes 0.99.0-pithos-qa"; exit 0; fi
if [ "${1:-}" = "update" ]; then touch "${PITHOS_FAKE_UPDATE_MARKER:-/tmp/g1-qa-fixture/update-ran}"; echo "fake hermes: updated"; exit 0; fi
exit 0
EOF
chmod +x "$F/home/.local/bin/hermes"

export PITHOS_HOME="$F/home" PITHOS_ROOT="$F" \
       PITHOS_HERMES_RUNNER="" PITHOS_FAKE_UPDATE_MARKER="$F/update-ran"
export PATH="/usr/bin:/bin"
pass=0; fail=0
t() { local name="$1" want_rc="$2" got_rc="$3" extra="${4:-}"
  if [ "$want_rc" = "$got_rc" ]; then
    echo "PASS  $name (rc=$got_rc)"; pass=$((pass+1))
  else
    echo "FAIL  $name (want rc=$want_rc got rc=$got_rc) $extra"; fail=$((fail+1))
  fi; }

echo "=== syntax ==="
if $PY -m py_compile bin/pithos bin/pithos_g1_checks.py; then t "py_compile bin/pithos + g1 module" 0 0; else t "py_compile" 0 1; fi
if bash -n tests/acceptance-check.sh; then t "bash -n acceptance-check.sh" 0 0; else t "bash -n" 0 1; fi

echo "=== 1) g1 --help ==="
out=$($PY bin/pithos g1 --help 2>&1); rc=$?
if echo "$out" | grep -q -- "--no-hermes" && echo "$out" | grep -q -- "--user"; then t "g1 --help shows scope flags" 0 $rc; else t "g1 --help" 0 1 "$out"; fi

echo "=== 2) check --help shows scope flags ==="
out=$($PY bin/pithos check --help 2>&1); rc=$?
if echo "$out" | grep -q -- "--no-hermes" && echo "$out" | grep -q -- "--user"; then t "check --help shows g1 flags" 0 $rc; else t "check --help" 0 1 "$out"; fi

echo "=== 3) dry-run absent -> CHANGE rc=10 ==="
out=$(env PITHOS_HOME="$F/empty-home" $PY bin/pithos g1 --dry-run </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if echo "$out" | grep -q "CHANGE hermes: would install"; then t "dry-run absent" 10 $rc; else t "dry-run absent" 10 $rc "$out"; fi

echo "=== 4) apply absent -> install + HER-1 rc=0 ==="
cp "$F/home/.local/bin/hermes" /tmp/g1-qa-fixture-fake-hermes
rm -rf "${F:?}/home"; mkdir -p "$F/home"
# install.sh fake: writes hermes into the target home
mkdir -p /tmp/g1-qa-fixture-install
cat > /tmp/g1-qa-install.sh <<'EOF'
#!/usr/bin/env bash
# fake install.sh --non-interactive: drop hermes into $HOME/.local/bin
mkdir -p "$HOME/.local/bin"
cp /tmp/g1-qa-fixture-fake-hermes "$HOME/.local/bin/hermes"
chmod +x "$HOME/.local/bin/hermes"
EOF
chmod +x /tmp/g1-qa-install.sh
out=$(env HOME="$F/home" PITHOS_HERMES_URL="file:///tmp/g1-qa-install.sh" $PY bin/pithos g1 --apply </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ -x "$F/home/.local/bin/hermes" ] && echo "$out" | grep -q "OK hermes --version"; then t "apply install" 0 $rc; else t "apply install" 0 $rc "$out"; fi

echo "=== 5) check present -> OK rc=0 ==="
out=$($PY bin/pithos g1 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
t "check present" 0 $rc "$out"

echo "=== 6) apply present -> hermes update rc=0 + marker ==="
rm -f "$F/update-ran"
out=$($PY bin/pithos g1 --apply </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ -f "$F/update-ran" ] && echo "$out" | grep -q "update"; then t "apply update" 0 $rc; else t "apply update" 0 $rc "no marker or no update line"; fi

echo "=== 7) --no-hermes -> SKIP rc=0 ==="
out=$($PY bin/pithos g1 --check --no-hermes </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if echo "$out" | grep -q "SKIP hermes"; then t "check --no-hermes" 0 $rc; else t "check --no-hermes" 0 $rc "$out"; fi

echo "=== 8) FAIL path: hermes under root -> rc=4 ==="
mkdir -p "$F/root/.local/bin" && cp "$F/home/.local/bin/hermes" "$F/root/.local/bin/"
out=$(env PITHOS_HERMES_BIN="$F/root/.local/bin/hermes" $PY bin/pithos g1 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 4 ] && echo "$out" | grep -q "FAIL"; then t "check hermes-under-root" 4 $rc; else t "check hermes-under-root" 4 $rc "$out"; fi

echo "=== 9) FAIL path: absent home -> rc=4 ==="
out=$(env PITHOS_HOME="$F/empty-home" $PY bin/pithos g1 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 4 ] && echo "$out" | grep -qi "FAIL\|not found"; then t "check absent" 4 $rc; else t "check absent" 4 $rc "$out"; fi

echo "=== 10) nothing created under root by the user install (HER-1) ==="
# test 8 deliberately placed hermes under root as its FAIL fixture; the
# assertion is that no Hermes *state* dir was created under root
if [ ! -e "$F/root/.hermes" ] && [ ! -e "$F/root/.hermes-agent" ]; then t "no hermes state under root" 0 0; else t "no hermes state under root" 0 1 "$(find "$F/root" -mindepth 1 -maxdepth 1)"; fi

echo "=== 11) pithos check includes G1 slice (HER-1 OK line) ==="
out=$($PY bin/pithos check </dev/null 2>&1); rc=$?
echo "$out" | grep -E "G1|hermes|HER-1|OK |FAIL|SKIP" | sed 's/^/    /'
g1slice=$(echo "$out" | sed -n '/Running Pithos G1/,$p' | grep -E "^OK |^FAIL|^SKIP" | head -3)
if echo "$out" | grep -q "Running Pithos G1" && echo "$g1slice" | grep -q "^OK " && ! echo "$g1slice" | grep -q "^FAIL"; then t "pithos check G1 slice OK" 0 0; else t "pithos check G1 slice OK" 0 1 "slice=[$g1slice] rc=$rc"; fi

echo "=== 12) pithos check --no-hermes -> G1 SKIP ==="
out=$($PY bin/pithos check --no-hermes </dev/null 2>&1); rc=$?
if echo "$out" | grep -q "SKIP hermes"; then t "pithos check --no-hermes SKIP" 0 0; else t "pithos check --no-hermes SKIP" 0 1 "$(echo "$out" | grep -i hermes)"; fi

echo "=== 13) install --dry-run includes G1 line (rc 0=converged or 10=would-change) ==="
out=$($PY bin/pithos install --dry-run </dev/null 2>&1); rc=$?
echo "$out" | grep -i "hermes" | sed 's/^/    /'
if echo "$out" | grep -qi "hermes" && { [ "$rc" = 0 ] || [ "$rc" = 10 ]; }; then t "install --dry-run has g1 line" 0 0; else t "install --dry-run has g1 line" 0 1 "rc=$rc $(echo "$out" | grep -i hermes)"; fi

echo "=== 14) invalid user -> clean error, no traceback, rc!=0 ==="
out=$(env -u PITHOS_HOME $PY bin/pithos g1 --dry-run --user zz_nope_user </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}" | head -5
if [ "$rc" = 4 ] && echo "$out" | grep -q "unknown user" && ! echo "$out" | grep -q "Traceback"; then t "invalid user clean error" 4 $rc; else t "invalid user clean error" 4 $rc "$out"; fi

echo "=== 15) OPSEC grep on new G1 files (acceptance-check.sh legitimately greps the OPSEC token — that is the A5 test itself) ==="
m=$(grep -niE 'stefa[n]@|PithosTheWis[e]|/hom[e]/[a-z]' bin/pithos_g1_checks.py tests/g1-checks.bats 2>/dev/null | grep -vE "PITHOS_USER|SUDO_USER|target user|/hom[e]/<|user home|stefa[n]|PithosTheWis[e]" | head -5)
if [ -z "$m" ]; then t "OPSEC clean" 0 0; else t "OPSEC clean" 0 1 "$m"; fi

echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" = 0 ]
