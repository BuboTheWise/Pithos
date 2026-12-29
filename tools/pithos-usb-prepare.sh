#!/usr/bin/env bash
# pithos-usb-prepare.sh — partition the installer stick once and mount
# PITHOS-PAYLOAD. Downloads then land on the stick, not the laptop system disk.
# Refuses the host OS disk. Idempotent unless --wipe is given.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

ORIG_ARGS=("$@")
DEVICE=""
IMAGE_FILE=""
IMAGE_SIZE_MB=256
MOUNTPOINT=""
ISO_AREA_MIB="$PITHOS_ISO_AREA_MIB_DEFAULT"
ISO_AREA_SET=0
YES=0
WIPE=0
DRY_RUN=0
JSON=0

die() { echo "pithos-usb-prepare: ERROR: $*" >&2; exit 1; }
refuse() { echo "pithos-usb-prepare: REFUSED: $*" >&2; exit 2; }
log() { echo "pithos-usb-prepare: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-usb-prepare.sh --device /dev/sdX --yes [--wipe]
  tools/pithos-usb-prepare.sh --image-file <path> [--image-size-mb 256] [--wipe]

Partitions the stick once:
  1. PITHOS-ISO   ISO area sized for the pinned CachyOS ISO plus headroom
  2. PITHOS-PAYLOAD  ext4 data partition for cache, models, repos and the signed payload

ext4 is used because model files exceed 4 GiB (FAT32 cannot) and the CachyOS
live session mounts ext4 out of the box.

Re-running remounts an already prepared stick and does not erase a partial
payload unless --wipe is given. --dry-run prints the plan and writes nothing.
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --device) need_arg "$@"; DEVICE="$2"; shift 2 ;;
    --image-file) need_arg "$@"; IMAGE_FILE="$2"; shift 2 ;;
    --image-size-mb) need_arg "$@"; IMAGE_SIZE_MB="$2"; shift 2 ;;
    --mountpoint) need_arg "$@"; MOUNTPOINT="$2"; shift 2 ;;
    --iso-area-mib) need_arg "$@"; ISO_AREA_MIB="$2"; ISO_AREA_SET=1; shift 2 ;;
    --yes) YES=1; shift ;;
    --wipe) WIPE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --json) JSON=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

if [ -n "$DEVICE" ] && [ -n "$IMAGE_FILE" ]; then
  die "pass either --device or --image-file, not both"
fi
if [ -z "$DEVICE" ] && [ -z "$IMAGE_FILE" ]; then
  die "pass --device /dev/sdX or --image-file <path>"
fi

"$SCRIPT_DIR/pithos-offline-prereqs.sh" --mode prepare >/dev/null \
  || die "missing host tools; run tools/pithos-offline-prereqs.sh --mode prepare"

LOOP=""
TARGET=""
PAYLOAD_PART=""
ISO_PART=""

cleanup_loop_keep_mount() {
  return 0
}

if [ -n "$DEVICE" ]; then
  [ -b "$DEVICE" ] || die "--device is not a block device: $DEVICE"
  if ! pithos_usb_refuse_host_disk "$DEVICE"; then
    refuse "refusing to write the host OS disk $DEVICE"
  fi
  if [ "$YES" -ne 1 ] && [ "$DRY_RUN" -ne 1 ]; then
    die "refusing to prepare $DEVICE without --yes"
  fi
  TARGET="$DEVICE"
else
  TARGET="$IMAGE_FILE"
  if [ "$ISO_AREA_SET" -eq 0 ] && [ "$IMAGE_SIZE_MB" -lt $((ISO_AREA_MIB + 64)) ]; then
    ISO_AREA_MIB=$((IMAGE_SIZE_MB / 4))
    [ "$ISO_AREA_MIB" -ge 8 ] || ISO_AREA_MIB=8
  fi
fi

already_prepared() {
  local dev="$1" part
  part="$(pithos_usb_payload_part_for_device "$dev" || true)"
  [ -n "$part" ]
}

ensure_loop_node() {
  local dev="$1" num
  [ -n "$dev" ] || return 1
  if [ -b "$dev" ]; then
    return 0
  fi
  num="${dev#/dev/loop}"
  [[ "$num" =~ ^[0-9]+$ ]] || return 1
  if [ "$(id -u)" -eq 0 ]; then
    mknod -m 0660 "$dev" b 7 "$num" 2>/dev/null || true
  else
    sudo mknod -m 0660 "$dev" b 7 "$num" 2>/dev/null || true
  fi
  [ -b "$dev" ]
}

attach_image() {
  [ -n "$IMAGE_FILE" ] || return 0
  mkdir -p "$(dirname "$IMAGE_FILE")"
  if [ ! -f "$IMAGE_FILE" ] || [ "$WIPE" -eq 1 ]; then
    rm -f "$IMAGE_FILE"
    truncate -s "${IMAGE_SIZE_MB}M" "$IMAGE_FILE"
  fi
  if [ ! -e /dev/loop-control ]; then
    modprobe loop 2>/dev/null || sudo modprobe loop 2>/dev/null || true
  fi
  existing="$(losetup -j "$IMAGE_FILE" | awk -F: 'NR==1 {print $1}')"
  if [ -n "$existing" ]; then
    LOOP="$existing"
  else
    LOOP="$(losetup -f)"
    ensure_loop_node "$LOOP" || die "loop device $LOOP is not available"
    losetup --partscan "$LOOP" "$IMAGE_FILE"
  fi
  ensure_loop_node "$LOOP" || die "loop device $LOOP is not available"
  TARGET="$LOOP"
}

detach_loop() {
  if [ -n "$LOOP" ]; then
    if [ -n "$MOUNTPOINT" ] && findmnt -n "$MOUNTPOINT" >/dev/null 2>&1; then
      umount "$MOUNTPOINT" 2>/dev/null || true
    fi
    losetup -d "$LOOP" 2>/dev/null || true
  fi
}

default_mountpoint() {
  if [ -n "$MOUNTPOINT" ]; then
    printf '%s\n' "$MOUNTPOINT"
    return
  fi
  if [ -n "$IMAGE_FILE" ]; then
    printf '%s.mount\n' "$IMAGE_FILE"
  else
    printf '/mnt/pithos-payload\n'
  fi
}

write_layout() {
  local mount="$1" device="$2" payload_part="$3" iso_part="$4"
  mkdir -p "$mount/.pithos-usb" "$mount/cache/tmp" "$mount/cache/models" \
    "$mount/cache/repos" "$mount/cache/iso" "$mount/image"
  python3 - "$mount/.pithos-usb/layout.json" "$device" "$payload_part" "$iso_part" \
    "$ISO_AREA_MIB" "$IMAGE_FILE" <<'PY'
import json, os, subprocess, sys
path, device, payload, iso, iso_mib, image = sys.argv[1:7]
payload_start_sector = 0
try:
    sec = subprocess.check_output(["lsblk", "-n", "-o", "START", payload], text=True).strip()
    payload_start_sector = int(sec.split()[0]) if sec else 0
except Exception:
    payload_start_sector = 0
data = {
    "schema": "pithos-usb-layout/2",
    "payload_label": "PITHOS-PAYLOAD",
    "iso_label": "PITHOS-ISO",
    "filesystem": "ext4",
    "iso_area_mib": int(iso_mib),
    "device": device,
    "payload_part": payload,
    "iso_part": iso,
    "payload_start_sector": payload_start_sector,
    "image_file": image or None,
    "mountpoint": os.path.dirname(os.path.dirname(path)),
}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
    f.flush()
    os.fsync(f.fileno())
os.replace(tmp, path)
PY
}

mount_payload() {
  local part="$1" mp="$2"
  mkdir -p "$mp"
  if findmnt -n "$mp" >/dev/null 2>&1; then
    return 0
  fi
  if [ "$(id -u)" -eq 0 ]; then
    mount "$part" "$mp"
  else
    sudo mount "$part" "$mp"
  fi
  owner="${SUDO_USER:-}"
  if [ -z "$owner" ] && [ "$(id -u)" -eq 0 ]; then
    parent_uid="$(stat -c %u "$(dirname "$mp")" 2>/dev/null || echo 0)"
    if [ "$parent_uid" != 0 ]; then
      owner="$(stat -c %U "$(dirname "$mp")")"
    fi
  fi
  if [ -n "$owner" ]; then
    chown -R "$owner" "$mp" || sudo chown -R "$owner" "$mp"
  elif [ "$(id -u)" -ne 0 ]; then
    sudo chown -R "$(id -u):$(id -g)" "$mp"
  fi
}

wait_for_partition() {
  local part="$1" attempt=0 size
  while [ "$attempt" -lt 20 ]; do
    attempt=$((attempt + 1))
    if [ -b "$part" ]; then
      size="$(blockdev --getsize64 "$part" 2>/dev/null || sudo blockdev --getsize64 "$part" 2>/dev/null || echo 0)"
      if [ "${size:-0}" -gt 0 ]; then
        return 0
      fi
    fi
    sleep 0.25
  done
  return 1
}

partition_target() {
  local dev="$1"
  if [ "$(id -u)" -ne 0 ] && [ -z "$IMAGE_FILE" ]; then
    die "preparing a block device requires root; re-run with sudo"
  fi
  local runner=()
  if [ "$(id -u)" -ne 0 ]; then
    runner=(sudo)
  fi
  "${runner[@]}" wipefs -a "$dev" >/dev/null 2>&1 || true
  "${runner[@]}" sfdisk --wipe always "$dev" >/dev/null <<EOF
label: gpt
unit: sectors
${dev}1 : start=2048, size=$((ISO_AREA_MIB * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=PITHOS-ISO
${dev}2 : start=$((2048 + ISO_AREA_MIB * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=PITHOS-PAYLOAD
EOF
  if command -v partprobe >/dev/null 2>&1; then
    "${runner[@]}" partprobe "$dev" 2>/dev/null || true
  fi
  "${runner[@]}" blockdev --rereadpt "$dev" 2>/dev/null || true
  "${runner[@]}" partx -u "$dev" 2>/dev/null || true
  local iso_part="" payload_part="" attempt=0
  while [ "$attempt" -lt 20 ]; do
    attempt=$((attempt + 1))
    if [ -b "${dev}p1" ] && [ -b "${dev}p2" ]; then
      iso_part="${dev}p1"
      payload_part="${dev}p2"
      break
    fi
    if [ -b "${dev}1" ] && [ -b "${dev}2" ]; then
      iso_part="${dev}1"
      payload_part="${dev}2"
      break
    fi
    sleep 0.25
  done
  [ -n "$iso_part" ] || die "partitions did not appear on $dev"
  wait_for_partition "$iso_part" || die "partition $iso_part did not become ready"
  wait_for_partition "$payload_part" || die "partition $payload_part did not become ready"
  "${runner[@]}" mkfs.ext4 -q -F -L "$PITHOS_ISO_LABEL" "$iso_part"
  "${runner[@]}" mkfs.ext4 -q -F -L "$PITHOS_USB_LABEL" "$payload_part"
  ISO_PART="$iso_part"
  PAYLOAD_PART="$payload_part"
}

log "filesystem: ext4 (files larger than 4 GiB; CachyOS live mounts ext4)"
log "ISO area: ${ISO_AREA_MIB} MiB plus headroom for the pinned CachyOS ISO"
if [ -n "$DEVICE" ]; then
  log "target device $DEVICE"
else
  log "target image file $IMAGE_FILE (${IMAGE_SIZE_MB} MiB)"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: nothing written"
  exit 0
fi

NEED_ROOT_LOOP=0
if [ -n "$IMAGE_FILE" ] && [ "$(id -u)" -ne 0 ]; then
  NEED_ROOT_LOOP=1
fi

if [ "$NEED_ROOT_LOOP" -eq 1 ]; then
  # Re-exec under sudo for loop setup; keep the same arguments.
  exec sudo -n bash "$0" "${ORIG_ARGS[@]}"
fi

if [ -n "$IMAGE_FILE" ]; then
  trap detach_loop EXIT
  attach_image
fi

MOUNTPOINT="$(default_mountpoint)"

if already_prepared "$TARGET" && [ "$WIPE" -ne 1 ]; then
  PAYLOAD_PART="$(pithos_usb_payload_part_for_device "$TARGET")"
  if [ -b "${TARGET}p1" ]; then ISO_PART="${TARGET}p1"; else ISO_PART="${TARGET}1"; fi
  log "stick already holds PITHOS-PAYLOAD; remounting without erase"
  mount_payload "$PAYLOAD_PART" "$MOUNTPOINT"
  if [ ! -f "$MOUNTPOINT/.pithos-usb/layout.json" ]; then
    write_layout "$MOUNTPOINT" "$TARGET" "$PAYLOAD_PART" "$ISO_PART"
  fi
  if [ "$(id -u)" -eq 0 ]; then
    parent_uid="$(stat -c %u "$(dirname "$MOUNTPOINT")" 2>/dev/null || echo 0)"
    if [ "$parent_uid" != 0 ]; then
      chown -R "$(stat -c %U "$(dirname "$MOUNTPOINT")")" "$MOUNTPOINT"
    fi
  fi
  log "mountpoint $MOUNTPOINT"
  if [ "$JSON" -eq 1 ]; then
    python3 -c 'import json,sys; print(json.dumps({"ok": True, "mountpoint": sys.argv[1], "reused": True}))' "$MOUNTPOINT"
  fi
  trap - EXIT
  exit 0
fi

if already_prepared "$TARGET" && [ "$WIPE" -eq 1 ]; then
  log "--wipe: erasing existing PITHOS-PAYLOAD"
  if findmnt -n "$MOUNTPOINT" >/dev/null 2>&1; then
    umount "$MOUNTPOINT" || sudo umount "$MOUNTPOINT" || true
  fi
fi

partition_target "$TARGET"
mount_payload "$PAYLOAD_PART" "$MOUNTPOINT"
write_layout "$MOUNTPOINT" "$TARGET" "$PAYLOAD_PART" "$ISO_PART"
if [ "$(id -u)" -eq 0 ]; then
  parent_uid="$(stat -c %u "$(dirname "$MOUNTPOINT")" 2>/dev/null || echo 0)"
  if [ "$parent_uid" != 0 ]; then
    chown -R "$(stat -c %U "$(dirname "$MOUNTPOINT")")" "$MOUNTPOINT"
  fi
fi
sync
log "prepared $TARGET"
log "mountpoint $MOUNTPOINT"
if [ "$JSON" -eq 1 ]; then
  python3 -c 'import json,sys; print(json.dumps({"ok": True, "mountpoint": sys.argv[1], "reused": False}))' "$MOUNTPOINT"
fi
trap - EXIT
