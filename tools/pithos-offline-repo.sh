#!/usr/bin/env bash
# pithos-offline-repo.sh — build the local pacman repo on the installer stick.
# Packages are written to the stick, never to the laptop system disk.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

TARGET_USB=""
FROM_PACKAGES=""
DRY_RUN=0
REPO_NAME="pithos-offline"

die() { echo "pithos-offline-repo: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-repo: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-repo.sh --target-usb <mount|device> [--from-packages <dir>] [--dry-run]

Builds PITHOS-PAYLOAD/repo with the packages an offline install needs.
--from-packages copies already downloaded .pkg.tar.zst files (CI and rebuilds).
Without it, pacman -Sw downloads straight onto the stick.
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
    --from-packages) need_arg "$@"; FROM_PACKAGES="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
[ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD; run tools/pithos-usb-prepare.sh first"
pithos_usb_set_tmpdir "$MOUNT"

PACKAGES=(
  vulkan-radeon vulkan-tools ufw docker docker-compose jq curl git base-devel
  ollama-vulkan
)

log "packages: ${PACKAGES[*]}"
log "destination: $MOUNT/repo"
if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: nothing written"
  exit 0
fi

mkdir -p "$MOUNT/repo" "$MOUNT/cache/pkg"
if [ -n "$FROM_PACKAGES" ]; then
  [ -d "$FROM_PACKAGES" ] || die "--from-packages is not a directory: $FROM_PACKAGES"
  found=0
  for pkg in "$FROM_PACKAGES"/*.pkg.tar.*; do
    [ -f "$pkg" ] || continue
    case "$pkg" in *.sig) continue ;; esac
    cp "$pkg" "$MOUNT/repo/"
    found=1
  done
  [ "$found" -eq 1 ] || die "no package files in $FROM_PACKAGES"
else
  command -v pacman >/dev/null || die "pacman is required to download packages; pass --from-packages on a non-Arch laptop"
  # Download into the stick cache, then copy finished packages into repo/.
  pacman -Sw --noconfirm --cachedir "$MOUNT/cache/pkg" "${PACKAGES[@]}"
  for pkg in "$MOUNT/cache/pkg"/*.pkg.tar.*; do
    [ -f "$pkg" ] || continue
    case "$pkg" in *.sig) continue ;; esac
    cp "$pkg" "$MOUNT/repo/"
  done
fi

(
  cd "$MOUNT/repo"
  sha256sum ./*.pkg.tar.* 2>/dev/null | grep -v '\.sig$' > SHA256SUMS.part || true
  if [ -s SHA256SUMS.part ]; then
    pithos_usb_fsync_rename SHA256SUMS.part SHA256SUMS
  else
    rm -f SHA256SUMS.part
  fi
)

if command -v repo-add >/dev/null; then
  repo-add "$MOUNT/repo/${REPO_NAME}.db.tar.gz" "$MOUNT/repo"/*.pkg.tar.* >/dev/null
else
  # CI and non-Arch laptops can still stage a repo marker the installer checks.
  printf 'pithos-offline repo marker\n' > "$MOUNT/repo/${REPO_NAME}.db"
fi

python3 - "$MOUNT/.pithos-usb/state.json" <<'PY'
import json, os, sys, time
path = sys.argv[1]
os.makedirs(os.path.dirname(path), exist_ok=True)
data = {}
if os.path.isfile(path):
    try:
        data = json.load(open(path, encoding="utf-8"))
    except Exception:
        data = {}
data["repo"] = "done"
data["updated_utc"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
    f.flush()
    os.fsync(f.fileno())
os.replace(tmp, path)
PY

log "repo ready: $MOUNT/repo"
