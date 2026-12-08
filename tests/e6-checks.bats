#!/usr/bin/env bats
# @tags e6 nomad
#
# Pithos E6 — N.O.M.A.D. update path verification (NUP-1..8)
#
# Correct bats pattern: `run CMD` captures output; assert on $status and
# $output with bash pattern matching. NEVER pipe after `run` — the pipeline
# stage receives nothing (run captures the command's stdout into $output).

PITHOS="$BATS_TEST_DIRNAME/../bin/pithos"
PITHOS_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

@test "E6: e6 check module is invocable" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --help
    [ "$status" -eq 0 ] || { echo "FAIL: pithos_e6_checks.py --help exited $status"; return 1; }
    # line-based grep: bash [[ =~ ]] anchors ^ to string start, not line start
    grep -qE "e6|E6" <<<"$output" || { echo "FAIL: e6 not found in help"; return 1; }
}

@test "E6: pithos e6 --check passes when no containers" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; echo "$output"; return 1; }
    [[ "$output" == *"E6 CHECKS: PASS"* ]] || { echo "FAIL: Expected 'E6 CHECKS: PASS' not found"; echo "$output"; return 1; }
}

@test "E6: pithos e6 --dry-run succeeds" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --dry-run
    [ "$status" -eq 0 ] || { echo "FAIL: E6 dry-run exited $status"; echo "$output"; return 1; }
    [[ "$output" == *"DRY-RUN MODE"* ]] || { echo "FAIL: Expected 'DRY-RUN MODE' not found"; echo "$output"; return 1; }
}

@test "E6: pithos e6 --hold --check sets NUP-8 correctly" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --hold --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 hold check exited $status"; echo "$output"; return 1; }
    [[ "$output" == *"HOLD_CHECK_OK: --nomad-hold enabled"* ]] || { echo "FAIL: Expected NUP-8 OK message not found"; echo "$output"; return 1; }
}

@test "E6: NUP-1 check handles missing containers gracefully" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-1:"* ]] || { echo "FAIL: NUP-1 check section not found in output"; echo "$output"; return 1; }
}

@test "E6: NUP-2 handles missing MySQL gracefully" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-2:"* ]] || { echo "FAIL: NUP-2 check section not found in output"; echo "$output"; return 1; }
}

@test "E6: NUP-3 verifies MySQL version compatibility" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-3:"* ]] || { echo "FAIL: NUP-3 check section not found in output"; echo "$output"; return 1; }
    [[ "$output" == *"MYSQL_VERSION_CHECK: OK"* ]] || { echo "FAIL: NUP-3 version check line not found"; echo "$output"; return 1; }
}

@test "E6: NUP-5 health gate handles missing admin gracefully" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-5:"* ]] || { echo "FAIL: NUP-5 check section not found in output"; echo "$output"; return 1; }
}

@test "E6: NUP-6 admin API tracking works" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-6:"* ]] || { echo "FAIL: NUP-6 check section not found in output"; echo "$output"; return 1; }
    # NUP-6 outcome is environment-dependent: the OK line only appears when a
    # nomad_admin container exposes a snapshot endpoint (real N.O.M.A.D. box).
    # CI has no such container, so the check prints the INFO (or WARNING) line.
    # Accept any of the three outcome lines, same as the NUP-1/2/5 tests.
    if [[ "$output" != *"[E6] OK: Admin API accessible"* \
         && "$output" != *"[E6] INFO: No snapshot endpoint"* \
         && "$output" != *"[E6] WARNING: Could not check NUP-6"* ]]; then
        echo "FAIL: NUP-6 outcome line (OK/INFO/WARNING) not found"; echo "$output"; return 1
    fi
}

@test "E6: NUP-7 rollback generation tracking works" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-7:"* ]] || { echo "FAIL: NUP-7 check section not found in output"; echo "$output"; return 1; }
}

@test "E6: All NUP checks covered" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    n=$(grep -cE "^NUP-[0-9]: " <<<"$output")
    [ "$n" -ge 8 ] || { echo "FAIL: expected >=8 NUP lines, got $n"; return 1; }
}

@test "E6: NUP-4 upstream compose diff check works" {
    run python3 "$PITHOS_ROOT/bin/pithos_e6_checks.py" --check
    [ "$status" -eq 0 ] || { echo "FAIL: E6 check exited $status"; return 1; }
    [[ "$output" == *"NUP-4:"* ]] || { echo "FAIL: NUP-4 check section not found in output"; echo "$output"; return 1; }
}
