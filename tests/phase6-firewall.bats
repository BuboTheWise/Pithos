#!/usr/bin/env bats
# phase6-firewall.bats — issue #132-B / CLI-SPEC §2.2+§2.4 (install Phase 6: firewall).
#
# Static wiring checks of _run_phase_six() in bin/pithos plus mocked execution
# against tests/phase6_driver.py (f1/f2 entry points replaced with recorders;
# no ufw, iptables, or DOCKER-USER file is ever touched).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase6_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase six failure exit code constant is 26" {
  run grep -q 'EXIT_PHASE_SIX_FAILURE = 26' "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase six wired: _run_phase_six called, aborts with 26" {
  run grep -q '_run_phase_six(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_SIX_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase six after phase five, before the Hermes tail" {
  l_p5=$(awk '/Phase 5: deploying N.O.M.A.D/ {print NR; exit}' "$BIN")
  l_p6=$(awk '/Phase 6: firewall/ {print NR; exit}' "$BIN")
  l_h=$(awk '/Skipping Hermes update/ {print NR; exit}' "$BIN")
  [ -n "$l_p5" ] && [ -n "$l_p6" ] && [ -n "$l_h" ]
  [ "$l_p5" -lt "$l_p6" ]
  [ "$l_p6" -lt "$l_h" ]
}

@test "mocked clean apply run: f1 then f2, RESULT=None" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:f1,f2"* ]]
  [[ "$output" == *"SERVE=false"* ]]
  [[ "$output" == *"LOGS=false"* ]]
}

@test "mocked dry-run run uses dry-run entry points, same order" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:f1,f2"* ]]
}

@test "mocked --serve-lan passes serve_lan=true into the f1 args" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --serve-lan
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"SERVE=true"* ]]
}

@test "mocked --nomad-logs passes nomad_logs=true into the f2 args" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --nomad-logs
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"LOGS=true"* ]]
}

@test "mocked f1 failure aborts with FAIL rc=1, f2 not called" {
  run env P6_F1_RC=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=f1|FAIL|rc=1"* ]]
  [[ "$output" == *"Phase 6: F1"* ]]
  [[ "$output" != *"Phase 6: F2"* ]]
}

@test "mocked f1 raising an exception is reported as FAIL, not a crash" {
  run env P6_RAISE=f1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=f1|FAIL|RuntimeError"* ]]
}

@test "mocked f2 failure after f1 passes" {
  run env P6_F2_RC=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=f2|FAIL|rc=1"* ]]
  [[ "$output" == *"Phase 6: F1"* ]]
}

@test "mocked f2 raising an exception is reported as FAIL, not a crash" {
  run env P6_RAISE=f2 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=f2|FAIL|RuntimeError"* ]]
}
