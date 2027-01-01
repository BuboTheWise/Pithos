#!/usr/bin/env python3
"""Tests: AUR is an opt-in community feature (CLI-SPEC §2.2, AUR).

Disabled by default: a stock `pithos install` never touches the AUR.
Opted in with `--enable-aur` (or PITHOS_AUR=yes/1/true). When off, the
AUR phases SKIP cleanly — B7 apply, the `check aur` slice, and C1's
governor install — and the install proceeds.

Run: python3 tests/test_pithos_aur_opt_in.py
"""
import importlib
import os
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "bin"))

p7 = importlib.import_module("pithos_b7_checks")
p1 = importlib.import_module("pithos_c1_checks")
plib = importlib.import_module("pithos_lib")


class TestAurEnabledFlag(unittest.TestCase):
    """pithos_lib.aur_enabled() — the single source of truth for the gate."""

    def setUp(self):
        os.environ.pop("PITHOS_AUR", None)

    def tearDown(self):
        os.environ.pop("PITHOS_AUR", None)

    def test_disabled_by_default(self):
        self.assertFalse(plib.aur_enabled())

    def test_yes_enables(self):
        os.environ["PITHOS_AUR"] = "yes"
        self.assertTrue(plib.aur_enabled())

    def test_one_and_true_enable(self):
        for v in ("1", "true", "YES", " True "):
            os.environ["PITHOS_AUR"] = v
            self.assertTrue(plib.aur_enabled(), f"expected enabled for {v!r}")

    def test_no_and_empty_do_not_enable(self):
        for v in ("no", "0", "false", ""):
            os.environ["PITHOS_AUR"] = v
            self.assertFalse(plib.aur_enabled(), f"expected disabled for {v!r}")


class TestB7SkipsWhenDisabled(unittest.TestCase):
    def setUp(self):
        os.environ.pop("PITHOS_AUR", None)
        os.environ.pop("SUDO_USER", None)

    def tearDown(self):
        os.environ.pop("PITHOS_AUR", None)
        os.environ.pop("SUDO_USER", None)

    def test_run_apply_skips_when_disabled(self):
        # Disabled: clean early return; install_paru_helper is never reached.
        with mock.patch.object(p7, "install_paru_helper") as m:
            rc = p7.run_apply(None)
        self.assertEqual(rc, 0)
        m.assert_not_called()

    def test_run_aur_check_reports_skip_when_disabled(self):
        result = p7.run_aur_check()
        self.assertEqual(result["status"], "SKIP")
        self.assertIn("opt-in", result["message"])

    def test_run_apply_proceeds_when_enabled(self):
        os.environ["PITHOS_AUR"] = "yes"
        os.environ["SUDO_USER"] = "operator"
        with mock.patch.object(p7, "ensure_aur_build_user", return_value=True), \
             mock.patch.object(p7, "install_paru_helper") as mhelper, \
             mock.patch.object(p7, "run_aur_check", return_value={"status": "OK", "message": ""}), \
             mock.patch.object(p7, "log_step"):
            rc = p7.run_apply(None)
        self.assertEqual(rc, 0)
        mhelper.assert_called()  # guard released: helper install was attempted


class TestC1SkipsWhenDisabled(unittest.TestCase):
    def setUp(self):
        os.environ.pop("PITHOS_AUR", None)
        os.environ.pop("SUDO_USER", None)

    def tearDown(self):
        os.environ.pop("PITHOS_AUR", None)
        os.environ.pop("SUDO_USER", None)

    def test_install_governor_skips_when_disabled(self):
        # Disabled: returns True (skip, not fail) and never shells out.
        with mock.patch.object(p1.shutil, "which", return_value=None), \
             mock.patch.object(p1.subprocess, "run") as mrun:
            rc = p1.install_governor()
        self.assertTrue(rc)
        mrun.assert_not_called()

    def test_install_governor_attempts_when_enabled(self):
        os.environ["PITHOS_AUR"] = "yes"
        os.environ["SUDO_USER"] = "operator"
        with mock.patch.object(p1.shutil, "which") as mwhich:
            mwhich.side_effect = lambda b: "/usr/bin/paru" if b in ("paru", "/usr/bin/paru") else None
            with mock.patch.object(p1.subprocess, "run") as mrun:
                mrun.return_value = mock.Mock(returncode=0, stdout="", stderr="")
                rc = p1.install_governor()
        self.assertTrue(rc)
        mrun.assert_called()  # guard released: helper install was attempted


class TestEnableAurFlagCli(unittest.TestCase):
    def test_install_help_lists_enable_aur(self):
        out = subprocess.run(
            [sys.executable, str(REPO / "bin" / "pithos"), "install", "--help"],
            capture_output=True, text=True, timeout=60,
        )
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("--enable-aur", out.stdout)

    def test_enable_aur_is_accepted_by_install(self):
        # Must not raise "unrecognized arguments" for --enable-aur.
        out = subprocess.run(
            [sys.executable, str(REPO / "bin" / "pithos"), "install",
             "--enable-aur", "--dry-run", "--help"],
            capture_output=True, text=True, timeout=60,
        )
        self.assertNotIn("unrecognized arguments", out.stderr, out.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
