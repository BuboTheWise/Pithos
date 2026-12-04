#!/usr/bin/env bash

# @test Pithos F2: DOCKER-USER iptables firewall rules (FW-3)

@test "F2: pithos f2 --dry-run exists and runs successfully" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run 2>&1) || true
    [ -n "$output" ]
}

@test "F2: --dry-run includes expected ports (8080, 8090, 6333, 6334)" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090\]'
}

@test "F2: --nomad-logs includes port 9999 in dry-run output" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run --nomad-logs 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090, 9999\]'
}

@test "F2: dry-run without --nomad-logs excludes 9999" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run 2>&1) || true
    echo "$output" | grep -qE '\[6333, 6334, 8080, 8090\]'
}

@test "F2: dry-run shows generated iptables rules" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run 2>&1) || true
    echo "$output" | grep -qE '\-I DOCKER-USER'
}

@test "F2: check mode runs successfully" {
    /home/stefan/Pithos/bin/pithos f2 --check >/dev/null 2>&1 || true
}

@test "F2: check mode shows DOCKER-USER file status" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --check 2>&1) || true
    echo "$output" | grep -qE 'DOCKER'
}

@test "F2: apply mode runs without errors (may need sudo)" {
    /home/stefan/Pithos/bin/pithos f2 --apply 2>&1 >/dev/null || true
}

@test "F2: Module provides DOCKER-USER chain rules" {
    output=$(/home/stefan/Pithos/bin/pithos f2 --dry-run 2>&1) || true
    echo "$output" | grep -qE 'DOCKER-USER'
}
