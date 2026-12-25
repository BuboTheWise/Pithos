#!/usr/bin/env python3
"""Mocked runner for the Phase 2 wiring tests (issue #131-A).

Imports bin/pithos directly, injects fake pithos_c1_checks / pithos_c2_checks
modules from the workdir, calls _run_phase_two() and prints:

  MARKERS:<comma-separated marker files observed>
  RESULT=<step>|<status>|<message>   (or RESULT=None)

Env knobs control fake return codes: P2_APPLY_RC, P2_VERIFY_RC,
P2_ACPI_RC, P2_ACPI_DRY_RC.

Usage: phase2_driver.py <repo-bin-dir> <workdir> [no_governor] [no_acpi_fix]
"""
import os
import sys
from pathlib import Path

BIN_DIR = Path(sys.argv[1]).resolve()
WORKDIR = Path(sys.argv[2]).resolve()
FLAGS = set(sys.argv[3:])

FAKE_C1 = '''import os, pathlib
W = pathlib.Path(os.environ["P2_WORK"])


def _rec(name, rc=0):
    (W / name).write_text(str(rc))
    return rc


def run_apply_wrapper(args=None):
    return _rec("c1_apply", int(os.environ.get("P2_APPLY_RC", "0")))


def run_verify_wrapper(args=None):
    return _rec("c1_verify", int(os.environ.get("P2_VERIFY_RC", "0")))


def run_dry_run_wrapper(args=None):
    return _rec("c1_dry", 0)
'''

FAKE_C2 = '''import os, pathlib
W = pathlib.Path(os.environ["P2_WORK"])


def _rec(name, rc=0):
    (W / name).write_text(str(rc))
    return rc


def run_c2_apply_wrapper(args=None):
    return _rec("c2_apply", int(os.environ.get("P2_ACPI_RC", "0")))


def run_c2_dry_run_wrapper(args=None):
    return _rec("c2_dry", int(os.environ.get("P2_ACPI_DRY_RC", "0")))
'''


def main():
    (WORKDIR / "pithos_c1_checks.py").write_text(FAKE_C1)
    (WORKDIR / "pithos_c2_checks.py").write_text(FAKE_C2)
    os.environ["P2_WORK"] = str(WORKDIR)

    sys.path.insert(0, str(WORKDIR))  # fakes shadow the real modules
    sys.path.append(str(BIN_DIR))     # real pithos_lib for bin/pithos imports

    import importlib.util
    from importlib.machinery import SourceFileLoader
    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    args = mod.argparse.Namespace(
        dry_run=False,
        no_governor="no_governor" in FLAGS,
        no_acpi_fix="no_acpi_fix" in FLAGS,
        untested_debian=False,
    )
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_two(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    markers = sorted(p.name for p in WORKDIR.iterdir()
                     if p.name.startswith(("c1_", "c2_")))
    print("MARKERS:" + ",".join(markers))


if __name__ == "__main__":
    main()