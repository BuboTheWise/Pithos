#!/usr/bin/env bash
# pithos-offline-docker.sh — save N.O.M.A.D. images onto the installer stick.
# Archives land in PITHOS-PAYLOAD/nomad/images. The laptop disk is not the
# destination. skopeo writes the archive directly; docker is the fallback.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
FROM_ARCHIVES=""
COMPOSE="$REPO_ROOT/nomad/compose.yml"
DRY_RUN=0

die() { echo "pithos-offline-docker: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-docker: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-docker.sh --target-usb <mount|device> [--from-archives <dir>] [--dry-run]

Writes PITHOS-PAYLOAD/nomad/images with docker-archive tarballs, SHA256SUMS,
and IMAGES.json for the base N.O.M.A.D. services (admin, mysql, redis).
--from-archives copies archives that were saved earlier (CI and rebuilds).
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
    --from-archives) need_arg "$@"; FROM_ARCHIVES="$2"; shift 2 ;;
    --compose) need_arg "$@"; COMPOSE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$COMPOSE" ] || die "compose file missing: $COMPOSE"

mapfile -t IMAGES < <(python3 - "$COMPOSE" <<'PY'
import sys
images = []
service = None
profiled = False
in_services = False
for raw in open(sys.argv[1], encoding="utf-8"):
    line = raw.split("#", 1)[0].rstrip()
    if not line.strip():
        continue
    if line.startswith("services:"):
        in_services = True
        continue
    if not in_services:
        continue
    if line and not line.startswith(" ") and not line.startswith("\t"):
        break
    if line.startswith("  ") and not line.startswith("    ") and line.strip().endswith(":"):
        service = line.strip()[:-1]
        profiled = False
        continue
    if service and line.strip().startswith("profiles:"):
        profiled = True
        continue
    if service and line.strip().startswith("image:") and not profiled:
        images.append(line.split(":", 1)[1].strip())
for image in images:
    print(image)
PY
)
[ "${#IMAGES[@]}" -gt 0 ] || die "no base images found in $COMPOSE"

archive_name() {
  local image="$1"
  printf '%s.tar\n' "$(printf '%s' "$image" | tr '/:' '__')"
}

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would save ${#IMAGES[@]} N.O.M.A.D. images"
  for image in "${IMAGES[@]}"; do
    log "dry-run: $image -> nomad/images/$(archive_name "$image")"
  done
  exit 0
fi

[ -n "$TARGET_USB" ] || die "--target-usb is required"
MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
[ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD; run tools/pithos-usb-prepare.sh first"
pithos_usb_set_tmpdir "$MOUNT"

DEST="$MOUNT/nomad/images"
mkdir -p "$DEST" "$MOUNT/cache/docker"

if [ -f "$DEST/SHA256SUMS" ] && (cd "$DEST" && sha256sum -c SHA256SUMS >/dev/null); then
  missing=0
  for image in "${IMAGES[@]}"; do
    if [ ! -f "$DEST/$(archive_name "$image")" ]; then
      missing=1
    fi
  done
  if [ "$missing" -eq 0 ]; then
    log "docker archives already present and checksums match"
    exit 0
  fi
  log "docker archive checksums match, but an image archive is missing; rebuilding"
fi

STAGE="$MOUNT/cache/docker/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"

if [ -n "$FROM_ARCHIVES" ]; then
  [ -d "$FROM_ARCHIVES" ] || die "--from-archives is not a directory: $FROM_ARCHIVES"
  for image in "${IMAGES[@]}"; do
    name="$(archive_name "$image")"
    [ -f "$FROM_ARCHIVES/$name" ] || die "missing archive $name in $FROM_ARCHIVES"
    cp "$FROM_ARCHIVES/$name" "$STAGE/$name"
  done
else
  for image in "${IMAGES[@]}"; do
    name="$(archive_name "$image")"
    partial="$STAGE/$name.part"
    rm -f "$partial"
    if command -v skopeo >/dev/null; then
      log "copying $image with skopeo"
      skopeo copy --tmpdir "$TMPDIR" "docker://$image" "docker-archive:$partial:$image"
    elif command -v docker >/dev/null; then
      log "saving $image with docker; the daemon layer cache stays on the laptop"
      docker pull "$image"
      docker save -o "$partial" "$image"
    else
      die "need skopeo or docker to save $image"
    fi
    [ -s "$partial" ] || die "archive for $image is empty"
    pithos_usb_fsync_rename "$partial" "$STAGE/$name"
  done
fi

rm -rf "$DEST"
mkdir -p "$DEST"
for image in "${IMAGES[@]}"; do
  name="$(archive_name "$image")"
  cp "$STAGE/$name" "$DEST/$name"
done
(
  cd "$DEST"
  sha256sum ./*.tar | sed 's| \./| |' > SHA256SUMS.part
)
pithos_usb_fsync_rename "$DEST/SHA256SUMS.part" "$DEST/SHA256SUMS"

python3 - "$DEST" "$COMPOSE" "${IMAGES[@]}" <<'PY'
import hashlib, json, os, sys
dest = sys.argv[1]
compose = sys.argv[2]
images = sys.argv[3:]
rows = []
for image in images:
    name = image.replace("/", "_").replace(":", "_") + ".tar"
    path = os.path.join(dest, name)
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    rows.append({"image": image, "file": name, "sha256": digest.hexdigest()})
doc = {
    "schema": "pithos-nomad-images/1",
    "compose": os.path.basename(compose),
    "images": rows,
}
tmp = os.path.join(dest, "IMAGES.json.part")
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
    fh.flush()
    os.fsync(fh.fileno())
os.replace(tmp, os.path.join(dest, "IMAGES.json"))
PY

log "wrote ${#IMAGES[@]} N.O.M.A.D. image archives"
