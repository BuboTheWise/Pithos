#!/usr/bin/env bash
# opsis-install.sh - optional, opt-in installer for the Opsis video companion.
#
# Opsis (https://github.com/BuboTheWise/Opsis, MIT) is the local AI video
# production companion of the Pithos ecosystem. It is never installed by
# `pithos install`; run this script only when you want Opsis on this machine.
#
# What it does:
#   1. Clones (or fast-forward updates) BuboTheWise/Opsis into a user-owned
#      checkout: ~/.local/share/pithos/ecosystem/Opsis
#   2. Runs Opsis's own ./bootstrap.sh, which autodetects the GPU (including a
#      BC-250, gfx1013) and selects a hardware profile.
#   3. With --with-skill, copies skills/opsis/SKILL.md into the Hermes skills
#      directory (~/.hermes/skills/opsis/). It never touches
#      ~/.hermes/hermes-agent.
#
# Usage:
#   tools/opsis-install.sh [options] [-- bootstrap options]
#
# Options:
#   --dir DIR          Checkout directory (default: ~/.local/share/pithos/ecosystem/Opsis;
#                      env OPSIS_DIR)
#   --profile NAME     Opsis hardware profile, e.g. bc250-16g, nvidia-24g (default: auto)
#   --gpu INDEX        GPU index to use when more than one GPU is present
#   --skip-models      Do not download Wan 2.2 model weights during bootstrap
#   --no-sys-deps      Do not let bootstrap install system packages (ffmpeg, git, ...)
#   --with-skill       Install the Opsis Hermes skill (off by default)
#   --list-profiles    Show detected GPUs and Opsis profiles, then exit (installs nothing)
#   --dry-run          Print what would be done; write nothing
#   -h, --help         Show this help
#
# Needs: git, bash. Runs as a normal user; do not run it with sudo.
set -euo pipefail

OPSIS_URL="https://github.com/BuboTheWise/Opsis.git"
DIR="${OPSIS_DIR:-$HOME/.local/share/pithos/ecosystem/Opsis}"
PROFILE=""
GPU=""
WITH_SKILL=0
DRY_RUN=0
LIST_PROFILES=0
BOOT_ARGS=()

log()  { printf '[opsis-install] %s\n' "$*"; }
warn() { printf '[opsis-install] WARN %s\n' "$*" >&2; }
die()  { printf '[opsis-install] ERROR %s\n' "$*" >&2; exit 1; }

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }

need_value() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir) need_value "$@"; DIR="$2"; shift 2 ;;
    --dir=*) DIR="${1#*=}"; shift ;;
    --profile) need_value "$@"; PROFILE="$2"; shift 2 ;;
    --profile=*) PROFILE="${1#*=}"; shift ;;
    --gpu) need_value "$@"; GPU="$2"; shift 2 ;;
    --gpu=*) GPU="${1#*=}"; shift ;;
    --skip-models) BOOT_ARGS+=(--skip-models); shift ;;
    --no-sys-deps) BOOT_ARGS+=(--no-sys-deps); shift ;;
    --with-skill) WITH_SKILL=1; shift ;;
    --list-profiles) LIST_PROFILES=1; shift ;;
    --dry-run|--plan) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; BOOT_ARGS+=("$@"); break ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done

[[ -n "$DIR" ]] || die "--dir must not be empty"
if [[ $(id -u) -eq 0 && -z "${OPSIS_ALLOW_ROOT:-}" ]]; then
  die "run as your normal user, not root (bootstrap links opsis into ~/.local/bin)"
fi
command -v git >/dev/null 2>&1 || die "git is required"

[[ -n "$PROFILE" ]] && BOOT_ARGS+=(--profile "$PROFILE")
[[ -n "$GPU" ]] && BOOT_ARGS+=(--gpu "$GPU")

HERMES_SKILLS="${HERMES_HOME:-$HOME/.hermes}/skills"
SKILL_DST="$HERMES_SKILLS/opsis/SKILL.md"
case "$SKILL_DST" in
  */hermes-agent/*) die "refusing to write inside hermes-agent: $SKILL_DST" ;;
esac

run() {
  if [[ $DRY_RUN -eq 1 ]]; then
    printf '[opsis-install] dry-run:'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

# --- 1. Checkout -----------------------------------------------------------
if [[ -e "$DIR" && ! -d "$DIR/.git" ]]; then
  if [[ -d "$DIR" && -z "$(ls -A "$DIR" 2>/dev/null)" ]]; then
    :
  else
    die "$DIR exists and is not an Opsis git checkout; choose another --dir"
  fi
fi

if [[ -d "$DIR/.git" ]]; then
  origin_url="$(git -C "$DIR" remote get-url origin 2>/dev/null || true)"
  case "$origin_url" in
    *BuboTheWise/Opsis*) ;;
    *) warn "$DIR origin is '$origin_url', not BuboTheWise/Opsis; leaving it as is" ;;
  esac
  if [[ -n "$(git -C "$DIR" status --porcelain 2>/dev/null)" ]]; then
    warn "$DIR has local changes; skipping update (never reset or clobber)"
  elif [[ $LIST_PROFILES -eq 1 ]]; then
    :
  else
    log "updating $DIR (git pull --ff-only)"
    if [[ $DRY_RUN -eq 1 ]]; then
      run git -C "$DIR" pull --ff-only
    elif ! git -C "$DIR" pull --ff-only; then
      warn "could not fast-forward $DIR; continuing with the existing checkout"
    fi
  fi
else
  log "cloning $OPSIS_URL -> $DIR"
  run mkdir -p "$(dirname "$DIR")"
  run git clone --quiet "$OPSIS_URL" "$DIR"
fi

if [[ $DRY_RUN -eq 1 && ! -f "$DIR/bootstrap.sh" ]]; then
  printf '[opsis-install] dry-run: (cd %q && ./bootstrap.sh' "$DIR"
  if [[ ${#BOOT_ARGS[@]} -gt 0 ]]; then printf ' %q' "${BOOT_ARGS[@]}"; fi
  printf ')\n'
  if [[ $WITH_SKILL -eq 1 ]]; then
    printf '[opsis-install] dry-run: install %q -> %q\n' "$DIR/skills/opsis/SKILL.md" "$SKILL_DST"
  fi
  log "dry-run complete; nothing was changed"
  exit 0
fi

[[ -f "$DIR/bootstrap.sh" ]] || die "$DIR/bootstrap.sh not found"

# --- 2. List profiles only -------------------------------------------------
if [[ $LIST_PROFILES -eq 1 ]]; then
  exec bash "$DIR/bootstrap.sh" --list-profiles ${BOOT_ARGS[@]+"${BOOT_ARGS[@]}"}
fi

# --- 3. Bootstrap ----------------------------------------------------------
log "running Opsis bootstrap in $DIR"
run bash -c 'cd "$1" && shift && bash ./bootstrap.sh "$@"' _ "$DIR" ${BOOT_ARGS[@]+"${BOOT_ARGS[@]}"}

# --- 4. Optional Hermes skill ---------------------------------------------
if [[ $WITH_SKILL -eq 1 ]]; then
  SKILL_SRC="$DIR/skills/opsis/SKILL.md"
  if [[ ! -f "$SKILL_SRC" && $DRY_RUN -eq 0 ]]; then
    warn "$SKILL_SRC not found; Hermes skill not installed"
  elif [[ -f "$SKILL_DST" ]] && cmp -s "$SKILL_SRC" "$SKILL_DST"; then
    log "Hermes skill already up to date: $SKILL_DST"
  else
    log "installing Hermes skill -> $SKILL_DST"
    run mkdir -p "$(dirname "$SKILL_DST")"
    run cp "$SKILL_SRC" "$SKILL_DST"
  fi
fi

if [[ $DRY_RUN -eq 1 ]]; then
  log "dry-run complete; nothing was changed"
else
  log "done. Check with: opsis doctor --json   (ensure ~/.local/bin is on PATH)"
  log "Preview a storyboard with: opsis produce shots.json --test --json"
fi
