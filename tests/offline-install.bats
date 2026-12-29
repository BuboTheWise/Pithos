#!/usr/bin/env bats
# pithos install --offline verifies the signed payload before any change.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  BUILD="$REPO/tools/pithos-offline-build.sh"
  VERIFY="$REPO/tools/pithos-offline-verify.sh"
  T="$BATS_FILE_TMPDIR/offline-install"
  rm -rf "$T"
  mkdir -p "$T/cache/repos" "$T/keys"
  export GIT_AUTHOR_NAME=builder GIT_AUTHOR_EMAIL=builder@example.invalid
  export GIT_COMMITTER_NAME=builder GIT_COMMITTER_EMAIL=builder@example.invalid

  mkdir -p "$T/pithos/tools"
  cp "$VERIFY" "$T/pithos/tools/pithos-offline-verify.sh"
  echo "dummy pithos" > "$T/pithos/README.md"
  git init -q "$T/pithos"
  git -C "$T/pithos" add -A
  git -C "$T/pithos" commit -qm "pithos"

  cp "$REPO/offline/image.lock" "$T/image.lock"
  for n in $(python3 -c "import json,sys;[print(r['name']) for r in json.load(open(sys.argv[1]))['repos']]" "$T/image.lock"); do
    d="$T/cache/repos/$n"
    git init -q "$d"
    echo "$n dummy" > "$d/README.md"
    git -C "$d" add -A
    git -C "$d" commit -qm "$n"
  done
  python3 - "$T/image.lock" "$T/cache/repos" <<'PY'
import json, subprocess, sys
lock = json.load(open(sys.argv[1]))
for r in lock["repos"]:
    r["commit"] = subprocess.check_output(["git", "-C", sys.argv[2] + "/" + r["name"], "rev-parse", "HEAD"]).decode().strip()
json.dump(lock, open(sys.argv[1], "w"), indent=2)
PY
  ssh-keygen -q -t ed25519 -N "" -C community -f "$T/keys/community"
  "$BUILD" --out-dir "$T/payload" --lock "$T/image.lock" --from-local "$T/cache" \
    --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community" >/dev/null
  mkdir -p "$T/stick/repo"
  mv "$T/payload" "$T/stick/image"
  printf 'stub package\n' > "$T/stick/repo/fixture.pkg.tar.zst"
  printf 'pithos-offline repo marker\n' > "$T/stick/repo/pithos-offline.db"
  mkdir -p "$T/hermes-src" "$T/stick/hermes"
  git init -q "$T/hermes-src"
  echo hermes > "$T/hermes-src/README.md"
  git -C "$T/hermes-src" add -A
  git -C "$T/hermes-src" commit -qm hermes
  git -C "$T/hermes-src" bundle create "$T/stick/hermes/hermes-agent.bundle" HEAD
  python3 - "$T/stick/hermes" <<'PY'
import hashlib, json, os, sys
folder = sys.argv[1]
bundle = os.path.join(folder, "hermes-agent.bundle")
digest = hashlib.sha256(open(bundle, "rb").read()).hexdigest()
json.dump({"commit": "b0f071ddd9998a78116cf9cadaceb3826ee70388", "sha256": digest}, open(os.path.join(folder, "PIN.json"), "w"))
PY
  mkdir -p "$T/wheels" "$T/stick/cache"
  printf 'fixture wheel\n' > "$T/wheels/fixture-1.0-py3-none-any.whl"
  bash "$REPO/tools/pithos-offline-wheelhouse.sh" --target-usb "$T/stick" --from-wheels "$T/wheels" >/dev/null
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
  bash "$REPO/tools/pithos-offline-docker.sh" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json" >/dev/null
}

@test "install --offline without --pubkey is refused before any change" {
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --dry-run
  [ "$status" -eq 2 ]
  [[ "$output" == *"--pubkey"* ]]
}

@test "install --offline refuses a tampered payload before preflight" {
  python3 - "$T/stick/image/repos/Melos.bundle" <<'PY'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
data[64] = (data[64] + 1) % 256
open(p, "wb").write(data)
PY
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run
  [ "$status" -eq 2 ]
  [[ "$output" == *"verification failed"* ]]
  [[ "$output" != *"Phase 1"* ]]
}

@test "install --offline verifies a signed payload and skips the network check" {
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"payload verified"* ]]
  [[ "$output" == *"pacman repo"* ]]
}

@test "install --offline accepts a PITHOS-PAYLOAD mount that holds image/" {
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"payload verified"* ]]
}

@test "install --offline refuses a payload with no N.O.M.A.D. image archives" {
  rm -rf "$T/stick/nomad"
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 2 ]
  [[ "$output" == *"N.O.M.A.D. image archives"* ]]
}

@test "install --offline refuses a payload with no wheelhouse" {
  rm -rf "$T/stick/wheelhouse"
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 2 ]
  [[ "$output" == *"wheelhouse"* ]]
}

@test "install --offline refuses a payload with no Hermes bundle" {
  rm -rf "$T/stick/hermes"
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 2 ]
  [[ "$output" == *"Hermes bundle"* ]]
}

@test "install --offline refuses a payload with no local pacman repo" {
  rm -rf "$T/stick/repo"
  run python3 "$REPO/bin/pithos" install --offline "$T/stick" --pubkey "$T/keys/community.pub" --dry-run --skip-preflight
  [ "$status" -eq 2 ]
  [[ "$output" == *"local pacman repo"* ]]
}

@test "offline network check does not call the network" {
  run env PITHOS_OFFLINE=1 python3 -c 'import sys; sys.path.insert(0, "bin"); import pithos_b1_checks as b; ok, msg = b.check_network(); assert ok; assert "offline" in msg; print(msg)'
  [ "$status" -eq 0 ]
}
