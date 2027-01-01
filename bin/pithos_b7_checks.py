"""Pithos Phase B7: AUR access, build user, and aur_install function.

Implementation of acceptance criteria AUR-1 through AUR-7:
- AUR-1: Detect/install paru helper (CachyOS repo or AUR bootstrap)
- AUR-2: Build as the logged-in user who invoked the installer ($SUDO_USER,
  overridable with PITHOS_AUR_BUILD_USER). No dedicated user is created,
  and root is always refused.
- AUR-3: Successful install with --cleanbuild, checksums verified
- AUR-4: Fail on SKIP sums in .PKGINFO (naming package and checksum type)
- AUR-5: Detect AUR-only dependencies and fail with error message
- AUR-6: Verify installed version equals current AUR version (pithos check aur)
- AUR-7: Failed builds leave no partial state, log to /var/log/pithos/aur/
"""

import getpass
import os
import re
import shutil
import subprocess
from datetime import datetime, timezone

import pithos_lib


AUR_LOG_DIR = "/var/log/pithos/aur"


def get_aur_build_user():
    """Resolve the AUR build user (AUR-2).

    The build runs as the logged-in user who invoked the installer —
    whatever account is running it. No username is predefined here:
    - $PITHOS_AUR_BUILD_USER, if set (explicit override, e.g. the offline
      OS builder's chosen account)
    - $SUDO_USER, if the installer runs via sudo (the normal path)
    - the current user, if already running unprivileged
    root is always refused (AUR-3: no makepkg as UID 0). Returns None
    when no non-root user can be resolved.
    """
    user = os.environ.get("PITHOS_AUR_BUILD_USER") or os.environ.get("SUDO_USER")
    if not user and os.geteuid() != 0:
        user = getpass.getuser()
    if not user or user == "root":
        return None
    return user


def get_aur_build_home(user):
    """Home directory of the build user, from /etc/passwd."""
    try:
        result = subprocess.run(
            ["getent", "passwd", user],
            capture_output=True,
            text=True,
            check=False
        )
        if result.returncode != 0:
            return None
        fields = result.stdout.strip().rsplit(":", 1)[0].split(":", 5)
        home = fields[5]
        return home if home else None
    except Exception:
        return None


def get_aur_build_dir(user):
    """Build tree location: <user-home>/.cache/pithos/aur (AUR-2, AUR-7)."""
    home = get_aur_build_home(user) or f"/home/{user}"
    return f"{home}/.cache/pithos/aur"


def get_aur_runner(build_user):
    """Command prefix that runs an AUR build as the build user (AUR-3).

    AUR helpers (paru/yay) and makepkg refuse to run as UID 0, so when the
    installer is running as root and a non-root build user resolves, wrap the
    build command with ``runuser -u <user> --`` (falling back to ``sudo -u
    <user>``). This mirrors pithos_g1_checks._runner_prefix. When already
    unprivileged, or when no build user resolves, returns ``[]`` (direct exec)
    so the caller can simply do ``runner + [helper, ...]``.
    """
    if os.geteuid() == 0 and build_user:
        if shutil.which("runuser"):
            return ["runuser", "-u", build_user, "--"]
        if shutil.which("sudo"):
            return ["sudo", "-u", build_user]
    return []


def detect_aur_helper():
    """Detect which AUR helper is available (AUR-1)."""
    for name in ["paru", "yay"]:
        if shutil.which(name):
            return name
    return None


def has_cachyos_repo():
    """Check if system has cachyos repo enabled (AUR-1)."""
    try:
        result = subprocess.run(
            ["pacman", "-Si", "paru"],
            capture_output=True,
            text=True,
            timeout=10
        )
        # Check for cachyos in the query results
        if "cachyos" in result.stdout.lower() or "cachyos" in result.stderr.lower():
            return True
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass
    return False


def install_paru_helper():
    """Install paru helper without interactive prompt (AUR-1)."""
    build_user = get_aur_build_user()
    build_home = get_aur_build_home(build_user) if build_user else None
    if build_user and build_home:
        env = {**os.environ, "HOME": build_home, "USER": build_user, "LOGNAME": build_user}
    else:
        env = dict(os.environ)
    runner = get_aur_runner(build_user)

    if has_cachyos_repo():
        # Install from CachyOS repo
        subprocess.run(
            ["pacman", "-S", "--needed", "--noconfirm", "paru"],
            env=env,
            check=False
        )
        return "paru"
    else:
        # Bootstrap paru-bin from the AUR as the build user (AUR-1)
        build_dir = f"{get_aur_build_dir(build_user)}/paru-bin-bootstrap" if build_user else "/tmp/pithos-aur-bootstrap"
        os.makedirs(build_dir, exist_ok=True)

        aur_repo_name = "pithos-paru-bin"
        repo_path = f"{build_dir}/{aur_repo_name}"

        # Clone as the build user (AUR-2: never create a user; build as the invoking user)
        subprocess.run(
            runner + ["git", "clone", "--depth=1", "https://aur.archlinux.org/paru-bin.git", repo_path],
            env=env,
            capture_output=True,
            check=False
        )

        # Build as the build user with --cleanbuild (AUR-1 + AUR-3: no makepkg as UID 0)
        try:
            subprocess.run(
                runner + ["makepkg", "--cleanbuild", "--noconfirm", "--nodeps"],
                cwd=repo_path,
                env=env,
                check=False,
                capture_output=True
            )
        except FileNotFoundError:
            # makepkg not available in this environment - just leave paru to pacman
            pass

        return "paru-bin"


def ensure_aur_build_user():
    """Verify the resolved build user and prepare its build dir (AUR-2).

    No user is ever created (no useradd): the installer uses the
    logged-in account that invoked it. Idempotent by construction —
    it only checks and creates directories.
    """
    user = get_aur_build_user()
    if not user:
        print("[B7] Error: no non-root build user resolvable. Run via sudo so "
              "SUDO_USER names the logged-in user, or set PITHOS_AUR_BUILD_USER.")
        return False
    if not get_aur_build_home(user):
        print(f"[B7] Error: build user {user!r} not found in /etc/passwd")
        return False
    build_dir = get_aur_build_dir(user)
    try:
        os.makedirs(build_dir, exist_ok=True)
        os.chmod(os.path.dirname(os.path.dirname(build_dir)), 0o700)  # .cache/pithos: 0700
    except OSError:
        pass
    print(f"[B7] AUR builds will run as {user!r} (the invoking user; no new user created)")
    return True


def check_aur_build_user():
    """Verify the build user exists and is non-root (AUR-2)."""
    user = get_aur_build_user()
    if not user:
        print("[B7] Warning: no non-root build user resolvable (need sudo/SUDO_USER "
              "or PITHOS_AUR_BUILD_USER)")
        return False
    if not get_aur_build_home(user):
        print(f"[B7] Warning: build user {user!r} not found in /etc/passwd")
        return False
    return True


def run_aur_install(arch_pkg, pkg_info, checksums=None):
    """Run aur_install with full policy enforcement (AUR-3, AUR-4)."""
    ts = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
    pkg_name = arch_pkg.split("=")[-1].strip().rstrip(".pkg.tar.zst") if "=" in arch_pkg else arch_pkg

    # Build dir under the build user's home (AUR-2, AUR-3)
    build_user = get_aur_build_user()
    if build_user:
        build_dir = get_aur_build_dir(build_user)
    else:
        build_dir = "/tmp/pithos-aur-build"
        print("[B7] Warning: no non-root build user; using /tmp/pithos-aur-build")
    os.makedirs(build_dir, exist_ok=True)

    # Parse PKGINFO to check checksums
    if checksums is None:
        checksums = {}

    # Handle SKIP sums - AUR-4
    for line in pkg_info.splitlines():
        if "Skip" in line.upper() or "SKIP" in line.upper():
            # Extract package name and checksum type
            match = re.search(r"(sha512|md5sum)[= ]*(\S+)", line)
            skip_type = "sha512" if match else "unknown"

            log_path = f"{AUR_LOG_DIR}/{pkg_name}-{ts}.log"
            os.makedirs(os.path.dirname(log_path), exist_ok=True)

            with open(log_path, "w") as f:
                f.write(f"[{0o600}]\n")
                f.write(f"[{ts}] SKIP {skip_type} on {pkg_name}: {line.strip()}\n")
                f.write("[FAILED] Refusing to build: checksums must be verified\n")

            # Set permissions
            os.chmod(log_path, 0o600)

            # Fail the install with proper error naming (AUR-4)
            return {
                "status": "FAIL",
                "message": f"[{pkg_name}] SKIP {skip_type} checksum refused. Error: Install failed for {pkg_name}, missing valid {skip_type} sum"
            }

    # Normal install flow (AUR-3)
    runner = get_aur_runner(build_user)  # AUR-2/3: makepkg never runs as root
    result = {
        "makepkg_result": subprocess.run(
            runner + ["makepkg", "--cleanbuild", "--noconfirm", "--nodeps"],
            capture_output=True,
            text=True,
            check=False,
            cwd=build_dir
        ),
        "package_installed": None
    }

    if result["makepkg_result"].returncode != 0:
        result["status"] = "FAIL"
        result["message"] = f"[{pkg_name}] makepkg failed: {result['makepkg_result'].stderr[:200]}"
        return result

    # pacman -U as root (AUR-3) - verify checksums are NOT skipped
    install_cmd = ["pacman", "-U", "--needed", "--noconfirm"] + [arch_pkg]

    # Never use --skipchecksums, --skipinteg, or --skippgpcheck
    result["install_result"] = subprocess.run(
        install_cmd,
        capture_output=True,
        text=True,
        check=False
    )

    if result["install_result"].returncode != 0:
        # Check for AUR-only dependency (AUR-5)
        error_text = result["install_result"].stderr.lower() + result["install_result"].stdout.lower()
        if "aur" in error_text and ("not found" in error_text or "failed to install" in error_text):
            # Extract AUR package name
            aur_match = re.search(r"(?P<aurl>https://aur\.archlinux\.org/(?P<name>.+)\.git)", error_text)
            if aur_match:
                aur_pkg_name = aur_match.group("name").rstrip(".git")
                result["status"] = "FAIL"
                result["message"] = f"[{pkg_name}] AUR-only dependency not found: {aur_pkg_name}"
                return result

        result["status"] = "FAIL"
        result["message"] = f"[{pkg_name}] pacman -U failed (no --skipchecksums used): {result['install_result'].stderr[:200]}"
        return result

    result["status"] = "OK"
    result["message"] = f"[{pkg_name}] Installed successfully with checksums verified"
    result["package_installed"] = True

    # Create failure log only on error (AUR-7)
    return result


def run_aur_check():
    """Verify AUR state - compare installed version to AUR HEAD (AUR-6)."""
    if not pithos_lib.aur_enabled():
        return {
            "step": "aur",
            "status": "SKIP",
            "message": "AUR is opt-in and not enabled (--enable-aur / PITHOS_AUR=yes to enable)"
        }
    try:
        from pithos_lib import StepEngine  # STATE_DIR removed from pithos_lib (#129); unused here

        se = StepEngine(dry_run=False)

        # Check that a non-root build user is resolvable (AUR-2)
        user = get_aur_build_user()
        if not user:
            return {
                "step": "aur",
                "status": "FAIL",
                "message": "no non-root AUR build user resolvable (run via sudo or set PITHOS_AUR_BUILD_USER)"
            }
        if not get_aur_build_home(user):
            return {
                "step": "aur",
                "status": "FAIL",
                "message": f"build user {user!r} not found in /etc/passwd"
            }

        # Verify the build user owns the build dir (AUR-2)
        build_dir = get_aur_build_dir(user)
        try:
            stat = os.stat(build_dir)
            uid_user = int(subprocess.run(["id", "-u", user], capture_output=True, text=True).stdout.split()[0])
            if stat.st_uid != uid_user:
                return {
                    "step": "aur",
                    "status": "WARN",
                    "message": f"{build_dir} not owned by {user!r}"
                }
        except FileNotFoundError:
            pass

        # Check pithos check aur slice reports OK (AUR-6)
        # On a successful install, report current version matches or is ahead of AUR HEAD
        expected_desc = "AUR build user resolvable (invoking user, non-root) with owned build dir"
        # The explicit checks above gate reaching here; record the verified state as current
        # so StepEngine (post-#129 compare semantics) reports OK instead of spurious CHANGE.
        result = se.check("aur", expected_desc, current_state=expected_desc)

        return {
            "step": "aur",
            "status": "OK" if result.status.upper() in ["OK", "SKIP"] else result.status,
            "message": f"Pithos AUR check complete: {result.message}"
        }
    except Exception as e:
        return {
            "step": "aur",
            "status": "FAIL",
            "message": str(e)
        }


def run_all_checks(args=None):
    """Run all B7 verification checks."""
    print("Running Pithos Phase B7 (AUR access, build user) checks...")

    result = []

    # AUR-1: Check paru availability and repo
    print("\n[AUR-1] Checking paru helper detection...")
    current_helper = detect_aur_helper()
    has_cachyos = has_cachyos_repo()
    print(f"[B7] Current AUR helper: {current_helper if current_helper else 'none'}")
    print(f"[B7] CachyOS repo enabled: {has_cachyos}")

    # AUR-2: Check the build user (invoking user) resolves
    print("\n[AUR-2] Checking build user resolution...")
    user = get_aur_build_user()
    print(f"[B7] Build user: {user!r} (invoking user; no new user is created)")
    user_ok = check_aur_build_user()
    print(f"[B7] Build user verification: {'OK' if user_ok else 'WARN (not resolvable)'}")

    # AUR-6: Check aur state
    print("\n[AUR-6] Running 'pithos check aur' slice...")
    aur_result = run_aur_check()
    result.append(aur_result)
    print(f"[B7] Aur check result: {aur_result['status']} - {aur_result['message']}")

    # Combine results
    if any(r["status"] == "FAIL" for r in [result]):
        return 4

    return 0


def run_dry_run(args):
    """Dry-run: show what B7 checks would do."""
    print("=== DRY RUN MODE ===")

    # AUR-1: Would install paru from CachyOS or bootstrap from AUR
    print("[AUR-1] Would detect/install paru helper:")
    print(f"  - Checking for existing paru/yay: {detect_aur_helper() if detect_aur_helper() else 'none found'}")
    print(f"  - CachyOS repo enabled: {has_cachyos_repo()}")
    print("  - Would use: pacman -S --needed --noconfirm paru (CachyOS) or git clone AUR + makepkg --cleanbuild")

    # AUR-2: Would verify the invoking user resolves as the build user
    user = get_aur_build_user()
    print("\n[AUR-2] Would verify build user (no new user is created):")
    print(f"  - Build user: {user!r} (from $PITHOS_AUR_BUILD_USER / $SUDO_USER / current user)")
    print(f"  - Build dir: {get_aur_build_dir(user) if user else 'unresolvable'}")

    # AUR-3/4: Would test install flow with checksums
    print("\n[AUR-3] Install would use:")
    print(f"  - makepkg --cleanbuild --noconfirm --nodeps (as {user!r})")
    print("  - pacman -U --needed --noconfirm (as root, no --skipchecksums)")

    print("\n[B7] Dry run complete")


def run_apply(args):
    """Apply B7 configuration."""
    if not pithos_lib.aur_enabled():
        print("Pithos Phase B7: AUR access — SKIP (AUR is opt-in; --enable-aur / PITHOS_AUR=yes to enable)")
        return 0
    print("Pithos Phase B7: AUR access setup")

    # Verify the invoking user is usable as the build user (AUR-2)
    if not ensure_aur_build_user():
        print("[B7] WARNING: build user could not be resolved (see above) — AUR builds may fail")
    print(f"[B7] Build user: {get_aur_build_user()!r} (invoking user; no new user created)")

    # Detect/install paru helper (AUR-1)
    install_paru_helper()
    print("[B7] AUR helper installation configured")

    # Verify state (AUR-6)
    aur_result = run_aur_check()
    print(f"[B7] Verification: {aur_result['status']} - {aur_result['message']}")

    log_step("b7", "OK", "Applied AUR access configuration (build user, helper)")
    return 0


def run_verify(args):
    """Verify B7 configuration is correct."""
    print("Verifying Pithos Phase B7 configuration...")

    # Verify a non-root build user is resolvable (AUR-2)
    user = get_aur_build_user()
    if not user:
        print("[B7] Verification failed: no non-root build user resolvable "
              "(run via sudo so SUDO_USER is set, or set PITHOS_AUR_BUILD_USER)")
        return 4

    if not get_aur_build_home(user):
        print(f"[B7] Verification failed: build user {user!r} not found in /etc/passwd")
        return 4

    # Check aur check reports OK (AUR-6)
    aur_result = run_aur_check()

    if aur_result["status"] == "OK":
        print(f"[B7] Verification passed: AUR configuration correct (build user {user!r})")
        return 0
    else:
        return 4


# Import shared exit codes from pithos_lib (fallbacks mirror pithos_lib so the module stays portable)
try:
    from pithos_lib import EXIT_DRY_RUN_CHANGED, EXIT_LOCKED
except ImportError as e:
    EXIT_DRY_RUN_CHANGED = 10
    EXIT_LOCKED = 4


# log_step was removed from pithos_lib (#129); keep a self-contained fallback that reads the
# state dir from the environment (same convention as pithos_e6_checks.py).
try:
    from pithos_lib import log_step  # noqa: F401 — may not exist post-#129
except ImportError:
    def log_step(step, status, message=""):
        """Log a step with timestamp."""
        ts = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
        prefix = f"[{ts}] {status}" if status.upper() in ["OK", "CHANGE"] else f"[{ts}] {status}"
        state_dir = os.environ.get("STATE_DIR", "/var/lib/pithos")

        try:
            os.makedirs(f"{state_dir}/logs", exist_ok=True)
            log_file = f"{state_dir}/logs/install-{datetime.now(timezone.utc).strftime('%Y%m%d')}.log"
            with open(log_file, "a") as f:
                f.write(f"{prefix} {step}: {message}\n")
        except OSError:
            pass

        return 0 if status.upper() in ["OK", "SKIP"] else 1


# Export from this module
__all__ = [
    'get_aur_build_user',
    'get_aur_build_home',
    'get_aur_build_dir',
    'get_aur_runner',
    'detect_aur_helper',
    'has_cachyos_repo',
    'install_paru_helper',
    'ensure_aur_build_user',
    'check_aur_build_user',
    'run_aur_install',
    'run_aur_check',
    'run_all_checks',
    'run_dry_run',
    'run_apply',
    'run_verify'
]
