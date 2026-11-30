# Hardware: the Pithos clamshell cyberdeck

Each Pithos box is a **clamshell cyberdeck**: the BC-250, PSU, and cooler stack installed in a Koah weatherproof case (open for operation), with a portable monitor mounted inside the lid. No closed-case venting holes — the lid lifts up like a laptop when you're running, stays closed for transport.

Boxes are **identical and standalone**. Each one is a complete library and assistant on its own. Put several on a gigabit switch and they can share load as a [cluster](ARCHITECTURE.md#6-clustering).

Legend: **[UNVERIFIED]** = not yet confirmed on a built unit. **[EST]** = estimate. **TBD** = placeholder for a community-confirmed value.

## The board: ASRock/AMD BC-250

| | |
|---|---|
| APU | AMD "Cyan Skillfish": 6 Zen 2 cores, RDNA-class GPU (`gfx1013`), 24 CU stock (40 CU with the optional unlock) |
| Memory | 16 GB GDDR6, shared between CPU and GPU (512 MB UMA carve-out; the GPU uses the rest through 16 GiB GTT) |
| Storage | One M.2 NVMe slot (PCIe 2.0 x2, so any cheap NVMe works) |
| Power | One PCIe 8-pin 12 V input |
| Outputs | DisplayPort, gigabit Ethernet, USB |

References: [BC-250 community docs](https://elektricm.github.io/amd-bc250-docs/), [specifications](https://elektricm.github.io/amd-bc250-docs/hardware/specifications/), [mothenjoyer69/bc250-documentation](https://github.com/mothenjoyer69/bc250-documentation), [akandr/bc250 (LLM benchmarks)](https://github.com/akandr/bc250).

## Bill of materials (reference build)

Prices are owner snapshots from late October 2026 and change constantly. Some retailer pages block automated link checks, so they're named here without links. Search by name or part number.

| # | Part | Notes | Price (USD) |
|---|---|---|---|
| 1 | ASRock/AMD BC-250 board | Used/surplus market | TBD |
| 2 | Apevia ITX-PFC500W FlexATX PSU | 12 V ~33 A. Has headroom for the 40-CU unlock. | ~49.99 |
| 3 | Koah Weatherproof Hard Case 18×14×7 in (Amazon [B0C5Y35HVK](https://www.amazon.com/dp/B0C5Y35HVK)) | Polypropylene, weatherproof with pressure valve, customizable foam. Interior TBD — measure and cut foam to fit BC-250 + PSU + cooler stack. Replaceable if damaged in field. | ~54.99 |
| 4 | Fused IEC **C14** panel inlet | The **only** power entry. 5×20 mm **6.3 A slow-blow** fuse. Earth bonded to PE. | TBD |
| 5 | 120 mm high-static-pressure fan (Noctua NF-A12x25 or equivalent) | Single large fan for intake, with filter pad. Mounted on the lower case lip or interior wall to blow across the board. | TBD |
| 6 | NVMe SSD, 1 TB | OS and models | TBD |
| 7 | Content disk (2 TB+ HDD or SSD) | N.O.M.A.D. library, mounted at `/opt/project-nomad/storage` | TBD |
| 8 | RJ45 bulkhead mount + USB pass-through cable for lid-side panel | Lip-mounted RJ45 bulkhead with protective cap; short cable to the lip for the user panel. No internal case drilling needed. | TBD |
| 9 | Thermal pads/plate for the GDDR6 on the back of the board | The board has **no VRAM/VRM sensors**. Ensure good contact between thermal pad and cooler plate or interior wall. | TBD |
| | **Complete box target** | | **~520-570 [EST]** |

### Shared kit (one per group, not per box)

| Part | Purpose |
|---|---|
| Portable monitor for clamshell lid (e.g. 13-15" DP/USB-C screen) | Mounted inside the case lid; see "Clamshell Deployment" below |
| NETGEAR Plus (smart managed) gigabit switch, 5- or 8-port | Connects Pithos units for clustering, plus a laptop client |
| Short Cat6 patch cables | One per box |
| Inverter: **Victron Phoenix 12/800** (120 V, pure sine) | Runs a box from any 12 V battery or vehicle. Stored in the kit. **[UNVERIFIED]: check the continuous rating against the peaks below.** |
| Power station: e.g. **Segway Cube** plus **200-400 W** of portable solar | Off-grid power through the station's **AC outlet** |

## Power

| State | Wall draw | Source |
|---|---|---|
| Idle, governor installed | ~65-85 W **[EST]** | Community reports |
| Sustained LLM inference (stock 24 CU) | ~220-280 W | Community reports, [bc-250.com PSU guide](https://bc-250.com/wiki?article=hardware%2F03-power-supply-guide) |
| Peaks (FurMark/LLM, unlocked) | up to ~370 W | [bc-250.com cooling guide](https://bc-250.com/wiki?article=hardware%2F04-cooling-guide), [BC-250 docs: power](https://elektricm.github.io/amd-bc250-docs/hardware/power/) |

**Off-grid notes**

- The box has **no DC input and no internal battery**, by design. A DC/Powerpole input was considered and rejected to keep one simple, fused entry point. Every source has to deliver 120 V AC into the C14.
- **Segway Cube:** use its **AC outlet**. Its DC outputs (13.6 V, 10 A max on a single port) can't run the board ([Cube manual](https://store.segway.com/media/codebaby/product-file-uploads/3085/Segway_Cube_series_user_manual_US_version__1.pdf)). Its Anderson port is an *input*.
- **Solar budget [EST]:** at ~250 W average under load and ~75 W idle, a 1 kWh station gives roughly 3-4 hours of heavy use, or a day or more of mostly-idle library use. 200-400 W of panels can roughly keep up with light use in good sun. Measure your own numbers and add them to the docs.
- Fit the duty cycle to the power you have. Server mode with the model unloaded, or desktop mode with a small model, uses far less energy than sustained generation.

## Safety

> **PCIe 8-pin polarity can kill the board.** The BC-250's 12 V input is a PCIe 8-pin connector fed from the PSU. Reversed 12 V/GND wiring will destroy it. Check pinout and polarity with a multimeter **before** the first power-on.

- Use **16 AWG minimum** for 12 V wiring. **No SATA or Molex-to-PCIe adapters.**
- **Mains:** the C14 inlet carries 120 V into the case. Insulate the terminals (heat shrink or boots), add strain relief, bond earth, use the correct slow-blow fuse, and fit a printed finger guard over any exposed mains terminals. If you aren't qualified to wire mains, get help.
- **Heat:** 220-370 W has to leave the system while running. Run with the lid **open** (clamshell deployment); the single 120 mm fan provides adequate airflow across the board for sustained operation. The case stays closed only during transport, when the board is powered off. Never block the fan intake/exhaust while running.
- **GDDR6 and VRM on the back side** get hot and have no sensors. Use pads plus a plate or airflow against the interior wall.
- **GPU governor:** never set the minimum voltage below **700 mV**.
- **BIOS flashing:** verify SHA256 first and have a SPI programmer recovery path ([flashing docs](https://elektricm.github.io/amd-bc250-docs/bios/flashing/)).
- **Lithium power stations:** follow the manufacturer's instructions. Don't charge inside a closed case or in a hot vehicle.

## Clamshell Deployment

### Layout overview

The case runs open with the lid flipped back like a laptop. This is the operational mode; port access, fan intake/exhaust, and heat dissipation all require airflow around the board. When transporting, close the lid to protect everything inside from dust, rain, and impact.

```
┌─────────────────────────────────┐
│  Lid (open at ~90-120°)        │
│  ┌───────────────────────────┐  │
│  │   Portable monitor        │  │    ← lid-mounted display
│  │   attached via DP/USB-C   │  │
│  └───────────────────────────┘  │
│                                  │
│  Hinges                         │
│                                  │
│  ┌─────────────────────────────┐│
│  │ Lower case lip / rim        ││    ← port panel area
│  │ RJ45 bulkhead + USB pass-   ││       through on the lip edge
│  │ user panel (with caps)      ││
│  └─────────────────────────────┘│
│                                  │
│  Interior:                       │
│  ├── BC-250 board (mounted)     │    ← main logic stack, powered off during transport
│  ├── Apevia PSU                 │
│  ├── 120 mm fan (intake/exhaust)│
│  └── Cable vault under keyboard│       ← bay used for sealed cable storage
└─────────────────────────────────┘
```

### Case dimensions and foam cutout

The Koah 18×14×7 case is a rigid polypropylene enclosure with customizable "pick-and-pluck" foam. Measure the assembled BC-250 + PSU + cooler stack, cut the foam to hold each item snugly, and verify cable routing for:
- C14 inlet wiring (mains 120 V to C14)
- PCIe 8-pin power from Apevia PSU to BC-250
- Fan cables (power + PWM control if applicable)
- RJ45 bulkhead to lip-mounted panel
- USB pass-through to the lip/user panel

### Board mounting and cooling

The BC-250 board sits on a stand-off plate (or 3D-printed tray) at least 30 mm above the case floor, with thermal pad contact against the interior wall for the GDDR6 back side. The single 120 mm fan draws air through the intake vent and across the cooler stack, exhausting out the open lid gap — **no internal holes needed in the case walls**.

**Port cutouts on the lip:** RJ45 bulkhead mount on the lower rim or edge of the lower case half. A short USB cable (or ribbon) runs from the BC-250's USB header to a lip-mounted USB connector. Both have protective caps when the case is closed for transport.

**No internal drilling or venting holes.** The clamshell form factor eliminates the need for any sealed-panel ventilation — the lid stays open during operation and the interior air exchange is unimpeded. When closed, the board is powered off and no heat is generated.

### Lid-mounted monitor

The portable monitor (13-15" class) attaches to the inside of the case lid. Recommended options:

- **Dell D1320H** or similar 13" DP/USB-C display — slim, light, mounts easily with double-sided tape or Velcro
- **ARZOPA Z1RC 16" 2.5K portable monitor** @url:`https://a.co/d/03AdGeHb` — 2560×1600 IPS, USB-C+HDMI, lightweight (356×238×9.3 mm / 1.79 lb)
- Any mini-DisplayPort / USB-C to DisplayPort portable screen with a flexible or fixed cable

**Cable management:** Route the display cable through one of the hinge gaps or along the interior wall (secure with adhesive clips), then terminate into the BC-250's DP header. Keep enough slack for repeated open/close cycles. Use a protective sleeve where the cable passes near hinge edges to prevent abrasion.

**When closed for transport:** The monitor must either fold flat against the lid surface or be detached entirely. If folded, ensure the screen and case lid have padding to prevent pressure damage. Test-fit this before finalizing the mount.

### Input devices

- **Logitech MX Keys Mini** (Bluetooth) @url:`https://a.co/d/02fulIF6` — USB-C rechargeable, compact 284×132×21 mm footprint, pairs with 3 devices simultaneously, smart illumination. Replaces the prior NexDock keyboard option.
- **ARZOPA Z1RC 16"** portable monitor @url:`https://a.co/d/03AdGeHb` — connects to BC-250 via USB-C DP alt mode (or HDMI with adapter). 2560×1600 IPS, matte surface, 1.79 lb for easy lid mounting.

### Keyboard bay (user panel)

The front lip of the lower case half serves as a user-access panel when the case is open:
- **RJ45 port** with protective cap (bulkhead-mounted on the lip edge)
- **USB connector** for peripherals / charging (pass-through cable from BC-250 USB header)
- Optional: power button indicator LED, status LEDs

When the lid closes, these ports are recessed into the lip channel and protected by their caps — no exposed connectors to snag.

### Cable vault

The former keyboard bay area is now a sealed cable storage compartment. It holds:
- Spare USB cables
- RJ45 patch cables
- Display adapter (DP-to-HDMI, USB-C-to-DP)
- Small tools (screwdrivers, wire strippers)
- Optional: Xbox Series controller (bay about 160 × 110 × 65 mm fits here)

The compartment is fully sealed when the case latches, protecting contents from dust and moisture in transit. Add foam dividers as needed for snug fits.

## Clients and other tiers

Pithos boxes serve any device on the LAN through a browser (N.O.M.A.D.) or the Ollama API. Bigger machines can join as tiers that share the same [model archive](MODELS.md):

- **Laptop (e.g. Framework):** a client, or a mid-tier with its own models.
- **Desktop with RTX 3090 (24 GB):** a high tier for larger or higher-quality quantizations.
