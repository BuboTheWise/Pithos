#!/usr/bin/env bats
# N.O.M.A.D. docker archives staged onto the stick and required by offline install.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TOOL="$REPO/tools/pithos-offline-docker.sh"
  HELPER="$REPO/tools/pithos_nomad_images.py"
  COMPOSE="$REPO/nomad/compose.yml"
  T="$BATS_FILE_TMPDIR/docker"
  rm -rf "$T"
  mkdir -p "$T/stick/cache" "$T/archives"
  python3 - "$HELPER" "$COMPOSE" "$T/archives" "$T/pins.json" <<'PY'
import hashlib, json, os, subprocess, sys
helper, compose, archives, pins = sys.argv[1:]
images = subprocess.check_output([sys.executable, helper, "--compose", compose, "list"], text=True).split()
rows = []
for image in images:
    name = image.replace("/", "_").replace(":", "_").replace("@", "_") + ".tar"
    open(os.path.join(archives, name), "w", encoding="utf-8").write(image + "\n")
    digest = "sha256:" + hashlib.sha256(image.encode()).hexdigest()
    rows.append({"image": image, "digest": digest})
json.dump({"images": rows}, open(pins, "w"))
PY
}

@test "every compose image resolves to a digest" {
  run python3 "$HELPER" --compose "$COMPOSE" --all resolve-all
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"mysql:8.0 sha256:"* ]]
  [[ "$output" == *"redis:7-alpine sha256:"* ]]
  [[ "$output" == *"amir20/dozzle:v10.0 sha256:"* ]]
}

@test "docker dry-run lists every enabled compose image and writes nothing" {
  run bash "$TOOL" --target-usb "$T/stick" --dry-run
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  mapfile -t images < <(python3 "$HELPER" --compose "$COMPOSE" list)
  [ "${#images[@]}" -gt 0 ]
  for image in "${images[@]}"; do
    [[ "$output" == *"$image"* ]]
  done
  [ ! -e "$T/stick/nomad/images/SHA256SUMS" ]
}

@test "compose images and stick archives match" {
  run bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  python3 "$HELPER" --compose "$COMPOSE" check --image-dir "$T/stick/nomad/images"
  python3 - "$HELPER" "$COMPOSE" "$T/stick/nomad/images/IMAGES.json" <<'PY'
import json, subprocess, sys
helper, compose, manifest = sys.argv[1:]
wanted = subprocess.check_output([sys.executable, helper, "--compose", compose, "list"], text=True).split()
doc = json.load(open(manifest))
got = [row["image"] for row in doc["images"]]
assert got == wanted, (got, wanted)
for row in doc["images"]:
    assert row["digest"].startswith("sha256:") and len(row["digest"]) == 71
    assert row["pinned"].endswith(row["digest"])
PY
  run bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already present"* ]]
}

@test "docker refuses a tampered archive on the next checksum" {
  bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json" >/dev/null
  archive="$(python3 "$HELPER" --compose "$COMPOSE" list | head -n1 | tr '/:' '__')"
  echo tampered >> "$T/stick/nomad/images/${archive}.tar"
  run bash -c "cd '$T/stick/nomad/images' && sha256sum -c SHA256SUMS"
  [ "$status" -ne 0 ]
}

@test "USB build fails when a compose image archive is missing" {
  bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json" >/dev/null
  archive="$(python3 "$HELPER" --compose "$COMPOSE" list | head -n1 | tr '/:' '__')"
  rm -f "$T/stick/nomad/images/${archive}.tar"
  ssh-keygen -q -t ed25519 -N "" -C community -f "$T/community"
  run bash "$REPO/tools/pithos-offline-build.sh" --target-usb "$T/stick" --skip-models --sign-key "$T/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"nomad/compose.yml"* ]]
}

@test "offline phase 5 loads archives and never pulls" {
  bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --pins "$T/pins.json" >/dev/null
  mkdir -p "$T/bin"
  cat > "$T/bin/docker" <<'EOF'
#!/bin/sh
echo "$@" >> "$DOCKER_LOG"
case "$1" in
  load) exit 0 ;;
  pull) echo "pull is forbidden" >&2; exit 1 ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$T/bin/docker"
  export DOCKER_LOG="$T/docker.log"
  run env PATH="$T/bin:$PATH" PITHOS_OFFLINE=1 PITHOS_OFFLINE_NOMAD_IMAGES="$T/stick/nomad/images" \
    python3 - "$REPO/bin" <<'PY'
import importlib.machinery, sys
sys.path.insert(0, sys.argv[1])
loader = importlib.machinery.SourceFileLoader("pithos", sys.argv[1] + "/pithos")
mod = loader.load_module()
rc = mod._load_offline_nomad_images(dry_run=False)
raise SystemExit(rc)
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  grep -q '^load -i ' "$T/docker.log"
  ! grep -q 'pull' "$T/docker.log"
}
