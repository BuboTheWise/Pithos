#!/usr/bin/env python3
"""Pithos C2 — CPU ACPI C/P-state fix + mkinitcpio hook (GOV-7, GOV-8).

Implements CLI-SPEC §2.7 "ACPI fix, default on" and §3 check 21 (cpu-power).

The BC-250 stock firmware never loads its CPU idle table and publishes no
P-states. The e-tho/bc250-acpi-fix SSDT tables (SSDT-CPU, SSDT-PST,
SSDT-STUBS) give the CPU its C-states and 8 frequency steps from 800 MHz to
3.2 GHz. Pithos ships those tables in the initramfs through the mkinitcpio
`acpi_override` hook — the same mechanism works on Limine and GRUB, because
the change is in the initramfs, not the bootloader.

Default-on. `--no-acpi-fix` skips the ACPI table override and leaves
`/etc/mkinitcpio.conf` untouched (GOV-7). This is independent of
`--no-governor` (C1).

GOV-8: Pithos NEVER writes a CPU governor. The kernel default is kept
(`schedutil` on `acpi-cpufreq`). This module only reports the current
scaling driver and governor as an INFO line; it never sets one.

Exit-code contract (see pithos_lib.py):
  0   success / already converged / SKIP
  2   preflight failed (check found a hard problem)
  3   reboot required (ACPI fix applied, tables need a reboot to load)
  4   locked / verification FAIL
  10  dry-run: changes are pending

Testability hooks (all optional env; production defaults shown):
  PITHOS_ROOT         "/"   root prefix for the /etc/... targets
  PITHOS_CPUFREQ_DIR  /sys/devices/system/cpu/cpu0/cpufreq
  PITHOS_ASSETS_DIR   (auto: repo assets/acpi_override)
  PITHOS_REBUILD_CMD  (auto: limine-mkinitcpio or mkinitcpio -P)
  PITHOS_CPUREQ_CMD   (auto: cpupower idle-info)
"""

import argparse
import glob
import hashlib
import json
import os
import shutil
import shlex
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pithos_lib import (  # noqa: E402
    EXIT_SUCCESS,
    EXIT_PLATFORM_ERROR,
    EXIT_LOCKED,
    EXIT_REBOOT_REQUIRED,
    EXIT_DRY_RUN_CHANGED,
    STATE_DIR,
    STATE_JSON,
)

# --- Paths (overridable for tests) ---------------------------------------

TABLE_NAMES = ["SSDT-CPU.aml", "SSDT-PST.aml", "SSDT-STUBS.aml"]


def get_root():
    """Root prefix for /etc/... targets. "/" in production."""
    return os.environ.get("PITHOS_ROOT", "/")


def get_mkinitcpio_conf():
    return os.path.join(get_root(), "etc", "mkinitcpio.conf")


def get_tables_dir():
    return os.path.join(get_root(), "etc", "initcpio", "acpi_override")


def get_cpufreq_dir():
    return os.environ.get(
        "PITHOS_CPUFREQ_DIR",
        "/sys/devices/system/cpu/cpu0/cpufreq",
    )


def get_assets_dir():
    env = os.environ.get("PITHOS_ASSETS_DIR")
    if env:
        return env
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.normpath(os.path.join(here, "..", "assets", "acpi_override"))


def get_rebuild_cmd():
    """The initramfs rebuild command for this platform.

    Limine uses `limine-mkinitcpio`; GRUB uses `mkinitcpio -P`. Both install
    the hook the same way because the change lives in the initramfs.
    """
    env = os.environ.get("PITHOS_REBUILD_CMD")
    if env:
        return shlex.split(env)
    if shutil.which("limine-mkinitcpio") and os.path.isdir(
        os.path.join(get_root(), "boot", "limine")
    ):
        return ["limine-mkinitcpio"]
    return ["mkinitcpio", "-P"]


def get_cpupower_cmd():
    env = os.environ.get("PITHOS_CPUREQ_CMD")
    if env:
        return shlex.split(env)
    return ["cpupower", "idle-info"]


def get_klog_cmd():
    """Kernel log reader. Prefers journalctl, falls back to dmesg."""
    if shutil.which("journalctl"):
        return ["journalctl", "-k", "--no-pager"]
    return ["dmesg"]


# --- Live-system probes (read-only; tolerate absence) --------------------


def _read_sysfs(name):
    path = os.path.join(get_cpufreq_dir(), name)
    try:
        with open(path, "r", encoding="ascii") as fh:
            return fh.read().strip()
    except (OSError, ValueError):
        return None


def get_scaling_driver():
    return _read_sysfs("scaling_driver")


def get_governor():
    return _read_sysfs("scaling_governor")


def get_available_frequencies():
    """Return the list of available P-state frequencies (Hz) or None."""
    raw = _read_sysfs("scaling_available_frequencies")
    if raw is None:
        return None
    freqs = []
    for tok in raw.replace(",", " ").split():
        try:
            freqs.append(int(tok))
        except ValueError:
            continue
    return freqs if freqs else None


def get_idle_states():
    """Return the list of CPU idle state names (e.g. ['C1','C2']) or None."""
    try:
        proc = subprocess.run(
            get_cpupower_cmd(), capture_output=True, text=True, check=False, timeout=20
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    states = []
    for line in proc.stdout.splitlines():
        stripped = line.strip()
        # cpupower emits each state on its own line as "<name>:" e.g. "C2:"
        if stripped.endswith(":") and len(stripped) > 1:
            name = stripped[:-1].strip()
            # Real idle state names (C1, C2, C1E, C6S, POLL, ...) have no space;
            # skip header lines like "analyzing CPU 4:".
            if name and " " not in name and name not in states:
                states.append(name)
    return states if states else None


def get_loaded_acpi_tables():
    """SSDT table names the kernel reports as loaded via ACPI table upgrade.

    Returns a list of matched table stems (e.g. ['SSDT-CPU']) or None when the
    kernel log can't be read (container). A missing log is not a failure — the
    BIOS may provide the tables instead.
    """
    try:
        proc = subprocess.run(
            get_klog_cmd(), capture_output=True, text=True, check=False, timeout=30
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    text = proc.stdout + "\n" + proc.stderr
    found = []
    for name in TABLE_NAMES:
        stem = name.split(".")[0]  # e.g. SSDT-CPU
        if stem in text:
            found.append(stem)
    return found


# --- Static-state probes -------------------------------------------------


def tables_installed():
    """True when all three Pithos SSDT tables are present in the target dir."""
    tdir = get_tables_dir()
    return all(
        os.path.isfile(os.path.join(tdir, name)) for name in TABLE_NAMES
    )


def installed_table_names():
    tdir = get_tables_dir()
    if not os.path.isdir(tdir):
        return []
    return sorted(os.listdir(tdir))


def conf_hook_present():
    """True when `acpi_override` already appears in the HOOKS= line."""
    try:
        with open(get_mkinitcpio_conf(), "r", encoding="utf-8") as fh:
            content = fh.read()
    except OSError:
        return False
    return "acpi_override" in _hooks_tokens(content)


def _hooks_tokens(content):
    for line in content.splitlines():
        if line.strip().startswith("HOOKS="):
            lparen = line.find("(")
            rparen = line.rfind(")")
            if lparen != -1 and rparen != -1 and rparen > lparen:
                return line[lparen + 1 : rparen].split()
            return line.split()[1:] if len(line.split()) > 1 else []
    return []


# --- HOOKS= token-aware edit ---------------------------------------------


def edit_hooks_line(content, add=True):
    """Insert or remove the `acpi_override` token on the HOOKS= line.

    Token-aware and idempotent: adding when present (or removing when absent)
    returns the content unchanged. When adding, the token is placed right
    after `microcode` (per §2.7); if `microcode` is absent it goes after
    `base`, else at the front. Returns (new_content, changed).
    """
    tokens_in = "acpi_override"
    lines = content.splitlines()
    out = []
    changed = False
    for line in lines:
        if not line.strip().startswith("HOOKS="):
            out.append(line)
            continue
        lparen = line.find("(")
        rparen = line.rfind(")")
        if lparen == -1 or rparen == -1 or rparen <= lparen:
            out.append(line)
            continue
        head = line[:lparen]
        tail = line[rparen + 1:]
        tokens = line[lparen + 1 : rparen].split()
        present = tokens_in in tokens
        if add and not present:
            if "microcode" in tokens:
                tokens.insert(tokens.index("microcode") + 1, tokens_in)
            elif "base" in tokens:
                tokens.insert(tokens.index("base") + 1, tokens_in)
            else:
                tokens.insert(0, tokens_in)
            new_line = head + "(" + " ".join(tokens) + ")" + tail
            if new_line != line:
                changed = True
            out.append(new_line)
        elif (not add) and present:
            tokens.remove(tokens_in)
            new_line = head + "(" + " ".join(tokens) + ")" + tail
            if new_line != line:
                changed = True
            out.append(new_line)
        else:
            out.append(line)
    trailing_nl = content.endswith("\n")
    new_content = "\n".join(out) + ("\n" if trailing_nl else "")
    return new_content, changed


# --- Apply / uninstall ---------------------------------------------------


def _backup_file(path):
    """Return a backup path for `path` (path.pithos.bak), writing a copy."""
    bak = path + ".pithos.bak"
    if os.path.isfile(path):
        shutil.copy2(path, bak)
    return bak


def _write_conf(new_content):
    path = get_mkinitcpio_conf()
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(new_content)


def _remove_stray_tables():
    """Remove any SSDT-*.aml in the target dir that is not a Pithos table."""
    tdir = get_tables_dir()
    if not os.path.isdir(tdir):
        return []
    removed = []
    for f in sorted(glob.glob(os.path.join(tdir, "SSDT-*.aml"))):
        if os.path.basename(f) not in TABLE_NAMES:
            os.remove(f)
            removed.append(os.path.basename(f))
    return removed


def _record_state(installed):
    """Record ACPI fix state (table sha256s) in the pithos state file."""
    entry = {"installed": bool(installed)}
    if installed:
        assets = get_assets_dir()
        sums = {}
        for name in TABLE_NAMES:
            src = os.path.join(assets, name)
            try:
                with open(src, "rb") as fh:
                    sums[name] = hashlib.sha256(fh.read()).hexdigest()
            except OSError:
                sums[name] = None
        entry["tables_sha256"] = sums
    try:
        os.makedirs(STATE_DIR, exist_ok=True)
        state = {}
        if os.path.isfile(STATE_JSON):
            try:
                with open(STATE_JSON, "r", encoding="utf-8") as fh:
                    state = json.load(fh)
            except (OSError, ValueError):
                state = {}
        state["acpi_fix"] = entry
        tmp = STATE_JSON + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(state, fh, indent=2, sort_keys=True)
        os.replace(tmp, STATE_JSON)
    except OSError:
        # State recording is best-effort; it must not fail the apply.
        pass


def install_acpi_fix(no_acpi_fix=False, dry_run=False):
    """Apply the CPU ACPI C/P-state fix (GOV-7). Returns a process exit code."""
    if no_acpi_fix:
        print("SKIP  ACPI fix (--no-acpi-fix); /etc/mkinitcpio.conf unchanged")
        return EXIT_SUCCESS

    driver = get_scaling_driver()
    if driver:
        print(
            f"SKIP  ACPI fix; cpufreq already provided by '{driver}' "
            "(BIOS/OS ships the tables)"
        )
        return EXIT_SUCCESS

    # No cpufreq driver -> the ACPI tables are required.
    installed = tables_installed() and conf_hook_present()
    if dry_run:
        if installed:
            print("OK      ACPI fix already in place (tables + hook present)")
            print("REBOOT  a reboot is required for the ACPI tables to load")
            return EXIT_DRY_RUN_CHANGED
        print("CHANGE  copy SSDT-CPU/PST/STUBS.aml to /etc/initcpio/acpi_override/")
        print("CHANGE  add 'acpi_override' after 'microcode' in HOOKS=")
        print("CHANGE  rebuild the initramfs " + " ".join(get_rebuild_cmd()))
        print("REBOOT  a reboot is required for the ACPI tables to load")
        return EXIT_DRY_RUN_CHANGED

    if installed:
        # Idempotent: already in place, just needs the reboot to load.
        print("OK      ACPI fix already in place (tables + hook present)")
        print("REBOOT  reboot to load the ACPI tables; re-run pithos c2 after")
        return EXIT_REBOOT_REQUIRED

    # 1. Install the tables (remove any foreign SSDT-*.aml first).
    tdir = get_tables_dir()
    os.makedirs(tdir, exist_ok=True)
    assets = get_assets_dir()
    stray = _remove_stray_tables()
    if stray:
        print(f"WARN  removed foreign tables: {', '.join(stray)}")
    for name in TABLE_NAMES:
        src = os.path.join(assets, name)
        dst = os.path.join(tdir, name)
        if os.path.isfile(src):
            shutil.copy2(src, dst)
        else:
            print(f"WARN  missing bundled table: {src}")

    # 2. Wire the hook (token-aware, backed up).
    conf = get_mkinitcpio_conf()
    if os.path.isfile(conf):
        with open(conf, "r", encoding="utf-8") as fh:
            content = fh.read()
        new_content, changed = edit_hooks_line(content, add=True)
        if changed:
            _backup_file(conf)
            _write_conf(new_content)
            print("CHANGE  added 'acpi_override' to HOOKS= (backup written)")
    else:
        print("WARN  /etc/mkinitcpio.conf not found; hook not wired")

    # 3. Rebuild the initramfs (platform-appropriate).
    rebuild = get_rebuild_cmd()
    proc = subprocess.run(rebuild, capture_output=True, text=True, check=False)
    if proc.returncode == 0:
        print("CHANGE  initramfs rebuilt: " + " ".join(rebuild))
    else:
        print("WARN  initramfs rebuild reported an error:")
        print((proc.stderr or proc.stdout).strip())

    _record_state(installed=True)
    print("REBOOT  reboot to load the ACPI tables; re-run pithos c2 after")
    return EXIT_REBOOT_REQUIRED


def uninstall_acpi_fix(dry_run=False):
    """Remove the ACPI fix: hook token + Pithos tables + rebuild (GOV-7)."""
    tdir = get_tables_dir()
    conf = get_mkinitcpio_conf()
    hook_present = conf_hook_present()
    table_files = [n for n in TABLE_NAMES if os.path.isfile(os.path.join(tdir, n))]

    if not hook_present and not table_files:
        print("OK      ACPI fix not present (0 changed)")
        return EXIT_SUCCESS

    if dry_run:
        if hook_present:
            print("CHANGE  remove 'acpi_override' from HOOKS= in /etc/mkinitcpio.conf")
        if table_files:
            print(f"CHANGE  remove {len(table_files)} SSDT table(s) from {tdir}")
        print("CHANGE  rebuild the initramfs " + " ".join(get_rebuild_cmd()))
        return EXIT_DRY_RUN_CHANGED

    changed = 0
    if os.path.isfile(conf):
        with open(conf, "r", encoding="utf-8") as fh:
            content = fh.read()
        new_content, changed_conf = edit_hooks_line(content, add=False)
        if changed_conf:
            _backup_file(conf)
            _write_conf(new_content)
            changed += 1
    if table_files:
        for name in table_files:
            os.remove(os.path.join(tdir, name))
            changed += 1
    if not os.path.isdir(tdir) or not os.listdir(tdir):
        try:
            os.rmdir(tdir)
        except OSError:
            pass

    rebuild = get_rebuild_cmd()
    subprocess.run(rebuild, capture_output=True, text=True, check=False)

    _record_state(installed=False)
    print(f"OK      ACPI fix removed ({changed} changed)")
    return EXIT_SUCCESS


# --- Check slice 21 (cpu-power) ------------------------------------------


def run_c2_check(no_acpi_fix=False):
    """CLI-SPEC §3 check 21: cpu-power. Returns a process exit code."""
    print("=== Pithos C2 CPU-Power Check (slice 21) ===")
    results = []

    driver = get_scaling_driver()
    governor = get_governor()
    freqs = get_available_frequencies()
    idle = get_idle_states()
    loaded = get_loaded_acpi_tables()

    # GOV-8 INFO line: report the driver and governor; never write them.
    print(f"INFO  scaling_driver = {driver or 'absent'}")
    print(f"INFO  governor       = {governor or 'absent'} (kernel default; Pithos never sets it)")

    if no_acpi_fix:
        print("SKIP  ACPI fix disabled (--no-acpi-fix)")
        results.append({"id": "cpu-power", "status": "SKIP"})
        return EXIT_SUCCESS

    # 1. scaling_driver present (or BIOS provides it).
    if driver:
        print(f"PASS  scaling_driver present ({driver})")
        results.append({"id": "scaling_driver", "status": "PASS"})
    else:
        if tables_installed() and conf_hook_present():
            print("WARN  no cpufreq driver yet; ACPI fix installed, reboot required")
            results.append({"id": "scaling_driver", "status": "WARN"})
        else:
            print("WARN  no cpufreq driver; run 'pithos c2 --apply' (or use --no-acpi-fix)")
            results.append({"id": "scaling_driver", "status": "WARN"})

    # 2. 8 P-states from 800000 to 3200000 (BC-250 profile).
    expected = [800000, 1600000, 2000000, 2200000, 2500000, 2800000, 3000000, 3200000]
    if freqs is not None:
        present = set(freqs)
        hit = [f for f in expected if f in present]
        span_ok = min(freqs) <= 800000 and max(freqs) >= 3200000
        if len(hit) == len(expected) and span_ok:
            print(f"PASS  P-states: {len(freqs)} frequencies, span {min(freqs)}-{max(freqs)}")
            results.append({"id": "pstates", "status": "PASS"})
        else:
            print(
                f"WARN  P-states: {len(freqs)} frequencies, span "
                f"{min(freqs)}-{max(freqs)} (BC-250 expects 8 steps 800000-3200000)"
            )
            results.append({"id": "pstates", "status": "WARN"})
    else:
        print("WARN  P-states: scaling_available_frequencies not readable on this platform")
        results.append({"id": "pstates", "status": "WARN"})

    # 3. C2 in idle states.
    if idle is not None:
        if any(s.lower().startswith("c2") for s in idle):
            print(f"PASS  idle states include C2 ({', '.join(idle)})")
            results.append({"id": "c2", "status": "PASS"})
        else:
            print(f"WARN  C2 not found in idle states ({', '.join(idle)})")
            results.append({"id": "c2", "status": "WARN"})
    else:
        print("WARN  idle states: cpupower idle-info unavailable")
        results.append({"id": "c2", "status": "WARN"})

    # 4. three SSDT tables loaded (or the BIOS provides them).
    if loaded and len(loaded) >= 3:
        print(f"PASS  ACPI SSDT tables loaded ({', '.join(loaded)})")
        results.append({"id": "ssdt", "status": "PASS"})
    elif driver:
        print("PASS  SSDT tables not required (BIOS/OS provides cpufreq)")
        results.append({"id": "ssdt", "status": "PASS"})
    else:
        print("WARN  SSDT tables not yet loaded; install + reboot, or the BIOS provides them")
        results.append({"id": "ssdt", "status": "WARN"})

    fail = sum(1 for r in results if r["status"] == "FAIL")
    return EXIT_LOCKED if fail else EXIT_SUCCESS


# --- Run modes -----------------------------------------------------------


def run_c2_apply(no_acpi_fix=False, dry_run=False):
    return install_acpi_fix(no_acpi_fix=no_acpi_fix, dry_run=dry_run)


def run_c2_dry_run(no_acpi_fix=False):
    print("=== Pithos C2 Dry-Run ===")
    return install_acpi_fix(no_acpi_fix=no_acpi_fix, dry_run=True)


def run_c2_uninstall(dry_run=False):
    return uninstall_acpi_fix(dry_run=dry_run)


def run_all_checks(args=None, no_acpi_fix=False):
    """Umbrella for the C2 phase (currently only slice 21)."""
    if args is not None and getattr(args, "no_acpi_fix", False):
        no_acpi_fix = True
    return run_c2_check(no_acpi_fix=no_acpi_fix)


# --- Wrappers + main -----------------------------------------------------


def run_c2_apply_wrapper(args):
    return run_c2_apply(no_acpi_fix=args.no_acpi_fix, dry_run=args.dry_run)


def run_c2_dry_run_wrapper(args):
    return run_c2_dry_run(no_acpi_fix=args.no_acpi_fix)


def run_c2_check_wrapper(args):
    return run_c2_check(no_acpi_fix=args.no_acpi_fix)


def run_c2_uninstall_wrapper(args):
    return run_c2_uninstall(dry_run=args.dry_run)


def main():
    parser = argparse.ArgumentParser(
        prog="pithos-c2", description="CPU ACPI C/P-state fix + mkinitcpio hook"
    )
    sub = parser.add_subparsers(dest="mode")

    for name, fn in [
        ("apply", run_c2_apply_wrapper),
        ("dry-run", run_c2_dry_run_wrapper),
        ("check", run_c2_check_wrapper),
        ("uninstall", run_c2_uninstall_wrapper),
    ]:
        p = sub.add_parser(name)
        p.add_argument("--no-acpi-fix", action="store_true",
                       help="Skip the ACPI table override (GOV-7)")
        if name != "check":
            p.add_argument("--dry-run", action="store_true",
                           help="Show steps without writing")
        p.set_defaults(func=fn)

    args = parser.parse_args()
    if not getattr(args, "func", None):
        parser.print_help()
        return EXIT_SUCCESS
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
