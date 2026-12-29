#!/usr/bin/env bats
# Direct-to-USB prepare, resume, free-space refusal, in-place sign/verify,
# and pithos usb non-interactive steps. Uses a loop image; no physical stick.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  PREP="$REPO/tools/pithos-usb-prepare.sh"
  FETCH="$REPO/tools/pithos-offline-fetch.sh"
  BUILD="$REPO/tools/pithos-offline-build.sh"
  VERIFY="$REPO/tools/pithos-offline-verify.sh"
  FLASH="$REPO/tools/pithos-usb-flash.sh"
  T="$BATS_FILE_TMPDIR/direct"
  rm -rf "$T"
  mkdir -p "$T/keys" "$T/www" "$T/cache/repos"
  export GIT_AUTHOR_NAME=builder GIT_AUTHOR_EMAIL=builder@example.invalid
  export GIT_COMMITTER_NAME=builder GIT_COMMITTER_EMAIL=builder@example.invalid
  ssh-keygen -q -t ed25519 -N "" -C community -f "$T/keys/community"
}

teardown() {
  if [ -n "${MNT:-}" ] && findmnt -n "$MNT" >/dev/null 2>&1; then
    sudo umount "$MNT" || true
  fi
  if [ -f "$T/usb.img" ]; then
    loop="$(losetup -j "$T/usb.img" | awk -F: '{print $1}')"
    if [ -n "$loop" ]; then
      sudo umount "$loop"p2 2>/dev/null || true
      sudo losetup -d "$loop" || true
    fi
  fi
  if [ -n "${HTTP_PID:-}" ]; then
    kill "$HTTP_PID" 2>/dev/null || true
  fi
}

prepare_loop() {
  MNT="$T/mnt"
  mkdir -p "$MNT"
  run sudo bash "$PREP" --image-file "$T/usb.img" --image-size-mb 256 --mountpoint "$MNT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -f "$MNT/.pithos-usb/layout.json" ]
}

@test "prepare refuses the host OS disk" {
  root_src="$(findmnt -n -o SOURCE /)"
  root_disk="$root_src"
  pk="$(lsblk -n -o PKNAME "$root_src" 2>/dev/null | head -n1 || true)"
  if [ -n "$pk" ]; then root_disk="/dev/$pk"; fi
  run "$PREP" --device "$root_disk" --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"host OS disk"* ]]
}

@test "prepare --device without --yes is refused" {
  run "$PREP" --device /dev/null
  [ "$status" -ne 0 ]
}

@test "prepare --dry-run writes nothing" {
  run "$PREP" --image-file "$T/usb.img" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$T/usb.img" ]
}

@test "prepare loop image mounts PITHOS-PAYLOAD as ext4 and is idempotent" {
  prepare_loop
  findmnt -n -o FSTYPE "$MNT" | grep -qx ext4
  echo partial > "$MNT/cache/keep-me"
  run sudo bash "$PREP" --image-file "$T/usb.img" --image-size-mb 256 --mountpoint "$MNT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"without erase"* ]]
  [ -f "$MNT/cache/keep-me" ]
}

@test "fetch resumes a .part file and skips a finished file" {
  printf 'hello-model-bytes' > "$T/www/model.bin"
  want="$(sha256sum "$T/www/model.bin" | cut -d' ' -f1)"
  python3 - "$T/lock.json" "$want" <<'PY'
import json, sys
lock = {
  "schema_version": "pithos-offline-lock/1",
  "repos": [],
  "models": [{
    "id": "melos_separator_bs_roformer",
    "status": "pinned",
    "sha256": sys.argv[2],
    "required_files": ["model.bin"],
    "files": [{"path": "model.bin", "sha256": sys.argv[2]}],
    "sources": {"url": "http://127.0.0.1:8765/model.bin"}
  }]
}
json.dump(lock, open(sys.argv[1], "w"))
PY
  python3 - "$T/www" <<'PY' &
import os, sys
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
os.chdir(sys.argv[1])
class RangeHandler(SimpleHTTPRequestHandler):
    def send_head(self):
        path = self.translate_path(self.path)
        if os.path.isdir(path) or not os.path.isfile(path):
            return SimpleHTTPRequestHandler.send_head(self)
        size = os.path.getsize(path)
        start = 0
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            start = int(rng.split("=", 1)[1].split("-", 1)[0] or 0)
        f = open(path, "rb")
        f.seek(start)
        if start:
            self.send_response(206)
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, size - 1, size))
        else:
            self.send_response(200)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(size - start))
        self.send_header("Content-Type", "application/octet-stream")
        self.end_headers()
        return f
ThreadingHTTPServer(("127.0.0.1", 8765), RangeHandler).serve_forever()
PY
  HTTP_PID=$!
  sleep 0.3
  mkdir -p "$T/hostcache/models/melos_separator_bs_roformer"
  printf 'hello-' > "$T/hostcache/models/melos_separator_bs_roformer/model.bin.part"
  run "$FETCH" --host-cache --cache-dir "$T/hostcache" --lock "$T/lock.json" --skip-repos
  [ "$status" -eq 0 ] || { echo "$output"; kill "$HTTP_PID"; false; }
  [ -f "$T/hostcache/models/melos_separator_bs_roformer/model.bin" ]
  [ ! -e "$T/hostcache/models/melos_separator_bs_roformer/model.bin.part" ]
  got="$(sha256sum "$T/hostcache/models/melos_separator_bs_roformer/model.bin" | cut -d' ' -f1)"
  [ "$got" = "$want" ]
  run "$FETCH" --host-cache --cache-dir "$T/hostcache" --lock "$T/lock.json" --skip-repos
  [ "$status" -eq 0 ]
  [[ "$output" == *"already verified"* ]]
  kill "$HTTP_PID" || true
}

@test "fetch refuses when the stick does not have enough free space" {
  prepare_loop
  python3 - "$T/lock.json" <<'PY'
import json, sys
lock = {
  "schema_version": "pithos-offline-lock/1",
  "repos": [],
  "models": [{
    "id": "melos_separator_bs_roformer",
    "status": "pinned",
    "sha256": "a"*64,
    "required_files": ["model.bin"],
    "files": [{"path": "model.bin", "sha256": "a"*64}],
    "sources": {"url": "http://127.0.0.1:9/model.bin"}
  }]
}
json.dump(lock, open(sys.argv[1], "w"))
PY
  # Fill the payload filesystem so the free-space gate trips.
  sudo dd if=/dev/zero of="$MNT/cache/fill.bin" bs=1M status=none || true
  sudo chown "$(id -u)" "$MNT/cache/fill.bin" || true
  run "$FETCH" --target-usb "$MNT" --lock "$T/lock.json" --skip-repos
  [ "$status" -eq 2 ] || { echo "$output"; false; }
  [[ "$output" == *"not enough free space"* ]]
}

@test "in-place build, sign and verify read only from the loop stick" {
  prepare_loop
  mkdir -p "$T/pithos/tools"
  cp "$VERIFY" "$T/pithos/tools/pithos-offline-verify.sh"
  echo "dummy pithos" > "$T/pithos/README.md"
  git init -q "$T/pithos"
  git -C "$T/pithos" add -A
  git -C "$T/pithos" commit -qm "pithos"
  cp "$REPO/offline/image.lock" "$T/image.lock"
  for n in $(python3 -c "import json,sys;[print(r['name']) for r in json.load(open(sys.argv[1]))['repos']]" "$T/image.lock"); do
    d="$MNT/cache/repos/$n"
    git init -q "$d"
    echo "$n dummy" > "$d/README.md"
    git -C "$d" add -A
    git -C "$d" commit -qm "$n"
  done
  python3 - "$T/image.lock" "$MNT/cache/repos" <<'PY'
import json, subprocess, sys
lock = json.load(open(sys.argv[1]))
for r in lock["repos"]:
    r["commit"] = subprocess.check_output(["git", "-C", sys.argv[2] + "/" + r["name"], "rev-parse", "HEAD"]).decode().strip()
json.dump(lock, open(sys.argv[1], "w"), indent=2)
PY
  mkdir -p "$T/archives"
  python3 - "$REPO/tools/pithos_nomad_images.py" "$REPO/nomad/compose.yml" "$T/archives" "$T/pins.json" <<'PY'
import hashlib, json, os, subprocess, sys
helper, compose, archives, pins = sys.argv[1:]
images = subprocess.check_output([sys.executable, helper, "--compose", compose, "list"], text=True).split()
rows = []
for image in images:
    name = image.replace("/", "_").replace(":", "_").replace("@", "_") + ".tar"
    open(os.path.join(archives, name), "w", encoding="utf-8").write(image + "\n")
    rows.append({"image": image, "digest": "sha256:" + hashlib.sha256(image.encode()).hexdigest()})
json.dump({"images": rows}, open(pins, "w"))
PY
  bash "$REPO/tools/pithos-offline-docker.sh" --target-usb "$MNT" --from-archives "$T/archives" --pins "$T/pins.json" >/dev/null
  run "$BUILD" --target-usb "$MNT" --lock "$T/image.lock" --pithos-source "$T/pithos" \
    --skip-models --sign-key "$T/keys/community"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$MNT/image/manifest.json.sig" ]
  [ ! -e "$MNT/image/community" ]
  run "$VERIFY" --target-usb "$MNT" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  echo "fake iso" > "$MNT/cache/iso/cachy.iso"
  iso_sha="$(sha256sum "$MNT/cache/iso/cachy.iso" | cut -d' ' -f1)"
  run sudo bash "$FLASH" --target-usb "$MNT" --iso "$MNT/cache/iso/cachy.iso" \
    --iso-sha256 "$iso_sha" --payload "$MNT/image" --pubkey "$T/keys/community.pub" --yes
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run "$VERIFY" --target-usb "$MNT" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
}

@test "pithos usb devices --json never auto-picks and includes human_command" {
  run python3 "$REPO/bin/pithos" usb devices --json
  [ "$status" -eq 0 ]
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert "human_command" in d and "next_command" in d; assert d["step"]=="devices"' "$output"
}

@test "pithos usb prepare without --device is refused" {
  run python3 "$REPO/bin/pithos" usb prepare --yes --json
  [ "$status" -eq 2 ]
  [[ "$output" == *"never auto-picked"* ]]
}

@test "pithos usb status --json reports next_command" {
  run python3 "$REPO/bin/pithos" usb status --json
  [ "$status" -eq 0 ]
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["step"]=="status"; assert d["next_command"]' "$output"
}

@test "pithos usb with no TTY asks for a step command" {
  run python3 "$REPO/bin/pithos" usb
  [ "$status" -eq 1 ]
  [[ "$output" == *"no TTY"* ]]
}
