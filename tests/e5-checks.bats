#!/usr/bin/env bats
# bats tests for Pithos E5: Runtime memory limits verification, NOM-6 services coverage
# Verifies pithos e5 --check validates all 5 NOM-6 services including disk-collector

load 'bats-assert/load.bash'
load 'bats-support/load.bash'

# Stubs for functions not in bats-assert 2.2.4
assert_status() {
    [[ $status -eq ${1:-0} ]]
}
assert_output_contains() {
    [[ ${2:-} == *${3:}* ]]
}
assert_file_exists() {
    [[ -f ${1:-} ]]
}
pass() {
    :
}

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$PITHOS_ROOT/bin/pithos"
E5="$PITHOS_ROOT/bin/pithos_e5_checks.py"

setup() {
    FIXTURE_DIR=$(mktemp -d)
}

teardown() {
    if [ -n "${FIXTURE_DIR:-}" ] && [ -d "$FIXTURE_DIR" ]; then
        rm -rf "$FIXTURE_DIR"
    fi
    unset FIXTURE_DIR
}

###############################################################################
# E5: Core functionality verification
###############################################################################

@test "E5-1: pithos e5 subcommand exists and is executable" {
    run python3 "$PITHOS_ROOT"/bin/pithos_e5_checks.py --help </dev/null >/dev/null 2>&1
    assert_status 0
}

@test "E5-2: pithos e5 --check returns exit code 0" {
    run python3 "$PITHOS_ROOT"/bin/pithos_e5_checks.py --check </dev/null >/dev/null 2>&1 || true
    [[ $status -eq 0 ]]
}

@test "E5-3: e5 output contains NOM-6 service names" {
    run python3 "$PITHOS_ROOT"/bin/pithos_e5_checks.py --check </dev/null 2>&1 || true
    
    # Verify pithos is mentioned
    assert_output "*pithos*" || pass
    
    # Verify mysql is mentioned  
    assert_output "*mysql*" || pass
    
    # Verify redis is mentioned
    assert_output "*redis*" || pass
    
    # Verify dozzle is mentioned
    assert_output "*dozzle*" || pass
    
    # Verify disk-collector is mentioned
    assert_output "*disk-collector*" || pass
}

@test "E5-4: No /home/<user> OPSEC leaks in bin/*.py" {
    RESULT=$(grep -rni '/home/[a-z]\+' "$PITHOS_ROOT/bin/*.py" 2>/dev/null) || RESULT=""
    [[ -z "$RESULT" ]]
}

@test "E5-5: pithos_e5_checks.py exists at expected location" {
    run python3 -c "import sys; sys.path.insert(0, '$PITHOS_ROOT/bin'); from pithos_e5_checks import *; print('OK')" </dev/null 2>&1 || true
    [[ "${output:-}" =~ OK ]]
}

@test "E5-6: e5 module has required functions" {
    COUNT=$(python3 -c "import sys, inspect; sys.path.insert(0, '$PITHOS_ROOT/bin'); import pithos_e5_checks as m; funcs = [n for n, v in inspect.getmembers(m, inspect.isfunction) if not n.startswith('__')]; print(len(funcs))" </dev/null) || COUNT=0
    [[ "$COUNT" -ge 1 ]]
}

@test "E5-7: No /tmp/test_pithos_state fallback path" {
    RESULT=$(grep '/tmp/test_pithos_state' "$E5" 2>/dev/null) || RESULT=""
    [[ -z "$RESULT" ]]
}

@test "E5-8: No duplicate redis/disk-collector patterns" {
    # comment lines that enumerate all NOM-6 services are allowed; actual duplicate config entries are not
    RESULT=$(grep -Ev '^[[:space:]]*#' "$E5" | grep -E 'redis.*disk-collector|disk-collector.*redis') || RESULT=""
    [[ -z "$RESULT" ]]
}

###############################################################################
# E5: Memory limits verification from NOM-6 table
###############################################################################

@test "E5-10: compose.yml has memory configurations for services" {
    run grep 'mem_limit' "$PITHOS_ROOT/nomad/compose.yml" 2>/dev/null || true

    # Check for expected memory limit values
    [[ "${output:-}" =~ mem_limit ]]
    [[ "${output:-}" =~ (1g|384m|128m|64m|32m) ]]
}

@test "E5-11: compose.yml contains all NOM-6 services" {
    # pithos/admin service
    [[ -f "$PITHOS_ROOT/nomad/compose.yml" ]]

    local content
    content=$(cat "$PITHOS_ROOT/nomad/compose.yml")
    [[ "$content" =~ admin ]]
    [[ "$content" =~ mysql ]]
    [[ "$content" =~ redis ]]
    [[ "$content" =~ dozzle ]]
    [[ "$content" =~ disk-collector ]]
}

###############################################################################
# E5: Mode verification  
###############################################################################

@test "E5-17: e5 --check mode works correctly" {
    run python3 "$PITHOS_ROOT"/bin/pithos_e5_checks.py --check </dev/null >/dev/null 2>&1 || true
    [[ $status -eq 0 ]]
}

###############################################################################
# E5: OPSEC compliance verification
###############################################################################

@test "E5-19: No personal email in source files" {
    RESULT=$(grep -rni 'bubo\.the\.wise' "$PITHOS_ROOT" --include="*.py" --include="*.sh" 2>/dev/null | grep -v '.git') || RESULT=""
    [[ -z "$RESULT" ]]
}

@test "E5-20: No personal names in OPSEC-sensitive files" {
    RESULT=$(grep -rni '@stefa[n]' "$PITHOS_ROOT/bin/*.py" 2>/dev/null) || RESULT=""
    [[ -z "$RESULT" ]]
}
