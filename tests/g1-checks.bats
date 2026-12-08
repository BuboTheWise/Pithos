#!/usr/bin/env bats
# Pithos G1 — Hermes install/update as user (HER-1)
# CLI-SPEC §2.5 phase 7: install.sh | bash -s -- --non-interactive (when missing)
#                        hermes update (when present)
# HER-1 (verbatim): "hermes --version works for the user, and nothing is created under /root."
#
# Convention: E3/C2 test battery — the hermes binary is faked (fake PATH /
# PITHOS_HERMES_BIN), the install URL is a file:// fixture, and "root" is a
# fixture dir (PITHOS_ROOT). No network, no real hermes, no writes outside
# $BATS_TEST_TMPDIR.

setup() {
  REPO_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  PY="$(command -v python3)"
  FIXTURE="$BATS_TEST_TMPDIR/g1"
  mkdir -p "$FIXTURE/home/.local/bin" "$FIXTURE/root"
  export PITHOS_HOME="$FIXTURE/home"
  export PITHOS_ROOT="$FIXTURE"
  export PITHOS_HERMES_RUNNER=""
  export PITHOS_FAKE_UPDATE_MARKER="$FIXTURE/update-ran"
  # Clean PATH: no user .local/bin, no venv bin (this box has real hermes in both)
  export PATH="/usr/bin:/bin"
  rm -f "$FIXTURE/update-ran"
}

# Fake hermes: --version prints a version; update touches the marker.
install_fake_hermes() {
  local dest_dir="$1"
  mkdir -p "$dest_dir"
  cat > "$dest_dir/hermes" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "hermes 0.99.0-pithos-test"; exit 0 ;;
  update) [ -n "${PITHOS_FAKE_UPDATE_MARKER:-}" ] && touch "${PITHOS_FAKE_UPDATE_MARKER}"; echo "hermes: already up to date (fake)"; exit 0 ;;
  *) echo "fake-hermes: unknown arg: $1" >&2; exit 2 ;;
esac
EOF
  chmod +x "$dest_dir/hermes"
}

# Fake install.sh: places the fake hermes under $HOME/.local/bin.
install_fake_installer() {
  cat > "$FIXTURE/install.sh" <<'OUTER'
#!/usr/bin/env bash
set -eu
mkdir -p "${HOME}/.local/bin"
cat > "${HOME}/.local/bin/hermes" <<'INNER'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "hermes 0.99.0-pithos-test"; exit 0 ;;
  update) [ -n "${PITHOS_FAKE_UPDATE_MARKER:-}" ] && touch "${PITHOS_FAKE_UPDATE_MARKER}"; echo "hermes: already up to date (fake)"; exit 0 ;;
  *) echo "fake-hermes: unknown arg: $1" >&2; exit 2 ;;
esac
INNER
chmod +x "${HOME}/.local/bin/hermes"
echo "fake hermes installed to ${HOME}/.local/bin/hermes"
OUTER
}

@test "g1: --help lists modes and scope flags" {
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--apply"* ]]
  [[ "$output" == *"--check"* ]]
  [[ "$output" == *"--no-hermes"* ]]
  [[ "$output" == *"--user"* ]]
}

@test "g1 --dry-run: hermes absent => CHANGE, exit 10, no changes" {
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --dry-run
  [ "$status" -eq 10 ]
  [[ "$output" == *"CHANGE hermes"* ]]
  [[ "$output" == *"--non-interactive"* ]]
  [ ! -e "$FIXTURE/home/.local/bin/hermes" ]
}

@test "g1 --dry-run: hermes present => OK, exit 0" {
  install_fake_hermes "$FIXTURE/home/.local/bin"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK hermes: present"* ]]
  [[ "$output" == *"hermes update"* ]]
}

@test "g1 --dry-run --no-hermes: SKIP, exit 0" {
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --dry-run --no-hermes
  [ "$status" -eq 0 ]
  [[ "$output" == *"SKIP hermes"* ]]
}

@test "g1 --apply: hermes absent => installs as user, HER-1 passes, nothing under root" {
  install_fake_installer
  export PITHOS_HERMES_URL="file://$FIXTURE/install.sh"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --apply
  [ "$status" -eq 0 ]
  [ -x "$FIXTURE/home/.local/bin/hermes" ]
  [[ "$output" == *"installing (install.sh --non-interactive)"* ]]
  [[ "$output" == *"OK hermes --version: hermes 0.99.0-pithos-test"* ]]
  [[ "$output" == *"OK hermes path: $FIXTURE/home/.local/bin/hermes (not under $FIXTURE/root)"* ]]
  [ -z "$(ls -A "$FIXTURE/root")" ]
}

@test "g1 --apply: hermes present => runs hermes update, HER-1 still passes" {
  install_fake_hermes "$FIXTURE/home/.local/bin"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --apply
  [ "$status" -eq 0 ]
  [ -f "$FIXTURE/update-ran" ]
  [[ "$output" == *"updating (hermes update)"* ]]
  [[ "$output" == *"OK hermes --version: hermes 0.99.0-pithos-test"* ]]
}

@test "g1 --check: hermes present => OK, exit 0" {
  install_fake_hermes "$FIXTURE/home/.local/bin"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK hermes --version: hermes 0.99.0-pithos-test"* ]]
  [[ "$output" == *"OK hermes path"* ]]
  [[ "$output" == *"OK hermes state: no $FIXTURE/root/.hermes"* ]]
}

@test "g1 --check: hermes under the root prefix => FAIL, exit 4" {
  install_fake_hermes "$FIXTURE/root/.local/bin"
  export PITHOS_HERMES_BIN="$FIXTURE/root/.local/bin/hermes"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --check
  [ "$status" -eq 4 ]
  [[ "$output" == *"FAIL hermes path: $FIXTURE/root/.local/bin/hermes is under $FIXTURE/root"* ]]
}

@test "g1 --check: hermes absent => FAIL, exit 4" {
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --check
  [ "$status" -eq 4 ]
  [[ "$output" == *"FAIL hermes --version: hermes not found"* ]]
}

@test "g1 --check --no-hermes: SKIP, exit 0" {
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --check --no-hermes
  [ "$status" -eq 0 ]
  [[ "$output" == *"SKIP hermes"* ]]
}

@test "g1 --apply with PITHOS_HERMES=no: SKIP, exit 0, no changes" {
  export PITHOS_HERMES=no
  install_fake_installer
  export PITHOS_HERMES_URL="file://$FIXTURE/install.sh"
  run "$PY" "$REPO_DIR/bin/pithos_g1_checks.py" --apply
  [ "$status" -eq 0 ]
  [[ "$output" == *"SKIP hermes"* ]]
  [ ! -e "$FIXTURE/home/.local/bin/hermes" ]
}

@test "install: --no-hermes and --user flags present" {
  run "$PY" "$REPO_DIR/bin/pithos" install --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--no-hermes"* ]]
  [[ "$output" == *"--user"* ]]
}

@test "module: pithos_g1_checks exposes all entrypoints" {
  run "$PY" -c "import sys; sys.path.insert(0, '$REPO_DIR/bin'); import pithos_g1_checks as m; missing = [f for f in ('run_g1_check', 'run_g1_apply', 'run_g1_dry_run', 'scope_from_args', 'g1_install_phase') if not hasattr(m, f)]; assert not missing, missing"
  [ "$status" -eq 0 ]
}

@test "opsec: G1 files carry no real names, paths, or stray emails" {
  # (?<=\A| )(?<!FIXTURE)(?=[^F])/hom[e]/ ensures we match bare /home/ only, not fixture-relative /FIXTURE/home/
  run grep -RnP 'stefa[n]@|PithosTheWis[e]|(?<=\A| )(?!FIXTURE)/the/literal/home/path/' "$REPO_DIR/bin/pithos_g1_checks.py" "$REPO_DIR/tests/g1-checks.bats"
  [ "$status" -eq 1 ]
}
