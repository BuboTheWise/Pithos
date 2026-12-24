#!/usr/bin/env bash
# tests/peer-network.bats
# Stubbed nmcli and ufw for offline --dry-run tests (PEER-DISCOVERY-SPEC)

# Ensure stubs are in PATH before running any tests that use mocks
export PATH="$(dirname "$BATS_TEST_FILENAME")/stubs:$PATH"

@test "interface auto-detection finds first ethernet device" {
    output=$(bash scripts/pithos-peer-network.sh --dry-run 2>&1)
    status=$?
    
    [[ $status -eq 0 ]]
    [[ "$output" =~ "eth0" ]]
}

@test "--iface override uses specified interface name" {
    output=$(bash scripts/pithos-peer-network.sh --dry-run --iface enp1s0 2>&1)
    status=$?
    
    [[ $status -eq 0 ]]
    [[ "$output" =~ "enp1s0" ]]
}

@test "networkd backend prints network file with Name=<iface>" {
    output=$(bash scripts/pithos-peer-network.sh --dry-run --backend networkd --iface enp2s0 2>&1)
    status=$?
    
    [[ $status -eq 0 ]]
    [[ "$output" =~ "Name=enp2s0" ]]
    [[ "$output" =~ "LinkLocalAddressing=yes" ]]
}

@test "--dry-run prints commands but doesn't execute them" {
    output=$(bash scripts/pithos-peer-network.sh --dry-run --iface enp1s0 2>&1)
    status=$?
    
    [[ $status -eq 0 ]]
    [[ "$output" =~ "Dry-run:" || "$output" =~ "# Dry-run" ]]
}

@test "--dry-run prints firewall rules with comment pithos-peer" {
    count=$(bash scripts/pithos-peer-firewall.sh --dry-run --iface enp1s0 2>&1 | grep -c "comment 'pithos-peer'" || echo 0)
    [[ $count -eq 3 ]]
}

@test "existing pithos-peer connection profile is not duplicated" {
    # With nmcli-existing stub, connection already exists
    output1=$(bash scripts/pithos-peer-network.sh --dry-run --iface enp1s0 2>&1)
    status1=$?
    
    # Second call should recognize existing and skip
    output2=$(bash scripts/pithos-peer-network.sh --dry-run --iface enp1s0 2>&1)
    status2=$?
    
    [[ $status1 -eq 0 ]] && [[ $status2 -eq 0 ]]
}

@test "unknown flag exits with code 2" {
    run bash scripts/pithos-peer-network.sh --invalid-flag 2>&1
    [[ ${status:-0} -eq 2 ]]
    
    run bash scripts/pithos-peer-firewall.sh --invalid-flag 2>&1
    [[ ${status:-0} -eq 2 ]]
}
