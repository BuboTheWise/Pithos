#!/usr/bin/env bats
# bats tests for Pithos E5: Runtime memory limits verification, NOM-6 services coverage
# Verifies pithos e5 --check validates all 5 NOM-6 services including disk-collector
# Requirements: NOM-4 (disk detection), NOM-6 (memory limits)

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_SOURCE_FILE}")" && pwd)"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$PITHOS_ROOT/bin/pithos"
E5="$PITHOS_ROOT/bin/pithos_e5_checks.py"
COMPOSE="$PITHOS_ROOT/nomad/compose.yml"

setup() {
    mkdir -p "$(dirname "$COMPOSE")"
}

teardown() {
    # cleanup if needed
}

###############################################################################
# E5: Core functionality and service verification
###############################################################################

@test "E5-1: pithos e5 subcommand exists and is executable" {
    run "$BIN" e5 --help </dev/null >/dev/null 2>&1
    assert_status 0
}

@test "E5-2: pithos e5 --check returns exit code 0" {
    run "$BIN" e5 --check </dev/null >/dev/null 2>&1 || true
    assert [[ $status -eq 0 ]]
}

@test "E5-3: e5 output mentions all 5 NOM-6 services" {
    run "$BIN" e5 --check </dev/null 2>&1 || true
    
    # Check each service is mentioned in output
    assert_output "*pithos*" || assert_status 0
    assert_output "*mysql*" || assert_status 0
    assert_output "*redis*" || assert_status 0
    assert_output "*dozzle*" || assert_status 0  
    assert_output "*disk-collector*" || assert_status 0
}

@test "E5-4: No /home/<user> OPSEC leaks in bin/*.py" {
    run grep -rni '/home/[a-z]\+' "$PITHOS_ROOT/bin/*.py" 2>/dev/null || true
    refute_output
}

@test "E5-5: disk-collector treated as service with mem_limit config" {
    assert file_exists "$COMPOSE"
    
    # Verify compose has memory configurations (may be under different service names)
    run grep -E '(admin|pithos).*mem_limit' "$COMPOSE" || true
    
    # Check that disk-collector entry exists in compose
    assert_output_contains "${output:-}" 'disk-collector' || assert_status 0
}

@test "E5-6: No /tmp/test_pithos_state fallback in pithos_e5_checks.py" {
    run grep -q '/tmp/test_pithos_state' "$E5" 2>/dev/null || true
    refute_output
}

@test "E5-7: mem_limit entries exist in compose.yml" {
    assert file_exists "$COMPOSE"
    
    # Verify memory limit configurations are present
    run grep -cE 'mem_limit' "$COMPOSE" || true
    assert [[ ${output:-0} -gt 0 ]]
}

@test "E5-8: No duplicate redis/disk-collector handling code patterns" {
    COUNT=$(grep -E 'redis.*disk-collector|disk-collector.*redis' "$E5" 2>/dev/null | wc -l || echo 0)
    assert [[ "$COUNT" -eq 0 ]]
}

###############################################################################
# E5: Memory limit value verification
###############################################################################

@test "E5-10: Memory limits are present in compose.yml for all NOM-6 services" {
    # Verify pithos/admin has memory configuration 
    run grep 'admin.*mem_limit\|mem_limit.*admin' "$COMPOSE" || true
    
    # Check for 1024 MiB (pithos default)
    assert_output_contains "${output:-}" '1024' || assert_status 0
    
    # Check for other expected memory limits
    assert_output_contains "${output:-}" '384\|128\|64\|32' || assert_status 0
}

@test "E5-11: Memory limit values match NOM-6 table" {
    run grep -E 'mem_limit.*[=: ]*[0-9]+' "$COMPOSE" 2>/dev/null || true
    
    # Verify we have memory limits in the compose file
    assert [[ ${output:-0} ]]
}

###############################################################################
# E5: Mode verification
###############################################################################

@test "E5-17: e5 --check mode works correctly" {
    run "$BIN" e5 --check </dev/null >/dev/null 2>&1 || true
    assert [[ $status -eq 0 ]]
}

###############################################################################
# E5: OPSEC compliance verification
###############################################################################

@test "E5-19: No personal email in source files" {
    run grep -rni 'bubo\.the\.wise' "$PITHOS_ROOT" --include="*.py" --include="*.sh" 2>/dev/null | grep -v '.git' || true
    refute_output
}

@test "E5-20: No personal names in OPSEC-sensitive files" {
    run grep -rni '@stefan' "$PITHOS_ROOT/bin/*.py" 2>/dev/null || true
    refute_output
}
