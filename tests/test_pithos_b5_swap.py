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
    ``order`` records every command name in invocation order (to assert
    sequence, e.g. that chattr +C precedes dd). ``chattr_calls`` keeps the full
    chattr argument lists. ``chattr_rc`` controls chattr's returncode so a
    non-Btrfs box (unsupported +C) can be modelled.
    """

    def __init__(self, start_active: bool, chattr_rc: int = 0):
        self.active = start_active
        self.dd_calls = []
        self.chattr_calls = []
        self.order = []
        self.chattr_rc = chattr_rc

    def __call__(self, args, **kw):
        cmd = args[0] if args else ""
        self.order.append(cmd)
        if cmd == "dd":
            self.dd_calls.append(args)
        elif cmd == "chattr":
            self.chattr_calls.append(args)
            return types.SimpleNamespace(
                stdout="", stderr="Operation not supported on this filesystem",
                returncode=self.chattr_rc)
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

    def test_chattr_nodatacow_precedes_dd(self):
        """Fresh box (Btrfs): chattr +C must run BEFORE dd allocates any blocks.

        On Btrfs a CoW swapfile is rejected by the kernel at swapon (exit 255 —
        mkswap succeeds, swapon fails). nodatacow must be set on the empty file
        before dd writes 16 GiB, so the order is load-bearing: chattr precedes dd.
        """
        fake = FakeRun(start_active=False, chattr_rc=0)
        tmp = Path(tempfile.mkdtemp(prefix="b5-swap-"))
        p_path, p_open = _patched_env(tmp)
        with p_path, p_open, mock.patch("subprocess.run", fake):
            rc = b5.run_b5_apply()
        self.assertEqual(rc, 0)
        self.assertIn("chattr", fake.order, "chattr +C must be called on a fresh box")
        self.assertIn("dd", fake.order)
        self.assertLess(
            fake.order.index("chattr"), fake.order.index("dd"),
            f"chattr +C must precede dd so the file is nodatacow before blocks "
            f"are allocated; order was {fake.order}")
        self.assertEqual(len(fake.chattr_calls), 1, "chattr must be called exactly once")
        c = fake.chattr_calls[0]
        self.assertIn("+C", c, f"chattr must set nodatacow (+C), got: {c}")
        self.assertTrue(
            any("swapfile" in str(x) for x in c[1:]),
            f"chattr must target the swapfile, got: {c}")

    def test_chattr_failure_is_nonfatal_on_non_btrfs(self):
        """A box whose filesystem doesn't support +C must still complete.

        +C is irrelevant on non-Btrfs (they don't CoW swapfiles), so a chattr
        failure must warn and continue — never abort the 16 GiB swapfile.
        """
        fake = FakeRun(start_active=False, chattr_rc=1)
        tmp = Path(tempfile.mkdtemp(prefix="b5-swap-"))
        p_path, p_open = _patched_env(tmp)
        with p_path, p_open, mock.patch("subprocess.run", fake):
            rc = b5.run_b5_apply()
        self.assertEqual(rc, 0, "chattr failure on a non-Btrfs box must not abort the install")
        self.assertEqual(len(fake.dd_calls), 1, "dd must still run after a chattr failure")
        self.assertIn("swapon", fake.order, "the swapfile must still be activated")

    def test_fstab_entry_is_well_formed(self):
        """The fstab line the installer writes must be parseable: 6 fields,
        path in col1, type 'swap', options, dump=0, pass=0 — not a glued blob.

        The original line was `none\t<file>swapdefaults0 0`, so the substring
        check (check_swap_is_enabled_in_fstab) passed but the entry was
        malformed and `swapon -a` would not find the swapfile.
        """
        fake = FakeRun(start_active=False, chattr_rc=0)
        tmp = Path(tempfile.mkdtemp(prefix="b5-swap-"))
        m_open = mock.mock_open()
        with mock.patch.object(b5, "Path", lambda p: tmp), \
             mock.patch("builtins.open", m_open), \
             mock.patch("subprocess.run", fake):
            rc = b5.run_b5_apply()
        self.assertEqual(rc, 0)
        writes = [c.args[0] for c in m_open.return_value.write.call_args_list]
        entry = next(w for w in writes if "swap" in w)
        fields = entry.split()
        # NOTE: Path is patched to a tempdir in this test, so col1 is the tempdir
        # swapfile path, not "/swap/swapfile" — assert the structure, not the
        # literal path.
        self.assertEqual(len(fields), 6, f"fstab entry must have 6 fields, got {entry!r}")
        self.assertTrue(fields[0].endswith("swapfile"), f"col1 must be the swapfile path, got {entry!r}")
        self.assertEqual(fields[1], "none", f"col2 must be 'none', got {entry!r}")
        self.assertEqual(fields[2], "swap", f"col3 must be type 'swap', got {entry!r}")
        self.assertEqual(fields[3], "defaults", f"col4 must be 'defaults', got {entry!r}")
        self.assertEqual(fields[4:6], ["0", "0"], f"col5/6 must be dump/pass 0 0, got {entry!r}")
        self.assertNotIn("swapfileswap", entry, "fields must be separated, not glued")


if __name__ == "__main__":
    unittest.main(verbosity=2)
