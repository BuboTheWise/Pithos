#!/usr/bin/env bash
# scripts/pithos-peer-firewall.sh
# Add ufw rules for pithos peer link-local port
# Usage: scripts/pithos-peer-firewall.sh --iface <name> --dry-run

set -euo pipefail

IFACE=""
DRY_RUN=false

usage() {
    echo "Usage: $0 --iface <name> [--dry-run]" >&2
    exit 2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --iface)
            IFACE="$2"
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
    IFACE=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="ethernet"{print $1; exit}') || true
fi

[[ -n "$IFACE" ]] || { echo "Error: no ethernet device found" >&2; exit 2; }

# Three ufw rules with comment 'pithos-peer'
RULES=(
    "ufw allow in on \"$IFACE\" proto udp to any port 5353 comment 'pithos-peer'"
    "ufw allow in on \"$IFACE\" proto tcp from 169.254.0.0/16 to any port 11434 comment 'pithos-peer'"
    "ufw allow in on \"$IFACE\" proto tcp from fe80::/10 to any port 11434 comment 'pithos-peer'"
)

for rule in "${RULES[@]}"; do
    if [[ "$DRY_RUN" == "false" ]]; then
        # Check if rule already exists by parsing ufw status
        # A simpler check: try to add and see if it complains about duplicate
        already=0
        if echo "$rule" | awk '{print $NF}' | grep -q "comment 'pithos-peer'"; then
            if ufw status verbose 2>/dev/null | grep -qi "already added"; then
                already=1
            fi
        fi
        if [ "$already" -eq 0 ]; then
            ufw allow "$rule"
        fi
    else
        echo "# Dry-run: would run:"
        echo "$rule"
    fi
done

exit 0
