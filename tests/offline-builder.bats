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
  python3 - "$T/image.lock" "$T/cache" <<'PY'
import hashlib, json, sys
from pathlib import Path
lock = json.load(open(sys.argv[1]))
for m in lock["models"]:
    if not m.get("destination"):
        continue
    entries = []
    for rel in m["required_files"]:
        p = Path(sys.argv[2]) / "models" / m["id"] / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("x\n")
        entries.append({"path": rel, "sha256": hashlib.sha256(p.read_bytes()).hexdigest()})
    m["files"] = entries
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

# ---------------------------------------------------------------- Wan2GP checkpoints

pin_video_fixtures() {
  python3 - "$T/image.lock" "$T/cache" <<'PY'
import hashlib, json, sys
from pathlib import Path
lock_path, cache = sys.argv[1], Path(sys.argv[2])
lock = json.load(open(lock_path))
for m in lock["models"]:
    paths = m.get("required_files") or ["model.bin"]
    entries = []
    for rel in paths:
        if m.get("destination"):
            p = cache / m["destination"] / rel
        else:
            p = cache / "models" / m["id"] / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        data = ("fixture:" + m["id"] + ":" + rel).encode()
        p.write_bytes(data)
        entries.append({"path": rel, "sha256": hashlib.sha256(data).hexdigest()})
    m["status"] = "pinned"
    m["sha256"] = entries[0]["sha256"]
    m["files"] = entries
with open(lock_path, "w") as f:
    json.dump(lock, f, indent=2)
PY
}

@test "committed lock pins Opsis 0d7ed09 and accounts for baseline and optional Wan2GP checkpoints" {
  python3 - "$REPO/offline/image.lock" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
repos = {r["name"]: r for r in lock["repos"]}
assert repos["Opsis"]["commit"] == "0d7ed0992be08b282a5c06b73b8dad177a46dbdb"
models = {m["id"]: m for m in lock["models"]}
baseline = {
 "opsis_wan22_ti2v_5b": {"wan2.2_text2video_5B_quanto_mbf16_int8.safetensors"},
 "opsis_wan22_umt5_xxl": {"umt5-xxl/models_t5_umt5-xxl-enc-quanto_int8.safetensors",
   "umt5-xxl/special_tokens_map.json", "umt5-xxl/spiece.model",
   "umt5-xxl/tokenizer.json", "umt5-xxl/tokenizer_config.json"},
 "opsis_wan22_vae": {"Wan2.2_VAE.safetensors"},
}
optional = {
 "opsis_wan22_i2v_14b": {"wan2.2_image2video_14B_high_quanto_mbf16_int8.safetensors",
                         "wan2.2_image2video_14B_low_quanto_mbf16_int8.safetensors"},
 "opsis_wan22_t2v_14b": {"wan2.2_text2video_14B_high_quanto_mbf16_int8.safetensors",
                         "wan2.2_text2video_14B_low_quanto_mbf16_int8.safetensors"},
}
for mid, expected in {**baseline, **optional}.items():
    m = models[mid]
    assert m["destination"] == "engines/Wan2GP/ckpts"
    assert set(m["required_files"]) == expected, mid
    if mid in optional:
        assert m["optional_group"] == "14b-video"
        assert "i2v_2_2" in m["note"] and "t2v_2_2" in m["note"]
    else:
        assert "optional_group" not in m
assert "Wan2.1_VAE.safetensors" in models["opsis_wan22_14b_support"]["required_files"]
assert models["opsis_wan22_14b_support"]["optional_group"] == "14b-video"
assert lock["runtime_env"] == {"HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1"}
PY
}

@test "default dry-run selects the 16 GB baseline and leaves 14B checkpoints optional" {
  pin_video_fixtures
  run "$BUILD" --dry-run --lock "$T/image.lock"
  [ "$status" -eq 0 ]
  [[ "$output" == *"checkpoint -> engines/Wan2GP/ckpts/wan2.2_text2video_5B_quanto_mbf16_int8.safetensors"* ]]
  [[ "$output" == *"include model opsis_wan22_umt5_xxl"* ]]
  [[ "$output" == *"include model opsis_wan22_vae"* ]]
  [[ "$output" != *"include model opsis_wan22_i2v_14b"* ]]
  [[ "$output" != *"include model opsis_wan22_t2v_14b"* ]]
  [[ "$output" == *"optional checkpoint (use --include-14b-video) -> engines/Wan2GP/ckpts/wan2.2_text2video_14B_high_quanto_mbf16_int8.safetensors"* ]]
  run "$BUILD" --dry-run --lock "$T/image.lock" --include-14b-video
  [ "$status" -eq 0 ]
  [[ "$output" == *"include model opsis_wan22_i2v_14b"* ]]
  [[ "$output" == *"include model opsis_wan22_t2v_14b"* ]]
  [[ "$output" == *"include model opsis_wan22_14b_support"* ]]
  run "$BUILD" --dry-run --skip-models --lock "$T/image.lock" --include-14b-video --opsis-payload none
  [ "$status" -ne 0 ]
}

@test "--skip-models builds without pending Wan2GP weights and still ships offline runtime settings" {
  build_ok "$T/out" --sign-key "$T/keys/community" --include-14b-video
  [ ! -e "$T/out/engines" ]
  [ ! -e "$T/out/models" ]
  python3 - "$T/out/manifest.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
assert m["models_skipped_by_flag"] is True
assert m["models_included"] is False
assert not any(x["included"] for x in m["models"])
assert m["runtime_env"] == {"HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1"}
PY
  mkdir -p "$T/bin"
  cat > "$T/bin/opsis" <<'SH'
#!/usr/bin/env bash
printf '%s %s %s\n' "$HF_HUB_OFFLINE" "$TRANSFORMERS_OFFLINE" "$*"
SH
  chmod +x "$T/bin/opsis"
  run env PATH="$T/bin:$PATH" HF_HUB_OFFLINE=0 TRANSFORMERS_OFFLINE=0 "$T/out/offline/opsis-offline" doctor --json
  [ "$status" -eq 0 ]
  [ "$output" = "1 1 doctor --json" ]
  run env -u HF_HUB_OFFLINE -u TRANSFORMERS_OFFLINE bash -c '. "$1"; printf "%s %s" "$HF_HUB_OFFLINE" "$TRANSFORMERS_OFFLINE"' _ "$T/out/offline/opsis-offline.env"
  [ "$output" = "1 1" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
}

@test "pending 14B checkpoints block only builds that request the 14B tier" {
  pin_video_fixtures
  python3 - "$T/image.lock" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for m in lock["models"]:
    if m.get("optional_group"):
        m.update(status="pending-pin", sha256=None, files=[])
json.dump(lock, open(sys.argv[1], "w"))
PY
  run "$BUILD" --dry-run --lock "$T/image.lock"
  [ "$status" -eq 0 ]
  run "$BUILD" --dry-run --lock "$T/image.lock" --include-14b-video
  [ "$status" -ne 0 ]
  [[ "$output" == *"opsis_wan22_i2v_14b is pending-pin"* ]]
  run "$BUILD" --dry-run --lock "$T/image.lock" --include-14b-video --skip-models
  [ "$status" -eq 0 ]
}

@test "14B tier refuses a lockfile missing either the T2V pair or one half of a pair" {
  pin_video_fixtures
  cp "$T/image.lock" "$T/missing-pair.lock"
  python3 - "$T/image.lock" "$T/missing-pair.lock" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
for m in lock["models"]:
    if m["id"] == "opsis_wan22_t2v_14b":
        m["files"] = m["files"][:1]
json.dump(lock, open(sys.argv[1], "w"))
lock["models"] = [m for m in lock["models"] if m["id"] != "opsis_wan22_t2v_14b"]
json.dump(lock, open(sys.argv[2], "w"))
PY
  run "$BUILD" --dry-run --lock "$T/image.lock" --include-14b-video
  [ "$status" -ne 0 ]
  [[ "$output" == *"wan2.2_text2video_14B_low_quanto_mbf16_int8.safetensors"* ]]
  run "$BUILD" --dry-run --lock "$T/missing-pair.lock" --include-14b-video
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing required Wan2GP model opsis_wan22_t2v_14b"* ]]
}

@test "baseline build stages and installs Wan2GP checkpoints in engines/Wan2GP/ckpts offline" {
  pin_video_fixtures
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/out/engines/Wan2GP/ckpts/wan2.2_text2video_5B_quanto_mbf16_int8.safetensors" ]
  [ -f "$T/out/engines/Wan2GP/ckpts/umt5-xxl/models_t5_umt5-xxl-enc-quanto_int8.safetensors" ]
  [ -f "$T/out/engines/Wan2GP/ckpts/umt5-xxl/tokenizer.json" ]
  [ -f "$T/out/engines/Wan2GP/ckpts/Wan2.2_VAE.safetensors" ]
  [ ! -e "$T/out/engines/Wan2GP/ckpts/wan2.2_image2video_14B_high_quanto_mbf16_int8.safetensors" ]
  [ ! -e "$T/out/models/opsis_wan22_ti2v_5b" ]

  export OPSIS_CONFIG="$T/config/opsis.json"
  run "$REPO/tools/opsis-install.sh" --offline-payload "$T/out" --pubkey "$T/keys/wrong.pub" --dir "$T/refused"
  [ "$status" -ne 0 ]
  [ ! -e "$T/refused" ]
  run "$REPO/tools/opsis-install.sh" --offline-payload "$T/out" --pubkey "$T/keys/community.pub" --dir "$T/installed" --dry-run
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ ! -e "$T/installed" ]
  [ ! -e "$OPSIS_CONFIG" ]
  run "$REPO/tools/opsis-install.sh" --offline-payload "$T/out" --pubkey "$T/keys/community.pub" --dir "$T/installed"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  diff -r "$T/out/engines/Wan2GP/ckpts" "$T/installed/engines/Wan2GP/ckpts"
  [ "$(git -C "$T/installed" rev-parse HEAD)" = "$(git -C "$T/cache/repos/Opsis" rev-parse HEAD)" ]
  [ "$(git -C "$T/installed/engines/Wan2GP" rev-parse HEAD)" = "$(git -C "$T/cache/repos/Wan2GP" rev-parse HEAD)" ]
  mkdir -p "$T/installed/.venv/bin"
  cat > "$T/installed/.venv/bin/opsis" <<'SH'
#!/usr/bin/env bash
printf '%s %s %s\n' "$HF_HUB_OFFLINE" "$TRANSFORMERS_OFFLINE" "$OPSIS_WANGP_DIR"
SH
  chmod +x "$T/installed/.venv/bin/opsis"
  run "$T/installed/opsis-offline"
  [ "$status" -eq 0 ]
  [ "$output" = "1 1 $T/installed/engines/Wan2GP" ]
  run "$REPO/tools/opsis-install.sh" --offline-payload "$T/out" --pubkey "$T/keys/community.pub" --dir "$T/installed"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "--include-14b-video stages both 14B pairs and fails if a fallback checkpoint is missing" {
  pin_video_fixtures
  run "$BUILD" --out-dir "$T/out" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community" --include-14b-video
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  for kind in image2video text2video; do
    for noise in high low; do
      [ -f "$T/out/engines/Wan2GP/ckpts/wan2.2_"$kind"_14B_"$noise"_quanto_mbf16_int8.safetensors" ]
    done
  done
  [ -f "$T/out/engines/Wan2GP/ckpts/Wan2.1_VAE.safetensors" ]
  run "$VERIFY" --image-dir "$T/out" --pubkey "$T/keys/community.pub"
  [ "$status" -eq 0 ]
  python3 -c "import json,sys; assert json.load(open(sys.argv[1]))['include_14b_video'] is True" "$T/out/manifest.json"

  rm "$T/cache/engines/Wan2GP/ckpts/wan2.2_text2video_14B_low_quanto_mbf16_int8.safetensors"
  run "$BUILD" --out-dir "$T/missing" --lock "$T/image.lock" --from-local "$T/cache" --pithos-source "$T/pithos" --sign-key "$T/keys/community" --include-14b-video
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing file wan2.2_text2video_14B_low_quanto_mbf16_int8.safetensors"* ]]
  [ ! -e "$T/missing/manifest.json" ]
}
