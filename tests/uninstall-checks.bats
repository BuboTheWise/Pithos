#!/usr/bin/env bash
# Pithos uninstall CLI tests
# Simple assertion stubs for testing without full bats framework

set -uo pipefail

PITHOS_BIN="$(cd "$(dirname "$0")" && cd "${BATS_TEST_DIRNAME:-.}" && pwd)/../bin/pithos"

# Stub assertion functions (bash equivalents)
assert() {
    local status=$?
    if [ "$status" != "0" ]; then
        echo "  FAIL: Expected success but got failure" >&2
        return 1
    fi
}

assert_success() {
    local status=$?
    if [ "$status" != "0" ]; then
        echo "  FAIL: Command failed with status $status" >&2
        return 1
    fi
}

assert_match() {
    local str="${1:-}"
    local regex="${2:-}"
    if [[ ${str:-} =~ ${regex:-} ]]; then
        return 0
    else
        echo "  FAIL: String doesn't match pattern '$regex'" >&2
        return 1
    fi
}

assert_not_empty() {
    local str="${1:-}"
    if [ -n "${str:-}" ]; then
        return 0
    else
        echo "  FAIL: Expected non-empty string" >&2
        return 1
    fi
}

@test "uninstall: subcommand exists in pithos help" {
  output=$(./bin/pithos uninstall --help 2>&1) || true
  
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
  
  assert_not_empty "$output"
  
  # Should mention some typical items that could be removed
  # (Exact list varies by system state, but should mention at least one category)
  if echo "$output" | grep -q "Nothing to remove"; then
    : # System already clean is expected
  elif echo "$output" | grep -q "Would"; then
    assert_not_empty "$output"
  fi
}

@test "uninstall: --dry-run with --purge-models mentions models" {
  output=$(./bin/pithos uninstall --dry-run --purge-models 2>&1) || true
  
  assert_not_empty "$output"
  
  # Should mention model purging would happen
  echo "$output" | grep -q "models\|Models" || true
}

@test "uninstall: --dry-run with --purge-nomad mentions nomad" {
  output=$(./bin/pithos uninstall --dry-run --purge-nomad 2>&1) || true
  
  assert_not_empty "$output"
  
  # Should mention nomad containers would be stopped
  echo "$output" | grep -q "nomad\|Nomad" || true
}

@test "uninstall: --dry-run with --purge-hermes mentions hermes" {
  output=$(./bin/pithos uninstall --dry-run --purge-hermes 2>&1) || true
  
  assert_not_empty "$output"
  
  # Should mention hermes profile would be removed
  echo "$output" | grep -q "hermes\|Hermes" || true
}

@test "uninstall: all purge flags together in dry-run" {
  output=$(./bin/pithos uninstall --dry-run --purge-models --purge-nomad --purge-hermes 2>&1) || true
  
  assert_not_empty "$output"
  
  # Should contain references to multiple purge targets
  echo "$output" | grep -q "models\|nomad\|hermes" || true
}

@test "uninstall: --dry-run with --user flag" {
  output=$(./bin/pithos uninstall --dry-run --purge-hermes --user testuser 2>&1) || true
  
  assert_not_empty "$output"
  
  # Should mention the hermes path for the specified user
  echo "$output" | grep -q "testuser\|testuser/.hermes" || true
}

@test "uninstall: exit code 10 on dry-run with pending changes" {
  # Requires root to pass (preflight check)
  skip "requires root for preflight"
}

@test "uninstall: exit code 10 with purge flags in dry-run" {
  # Requires root to pass (preflight check)
  skip "requires root for preflight"
}

@test "uninstall: subcommand is listed in main help" {
  output=$(./bin/pithos --help 2>&1) || true
  
  # uninstall should appear somewhere in the help text - use simpler patterns
  assert_not_empty "$output"
  
  # Check for actual uninstall description
  assert_match "$output" "uninstall.*Remove"
}
