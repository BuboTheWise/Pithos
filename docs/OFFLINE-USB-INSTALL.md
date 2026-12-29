# Offline USB installer (laptop and BC-250)

This is the numbered guide for building, flashing, verifying and booting the 128 GB offline USB installer. The first real runs are expected on a regular Linux laptop. A Pithos box or BC-250 is **not** required to build or test the stick.

Downloads go **straight to the installer USB** (SanDisk 128 GB Ultra Fit). The laptop system disk is not used for models, the base ISO, repo bundles, or the payload.

Spec: [OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md). Hardware: BOM row 43.

## Default flow

Build the stick on an Arch or CachyOS host. Replace `/dev/sdX` with the USB device from `lsblk`. **The wrong device erases that disk.** The prepare and flash steps refuse the host OS disk, and they still require you to name the USB device yourself.

```fish
git clone https://github.com/BuboTheWise/Pithos.git
cd Pithos
python3 bin/pithos usb check
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINT
sudo tools/pithos-usb-prepare.sh --device /dev/sdX --yes
set -l stick (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD)
tools/pithos-offline-pin.sh --target-usb $stick --iso /path/to/cachyos.iso
tools/pithos-offline-pin.sh --target-usb $stick --model baseline_llm_abliterated_9b --file /path/to/model.gguf
tools/pithos-offline-fetch.sh --target-usb $stick --tier bc250
tools/pithos-offline-repo.sh --target-usb $stick
tools/pithos-offline-hermes.sh --target-usb $stick
tools/pithos-offline-wheelhouse.sh --target-usb $stick
tools/pithos-offline-docker.sh --target-usb $stick
tools/pithos-offline-build.sh --target-usb $stick --sign-key /home/<user>/.ssh/pithos-signing
tools/pithos-archiso-build.sh --target-usb $stick
sudo tools/pithos-usb-flash.sh --target-usb $stick --pubkey /home/<user>/.ssh/pithos-signing.pub --yes
tools/pithos-offline-verify.sh --target-usb $stick --pubkey /home/<user>/.ssh/pithos-signing.pub
```

The flash step writes the `pithos-offline` ISO with `dd`, reads it back, and checks SHA-256. Do not run a separate `dd` against the whole stick after the payload is on it.

`pithos usb` opens the same host-side walkthrough. Closing that TUI does not stop a running download or build.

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

## BC-250 hardware test checklist

CI already builds the live ISO and smoke-boots it in QEMU. The items below need the SanDisk stick and a BC-250. Each one is [UNVERIFIED] until a hardware report.

BIOS, before the first boot:

1. UEFI boot is on. Secure Boot is off. IOMMU is off.
2. UMA Frame Buffer Size is 512 MB. See [BC250-GPU-MEMORY](hardware/BC250-GPU-MEMORY.md).
3. The boot order prefers the USB stick.
4. Ethernet is unplugged and Wi-Fi is disabled for the air-gap run.

| Stage | Success looks like |
|---|---|
| USB boot | The stick reaches the live session with no network. |
| Installer TUI | `pithos-usb-install` is on tty1. The disk list shows the internal SSD and hides the USB stick. |
| Verify | A tampered payload stops before any disk change. |
| Install | The typed SSD is partitioned, the offline install finishes, and a power loss resumes from the last completed stage in `.pithos-usb/install.json`. |
| Reboot | The SSD boots. `pithos check` exits 0 or reports only offline skips. |
| Hermes | `hermes --version` works with no network. |

If a stage fails, collect logs onto the stick before rebooting away from the live session:

```fish
sudo pithos-usb-install collect-logs
```

That writes `PITHOS-PAYLOAD/logs/install-<utc>.txt`.

| Symptom | What to check |
|---|---|
| Stick does not boot | UEFI is on, Secure Boot is off, and the flash step finished its SHA-256 readback. |
| Installer does not start | Run `sudo pithos-usb-install` on tty1. |
| Payload verify fails | The public key must match the key that signed the stick. Do not continue. |
| No target disk listed | The SSD must be a non-removable disk. The USB stick is hidden on purpose. |
| Install stops mid-way | Boot the stick again and re-run the installer with the same disk. Completed stages are skipped. |
| SSD does not boot after install | Bootloader setup on the BC-250 is still [UNVERIFIED]. Collect logs and keep the stick. |

## Opsis and Melos on the offline stick

The signed payload bundles the pinned `Opsis` and `Melos` git repositories, the Melos checkpoints, and the Opsis Wan 2.2 TI2V-5B weights when those lock entries are pinned and fetched. The shared Python wheelhouse covers Hermes and the base Pithos Python packages.

Not yet on the stick:

- The Opsis `bc250-16g` ROCm wheelhouse, including PyTorch. Those wheels are large, and BC-250 ROCm rendering is still [UNVERIFIED].
- A separate Melos wheelhouse. Melos is bundled as source and checkpoints only.
- The optional Opsis 14B packs, because they do not fit the BC-250 baseline.

The Opsis and Melos terminal UIs can start from the bundled source only after those missing wheels are installed. Until then, treat offline Opsis and Melos TUI use as excluded.

## Mitos

Mitos has no tagged release and no buildable wheel yet. The installer TUI stays on the Python standard library and curses. It can switch to Mitos later through `tui_backend()`.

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
