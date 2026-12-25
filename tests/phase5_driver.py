#!/usr/bin/env python3
"""Mocked runner for the Phase 5 wiring tests (issue #132-A).

Imports bin/pithos directly and replaces the four Phase 5 module entry
points (pithos_e3/e4/e5/e6_checks dry-run + apply functions) with
recorders, then calls _run_phase_five() and prints:

  RESULT=None                          (phase clean or skipped)
  RESULT=<step>|FAIL|<message>         (module rc!=0 or raised)
  CALLS:<e3,e4,...>                    (entry points invoked, in order)
  HOLD=<true|false|none>               (hold value passed to e6's args;
                                        none = e6 was never called)
  SKIP=1                               (nothing was called: --no-nomad
                                        or PITHOS_NOMAD=no path)

Env knobs: P5_E3_RC, P5_E4_RC, P5_E5_RC, P5_E6_RC (default 0),
P5_RAISE=e3|e4|e5|e6 (that module's entry point raises RuntimeError),
PITHOS_NOMAD, PITHOS_NOMAD_HOLD (wiring reads them directly).

No docker, no network, no real N.O.M.A.D. is ever touched.

Usage: phase5_driver.py <repo-bin-dir> <workdir> [dry] [--no-nomad]
                        [--nomad-hold] [--no-nomad-hold]
                        [--content-disk UUID] [--data-dir PATH]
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

# Which entry point _run_phase_five must invoke per module, per mode.
ENTRIES = {
    "pithos_e3_checks": {"dry": "run_e3_dry_run", "apply": "run_e3_apply"},
    "pithos_e4_checks": {"dry": "run_e4_dry_run", "apply": "run_e4_apply"},
    "pithos_e5_checks": {"dry": "run_e5_dry_run", "apply": "run_e5_check"},
    "pithos_e6_checks": {"dry": "run_e6_dry_run", "apply": "run_e6_apply"},
}

calls = []
e6_hold = []


def make_recorder(short, mode):
    def rec(e_args=None):
        calls.append(short)
        if short == "e6" and e_args is not None:
            e6_hold.append(bool(getattr(e_args, "hold", False)))
        if os.environ.get("P5_RAISE", "").strip() == short:
            raise RuntimeError(f"p5 {short} {mode} boom")
        return int(os.environ.get(f"P5_{short.upper()}_RC", "0"))
    return rec


def build_args(mod):
    ns = mod.argparse.Namespace(
        dry_run="dry" in FLAGS,
        no_nomad="--no-nomad" in FLAGS,
        nomad_hold="--nomad-hold" in FLAGS,
        no_nomad_hold="--no-nomad-hold" in FLAGS,
        content_disk=None,
        data_dir=None,
    )
    for flag, attr in (("--content-disk", "content_disk"), ("--data-dir", "data_dir")):
        if flag in FLAGS:
            setattr(ns, attr, FLAGS[FLAGS.index(flag) + 1])
    return ns


def main():
    sys.path.append(str(BIN_DIR))  # real pithos_lib + e modules for bin/pithos imports

    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    for name, fns in ENTRIES.items():
        m = importlib.import_module(name)
        for mode in ("dry", "apply"):
            short = name.split("_")[1]
            setattr(m, fns[mode], make_recorder(short, mode))

    args = build_args(mod)
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_five(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    if e6_hold:
        print("HOLD=" + ("true" if any(e6_hold) else "false"))
    else:
        print("HOLD=none")
    print("CALLS:" + ",".join(calls))
    if not calls:
        print("SKIP=1")


if __name__ == "__main__":
    main()
