#!/usr/bin/env bash
# pithos-offline-docker.sh — save N.O.M.A.D. images onto the installer stick.
# The image list comes from nomad/compose.yml. Each image is pinned by digest.
# Archives land in PITHOS-PAYLOAD/nomad/images.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
FROM_ARCHIVES=""
PINS=""
COMPOSE="$REPO_ROOT/nomad/compose.yml"
DRY_RUN=0
PROFILES=()

die() { echo "pithos-offline-docker: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-docker: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-docker.sh --target-usb <mount|device> [--from-archives <dir> --pins <file>] [--profile <name>] [--dry-run]

Writes PITHOS-PAYLOAD/nomad/images with docker-archive tarballs, SHA256SUMS,
and IMAGES.json. Images are every service enabled in nomad/compose.yml,
each pinned by digest. --profile adds a compose profile such as logs.
--from-archives copies archives saved earlier and requires --pins.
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
    --pins) need_arg "$@"; PINS="$2"; shift 2 ;;
    --compose) need_arg "$@"; COMPOSE="$2"; shift 2 ;;
    --profile) need_arg "$@"; PROFILES+=("$2"); shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$COMPOSE" ] || die "compose file missing: $COMPOSE"

image_args=(--compose "$COMPOSE")
for profile in "${PROFILES[@]+"${PROFILES[@]}"}"; do
  image_args+=(--profile "$profile")
done

mapfile -t IMAGES < <(python3 "$SCRIPT_DIR/pithos_nomad_images.py" "${image_args[@]}" list)
[ "${#IMAGES[@]}" -gt 0 ] || die "no enabled images found in $COMPOSE"

archive_name() {
  python3 - "$1" <<'PY'
import sys
image = sys.argv[1]
print(image.replace("/", "_").replace(":", "_").replace("@", "_") + ".tar")
PY
}

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would save ${#IMAGES[@]} N.O.M.A.D. images from $COMPOSE"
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
  if python3 "$SCRIPT_DIR/pithos_nomad_images.py" "${image_args[@]}" check --image-dir "$DEST"; then
    log "docker archives already present and checksums match"
    exit 0
  fi
  log "docker archives are incomplete for $COMPOSE; rebuilding"
fi

declare -A DIGESTS=()
if [ -n "$FROM_ARCHIVES" ]; then
  [ -n "$PINS" ] || die "--from-archives requires --pins with a digest for every compose image"
  [ -f "$PINS" ] || die "pins file missing: $PINS"
  while IFS=$'\t' read -r image digest; do
    DIGESTS["$image"]="$digest"
  done < <(python3 - "$PINS" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1], encoding="utf-8"))
for row in doc.get("images") or []:
    print("%s\t%s" % (row["image"], row["digest"]))
PY
)
else
  for image in "${IMAGES[@]}"; do
    digest="$(python3 "$SCRIPT_DIR/pithos_nomad_images.py" --compose "$COMPOSE" resolve "$image")"
    DIGESTS["$image"]="$digest"
  done
fi

STAGE="$MOUNT/cache/docker/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"

if [ -n "$FROM_ARCHIVES" ]; then
  [ -d "$FROM_ARCHIVES" ] || die "--from-archives is not a directory: $FROM_ARCHIVES"
  for image in "${IMAGES[@]}"; do
    name="$(archive_name "$image")"
    [ -n "${DIGESTS[$image]:-}" ] || die "no digest pin for $image"
    [ -f "$FROM_ARCHIVES/$name" ] || die "missing archive $name in $FROM_ARCHIVES"
    cp "$FROM_ARCHIVES/$name" "$STAGE/$name"
  done
else
  for image in "${IMAGES[@]}"; do
    name="$(archive_name "$image")"
    digest="${DIGESTS[$image]}"
    pinned="$(python3 - "$image" "$digest" <<'PY'
import sys
image, digest = sys.argv[1], sys.argv[2]
name = image.split("@", 1)[0]
if ":" in name.rsplit("/", 1)[-1]:
    name = name.rsplit(":", 1)[0]
print("%s@%s" % (name, digest))
PY
)"
    partial="$STAGE/$name.part"
    rm -f "$partial"
    if command -v skopeo >/dev/null; then
      log "copying $pinned with skopeo"
      skopeo copy --tmpdir "$TMPDIR" "docker://$pinned" "docker-archive:$partial:$image"
    elif command -v docker >/dev/null; then
      log "saving $pinned with docker; the daemon layer cache stays on the laptop"
      docker pull "$pinned"
      docker tag "$pinned" "$image"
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

digest_args=()
for image in "${IMAGES[@]}"; do
  digest_args+=("${DIGESTS[$image]}")
done

python3 - "$DEST" "$COMPOSE" "$SCRIPT_DIR/pithos_nomad_images.py" "${IMAGES[@]}" -- "${digest_args[@]}" <<'PY'
import hashlib, json, os, sys
args = sys.argv[1:]
sep = args.index("--")
dest, compose, helper = args[0], args[1], args[2]
images = args[3:sep]
digests = args[sep + 1:]
if len(images) != len(digests):
    raise SystemExit("digest list does not match the compose image list")
rows = []
for image, digest in zip(images, digests):
    name = image.replace("/", "_").replace(":", "_").replace("@", "_") + ".tar"
    path = os.path.join(dest, name)
    digest_file = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest_file.update(chunk)
    repo = image.split("@", 1)[0]
    if ":" in repo.rsplit("/", 1)[-1]:
        repo = repo.rsplit(":", 1)[0]
    rows.append({
        "image": image,
        "pinned": "%s@%s" % (repo, digest),
        "digest": digest,
        "file": name,
        "sha256": digest_file.hexdigest(),
    })
doc = {
    "schema": "pithos-nomad-images/1",
    "compose": os.path.basename(compose),
    "platform": "linux/amd64",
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

python3 "$SCRIPT_DIR/pithos_nomad_images.py" "${image_args[@]}" check --image-dir "$DEST" \
  || die "compose images and stick archives do not match"

log "wrote ${#IMAGES[@]} digest-pinned N.O.M.A.D. image archives"
