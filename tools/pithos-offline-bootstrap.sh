#!/usr/bin/env bash
# pithos-offline-bootstrap.sh — air-gapped Step 1 / Step 2 / Step 3 entrypoint.
# Always verifies the signed payload before restoring anything. Laptop profile
# writes only into --target and never touches the host OS or assumes BC-250.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD=""
PUBKEY=""
SIGN_METHOD="ssh"
TARGET=""
PROFILE="laptop"
DRY_RUN=0
STEP="all"

die() { echo "pithos-offline-bootstrap: ERROR: $*" >&2; exit 1; }
refuse() { echo "pithos-offline-bootstrap: REFUSED: $*" >&2; exit 2; }
log() { echo "pithos-offline-bootstrap: $*"; }

usage() {
  cat <<'EOF'
Usage: pithos-offline-bootstrap.sh --payload <dir> --pubkey <key.pub> [options]

Step 1  Verify the signed payload (always runs; fail closed).
Step 2  Restore pinned Git bundles into --target (no network).
Step 3  Stage Melos/Opsis artifacts and write offline env files.

Options:
  --payload <dir>       Signed payload directory (required)
  --pubkey <path>       Trusted public key (required)
  --sign-method ssh|minisign
  --target <dir>        Restore directory (default: ./pithos-offline-restore)
  --profile laptop|bc250
                        laptop: sandbox only, never touches the host OS
                        bc250: same restore, then print the BC-250 handoff
  --step 1|2|3|all      Run one step or all three (default: all)
  --dry-run             Verify and print the plan; write nothing
  --help
EOF
}

need_arg() {
  if [ "$#" -lt 2 ] || [ -z "$2" ]; then
    die "$1 needs a value"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --payload) need_arg "$@"; PAYLOAD="$2"; shift 2 ;;
    --image-dir) need_arg "$@"; PAYLOAD="$2"; shift 2 ;;
    --pubkey) need_arg "$@"; PUBKEY="$2"; shift 2 ;;
    --sign-method) need_arg "$@"; SIGN_METHOD="$2"; shift 2 ;;
    --target) need_arg "$@"; TARGET="$2"; shift 2 ;;
    --profile) need_arg "$@"; PROFILE="$2"; shift 2 ;;
    --step) need_arg "$@"; STEP="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

[ -n "$PAYLOAD" ] || die "--payload is required"
[ -n "$PUBKEY" ] || die "--pubkey is required"
case "$PROFILE" in laptop|bc250) ;; *) die "--profile must be laptop or bc250" ;; esac
case "$STEP" in 1|2|3|all) ;; *) die "--step must be 1, 2, 3 or all" ;; esac
case "$SIGN_METHOD" in ssh|minisign) ;; *) die "--sign-method must be ssh or minisign" ;; esac
[ -d "$PAYLOAD" ] || die "payload not found: $PAYLOAD"
[ -f "$PUBKEY" ] || die "public key not found: $PUBKEY"
PAYLOAD="$(cd "$PAYLOAD" && pwd)"
if [ -z "$TARGET" ]; then
  TARGET="$(pwd)/pithos-offline-restore"
fi

# Never restore onto the live OS root or a host home directory by accident.
case "$TARGET" in
  /|/usr|/etc|/var|/boot|/bin|/sbin|/lib|/lib64)
    refuse "refusing to restore onto host OS path $TARGET"
    ;;
esac

find_verifier() {
  if [ -f "$PAYLOAD/pithos-offline-verify.sh" ]; then
    printf '%s\n' "$PAYLOAD/pithos-offline-verify.sh"
  elif [ -f "$SCRIPT_DIR/pithos-offline-verify.sh" ]; then
    printf '%s\n' "$SCRIPT_DIR/pithos-offline-verify.sh"
  else
    return 1
  fi
}

VERIFIER="$(find_verifier)" || refuse "pithos-offline-verify.sh not found"

# Step 1 always runs, including on resume.
log "Step 1: verify signed payload"
bash "$VERIFIER" --image-dir "$PAYLOAD" --pubkey "$PUBKEY" --sign-method "$SIGN_METHOD" \
  || refuse "payload verification failed; nothing was restored"
if [ "$STEP" = 1 ]; then
  log "Step 1 complete"
  exit 0
fi

CHECKPOINT="$TARGET/.pithos-offline-checkpoint.json"

write_checkpoint() {
  local step="$1"
  mkdir -p "$TARGET"
  python3 - "$CHECKPOINT" "$step" "$PROFILE" "$PAYLOAD" <<'PY'
import json, os, sys, tempfile
path, step, profile, payload = sys.argv[1:5]
data = {"schema": "pithos-offline-checkpoint/1", "completed_step": int(step),
        "profile": profile, "payload": payload}
fd, tmp = tempfile.mkstemp(prefix=".ckpt-", dir=os.path.dirname(path) or ".")
os.close(fd)
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
    f.flush()
    os.fsync(f.fileno())
os.replace(tmp, path)
PY
}

completed_step() {
  if [ -f "$CHECKPOINT" ]; then
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("completed_step", 0))' "$CHECKPOINT"
  else
    echo 0
  fi
}

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run profile=$PROFILE target=$TARGET"
  log "Step 2 would restore bundles from $PAYLOAD/repos into $TARGET/repos"
  log "Step 3 would stage models and write offline env files under $TARGET"
  log "dry run: nothing written"
  exit 0
fi

DONE="$(completed_step)"

if [ "$STEP" = 2 ] || [ "$STEP" = all ]; then
  if [ "$DONE" -ge 2 ]; then
    log "Step 2: already checkpointed; skipping restore"
  else
    log "Step 2: restore pinned Git bundles"
    mkdir -p "$TARGET/repos"
    export GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=file
    for bundle in "$PAYLOAD"/repos/*.bundle; do
      [ -f "$bundle" ] || continue
      name="$(basename "$bundle" .bundle)"
      dest="$TARGET/repos/$name"
      if [ -d "$dest/.git" ]; then
        log "keep existing $dest"
        continue
      fi
      git clone -q "$bundle" "$dest"
      log "restored $name"
    done
    write_checkpoint 2
  fi
  if [ "$STEP" = 2 ]; then
    log "Step 2 complete"
    exit 0
  fi
fi

if [ "$STEP" = 3 ] || [ "$STEP" = all ]; then
  DONE="$(completed_step)"
  if [ "$DONE" -ge 3 ]; then
    log "Step 3: already checkpointed; nothing to do"
  else
    log "Step 3: stage offline artifacts and env"
    mkdir -p "$TARGET/offline"
    if [ -d "$PAYLOAD/engines" ]; then
      mkdir -p "$TARGET/engines"
      cp -a "$PAYLOAD/engines/." "$TARGET/engines/"
    fi
    if [ -d "$PAYLOAD/melos" ]; then
      mkdir -p "$TARGET/melos"
      cp -a "$PAYLOAD/melos/." "$TARGET/melos/"
    fi
    if [ -d "$PAYLOAD/models" ]; then
      mkdir -p "$TARGET/models"
      cp -a "$PAYLOAD/models/." "$TARGET/models/"
    fi
    cat > "$TARGET/offline/offline.env" <<'ENV'
# Source on an air-gapped host before starting Melos or Opsis.
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
export HF_DATASETS_OFFLINE=1
ENV
    if [ -f "$PAYLOAD/offline/opsis-offline.env" ]; then
      cp "$PAYLOAD/offline/opsis-offline.env" "$TARGET/offline/opsis-offline.env"
    fi
    if [ -f "$PAYLOAD/offline/melos-offline.env" ]; then
      cp "$PAYLOAD/offline/melos-offline.env" "$TARGET/offline/melos-offline.env"
    fi
    write_checkpoint 3
  fi
  log "Step 3 complete"
  log "source $TARGET/offline/offline.env before running Melos or Opsis"
  if [ "$PROFILE" = laptop ]; then
    log "laptop profile: host OS was not modified; restored files are under $TARGET"
  else
    log "bc250 profile: next, from a trusted Pithos checkout, run pithos install after the OS is on the SSD"
    log "Opsis offline restore: tools/opsis-install.sh --offline-payload $PAYLOAD --pubkey <trusted.pub>"
    log "Melos offline media: melos bootstrap --from-media $TARGET --rocm"
  fi
fi
