#!/usr/bin/env python3
"""Mocked runner for the Phase 7 wiring tests (issue #132-C).

Imports bin/pithos directly and replaces the Phase 7 entry point
(pithos_g1_checks.g1_install_phase) with a recorder, then calls
_run_phase_seven() and prints:

  RESULT=None                          (phase clean or skipped)
  RESULT=<step>|FAIL|<message>         (module rc!=0 or raised)
  CALLS:g1                             (g1_install_phase invoked) — empty if skipped
  SKIP=true|false                      (skip path taken: --no-hermes / PITHOS_HERMES=no)
  USER=<user>                          (user passed into g1's args; "(none)" if unset)
  PROFILE=<name>                       (hermes_profile passed into g1's args)
  DRY=true|false                       (dry_run passed into g1's args)

Env knobs: P7_RC (default 0), P7_RAISE=1 (g1_install_phase raises RuntimeError).
No hermes binary, no network, no install.sh ever runs.

Usage: phase7_driver.py <repo-bin-dir> <workdir> [dry] [--no-hermes]
                        [--user USER] [--hermes-profile NAME]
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


def flag_value(name, default=None):
    if name in FLAGS:
        i = FLAGS.index(name)
        if i + 1 < len(FLAGS):
            return FLAGS[i + 1]
    return default


def main():
    sys.path.append(str(BIN_DIR))  # real pithos_lib + g1 module for bin/pithos imports

    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    g1 = importlib.import_module("pithos_g1_checks")

    calls = []
    seen = {"user": None, "profile": None, "dry": None}

    def rec(ns):
        calls.append("g1")
        seen["user"] = getattr(ns, "user", None)
        seen["profile"] = getattr(ns, "hermes_profile", None)
        seen["dry"] = bool(getattr(ns, "dry_run", False))
        if os.environ.get("P7_RAISE", "0") == "1":
            raise RuntimeError("p7 g1_install_phase boom")
        return int(os.environ.get("P7_RC", "0"))

    g1.g1_install_phase = rec

    args = mod.argparse.Namespace(
        dry_run="dry" in FLAGS,
        no_hermes="--no-hermes" in FLAGS,
        user=flag_value("--user"),
        hermes_profile=flag_value("--hermes-profile"),
    )
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_seven(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    print("CALLS:" + ",".join(calls))
    print("SKIP=" + ("true" if not calls else "false"))
    if seen["user"] is None:
        print("USER=(none)")
    else:
        print(f"USER={seen['user']}")
    print(f"PROFILE={seen['profile']}")
    print("DRY=" + ("true" if seen["dry"] else "false"))


if __name__ == "__main__":
    main()
