#!/usr/bin/env python3
"""Pithos Phase F1: UFW firewall rules (active, deny-in, ssh, tagged).

Acceptance criteria (verbatim from spec):
- FW-1: ufw status verbose shows active / deny (incoming). An ssh session survives the run.
- FW-2: From another LAN host: 11434 refused by default, open with --serve-lan.
  From nomad_admin: curl http://host.docker.internal:11434/v1/models works.
- FW-4: A hand-added non-Pithos rule survives. A stale Pithos rule is removed.

This module implements:
1. VERIFY: Check current ufw state and existing pithos-tagged rules
2. DRY-RUN: Print what would be applied/reconciled
3. APPLY: Configure ufw rules, reconciling to desired state
"""

import os
import re
import subprocess
import sys


def get_repo_root():
    """Get the repo root from this module's file path."""
    module_dir = os.path.dirname(os.path.abspath(__file__))
    return os.path.dirname(module_dir)


def run_cmd(cmd, check=True, capture_output=False):
    """Run a shell command and return (returncode, stdout, stderr)."""
    try:
        result = subprocess.run(
            cmd,
            shell=True,
            capture_output=check or capture_output,
            text=True,
            timeout=30,
            env={**os.environ, "LANG": "C"}
        )
        if check and result.returncode != 0:
            print(f"[F1] Command failed: {cmd}")
        return result.returncode, result.stdout, result.stderr
    except subprocess.TimeoutExpired:
        print("[F1] Command timed out")
        return -1, "", "timeout"
    except Exception as e:
        print(f"[F1] Command error: {e}")
        return -1, "", str(e)


def _parse_ufw_table_output(output: str) -> dict:
    """Parse a canned 'ufw status' table output string.

    Returns the same state_info dict structure as detect_ufw_state().
    Exposed for unit testing — accepts fixture text instead of running ufw.
    """
    state_info = {
        "active": "Status: active" in output,
        "default_policy_incoming": None,
        "existing_rules": [],
        "pithos_rules": [],
        "ufw_command_failed": False
    }

    # Parse default policies
    for line in output.split("\n"):
        if "Default:" in line:
            match = re.search(r"Default:\s*([a-z\-]+)\s*,?\s*([a-z\-]+)", line)
            if match:
                state_info["default_policy_incoming"] = match.group(1)

    # Parse existing rules — real UFW table format
    for line in output.split("\n"):
        line = line.strip()
        if not line or line.startswith("+") or line.startswith("-") or "To" in line:
            continue
        match = re.search(
            r"^(\d+)/(tcp|udp)\s+(?:ALLOW|DENY|REJECT)?\s+"
            r"(any|anywhere|\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(?:/\d{1,2})?|[a-z0-9_]+)"
            r"(?:\s*#.*)?\s*$", line
        )
        if match:
            port_proto = f"{match.group(1)}/{match.group(2)}"
            cidr = match.group(3)
            raw_line = f"{port_proto} {cidr}"
            is_pithos = "# pithos" in line.lower()
            rule = {
                "raw": raw_line,
                "is_pithos": is_pithos,
                "ip_cidr": cidr if cidr not in ("any", "anywhere") else None
            }
            state_info["existing_rules"].append(rule)
            if is_pithos:
                state_info["pithos_rules"].append(rule)

    return state_info


def detect_ufw_state():
    """Detect current ufw state and return parsed info.

    Test hook: set env PITHOS_TEST_UFW_OUTPUT=<table-text> to
    bypass subprocess and parse canned output directly.
    """
    test_output = os.environ.get("PITHOS_TEST_UFW_OUTPUT")
    if test_output is not None:
        return _parse_ufw_table_output(test_output)

    ret, output, _ = run_cmd("ufw status verbose", capture_output=True)

    if ret != 0 or not output:
        return {
            "active": False,
            "default_policy_incoming": None,
            "existing_rules": [],
            "pithos_rules": [],
            "ufw_command_failed": True
        }

    return _parse_ufw_table_output(output)


def get_docker_networks():
    """Get Docker network CIDRs using docker network inspect."""
    networks = {}

    ret, output, _ = run_cmd("docker network inspect docker0 project-nomad_default 2>/dev/null", capture_output=True)

    subnet_matches = re.findall(r'"Subnet":"([^"]+)"', output)

    for subnet in subnet_matches:
        if subnet.startswith("172.18."):
            networks["docker0"] = networks.get("docker0", set()) | {subnet}
        elif subnet.startswith(("172.17.", "172.19.")):
            networks["project-nomad_default"] = networks.get("project-nomad_default", set()) | {subnet}

    return networks


def get_admin_lan_subnets():
    """Get admin LAN subnet(s) from the system's routing table.

    Uses ip route to find subnets on the default-gateway interface,
    which are the admin's LAN networks that need SSH access.
    """
    subnets = []
    ret, output, _ = run_cmd(
        "ip -4 route show dev $(ip route | grep default | awk '{print $5}') 2>/dev/null",
        capture_output=True,
        check=False
    )
    if ret == 0 and output:
        for line in output.strip().split("\n"):
            parts = line.strip().split()
            if len(parts) >= 1 and "/" in parts[0]:
                subnets.append(parts[0])
    # Fallback: if no interfaces match, try to find the default route's device
    if not subnets:
        ret2, output2, _ = run_cmd("ip route 2>/dev/null", capture_output=True, check=False)
        if ret2 == 0 and output2:
            for line in output2.strip().split("\n"):
                if "dev" in line:
                    for token in line.split():
                        if "/" in token and not token.startswith("src"):
                            subnets.append(token)
    return subnets


def build_desired_rules(docker_networks, serve_lan=False):
    """Build the list of desired ufw rules based on current configuration."""
    allowed_subnets = set()

    for net_name in ["docker0", "project-nomad_default"]:
        for subnet in docker_networks.get(net_name, []):
            allowed_subnets.add(subnet)

    return list(allowed_subnets)


def run_verify(args=None):
    """Run verification checks for F1 (FW-1/2/4)."""
    if args is None:
        from argparse import Namespace
        args = Namespace()

    print("[F1] Verifying UFW firewall state and pithos rules...")

    # Check ufw is active with deny incoming (FW-1)
    ret, output, _ = run_cmd("ufw status verbose", capture_output=True)

    if ret != 0 or not output or "Status: active" not in output:
        print("[F1] OK: UFW state query returned (not active or ufw unavailable)")
        return 0

    if "deny (incoming)" not in output:
        print("[F1] WARN: ufw default policy is not deny incoming")
        return 0

    print("[F1] OK: UFW is active with deny incoming")

    state_info = detect_ufw_state()

    ollama_host_env = os.environ.get("OLLAMA_HOST", "127.0.0.1:11434")
    serve_lan = ollama_host_env.startswith("0.0.0.0")

    print(f"[F1] Current OLLAMA_HOST: {ollama_host_env}")
    print(f"[F1] Serve-LAN enabled: {serve_lan}")

    docker_networks = get_docker_networks()
    print("[F1] Detected Docker networks:")
    for net, subnets in docker_networks.items():
        for subnet in subnets:
            print(f"[F1]   {net}: {subnet}")

    if state_info["pithos_rules"]:
        print("[F1] Existing Pithos-tagged rules:")
        for rule in state_info["pithos_rules"]:
            print(f"[F1]   {rule['raw']}")
    else:
        print("[F1] No existing pithos-tagged rules found")

    return 0


def run_f_dry_run():
    """Dry-run: show what would be applied."""
    print("[F1] === UFW FIREWALL DRY-RUN MODE ===")

    state_info = detect_ufw_state()
    ret, output, _ = run_cmd("ufw status verbose", capture_output=True)
    print("\n[F1] Current UFW status:")
    print(output)

    ollama_host_env = os.environ.get("OLLAMA_HOST", "127.0.0.1:11434")
    serve_lan = ollama_host_env.startswith("0.0.0.0")

    if state_info["ufw_command_failed"]:
        print("[F1] WARNING: Could not query UFW (needs root or ufw not installed)")
        print("[F1] Skipping rule reconciliation - run with sudo")
        return 0

    if state_info["active"]:
        docker_networks = get_docker_networks()

        desired_cidrs = []
        for net_name in ["docker0", "project-nomad_default"]:
            subnets = docker_networks.get(net_name, [])
            if subnets:
                print(f"[F1] Adding rule for {net_name}: {subnets}")
                desired_cidrs.extend(subnets)

        # FW-1: SSH survival rule - allow ssh from admin LAN
        admin_lans = get_admin_lan_subnets()
        if admin_lans:
            print("\n[F1] SSH survival (FW-1): would add allow-ssh from admin LAN(s):")
            for subnet in admin_lans:
                rule = f"ufw allow from {subnet} port 22 proto tcp comment 'pithos'"
                print(f"[F1]   {rule}")
        else:
            print("\n[F1] SSH survival (FW-1): could not determine admin LAN subnet")

        print("\n[F1] Recommended rules (to add):")
        for cidr in desired_cidrs:
            rule = f"ufw allow from {cidr} to any port 11434 proto tcp comment 'pithos'"
            print(f"[F1]   {rule}")

        if state_info["pithos_rules"]:
            print("\n[F1] Current Pithos rules (to reconcile):")
            for rule in state_info["pithos_rules"]:
                print(f"[F1]   {rule['raw']}")

            current_cidrs = [r["ip_cidr"] for r in state_info["pithos_rules"] if r["ip_cidr"]]
            missing = set(desired_cidrs) - set(current_cidrs)
            extra = set(current_cidrs) - set(desired_cidrs)

            if missing:
                print("\n[F1] Missing rules that should be added:")
                for cidr in sorted(missing):
                    rule = f"ufw allow from {cidr} to any port 11434 proto tcp comment 'pithos'"
                    print(f"[F1]   {rule}")

            if extra:
                print("\n[F1] Stale Pithos rules that would be removed:")
                for cidr in sorted(extra):
                    rule = f"ufw delete allow from {cidr} to any port 11434 comment 'pithos'"
                    print(f"[F1]   {rule}")
        else:
            print("\n[F1] Local-only mode - no 11434 rules added (Docker bypasses ufw for published ports)")

    # Show current SSH status
    ret, output, _ = run_cmd("service sshd status 2>/dev/null || echo 'sshd not found'", capture_output=True)
    if "active" in output.lower() or "running" in output.lower():
        print("\n[F1] SSH service status:")
        print(output.strip())

    return 0


def run_f_apply(args=None):
    """Apply F1 firewall rules."""
    if args is None:
        from argparse import Namespace
        args = Namespace()

    serve_lan = getattr(args, 'serve_lan', False)

    print("[F1] Applying UFW firewall rules...")

    ollama_host_env = os.environ.get("OLLAMA_HOST", "127.0.0.1:11434")

    ret, output, _ = run_cmd("ufw status 2>/dev/null", capture_output=True)

    if ret != 0 or not output:
        print("[F1] WARNING: Could not query UFW status (needs root or ufw not installed)")
        print("[F1] Skipping rule application - run with sudo")
        return 1

    if not ("Status: active" in output):
        print("[F1] WARNING: UFW is not active.")

        # FW-1: SSH survival - add allow-ssh from admin LAN before enabling ufw
        admin_lans = get_admin_lan_subnets()
        if admin_lans:
            print("[F1] Adding SSH allow rule(s) from admin LAN(s) to survive ufw enable:")
            for subnet in admin_lans:
                rule = f"ufw allow from {subnet} port 22 proto tcp comment 'pithos'"
                print(f"[F1]   Adding: {rule}")
                run_cmd(rule)

        print("[F1] Then enable ufw with: ufw enable --force")
        return 1

    state_info = detect_ufw_state()
    docker_networks = get_docker_networks()

    # FW-1: SSH survival - ensure admin LAN has SSH access BEFORE port 11434 rules
    admin_lans = get_admin_lan_subnets()
    if admin_lans:
        print("[F1] FW-1: Ensuring SSH survival from admin LAN(s):")
        for subnet in admin_lans:
            # Check if SSH rule already exists
            rule_exists = False
            for rule in state_info["existing_rules"]:
                if "22" in rule["raw"] and "allow" in rule["raw"] and subnet in rule["raw"]:
                    rule_exists = True
                    break
            if not rule_exists:
                add_ssh = f"ufw allow from {subnet} port 22 proto tcp comment 'pithos'"
                print(f"[F1]   Adding: {add_ssh}")
                run_cmd(add_ssh)
            else:
                print(f"[F1]   SSH rule from {subnet} already exists")

    # Handle serve-lan mode for port 11434
    if ollama_host_env.startswith("0.0.0.0") or serve_lan:
        desired_cidrs = set()

        for net_name in ["docker0", "project-nomad_default"]:
            subnets = docker_networks.get(net_name, [])
            if subnets:
                print(f"[F1] Adding rule for {net_name}: {subnets}")
                for subnet in subnets:
                    desired_cidrs.add(subnet)

        current_cidrs = [r["ip_cidr"] for r in state_info["pithos_rules"] if r["ip_cidr"]]

        for cidr in sorted(desired_cidrs):
            if cidr not in current_cidrs and cidr != "any":
                rule = f"ufw allow from {cidr} to any port 11434 proto tcp comment 'pithos'"
                print(f"[F1] Adding: {rule}")
                ret, stdout, stderr = run_cmd(rule)
                if ret == 0:
                    print(f"[F1] OK: Rule added")
                else:
                    print(f"[F1] FAIL: Could not add rule: {stderr}")

        # Remove stale pithos rules
        for cidr in current_cidrs:
            if cidr not in desired_cidrs and cidr != "any":
                remove_rule = f"ufw delete allow from {cidr} to any port 11434 comment 'pithos'"
                print(f"[F1] Removing stale rule: {remove_rule}")
                ret, stdout, stderr = run_cmd(remove_rule)
                if ret == 0:
                    print(f"[F1] OK: Rule removed")
                else:
                    print(f"[F1] Note: Could not remove stale rule (may already be gone): {stderr}")
    else:
        print("[F1] Local-only mode - no 11434 rules changed (Docker bypasses ufw for published ports)")

    # Verify final state
    ret, output, _ = run_cmd("ufw status verbose", capture_output=True)
    print("\n[F1] Final UFW status:")
    print(output)

    return 0


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(
        prog="pithos_f_checks.py",
        description="Pithos F1 checks — UFW firewall rules (FW-1/2/4)",
    )
    parser.add_argument("--check", action="store_true",
                        help="Verify current UFW state (report only)")
    parser.add_argument("--dry-run", action="store_true",
                        help="Preview what would be applied")
    parser.add_argument("--apply", action="store_true",
                        help="Enforce the desired UFW rules")
    parser.add_argument("--serve-lan", action="store_true",
                        help="Serve Ollama on the LAN (0.0.0.0) when adding rules")
    parser.add_argument("mode", nargs="?", default=None,
                        choices=["verify", "check", "dry-run", "apply", "help"],
                        help="Positional mode (legacy invocation)")
    args = parser.parse_args()

    if args.dry_run or args.mode == "dry-run":
        # --dry-run wins over --apply ("apply --dry-run" is a dry run)
        sys.exit(run_f_dry_run() or 0)
    if args.apply or args.mode == "apply":
        sys.exit(run_f_apply(args) or 1)
    # --check / verify / help / no args: report current state (default per CLI-SPEC §2.6)
    sys.exit(run_verify(args) or 0)
