#!/usr/bin/env bats
# offline-builder.bats — offline image builder + verifier
# (docs/specs/OFFLINE-USB-IMAGE-SPEC.md §7.4, acceptance A18–A20).
#
# Fully offline: every bundled repo is a local dummy Git repo served through a
# --from-local cache, and Pithos itself is a tiny dummy checkout. No network,
# no root. OPSEC: placeholder identities only.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  BUILD="$REPO/tools/pithos-offline-build.sh"
  VERIFY="$REPO/tools/pithos-offline-verify.sh"
  T="$BATS_FILE_TMPDIR/offline"
  rm -rf "$T"
  mkdir -p "$T/cache/repos" "$T/keys"
  export GIT_AUTHOR_NAME=builder GIT_AUTHOR_EMAIL=builder@example.invalid
  export GIT_COMMITTER_NAME=builder GIT_COMMITTER_EMAIL=builder@example.invalid

  # Dummy Pithos checkout (bundled at its HEAD).
  mkdir -p "$T/pithos/tools"
  cp "$VERIFY" "$T/pithos/tools/pithos-offline-verify.sh"
  echo "dummy pithos" > "$T/pithos/README.md"
  git init -q "$T/pithos"
  git -C "$T/pithos" add -A
  git -C "$T/pithos" commit -qm "pithos"

  # Dummy cache repos named exactly as in the committed lockfile.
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
  ssh-keygen -q -t ed25519 -N "" -C wrong -f "$T/keys/wrong"
}

build_ok() { # <out-dir> [extra args...]
  local out="$1"; shift
  run "$BUILD" --out-dir "$out" --lock "$T/image.lock" --from-local "$T/cache" \
    --pithos-source "$T/pithos" --skip-models "$@"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

flip_byte() { # <file> <offset>
  local b
  b=$(od -An -tu1 -j "$2" -N 1 "$1" | tr -d ' ')
  printf "\\%s" "$(printf '%03o' $(( (b + 1) % 256 )))" | dd of="$1" bs=1 seek="$2" conv=notrunc status=none
}

# ---------------------------------------------------------------- lockfile

@test "committed offline/image.lock pins every repo to a 40-char SHA and excludes private repos" {
  python3 - "$REPO/offline/image.lock" <<'PY'
import json, re, sys
lock = json.load(open(sys.argv[1]))
assert lock["schema_version"] == "pithos-offline-lock/1"
names = {r["name"] for r in lock["repos"]}
for want in ("Kryptos", "Melos", "Opsis", "Pinax", "Polygraph", "Aedifico", "Wan2GP", "ACE-Step-1.5"):
    assert want in names, want
assert not any(n.lower() == "pithos" + "-music" for n in names)
for r in lock["repos"]:
    assert re.match(r"^[0-9a-f]{40}$", r["commit"]), r
    assert r["tier"] in ("core", "companion", "opsis")
    assert r["bundle_name"].endswith(".bundle")
ids = {m["id"] for m in lock["models"]}
assert {"baseline_llm_abliterated_9b", "opsis_wan22_ti2v_5b", "melos_acestep_15"} <= ids
assert lock["base_iso"]["status"] in ("pending-pin", "pinned")
PY
  run ! grep -qi "pithos$(printf -- '-music')" "$REPO/offline/image.lock"
}

@test "dry-run validates the lockfile, prints the plan and writes nothing" {
  run "$BUILD" --dry-run --skip-models --lock "$T/image.lock" --from-local "$T/cache" --out-dir "$T/never"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sterile build plan"* ]]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$T/never" ]
}

@test "--help works for builder and verifier" {
  run "$BUILD" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--from-local"* ]]
  run "$VERIFY" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--pubkey"* ]]
}

# ---------------------------------------------------------------- A19 community-key parity

@test "A19: community-signed build verifies with the community public key (exit 0)" {
  build_ok "$T/out" --sign-key "$T/keys/community" --signer-id community-builder
  [ -f "$T/out/manifest.json.sig" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK"* ]]
  python3 -c "import json,sys; m=json.load(open(sys.argv[1])); assert m['schema_version']=='pithos-offline-manifest/1'; assert m['builder_mode']=='from-local'; assert m['models_included'] is False; assert m['signer_id']=='community-builder'; assert m['sign_method']=='ssh'" "$T/out/manifest.json"
  # bundled repos are at the pinned commits
  git bundle list-heads "$T/out/repos/Kryptos.bundle" | grep -q "$(python3 -c "import json,sys;print([r['commit'] for r in json.load(open(sys.argv[1]))['repos'] if r['name']=='Kryptos'][0])" "$T/image.lock")"
  [ -f "$T/out/repos/Pithos.bundle" ]
  cmp "$VERIFY" "$T/out/pithos-offline-verify.sh"
}

@test "A19: community build checked with an unrelated public key is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/wrong.pub"
  [ "$status" -eq 2 ]
}

@test "A19: unsigned payload (signature deleted) is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  rm "$T/out/manifest.json.sig"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

@test "A19: verifier has no flag that skips verification" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  rm "$T/out/manifest.json.sig"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub" --allow-unsigned
  [ "$status" -eq 2 ]
  run "$VERIFY" --image-dir "$T/out"
  [ "$status" -eq 2 ]
  run ! grep -qE '^\s*--(allow-unsigned|skip-verify|insecure)\)' "$VERIFY"
}

@test "A19: --json reports success and refusal" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub" --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/wrong.pub" --json
  [ "$status" -eq 2 ]
  [[ "$output" == *'"ok": false'* ]]
}

@test "ephemeral test key builds a verifiable payload and keeps the private key outside the image" {
  build_ok "$T/parent/out" --ephemeral-test-key
  [ -f "$T/parent/test-keys/pithos-local-community-test-key" ]
  grep -q "LOCAL COMMUNITY TEST KEY" "$T/parent/test-keys/README.txt"
  run find "$T/parent/out" -name 'pithos-local-community-test-key'
  [ "$status" -eq 0 ] || true
  [ -z "$output" ]
  run "$VERIFY" --image-dir "$T/parent/out" --pubkey "$T/parent/test-keys/pithos-local-community-test-key.pub"
  [ "$status" -eq 0 ]
}

@test "build without a signing key is refused" {
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models
  [ "$status" -ne 0 ]
  [ ! -e "$T/out/manifest.json" ]
}

# ---------------------------------------------------------------- A18 tamper refusal

@test "A18: single-byte flip in a bundled .bundle is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  flip_byte "$T/out/repos/Melos.bundle" 64
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
  [[ "$output" == *"SHA-256 mismatch"* ]]
}

@test "A18: single-byte flip in pithos-offline-verify.sh is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  flip_byte "$T/out/pithos-offline-verify.sh" 10
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

@test "A18: single-byte flip in manifest.json is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  sed -i 's/"opsis_payload": "bc250"/"opsis_payload": "full"/' "$T/out/manifest.json"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
  [[ "$output" == *"signature"* ]]
}

@test "A18: single-byte flip in manifest.json.sig is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  # Flip one base64 character inside the signature body.
  python3 - "$T/out/manifest.json.sig" <<'PY'
import sys
p = sys.argv[1]
lines = open(p).read().split("\n")
i = 2
c = lines[i][5]
lines[i] = lines[i][:5] + ("A" if c != "A" else "B") + lines[i][6:]
open(p, "w").write("\n".join(lines))
PY
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

@test "A18: missing manifest.json is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  rm "$T/out/manifest.json"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

@test "A18: deleted listed file is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  rm "$T/out/repos/Pinax.bundle"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

@test "A18: planted extra file is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  printf '#!/bin/sh\necho planted\n' > "$T/out/repos/evil.sh"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
  [[ "$output" == *"unlisted extra file"* ]]
}

@test "A18: planted extra file in a new subdirectory is refused (exit 2)" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  mkdir -p "$T/out/extra"
  echo x > "$T/out/extra/payload.bin"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 2 ]
}

# ---------------------------------------------------------------- A20 from-local, pins, sterility

@test "A20: --from-local build produces a valid signed bundle with every pinned repo" {
  build_ok "$T/out" --sign-key "$T/keys/community"
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  for n in $(python3 -c "import json,sys;[print(r['bundle_name']) for r in json.load(open(sys.argv[1]))['repos']]" "$T/image.lock"); do
    [ -f "$T/out/repos/$n" ]
    git bundle verify "$T/out/repos/$n" >/dev/null 2>&1
  done
  cmp "$T/image.lock" "$T/out/offline/image.lock"
}

@test "A20: --from-local also accepts cached .bundle files" {
  mkdir -p "$T/cache2/repos"
  for d in "$T/cache/repos/"*; do
    n="$(basename "$d")"
    git -C "$d" bundle create -q "$T/cache2/repos/$n.bundle" HEAD
  done
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache2" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
  [ "$status" -eq 0 ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
}

@test "A20: --from-local fails when the pinned commit is not in the local cache" {
  python3 - "$T/image.lock" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
lock["repos"][0]["commit"] = "0" * 40
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"pinned commit"* ]]
}

@test "A20: floating refs (main, latest, short SHA, uppercase) in image.lock are rejected" {
  for bad in main latest 5782320 5782320C55B65FA527A1B4D897DBCBE76C1E7AC7; do
    python3 - "$T/image.lock" "$bad" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
lock["repos"][1]["commit"] = sys.argv[2]
json.dump(lock, open(sys.argv[1], "w"))
PY
    run "$BUILD" --dry-run --skip-models --lock "$T/image.lock"
    [ "$status" -ne 0 ]
    [[ "$output" == *"40-character"* ]]
    run "$BUILD" --out-dir "$T/out-$RANDOM" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
    [ "$status" -ne 0 ]
  done
}

@test "A20: models that are pending-pin require --skip-models" {
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"--skip-models"* ]]
}

@test "A20: pinned model files are copied only when their SHA-256 matches" {
  mkdir -p "$T/cache/models/baseline_llm_abliterated_9b"
  echo "weights" > "$T/cache/models/baseline_llm_abliterated_9b/model.gguf"
  local good
  good="$(sha256sum "$T/cache/models/baseline_llm_abliterated_9b/model.gguf" | cut -d' ' -f1)"
  python3 - "$T/image.lock" "$good" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for m in lock["models"]:
    if m["id"] == "baseline_llm_abliterated_9b":
        m["status"] = "pinned"; m["sha256"] = sys.argv[2]
        m["files"] = [{"path": "model.gguf", "sha256": sys.argv[2]}]
    else:
        m["status"] = "pinned"; m["sha256"] = "1" * 64
        m["files"] = [{"path": "x", "sha256": "1" * 64}]
json.dump(lock, open(sys.argv[1], "w"))
PY
  # Other pinned models are absent from the cache, so limit to the baseline by skipping? No: all are required.
  # Instead mark the others pending and use --skip-models? That skips all. So provide them.
  for id in opsis_wan22_ti2v_5b melos_acestep_15; do
    mkdir -p "$T/cache/models/$id"; echo x > "$T/cache/models/$id/x"
  done
  h="$(sha256sum "$T/cache/models/melos_acestep_15/x" | cut -d' ' -f1)"
  python3 - "$T/image.lock" "$h" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for m in lock["models"]:
    if m["id"] != "baseline_llm_abliterated_9b":
        m["sha256"] = sys.argv[2]
        m["files"] = [{"path": "x", "sha256": sys.argv[2]}]
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/out/models/baseline_llm_abliterated_9b/model.gguf" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  echo "tampered" > "$T/cache/models/baseline_llm_abliterated_9b/model.gguf"
  run "$BUILD" --out-dir "$T/out2" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA-256 mismatch"* ]]
}

@test "A20: --opsis-payload none drops the Opsis-tier repos; invalid tier is rejected" {
  build_ok "$T/out" --sign-key "$T/keys/community" --opsis-payload none
  [ ! -e "$T/out/repos/Opsis.bundle" ]
  [ ! -e "$T/out/repos/Wan2GP.bundle" ]
  [ -e "$T/out/repos/Melos.bundle" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  run "$BUILD" --dry-run --skip-models --opsis-payload gpu24
  [ "$status" -ne 0 ]
}

@test "A20: base ISO is included only when its SHA-256 matches" {
  echo "fake iso" > "$T/cachy.iso"
  local h
  h="$(sha256sum "$T/cachy.iso" | cut -d' ' -f1)"
  build_ok "$T/out" --sign-key "$T/keys/community" --base-iso "$T/cachy.iso" --base-iso-sha256 "$h"
  [ -f "$T/out/base/cachy.iso" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  run "$BUILD" --out-dir "$T/out2" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community" --base-iso "$T/cachy.iso" --base-iso-sha256 "$(printf '0%.0s' {1..64})"
  [ "$status" -ne 0 ]
  run "$BUILD" --out-dir "$T/out3" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community" --base-iso "$T/cachy.iso"
  [ "$status" -ne 0 ]
}

@test "A20: sterility gate catches a planted private key" {
  ssh-keygen -q -t ed25519 -N "" -f "$T/leak"
  cp "$T/leak" "$T/cache/repos/Kryptos/id_ed25519"
  git -C "$T/cache/repos/Kryptos" add -A
  git -C "$T/cache/repos/Kryptos" commit -qm leak
  python3 - "$T/image.lock" "$T/cache/repos/Kryptos" <<'PY'
import json, subprocess, sys
lock = json.load(open(sys.argv[1]))
sha = subprocess.check_output(["git", "-C", sys.argv[2], "rev-parse", "HEAD"]).decode().strip()
for r in lock["repos"]:
    if r["name"] == "Kryptos":
        r["commit"] = sha
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"STERILITY FAIL"* ]]
  [ ! -e "$T/out/manifest.json.sig" ]
}

@test "A20: sterility gate catches a planted Wi-Fi psk and a host home path" {
  printf 'psk=notarealpassword123\n' > "$T/cache/repos/Melos/wifi.conf"
  git -C "$T/cache/repos/Melos" add -A
  git -C "$T/cache/repos/Melos" commit -qm leak
  printf 'cache=/home/%s/models\n' "$(id -un)" > "$T/cache/repos/Pinax/paths.txt"
  git -C "$T/cache/repos/Pinax" add -A
  git -C "$T/cache/repos/Pinax" commit -qm leak
  python3 - "$T/image.lock" "$T/cache/repos" <<'PY'
import json, subprocess, sys
lock = json.load(open(sys.argv[1]))
for r in lock["repos"]:
    r["commit"] = subprocess.check_output(["git", "-C", sys.argv[2] + "/" + r["name"], "rev-parse", "HEAD"]).decode().strip()
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Wi-Fi psk"* ]]
  [[ "$output" == *"host home path"* ]]
}

@test "A20: sterility gate catches a secret that was committed and later deleted" {
  printf 'psk=notarealpassword123\n' > "$T/cache/repos/Melos/wifi.conf"
  git -C "$T/cache/repos/Melos" add -A
  git -C "$T/cache/repos/Melos" commit -qm leak
  git -C "$T/cache/repos/Melos" rm -q wifi.conf
  git -C "$T/cache/repos/Melos" commit -qm remove
  python3 - "$T/image.lock" "$T/cache/repos/Melos" <<'PY'
import json, subprocess, sys
lock = json.load(open(sys.argv[1]))
sha = subprocess.check_output(["git", "-C", sys.argv[2], "rev-parse", "HEAD"]).decode().strip()
for r in lock["repos"]:
    if r["name"] == "Melos":
        r["commit"] = sha
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Wi-Fi psk"* ]]
}

@test "builder never pipes downloads into a shell and never needs root" {
  run ! grep -nE '^[^#]*(curl|wget)[^|]*\|[[:space:]]*(sudo[[:space:]]+)?(ba)?sh' "$BUILD" "$VERIFY"
  run ! grep -nE '^[[:space:]]*sudo[[:space:]]' "$BUILD" "$VERIFY"
}
