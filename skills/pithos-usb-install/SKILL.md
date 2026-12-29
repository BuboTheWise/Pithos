---
name: pithos-usb-install
description: >
  Drive the boot-side Pithos installer without picking or erasing a disk
  unless a human has confirmed the device.
summary: Runs pithos-usb-install status first, never auto-selects the SSD, and asks the human before any erase.
version: 0.1.0
author: BuboTheWise <bubo.the.wise@gmail.com>
---

# Pithos boot installer skill

Humans use the curses screen from `sudo pithos-usb-install`. An agent uses the same steps with `--json`.

## Hard rules

1. Run `pithos-usb-install status --json` first. Follow `next_command`.
2. Never pick the target disk. Run `pithos-usb-install devices --json`, show the human the list, and wait for the device path.
3. Never erase a disk until the human confirms that exact `--disk` path.
4. `install` requires both `--disk` and `--yes`. Do not invent `--yes`.
5. Verification needs `--pubkey`. A missing or bad signature stops before any disk change.

## Commands

```fish
pithos-usb-install status --json
pithos-usb-install devices --json
pithos-usb-install verify --pubkey /path/to/trusted.pub --json
pithos-usb-install plan --disk /dev/nvmeXn1 --json
pithos-usb-install install --disk /dev/nvmeXn1 --yes --pubkey /path/to/trusted.pub --dry-run --json
```
