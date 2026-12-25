#!/usr/bin/env bats
# phase3-ollama-service.bats — Issue #131-B / CLI-SPEC §2.2 (install Phase 3: Ollama service).
# Static wiring checks of _run_phase_three() in bin/pithos plus mocked execution
# against tests/phase3_driver.py (_cmd replaced by a marker recorder; the owned
# drop-in is redirected into a workdir, never /etc/systemd).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase3_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase three failure exit code constant is 23" {
  run grep -q 'EXIT_PHASE_THREE_FAILURE = 23' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase three after phase two, aborting with 23" {
  l_p2=$(awk '/Phase 2: configuring GPU governor/ {print NR}' "$BIN")
  l_p3=$(awk '/Phase 3: configuring Ollama service/ {print NR}' "$BIN")
  l_p4=$(awk '/Phase 4: checking and pulling Ollama models/ {print NR}' "$BIN")
  [ -n "$l_p2" ] && [ -n "$l_p3" ] && [ -n "$l_p4" ]
  [ "$l_p2" -lt "$l_p3" ]
  [ "$l_p3" -lt "$l_p4" ]
  run grep -q '_run_phase_three(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_THREE_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "mocked fresh install writes drop-in with default host and all markers" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"CHANGE:"* ]]
  [ "$(cat "$WORKDIR/p3_install")" = "0" ]
  [ "$(cat "$WORKDIR/p3_enable")" = "0" ]
  [ "$(cat "$WORKDIR/p3_reload")" = "0" ]
  [ "$(cat "$WORKDIR/p3_restart")" = "0" ]
  d="$WORKDIR/dropin/10-pithos.conf"
  [ -f "$d" ]
  grep -q 'OLLAMA_HOST=127.0.0.1:11434' "$d"
  grep -q 'OLLAMA_VULKAN=1' "$d"
}

@test "mocked idempotent re-run: converged drop-in triggers no reload or restart" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  mkdir "$WORKDIR/run1" && mv "$WORKDIR"/p3_* "$WORKDIR/run1/"
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK: drop-in converged; no restart"* ]]
  [ ! -e "$WORKDIR/p3_reload" ]
  [ ! -e "$WORKDIR/p3_restart" ]
  [ -e "$WORKDIR/p3_install" ]
  [ -e "$WORKDIR/p3_enable" ]
}

@test "mocked modified drop-in is rewritten with reload and one restart" {
  mkdir -p "$WORKDIR/dropin"
  printf '[Service]\nEnvironment="OLLAMA_HOST=1.2.3.4:11434"\n' > "$WORKDIR/dropin/10-pithos.conf"
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"CHANGE:"* ]]
  grep -q 'OLLAMA_HOST=127.0.0.1:11434' "$WORKDIR/dropin/10-pithos.conf"
  [ -e "$WORKDIR/p3_reload" ] && [ -e "$WORKDIR/p3_restart" ]
}

@test "mocked --serve-lan renders OLLAMA_HOST=0.0.0.0:11434" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" serve-lan
  [ "$status" -eq 0 ]
  grep -q 'OLLAMA_HOST=0.0.0.0:11434' "$WORKDIR/dropin/10-pithos.conf"
}

@test "mocked --data-dir renders OLLAMA_MODELS and creates the model dir" {
  mkdir -p "$WORKDIR/data"
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" "" "$WORKDIR/data"
  [ "$status" -eq 0 ]
  grep -q "OLLAMA_MODELS=$WORKDIR/data/ollama" "$WORKDIR/dropin/10-pithos.conf"
  [ -d "$WORKDIR/data/ollama" ]
}

@test "mocked dry-run compares only: no package or systemctl calls, drop-in untouched" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" != *"p3_"* ]]
  [ ! -e "$WORKDIR/dropin/10-pithos.conf" ]
}

@test "mocked dry-run on converged drop-in reports nothing to do" {
  python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" >/dev/null
  rm -f "$WORKDIR"/p3_*
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"drop-in converged; nothing to do"* ]]
  [[ "$output" != *"p3_"* ]]
}

@test "mocked pacman failure returns FAIL (caller exits 23)" {
  run env P3_INSTALL_RC=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=ollama-service|FAIL|package install failed"* ]]
  [ ! -e "$WORKDIR/p3_reload" ]
}