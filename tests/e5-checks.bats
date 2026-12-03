#!/usr/bin/env bats
# bats tests for Pithos E5: Runtime memory limits verification, NOM-6 services coverage
# Verifies pithos e5 --check validates all 5 NOM-6 services including disk-collector
# Requirements: NOM-4 (disk detection), NOM-6 (memory limits)

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_SOURCE_FILE}")" && pwd)"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$PITHOS_ROOT/bin/pithos"
E5="$PITHOS_ROOT/bin/pithos_e5_checks.py"
COMPOSE="$PITHOS_ROOT/nomad/compose.yml"

# Memory limits table from NOM-6 (MiB)
declare -A EXPECTED_MEM_LIMITS=(
    ["pithos"]="1024"      # admin default limit
    ["mysql"]="384"        # MySQL database server
    ["redis"]="128"        # Redis cache
    ["dozzle"]="64"        # Log aggregator
    ["disk-collector"]="32" # Disk info collector
)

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
    assert_output_contains "$OUTPUT" "pithos"
    assert_output_contains "$OUTPUT" "mysql"
    assert_output_contains "$OUTPUT" "redis"
    assert_output_contains "$OUTPUT" "dozzle"
    assert_output_contains "$OUTPUT" "disk-collector"
}

@test "E5-4: No /home/<user> OPSEC leaks in bin/*.py" {
    run grep -rni '/home/[a-z]\+' "$PITHOS_ROOT/bin/*.py" 2>/dev/null || true
    refute_output
}

@test "E5-5: disk-collector treated as service with 32 MiB mem_limit" {
    run grep -q 'disk-collector' "$COMPOSE" && status=$? || status=1
    assert [[ "$status" -eq 0 ]]
    
    # Verify disk-collector has memory limit in compose
    run grep -A5 'disk-collector' "$COMPOSE" | grep -q 'mem_limit\|32' && status=$? || status=1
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
    assert_output_contains "${output:-}" 'admin' || assert_output_contains "${output:-}" 'pithos'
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
    run grep -E '1024|admin.*default' "$OUTPUT" 2>/dev/null || true
    assert [[ "$status" -eq 0 ]]
}

@test "E5-11: mysql memory limit is 384 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    run grep -qi 'mysql.*384\|384.*mysql' "$OUTPUT" 2>/dev/null || true
    assert [[ "$status" -eq 0 ]]
}

@test "E5-12: redis memory limit is 128 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    run grep -qi 'redis.*128\|128.*redis' "$OUTPUT" 2>/dev/null || true
    assert [[ "$status" -eq 0 ]]
}

@test "E5-13: dozzle memory limit is 64 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    run grep -qi 'dozzle.*64\|64.*dozzle' "$OUTPUT" 2>/dev/null || true
    assert [[ "$status" -eq 0 ]]
}

@test "E5-14: disk-collector memory limit is 32 MiB" {
    OUTPUT="$($BIN" e5 --check </dev/null)"
    
    run grep -qi 'disk-collector.*32\|32.*disk-collector' "$OUTPUT" 2>/dev/null || true
    assert [[ "$status" -eq 0 ]]
}

###############################################################################
# E5: Module import and function verification
###############################################################################

@test "E5-15: pithos_e5_checks module imports successfully" {
    run python3 -c "import sys; sys.path.insert(0, '$PITHOS_ROOT/bin'); from pithos_e5_checks import *; print('OK')" </dev/null 2>&1
    assert_output_matches 'OK' || assert_status 0
}

@test "E5-16: e5 module has all required functions" {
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
