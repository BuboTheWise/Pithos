#!/usr/bin/env bats
# phase5-nomad.bats — issue #132-A / CLI-SPEC §2.2 (install Phase 5: N.O.M.A.D.).
#
# Static wiring checks of _run_phase_five() in bin/pithos plus mocked execution
# against tests/phase5_driver.py (e3-e6 entry points replaced with recorders;
# no docker, network, or real N.O.M.A.D. is ever touched).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase5_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase five failure exit code constant is 25" {
  run grep -q 'EXIT_PHASE_FIVE_FAILURE = 25' "$BIN"
  [ "$status" -eq 0 ]
}

@test "install subparser declares --no-nomad and --nomad-hold" {
  run grep -q '"--no-nomad"' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q '"--nomad-hold"' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_nup_sequence placeholder stub is gone; phase five wired with 25" {
  run grep -q '_run_nup_sequence' "$BIN"
  [ "$status" -ne 0 ]
  run grep -q '_run_phase_five(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_FIVE_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase five after phase four, before the Hermes tail" {
  l_p4=$(awk '/Phase 4: checking and pulling Ollama models/ {print NR; exit}' "$BIN")
  l_p5=$(awk '/Phase 5: deploying N.O.M.A.D/ {print NR; exit}' "$BIN")
  l_h=$(awk '/Phase 7: Hermes/ {print NR; exit}' "$BIN")
  [ -n "$l_p4" ] && [ -n "$l_p5" ] && [ -n "$l_h" ]
  [ "$l_p4" -lt "$l_p5" ]
  [ "$l_p5" -lt "$l_h" ]
}

@test "mocked clean apply run: e3 then e4 then e5 then e6, RESULT=None" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:e3,e4,e5,e6"* ]]
  [[ "$output" == *"HOLD=false"* ]]
}

@test "mocked dry-run run uses dry-run entry points, same order" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:e3,e4,e5,e6"* ]]
}

@test "mocked --no-nomad skips the phase entirely (no module called)" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --no-nomad
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"SKIP=1"* ]]
  [[ "$output" == *"CALLS:"* ]]
  [[ "$output" != *"CALLS:e"* ]]
  [[ "$output" == *"HOLD=none"* ]]
}

@test "mocked PITHOS_NOMAD=no env skips the phase" {
  run env PITHOS_NOMAD=no python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"SKIP=1"* ]]
  [[ "$output" != *"CALLS:e"* ]]
}

@test "mocked e3 failure aborts with FAIL rc=4, e4-e6 not called" {
  run env P5_E3_RC=4 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=e3|FAIL|rc=4"* ]]
  [[ "$output" == *"Phase 5: E3"* ]]
  [[ "$output" != *"Phase 5: E4"* ]]
  [[ "$output" != *"Phase 5: E5"* ]]
  [[ "$output" != *"Phase 5: E6"* ]]
}

@test "mocked e5 failure after e3/e4 pass, e6 not called" {
  run env P5_E5_RC=4 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=e5|FAIL|rc=4"* ]]
  [[ "$output" == *"Phase 5: E4"* ]]
  [[ "$output" == *"Phase 5: E5"* ]]
  [[ "$output" != *"Phase 5: E6"* ]]
}

@test "mocked e4 raising an exception is reported as FAIL, not a crash" {
  run env P5_RAISE=e4 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=e4|FAIL|RuntimeError"* ]]
  [[ "$output" != *"Phase 5: E6"* ]]
}

@test "mocked --nomad-hold passes hold=true into the e6 args" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --nomad-hold
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"HOLD=true"* ]]
}

@test "mocked PITHOS_NOMAD_HOLD=yes passes hold=true into the e6 args" {
  run env PITHOS_NOMAD_HOLD=yes python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"HOLD=true"* ]]
}

@test "mocked --no-nomad-hold overrides --nomad-hold (hold=false)" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --nomad-hold --no-nomad-hold
  [ "$status" -eq 0 ]
  [[ "$output" == *"HOLD=false"* ]]
}
