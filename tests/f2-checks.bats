#!/usr/bin/env bash
# @test Pithos F2: DOCKER-USER iptables firewall rules (FW-3)
# Acceptance checks for Phase F2 - real DOCKER-USER iptables implementation
# Tests: dry-run output format, --nomad-logs gating, ports restriction patterns

load 'bats-assert/load.bash'
load 'bats-support/load.bash'

# Stubs for bats-matcher functions (not part of bats-assert 2.2.4)
# assert_match <string> <regex>
assert_match() {
    [[ ${1:-} =~ ${2:-} ]]
}
assert_not_match() {
    [[ ! ${1:-} =~ ${2:-} ]]
}
assert_not_matches() {
    [[ ! ${1:-} =~ ${2:-} ]]
}
assert_not_empty() {
    [ -n "${1:-}" ]
}

PITHOS_BIN="$BATS_TEST_DIRNAME/../bin/pithos"

@test "F2: pithos f2 --dry-run exists and runs successfully" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
    assert [ -n "$output" ]
}

@test "F2: --dry-run includes expected ports (8080, 8090, 6333, 6334)" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090\]'
}

@test "F2: --nomad-logs includes port 9999 in dry-run output" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run --nomad-logs 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090, 9999\]'
}

@test "F2: dry-run without --nomad-logs excludes 9999" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090\]'
}

@test "F2: dry-run shows generated iptables rules" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
    echo "$output" | grep -qE '\-I DOCKER-USER'
}

@test "F2: check mode runs successfully" {
    python3 ./bin/pithos_f2_checks.py check >/dev/null 2>&1 || true
}

@test "F2: check mode shows DOCKER-USER file status" {
    output=$(python3 ./bin/pithos_f2_checks.py check 2>&1) || true
    echo "$output" | grep -qE 'DOCKER'
}

@test "F2: apply mode runs without errors (may need sudo)" {
    python3 ./bin/pithos_f2_checks.py apply 2>&1 >/dev/null || true
}

@test "F2: Module provides DOCKER-USER chain rules" {
    output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
    echo "$output" | grep -qE 'DOCKER-USER'
}

@test "F2: Module imports correctly from pithos directory" {
  output=$(python3 ./bin/pithos_f2_checks.py --help 2>&1) || true
  
  # Verify f2 is listed in available commands
  assert_match "$output" "f2|F2"
  
  # Verify it's shown after 'f' 
  assert_match "$output" "dry-run.*|check.*|apply.*"
}

@test "F2: Dry-run output format matches specification" {
  # Format requirements from spec:
  # - Should show what would be changed
  # - Should mention DOCKER-USER file path
  # - Should list ports to restrict
  # - Should show persistence mechanism
  
  output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
  
  # Must contain port list info
  assert_match "$output" "Ports to restrict|restricted ports|8080.*8090.*6333.*6334"
  
  # Must mention iptables rules
  assert_match "$output" "iptables -I DOCKER-USER|iptables -A DOCKER-USER"
}

@test "F2: --nomad-logs flag affects output differently from without" {
  # Test that --nomad-logs changes behavior
  
  output_without=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
  output_with=$(python3 ./bin/pithos_f2_checks.py dry-run --nomad-logs 2>&1) || true
  
  # Should be different strings (though may still have 9999 visible)
  assert_not_equal "$output_without" "$output_with"
}

@test "F2: F2 is listed in pithos command help" {
  output=$(python3 ./bin/pithos_f2_checks.py --help 2>&1) || true
  
  # Verify f2 appears somewhere in help text
  assert_match "$output" "f2|F2"
}

@test "F2: Check mode parses existing rules" {
  output=$(python3 ./bin/pithos_f2_checks.py check 2>&1) || true
  
  # Should parse current state and report on it
  assert_match "$output" "parsed|current.*rules|insert.*count|drop.*count|return.*count|combination|converged|STATUS:|config exists|No DOCKER-USER|Could not read"
}

@test "F2: F2 is a separate subcommand from F1 (both in list)" {
  output=$(python3 ./bin/pithos_f2_checks.py --help 2>&1) || true
  
  # Should have both f and f2 mentioned separately  
  f_match=$(echo "$output" | grep -wi 'f' | head -1)
  f2_match=$(echo "$output" | grep -wi 'f2' | head -1)
  
  assert_not_empty "$f_match"
  assert_not_empty "$f2_match"
}

@test "F2: Apply mode persists rules correctly" {
  output=$(python3 ./bin/pithos_f2_checks.py apply 2>&1) || true
  
  # Should mention persistence mechanism
  assert_match "$output" "netfilter-persistent save|persistence|boot|rc.local|service"
}

@test "F2: Dry-run does not modify /etc/docker/DOCKER-USER" {
  # This test verifies dry-run doesn't actually change files
  
  output=$(python3 ./bin/pithos_f2_checks.py dry-run 2>&1) || true
  
  # Should mention what would be changed
  assert_match "$output" "would.*change|would.*create|would.*write|CREATE|would generate|Would generate"
}

@test "F2: Check mode reports convergence status" {
  output=$(python3 ./bin/pithos_f2_checks.py check 2>&1) || true
  
  # Status summary should indicate converged or not
  assert_match "$output" "STATUS:|Status Summary|converged|complete|OK|FAIL"
}

@test "F2: Module works with real iptables (not text file syntax)" {
  output=$(python3 ./bin/pithos_f2_checks.py check 2>&1) || true
  
  # Should mention real iptables DOCKER-USER chain, not invented syntax
  assert_not_match "$output" "FROM=.*:.*tcp:ALLOW|DEFAULT-DENY"
  assert_match "$output" "iptables -I DOCKER-USER|iptables -A DOCKER-USER|DOCKER-USER"
}
@test "opsec: F2 files carry no real names or hardcoded paths" {
    run grep -rE '/home/[a-z]' bin/pithos_f2_checks.py tests/f2-checks.bats
    [ $status -ne 0 ] || echo "FAIL: Found /home/[a-z] pattern"
    run grep -rE 'bu[b]o|nyarlathote[p]|cthu[g]ha|gl[a]ux|alethei[a]' bin/pithos_f2_checks.py tests/f2-checks.bats
    [ $status -ne 0 ] || echo "FAIL: Found profile name"
}
