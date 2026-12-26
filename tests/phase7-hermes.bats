#!/usr/bin/env bats
# phase7-hermes.bats — issue #132-C / CLI-SPEC §2.2 + INSTALLER-REQUIREMENTS (REQ-HER).
#
# Static wiring checks of _run_phase_seven() in bin/pithos, the stub purge
# gate, plus mocked execution against tests/phase7_driver.py (g1_install_phase
# replaced with a recorder; no hermes binary, no network, no install.sh).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase7_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase seven failure exit code constant is 27" {
  run grep -q 'EXIT_PHASE_SEVEN_FAILURE = 27' "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase seven wired: _run_phase_seven called, aborts with 27" {
  run grep -q '_run_phase_seven(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_SEVEN_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase seven after phase five and six" {
  l_p5=$(awk '/Phase 5: deploying N.O.M.A.D/ {print NR; exit}' "$BIN")
  l_p6=$(awk '/Phase 6: firewall/ {print NR; exit}' "$BIN")
  l_p7=$(awk '/Phase 7: Hermes/ {print NR; exit}' "$BIN")
  [ -n "$l_p5" ] && [ -n "$l_p6" ] && [ -n "$l_p7" ]
  [ "$l_p5" -lt "$l_p6" ]
  [ "$l_p6" -lt "$l_p7" ]
}

@test "install parser exposes --hermes-profile" {
  run grep -q -- '--hermes-profile' "$BIN"
  [ "$status" -eq 0 ]
}

@test "the _run_hermes_update stub is gone" {
  run grep -c '_run_hermes_update' "$BIN"
  [ "$status" -ne 0 ]
}

@test "stub purge gate: no placeholder / hermes --help in bin/pithos" {
  run grep -inE "placeholder|hermes.*--help" "$BIN"
  [ "$status" -ne 0 ]
}

@test "phase seven invokes pithos_g1_checks.g1_install_phase" {
  run grep -q 'pithos_g1_checks' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'g1_install_phase' "$BIN"
  [ "$status" -eq 0 ]
}

@test "mocked clean apply run: g1 called once, RESULT=None, defaults propagated" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --user builder
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:g1"* ]]
  [[ "$output" == *"SKIP=false"* ]]
  [[ "$output" == *"USER=builder"* ]]
  [[ "$output" == *"PROFILE=oracle"* ]]
  [[ "$output" == *"DRY=false"* ]]
}

@test "mocked --hermes-profile overrides the oracle default" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --hermes-profile scout
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"PROFILE=scout"* ]]
}

@test "mocked dry-run run passes dry_run=true into g1; rc=10 (would-change) accepted" {
  run env P7_RC=10 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:g1"* ]]
  [[ "$output" == *"DRY=true"* ]]
}

@test "mocked --no-hermes: SKIP logged, g1 never called, nothing touched" {
  run python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --no-hermes
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CALLS:"* ]]
  [[ "$output" != *"CALLS:g1"* ]]
  [[ "$output" == *"SKIP=true"* ]]
  [[ "$output" == *"SKIP: --no-hermes"* ]]
}

@test "mocked PITHOS_HERMES=no env: SKIP logged, g1 never called" {
  run env PITHOS_HERMES=no python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" != *"CALLS:g1"* ]]
  [[ "$output" == *"SKIP=true"* ]]
}

@test "mocked g1 failure (rc=4) → hermes FAIL rc=4" {
  run env P7_RC=4 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=hermes|FAIL|rc=4"* ]]
  [[ "$output" == *"CALLS:g1"* ]]
}

@test "mocked g1 raising an exception is reported as FAIL, not a crash" {
  run env P7_RAISE=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=hermes|FAIL|RuntimeError"* ]]
  [[ "$output" == *"CALLS:g1"* ]]
}

@test "update path routes Hermes through g1 (issue #133: update delegates to _run_install)" {
  # issue #133 (IDEM-1) removed _apply_hermes_update/_apply_nup_sequence; the
  # converged path is update → _run_install → phase seven → g1_install_phase.
  local section
  section=$(awk '/^def _run_update\(/{f=1; next} f && /^def [a-z_]+\(/{exit} f' "$BIN")
  [[ "$section" == *"return _run_install(args)"* ]]
  # and the install path reaches g1 through phase seven
  grep -q "g1_install_phase" "$BIN"
  grep -q "_run_phase_seven" "$BIN"
}

@test "update path stubs _apply_hermes_update / _apply_nup_sequence removed (issue #133)" {
  # IDEM-1: one converged path only — the old apply stubs are gone.
  run grep -E '^def _apply_hermes_update\(|^def _apply_nup_sequence\(' "$BIN"
  [ "$status" -ne 0 ]
}
