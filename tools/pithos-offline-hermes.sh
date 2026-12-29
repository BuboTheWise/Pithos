#!/usr/bin/env bash
# pithos-offline-hermes.sh — pin the Hermes source bundle onto the installer stick.
# The bundle is cloned from the recorded commit. A live ~/.hermes/hermes-agent
# checkout is never read and never written.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

LOCK="$REPO_ROOT/offline/image.lock"
TARGET_USB=""
FROM_SOURCE=""
DRY_RUN=0

die() { echo "pithos-offline-hermes: ERROR: $*" >&2; exit 1; }
refuse() { echo "pithos-offline-hermes: REFUSED: $*" >&2; exit 2; }
log() { echo "pithos-offline-hermes: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-hermes.sh --target-usb <mount|device> [--from-source <git-dir>] [--dry-run]

Writes PITHOS-PAYLOAD/hermes/hermes-agent.bundle and PIN.json at the commit
recorded in offline/image.lock. --from-source is for CI fixtures only.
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
    --from-source) need_arg "$@"; FROM_SOURCE="$2"; shift 2 ;;
    --lock) need_arg "$@"; LOCK="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -f "$LOCK" ] || die "lockfile missing: $LOCK"

read_pin() {
  python3 - "$LOCK" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for repo in lock.get("repos", []):
    if repo.get("name") == "hermes-agent":
        commit = repo.get("commit") or ""
        if len(commit) != 40 or any(c not in "0123456789abcdef" for c in commit):
            raise SystemExit("hermes-agent commit must be a full 40-character SHA")
        print(repo["url"])
        print(commit)
        print(repo.get("bundle_name") or "hermes-agent.bundle")
        raise SystemExit(0)
raise SystemExit("hermes-agent is not pinned in the lockfile")
PY
}

mapfile -t PIN < <(read_pin)
URL="${PIN[0]}"
COMMIT="${PIN[1]}"
BUNDLE_NAME="${PIN[2]}"

if [ -n "$FROM_SOURCE" ]; then
  case "$FROM_SOURCE" in
    */.hermes/hermes-agent|*/.hermes/hermes-agent/*)
      refuse "refusing to bundle a live ~/.hermes/hermes-agent checkout"
      ;;
  esac
  [ -d "$FROM_SOURCE/.git" ] || [ -f "$FROM_SOURCE/HEAD" ] || die "--from-source is not a git checkout: $FROM_SOURCE"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry-run: would pin $URL at $COMMIT into hermes/$BUNDLE_NAME"
  exit 0
fi

[ -n "$TARGET_USB" ] || die "--target-usb is required"
MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
[ -n "$MOUNT" ] || die "no mounted PITHOS-PAYLOAD; run tools/pithos-usb-prepare.sh first"
pithos_usb_set_tmpdir "$MOUNT"

DEST="$MOUNT/hermes"
mkdir -p "$DEST" "$MOUNT/cache/hermes"
WORK="$MOUNT/cache/hermes/src"
BUNDLE_TMP="$DEST/${BUNDLE_NAME}.part"
PIN_TMP="$DEST/PIN.json.part"

if [ -f "$DEST/$BUNDLE_NAME" ] && [ -f "$DEST/PIN.json" ]; then
  have="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("commit",""))' "$DEST/PIN.json")"
  if [ "$have" = "$COMMIT" ] && git bundle verify "$DEST/$BUNDLE_NAME" >/dev/null 2>&1; then
    log "already pinned at $COMMIT"
    exit 0
  fi
fi

rm -rf "$WORK"
if [ -n "$FROM_SOURCE" ]; then
  git clone --quiet "$FROM_SOURCE" "$WORK"
else
  git clone --quiet "$URL" "$WORK"
fi
git -C "$WORK" checkout --quiet "$COMMIT"
have="$(git -C "$WORK" rev-parse HEAD)"
[ "$have" = "$COMMIT" ] || die "checkout $have does not match pinned $COMMIT"

rm -f "$BUNDLE_TMP"
git -C "$WORK" bundle create "$BUNDLE_TMP" HEAD
git bundle verify "$BUNDLE_TMP" >/dev/null
python3 - "$PIN_TMP" "$URL" "$COMMIT" "$BUNDLE_NAME" "$BUNDLE_TMP" <<'PY'
import hashlib, json, os, sys
path, url, commit, name, bundle = sys.argv[1:6]
digest = hashlib.sha256()
with open(bundle, "rb") as fh:
    for chunk in iter(lambda: fh.read(1024 * 1024), b""):
        digest.update(chunk)
doc = {
    "name": "hermes-agent",
    "url": url,
    "commit": commit,
    "bundle": name,
    "sha256": digest.hexdigest(),
    "packaging": "source-snapshot",
}
with open(path, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
    fh.flush()
    os.fsync(fh.fileno())
PY
pithos_usb_fsync_rename "$BUNDLE_TMP" "$DEST/$BUNDLE_NAME"
pithos_usb_fsync_rename "$PIN_TMP" "$DEST/PIN.json"
log "pinned hermes-agent $COMMIT"
