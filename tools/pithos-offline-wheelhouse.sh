#!/usr/bin/env bash
# pithos-offline-wheelhouse.sh — download Python wheels straight onto the stick.
# The host disk is not used for the wheel cache. TMPDIR is set on the stick.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
FROM_WHEELS=""
REQ="$REPO_ROOT/offline/wheelhouse-requirements.txt"
DRY_RUN=0

die() { echo "pithos-offline-wheelhouse: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-wheelhouse: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-wheelhouse.sh --target-usb <mount|device> [--from-wheels <dir>] [--dry-run]

Writes PITHOS-PAYLOAD/wheelhouse with wheels, SHA256SUMS, and WHEELS.json.
--from-wheels copies an existing wheel directory (CI and rebuilds).
Without it, pip download writes straight onto the stick.
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target-usb) need_arg "$@"; TARGET_USB="$2"; shift 2 ;;
    --from-wheels) need_arg "$@"; FROM_WHEELS="$2"; shift 2 ;;
    --requirements) need_arg "$@"; REQ="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$REQ" ] || die "requirements file missing: $REQ"

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would write wheelhouse from $REQ"
  exit 0
fi

[ -n "$TARGET_USB" ] || die "--target-usb is required"
MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
[ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD; run tools/pithos-usb-prepare.sh first"
pithos_usb_set_tmpdir "$MOUNT"

DEST="$MOUNT/wheelhouse"
mkdir -p "$DEST" "$MOUNT/cache/wheels"

if [ -f "$DEST/SHA256SUMS" ] && (cd "$DEST" && sha256sum -c SHA256SUMS >/dev/null); then
  log "wheelhouse already present and checksums match"
  exit 0
fi

STAGE="$MOUNT/cache/wheels/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"

if [ -n "$FROM_WHEELS" ]; then
  [ -d "$FROM_WHEELS" ] || die "--from-wheels is not a directory: $FROM_WHEELS"
  found=0
  for wheel in "$FROM_WHEELS"/*.whl; do
    [ -f "$wheel" ] || continue
    cp "$wheel" "$STAGE/"
    found=1
  done
  [ "$found" -eq 1 ] || die "no .whl files in $FROM_WHEELS"
else
  command -v python3 >/dev/null || die "python3 is required"
  python3 -m pip download --disable-pip-version-check -d "$STAGE" -r "$REQ"
fi

rm -rf "$DEST"
mkdir -p "$DEST"
cp "$STAGE"/*.whl "$DEST/"
(
  cd "$DEST"
  sha256sum ./*.whl | sed 's| \./| |' > SHA256SUMS.part
)
pithos_usb_fsync_rename "$DEST/SHA256SUMS.part" "$DEST/SHA256SUMS"

python3 - "$DEST" <<'PY'
import hashlib, json, os, sys
dest = sys.argv[1]
wheels = []
for name in sorted(os.listdir(dest)):
    if not name.endswith(".whl"):
        continue
    path = os.path.join(dest, name)
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    wheels.append({"file": name, "sha256": digest.hexdigest()})
doc = {"schema": "pithos-wheelhouse/1", "wheels": wheels}
tmp = os.path.join(dest, "WHEELS.json.part")
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
    fh.flush()
    os.fsync(fh.fileno())
os.replace(tmp, os.path.join(dest, "WHEELS.json"))
PY

log "wrote $(find "$DEST" -name '*.whl' | wc -l) wheels"
