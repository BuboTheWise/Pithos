#!/usr/bin/env python3
"""Tests: B7 AUR build-user contract (AUR-2, rev 2026-12-31).

The installer must never create a user: builds run as the invoking logged-in
user ($SUDO_USER), with PITHOS_AUR_BUILD_USER as an explicit override (the
offline OS builder names its account this way). Root is refused. No username
is pre-defined anywhere.

Run: python3 tests/test_pithos_b7_build_user.py
"""
import importlib
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "bin"))

p7 = importlib.import_module("pithos_b7_checks")


def clean_env(monkeypatch=None):
    for var in ("PITHOS_AUR_BUILD_USER", "SUDO_USER"):
        os.environ.pop(var, None)


class TestResolutionOrder(unittest.TestCase):
    def setUp(self):
        clean_env()

    def tearDown(self):
        clean_env()

    def test_env_override_wins_over_sudo_user(self):
        os.environ["SUDO_USER"] = "operator"
        os.environ["PITHOS_AUR_BUILD_USER"] = "pithos"
        self.assertEqual(p7.get_aur_build_user(), "pithos")

    def test_sudo_user_used_when_no_override(self):
        os.environ["SUDO_USER"] = "operator"
        self.assertEqual(p7.get_aur_build_user(), "operator")

    def test_getpass_fallback_for_non_root(self):
        with mock.patch("getpass.getuser", return_value="operator"):
            self.assertEqual(p7.get_aur_build_user(), "operator")

    def test_root_refused_without_override(self):
        # euid 0, no SUDO_USER, no override -> no build user (root refused)
        with mock.patch("os.geteuid", return_value=0):
            self.assertIsNone(p7.get_aur_build_user())

    def test_root_override_refused(self):
        os.environ["PITHOS_AUR_BUILD_USER"] = "root"
        self.assertIsNone(p7.get_aur_build_user())

    def test_blank_sudo_user_ignored(self):
        os.environ["SUDO_USER"] = ""
        with mock.patch("getpass.getuser", return_value="operator"):
            self.assertEqual(p7.get_aur_build_user(), "operator")


class TestNoUseradd(unittest.TestCase):
    def test_module_never_calls_useradd_or_userdel(self):
        src = Path(p7.__file__).read_text()
        self.assertNotIn('"useradd"', src)
        self.assertNotIn("'useradd'", src)
        self.assertNotIn('"userdel"', src)
        self.assertNotIn("'userdel'", src)

    def test_no_predefined_username_constant(self):
        src = Path(p7.__file__).read_text()
        self.assertNotIn('AUR_USER =', src)
        self.assertNotIn('"pithos-aur"', src)

    def test_ensure_is_idempotent(self):
        clean_env()
        os.environ["PITHOS_AUR_BUILD_USER"] = "pithos"
        with mock.patch.object(p7, "get_aur_build_home", return_value="/home/pithos"), \
             mock.patch("os.makedirs") as makedirs, \
             mock.patch("os.chmod"):
            self.assertTrue(p7.ensure_aur_build_user())
            self.assertTrue(p7.ensure_aur_build_user())  # second run: same effect
        created = [c.args[0] for c in makedirs.call_args_list]
        self.assertTrue(all(d.endswith(".cache/pithos/aur") for d in created),
                        f"build dir must be under the invoking user's home: {created}")

    def test_ensure_fails_when_user_missing(self):
        clean_env()
        os.environ["PITHOS_AUR_BUILD_USER"] = "ghost"
        with mock.patch.object(p7, "get_aur_build_home", return_value=None):
            self.assertFalse(p7.ensure_aur_build_user())


class TestBuildDirLocation(unittest.TestCase):
    def test_under_invoking_user_home(self):
        clean_env()
        os.environ["PITHOS_AUR_BUILD_USER"] = "operator"
        with mock.patch.object(p7, "get_aur_build_home", return_value="/home/operator"):
            d = p7.get_aur_build_dir("operator")
        self.assertEqual(d, "/home/operator/.cache/pithos/aur")


if __name__ == "__main__":
    unittest.main(verbosity=2)
