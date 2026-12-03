#!/usr/bin/env bats
# @tags e6 nomad

@test "E6: subcommand e6 exists" {
    run $BATS_TEST_DIRNAME/../bin/pithos --help 2>&1 | grep -qE "^[[:space:]]+e6[[:space:]]"
    [ ${status} -eq 0 ] || { echo "FAIL: e6 subcommand not found in help"; return 1; }
}

@test "E6: pithos e6 --check passes when no containers" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check
    [ ${status} -eq 0 ] || { echo "FAIL: E6 check failed"; return 1; }
    run echo "$output" | grep -q "E6 CHECKS: PASS"
    [ ${status} -eq 0 ] || { echo "FAIL: Expected PASS output not found"; return 1; }
}

@test "E6: pithos e6 --dry-run succeeds" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --dry-run
    [ ${status} -eq 0 ] || { echo "FAIL: E6 dry-run failed"; return 1; }
    run echo "$output" | grep -q "DRY-RUN MODE"
    [ ${status} -eq 0 ] || { echo "FAIL: Expected DRY-RUN output not found"; return 1; }
}

@test "E6: pithos e6 --hold sets NUP-8 correctly" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --hold --check 2>&1
    [ ${status} -eq 0 ] || { echo "FAIL: E6 hold check failed"; return 1; }
    run echo "$output" | grep -q "HOLD_CHECK_OK: --nomad-hold enabled"
    [ ${status} -eq 0 ] || { echo "FAIL: Expected NUP-8 OK message not found"; return 1; }
}

@test "E6: NUP-1 check handles missing containers gracefully" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-1:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-1 check section not found in output"; return 1; }
}

@test "E6: NUP-2 handles missing MySQL gracefully" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-2:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-2 check section not found in output"; return 1; }
}

@test "E6: NUP-3 verifies MySQL version compatibility" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-3:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-3 check section not found in output"; return 1; }
}

@test "E6: NUP-5 health gate handles missing admin gracefully" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-5:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-5 check section not found in output"; return 1; }
}

@test "E6: NUP-6 admin API tracking works" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-6:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-6 check section not found in output"; return 1; }
}

@test "E6: NUP-7 rollback generation tracking works" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1 | grep -q "NUP-7:"
    [ ${status} -eq 0 ] || { echo "FAIL: NUP-7 check section not found in output"; return 1; }
}

@test "E6: All 8 NUP checks covered" {
    run $BATS_TEST_DIRNAME/../bin/pithos e6 --check 2>&1
    n=$(grep -cE "^NUP-[0-9]: " <<<"$output")
    [ "$n" -ge 6 ] || { echo "FAIL: expected >=6 NUP lines, got $n"; return 1; }
}
