#!/usr/bin/env bash
# pithos-offline-prereqs.sh — host-agnostic prerequisite checks for the offline USB pipeline.
# Works on Arch/CachyOS, Debian/Ubuntu, Fedora and other Linux laptops. Does not assume
# a Pithos box or BC-250 hardware.
set -euo pipefail

MODE="build"
JSON=0

usage() {
  cat <<'EOF'
Usage: tools/pithos-offline-prereqs.sh [--mode build|fetch|flash|prepare|bootstrap|all] [--json]

Checks that the host has the tools needed to build, fetch, flash or bootstrap the
offline USB installer. Prints distro-specific install hints when something is missing.
Exit 0 when every required tool is present; exit 1 otherwise.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "pithos-offline-prereqs: unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

case "$MODE" in build|fetch|flash|prepare|bootstrap|all) ;; *) echo "pithos-offline-prereqs: --mode must be build, fetch, flash, prepare, bootstrap or all" >&2; exit 1 ;; esac

detect_distro() {
  local id="" like=""
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    id="${ID:-}"
    like="${ID_LIKE:-}"
  fi
  case " $id $like " in
    *" arch "*|*" cachyos "*|*" manjaro "*|*" endeavouros "*) echo arch ;;
    *" debian "*|*" ubuntu "*|*" linuxmint "*|*" pop "*) echo debian ;;
    *" fedora "*|*" rhel "*|*" rocky "*|*" centos "*) echo fedora ;;
    *)
      if command -v pacman >/dev/null 2>&1; then echo arch
      elif command -v apt-get >/dev/null 2>&1; then echo debian
      elif command -v dnf >/dev/null 2>&1; then echo fedora
      else echo unknown
      fi
      ;;
  esac
}

hint_for() {
  local distro="$1" tool="$2"
  case "$tool" in
    python3) pkgs_arch=python; pkgs_deb=python3; pkgs_fed=python3 ;;
    git) pkgs_arch=git; pkgs_deb=git; pkgs_fed=git ;;
    sha256sum) pkgs_arch=coreutils; pkgs_deb=coreutils; pkgs_fed=coreutils ;;
    ssh-keygen) pkgs_arch=openssh; pkgs_deb=openssh-client; pkgs_fed=openssh-clients ;;
    curl) pkgs_arch=curl; pkgs_deb=curl; pkgs_fed=curl ;;
    sfdisk) pkgs_arch=util-linux; pkgs_deb=fdisk; pkgs_fed=util-linux ;;
    mkfs.ext4) pkgs_arch=e2fsprogs; pkgs_deb=e2fsprogs; pkgs_fed=e2fsprogs ;;
    debugfs) pkgs_arch=e2fsprogs; pkgs_deb=e2fsprogs; pkgs_fed=e2fsprogs ;;
    dd) pkgs_arch=coreutils; pkgs_deb=coreutils; pkgs_fed=coreutils ;;
    lsblk) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    findmnt) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    losetup) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    mount) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    umount) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    wipefs) pkgs_arch=util-linux; pkgs_deb=util-linux; pkgs_fed=util-linux ;;
    *) pkgs_arch="$tool"; pkgs_deb="$tool"; pkgs_fed="$tool" ;;
  esac
  case "$distro" in
    arch) echo "sudo pacman -S --needed $pkgs_arch" ;;
    debian) echo "sudo apt-get install -y $pkgs_deb" ;;
    fedora) echo "sudo dnf install -y $pkgs_fed" ;;
    *) echo "install $tool with your distro package manager" ;;
  esac
}

need_tools() {
  case "$1" in
    build) echo "python3 git sha256sum ssh-keygen" ;;
    fetch) echo "python3 git sha256sum curl" ;;
    flash) echo "python3 sha256sum sfdisk mkfs.ext4 debugfs dd lsblk findmnt" ;;
    prepare) echo "python3 sfdisk mkfs.ext4 lsblk findmnt dd losetup mount umount wipefs" ;;
    bootstrap) echo "python3 git sha256sum" ;;
    all) echo "python3 git sha256sum ssh-keygen curl sfdisk mkfs.ext4 debugfs dd lsblk findmnt losetup mount umount wipefs" ;;
  esac
}

DISTRO="$(detect_distro)"
MISSING=()
PRESENT=()
for tool in $(need_tools "$MODE"); do
  if command -v "$tool" >/dev/null 2>&1; then
    PRESENT+=("$tool")
  else
    MISSING+=("$tool")
  fi
done

if [ "$JSON" -eq 1 ]; then
  python3 - "$DISTRO" "$MODE" "${PRESENT[*]-}" "${MISSING[*]-}" <<'PY'
import json, sys
distro, mode, present, missing = sys.argv[1:5]
print(json.dumps({
    "ok": missing.strip() == "",
    "distro": distro,
    "mode": mode,
    "present": present.split() if present.strip() else [],
    "missing": missing.split() if missing.strip() else [],
}))
PY
else
  echo "pithos-offline-prereqs: distro=$DISTRO mode=$MODE"
  echo "This check does not require a Pithos box or BC-250 hardware."
  for tool in "${PRESENT[@]+"${PRESENT[@]}"}"; do
    echo "  OK   $tool"
  done
  for tool in "${MISSING[@]+"${MISSING[@]}"}"; do
    echo "  MISS $tool  -> $(hint_for "$DISTRO" "$tool")"
  done
fi

if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "pithos-offline-prereqs: install the missing tools, then re-run this check" >&2
  exit 1
fi
echo "pithos-offline-prereqs: OK"
exit 0
