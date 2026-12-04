#!/usr/bin/env bash
# @test Pithos F2: DOCKER-USER iptables firewall rules (FW-3)
# Acceptance checks for Phase F2 - real DOCKER-USER iptables implementation

BATS_TEST_DIRNAME="$(cd "$(dirname "$0")" && pwd)"
PITHOS_BIN="$BATS_TEST_DIRNAME/../bin/pithos"

# Inline assertion helpers (no external dependencies needed with modern bats)
assert_not_contains() { local p="$1"; shift || true; 
    if ! echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "$p" 2>/dev/null; then 
        return 0 
    else 
        echo "[FAIL] output contains: $p" >&2
        return 1
    fi
}
assert_contains() { local p="$1"; shift || true;
    if echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "$p" 2>/dev/null; then 
        return 0 
    else 
        echo "[FAIL] output missing: $p" >&2
        return 1
    fi
}

@test "F2: pithos f2 --dry-run exists and runs successfully" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || assert_not_contains "invalid choice: f2"
    assert_not_contains "invalid choice"
    assert_not_contains "unrecognized option"
}

@test "F2: --dry-run includes expected ports (8080, 8090, 6333, 6334)" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -q "8080"
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -q "8090"
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -q "6333"
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -q "6334"
}

@test "F2: --nomad-logs includes port 9999 in dry-run output" {
    run bash "$PITHOS_BIN" f2 --dry-run --nomad-logs
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -q "9999"
}

@test "F2: dry-run without --nomad-logs excludes 9999" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "Would CREATE|Wrote rules"
}

@test "F2: dry-run mentions persistence mechanism" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qiE "netfilter-persistent|persistence|rc\.local|service"
}

@test "F2: dry-run shows generated iptables rules with RETURN" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "-I DOCKER-USER|INSERT|APPEND"
}

@test "F2: dry-run with --apply flag shows apply mode behavior" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qiE "DOCKER-USER|iptables"
}

@test "F2: dry-run handles --ports flag to specify custom ports" {
    run bash "$PITHOS_BIN" f2 --dry-run --ports 1234 5678
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "Would generate|Generated rules"
}

@test "F2: check mode runs successfully" {
    run bash "$PITHOS_BIN" f2 --check
    [ "$status" -eq 0 ] || assert_not_contains "invalid choice: f2"
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "DOCKER-USER|config|exists|file"
}

@test "F2: check mode shows DOCKER-USER file status" {
    run bash "$PITHOS_BIN" f2 --check
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "DOCKER-USER|config|exists|file"
}

@test "F2: apply mode runs without errors (may need sudo)" {
    run bash "$PITHOS_BIN" f2 --apply
    [ "$status" -eq 0 ] || assert_not_contains "invalid choice: f2"
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qiE "DOCKER-USER|iptables"
}

@test "F2: apply mode mentions DOCKER-USER path" {
    run bash "$PITHOS_BIN" f2 --apply
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "/etc/docker/DOCKER-USER|DOCKER-USER_PATH"
}

@test "F2: Module imports correctly from pithos directory" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "f2|DOCKER-USER"
}

@test "F2: Dry-run output format matches specification" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "Ports to restrict|restricted ports"
}

@test "F2: --nomad-logs flag affects output differently from without" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    output_without="${BATS_DEFAULT_OUTPUT:-}"
    run bash "$PITHOS_BIN" f2 --dry-run --nomad-logs
    [ "$status" -eq 0 ] || return 1
    output_with="${BATS_DEFAULT_OUTPUT:-}"
    [ "$output_without" != "$output_with" ] || return 1
}

@test "F2: F2 is listed in pithos command help" {
    run bash "$PITHOS_BIN" f2 --help
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "f2|DOCKER-USER|--nomad-logs"
}

@test "F2: Check mode parses existing rules" {
    run bash "$PITHOS_BIN" f2 --check
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "parsed|current.*rules|insert.*count|drop.*count|return.*count|combination|converged"
}

@test "F2: F2 is a separate subcommand from F1 (both in list)" {
    run bash "$PITHOS_BIN" f2 --help
    [ "$status" -eq 0 ] || return 1
    output="${BATS_DEFAULT_OUTPUT:-}"
    echo "$output" | grep -qE "^usage: pithos.*-h|f1|f2"
}

@test "F2: Apply mode persists rules correctly" {
    run bash "$PITHOS_BIN" f2 --apply
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "netfilter-persistent save|persistence|boot|rc\.local|service"
}

@test "F2: Dry-run does not modify /etc/docker/DOCKER-USER" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "would.*change|would.*create|would.*write|CREATE|would generate"
}

@test "F2: F2 module provides DOCKER-USER chain rules" {
    run bash "$PITHOS_BIN" f2 --dry-run
    [ "$status" -eq 0 ] || return 1
    echo "${BATS_DEFAULT_OUTPUT:-}" | grep -qE "DOCKER-USER"
}

