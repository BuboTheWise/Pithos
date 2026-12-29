#!/usr/bin/env bash
# Shared helpers for the offline USB pipeline. Sourced by the other USB tools.
# Never writes the host OS disk. Tiny lockfiles may live under /run/lock.

PITHOS_USB_LABEL="PITHOS-PAYLOAD"
# Used by prepare/flash when they source this file.
# shellcheck disable=SC2034
PITHOS_ISO_LABEL="PITHOS-ISO"
# shellcheck disable=SC2034
PITHOS_ISO_AREA_MIB_DEFAULT=8192
# shellcheck disable=SC2034
PITHOS_USB_SCHEMA="pithos-usb-layout/2"

pithos_usb_root_disk() {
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

pithos_usb_refuse_host_disk() {
  local device="$1" root_disk dev_real root_real dev_pk
  [ -n "$device" ] || return 0
  root_disk="$(pithos_usb_root_disk || true)"
  dev_real="$(readlink -f "$device" 2>/dev/null || printf '%s' "$device")"
  if [ -n "$root_disk" ]; then
    root_real="$(readlink -f "$root_disk")"
    if [ "$dev_real" = "$root_real" ]; then
      return 2
    fi
    dev_pk="$(lsblk -n -o PKNAME "$dev_real" 2>/dev/null | head -n1 || true)"
    if [ -n "$dev_pk" ] && [ "/dev/$dev_pk" = "$root_real" ]; then
      return 2
    fi
  fi
  return 0
}

pithos_usb_find_payload_mount() {
  local m
  m="$(findmnt -n -o TARGET -S LABEL="$PITHOS_USB_LABEL" 2>/dev/null | head -n1 || true)"
  if [ -n "$m" ]; then
    printf '%s\n' "$m"
    return 0
  fi
  m="$(findmnt -n -o TARGET -t ext4 2>/dev/null | while read -r t; do
    src="$(findmnt -n -o SOURCE --target "$t" 2>/dev/null || true)"
    lab="$(blkid -s LABEL -o value "$src" 2>/dev/null || true)"
    if [ "$lab" = "$PITHOS_USB_LABEL" ]; then printf '%s\n' "$t"; break; fi
  done)"
  if [ -n "$m" ]; then
    printf '%s\n' "$m"
    return 0
  fi
  return 1
}

pithos_usb_payload_part_for_device() {
  local device="$1" part label
  # blkid is authoritative; lsblk LABEL can lag right after mkfs.
  while IFS= read -r part; do
    [ -n "$part" ] || continue
    label="$(blkid -s LABEL -o value "$part" 2>/dev/null || true)"
    if [ "$label" = "$PITHOS_USB_LABEL" ]; then
      printf '%s\n' "$part"
      return 0
    fi
  done < <(lsblk -ln -o NAME,TYPE "$device" 2>/dev/null | awk '$2 == "part" {print "/dev/" $1}')
  return 1
}

# Resolve --target-usb (mountpoint, device, or empty for auto-detect) to a
# mounted PITHOS-PAYLOAD directory. Prints the mountpoint.
pithos_usb_resolve_target() {
  local spec="${1:-}" mount="" part=""
  if [ -z "$spec" ]; then
    pithos_usb_find_payload_mount
    return $?
  fi
  if [ -d "$spec" ] && [ -f "$spec/.pithos-usb/layout.json" ]; then
    printf '%s\n' "$(cd "$spec" && pwd)"
    return 0
  fi
  if [ -d "$spec" ]; then
    mount="$(findmnt -n -o TARGET --target "$spec" 2>/dev/null || true)"
    if [ -n "$mount" ] && [ -f "$mount/.pithos-usb/layout.json" ]; then
      printf '%s\n' "$mount"
      return 0
    fi
    if [ -d "$spec/cache" ] || [ -d "$spec/.pithos-usb" ]; then
      printf '%s\n' "$(cd "$spec" && pwd)"
      return 0
    fi
  fi
  if [ -b "$spec" ]; then
    pithos_usb_refuse_host_disk "$spec" || return 2
    part="$(pithos_usb_payload_part_for_device "$spec" || true)"
    if [ -z "$part" ] && lsblk -n -o LABEL "$spec" 2>/dev/null | grep -qx "$PITHOS_USB_LABEL"; then
      part="$spec"
    fi
    [ -n "$part" ] || return 1
    mount="$(findmnt -n -o TARGET "$part" 2>/dev/null | head -n1 || true)"
    if [ -n "$mount" ]; then
      printf '%s\n' "$mount"
      return 0
    fi
    return 1
  fi
  return 1
}

pithos_usb_cache_dir() {
  printf '%s/cache\n' "$1"
}

pithos_usb_image_dir() {
  printf '%s/image\n' "$1"
}

pithos_usb_state_dir() {
  printf '%s/.pithos-usb\n' "$1"
}

pithos_usb_set_tmpdir() {
  local mount="$1"
  mkdir -p "$mount/cache/tmp"
  export TMPDIR="$mount/cache/tmp"
  export TMP="$TMPDIR"
  export TEMP="$TMPDIR"
}

pithos_usb_free_bytes() {
  df -B1 --output=avail "$1" | tail -n1 | tr -d ' '
}

pithos_usb_atomic_write() {
  local dest="$1"
  local dir tmp
  dir="$(dirname "$dest")"
  mkdir -p "$dir"
  tmp="$(mktemp "$dir/.atomic.XXXXXX")"
  cat > "$tmp"
  sync -f "$tmp" 2>/dev/null || sync
  mv -f "$tmp" "$dest"
  sync -f "$dir" 2>/dev/null || true
}

pithos_usb_fsync_rename() {
  local src="$1" dest="$2"
  sync -f "$src" 2>/dev/null || sync
  mv -f "$src" "$dest"
  sync -f "$(dirname "$dest")" 2>/dev/null || true
}
