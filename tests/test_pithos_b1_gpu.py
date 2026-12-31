#!/usr/bin/env python3
"""PRE-2 GPU detection for the reference BC-250 (issue #181).

The BC-250 APU reports as ``Cyan Skillfish [BC-250] [1002:13fe]`` with the
``amdgpu`` kernel driver bound. The original code ran ``lspci -nn`` (no ``-k``),
so the kernel-driver line never appeared, and its match set (``"amdgpu"`` /
``"Radeon"`` / ``"gfx1013"``) matched none of the BC-250 text — so preflight
false-negatived on the reference box itself. The fix runs ``lspci -nnk`` (exposing
the driver binding) and adds the BC-250 codename to the match set.

The stub ``lspci`` is argument-aware: called with a ``-k`` flag it prints the
full ``-nnk`` output (driver lines present); called with ``-nn`` only it prints
the bare device line (driver lines absent) — mirroring real ``lspci``. That lets
these tests fail against the old ``-nn`` code and pass against the fixed ``-nnk``
code, with no real GPU required.

Run: python3 tests/test_pithos_b1_gpu.py
"""

from __future__ import annotations

import os
import shlex
import shutil
import sys
import tempfile
import unittest
from contextlib import contextmanager
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
BIN_DIR = REPO_ROOT / "bin"
if str(BIN_DIR) not in sys.path:
    sys.path.insert(0, str(BIN_DIR))

import pithos_b1_checks as b1  # noqa: E402

BC250_BASIC = (
    "01:00.0 VGA compatible controller [0300]: "
    "Advanced Micro Devices, Inc. [AMD/ATI] Cyan Skillfish [BC-250] [1002:13fe]"
)
BC250_FULL = (
    BC250_BASIC + "\n"
    "\tSubsystem: Advanced Micro Devices, Inc. [AMD/ATI] Device [1002:145a]\n"
    "\tKernel driver in use: amdgpu\n"
    "\tKernel modules: amdgpu"
)


@contextmanager
def lspci_env(basic: str, full: str | None = None, *, missing: bool = False):
    """Put a stub ``lspci`` first on PATH, or hide the real one entirely.

    ``basic`` is what ``lspci -nn`` would print (bare device line); ``full`` is
    what ``lspci -nnk`` would print (driver lines included). If ``full`` is
    omitted it equals ``basic``. ``missing`` points PATH at an empty dir so the
    system ``lspci`` is not found. PATH is restored on exit.
    """
    old_path = os.environ.get("PATH", "")
    tmp = Path(tempfile.mkdtemp(prefix="b1-lspci-"))
    try:
        if missing:
            os.environ["PATH"] = str(tmp)
        else:
            full_body = full if full is not None else basic
            script = (
                "#!/bin/sh\n"
                'case "$*" in\n'
                f"  *k*) printf '%s\\n' {shlex.quote(full_body)} ;;\n"
                f"  *)   printf '%s\\n' {shlex.quote(basic)} ;;\n"
                "esac\n"
            )
            exe = tmp / "lspci"
            exe.write_text(script)
            os.chmod(exe, 0o755)
            os.environ["PATH"] = str(tmp) + os.pathsep + old_path
        yield
    finally:
        os.environ["PATH"] = old_path
        shutil.rmtree(tmp, ignore_errors=True)


class B1GpuDetectTests(unittest.TestCase):
    def test_bc250_real_lspci_k_is_detected(self):
        """The actual reference BC-250 box output must be recognised (the #181 fix).

        Old code (``lspci -nn`` -> basic, no driver line) has no matching marker
        and returns False; the fix (``lspci -nnk`` -> full, driver + codename)
        returns True with the PCI id.
        """
        with lspci_env(BC250_BASIC, BC250_FULL):
            ok, info = b1.check_gpu()
        self.assertTrue(ok)
        self.assertIn("1002:13FE", info)

    def test_amdgpu_driver_line_alone_is_detected(self):
        """The -k contribution alone: driver bound, no Radeon/Cyan/gfx1013 name."""
        basic = (
            "01:00.0 VGA compatible controller [0300]: "
            "Advanced Micro Devices, Inc. [AMD/ATI] Device [1002:145a]"
        )
        full = basic + "\n\tKernel driver in use: amdgpu\n\tKernel modules: amdgpu"
        with lspci_env(basic, full):
            ok, _ = b1.check_gpu()
        self.assertTrue(ok)

    def test_cyan_skillfish_codename_alone_is_detected(self):
        """The codename contribution alone: no amdgpu/Radeon/gfx1013 anywhere."""
        line = (
            "01:00.0 VGA compatible controller [0300]: "
            "AMD Cyan Skillfish [BC-250] [1002:13fe]"
        )
        with lspci_env(line):
            ok, _ = b1.check_gpu()
        self.assertTrue(ok)

    def test_radeon_naming_still_detected(self):
        """Regression guard: the previously-working Radeon case must still pass."""
        line = "00:02.0 VGA compatible controller [0300]: AMD Radeon RX 7600 [1002:7400]"
        with lspci_env(line):
            ok, _ = b1.check_gpu()
        self.assertTrue(ok)

    def test_non_amd_gpu_is_not_detected(self):
        """Negative: an Intel GPU must not be treated as the reference APU."""
        body = (
            "00:02.0 VGA compatible controller [0300]: Intel Raptor Lake-U [8086:46a7]\n"
            "\tKernel driver in use: i915"
        )
        with lspci_env(body):
            ok, _ = b1.check_gpu()
        self.assertFalse(ok)

    def test_lspci_missing_returns_unknown(self):
        """If lspci is absent the check degrades to (False, UNKNOWN), no crash."""
        with lspci_env("", missing=True):
            ok, info = b1.check_gpu()
        self.assertFalse(ok)
        self.assertEqual(info, "UNKNOWN")


if __name__ == "__main__":
    unittest.main(verbosity=2)
