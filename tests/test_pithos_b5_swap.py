#!/usr/bin/env python3
"""B5 swapfile apply: bounded dd + idempotency (SYS-7).

``run_b5_apply`` is the real (non-dry-run) install path for the B5 swapfile.
The original ``dd if=/dev/zero of=/swap/swapfile bs=1M`` had **no ``count``**,
so dd read the infinite /dev/zero and wrote until the filesystem was full —
on a large box that fills the whole disk instead of creating the intended
16 GiB file. (The dry-run only runs the read-only checks, so it masked this.)

Fix: bound dd with ``count = swap_size_bytes // 1 MiB`` (16 GiB -> 16384).

These tests prove (with subprocess + Path + fstab all mocked, so the real
system is never touched):

  1. On a fresh box, the dd invocation is BOUNDED — it carries a ``count`` that
     equals 16 GiB in 1 MiB blocks (16384). Fails against the unbounded old dd.
  2. Idempotency: if the swapfile is already active, ``run_b5_apply`` early-returns
     0 and does NOT re-run dd (no re-create, no disk churn) — the install must
     converge on re-run.

Run: python3 tests/test_pithos_b5_swap.py
"""

from __future__ import annotations

import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]
BIN_DIR = REPO_ROOT / "bin"
if str(BIN_DIR) not in sys.path:
    sys.path.insert(0, str(BIN_DIR))

import pithos_b5_checks as b5  # noqa: E402


class FakeRun:
    """Records subprocess calls; models swapon --show / swapon <file> state.

    ``active`` mirrors what ``swapon --show`` reports. Activating
    (``swapon <file>``) flips it to True so the post-create verification passes.
    """

    def __init__(self, start_active: bool):
        self.active = start_active
        self.dd_calls = []

    def __call__(self, args, **kw):
        cmd = args[0] if args else ""
        if cmd == "dd":
            self.dd_calls.append(args)
        elif cmd == "swapon":
            if "--show" in args:
                out = "/swap/swapfile\n" if self.active else ""
                return types.SimpleNamespace(stdout=out, stderr="", returncode=0)
            self.active = True  # swapon <file> activates it
            return types.SimpleNamespace(stdout="", stderr="", returncode=0)
        return types.SimpleNamespace(stdout="", stderr="", returncode=0)


def _patched_env(tmp: Path):
    """Patch b5.Path -> a fresh tempdir, and builtin open (fstab) to a mock."""
    return mock.patch.object(b5, "Path", lambda p: tmp), mock.patch("builtins.open", mock.mock_open())


class B5SwapApplyTests(unittest.TestCase):
    def test_dd_is_bounded_to_16_gib(self):
        """Fresh box: the dd call carries count=16384 (16 GiB / 1 MiB), not unbounded."""
        fake = FakeRun(start_active=False)
        tmp = Path(tempfile.mkdtemp(prefix="b5-swap-"))
        p_path, p_open = _patched_env(tmp)
        with p_path, p_open, mock.patch("subprocess.run", fake):
            rc = b5.run_b5_apply()
        self.assertEqual(rc, 0)
        self.assertEqual(len(fake.dd_calls), 1, "dd should run exactly once")
        dd = fake.dd_calls[0]
        # A 16 GiB file with bs=1M needs count=16384; the old code had none at all.
        self.assertIn("count=16384", dd, f"dd was unbounded (no correct count): {dd}")
        self.assertIn("bs=1M", dd)

    def test_apply_is_idempotent_when_already_active(self):
        """Re-run on a box where the swapfile is already active: early-return, no dd.

        The install must converge on re-run — it must not re-create (churn) a
        swapfile that is already active and correctly sized.
        """
        fake = FakeRun(start_active=True)
        tmp = Path(tempfile.mkdtemp(prefix="b5-swap-"))
        p_path, p_open = _patched_env(tmp)
        with p_path, p_open, mock.patch("subprocess.run", fake):
            rc = b5.run_b5_apply()
        self.assertEqual(rc, 0)
        self.assertEqual(fake.dd_calls, [], "already-active swapfile must not be re-created")


if __name__ == "__main__":
    unittest.main(verbosity=2)
