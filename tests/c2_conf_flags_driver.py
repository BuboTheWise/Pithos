#!/usr/bin/env python3
"""Mocked driver for the C2 conf/flags tests (issue #128, CLI-SPEC section 2).

No root, no network, no system changes. Two checks:

  A. Non-root refusal: bin/pithos install without --dry-run must exit
     EXIT_PREFLIGHT (2) via _require_root(), after the installer lock has
     been acquired (lock contention itself is covered by d2). os.geteuid()
     is monkeypatched so the check is deterministic whether the test runner
     is root or not.

  B. Config round-trip: _write_conf persists a KEY=value file (quoting empty
     and space-containing values) that _load_conf reads back unchanged, with
     malformed lines skipped.

Usage: c2_conf_flags_driver.py <bin_dir> <workdir>
"""

import importlib.util
from importlib.machinery import SourceFileLoader
import os
import sys
import types


def main():
    if len(sys.argv) != 3:
        print("usage: c2_conf_flags_driver.py <bin_dir> <workdir>", file=sys.stderr)
        return 1
    bin_dir, work_dir = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])

    # Make `import pithos_lib` inside _run_install resolvable.
    sys.path.insert(0, bin_dir)
    # LOCK_FILE / CONF_FILE are read from the environment at import time.
    lock_path = os.path.join(work_dir, "driver.lock")
    os.environ["PITHOS_LOCK_FILE"] = lock_path

    loader = SourceFileLoader("pithos_under_test", os.path.join(bin_dir, "pithos"))
    spec = importlib.util.spec_from_loader("pithos_under_test", loader)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)

    # --- A: non-root install without dry-run exits 2 ------------------------
    real_geteuid = os.geteuid
    os.geteuid = lambda: 1000
    exit_code = None
    try:
        mod._run_install(types.SimpleNamespace())
    except SystemExit as exc:
        exit_code = exc.code
    finally:
        os.geteuid = real_geteuid
    print(f"RESULT=exit:{exit_code}")
    print(f"LOCKCREATED={'yes' if os.path.exists(lock_path) else 'no'}")

    # --- B: _write_conf/_load_conf round-trip --------------------------------
    conf_path = os.path.join(work_dir, "roundtrip.conf")
    data = {"PITHOS_MODEL": "qwen3.5:9b", "SPACED_VALUE": "two words", "EMPTY": ""}
    ok = mod._write_conf(data, path=conf_path)
    loaded = mod._load_conf(conf_path)
    if ok and loaded == data:
        print("ROUNDTRIP=PASS")
    else:
        print(f"ROUNDTRIP=FAIL write={ok} loaded={loaded!r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())