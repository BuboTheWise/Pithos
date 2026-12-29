#!/usr/bin/env python3
"""Guided offline USB installer: curses TUI plus non-interactive steps.

Humans run `pithos usb`. Agents run `pithos usb <step> --json`.
Destructive steps never auto-pick a disk.
"""
from __future__ import annotations

import argparse
import curses
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

EXIT_OK = 0
EXIT_USAGE = 1
EXIT_REFUSED = 2
EXIT_PENDING = 3
EXIT_BUSY = 4

STEPS = (
    "check",
    "devices",
    "prepare",
    "budget",
    "pin",
    "fetch",
    "hermes",
    "wheelhouse",
    "docker",
    "build",
    "verify",
    "status",
)

TUI_STEPS = (
    (1, "check", "Check prerequisites"),
    (2, "devices", "Pick the USB device"),
    (3, "prepare", "Prepare the stick"),
    (4, "budget", "Pick the tier and show the budget"),
    (5, "pin", "Pin the ISO and the local 9B GGUF"),
    (6, "fetch", "Download to the stick"),
    (7, "hermes", "Pin the Hermes bundle"),
    (8, "wheelhouse", "Stage the Python wheelhouse"),
    (9, "docker", "Save the N.O.M.A.D. images"),
    (10, "build", "Build and sign in place"),
    (11, "verify", "Verify"),
    (12, "done", "Done"),
)


def repo_root() -> Path:
    here = Path(__file__).resolve().parent
    if (here.parent / "tools" / "pithos-usb-prepare.sh").is_file():
        return here.parent
    cwd = Path.cwd()
    if (cwd / "tools" / "pithos-usb-prepare.sh").is_file():
        return cwd
    raise SystemExit("pithos usb: cannot find the Pithos clone (run from the repo)")


def tools() -> Path:
    return repo_root() / "tools"


def run_cmd(cmd, check=False, capture=True):
    return subprocess.run(
        cmd,
        check=check,
        text=True,
        capture_output=capture,
    )


def emit(payload: dict, as_json: bool) -> int:
    code = int(payload.get("exit", EXIT_OK if payload.get("ok") else EXIT_USAGE))
    if as_json:
        print(json.dumps(payload, indent=2))
    else:
        status = payload.get("status") or ("ok" if payload.get("ok") else "failed")
        print("pithos usb %s: %s" % (payload.get("step", "status"), status))
        if payload.get("message"):
            print(payload["message"])
        if payload.get("human_command"):
            print("human: %s" % payload["human_command"])
        if payload.get("next_command"):
            print("next:  %s" % payload["next_command"])
        extra = payload.get("output")
        if extra:
            print(extra.rstrip())
    return code


def result(step, ok, message, human, nxt, exit_code=None, **extra):
    payload = {
        "ok": bool(ok),
        "step": step,
        "status": extra.pop("status", "done" if ok else "failed"),
        "message": message,
        "human_command": human,
        "next_command": nxt,
        "exit": EXIT_OK if ok and exit_code is None else (exit_code if exit_code is not None else EXIT_USAGE),
    }
    payload.update(extra)
    return payload


def host_disk() -> str:
    try:
        src = subprocess.check_output(["findmnt", "-n", "-o", "SOURCE", "/"], text=True).strip()
        src = os.path.realpath(src)
        pk = subprocess.check_output(["lsblk", "-n", "-o", "PKNAME", src], text=True).strip().splitlines()
        if pk and pk[0]:
            return "/dev/" + pk[0]
        return src
    except Exception:
        return ""


def list_devices():
    raw = subprocess.check_output(
        ["lsblk", "-J", "-b", "-o", "NAME,SIZE,TYPE,TRAN,MODEL,RM,MOUNTPOINT,PKNAME"],
        text=True,
    )
    data = json.loads(raw)
    root = host_disk()
    devices = []
    for dev in data.get("blockdevices", []):
        if dev.get("type") != "disk":
            continue
        path = "/dev/" + dev["name"]
        if os.path.realpath(path) == os.path.realpath(root) if root else False:
            continue
        tran = (dev.get("tran") or "").lower()
        removable = str(dev.get("rm") or "0") in ("1", "True", "true")
        if not removable and tran != "usb":
            continue
        devices.append(
            {
                "device": path,
                "size_bytes": int(dev.get("size") or 0),
                "size": _human_size(int(dev.get("size") or 0)),
                "model": (dev.get("model") or "").strip() or "unknown",
                "tran": tran or "unknown",
            }
        )
    return devices


def _human_size(n: int) -> str:
    if n >= 10**9:
        return "%.1f GB" % (n / 1e9)
    if n >= 10**6:
        return "%.1f MB" % (n / 1e6)
    return "%d B" % n


def find_payload_mount() -> str:
    try:
        out = subprocess.check_output(
            ["findmnt", "-n", "-o", "TARGET", "-S", "LABEL=PITHOS-PAYLOAD"],
            text=True,
        ).strip()
        if out:
            return out.splitlines()[0]
    except Exception:
        pass
    return ""


def state_path(mount: str) -> Path:
    return Path(mount) / ".pithos-usb" / "state.json"


def load_state(mount: str) -> dict:
    path = state_path(mount)
    if path.is_file():
        try:
            return json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def save_state(mount: str, **updates) -> None:
    path = state_path(mount)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = load_state(mount)
    data.update(updates)
    data["schema"] = "pithos-usb-state/1"
    data["updated_utc"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def job_dir(mount: str) -> Path:
    path = Path(mount) / ".pithos-usb" / "jobs"
    path.mkdir(parents=True, exist_ok=True)
    return path


def job_running(mount: str, name: str) -> bool:
    pid_file = job_dir(mount) / (name + ".pid")
    if not pid_file.is_file():
        return False
    try:
        pid = int(pid_file.read_text(encoding="utf-8").strip())
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def start_detached(mount: str, name: str, cmd: list[str]) -> int:
    jobs = job_dir(mount)
    log = jobs / (name + ".log")
    pid_file = jobs / (name + ".pid")
    status_file = jobs / (name + ".status")
    if job_running(mount, name):
        return EXIT_BUSY
    wrapper = (
        "import os, subprocess, sys\n"
        "log, status, cmd = sys.argv[1], sys.argv[2], sys.argv[3:]\n"
        "with open(log, 'a', encoding='utf-8') as fh:\n"
        "    rc = subprocess.call(cmd, stdout=fh, stderr=subprocess.STDOUT)\n"
        "open(status, 'w', encoding='utf-8').write(str(rc) + '\\n')\n"
        "sys.exit(rc)\n"
    )
    proc = subprocess.Popen(
        [sys.executable, "-c", wrapper, str(log), str(status_file), *cmd],
        start_new_session=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    pid_file.write_text(str(proc.pid) + "\n", encoding="utf-8")
    return EXIT_OK


def detect_progress(mount: str) -> dict:
    st = load_state(mount) if mount else {}
    image = Path(mount) / "image" if mount else None
    cache = Path(mount) / "cache" if mount else None
    done = {
        "check": False,
        "devices": bool(st.get("device")),
        "prepare": bool(mount),
        "budget": bool(st.get("tier")),
        "pin": st.get("pin") in ("done", "pending"),
        "fetch": st.get("fetch") == "done" or (cache and cache.joinpath("models").is_dir() and any(cache.joinpath("models").iterdir()) if cache and cache.joinpath("models").is_dir() else False),
        "hermes": bool(mount and (Path(mount) / "hermes" / "PIN.json").is_file()),
        "wheelhouse": bool(mount and (Path(mount) / "wheelhouse" / "SHA256SUMS").is_file()),
        "docker": bool(mount and (Path(mount) / "nomad" / "images" / "SHA256SUMS").is_file()),
        "build": bool(image and (image / "manifest.json.sig").is_file()),
        "verify": st.get("verify") == "done",
    }
    return done


def first_unfinished(mount: str) -> str:
    done = detect_progress(mount)
    for _, key, _ in TUI_STEPS:
        if key == "done":
            return "done"
        if not done.get(key):
            return key
    return "done"


def cmd_check(args):
    proc = run_cmd(["bash", str(tools() / "pithos-offline-prereqs.sh"), "--mode", "all"])
    ok = proc.returncode == 0
    return result(
        "check",
        ok,
        proc.stdout + proc.stderr,
        "pithos usb check",
        "pithos usb devices --json",
        EXIT_OK if ok else EXIT_USAGE,
        output=proc.stdout,
        status="done" if ok else "failed",
    )


def cmd_devices(args):
    devices = list_devices()
    lines = ["Removable disks (system disk hidden):"]
    if not devices:
        lines.append("  (none found)")
    for d in devices:
        lines.append("  %s  %s  %s  %s" % (d["device"], d["size"], d["model"], d["tran"]))
    lines.append("Never auto-picks a disk. Pass --device /dev/sdX after the human confirms.")
    return result(
        "devices",
        True,
        "\n".join(lines),
        "pithos usb devices",
        "pithos usb prepare --device /dev/sdX --yes",
        devices=devices,
        output="\n".join(lines),
    )


def cmd_prepare(args):
    if not args.device and not args.image_file:
        return result(
            "prepare",
            False,
            "prepare requires an explicit --device (or --image-file for CI). Disks are never auto-picked.",
            "pithos usb prepare --device /dev/sdX --yes",
            "pithos usb devices --json",
            EXIT_REFUSED,
            status="failed",
        )
    if args.device and not args.yes and not args.dry_run:
        return result(
            "prepare",
            False,
            "refusing to prepare %s without --yes" % args.device,
            "pithos usb prepare --device %s --yes" % args.device,
            "pithos usb devices --json",
            EXIT_REFUSED,
        )
    cmd = ["bash", str(tools() / "pithos-usb-prepare.sh")]
    if args.device:
        cmd += ["--device", args.device]
    if args.image_file:
        cmd += ["--image-file", args.image_file]
        if args.image_size_mb:
            cmd += ["--image-size-mb", str(args.image_size_mb)]
    if args.mountpoint:
        cmd += ["--mountpoint", args.mountpoint]
    if args.yes:
        cmd.append("--yes")
    if args.wipe:
        cmd.append("--wipe")
    if args.dry_run:
        cmd.append("--dry-run")
    proc = run_cmd(cmd)
    ok = proc.returncode == 0
    mount = args.mountpoint or find_payload_mount()
    if ok and mount:
        save_state(mount, prepare="done", device=args.device or args.image_file)
    return result(
        "prepare",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb prepare --device %s --yes" % (args.device or "/dev/sdX"),
        "pithos usb budget --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
        mountpoint=mount,
    )


def cmd_budget(args):
    proc = run_cmd(["bash", str(tools() / "pithos-offline-fetch.sh"), "--budget"])
    mount = args.target_usb or find_payload_mount()
    extra = ""
    if mount and os.path.isdir(mount):
        free = shutil.disk_usage(mount).free
        extra = "\nStick free space: %s (%d bytes)\nTier: %s" % (_human_size(free), free, args.tier)
        if not args.dry_run:
            save_state(mount, tier=args.tier, budget="done")
    ok = proc.returncode == 0
    return result(
        "budget",
        ok,
        (proc.stdout + extra).strip(),
        "pithos usb budget --tier %s" % args.tier,
        "pithos usb pin --json",
        EXIT_OK if ok else EXIT_USAGE,
        output=proc.stdout + extra,
        free_bytes=shutil.disk_usage(mount).free if mount and os.path.isdir(mount) else None,
        tier=args.tier,
    )


def cmd_pin(args):
    mount = args.target_usb or find_payload_mount()
    pending = []
    cmds = []
    if args.iso:
        cmd = ["bash", str(tools() / "pithos-offline-pin.sh"), "--iso", args.iso]
        if mount:
            cmd += ["--target-usb", mount]
        cmds.append(cmd)
    else:
        pending.append("iso")
    if args.model_file:
        cmd = [
            "bash",
            str(tools() / "pithos-offline-pin.sh"),
            "--model",
            "baseline_llm_abliterated_9b",
            "--file",
            args.model_file,
        ]
        if mount:
            cmd += ["--target-usb", mount]
        cmds.append(cmd)
    else:
        pending.append("baseline_llm_abliterated_9b")
    output = []
    for cmd in cmds:
        proc = run_cmd(cmd)
        output.append(proc.stdout + proc.stderr)
        if proc.returncode != 0:
            return result(
                "pin",
                False,
                "\n".join(output),
                "pithos usb pin --iso <iso> --model-file <gguf>",
                "pithos usb pin --json",
                proc.returncode,
                output="\n".join(output),
            )
    status = "pending" if pending else "done"
    if mount:
        save_state(mount, pin=status, pin_pending=pending)
    msg = "pinned" if not pending else "pending pin: " + ", ".join(pending)
    return result(
        "pin",
        True,
        msg + ("\n" + "\n".join(output) if output else ""),
        "pithos usb pin --iso <path> --model-file <gguf>",
        "pithos usb fetch --json",
        EXIT_PENDING if pending else EXIT_OK,
        status=status,
        pending=pending,
        output="\n".join(output),
    )


def cmd_fetch(args):
    mount = args.target_usb or find_payload_mount()
    cmd = ["bash", str(tools() / "pithos-offline-fetch.sh")]
    if args.host_cache:
        cmd += ["--host-cache", "--cache-dir", args.cache_dir or ""]
    elif mount:
        cmd += ["--target-usb", mount]
    else:
        return result(
            "fetch",
            False,
            "no mounted PITHOS-PAYLOAD; prepare the stick first",
            "pithos usb prepare --device /dev/sdX --yes",
            "pithos usb fetch --json",
            EXIT_REFUSED,
        )
    if args.tier == "full":
        cmd.append("--include-14b-video")
    if args.skip_repos:
        cmd.append("--skip-repos")
    if args.dry_run:
        cmd.append("--dry-run")
    if args.iso_url:
        cmd += ["--iso-url", args.iso_url]
    if args.iso_sha256:
        cmd += ["--iso-sha256", args.iso_sha256]
    if args.detach and mount:
        rc = start_detached(mount, "fetch", cmd)
        if rc == EXIT_BUSY:
            return result("fetch", False, "fetch already running", "pithos usb status --json", "pithos usb status --json", EXIT_BUSY, status="running")
        return result("fetch", True, "fetch started in the background", "pithos usb fetch", "pithos usb status --json", status="running")
    proc = run_cmd(cmd, capture=True)
    ok = proc.returncode == 0
    if ok and mount:
        save_state(mount, fetch="done")
    return result(
        "fetch",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb fetch",
        "pithos usb hermes --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_hermes(args):
    mount = args.target_usb or find_payload_mount()
    if not mount:
        return result("hermes", False, "no mounted PITHOS-PAYLOAD", "pithos usb prepare --device /dev/sdX --yes", "pithos usb hermes --json", EXIT_REFUSED)
    cmd = ["bash", str(tools() / "pithos-offline-hermes.sh"), "--target-usb", mount]
    if args.dry_run:
        cmd.append("--dry-run")
    proc = run_cmd(cmd, capture=True)
    ok = proc.returncode == 0
    return result(
        "hermes",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb hermes",
        "pithos usb wheelhouse --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_wheelhouse(args):
    mount = args.target_usb or find_payload_mount()
    if not mount:
        return result("wheelhouse", False, "no mounted PITHOS-PAYLOAD", "pithos usb prepare --device /dev/sdX --yes", "pithos usb wheelhouse --json", EXIT_REFUSED)
    cmd = ["bash", str(tools() / "pithos-offline-wheelhouse.sh"), "--target-usb", mount]
    if args.dry_run:
        cmd.append("--dry-run")
    proc = run_cmd(cmd, capture=True)
    ok = proc.returncode == 0
    return result(
        "wheelhouse",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb wheelhouse",
        "pithos usb docker --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_docker(args):
    mount = args.target_usb or find_payload_mount()
    if not mount:
        return result("docker", False, "no mounted PITHOS-PAYLOAD", "pithos usb prepare --device /dev/sdX --yes", "pithos usb docker --json", EXIT_REFUSED)
    cmd = ["bash", str(tools() / "pithos-offline-docker.sh"), "--target-usb", mount]
    if args.dry_run:
        cmd.append("--dry-run")
    proc = run_cmd(cmd, capture=True)
    ok = proc.returncode == 0
    return result(
        "docker",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb docker",
        "pithos usb build --sign-key <key> --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_build(args):
    mount = args.target_usb or find_payload_mount()
    cmd = ["bash", str(tools() / "pithos-offline-build.sh")]
    if args.host_cache:
        cmd += ["--host-cache", "--out-dir", args.out_dir or ""]
        if args.from_local:
            cmd += ["--from-local", args.from_local]
    elif mount:
        cmd += ["--target-usb", mount]
    else:
        return result("build", False, "no mounted PITHOS-PAYLOAD", "pithos usb prepare --device /dev/sdX --yes", "pithos usb build --json", EXIT_REFUSED)
    if args.skip_models:
        cmd.append("--skip-models")
    if args.sign_key:
        cmd += ["--sign-key", args.sign_key]
    elif args.generate_key:
        key = Path(args.generate_key)
        if mount and str(key.resolve()).startswith(str(Path(mount).resolve())):
            return result("build", False, "signing key must not be saved on the stick", "pithos usb build --generate-key /home/<user>/.ssh/pithos-signing", "pithos usb build --json", EXIT_REFUSED)
        key.parent.mkdir(parents=True, exist_ok=True)
        if not key.is_file():
            subprocess.check_call(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "pithos-usb", "-f", str(key)])
        cmd += ["--sign-key", str(key)]
    else:
        return result("build", False, "pass --sign-key or --generate-key (never stored on the stick)", "pithos usb build --sign-key /home/<user>/.ssh/pithos-signing", "pithos usb build --json", EXIT_USAGE)
    if args.dry_run:
        cmd.append("--dry-run")
    if args.detach and mount:
        rc = start_detached(mount, "build", cmd)
        if rc == EXIT_BUSY:
            return result("build", False, "build already running", "pithos usb status --json", "pithos usb status --json", EXIT_BUSY, status="running")
        return result("build", True, "build started in the background", "pithos usb build --sign-key <key>", "pithos usb status --json", status="running")
    proc = run_cmd(cmd)
    ok = proc.returncode == 0
    if ok and mount and not args.dry_run:
        save_state(mount, build="done")
        flash = ["bash", str(tools() / "pithos-usb-flash.sh"), "--target-usb", mount, "--pubkey", (args.sign_key or args.generate_key) + ".pub", "--yes"]
        if args.dry_run:
            flash.append("--dry-run")
        # ISO write is best-effort if an ISO is present.
        iso_dir = Path(mount) / "cache" / "iso"
        if iso_dir.is_dir() and any(iso_dir.iterdir()):
            fproc = run_cmd(flash)
            if fproc.returncode != 0:
                return result("build", False, (proc.stdout + fproc.stdout + fproc.stderr).strip(), "pithos usb build --sign-key <key>", "pithos usb verify --json", fproc.returncode, output=proc.stdout + fproc.stdout)
    return result(
        "build",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb build --sign-key <key>",
        "pithos usb verify --pubkey <key.pub> --json",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_verify(args):
    mount = args.target_usb or find_payload_mount()
    pubkey = args.pubkey
    if not pubkey:
        return result("verify", False, "--pubkey is required", "pithos usb verify --pubkey <key.pub>", "pithos usb verify --json", EXIT_USAGE)
    cmd = ["bash", str(tools() / "pithos-offline-verify.sh"), "--pubkey", pubkey]
    if args.image_dir:
        cmd += ["--image-dir", args.image_dir]
    elif mount:
        cmd += ["--target-usb", mount]
    else:
        return result("verify", False, "no payload to verify", "pithos usb verify --pubkey <key.pub>", "pithos usb status --json", EXIT_REFUSED)
    proc = run_cmd(cmd)
    ok = proc.returncode == 0
    if ok and mount:
        save_state(mount, verify="done")
    return result(
        "verify",
        ok,
        (proc.stdout + proc.stderr).strip(),
        "pithos usb verify --pubkey %s" % pubkey,
        "Boot the BC-250 from the USB and run pithos-offline-bootstrap.sh from the payload.",
        proc.returncode if not ok else EXIT_OK,
        output=proc.stdout,
    )


def cmd_status(args):
    mount = args.target_usb or find_payload_mount()
    done = detect_progress(mount)
    nxt = first_unfinished(mount)
    running = []
    if mount:
        for name in ("fetch", "build"):
            if job_running(mount, name):
                running.append(name)
    lines = ["mountpoint: %s" % (mount or "(none)")]
    for num, key, title in TUI_STEPS:
        if key == "done":
            continue
        mark = "done" if done.get(key) else "pending"
        if key in running:
            mark = "running"
        lines.append("  %d %-8s %s" % (num, mark, title))
    next_cmd = "pithos usb" if nxt == "done" else "pithos usb %s --json" % nxt
    return result(
        "status",
        True,
        "\n".join(lines),
        "pithos usb status",
        next_cmd,
        status="running" if running else ("done" if nxt == "done" else "pending"),
        mountpoint=mount,
        steps=done,
        next_step=nxt,
        running=running,
        output="\n".join(lines),
        exit_code=EXIT_OK,
    )


def draw_tui(stdscr):
    curses.curs_set(0)
    stdscr.nodelay(False)
    selected_device = ""
    mount = find_payload_mount()
    message = "Humans: follow the highlighted step. Agents: pithos usb status --json"
    while True:
        mount = find_payload_mount() or mount
        done = detect_progress(mount)
        current = first_unfinished(mount)
        stdscr.erase()
        stdscr.addstr(0, 0, "Pithos offline USB installer", curses.A_BOLD)
        stdscr.addstr(1, 0, "Direct-to-stick downloads. System disk is never used for models.")
        row = 3
        for num, key, title in TUI_STEPS:
            if key == "done":
                mark = "done" if current == "done" else "pending"
            elif mount and job_running(mount, key):
                mark = "running"
            elif done.get(key):
                mark = "done"
            elif key == current:
                mark = "pending"
            else:
                mark = "pending"
            attr = curses.A_REVERSE if key == current else curses.A_NORMAL
            stdscr.addstr(row, 0, "  %d  [%-7s]  %s" % (num, mark, title), attr)
            row += 1
        row += 1
        stdscr.addstr(row, 0, "Stick: %s" % (mount or "(not prepared)"))
        row += 1
        stdscr.addstr(row, 0, "Device: %s" % (selected_device or "(none selected)"))
        row += 2
        stdscr.addstr(row, 0, message[: max(1, curses.COLS - 1)])
        row += 2
        stdscr.addstr(row, 0, "Enter=run step  d=devices  q=quit")
        stdscr.refresh()
        ch = stdscr.getch()
        if ch in (ord("q"), 27):
            return EXIT_OK
        if ch == ord("d"):
            devices = list_devices()
            message = " | ".join("%s %s %s" % (d["device"], d["size"], d["model"]) for d in devices) or "no removable disks"
            continue
        if ch in (curses.KEY_ENTER, 10, 13):
            ns = argparse.Namespace(
                device=selected_device,
                image_file=None,
                image_size_mb=None,
                mountpoint=None,
                yes=False,
                wipe=False,
                dry_run=False,
                json=False,
                target_usb=mount or None,
                tier="bc250",
                iso=None,
                model_file=None,
                host_cache=False,
                cache_dir=None,
                skip_repos=False,
                iso_url=None,
                iso_sha256=None,
                detach=True,
                sign_key=None,
                generate_key=None,
                skip_models=False,
                from_local=None,
                out_dir=None,
                pubkey=None,
                image_dir=None,
            )
            if current == "check":
                payload = cmd_check(ns)
                message = payload["message"].splitlines()[-1] if payload["message"] else payload["status"]
            elif current == "devices":
                curses.echo()
                stdscr.addstr(row + 1, 0, "Type the device path to confirm (example /dev/sdX): ")
                typed = stdscr.getstr(row + 1, 52, 32).decode("utf-8", "replace").strip()
                curses.noecho()
                devices = {d["device"] for d in list_devices()}
                if typed in devices:
                    selected_device = typed
                    if mount:
                        save_state(mount, device=typed)
                    message = "selected %s" % typed
                else:
                    message = "device not in the removable list; nothing selected"
            elif current == "prepare":
                if not selected_device:
                    message = "pick a device first (step 2); disks are never auto-picked"
                    continue
                curses.echo()
                stdscr.addstr(row + 1, 0, "Type ERASE %s to prepare: " % selected_device)
                typed = stdscr.getstr(row + 1, 28, 40).decode("utf-8", "replace").strip()
                curses.noecho()
                if typed != "ERASE %s" % selected_device:
                    message = "prepare cancelled"
                    continue
                ns.device = selected_device
                ns.yes = True
                payload = cmd_prepare(ns)
                mount = payload.get("mountpoint") or find_payload_mount()
                message = payload["message"].splitlines()[-1]
            elif current == "budget":
                payload = cmd_budget(ns)
                message = "budget recorded for tier bc250"
            elif current == "pin":
                curses.echo()
                stdscr.addstr(row + 1, 0, "ISO path (empty to skip): ")
                iso = stdscr.getstr(row + 1, 26, 80).decode("utf-8", "replace").strip()
                stdscr.addstr(row + 2, 0, "9B GGUF path (empty to skip): ")
                gguf = stdscr.getstr(row + 2, 31, 80).decode("utf-8", "replace").strip()
                curses.noecho()
                ns.iso = iso or None
                ns.model_file = gguf or None
                payload = cmd_pin(ns)
                message = payload["message"].splitlines()[0]
            elif current == "fetch":
                payload = cmd_fetch(ns)
                message = payload["message"].splitlines()[0]
            elif current == "hermes":
                payload = cmd_hermes(ns)
                message = payload["message"].splitlines()[0]
            elif current == "wheelhouse":
                payload = cmd_wheelhouse(ns)
                message = payload["message"].splitlines()[0]
            elif current == "docker":
                payload = cmd_docker(ns)
                message = payload["message"].splitlines()[0]
            elif current == "build":
                curses.echo()
                stdscr.addstr(row + 1, 0, "Signing key path (not on the stick): ")
                key = stdscr.getstr(row + 1, 38, 80).decode("utf-8", "replace").strip()
                curses.noecho()
                if not key:
                    message = "signing key path required; keep the private key off the stick"
                    continue
                ns.sign_key = key if Path(key).is_file() else None
                ns.generate_key = None if ns.sign_key else key
                ns.skip_models = True
                ns.detach = True
                payload = cmd_build(ns)
                message = payload["message"].splitlines()[0]
            elif current == "verify":
                curses.echo()
                stdscr.addstr(row + 1, 0, "Public key path: ")
                pub = stdscr.getstr(row + 1, 17, 80).decode("utf-8", "replace").strip()
                curses.noecho()
                ns.pubkey = pub
                ns.detach = False
                payload = cmd_verify(ns)
                message = payload["message"].splitlines()[-1]
            elif current == "done":
                message = "Boot the BC-250 from the USB. Mount PITHOS-PAYLOAD and run image/pithos-offline-bootstrap.sh"
            else:
                message = "unknown step"


def run_tui():
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        print("pithos usb: no TTY; use a step command, for example: pithos usb status --json", file=sys.stderr)
        return EXIT_USAGE
    return curses.wrapper(draw_tui)


def build_parser():
    p = argparse.ArgumentParser(prog="pithos usb", description="Offline USB installer (TUI default)")
    p.add_argument("step", nargs="?", choices=STEPS, help="Non-interactive step")
    p.add_argument("--json", action="store_true")
    p.add_argument("--device")
    p.add_argument("--image-file")
    p.add_argument("--image-size-mb", type=int)
    p.add_argument("--mountpoint")
    p.add_argument("--yes", action="store_true")
    p.add_argument("--wipe", action="store_true")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--target-usb")
    p.add_argument("--tier", default="bc250", choices=["bc250", "full"])
    p.add_argument("--iso")
    p.add_argument("--model-file")
    p.add_argument("--host-cache", action="store_true")
    p.add_argument("--cache-dir")
    p.add_argument("--skip-repos", action="store_true")
    p.add_argument("--iso-url")
    p.add_argument("--iso-sha256")
    p.add_argument("--detach", action="store_true")
    p.add_argument("--sign-key")
    p.add_argument("--generate-key")
    p.add_argument("--skip-models", action="store_true")
    p.add_argument("--from-local")
    p.add_argument("--out-dir")
    p.add_argument("--pubkey")
    p.add_argument("--image-dir")
    return p


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    parser = build_parser()
    args = parser.parse_args(argv)
    if not args.step:
        if args.json:
            return emit(cmd_status(args), True)
        return run_tui()
    handlers = {
        "check": cmd_check,
        "devices": cmd_devices,
        "prepare": cmd_prepare,
        "budget": cmd_budget,
        "pin": cmd_pin,
        "fetch": cmd_fetch,
        "hermes": cmd_hermes,
        "wheelhouse": cmd_wheelhouse,
        "docker": cmd_docker,
        "build": cmd_build,
        "verify": cmd_verify,
        "status": cmd_status,
    }
    payload = handlers[args.step](args)
    if args.step == "status" and payload.get("exit_code") is not None:
        payload["exit"] = payload["exit_code"]
    return emit(payload, args.json)


if __name__ == "__main__":
    sys.exit(main())
