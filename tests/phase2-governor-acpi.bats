#!/usr/bin/env bats
# phase2-governor-acpi.bats — Issue #131-A / CLI-SPEC §2.2 (install Phase 2: governor & ACPI).
# Static wiring checks of _run_phase_two() in bin/pithos plus mocked execution
# against fake pithos_c1_checks / pithos_c2_checks modules (tests/phase2_driver.py).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase2_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "install subparser declares --no-governor" {
  run grep -q 'add_argument("--no-governor"' "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase two failure exit code constant is 22" {
  run grep -q 'EXIT_PHASE_TWO_FAILURE = 22' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase two after phase oneb, aborting with 22" {
  l_1b=$(awk '/PHASE 1b\] FAILED/ {print NR}' "$BIN")
  l_p2=$(awk '/Phase 2: configuring GPU governor/ {print NR}' "$BIN")
  l_p3=$(awk '/Phase 3: configuring Ollama service/ {print NR}' "$BIN")
  [ -n "$l_1b" ] && [ -n "$l_p2" ] && [ -n "$l_p3" ]
  [ "$l_1b" -lt "$l_p2" ]
  [ "$l_p2" -lt "$l_p3" ]
  run grep -q '_run_phase_two(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_TWO_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "mocked clean install invokes both c1 and c2" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"MARKERS:c1_apply,c1_verify,c2_apply"* ]]
}

@test "mocked --no-governor skips c1 entirely, c2 still runs" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" no_governor
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"MARKERS:c2_apply"* ]]
  [[ "$output" != *"c1_"* ]]
}

@test "mocked --no-acpi-fix runs c1, skips c2" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" no_acpi_fix
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"MARKERS:c1_apply,c1_verify"* ]]
  [[ "$output" != *"c2_"* ]]
}

@test "mocked both skip flags produce no module invocations" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" no_governor no_acpi_fix
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" != *"c1_"* ]]
  [[ "$output" != *"c2_"* ]]
}

@test "mocked governor verify failure returns FAIL (caller exits 22)" {
  run env P2_VERIFY_RC=4 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=governor|FAIL|"* ]]
}

@test "mocked acpi reboot (rc 128) is recorded non-fatal" {
  run env P2_ACPI_RC=128 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"[c2] REBOOT:"* ]]
}

@test "mocked acpi apply failure returns FAIL" {
  run env P2_ACPI_RC=7 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=acpi-fix|FAIL|"* ]]
}