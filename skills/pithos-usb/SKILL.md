---
name: pithos-usb
description: >
  Drive the Pithos offline USB installer through `pithos usb` without picking a
  disk or erasing media unless a human has confirmed the device.
summary: Runs pithos usb status first, never auto-selects a USB device, and asks the human before any erase.
version: 0.1.0
author: BuboTheWise <bubo.the.wise@gmail.com>
---

# Pithos USB skill

Humans normally run `pithos usb` (curses TUI) from a Pithos clone. An agent uses the same steps non-interactively.

## Hard rules

1. Run `pithos usb status --json` first. Follow `next_command`.
2. Never pick the USB device yourself. Run `pithos usb devices --json`, show the human the list (model and size), and wait for them to name the device.
3. Never erase, prepare, or flash a disk until the human confirms that exact `--device` path.
4. Destructive steps require both `--device` and `--yes`. Do not invent `--yes`.
5. The signing private key stays off the stick. Use a path the human confirms, for example `/home/<user>/.ssh/pithos-signing`.
6. Downloads go to the stick (`--target-usb` or the mounted `PITHOS-PAYLOAD`). Use `--host-cache` only for CI.

## Commands

```fish
python3 bin/pithos usb status --json
python3 bin/pithos usb check --json
python3 bin/pithos usb devices --json
python3 bin/pithos usb prepare --device /dev/sdX --yes --json
python3 bin/pithos usb budget --json
python3 bin/pithos usb pin --iso <path> --model-file <gguf> --json
python3 bin/pithos usb fetch --json
python3 bin/pithos usb hermes --json
python3 bin/pithos usb wheelhouse --json
python3 bin/pithos usb docker --json
python3 bin/pithos usb build --sign-key /home/<user>/.ssh/pithos-signing --json
python3 bin/pithos usb verify --pubkey /home/<user>/.ssh/pithos-signing.pub --json
```

`--json` output includes `human_command` and `next_command`. Stable exit codes: 0 ok, 1 usage, 2 refused, 3 pending pin, 4 busy.

If a long step is already running, `status` reports `running`. Re-run `status` until it finishes. Do not start a second fetch or build.
