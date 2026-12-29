#!/usr/bin/env bats
# Wheelhouse staged onto a prepared directory, checksummed, and required by offline install.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TOOL="$REPO/tools/pithos-offline-wheelhouse.sh"
  T="$BATS_FILE_TMPDIR/wheelhouse"
  rm -rf "$T"
  mkdir -p "$T/stick/cache" "$T/wheels" "$T/pkg"
  printf 'fixture wheel\n' > "$T/wheels/fixture-1.0-py3-none-any.whl"
}

@test "wheelhouse dry-run writes nothing" {
  run bash "$TOOL" --target-usb "$T/stick" --from-wheels "$T/wheels" --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$T/stick/wheelhouse/SHA256SUMS" ]
}

@test "wheelhouse copies wheels and a second run is idempotent" {
  run bash "$TOOL" --target-usb "$T/stick" --from-wheels "$T/wheels"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/stick/wheelhouse/fixture-1.0-py3-none-any.whl" ]
  (cd "$T/stick/wheelhouse" && sha256sum -c SHA256SUMS)
  run bash "$TOOL" --target-usb "$T/stick" --from-wheels "$T/wheels"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already present"* ]]
}

@test "wheelhouse refuses a tampered wheel on the next checksum" {
  bash "$TOOL" --target-usb "$T/stick" --from-wheels "$T/wheels" >/dev/null
  echo tampered >> "$T/stick/wheelhouse/fixture-1.0-py3-none-any.whl"
  run bash -c "cd '$T/stick/wheelhouse' && sha256sum -c SHA256SUMS"
  [ "$status" -ne 0 ]
}
