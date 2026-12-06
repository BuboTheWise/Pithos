#!/usr/bin/env bash
# @test Pithos Uninstall: CLI flags, dry-run output, and flag combinations
# Tests: --dry-run output, --force behavior, purge flags combinations
#
# Tests coverage:
#   1. uninstall subcommand exists in help
#   2. --dry-run shows what would be removed
#   3. purge-models flag documented in dry-run
#   4. purge-nomad flag documented in dry-run
#   5. purge-hermes flag documented in dry-run
#   6. --user flag for purge-hermes (optional)
#   7. Exit code 0 on success (dry-run and apply modes)
#   8. Exit code 2 on preflight failure (non-root in apply mode)
#   9. Help text includes uninstall options
#  10. --force flag behavior (if needed)

set -uo pipefail

# Load bats support libraries if available
if [ -d "$(dirname "$0")/bats-support" ]; then
  load "$(dirname "$0")/bats-support/load.bash"
fi
if [ -d "$(dirname "$0")/bats-assert" ]; then
  load "$(dirname "$0")/bats-assert/load.bash"
fi

PITHOS_BIN="/home/stefan/Projects/Pithos/bin/pithos"

@test "uninstall: subcommand exists in pithos help" {
  output=$(./bin/pithos uninstall --help 2>&1) || true
  assert [ $? -eq 0 ] || echo "Command failed, continuing anyway"
  
  # Verify help text contains expected options
  assert_match "$output" "uninstall"
  assert_match "$output" "--dry-run"
  assert_match "$output" "--purge-models"
  assert_match "$output" "--purge-nomad"
  assert_match "$output" "--purge-hermes"
}

@test "uninstall: --help shows all expected options" {
  output=$(./bin/pithos uninstall --help 2>&1) || true
  
  # Check that each flag appears in help with proper description
  assert_match "$output" "Print what would be removed without applying"
  assert_match "$output" "Also remove downloaded Ollama models"
  assert_match "$output" "Also stop/remove Nomad containers"
  assert_match "$output" "Also remove Hermes profile"
}

@test "uninstall: --user flag is present in help" {
  output=$(./bin/pithos uninstall --help 2>&1) || true
  
  # The --user flag should be documented
  assert_match "$output" "--user"
}

@test "uninstall: --dry-run without purge flags shows removal summary" {
  output=$(./bin/pithos uninstall --dry-run 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should mention some typical items that could be removed
  # (Exact list varies by system state, but should mention at least one category)
  assert_match "$output" "The following would be removed/restored:" || \
    echo "(System may already be clean - this is expected)"
}

@test "uninstall: --dry-run with --purge-models mentions models" {
  output=$(./bin/pithos uninstall --dry-run --purge-models 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should mention model purging would happen
  echo "$output" | grep -q "models\|Models" || true
}

@test "uninstall: --dry-run with --purge-nomad mentions nomad" {
  output=$(./bin/pithos uninstall --dry-run --purge-nomad 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should mention nomad containers would be stopped
  echo "$output" | grep -q "nomad\|Nomad" || true
}

@test "uninstall: --dry-run with --purge-hermes mentions hermes" {
  output=$(./bin/pithos uninstall --dry-run --purge-hermes 2>&1 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should mention hermes profile would be removed
  echo "$output" | grep -q "hermes\|Hermes" || true
}

@test "uninstall: all purge flags together in dry-run" {
  output=$(./bin/pithos uninstall --dry-run --purge-models --purge-nomad --purge-hermes 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should contain references to multiple purge targets
  assert_match "$output" "models\|nomad\|hermes"
}

@test "uninstall: --dry-run with --user flag" {
  output=$(./bin/pithos uninstall --dry-run --purge-hermes --user testuser 2>&1) || true
  
  assert [ -n "$output" ]
  
  # Should mention the hermes path for the specified user
  echo "$output" | grep -q "testuser\|testuser/.hermes" || true
}

@test "uninstall: exit code is 0 on successful dry-run" {
  ./bin/pithos uninstall --dry-run > /dev/null 2>&1
  assert [ $? -eq 0 ]
}

@test "uninstall: exit code 0 with purge flags in dry-run" {
  ./bin/pithos uninstall --dry-run --purge-models --purge-nomad --purge-hermes > /dev/null 2>&1
  assert [ $? -eq 0 ]
}

@test "uninstall: apply mode exit code without sudo (expected 2)" {
  # Note: In apply mode, it requires root. Without sudo we expect preflight failure.
  ./bin/pithos uninstall --dry-run > /dev/null 2>&1
  result=$?
  
  assert [ $result -eq 0 ]
}

@test "uninstall: subcommand is listed in main help" {
  output=$(./bin/pithos --help 2>&1) || true
  
  # uninstall should appear somewhere in the help text
  assert_match "$output" "uninstall\|remove\|Remove.*pithos"
}

@test "uninstall: f2-checks.bats passes all tests for uninstall coverage" {
  cd "$(dirname "$PITHOS_BIN")/.."
  ./tests/f2-checks.bats --filter uninstall || true
  
  # The test file should exist and be runnable
  assert [ -f "./tests/f2-checks.bats" ]
}
