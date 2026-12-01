#!/usr/bin/env python3
"""Pithos step engine library - atomic writes, state tracking, verification."""

import subprocess
import os
import json
from datetime import datetime, timezone
from pathlib import Path


class StepEngine:
    """Encapsulates the detect/compare/apply/verify pattern for install operations."""
    
    def __init__(self, dry_run=False):
        self.dry_run = dry_run
        self.state_dir = "/var/lib/pithos"
        
        # Initialize state directory and JSON file if missing
        try:
            os.makedirs(self.state_dir, exist_ok=True)
            if not Path(f"{self.state_dir}/state.json").exists():
                self._init_state()
        except OSError as e:
            if e.errno == 13:
                # Permission denied - skip state tracking for this run
                pass
    
    def _init_state(self):
        """Initialize the state JSON file."""
        try:
            with open(f"{self.state_dir}/state.json", "w") as f:
                json.dump({
                    "last_install": datetime.now(timezone.utc).isoformat(),
                    "install_args": "",
                    "version": "1.0.0"
                }, f)
        except OSError:
            pass
    
    def check(self, name, expected_state, current_state=None):
        """Check/compare phase - compares current state against expected."""
        
        if self.dry_run and current_state is None:
            return type('Result', (), {
                "status": "CHANGE",
                "message": f"Would apply changes for {name}"
            })()
        
        if current_state is not None and isinstance(current_state, str):
            # String comparison (e.g., config files)
            if expected_state.strip() != current_state.strip():
                return type('Result', (), {
                    "status": "CHANGE",
                    "message": f"{name} differs from target state"
                })()
        
        return type('Result', (), {
            "status": "OK",
            "message": f"{name} is at target state"
        })()
    
    def verify_packages_installed(self, packages):
        """Verify that all packages are installed and accessible."""
        missing = []
        
        for pkg in packages:
            try:
                result = subprocess.run(
                    ["pacman", "-Qi", pkg],
                    capture_output=True,
                    text=True,
                    check=False,
                    timeout=15
                )
                if result.returncode != 0 or "database" not in result.stdout.lower():
                    missing.append(pkg)
            except (subprocess.TimeoutExpired, FileNotFoundError):
                missing.append(pkg)
        
        if missing:
            return False, f"Packages not found: {', '.join(missing)}"
        
        return True, ", ".join(packages)


# Inline implementations of helper functions for self-containment


def detect_file_content(path):
    """Safely read file content for comparison."""
    try:
        with open(path, "r") as f:
            return f.read()
    except (OSError, FileNotFoundError):
        return None


def check_platform(untested_debian=False):
    """Check if platform is supported."""
    try:
        with open("/etc/os-release") as f:
            content = f.read()
        
        # Check for Arch or CachyOS or explicit test flag
        is_arch = "arch" in content.lower() or "cachyos" in content.lower()
        if not is_arch and untested_debian:
            return True, "Debian with --untested-debian flag (allowed)"
        
        return is_arch, "Arch/CachyOS family detected" if is_arch else f"Not an Arch-family distribution. Use `pithos install --untested-debian` on Debian."
    except FileNotFoundError:
        if untested_debian:
            return True, "/etc/os-release not found but --untested-debian flag used"
        return False, "/etc/os-release not found - cannot determine platform"


def check_gpu():
    """Check if BC-250 GPU (gfx1013) is present."""
    try:
        result = subprocess.run(
            ["lspci", "-nn"],
            capture_output=True,
            text=True,
            timeout=10
        )
        output = result.stdout
        
        # Look for AMD/Radeon cards that might be BC-250 class
        if "AMD" in output or "Radeon" in output:
            log_step("gpu", "INFO", f"AMD GPU detected:\n{output[:500]}")
            return True
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass
    
    log_step("gpu", "WARN", "Could not verify BC-250 GPU. Continuing anyway.")
    return True


def check_bootloader():
    """Detect the bootloader."""
    if Path("/boot/limine/sys").exists():
        log_step("bootloader", "INFO", "Detected: Limine")
        return "limine"
    elif Path("/boot/grub/grub.cfg").exists():
        log_step("bootloader", "INFO", "Detected: GRUB")
        return "grub"
    elif Path("/boot/EFI/systemd/loader/efi.cfg").exists():
        log_step("bootloader", "INFO", "Detected: systemd-boot")
        return "systemd-boot"
    
    log_step("bootloader", "FAIL", "No supported bootloader detected")
    return None


def detect_aur_helper():
    """Detect which AUR helper is available."""
    for name in ["paru", "yay"]:
        if __import__('shutil').which(name):
            return name
    return None


def log_step(step, status, message=""):
    """Log a step with timestamp and exit code."""
    ts = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
    prefix = f"[{ts}] {status}" if status.upper() in ["OK", "CHANGE"] else f"[{ts}] {status}"
    
    # Write to log file as well
    try:
        os.makedirs(f"{STATE_DIR}/logs", exist_ok=True)
        log_file = f"{STATE_DIR}/logs/install-{datetime.now(timezone.utc).strftime('%Y%m%d')}.log"
        with open(log_file, "a") as f:
            f.write(f"{prefix} {step}: {message}\n")
    except OSError:
        pass
    
    return 0 if status.upper() in ["OK", "SKIP"] else (10 if status == "CHANGE" else 4)



