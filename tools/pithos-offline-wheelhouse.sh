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
  missing=0
  if [ -z "$FROM_WHEELS" ] && ! ls "$DEST"/memchorus-*.whl >/dev/null 2>&1; then
    log "wheelhouse checksums match, but the MemChorus wheel is missing; rebuilding"
    missing=1
  fi
  if [ -z "$FROM_WHEELS" ] && [ -f "$MOUNT/hermes/hermes-agent.bundle" ] && ! ls "$DEST"/hermes_agent-*.whl >/dev/null 2>&1; then
    log "wheelhouse checksums match, but the Hermes wheel is missing; rebuilding"
    missing=1
  fi
  if [ "$missing" -eq 0 ]; then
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

# Write Linux/CPython requirements from a wheel's METADATA.
# $1 wheel, $2 output file, $3 optional extra name to include.
wheel_target_reqs() {
  python3 - "$1" "$2" "$PYTHON_VERSION" "${3:-}" <<'PY'
import sys, zipfile
try:
    from packaging.requirements import Requirement
except ImportError:
    from pip._vendor.packaging.requirements import Requirement

wheel, dest, pyver, extra = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
archive = zipfile.ZipFile(wheel)
meta_name = next(n for n in archive.namelist() if n.endswith(".dist-info/METADATA"))
meta = archive.read(meta_name).decode()
env = {
    "python_version": pyver,
    "python_full_version": pyver + ".0",
    "sys_platform": "linux",
    "platform_machine": "x86_64",
    "platform_system": "Linux",
    "platform_python_implementation": "CPython",
    "implementation_name": "cpython",
    "platform_release": "cachyos",
    "os_name": "posix",
    "extra": extra,
}
out = []
for line in meta.splitlines():
    if not line.startswith("Requires-Dist:"):
        continue
    spec = line.split(":", 1)[1].strip()
    if "git+" in spec or "https://" in spec:
        continue
    req = Requirement(spec)
    if req.marker is not None and not req.marker.evaluate(env):
        continue
    # Drop the marker; pip download is already aimed at the target Python.
    req.marker = None
    out.append(str(req))
open(dest, "w", encoding="utf-8").write("\n".join(out) + ("\n" if out else ""))
PY
}

lock_field() {
  python3 - "$REPO_ROOT/offline/image.lock" "$1" "$2" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for repo in lock["repos"]:
    if repo["name"] == sys.argv[2]:
        print(repo[sys.argv[3]])
        break
else:
    raise SystemExit("missing lock entry: " + sys.argv[2])
PY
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

  mc_url="$(lock_field MemChorus url)"
  mc_commit="$(lock_field MemChorus commit)"
  mc_src="$MOUNT/cache/wheels/memchorus-src"
  rm -rf "$mc_src"
  if [ -f "$MOUNT/repos/MemChorus.bundle" ]; then
    git clone --quiet "$MOUNT/repos/MemChorus.bundle" "$mc_src"
  else
    git clone --quiet "$mc_url" "$mc_src"
  fi
  git -C "$mc_src" checkout --quiet "$mc_commit"
  python3 -m pip wheel --disable-pip-version-check --no-deps -w "$STAGE" "$mc_src"
  mc_wheel="$(find "$STAGE" -maxdepth 1 -name 'memchorus-*.whl' | head -n1)"
  [ -n "$mc_wheel" ] || die "MemChorus wheel was not built"
  mc_reqs="$MOUNT/cache/wheels/memchorus-linux-reqs.txt"
  wheel_target_reqs "$mc_wheel" "$mc_reqs" mcp
  pip_download -r "$mc_reqs"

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
    wheel_target_reqs "$hermes_wheel" "$reqs"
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
