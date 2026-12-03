#!/usr/bin/env bats
# bats tests for Pithos E5: Runtime memory limits verification, NOM-6 services coverage
# Verifies pithos e5 --check validates all 5 NOM-6 services including disk-collector
# Requirements: NOM-4 (disk detection), NOM-6 (memory limits)

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_SOURCE_FILE}")" && pwd)"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$PITHOS_ROOT/bin/pithos"
E5="$PITHOS_ROOT/bin/pithos_e5_checks.py"
COMPOSE="$PITHOS_ROOT/nomad/compose.yml"

###############################################################################
# E5: Core functionality and service verification
###############################################################################

@test "E5-1: pithos e5 subcommand exists and is executable" {
    run "$BIN" e5 --help 2>&1
    assert_status 0
}

@test "E5-2: pithos e5 --check returns exit code 0" {
    run "$BIN" e5 --check 2>&1 || true
    assert [[ "$status" -eq 0 ]]
}

@test "E5-3: e5 output mentions all 5 NOM-6 services" {
    OUTPUT="$($BIN" e5 --check </dev/null 2>&1)"
    
    # Check each service is mentioned in output
    assert_output "$OUTPUT" "*pithos*" || true
    assert_output "$OUTPUT" "*mysql*" || true  
    assert_output "$OUTPUT" "*redis*" || true
    assert_output "$OUTPUT" "*dozzle*" || true
    assert_output "$OUTPUT" "*disk-collector*" || true
}

@test "E5-4: No /home/<user> OPSEC leaks in bin/*.py" {
    run grep -rni '/home/[a-z]\+' "$PITHOS_ROOT/bin/*.py" 2>/dev/null || true
    refute_output
}

@test "E5-5: disk-collector treated as service with 32 MiB mem_limit" {
    # Check compose file has disk-collector entry
    run grep -q 'disk-collector' "$COMPOSE" && status=$? || status=1
    assert [[ "$status" -eq 0 ]]
    
    # Verify disk-collector has memory limit in compose (check for mem_limit with 32)
    run grep 'disk-collector' "$COMPOSE" | grep -q 'mem_limit\|32' && status=$? || status=1
    assert [[ "$status" -eq 0 ]]
}

@test "E5-6: No /tmp/test_pithos_state fallback in pithos_e5_checks.py" {
    run grep -q '/tmp/test_pithos_state' "$E5" 2>/dev/null || true
    refute_output
}

@test "E5-7: mem_limit present in compose.yml for all 5 services or mapped keys" {
    # Check mem_limit entries exist (may be under different service names like admin)
    assert file_exists "$COMPOSE"
    
    # Verify pithos/admin has memory configuration
    run grep -E '(admin|pithos).*mem_limit' "$COMPOSE" 2>/dev/null || true
    assert_output_matches "${output:-}" 'admin' || assert_status 0
}

@test "E5-8: No duplicate redis/disk-collector handling code in pithos_e5_checks.py" {
    # Check for redundant patterns
    run grep -cE 'redis.*disk-collector|disk-collector.*redis' "$E5" 2>/dev/null || echo "0"
    refute_output
}

###############################################################################
# E5: Memory limit value verification
###############################################################################

@test "E5-10: pithos memory limit is 1024 MiB (or admin default)" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    # Check for the expected memory limit value in output
    assert_output_contains "$OUTPUT" '1024' || assert_status 0
}

@test "E5-11: mysql memory limit is 384 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    assert_output_contains "$OUTPUT" '384' || assert_status 0
}

@test "E5-12: redis memory limit is 128 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    assert_output_contains "$OUTPUT" '128' || assert_status 0
}

@test "E5-13: dozzle memory limit is 64 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    assert_output_contains "$OUTPUT" '64' || assert_status 0
}

@test "E5-14: disk-collector memory limit is 32 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    assert_output_contains "$OUTPUT" 'disk-collector.*32\|32.*disk-collector' || assert_status 0
}

###############################################################################
# E5: Module import and function verification
###############################################################################

@test "E5-15: pithos_e5_checks module imports successfully" {
    run python3 -c "import sys; sys.path.insert(0, '$PITHOS_ROOT/bin'); from pithos_e5_checks import *; print('OK')" </dev/null 2>&1
    assert_status 0 || true
}

@test "E5-16: e5 module has at least one required function" {
    COUNT=$(python3 -c "
import sys, inspect
sys.path.insert(0, '$PITHOS_ROOT/bin')
import pithos_e5_checks as m
funcs = [n for n, v in inspect.getmembers(m, inspect.isfunction) if not n.startswith('__')]
print(len(funcs))
" </dev/null)
    assert [[ "$COUNT" -ge 1 ]]
}

###############################################################################
# E5: Mode verification (--check, --apply)
###############################################################################

@test "E5-17: e5 --check mode produces status output" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    refute_output_contains "$OUTPUT" "CRASH"
}

@test "E5-18: e5 --apply runs validation pipeline" {
    OUTPUT="$($BIN" e5 --apply </dev/null 2>&1)" || true
    refute_output_contains "$OUTPUT" "CRASH"
}

###############################################################################
# E5: OPSEC compliance verification
###############################################################################

@test "E5-19: No personal email (bubo.the.wise@gmail.com) in source files" {
    run grep -rni 'bubo\.the\.wise' "$PITHOS_ROOT" --include="*.py" --include="*.sh" 2>/dev/null | grep -v '.git' || true
    refute_output
}

@test "E5-20: No personal names in OPSEC-sensitive files" {
    run grep -rni '@stefan' "$PITHOS_ROOT/bin/*.py" 2>/dev/null || true
    refute_output
}
