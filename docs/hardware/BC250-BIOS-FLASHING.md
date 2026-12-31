# BC-250 BIOS Flashing Procedure

Flash a modded or updated BIOS image to the BC-250's 16 MiB SPI chip (BIOS_A1) using the on-board USB flashing path. This page is self-contained: the full keystroke sequence, file layout, verification, and recovery are here.

> **Before you start:** have a SPI programmer (CH347T + SOIC-8 clip) ready as a recovery path. A power failure mid-write bricks the board until it is recovered on the programmer.

## Files (hosted in this repo)

All files are in [`docs/hardware/firmware/`](firmware/). Verify every file against its SHA256 before flashing.

| File | SHA256 | Purpose |
|---|---|---|
| `BC250_3.00_CHIPSETMENU.ROM` | `48fbe5d3…940b5` | **Recommended** — community P3.00 with unlocked Chipset Menu |
| `Robin5.00` | `48fbe5d3…940b5` | Same ROM, root-level name used by `Flash.nsh` |
| `BC250_3.00.ROM` | `07595ca3…9045c` | Stock P3.00 (ASRock) |
| `AfuEfix64.efi` | `1f01ee07…08578f4` | AMI AFU firmware update tool |
| `amdvbflash.efi` | `2465a528…72bd` | AMD vBIOS flash utility |
| `Flash.nsh` | `c24b486c…a49` | EFI Shell script that invokes the flash |
| `EFI/BOOT/` | — | UEFI Shell bootloader |
| `BC250-BIOS-KIT.tar.xz` | `77969368…51259d` | **Single-file USB kit** — extract and copy to a FAT32 USB |

Full hash list: [`firmware/SHA256SUMS`](firmware/SHA256SUMS).

> **Provenance:** files provided for reference. Vendor tools (AMI AFU, AMD amdvbflash) are subject to their respective vendor terms. The modded ROM (`BC250_3.00_CHIPSETMENU.ROM`) is also published at [TuxThePenguin0/bc250-bios](https://gitlab.com/TuxThePenguin0/bc250-bios) and [tipitochen/debiantools_bc250flash](https://github.com/tipitochen/debiantools_bc250flash).

## 1. Prepare the USB

You need a **FAT32** USB drive (≤ 32 GB). Two options:

### Option A: Write the kit archive (recommended)

```bash
# Download the kit from this repo, then:
mkdir usb && tar xJf BC250-BIOS-KIT.tar.xz -C usb
# Copy everything to a FAT32 USB (shown as /dev/sdX1):
sudo mkdir -p /mnt/usb
sudo mount -o loop,offset=1048576 /dev/sdX1 /mnt/usb   # or: sudo mount /dev/sdX1 /mnt/usb
sudo cp -a usb/. /mnt/usb/
sync && sudo umount /mnt/usb
```

### Option B: Copy files individually

Place these in the USB root:

```
/
  AfuEfix64.efi
  amdvbflash.efi
  Flash.nsh
  Robin5.00              ← this is the ROM renamed (strip the .ROM extension)
  EFI/
    BOOT/
      Bootx64.efi
      Shell.efi
      Shellx64.efi
  backup/
    BC250_3.00_CHIPSETMENU.ROM
    BC250_3.00.ROM
```

**Which ROM to flash:** rename `BC250_3.00_CHIPSETMENU.ROM` → `Robin5.00` in the root. If your ROM has a different name, edit `Flash.nsh` to match.

> **Do NOT flash `BC250_3.00.ROM` (stock)** unless you want to restore stock. The stock image hides the chipset/GFX/UMA menus.

## 2. Boot to EFI Shell

1. **Unplug all drives/SSDs** from the board.
2. Insert the USB.
3. Power on. The board drops to the **EFI Shell** (yellow text on black background).

> If you see a UEFI boot menu instead, select the USB entry that says **EFI Shell** or **UEFI: USB**.

## 3. Flash — type these commands

At the `Shell>` prompt, type **exactly** (the space after `blk0:` is required):

```
Shell> blk0: ⎵
```
*(type `blk0:` then a **space** then Enter — this selects the USB drive)*

```
Shell> Flash.nsh
```
*(Enter — this runs the flashing script)*

**Now WAIT.** The AMI Firmware Update Utility runs.

- **Do NOT** touch the keyboard.
- **Do NOT** power off or reset.
- If the screen appears frozen or hangs mid-flash, **wait at least 15 minutes**. Powering off while the SPI is being written will brick the board.
- The system reboots automatically when the flash is complete.

## 4. After the flash

1. **Power off** the board.
2. **Remove the USB**.
3. **Clear CMOS** — remove the CR2032 battery for **at least 60 seconds** (or use the clear jumper), then reinsert. This resets the firmware to defaults so the new settings apply.
4. Boot.

## 5. Set BIOS options

Enter setup with **Del**. Use a **direct DisplayPort** connection (HDMI adapters or TVs may show a black screen in firmware).

| Path | Setting | Value |
|---|---|---|
| Chipset → GFX Configuration | Integrated Graphics Controller | **Forced** |
| Chipset → GFX Configuration | UMA Mode | **UMA_SPECIFIED** |
| Chipset → GFX Configuration | UMA Frame Buffer Size | **512 MB** |
| Advanced | IOMMU | **Disabled** |
| Boot | Boot Mode | **UEFI** |

> **Why 512 MB:** this is the minimum VRAM carve-out for the GPU. The rest of the 16 GB GDDR6 is shared as system RAM and borrowed through GTT as needed. See [BC-250 GPU Memory](BC250-GPU-MEMORY.md) for details.

## 6. Verify

```bash
# Confirm the BIOS version
sudo dmidecode -t bios | grep -i version

# Confirm the GPU is visible with the expected memory
lspci | grep -i vga
cat /proc/meminfo | grep -i mem

# Confirm the GTT ceiling (if using the kernel cmdline from GPU-MEMORY.md)
dmesg | grep -i gtt
```

## 7. No-flash alternative (VRAM split only)

If you don't need the chipset menu unlock and only want to change the VRAM split:

```bash
# Clone and build the utility
git clone https://github.com/fanoush/bc250memcfg.git
cd bc250memcfg && make

# Set the split (writes to extended CMOS, survives reflashes but NOT CMOS clears)
sudo ./bc250memcfg UMA_SIZE 512
sudo reboot
```

## 8. Recovery (brick)

If the board does not post after a failed flash:

1. Solder a SOIC-8 clip to the SPI chip labeled **BIOS_A1** (never SIO1_R).
2. Connect a CH347T USB programmer.
3. **Read** the chip twice and compare the dumps before writing.
4. Write a known-good image.
5. Remove the clip, clear CMOS, boot.

See the [BC-250 recovery guide](https://elektricm.github.io/amd-bc250-docs/recovery/) for the full procedure.

## 9. 8-pin PCIe caution

Before connecting the 8-pin PCIe power connector, **verify pin 2 is 12 V and pin 5 is GND** with a multimeter. Reversed polarity will destroy the board. This is a BC-250-specific wiring quirk (not standard PCIe).

---

*Files provided for reference. Vendor tools (AMI AFU, AMD amdvbflash) are subject to their respective vendor terms. Provenance: [TuxThePenguin0/bc250-bios](https://gitlab.com/TuxThePenguin0/bc250-bios), [tipitochen/debiantools_bc250flash](https://github.com/tipitochen/debiantools_bc250flash), [kenavru/BC-250](https://github.com/kenavru/BC-250).*
