# Offline live image

The boot image is an `archiso` profile in `archiso/pithos`. On boot, `pithos-usb-install.service` starts the installer on tty1.

## Build

The live image is built on an Arch or CachyOS host with `mkarchiso`. The work directory and the ISO stay on the stick.

```fish
tools/pithos-archiso-build.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD)
```

`--dry-run` checks the profile and writes nothing.

CI builds the ISO in an Arch Linux container and smoke-boots it in QEMU with UEFI firmware. That job checks that the installer service starts and that `pithos-usb-install --json` prints its status. It does not boot a BC-250.

## Boot installer

```fish
sudo pithos-usb-install
```

Agents use the same steps with `--json`: `status`, `devices`, `verify`, `plan`, `install`, and `collect-logs`. `install` requires `--disk` and `--yes`. The target disk is never chosen automatically. The USB that holds `PITHOS-PAYLOAD` is hidden from the disk list.

`--dry-run` verifies the payload and prints the plan. It does not partition a disk.

If the install fails, run `sudo pithos-usb-install collect-logs` before leaving the live session.

Booting a BC-250 from this image is [UNVERIFIED].
