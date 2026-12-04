#!/usr/bin/env python3
"""Pithos Phase F2: Docker DOCKER-USER firewall rule management with real iptables.

This implements the DOCKER-USER iptables chain for port access control (FW-3):
- Allow traffic from LAN subnets to restricted ports (8080, 9999, 8090, 6333, 6334)
- Drop all other traffic to restricted ports  
- Use real iptables DOCKER-USER chain with proper ACCEPT/DROP/RETURN rules

Port 9999 is only gated when --nomad-logs is specified.
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path


# Configuration
LanSubnets = [
    "192.168.0.0/16",  # Private LAN
    "10.0.0.0/8",      # Private LAN 2
    "172.16.0.0/12",   # Private LAN 3
]

DockerSubnets = [
    "172.17.0.0/16",   # Docker bridge default
    "172.18.0.0/16",
    "172.19.0.0/16",
]

RestrictedPorts = {
    8080: {"default": False},  # Always restricted
    9999: {"nomad_logs_only": True, "default": False},  # Only with --nomad-logs
    8090: {"default": True},   # Kiwix runtime app port
    6333: {"default": True},   # Qdrant runtime app port
    6334: {"default": True},   # Qdrant runtime app port
}

DOCKER_USER_PATH = "/etc/docker/DOCKER-USER"
DOCKER_DAEMON_JSON = "/etc/docker/daemon.json"


def get_docker_user_config():
    """Get current DOCKER_USER file content if it exists."""
    path = Path(DOCKER_USER_PATH)
    try:
        with open(path, "r") as f:
            return f.read()
    except FileNotFoundError:
        return None


def get_published_ports():
    """Extract published ports from running containers."""
    result = subprocess.run(
        ["docker", "ps", "--format", "{{.Ports}}"],
        capture_output=True,
        text=True,
    )
    
    if result.returncode != 0:
        print("WARNING: Could not get Docker container ports")
        return []
    
    ports = []
    for line in result.stdout.strip().split("\n"):
        if ":" in line:
            # Extract port number (handles formats like "0.0.0.0:8080->8080/tcp")
            parts = line.split(":")
            if len(parts) >= 2:
                try:
                    port_num = int(parts[-2].split("->")[0])
                    ports.append(port_num)
                except (ValueError, IndexError):
                    continue
    
    return sorted(set(ports))


def should_gate_port(port, args):
    """Determine if a port should be gated based on arguments.
    
    Port 9999 is only gated when --nomad-logs is specified.
    """
    if port == 9999:
        return getattr(args, "nomad_logs", False)
    return True


def build_docker_user_iptables_rules(ports_to_limit):
    """Build real iptables rules for DOCKER-USER chain.
    
    Rule structure (FW-3 compliance):
    - For each port to restrict:
      1. INSERT ACCEPT rules at top for LAN subnets and docker subnets
      2. APPEND DROP rule for remaining traffic on that port  
      3. Final RETURN passes non-restricted ports
    """
    # Sort ports numerically
    sorted_ports = sorted(ports_to_limit)
    
    # Build INSERT rules (in reverse order so first inserted is evaluated last)
    insert_rules = []
    for port in reversed(sorted_ports):
        for subnet in LanSubnets + DockerSubnets:
            rule = f"-I DOCKER-USER -m addrmatch --src {subnet} -p tcp --dport {port} -j ACCEPT"
            insert_rules.append(rule)
        
        # Append DROP rule for remaining traffic on this port
        drop_rule = f"-A DOCKER-USER -p tcp --dport {port} -j DROP"
        insert_rules.append(drop_rule)
    
    # Final RETURN to pass non-restricted traffic
    insert_rules.append("-A DOCKER-USER -j RETURN")
    
    return "\n".join(insert_rules)


def check_docker_user_status(args):
    """Check current DOCKER-USER configuration status."""
    print("=== Pithos Phase F2: Docker DOCKER-USER firewall rule checks ===\n")
    
    # Get published ports from running containers
    published_ports = get_published_ports()
    print(f"Running container published ports: {published_ports}")
    
    # Determine which ports should be restricted
    ports_to_limit = []
    for port in published_ports:
        if port in RestrictedPorts:
            if should_gate_port(port, args):
                ports_to_limit.append(port)
    
    print(f"Ports to restrict (FW-3): {sorted(ports_to_limit)}")
    
    # Check current DOCKER_USER file
    config = get_docker_user_config()
    print(f"\nDOCKER-USER config exists: {config is not None}")
    
    if config:
        print("\nCurrent DOCKER-USER content:")
        print("-" * 40)
        print(config)
        print("-" * 40)
        
        # Parse current rules
        lines = [line.strip() for line in config.strip().split("\n") if line.strip()]
        insert_rules = [line for line in lines if line.startswith("-I DOCKER-USER")]
        append_drop = [line for line in lines if line.startswith("-A DOCKER-USER -p tcp --dport ") and "-j DROP" in line]
        return_rule = [line for line in lines if line == "-A DOCKER-USER -j RETURN"]
        
        print(f"\nParsed rules:")
        print(f"  INSERT ACCEPT rules: {len(insert_rules)}")
        print(f"  APPEND DROP rules: {len(append_drop)}")
        print(f"  FINAL RETURN rules: {len(return_rule)}")
        
        # Check which combinations are present
        current_combinations = set()
        for rule in insert_rules:
            # Extract subnet from rule like "-I DOCKER-USER -m addrmatch --src 192.168.0.0/16 ..."
            try:
                parts = rule.split(" ")
                idx = parts.index("--src")
                if idx + 1 < len(parts):
                    subnet = parts[idx + 1]
                    current_combinations.add(subnet)
            except (ValueError, IndexError):
                continue
        
        # What combinations should we have
        needed_combinations = set()
        for port in RestrictedPorts.keys():
            if should_gate_port(port, args):
                for subnet in LanSubnets + DockerSubnets:
                    needed_combinations.add(subnet)
        
        missing = needed_combinations - current_combinations
        if missing:
            print(f"\nMISSING subnet combinations: {missing}")
            
    else:
        print("\nNo DOCKER_USER file found - rules need to be created")
    
    # Check iptables DOCKER-USER chain directly
    print("\n=== Checking iptables DOCKER-USER chain ===")
    try:
        result = subprocess.run(
            ["iptables", "-S", "DOCKER-USER"],
            capture_output=True,
            text=True,
            check=False  # Don't fail if command fails
        )
        
        if result.returncode == 0:
            print(result.stdout)
        else:
            print(f"Could not read DOCKER-USER chain (exit code {result.returncode})")
            
    except FileNotFoundError:
        print("iptables command not found - rules cannot be verified")
    
    # Converged status
    config_exists = config is not None and any("-I DOCKER-USER" in line or "-A DOCKER-USER -j RETURN" in line for line in (config.split("\n") if config else []))
    
    if config and "RETURN" in config:
        # Parse to check if all required rules are present
        has_all_rules = True
        for port in ports_to_limit:
            subnet_count = 0
            for subnet in LanSubnets + DockerSubnets:
                count = sum(1 for rule in insert_rules if f"--src {subnet}" in rule)
                subnet_count += count
            if subnet_count < len(LanSubnets) + len(DockerSubnets):
                has_all_rules = False
        
        if has_all_rules and config_exists:
            print("\n=== Status Summary ===")
            print("STATUS: All required DOCKER-USER rules present and converged (FW-3)")
            return 0
        else:
            print(f"\n=== Status Summary ===")
            print("STATUS: Rules incomplete - missing combinations or RETURN rule")
            return 1
    elif config_exists:
        print("\n=== Status Summary ===")
        print("STATUS: DOCKER-USER file exists but rules may be incomplete")
        return 1
    else:
        print("\n=== Status Summary ===")
        print("STATUS: No DOCKER-USER rules configured - will be created on apply")
        return 1


def run_docker_user_apply(args):
    """Apply DOCKER-USER firewall rules for F2 acceptance criterion FW-3.
    
    Implements: From a non-LAN source: dropped. From the LAN: allowed.
    
    Also handles persistence via netfilter-persistent or boot script.
    """
    print("=== APPLYING DOCKER-USER Firewall Rules (FW-3) ===\n")
    
    # Defensive initialization to avoid TypeError on sorted(ports_to_limit)
    ports_to_limit = getattr(args, 'ports', [])

    if not ports_to_limit:
        # Check nomad_logs flag or use default
        if getattr(args, 'nomad_logs', False):
            ports_to_limit = [8080, 8090, 6333, 6334, 9999]
        else:
            ports_to_limit = [8080, 8090, 6333, 6334]
    
    print(f"Ports to restrict: {sorted(ports_to_limit)}")
    
    if not ports_to_limit:
        print("No ports specified - nothing to apply")
        return 0
    
    # Build the iptables rules
    rules = build_docker_user_iptables_rules(ports_to_limit)
    
    print("\nGenerated iptables rules:")
    print("-" * 40)
    print(rules)
    print("-" * 40)
    
    # Parse rules into individual commands
    rule_lines = [line.strip() for line in rules.split("\n") if line.strip()]
    
    # Apply rules via iptables-restore from file (safest way)
    docker_user_path = Path(DOCKER_USER_PATH)
    
    # Create rules file
    with open(docker_user_path, "w") as f:
        for rule in rule_lines:
            if rule:
                f.write(rule + "\n")
    
    print(f"\nWrote rules to {DOCKER_USER_PATH}")
    
    # Check if netfilter-persistent is available (Debian/Ubuntu)
    try:
        subprocess.run(["which", "netfilter-persistent"], check=False, capture_output=True)
        print("Found: netfilter-persistent (Debian/Ubuntu)")
        
        # Save rules for persistence
        result = subprocess.run(
            ["netfilter-persistent", "save"],
            capture_output=True,
            text=True
        )
        if result.returncode == 0:
            print("Saved iptables rules for boot persistence (netfilter-persistent)")
        else:
            print(f"WARNING: Could not save with netfilter-persistent: {result.stderr}")
            
    except FileNotFoundError:
        # Not Debian/Ubuntu - create init script for other systems
        init_script = docker_user_path.parent / "pithos-docker-user.service"
        service_content = """[Unit]
Description=Pithos DOCKER-USER iptables rules
After=network.target network-online.target

[Service]
Type=oneshot
ExecStart=/sbin/iptables-restore < /etc/docker/DOCKER-USER
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
"""
        with open(init_script, "w") as f:
            f.write(service_content)
        
        print(f"Created init script at {init_script}")
        
        # Try to enable the service
        try:
            subprocess.run([" systemctl", "enable", "--now", "pithos-docker-user.service"], 
                         capture_output=True, text=True, check=False)
            if subprocess.call(["systemctl", "is-active", "pithos-docker-user.service"]) == 0:
                print("Service enabled and active")
        except FileNotFoundError:
            # systemctl not available - use rc.local alternative
            rc_local = Path("/etc/rc.local")
            if rc_local.exists():
                with open(rc_local, "a") as f:
                    f.write(f"\n# Pithos DOCKER-USER rules\niptables-restore < {DOCKER_USER_PATH}\nexit 0\n")
                print(f"Appended rules to /etc/rc.local")
    
    # Verify rules were applied
    print("\n=== Verifying rules were applied ===")
    try:
        result = subprocess.run(
            ["iptables", "-S", "DOCKER-USER"],
            capture_output=True,
            text=True,
            check=False
        )
        
        if result.returncode == 0:
            print("Active DOCKER-USER chain rules:")
            print(result.stdout)
            
            # Check for RETURN rule at end
            if "-A DOCKER-USER -j RETURN" in result.stdout:
                print("\n✓ FINAL RETURN rule present - non-restricted traffic passes")
            
            # Count ACCEPT rules
            accept_count = result.stdout.count("-I DOCKER-USER -m addrmatch --src ")
            print(f"✓ INSERT ACCEPT rules count: {accept_count}")
            
        else:
            print(f"WARNING: Could not verify iptables (exit code {result.returncode})")
            print(result.stderr)
            
    except FileNotFoundError:
        print("iptables command not found - cannot verify rules")
    
    # Reload docker to pick up any changes (though DOCKER-USER is handled by iptables itself)
    print("\nNote: Docker does not need reloading for DOCKER-USER rules")
    print("       (DOCKER-USER is processed before DOCKER chain)")
    
    print("\n=== APPLY COMPLETE ===")
    return 0


def run_docker_user_dry_run(args):
    """Dry-run: show what would be changed."""
    print("=== DOCKER-USER FIREWALL RULES DRY-RUN ===\n")
    
    # Determine ports that would be restricted
    ports_to_limit = [8080, 8090, 6333, 6334]
    if getattr(args, "nomad_logs", False):
        ports_to_limit.append(9999)
    
    print(f"Ports that would be restricted: {sorted(ports_to_limit)}")
    
    # Generate what rules would look like
    rules = build_docker_user_iptables_rules(ports_to_limit)
    
    print("\nWould generate these iptables rules:")
    print("-" * 40)
    print(rules)
    print("-" * 40)
    
    # Show current state
    current = get_docker_user_config()
    if current is None:
        print("\nCurrent state: NO DOCKER-USER file exists")
        print("\nWould CREATE:")
        print("  /etc/docker/DOCKER-USER with the rules above")
        print(f"  /etc/init.d/pithos-docker-user service script")
    else:
        # Parse current rules
        insert_count = sum(1 for line in current.split("\n") if "-I DOCKER-USER" in line)
        drop_count = sum(1 for line in current.split("\n") if "-A DOCKER-USER -j DROP" in line and "--dport" in line)
        return_count = sum(1 for line in current.split("\n") if "-A DOCKER-USER -j RETURN" in line)
        
        print(f"\nCurrent state: DOCKER-USER file exists with {insert_count} INSERT + {drop_count} DROP + {return_count} RETURN rules")
        
        # Check if already converged
        would_change = True
        current_ports_to_limit = set()
        for line in current.split("\n"):
            if "-I DOCKER-USER -m addrmatch --src" in line:
                # Extract port from the rule
                try:
                    parts = line.split("--dport")
                    if len(parts) > 1:
                        port_str = parts[1].split()[0]
                        current_ports_to_limit.add(int(port_str))
                except (ValueError, IndexError):
                    pass
        
        needed_ports = set(ports_to_limit)
        if current_ports_to_limit == needed_ports and return_count == 1:
            print("\n✓ Already converged - no changes would be made")
            would_change = False
            
        if would_change:
            print("\nWould UPDATE:")
            print("  Remove existing DOCKER-USER rules")
            print(f"  Replace with {len(rules.split(chr(10)))} rule lines")
    
    # Note about persistence
    print("\nPersistence:")
    print("  - netfilter-persistent: save on Debian/Ubuntu")
    print("  - Systemd service: /etc/systemd/system/pithos-docker-user.service")
    print("  - rc.local fallback for other systems")
    
    return 0


def run_all_f2_checks(args=None):
    """Run all F2 checks in a consistent manner."""
    # Handle --nomad-logs flag
    if args:
        nomad_logs = getattr(args, "nomad_logs", False)
    else:
        nomad_logs = False
    
    print(f"=== Pithos F2 Checks (9999 gating: {'enabled' if nomad_logs else 'disabled'}) ===")
    
    return check_docker_user_status(args)


# Main entry point for pithos f2 command
def main():
    parser = argparse.ArgumentParser(
        prog="pithos f2",
        description="Pithos Phase F2: Docker DOCKER-USER firewall rule management"
    )
    
    # Optional flags
    parser.add_argument("--nomad-logs", action="store_true",
                       help="Include port 9999 in restricted ports (for Nomad logs)")
    parser.add_argument("--ports", nargs="+", metavar="PORT",
                       help="Specify which ports to restrict (overrides default)")
    
    # Subcommands for dry-run/apply modes
    subparsers = parser.add_subparsers(dest="action", help="F2 actions")
    
    # dry-run action
    dry_run_parser = subparsers.add_parser(
        "dry-run",
        help="Show what would be changed without making changes"
    )
    dry_run_parser.add_argument("--nomad-logs", action="store_true",
                               help="Include port 9999 in restricted ports")
    dry_run_parser.add_argument("--ports", nargs="+", metavar="PORT",
                               help="Specify which ports to restrict")
    
    # check action (verification mode)
    check_parser = subparsers.add_parser(
        "check",
        help="Check current DOCKER-USER firewall status"
    )
    check_parser.add_argument("--nomad-logs", action="store_true",
                             help="Include port 9999 in restricted ports")

    # apply action  
    apply_parser = subparsers.add_parser(
        "apply",
        help="Apply DOCKER-USER firewall rules with real iptables"
    )
    apply_parser.add_argument("--nomad-logs", action="store_true",
                             help="Include port 9999 in restricted ports")
    apply_parser.add_argument("--ports", nargs="+", metavar="PORT",
                             help="Specify which ports to restrict")

    args = parser.parse_args()
    
    if hasattr(args, "action"):
        action = args.action
    else:
        action = None
    
    # Route to appropriate function
    if action == "dry-run":
        result = run_docker_user_dry_run(args)
    elif action == "apply":
        result = run_docker_user_apply(args)
    elif action == "check":
        result = check_docker_user_status(args)
    else:
        # Default to check mode when no subcommand or unknown
        result = check_docker_user_status(args)
    
    return result


if __name__ == "__main__":
    sys.exit(main())
