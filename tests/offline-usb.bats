#!/usr/bin/env bats
# offline-usb.bats — USB flash, bootstrap, pin and fetch helpers.
# Rootless: uses --image-file and a sandbox --target. No physical USB required.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  BUILD="$REPO/tools/pithos-offline-build.sh"
  VERIFY="$REPO/tools/pithos-offline-verify.sh"
  FLASH="$REPO/tools/pithos-usb-flash.sh"
  BOOT="$REPO/tools/pithos-offline-bootstrap.sh"
  PIN="$REPO/tools/pithos-offline-pin.sh"
  FETCH="$REPO/tools/pithos-offline-fetch.sh"
  PRE="$REPO/tools/pithos-offline-prereqs.sh"
  T="$BATS_FILE_TMPDIR/usb"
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
  echo "fake iso for laptop flash test" > "$T/cachy.iso"
  ISO_SHA="$(sha256sum "$T/cachy.iso" | cut -d' ' -f1)"
  "$BUILD" --out-dir "$T/payload" --lock "$T/image.lock" --from-local "$T/cache" \
    --pithos-source "$T/pithos" --skip-models --sign-key "$T/keys/community" >/dev/null
}

@test "prereqs reports host tools without assuming a Pithos box" {
  run "$PRE" --mode build
  [ "$status" -eq 0 ]
  [[ "$output" == *"does not require a Pithos box"* ]]
  run "$PRE" --mode flash --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
}

@test "fetch --budget prints the 128 GB USB summary" {
  run "$FETCH" --budget --lock "$REPO/offline/image.lock"
  [ "$status" -eq 0 ]
  [[ "$output" == *"128 GB USB disk budget"* ]]
  [[ "$output" == *"default 128 GB"* ]]
  [[ "$output" == *"14B"* ]]
  [[ "$output" == *"melos_whisper_small"* ]]
  [[ "$output" == *"opsis_qwen_image_keyframes"* ]]
}

@test "fetch --dry-run lists Melos and Opsis downloads and writes nothing" {
  run "$FETCH" --cache-dir "$T/never-cache" --lock "$REPO/offline/image.lock" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"melos_acestep_15"* ]]
  [[ "$output" == *"opsis_wan22_ti2v_5b"* ]]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$T/never-cache" ]
}

@test "pin helper writes an ISO SHA-256 without manual JSON surgery" {
  cp "$REPO/offline/image.lock" "$T/pin.lock"
  run "$PIN" --lock "$T/pin.lock" --iso "$T/cachy.iso"
  [ "$status" -eq 0 ]
  python3 - "$T/pin.lock" "$ISO_SHA" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
assert lock["base_iso"]["status"] == "pinned"
assert lock["base_iso"]["sha256"] == sys.argv[2]
assert lock["base_iso"]["filename"] == "cachy.iso"
PY
}

@test "pin helper rejects a missing model file" {
  cp "$REPO/offline/image.lock" "$T/pin.lock"
  run "$PIN" --lock "$T/pin.lock" --model baseline_llm_abliterated_9b --file "$T/missing.gguf"
  [ "$status" -ne 0 ]
}

@test "flash --dry-run verifies the payload and writes nothing" {
  run "$FLASH" --iso "$T/cachy.iso" --iso-sha256 "$ISO_SHA" --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --image-file "$T/usb.img" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$T/usb.img" ]
}

@test "flash refuses the host OS disk" {
  root_src="$(findmnt -n -o SOURCE /)"
  root_disk="$root_src"
  pk="$(lsblk -n -o PKNAME "$root_src" 2>/dev/null | head -n1 || true)"
  if [ -n "$pk" ]; then root_disk="/dev/$pk"; fi
  run "$FLASH" --iso "$T/cachy.iso" --iso-sha256 "$ISO_SHA" --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --device "$root_disk" --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"host OS disk"* ]]
}

@test "flash --device without --yes is refused" {
  run "$FLASH" --iso "$T/cachy.iso" --iso-sha256 "$ISO_SHA" --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --device /dev/null
  [ "$status" -ne 0 ]
}

@test "flash --image-file writes ISO + payload and post-flash verify passes" {
  run "$FLASH" --iso "$T/cachy.iso" --iso-sha256 "$ISO_SHA" --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --image-file "$T/usb.img" --image-size-mb 32
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$T/usb.img" ]
  [ -f "$T/usb.img.pithos-layout.json" ]
  [[ "$output" == *"flash complete and verified"* ]]
}

@test "flash refuses a tampered payload before writing" {
  python3 - "$T/payload/repos/Melos.bundle" <<'PY'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
data[64] = (data[64] + 1) % 256
open(p, "wb").write(data)
PY
  run "$FLASH" --iso "$T/cachy.iso" --iso-sha256 "$ISO_SHA" --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --image-file "$T/usb.img"
  [ "$status" -eq 2 ]
  [ ! -e "$T/usb.img" ]
}

@test "bootstrap dry-run on a laptop profile writes nothing" {
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target "$T/restore" --profile laptop --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Step 1: verify"* ]]
  [[ "$output" == *"dry run: nothing written"* ]]
  [ ! -e "$T/restore" ]
}

@test "bootstrap refuses a tampered payload before restore" {
  python3 - "$T/payload/repos/Kryptos.bundle" <<'PY'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
data[32] = (data[32] + 1) % 256
open(p, "wb").write(data)
PY
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target "$T/restore" --profile laptop
  [ "$status" -eq 2 ]
  [ ! -e "$T/restore/repos" ]
}

@test "bootstrap restores bundles into a sandbox and checkpoints steps" {
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target "$T/restore" --profile laptop
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -d "$T/restore/repos/Pithos/.git" ]
  [ -d "$T/restore/repos/Melos/.git" ]
  [ -f "$T/restore/offline/offline.env" ]
  grep -q 'HF_HUB_OFFLINE=1' "$T/restore/offline/offline.env"
  grep -q 'TRANSFORMERS_OFFLINE=1' "$T/restore/offline/offline.env"
  python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['completed_step']==3; assert d['profile']=='laptop'" \
    "$T/restore/.pithos-offline-checkpoint.json"
}

@test "bootstrap resumes after a partial checkpoint" {
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target "$T/restore" --profile laptop --step 2
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  python3 -c "import json,sys; assert json.load(open(sys.argv[1]))['completed_step']==2" \
    "$T/restore/.pithos-offline-checkpoint.json"
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target "$T/restore" --profile laptop --step all
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"already checkpointed"* ]]
  python3 -c "import json,sys; assert json.load(open(sys.argv[1]))['completed_step']==3" \
    "$T/restore/.pithos-offline-checkpoint.json"
}

@test "bootstrap refuses to restore onto the host OS root" {
  run "$BOOT" --payload "$T/payload" --pubkey "$T/keys/community.pub" \
    --target / --profile laptop --dry-run
  [ "$status" -eq 2 ]
}

@test "pithos offline-bootstrap dry-run hands off to the script" {
  run python3 "$REPO/bin/pithos" offline-bootstrap --payload "$T/payload" \
    --pubkey "$T/keys/community.pub" --target "$T/restore" --profile laptop --dry-run
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"dry run"* ]]
}

@test "committed lock pins Melos and Opsis runtime models" {
  python3 - "$REPO/offline/image.lock" <<'PY'
import json, sys
lock = json.load(open(sys.argv[1]))
ids = {m["id"] for m in lock["models"]}
need = {
  "melos_acestep_15", "melos_acestep_vae", "melos_acestep_lm_1_7b",
  "melos_acestep_embedding", "melos_separator_bs_roformer", "melos_whisper_small",
  "opsis_wan22_ti2v_5b", "opsis_wan22_umt5_xxl", "opsis_wan22_vae",
  "opsis_qwen_image_keyframes",
}
assert need <= ids, need - ids
for m in lock["models"]:
    if m["id"] in need:
        assert m["status"] == "pinned", m["id"]
        assert m["files"] and m["required_files"]
        assert {f["path"] for f in m["files"]} == set(m["required_files"])
repos = {r["name"]: r["commit"] for r in lock["repos"]}
assert repos["Melos"] == "eaa31deb217deb3941a4fdcadd0454a4c96ccd21"
assert repos["Opsis"] == "0d7ed0992be08b282a5c06b73b8dad177a46dbdb"
assert repos["Wan2GP"] == "339dd1d7e6927d17ec4f2ef5838bf043996b3b58"
PY
}
