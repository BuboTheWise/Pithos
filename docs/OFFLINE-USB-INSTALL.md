# Offline USB installer (laptop and BC-250)

This is the numbered guide for building, flashing, verifying and booting the 128 GB offline USB installer. The first real runs are expected on a regular Linux laptop. A Pithos box or BC-250 is **not** required to build or test the stick.

Downloads go **straight to the installer USB** (SanDisk 128 GB Ultra Fit). The laptop system disk is not used for models, the base ISO, repo bundles, or the payload.

Spec: [OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md). Hardware: BOM row 43.

## Default flow

From a clone, in fish:

```fish
git clone https://github.com/BuboTheWise/Pithos.git
cd Pithos
python3 bin/pithos usb
```

`pithos usb` opens a curses walkthrough: check prerequisites, pick a removable disk (system disk hidden), prepare the stick, show the budget, pin the ISO and 9B GGUF, download to the stick, stage the Hermes bundle, wheelhouse, and N.O.M.A.D. images, build and sign in place, verify, then boot the BC-250. Closing the TUI or dropping SSH does not stop a running download or build; relaunch `pithos usb` and it resumes at the first unfinished step.

Build the live ISO on an Arch or CachyOS host after the payload is on the stick:

```fish
tools/pithos-archiso-build.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD)
```

Agents use the same steps non-interactively. Start with `python3 bin/pithos usb status --json`. Never pick the device yourself. See [skills/pithos-usb/SKILL.md](../skills/pithos-usb/SKILL.md).

## Filesystem

`PITHOS-PAYLOAD` is **ext4**. Model files are larger than 4 GiB, so FAT32 cannot hold them. The CachyOS live session mounts ext4 out of the box. The ISO area is a separate partition (`PITHOS-ISO`) sized for the pinned CachyOS ISO plus headroom (8 GiB by default).

## Write speed and time [EST]

SanDisk Ultra Fit USB 3.2 Gen 1 reads up to about 400 MB/s. Sustained writes on this stick are typically **20–40 MB/s**. A default BC-250 fetch of about 77 GB of weights plus the ISO can take **several hours**. Leave the stick plugged in. Partial files stay as `.part` on the stick and resume after unplug or power loss.

## What you need on the laptop

`python3`, `git`, `sha256sum`, `ssh-keygen`, `curl`, `sfdisk`, `mkfs.ext4`, `lsblk`, `findmnt`, `losetup`. Check with:

```fish
python3 bin/pithos usb check
```

## Appendix: manual per-step commands

Use these when you want the shell engine without the TUI. Identify the USB device with `lsblk`. The prepare and flash steps refuse the host OS disk and require `--yes`.

### Step 1 — Prepare the stick

```fish
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINT
sudo tools/pithos-usb-prepare.sh --device /dev/sdX --yes
```

The script prints the `PITHOS-PAYLOAD` mountpoint. Re-running remounts a stick that already holds a partial payload. Pass `--wipe` only when you intend to erase it.

Laptop / CI without a physical stick:

```fish
tools/pithos-usb-prepare.sh --image-file ../pithos-usb.img --image-size-mb 256 --mountpoint ../pithos-usb.mount
```

### Step 2 — Pin and fetch to the stick

```fish
tools/pithos-offline-fetch.sh --budget
tools/pithos-offline-pin.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --iso /path/to/cachyos.iso
tools/pithos-offline-pin.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --model baseline_llm_abliterated_9b --file /path/to/model.gguf
tools/pithos-offline-fetch.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --tier bc250
```

`--budget` shows what fits on a 128 GB USB. The optional 14B video tier does not fit together with keyframes.

CI / dry-run host cache (explicit):

```fish
tools/pithos-offline-fetch.sh --host-cache --cache-dir ../pithos-offline-cache --tier bc250 --skip-repos
```

### Step 3 — Build and sign in place

The private signing key stays off the stick.

```fish
tools/pithos-offline-build.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --sign-key /home/<user>/.ssh/pithos-signing
sudo tools/pithos-usb-flash.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --pubkey /home/<user>/.ssh/pithos-signing.pub --yes
```

The ISO is read from the stick cache, SHA-256 checked, then written into the ISO area.

### Step 4 — Verify

```fish
tools/pithos-offline-verify.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --pubkey /home/<user>/.ssh/pithos-signing.pub
```

Verify reads only from the stick.

### Step 5 — Stage the offline install inputs

```fish
set -l stick (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD)
tools/pithos-offline-repo.sh --target-usb $stick
tools/pithos-offline-hermes.sh --target-usb $stick
tools/pithos-offline-wheelhouse.sh --target-usb $stick
tools/pithos-offline-docker.sh --target-usb $stick
tools/pithos-archiso-build.sh --target-usb $stick
```

The pacman repo, Hermes bundle, wheelhouse, and digest-pinned N.O.M.A.D. archives are written to the stick. The live ISO build needs `mkarchiso`.

### Step 6 — Boot the BC-250 and launch the installer

1. Plug the USB into the BC-250 and boot from it (BIOS as in [INSTALL.md](INSTALL.md#step-0-bios)).
2. The live image starts the installer on tty1. If it does not start, run:

```fish
sudo pithos-usb-install
```

3. The curses screen lists the payload check, the disk list, verify, the plan, and install. Type the target disk yourself. The installer never picks a disk.
4. Agents use `pithos-usb-install status --json` and the other `--json` steps. `install` requires `--disk` and `--yes`.
5. If power is lost, boot again and re-run the installer. Completed steps are checkpointed and skipped.

## Hardware test checklist

These items need the real SanDisk stick and a BC-250. CI covers loop-image prepare, resume, free-space refusal, in-place sign/verify, and the live-image smoke boot when that job is present.

1. Prepare the real 128 GB stick; confirm the laptop system disk is refused.
2. Unplug during a model download; replug; re-run fetch; confirm finished files are not downloaded again.
3. Confirm `df` on the laptop root filesystem does not grow by the model sizes.
4. Build the live ISO and confirm the stick boots on the BC-250 [UNVERIFIED until a hardware report].
5. Confirm `pithos-usb-install` starts on tty1 and lists only the internal SSD [UNVERIFIED on a BC-250].
6. Run the installer with the Ethernet cable unplugged and confirm it refuses a missing or tampered payload before touching the SSD [UNVERIFIED on a BC-250].
7. Finish the install, reboot, and run `pithos check` [UNVERIFIED on a BC-250].
8. Confirm Hermes starts from the stick wheelhouse with no network [UNVERIFIED on a BC-250].

## Still unverified on real hardware

- Booting the BC-250 from the SanDisk stick.
- The live installer partitioning the BC-250 SSD and finishing `pithos install --offline`.
- N.O.M.A.D. `docker load` and Hermes `hermes --version` on that installed system.
- A full air-gapped run with Wi-Fi disabled in firmware.

## Offline install gate

After the OS is on disk, the air-gapped install starts with payload verification:

```fish
sudo python3 bin/pithos install --offline /path/to/PITHOS-PAYLOAD --pubkey /path/to/trusted.pub --dry-run
```

`--offline` verifies the signed payload first, requires the local pacman repo, and skips the online reachability check. A missing signature, bad hash, missing repo, or missing `--pubkey` exits 2 before any system change. Pacman uses only `<mount>/repo`. See [runbooks/offline-pacman-repo.md](runbooks/offline-pacman-repo.md).

## Remaining spec gaps (honest)

The `archiso` profile and `pithos-usb-install` are in [runbooks/offline-archiso.md](runbooks/offline-archiso.md). Building the live ISO needs `mkarchiso` on an Arch or CachyOS host, and booting a BC-250 from it is [UNVERIFIED]. The local pacman repo, the offline install gate, the pinned Hermes source bundle, the stick wheelhouse, and the N.O.M.A.D. `docker save` archives are in place. See [runbooks/offline-hermes-bundle.md](runbooks/offline-hermes-bundle.md), [runbooks/offline-wheelhouse.md](runbooks/offline-wheelhouse.md), and [runbooks/offline-docker-images.md](runbooks/offline-docker-images.md).
