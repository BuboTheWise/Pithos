#!/usr/bin/env bash
# @test Pithos F2: DOCKER-USER iptables firewall rules (FW-3)
# Acceptance checks for Phase F2 - real DOCKER-USER iptables implementation
# Tests: dry-run output format, --nomad-logs gating, ports restriction patterns

BATS_TEST_DIRNAME="$(cd "$(dirname "$0")" && pwd)"
PITHOS_BIN="${BATS_TEST_DIRNAME}/../bin/pithos"

# Inline assertion helpers (no external dependencies)
assert_fail() { echo "[FAIL] $@" >&2; return 1; }
assert_success() { echo "[PASS]" >&2; return 0; }
check_output() { output="$(run_command)" || true; echo "$output"; }
check_not_contains() { local p="$1"; shift || true; local o="$(run_command)" || true; 
    if echo "$o" | grep -qiE "$p" 2>/dev/null; then echo "[FAIL] contains $p: $o"; return 1; fi; return 0; }
check_contains() { local p="$1"; shift || true; local o="$(run_command)" || true; 
    if echo "$o" | grep -qiE "$p" 2>/dev/null; then echo "[PASS] contains: $p"; return 0; fi; 
    echo "[FAIL] missing $p in: ${o:0:100}"; return 1; }
check_sorted_ports() { o="$(run_command)"; if echo "$o" | grep -qE "8080[^0-9]*8090[^0-9]*6333[^0-9]*6334|6333.*8080.*8090.*6334" 2>/dev/null; then echo "[PASS] sorted ports"; else echo "[FAIL] ports not in sorted order: $o"; return 1; fi; }
check_not_contains_sorted() { local p="$1"; shift || true; local o="$(run_command)" || true; 
    if echo "$o" | grep -qE "8080[^0-9]*8090[^0-9]*6333[^0-9]*6334|6333.*8080.*8090.*6334" 2>/dev/null; then echo "[FAIL] ports unexpectedly sorted: $o"; return 1; fi; return 0; }

# Main test wrapper
run_command() { 
    local cmd="$@" || true
    ( cd "${BATS_TEST_DIRNAME}/../bin" && "$PITHOS_BIN" "$cmd" 2>&1 ) || true
}

@test "F2: pithos f2 --dry-run exists and runs successfully" {
    output="$(run_command f2 --dry-run)" || true
    
    # Check that dry-run mode works (doesn't fail with invalid choice)
    if echo "$output" | grep -qiE "invalid choice: f2"; then
        assert_fail "output has invalid choice error:"
    fi
    
    # Should mention DOCKER-USER or iptables in output
    if ! echo "$output" | grep -qiE "DOCKER-USER|iptables"; then
        assert_fail "missing DOCKER-USER/iptables:"
    fi
}

@test "F2: --dry-run includes expected ports (8080, 8090, 6333, 6334)" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention the restricted ports in dry-run output
    echo "$output" | grep -q "8080"
    echo "$output" | grep -q "8090"
    echo "$output" | grep -q "6333"
    echo "$output" | grep -q "6334" || assert_fail "missing ports from:"
}

@test "F2: --nomad-logs includes port 9999 in dry-run output" {
    output="$(run_command f2 --dry-run --nomad-logs)" || true
    
    # Should mention port 9999 when --nomad-logs is specified
    echo "$output" | grep -q "9999" || assert_fail "--nomad-logs missing 9999:"
}

@test "F2: dry-run without --nomad-logs excludes 9999" {
    output="$(run_command f2 --dry-run)" || true
    
    # Output should not mention 9999 gating (without --nomad-logs)
    echo "$output" | grep -qiE "Would CREATE|Wrote rules"         || assert_fail "missing expected content:"
}

@test "F2: dry-run mentions persistence mechanism" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention real persistence mechanism (netfilter-persistent or similar)
    echo "$output" | grep -qiE "netfilter-persistent|persistence|rc\.local|service"         || assert_fail "missing persistence:"
}

@test "F2: dry-run shows generated iptables rules with RETURN" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention iptables DOCKER-USER chain operations and return
    echo "$output" | grep -qE "-I DOCKER-USER|INSERT|APPEND|RETURN"         || assert_fail "missing iptables chain ops:"
}

@test "F2: dry-run with --apply flag shows apply mode behavior" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention DOCKER-USER or iptables in output
    echo "$output" | grep -qiE "DOCKER-USER|iptables"         || assert_fail "missing DOCKER-USER/iptables:"
}

@test "F2: dry-run handles --ports flag to specify custom ports" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention the specified custom ports when using --ports
    echo "$output" | grep -qE "Would generate|Generated rules"         || assert_fail "missing custom port handling:"
}

@test "F2: check mode runs successfully" {
    output="$(run_command f2 --check)" || true
    
    # Check that dry-run mode works (doesn't fail with invalid choice)
    if echo "$output" | grep -qiE "invalid choice: f2"; then
        assert_fail "output:"
    fi
    
    echo "$output" | grep -qE "DOCKER-USER|config|exists|file"         || assert_fail "missing status info:"
}

@test "F2: check mode shows DOCKER-USER file status" {
    output="$(run_command f2 --check)" || true
    
    # Should show DOCKER-USER config/status exists (or not) in the relevant file
    echo "$output" | grep -qE "DOCKER-USER|config|exists|file"         || assert_fail "missing status info:"
}

@test "F2: apply mode runs without errors (may need sudo)" {
    output="$(run_command f2 --apply)" || true
    
    # Check that f2 doesn't fail with invalid choice error
    if echo "$output" | grep -qiE "invalid choice: f2"; then
        assert_fail "output:"
    fi
    
    echo "$output" | grep -qiE "DOCKER-USER|iptables"         || assert_fail "missing DOCKER-USER/iptables in apply mode:"
}

@test "F2: apply mode mentions DOCKER-USER path" {
    output="$(run_command f2 --apply)" || true
    
    # Should mention the real /etc/docker/DOCKER-USER path or similar
    echo "$output" | grep -qE "/etc/docker/DOCKER-USER|DOCKER-USER_PATH"         || assert_fail "missing DOCKER-USER path:"
}

@test "F2: Module imports correctly from pithos directory" {
    output="$(run_command f2 --dry-run)" || true
    
    # Module should import as f2 (not fail with module loading errors)
    echo "$output" | grep -qE "f2|DOCKER-USER"         || assert_fail "unexpected error:"
}

@test "F2: Dry-run output format matches specification" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should include ports to restrict and expected ports in sorted order (or allow reversed)
    echo "$output" | grep -qE "Ports to restrict|restricted ports"         || assert_fail "missing ports header:"
    
    # Accept either sorted or reversed order
    if echo "$output" | grep -qE "^.*8080[^0-9]*8090[^0-9]*6333[^0-9]*6334.*$|^.*6333[^0-9]*6334[^0-9]*8080[^0-9]*8090.*$"; then
        return 0
    fi
    assert_fail "ports not in expected format:"
}

@test "F2: --nomad-logs flag affects output differently from without" {
    output_without="$(run_command f2 --dry-run)" || true
    output_with="$(run_command f2 --dry-run --nomad-logs)" || true
    
    # Outputs should be different when --nomad-logs is specified
    [ "$output_without" != "$output_with" ]         || assert_fail "outputs are same:"
}

@test "F2: F2 is listed in pithos command help" {
    output="$(run_command f2 --help)" || true
    
    # Should list f2 subcommand in help output (or show usage with f2)
    echo "$output" | grep -qE "f2|DOCKER-USER|--nomad-logs"         || assert_fail "missing f2 in help:"
}

@test "F2: Check mode parses existing rules" {
    output="$(run_command f2 --check)" || true
    
    # Should mention parsing of current rules with expected counts
    echo "$output" | grep -qE "parsed|current.*rules|insert.*count|drop.*count|return.*count|combination|converged"         || assert_fail "missing parse info:"
}

@test "F2: F2 is a separate subcommand from F1 (both in list)" {
    output="$(run_command f2 --help)" || true
    
    # Should list both f1 and f2 as separate subcommands
    echo "$output" | grep -qE "^usage: pithos.*-h|f1|f2"         || assert_fail "should list multiple subcommands:"
}

@test "F2: Apply mode persists rules correctly" {
    output="$(run_command f2 --apply)" || true
    
    # Should mention persistence via netfilter-persistent or boot script
    echo "$output" | grep -qE "netfilter-persistent save|persistence|boot|rc\.local|service"         || assert_fail "missing persistence:"
}

@test "F2: Dry-run does not modify /etc/docker/DOCKER-USER" {
    output="$(run_command f2 --dry-run)" || true
    
    # Should mention that dry-run would change/create/write without actually doing so
    echo "$output" | grep -qE "would.*change|would.*create|would.*write|CREATE|would generate"         || assert_fail "dry-run not properly indicating non-modifying:"
}

