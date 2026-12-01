# Pithos lip plate (fit-test v0.5)

A flat 1/8 in plate, 3D printed or cut from sheet, that sits on the inner lip of the Koah 18x14x7 case. The nyacom BC-250 case stands in an **open U-shaped notch** along the hinge edge, the ports and power switch are in the upper-left strip, a power-cable notch and a fan opening are on the right, and the keyboard rests at the front. This version is for checking fit. The same file builds the printed version and the flat cut version (see [Fabrication](#fabrication)).

**Status:** nothing here is measured. The parts are chosen but not in hand yet. Every value marked **ESTIMATE** is a best guess from a datasheet or a typical spec. Edit the named parameters at the top of [`lip-plate.scad`](lip-plate.scad).

![Preview](export/preview.png)

## What changed in v0.5

- **12 V Powerpole output (required).** A panel-mount Anderson Powerpole pair now goes through the plate, in the right strip below the fan: round hole **O28.6** (1-1/8 in, for a Powerwerx PanelPole2 or similar) at **X 414.35, Y 95**. An optional second pair for **5 V** (`pp_count = 2`) sits 40 mm toward the front at Y 55. All of it is controlled by named variables at the top of `lip-plate.scad` (see [Power output](#power-output-atx-breakout-and-powerpoles)). `pp_enable` is true by default.
- **ATX breakout board in the design** (inside the case, not on the plate): fused rails to the Powerpoles. Primary: the Seeed Studio ATX breakout board, with 1.25 A resettable polyfuses. See Parts and Power output.
- **Fan:** still one 40 mm fan opening. Recommended part is the **Noctua NF-A4x10 5V** (40x40x10 mm, 3-pin). Power it at **5 V only** from a spare Molex (red 5 V, black ground). **Never 12 V.** The PSU exhaust does the main work.
- Nothing else moved.

## What changed in v0.4c

- **Power button changed to the Ulincos U16F5** (latching push button, stainless, red LED ring). `sw_hole_d` is now at the **top of `lip-plate.scad`**, default **16** (cut hole 16.2 with the 0.1 mm clearance per side), with `sw_head_d` = 18 (reference only). The slot stays at X 23.8, Y 131. It can be overridden with `-D sw_hole_d=22` on the command line and in `build.sh`. See [Changing the button size](#changing-the-button-size).
- (v0.4b used a 22 mm rocker. The 22 mm webs were 12.7 mm each side and 7.3 mm to the USB 2.0 flange.)

## What changed in v0.4

- **The bridge is gone.** The 15.15 mm strip of plate between the storage access hole and the rear riser slot is removed. They are now **one continuous opening**, and that opening also joins the open U-notch. The stepped outline stays: 240 mm wide for Y 14 to 87.15, then 279.4 mm wide above that. The wider part is the step that locates the keyboard. The keyboard footprint and its position did not move.
- **Fabrication options.** `kerf` (kerf compensation for the 2D files, default 0), `min_inside_r` (minimum inside radius, default 2 mm, with dog-bone corners on keystone openings), `nut_traps` and `keystone_relief` (print-only features, now separate switches), a new `backer` view and files for a two-layer stack, and a [Fabrication](#fabrication) section.

## What changed in v0.3


- **Open area for the BC-250 case.** A U-shaped notch from the hinge-side edge, 13.5 x 7 in (342.9 x 177.8 mm), centred left to right. It is open to the edge, not an enclosed hole. For reference, the nyacom case measured from its STLs is 339 x 175 mm (length x width) ([repo notes](../../docs/archive/closed-case-apache-nyacom/HARDWARE-SINGLE.md)), so it clears the opening by about 2 mm per side if it lies flat. The opening does not depend on those numbers.
- **Port column rotated 90 degrees** and moved into the upper-left strip (47.6 mm wide). Seven items, evenly spaced 24 mm apart: Ethernet, 2 x USB 3.0, DisplayPort, 2 x USB 2.0, and the power switch.
- **Power button hole** (16 mm, see Power switch).
- **Power-cable notch** in the right edge, in the middle of the high-Y half.
- **Exhaust fan opening**, one 40 mm fan to start, in the right strip.
- **Rear riser slot** is now 11 x 2 in (279.4 x 50.8 mm) and merges with the open notch.
- Keyboard moved 6 mm closer to the front edge (front margin 12 to 6 mm). The storage access hole moved forward and got shorter.

## Files

| File | What it is |
|---|---|
| [`lip-plate.scad`](lip-plate.scad) | Parametric OpenSCAD source. All dimensions are named parameters at the top. |
| [`export/lip-plate.stl`](export/lip-plate.stl) | The slab with the rear pockets (keystone relief and nut traps). For printing. |
| [`export/lip-plate-cut.dxf`](export/lip-plate-cut.dxf), [`.svg`](export/lip-plate-cut.svg) | **Single-layer through-cut profile**, 1:1 in mm: outline, U-notch, merged opening, ports, screw holes, switch, fan, power notch. 19 closed contours, no islands. For laser, CNC, waterjet, or a paper template. |
| [`export/lip-plate-keystone-relief.svg`](export/lip-plate-keystone-relief.svg) | Outline of the rear pockets (keystone relief and nut traps), 1:1 in mm. Only for printing or a two-layer stack. |
| [`export/lip-plate-backer.dxf`](export/lip-plate-backer.dxf), [`.svg`](export/lip-plate-backer.svg) | Backer sheet for a two-layer stack: the cut profile with the pockets cut through. |
| [`export/preview.png`](export/preview.png) | Labelled top view. |
| [`preview.py`](preview.py), [`build.sh`](build.sh) | `build.sh` rebuilds everything in `export/`. `preview.py` draws the preview from the exported SVG and the `.scad` parameters. |

## Frame and size

- Viewed from above, user at the front edge. Origin is the **front-left corner**. +X goes to the user's right, +Y goes away from the user toward the hinge. "Left" means the X = 0 edge.
- **438.15 x 295.275 x 3.175 mm** (17.25 x 11.625 x 0.125 in), from the owner's measurement of the bezel's inner lip. The 3 mm outer corner radius is an ESTIMATE.

## Parts

| Port | Part | Qty | Source |
|---|---|---|---|
| USB 2.0 | StarTech **USBPNLAFAM1**, 1 ft panel-mount USB-A female to A male, $6.95 each | 2 | [Amazon B002M8RVKA](https://www.amazon.com/dp/B002M8RVKA) |
| USB 3.0 | Snap-in USB 3.0 A-to-A keystone jack. Standard keystone body. **[UNVERIFIED]**: the listing could not be fetched, so there is no ASIN | 2 | No product link yet |
| DisplayPort | **MysRuida** 1 ft DP 1.4 panel-mount extension cable, $14.99 (Up Angle style on the fetched page; Left, Straight, Down and Right also exist) | 1 | [Amazon B0GSQWRLDD](https://www.amazon.com/dp/B0GSQWRLDD) |
| Switch | **Ulincos U16F5** latching push button, stainless, red LED ring, $8.99 (seller Ulincos Direct). 16 mm (5/8 in) mounting hole, 1 mm thread pitch, head 18 mm, button 9 mm, 35 mm deep with the contacts, 5 A / 250 VAC, 1NO1NC latching, IP67, rubber O-ring, LED 12 V 15 mA on separate lugs | 1 | [Amazon B07FWSWTJR](https://www.amazon.com/dp/B07FWSWTJR). The 16 mm hole and the 18 mm head are from the listing. The M16 nut size (19 mm across flats) is an **ESTIMATE** |
| Ethernet | Default: a generic Cat6 keystone jack, **ASIN TBD**. Option: **Maixbomr Ma-194** 2-pack, 90 degree Cat6 RJ45 panel-mount cable, 30 cm, $9.39 | 1 (or 1 of the 2-pack) | Default has no listing. Option: [Amazon B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7) |
| ATX breakout | **Primary: Seeed Studio ATX breakout board bench power supply**, Seeed SKU 106990006, 24-pin ATX in, screw terminals for 12 V, 5 V, 3.3 V, -12 V and ground, a **1.25 A resettable polyfuse per rail**, LEDs, on-board on/off button and control circuit, optional 9 W load resistor (included, not soldered). Board size **ESTIMATE about 100 x 80 mm** (the published design uses the 100 x 80 mm maximum board size; the store's 150 x 180 x 30 mm is the box) | 1 | [seeedstudio.com](https://www.seeedstudio.com/ATX-breakout-board-bench-power-supply.html) ($13.80 to $16.99 but **out of stock at all three Seeed warehouses when checked**); the same board on Amazon [B00W0SBUJ0](https://www.amazon.com/dp/B00W0SBUJ0) (**[UNVERIFIED]** stock and price); resellers listed it in stock when checked ($13.80 at [Sinlin](https://www.sinlinelec.com/part-item/01365514-106990006.html)). Fallbacks in [HARDWARE.md](../../docs/HARDWARE.md) |
| Powerpole panel mount | **Powerwerx PanelPole2**: panel-mount housing for two Powerpoles (one red/black pair) with weather cover and nut; fits a 1-1/8 in (28.6 mm) hole; 30 A contacts supplied. Rear depth 7/8 in | 1 (2 for a 5 V pair) | [powerwerx.com](https://powerwerx.com/panelpole-panel-mount-powerpole-black-dual), $19.99, in stock when checked. Also sold as a "Double PowerPort Panel Mount Housing" for a 1-1/8 in hole, panel thickness 0.04 to 0.80 in, at [DX Store](https://www.dxstore.com/pp.html), $19.99 |
| Inline fuse | Powerwerx **PPH-12**: 12 AWG ATC fuse holders with Powerpoles on both ends, 2 x 15 A fuses. Replace the fuses with the right rating for the wire (see Power output) | 1 | [powerwerx.com](https://powerwerx.com/powerpole-inline-atc-fuses-12-gauge), $13.99, in stock when checked |
| Fan | **Noctua NF-A4x10 5V**, 40x40x10 mm, 3-pin, **5 V only**, $15.95. Power from a spare Molex **red 5 V and black ground**. **Never 12 V** | 1 | [Amazon B00NEMGCIA](https://www.amazon.com/dp/B00NEMGCIA) |

Set `eth_style = "keystone"` (default) or `"panel"` in `lip-plate.scad`. The Maixbomr listing gives **no flange or hole sizes**, so the `"panel"` option is a pure ESTIMATE until the part arrives. The angle style (Right, Down, Up) only changes where the cable goes, not the cutout.

The test plate is one **1/8 in (3.175 mm)** acrylic or similar sheet, **17-1/4 × 11-5/8 in**. Panel screws are **4-40 × 6.5 mm** (supplied with each StarTech cable); use **4-40 × 10 mm** if those are short, with **4-40 hex nuts** in the rear traps. Case magnets and the keyboard are in [HARDWARE.md](../../docs/HARDWARE.md), not in this port list.

## Final layout (mm)

| Feature | Position | Size | Basis |
|---|---|---|---|
| **Open area** (U-notch from the hinge edge) | X 47.625 to 390.525, Y 117.475 to the top edge | 342.9 x 177.8, inner corners R5 | Owner (13.5 x 7 in). Corner radius ESTIMATE |
| Plate strips beside the opening | left X 0 to 47.625, right X 390.525 to 438.15 | 47.625 wide each | Derived |
| Port 0: Ethernet keystone | centre 23.8, 275 | 19.2 (X) x 14.9 (Y) after rotation | Keystone standard |
| Port 1: USB 3.0 keystone | 23.8, 251 | same | same |
| Port 2: USB 3.0 keystone | 23.8, 227 | same | same |
| Port 3: DisplayPort panel | 23.8, 203 | body 18.0 (X) x 7.0 (Y), holes at X = 23.8 +/- 13.5 | **ESTIMATE** |
| Port 4: USB 2.0 panel (StarTech) | 23.8, 179 | body 15.5 (X) x 8.0 (Y), holes at X = 23.8 +/- 15 | holes: datasheet. Body: **ESTIMATE** |
| Port 5: USB 2.0 panel (StarTech) | 23.8, 155 | same | same |
| Port 6: power button (U16F5) | 23.8, 131 | round hole O16.2 (`sw_hole_d` 16 + 0.1 clearance per side). Head O18 is drawn on the preview and is not cut | Hole and head from the listing |
| **Powerpole pair #1 (12 V)**, required | centre **414.35, 95** | round hole **O28.8** (`pp_hole_d` 28.6 + 0.1 clearance per side), X 399.95 to 428.75, Y 80.6 to 109.4 | Hole: Powerwerx/DX Store listing (1-1/8 in). Position: **ESTIMATE** |
| Powerpole pair #2 (5 V), optional (`pp_count = 2`) | centre 414.35, 55 | same O28.8, Y 40.6 to 69.4 | Off by default |
| Power-cable notch (right edge) | X 418.15 to 438.15, Y 208.96 to 233.96 | 25 (Y) x 20 (X), R3 inner corners | **ESTIMATE** |
| Exhaust fan opening | centre 414.3, 160 | O38 opening, 4 holes O3.4 at 32 mm pitch (X 398.3 / 430.3, Y 144 / 176) | **ESTIMATE** |
| **Merged keyboard opening** (storage access hole + riser slot) | Lower part X 99.075 to 339.075, Y 14 to 87.15. Upper part (riser slot) X 79.375 to 358.775, Y 87.15 to 137.95. It runs into the U-notch above Y 117.475. | Lower part 240 x 73.15, front corners R8. Upper part 279.4 x 50.8, front corners R3 (R2 minimum). One step of 19.7 mm per side at Y 87.15 | Widths: **ESTIMATE** (hole), owner's size (slot) with **ESTIMATE** hump outline |
| Keyboard footprint (not cut) | X 71.08 to 367.07, Y 6 to 137.95 | 295.99 x 131.95 | Logitech data sheet. Position **ESTIMATE** |

The Ethernet keystone can be replaced by the Maixbomr panel cable with `eth_style = "panel"` (pure ESTIMATE, 25 mm hole pitch, 14.5 x 16.5 body hole).

### Collision check

Nothing overlaps. The tight spots, so you can decide:

| Spot | Margin | Comment |
|---|---|---|
| The merged opening and the open U-notch | **They overlap on purpose.** The riser part reaches 20.5 mm into the notch. | One cut-out. Below Y 117.475 it is a 279.4 mm wide, 30.3 mm deep tongue; below that, a 240 mm wide, 73.15 mm deep part. |
| Front strip (the only plate between the opening and the front edge) | **14 mm wide**, full width | It is the one link between the left and right halves at the front, over a 240 mm span. Supported along the front lip. **Fragile spot:** flex under keyboard weight if the plate is not resting on the lip. `access_y` raises it. |
| Plate left of the opening | 99.1 mm (Y 14 to 87.15), 79.4 mm (Y 87.15 to 117.5), then the 47.6 mm strip | Solid, no thin web. |
| Plate right of the opening | 99.1 mm, 79.4 mm, then 47.6 mm (27.6 mm at the power notch) | Same. |
| Keyboard support | 8 mm of the keyboard's front edge on the front strip, and a 28 mm ledge on each side (X 71.08 to 99.075, Y 14 to 87.15), plus 8.3 mm side ledges up to Y 117.5 | The keyboard bridges the 240 mm opening between the side ledges. It is rigid, so this should be fine. Check the rocking. |
| Keyboard overhang | **The keyboard's rear 20.5 mm (and its raised hump) hangs over the opening.** | Front margin is 6 mm (was 12 in v0.2). |
| Keying features | Keyboard footprint unchanged. The step at Y 87.15 and the side ledges are intact. `kb_rails` rails (print only, X 67.58 to 70.08 on the left and 368.07 to 370.57 on the right, Y 6 to 115.5) stand on solid plate | |
| Powerpole pair #1 and the plate edges | **9.4 mm** to the right edge, **29.4 mm** to the keyboard rail (X 370.57, print only), 41.2 mm to the riser slot (X 358.775), 31.6 mm to the fan opening (Y 141) | Above `min_web` (3). The Y 80.6 to 109.4 span is solid plate on both sides |
| Powerpole pair #2 (optional) | 11.2 mm to pair #1, **40.6 mm** to the front edge | Above `min_web` |
| USB 2.0 flanges and the strip edges | the hole nut traps sit **4.9 mm** from the plate's left edge and 4.9 mm from the opening | The flange is 38 mm long in a 47.6 mm strip. Tight, but the strip is a full 3.175 mm thick. |
| Neighbouring ports | 4.5 mm between keystone pockets, 8 mm keystone to DisplayPort, about 10 mm for the rest | Pitch 24 mm. |
| Button hole and the left edge / opening | **15.7 mm each side** (strip 47.625, hole O16.2). 14.8 mm each side to the 18 mm head | Well above `min_web` |
| Button hole and the USB 2.0 above it | **10.3 mm** to the flange outline (USB at Y 155, button at Y 131), 11.8 mm to the body cutout, 9.4 mm to the head circle | Well above `min_web` (3) |
| Top port (Ethernet pocket) and the top edge | 10.5 mm | |
| Fan holes and the strip edges | 6.1 mm each side (4.8 mm beside the O38 opening) | A 40 mm fan is the largest that fits in the 47.6 mm strip. Bigger fans need a different spot (see open questions). |
| Power notch and the fan | 29 mm of plate between the notch and the fan frame | |
| Power notch and the opening | 27.6 mm of plate left | The right strip is 47.6 mm wide, so this is a 27.6 mm strip beside the notch. |
| Right strip as a whole | 177.8 mm long, 47.6 mm wide, 27.6 mm at the notch | It is a long free-standing finger beyond the front body of the plate. Printed in PETG it will flex. Consider a brace if it feels weak. |

## Parameters (top of `lip-plate.scad`)

| Group | Names | Default |
|---|---|---|
| Plate | `plate_w`, `plate_d`, `plate_t`, `corner_r`, `fit_gap`, `cut_clr` | 438.15, 295.275, 3.175, 3, 0, 0.1 |
| Fabrication | `kerf`, `min_inside_r`, `min_web`, `keystone_relief`, `nut_traps` | 0, 2, 3 (warnings only), true, true |
| Open area | `open_w`, `open_d`, `open_r` (`open_x`, `open_y`, `strip_w` are derived) | 342.9, 177.8, 5 |
| Port column | `port_rot`, `port_x`, `port_y_top`, `port_pitch` | 90, strip centre, 275, 24 |
| Keystone | `ks_w`, `ks_h`, `ks_ledge`, `ks_pocket_w`, `ks_pocket_h` | 14.9, 19.2, 1.6, 19.45, 24.1 |
| USB 2.0 panel | `usb2_pitch`, `usb2_flange_w`, `usb2_flange_l`, `usb2_cut_w`, `usb2_cut_l`, `usb2_nut_af`, `screw_clr` | 30, 11.2, 38, 8, 15.5, 6.5, 3.2 |
| DisplayPort panel | `dp_pitch`, `dp_flange_l`, `dp_flange_w`, `dp_cut_w`, `dp_cut_l`, `dp_nut_af` | 27, 35, 12, 7, 18, 5.5 |
| Ethernet | `eth_style` ("keystone" or "panel"), `eth_pitch`, `eth_cut_w`, `eth_cut_l`, `eth_nut_af` | keystone |
| Power button (top of the file) | `sw_hole_d`, `sw_head_d`, `sw_nut_relief`, `sw_nut_af` | 16, 18, false, 19 |
| Powerpole (top of the file) | `pp_enable`, `pp_count`, `pp_style` ("round" or "slot"), `pp_hole_d`, `pp_slot_w`, `pp_slot_h`, `pp_mount_d`, `pp_mount_pitch`, `pp_slot_rot`, `pp_x_in` (centre, in from the right edge), `pp_y`, `pp_pitch` | true, 1, "round", 28.6, 14, 26, 3.4, 36, 0, 23.8, 95, 40 |
| Power notch | `pn_w`, `pn_d`, `pn_y`, `pn_r` | 25, 20, 221.5, 3 |
| Fan(s) | `fan_count`, `fan_size`, `fan_pitch`, `fan_open_d`, `fan_screw_d`, `fan_x`, `fan_y0`, `fan_gap` | 1, 40, 32, 38, 3.4, strip centre, 160, 6 |
| Keyboard | `kb_w`, `kb_d`, `kb_h`, `kb_front_margin`, `kb_rails` | 295.99, 131.95, 20.97, 6, false |
| Riser slot | `riser_slot`, `riser_len`, `riser_wid`, `riser_rear_inset` | true, 279.4, 50.8, 0 |
| Access hole (merged) | `access_hole`, `merge_access_riser`, `access_w`, `access_y`, `access_r` (`access_d` only when not merged) | true, true, 240, 14, 8 |

Fan sizes: 40 mm = 32 mm pitch, 60 = 50, 80 = 71.5, 92 = 82.5, 120 = 105. Extra fans stack toward the front of the plate. The script prints a warning if the fan is wider than the right strip.

## Power switch

**Part:** Ulincos U16F5 latching push button, stainless, red LED ring, [Amazon B07FWSWTJR](https://www.amazon.com/dp/B07FWSWTJR), $8.99, seller Ulincos Direct. From the listing: 16 mm (5/8 in) mounting hole, 1 mm thread pitch (M16 x 1), head diameter 18 mm, button 9 mm, 35 mm deep including the contacts, 5 A / 250 VAC, 1NO1NC latching, IP67, rubber O-ring. The LED is 12 V 15 mA on separate lugs and is optional.

**Hole numbers:** `sw_hole_d` = 16 is the nominal thread diameter. The plate adds 0.1 mm clearance per side (`cut_clr`), so the cut hole is **16.2 mm**. `sw_head_d` = 18 is the head and is only drawn on the preview (dash-dot circle), not cut. The hole is at X 23.8, Y 131.

**Plate thickness vs thread length:** the plate is 3.175 mm (1/8 in). The nut needs the thread to stand out past the plate by at least the nut thickness. A 16 mm switch thread is typically 12 mm or more (the listing does not give the thread length, so this is an ESTIMATE), so it clears 3.175 mm with room to spare. `sw_nut_relief` stays off. It exists (print only, hex pocket under the plate, `sw_nut_af` = 19 ESTIMATE) in case the thread turns out short.

**Why latching is right:** it replaces the nyacom case's stock switch, which only shorts PS_ON (the green wire on the Apevia ATX connector) to ground. Closing PS_ON to ground turns the supply on, so a latching switch holds the supply on and off.

**Wiring note (do this with the PSU unplugged):**
- Switch the **green PS_ON wire through the switch to a black ground wire** on the ATX connector. Cut the green wire (or tap it) and put the two ends on the switch's **normally-open (NO)** contact pair, so pressed (latched in) closes the circuit (green to ground) and the supply runs. Released opens it. The switch is 1NO1NC; the NC pair is not used.
- The LED has separate lugs and is optional. To light it, feed those lugs 12 V and ground from the supply (12 V, 15 mA). It does not carry the PS_ON signal.
- The listing does not give the lug map. Check the markings on the switch or test with a meter before wiring.

### Changing the button size

`sw_hole_d` is the one variable for the power button circle, at the top of `lip-plate.scad` under the "POWER BUTTON" heading. Set it to the nominal hole size from the switch's data sheet. Set `sw_head_d` to its head diameter.

| Button | `sw_hole_d` | `sw_head_d` |
|---|---|---|
| Ulincos U16F5 (default) | 16 | 18 |
| 12 mm pushbutton | 12 | about 14 (ESTIMATE) |
| 22 mm rocker / GQ22 | 22 | about 26 (ESTIMATE, check the listing) |

Override it without editing the file: `openscad -D sw_hole_d=22 -D sw_head_d=26 ...`, or `./build.sh -D sw_hole_d=22 -D sw_head_d=26` to rebuild everything in `export/` (the preview follows). The position (X 23.8, Y 131) does not change. The script prints a NOTE if the new hole leaves less than `min_web` (3 mm) of plate beside it or next to the USB 2.0 flange above it. At 22 mm there are 12.7 mm of plate each side and 7.3 mm to the USB flange, so 22 mm still passes with no move. The check starts to warn at about 36 mm. The cut hole is `sw_hole_d` + 2 x `cut_clr` (+ `kerf` for a kerf-compensated cut file).

## Power output (ATX breakout and Powerpoles)

### The cut-out

A Powerpole panel mount goes through the right strip below the fan. It is **required**: `pp_enable = true` by default, with one pair (12 V). Everything is a named variable in the "12 V POWERPOLE OUTPUT" block near the top of `lip-plate.scad`.

- **`pp_style = "round"` (default):** a round hole for a threaded panel mount. `pp_hole_d` = 28.6 (1-1/8 in, from the Powerwerx and DX Store listings). The cut hole is 28.8 mm with the usual 0.1 mm clearance per side. The mount takes panels 0.04 to 0.80 in thick, so the 3.175 mm plate is fine.
- **`pp_style = "slot"`:** a rectangular slot (`pp_slot_w` x `pp_slot_h`, default 14 x 26) with two mounting holes (`pp_mount_d` 3.4, `pp_mount_pitch` 36) for a flange-style or printed holder. These sizes are **ESTIMATE**. Set them from the holder's drawing. `pp_slot_rot = 90` turns the slot to run along X.
- **`pp_count`:** 1 = the 12 V pair. 2 = a second pair for 5 V, `pp_pitch` (40 mm) toward the front. Each PanelPole2 carries one red/black pair.
- **Position:** `pp_x_in` = 23.8 (centre measured in from the right edge, so X 414.35, the same column as the fan) and `pp_y` = 95. Move `pp_y` to slide the pair along the strip. The script warns if a cut-out gets within `min_web` of an edge, the fan opening, the keyboard rail or the next pair.
- **Cut version:** the Powerpole cut-out is a plain through-hole, so it needs no relief. It is in the cut, backer and relief files as a normal hole.

### Wiring (ATX breakout inside the case)

The breakout board sits **inside the case**, on the PSU's 24-pin plug. It is not mounted to the plate (there is no board hole pattern here, because it isn't picked and stock changes). Fit the board in the case with standoffs. Its size is about 100 x 80 mm (**ESTIMATE**).

1. **Switch:** the latching Ulincos button (see Power switch) controls PS_ON on the PSU's green wire, upstream of the breakout. Splice the green wire (and a black ground wire) of the PSU's 24-pin cable to the Ulincos, as before, then plug the 24-pin into the breakout. **Leave the breakout's own on/off button unused (released/off).** From the published design, that button just grounds the ATX green wire (pin 14), so it sits in parallel with the Ulincos and does nothing while it is released. This is an inference from the published board design. Check it with a meter, or on the open-source schematic, before first power-up.
2. **12 V output:** screw terminal +12 V and its GND on the breakout, then 16 AWG minimum to the 12 V Powerpole pair on the plate. **Red = +12 V, black = GND**. Use the standard Powerpole orientation from the Anderson or Powerwerx instructions so it mates with other Powerpole gear.
3. **5 V (optional):** the same for the +5 V terminal to the second pair, if `pp_count = 2`. Label it. A 5 V pair next to a 12 V pair is a real risk of cross-plugging. Use a different housing colour for 5 V (for example white or yellow housings), and mark it on the plate.
4. **Fuse every output.** The Seeed board already has a 1.25 A resettable polyfuse on each rail, which limits each rail to about 1.25 A hold (it trips at roughly twice that). That is fine for small electronics (an LED strip, a USB charger, a small fan). Nothing more than that should come from the terminals. For more current (up to about 7.5 to 10 A, **ESTIMATE**), do not run it through the breakout. Tap a spare Molex 12 V (yellow) and ground (black) from the PSU and use the **PPH-12** inline fuse holder to the Powerpoles. Fit a fuse that protects the thinnest wire (a Molex lead is usually 18 AWG, so 7.5 A or less), not the 15 A fuses supplied.
5. **Fan:** **Noctua NF-A4x10 5V** (40x40x10 mm, 3-pin) on the spare Molex **5 V (red) and ground (black)**, constant low flow. It is a **5 V fan**. **Never 12 V** (Molex yellow): that will destroy it. The fan draws well under 0.5 A (ESTIMATE), so the PSU's own protection covers it.
6. **Minimum load:** some PSUs will not start without a load on the 3.3 V or 5 V rail. The Seeed board includes a 9 W resistor that is not soldered. Most modern supplies start without it, so leave it off first. Solder it on the 5 V rail only if the PSU won't start.
7. **PSU unplugged** while wiring. Use crimped Powerpoles with the 30 A contacts and the retaining pin installed.

### Powerpole and breakout sources

See [HARDWARE.md](../../docs/HARDWARE.md) for links, prices, stock notes, and fallback boards.

## Power-cable notch

The PSU is the Apevia ITX-PFC500W FlexATX supply inside the nyacom case; its inlet is an IEC C14, so the cord end is a C13 connector. The notch (25 wide x 20 deep, ESTIMATE) lets that cord cross the plate edge. Check it against the real cord end and strain relief.

## Dimension sources

- **USB 2.0, StarTech USBPNLAFAM1.** [StarTech drawing](https://media.startech.com/downloads/image/USBPNLAFAMx_Diagram.pdf): flange 11.2 x 38 mm, **screw holes 30 +/- 0.3 mm apart**, 4-40 UNC screws (6.5 mm long) and nuts, 33 mm from the flange to the connector end. [Instruction manual](https://cdn3.evostore.io/documents/fusion/fus_608662_manual.pdf) shows 30 mm, 15.5 mm, 3 mm and 8 mm. [Data sheet](https://media.startech.com/cms/pdfs/usbpnlafam1_datasheet.pdf). I read 15.5 x 8 mm as the molded body's cross-section and 3 mm as the flange thickness. That is an ESTIMATE, because the drawing does not label them. The screw clearance hole of 3.2 mm is a standard size, not from the data sheet.
- **USB 3.0 keystone:** the product link could not be opened, so the standard keystone opening applies. Sources: [Delock](https://www.delock.com/infothek/Keystone_Modulabmessungen/keystone_kompatibilitaet_e.html) (14.9 x 19.2), [CommScope KJ](https://www.alldataresource.com/products/commscope-1-2291217-3-kj-series-keystone-modular-jack-8-position-category-5e-unshielded-utp-white) (14.79 x 19.31, 1.6 mm panel), [KapyCAD](https://kapycad.com/en/academy/standards/keystone-and-wall-plates) (summarizing a manufacturer drawing: body 17.45 wide over the wings, 22.1 long over the latch, latch and hook 1.6 mm apart). Typical USB 3.0 keystone listings, such as [Apoi B07XY7JMWH](https://www.amazon.com/dp/B07XY7JMWH), say they fit standard keystone plates and need about 1 in of room behind.
- **DisplayPort.** The fetched MysRuida listing (title, price, 1 ft, "Panel Mount", "Screw Panel Mount Cord") gives **no flange size or screw pattern**. The values are from comparable parts: [Delock 85123](https://www.delock.com/produkt/85123/merkmale.html) (mounting opening ca. 18 x 7 mm, screw pitch ca. 27 mm, #4-40) and [Delock 87097](https://www.delock.com/produkt/87097/merkmale.html) (M3, 27 mm screw distance). The flange outline (35 x 12 mm) is a guess and is drawn in the preview only.
- **Ethernet panel option.** [Maixbomr B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7) lists no dimensions. The 25 mm screw pitch comes from other screw-ear RJ45 panel cables: [VPI](https://www.vpi.us/cat6-panel-mount-extension-cable/cat6-panel-mount-cable-v2-1990) (4-40 screws 25 mm apart, jack body 33.5 x 35.3 x 20.5 mm) and [Adafruit 909](https://www.adafruit.com/product/909). The 14.5 x 16.5 mm cutout is a guess.
- **Keyboard:** [Logitech MX Keys Mini data sheet](https://www.logitech.com/content/dam/logitech/en/business/pdf/mx-keys-mini-for-business-data-sheet-w11.pdf): 295.99 x 131.95 x 20.97 mm, 506.4 g.
- **Riser slot, access hole, port column position, corner radius:** no source. ESTIMATE.

## ESTIMATE list

Everything not taken directly from a data sheet or from the owner:

1. Where the port column sits (centred in the left strip, first port at Y = 275, 24 mm pitch).
2. The USB 2.0 body cutout (8 x 15.5) and nut size (6.5 across flats).
3. The whole DisplayPort geometry (cutout 7 x 18, 27 mm pitch, M3 nuts).
4. The whole Ethernet `"panel"` option. The default Ethernet keystone uses the standard opening.
5. That the USB 3.0 keystone is a standard-body jack.
6. The power button nut size (19 mm across flats, M16 x 1) and the thread length through the plate. The 16 mm hole and 18 mm head are from the listing.
7. The power-cable notch (25 x 20, position).
8. The fan: 40 mm, O38 opening, M3-class screw holes, position.
9. The rear riser slot's exact outline and position. The 11 x 2 in size is from the owner, but the hump's outline is not published.
10. Powerpole: position (X 414.35, Y 95, 40 mm pitch), the slot style sizes (14 x 26, 3.4 mm screws at 36 mm), the breakout board size (about 100 x 80 mm), the fuse ratings for wire gauges, and the 5 V fan start voltage. The 28.6 mm hole is from the listing.
11. Fabrication numbers: the 2 mm minimum inside radius, the 3 mm `min_web`, kerf values, bed size and material notes in the Fabrication section.
12. Opening corner radius, rear nut-trap hex pockets, keyboard position (front margin 6 mm), storage access hole, plate corner radius.

## Keystone note: 3.175 mm is too thick as a plain hole

A keystone jack's latch and hook grip a panel about **1.6 mm** thick (1.5 to 1.6 mm in the sources). In a 3.175 mm plate with a plain through hole, the jack will not latch, or it pops out.

- **STL (3D print):** with `keystone_relief = true` (default) the file keeps a 1.6 mm ledge on the top face and cuts a **rear relief pocket** (19.45 x 24.1 mm, ESTIMATE margin, 1.575 mm deep) under each keystone. The jacks snap in from the top face. Turn it off with `keystone_relief = false`. With `nut_traps = true` (default) hex nut traps of the same depth go under each panel-port screw hole, which also leaves 1.6 mm of plate for the screws to cross.
- **DXF/SVG (flat sheet):** the through-cut file is only correct for **1.5 to 1.6 mm sheet**. For a 1/8 in cut, make it from two layers: a 1.6 mm top sheet from `lip-plate-cut`, and a backer of the remaining thickness (1.575 mm for 1/8 in) from `lip-plate-backer`. Or print the STL. The script prints a NOTE if a single thick sheet would stop the jacks latching.
- **StarTech USB 2.0 screws:** the supplied 4-40 screws are 6.5 mm long. The flange is about 3 mm, so a 3.175 mm plate leaves almost nothing for the nut. The nut traps fix this by cutting the plate down to 1.6 mm under the nut. If it is still tight, use 4-40 x 10 mm screws.
- The jack's face stands about 8 mm above the plate top and the body about 28 mm below it. Leave room under the plate. Port spacing is 42 mm, so neighbouring pockets do not collide.

## Keyboard

- The 296 x 132 mm keyboard footprint is centred left to right, 6 mm from the front edge (ESTIMATE). Its rear 20.5 mm hangs over the opening, and the raised rear hump drops into the riser slot.
- **Retention:** the plain slab has no retainer. Set `kb_rails = true` to add 6 mm rails along the left and right of the keyboard (3D only, over solid plate). Hook-and-loop pads on the plate also work.

## Build

Needs OpenSCAD 2021.01 or later, plus Python 3 with matplotlib for the preview.

```fish
cd hardware/lip-plate
./build.sh                                   # rebuilds everything in export/
# or one file at a time, for example the Ethernet panel option:
openscad -o /tmp/lip-plate.stl -D 'view="3d"' -D 'eth_style="panel"' lip-plate.scad
```

The SVG is in millimetres, 1:1. Its page size is rounded up to whole millimetres. The DXF is in millimetres.

## Fit-test checklist

1. Print or cut the plate. Measure it: 438.15 x 295.275 x 3.175 mm.
2. Drop it on the case lip. It should sit flat without forcing. If it is tight, raise `fit_gap`. Printed parts usually run 0.2 to 0.4 mm large.
3. Stand the nyacom case in the open area. It should clear the opening, and the hinge-side edge should sit where you expect. Check its power and I/O ends against the left and right strips.
4. Snap in each keystone jack from the top face. It should click and not rattle. If it will not latch, check the ledge is 1.6 mm. Adjust `ks_ledge`.
5. Fit each panel part (2 x StarTech USB 2.0, MysRuida DisplayPort), and try the power button. Body holes, screws and nut traps should line up. Adjust `usb2_*`, `dp_*`, `sw_hole_d`, `screw_clr`.
6. Lay the keyboard on its footprint. The hump should drop in the riser slot and the keyboard should lie flat and not rock over the opening.
7. Reach the storage through the merged opening under the keyboard and check you can still pull out the stored cables.
8. Route the AC cord through the power notch and mount the fan. Check the fan holes against the real fan.
9. Write the real numbers back into the parameters and remove the ESTIMATE marks.

## Fabrication

All figures here are **ESTIMATE**s until you have tried them on your machine.

### 3D print

- **Material:** PETG or ASA. PLA softens in a hot car.
- **Size:** the plate is 438 x 295 mm, which **does not fit a 350 mm bed**. You need a bed of about 440 x 300 mm or more, or the plate has to be split into two or three pieces and joined (the script has no split option yet).
- **Orientation:** flat, **upside down** (the top face on the bed). The keystone ledges become the first layers, and the rear pockets and nut traps open upward, so nothing needs supports or bridging.
- **Settings:** 0.2 mm layers, 4 walls, 15 to 25% infill (at 3.175 mm thick the plate is nearly all walls). Use a brim, and print in an enclosure for ASA. A flat 440 mm part warps.
- **Fit:** printers run 0.2 to 0.4 mm large on holes. `cut_clr` (0.1) is the extra clearance for every opening. Adjust it after the first test piece. Relief pockets and nut traps stay on (`keystone_relief`, `nut_traps`).
- Optional keyboard rails: `kb_rails = true`.

### Laser or CNC cut (wood, acrylic, aluminum, steel)

1. Set `plate_t` to your sheet thickness, `keystone_relief = false`, `nut_traps = false`. Set `kerf` (see below). Export `view="cut"`. The command is in `build.sh`'s header comment.
2. **Materials:** cast acrylic (1/8 in), 3 mm Baltic birch plywood, aluminum plate (CNC or waterjet; a CO2 laser will not cut it), or steel sheet (fiber laser, 1.5 mm and up). Thin sheet flexes across 438 x 295 mm, so 3 mm is a better choice than 1.5 mm for the plate itself.
3. **Kerf:** `kerf` is the width of material the process removes. The toolpath is offset by half of it: the outside edge goes out, every hole shrinks, so the finished part comes out at the nominal size. Default 0 (nominal sizes). A CO2 laser on 3 mm acrylic is typically 0.15 to 0.25 mm. Cut a test square and measure it. Applies to the 2D files only (`cut`, `relief`, `backer`), not to the STL.
4. **Bit size:** `min_inside_r` (default 2 mm) is the smallest inside corner radius on the rectangular openings. It suits a 1/8 in (radius 1.59 mm) or 4 mm end mill, and is fine for a laser. The keystone openings get **dog-bone** corners instead of rounded ones, because the jack body has square corners. The small screw holes (3.2 and 3.4 mm) and the 22 mm switch hole are round and should be drilled or plunged. Raise `min_inside_r` for a bigger bit.
5. **Webs:** the thinnest plate left between openings is 4.8 mm beside the fan opening and 4.9 mm beside the USB 2.0 nut trap (print only). A cut plate has no nut traps, so the plate beside the USB 2.0 screw holes is about 7 mm. For laser acrylic keep webs at 1.5 times the thickness or more (about 4.8 mm at 1/8 in). `min_web` (default 3) only triggers console warnings.

### Which ports work at which thickness

| Thickness | Keystone jacks (Ethernet, 2 x USB 3.0) | Panel ports (2 x StarTech USB 2.0, DisplayPort) | Power button and fan |
|---|---|---|---|
| 1.5 to 1.6 mm (16 ga steel, aluminum sheet) | Work as cut | Work. The 6.5 mm StarTech screws leave plenty of thread | Work |
| 3 mm (1/8 in acrylic, 3 mm ply, 3 mm aluminum) | **Do not latch** in a plain hole. Use the two-layer stack (1.6 mm top sheet from `cut`, backer from `backer`) or print | Work with 4-40 x 10 mm screws (the supplied screws are too short for a 3 mm plate plus the 3 mm flange) | Work |
| 3.175 mm plate printed | Work with `keystone_relief = true` | Work with `nut_traps = true`, or with longer screws | Work |

## Open questions

1. **Which edge is "left"?** This design assumes the left edge as seen by the user sitting at the front. If the plate is viewed from the hinge side, mirror it.
2. **Do the ports face up through this flat plate**, or do the real ports go in the vertical bezels beside it? In this plate they point straight up, from a 47.6 mm strip.
3. **Which way does the nyacom case face, and where is its exhaust?** The fan sits in the right strip near the PSU end. If it should be elsewhere, or bigger than 40 mm, it needs a different spot. A 60 mm fan does not fit the strip.
4. **Is the right strip strong enough?** It is a long 47.6 mm finger. Keep it, brace it, or narrow the opening.
5. **Keyboard retention method**, and whether it is acceptable for the keyboard's rear 20.5 mm to overhang the opening.
6. **Ethernet: keystone or the Maixbomr panel cable?** The default is a keystone.
7. **Seeed ATX breakout stock.** The Seeed Studio store shows it out of stock at all three warehouses. Amazon (B00W0SBUJ0) and some resellers list it; stock there is **[UNVERIFIED]**. Fallbacks in [HARDWARE.md](../../docs/HARDWARE.md) have 5 A fuses instead of 1.25 A polyfuses.
8. **Which breakout board will be used**, and is the Ulincos upstream splice acceptable, or should the board's own button be bypassed? (README, Power output, step 1.)
9. **How will it be made, and on what printer or machine?** The plate does not fit a 350 mm bed. Say if you want a split into two or three pieces, and your kerf and bit size for a cut version.
