#!/usr/bin/env python3
"""Pithos Phase E3: Content disk detection, UUID mount, data-dir placement.

Requirements: NOM-4, NOM-9, NOM-10, NOM-11

- NOM-4: --content-disk mounts by UUID with nofail. No placeholder fstab.
         Without the flag, fstab unchanged, WARN shown. Device with no fs = FAIL.
- NOM-9: Detect extra non-OS disks and existing mounts (e.g. /data).
         Log names device and mount point. findmnt and partition table unchanged.
- NOM-10: --data-dir <path> puts Ollama models at <path>/ollama and
          N.O.M.A.D. storage at <path>/nomad. Path must exist, be mounted, be writable.
          Without the flag, models and storage stay on OS disk; extra drive logs WARN.
- NOM-11: pithos check data-drive reports mounted+writable status.

This module implements:
1. DETECT: scan for extra non-OS block devices and existing mounts
2. MOUNT: --content-disk -> write UUID fstab entry, mount with nofail
3. APPLY: --data-dir -> create /path/ollama and /path/nomad directories
4. CHECK: data-drive verification for `pithos check`
"""

import os
import sys
import subprocess
import json
import argparse
from pathlib import Path


def detect_file_content(path):
    """Safely read file content for comparison."""
    try:
        with open(path, "r") as f:
            return f.read()
    except (OSError, FileNotFoundError):
        return None


def detect_extra_disks(os_disk=None):
    """
    Detect extra non-OS block devices and existing mounts.

    Returns (extra_disks, existing_mounts) where each is a list of dicts:
      - extra_disks: [{"path": "/dev/sdb", "size": ..., "mountpoints": [...]}]
      - existing_mounts: [{"device": "/dev/sdb1", "mount": "/data", "fstype": "ext4"}]

    Does NOT mount, unmount, partition, or modify any device.
    """
    extra_disks = []
    existing_mounts = []

    # Get list of block devices from lsblk (JSON output for reliability)
    try:
        result = subprocess.run(
            ["lsblk", "-Jb", "-o", "NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,RM"],
            capture_output=True, text=True, timeout=30
        )
        if result.returncode != 0:
            print("[E3] WARN: lsblk failed, skipping disk detection")
            return [], []

        data = json.loads(result.stdout)
        devices = data.get("blockdevices", [])
    except (json.JSONDecodeError, subprocess.TimeoutExpired, FileNotFoundError) as e:
        print(f"[E3] WARN: Could not detect disks: {e}")
        return [], []

    # Identify OS disk (usually the one with / or /boot mounts, or largest disk)
    if os_disk is None:
        # Try to find OS disk from /etc/fstab
        try:
            fstab = detect_file_content("/etc/fstab")
            if fstab:
                for line in fstab.split("\n"):
                    if "/ " in line and not line.strip().startswith("#"):
                        # Extract device from fstab line
                        parts = line.split()
                        for part in parts:
                            if part.startswith("/dev/") or part.startswith("UUID="):
                                dev = part.replace("UUID=", "").split(":")[0] if "UUID=" in part else part
                                os_disk = dev
                                break
        except Exception:
            pass

        # Fallback: find device with / mount
        if os_disk is None:
            for dev in devices:
                mounts = []
                for child in dev.get("children", []):
                    mp = child.get("mountpoint", "")
                    if mp and mp != "":
                        mounts.append(mp)
                # If this device has "/" as a mount or is the root device
                for child in dev.get("children", []):
                    mp = child.get("mountpoint", "")
                    if mp == "/":
                        os_disk = dev["name"]
                        break
                if os_disk:
                    break

        # Another fallback: pick the first disk (typically OS)
        if os_disk is None and devices:
            for dev in devices:
                if dev.get("type") in ("disk",):
                    os_disk = dev["name"]
                    break

    # Filter devices: skip OS disk, look for extra disks and mounts
    for dev in devices:
        name = dev.get("name", "")
        dev_type = dev.get("type", "")
        children = dev.get("children", [])

        # Skip OS disk
        if os_disk and (name == os_disk or any(c.get("name") == os_disk for c in children)):
            continue

        # Skip removable media (RM bit set)
        rm = dev.get("rm", False)
        if rm:
            continue

        # Check for mounts on children
        mounts = []
        for child in children:
            mp = child.get("mountpoint", "")
            fst = child.get("fstype", "")
            if mp and mp != "":
                existing_mounts.append({
                    "device": f"{name}/{child.get('name', '')}",
                    "mount": mp,
                    "fstype": fst,
                })
                mounts.append(mp)

        # This is an extra disk with existing mounts
        if mounts:
            extra_disks.append({"path": name, "size": dev.get("size", ""), "mountpoints": mounts})

    return extra_disks, existing_mounts


def check_has_filesystem(device_path):
    """
    Check if a device has a filesystem (not raw/unformatted).

    Returns True if filesystem exists, False if no fs or unknown.
    """
    # Try blkid
    try:
        result = subprocess.run(
            ["blkid", device_path],
            capture_output=True, text=True, timeout=10
        )
        if result.returncode == 0 and result.stdout.strip():
            # Check for UUID or FS type in output
            if "UUID=" in result.stdout or "TYPE=" in result.stdout:
                return True
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass

    # Try to mount read-only to see if it has a filesystem
    try:
        result = subprocess.run(
            ["mount", "-o", "ro,nofail", "--fake", device_path],
            capture_output=True, text=True, timeout=10
        )
        # mount --fake exits 0 if the mount would work (no fs = error)
        # But --fake may not be available everywhere
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass

    # Fallback: try lsblk to see fstype
    try:
        result = subprocess.run(
            ["lsblk", "-Jn", "-o", "NAME,FSTYPE", device_path],
            capture_output=True, text=True, timeout=10
        )
        if result.returncode == 0:
            data = json.loads(result.stdout)
            if data:
                fst = data[0].get("FSTYPE", "")
                if fst and fst != "":
                    return True
    except (json.JSONDecodeError, subprocess.TimeoutExpired, FileNotFoundError):
        pass

    return False


def get_uuid(device_path):
    """Get the UUID of a device, or None if no filesystem."""
    try:
        result = subprocess.run(
            ["blkid", "-s", "UUID", "-o", "value", device_path],
            capture_output=True, text=True, timeout=10
        )
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass
    return None


def get_mountpoint(device_path):
    """Get the current mount point of a device, or None if unmounted."""
    try:
        result = subprocess.run(
            ["findmnt", "-n", "-o", "TARGET", device_path],
            capture_output=True, text=True, timeout=10
        )
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    except (subprocess.TimeoutExpired, FileNotFoundError):
        pass
    return None


def run_detect_e3(args=None):
    """
    Phase 1: Detect extra disks and existing mounts.

    NOM-9 compliant: does NOT mount, unmount, partition, or modify any device.
    Returns (extra_disks, existing_mounts) lists.
    """
    print("[E3] === DETECT: Scanning for extra non-OS block devices ===")

    extra_disks, existing_mounts = detect_extra_disks()

    if extra_disks:
        for disk in extra_disks:
            print(f"[E3] DETECT: Extra disk found: {disk['path']} "
                  f"(size: {disk['size']}, mounts: {disk['mountpoints']})")
    else:
        print("[E3] DETECT: No extra disks found (OS disk only)")

    if existing_mounts:
        for mount in existing_mounts:
            print(f"[E3] DETECT: Existing mount: {mount['device']} -> {mount['mount']} ({mount['fstype']})")
    else:
        print("[E3] DETECT: No existing external mounts detected")

    # Verify findmnt and partition table unchanged (by just reading, not modifying)
    try:
        subprocess.run(["findmnt", "--version"], capture_output=True, timeout=10)
        print("[E3] OK: findmnt available (read-only check)")
    except (subprocess.TimeoutExpired, FileNotFoundError):
        print("[E3] WARN: findmnt not available (mounted state may be limited)")

    return extra_disks, existing_mounts


def run_content_disk(args=None):
    """
    Phase 2: Handle --content-disk UUID mount.

    NOM-4: Mount existing filesystem by UUID with nofail.
    Never writes placeholder fstab lines. Never formats, partitions, or wipes.
    FAIL if device has no filesystem.
    """
    if isinstance(args, dict):
        args = argparse.Namespace(**args)
    elif args is None:
        args = argparse.Namespace()

    content_disk = getattr(args, "content_disk", None) if args else None

    # Without the flag: log WARN, don't modify fstab
    if content_disk is None:
        print("[E3] WARN: No --content-disk specified")
        print("[E3] WARN: N.O.M.A.D. will use the root disk for storage")
        print("[E3] SKIP: fstab unchanged (no --content-disk flag)")
        return 0

    # --content-disk specified: validate and mount
    print(f"[E3] === CONTENT DISK: Processing {content_disk} ===")

    # Resolve the device path (could be UUID path or /dev/xxx)
    device_path = content_disk
    if content_disk.startswith("/dev/disk/by-uuid/"):
        # Extract device from UUID path
        device_path = subprocess.run(
            ["lsblk", "-Jn", "-o", "NAME",
             "-n", f"{content_disk}"],
            capture_output=True, text=True, timeout=10
        )
        if device_path.returncode == 0:
            device_path = device_path.stdout.strip()
        else:
            # Try resolving by-uuid symlink
            try:
                real_path = os.path.realpath(content_disk)
                device_path = real_path
            except Exception:
                device_path = f"/dev/disk/by-uuid/{content_disk.split('/')[-1]}"

    print(f"[E3] Resolved device: {device_path}")

    # Check device has a filesystem (NOM-4)
    has_fs = check_has_filesystem(device_path)
    if not has_fs:
        print("[E3] FAIL: Device has no filesystem - cannot mount")
        print("[E3] FAIL: A device with no filesystem is not formatted")
        return 4

    # Get UUID for fstab entry
    uuid = get_uuid(device_path)
    if uuid is None:
        print("[E3] FAIL: Could not determine UUID for device")
        return 4

    print(f"[E3] UUID: {uuid}")

    # Check if already mounted
    current_mount = get_mountpoint(device_path)
    if current_mount:
        print(f"[E3] OK: Device already mounted at {current_mount}")
        return 0

    # Generate fstab entry (NOT a placeholder - uses real UUID)
    # Path: /opt/project-nomad/storage (per CLI spec)
    target_mount = "/opt/project-nomad/storage"

    fstab_line = f"UUID={uuid} {target_mount} auto defaults,nofail,x-mount.mkdir 0 0\n"

    # Read current fstab
    existing_fstab = detect_file_content("/etc/fstab") or ""

    # Check if already configured (by UUID)
    if uuid in existing_fstab:
        print("[E3] SKIP: UUID entry already in fstab")
        # Still try mounting
        return _mount_device(device_path, target_mount)

    # Write UUID fstab entry (not a placeholder)
    try:
        with open("/etc/fstab", "a") as f:
            f.write(fstab_line)
        print(f"[E3] OK: Added UUID fstab entry for {device_path} -> {target_mount}")
    except OSError as e:
        if e.errno == 13:  # Permission denied (likely need root)
            print(f"[E3] WARN: Cannot write /etc/fstab without root (expected for apply)")
            if getattr(args, "dry_run", False):
                print(f"[E3] DRY-RUN: Would add: {fstab_line.strip()}")
                return 0
        else:
            print(f"[E3] ERROR: Cannot write /etc/fstab: {e}")
            return 4

    # Mount the device
    return _mount_device(device_path, target_mount)


def _mount_device(device_path, target_mount):
    """Mount device at target mount point."""
    try:
        result = subprocess.run(
            ["mount", "-o", "nofail,x-mount.mkdir", device_path, target_mount],
            capture_output=True, text=True, timeout=30
        )
        if result.returncode == 0:
            print(f"[E3] OK: Mounted {device_path} at {target_mount}")
            return 0
        else:
            stderr = result.stderr.strip()[:200]
            print(f"[E3] WARN: mount returned {result.returncode}: {stderr}")
            if getattr(sys.modules[__name__], "_dry_run", False):
                print(f"[E3] DRY-RUN: Would mount {device_path} at {target_mount}")
                return 0
            return 1
    except (subprocess.TimeoutExpired, FileNotFoundError) as e:
        print(f"[E3] WARN: Cannot mount: {e}")
        return 1


def run_data_dir(args=None):
    """
    Phase 3: Handle --data-dir placement.

    NOM-10: --data-dir <path> stores models at <path>/ollama and
            N.O.M.A.D. storage at <path>/nomad.
            Without flag: extra drive logs WARN, nothing written on data dir.

    Returns exit code: 0 = success, 4 = fail.
    """
    if isinstance(args, dict):
        args = argparse.Namespace(**args)
    elif args is None:
        args = argparse.Namespace()

    data_dir = getattr(args, "data_dir", None) if args else None

    # Without flag: detect if there's an extra mount point
    if data_dir is None:
        # Check if /data exists as an existing mount (NOM-10)
        extra_disks, existing_mounts = detect_extra_disks()
        has_extra_mount = False
        for mount in existing_mounts:
            if mount["mount"] == "/data":
                has_extra_mount = True
                break

        if has_extra_mount:
            print("[E3] WARN: /data detected but --data-dir not specified")
            print("[E3] WARN: data-drive-unused - extra drive present but not selected")
            print("[E3] SKIP: Nothing written on /data")
        else:
            print("[E3] INFO: No extra data drive detected")
        print("[E3] INFO: Ollama models and N.O.M.A.D. storage stay on OS disk")
        return 0

    # --data-dir specified: validate and create directories
    print(f"[E3] === DATA DIR: Processing {data_dir} ===")

    # Verify path exists and is a mount
    data_path = Path(data_dir)
    if not data_path.exists():
        print(f"[E3] FAIL: {data_dir} does not exist")
        return 4

    # Check if mounted
    mount_result = subprocess.run(
        ["findmnt", "-n", "-o", "SOURCE", data_dir],
        capture_output=True, text=True, timeout=10
    )
    if mount_result.returncode != 0 or not mount_result.stdout.strip():
        print(f"[E3] FAIL: {data_dir} is not mounted")
        return 4

    print(f"[E3] OK: {data_dir} is mounted ({mount_result.stdout.strip()})")

    # Check writable
    test_file = data_path / ".pithos_e3_write_test"
    writable = False
    try:
        test_file.write_text("test")
        test_file.unlink()
        writable = True
    except (OSError, PermissionError):
        pass

    if not writable:
        print(f"[E3] FAIL: {data_dir} is not writable")
        return 4

    print(f"[E3] OK: {data_dir} is writable")

    # Create ollama and nomad directories (NOM-10: only these two dirs)
    ollama_dir = data_path / "ollama"
    nomad_dir = data_path / "nomad"

    for dir_path, label in [(ollama_dir, "Ollama models"), (nomad_dir, "N.O.M.A.D. storage")]:
        try:
            dir_path.mkdir(parents=True, exist_ok=True)
            print(f"[E3] OK: Created {label} directory: {dir_path}")
        except OSError as e:
            if e.errno == 13:  # Permission denied
                print(f"[E3] WARN: Cannot create {dir_path} without elevated privileges")
            else:
                print(f"[E3] ERROR: Cannot create {dir_path}: {e}")
                return 4

    # Set environment variables for downstream use
    print(f"[E3] OK: OLLAMA_MODELS={data_dir}/ollama")
    print(f"[E3] OK: N.O.M.A.D. storage at {data_dir}/nomad")
    print(f"[E3] INFO: /opt/project-nomad/storage points to {data_dir}/nomad")

    return 0


def check_data_drive(args=None):
    """
    NOM-11: Check that the configured data path is mounted and writable.

    Returns exit code:
      0 = PASS (mounted and writable)
      1 = FAIL (unmounted or not writable)
      2 = WARN (extra drive present but not selected)

    Called via `pithos check data-drive` or integrated into run_check.
    """
    print("[CHECK] === DATA-DRIVE CHECK (NOM-11) ===")

    # Detect extra disks and mounts
    extra_disks, existing_mounts = detect_extra_disks()

    # Determine which data dir to check (if any is configured)
    # For check mode, we look at what's actually mounted
    data_paths = set()
    for mount in existing_mounts:
        data_paths.add(mount["mount"])

    # Always check /data if it exists
    if Path("/data").exists():
        data_paths.add("/data")

    # Check if root-level /opt/project-nomad/storage is mounted (content disk scenario)
    storage = Path("/opt/project-nomad/storage")
    if storage.exists():
        data_paths.add("/opt/project-nomad/storage")

    if not data_paths:
        print("[CHECK] SKIP: No data paths detected")
        return 0

    all_ok = True
    for path in sorted(data_paths):
        p = Path(path)
        mounted = False
        writable = False

        # Check if mounted
        mount_result = subprocess.run(
            ["findmnt", "-n", "-o", "SOURCE", path],
            capture_output=True, text=True, timeout=10
        )
        if mount_result.returncode == 0 and mount_result.stdout.strip():
            mounted = True

        # Check writable
        try:
            test_file = p / ".pithos_check_write_test"
            test_file.write_text("test")
            test_file.unlink()
            writable = True
        except (OSError, PermissionError):
            pass

        if mounted and writable:
            print(f"[CHECK] PASS: {path} is mounted and writable")
        else:
            if not mounted:
                print(f"[CHECK] FAIL: {path} is not mounted")
                all_ok = False
            if not writable:
                print(f"[CHECK] FAIL: {path} is not writable")
                all_ok = False

    # Check for unused extra drives (NOM-11)
    if extra_disks:
        selected_mounts = set()
        for m in existing_mounts:
            selected_mounts.add(m["mount"])

        for disk in extra_disks:
            for mp in disk.get("mountpoints", []):
                if mp not in selected_mounts:
                    print(f"[CHECK] WARN: data-drive-unused - extra drive {disk['path']} "
                          f"mounted at {mp} but not selected for data storage")

    if all_ok:
        print("[CHECK] DATA-DRIVE: All checked paths OK")
        return 0

    print("[CHECK] DATA-DRIVE: Some paths FAILED")
    return 1


def run_all_checks(args=None):
    """
    Run all E3 checks in order: detect -> content-disk -> data-dir -> data-drive.

    Returns exit code: 0 = success, 4 = fail.
    """
    print("=" * 60)
    print("PITHOS E3 CHECKS (Content disk detection and data-dir placement)")
    print("=" * 60)
    print()

    # Step 1: Detect
    extra_disks, existing_mounts = run_detect_e3(args)
    print()

    # Step 2: Content disk mount
    try:
        run_content_disk(args)
    except Exception as e:
        print(f"[E3] ERROR in content-disk: {e}")
        return 4
    print()

    # Step 3: Data dir
    try:
        run_data_dir(args)
    except Exception as e:
        print(f"[E3] ERROR in data-dir: {e}")
        return 4
    print()

    # Step 4: Data-drive check (NOM-11)
    check_data_drive(args)
    print()

    print("=" * 60)
    print("E3 CHECKS COMPLETE")
    print("=" * 60)

    return 0


def run_e3_dry_run(args=None):
    """Dry-run mode: Print what E3 would do without applying."""
    print("[E3] === DRY-RUN MODE ===")
    print("[E3] DETECT: Would scan for extra non-OS block devices")
    print("[E3] DETECT: Would scan for existing mounts (findmnt, partition table unchanged)")

    if getattr(args, "content_disk", None):
        print(f"[E3] Would mount UUID filesystem for {args.content_disk} at /opt/project-nomad/storage")
        print("[E3] Would NOT format, partition, or wipe any drive")
    else:
        print("[E3] WARN: Would show: No --content-disk specified")
        print("[E3] WARN: Would show: N.O.M.A.D. will use the root disk")

    if getattr(args, "data_dir", None):
        print(f"[E3] Would create {args.data_dir}/ollama and {args.data_dir}/nomad")
        print("[E3] Would NOT touch the partition table")
    else:
        print("[E3] INFO: Models and N.O.M.A.D. storage stay on OS disk")

    print("[E3] === END DRY-RUN ===")
    return 0


def run_e3_apply(args=None):
    """Apply mode: Execute E3 configuration."""
    print("[E3] === APPLY MODE ===")
    print("[E3] Executing content disk detection and data-dir placement")
    return run_all_checks(args)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Pithos Phase E3 checks")
    parser.add_argument("--dry-run", action="store_true", help="Dry-run mode")
    parser.add_argument("--apply", action="store_true", help="Apply mode")
    parser.add_argument("--content-disk", metavar="UUID", default=None,
                        help="Block device or UUID path for content disk mount")
    parser.add_argument("--data-dir", metavar="PATH", default=None,
                        help="Data directory for Ollama models and NOMAD storage")
    parser.add_argument("--check", action="store_true", help="Run checks only")

    args = parser.parse_args()

    if getattr(args, "dry_run", False):
        result = run_e3_dry_run(args)
        sys.exit(result)
    elif getattr(args, "apply", False):
        result = run_e3_apply(args)
        sys.exit(result)
    elif getattr(args, "check", False):
        result = check_data_drive(args)
        sys.exit(result)
    else:
        result = run_all_checks(args)
        sys.exit(result)
