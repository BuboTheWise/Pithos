#!/usr/bin/env python3
"""Pithos I1 — `pithos toggle` (CLI-SPEC §4).

Toggle between headless (server) and GUI (desktop) modes on a Pithos box:

  pithos toggle              flip to the other mode (root)
  pithos toggle headless     stop the desktop, free maximum memory (root)
  pithos toggle gui          start the desktop (root)
  pithos toggle status       print current mode, loaded models, free memory

Mode options:
  --persist                 also run `systemctl set-default` for the new mode
  --dry-run                 print the steps that would be applied; change nothing
  --user USER               target desktop user (default: $PITHOS_USER > $SUDO_USER)
  --no-hermes               skip the Hermes model.default switch
  --keep-nomad              headless: keep the N.O.M.A.D. stack running (WARN)
  --server-model MODEL      server model to warm (default: $PITHOS_SERVER_MODEL)

Headless order (CLI-SPEC §4): unload loaded models (nomic-embed-text first) →
`systemctl isolate multi-user.target` → warm the server model ($PITHOS_SERVER_MODEL,
else $PITHOS_MODEL) → stop N.O.M.A.D. (docker compose + runtime containers; only
when a server model is set) → switch Hermes model.default to the server model
(previous value backed up to state) → optional `systemctl set-default` → save state.

GUI order: unload the server model (never loaded in GUI mode) → restore the
Hermes default from state → warm $PITHOS_MODEL → `systemctl isolate
graphical.target` → restart N.O.M.A.D. if a headless toggle stopped it →
optional `systemctl set-default` → save state.

Exit codes (CLI-SPEC §2): 0 success · 1 failure (clean one-line message, no
traceback) · 4 lock held by another pithos. Only the apply paths require root;
`--dry-run` and `status` are read-only.

State: $PITHOS_STATE_DIR > /var/lib/pithos (when present/writable) >
~/.local/state/pithos. Resolved lazily and silently — no import-time side
effects, no fallback banners.

Lock: exclusive flock on $PITHOS_LOCK_FILE (default /run/pithos.lock); a second
pithos while it is held exits 4.

Test hooks (env, used by tests/*.bats and the CI dry-run job):
  PITHOS_STATE_DIR / PITHOS_LOCK_FILE / PITHOS_HERMES_CONFIG /
  PITHOS_NOMAD_COMPOSE / PITHOS_NOMAD_CONTAINERS — redirect external targets
  PITHOS_ALLOW_UNPRIVILEGED=1 — skip the root check (PATH-fake runs)
"""

from __future__ import annotations

import argparse
import fcntl
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from typing import NoReturn

EXIT_SUCCESS = 0
EXIT_FAILURE = 1
EXIT_LOCKED = 4

HEADED_TARGET = "multi-user.target"
GUI_TARGET = "graphical.target"
NOMAD_PROJECT = "project-nomad"
NOMAD_COMPOSE_FILE = "/opt/project-nomad/compose.yml"
NOMAD_CONTAINERS = ("nomad_admin", "nomad_mysql", "nomad_redis")
EMBED_MODEL = "nomic-embed-text"
WARM_CONTEXT = "4096"
WARM_PROMPT = "Reply with exactly: pithos-warm"

_state_dir_cache: str | None = None


class ToggleError(Exception):
    """A clean one-line toggle failure (exit 1, no traceback)."""


class LockHeldError(ToggleError):
    """Another pithos holds the lock (exit 4)."""


def _env(name: str) -> str | None:
    val = os.environ.get(name)
    return val if val not in (None, "") else None


def resolve_state_dir() -> str:
    """$PITHOS_STATE_DIR > /var/lib/pithos (when present) > ~/.local/state/pithos.

    Chosen silently and lazily — importing this module never touches the
    filesystem and never prints (QA defect 8: no import-time side effects).
    """
    env = _env("PITHOS_STATE_DIR")
    if env:
        return env
    primary = os.path.join(os.sep, "var", "lib", "pithos")
    if os.path.isdir(primary) or (
        os.geteuid() == 0
    ) or os.access(primary, os.W_OK | os.X_OK):
        return primary
    return os.path.join(os.path.expanduser("~"), ".local", "state", "pithos")


def state_dir() -> str:
    global _state_dir_cache
    if _state_dir_cache is None:
        _state_dir_cache = resolve_state_dir()
    return _state_dir_cache


def state_file() -> str:
    return os.path.join(state_dir(), "state.json")


def resolve_lock_file() -> str:
    return _env("PITHOS_LOCK_FILE") or os.path.join(os.sep, "run", "pithos.lock")


def resolve_user(cli_user: str | None) -> str | None:
    """Target desktop user: --user > $PITHOS_USER > $SUDO_USER (spec)."""
    return cli_user or _env("PITHOS_USER") or _env("SUDO_USER")


def resolve_home(user: str) -> str:
    """Home dir for `user` via `getent passwd`, with a /home/<user> fallback."""
    try:
        proc = subprocess.run(
            ["getent", "passwd", user], text=True, capture_output=True, timeout=5
        )
        if proc.returncode == 0 and proc.stdout.strip():
            fields = proc.stdout.strip().split(":")
            if len(fields) >= 6 and fields[5]:
                return fields[5]
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.join(os.sep, "home", user)


def read_state() -> dict:
    try:
        with open(state_file(), "r", encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write_state(patch: dict) -> None:
    d = state_dir()
    os.makedirs(d, exist_ok=True)
    state = read_state()
    state.update(patch)
    state["last_toggle"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    with open(state_file(), "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=2, sort_keys=True)
        fh.write("\n")


def acquire_lock() -> int:
    """Take an exclusive flock; another holder → LockHeldError (exit 4)."""
    path = resolve_lock_file()
    try:
        fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o644)
    except OSError as exc:
        raise ToggleError(
            f"cannot acquire lock at {path} ({exc}) — run with sudo"
        ) from exc
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError as exc:
        os.close(fd)
        raise LockHeldError(f"another pithos holds the lock ({path})") from exc
    return fd


def release_lock(fd: int) -> None:
    try:
        fcntl.flock(fd, fcntl.LOCK_UN)
    except OSError:
        pass
    try:
        os.close(fd)
    except OSError:
        pass


def _run(cmd: list[str]) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(cmd, text=True, capture_output=True, timeout=900)
    except FileNotFoundError as exc:
        raise ToggleError(f"command not found: {cmd[0]}") from exc
    except OSError as exc:
        raise ToggleError(f"failed to run {cmd[0]}: {exc}") from exc


def _run_ok(cmd: list[str], note: str) -> str:
    proc = _run(cmd)
    if proc.returncode != 0:
        tail = (proc.stderr or proc.stdout or "").strip().splitlines()
        detail = f" — {tail[-1]}" if tail else ""
        raise ToggleError(f"{note} failed (rc={proc.returncode}){detail}")
    return proc.stdout


def loaded_models() -> list[str]:
    """Models reported by `ollama ps` (read-only; [] when ollama is absent)."""
    try:
        out = _run_ok(["ollama", "ps"], "`ollama ps`")
    except ToggleError:
        return []
    models = []
    for line in out.splitlines()[1:]:
        parts = line.split()
        if parts:
            models.append(parts[0])
    return models


def stop_model(model: str) -> None:
    _run_ok(["ollama", "stop", model], f"unload {model}")


def warm_model(model: str) -> None:
    _run_ok(
        ["ollama", "run", "-c", WARM_CONTEXT, model, WARM_PROMPT],
        f"warm {model}",
    )


def nomad_compose_cmd(verb: str) -> list[str]:
    compose_file = _env("PITHOS_NOMAD_COMPOSE") or NOMAD_COMPOSE_FILE
    return [
        "docker", "compose",
        "-p", NOMAD_PROJECT,
        "-f", compose_file,
        verb,
    ]


def nomad_containers() -> list[str]:
    env = _env("PITHOS_NOMAD_CONTAINERS")
    return env.split() if env else list(NOMAD_CONTAINERS)


def nomad_stop() -> None:
    _run_ok(nomad_compose_cmd("stop"), "stop N.O.M.A.D. stack")
    for container in nomad_containers():
        _run_ok(["docker", "stop", container], f"stop {container}")


def nomad_start() -> None:
    _run_ok(nomad_compose_cmd("start"), "start N.O.M.A.D. stack")
    for container in nomad_containers():
        _run_ok(["docker", "start", container], f"start {container}")


def isolate(target: str) -> None:
    _run_ok(["systemctl", "isolate", target], f"systemctl isolate {target}")


def set_default(target: str) -> None:
    _run_ok(["systemctl", "set-default", target], f"systemctl set-default {target}")


def hermes_config_path(user: str) -> str:
    env = _env("PITHOS_HERMES_CONFIG")
    if env:
        return env
    return os.path.join(resolve_home(user), ".hermes", "config.yaml")


def _set_default_line(lines: list[str], value: str) -> tuple[list[str], str | None]:
    """Rewrite `default:` under the top-level `model:` block; return (lines, backup).

    Line-based (no PyYAML dependency). Returns backup=None when the block or
    key is absent — the file is then left untouched.
    """
    in_model = False
    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped == "model:":
            in_model = True
            continue
        if in_model:
            if line[:1].isspace() and stripped.startswith("default:"):
                rest = stripped.split(":", 1)[1].strip()
                backup = rest.strip("'\"") or None
                indent = line[: len(line) - len(line.lstrip())]
                lines[i] = f"{indent}default: {value}\n"
                return lines, backup
            if not line[:1].isspace() and stripped:
                in_model = False
    return lines, None


def hermes_switch_default(path: str, model: str) -> str | None:
    """Set Hermes model.default to `model`; return the previous value (or None)."""
    try:
        with open(path, "r", encoding="utf-8") as fh:
            lines = fh.readlines()
    except OSError:
        return None
    lines, backup = _set_default_line(lines, model)
    if backup is None:
        return None
    with open(path, "w", encoding="utf-8") as fh:
        fh.writelines(lines)
    return backup


def hermes_restore_default(path: str, value: str) -> bool:
    try:
        with open(path, "r", encoding="utf-8") as fh:
            lines = fh.readlines()
    except OSError:
        return False
    lines, _ = _set_default_line(lines, value)
    with open(path, "w", encoding="utf-8") as fh:
        fh.writelines(lines)
    return True


def free_memory_text() -> str:
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("MemAvailable:"):
                    kb = int(line.split()[1])
                    return f"{kb / 1024 / 1024:.1f} GiB"
    except (OSError, ValueError):
        pass
    return "unknown"


def step(dry: bool, desc: str, fn=None) -> None:
    """One toggle step: dry-run prints the would-apply line; real runs it."""
    if dry:
        print(f"  [dry-run] would {desc}")
    else:
        if fn is not None:
            fn()
        print(f"  ok: {desc}")


def ordered_for_headless(models: list[str], server_model: str | None) -> list[str]:
    """nomic-embed-text first (spec: unloaded before the N.O.M.A.D. stop)."""
    if EMBED_MODEL in models and server_model:
        return [EMBED_MODEL] + [m for m in models if m != EMBED_MODEL]
    return models


def headless_steps(ctx: dict) -> None:
    dry = ctx["dry_run"]
    print("pithos toggle headless (dry-run — nothing will be applied)" if dry else "pithos toggle headless")
    print(f"target user: {ctx['user'] or 'unknown (dry-run)'}")

    models = ordered_for_headless(loaded_models(), ctx["server_model"])
    if models:
        names = ", ".join(models)
        step(dry, f"unload loaded models: {names}",
             (lambda ms=models: [stop_model(m) for m in ms]) if not dry else None)
    else:
        step(dry, "unload loaded models: none reported", None)

    step(dry, f"stop the desktop: systemctl isolate {HEADED_TARGET}",
         (lambda: isolate(HEADED_TARGET)) if not dry else None)

    warm = ctx["server_model"] or ctx["chat_model"]
    if warm:
        step(dry, f"warm server model {warm} (ollama run -c {WARM_CONTEXT})",
             (lambda w=warm: warm_model(w)) if not dry else None)
    else:
        step(dry, "warm server model: skipped (set PITHOS_SERVER_MODEL or PITHOS_MODEL)", None)

    if ctx["server_model"]:
        if ctx["keep_nomad"]:
            step(dry, "keep N.O.M.A.D. running — WARN: a 35B-class server model may not fit "
                     "alongside it (REQ-NOM memory budget)", None)
            ctx["nomad_stopped"] = False
        else:
            step(dry, "stop N.O.M.A.D. stack: docker compose -p project-nomad stop + runtime containers",
                 (lambda: nomad_stop()) if not dry else None)
            ctx["nomad_stopped"] = True
    else:
        step(dry, "N.O.M.A.D. stack: unchanged (no server model set)", None)

    if ctx["no_hermes"]:
        step(dry, "Hermes model.default: skipped (--no-hermes)", None)
    elif ctx["server_model"]:
        if dry:
            step(dry, f"Hermes model.default: switch to {ctx['server_model']} "
                     "(previous value backed up to state)", None)
        else:
            backup = hermes_switch_default(hermes_config_path(ctx["user"]), ctx["server_model"])
            ctx["hermes_backup"] = backup
            note = f" (backup: {backup})" if backup else " (no previous default found — config absent or key missing)"
            print(f"  ok: Hermes model.default switched to {ctx['server_model']}{note}")
    else:
        step(dry, "Hermes model.default: unchanged (no server model set)", None)

    if ctx["persist"]:
        step(dry, f"persist boot default: systemctl set-default {HEADED_TARGET}",
             (lambda: set_default(HEADED_TARGET)) if not dry else None)

    if dry:
        step(dry, f"save state (mode=headless) to {state_file()}", None)
    else:
        write_state({
            "mode": "headless",
            "user": ctx["user"],
            "server_model": ctx["server_model"],
            "model": ctx["chat_model"],
            "nomad_stopped": ctx["nomad_stopped"],
            "hermes_default_backup": ctx["hermes_backup"],
        })
        print(f"  ok: state saved (mode=headless) to {state_file()}")


def gui_steps(ctx: dict) -> None:
    dry = ctx["dry_run"]
    print("pithos toggle gui (dry-run — nothing will be applied)" if dry else "pithos toggle gui")
    print(f"target user: {ctx['user'] or 'unknown (dry-run)'}")

    server = ctx["server_model"] or ctx["state"].get("server_model")
    loaded = loaded_models()
    if server and server in loaded:
        step(dry, f"unload server model {server} (never loaded in GUI mode)",
             (lambda s=server: stop_model(s)) if not dry else None)
    elif server:
        step(dry, f"unload server model {server}: not loaded", None)
    else:
        step(dry, "unload server model: none recorded", None)

    backup = ctx["state"].get("hermes_default_backup")
    if ctx["no_hermes"]:
        step(dry, "Hermes model.default: skipped (--no-hermes)", None)
    elif backup:
        if dry:
            step(dry, f"Hermes model.default: restore {backup}", None)
        else:
            path = hermes_config_path(ctx["user"])
            if hermes_restore_default(path, backup):
                print(f"  ok: Hermes model.default restored to {backup}")
            else:
                print(f"  ok: Hermes model.default restore skipped (config absent: {path})")
    else:
        step(dry, "Hermes model.default: unchanged (no backup in state)", None)

    chat = ctx["chat_model"] or ctx["state"].get("model")
    if chat:
        step(dry, f"warm chat model {chat} (ollama run -c {WARM_CONTEXT})",
             (lambda c=chat: warm_model(c)) if not dry else None)
    else:
        step(dry, "warm chat model: skipped (set PITHOS_MODEL)", None)

    step(dry, f"start the desktop: systemctl isolate {GUI_TARGET}",
         (lambda: isolate(GUI_TARGET)) if not dry else None)

    if ctx["state"].get("nomad_stopped"):
        step(dry, "restart N.O.M.A.D. stack: docker compose -p project-nomad start + runtime containers",
             (lambda: nomad_start()) if not dry else None)
        ctx["nomad_stopped"] = False
    else:
        step(dry, "N.O.M.A.D. stack: unchanged (not stopped by a previous headless toggle)", None)

    if ctx["persist"]:
        step(dry, f"persist boot default: systemctl set-default {GUI_TARGET}",
             (lambda: set_default(GUI_TARGET)) if not dry else None)

    if dry:
        step(dry, f"save state (mode=gui) to {state_file()}", None)
    else:
        write_state({
            "mode": "gui",
            "user": ctx["user"],
            "nomad_stopped": False,
            "hermes_default_backup": None,
        })
        print(f"  ok: state saved (mode=gui) to {state_file()}")


def flip_target(state: dict) -> str:
    """No-arg flip: headless → gui, else (gui/unknown) → headless."""
    return "headless" if state.get("mode") == "gui" else "gui"


def run_mode(mode: str, args: argparse.Namespace) -> int:
    user = resolve_user(getattr(args, "user", None))
    dry = bool(getattr(args, "dry_run", False))

    if not user:
        if dry:
            print("target user: unknown (set --user or PITHOS_USER)")
        else:
            raise ToggleError(
                f"pithos toggle {mode} needs a target desktop user — "
                "run under sudo (SUDO_USER) or pass --user / set PITHOS_USER"
            )

    if not dry and os.geteuid() != 0 and os.environ.get("PITHOS_ALLOW_UNPRIVILEGED") != "1":
        raise ToggleError(f"pithos toggle {mode} must be run as root (use: sudo pithos toggle {mode})")

    state = read_state()
    ctx = {
        "dry_run": dry,
        "user": user,
        "state": state,
        "persist": bool(getattr(args, "persist", False)),
        "keep_nomad": bool(getattr(args, "keep_nomad", False)),
        "no_hermes": bool(getattr(args, "no_hermes", False)),
        "server_model": (getattr(args, "server_model", None)
                         or os.environ.get("PITHOS_SERVER_MODEL") or None),
        "chat_model": (os.environ.get("PITHOS_MODEL")
                       or state.get("model") or None),
        "nomad_stopped": False,
        "hermes_backup": state.get("hermes_default_backup"),
    }

    lock_fd = acquire_lock()
    try:
        if mode == "headless":
            headless_steps(ctx)
        else:
            gui_steps(ctx)
    finally:
        release_lock(lock_fd)
    return EXIT_SUCCESS


def run_status(args: argparse.Namespace) -> int:
    state = read_state()
    mode = state.get("mode") or "unknown"
    models = loaded_models()
    data = {
        "mode": mode,
        "loaded_models": models,
        "free_memory": free_memory_text(),
        "state_file": state_file(),
    }
    if getattr(args, "json", False):
        print(json.dumps(data, indent=2))
    else:
        print(f"mode: {mode}")
        print(f"loaded models: {', '.join(models) if models else 'none'}")
        print(f"free memory: {data['free_memory']}")
        if mode == "unknown":
            print("no state recorded — run `pithos toggle headless` or `pithos toggle gui`")
    return EXIT_SUCCESS


class _ToggleParser(argparse.ArgumentParser):
    """Usage errors exit 1 on the pithos surface (CLI-SPEC §2) — not argparse's 2."""

    def error(self, message: str) -> NoReturn:
        self.print_usage(sys.stderr)
        print(f"pithos toggle: error: {message}", file=sys.stderr)
        sys.exit(EXIT_FAILURE)


def build_parser() -> argparse.ArgumentParser:
    parser = _ToggleParser(
        prog="pithos toggle",
        description="Toggle between headless (server) and GUI (desktop) mode. "
                    "No subcommand = flip to the other mode.",
    )
    sub = parser.add_subparsers(dest="mode", parser_class=_ToggleParser)
    sub.required = False

    headless = sub.add_parser("headless", help="stop the desktop, free maximum memory")
    headless.add_argument("--persist", action="store_true",
                          help=f"also run `systemctl set-default {HEADED_TARGET}`")
    headless.add_argument("--keep-nomad", action="store_true",
                          help="keep the N.O.M.A.D. stack running "
                               "(WARN: a 35B-class server model may not fit alongside it)")
    headless.add_argument("--server-model", metavar="MODEL",
                          help="server model to warm "
                               "(default: $PITHOS_SERVER_MODEL, else $PITHOS_MODEL)")
    headless.add_argument("--no-hermes", action="store_true",
                          help="skip the Hermes model.default switch")
    headless.add_argument("--user", metavar="USER",
                          help="target desktop user (default: $PITHOS_USER > $SUDO_USER)")
    headless.add_argument("--dry-run", action="store_true",
                          help="print the steps that would be applied; change nothing")

    gui = sub.add_parser("gui", help="start the desktop")
    gui.add_argument("--persist", action="store_true",
                     help=f"also run `systemctl set-default {GUI_TARGET}`")
    gui.add_argument("--no-hermes", action="store_true",
                     help="skip the Hermes model.default restore")
    gui.add_argument("--user", metavar="USER",
                     help="target desktop user (default: $PITHOS_USER > $SUDO_USER)")
    gui.add_argument("--dry-run", action="store_true",
                     help="print the steps that would be applied; change nothing")

    status = sub.add_parser("status",
                            help="print the current mode, loaded models, free memory")
    status.add_argument("--json", action="store_true",
                        help="machine-readable output")
    return parser


def main(argv: list[str] | None = None) -> int:
    if argv is None:
        argv = sys.argv[1:]
    parser = build_parser()
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:  # --help exits 0; overridden error() exits 1
        return int(exc.code) if exc.code is not None else EXIT_SUCCESS

    try:
        if getattr(args, "mode", None) == "status":
            return run_status(args)
        return run_mode(getattr(args, "mode", None) or flip_target(read_state()), args)
    except LockHeldError as exc:
        print(f"pithos toggle: {exc}", file=sys.stderr)
        return EXIT_LOCKED
    except ToggleError as exc:
        print(f"pithos toggle: {exc}", file=sys.stderr)
        return EXIT_FAILURE
    except Exception as exc:  # last resort: no traceback on the surface
        print(f"pithos toggle: unexpected error: {exc}", file=sys.stderr)
        return EXIT_FAILURE


if __name__ == "__main__":
    sys.exit(main())
