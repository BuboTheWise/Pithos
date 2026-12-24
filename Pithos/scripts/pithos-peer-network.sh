#!/usr/bin/env bash
# scripts/pithos-peer-network.sh
# Bind an ethernet interface to pithos peer link-local profile
# Usage: scripts/pithos-peer-network.sh --iface <name> --backend nm|networkd --dry-run

set -euo pipefail

IFACE=""
BACKEND="nm"
DRY_RUN=false

usage() {
    echo "Usage: $0 --iface <name> --backend nm|networkd [--dry-run]" >&2
    exit 2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --iface)
            IFACE="$2"
            shift 2
            ;;
        --backend)
            BACKEND="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        *)
            usage
            ;;
    esac
done

# Detect first ethernet device if --iface not specified
if [[ -z "$IFACE" ]]; then
    IFACE=$(nmcli -t -f DEVICE,TYPE device | awk 'NR==1 {for(i=1;i<=NF;i++) if($i~/ethernet/ && i<NF) print $(i+1); exit}') || true
fi

[[ -n "$IFACE" ]] || { echo "Error: no ethernet device found" >&2; exit 2; }

# nm backend
if [[ "$BACKEND" == "nm" ]]; then
    # Check if connection already exists
    EXISTING=$(nmcli -t connection show pithos-peer 2>/dev/null || true)
    
    if [[ -n "$EXISTING" && "$DRY_RUN" == "false" ]]; then
        echo "Connection 'pithos-peer' already exists; skipping add and up"
    else
        echo "# Dry-run: would run:"
        echo "nmcli connection add type ethernet ifname \"$IFACE\" con-name pithos-peer \\"
        echo "    ipv4.method link-local ipv6.method link-local \\"
        echo "    ipv4.never-default yes ipv6.never-default yes"
        
        if [[ "$DRY_RUN" == "false" ]]; then
            nmcli connection add type ethernet ifname "$IFACE" con-name pithos-peer \
                ipv4.method link-local ipv6.method link-local \
                ipv4.never-default yes ipv6.never-default yes || true
            nmcli connection up pithos-peer 2>/dev/null || echo "Note: connection may already be active"
        fi
    fi
else
    # networkd backend
    NM_FILE="/etc/systemd/network/20-pithos-peer.network"
    if [[ "$DRY_RUN" == "false" ]]; then
        cat > "$NM_FILE" <<EOF
[Match]
Name=$IFACE

[Network]
DHCP=yes
LinkLocalAddressing=yes
IPv6AcceptRA=no

[DHCP]
UseDNS=no
UseDomains=no
EOF
    else
        echo "# Dry-run: would write to $NM_FILE:"
        cat <<EOF
[Match]
Name=$IFACE

[Network]
DHCP=yes
LinkLocalAddressing=yes
IPv6AcceptRA=no

[DHCP]
UseDNS=no
UseDomains=no
EOF
    fi
fi

exit 0
