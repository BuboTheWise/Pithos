#!/usr/bin/env python3
"""PRE-2 / Phase-2 (c2) state-file import + idempotency (#182).

Phase 2 (acpi-fix / ``pithos_c2_checks``) did ``from pithos_lib import (..., STATE_JSON)``,
but ``pithos_lib`` only ever defined ``STATE_DIR`` — never ``STATE_JSON`` — so the import
raised ``ImportError`` the moment Phase 2 loaded, aborting the install with
``[c2] FAIL: c2 raised ImportError: cannot import name 'STATE_JSON' from 'pithos_lib'``.

The fix adds ``STATE_JSON`` to the shared lib (the same ``state.json`` path the sibling
``pithos_e6_checks`` already uses). These tests prove:

  1. ``import pithos_c2_checks`` no longer raises (the Phase-2 abort). This is the
     failing-then-passing case — it fails against a lib without ``STATE_JSON``.
  2. ``_record_state`` writes the expected ``acpi_fix`` entry into a redirectable state
     file (``STATE_DIR``/``STATE_JSON`` are module-level globals, "overridable for tests").
  3. Idempotency: calling it again converges, and a pre-existing unrelated key in the
     state file is preserved (the install must not clobber other recorded state).

Run: python3 tests/test_pithos_c2_state.py
"""

from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from contextlib import contextmanager
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
BIN_DIR = REPO_ROOT / "bin"
if str(BIN_DIR) not in sys.path:
    sys.path.insert(0, str(BIN_DIR))


@contextmanager
def redirected_state():
    """Point pithos_c2_checks' STATE_DIR / STATE_JSON at a fresh temp dir.

    ``_record_state`` reads the module globals ``STATE_DIR`` (for ``makedirs``) and
    ``STATE_JSON`` (for the file path), so both are set to the same temp location and
    restored on exit.
    """
    import pithos_c2_checks as c2

    old_dir, old_json = c2.STATE_DIR, c2.STATE_JSON
    tmp = Path(tempfile.mkdtemp(prefix="c2-state-"))
    try:
        c2.STATE_DIR = str(tmp)
        c2.STATE_JSON = str(tmp / "state.json")
        yield tmp
    finally:
        c2.STATE_DIR, c2.STATE_JSON = old_dir, old_json


class C2StateTests(unittest.TestCase):
    def test_module_import_no_longer_raises(self):
        """Phase-2 abort: importing pithos_c2_checks must not raise ImportError."""
        import importlib

        mod = importlib.import_module("pithos_c2_checks")
        self.assertTrue(hasattr(mod, "STATE_JSON"))
        self.assertTrue(hasattr(mod, "_record_state"))

    def test_record_state_writes_expected_entry(self):
        """_record_state(installed=False) lands an acpi_fix entry in the state file."""
        import pithos_c2_checks as c2

        with redirected_state() as tmp:
            c2._record_state(installed=False)
        state_path = tmp / "state.json"
        self.assertTrue(state_path.exists())
        data = json.loads(state_path.read_text())
        self.assertEqual(data.get("acpi_fix"), {"installed": False})

    def test_record_state_is_idempotent_and_preserves_keys(self):
        """Re-running converges; unrelated pre-existing state is NOT clobbered.

        The install must be idempotent: running the same apply step twice leaves a valid,
        expected state file and keeps any other recorded state intact.
        """
        import pithos_c2_checks as c2

        with redirected_state() as tmp:
            # Pre-seed an unrelated key that another phase would have recorded.
            state_path = tmp / "state.json"
            state_path.write_text(json.dumps({"ollama": {"model": "qwen3.5:9b"}}))

            c2._record_state(installed=False)
            first = json.loads(state_path.read_text())
            c2._record_state(installed=False)  # second, identical apply
            second = json.loads(state_path.read_text())

            self.assertEqual(first, second, "re-run must converge to the same state")
            self.assertEqual(first.get("acpi_fix"), {"installed": False})
            self.assertEqual(first.get("ollama"), {"model": "qwen3.5:9b"}, "prior key lost")


if __name__ == "__main__":
    unittest.main(verbosity=2)
