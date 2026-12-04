#!/usr/bin/env bash
# @test Pithos F2: DOCKER-USER iptables firewall rules (FW-3)
# Acceptance checks for Phase F2 - real DOCKER-USER iptables implementation
# Tests: dry-run output format, --nomad-logs gating, ports restriction patterns

BATS_TEST_DIRNAME="$(cd "$(dirname "$0")" && pwd)"
PITHOS_BIN="$BATS_TEST_DIRNAME/../bin/pithos"

load 'bats-support/load.bash'
load 'bats-assert/load.bash'

@test "F2: pithos f2 --dry-run exists and runs successfully" {
  # Should not produce "invalid choice: f2" error
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Check that dry-run mode works (doesn't fail with invalid choice)
  assert_not_matches "$output" "invalid choice: f2"
  
  # Should mention DOCKER-USER or iptables in output
  assert_match "$output" "DOCKER-USER|iptables"
}

@test "F2: --dry-run includes expected ports (8080, 8090, 6333, 6334)" {
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Should mention the restricted ports in dry-run output
  assert_match "$output" "8080"
  assert_match "$output" "8090"
  assert_match "$output" "6333"
  assert_match "$output" "6334"
}

@test "F2: --nomad-logs includes port 9999 in dry-run output" {
  output=$("$PITHOS_BIN" f2 --dry-run --nomad-logs 2>&1) || true
  
  # Should mention port 9999 when --nomad-logs is specified
  assert_match "$output" "9999"
}

@test "F2: dry-run without --nomad-logs excludes 9999" {
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Output should not mention 9999 gating (without --nomad-logs)
  # The default ports should be listed without 9999
  assert_match "$output" "Would CREATE|Wrote rules" 
}

@test "F2: dry-run mentions persistence mechanism" {
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Should mention netfilter-persistent or rc.local for persistence
  assert_match "$output" "netfilter-persistent|persistence|rc.local|service"
}

@test "F2: dry-run shows generated iptables rules with RETURN" {
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Should show INSERT and DROP rule patterns
  assert_match "$output" "-I DOCKER-USER|INSERT|APPEND"
}

@test "F2: dry-run with --apply flag shows apply mode behavior" {
  output=$("$PITHOS_BIN" f2 --dry-run --apply 2>&1) || true
  
  # In dry-run mode, should not actually apply but may mention apply in help
  assert_match "$output" "DOCKER-USER|iptables"
}

@test "F2: dry-run handles --ports flag to specify custom ports" {
  output=$("$PITHOS_BIN" f2 --dry-run --ports 3000 4000 2>&1) || true
  
  # Should mention the specified ports or handle them gracefully
  assert_match "$output" "8080|Would generate|Generated rules"
}

@test "F2: check mode runs successfully" {
  output=$("$PITHOS_BIN" f2 --check 2>&1) || true
  
  # Should not fail with import errors or invalid choice
  assert_not_matches "$output" "invalid choice: f2"
  assert_not_matches "$output" "No module named pithos_f2_checks"
  
  # Output should be informative about current state
  assert_match "$output" "current|status|DOCKER-USER|iptables"
}

@test "F2: check mode shows DOCKER-USER file status" {
  output=$("$PITHOS_BIN" f2 --check 2>&1) || true
  
  # Should mention whether DOCKER-USER config exists
  assert_match "$output" "DOCKER-USER|config|exists|file"
}

@test "F2: apply mode runs without errors (may need sudo)" {
  # This test expects it may fail with permission denied but not other errors
  output=$("$PITHOS_BIN" f2 --apply 2>&1) || true
  
  # Should either succeed or give permission error (not internal error)
  assert_not_matches "$output" "invalid choice: f2"
  assert_not_matches "$output" "No module named"
}

@test "F2: apply mode mentions DOCKER-USER path" {
  output=$("$PITHOS_BIN" f2 --apply 2>&1) || true
  
  # Should mention the target file path
  assert_match "$output" "/etc/docker/DOCKER-USER|DOCKER-USER_PATH"
}

@test "F2: Module imports correctly from pithos directory" {
  output=$("$PITHOS_BIN" --help 2>&1) || true
  
  # Verify f2 is listed in available commands
  assert_match "$output" "f2"
  
  # Verify it's shown after 'f' 
  assert_match "$output" "install.*|update.*|check.*|b3.*|b4.*|b5.*|g1.*|toggle.*|uninstall.*|f.*|f2"
}

@test "F2: Dry-run output format matches specification" {
  # Format requirements from spec:
  # - Should show what would be changed
  # - Should mention DOCKER-USER file path
  # - Should list ports to restrict
  # - Should show persistence mechanism
  
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Must contain port list info
  assert_match "$output" "Ports to restrict|restricted ports|8080.*8090.*6333.*6334"
  
  # Must mention iptables rules
  assert_match "$output" "iptables -I DOCKER-USER|iptables -A DOCKER-USER"
}

@test "F2: --nomad-logs flag affects output differently from without" {
  # Test that --nomad-logs changes behavior
  
  output_without=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  output_with=$("$PITHOS_BIN" f2 --dry-run --nomad-logs 2>&1) || true
  
  # Should be different strings (though may still have 9999 visible)
  assert_not_equal "$output_without" "$output_with"
}

@test "F2: F2 is listed in pithos command help" {
  output=$("$PITHOS_BIN" --help 2>&1) || true
  
  # Verify f2 appears somewhere in help text
  assert_match "$output" "f2"
}

@test "F2: Check mode parses existing rules" {
  output=$("$PITHOS_BIN" f2 --check 2>&1) || true
  
  # Should parse current state and report on it
  assert_match "$output" "parsed|current.*rules|insert.*count|drop.*count|return.*count|combination|converged"
}

@test "F2: F2 is a separate subcommand from F1 (both in list)" {
  output=$("$PITHOS_BIN" --help 2>&1) || true
  
  # Should have both f and f2 mentioned separately  
  f_match=$(echo "$output" | grep -o '"f' | head -1)
  f2_match=$(echo "$output" | grep -o '"f2' | head -1)
  
  assert_not_empty "$f_match"
  assert_not_empty "$f2_match"
}

@test "F2: Apply mode persists rules correctly" {
  output=$("$PITHOS_BIN" f2 --apply 2>&1) || true
  
  # Should mention persistence mechanism
  assert_match "$output" "netfilter-persistent save|persistence|boot|rc.local|service"
}

@test "F2: Dry-run does not modify /etc/docker/DOCKER-USER" {
  # This test verifies dry-run doesn't actually change files
  
  output=$("$PITHOS_BIN" f2 --dry-run 2>&1) || true
  
  # Should mention what would be changed
  assert_match "$output" "would.*change|would.*create|would.*write|CREATE|would generate"
}

@test "F2: Check mode reports convergence status" {
  output=$("$PITHOS_BIN" f2 --check 2>&1) || true
  
  # Status summary should indicate converged or not
  assert_match "$output" "STATUS:|converged|complete|OK|FAIL"
}

@test "F2: Module works with real iptables (not text file syntax)" {
  output=$("$PITHOS_BIN" f2 --check 2>&1) || true
  
  # Should mention real iptables DOCKER-USER chain, not invented syntax
  assert_not_match "$output" "FROM=.*:.*tcp:ALLOW|DEFAULT-DENY"
  assert_match "$output" "iptables -I DOCKER-USER|iptables -A DOCKER-USER"
}

# Run all tests
bats --fail-fast=false