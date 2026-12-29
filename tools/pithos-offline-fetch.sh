#!/usr/bin/env bash
# pithos-offline-fetch.sh — resumable, hash-verified download of Melos, Opsis and
# baseline model files into a local cache. Safe to re-run after a power loss.
# Never pipes a download into a shell. Works on any Linux laptop with internet.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LOCK="$REPO_ROOT/offline/image.lock"
CACHE=""
TIER="bc250"
INCLUDE_14B=0
PIN_LOCK=0
DRY_RUN=0
BUDGET_ONLY=0

die() { echo "pithos-offline-fetch: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-fetch: $*"; }

usage() {
  cat <<'EOF'
Usage: tools/pithos-offline-fetch.sh --cache-dir <dir> [options]

Download every required Melos and Opsis model file listed in offline/image.lock
into a local cache. Partial files are kept as <file>.part and resumed.

Options:
  --cache-dir <dir>     Destination cache (required unless --budget)
  --lock <path>         Lockfile (default: offline/image.lock)
  --tier bc250|full     bc250 = default 128 GB USB set; full adds 14B video
  --include-14b-video   Same as --tier full
  --pin-lock            After a verified download, pin SHA-256s into the lockfile
  --budget              Print the 128 GB USB disk-budget summary and exit
  --dry-run             Print the download plan; write nothing
  --help                Show this help
EOF
}

need_arg() { [ "$#" -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --cache-dir) need_arg "$@"; CACHE="$2"; shift 2 ;;
    --lock) need_arg "$@"; LOCK="$2"; shift 2 ;;
    --tier) need_arg "$@"; TIER="$2"; shift 2 ;;
    --include-14b-video) INCLUDE_14B=1; TIER="full"; shift ;;
    --pin-lock) PIN_LOCK=1; shift ;;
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
usb = 128 * 10**9
# Measured sizes from the pinned Hugging Face / UVR artifacts (bytes).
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
def selected(m):
    if m.get("optional_group") == "14b-video" and not include_14b:
        return False
    return True
print("128 GB USB disk budget (decimal GB estimates)")
print("  USB capacity:                 128.00 GB")
print("  CachyOS ISO [EST]:              3.50 GB")
print("  Payload + repos [EST]:          2.00 GB")
total = iso_est + payload_est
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
if budget_only:
    sys.exit(0)
PY

if [ "$BUDGET_ONLY" -eq 1 ]; then
  exit 0
fi

[ -n "$CACHE" ] || die "--cache-dir is required (or use --budget)"
command -v curl >/dev/null || die "curl is required to fetch models (install curl; never pipe downloads into a shell)"
"$SCRIPT_DIR/pithos-offline-prereqs.sh" --mode fetch >/dev/null

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$CACHE/models"
fi
PLAN="$(mktemp)"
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
    for rel in required:
        want = files.get(rel)
        if not want:
            raise SystemExit("pithos-offline-fetch: ERROR: %s missing sha256 for %s" % (m["id"], rel))
        if sources.get("url") and len(required) == 1:
            url = sources["url"]
        elif sources.get("base_url"):
            # Map staged relative paths back to the upstream repo layout.
            upstream = rel
            if m["id"] == "melos_whisper_small" and rel.startswith("whisper/faster-whisper-small/"):
                upstream = rel.split("/", 2)[-1]
            elif m["id"] == "melos_separator_bs_roformer":
                upstream = os.path.basename(rel)
            url = sources["base_url"].rstrip("/") + "/" + upstream
        else:
            raise SystemExit("pithos-offline-fetch: ERROR: %s has no download source" % m["id"])
        target = os.path.join(cache, dest, rel)
        print("\t".join([m["id"], rel, want, url, target]))
PY

log "download plan:"
while IFS=$'\t' read -r mid rel want url target; do
  echo "  - $mid $rel"
  echo "      $url"
done < "$PLAN"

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
  # Resume a partial file. Download to a file; never pipe into a shell.
  curl -L --fail --retry 4 --retry-delay 2 -C - -o "$part" "$url"
  local got
  got="$(sha256sum "$part" | cut -d' ' -f1)"
  [ "$got" = "$want" ] || die "SHA-256 mismatch for $dest (expected $want, got $got)"
  mv -f "$part" "$dest"
}

while IFS=$'\t' read -r mid rel want url target; do
  download_one "$url" "$target" "$want"
  # Also mirror into models/<id>/ so --from-local caches stay simple.
  mirror="$CACHE/models/$mid/$rel"
  if [ "$mirror" != "$target" ]; then
    mkdir -p "$(dirname "$mirror")"
    if [ ! -f "$mirror" ] || [ "$(sha256sum "$mirror" | cut -d' ' -f1)" != "$want" ]; then
      cp "$target" "$mirror"
    fi
  fi
done < "$PLAN"

if [ "$PIN_LOCK" -eq 1 ]; then
  "$SCRIPT_DIR/pithos-offline-pin.sh" --lock "$LOCK" --from-cache "$CACHE"
fi

log "cache ready: $CACHE"
log "build with: tools/pithos-offline-build.sh --out-dir <dir> --from-local $CACHE --sign-key <key>"
