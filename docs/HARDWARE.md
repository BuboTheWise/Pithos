# Hardware: the Pithos clamshell unit

A Pithos box is a **clamshell unit**. A BC-250 in its nyacom FlexATX case (with the Apevia PSU inside) sits at the hinge of a Koah 18×14×7 hard case. A portable monitor is mounted in the lid and a compact keyboard lies on a plate over the base. It **runs with the lid open**, like a laptop, and the lid closes only for transport, with the power off.

Each box is complete on its own. Optional extras: the [Elpis](elpis/README.md) solar power case, and [clustering](ARCHITECTURE.md#6-clustering) several boxes over Ethernet.

The recommended bootloader is **Limine**; **GRUB** is supported. The mode switch only stops the GUI (`graphical.target`) and does not depend on the bootloader. See [INSTALL](INSTALL.md).

Legend: **[UNVERIFIED]** = not yet confirmed on a built unit. **[EST]** = estimate. **PLACEHOLDER** = a sensible spec until the exact part is chosen.

## The board: ASRock/AMD BC-250

| | |
|---|---|
| APU | AMD "Cyan Skillfish": 6 Zen 2 cores, RDNA-class GPU (`gfx1013`), 24 CU stock (40 CU with the optional unlock) |
| Memory | 16 GB GDDR6, shared between CPU and GPU (512 MB UMA carve-out; the GPU uses the rest through GTT, see [BC250-GPU-MEMORY](hardware/BC250-GPU-MEMORY.md)) |
| Storage | One M.2 NVMe slot (PCIe 2.0 x2, so any cheap NVMe works) |
| Power | One PCIe 8-pin 12 V input |
| Outputs | DisplayPort, gigabit Ethernet, USB |

Full reference: [BC250-HARDWARE-REFERENCE](hardware/BC250-HARDWARE-REFERENCE.md). Community docs: [BC-250 docs](https://elektricm.github.io/amd-bc250-docs/), [mothenjoyer69/bc250-documentation](https://github.com/mothenjoyer69/bc250-documentation), [akandr/bc250 (LLM benchmarks)](https://github.com/akandr/bc250).

## Bill of materials (one unit)

Links and prices were checked on **2026-11-30**. Prices move constantly. Rows marked **PLACEHOLDER** are sensible specs, not chosen parts; they'll be replaced with exact parts.

### Core

| # | Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|---|
| 1 | ASRock/AMD **BC-250** board | 1 | Used/surplus market | varies | Stock heatsink. |
| 2 | **nyacom BC-250 Industrial Style Case for FlexATX**, printed kit | 1 | [eBay (seller's printed kit)](https://www.ebay.com/itm/236997099720?var=537406080449); free STLs on [Printables 1737913](https://www.printables.com/model/1737913) | 94.42 | Holds the board and the PSU. Buying the kit supports the designer. STLs are CC BY-NC-SA. |
| 3 | **ARCTIC P12 Pro PST** 120 mm fan (not the LN version) | 1 | [Amazon B0DJDBV48H](https://www.amazon.com/dp/B0DJDBV48H) | 6.49 | The board fan inside the nyacom case. Skip it if your kit came with the fan option. |
| 4 | **Apevia ITX-PFC500W** FlexATX PSU | 1 | [Amazon B0CWN59YCZ](https://www.amazon.com/dp/B0CWN59YCZ) | 49.99 | Fully modular, 12 V ~33 A. Has headroom for the 40-CU unlock. Mounts inside the nyacom case. |
| 5 | **Koah Weatherproof Hard Case 18×14×7 in** | 1 | [Amazon B08P52GLJQ](https://www.amazon.com/dp/B08P52GLJQ) | 54.99 | The clamshell. Polypropylene, pressure valve, pick-and-pluck foam. (B0C5Y35HVK is the same case under another listing.) |
| 6 | NVMe SSD, M.2 2280, 1 TB | 1 | **PLACEHOLDER**, any brand | ~60 [EST] | OS and models. The slot is PCIe 2.0 x2, so a fast drive buys nothing. |
| 7 | Content disk, 2 TB+ SSD | 1 | **PLACEHOLDER**, any brand | ~100 [EST] | N.O.M.A.D. library, mounted at `/opt/project-nomad/storage`. USB 3 external or internal, whichever fits the layout. |

### Display, input and mounting

| # | Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|---|
| 8 | **ARZOPA A1M 17.3"** 1080p portable monitor | 1 | [Amazon B0H8FCP8YT](https://www.amazon.com/dp/B0H8FCP8YT) | 109.99 | Mounted in the lid. Matte panel. Two full-function USB-C ports and a mini-HDMI input. About 8 W; needs at least 5 V 2.4 A. **[UNVERIFIED]** until tested on a built unit. |
| 9 | **Logitech MX Keys Mini** keyboard | 1 | [Amazon B098JCTY32](https://www.amazon.com/dp/B098JCTY32) (Pale Gray; any color) | 75.99 | Bluetooth or USB-C wired. Its rear riser drops through a slot in the lip plate so it lies flat. |
| 10 | Mouse | 1 | Any small Bluetooth mouse (the reference kit uses a Logitech Pebble) | — | |
| 11 | Self-adhesive N52 neodymium disc magnets, 12×2 mm (50-pack) | 1 | [Amazon B0G56BRJ83](https://www.amazon.com/dp/B0G56BRJ83) | 24.99 | Holds the monitor in the lid: about four discs at the corners, inboard of the kickstand strip and clear of the speaker grille. |
| 12 | **3M VHB 5952** tape, 1/2 in × 15 ft | 1 | [Amazon B01BT0A6MG](https://www.amazon.com/dp/B01BT0A6MG) | 12.54 | Only where something bonds to the polypropylene case. |
| 13 | **3M Primer 94** pens (10-pack) | 1 | [Amazon B005LDKZ2Y](https://www.amazon.com/dp/B005LDKZ2Y) | 21.63 | Polypropylene needs primer for VHB to hold. |
| 14 | Monitor screen protection | 1 | **PLACEHOLDER**: a removable filter or framed acrylic sheet | TBD | **Nothing may stick to the LCD.** The lid closes on the screen. |

### Bezels, ports and cables

The nyacom case sits between two printed side bezels that center it in the Koah. The bezels carry **keystone openings**, so every external port is a native connector on a short keystone pigtail. Power goes on the right bezel; USB, video and Ethernet on the left. A printed plate around the case lip covers the base and has cutouts for the board, the keystones and the keyboard.

The lid monitor is cabled on its own. The A1M (**[UNVERIFIED]** until tested) has two full-function USB-C ports and a mini-HDMI input, draws about 8 W, and needs at least 5 V 2.4 A. The BC-250's only video output is DisplayPort, so video needs an active DP-to-HDMI (mini-HDMI) adapter or cable. Power comes from the PSU's SATA lead, not from that video cable.

| # | Part | Qty | Spec | Notes |
|---|---|---|---|---|
| 15 | Printed left and right side bezels | 1 set | PETG or ASA (PLA softens in a hot car) | Design files TBD. |
| 16 | Printed or cut lip plate | 1 | Parametric OpenSCAD design: [hardware/lip-plate](../hardware/lip-plate/README.md) (fit-test v0.2, 17.25 x 11.625 x 0.125 in; ESTIMATE dimensions until measured) | Cutouts for the BC-250, keystones and keyboard riser. |
| 17 | Power inlet keystone / panel inlet, IEC **C14**, fused | 1 | **PLACEHOLDER**: C14 keystone or snap-in inlet with a 5×20 mm **6.3 A slow-blow** fuse, plus a short C13 lead to the PSU | Right bezel. The only power entry. Earth must stay bonded. |
| 18 | Ethernet keystone pigtail | 1 | **PLACEHOLDER**: Cat6 RJ45 keystone coupler + 0.3 m patch. Alternative: Maixbomr 90-degree Cat6 panel-mount cable, 30 cm, 2-pack ([Amazon B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7)) | Left bezel. The lip plate defaults to a keystone (`eth_style`). |
| 19 | USB 3.0 keystone pigtails | 2 | **PLACEHOLDER**: USB-A 3.0 female keystone to male, ~0.3 m. Plus **2 x USB 2.0**: StarTech USBPNLAFAM1 1 ft panel-mount A-female to A-male ([Amazon B002M8RVKA](https://www.amazon.com/dp/B002M8RVKA)) | Left bezel. Keyboard dongle, content disk, flash drives. The two USB 2.0 panel ports are on the lip plate. |
| 20 | DisplayPort panel-mount cable | 1 | **MysRuida** 1 ft DP 1.4 panel-mount extension cable ([Amazon B0GSQWRLDD](https://www.amazon.com/dp/B0GSQWRLDD)), plus a short cable from the board's DP | Left bezel, for an external monitor. |
| 21 | Active DisplayPort to mini-HDMI adapter or cable | 1 | Active DP-to-HDMI, mini-HDMI plug, about 0.5 m, slack through the hinge | The BC-250's only video output is DisplayPort, and the A1M's video input is mini-HDMI, so the adapter has to be active. Sleeve it through the hinge. **[UNVERIFIED]** with the A1M. |
| 22 | **CRJ** SATA-power-to-USB adapter, plus a USB-A to USB-C cable | 1 | [Amazon B0DVS5HNG9](https://www.amazon.com/dp/B0DVS5HNG9) on the PSU's SATA lead; USB-A to USB-C into the monitor | Feeds the A1M's power port (at least 5 V 2.4 A). This lead powers the monitor only. Do not power the board from a SATA or Molex adapter. **[UNVERIFIED]** until the A1M is tested. |
| 23 | **CRJ** 24-inch SATA power extension (optional) | 1 | [Amazon B0711M91D4](https://www.amazon.com/dp/B0711M91D4) | Use if the PSU's SATA lead does not reach the monitor adapter. |
| 24 | Thermal pads for the back-side GDDR6 | 1 | **PLACEHOLDER**: 1-2 mm pads | The board has **no VRAM or VRM sensors**. |

### Known cost

Rows 2-5 and 8-13 come to about **US $451**. Add the BC-250, the two drives (~$160 [EST]), the placeholder pigtails and cables (~$40-60 [EST]) and filament.

## Layout

```
          lid (open ~100-120°)
  ┌──────────────────────────────────┐
  │   ARZOPA A1M 17.3" (magnets)     │
  └──────────────────────────────────┘
  ════════════ hinge ═════════════════
  ┌──────────────────────────────────┐
  │ [L bezel] nyacom case [R bezel]  │  BC-250 + Apevia PSU at the hinge
  │  RJ45 USB DP       fan    C14    │  keystone ports on the bezels
  │──────────────────────────────────│
  │   lip plate + MX Keys Mini       │
  │   cable storage under the plate  │
  └──────────────────────────────────┘
```

- **Airflow.** The nyacom case's fan pulls air through the stock heatsink. With the lid open, the case's air exchanges freely with the room. Keep the fan intake and exhaust clear of the lid, the foam and the cable storage.
- **Lid-closed means off.** Never run it closed: 220-370 W of heat has nowhere to go.
- **Cable storage.** Spare cables, adapters and small tools ride under the plate. Add foam dividers so nothing rattles into the fan.
- **Monitor storage.** The lid closes onto the screen. Pad the lid and protect the screen without anything sticking to it (row 14).

## Power

| State | Wall draw | Source |
|---|---|---|
| Idle, governor installed | ~65-85 W **[EST]** | Community reports |
| Sustained LLM inference (stock 24 CU) | ~220-280 W | Community reports, [bc-250.com PSU guide](https://bc-250.com/wiki?article=hardware%2F03-power-supply-guide) |
| Peaks (FurMark/LLM, unlocked) | up to ~370 W | [bc-250.com cooling guide](https://bc-250.com/wiki?article=hardware%2F04-cooling-guide), [BC-250 docs: power](https://elektricm.github.io/amd-bc250-docs/hardware/power/) |

- The box has **one fused C14 inlet and nothing else**: no DC input, no internal battery. Any 120 V AC source works.
- **Off grid:** use the [Elpis](elpis/README.md) solar power case (LiFePO4 battery, Victron Phoenix 12/800 inverter, solar and AC charging), or a power station's **AC outlet**. A Segway Cube's DC outputs (13.6 V, 10 A max) can't run the board ([Cube manual](https://store.segway.com/media/codebaby/product-file-uploads/3085/Segway_Cube_series_user_manual_US_version__1.pdf)).
- Match the duty cycle to the power you have. Server mode with an idle model uses far less than sustained generation.

## Safety

> **PCIe 8-pin polarity can kill the board.** Reversed 12 V/GND wiring destroys it. Check the pinout with a multimeter **before** the first power-on.

- Use **16 AWG minimum** for 12 V wiring. **No SATA or Molex-to-PCIe adapters.**
- **Mains:** the C14 inlet carries 120 V. Insulate terminals, add strain relief, keep earth bonded, use the right slow-blow fuse. If you aren't qualified to wire mains, get help.
- **Heat:** run with the lid **open**. Never block the fan.
- **GDDR6 and VRM on the back of the board** get hot and have no sensors. Check by touch or with an IR thermometer.
- **GPU governor:** never set the minimum voltage below **700 mV**.
- **BIOS flashing:** verify SHA256 first and have an SPI programmer recovery path ([flashing docs](https://elektricm.github.io/amd-bc250-docs/bios/flashing/)).
- **Lithium:** follow the manufacturer's instructions. Don't charge in a closed case or a hot vehicle.

## Clients and other machines

Any device on the LAN can use a box through a browser (N.O.M.A.D.) or the Ollama API. Bigger machines (a laptop, a desktop with a 24 GB GPU) can share the same [model archive](MODELS.md#the-archive).
