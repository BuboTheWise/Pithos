#!/usr/bin/env bash
# pithos-usb-flash.sh — write a verified CachyOS ISO plus a PITHOS-PAYLOAD
# partition onto a USB block device or a rootless --image-file.
# Refuses the host OS disk. Never assumes the host is a Pithos box.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERIFY="$SCRIPT_DIR/pithos-offline-verify.sh"

ISO=""
ISO_SHA=""
PAYLOAD=""
PUBKEY=""
SIGN_METHOD="ssh"
DEVICE=""
IMAGE_FILE=""
IMAGE_SIZE_MB=64
YES=0
DRY_RUN=0
WORKDIR=""

die() { echo "pithos-usb-flash: ERROR: $*" >&2; exit 1; }
refuse() { echo "pithos-usb-flash: REFUSED: $*" >&2; exit 2; }
log() { echo "pithos-usb-flash: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-usb-flash.sh --iso <cachy.iso> --iso-sha256 <hex> \
      --payload <signed-payload-dir> --pubkey <key.pub> \
      --device /dev/sdX --yes
  tools/pithos-usb-flash.sh --iso <cachy.iso> --iso-sha256 <hex> \
      --payload <signed-payload-dir> --pubkey <key.pub> \
      --image-file <path> [--image-size-mb 64]

Writes the verified ISO at the start of the target, then a dedicated
PITHOS-PAYLOAD filesystem image after the ISO. --image-file needs no root
and is the laptop/CI test path. --dry-run prints the plan and writes nothing.

Safety:
  - refuses the host root/OS disk
  - requires --yes together with --device
  - verifies the payload with pithos-offline-verify.sh before and after the write
EOF
}

need_arg() { [ "$#" -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --iso) need_arg "$@"; ISO="$2"; shift 2 ;;
    --iso-sha256) need_arg "$@"; ISO_SHA="$2"; shift 2 ;;
    --payload) need_arg "$@"; PAYLOAD="$2"; shift 2 ;;
    --pubkey) need_arg "$@"; PUBKEY="$2"; shift 2 ;;
    --sign-method) need_arg "$@"; SIGN_METHOD="$2"; shift 2 ;;
    --device) need_arg "$@"; DEVICE="$2"; shift 2 ;;
    --image-file) need_arg "$@"; IMAGE_FILE="$2"; shift 2 ;;
    --image-size-mb) need_arg "$@"; IMAGE_SIZE_MB="$2"; shift 2 ;;
    --yes) YES=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

[ -n "$ISO" ] || die "--iso is required"
[ -n "$ISO_SHA" ] || die "--iso-sha256 is required"
[ -n "$PAYLOAD" ] || die "--payload is required"
[ -n "$PUBKEY" ] || die "--pubkey is required"
[[ "$ISO_SHA" =~ ^[0-9a-f]{64}$ ]] || die "--iso-sha256 must be 64 lowercase hex characters"
[ -f "$ISO" ] || die "ISO not found: $ISO"
[ -d "$PAYLOAD" ] || die "payload directory not found: $PAYLOAD"
[ -f "$PUBKEY" ] || die "public key not found: $PUBKEY"
[ -x "$VERIFY" ] || [ -f "$VERIFY" ] || die "verifier not found: $VERIFY"
if [ -n "$DEVICE" ] && [ -n "$IMAGE_FILE" ]; then
  die "pass either --device or --image-file, not both"
fi
if [ -z "$DEVICE" ] && [ -z "$IMAGE_FILE" ]; then
  die "pass --device /dev/sdX or --image-file <path>"
fi

"$SCRIPT_DIR/pithos-offline-prereqs.sh" --mode flash >/dev/null || die "missing host tools; run tools/pithos-offline-prereqs.sh --mode flash"

GOT_ISO="$(sha256sum "$ISO" | cut -d' ' -f1)"
[ "$GOT_ISO" = "$ISO_SHA" ] || refuse "ISO SHA-256 mismatch: expected $ISO_SHA, got $GOT_ISO"

log "verifying signed payload before any write"
bash "$VERIFY" --image-dir "$PAYLOAD" --pubkey "$PUBKEY" --sign-method "$SIGN_METHOD" \
  || refuse "payload verification failed; nothing was written"

root_disk() {
  local src pk
  src="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
  [ -n "$src" ] || return 1
  src="$(readlink -f "$src" 2>/dev/null || printf '%s' "$src")"
  pk="$(lsblk -n -o PKNAME "$src" 2>/dev/null | head -n1 || true)"
  if [ -n "$pk" ]; then
    printf '/dev/%s\n' "$pk"
  else
    printf '%s\n' "$src"
  fi
}

if [ -n "$DEVICE" ]; then
  [ -b "$DEVICE" ] || die "--device is not a block device: $DEVICE"
  ROOT_DISK="$(root_disk || true)"
  DEV_REAL="$(readlink -f "$DEVICE")"
  if [ -n "$ROOT_DISK" ]; then
    ROOT_REAL="$(readlink -f "$ROOT_DISK")"
    if [ "$DEV_REAL" = "$ROOT_REAL" ]; then
      refuse "refusing to write the host OS disk $DEVICE"
    fi
    # Also refuse a partition of the root disk.
    DEV_PK="$(lsblk -n -o PKNAME "$DEV_REAL" 2>/dev/null | head -n1 || true)"
    if [ -n "$DEV_PK" ] && [ "/dev/$DEV_PK" = "$ROOT_REAL" ]; then
      refuse "refusing to write a partition of the host OS disk ($DEVICE)"
    fi
  fi
  if [ "$YES" -ne 1 ] && [ "$DRY_RUN" -ne 1 ]; then
    die "refusing to write $DEVICE without --yes"
  fi
fi

ISO_BYTES="$(stat -c %s "$ISO")"
ALIGN=$((1024 * 1024))
PAYLOAD_OFFSET=$(( (ISO_BYTES + ALIGN - 1) / ALIGN * ALIGN ))

log "ISO $ISO ($ISO_BYTES bytes, sha256 $ISO_SHA)"
log "payload offset $PAYLOAD_OFFSET (label PITHOS-PAYLOAD)"
if [ -n "$DEVICE" ]; then
  log "target device $DEVICE"
else
  log "target image file $IMAGE_FILE (${IMAGE_SIZE_MB} MiB)"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: nothing written"
  exit 0
fi

WORKDIR="$(mktemp -d)"
cleanup() { [ -n "$WORKDIR" ] && rm -rf "$WORKDIR"; }
trap cleanup EXIT

PAYLOAD_IMG="$WORKDIR/payload.ext4"
# Size the payload filesystem from the payload tree plus slack.
PAYLOAD_KB="$(du -sk "$PAYLOAD" | awk '{print $1}')"
FS_KB=$((PAYLOAD_KB + 8192))
[ "$FS_KB" -ge 16384 ] || FS_KB=16384
dd if=/dev/zero of="$PAYLOAD_IMG" bs=1024 count="$FS_KB" status=none
mkfs.ext4 -q -F -L PITHOS-PAYLOAD -d "$PAYLOAD" "$PAYLOAD_IMG"

write_layout() {
  local target="$1"
  dd if="$ISO" of="$target" bs=1M conv=notrunc status=none
  dd if="$PAYLOAD_IMG" of="$target" bs=1M seek=$((PAYLOAD_OFFSET / (1024 * 1024))) conv=notrunc status=none
}

if [ -n "$IMAGE_FILE" ]; then
  mkdir -p "$(dirname "$IMAGE_FILE")"
  NEED_MB=$(( (PAYLOAD_OFFSET / (1024 * 1024)) + (FS_KB / 1024) + 2 ))
  if [ "$IMAGE_SIZE_MB" -lt "$NEED_MB" ]; then
    IMAGE_SIZE_MB="$NEED_MB"
  fi
  rm -f "$IMAGE_FILE"
  dd if=/dev/zero of="$IMAGE_FILE" bs=1M count="$IMAGE_SIZE_MB" status=none
  write_layout "$IMAGE_FILE"
  LAYOUT="${IMAGE_FILE}.pithos-layout.json"
  python3 - "$LAYOUT" "$IMAGE_FILE" "$ISO_SHA" "$PAYLOAD_OFFSET" "$FS_KB" <<'PY'
import json, sys
path, image, iso_sha, offset, fs_kb = sys.argv[1:6]
json.dump({
    "schema": "pithos-usb-layout/1",
    "image": image,
    "iso_sha256": iso_sha,
    "payload_label": "PITHOS-PAYLOAD",
    "payload_offset": int(offset),
    "payload_bytes": int(fs_kb) * 1024,
}, open(path, "w"), indent=2)
open(path, "a").write("\n")
PY
  TARGET_DESC="$IMAGE_FILE"
else
  if [ "$(id -u)" -ne 0 ]; then
    die "writing a block device requires root; re-run with sudo, or use --image-file for a laptop test"
  fi
  write_layout "$DEVICE"
  TARGET_DESC="$DEVICE"
  LAYOUT=""
fi

# Post-flash verify: extract the payload filesystem and re-run the verifier.
EXTRACT="$WORKDIR/extract"
mkdir -p "$EXTRACT"
if [ -n "$IMAGE_FILE" ]; then
  PAYLOAD_SLICE="$WORKDIR/payload-readback.ext4"
  dd if="$IMAGE_FILE" of="$PAYLOAD_SLICE" bs=1024 skip=$((PAYLOAD_OFFSET / 1024)) count="$FS_KB" status=none
else
  PAYLOAD_SLICE="$WORKDIR/payload-readback.ext4"
  dd if="$DEVICE" of="$PAYLOAD_SLICE" bs=1024 skip=$((PAYLOAD_OFFSET / 1024)) count="$FS_KB" status=none
fi
debugfs -R "rdump / $EXTRACT" "$PAYLOAD_SLICE" >/dev/null
# debugfs rdump recreates the tree; drop lost+found if present.
rm -rf "$EXTRACT/lost+found"
bash "$VERIFY" --image-dir "$EXTRACT" --pubkey "$PUBKEY" --sign-method "$SIGN_METHOD" \
  || refuse "post-flash payload verification failed on $TARGET_DESC"

log "flash complete and verified: $TARGET_DESC"
if [ -n "${LAYOUT:-}" ]; then
  log "layout: $LAYOUT"
fi
