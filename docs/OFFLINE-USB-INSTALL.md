# Offline USB installer (laptop and BC-250)

This is the numbered guide for building, flashing, verifying and booting the 128 GB offline USB installer. The first real runs are expected on a regular Linux laptop (Arch, CachyOS, Ubuntu, Debian, Fedora, or another distro). A Pithos box or BC-250 is **not** required to build or test the stick.

Spec: [OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md). Hardware: BOM row 43, SanDisk 128 GB Ultra Fit.

## What you need on the laptop

Any x86_64 Linux laptop with:

- `python3`, `git`, `sha256sum`, `ssh-keygen`
- `curl` (downloads go to a file; never `curl | sh`)
- `sfdisk`, `mkfs.ext4`, `debugfs`, `dd`, `lsblk`, `findmnt`

Check them with:

```bash
tools/pithos-offline-prereqs.sh --mode all
```

If a tool is missing, the script prints the install command for Arch, Debian/Ubuntu or Fedora.

## Step 1 — Pin, fetch models, and build the signed payload

Work from a clone. This step needs internet. It never copies the host OS or `/home/<user>`.

```bash
git clone https://github.com/BuboTheWise/Pithos.git
cd Pithos
tools/pithos-offline-prereqs.sh --mode build
tools/pithos-offline-fetch.sh --budget
tools/pithos-offline-fetch.sh --cache-dir ../pithos-offline-cache --tier bc250
```

`--budget` shows what fits on a 128 GB USB:

| Set | Fits on 128 GB USB? |
|---|---|
| Default BC-250 tier: Melos (ACE-Step 1.5 + separator + Whisper), Opsis TI2V-5B + umt5 + VAE, Opsis Qwen Image keyframes | Yes (~77 GB of model weights, plus ISO and payload) |
| Optional 24 GB+ 14B video tier (`--include-14b-video`) | Not together with keyframes (~140 GB of weights). Use a second stick or omit keyframes. |

The baseline abliterated ~9B LLM stays `pending-pin` until you pin a local GGUF:

```bash
tools/pithos-offline-pin.sh --model baseline_llm_abliterated_9b --file /path/to/model.gguf
```

Pin a CachyOS ISO the same way:

```bash
tools/pithos-offline-pin.sh --iso /path/to/cachyos.iso
```

Refresh companion repo pins to current 40-character commits (never branch names):

```bash
tools/pithos-offline-pin.sh --refresh-repos
```

Wan2GP stays at the commit in Opsis `pins.json`.

Laptop smoke build (models skipped, disposable test key):

```bash
tools/pithos-offline-build.sh --dry-run --skip-models
tools/pithos-offline-build.sh --out-dir ../pithos-offline-smoke/image --skip-models --ephemeral-test-key
tools/pithos-offline-verify.sh --image-dir ../pithos-offline-smoke/image \
  --pubkey ../pithos-offline-smoke/test-keys/pithos-local-community-test-key.pub
```

Full payload with fetched models:

```bash
tools/pithos-offline-build.sh --out-dir ../pithos-offline/image \
  --from-local ../pithos-offline-cache \
  --base-iso /path/to/cachyos.iso --base-iso-sha256 <hex> \
  --sign-key /path/to/pithos-signing
```

Self-replication on an existing Pithos box uses the same commands with `--from-local`.

## Step 2 — Flash and verify the USB (or a disk image)

Laptop / CI test without root or a physical stick:

```bash
tools/pithos-offline-prereqs.sh --mode flash
tools/pithos-usb-flash.sh --dry-run \
  --iso /path/to/cachyos.iso --iso-sha256 <hex> \
  --payload ../pithos-offline/image --pubkey /path/to/pithos-signing.pub \
  --image-file ../pithos-usb.img
tools/pithos-usb-flash.sh \
  --iso /path/to/cachyos.iso --iso-sha256 <hex> \
  --payload ../pithos-offline/image --pubkey /path/to/pithos-signing.pub \
  --image-file ../pithos-usb.img
```

Write a real 128 GB stick (this erases the stick). Identify the USB device with `lsblk`. The flasher refuses the host OS disk and requires `--yes`:

```bash
lsblk -o NAME,SIZE,TYPE,TRAN,MOUNTPOINT
sudo tools/pithos-usb-flash.sh \
  --iso /path/to/cachyos.iso --iso-sha256 <hex> \
  --payload ../pithos-offline/image --pubkey /path/to/pithos-signing.pub \
  --device /dev/sdX --yes
```

The flasher verifies the signed payload **before** writing and again **after** writing. A tampered payload is refused.

Safe laptop bootstrap test (does not touch the host OS, does not assume BC-250 hardware):

```bash
tools/pithos-offline-bootstrap.sh --payload ../pithos-offline/image \
  --pubkey /path/to/pithos-signing.pub \
  --target ../pithos-offline-restore --profile laptop --dry-run
tools/pithos-offline-bootstrap.sh --payload ../pithos-offline/image \
  --pubkey /path/to/pithos-signing.pub \
  --target ../pithos-offline-restore --profile laptop
```

Or: `python3 bin/pithos offline-bootstrap --payload ... --pubkey ... --target ... --profile laptop --dry-run`

## Step 3 — Boot the BC-250 and restore air-gapped

1. Plug the USB into the BC-250 and boot from it (BIOS as in [INSTALL.md](INSTALL.md#step-0-bios)).
2. From the live session, mount `PITHOS-PAYLOAD` and run:

```bash
bash /path/to/PITHOS-PAYLOAD/pithos-offline-bootstrap.sh \
  --payload /path/to/PITHOS-PAYLOAD \
  --pubkey /path/to/trusted.pub \
  --target /var/tmp/pithos-offline-restore \
  --profile bc250
```

3. The bootstrap always runs Step 1 (verify) first. Step 2 restores Git bundles. Step 3 stages Melos and Opsis weights and writes `offline.env` with `HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1` and `HF_DATASETS_OFFLINE=1`.
4. If power is lost, re-run the same command. Completed steps are checkpointed atomically and skipped.
5. Install CachyOS onto the blank SSD with the live installer, then continue with `pithos install` once the OS is on disk. Full `pithos install --offline` OS phases (local pacman repo, Limine, Hermes bundle) remain later M5 work; this pipeline delivers a verified bootable stick layout plus the air-gapped restore entrypoint.

Source the env file before Melos or Opsis:

```bash
. /var/tmp/pithos-offline-restore/offline/offline.env
```

## Remaining spec gaps (honest)

Still not in this pipeline: custom `archiso` live image with `pithos-usb-install`, local pacman repo, Hermes AppImage bundle, N.O.M.A.D. `docker save` archives, wheelhouses, and `pithos install --offline` phases 0–8. Those stay M5 follow-ups. What this guide covers is the laptop-buildable signed payload, model fetch/pin, USB flash/verify, and air-gapped restore.
