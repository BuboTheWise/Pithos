#!/usr/bin/env bash
# pithos-offline-verify.sh — standalone pre-execution verifier for a signed Pithos offline payload.
#
# Checks, in order:
#   1. manifest.json and manifest.json.sig exist.
#   2. The signature on manifest.json verifies against --pubkey.
#   3. Every file listed in manifest.json exists with the recorded SHA-256 and size,
#      and no unlisted file exists in the image directory.
# Exit 0 only when all checks pass. Any failure exits 2. There is no flag to skip
# signature or hash verification.
#
# Spec: docs/specs/OFFLINE-USB-IMAGE-SPEC.md §7.4.5.
set -euo pipefail

IMAGE_DIR=""
PUBKEY=""
SIGN_METHOD="ssh"
JSON=0
TARGET_USB=""
NAMESPACE="pithos-offline-manifest"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The payload copy of this script must run without the USB helper.
if [ -f "$SCRIPT_DIR/pithos-usb-common.sh" ]; then
  # shellcheck source=tools/pithos-usb-common.sh
  . "$SCRIPT_DIR/pithos-usb-common.sh"
fi

usage() {
  cat <<'EOF'
Usage: pithos-offline-verify.sh --image-dir <dir> --pubkey <path> [--sign-method ssh|minisign] [--json]
       pithos-offline-verify.sh --target-usb <mount|device> --pubkey <path>

Verifies the signature on manifest.json against --pubkey, then every file hash in
manifest.json, then that no unlisted file is present. Exit 0 = trusted; exit 2 = refused.
EOF
}

refuse() {
  local msg="$*"
  if [ "$JSON" -eq 1 ]; then
    python3 -c 'import json,sys; print(json.dumps({"ok": False, "exit": 2, "reason": sys.argv[1]}))' "$msg"
  fi
  echo "pithos-offline-verify: REFUSED: $msg" >&2
  exit 2
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    { echo "pithos-offline-verify: $1 needs a value" >&2; exit 2; }
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --image-dir) need_arg "$@"; IMAGE_DIR="$2"; shift 2 ;;
    --target-usb) need_arg "$@"; TARGET_USB="$2"; shift 2 ;;
    --pubkey) need_arg "$@"; PUBKEY="$2"; shift 2 ;;
    --sign-method) need_arg "$@"; SIGN_METHOD="$2"; shift 2 ;;
    --json) JSON=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "pithos-offline-verify: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$IMAGE_DIR" ]; then
  command -v pithos_usb_resolve_target >/dev/null 2>&1 || refuse "--target-usb needs pithos-usb-common.sh next to the verifier"
  USB_MOUNT="$(pithos_usb_resolve_target "$TARGET_USB" || true)"
  [ -n "$USB_MOUNT" ] || refuse "--image-dir or a mounted --target-usb is required"
  IMAGE_DIR="$(pithos_usb_image_dir "$USB_MOUNT")"
fi
[ -n "$IMAGE_DIR" ] || refuse "--image-dir is required"
[ -n "$PUBKEY" ] || refuse "--pubkey is required (no default key and no unsigned mode)"
case "$SIGN_METHOD" in ssh|minisign) ;; *) refuse "--sign-method must be ssh or minisign" ;; esac
command -v python3 >/dev/null 2>&1 || refuse "python3 is required"
command -v sha256sum >/dev/null 2>&1 || refuse "sha256sum is required"
[ -d "$IMAGE_DIR" ] || refuse "image directory not found: $IMAGE_DIR"
[ -f "$PUBKEY" ] || refuse "public key not found: $PUBKEY"
IMAGE_DIR="$(cd "$IMAGE_DIR" && pwd)"

MANIFEST="$IMAGE_DIR/manifest.json"
SIG="$IMAGE_DIR/manifest.json.sig"
[ -f "$MANIFEST" ] || refuse "manifest.json is missing"
[ -f "$SIG" ] || refuse "manifest.json.sig is missing (unsigned payload)"
[ -s "$SIG" ] || refuse "manifest.json.sig is empty"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 2. signature
if [ "$SIGN_METHOD" = ssh ]; then
  command -v ssh-keygen >/dev/null 2>&1 || refuse "ssh-keygen is required for --sign-method ssh"
  # Build an allowed_signers file from the trusted public key. Accept a bare
  # "<type> <base64> [comment]" key or an allowed_signers line.
  if ! python3 - "$PUBKEY" "$TMP/allowed_signers" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8", errors="replace").read()
lines = [l.strip() for l in text.splitlines() if l.strip() and not l.strip().startswith("#")]
if len(lines) != 1:
    sys.exit(1)
parts = lines[0].split()
idx = None
for i, p in enumerate(parts):
    if p.startswith(("ssh-", "ecdsa-", "sk-")):
        idx = i
        break
if idx is None or len(parts) < idx + 2:
    sys.exit(1)
open(dst, "w").write("pithos-offline %s %s\n" % (parts[idx], parts[idx + 1]))
PY
  then
    refuse "cannot parse --pubkey as an SSH public key"
  fi
  if ! ssh-keygen -Y verify -f "$TMP/allowed_signers" -I pithos-offline -n "$NAMESPACE" -s "$SIG" < "$MANIFEST" > "$TMP/sig.out" 2>&1; then
    refuse "signature on manifest.json does not verify against --pubkey"
  fi
else
  command -v minisign >/dev/null 2>&1 || refuse "minisign is required for --sign-method minisign"
  if ! minisign -V -p "$PUBKEY" -m "$MANIFEST" -x "$SIG" > "$TMP/sig.out" 2>&1; then
    refuse "signature on manifest.json does not verify against --pubkey"
  fi
fi

# 3. inventory + hashes (manifest is trusted now)
if ! python3 - "$IMAGE_DIR" "$MANIFEST" > "$TMP/list" 2> "$TMP/inv.err" <<'PY'
import json, os, sys
image, manifest = sys.argv[1], sys.argv[2]
def bad(msg):
    print(msg, file=sys.stderr); sys.exit(1)
try:
    m = json.load(open(manifest, encoding="utf-8"))
except Exception as e:
    bad("manifest.json is not valid JSON: %s" % e)
if not isinstance(m, dict) or m.get("schema_version") != "pithos-offline-manifest/1":
    bad("manifest.json schema_version is not pithos-offline-manifest/1")
files = m.get("files")
if not isinstance(files, dict) or not files:
    bad("manifest.json has no files map")
import re
for rel, meta in files.items():
    if rel.startswith("/") or rel == "" or ".." in rel.split("/") or "\n" in rel or "\t" in rel:
        bad("unsafe path in manifest: %r" % rel)
    if rel in ("manifest.json", "manifest.json.sig"):
        bad("manifest must not list itself or its signature")
    if not isinstance(meta, dict) or not re.match(r"^[0-9a-f]{64}$", str(meta.get("sha256", ""))):
        bad("bad sha256 entry for %s" % rel)
    print("%s\t%s\t%s" % (meta["sha256"], meta.get("bytes", -1), rel))
PY
then
  refuse "$(tr '\n' ' ' < "$TMP/inv.err")"
fi

COUNT=0
while IFS=$'\t' read -r want size rel; do
  [ -n "$rel" ] || continue
  target="$IMAGE_DIR/$rel"
  [ ! -L "$target" ] || refuse "listed path is a symlink: $rel"
  [ -f "$target" ] || refuse "listed file is missing: $rel"
  got="$(sha256sum "$target" | cut -d' ' -f1)"
  [ "$got" = "$want" ] || refuse "SHA-256 mismatch: $rel"
  if [ "$size" != "-1" ]; then
    gsize="$(stat -c %s "$target")"
    [ "$gsize" = "$size" ] || refuse "size mismatch: $rel"
  fi
  COUNT=$((COUNT + 1))
done < "$TMP/list"

# Extra / unlisted files anywhere in the image dir (planted-file attack).
while IFS= read -r -d '' p; do
  rel="${p#"$IMAGE_DIR"/}"
  if [ -L "$p" ]; then refuse "symlink in image directory: $rel"; fi
  case "$rel" in manifest.json|manifest.json.sig) continue ;; esac
  if ! awk -F'\t' -v r="$rel" '$3 == r {found=1} END {exit !found}' "$TMP/list"; then
    refuse "unlisted extra file in image directory: $rel"
  fi
done < <(find "$IMAGE_DIR" -mindepth 1 \( -type f -o -type l \) -print0)

if [ "$JSON" -eq 1 ]; then
  python3 -c 'import json,sys; print(json.dumps({"ok": True, "exit": 0, "files_verified": int(sys.argv[1]), "sign_method": sys.argv[2]}))' "$COUNT" "$SIGN_METHOD"
fi
echo "pithos-offline-verify: OK: signature valid and $COUNT files verified"
exit 0
