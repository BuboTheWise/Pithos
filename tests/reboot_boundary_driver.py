#!/usr/bin/env python3
"""Mocked two-pass driver for the reboot boundary (issue #133, IDEM-5/IDEM-1).

Drives the REAL bin/pithos _run_install / _run_update end-to-end with every
phase module shadowed (recorders that return 0 — no pacman, no ollama, no
bootloader, no network). The only live behavior is the installer's own logic:
reboot-boundary tracking, the Phase 8 summary, pithos.conf persistence, and
the update path's delegation to the install path.

Fake cmdline state comes from PITHOS_FAKE_CMDLINE (what /proc/cmdline "says");
the required params come from PITHOS_FAKE_PARAMS (params.env equivalent).
Pass 1 ("fresh box") leaves the TTM tokens OFF the live cmdline; pass 2
("post-reboot") puts them on — exactly the IDEM-5 convergence contract:

  pass 1: exit 3, a standalone REBOOT line on stdout, REBOOT in the install log
  pass 2: exit 0, zero CHANGE lines in the install log

Env knobs (all optional):
  PITHOS_FAKE_CMDLINE  live /proc/cmdline contents (default: no TTM tokens)
  PITHOS_FAKE_PARAMS   "K=V K2=V2" required params (default: 3 TTM tokens)
  PITHOS_CONF_FILE     where pithos.conf is written/read (test tmp dir)
  PITHOS_LOG_DIR       where install logs land (test tmp dir)
  OLLAMA_DROPIN_DIR    drop-in dir (test tmp dir)
  PITHOS_LOCK_FILE     lock file (test tmp dir)

Usage: reboot_boundary_driver.py <repo-bin-dir> <workdir> <install|update> [extra argv...]
"""
import importlib
import importlib.util
import os
import sys
import types
from importlib.machinery import SourceFileLoader
from pathlib import Path

BIN_DIR = Path(sys.argv[1]).resolve()
WORKDIR = Path(sys.argv[2]).resolve()
MODE = sys.argv[3]
EXTRA = sys.argv[4:]

sys.path.insert(0, str(BIN_DIR))


def _fake(name, **attrs):
    mod = types.ModuleType(name)
    for k, v in attrs.items():
        setattr(mod, k, v)
    sys.modules[name] = mod
    return mod


def main():
    # --- shadow every phase module BEFORE bin/pithos is executed ---------
    ok = 0  # "clean" return code for apply/verify entry points

    _fake("pithos_b1_checks", run_all_checks=lambda *a, **k: ok)
    _fake("pithos_b7_checks", run_dry_run=lambda *a, **k: ok, run_apply=lambda *a, **k: ok)
    _fake("pithos_b5_checks", run_all_checks=lambda *a, **k: ok, run_b5_apply=lambda *a, **k: ok)
    _fake("pithos_b6_checks", run_check=lambda *a, **k: ok, run_apply=lambda *a, **k: ok)
    _fake("pithos_c1_checks",
          run_dry_run_wrapper=lambda *a, **k: ok,
          run_apply_wrapper=lambda *a, **k: ok,
          run_verify_wrapper=lambda *a, **k: ok)
    _fake("pithos_c2_checks",
          run_c2_dry_run_wrapper=lambda *a, **k: ok,
          run_c2_apply_wrapper=lambda *a, **k: ok)
    _fake("pithos_e3_checks", run_e3_dry_run=lambda *a, **k: ok, run_e3_apply=lambda *a, **k: ok)
    _fake("pithos_e4_checks", run_e4_dry_run=lambda *a, **k: ok, run_e4_apply=lambda *a, **k: ok)
    _fake("pithos_e5_checks", run_e5_dry=lambda *a, **k: ok, run_e5_dry_run=lambda *a, **k: ok,
          run_e5_check=lambda *a, **k: ok, run_e5_apply=lambda *a, **k: ok)
    _fake("pithos_e6_checks", run_e6_dry=lambda *a, **k: ok, run_e6_dry_run=lambda *a, **k: ok,
          run_e6_check=lambda *a, **k: ok, run_e6_apply=lambda *a, **k: ok)
    _fake("pithos_f_checks", run_f_apply=lambda *a, **k: ok, run_f_dry_run=lambda *a, **k: ok)
    _fake("pithos_f2_checks", run_docker_user_apply=lambda *a, **k: ok,
          run_docker_user_dry_run=lambda *a, **k: ok)
    _fake("pithos_g1_checks", g1_install_phase=lambda *a, **k: ok)
    _fake("pithos_h1_checks", run_all_checks=lambda *a, **k: ok)

    # b3 needs its param/cmdline API driven by env for the boundary check.
    # Dot-form tokens (the live BC-250 layout form) — the fake mirrors the real
    # B3 API, which returns dot-form-keyed dicts.
    def parse_params_env():
        out = {}
        for tok in os.environ.get("PITHOS_FAKE_PARAMS",
                                  "ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=1073741824").split():
            if "=" in tok:
                k, _, v = tok.partition("=")
                out[k] = v
        return out

    def extract_params_from_cmdline(cmdline):
        out = {}
        for tok in (cmdline or "").split():
            if "=" in tok:
                k, _, v = tok.partition("=")
                # Keep TTM/GTT kernel tokens (dot-form); drop boot args like root=, quiet.
                if k.startswith(("ttm.", "amdgpu.")):
                    out[k] = v
        return out

    b3 = _fake("pithos_b3_checks",
               parse_params_env=parse_params_env,
               detect_bootloader=lambda *a, **k: "grub",
               get_current_cmdline=lambda: os.environ.get("PITHOS_FAKE_CMDLINE", "loglevel=3 quiet"),
               extract_params_from_cmdline=extract_params_from_cmdline,
               run_check=lambda *a, **k: ok,
               run_apply=lambda *a, **k: ok)
    _fake("pithos_b4_checks", run_b4_dry_run=lambda *a, **k: ok, run_b4_apply=lambda *a, **k: ok)

    # --- import the real CLI ---------------------------------------------
    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    # The root gate (_require_root) is an environment precondition, not the
    # behavior under test — bypass it for this mocked non-root driver run.
    mod._require_root = lambda: None

    # --- no subprocess, no real systemctl reboot --------------------------
    reboots = []

    def fake_cmd(cmd, *args, **kw):
        if cmd == "systemctl" and args and args[0] == "reboot":
            reboots.append("systemctl reboot")
            return (0, "", "")
        if cmd == "ollama" and args and args[0] == "list":
            return (0, "NAME    ID    SIZE\nqwen3.5:9b  abc123  5.7GB\n", "")
        if cmd == "ollama" and args and args[0] == "serve":
            return (0, "Ollama is running\n", "")
        if cmd == "pacman":
            return (0, "", "")
        return (0, "", "")

    mod._cmd = fake_cmd

    # --- no real /etc paths ----------------------------------------------
    dropin_dir = WORKDIR / "dropin"
    dropin_dir.mkdir(parents=True, exist_ok=True)
    mod.OLLAMA_DROPIN_DIR = str(dropin_dir)

    # --- build args the way the CLI parser would ---------------------------
    sys.argv = ["pithos", "install"] + EXTRA
    args = mod.parse_args()

    if MODE == "update":
        rc = mod._run_update(args)
    else:
        rc = mod._run_install(args)

    print(f"DRIVER_RC={rc}")
    print(f"DRIVER_REBOOT_CMD={'yes' if reboots else 'no'}")


if __name__ == "__main__":
    main()
