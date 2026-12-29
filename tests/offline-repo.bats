#!/usr/bin/env bats
# Local pacman repo staged onto a prepared stick.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  PREP="$REPO/tools/pithos-usb-prepare.sh"
  BUILDER="$REPO/tools/pithos-offline-repo.sh"
  T="$BATS_FILE_TMPDIR/repo"
  rm -rf "$T"
  mkdir -p "$T/pkgs" "$T/mnt"
  printf 'fixture\n' > "$T/pkgs/vulkan-tools-1.0-1-x86_64.pkg.tar.zst"
}

teardown() {
  if [ -n "${MNT:-}" ] && findmnt -n "$MNT" >/dev/null 2>&1; then
    sudo umount "$MNT" || true
  fi
  if [ -f "$T/usb.img" ]; then
    loop="$(losetup -j "$T/usb.img" | awk -F: '{print $1}')"
    if [ -n "$loop" ]; then
      sudo losetup -d "$loop" || true
    fi
  fi
}

@test "repo --dry-run writes nothing" {
  MNT="$T/mnt"
  run sudo bash "$PREP" --image-file "$T/usb.img" --image-size-mb 128 --mountpoint "$MNT"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run "$BUILDER" --target-usb "$MNT" --from-packages "$T/pkgs" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$MNT/repo/pithos-offline.db" ]
}

@test "repo --from-packages writes the repo onto the stick" {
  MNT="$T/mnt"
  run sudo bash "$PREP" --image-file "$T/usb.img" --image-size-mb 128 --mountpoint "$MNT"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run "$BUILDER" --target-usb "$MNT" --from-packages "$T/pkgs"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$MNT/repo/vulkan-tools-1.0-1-x86_64.pkg.tar.zst" ]
  [ -f "$MNT/repo/SHA256SUMS" ]
  [ -f "$MNT/repo/pithos-offline.db" ] || [ -f "$MNT/repo/pithos-offline.db.tar.gz" ]
}
