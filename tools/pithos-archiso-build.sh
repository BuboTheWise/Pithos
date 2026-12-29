#!/usr/bin/env bash
# Build the Pithos archiso image onto the installer stick.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
OUT_DIR=""
DRY_RUN=0

die() { echo "pithos-archiso-build: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-archiso-build: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --target-usb) TARGET_USB="${2:-}"; shift 2 ;;
    --out-dir) OUT_DIR="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h)
      echo "Usage: tools/pithos-archiso-build.sh --target-usb <mount|device> [--dry-run]"
      exit 0
      ;;
    *) die "unknown argument: $1" ;;
  esac
done

PROFILE="$REPO_ROOT/archiso/pithos"
[ -f "$PROFILE/profiledef.sh" ] || die "archiso profile missing"
[ -x "$REPO_ROOT/bin/pithos-usb-install" ] || die "pithos-usb-install is missing"

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would build $PROFILE and write the ISO onto the stick"
  exit 0
fi

command -v mkarchiso >/dev/null || die "mkarchiso is required; build the live image on an Arch or CachyOS host"
if [ -n "$OUT_DIR" ]; then
  WORK="${TMPDIR:-/tmp}/pithos-archiso"
  OUT="$OUT_DIR"
else
  [ -n "$TARGET_USB" ] || die "--target-usb is required"
  MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
  [ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD"
  pithos_usb_set_tmpdir "$MOUNT"
  WORK="$MOUNT/cache/archiso"
  OUT="$MOUNT/cache/iso"
fi
mkdir -p "$WORK" "$OUT" "$PROFILE/airootfs/usr/local/bin"
install -m 0755 "$REPO_ROOT/bin/pithos-usb-install" "$PROFILE/airootfs/usr/local/bin/pithos-usb-install"
chmod 0755 "$PROFILE/airootfs/usr/local/bin/pithos-usb-install-smoke"
mkarchiso -v -w "$WORK" -o "$OUT" "$PROFILE"
ISO_BUILT="$(find "$OUT" -maxdepth 1 -type f -name 'pithos-offline-*.iso' | sort | tail -n1 || true)"
[ -n "$ISO_BUILT" ] || die "mkarchiso did not write a pithos-offline ISO"
sha256sum "$ISO_BUILT" | awk '{print $1}' > "$ISO_BUILT.sha256.part"
mv "$ISO_BUILT.sha256.part" "$ISO_BUILT.sha256"
log "wrote the live ISO under $OUT"
