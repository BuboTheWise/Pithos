#!/usr/bin/env python3
"""Mocked driver for the IDEM-10 installer-lock tests (issue #128, D2).

Loads bin/pithos as a module (pattern: phase2_driver.py), then exercises the
_acquire_lock() contract:

  1. no holder  -> _acquire_lock() succeeds and the fd is retained in the
                   module-level _LOCK_FD (the flock must survive the
                   function return — a function-local fd would be
                   garbage-collected and release the lock immediately);
  2. lock held  -> _acquire_lock() (the "second installer") exits with code
                   EXIT_LOCKED (4).

The two open file descriptions are independent per POSIX flock(2), so a
second acquire in the same process contends with the first — no second
process needed.

Prints a single RESULT= line:
  RESULT=PASS
  RESULT=FAIL:<reason>
"""

import importlib.util
import os
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path


def _fail(reason):
    print(f"RESULT=FAIL:{reason}")
    sys.exit(1)


def main():
    if len(sys.argv) < 3:
        _fail("usage: d2_lock_driver.py <bin_dir> <work_dir>")
    bin_dir = Path(sys.argv[1]).resolve()
    work_dir = Path(sys.argv[2]).resolve()
    work_dir.mkdir(parents=True, exist_ok=True)
    lock_file = work_dir / "pithos.lock"

    # bin/pithos reads PITHOS_LOCK_FILE at import time — pin it first.
    os.environ["PITHOS_LOCK_FILE"] = str(lock_file)

    sys.path.append(str(bin_dir))  # so bin/pithos resolves its sibling imports

    loader = SourceFileLoader("pithos_cli", str(bin_dir / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    # 1. No holder: acquisition succeeds and the fd is retained.
    try:
        mod._acquire_lock()
    except SystemExit as exc:
        _fail(f"uncontended acquire exited {exc.code} (expected success)")
    if mod._LOCK_FD is None:
        _fail("_LOCK_FD not retained after _acquire_lock() — flock would be GC'd")

    # 2. Lock still held (second open file description): the "second
    #    installer" must exit EXIT_LOCKED (4).
    try:
        mod._acquire_lock()
    except SystemExit as exc:
        if exc.code != 4:
            _fail(f"contended acquire exited {exc.code} (expected 4)")
    else:
        _fail("contended acquire did not exit (expected EXIT_LOCKED=4)")

    # Sanity: the spec constant is reused (value 4), not redefined away.
    if mod.EXIT_LOCKED != 4:
        _fail(f"EXIT_LOCKED={mod.EXIT_LOCKED} (expected 4)")

    print("RESULT=PASS")


if __name__ == "__main__":
    main()
