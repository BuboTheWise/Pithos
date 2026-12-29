#!/usr/bin/env bats
# Boot-side installer safety and archiso profile. No disk is erased.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  INSTALL="$REPO/bin/pithos-usb-install"
  T="$BATS_FILE_TMPDIR/archiso"
  rm -rf "$T"
  mkdir -p "$T"
}

@test "archiso profile launches the installer and includes the live packages" {
  [ -f "$REPO/archiso/pithos/profiledef.sh" ]
  [ -f "$REPO/archiso/pithos/packages.x86_64" ]
  [ -f "$REPO/archiso/pithos/efiboot/loader/entries/01-pithos-linux.conf" ]
  grep -q pithos-usb-install "$REPO/archiso/pithos/airootfs/etc/systemd/system/pithos-usb-install.service"
  grep -q pithos-usb-install-smoke "$REPO/archiso/pithos/airootfs/etc/systemd/system/pithos-usb-install-smoke.service"
  grep -qx python "$REPO/archiso/pithos/packages.x86_64"
  grep -qx mkinitcpio-archiso "$REPO/archiso/pithos/packages.x86_64"
  grep -qx pacman "$REPO/archiso/pithos/packages.x86_64"
}

@test "archiso build dry-run writes nothing" {
  run bash "$REPO/tools/pithos-archiso-build.sh" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry-run"* ]]
}

@test "installer devices --json never auto-picks a disk" {
  run python3 "$INSTALL" devices --json
  [ "$status" -eq 0 ]
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert "human_command" in d and "next_command" in d; assert d["step"]=="devices"' "$output"
}

@test "install without --disk and --yes is refused" {
  run python3 "$INSTALL" install --json
  [ "$status" -eq 2 ]
  [[ "$output" == *"never auto-picked"* ]]
}

@test "plan without --disk is refused" {
  run python3 "$INSTALL" plan --json
  [ "$status" -eq 2 ]
}

@test "verify without a mounted payload fails closed" {
  run python3 "$INSTALL" verify --pubkey "$T/missing.pub" --json
  [ "$status" -eq 2 ]
}

@test "install checkpoint is written atomically and survives a reload" {
  mkdir -p "$T/payload/.pithos-usb"
  python3 - "$REPO/bin/pithos-usb-install" "$T/payload" <<'PY'
import importlib.machinery, sys
loader = importlib.machinery.SourceFileLoader("installer", sys.argv[1])
mod = loader.load_module()
mod.mark_stage(sys.argv[2], "/dev/nvme0n1", "partition")
data = mod.load_checkpoint(sys.argv[2])
assert data["disk"] == "/dev/nvme0n1"
assert data["done"] == ["partition"]
assert mod.stage_done(sys.argv[2], "/dev/nvme0n1", "partition")
assert not mod.stage_done(sys.argv[2], "/dev/nvme0n1", "format")
PY
  [ -f "$T/payload/.pithos-usb/install.json" ]
  [ ! -e "$T/payload/.pithos-usb/install.tmp" ]
}

@test "collect-logs writes onto the payload" {
  mkdir -p "$T/payload"
  run env PITHOS_OFFLINE_PAYLOAD="$T/payload" python3 "$INSTALL" collect-logs --json
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  ls "$T/payload/logs"/install-*.txt
}
