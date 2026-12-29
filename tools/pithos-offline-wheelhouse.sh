#!/usr/bin/env bash
# pithos-offline-wheelhouse.sh — download Python wheels straight onto the stick.
# Default target is CPython 3.14 on x86_64, which is what CachyOS ships.
# The host disk is not used for the wheel cache. TMPDIR is set on the stick.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
FROM_WHEELS=""
REQ="$REPO_ROOT/offline/wheelhouse-requirements.txt"
PYTHON_VERSION="3.14"
DRY_RUN=0

die() { echo "pithos-offline-wheelhouse: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-wheelhouse: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-wheelhouse.sh --target-usb <mount|device> [--from-wheels <dir>] [--dry-run]

Writes PITHOS-PAYLOAD/wheelhouse with wheels, SHA256SUMS, and WHEELS.json.
Default wheels are for CPython 3.14 and x86_64.
--from-wheels copies an existing wheel directory (CI and rebuilds).
When hermes/hermes-agent.bundle is already on the stick, the pinned Hermes
wheel and its Linux dependency wheels are added too.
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
    --python-version) need_arg "$@"; PYTHON_VERSION="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$REQ" ] || die "requirements file missing: $REQ"

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would write a cp${PYTHON_VERSION/./} x86_64 wheelhouse from $REQ"
  exit 0
fi

[ -n "$TARGET_USB" ] || die "--target-usb is required"
MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
[ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD; run tools/pithos-usb-prepare.sh first"
pithos_usb_set_tmpdir "$MOUNT"

DEST="$MOUNT/wheelhouse"
mkdir -p "$DEST" "$MOUNT/cache/wheels"

if [ -f "$DEST/SHA256SUMS" ] && (cd "$DEST" && sha256sum -c SHA256SUMS >/dev/null); then
  if [ -z "$FROM_WHEELS" ] && [ -f "$MOUNT/hermes/hermes-agent.bundle" ] && ! ls "$DEST"/hermes_agent-*.whl >/dev/null 2>&1; then
    log "wheelhouse checksums match, but the Hermes wheel is missing; rebuilding"
  else
    log "wheelhouse already present and checksums match"
    exit 0
  fi
fi

STAGE="$MOUNT/cache/wheels/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"

pip_download() {
  python3 -m pip download --disable-pip-version-check \
    --python-version "$PYTHON_VERSION" \
    --platform manylinux_2_28_x86_64 \
    --platform manylinux2014_x86_64 \
    --platform manylinux1_x86_64 \
    --implementation cp \
    --abi "cp${PYTHON_VERSION/./}" \
    --abi abi3 \
    --abi none \
    --only-binary=:all: \
    -d "$STAGE" \
    "$@"
}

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
  pip_download -r "$REQ"
  if [ -f "$MOUNT/hermes/hermes-agent.bundle" ] && [ -f "$MOUNT/hermes/PIN.json" ]; then
    commit="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["commit"])' "$MOUNT/hermes/PIN.json")"
    src="$MOUNT/cache/wheels/hermes-src"
    rm -rf "$src"
    git clone --quiet "$MOUNT/hermes/hermes-agent.bundle" "$src"
    git -C "$src" checkout --quiet "$commit"
    HERMES_NIX_BUILD=1 python3 -m pip wheel --disable-pip-version-check --no-deps -w "$STAGE" "$src"
    hermes_wheel="$(find "$STAGE" -maxdepth 1 -name 'hermes_agent-*.whl' | head -n1)"
    [ -n "$hermes_wheel" ] || die "Hermes wheel was not built"
    reqs="$MOUNT/cache/wheels/hermes-linux-reqs.txt"
    python3 - "$hermes_wheel" "$reqs" <<'PY'
import sys, zipfile
wheel, dest = sys.argv[1], sys.argv[2]
meta = zipfile.ZipFile(wheel).read(next(n for n in zipfile.ZipFile(wheel).namelist() if n.endswith(".dist-info/METADATA"))).decode()
out = []
for line in meta.splitlines():
    if not line.startswith("Requires-Dist:"):
        continue
    spec = line.split(":", 1)[1].strip()
    marker = spec.split(";", 1)[1] if ";" in spec else ""
    if "extra ==" in marker or "extra==" in marker:
        continue
    if "git+" in spec or "https://" in spec:
        continue
    if 'sys_platform == "win32"' in marker and "linux" not in marker and "darwin" not in marker:
        continue
    if "android" in marker and "linux" not in marker and 'sys_platform != "android"' not in marker:
        continue
    out.append(spec.split(";", 1)[0].strip())
open(dest, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY
    pip_download -r "$reqs"
  fi
fi

rm -rf "$DEST"
mkdir -p "$DEST"
cp "$STAGE"/*.whl "$DEST/"
(
  cd "$DEST"
  sha256sum ./*.whl | sed 's| \./| |' > SHA256SUMS.part
)
pithos_usb_fsync_rename "$DEST/SHA256SUMS.part" "$DEST/SHA256SUMS"

python3 - "$DEST" "$PYTHON_VERSION" <<'PY'
import hashlib, json, os, sys
dest, pyver = sys.argv[1], sys.argv[2]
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
doc = {
    "schema": "pithos-wheelhouse/1",
    "python_version": pyver,
    "platform": "x86_64",
    "implementation": "cp",
    "wheels": wheels,
}
tmp = os.path.join(dest, "WHEELS.json.part")
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
    fh.flush()
    os.fsync(fh.fileno())
os.replace(tmp, os.path.join(dest, "WHEELS.json"))
PY

log "wrote $(find "$DEST" -name '*.whl' | wc -l) wheels for CPython $PYTHON_VERSION x86_64"
