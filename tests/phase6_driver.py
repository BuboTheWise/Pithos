#!/usr/bin/env python3
"""Mocked runner for the Phase 6 wiring tests (issue #132-B).

Imports bin/pithos directly and replaces the two Phase 6 module entry
points (pithos_f_checks + pithos_f2_checks dry-run + apply functions) with
recorders, then calls _run_phase_six() and prints:

  RESULT=None                          (phase clean)
  RESULT=<step>|FAIL|<message>         (module rc!=0 or raised)
  CALLS:<f1,f2>                        (entry points invoked, in order)
  SERVE=<true|false>                   (serve_lan passed to f1's args)
  LOGS=<true|false>                    (nomad_logs passed to f2's args)

Env knobs: P6_F1_RC, P6_F2_RC (default 0),
P6_RAISE=f1|f2 (that module's entry point raises RuntimeError).

No ufw, no iptables, no DOCKER-USER file is ever touched.

Usage: phase6_driver.py <repo-bin-dir> <workdir> [dry] [--serve-lan]
                        [--nomad-logs]
"""
import importlib
import importlib.util
import os
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

BIN_DIR = Path(sys.argv[1]).resolve()
WORKDIR = Path(sys.argv[2]).resolve()
FLAGS = list(sys.argv[3:])

# Which entry point _run_phase_six must invoke per module, per mode.
ENTRIES = {
    "pithos_f_checks": {"dry": "run_f_dry_run", "apply": "run_f_apply"},
    "pithos_f2_checks": {"dry": "run_docker_user_dry_run", "apply": "run_docker_user_apply"},
}
SHORT = {
    "pithos_f_checks": "f1",
    "pithos_f2_checks": "f2",
}

calls = []
serve_seen = []
logs_seen = []


def make_recorder(short, mode):
    def rec(*a, **kw):
        calls.append(short)
        ns = a[0] if a and hasattr(a[0], "__dict__") else None
        if ns is not None:
            if short == "f1":
                serve_seen.append(bool(getattr(ns, "serve_lan", False)))
            if short == "f2":
                logs_seen.append(bool(getattr(ns, "nomad_logs", False)))
        if os.environ.get("P6_RAISE", "").strip() == short:
            raise RuntimeError(f"p6 {short} {mode} boom")
        return int(os.environ.get(f"P6_{short.upper()}_RC", "0"))
    return rec


def build_args(mod):
    return mod.argparse.Namespace(
        dry_run="dry" in FLAGS,
        serve_lan="--serve-lan" in FLAGS,
        nomad_logs="--nomad-logs" in FLAGS,
    )


def main():
    sys.path.append(str(BIN_DIR))  # real pithos_lib + f modules for bin/pithos imports

    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    for name, fns in ENTRIES.items():
        m = importlib.import_module(name)
        for mode in ("dry", "apply"):
            short = SHORT[name]
            setattr(m, fns[mode], make_recorder(short, mode))

    args = build_args(mod)
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_six(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    print("SERVE=" + ("true" if any(serve_seen) else "false"))
    print("LOGS=" + ("true" if any(logs_seen) else "false"))
    print("CALLS:" + ",".join(calls))


if __name__ == "__main__":
    main()
