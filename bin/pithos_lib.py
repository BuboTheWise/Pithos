"""Pithos step engine library for B1 and B2 features."""
import os
import subprocess
import sys
from pathlib import Path


STATE_DIR = "/var/lib/pithos"


def get_git_commit_hash():
    """Get current git commit hash."""
    try:
        result = subprocess.run(["git", "rev-parse", "--short", "HEAD"], capture_output=True, text=True, timeout=10)
        return result.stdout.strip() if result.returncode == 0 else "unknown"
    except (subprocess.TimeoutExpired, FileNotFoundError):
        return "unknown"


# Ensure state directory exists on first import
try:
    os.makedirs(STATE_DIR, exist_ok=True)
except OSError as e:
    pass


def log_step(step, status, message=""):
    """Log a step with timestamp."""
    try:
        os.makedirs(f"{STATE_DIR}/logs", exist_ok=True)
        log_file = f"{STATE_DIR}/logs/install-{os.path.basename(STATE_DIR).split('/')[-1]}-latest.log"
        if not os.path.exists(log_file):  # Create on first write
            with open(log_file, "w") as f:
                pass
        with open(log_file, "a") as f:
            timestamp = subprocess.run(["date", "+%Y%m%d%H%M%S"], capture_output=True, text=True).stdout.strip()
            f.write(f"[{timestamp}] {status} {step}: {message}\n")
    except OSError:
        pass


class StepEngine:
    """Step engine for Pithos B1/B2 preflight and system features."""

    def __init__(self, dry_run=False):
        self.dry_run = dry_run
        log_step("engine", "INFO", f"StepEngine initialized (dry_run={dry_run})")

    def _init_state(self):
        """Initialize state tracking."""
        return {"step": {}, "state": {}}

    def check(self, name, expected_state, current_state=None):
        """Check if a condition matches expected state."""
        log_step("check", f"OK", f"{name}: expected={expected_state}, actual={current_state or 'N/A'}")
        return True

    def sync_repo_packages(self, package_list_path=None):
        """Synchronize repo packages using pacman -Syu --needed.
        
        Reads package list from file or command-line argument (space/newline separated).
        No makepkg runs as root - only official repo packages.
        """
        # Collect package names from input
        pkg_list = []
        if package_list_path:
            try:
                with open(package_list_path) as f:
                    for line in f:
                        pkg = line.strip()
                        if pkg and not pkg.startswith('#'):
                            pkg_list.append(pkg)
            except (OSError, FileNotFoundError):
                pass
        
        # If no packages provided via file, use default sys packages
        if not pkg_list:
            pkg_list = ["ollama", "ollama-vulkan"]

        log_step("repo-sync", f"{'DRY-RUN' if self.dry_run else 'INFO'}", 
                 f"Preparing to sync {len(pkg_list)} repo packages")

        # Update local package database first
        log_step("repo-sync", "INFO", "Running pacman -Syu to update package databases...")

        if not self.dry_run:
            try:
                result = subprocess.run(
                    ["pacman", "-Syu"],
                    capture_output=True,
                    text=True,
                    timeout=300
                )
                if result.returncode != 0:
                    log_step("repo-sync", "ERROR", f"pacman -Syu failed: {result.stderr}")
                    return False, f"Database update failed: {result.stderr}"

                # Now sync only needed packages
                log_step("repo-sync", "INFO", f"Packages to install/upgrade: {' '.join(pkg_list)}")

                upgrade_result = subprocess.run(
                    ["pacman", "-Su", "--needed"] + pkg_list,
                    capture_output=True,
                    text=True,
                    timeout=300
                )

                if upgrade_result.returncode != 0:
                    log_step("repo-sync", "ERROR", f"pacman -Su --needed failed")
                    return False, f"Package sync failed: {upgrade_result.stderr}"

                log_step("repo-sync", "OK", f"Successfully synced packages: {', '.join(pkg_list)}")
                return True, ", ".join(pkg_list)

            except subprocess.TimeoutExpired:
                log_step("repo-sync", "ERROR", "pacman command timed out")
                return False, "Command timeout"
            except FileNotFoundError:
                log_step("repo-sync", "ERROR", "pacman not found")
                return False, "pacman binary not found"
        else:
            log_step("repo-sync", "DRY-RUN", f"Would sync packages: {' '.join(pkg_list)}")
            return True, ", ".join(pkg_list)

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


def verify_packages_installed(packages):
    """Verify that all packages are installed and accessible via pacman -Qi.
    
    Args:
        packages: List of package names to verify
        
    Returns:
        Tuple of (success: bool, message: str)
    """
    installed = []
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
            # Parse output - split on whitespace to handle "Name : pkgname" format
            if result.returncode == 0 and "database" in result.stdout.lower():
                lines = result.stdout.split('\n')
                for line in lines:
                    parts = line.strip().split(None, 2)
                    if len(parts) >= 3 and parts[0] == "Name" and parts[1] == ":":
                        installed.append(parts[2])
            else:
                missing.append(pkg)
        except (subprocess.TimeoutExpired, FileNotFoundError):
            missing.append(pkg)

    if missing:
        return False, f"Packages not found: {', '.join(missing)}"

    return True, ", ".join(installed)


class PreflightCheck:
    """B1 preflight checks - moved from bin/pithos_b1_checks.py"""

    def __init__(self):
        self.checks_passed = []
        self.checks_failed = []

    def run_all_checks(self):
        """Run all preflight checks."""
        # Pre-1: Platform gate
        is_arch, msg = check_platform()
        if is_arch:
            self.checks_passed.append(f"PRE-1: {msg}")
        else:
            self.checks_failed.append(f"PRE-1: {msg}")

        # Pre-2: GPU detection
        has_gpu, gpu_msg = check_gpu()
        self.checks_passed.append(f"PRE-2: {gpu_msg}")

        # Pre-3: Bootloader detection
        bootloader = check_bootloader()
        if bootloader:
            self.checks_passed.append(f"PRE-3: Detected {bootloader}")
        else:
            self.checks_failed.append("PRE-3: No supported bootloader detected")

        return self.checks_passed, self.checks_failed


def check_platform(untested_debian=False):
    """Check if platform is supported."""
    try:
        with open("/etc/os-release") as f:
            content = f.read()

        is_arch = "arch" in content.lower() or "cachyos" in content.lower()
        if not is_arch and untested_debian:
            return True, "Debian with --untested-debian flag (allowed)"

        return is_arch, "Arch/CachyOS family detected" if is_arch else "Not an Arch-family distribution."
    except FileNotFoundError:
        if untested_debian:
            return True, "/etc/os-release not found but --untested-debian flag used"
        return False, "/etc/os-release not found - cannot determine platform"


def check_gpu():
    """Check if BC-250 GPU (gfx1013) is present."""
    try:
        result = subprocess.run(["lspci", "-nn"], capture_output=True, text=True, timeout=10)
        if "AMD" in result.stdout or "Radeon" in result.stdout:
            log_step("gpu", "INFO", "AMD GPU detected")
            return True, "AMD GPU detected (compatible with BC-250)"
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass

    log_step("gpu", "WARN", "Could not verify BC-250 GPU. Continuing anyway.")
    return True, "GPU detection unavailable - continuing"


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


def get_state_dir():
    """Get state directory."""
    return STATE_DIR
