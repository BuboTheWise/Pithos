#!/usr/bin/env bash
# pithos-offline-build.sh — host-agnostic, sterile, OPSEC-clean offline bundle builder.
#
# Builds a signed Pithos offline payload from pinned inputs in offline/image.lock.
# Runs on any Linux laptop (fetching pinned commits from public upstreams) or on an
# existing, possibly air-gapped, Pithos box (--from-local <cache-dir>).
# It never clones the host OS or /home: only pinned Git bundles, verified artifacts
# and the verifier script go into the payload. No root, no "curl | sh".
#
# Spec: docs/specs/OFFLINE-USB-IMAGE-SPEC.md §7.4 (community-buildable, anti-poisoning).
set -euo pipefail
umask 022

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=tools/pithos-usb-common.sh
. "$SCRIPT_DIR/pithos-usb-common.sh"

LOCK="$REPO_ROOT/offline/image.lock"
OUT_DIR=""
FROM_LOCAL=""
TARGET_USB=""
HOST_CACHE=0
OPSIS_PAYLOAD="bc250"
SKIP_MODELS=0
INCLUDE_14B=0
SIGN_KEY=""
SIGN_METHOD="ssh"
SIGNER_ID="pithos-community-builder"
EPHEMERAL=0
CVE_SCAN=0
DRY_RUN=0
BASE_ISO=""
BASE_ISO_SHA=""
PITHOS_SOURCE="$REPO_ROOT"

STAGE=""
PLAN=""
cleanup() { [ -n "$STAGE" ] && rm -rf "$STAGE"; [ -n "$PLAN" ] && rm -f "$PLAN"; return 0; }
trap cleanup EXIT

die() { echo "pithos-offline-build: ERROR: $*" >&2; exit 1; }
log() { echo "pithos-offline-build: $*"; }

usage() {
  cat <<'EOF'
Usage: tools/pithos-offline-build.sh --out-dir <dir> [options]

Host-agnostic, sterile builder for a signed Pithos offline payload.

Options:
  --out-dir <dir>            Output directory (required unless --dry-run or --target-usb). Must be empty or absent.
  --target-usb <mount|dev>   Build in place on a prepared stick (cache -> image/). Default when a stick is mounted.
  --host-cache               CI path: allow --out-dir on the host disk.
  --lock <path>              Lockfile (default: <repo>/offline/image.lock)
  --from-local <dir>         Air-gapped build: take repos from a local cache instead of GitHub.
                             Looked up as <dir>/repos/<name>.bundle, <dir>/repos/<name>[.git],
                             <dir>/<name>.bundle or <dir>/<name>[.git]. Models: <dir>/models/<id>/
  --opsis-payload <tier>     bc250 | full | none (default: bc250). none drops the Opsis-tier repos.
  --include-14b-video        Add the optional 24 GB+ Wan 2.2 14B tier: both i2v_2_2 and t2v_2_2
                             (high + low noise), plus their VAE and image encoder files.
                             Both pairs are required offline because Opsis falls back from i2v_2_2
                             to t2v_2_2 when a shot has no on-disk keyframe or persona portrait.
                             Default: 16 GB baseline (TI2V-5B + umt5-xxl + Wan 2.2 VAE).
  --skip-models              Do not bundle model weights (fast laptop smoke test); recorded in manifest.
  --base-iso <path>          CachyOS ISO to include (copied to base/<filename>)
  --base-iso-sha256 <hex>    Expected SHA-256 of --base-iso (overrides a pending-pin lock entry)
  --sign-key <path>          SSH ed25519 private key (ssh-keygen -Y sign) or minisign secret key
  --ephemeral-test-key       Generate a disposable LOCAL COMMUNITY TEST KEY in <out-dir>/../test-keys/
  --sign-method <ssh|minisign>  Default: ssh
  --signer-id <string>       Signer label recorded in manifest (default: pithos-community-builder)
  --pithos-source <dir>      Pithos checkout to bundle at its HEAD (default: this repo)
  --cve-scan                 Run osv-scanner / pip-audit if installed; result recorded in manifest
  --dry-run                  Validate lockfile and print the sterile build plan; write nothing
  --help                     Show this help

Wan2GP checkpoints are staged in <payload>/engines/Wan2GP/ckpts/.
The local cache may provide them as <cache>/models/<id>/<file> or
<cache>/engines/Wan2GP/ckpts/<file>.
For air-gapped execution, export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 before
starting Opsis, or use the payload's offline/opsis-offline wrapper.

Verify the result with:
  tools/pithos-offline-verify.sh --image-dir <dir> --pubkey <key.pub>
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --out-dir) need_arg "$@"; OUT_DIR="$2"; shift 2 ;;
    --target-usb) need_arg "$@"; TARGET_USB="$2"; shift 2 ;;
    --host-cache) HOST_CACHE=1; shift ;;
    --lock) need_arg "$@"; LOCK="$2"; shift 2 ;;
    --from-local) need_arg "$@"; FROM_LOCAL="$2"; shift 2 ;;
    --opsis-payload) need_arg "$@"; OPSIS_PAYLOAD="$2"; shift 2 ;;
    --include-14b-video) INCLUDE_14B=1; shift ;;
    --skip-models) SKIP_MODELS=1; shift ;;
    --base-iso) need_arg "$@"; BASE_ISO="$2"; shift 2 ;;
    --base-iso-sha256) need_arg "$@"; BASE_ISO_SHA="$2"; shift 2 ;;
    --sign-key) need_arg "$@"; SIGN_KEY="$2"; shift 2 ;;
    --ephemeral-test-key) EPHEMERAL=1; shift ;;
    --sign-method) need_arg "$@"; SIGN_METHOD="$2"; shift 2 ;;
    --signer-id) need_arg "$@"; SIGNER_ID="$2"; shift 2 ;;
    --pithos-source) need_arg "$@"; PITHOS_SOURCE="$2"; shift 2 ;;
    --cve-scan) CVE_SCAN=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

case "$OPSIS_PAYLOAD" in bc250|full|none) ;; *) die "--opsis-payload must be bc250, full or none" ;; esac
if [ "$INCLUDE_14B" -eq 1 ] && [ "$OPSIS_PAYLOAD" = none ]; then
  die "--include-14b-video cannot be combined with --opsis-payload none"
fi
case "$SIGN_METHOD" in ssh|minisign) ;; *) die "--sign-method must be ssh or minisign" ;; esac
[[ "$SIGNER_ID" =~ ^[A-Za-z0-9._@+-]+$ ]] || die "--signer-id may only contain letters, digits, . _ @ + -"
command -v python3 >/dev/null || die "python3 is required"
command -v git >/dev/null || die "git is required"
command -v sha256sum >/dev/null || die "sha256sum is required"
[ -f "$LOCK" ] || die "lockfile not found: $LOCK"
USB_MOUNT=""
if [ -n "$TARGET_USB" ] || { [ -z "$OUT_DIR" ] && [ "$HOST_CACHE" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; }; then
  USB_MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
fi
if [ -n "$USB_MOUNT" ]; then
  if [ "$DRY_RUN" -eq 0 ]; then
    python3 "$SCRIPT_DIR/pithos_nomad_images.py" --compose "$REPO_ROOT/nomad/compose.yml" check \
      --image-dir "$USB_MOUNT/nomad/images" \
      || die "USB build needs a digest-pinned archive for every enabled image in nomad/compose.yml"
  fi
  pithos_usb_set_tmpdir "$USB_MOUNT"
  FROM_LOCAL="${FROM_LOCAL:-$(pithos_usb_cache_dir "$USB_MOUNT")}"
  OUT_DIR="${OUT_DIR:-$(pithos_usb_image_dir "$USB_MOUNT")}"
  if [ -n "$SIGN_KEY" ]; then
    case "$(readlink -f "$SIGN_KEY")" in
      "$USB_MOUNT"/*) die "signing key must not live on the stick" ;;
    esac
  fi
  if [ "$EPHEMERAL" -eq 1 ]; then
    die "--ephemeral-test-key would write a private key next to the payload; pass --sign-key outside the stick"
  fi
fi
if [ "$DRY_RUN" -eq 0 ]; then
  [ -n "$OUT_DIR" ] || die "--out-dir is required (or use --target-usb / --dry-run)"
  if [ -z "$SIGN_KEY" ] && [ "$EPHEMERAL" -eq 0 ]; then
    die "no signing key: pass --sign-key <key> or --ephemeral-test-key (unsigned builds are not produced)"
  fi
  if [ -n "$SIGN_KEY" ] && [ ! -f "$SIGN_KEY" ]; then die "signing key not found: $SIGN_KEY"; fi
fi
if [ -n "$FROM_LOCAL" ]; then
  [ -d "$FROM_LOCAL" ] || die "--from-local directory not found: $FROM_LOCAL"
  BUILDER_MODE="from-local"
else
  BUILDER_MODE="online"
fi
if [ -n "$BASE_ISO" ]; then
  [ -f "$BASE_ISO" ] || die "--base-iso not found: $BASE_ISO"
fi
if [ -n "$BASE_ISO_SHA" ]; then
  [[ "$BASE_ISO_SHA" =~ ^[0-9a-f]{64}$ ]] || die "--base-iso-sha256 must be 64 lowercase hex characters"
  [ -n "$BASE_ISO" ] || die "--base-iso-sha256 requires --base-iso"
fi

# ---------------------------------------------------------------- lockfile validation + plan
PLAN="$(mktemp)"
LOCK_ABS="$(cd "$(dirname "$LOCK")" && pwd)/$(basename "$LOCK")"
python3 - "$LOCK_ABS" "$OPSIS_PAYLOAD" "$SKIP_MODELS" "$BASE_ISO" "$BASE_ISO_SHA" "$INCLUDE_14B" > "$PLAN" <<'PY' || exit 1
import json, re, sys
lock_path, opsis, skip_models, base_iso, base_iso_sha, include_14b = sys.argv[1:7]
def fail(msg):
    print("pithos-offline-build: ERROR: lockfile: " + msg, file=sys.stderr); sys.exit(1)
try:
    with open(lock_path, encoding="utf-8") as f:
        lock = json.load(f)
except Exception as e:
    fail("cannot parse JSON: %s" % e)
if not isinstance(lock, dict) or lock.get("schema_version") != "pithos-offline-lock/1":
    fail("schema_version must be pithos-offline-lock/1")
repos = lock.get("repos")
if not isinstance(repos, list) or not repos:
    fail("repos must be a non-empty list")
sha40 = re.compile(r"^[0-9a-f]{40}$")
sha256 = re.compile(r"^[0-9a-f]{64}$")
names, bundles = set(), set()
for r in repos:
    if not isinstance(r, dict):
        fail("each repo must be an object")
    for k in ("name", "url", "commit", "tier", "bundle_name"):
        if not isinstance(r.get(k), str) or not r.get(k):
            fail("repo entry missing %s" % k)
    name = r["name"]
    if not re.match(r"^[A-Za-z0-9._-]+$", name):
        fail("invalid repo name %r" % name)
    if name.lower() == "pithos" + "-music":
        fail("private repos are not allowed in the public lockfile")
    if name in names:
        fail("duplicate repo %s" % name)
    names.add(name)
    if not sha40.match(r["commit"]):
        fail("%s: commit %r is not a full 40-character lowercase hex SHA (floating refs are forbidden)" % (name, r["commit"]))
    if r["tier"] not in ("core", "companion", "opsis"):
        fail("%s: tier must be core, companion or opsis" % name)
    b = r["bundle_name"]
    if not re.match(r"^[A-Za-z0-9._-]+\.bundle$", b) or b in bundles:
        fail("%s: invalid or duplicate bundle_name %r" % (name, b))
    bundles.add(b)
    if "\t" in r["url"] or "\n" in r["url"]:
        fail("%s: invalid url" % name)
    selected = not (r["tier"] == "opsis" and opsis == "none")
    print("\t".join(["repo", name, r["url"], r["commit"], r["tier"], b, "yes" if selected else "no"]))

def check_artifact(kind, a):
    status = a.get("status")
    digest = a.get("sha256")
    if status not in ("pending-pin", "pinned"):
        fail("%s: status must be pending-pin or pinned" % kind)
    if status == "pinned":
        if not isinstance(digest, str) or not sha256.match(digest):
            fail("%s: pinned but sha256 is not 64 lowercase hex characters" % kind)
    elif digest is not None:
        fail("%s: pending-pin must have sha256 null" % kind)
    return status, digest

models = lock.get("models", [])
if not isinstance(models, list):
    fail("models must be a list")

# Canonical checkpoint inventory for the pinned Wan2GP. Keep in sync with offline/image.lock.
WAN_MODELS = {
    "opsis_wan22_ti2v_5b": {
        "files": [
            "wan2.2_text2video_5B_quanto_mbf16_int8.safetensors"
        ],
        "optional": None
    },
    "opsis_wan22_umt5_xxl": {
        "files": [
            "umt5-xxl/models_t5_umt5-xxl-enc-quanto_int8.safetensors",
            "umt5-xxl/special_tokens_map.json",
            "umt5-xxl/spiece.model",
            "umt5-xxl/tokenizer.json",
            "umt5-xxl/tokenizer_config.json"
        ],
        "optional": None
    },
    "opsis_wan22_vae": {
        "files": [
            "Wan2.2_VAE.safetensors"
        ],
        "optional": None
    },
    "opsis_wan22_i2v_14b": {
        "files": [
            "wan2.2_image2video_14B_high_quanto_mbf16_int8.safetensors",
            "wan2.2_image2video_14B_low_quanto_mbf16_int8.safetensors"
        ],
        "optional": "14b-video"
    },
    "opsis_wan22_t2v_14b": {
        "files": [
            "wan2.2_text2video_14B_high_quanto_mbf16_int8.safetensors",
            "wan2.2_text2video_14B_low_quanto_mbf16_int8.safetensors"
        ],
        "optional": "14b-video"
    },
    "opsis_wan22_14b_support": {
        "files": [
            "Wan2.1_VAE.safetensors",
            "Wan2.1_VAE_upscale2x_imageonly_real_v1.safetensors",
            "xlm-roberta-large/models_clip_open-clip-xlm-roberta-large-vit-huge-14-bf16.safetensors",
            "xlm-roberta-large/sentencepiece.bpe.model",
            "xlm-roberta-large/special_tokens_map.json",
            "xlm-roberta-large/tokenizer.json",
            "xlm-roberta-large/tokenizer_config.json"
        ],
        "optional": "14b-video"
    }
}

def safe_rel(p):
    return (isinstance(p, str) and p != "" and not p.startswith("/") and chr(92) not in p
            and all(part not in ("", ".", "..") for part in p.split("/"))
            and not any(c in p for c in ("\t", "\n", "\r", ",")))

wan_lock = any(isinstance(m, dict) and ("destination" in m or "required_files" in m or "optional_group" in m
               or (m.get("id") in WAN_MODELS and m.get("id") != "opsis_wan22_ti2v_5b")) for m in models)
if include_14b == "1" or (wan_lock and opsis != "none"):
    by_id = {m.get("id"): m for m in models if isinstance(m, dict) and isinstance(m.get("id"), str)}
    for mid, spec in WAN_MODELS.items():
        if spec["optional"] and include_14b != "1":
            continue
        if mid not in by_id:
            fail("missing required Wan2GP model %s%s" % (mid,
                 "; --include-14b-video requires both i2v_2_2 and t2v_2_2 pairs because shots without a keyframe or persona fall back to t2v_2_2" if include_14b == "1" else ""))
        if by_id[mid].get("destination") != "engines/Wan2GP/ckpts":
            fail("model %s: destination must be engines/Wan2GP/ckpts" % mid)

runtime_env = lock.get("runtime_env", {"HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1"})
if runtime_env != {"HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1"}:
    fail("runtime_env must set HF_HUB_OFFLINE and TRANSFORMERS_OFFLINE to 1")

model_ids, wan_paths = set(), set()
for m in models:
    if not isinstance(m, dict) or not isinstance(m.get("id"), str) or not re.match(r"^[A-Za-z0-9._-]+$", m["id"]):
        fail("model entry needs a simple id")
    if m["id"] in model_ids:
        fail("duplicate model %s" % m["id"])
    model_ids.add(m["id"])
    status, digest = check_artifact("model " + m["id"], m)
    files = m.get("files") or []
    if not isinstance(files, list):
        fail("model %s: files must be a list" % m["id"])
    for fe in files:
        if not isinstance(fe, dict) or not isinstance(fe.get("path"), str) or not sha256.match(str(fe.get("sha256", ""))):
            fail("model %s: each files[] entry needs path and sha256" % m["id"])
        p = fe["path"]
        if p.startswith("/") or ".." in p.split("/") or "\t" in p:
            fail("model %s: unsafe file path %r" % (m["id"], p))
    group = m.get("optional_group")
    if group is not None and group != "14b-video":
        fail("model %s: unknown optional_group %r" % (m["id"], group))
    destination = m.get("destination")
    required = m.get("required_files", [])
    allowed_dest = ("engines/Wan2GP/ckpts", "melos/checkpoints")
    if destination is not None and destination not in allowed_dest:
        fail("model %s: unsupported destination %r" % (m["id"], destination))
    if not isinstance(required, list) or any(not safe_rel(p) for p in required) or len(set(required)) != len(required):
        fail("model %s: required_files must be unique safe relative paths" % m["id"])
    if m["id"] in WAN_MODELS and (wan_lock or include_14b == "1"):
        spec = WAN_MODELS[m["id"]]
        if group != spec["optional"]:
            fail("model %s: optional_group must be %r" % (m["id"], spec["optional"]))
        if destination != "engines/Wan2GP/ckpts" or set(required) != set(spec["files"]):
            fail("model %s: required_files must list every Wan2GP checkpoint for this model" % m["id"])
    if destination:
        paths = [fe["path"] for fe in files]
        if any(not safe_rel(p) for p in paths):
            fail("model %s: unsafe checkpoint path" % m["id"])
        if status == "pinned" and (set(paths) != set(required) or len(paths) != len(set(paths))):
            fail("model %s: pinned files must match required_files exactly; missing: %s" % (
                m["id"], ", ".join(sorted(set(required) - set(paths))) or "(none; unexpected or duplicate files)"))
        for cp in required:
            key = destination + "/" + cp
            if key in wan_paths:
                fail("duplicate checkpoint path %s" % key)
            wan_paths.add(key)
    elif required:
        fail("model %s: required_files needs a destination" % m["id"])

    selected = not (m["id"].startswith("opsis_") and opsis == "none")
    if group == "14b-video" and include_14b != "1":
        selected = False
    include = skip_models != "1" and selected
    if include and status != "pinned":
        fail("model %s is pending-pin (no committed SHA-256); rerun with --skip-models until it is pinned" % m["id"])
    if include and not files:
        fail("model %s is pinned but lists no files" % m["id"])
    print("\t".join(["model", m["id"], status, digest or "-", "yes" if include else "no",
                     ",".join("%s=%s" % (fe["path"], fe["sha256"]) for fe in files) or "-"]))
    if destination:
        print("\t".join(["destination", m["id"], destination]))
        for cp in required:
            state = "yes" if include else ("optional" if group and include_14b != "1" else "no")
            print("\t".join(["checkpoint", m["id"], destination + "/" + cp, state]))

iso = lock.get("base_iso") or {"status": "pending-pin", "sha256": None}
status, digest = check_artifact("base_iso", iso)
if base_iso:
    if base_iso_sha:
        digest = base_iso_sha
    elif status != "pinned":
        fail("--base-iso given but base_iso is pending-pin; also pass --base-iso-sha256 <hex>")
    print("\t".join(["iso", "yes", digest]))
else:
    print("\t".join(["iso", "no", digest or "-"]))
PY

LOCK_SHA256="$(sha256sum "$LOCK_ABS" | cut -d' ' -f1)"

log "lockfile OK: $LOCK (sha256 $LOCK_SHA256)"
if [ -n "$FROM_LOCAL" ]; then MODE_DESC="$BUILDER_MODE ($FROM_LOCAL)"; else MODE_DESC="$BUILDER_MODE"; fi
if [ "$SKIP_MODELS" -eq 1 ]; then MODELS_DESC="skipped"; else MODELS_DESC="included"; fi
log "builder mode: $MODE_DESC; opsis payload: $OPSIS_PAYLOAD; models: $MODELS_DESC"
echo "Sterile build plan:"
echo "  - stage in a fresh temporary directory (mktemp -d); never copy host /home, keys or system state"
echo "  - bundle Pithos at HEAD of $PITHOS_SOURCE -> repos/Pithos.bundle"
while IFS=$'\t' read -r kind a b c d e f; do
  case "$kind" in
    repo) if [ "$f" = yes ]; then echo "  - bundle $a @ $c ($d) -> repos/$e"; else echo "  - skip $a (opsis payload none)"; fi ;;
    model) if [ "$d" = yes ]; then echo "  - include model $a (sha256 $c)"; else echo "  - skip model $a ($c)"; fi ;;
    checkpoint)
      case "$c" in
        yes) echo "      checkpoint -> $b" ;;
        optional) echo "      optional checkpoint (use --include-14b-video) -> $b" ;;
        *) echo "      skipped checkpoint -> $b" ;;
      esac ;;
    iso) if [ "$b" = yes ]; then echo "  - include base ISO $BASE_ISO (sha256 $b)"; else echo "  - no base ISO supplied (slot: $b)"; fi ;;
  esac
done < "$PLAN"
echo "  - copy tools/pithos-offline-verify.sh, tools/pithos-offline-bootstrap.sh and offline/image.lock into the payload root"
echo "  - add offline/opsis-offline, offline/melos-offline and offline env files (HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1)"
echo "  - run OPSEC/sterility scan (private keys, machine-id, .env, Wi-Fi PSKs, host home paths, host identifiers)"
echo "  - write manifest.json (sha256 of every payload file) and sign it with $SIGN_METHOD as '$SIGNER_ID'"

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: nothing written"
  exit 0
fi

# ---------------------------------------------------------------- signing key
if [ "$SIGN_METHOD" = ssh ]; then
  command -v ssh-keygen >/dev/null || die "ssh-keygen is required for --sign-method ssh"
else
  command -v minisign >/dev/null || die "minisign is required for --sign-method minisign"
fi

OUT_PARENT="$(dirname "$OUT_DIR")"
mkdir -p "$OUT_PARENT"
OUT_PARENT="$(cd "$OUT_PARENT" && pwd)"
OUT_DIR="$OUT_PARENT/$(basename "$OUT_DIR")"
if [ -e "$OUT_DIR" ] && [ -n "$(ls -A "$OUT_DIR" 2>/dev/null)" ]; then
  if [ -n "$USB_MOUNT" ] && [ -f "$OUT_DIR/manifest.json" ] && [ -f "$OUT_DIR/manifest.json.sig" ]; then
    PUB_TRY="${SIGN_KEY}.pub"
    if [ -f "$PUB_TRY" ] && bash "$SCRIPT_DIR/pithos-offline-verify.sh" --image-dir "$OUT_DIR" --pubkey "$PUB_TRY" --sign-method "$SIGN_METHOD" >/dev/null 2>&1; then
      log "payload already signed and verified on the stick; nothing to rebuild"
      exit 0
    fi
  fi
  if [ -n "$USB_MOUNT" ]; then
    log "removing incomplete payload on the stick before rebuild"
    rm -rf "$OUT_DIR"
    mkdir -p "$OUT_DIR"
  else
    die "--out-dir exists and is not empty: $OUT_DIR"
  fi
fi

KEY_LABEL="builder key"
if [ -z "$SIGN_KEY" ]; then
  KEY_DIR="$OUT_PARENT/test-keys"
  mkdir -p "$KEY_DIR"
  chmod 700 "$KEY_DIR"
  SIGN_KEY="$KEY_DIR/pithos-local-community-test-key"
  rm -f "$SIGN_KEY" "$SIGN_KEY.pub"
  if [ "$SIGN_METHOD" = ssh ]; then
    ssh-keygen -q -t ed25519 -N "" -C "pithos LOCAL COMMUNITY TEST KEY (disposable)" -f "$SIGN_KEY"
  else
    minisign -G -W -s "$SIGN_KEY" -p "$SIGN_KEY.pub" >/dev/null
  fi
  KEY_LABEL="LOCAL COMMUNITY TEST KEY (ephemeral, disposable; not an official release key)"
  {
    echo "LOCAL COMMUNITY TEST KEY - generated by tools/pithos-offline-build.sh --ephemeral-test-key."
    echo "Disposable key for laptop smoke tests only. It is not an official BuboTheWise release key."
    echo "Never copy the private key ($(basename "$SIGN_KEY")) onto install media or into a repository."
    echo "Verify a test build with: tools/pithos-offline-verify.sh --image-dir <dir> --pubkey $KEY_DIR/$(basename "$SIGN_KEY").pub --sign-method $SIGN_METHOD"
  } > "$KEY_DIR/README.txt"
  log "generated $KEY_LABEL at $SIGN_KEY"
fi

# ---------------------------------------------------------------- staging
STAGE="$(mktemp -d)"
PAYLOAD="$STAGE/payload"
WORK="$STAGE/work"
mkdir -p "$PAYLOAD/repos" "$WORK"
export GIT_TERMINAL_PROMPT=0

bundle_commit() { # <repo> <sha> <dest>
  local src="$1" sha="$2" dest="$3" tmp="$WORK/bundle-src" head bh
  rm -rf "$tmp"
  git clone -q --no-checkout --single-branch "$src" "$tmp" 2>/dev/null || return 1
  git -C "$tmp" cat-file -e "$sha^{commit}" 2>/dev/null || return 2
  git -C "$tmp" checkout -q --detach "$sha" || return 1
  head="$(git -C "$tmp" rev-parse HEAD)"
  [ "$head" = "$sha" ] || return 3
  git -C "$tmp" bundle create -q "$dest" HEAD 2>/dev/null || return 1
  git -C "$tmp" bundle verify "$dest" >/dev/null 2>&1 || return 1
  bh="$(git bundle list-heads "$dest" | awk '$2 == "HEAD" {print $1}')"
  [ "$bh" = "$sha" ] || return 3
  rm -rf "$tmp"
}

find_local_source() { # <name> <bundle_name> -> prints path
  local name="$1" bn="$2" c
  for c in "$FROM_LOCAL/repos/$bn" "$FROM_LOCAL/repos/$name" "$FROM_LOCAL/repos/$name.git" \
           "$FROM_LOCAL/$bn" "$FROM_LOCAL/$name" "$FROM_LOCAL/$name.git"; do
    if [ -e "$c" ]; then printf '%s\n' "$c"; return 0; fi
  done
  return 1
}

fetch_online() { # <url> <sha>
  local url="$1" sha="$2"
  rm -rf "$WORK/fetch"
  git init -q "$WORK/fetch"
  if ! git -C "$WORK/fetch" fetch -q --no-tags "$url" "$sha" 2>/dev/null; then
    git -C "$WORK/fetch" fetch -q --no-tags "$url" '+refs/*:refs/*' 2>/dev/null || return 1
  fi
  git -C "$WORK/fetch" cat-file -e "$sha^{commit}" 2>/dev/null || return 2
}

PITHOS_HEAD="$(git -C "$PITHOS_SOURCE" rev-parse HEAD 2>/dev/null)" || die "cannot read HEAD of Pithos source $PITHOS_SOURCE"
bundle_commit "$PITHOS_SOURCE" "$PITHOS_HEAD" "$PAYLOAD/repos/Pithos.bundle" || die "failed to bundle Pithos at $PITHOS_HEAD"
log "bundled Pithos @ $PITHOS_HEAD"
REPOS_TSV="$STAGE/repos.tsv"
printf 'Pithos\tlocal\t%s\tcore\tPithos.bundle\n' "$PITHOS_HEAD" > "$REPOS_TSV"

while IFS=$'\t' read -r kind a b c d e f; do
  [ "$kind" = repo ] || continue
  [ "$f" = yes ] || continue
  name="$a"; url="$b"; sha="$c"; tier="$d"; bn="$e"
  if [ "$BUILDER_MODE" = from-local ]; then
    src="$(find_local_source "$name" "$bn")" || die "$name: not found in --from-local cache $FROM_LOCAL"
    if [ -f "$src" ]; then
      rm -rf "$WORK/frombundle"
      git clone -q --bare "$src" "$WORK/frombundle" 2>/dev/null || die "$name: $src is not a valid git bundle or repo"
      src="$WORK/frombundle"
    fi
    bundle_commit "$src" "$sha" "$PAYLOAD/repos/$bn" || die "$name: pinned commit $sha not available in local cache (or bundle failed)"
  else
    fetch_online "$url" "$sha" || die "$name: could not fetch pinned commit $sha from $url"
    bundle_commit "$WORK/fetch" "$sha" "$PAYLOAD/repos/$bn" || die "$name: failed to bundle pinned commit $sha"
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$url" "$sha" "$tier" "$bn" >> "$REPOS_TSV"
  log "bundled $name @ $sha"
done < "$PLAN"

cp "$SCRIPT_DIR/pithos-offline-verify.sh" "$PAYLOAD/pithos-offline-verify.sh"
chmod 755 "$PAYLOAD/pithos-offline-verify.sh"
if [ -f "$SCRIPT_DIR/pithos-offline-bootstrap.sh" ]; then
  cp "$SCRIPT_DIR/pithos-offline-bootstrap.sh" "$PAYLOAD/pithos-offline-bootstrap.sh"
  chmod 755 "$PAYLOAD/pithos-offline-bootstrap.sh"
fi
mkdir -p "$PAYLOAD/offline"
cp "$LOCK_ABS" "$PAYLOAD/offline/image.lock"

# ---------------------------------------------------------------- models
MODELS_INCLUDED=false
MODELS_TSV="$STAGE/models.tsv"; : > "$MODELS_TSV"
PLAN_READ="$STAGE/plan.read"
cp "$PLAN" "$PLAN_READ"
while IFS=$'\t' read -r kind a b c d e f; do
  [ "$kind" = model ] || continue
  if [ "$d" != yes ]; then
    printf '%s\t%s\tnot-included\n' "$a" "$b" >> "$MODELS_TSV"
    continue
  fi
  [ "$BUILDER_MODE" = from-local ] || die "model $a: online model download is not implemented yet; build with --skip-models or --from-local"
  mdir="$FROM_LOCAL/models/$a"
  # PLAN is only read here; the loop below also reads it and never writes it.
  # shellcheck disable=SC2094
  dest_root="$(awk -F'\t' -v id="$a" '$1 == "destination" && $2 == id {print $3}' "$PLAN")"
  if [ ! -d "$mdir" ]; then
    if [ -z "$dest_root" ] || [ ! -d "$FROM_LOCAL/$dest_root" ]; then
      die "model $a: $mdir not found in local cache"
    fi
  fi
  IFS=',' read -r -a entries <<< "$e"
  for ent in "${entries[@]}"; do
    rel="${ent%%=*}"
    want="${ent##*=}"
    src="$mdir/$rel"
    if [ ! -f "$src" ] && [ -n "$dest_root" ] && [ -f "$FROM_LOCAL/$dest_root/$rel" ]; then
      src="$FROM_LOCAL/$dest_root/$rel"
    fi
    [ -f "$src" ] || die "model $a: missing file $rel"
    got="$(sha256sum "$src" | cut -d' ' -f1)"
    [ "$got" = "$want" ] || die "model $a: SHA-256 mismatch for $rel"
    target_root="$PAYLOAD/models/$a"
    if [ -n "$dest_root" ]; then target_root="$PAYLOAD/$dest_root"; fi
    mkdir -p "$target_root/$(dirname "$rel")"
    cp "$src" "$target_root/$rel"
  done
  printf '%s\t%s\tincluded\n' "$a" "$b" >> "$MODELS_TSV"
  MODELS_INCLUDED=true
  log "included model $a (SHA-256 verified)"
done < "$PLAN_READ"

# ---------------------------------------------------------------- offline runtime
cat > "$PAYLOAD/offline/opsis-offline.env" <<'ENV'
# Source before starting Opsis on an air-gapped host.
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
export HF_DATASETS_OFFLINE=1
ENV
cat > "$PAYLOAD/offline/melos-offline.env" <<'ENV'
# Source before starting Melos on an air-gapped host.
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
export HF_DATASETS_OFFLINE=1
ENV
cat > "$PAYLOAD/offline/opsis-offline" <<'WRAPPER'
#!/usr/bin/env bash
# Run Opsis without downloading missing checkpoints.
set -euo pipefail
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
export HF_DATASETS_OFFLINE=1
command -v opsis >/dev/null 2>&1 || { echo "opsis-offline: ERROR: opsis is not installed" >&2; exit 1; }
exec opsis "$@"
WRAPPER
chmod 755 "$PAYLOAD/offline/opsis-offline"
cat > "$PAYLOAD/offline/melos-offline" <<'WRAPPER'
#!/usr/bin/env bash
# Run Melos without downloading missing checkpoints.
set -euo pipefail
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
export HF_DATASETS_OFFLINE=1
command -v melos >/dev/null 2>&1 || { echo "melos-offline: ERROR: melos is not installed" >&2; exit 1; }
exec melos "$@"
WRAPPER
chmod 755 "$PAYLOAD/offline/melos-offline"

# ---------------------------------------------------------------- base ISO
ISO_STATUS="not-included"; ISO_SHA="-"; ISO_NAME="-"
while IFS=$'\t' read -r kind a b c d e f; do
  [ "$kind" = iso ] || continue
  if [ "$a" = yes ]; then
    got="$(sha256sum "$BASE_ISO" | cut -d' ' -f1)"
    [ "$got" = "$b" ] || die "base ISO SHA-256 mismatch: expected $b, got $got"
    mkdir -p "$PAYLOAD/base"
    ISO_NAME="$(basename "$BASE_ISO")"
    cp "$BASE_ISO" "$PAYLOAD/base/$ISO_NAME"
    ISO_STATUS="included"; ISO_SHA="$b"
    log "included base ISO $ISO_NAME (SHA-256 verified)"
  elif [ "$b" = "-" ]; then
    ISO_STATUS="not-included (lock pending-pin)"
  fi
done < "$PLAN"

# ---------------------------------------------------------------- CVE scan (optional)
CVE_RESULT="not-requested"
if [ "$CVE_SCAN" -eq 1 ]; then
  if command -v osv-scanner >/dev/null; then
    if osv-scanner --recursive "$PAYLOAD" > "$STAGE/cve.log" 2>&1; then CVE_RESULT="osv-scanner: clean"; else CVE_RESULT="osv-scanner: findings"; cat "$STAGE/cve.log" >&2; fi
  elif command -v pip-audit >/dev/null; then
    if pip-audit > "$STAGE/cve.log" 2>&1; then CVE_RESULT="pip-audit: clean"; else CVE_RESULT="pip-audit: findings"; cat "$STAGE/cve.log" >&2; fi
  else
    CVE_RESULT="skipped: neither osv-scanner nor pip-audit installed"
  fi
  log "CVE scan: $CVE_RESULT"
fi

# ---------------------------------------------------------------- OPSEC & sterility scan
scan_sterility() {
  python3 - "$PAYLOAD" "$WORK/scan" <<'PY'
import os, re, subprocess, sys
payload, scanroot = sys.argv[1], sys.argv[2]
findings = []

PRIV = re.compile(rb"-----BEGIN (?:OPENSSH|RSA|EC|DSA|ENCRYPTED|) ?PRIVATE KEY-----")
HOME = re.compile(rb"(?<![A-Za-z0-9_.$}}])\/home\/([A-Za-z0-9_][A-Za-z0-9_.-]*)(\[?)")
BUILD_USERS = set()
for v in ("USER", "LOGNAME"):
    val = os.environ.get(v, "")
    if val:
        BUILD_USERS.add(val.encode())
try:
    import pwd
    BUILD_USERS.add(pwd.getpwuid(os.getuid()).pw_name.encode())
except Exception:
    pass
PSK = re.compile(rb"(?i)\bpsk\s*=\s*[\"']?([\x21-\x7e]+)")
PSK_PLACEHOLDER = re.compile(rb"(?i)^(<|\$|your|changeme|example|placeholder|a$|the$)")
MACHINE_ID = re.compile(rb"(?i)/etc/machine-id\s*[:=]?\s*[\"']?([0-9a-f]{32})")
TOKENS = re.compile(rb"(?<![A-Za-z0-9+/=])(ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,})(?![A-Za-z0-9+/=])|-----BEGIN PGP PRIVATE KEY BLOCK-----")

def check_path(label, path):
    base = os.path.basename(path.rstrip("/"))
    if base == "machine-id":
        findings.append((label, "machine-id file"))
    if (base == ".env" or base.startswith(".env.")) and not base.endswith((".example", ".sample", ".template", ".dist")):
        findings.append((label, ".env file"))
    if "system-connections" in path.split("/"):
        findings.append((label, "NetworkManager system-connections"))
    if base in ("id_rsa", "id_ed25519", "id_ecdsa", "id_dsa"):
        findings.append((label, "SSH private key file name"))

def check_content(label, data):
    if b"\0" in data:
        return  # binary object: path checks still apply
    if PRIV.search(data):
        findings.append((label, "private key material"))
    if TOKENS.search(data):
        findings.append((label, "access token or private key block"))
    for m in HOME.finditer(data):
        if m.group(1) in BUILD_USERS and m.group(2) != b"[":
            findings.append((label, "host home path /home/<name>"))
            break
    for m in PSK.finditer(data):
        if not PSK_PLACEHOLDER.match(m.group(1)):
            findings.append((label, "Wi-Fi psk value"))
            break
    if MACHINE_ID.search(data):
        findings.append((label, "machine-id value"))
def scan_bundle(label, path):
    dest = os.path.join(scanroot, os.path.basename(path) + ".git")
    subprocess.run(["git", "clone", "-q", "--bare", path, dest], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # Only objects reachable from the bundled heads (never unrelated refs).
    heads = subprocess.check_output(["git", "-C", dest, "rev-list", "--all"], text=True).split()
    p = subprocess.Popen(["git", "-C", dest, "cat-file", "--batch=%(objectname) %(objecttype) %(objectsize)"],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    objs = subprocess.check_output(["git", "-C", dest, "rev-list", "--objects", "--all"], text=True).split("\n")
    import threading
    payload_ids = ("\n".join(o.split()[0] for o in objs if o.strip()) + "\n").encode()
    def _feed():
        try:
            p.stdin.write(payload_ids)
        finally:
            p.stdin.close()
    threading.Thread(target=_feed, daemon=True).start()
    out = p.stdout
    while True:
        header = out.readline()
        if not header:
            break
        parts = header.split()
        if len(parts) != 3:
            continue
        oid, otype, size = parts[0].decode(), parts[1].decode(), int(parts[2])
        data = out.read(size)
        out.read(1)
        if otype == "tree":
            for m in re.finditer(rb"\d+ ([^\0]+)\0", data):
                check_path(label + " (tree)", m.group(1).decode("utf-8", "replace"))
            continue
        check_content(label + " (%s %s)" % (otype, oid[:12]), data)
    p.wait()

os.makedirs(scanroot, exist_ok=True)
for root, dirs, files in os.walk(payload):
    for d in dirs:
        full = os.path.join(root, d)
        if os.path.islink(full):
            findings.append((os.path.relpath(full, payload), "symlink"))
    for fn in files:
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, payload)
        if os.path.islink(full):
            findings.append((rel, "symlink"))
            continue
        check_path(rel, rel)
        if fn.endswith(".bundle"):
            scan_bundle(rel, full)
            continue
        if fn.endswith((".iso", ".img")):
            continue
        with open(full, "rb") as fh:
            # Large binary checkpoints must not be loaded entirely into memory.
            # Match check_content(): any NUL byte marks the file as binary.
            if rel.startswith("engines/Wan2GP/ckpts/") and os.path.getsize(full) > 8 * 1024 * 1024:
                binary = False
                for chunk in iter(lambda: fh.read(1 << 20), b""):
                    if bytes([0]) in chunk:
                        binary = True
                        break
                if binary:
                    continue
                fh.seek(0)
            check_content(rel, fh.read())

if findings:
    seen = set()
    for label, why in findings:
        if (label, why) in seen:
            continue
        seen.add((label, why))
        print("pithos-offline-build: STERILITY FAIL: %s: %s" % (label, why), file=sys.stderr)
    sys.exit(1)
print("pithos-offline-build: sterility scan passed")
PY
}
scan_sterility || die "OPSEC/sterility check failed; refusing to sign"

# ---------------------------------------------------------------- publish payload, manifest, signature
mkdir -p "$OUT_DIR"
cp -a "$PAYLOAD/." "$OUT_DIR/"

PUB_OUT="$OUT_DIR/$SIGNER_ID.pub"
if [ "$SIGN_METHOD" = ssh ]; then
  ssh-keygen -y -f "$SIGN_KEY" > "$STAGE/pub" 2>/dev/null || die "cannot read public key from signing key (passphrase-protected keys are not supported)"
  awk '{print $1, $2}' "$STAGE/pub" > "$PUB_OUT"
  printf '%s %s\n' "$SIGNER_ID" "$(cat "$PUB_OUT")" > "$OUT_DIR/allowed_signers"
else
  [ -f "$SIGN_KEY.pub" ] || die "minisign public key $SIGN_KEY.pub not found next to the secret key"
  cp "$SIGN_KEY.pub" "$PUB_OUT"
fi
{
  echo "Signed Pithos offline payload."
  echo "signer_id: $SIGNER_ID"
  echo "sign_method: $SIGN_METHOD"
  echo "key: $KEY_LABEL"
  echo "The public key in this directory is only a convenience copy. Trust comes from a public"
  echo "key obtained separately (published release key or the builder's key received out of band)."
  echo "Verify: pithos-offline-verify.sh --image-dir <this dir> --pubkey <trusted key>.pub --sign-method $SIGN_METHOD"
} > "$OUT_DIR/SIGNING-NOTE.txt"

CREATED="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
PITHOS_BUILD_INCLUDE_14B="$INCLUDE_14B" python3 - "$OUT_DIR" "$CREATED" "$BUILDER_MODE" "$OPSIS_PAYLOAD" "$MODELS_INCLUDED" "$SKIP_MODELS" \
  "$SIGNER_ID" "$SIGN_METHOD" "$LOCK_SHA256" "$REPOS_TSV" "$MODELS_TSV" "$ISO_STATUS" "$ISO_SHA" "$ISO_NAME" \
  "$CVE_RESULT" "$KEY_LABEL" "$PUB_OUT" <<'PY'
import hashlib, json, os, sys
(out, created, mode, opsis, models_included, skip_models, signer, method, lock_sha, repos_tsv,
 models_tsv, iso_status, iso_sha, iso_name, cve, key_label, pub) = sys.argv[1:18]
files = {}
for root, dirs, fns in os.walk(out):
    dirs.sort()
    for fn in fns:
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, out).replace(os.sep, "/")
        if rel in ("manifest.json", "manifest.json.sig"):
            continue
        h = hashlib.sha256()
        with open(full, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        files[rel] = {"sha256": h.hexdigest(), "bytes": os.path.getsize(full)}
repos = []
with open(repos_tsv, encoding="utf-8") as f:
    for line in f:
        name, url, commit, tier, bn = line.rstrip("\n").split("\t")
        repos.append({"name": name, "url": url, "commit": commit, "tier": tier, "bundle": "repos/" + bn})
models = []
with open(models_tsv, encoding="utf-8") as f:
    for line in f:
        mid, status, inc = line.rstrip("\n").split("\t")
        models.append({"id": mid, "lock_status": status, "included": inc == "included"})
with open(pub, "rb") as f:
    fp = hashlib.sha256(f.read().strip()).hexdigest()
manifest = {
    "schema_version": "pithos-offline-manifest/1",
    "created_utc": created,
    "builder_mode": mode,
    "opsis_payload": opsis,
    "models_included": models_included == "true",
    "models_skipped_by_flag": skip_models == "1",
    "models": models,
    "runtime_env": {"HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1"},
    "include_14b_video": os.environ.get("PITHOS_BUILD_INCLUDE_14B") == "1",
    "base_iso": {"status": iso_status, "sha256": None if iso_sha == "-" else iso_sha,
                 "file": None if iso_name == "-" else "base/" + iso_name},
    "signer_id": signer,
    "sign_method": method,
    "signing_key": key_label,
    "signer_pubkey_sha256": fp,
    "lock_sha256": lock_sha,
    "cve_scan": cve,
    "repos": repos,
    "files": {k: files[k] for k in sorted(files)},
}
with open(os.path.join(out, "manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
PY

if [ "$SIGN_METHOD" = ssh ]; then
  ssh-keygen -Y sign -q -f "$SIGN_KEY" -n pithos-offline-manifest "$OUT_DIR/manifest.json" >/dev/null
else
  minisign -S -s "$SIGN_KEY" -m "$OUT_DIR/manifest.json" -x "$OUT_DIR/manifest.json.sig" >/dev/null
fi
[ -f "$OUT_DIR/manifest.json.sig" ] || die "signing failed: manifest.json.sig not written"

log "signed payload written to $OUT_DIR"
log "verify: $SCRIPT_DIR/pithos-offline-verify.sh --image-dir $OUT_DIR --pubkey $PUB_OUT --sign-method $SIGN_METHOD"
if [ "$KEY_LABEL" != "builder key" ]; then
  log "note: signed with a LOCAL COMMUNITY TEST KEY; fine for testing, not an official release"
fi
