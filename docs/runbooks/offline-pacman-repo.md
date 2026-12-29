# Offline pacman repo

The installer stick carries a local pacman repo so a BC-250 can install packages with no network.

## Build the repo onto the stick

From a clone, after `pithos-usb-prepare.sh`:

```fish
tools/pithos-offline-repo.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD) --dry-run
tools/pithos-offline-repo.sh --target-usb (findmnt -n -o TARGET -S LABEL=PITHOS-PAYLOAD)
```

On a laptop without `pacman`, stage packages that were downloaded elsewhere:

```fish
tools/pithos-offline-repo.sh --target-usb <mount> --from-packages <dir-of-pkg-files>
```

The repo lands in `<mount>/repo`. `SHA256SUMS` covers every package file. Downloads and `TMPDIR` stay on the stick.

## Install from the repo

```fish
sudo python3 bin/pithos install --offline <mount> --pubkey <trusted.pub>
```

The installer verifies the signed payload, checks `repo/SHA256SUMS`, writes `<mount>/.pithos-usb/pacman-offline.conf` with only the `pithos-offline` repo, and refuses `pacman -Syu`. Model pulls become payload imports. A missing repo exits 2 before any system change.

## What CI covers

Loop-image prepare, `--from-packages`, checksum file, and the missing-repo refusal. Downloading real CachyOS packages and installing them on a BC-250 needs hardware.
