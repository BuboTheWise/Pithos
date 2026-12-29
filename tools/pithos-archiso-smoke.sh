#!/usr/bin/env bash
# Smoke-boot a Pithos live ISO in QEMU with UEFI firmware and confirm the installer starts.
set -euo pipefail

ISO=""
LOG=""
TIMEOUT_SEC=300

die() { echo "pithos-archiso-smoke: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-archiso-smoke: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --iso) ISO="${2:-}"; shift 2 ;;
    --log) LOG="${2:-}"; shift 2 ;;
    --timeout) TIMEOUT_SEC="${2:-}"; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$ISO" ] || die "ISO not found"
[ -n "$LOG" ] || die "--log is required"
command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 is required"

OVMF_CODE=""
for candidate in \
  /usr/share/OVMF/OVMF_CODE_4M.fd \
  /usr/share/OVMF/OVMF_CODE.fd \
  /usr/share/edk2/x64/OVMF_CODE.4m.fd \
  /usr/share/edk2-ovmf/x64/OVMF_CODE.fd
 do
  if [ -f "$candidate" ]; then
    OVMF_CODE="$candidate"
    break
  fi
done
[ -n "$OVMF_CODE" ] || die "OVMF firmware not found"

WORK="$(mktemp -d)"
QEMU_PID=""
cleanup() {
  if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

VARS="$WORK/OVMF_VARS.fd"
VARS_SRC="${OVMF_CODE/CODE/VARS}"
if [ -f "$VARS_SRC" ]; then
  cp "$VARS_SRC" "$VARS"
else
  truncate -s 540672 "$VARS"
fi

: > "$LOG"
qemu-system-x86_64 \
  -machine q35 \
  -m 2048 \
  -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$VARS" \
  -cdrom "$ISO" \
  -boot d \
  -nographic \
  -no-reboot \
  -serial file:"$LOG" &
QEMU_PID=$!

deadline=$((SECONDS + TIMEOUT_SEC))
while [ "$SECONDS" -lt "$deadline" ]; do
  if grep -q 'PITHOS_SMOKE_OK' "$LOG"; then
    break
  fi
  if ! kill -0 "$QEMU_PID" 2>/dev/null; then
    break
  fi
  sleep 2
done

if ! grep -q 'PITHOS_SMOKE_SERVICE_ACTIVE' "$LOG"; then
  die "boot log does not show the installer service"
fi
if ! grep -q '"step": "status"' "$LOG" && ! grep -q '"step":"status"' "$LOG"; then
  die "boot log does not show pithos-usb-install --json status"
fi
if ! grep -q 'PITHOS_SMOKE_OK' "$LOG"; then
  die "boot log does not show PITHOS_SMOKE_OK"
fi
log "smoke boot passed"
