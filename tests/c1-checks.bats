#!/usr/bin/env bats
# C1 checks -- GOV-3 700 mV floor guard (ensure_700mv_floor).
#
# Regression test for the bug where the guard dropped each safe-point's
# `frequency =` line and merged consecutive [[safe-points]] blocks, writing
# INVALID TOML (tomllib: "Cannot overwrite a value"). See GOV-3:
#   "No [[safe-points]] voltage below 700 mV. A fixture config at 650 mV
#    becomes 700 mV with a WARN, the file is backed up, and only that value
#    changes. A config at 750 mV is left alone."
#
# The guard is a pure config transform, so these tests need no GPU.

SCRIPT_DIR="${BATS_TEST_DIRNAME:-.}"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# --- Case 1: 650 mV safe-point raised to 700 (WARN + backup), 750 unchanged ---
@test "c1 GOV-3: sub-700 mV safe-point raised to 700, 750 mV left alone, blocks kept" {
  run python3 - "$PITHOS_ROOT" <<'PYEOF'
import sys, os, tempfile, shutil
sys.path.insert(0, sys.argv[1] + "/bin")
from pithos_c1_checks import ensure_700mv_floor
import tomllib

fixture = "\n".join([
    "[governor]",
    "frequency-range = [1000, 1850]",
    "",
    "[[safe-points]]",
    "frequency = 600",
    "voltage   = 650",
    "",
    "[[safe-points]]",
    "frequency = 1000",
    "voltage   = 750",
    "",
])
assert tomllib.loads(fixture), "input fixture must be valid TOML"

d = tempfile.mkdtemp()
try:
    p = os.path.join(d, "config.toml")
    with open(p, "w") as f:
        f.write(fixture)

    modified, out = ensure_700mv_floor(fixture, p)

    # The guard detected a sub-700 mV safe-point and reported a change.
    assert modified is True, f"expected modified=True, got {modified}"
    # A backup of the original was written.
    assert os.path.exists(p + ".backup"), "backup file was not created"
    # The 650 mV value is gone; a 700 mV value is present; 750 mV preserved.
    assert "650" not in out, f"650 mV should be gone:\n{out}"
    assert "700" in out, f"700 mV should be present:\n{out}"
    assert "750" in out, f"750 mV should be preserved:\n{out}"
    # Both frequency lines survive (the dropped-`frequency` bug).
    assert "frequency = 600" in out, f"frequency=600 dropped:\n{out}"
    assert "frequency = 1000" in out, f"frequency=1000 dropped:\n{out}"
    # The two blocks are NOT merged (the merged-blocks bug).
    assert out.count("[[safe-points]]") == 2, f"blocks were merged:\n{out}"
    # The result parses as valid TOML.
    parsed = tomllib.loads(out)
    sp = {int(x["frequency"]): int(x["voltage"]) for x in parsed["safe-points"]}
    assert sp == {600: 700, 1000: 750}, f"unexpected safe-points: {sp}"
    print("GUARD-OK")
finally:
    shutil.rmtree(d, ignore_errors=True)
PYEOF
  [[ $status -eq 0 ]]
  # A WARN about the raise must have been emitted.
  [[ "$output" =~ WARN ]]
}

# --- Case 2: a config already at >= 700 mV is left completely alone ---
@test "c1 GOV-3: all-safe-points >= 700 mV -> unchanged, no backup" {
  run python3 - "$PITHOS_ROOT" <<'PYEOF'
import sys, os, tempfile, shutil
sys.path.insert(0, sys.argv[1] + "/bin")
from pithos_c1_checks import ensure_700mv_floor
import tomllib

only_high = "[[safe-points]]\nfrequency = 1000\nvoltage   = 750\n"
d = tempfile.mkdtemp()
try:
    p = os.path.join(d, "config.toml")
    with open(p, "w") as f:
        f.write(only_high)
    modified, out = ensure_700mv_floor(only_high, p)
    assert modified is False, f"expected no change, got modified=True\n{out}"
    assert out.strip() == only_high.strip(), "content changed unexpectedly"
    assert not os.path.exists(p + ".backup"), "backup created but nothing changed"
    print("GUARD-OK")
finally:
    shutil.rmtree(d, ignore_errors=True)
PYEOF
  [[ $status -eq 0 ]]
}

# --- Case 3: multiple sub-700 mV safe-points are all raised, backup once ---
@test "c1 GOV-3: multiple sub-700 mV safe-points all raised to 700" {
  run python3 - "$PITHOS_ROOT" <<'PYEOF'
import sys, os, tempfile, shutil
sys.path.insert(0, sys.argv[1] + "/bin")
from pithos_c1_checks import ensure_700mv_floor
import tomllib

both_low = "\n".join([
    "[[safe-points]]",
    "frequency = 600",
    "voltage = 650",
    "[[safe-points]]",
    "frequency = 700",
    "voltage = 680",
    "",
])
d = tempfile.mkdtemp()
try:
    p = os.path.join(d, "config.toml")
    with open(p, "w") as f:
        f.write(both_low)
    modified, out = ensure_700mv_floor(both_low, p)
    assert modified is True
    assert os.path.exists(p + ".backup")
    parsed = tomllib.loads(out)  # valid TOML
    sp = {int(x["frequency"]): int(x["voltage"]) for x in parsed["safe-points"]}
    assert sp == {600: 700, 700: 700}, f"unexpected safe-points: {sp}"
    assert out.count("[[safe-points]]") == 2, f"blocks merged:\n{out}"
    print("GUARD-OK")
finally:
    shutil.rmtree(d, ignore_errors=True)
PYEOF
  [[ $status -eq 0 ]]
}
