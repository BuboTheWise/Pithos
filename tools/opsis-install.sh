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
#   --offline-payload DIR  Verify and restore Opsis, Wan2GP and checkpoints from a signed
#                      offline payload; never use the network or run the online bootstrap
#   --pubkey FILE      Trusted public key for --offline-payload (required with it)
#   --sign-method M    ssh (default) or minisign, for --offline-payload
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
OFFLINE_PAYLOAD=""
OFFLINE_PUBKEY=""
OFFLINE_SIGN_METHOD="ssh"
OFFLINE_SKIP=0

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
    --skip-models) OFFLINE_SKIP=1; BOOT_ARGS+=(--skip-models); shift ;;
    --offline-payload) need_value "$@"; OFFLINE_PAYLOAD="$2"; shift 2 ;;
    --pubkey) need_value "$@"; OFFLINE_PUBKEY="$2"; shift 2 ;;
    --sign-method) need_value "$@"; OFFLINE_SIGN_METHOD="$2"; shift 2 ;;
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

# --- Offline installation from a signed payload ---------------------------
if [[ -n "$OFFLINE_PAYLOAD" ]]; then
  [[ -n "$OFFLINE_PUBKEY" ]] || die "--offline-payload requires --pubkey <trusted key>"
  [[ -d "$OFFLINE_PAYLOAD" ]] || die "offline payload directory not found: $OFFLINE_PAYLOAD"
  if [[ -n "$PROFILE" || -n "$GPU" || $LIST_PROFILES -eq 1 || ${#BOOT_ARGS[@]} -gt $OFFLINE_SKIP ]]; then
    die "--offline-payload restores local files only; --profile, --gpu, --list-profiles and bootstrap options are not supported with it"
  fi
  command -v python3 >/dev/null 2>&1 || die "python3 is required"
  OFFLINE_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  OFFLINE_VERIFIER="$OFFLINE_SELF_DIR/pithos-offline-verify.sh"
  [[ -f "$OFFLINE_VERIFIER" ]] || die "trusted verifier not found beside opsis-install.sh: $OFFLINE_VERIFIER"
  bash "$OFFLINE_VERIFIER" --image-dir "$OFFLINE_PAYLOAD" --pubkey "$OFFLINE_PUBKEY" --sign-method "$OFFLINE_SIGN_METHOD" \
    || die "offline payload verification failed; nothing was installed"

  export GIT_ALLOW_PROTOCOL=file GIT_TERMINAL_PROMPT=0
  export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
  python3 - "$OFFLINE_PAYLOAD" "$DIR" "$DRY_RUN" "$OFFLINE_SKIP" "$WITH_SKILL" "$SKILL_DST" <<'PY'
import hashlib, json, os, shlex, shutil, subprocess, sys, tempfile
from pathlib import Path

payload = Path(sys.argv[1]).resolve()
target = Path(os.path.abspath(os.path.expanduser(sys.argv[2])))
dry = sys.argv[3] == "1"
skip = sys.argv[4] == "1"
with_skill = sys.argv[5] == "1"
skill_dst = Path(sys.argv[6])

def fail(msg):
    print("[opsis-install] ERROR " + msg, file=sys.stderr)
    sys.exit(1)

def log(msg):
    print("[opsis-install] " + ("dry-run: " if dry else "") + msg)

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def git(*args):
    p = subprocess.run(["git", *map(str, args)], text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode:
        fail("git %s failed: %s" % (" ".join(map(str, args)), p.stderr.strip()))
    return p

def safe(rel):
    if not isinstance(rel, str) or not rel or rel.startswith("/") or chr(92) in rel or any(x in ("", ".", "..") for x in rel.split("/")):
        fail("unsafe payload path: %r" % (rel,))
    return rel

def no_symlinks(base, rel):
    cur = base
    if cur.is_symlink():
        fail("refusing symlink destination: %s" % cur)
    for part in safe(rel).split("/"):
        cur = cur / part
        if cur.is_symlink():
            fail("refusing symlink destination: %s" % cur)
    return cur

manifest = json.loads((payload / "manifest.json").read_text())
files = manifest["files"]

def signed(rel):
    safe(rel)
    if rel not in files:
        fail("offline payload is missing %s; rebuild a complete offline payload (no network download will be attempted)" % rel)
    return payload / rel

lock = json.loads(signed("offline/image.lock").read_text())
repos = {r["name"]: r for r in manifest.get("repos", [])}
included = {m["id"] for m in manifest.get("models", []) if m.get("included")}
plan_repos = []
for name, dest in (("Opsis", target), ("Wan2GP", target / "engines" / "Wan2GP")):
    if name not in repos:
        fail("offline payload does not contain %s" % name)
    r = repos[name]
    bundle = signed(r["bundle"])
    commit = r["commit"]
    heads = git("bundle", "list-heads", bundle).stdout.splitlines()
    if not any(line.split()[0] == commit for line in heads if line.split()):
        fail("%s bundle does not contain the manifest commit" % name)
    if dest.is_symlink():
        fail("refusing symlink destination: %s" % dest)
    exists = dest.exists() and not (dest.is_dir() and not any(dest.iterdir()))
    if exists:
        if not (dest / ".git").is_dir():
            fail("%s exists and is not a git checkout; leaving it unchanged" % dest)
        head = git("-C", dest, "rev-parse", "HEAD").stdout.strip()
        dirty = git("-C", dest, "status", "--porcelain", "--untracked-files=no").stdout.strip()
        if head != commit or dirty:
            fail("%s differs from the offline payload or has local changes; leaving it unchanged" % dest)
    plan_repos.append((name, dest, bundle, commit, r.get("url", ""), exists))

copies = []
wan_models = [m for m in lock.get("models", []) if m.get("destination") == "engines/Wan2GP/ckpts"]
if not wan_models:
    fail("offline payload lockfile has no Wan2GP checkpoint inventory")
for m in wan_models:
    selected = m["id"] in included
    required_now = not m.get("optional_group") or manifest.get("include_14b_video") is True
    if skip:
        continue
    if not selected:
        if required_now:
            fail("offline payload does not include model %s; rebuild with models or pass --skip-models" % m["id"])
        continue
    pinned = {f["path"]: f["sha256"] for f in m.get("files", [])}
    if set(pinned) != set(m.get("required_files", [])):
        fail("offline payload has an incomplete checkpoint list for %s" % m["id"])
    for rel, want in pinned.items():
        full = "engines/Wan2GP/ckpts/" + safe(rel)
        src = signed(full)
        if files[full]["sha256"] != want:
            fail("checkpoint hash differs between manifest and lockfile: %s" % full)
        dst = no_symlinks(target, full)
        if dst.exists():
            if not dst.is_file() or digest(dst) != want:
                fail("%s already exists with different content; leaving it unchanged" % dst)
            continue
        copies.append((src, dst, full))

launcher = no_symlinks(target, "opsis-offline")
venv_opsis = shlex.quote(str(target / ".venv" / "bin" / "opsis"))
launcher_text = "\n".join([
    "#!/usr/bin/env bash",
    "# Installed by opsis-install.sh --offline-payload. Never downloads missing checkpoints.",
    "set -euo pipefail",
    "export HF_HUB_OFFLINE=1",
    "export TRANSFORMERS_OFFLINE=1",
    "export OPSIS_WANGP_DIR=" + shlex.quote(str(target / "engines" / "Wan2GP")),
    "if [ -x " + venv_opsis + " ]; then",
    "  exec " + venv_opsis + ' "$@"',
    "fi",
    'command -v opsis >/dev/null 2>&1 || { echo "opsis-offline: ERROR: opsis is not installed" >&2; exit 1; }',
    'exec opsis "$@"',
    "",
])
if launcher.exists():
    if not launcher.is_file() or "# Installed by opsis-install.sh --offline-payload." not in launcher.read_text(errors="replace"):
        fail("%s already exists; leaving it unchanged" % launcher)

cfg = Path(os.environ["OPSIS_CONFIG"]) if os.environ.get("OPSIS_CONFIG") else Path(
    os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")) / "opsis" / "config.json"
config = {}
if cfg.exists():
    try:
        config = json.loads(cfg.read_text())
    except Exception:
        fail("cannot read existing Opsis config %s; leaving it unchanged" % cfg)
    if not isinstance(config, dict):
        fail("existing Opsis config %s is not an object; leaving it unchanged" % cfg)
config["install_dir"] = str(target)
config["wangp_dir"] = str(target / "engines" / "Wan2GP")

for name, dest, bundle, commit, url, exists in plan_repos:
    if exists:
        log("%s already at %s; keeping %s" % (name, commit, dest))
        continue
    log("restore %s @ %s -> %s" % (name, commit, dest))
    if not dry:
        dest.parent.mkdir(parents=True, exist_ok=True)
        git("clone", "--quiet", "--no-checkout", bundle, dest)
        git("-C", dest, "checkout", "--quiet", "--detach", commit)
        if git("-C", dest, "rev-parse", "HEAD").stdout.strip() != commit:
            fail("%s checkout does not match %s" % (name, commit))
        if url.startswith("https://"):
            git("-C", dest, "remote", "set-url", "origin", url)

for src, dst, full in copies:
    log("copy %s -> %s" % (full, dst))
    if not dry:
        dst.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".opsis-offline-", dir=str(dst.parent))
        os.close(fd)
        try:
            shutil.copyfile(src, tmp)
            os.chmod(tmp, 0o644)
            os.replace(tmp, dst)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)

log("write offline launcher %s and Opsis config %s" % (launcher, cfg))
if not dry:
    launcher.write_text(launcher_text)
    launcher.chmod(0o755)
    exclude = target / ".git" / "info" / "exclude"
    exclude.parent.mkdir(parents=True, exist_ok=True)
    old = exclude.read_text() if exclude.exists() else ""
    if "/opsis-offline" not in old.splitlines():
        with open(exclude, "a") as f:
            f.write(("" if not old or old.endswith("\n") else "\n") + "/opsis-offline\n")
    cfg.parent.mkdir(parents=True, exist_ok=True)
    cfg.write_text(json.dumps(config, indent=2) + "\n")

if with_skill:
    src = target / "skills" / "opsis" / "SKILL.md"
    if dry:
        log("install %s -> %s" % (src, skill_dst))
    elif src.is_file():
        skill_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, skill_dst)
    else:
        print("[opsis-install] WARN %s not found; Hermes skill not installed" % src, file=sys.stderr)

if dry:
    log("dry-run complete; nothing was changed")
else:
    print("[opsis-install] offline files installed. Python dependencies are not installed by this mode; use an existing offline environment.")
    print("[opsis-install] Run: %s <opsis arguments>" % shlex.quote(str(launcher)))
    print("[opsis-install] Or export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 before running opsis directly.")
PY
  exit 0
elif [[ -n "$OFFLINE_PUBKEY" ]]; then
  die "--pubkey is only used with --offline-payload"
fi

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
  if [[ ${#BOOT_ARGS[@]} -gt $OFFLINE_SKIP ]]; then printf ' %q' "${BOOT_ARGS[@]}"; fi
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
