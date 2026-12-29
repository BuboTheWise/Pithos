#!/usr/bin/env bash
# pithos-offline-fetch.sh — resumable, hash-verified download of Melos, Opsis and
# baseline model files. Default destination is the prepared USB stick.
# Safe to re-run after a power loss. Never pipes a download into a shell.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

LOCK="$REPO_ROOT/offline/image.lock"
CACHE=""
TARGET_USB=""
HOST_CACHE=0
TIER="bc250"
INCLUDE_14B=0
PIN_LOCK=0
DRY_RUN=0
BUDGET_ONLY=0
FETCH_REPOS=1
ISO_URL=""
ISO_SHA=""

die() { echo "pithos-offline-fetch: ERROR: $*" >&2; exit 1; }
refuse() { echo "pithos-offline-fetch: REFUSED: $*" >&2; exit 2; }
log() { echo "pithos-offline-fetch: $*"; }

usage() {
  cat <<'EOF'
Usage:
  tools/pithos-offline-fetch.sh [--target-usb <mount|device>] [options]
  tools/pithos-offline-fetch.sh --host-cache --cache-dir <dir> [options]

Download every required Melos and Opsis model file listed in offline/image.lock.
Default: write straight to a mounted PITHOS-PAYLOAD (auto-detected, or --target-usb).
Partial files stay as <file>.part on the stick and resume after unplug or power loss.

Options:
  --target-usb <path>   Mountpoint or device of the prepared stick
  --host-cache          CI/dry-run path: write to --cache-dir on the host disk
  --cache-dir <dir>     Host cache (requires --host-cache) 
  --lock <path>         Lockfile (default: offline/image.lock)
  --tier bc250|full     bc250 = default 128 GB USB set; full adds 14B video
  --include-14b-video   Same as --tier full
  --pin-lock            After a verified download, pin SHA-256s into the lockfile
  --iso-url <url>       Download the CachyOS ISO onto the stick
  --iso-sha256 <hex>    Expected ISO SHA-256
  --skip-repos          Do not clone pinned repo bundles
  --budget              Print the 128 GB USB disk-budget summary and exit
  --dry-run             Print the download plan; write nothing
  --help                Show this help
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --cache-dir) need_arg "$@"; CACHE="$2"; shift 2 ;;
    --target-usb) need_arg "$@"; TARGET_USB="$2"; shift 2 ;;
    --host-cache) HOST_CACHE=1; shift ;;
    --lock) need_arg "$@"; LOCK="$2"; shift 2 ;;
    --tier) need_arg "$@"; TIER="$2"; shift 2 ;;
    --include-14b-video) INCLUDE_14B=1; TIER="full"; shift ;;
    --pin-lock) PIN_LOCK=1; shift ;;
    --iso-url) need_arg "$@"; ISO_URL="$2"; shift 2 ;;
    --iso-sha256) need_arg "$@"; ISO_SHA="$2"; shift 2 ;;
    --skip-repos) FETCH_REPOS=0; shift ;;
    --budget) BUDGET_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

case "$TIER" in bc250|full) ;; *) die "--tier must be bc250 or full" ;; esac
command -v python3 >/dev/null || die "python3 is required"
command -v sha256sum >/dev/null || die "sha256sum is required"
[ -f "$LOCK" ] || die "lockfile not found: $LOCK"

python3 - "$LOCK" "$TIER" "$INCLUDE_14B" "$BUDGET_ONLY" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1], encoding="utf-8"))
tier, include_14b, budget_only = sys.argv[2], sys.argv[3] == "1" or sys.argv[2] == "full", sys.argv[4] == "1"
sizes = {
    "melos_acestep_15": 4787825604 + 3841215 + 1968 + 13130 + 96036 + 1968,
    "melos_acestep_vae": 337431388 + 425,
    "melos_acestep_lm_1_7b": 3708521528 + 2217787 + 4168 + 1385 + 1671853 + 1824199 + 24321939 + 14072925 + 2776833,
    "melos_acestep_embedding": 1191586416 + 1671853 + 11423705 + 2776833 + 707 + 4116 + 1359 + 613 + 5404,
    "melos_separator_bs_roformer": 639331213,
    "melos_whisper_small": 483546902 + 2370 + 2203239 + 459861,
    "opsis_wan22_ti2v_5b": 5231471198,
    "opsis_wan22_umt5_xxl": 6733337738 + 6623 + 4548313 + 16837417 + 61728,
    "opsis_wan22_vae": 2818780191,
    "opsis_qwen_image_keyframes": 20488214767 + 20488214755 + 253806966 + 9432992295 + 1050 + 3217 + 1671853 + 788 + 4686 + 904 + 3383407,
    "opsis_wan22_i2v_14b": 14904660417 * 2,
    "opsis_wan22_t2v_14b": 14903022013 * 2,
    "opsis_wan22_14b_support": 507593157 + 507684560 + 2386119506 + 5069051 + 280 + 17082660 + 418,
    "baseline_llm_abliterated_9b": 6600000000,
}
iso_est = 3500000000
payload_est = 2000000000
print("128 GB USB disk budget (decimal GB estimates)")
print("  USB capacity:                 128.00 GB")
print("  CachyOS ISO [EST]:              3.50 GB")
print("  Payload + repos [EST]:          2.00 GB")
print("  %-32s %8s  %s" % ("item", "GB", "tier"))
bc250 = 0
full = 0
for m in lock.get("models", []):
    sz = sizes.get(m["id"], 0)
    group = m.get("optional_group") or "bc250"
    mark = "default 128 GB" if group != "14b-video" else "optional 24 GB+ / does not fit with keyframes on 128 GB"
    print("  %-32s %8.2f  %s" % (m["id"], sz / 1e9, mark))
    if group != "14b-video":
        bc250 += sz
    full += sz
print("  default BC-250 models:        %8.2f GB" % (bc250 / 1e9))
print("  default stick total [EST]:    %8.2f GB" % ((iso_est + payload_est + bc250) / 1e9))
print("  with optional 14B video:      %8.2f GB" % ((iso_est + payload_est + full) / 1e9))
print("  14B + keyframes exceeds 128 GB; keep 14B on a second stick or omit keyframes.")
print("  SanDisk Ultra Fit write speed is typically 20-40 MB/s [EST]; a full default fetch can take several hours.")
if budget_only:
    sys.exit(0)
PY

if [ "$BUDGET_ONLY" -eq 1 ]; then
  exit 0
fi

USB_MOUNT=""
if [ "$HOST_CACHE" -eq 1 ]; then
  [ -n "$CACHE" ] || die "--host-cache requires --cache-dir"
elif [ -n "$CACHE" ] && [ -z "$TARGET_USB" ]; then
  # Backward-compatible explicit host cache for existing CI tests.
  HOST_CACHE=1
else
  USB_MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
  [ -n "$USB_MOUNT" ] || die "no mounted PITHOS-PAYLOAD found; run tools/pithos-usb-prepare.sh first, or pass --host-cache --cache-dir for CI"
  CACHE="$(pithos_usb_cache_dir "$USB_MOUNT")"
fi

command -v curl >/dev/null || die "curl is required to fetch models (install curl; never pipe downloads into a shell)"
"$SCRIPT_DIR/pithos-offline-prereqs.sh" --mode fetch >/dev/null

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$CACHE/models" "$CACHE/repos" "$CACHE/iso" "$CACHE/tmp"
fi

PLAN="$(mktemp "${TMPDIR:-/tmp}/pithos-fetch-plan.XXXXXX")"
trap 'rm -f "$PLAN"' EXIT

python3 - "$LOCK" "$CACHE" "$TIER" "$INCLUDE_14B" > "$PLAN" <<'PY'
import json, os, sys
lock = json.load(open(sys.argv[1], encoding="utf-8"))
cache, tier, include_14b = sys.argv[2], sys.argv[3], sys.argv[4] == "1" or sys.argv[3] == "full"
for m in lock.get("models", []):
    if m.get("status") != "pinned":
        continue
    if m.get("optional_group") == "14b-video" and not include_14b:
        continue
    if m["id"].startswith("baseline_"):
        continue
    sources = m.get("sources") or {}
    dest = m.get("destination") or ("models/" + m["id"])
    files = {f["path"]: f["sha256"] for f in m.get("files") or []}
    required = m.get("required_files") or list(files)
    size_hint = 0
    for rel in required:
        want = files.get(rel)
        if not want:
            raise SystemExit("pithos-offline-fetch: ERROR: %s missing sha256 for %s" % (m["id"], rel))
        if sources.get("url") and len(required) == 1:
            url = sources["url"]
        elif sources.get("base_url"):
            upstream = rel
            if m["id"] == "melos_whisper_small" and rel.startswith("whisper/faster-whisper-small/"):
                upstream = rel.split("/", 2)[-1]
            elif m["id"] == "melos_separator_bs_roformer":
                upstream = os.path.basename(rel)
            url = sources["base_url"].rstrip("/") + "/" + upstream
        else:
            raise SystemExit("pithos-offline-fetch: ERROR: %s has no download source" % m["id"])
        target = os.path.join(cache, dest, rel)
        print("\t".join([m["id"], rel, want, url, target, str(size_hint)]))
PY

need_bytes=0
log "download plan:"
while IFS=$'\t' read -r mid rel want url target hint; do
  : "$hint"
  echo "  - $mid $rel"
  echo "      $url"
  if [ -f "$target" ]; then
    continue
  fi
  # Conservative free-space check: at least 1 MiB per remaining file plus ISO.
  need_bytes=$((need_bytes + 1048576))
done < "$PLAN"

if [ -n "$ISO_URL" ]; then
  need_bytes=$((need_bytes + 4000000000))
  log "ISO $ISO_URL"
fi

SPACE_ROOT="$CACHE"
if [ -n "$USB_MOUNT" ]; then
  SPACE_ROOT="$USB_MOUNT"
fi
if [ "$DRY_RUN" -eq 0 ] && [ -d "$SPACE_ROOT" ]; then
  free="$(pithos_usb_free_bytes "$SPACE_ROOT")"
  if [ "$free" -lt "$need_bytes" ]; then
    refuse "not enough free space on $SPACE_ROOT: have $free bytes, need about $need_bytes"
  fi
  log "free space on $SPACE_ROOT: $free bytes"
fi
if [ "$DRY_RUN" -eq 0 ] && [ -n "$USB_MOUNT" ]; then
  pithos_usb_set_tmpdir "$USB_MOUNT"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: nothing written"
  exit 0
fi

download_one() {
  local url="$1" dest="$2" want="$3"
  local part="${dest}.part"
  mkdir -p "$(dirname "$dest")"
  if [ -f "$dest" ]; then
    local got
    got="$(sha256sum "$dest" | cut -d' ' -f1)"
    if [ "$got" = "$want" ]; then
      log "already verified: $dest"
      return 0
    fi
    log "replacing $dest (hash mismatch)"
    rm -f "$dest"
  fi
  log "fetch $url"
  curl -L --fail --retry 4 --retry-delay 2 -C - --progress-bar -o "$part" "$url"
  local got
  got="$(sha256sum "$part" | cut -d' ' -f1)"
  [ "$got" = "$want" ] || die "SHA-256 mismatch for $dest (expected $want, got $got)"
  pithos_usb_fsync_rename "$part" "$dest"
}

while IFS=$'\t' read -r mid rel want url target hint; do
  : "$hint"
  download_one "$url" "$target" "$want"
  mirror="$CACHE/models/$mid/$rel"
  if [ "$mirror" != "$target" ]; then
    mkdir -p "$(dirname "$mirror")"
    if [ ! -f "$mirror" ] || [ "$(sha256sum "$mirror" | cut -d' ' -f1)" != "$want" ]; then
      cp "$target" "$mirror"
      sync -f "$mirror" 2>/dev/null || true
    fi
  fi
done < "$PLAN"

if [ -n "$ISO_URL" ]; then
  iso_name="$(basename "${ISO_URL%%\?*}")"
  iso_dest="$CACHE/iso/$iso_name"
  iso_part="${iso_dest}.part"
  mkdir -p "$CACHE/iso"
  if [ -f "$iso_dest" ] && [ -n "$ISO_SHA" ] && [ "$(sha256sum "$iso_dest" | cut -d' ' -f1)" = "$ISO_SHA" ]; then
    log "ISO already verified: $iso_dest"
  else
    log "fetch ISO $ISO_URL"
    curl -L --fail --retry 4 --retry-delay 2 -C - --progress-bar -o "$iso_part" "$ISO_URL"
    if [ -n "$ISO_SHA" ]; then
      got="$(sha256sum "$iso_part" | cut -d' ' -f1)"
      [ "$got" = "$ISO_SHA" ] || die "ISO SHA-256 mismatch (expected $ISO_SHA, got $got)"
    fi
    pithos_usb_fsync_rename "$iso_part" "$iso_dest"
  fi
fi

if [ "$FETCH_REPOS" -eq 1 ]; then
  command -v git >/dev/null || die "git is required to fetch repo bundles"
  python3 - "$LOCK" "$CACHE/repos" <<'PY'
import json, os, subprocess, sys
lock = json.load(open(sys.argv[1], encoding="utf-8"))
dest_root = sys.argv[2]
os.makedirs(dest_root, exist_ok=True)
for repo in lock.get("repos", []):
    name, url, sha, bn = repo["name"], repo["url"], repo["commit"], repo["bundle_name"]
    bundle = os.path.join(dest_root, bn)
    clone = os.path.join(dest_root, name)
    if os.path.isfile(bundle):
        try:
            heads = subprocess.check_output(["git", "bundle", "list-heads", bundle], text=True)
            if sha in heads:
                print("pithos-offline-fetch: repo already bundled: %s" % name)
                continue
        except Exception:
            pass
    work = clone + ".fetch"
    if os.path.isdir(work):
        subprocess.call(["rm", "-rf", work])
    os.makedirs(work, exist_ok=True)
    subprocess.check_call(["git", "init", "-q", work])
    fetched = subprocess.call(["git", "-C", work, "fetch", "-q", "--no-tags", url, sha])
    if fetched != 0:
        subprocess.check_call(["git", "-C", work, "fetch", "-q", "--no-tags", url, "+refs/*:refs/*"])
    subprocess.check_call(["git", "-C", work, "checkout", "-q", "--detach", sha])
    head = subprocess.check_output(["git", "-C", work, "rev-parse", "HEAD"], text=True).strip()
    if head != sha:
        raise SystemExit("pithos-offline-fetch: ERROR: %s HEAD %s != pin %s" % (name, head, sha))
    tmp_bundle = bundle + ".part"
    subprocess.check_call(["git", "-C", work, "bundle", "create", tmp_bundle, "HEAD"])
    os.replace(tmp_bundle, bundle)
    if os.path.isdir(clone):
        subprocess.call(["rm", "-rf", clone])
    subprocess.check_call(["git", "clone", "-q", bundle, clone])
    subprocess.call(["rm", "-rf", work])
    print("pithos-offline-fetch: bundled %s @ %s" % (name, sha))
PY
fi

if [ "$PIN_LOCK" -eq 1 ]; then
  "$SCRIPT_DIR/pithos-offline-pin.sh" --lock "$LOCK" --from-cache "$CACHE"
fi

if [ -n "$USB_MOUNT" ]; then
  python3 - "$USB_MOUNT/.pithos-usb/state.json" <<'PY'
import json, os, sys, time
path = sys.argv[1]
os.makedirs(os.path.dirname(path), exist_ok=True)
data = {}
if os.path.isfile(path):
    try:
        data = json.load(open(path, encoding="utf-8"))
    except Exception:
        data = {}
data.setdefault("schema", "pithos-usb-state/1")
data["fetch"] = "done"
data["updated_utc"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
    f.flush()
    os.fsync(f.fileno())
os.replace(tmp, path)
PY
fi

log "cache ready: $CACHE"
if [ -n "$USB_MOUNT" ]; then
  log "build with: tools/pithos-offline-build.sh --target-usb $USB_MOUNT --sign-key <key>"
else
  log "build with: tools/pithos-offline-build.sh --out-dir <dir> --from-local $CACHE --sign-key <key>"
fi
