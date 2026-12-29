#!/usr/bin/env bats
# Pinned Hermes bundle on the stick, and offline restore that leaves a live checkout alone.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TOOL="$REPO/tools/pithos-offline-hermes.sh"
  T="$BATS_FILE_TMPDIR/hermes"
  rm -rf "$T"
  mkdir -p "$T/stick/cache" "$T/src" "$T/home"
  export GIT_AUTHOR_NAME=builder GIT_AUTHOR_EMAIL=builder@example.invalid
  export GIT_COMMITTER_NAME=builder GIT_COMMITTER_EMAIL=builder@example.invalid
  git init -q "$T/src"
  echo "hermes fixture" > "$T/src/README.md"
  git -C "$T/src" add -A
  git -C "$T/src" commit -qm "hermes"
  COMMIT="$(git -C "$T/src" rev-parse HEAD)"
  python3 - "$REPO/offline/image.lock" "$T/lock.json" "$COMMIT" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for repo in lock["repos"]:
    if repo["name"] == "hermes-agent":
        repo["commit"] = sys.argv[3]
        repo["url"] = sys.argv[2].replace("lock.json", "src")
json.dump(lock, open(sys.argv[2], "w"))
PY
}

@test "hermes dry-run writes nothing" {
  run bash "$TOOL" --target-usb "$T/stick" --from-source "$T/src" --lock "$T/lock.json" --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$T/stick/hermes/hermes-agent.bundle" ]
}

@test "hermes refuses a live hermes-agent checkout as the source" {
  mkdir -p "$T/home/.hermes/hermes-agent"
  run bash "$TOOL" --target-usb "$T/stick" --from-source "$T/home/.hermes/hermes-agent" --lock "$T/lock.json"
  [ "$status" -eq 2 ]
  [[ "$output" == *"live"* ]]
}

@test "hermes pins the bundle and a second run is idempotent" {
  run bash "$TOOL" --target-usb "$T/stick" --from-source "$T/src" --lock "$T/lock.json"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/stick/hermes/hermes-agent.bundle" ]
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["commit"]==sys.argv[2]; assert len(d["sha256"])==64' \
    "$T/stick/hermes/PIN.json" "$COMMIT"
  run bash "$TOOL" --target-usb "$T/stick" --from-source "$T/src" --lock "$T/lock.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already pinned"* ]]
}

@test "offline phase 7 restores the bundle and leaves an existing checkout untouched" {
  bash "$TOOL" --target-usb "$T/stick" --from-source "$T/src" --lock "$T/lock.json" >/dev/null
  mkdir -p "$T/home/.local/bin" "$T/root"
  printf '#!/bin/sh\necho hermes-fixture\n' > "$T/home/.local/bin/hermes"
  chmod +x "$T/home/.local/bin/hermes"
  run env PITHOS_OFFLINE=1 PITHOS_OFFLINE_PAYLOAD="$T/stick" PITHOS_HOME="$T/home" \
    PITHOS_HERMES_RUNNER="" PITHOS_ROOT="$T/root" \
    python3 "$REPO/bin/pithos_g1_checks.py" --apply
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git -C "$T/home/.hermes/hermes-agent" rev-parse HEAD)" = "$COMMIT" ]
  echo "keep-me" > "$T/home/.hermes/hermes-agent/MARKER"
  run env PITHOS_OFFLINE=1 PITHOS_OFFLINE_PAYLOAD="$T/stick" PITHOS_HOME="$T/home" \
    PITHOS_HERMES_RUNNER="" PITHOS_ROOT="$T/root" \
    python3 "$REPO/bin/pithos_g1_checks.py" --apply
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/home/.hermes/hermes-agent/MARKER" ]
  [[ "$output" == *"untouched"* ]]
}
