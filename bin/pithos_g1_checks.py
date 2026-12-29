#!/usr/bin/env python3
"""Pithos G1 — Hermes install/update as user (HER-1).

CLI-SPEC §2.5 phase 7 (Hermes):
    * when missing:  curl -fsSL <install-url> | bash -s -- --non-interactive
    * when present:  hermes update
    * work runs as the target user (PITHOS_USER, default $SUDO_USER) — never as root
    * --no-hermes skips the phase entirely (CLI-SPEC §1)

HER-1 (INSTALLER-REQUIREMENTS.md, verbatim):
    "hermes --version works for the user, and nothing is created under /root."

Modes (via `pithos g1`):
    --dry-run   OK/CHANGE/SKIP, no changes         exit 0 converged | 10 would-change
    --apply     install-or-update as the user, then re-assert HER-1   exit 0 | 4
    --check     assert HER-1                         exit 0 | 4

Environment (all optional; test hooks first, real defaults otherwise):
    PITHOS_HERMES        "no" -> phase skipped (mirrors --no-hermes)
    PITHOS_USER          target user (default: $SUDO_USER when euid 0, else current user)
    PITHOS_HOME          target user's home (default: looked up via passwd)
    PITHOS_ROOT          filesystem root prefix (default "/"); the HER-1 assertion
                         checks that nothing was created under "<PITHOS_ROOT>/root"
    PITHOS_HERMES_URL    install script URL (default: canonical Hermes install URL)
    PITHOS_HERMES_BIN    explicit hermes executable (presence + check target)
    PITHOS_HERMES_RUNNER argv prefix to run commands as the target user
                         ("" = direct exec; default: "runuser -u <user> --" when euid 0)
"""

import os
import pwd
import shlex
import subprocess

HERMES_INSTALL_URL = "https://hermes-agent.nousresearch.com/install.sh"
HERMES_STATE_DIRNAME = ".hermes"

STATE_OK = 0
STATE_FAIL = 4
DRY_RUN_WOULD_CHANGE = 10


def scope_from_args(args):
    """Map CLI flags onto the env contract so every entry point sees one scope."""
    if getattr(args, "no_hermes", False):
        os.environ["PITHOS_HERMES"] = "no"
    user = getattr(args, "user", None)
    if user:
        os.environ["PITHOS_USER"] = user


def _skip():
    return os.environ.get("PITHOS_HERMES", "yes").strip().lower() in ("no", "0", "false")


def _target_user():
    user = os.environ.get("PITHOS_USER")
    if user:
        return user
    if os.geteuid() == 0 and os.environ.get("SUDO_USER"):
        return os.environ["SUDO_USER"]
    return pwd.getpwuid(os.getuid()).pw_name


def _target_home(user):
    home = os.environ.get("PITHOS_HOME")
    if home:
        return home
    try:
        return pwd.getpwnam(user).pw_dir
    except KeyError:
        return None


def _runner_prefix(user):
    override = os.environ.get("PITHOS_HERMES_RUNNER")
    if override is not None:
        return shlex.split(override)
    if os.geteuid() == 0:
        return ["runuser", "-u", user, "--"]
    return []


def _run_as_user(user, shell_cmd, home):
    """Run a shell command with the target user's HOME and a PATH that
    prefers the target user's ~/.local/bin (where install.sh places hermes)."""
    argv = _runner_prefix(user) + ["bash", "-c", shell_cmd]
    env = dict(os.environ, HOME=home)
    local_bin = os.path.join(home, ".local", "bin")
    env["PATH"] = local_bin + os.pathsep + env.get("PATH", os.defpath)
    proc = subprocess.run(argv, capture_output=True, text=True, env=env)
    return proc.returncode, (proc.stdout or "") + (proc.stderr or "")


def _find_hermes(user, home):
    explicit = os.environ.get("PITHOS_HERMES_BIN")
    if explicit:
        return os.path.realpath(explicit) if os.path.exists(explicit) else None
    rc, out = _run_as_user(user, "command -v hermes", home)
    if rc == 0:
        lines = [line.strip() for line in out.splitlines() if line.strip()]
        if lines:
            return os.path.realpath(lines[0])
    return None


def _root_prefix():
    root = os.environ.get("PITHOS_ROOT", "/").strip().rstrip("/")
    if not root:
        root = "/"
    return os.path.join(root, "root")


def run_g1_check(args=None):
    """Assert HER-1: hermes --version works for the user, and nothing is
    created under /root (CLI-SPEC §1: nothing the user owns may land there)."""
    scope_from_args(args)
    if _skip():
        print("SKIP hermes: --no-hermes (phase skipped)")
        return STATE_OK

    user = _target_user()
    home = _target_home(user)
    if home is None:
        print(f"FAIL hermes: unknown user '{user}' (no passwd entry)")
        return STATE_FAIL
    failures = 0

    hermes_path = _find_hermes(user, home)
    if hermes_path is None:
        print(f"FAIL hermes --version: hermes not found for user '{user}'")
        failures += 1
    else:
        rc, out = _run_as_user(user, "hermes --version", home)
        lines = [line for line in out.splitlines() if line.strip()]
        version = lines[0] if lines else ""
        if rc == 0 and lines:
            print(f"OK hermes --version: {version}")
        else:
            detail = f" ({version})" if version else ""
            print(f"FAIL hermes --version: exit {rc}{detail}")
            failures += 1

        prefix = _root_prefix()
        if hermes_path == prefix or hermes_path.startswith(prefix + os.sep):
            print(f"FAIL hermes path: {hermes_path} is under {prefix}")
            failures += 1
        else:
            print(f"OK hermes path: {hermes_path} (not under {prefix})")

    prefix = _root_prefix()
    state_dir = os.path.join(prefix, HERMES_STATE_DIRNAME)
    if os.path.exists(state_dir):
        print(f"FAIL hermes state: {state_dir} exists (nothing must be created under {prefix})")
        failures += 1
    else:
        print(f"OK hermes state: no {state_dir}")

    return STATE_FAIL if failures else STATE_OK


def _offline_bundle_paths():
    payload = os.environ.get("PITHOS_OFFLINE_PAYLOAD", "").strip()
    if not payload:
        return "", ""
    candidates = [
        os.path.join(payload, "hermes"),
        os.path.join(os.path.dirname(payload.rstrip("/")), "hermes"),
    ]
    for folder in candidates:
        pin = os.path.join(folder, "PIN.json")
        bundle = os.path.join(folder, "hermes-agent.bundle")
        if os.path.isfile(pin) and os.path.isfile(bundle):
            return pin, bundle
    return "", ""


def _offline_hermes_apply(user, home, args):
    """Restore the pinned Hermes bundle. Never curl, never hermes update,
    and never modify an existing ~/.hermes/hermes-agent checkout."""
    import hashlib
    import json

    pin_path, bundle = _offline_bundle_paths()
    if not pin_path:
        print("FAIL hermes: offline install needs hermes/PIN.json and hermes-agent.bundle on the stick")
        return STATE_FAIL
    pin = json.load(open(pin_path, encoding="utf-8"))
    commit = pin.get("commit") or ""
    if len(commit) != 40:
        print("FAIL hermes: PIN.json commit is not a full SHA")
        return STATE_FAIL
    digest = hashlib.sha256()
    with open(bundle, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != pin.get("sha256"):
        print("FAIL hermes: hermes-agent.bundle hash does not match PIN.json")
        return STATE_FAIL

    checkout = os.path.join(home, HERMES_STATE_DIRNAME, "hermes-agent")
    if os.path.isdir(checkout):
        print(f"[G1] offline: leaving existing checkout untouched ({checkout})")
    else:
        os.makedirs(os.path.dirname(checkout), exist_ok=True)
        rc, out = _run_as_user(
            user,
            "git clone --quiet %s %s && git -C %s checkout --quiet %s"
            % (shlex.quote(bundle), shlex.quote(checkout), shlex.quote(checkout), shlex.quote(commit)),
            home,
        )
        if rc != 0:
            print("FAIL hermes: could not restore the pinned bundle")
            for line in out.splitlines():
                if line.strip():
                    print(f"    {line}")
            return STATE_FAIL
        print(f"[G1] offline: restored hermes-agent at {commit}")

    _seed_offline_hermes(user, home)
    rc = _install_offline_hermes_venv(user, home)
    if rc != STATE_OK:
        return rc
    print("[G1] verifying HER-1 after apply ...")
    return run_g1_check(args)


def _offline_wheelhouse():
    explicit = os.environ.get("PITHOS_OFFLINE_WHEELHOUSE", "").strip()
    if explicit and os.path.isdir(explicit):
        return explicit
    payload = os.environ.get("PITHOS_OFFLINE_PAYLOAD", "").strip()
    if not payload:
        return ""
    for folder in (
        os.path.join(payload, "wheelhouse"),
        os.path.join(os.path.dirname(payload.rstrip("/")), "wheelhouse"),
    ):
        if os.path.isdir(folder):
            return folder
    return ""


def _install_offline_hermes_venv(user, home):
    """Create the Hermes venv from the stick wheelhouse. No network."""
    hermes_bin = os.path.join(home, ".local", "bin", "hermes")
    if os.path.isfile(hermes_bin) and os.access(hermes_bin, os.X_OK):
        rc, _out = _run_as_user(user, "hermes --version", home)
        if rc == 0:
            print("[G1] offline: hermes --version already works")
            return STATE_OK
    wheelhouse = _offline_wheelhouse()
    if not wheelhouse:
        print("FAIL hermes: offline install needs the stick wheelhouse")
        return STATE_FAIL
    wheels = [name for name in os.listdir(wheelhouse) if name.startswith("hermes_agent-") and name.endswith(".whl")]
    if not wheels:
        print("FAIL hermes: wheelhouse has no hermes_agent wheel")
        return STATE_FAIL
    venv = os.path.join(home, ".local", "share", "pithos", "hermes-venv")
    cmd = (
        "python3 -m venv %s && %s/bin/pip install --disable-pip-version-check --no-index --find-links %s hermes-agent && "
        "mkdir -p %s && ln -sfn %s/bin/hermes %s"
        % (
            shlex.quote(venv),
            shlex.quote(venv),
            shlex.quote(wheelhouse),
            shlex.quote(os.path.join(home, ".local", "bin")),
            shlex.quote(venv),
            shlex.quote(hermes_bin),
        )
    )
    rc, out = _run_as_user(user, cmd, home)
    if rc != 0:
        print("FAIL hermes: offline venv install failed")
        for line in out.splitlines():
            if line.strip():
                print(f"    {line}")
        return STATE_FAIL
    if os.geteuid() == 0:
        try:
            import pwd
            pw = pwd.getpwnam(user)
            for root, dirs, files in os.walk(os.path.join(home, ".local")):
                os.chown(root, pw.pw_uid, pw.pw_gid)
                for name in dirs + files:
                    os.chown(os.path.join(root, name), pw.pw_uid, pw.pw_gid)
        except (KeyError, PermissionError, OSError):
            pass
    print("[G1] offline: installed Hermes venv from the stick wheelhouse")
    return STATE_OK


def _seed_offline_hermes(user, home):
    """Write local-Ollama config and the Pithos skill only when they are absent."""
    state = os.path.join(home, HERMES_STATE_DIRNAME)
    os.makedirs(state, exist_ok=True)
    config = os.path.join(state, "config.yaml")
    if not os.path.exists(config):
        body = (
            "model:\n"
            "  provider: custom\n"
            "  default: qwen3.5:9b\n"
            "  base_url: http://127.0.0.1:11434/v1\n"
            "  context_length: 65536\n"
            "webapp:\n"
            "  host: 127.0.0.1\n"
        )
        with open(config, "w", encoding="utf-8") as fh:
            fh.write(body)
        print("[G1] offline: wrote local Ollama config (no setup wizard)")
    skill_dir = os.path.join(state, "skills", "pithos")
    skill = os.path.join(skill_dir, "SKILL.md")
    if not os.path.exists(skill):
        os.makedirs(skill_dir, exist_ok=True)
        src = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "skills", "pithos-install", "SKILL.md")
        if os.path.isfile(src):
            with open(src, encoding="utf-8") as fh:
                text = fh.read()
            with open(skill, "w", encoding="utf-8") as fh:
                fh.write(text)
            print("[G1] offline: installed Pithos skill under ~/.hermes/skills/pithos")
    if os.geteuid() == 0:
        try:
            import pwd
            pw = pwd.getpwnam(user)
            for path in (config, skill_dir, skill):
                if os.path.exists(path):
                    os.chown(path, pw.pw_uid, pw.pw_gid)
        except (KeyError, PermissionError, OSError):
            pass


def run_g1_apply(args=None):
    """Phase 7: install (when missing) or update Hermes as the target user,
    then re-assert HER-1 so apply cannot claim success without proof."""
    scope_from_args(args)
    if _skip():
        print("SKIP hermes: --no-hermes (phase skipped)")
        return STATE_OK

    user = _target_user()
    home = _target_home(user)
    if home is None:
        print(f"FAIL hermes: unknown user '{user}' (no passwd entry)")
        return STATE_FAIL
    url = os.environ.get("PITHOS_HERMES_URL", HERMES_INSTALL_URL)

    if os.environ.get("PITHOS_OFFLINE") == "1":
        return _offline_hermes_apply(user, home, args)

    hermes_path = _find_hermes(user, home)
    if hermes_path is None:
        print(f"[G1] hermes missing for user '{user}' — installing (install.sh --non-interactive)")
        cmd = f"curl -fsSL {shlex.quote(url)} | bash -s -- --non-interactive"
    else:
        print(f"[G1] hermes present ({hermes_path}) — updating (hermes update)")
        cmd = "hermes update"

    rc, out = _run_as_user(user, cmd, home)
    for line in [line for line in out.splitlines() if line.strip()]:
        print(f"    {line}")
    if rc != 0:
        print(f"FAIL hermes install/update: command exited {rc}")
        return STATE_FAIL

    print("[G1] verifying HER-1 after apply ...")
    return run_g1_check(args)


def run_g1_dry_run(args=None):
    """OK/CHANGE/SKIP for the Hermes phase; makes no changes."""
    scope_from_args(args)
    if _skip():
        print("SKIP hermes: --no-hermes (phase skipped)")
        return STATE_OK

    user = _target_user()
    home = _target_home(user)
    if home is None:
        print(f"FAIL hermes: unknown user '{user}' (no passwd entry)")
        return STATE_FAIL
    if os.environ.get("PITHOS_OFFLINE") == "1":
        checkout = os.path.join(home, HERMES_STATE_DIRNAME, "hermes-agent")
        if os.path.isdir(checkout):
            print(f"OK hermes: offline checkout already present for user '{user}' (left untouched)")
            return STATE_OK
        print(f"CHANGE hermes: would restore the pinned Hermes bundle for user '{user}'")
        return DRY_RUN_WOULD_CHANGE
    url = os.environ.get("PITHOS_HERMES_URL", HERMES_INSTALL_URL)
    if _find_hermes(user, home) is None:
        print(f"CHANGE hermes: would install as user '{user}' "
              f"({url} | bash -s -- --non-interactive)")
        return DRY_RUN_WOULD_CHANGE
    print(f"OK hermes: present for user '{user}' (re-apply would run 'hermes update')")
    return STATE_OK


def g1_install_phase(args):
    """Hook for `pithos install` — runs the phase per mode (dry-run line or
    apply + HER-1 verification), keeping bin/pithos thin."""
    if getattr(args, "dry_run", False):
        return run_g1_dry_run(args)
    return run_g1_apply(args)


def main(argv=None):
    """CLI entry point: pithos_g1_checks.py [--check|--apply|--dry-run]
    [--no-hermes] [--user USER]. Exit: 0 OK, 4 FAIL, 10 would-change (dry-run)."""
    import argparse

    parser = argparse.ArgumentParser(
        prog="pithos g1",
        description="Pithos G1: hermes install/update as user (HER-1).",
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true",
                      help="verify state (exit 0 OK / 4 FAIL)")
    mode.add_argument("--apply", action="store_true",
                      help="install or update hermes (exit 0 OK / 4 FAIL)")
    mode.add_argument("--dry-run", action="store_true",
                      help="report only (exit 0 OK / 10 would-change)")
    parser.add_argument("--no-hermes", action="store_true",
                        help="skip the hermes phase")
    parser.add_argument("--user", default=None,
                        help="target user (default: invoking user)")
    args = parser.parse_args(argv)

    if args.dry_run or not (args.check or args.apply):
        return run_g1_dry_run(args)
    if args.apply:
        return run_g1_apply(args)
    return run_g1_check(args)


if __name__ == "__main__":
    import sys

    sys.exit(main())
