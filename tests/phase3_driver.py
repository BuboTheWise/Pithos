#!/usr/bin/env python3
"""Mocked runner for the Phase 3 wiring tests (issue #131-B).

Imports bin/pithos directly, redirects the owned drop-in directory into the
workdir and replaces _cmd with a marker recorder (no pacman/systemctl call ever
touches the real system), then calls _run_phase_three() and prints:

  MARKERS:<comma-separated marker files observed>
  RESULT=<step>|<status>|<message>   (or RESULT=None)

Marker files: p3_install, p3_enable, p3_reload, p3_restart — each contains the
rc that command would have returned. Env knobs P3_INSTALL_RC / P3_ENABLE_RC /
P3_RELOAD_RC / P3_RESTART_RC control those rc's.

Usage: phase3_driver.py <repo-bin-dir> <workdir> [dry] [serve-lan] [data-dir-path]
"""
import os
import sys
from pathlib import Path

BIN_DIR = Path(sys.argv[1]).resolve()
WORKDIR = Path(sys.argv[2]).resolve()
FLAGS = set(sys.argv[3:])


def main():
    dropin_dir = WORKDIR / "dropin"
    dropin_dir.mkdir(parents=True, exist_ok=True)

    sys.path.append(str(BIN_DIR))  # real pithos_lib for bin/pithos imports

    import importlib.util
    from importlib.machinery import SourceFileLoader
    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    # Redirect the owned drop-in into the workdir; never touch /etc.
    mod.OLLAMA_DROPIN_DIR = str(dropin_dir)

    def fake_cmd(*args, **kw):
        cmd = args[0]
        sub = args[1] if len(args) > 1 else ""
        name_map = {
            ("pacman", "-S"): "p3_install",
            ("systemctl", "enable"): "p3_enable",
            ("systemctl", "daemon-reload"): "p3_reload",
            ("systemctl", "restart"): "p3_restart",
        }
        name = name_map.get((cmd, sub))
        if name is None and cmd == "systemctl":
            name = f"p3_systemctl_{sub or 'other'}"
        rc = 0
        if name:
            knob = {"p3_install": "P3_INSTALL_RC", "p3_enable": "P3_ENABLE_RC",
                    "p3_reload": "P3_RELOAD_RC", "p3_restart": "P3_RESTART_RC"}.get(name)
            rc = int(os.environ.get(knob, "0")) if knob else 0
            (WORKDIR / name).write_text(str(rc))
        return (rc, "", "")

    mod._cmd = fake_cmd

    args = mod.argparse.Namespace(
        dry_run="dry" in FLAGS,
        serve_lan="serve-lan" in FLAGS,
        data_dir=sys.argv[4] if len(sys.argv) > 4 else None,
    )
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_three(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    markers = sorted(p.name for p in WORKDIR.iterdir()
                     if p.name.startswith(("p3_", "ollama-service")))
    print("MARKERS:" + ",".join(markers))


if __name__ == "__main__":
    main()