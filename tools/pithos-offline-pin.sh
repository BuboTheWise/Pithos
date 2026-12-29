#!/usr/bin/env bash
# pithos-offline-pin.sh — pin verified SHA-256 digests and 40-character repo commits
# into offline/image.lock without manual JSON surgery.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"
LOCK="$REPO_ROOT/offline/image.lock"
REFRESH_REPOS=0
ISO=""
MODEL=""
MODEL_FILE=""
MODEL_DIR=""
CACHE=""
TARGET_USB=""
DRY_RUN=0

die() { echo "pithos-offline-pin: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-pin: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-pin.sh --refresh-repos [--lock <path>] [--dry-run]
  tools/pithos-offline-pin.sh --iso <path> [--lock <path>] [--dry-run]
  tools/pithos-offline-pin.sh --model <id> --file <path> [--lock <path>]
  tools/pithos-offline-pin.sh --model <id> --dir <dir> [--lock <path>]
  tools/pithos-offline-pin.sh --from-cache <cache-dir> [--lock <path>] [--dry-run]
  tools/pithos-offline-pin.sh --target-usb <mount|device> [--iso <path>] [--model <id> --file <path>]

Pins exact 40-character Git SHAs and SHA-256 digests into offline/image.lock.
Never writes branch names. --from-cache hashes every required file already
downloaded under <cache>/models/<id>/ or <cache>/<destination>/.
--target-usb copies the ISO or GGUF onto the stick cache, then pins from there.
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --lock) need_arg "$@"; LOCK="$2"; shift 2 ;;
    --refresh-repos) REFRESH_REPOS=1; shift ;;
    --iso) need_arg "$@"; ISO="$2"; shift 2 ;;
    --model) need_arg "$@"; MODEL="$2"; shift 2 ;;
    --file) need_arg "$@"; MODEL_FILE="$2"; shift 2 ;;
    --dir) need_arg "$@"; MODEL_DIR="$2"; shift 2 ;;
    --from-cache) need_arg "$@"; CACHE="$2"; shift 2 ;;
    --target-usb) need_arg "$@"; TARGET_USB="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

command -v python3 >/dev/null || die "python3 is required"
command -v sha256sum >/dev/null || die "sha256sum is required"
[ -f "$LOCK" ] || die "lockfile not found: $LOCK"

USB_MOUNT=""
if [ -n "$TARGET_USB" ]; then
  USB_MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
fi
if [ -n "$TARGET_USB" ]; then
  [ -n "$USB_MOUNT" ] || die "no mounted PITHOS-PAYLOAD for --target-usb $TARGET_USB"
  pithos_usb_set_tmpdir "$USB_MOUNT"
  CACHE="${CACHE:-$(pithos_usb_cache_dir "$USB_MOUNT")}"
  mkdir -p "$CACHE/iso" "$CACHE/models"
  if [ -n "$ISO" ] && [ -f "$ISO" ]; then
    iso_dest="$CACHE/iso/$(basename "$ISO")"
    if [ "$(readlink -f "$ISO")" != "$(readlink -f "$iso_dest" 2>/dev/null || true)" ]; then
      cp "$ISO" "$iso_dest.part"
      pithos_usb_fsync_rename "$iso_dest.part" "$iso_dest"
    fi
    ISO="$iso_dest"
  fi
  if [ -n "$MODEL_FILE" ] && [ -f "$MODEL_FILE" ]; then
    mkdir -p "$CACHE/models/${MODEL:-baseline_llm_abliterated_9b}"
    model_dest="$CACHE/models/${MODEL:-baseline_llm_abliterated_9b}/$(basename "$MODEL_FILE")"
    if [ "$(readlink -f "$MODEL_FILE")" != "$(readlink -f "$model_dest" 2>/dev/null || true)" ]; then
      cp "$MODEL_FILE" "$model_dest.part"
      pithos_usb_fsync_rename "$model_dest.part" "$model_dest"
    fi
    MODEL_FILE="$model_dest"
  fi
fi

if [ "$REFRESH_REPOS" -eq 1 ]; then
  command -v git >/dev/null || die "git is required for --refresh-repos"
  python3 - "$LOCK" "$DRY_RUN" <<'PY'
import json, re, subprocess, sys
lock_path, dry = sys.argv[1], sys.argv[2] == "1"
lock = json.load(open(lock_path, encoding="utf-8"))
sha40 = re.compile(r"^[0-9a-f]{40}$")
changed = []
for repo in lock["repos"]:
    url = repo["url"]
    name = repo["name"]
    # Prefer the remote default branch HEAD, never a floating name as the pin.
    out = subprocess.check_output(["git", "ls-remote", "--symref", url, "HEAD"], text=True)
    sha = None
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] == "HEAD" and sha40.match(parts[0]):
            sha = parts[0]
    if not sha:
        raise SystemExit("pithos-offline-pin: ERROR: could not resolve 40-char HEAD for %s" % name)
    if repo["commit"] != sha:
        changed.append((name, repo["commit"], sha))
        repo["commit"] = sha
    print("pithos-offline-pin: %s %s" % (name, sha))
if dry:
    print("pithos-offline-pin: dry run: lockfile not written")
else:
    with open(lock_path, "w", encoding="utf-8") as f:
        json.dump(lock, f, indent=2)
        f.write("\n")
    print("pithos-offline-pin: updated %d repo pin(s)" % len(changed))
PY
fi

if [ -n "$ISO" ]; then
  [ -f "$ISO" ] || die "ISO not found: $ISO"
  ISO_SHA="$(sha256sum "$ISO" | cut -d' ' -f1)"
  ISO_NAME="$(basename "$ISO")"
  python3 - "$LOCK" "$ISO_SHA" "$ISO_NAME" "$DRY_RUN" <<'PY'
import json, sys
lock_path, digest, name, dry = sys.argv[1:5]
lock = json.load(open(lock_path, encoding="utf-8"))
iso = lock.setdefault("base_iso", {})
iso["status"] = "pinned"
iso["sha256"] = digest
iso["filename"] = name
print("pithos-offline-pin: base_iso %s sha256 %s" % (name, digest))
if dry != "1":
    with open(lock_path, "w", encoding="utf-8") as f:
        json.dump(lock, f, indent=2)
        f.write("\n")
else:
    print("pithos-offline-pin: dry run: lockfile not written")
PY
fi

if [ -n "$MODEL" ]; then
  [ -n "$MODEL_FILE" ] || [ -n "$MODEL_DIR" ] || die "--model requires --file or --dir"
  python3 - "$LOCK" "$MODEL" "$MODEL_FILE" "$MODEL_DIR" "$DRY_RUN" <<'PY'
import hashlib, json, os, sys
lock_path, model_id, model_file, model_dir, dry = sys.argv[1:6]
lock = json.load(open(lock_path, encoding="utf-8"))
models = {m["id"]: m for m in lock.get("models", [])}
if model_id not in models:
    raise SystemExit("pithos-offline-pin: ERROR: unknown model id %s" % model_id)
m = models[model_id]

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

entries = []
required = list(m.get("required_files") or [])
if model_file:
    if not os.path.isfile(model_file):
        raise SystemExit("pithos-offline-pin: ERROR: file not found: %s" % model_file)
    rel = required[0] if len(required) == 1 else os.path.basename(model_file)
    entries.append({"path": rel, "sha256": digest(model_file)})
else:
    if not os.path.isdir(model_dir):
        raise SystemExit("pithos-offline-pin: ERROR: directory not found: %s" % model_dir)
    paths = required or []
    if not paths:
        for root, _, fns in os.walk(model_dir):
            for fn in fns:
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, model_dir).replace(os.sep, "/")
                paths.append(rel)
        paths.sort()
    for rel in paths:
        full = os.path.join(model_dir, rel)
        if not os.path.isfile(full):
            raise SystemExit("pithos-offline-pin: ERROR: missing %s" % full)
        entries.append({"path": rel, "sha256": digest(full)})
if not entries:
    raise SystemExit("pithos-offline-pin: ERROR: no files to pin for %s" % model_id)
m["status"] = "pinned"
m["files"] = entries
m["sha256"] = entries[0]["sha256"]
if required and {e["path"] for e in entries} != set(required):
    raise SystemExit("pithos-offline-pin: ERROR: pinned files do not match required_files for %s" % model_id)
print("pithos-offline-pin: pinned %s (%d file(s))" % (model_id, len(entries)))
if dry != "1":
    with open(lock_path, "w", encoding="utf-8") as f:
        json.dump(lock, f, indent=2)
        f.write("\n")
else:
    print("pithos-offline-pin: dry run: lockfile not written")
PY
fi

if [ -n "$CACHE" ]; then
  [ -d "$CACHE" ] || die "cache directory not found: $CACHE"
  python3 - "$LOCK" "$CACHE" "$DRY_RUN" <<'PY'
import hashlib, json, os, sys
lock_path, cache, dry = sys.argv[1:4]
lock = json.load(open(lock_path, encoding="utf-8"))

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

pinned = 0
for m in lock.get("models", []):
    required = list(m.get("required_files") or [])
    if not required:
        continue
    dest = m.get("destination")
    entries = []
    missing = []
    for rel in required:
        candidates = [
            os.path.join(cache, "models", m["id"], rel),
        ]
        if dest:
            candidates.append(os.path.join(cache, dest, rel))
        src = next((c for c in candidates if os.path.isfile(c)), None)
        if src is None:
            missing.append(rel)
            continue
        entries.append({"path": rel, "sha256": digest(src)})
    if missing:
        print("pithos-offline-pin: skip %s (missing %s)" % (m["id"], ", ".join(missing)))
        continue
    m["status"] = "pinned"
    m["files"] = entries
    m["sha256"] = entries[0]["sha256"]
    pinned += 1
    print("pithos-offline-pin: pinned %s from cache" % m["id"])
print("pithos-offline-pin: pinned %d model(s) from cache" % pinned)
if dry != "1":
    with open(lock_path, "w", encoding="utf-8") as f:
        json.dump(lock, f, indent=2)
        f.write("\n")
else:
    print("pithos-offline-pin: dry run: lockfile not written")
PY
fi

if [ "$REFRESH_REPOS" -eq 0 ] && [ -z "$ISO" ] && [ -z "$MODEL" ] && [ -z "$CACHE" ]; then
  usage >&2
  exit 1
fi
