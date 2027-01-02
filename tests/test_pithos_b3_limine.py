#!/usr/bin/env python3
"""B3 Limine happy path (SYS-3) — apply_to_limine.

The live BC-250 layout is Limine. The B3 editor must token-aware-merge the
dot-form tokens into the KERNEL_CMDLINE[default] line of the PERSISTENT file
/etc/default/limine (never the generated /boot/limine/cmdline.txt), then run
limine-mkinitcpio. Guarantees under test:

  * a KERNEL_CMDLINE[default] line missing the tokens gets all three, with
    pre-existing tokens kept byte-identical (dot-form, not UPPERCASE);
  * a converged file is a true no-op — no write, no rebuild (idempotency);
  * stale token values are replaced in place, never duplicated;
  * a per-kernel KERNEL_CMDLINE["..."] line that would shadow the default is
    merged to the same converged values;
  * a file with no KERNEL_CMDLINE[default] line gets one appended.

The stub limine-mkinitcpio records each invocation so a rebuild is observable.

Run: python3 tests/test_pithos_b3_limine.py
"""

from __future__ import annotations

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

import pithos_b3_checks as b3  # noqa: E402

TOKENS = {
    "ttm.pages_limit": "3959290",
    "ttm.page_pool_size": "3959290",
    "amdgpu.gttsize": "15466",
}


@contextmanager
def limine_env(content: str | None):
    """Point PITHOS_LIMINE_DEFAULT at a temp /etc/default/limine fixture and
    put a recording stub limine-mkinitcpio first on PATH.

    ``content`` is the initial /etc/default/limine body (None = file absent).
    Yields (fake_default_path, rebuild_marker). Env is restored on exit.
    """
    old_override = os.environ.get("PITHOS_LIMINE_DEFAULT")
    old_path = os.environ.get("PATH", "")
    tmp = Path(tempfile.mkdtemp(prefix="b3-limine-"))
    fake = tmp / "limine"
    if content is not None:
        fake.write_text(content)
    bin_dir = tmp / "bin"
    bin_dir.mkdir()
    marker = tmp / "rebuilds"
    stub = bin_dir / "limine-mkinitcpio"
    stub.write_text("#!/bin/sh\nprintf 'x\\n' >> '%s'\n" % marker)
    os.chmod(stub, 0o755)
    try:
        os.environ["PITHOS_LIMINE_DEFAULT"] = str(fake)
        os.environ["PATH"] = str(bin_dir) + os.pathsep + old_path
        yield fake, marker
    finally:
        if old_override is None:
            os.environ.pop("PITHOS_LIMINE_DEFAULT", None)
        else:
            os.environ["PITHOS_LIMINE_DEFAULT"] = old_override
        os.environ["PATH"] = old_path


def _rebuild_count(marker: Path) -> int:
    if not marker.exists():
        return 0
    return len(marker.read_text().splitlines())


class B3LimineApplyTests(unittest.TestCase):
    def test_fresh_default_line_gets_dot_form_tokens(self):
        """A KERNEL_CMDLINE[default] without the tokens gets all three;
        pre-existing tokens are preserved; limine-mkinitcpio is invoked."""
        content = (
            "# /etc/default/limine\n"
            'KERNEL_CMDLINE[default]="quiet nowatchdog splash rw"\n'
            'MODULE_PATH[default]="boot():/vmlinuz-linux#sha256:abc"\n'
        )
        with limine_env(content) as (fake, marker):
            b3.apply_to_limine(TOKENS)
            line = b3._limine_default_line_value(fake.read_text())
            self.assertIn("ttm.pages_limit=3959290", line)
            self.assertIn("ttm.page_pool_size=3959290", line)
            self.assertIn("amdgpu.gttsize=15466", line)
            # pre-existing tokens kept byte-identical
            for tok in ("quiet", "nowatchdog", "splash", "rw"):
                self.assertIn(tok, line)
            # dot-form, not UPPERCASE env keys
            self.assertNotIn("TTM_PAGES_LIMIT", line)
            # rebuild ran
            self.assertEqual(_rebuild_count(marker), 1)

    def test_converged_file_is_noop(self):
        """A file already holding all tokens at the same values is a true
        no-op: no rewrite, no rebuild. This is the idempotency guarantee."""
        content = (
            'KERNEL_CMDLINE[default]="quiet ttm.pages_limit=3959290 '
            'ttm.page_pool_size=3959290 amdgpu.gttsize=15466"\n'
        )
        with limine_env(content) as (fake, marker):
            before = fake.read_text()
            b3.apply_to_limine(TOKENS)
            self.assertEqual(fake.read_text(), before,
                             "converged file must not be rewritten")
            self.assertEqual(_rebuild_count(marker), 0,
                             "converged file must not trigger a rebuild")

    def test_stale_values_replaced_not_duplicated(self):
        """Tokens present with stale values are replaced in place; no
        duplicate tokens; other tokens preserved."""
        content = (
            'KERNEL_CMDLINE[default]="quiet ttm.pages_limit=4194304 '
            'ttm.page_pool_size=4194304 amdgpu.gttsize=1073741824"\n'
        )
        with limine_env(content) as (fake, marker):
            b3.apply_to_limine(TOKENS)
            line = b3._limine_default_line_value(fake.read_text())
            self.assertIn("ttm.pages_limit=3959290", line)
            self.assertNotIn("ttm.pages_limit=4194304", line)
            self.assertIn("ttm.page_pool_size=3959290", line)
            self.assertIn("amdgpu.gttsize=15466", line)
            self.assertNotIn("amdgpu.gttsize=1073741824", line)
            self.assertIn("quiet", line)
            # no duplicate tokens
            self.assertEqual(line.count("ttm.pages_limit="), 1)
            self.assertEqual(line.count("ttm.page_pool_size="), 1)
            self.assertEqual(line.count("amdgpu.gttsize="), 1)
            # rebuild ran (the file actually changed)
            self.assertEqual(_rebuild_count(marker), 1)

    def test_per_kernel_shadow_line_also_fixed(self):
        """A per-kernel KERNEL_CMDLINE["..."] line that would shadow the
        default is merged to the same converged values."""
        content = (
            'KERNEL_CMDLINE[default]="quiet ttm.pages_limit=3959290 '
            'ttm.page_pool_size=3959290 amdgpu.gttsize=15466"\n'
            'KERNEL_CMDLINE["linux-cachyos"]="quiet ttm.pages_limit=4194304"\n'
        )
        with limine_env(content) as (fake, marker):
            b3.apply_to_limine(TOKENS)
            text = fake.read_text()
            per_kernel = [l for l in text.splitlines()
                          if 'KERNEL_CMDLINE["linux-cachyos"]' in l]
            self.assertTrue(per_kernel, "per-kernel line must survive")
            self.assertIn("ttm.pages_limit=3959290", per_kernel[0])
            self.assertNotIn("ttm.pages_limit=4194304", per_kernel[0])

    def test_missing_default_line_appends_one(self):
        """A /etc/default/limine with no KERNEL_CMDLINE[default] gets one
        appended holding all tokens."""
        content = ('# /etc/default/limine\n'
                   'MODULE_PATH[default]="boot():/vmlinuz#sha256:abc"\n')
        with limine_env(content) as (fake, marker):
            b3.apply_to_limine(TOKENS)
            line = b3._limine_default_line_value(fake.read_text())
            self.assertIsNotNone(line)
            self.assertIn("ttm.pages_limit=3959290", line)
            self.assertIn("ttm.page_pool_size=3959290", line)
            self.assertIn("amdgpu.gttsize=15466", line)
            self.assertEqual(_rebuild_count(marker), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
