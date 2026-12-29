#!/usr/bin/env bats
# N.O.M.A.D. docker archives staged onto the stick and required by offline install.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TOOL="$REPO/tools/pithos-offline-docker.sh"
  T="$BATS_FILE_TMPDIR/docker"
  rm -rf "$T"
  mkdir -p "$T/stick/cache" "$T/archives"
  printf 'admin archive\n' > "$T/archives/ghcr.io_crosstalk-solutions_project-nomad_latest.tar"
  printf 'mysql archive\n' > "$T/archives/mysql_8.0.tar"
  printf 'redis archive\n' > "$T/archives/redis_7-alpine.tar"
}

@test "docker dry-run writes nothing" {
  run bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-nomad"* ]]
  [[ "$output" == *"mysql:8.0"* ]]
  [[ "$output" == *"redis:7-alpine"* ]]
  [[ "$output" != *"dozzle"* ]]
  [ ! -e "$T/stick/nomad/images/SHA256SUMS" ]
}

@test "docker copies archives and a second run is idempotent" {
  run bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/stick/nomad/images/mysql_8.0.tar" ]
  [ -f "$T/stick/nomad/images/IMAGES.json" ]
  (cd "$T/stick/nomad/images" && sha256sum -c SHA256SUMS)
  run bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already present"* ]]
}

@test "docker refuses a tampered archive on the next checksum" {
  bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" >/dev/null
  echo tampered >> "$T/stick/nomad/images/mysql_8.0.tar"
  run bash -c "cd '$T/stick/nomad/images' && sha256sum -c SHA256SUMS"
  [ "$status" -ne 0 ]
}

@test "offline phase 5 loads archives and never pulls" {
  bash "$TOOL" --target-usb "$T/stick" --from-archives "$T/archives" >/dev/null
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
