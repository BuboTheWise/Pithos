# Hardware: the Pithos clamshell unit

A Pithos box is a **clamshell unit**. A BC-250 in [nyacom](https://github.com/nyacom)'s FlexATX case (with the Apevia PSU inside; [backup copy](../third_party/nyacom-bc250-case/)) sits at the hinge of a Koah 18×14×7 hard case. A portable monitor is mounted in the lid and a compact keyboard lies on a plate over the base. It **runs with the lid open**, like a laptop, and the lid closes only for transport, with the power off.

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
| 2 | **[nyacom](https://github.com/nyacom)'s BC-250 Industrial Style Case for FlexATX**, printed kit | 1 | **Buy first:** [official printed kit on eBay](https://www.ebay.com/itm/236997099720?var=537406080449). Canonical STLs: [Printables 1737913](https://www.printables.com/model/1737913). Unmodified backup: [third_party/nyacom-bc250-case](../third_party/nyacom-bc250-case/). | 94.42 | Holds the board and the PSU. Designed by nyacom; please buy the official kit to support them. Files are [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode), not Apache-2.0. See [CREDITS](CREDITS.md). |
| 3 | **ARCTIC P12 Pro PST** 120 mm fan (not the LN version) | 1 | [Amazon B0DJDBV48H](https://www.amazon.com/dp/B0DJDBV48H) | 6.49 | The board fan inside [nyacom's case](../third_party/nyacom-bc250-case/). Skip it if your kit came with the fan option. |
| 4 | **Apevia ITX-PFC500W** FlexATX PSU | 1 | [Amazon B0CWN59YCZ](https://www.amazon.com/dp/B0CWN59YCZ) | 49.99 | Fully modular, 12 V ~33 A. Has headroom for the 40-CU unlock. Mounts inside [nyacom's case](../third_party/nyacom-bc250-case/). |
| 5 | **Koah Weatherproof Hard Case 18×14×7 in** | 1 | [Amazon B08P52GLJQ](https://www.amazon.com/dp/B08P52GLJQ) | 54.99 | The clamshell. Polypropylene, pressure valve, pick-and-pluck foam. (B0C5Y35HVK is the same case under another listing.) |
| 6 | NVMe SSD, M.2 2280, 1 TB | 1 | **PLACEHOLDER**, any brand | ~60 [EST] | OS and models. The slot is PCIe 2.0 x2, so a fast drive buys nothing. |
| 7 | Content disk, 2 TB+ SSD | 1 | **PLACEHOLDER**, any brand | ~100 [EST] | N.O.M.A.D. library, mounted at `/opt/project-nomad/storage`. USB 3 external or internal, whichever fits the layout. |

### nyacom case assembly hardware

This is [nyacom](https://github.com/nyacom)'s required-items list for the [BC-250 Industrial Style Case for FlexATX](https://www.printables.com/model/1737913) (Printables model 1737913). That page is the source of truth. The quantities are the ones nyacom lists. Please [buy the official printed kit on eBay](https://www.ebay.com/itm/236997099720?var=537406080449) when you can; that supports nyacom and the next revision of the case. Buyers of the printed kit should check what the kit includes before ordering these parts again.

The 120 mm fan and the FlexATX PSU are already in the core table (rows 3 and 4). They are pointed at from here and not listed a second time. Where nyacom named a screw or nut and did not give a link, the link is a pack whose page was opened on **2026-12-05** and matched the size. A price is filled in only when that page showed a US dollar figure. These rows are not part of the known-cost total further down.

#### Self-print hardware order (replaces a pre-bundled hardware kit)

This short list is for a case printed from nyacom's STLs, when the fan and the PSU are already on the core list (rows 3 and 4). It is only the small hardware. The printed kit on eBay is still the way to support nyacom; this list does not stand in for that kit. Detail for each part is in the groups below.

| Qty | Item | Link | Note |
|---|---|---|---|
| 17 | M3 × 8 mm zinc-plated self-tapping screws | [Amazon B0BPM8J5F5](https://www.amazon.com/dp/B0BPM8J5F5) | Assortment. Includes 120 of the M3 × 8 mm size. nyacom notes zinc drives more easily than stainless. |
| 12 | 8 × 2 mm neodymium magnets | [Amazon B0CDH2HCV9](https://www.amazon.com/dp/B0CDH2HCV9) | TRYMAG 80-pack. |
| 2 + 2 | M3 × 18 mm screws and M3 nuts, optional drive mount | [Amazon B0C8HV5C3N](https://www.amazon.com/dp/B0C8HV5C3N) | M3 machine-screw kit. Also covers short M3 screws for an SSD. |
| optional | #6-32 UNC screws for the PSU, the BC-250 and a 3.5 in drive | [Amazon B074886TZR](https://www.amazon.com/dp/B074886TZR) | |
| 4 | #6 self-tapping fan screws, if the fan did not include them | [Amazon B0756PLRKF](https://www.amazon.com/dp/B0756PLRKF) | Optional. |

#### Body

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| M3 × 8 mm self-tapping screws | 17 | [Amazon B0BPM8J5F5](https://www.amazon.com/dp/B0BPM8J5F5) | 7.99 | Substitute. nyacom did not link a screw, and notes that a zinc-coated screw is probably easier to drive than stainless. This YOUYIDUN assortment is zinc-plated carbon steel, Phillips, self-tapping, and the page counts **120** of the M3 × 8 mm size. An exact M3 × 8 mm zinc-plated pack also loaded, [uxcell B01FLGT24M](https://www.amazon.com/dp/B01FLGT24M) (100 pcs, Phillips, round head, zinc-plated carbon steel), but it had no featured offer and no dollar price. |
| 120 × 120 × 25 mm 12 V PWM fan, high static pressure | 1 | Core row 3 | | Not a new row. **ARCTIC P12 Pro PST**, [Amazon B0DJDBV48H](https://www.amazon.com/dp/B0DJDBV48H). nyacom's own link is the P12 Pro PWM, [Amazon B0DJDC74BP](https://www.amazon.com/dp/B0DJDC74BP): 120 mm, 12 V, 4-pin, high static pressure. That page loaded and had no featured offer. Skip a second fan if the printed kit already has one. |
| #6 self-tapping screws, fan mounting | 4 | [Amazon B0756PLRKF](https://www.amazon.com/dp/B0756PLRKF) | | Substitute. nyacom did not link these and did not give a length. Bolt Dropper, 100 pcs, **#6 × 3/4 in** (19 mm), Phillips pan head, self-tapping, 410 stainless. The fetch showed GBP 7.99, not a dollar price. One field on the page says "UNC", which does not match the title, so confirm the thread before driving them into the printed fan posts. |
| 8 × 2 mm neodymium magnets | 12 | [Amazon B0CDH2HCV9](https://www.amazon.com/dp/B0CDH2HCV9) | | nyacom's link. TRYMAG, 80 pcs, 8 × 2 mm neodymium discs. The fetch showed GBP 6.17, not a dollar price. |

#### PSU installation

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| FlexATX PSU | 1 | Core row 4 | | Not a new row. **Apevia ITX-PFC500W**, [Amazon B0CWN59YCZ](https://www.amazon.com/dp/B0CWN59YCZ), the supply nyacom designed the case around. Same ASIN as nyacom's link. |
| #6-32 UNC screws | 3 | [Amazon B074886TZR](https://www.amazon.com/dp/B074886TZR) | | Substitute. nyacom did not link a screw and did not give a length. Honbay, 100 pcs, **#6-32 UNC**, black zinc carbon steel, 6 mm of thread (9 mm overall). The same pack covers the BC-250 screw and the optional 3.5 in HDD screws below. The fetch showed GBP 5.40, not a dollar price. |

#### Power button

nyacom gives two ways to switch the PSU.

**Option 1.** Use the FlexATX supply as a plain 12 V source. Set the BC-250 to auto power-on. Then either a 12 mm latched push button or the easy-switch cable shorts PS_ON to ground while the switch is closed, and the supply turns on. Unplug the PSU before wiring that pair. nyacom also mentions a small DPDT switch for a custom button; that link is below.

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| 12 mm latched push button | 1 | [Amazon B0C2GHK948](https://www.amazon.com/dp/B0C2GHK948) | 13.99 | nyacom's link. DMWD, 12 mm hole, latching, 1NO, sold as a 5-pack. nyacom's count is one button. This is not the 16 mm lip-plate button in row 28. |
| Easy-switch cable, ATX 24-pin | 1 | [Amazon B07LGRFMDP](https://www.amazon.com/dp/B07LGRFMDP) | | nyacom's link, the other half of option 1. COMeap 24-pin ATX on/off jumper, about 21.5 in, with a red indicator. The page loaded and had no featured offer. |
| 8.6 × 8.6 mm DPDT latching switch | | [Amazon B0DYNZSWXG](https://www.amazon.com/dp/B0DYNZSWXG) | | nyacom's unlabeled link, for a custom button in place of the 12 mm switch. The page is an **8.5 × 8.5 mm** 6-pin latching DPDT, and it was unavailable when checked. No same-size substitute was found, and no price was shown. nyacom did not give a count. |

**Option 2.** nyacom's [pika-pcu](https://github.com/nyacom/pika-pcu) board, marked there as a work in progress: a small wake-on-LAN module for switching BC-250 power. It is not a finished part on a store shelf. Follow that repo, and send improvements to nyacom first.

#### BC-250 mounting

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| #6-32 UNC mounting screw | 1 | [Amazon B074886TZR](https://www.amazon.com/dp/B074886TZR) | | nyacom's count is one screw. Same substitute pack as the PSU screws above. Length was not specified. |

#### Optional HDD mount

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| HDD screws: #6-32 UNC, or M3 for an SSD | 4, or 4 | #6-32: [Amazon B074886TZR](https://www.amazon.com/dp/B074886TZR). M3: [Amazon B0C8HV5C3N](https://www.amazon.com/dp/B0C8HV5C3N) | | nyacom: **#6-32 UNC × 4** for a 3.5 in HDD, **or M3 × 4** for SSDs. The M3 length is not given. The M3 link is a machine-screw assortment (not self-tapping) with short M3 lengths and M3 nuts, black oxide. No dollar price on that page. |
| M3 × 18 mm screws and M3 nuts, sliding-mount clamp | 2 screws, 2 nuts | [Amazon B0C8HV5C3N](https://www.amazon.com/dp/B0C8HV5C3N) | | Substitute. The page counts 15 of M3 × 18 mm and 220 M3 nuts. Machine screws, black oxide, not the zinc self-tapping screws used on the body. |
| USB 3.0 SATA adapter with a 12 V power port | | [Amazon B0FRF5M4NY](https://www.amazon.com/dp/B0FRF5M4NY) | 7.99 | nyacom's link. ELFJMZP USB-A 3.0 to SATA, 2.5 in and 3.5 in, with a 12 V DC socket. The captured line on the Printables extract was cut off before a count, so no quantity is copied. |
| 5.5 × 2.1 mm male DC plug | | [Amazon B0FJ5SPRM9](https://www.amazon.com/dp/B0FJ5SPRM9) and [Amazon B0DGQRY5DK](https://www.amazon.com/dp/B0DGQRY5DK) | 5.80 (first link) | nyacom gives two links and no count, for the adapter's 12 V port. The first is a 10-pair 5.5 × 2.1 mm screw-terminal pack, $5.80. The second is a single 18 AWG 5.5 × 2.1 mm pigtail; that page showed GBP 3.54, and one line on it says 5.5 × 2.5 mm, so check the barrel. |

#### Tools

| Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|
| Long-reach #2 Phillips screwdriver, about 30–40 cm | | | | nyacom lists the tool and does not link it or give a count. No substitute listing was added. |
| Quick bar clamp, for pressing the magnets in | | | | nyacom lists the tool and does not link it or give a count. No substitute listing was added. |

### Display, input and mounting

| # | Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|---|
| 8 | **ARZOPA Z1RC 16"** 2.5K (2560×1600, 16:10) portable monitor | 1 | [Amazon B0HF4JQ9ND](https://www.amazon.com/dp/B0HF4JQ9ND) | 149.99 (as seen Dec 3 2026) | Mounted in the lid. Matte IPS panel, 350 nits, 356 × 238 × 9.3 mm. Per the maker's spec sheet: two full-function USB-C ports (video and power), a mini-HDMI 2.0 input, 5-20 V power input, rated 12 W. The maker publishes no minimum current; plan on 5 V 2.4 A (12 W at 5 V). **[UNVERIFIED]** until tested on a built unit. |
| 9 | **Logitech MX Keys Mini for Business** | 1 | [Logitech 920-010594](https://www.logitech.com/en-us/products/keyboards/mx-keys-mini-for-business.920-010594.html) (Graphite). Also [Amazon B09F94HTFY](https://www.amazon.com/dp/B09F94HTFY), the same part number; that fetch showed no dollar price. | 109.99 | Same keyboard as the MX Keys Mini. The Business box includes a Logi Bolt USB-A receiver. USB-C is charge-only, so there is no wired pre-boot path. The receiver is what types before the OS loads: the LUKS disk-unlock prompt, BIOS/UEFI setup, boot menus, and GRUB, where Bluetooth is not available. 295.99 × 131.95 × 20.97 mm. The rear riser drops through the lip-plate slot so it lies flat; it is stored standing on its long edge (row 16). Alternate: standard MX Keys Mini, [Amazon B098JCTY32](https://www.amazon.com/dp/B098JCTY32), $75.99. It is [Logi Bolt-compatible](https://support.logi.com/hc/en-us/articles/4409094334231-Specification-MX-Keys-Mini) but the box does not include a receiver, so pre-boot typing needs row 32. The Logitech US page showed $109.99 and was temporarily sold out when checked (2026-12-06). |
| 10 | **Logitech M350s Pebble 2** Bluetooth wireless mouse, black (model 910-007168) | 1 | [Amazon B0BT4GFFGR](https://www.amazon.com/dp/B0BT4GFFGR) | 24.99 (as seen Dec 3 2026, sold and shipped by Amazon, in stock) | Slim, quiet clicks (Silent Touch), Easy-Switch between 3 Bluetooth devices. Uses **1 AA battery** (included, not rechargeable). Bluetooth only: used with the keyboard. The mouse is not needed at the LUKS prompt. |
| 11 | **AplysiaTech** 1 in N52 neodymium disc magnets (16-pack) | 1 | [Amazon B0DWS3Z1MQ](https://www.amazon.com/dp/B0DWS3Z1MQ) | 25.19 | Used on the case and the monitor lid. Test polarity before sticking any disc down. |
| 12 | **3M VHB 5952** tape, 1/2 in × 15 ft | 1 | [Amazon B01BT0A6MG](https://www.amazon.com/dp/B01BT0A6MG) | 12.54 | Only where something bonds to the polypropylene case. |
| 13 | **3M Primer 94** pens (10-pack) | 1 | [Amazon B005LDKZ2Y](https://www.amazon.com/dp/B005LDKZ2Y) | 21.63 | Polypropylene needs primer for VHB to hold. |
| 14 | Monitor screen protection | 1 | **PLACEHOLDER**: a removable filter or framed acrylic sheet | TBD | **Nothing may stick to the LCD.** The lid closes on the screen. |

### Bezels, ports and cables

Print files follow [hardware/PRINTING-STANDARD.md](../hardware/PRINTING-STANDARD.md). Start with the 180 mm set in [hardware/PRINT-GUIDE.md](../hardware/PRINT-GUIDE.md). A bigger bed is optional.

[nyacom](https://github.com/nyacom)'s [case](../third_party/nyacom-bc250-case/) sits between two printed side bezels that center it in the Koah. The lip plate has an open notch for the case, the left-hand ports and the latching power button sit in the left strip, and the AC power comes in through a panel-mount C14 inlet in the right strip. Two exhaust fans sit in the right strip.

The lid monitor is cabled on its own. Per the maker's spec sheet, the Z1RC (**[UNVERIFIED]** until tested) has two full-function USB-C ports (video and power), a mini-HDMI 2.0 input and a 5-20 V power input, and is rated 12 W. The maker publishes no minimum current, so plan on 5 V 2.4 A (12 W at 5 V). The BC-250's only video output is DisplayPort, so video needs an active DP-to-HDMI (mini-HDMI) adapter or cable. Power comes from the PSU's SATA lead, not from that video cable.

| # | Part | Qty | Spec | Notes |
|---|---|---|---|---|
| 15 | Printed left and right side bezels | 1 set | PETG or ASA (PLA softens in a hot car) | Design files TBD. |
| 16 | Printed or cut lip plate | 1 | Parametric OpenSCAD design: [hardware/lip-plate](../hardware/lip-plate/README.md) (fit-test v0.13, 17.25 x 11.625 x 0.125 in). Open U-notch for [nyacom's case](../third_party/nyacom-bc250-case/) along the hinge edge, port column and power button in the upper-left strip, an IEC C14 panel-inlet hole (closed, between the two fans), two 40 mm fan openings in the right strip (fan #2 in the upper right corner, clear of the case corner radius). The daisy-chain connector and Y-cable are routed beneath the bezel, so there is no pass-through hole. A 0.5 x 11.75 in slot near the front edge, merged with the storage access hole behind it into one stepped opening, holds the Logitech MX Keys Mini standing on its long edge. The default print is the 180 mm set in `hardware/lip-plate/stl/180mm/` (6 pieces, each at most 170 x 170 mm). Larger-bed sets and the one-piece STL stay available. Dimensions marked ESTIMATE until measured. | Open notch for the BC-250 case, ports, power switch, C14 inlet, two fans, and one stepped keyboard-slot / storage opening. Prints or cuts from 1.5 to 3 mm sheet (see the Fabrication section). Split sets are glued; see row 16a. |
| 16a | **Gorilla Super Glue Gel**, 15 g | 1 | [Amazon B00CJ5EO2E](https://www.amazon.com/dp/B00CJ5EO2E) | Only for split print sets. One tube is plenty. Optional alternative: a 2-part epoxy, for a stronger gap-filling bond. Do not use original foaming Gorilla Glue on these thin joints. |
| 17 | Power inlet keystone / panel inlet, IEC **C14**, fused | 1 | **PLACEHOLDER**: C14 keystone or snap-in inlet with a 5×20 mm **6.3 A slow-blow** fuse, plus a short C13 lead to the PSU | Fuse and earth-bond still required. The current fit-test location is the lip-plate screw-mount inlet (row 31), not a bezel keystone. |
| 18 | Cat6 keystone jack | 1 | **ASIN TBD**: generic Cat6 keystone. Optional alternative: Maixbomr 90-degree Cat6 panel-mount cable, 30 cm, 2-pack, [Amazon B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7), $9.39 | Left column. The lip plate defaults to a keystone (`eth_style`). The 2-pack is only the panel-mount option. |
| 19 | USB 3.0 keystone jack | 2 | Standard keystone body. The listing could not be fetched, so the **ASIN is unverified** **[UNVERIFIED]** | Snap-in jacks on the lip plate. |
| 20 | **MysRuida** DisplayPort panel-mount extension | 1 | 1 ft DP 1.4, [Amazon B0GSQWRLDD](https://www.amazon.com/dp/B0GSQWRLDD), $14.99, plus a short cable from the board's DP | Left column, for an external monitor. |
| 21 | Active DisplayPort to mini-HDMI adapter or cable | 1 | Active DP-to-HDMI, mini-HDMI plug, about 0.5 m, slack through the hinge | The BC-250's only video output is DisplayPort, and the Z1RC's video input is mini-HDMI, so the adapter has to be active. Sleeve it through the hinge. **[UNVERIFIED]** with the Z1RC. |
| 22 | **CRJ** SATA-power-to-USB adapter, plus a USB-A to USB-C cable | 1 | [Amazon B0DVS5HNG9](https://www.amazon.com/dp/B0DVS5HNG9) on the PSU's SATA lead; USB-A to USB-C into the monitor | Feeds the Z1RC's power port (plan on 5 V 2.4 A; the monitor is rated 12 W). This adapter powers the monitor only. The optional travel router (row 34) uses a second, separate CRJ adapter (row 35). Do not power the board from a SATA or Molex adapter. **[UNVERIFIED]** until the Z1RC is tested. |
| 23 | **CRJ** 24-inch SATA power extension (optional) | 1 | [Amazon B0711M91D4](https://www.amazon.com/dp/B0711M91D4) | Use if the PSU's SATA lead does not reach the monitor adapter. |
| 24 | Thermal pads for the back-side GDDR6 | 1 | **PLACEHOLDER**: 1-2 mm pads | The board has **no VRAM or VRM sensors**. |
| 25 | **StarTech USBPNLAFAM1** USB 2.0 panel-mount extension, 1 ft | 2 | [Amazon B002M8RVKA](https://www.amazon.com/dp/B002M8RVKA), $6.95 each | A-female to A-male. The supplied screws are 4-40 × 6.5 mm. |
| 26 | 4-40 screws and 4-40 hex nuts | 1 set | 6.5 mm screws come with the StarTech cables (row 25). Fallback: 4-40 × 10 mm screws, plus 4-40 hex nuts. No separate ASIN | For the panel-port flanges and the rear nut traps. |
| 27 | 1/8 in (3.175 mm) acrylic or similar sheet | 1 | 17-1/4 × 11-5/8 in blank for the test plate. No ASIN | Cut stock for the lip-plate fit test. Finished size and the design link are row 16. |
| 28 | **Ulincos U16F5** latching push button, stainless, red LED ring | 1 | 16 mm (5/8 in) mounting hole, M16 x 1, head 18 mm, 1NO1NC latching, 5 A / 250 VAC, IP67, rubber O-ring, LED 12 V 15 mA on separate lugs. [Amazon B07FWSWTJR](https://www.amazon.com/dp/B07FWSWTJR), $8.99 (Ulincos Direct) | Lip plate hole is 16 mm (`sw_hole_d`, top of `lip-plate.scad`, change it to resize). Replaces the stock switch on [nyacom's case](../third_party/nyacom-bc250-case/), which only shorts PS_ON (green) to ground on the Apevia ATX connector. Wire the green PS_ON lead through the NO contacts to a black ground wire, PSU unplugged. The LED lugs are optional (12 V). |
| 29 | **Noctua NF-A4x10 FLX** 40 x 40 x 10 mm exhaust fan, **12 V**, 3-pin | 2 | [Amazon B009NQLT0M](https://www.amazon.com/dp/B009NQLT0M), $15.95 each. 4500 rpm, 3700 rpm and 12.9 dB(A) with the supplied Low-Noise Adaptor, 32 x 32 mm hole pitch, 0.05 A max (0.022 A typical), 8 V start, 13.2 V max | Both in the right strip of the lip plate (`fan_*`, `fan2_*`: fan #1 at Y 160, fan #2 in the upper right corner at Y 260.3). Powered from the daisy-chain connector of the case's Arctic fan (row 3), which passes 12 V. **WARNING: do not use the 5 V version (B00NEMGCIA). It would be damaged on 12 V.** Total draw about 0.10 A for both, 0.43 A with the Arctic fan, against the header limit (Arctic: at most 3 of its fans on a 1 A header; the board's header rating is not verified, ESTIMATE). |
| 30 | **Noctua NA-SYC2** 3-pin fan Y-cables, 2-pack | 1 | [Amazon B00KG8KCK4](https://www.amazon.com/dp/B00KG8KCK4), $6.99 on the Amazon listing ($9.95 plus shipping at Newegg, sold by Noctua). 115 mm, 3-pin | One cable joins the two fans to the Arctic daisy-chain connector (a 3-pin plug fits the 4-pin socket, no PWM). The connector and cable are routed beneath the bezel, so the plate needs no hole for them. The RPM signal of one fan is sent down the chain. |
| 31 | **uxcell IEC C14 panel-mount power inlet** (screw-mount flange, Schurter 6061 style) | 1 | [Amazon B0FC5QWD5K](https://www.amazon.com/dp/B0FC5QWD5K), $9.29. Cut-out 27.0 x 19.5 mm (cut at 27.2 x 19.7), two mounting holes 3.5 mm on 40 mm centres, flange about 50 x 30 mm | In the right strip of the lip plate (`c14_*`, centre X 414.34, Y 210.14, long axis along Y, between the two fans). It replaces the old 25 x 20 mm power-cable notch. A screw-mount flange is used because the plate is 3.175 mm thick and snap-in inlets want thinner panels. **The terminal type (solder, 4.8 or 6.3 mm quick-connect) is not on the listing: unconfirmed.** |
| 31a | *Optional alternative:* **Schurter 6162.0159** C14 panel inlet | (1) | [Amazon B00DEFIQ3G](https://www.amazon.com/dp/B00DEFIQ3G), $6.19 | Another screw-mount inlet. Check its cut-out and hole pitch against 27.2 x 19.7 and 40 mm before using it. |
| 32 | **Logitech Logi Bolt USB receiver**, model **956-000008** (USB-A), Black/Green | 0 on the primary path; 1 only with the standard MX Keys Mini | [Amazon B07W6HCKMM](https://www.amazon.com/Receiver-Logitech-W126584295-Black-Green/dp/B07W6HCKMM), $15.92 (as seen Dec 3 2026, sold by InfiniteTech, ships from Amazon) | Not part of the primary kit. The MX Keys Mini for Business (row 9) already includes a receiver. Buy this only for the standard MX Keys Mini, whose box does not. Plug it into a USB-A port on the BC-250. **Not Unifying-compatible.** **Not confirmed at a Linux LUKS prompt specifically:** keep a wired USB keyboard as a fallback. Linux pairing for that path: `solaar pair`, hold an unused Easy-Switch key for 3 seconds, then type the passkey Solaar shows. Alternatives: Logi Bolt **USB-C** receiver 956-000156 ([Amazon B0F9DWFSHP](https://www.amazon.com/dp/B0F9DWFSHP), $14.95), Logi Bolt USB-A 956-000007 ([Amazon B09JL9Y1WS](https://www.amazon.com/dp/B09JL9Y1WS), about $14). |
| 33 | **ARZOPA 16.1 in portable monitor sleeve bag**, PU leather, grey | 1 | [Amazon B0CFQW6T57](https://www.amazon.com/dp/B0CFQW6T57), $19.99 (as seen Dec 3 2026) | Storage home for the detachable monitor (row 8) and its cables. The listing says it is for portable monitors under 16.1 in, including the ARZOPA S1 Table, A1, Z1C, Z1FC and Z1RC, with a tight closure. The monitor goes in with its screen toward the lid side of the case, and its cables are kept in or with the sleeve, so it can be grabbed and used with a laptop or set up on the lid. |
| 36 | **Cable Matters** HDMI male to mini-HDMI female adapter, model 113001 | TBD | [Amazon B004PW04B4](https://www.amazon.com/dp/B004PW04B4), see listing | Adapts a mini-HDMI lead to a full-size HDMI plug where clearance needs it (row 21, the DP to mini-HDMI video path to the Z1RC). |
| 37 | **Twozoh** 90-degree downward-angled mini-HDMI male to HDMI female cable, 0.6 ft, nylon braided | TBD | [Amazon B0BBZ3FFJP](https://www.amazon.com/dp/B0BBZ3FFJP), $9.49 | Right-angle exit at the monitor's mini-HDMI input so the cable runs flat along the lid. |
| 38 | **defomery** IEC C14 male to C13 female 90-degree angled adapter, 10 A | TBD | [Amazon B0B9G4JLWC](https://www.amazon.com/dp/B0B9G4JLWC), see listing | Angled exit for power-cable clearance at the C14 inlet (row 31) or the PSU. |
| 39 | **CERRXIAN** NEMA 5-15P to down-angle IEC C13 power cord, 3.9 ft, 18 AWG, 10 A | TBD | [Amazon B0DB8MCM32](https://www.amazon.com/dp/B0DB8MCM32), $9.99 | External mains cord into the lip-plate C14 inlet (row 31), angled so it sits flat. |
| 40 | **Vanjua** 90-degree USB-C male to female adapters, 4-pack, USB4 40 Gbps / 100 W | TBD | [Amazon B0H3JNGX1D](https://www.amazon.com/dp/B0H3JNGX1D), see listing | Right-angle USB-C at the monitor's USB-C power input (row 22) for cable clearance. |
| 41 | **UGREEN** 4K DisplayPort to HDMI unidirectional adapter cable, 0.66 ft, braided, passive, DP 1.2 to HDMI 1.4 (4K@30Hz / 1080p@120Hz) | TBD | [Amazon B0FCLXJHTX](https://www.amazon.com/dp/B0FCLXJHTX), $8.99 | Part of the cable-clearance set. Converts the BC-250's DisplayPort output to HDMI on the video path to the monitor (rows 21 and 36-37). |
| 42 | 90-degree USB-C male to USB-C female right-angle adapter, 3-pack, USB-C 3.1, 100 W PD, 10 Gb/s, black | TBD | [Amazon B08TZY4MSR](https://www.amazon.com/dp/B08TZY4MSR), see listing | Second right-angle USB-C adapter in the cable-clearance set at the monitor and lid, alongside row 40. |

Exact counts for rows 36-42 will be reconciled when the build is finished. A test fit confirmed the angled mini-HDMI and angled USB-C leads at the monitor's side ports let both cables run flat along the lid.

**Wiring note (MAINS VOLTAGE HAZARD, cord unplugged):** use the existing 90 degree C13 cord for the PSU end. Cut its other end and splice it to the inlet tabs: live and neutral to the two outer tabs, the **green or green/yellow ground wire to the PE tab** (check the markings on the inlet). Insulate each tab (boot or heat shrink), add strain relief inside the case, and keep it away from the fans and the plate edge. Only do it if you are comfortable working with mains, or have a qualified person do it. Check the room below the plate for the inlet body and tabs (about 20 to 30 mm, ESTIMATE).

### Optional add-ons

Not part of the default one-unit total below. These are Pithos kit accessories, not part of nyacom's case hardware list.

| # | Part | Qty | Link | Price (USD) | Notes |
|---|---|---|---|---|---|
| 34 | **GL.iNet Beryl AX (GL-MT3000)** Wi-Fi 6 travel router | 1 | [Amazon B0BPSGJN7T](https://www.amazon.com/dp/B0BPSGJN7T) | about 84 (list 98.99) | Optional. Local Wi-Fi hotspot. Access Point mode on the stock firmware (no reflash). Power is USB-C 5 V / 3 A, under 8 W **[UNVERIFIED]** until bench-tested; preferred in-case supply is row 35. Later, router mode with WireGuard can share an upstream link such as Starlink. Only if both ports need 2.5G, or VPN needs to be faster: **GL.iNet Beryl 7 (GL-MT3600BE)**, [Amazon B0GF1J99S4](https://www.amazon.com/dp/B0GF1J99S4), $129.99. |
| 35 | Second **CRJ** SATA-power-to-USB-A adapter, plus a short USB-A to USB-C cable | 1 | [Amazon B0DVS5HNG9](https://www.amazon.com/dp/B0DVS5HNG9) | 8.99 | Optional, with row 34. Spare PSU SATA lead into this adapter, then USB-A to USB-C into the router's USB-C input. Same part as row 22; this is a second one, not a share of the monitor lead. Router draw is under 8 W at 5 V. **[UNVERIFIED]** until tested on the bench. Do not power the board from SATA or Molex. |
| 43 | **SanDisk 128GB Ultra Fit** USB 3.2 Gen 1 Type-A flash drive (`SDCZ430-128G-GAM46`, up to 400 MB/s read) | 1 | [Amazon B0BY2WH7QB](https://www.amazon.com/dp/B0BY2WH7QB) | 25.40 (as seen Dec 26 2026) | Bootable 128 GB USB stick for signed Pithos offline installer builds ([OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md)): holds the OS image, pre-bootstrapped companion repos (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`), offline wheelhouses, abliterated ~9B baseline LLM, and `Opsis` `Wan 2.2 TI2V-5B` weights for zero-internet installs and recovery. Compact plug-and-stay USB-A form factor. |

Cable the Beryl AX to a Pithos box over Ethernet and leave it in Access Point mode. NAT and DHCP on the router turn off, and both Ethernet ports plus the 2.4 GHz and 5 GHz radios sit on one bridge, so a second box can daisy-chain off the other port and nearby phones and laptops join the Pithos LAN directly. That leaves each box's USB Wi-Fi/Bluetooth adapter free for upstream. People on that LAN can reach services hosted on the box (offline Khan Academy via Kolibri, Kiwix, and Project N.O.M.A.D.-style offline services). A box should run DHCP, local DNS, and the landing page. The router can also take 5 V from a Pithos USB port, the Elpis pack, or a power bank; the preferred in-case option is row 35.

### Optional / future parts (not in the default BOM)

Checked **2026-12-01**. Amazon stock and price for the Seeed board are **[UNVERIFIED]**. Powerpole cutout is off by default (`pp_enable = false`). The ATX breakout is deferred.

- **Seeed Studio ATX breakout** (SKU 106990006): [seeedstudio.com](https://www.seeedstudio.com/ATX-breakout-board-bench-power-supply.html), $13.80 (China/Germany) or $16.99 (US). Out of stock at all three warehouses when checked. [Sinlin Electronics](https://www.sinlinelec.com/part-item/01365514-106990006.html) listed $13.80, 217 in stock. Amazon [B00W0SBUJ0](https://www.amazon.com/dp/B00W0SBUJ0) is the same board.
- **Fallbacks** (fused, with a switch, screw terminals): [Initeq](https://initeq.io/products/atx-power-supply-breakout-board-only-bench-psu-adapter-with-fused-banana-jacks), $12.99, in stock; [PMD Way](https://pmdway.com/products/fused-24-20-pin-atx-dc-power-supply-breakout-board), $21.06, in stock. These use ordinary fuses, not 1.25 A polyfuses.
- **Powerwerx PanelPole2**: [powerwerx.com](https://powerwerx.com/panelpole-panel-mount-powerpole-black-dual), $19.99. **Powerwerx PPH-12** inline fuse holder: [powerwerx.com](https://powerwerx.com/powerpole-inline-atc-fuses-12-gauge), $13.99. Both in stock when checked.

### Known cost

Rows 2-5 and 8-13 come to about **US $550**. That uses the MX Keys Mini for Business at $109.99 (row 9), whose box already includes the Logi Bolt receiver, so row 32 is not added again. Add the BC-250, the two drives (~$160 [EST]), the placeholder pigtails and cables (~$40-60 [EST]) and filament. Optional rows 34 and 35, and the separate Bolt receiver (row 32), are not in that total. Rows 36-42 have quantity TBD, so they are excluded too.

## Layout

```
          lid (open ~100-120°)
  ┌──────────────────────────────────┐
  │   ARZOPA Z1RC 16" (magnets)      │
  └──────────────────────────────────┘
  ════════════ hinge ═════════════════
  ┌─┬────────────── hinge edge ───────┬─┐
  │P│  OPEN: nyacom case stands here  │F│   P = ports + power button (left strip)
  │P│  (342.9 x 177.8 mm U-notch)     │F│   F = exhaust fan #2 (upper right, by the hinge)
  │P│                                 │c│   c = C14 power inlet (closed hole)
  │P├─────┐  merged opening  ┌────────┤ │
  │ │     └──┐ (riser + storage)├──┘ F│   F = exhaust fan #1 (right strip)
  │ │        └─────────────────┘      │ │
  │ │      MX Keys Mini sits over it  │ │
  │ │ ═ kb slot + hole, one opening ═ │ │
  └─┴─────────────────────────────────┴─┘
                 front
```

- **Airflow.** The fan on [nyacom's case](../third_party/nyacom-bc250-case/) pulls air through the stock heatsink. With the lid open, the case's air exchanges freely with the room. Keep the fan intake and exhaust clear of the lid, the foam and the cable storage. Two 12 V 40 mm exhaust fans in the right strip (one near the hinge edge, one lower) run from the case Arctic fan's daisy-chain connector, through a Y-cable, for constant low flow. The plate keeps fan #2 clear of the inside corner radius of the case wall in the upper right (radius 12 mm and wall inset 3 mm are ESTIMATE until measured).
- **Lid-closed means off.** Never run it closed: 220-370 W of heat has nowhere to go.
- **Cable storage.** Spare cables, adapters and small tools ride under the plate. The spare-parts access is the lower part of the one stepped opening (keyboard slot + storage hole) under the keyboard. Add foam dividers so nothing rattles into the fan.
- **Monitor storage.** The lid closes onto the screen. Pad the lid and protect the screen without anything sticking to it (row 14).
- **Detached monitor.** The portable monitor is meant to be removable. When it is not on the lid it is stored in its sleeve (row 33) with the screen toward the lid side of the case, together with all of its cables, ready to be used with a laptop or put back on the lid. See "Intended use" in [hardware/lip-plate/README.md](../hardware/lip-plate/README.md).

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

Any device on the LAN can use a box through a browser (N.O.M.A.D.) or the Ollama API. The optional travel router (rows 34 and 35) is one way to put phones and laptops on that LAN. Bigger machines (a laptop, a desktop with a 24 GB GPU) can share the same [model archive](MODELS.md#the-archive).

## Running Pithos on non-BC-250 hardware

The AMD BC-250 is the reference build because it delivers 16 GB of fast unified memory at a very low cost, but Pithos is not locked to BC-250 silicon. Builders can cobble together any 64-bit x86_64 desktop, laptop, or mini-PC that meets basic minimums:

- **CPU / OS:** 64-bit x86_64 Linux (CachyOS / Arch primary; Debian/Ubuntu best effort).
- **Memory:** `16 GB` RAM minimum recommended to run the default ~9B model at 64K context alongside N.O.M.A.D. and Hermes (`8 GB` works only with smaller models or reduced context).
- **Storage:** `64 GB` free minimum (`128 GB+` recommended if adding offline knowledge archives or companion creative models).
- **GPU (optional but recommended):** NVIDIA (CUDA), discrete AMD (ROCm/Vulkan), or CPU fallback.

Both `pithos install` and the offline installer auto-detect non-BC-250 hardware and skip BC-250-only steps (512 MB UMA carve-out, TTM/GTT kernel parameters, `cyan-skillfish-governor-smu`, and BC-250 ACPI tables) instead of failing.
