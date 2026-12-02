# Pithos lip plate (fit-test v0.10)

A flat 1/8 in plate, 3D printed or cut from sheet, that sits on the inner lip of the Koah 18x14x7 case. The nyacom BC-250 case stands in an **open U-shaped notch** along the hinge edge, the ports and power button are in the upper-left strip, a power-cable notch and **two fan openings** are on the right, and the keyboard rests at the front. This version is for checking fit. The same file builds the printed version and the flat cut version (see [Fabrication](#fabrication)).

**Status:** nothing here is measured. The parts are chosen but not in hand yet. Every value marked **ESTIMATE** is a best guess from a datasheet or a typical spec. Edit the named parameters at the top of [`lip-plate.scad`](lip-plate.scad).

![Preview](export/preview.png)

## What changed in v0.10

- **The web between the keyboard slot and the storage access hole is gone** (`kb_merge_web = true`, the default). The 0.5 in slot and the access hole behind it are now **ONE stepped opening**: the slot at the front (X 69.85 to 368.30, Y 8.00 to 20.70, 298.45 mm long as before) runs straight into the wider access hole (X 99.075 to 339.075) that continues to the riser slot, the open notch and the hinge edge. The slot sticks out **29.2 mm past each side of the hole**, and the step at X 99.075 and X 339.075 (Y 20.7) is the keying. The owner scribbled the web out on the v0.9 render. `kb_merge_web = false` gives the v0.9 plate back (web and `access_y` 28).
- **The overall slot length stays 298.45 mm (11.75 in).** The "11 7/8" number was not used (see open question 12).
- **The 8.00 mm front strip stays** (`kb_front_strip`, Y 0 to 8). **It is now the only link between the left and right wings of the plate** (the U-notch is open to the hinge edge, so nothing else joins the two halves). `kb_slot_y` is now derived: `kb_front_strip + kb_slot_w / 2` = 14.35.
- Corners: the slot ends are R2 (`min_inside_r`), and the plate corners at the two steps are rounded R2 as well (they are plate corners that stick out into the opening).
- The storage access hole front edge is no longer used when merged (`access_y` only applies when `kb_merge_web = false`). The hole's rear edge, the riser slot and the keying step at Y 87.15 are unchanged.
- `verify.py` now checks the merged opening (15 point tests, no separate slot contour, front strip thickness along the whole slot) and that the plate is **one connected piece** (flood fill on a 0.5 mm grid, left and right wings in the same piece). It fails if `kb_front_strip` is set so low that the slot breaks the plate in two. The cut file has **24** closed contours (v0.9 had 25: the slot is no longer a separate contour).
- **Stiffness warning:** the front strip is **8 x 3.175 mm** and it alone holds the two wings together over a 298 mm span. Print in **PETG**, keep the plate resting on the case lip, and add a brace (an aluminium or steel strip glued or screwed under the front edge), or raise `kb_front_strip` (the slot moves back and the strip gets wider, for example 12 mm), or use thicker stock for the front. A rigid plate (acrylic, aluminium) is fine, a PLA print is not.

## What changed in v0.9

- **Keyboard storage slot** (`kb_slot_*`): a through-slot **12.7 x 298.45 mm (0.5 x 11.75 in)** for the Logitech MX Keys Mini to stand in on its long edge, so only about 0.5 in sticks up. Long axis along plate **X** (the plate is only 295.275 mm deep, so it cannot run along Y). Centre **X 219.075, Y 14.35**, so it spans **X 69.85 to 368.30, Y 8.00 to 20.70**, corners R2 (`min_inside_r`). Toggle: `kb_slot_enable`.
- **The storage access hole starts further back** (v0.9 only; since v0.10 it merges with the slot): `access_y` 14 to **28**, so the slot had a plate web on both sides. The slot cannot fit in front of the old hole (the 14 mm front strip is too narrow for a 12.7 mm slot with webs). The rear edge of the hole, the riser slot and the keying step at Y 87.15 are unchanged, so the hole was 240 x 59.15 mm (was 73.15).
- Webs: **8.00 mm** to the front edge, **7.30 mm** to the access hole, 69.85 mm to the left and right edges, 66.5 mm to the riser slot, far from the ports, switch, fans and power notch. `verify.py` checks the slot (one contour, size, position) and the minimum gap to every other cutout.
- Everything else is unchanged: both fans, the power notch, the corner keep-out, and no pass-through slot. The cut file has **25** closed contours (v0.8 had 24).

## What changed in v0.8

- **The daisy-chain pass-through slot is removed** (the `dc_*` parameters and the 15 x 8 mm hole at X 414.3, Y 194 are gone). The Arctic daisy-chain connector and the Noctua Y-cable are routed beneath the bezel, so no hole is needed in the plate. Everything else is unchanged: both fans, the power notch and the case corner keep-out. The cut file now has 24 closed contours (v0.7 had 25).

## What changed in v0.7

- **Fan #2 moved to the upper right corner** of the plate, as asked (v0.6 had it at the lower right, Y 98, which was not where it was wanted). Centre **X 414.34, Y 260.275**, same column as fan #1. **FAN 1** and **FAN 2** labels are on `export/preview.png` and on the 3D render. `verify.py` (run by `build.sh`) checks that both openings and all eight screw holes exist in the cut file.
- **`fan2_x` and `fan2_y`** replace `fan_gap`. `fan_count` stays (1 = fan #1 only, 2 = both).
- **Case corner keep-out** (`case_corner_r` = 12, `case_wall_inset` = 3, both ESTIMATE): the case has an inside corner radius in the upper right. `fan2_y` is set so the fan #2 frame top sits where that arc starts, so the frame, the opening and the four holes are all clear of it. The arc is drawn on the preview.

## What changed in v0.6

- **Two exhaust fans**, both in the **right strip**: 40 x 40 x 10 mm Noctua NF-A4x10 FLX, 12 V, 32 mm hole pitch. `fan_count` is now 2. Fan #1 at X 414.3, Y 160 (unchanged), fan #2 at **X 414.3, Y 98**, below it, wholly under the notch floor so the strip is not weakened. Both are O38 with four O3.4 holes.
- **Fans run on 12 V**, plugged into the daisy-chain connector of the case's Arctic fan, two on a Noctua NA-SYC2 Y-cable. The 5 V fan and spare-Molex plan from v0.5 is **gone**. See [Fans and wiring](#fans-and-wiring).
- **Powerpole output dropped from the default build** (`pp_enable = false`). The variables stay so it can be turned back on. The **ATX breakout board is deferred**. Both are under [Optional / future ideas](#optional--future-ideas) and are not in the default BOM.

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
- **Exhaust fan openings**, in the right strip (two from v0.6, fan #2 in the upper right corner from v0.7).
- **Rear riser slot** is now 11 x 2 in (279.4 x 50.8 mm) and merges with the open notch.
- Keyboard moved 6 mm closer to the front edge (front margin 12 to 6 mm). The storage access hole moved forward and got shorter. (v0.9 moved its front edge to Y 28.)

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
| [`verify.py`](verify.py) | Run by `build.sh`: checks that the cut SVG has both fan openings and all eight fan screw holes, that the keyboard slot exists with the right size and position, , that the slot and the access hole are one merged opening, that the 8 mm front strip is intact along the whole slot, and that the plate is one connected piece at the expected positions. |
| [`render-3d.scad`](render-3d.scad) | Render helper only (not an export): adds red FAN 1 / FAN 2 rings and labels and a green keyboard-slot outline and label for the 3D picture. |
| [`export/render-3d-v10.png`](export/render-3d-v10.png) | Labelled 3D view with FAN 1 / FAN 2 rings and the keyboard-slot outline. |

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
| Exhaust fans | **Noctua NF-A4x10 FLX**, 40 x 40 x 10 mm, **12 V**, 3-pin, 4500 rpm (3700 rpm and 12.9 dB(A) with the supplied Low-Noise Adaptor), hole pitch 32 x 32 mm, 0.05 A max (0.022 A typical), $15.95 each | 2 | [Amazon B009NQLT0M](https://www.amazon.com/dp/B009NQLT0M) |
| Fan Y-cable | **Noctua NA-SYC2**, two 3-pin Y-cables, 115 mm, set of 2 | 1 set | [Amazon B00KG8KCK4](https://www.amazon.com/dp/B00KG8KCK4), $6.99 on the Amazon listing ($9.95 plus shipping at Newegg, sold by Noctua) |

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
| Power-cable notch (right edge) | X 418.15 to 438.15, Y 208.96 to 233.96 | 25 (Y) x 20 (X), R3 inner corners | **ESTIMATE** |
| Exhaust fan #1 opening | centre 414.3, 160 | O38 opening, 4 holes O3.4 at 32 mm pitch (X 398.3 / 430.3, Y 144 / 176) | **ESTIMATE** (the Noctua hole pitch, 32 mm, is from its data sheet) |
| Exhaust fan #2 opening (**upper right corner**) | centre 414.34, **260.275** | O38 opening (Y 241.275 to 279.275), 4 holes O3.4 (X 398.34 / 430.34, Y 244.275 / 276.275). Frame Y 240.275 to 280.275 | same. `fan2_x`, `fan2_y` |
| Case corner arc (not cut) | arc centre 423.15, 280.275, radius 12, from (435.15, 280.275) round to (423.15, 292.275) | wall inset 3 from the plate edge | **ESTIMATE** (`case_corner_r`, `case_wall_inset`) |
| **Merged keyboard opening** (keyboard slot + storage access hole + riser slot) | Slot part X 69.85 to 368.30, Y 8.00 to 20.70. Hole part X 99.075 to 339.075, Y 20.70 to 87.15. Upper part (riser slot) X 79.375 to 358.775, Y 87.15 to 137.95. It runs into the U-notch above Y 117.475. | Slot 298.45 x 12.7 (R2 ends, R2 on the plate corners at the step). Hole part 240 wide. Upper part 279.4 x 50.8, front corners R3 (R2 minimum). Steps: 29.2 mm per side at Y 20.7 (the keying) and 19.7 mm per side at Y 87.15 | Widths: **ESTIMATE** (hole), owner's size (slot) with **ESTIMATE** hump outline |
| **Keyboard storage slot** (v0.9, merged with the access hole in v0.10) | centre **219.075, 14.35**, X 69.85 to 368.30, Y 8.00 to 20.70 | 298.45 x 12.7 (11.75 x 0.5 in), R2 corners (`kb_slot_*`, `kb_front_strip`, `kb_merge_web`) | Size from the owner. Position **ESTIMATE**. Width leaves only 2.5 mm (0.1 in) over a 0.4 in keyboard |
| Keyboard footprint (not cut) | X 71.08 to 367.07, Y 6 to 137.95 | 295.99 x 131.95 | Logitech data sheet. Position **ESTIMATE** |

The Ethernet keystone can be replaced by the Maixbomr panel cable with `eth_style = "panel"` (pure ESTIMATE, 25 mm hole pitch, 14.5 x 16.5 body hole).

### Collision check

Nothing overlaps. The tight spots, so you can decide:

| Spot | Margin | Comment |
|---|---|---|
| The merged opening and the open U-notch | **They overlap on purpose.** The riser part reaches 20.5 mm into the notch. | One cut-out. Below Y 117.475 it is a 279.4 mm wide, 30.3 mm deep tongue; below that, a 240 mm wide, 73.15 mm deep part. |
| Front strip (plate between the front edge and the slot) | **8.0 mm wide** (Y 0 to 8), full width | **The ONLY link between the left and right wings of the plate** (the U-notch is open to the hinge edge) over a 298 mm span. 8.0 x 3.175 mm of PETG. Supported along the front lip. **Fragile spot:** it flexes if the plate is not resting on the lip. PETG, a brace, or a wider strip (`kb_front_strip`). `verify.py` checks it and the connectivity. |
| Keyboard slot and the front edge | **8.00 mm** | At the 8 mm ideal |
| Keyboard slot and the storage access hole | **No web: one opening.** The hole (X 99.075 to 339.075) opens straight out of the slot top (Y 20.70), and the slot sticks out 29.2 mm past each side of it. The plate ledge beside the hole at the steps is 29.2 mm wide at Y 20.7 | The step is the keying |
| Keyboard slot and the left and right edges | **69.85 mm** each side | |
| Keyboard slot and the riser slot / open notch | 66.5 mm (riser slot front edge Y 87.15) | |
| Keyboard slot and the ports, power button (X 23.8, Y 131), fans, power notch | 100 mm or more | The slot is in front of all of them (fan #1 frame bottom Y 140, button hole bottom Y 122.9, ports and keystone pockets Y 140 and up). No overlap with the keystone relief or nut traps (all rear pockets are Y 120 and up) |
| Keyboard slot and the keyboard length | slot 298.45 mm, keyboard 295.99 mm: **1.2 mm** of play at each end | Along X |
| Plate left of the opening | 69.85 mm (Y 8 to 20.7, slot end), 99.1 mm (Y 20.7 to 87.15), 79.4 mm (Y 87.15 to 117.5), then the 47.6 mm strip | Solid, no thin web apart from the front strip. |
| Plate right of the opening | 99.1 mm, 79.4 mm, then 47.6 mm (27.6 mm at the power notch) | Same. |
| Keyboard support (laid flat) | The keyboard's front edge (footprint Y 6 onward) rests on only **2 mm** of the front strip (Y 6 to 8). The rest of its front edge hangs over the slot. It sits on a 28 mm ledge on each side (X 71.08 to 99.075, Y 20.7 to 87.15), plus 8.3 mm side ledges up to Y 117.5 | Laid flat, the keyboard bridges the slot and the opening between the side ledges. It is rigid, so this should still be fine. Check the rocking. |
| Keyboard overhang | **The keyboard's rear 20.5 mm (and its raised hump) hangs over the opening.** | Front margin is 6 mm (was 12 in v0.2). |
| Keying features | Keyboard footprint unchanged. The step at Y 87.15 and the side ledges are intact. `kb_rails` rails (print only, X 67.58 to 70.08 on the left and 368.07 to 370.57 on the right, Y 6 to 115.5) stand on solid plate | |
| USB 2.0 flanges and the strip edges | the hole nut traps sit **4.9 mm** from the plate's left edge and 4.9 mm from the opening | The flange is 38 mm long in a 47.6 mm strip. Tight, but the strip is a full 3.175 mm thick. |
| Neighbouring ports | 4.5 mm between keystone pockets, 8 mm keystone to DisplayPort, about 10 mm for the rest | Pitch 24 mm. |
| Button hole and the left edge / opening | **15.7 mm each side** (strip 47.625, hole O16.2). 14.8 mm each side to the 18 mm head | Well above `min_web` |
| Button hole and the USB 2.0 above it | **10.3 mm** to the flange outline (USB at Y 155, button at Y 131), 11.8 mm to the body cutout, 9.4 mm to the head circle | Well above `min_web` (3) |
| Top port (Ethernet pocket) and the top edge | 10.5 mm | |
| Fan holes and the strip edges | 6.1 mm each side (4.8 mm beside each O38 opening) | A 40 mm fan is the largest that fits in the 47.6 mm strip. Same for fan #1 and #2. Bigger fans need a different spot (see open questions). |
| Fan #1 and fan #2 | **62.3 mm** of plate between the O38 openings (Y 179 to 241.275), carrying only the power notch | |
| Fan #2 and the power-cable notch | **7.6 mm** from the opening to the notch corner (X 418.15, Y 233.96) | Above `min_web` (3). The notch is X 418.15 to 438.15, Y 208.96 to 233.96 |
| Fan #2 and the top (hinge) edge | **16.0 mm** from the opening (Y 279.275) to the plate top (Y 295.275). Frame top 15 mm | Above the 8 mm aim |
| Fan #2 and the case corner arc | **9.9 mm** from the opening and **4.6 mm** from the nearest screw hole (the upper right one, X 430.34, Y 276.275, to the arc end at 435.15, 280.275). The whole 40 mm frame stays below the arc start (Y 280.275) | Both above `min_web`. **Frame to the assumed straight wall (X 435.15): 0.8 mm, opening 1.8 mm, nearest hole 3.1 mm** if the 3 mm inset is real (opening 1.8 mm for fan #1 too). ESTIMATE, measure the case |
| Right strip strength | Through either fan centre: 2 x 4.8 mm of plate, which is about **49 %** of the in-plane bending stiffness of a solid 47.6 mm strip (ESTIMATE from a rib calculation). Beside the power notch 27.6 mm of 47.6 mm remains | In v0.6 fan #2 sat in the plate body. Now it is in the finger, so the finger has three weak sections (fan #1, the power notch, fan #2). Fan #2 is near the free tip and carries little bending load. See the finger row below |
| Power notch and fan #1 / fan #2 | 29 mm of plate between the notch and the fan #1 frame. 7.6 mm between the notch corner and the fan #2 opening (6.3 mm to its frame, which is X 394.34 to 434.34, Y 240.275 to 280.275) | |
| Power notch and the opening | 27.6 mm of plate left | The right strip is 47.6 mm wide, so this is a 27.6 mm strip beside the notch. |
| Right strip as a whole | 177.8 mm long, 47.6 mm wide, 27.6 mm at the notch | **Fragile.** It is a long free-standing finger beyond the front body of the plate, now with fan #2 near its tip: the tip beyond the notch (Y 234 to 295) hangs on 27.6 mm of plate, then two 4.8 mm webs beside fan #2. It rests on the case lip. Printed in PETG it will flex. Consider a brace if it feels weak, or print it two layers thick. |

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
| Powerpole (OFF by default) | `pp_enable` (false), `pp_count`, `pp_style` ("round" or "slot"), `pp_hole_d`, `pp_slot_w`, `pp_slot_h`, `pp_mount_d`, `pp_mount_pitch`, `pp_slot_rot`, `pp_x_in`, `pp_y`, `pp_pitch` | false, 1, "round", 28.6, 14, 26, 3.4, 36, 0, 23.8, 55, 34 |
| Power notch | `pn_w`, `pn_d`, `pn_y`, `pn_r` | 25, 20, 221.5, 3 |
| Fan(s) | `fan_count`, `fan_size`, `fan_pitch`, `fan_open_d`, `fan_screw_d`, `fan_x`, `fan_y0`, `fan2_x`, `fan2_y` | **2**, 40, 32, 38, 3.4, strip centre (414.34), 160, strip centre (414.34), `case_cy - fan_size/2` = 260.275 |
| Case corner keep-out | `case_corner_r`, `case_wall_inset` | 12, 3 (both ESTIMATE) |
| Keyboard | `kb_w`, `kb_d`, `kb_h`, `kb_front_margin`, `kb_rails` | 295.99, 131.95, 20.97, 6, false |
| Riser slot | `riser_slot`, `riser_len`, `riser_wid`, `riser_rear_inset` | true, 279.4, 50.8, 0 |
| Access hole (merged) | `access_hole`, `merge_access_riser`, `access_w`, `access_y`, `access_r` (`access_d` only when not merged) | true, true, 240, **28**, 8 |
| Keyboard storage slot | `kb_slot_enable`, `kb_slot_w`, `kb_slot_l`, `kb_slot_x`, `kb_slot_y`, `kb_slot_r` | true, 12.7, 298.45, `plate_w / 2` (219.075, the slot centre), `kb_front_strip + kb_slot_w / 2` = 14.35 (the slot centre, derived; a number overrides), 2 |
| Slot front strip and merge (v0.10) | `kb_front_strip`, `kb_merge_web` | 8, true. `kb_merge_web = false` keeps the web and uses `access_y` (28) |

Fan sizes: 40 mm = 32 mm pitch, 60 = 50, 80 = 71.5, 92 = 82.5, 120 = 105. Fan #1 is at (`fan_x`, `fan_y0`) and fan #2 at (`fan2_x`, `fan2_y`); override `fan2_y` with a number to move it. The script prints a warning if a fan opening is within `min_web` of the plate edges, the other fan, the power-cable notch or the case corner arc, if a fan crosses the notch floor, or if a frame corner would hit the arc.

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

## Fans and wiring

Both exhaust fans sit in the **right strip**. Two **Noctua NF-A4x10 FLX** fans (40 x 40 x 10 mm, **12 V**, 3-pin), joined with one **Noctua NA-SYC2** Y-cable (a pack of two, one is enough), plug into the **daisy-chain connector of the case's Arctic fan** (ARCTIC P12 Pro PST). That connector passes 12 V. Route it and the Y-cable beneath the bezel to both fans. There is no hole in the plate for it.

> **WARNING: use the 12 V fans only.** The earlier plan named the 5 V Noctua NF-A4x10 (B00NEMGCIA). A **5 V fan would be damaged** on a 12 V daisy-chain and **must not be used**. Check the label on each fan before connecting. The FLX 12 V fan's rating is 12 V (8 V start, 13.2 V maximum).

1. **Mount both fans** on the plate over the two O38 openings with the supplied screws (4 per fan, 32 mm pitch). Set the airflow direction so both exhaust (blow out of the case): the Noctua arrow marks on the frame show the flow direction. The anti-vibration mounts supplied with the fan are optional.
2. **Y-cable:** plug both fans into one NA-SYC2 Y-cable (two 3-pin plugs to one 3-pin plug), then the single end into the Arctic daisy-chain connector. The Arctic fan's connector is a 4-pin socket (a 3-pin plug fits it: GND, +12 V and tach, no PWM). The two fans then run at full speed on 12 V.
3. **Low-noise adapter:** each FLX comes with a Low-Noise Adaptor (L.N.A.). Fitted in series, it slows the fan from 4500 rpm to 3700 rpm and from 17.9 to **12.9 dB(A)** (airflow 8.2 to 6.6 m3/h each). Use it for near-silent running.
4. **Power draw:** each fan is rated **0.05 A max** (0.022 A typical). Two fans are 0.10 A max. The Arctic P12 Pro PST draws 0.33 A. Arctic's guideline is **at most 3 of their fans on a 1 A header** (the PST fans pass the header's supply along the chain). Total on the chain here is about 0.43 A max, or 0.37 A typical, which is under 1 A. **ESTIMATE:** the rating of the board's fan header that the Arctic fan plugs into is not verified. A typical fan header is 1 A or 12 W, but check it. Noctua's own note on the Y-cables is that a combined draw must stay under the header's limit (common headers support 9.6 or 12 W).
5. **Tach signal:** the NA-SYC2 sends the RPM signal of one fan back down the chain. The Arctic fan has its own tach, and the board may see two signals on one wire. If the board shows odd RPM or a fan error, remove or insulate the yellow RPM pin on the Y-cable's plug at the Arctic end (ESTIMATE, not tested).
6. **Cable routing:** the daisy-chain connector and the Y-cable are routed beneath the bezel, so the plate has no hole for them (the v0.5 to v0.7 pass-through slot was removed in v0.8).
7. **Power switch:** the latching Ulincos button (see Power switch) is separate. It switches PS_ON on the PSU, and the fans run whenever the Arctic fan's header is powered.

## Optional / future ideas

These are **not in the default BOM** and the default plate does not need them.

### Powerpole output (off by default)

`pp_enable = false` in the "OPTIONAL, OFF BY DEFAULT: POWERPOLE" block at the top of `lip-plate.scad`. Setting it to true cuts a round **O28.8** hole (1-1/8 in panel mount, e.g. Powerwerx PanelPole2) at X 414.35, Y 55, below fan #1, or a slot (`pp_style = "slot"`). `pp_count = 2` adds a second pair 34 mm toward the front. Webs with `pp_enable = true` and one pair: 9.4 mm to the right edge, 71.6 mm to fan #1's opening, 29.4 mm to the keyboard rail, 40.6 mm to the front edge. A second pair (Y 21) has 5.2 mm of plate to the first and 6.6 mm to the front edge. The variables (`pp_*`) are in the Parameters table. This is the same design as v0.5. The script warns if the cut-out gets within `min_web` of an edge, a fan opening or the keyboard rail.

### ATX breakout board (a good idea, deferred)

An ATX 24-pin breakout board inside the case could give fused 12 V (and 5 V) outputs for random power needs. Notes if it comes back:
- **Seeed Studio ATX breakout board (SKU 106990006):** 12, 5, 3.3 and -12 V on screw terminals, with a **1.25 A resettable polyfuse per rail**, so it is for small loads only (a fan, LEDs, a charger). Out of stock on the Seeed store when last checked. Size about 100 x 80 mm (ESTIMATE). It has its own on/off button and control circuit, which grounds the ATX green PS_ON wire.
- **PS_ON caution:** the board's button and the Ulincos latching button both act on PS_ON. If it is added, keep the Ulincos upstream of the breakout (spliced on the PSU's green and black wires) and leave the breakout's own button released. Never short or cross-connect PS_ON by two routes. Check with a meter first. Some PSUs also need a minimum load on the 5 V rail.
- Fuse every output. For more than about 1 A, do not run it through the polyfused board.
- Fallback boards with 5 A fuses and the Powerpole parts (Powerwerx PanelPole2, PPH-12 fuse holder) are listed under Optional / future parts in [HARDWARE.md](../../docs/HARDWARE.md).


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
8. The fan openings: 40 mm, O38 opening, M3-class screw holes, positions (Y 160 and Y 260.275). The 32 mm pitch is from the Noctua data sheet. The case corner radius (12) and wall inset (3) in the upper right. The Arctic header rating for the total fan draw (1 A assumed), and whether the tach signals conflict.
8b. The keyboard slot position (centre X 219.075, Y 14.35) and its 12.7 mm width. The 11.75 x 0.5 in size is the owner's. The width leaves only 2.5 mm (0.1 in) over a 0.4 in keyboard, so it may need **+0.5 mm or so** (`kb_slot_w`). The slot also depends on the keyboard's real thickness where it passes through the plate (see Keyboard storage). In v0.10 the web to the access hole is removed (the step at X 99.075 and X 339.075 is the keying), and the 8 mm front strip is an ESTIMATE of how thin it can be.
9. The rear riser slot's exact outline and position. The 11 x 2 in size is from the owner, but the hump's outline is not published.
10. Optional ideas only: the Powerpole position and slot-style sizes, the breakout board size (about 100 x 80 mm) and fuse ratings. They are off by default.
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

### Keyboard storage slot (v0.9)

The Logitech MX Keys Mini (about 11.6 x 5.0 x 0.4 in, owner's numbers) overlaps the case by about 5/8 in when parked beside it, so it can be stored **standing on its long edge** in the slot (`kb_slot_*`), with about 0.5 in above the plate. The slot is 12.7 mm wide and 298.45 mm long, and its end clearance is 1.2 mm.

- **Clearance in the slot (ESTIMATE):** 12.7 mm over a 0.4 in (10.2 mm) keyboard leaves 2.5 mm (0.1 in) of play. The tolerance is tight for a printed part (printed parts run 0.2 to 0.4 mm small in holes), so add about **+0.5 mm** to `kb_slot_w` if it binds. The data sheet says the keyboard is up to 20.97 mm thick at the rear hump, so which edge goes down matters. Stand it with the **hump (rear) edge down** and the thin front (spacebar) edge up, and check the thickness where the slot meets it, about 0.5 in from the top edge. If that part is thicker than 12.7 mm, the slot must be wider.
- **Depth below the plate:** the keyboard is 131.95 mm (5.2 in) deep, so with 0.5 in above the plate it stands about **4.5 to 4.7 in below the plate**. Check there is free space for it inside the case (under the plate, beside the BC-250 case, the PSU and the cables) and that it does not touch anything.
- **Stiffness:** with the web gone, the **8.0 x 3.175 mm front strip is the only link between the two wings** over a 298 mm span. Print the plate in **PETG** (not PLA), keep it resting on the case lip, and add a brace under the front edge, raise `kb_front_strip`, or use thicker stock for the front. A laid-flat keyboard now bridges the slot, with less support under its front edge.
- **Not cut in the keystone relief:** the slot is a plain through-cut, with no pocket.
- **Merged since v0.10:** the slot and the access hole are one stepped opening (`kb_merge_web = true`). Set it to false for the v0.9 plate.
- Set `kb_slot_enable = false` for the v0.8 plate.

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
7a. Stand the keyboard on its long edge in the keyboard slot, hump edge down. It should slide in and out without forcing, and about 0.5 in should stick up. Check the free depth below the plate (the keyboard goes about 4.5 in down). If it binds, raise `kb_slot_w` by 0.5 mm. Check the step at X 99.1 and X 339.1 (Y 20.7) against the keyboard's riser / battery, and flex the front strip by hand: it should not twist.
8. Route the AC cord through the power notch and mount both fans. Check the fan holes against the real Noctua fans, and that the Y-cable reaches both fans beneath the bezel.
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
5. **Webs:** the thinnest plate left between openings is 4.8 mm beside each fan opening and 4.9 mm beside the USB 2.0 nut trap (print only). A cut plate has no nut traps, so the plate beside the USB 2.0 screw holes is about 7 mm. For laser acrylic keep webs at 1.5 times the thickness or more (about 4.8 mm at 1/8 in). `min_web` (default 3) only triggers console warnings.

### Which ports work at which thickness

| Thickness | Keystone jacks (Ethernet, 2 x USB 3.0) | Panel ports (2 x StarTech USB 2.0, DisplayPort) | Power button and fans |
|---|---|---|---|
| 1.5 to 1.6 mm (16 ga steel, aluminum sheet) | Work as cut | Work. The 6.5 mm StarTech screws leave plenty of thread | Work |
| 3 mm (1/8 in acrylic, 3 mm ply, 3 mm aluminum) | **Do not latch** in a plain hole. Use the two-layer stack (1.6 mm top sheet from `cut`, backer from `backer`) or print | Work with 4-40 x 10 mm screws (the supplied screws are too short for a 3 mm plate plus the 3 mm flange) | Work |
| 3.175 mm plate printed | Work with `keystone_relief = true` | Work with `nut_traps = true`, or with longer screws | Work |

## Open questions

1. **Which edge is "left"?** This design assumes the left edge as seen by the user sitting at the front. If the plate is viewed from the hinge side, mirror it.
2. **Do the ports face up through this flat plate**, or do the real ports go in the vertical bezels beside it? In this plate they point straight up, from a 47.6 mm strip.
3. **Which way does the nyacom case face, and where is its exhaust?** The two fans sit in the right strip near the PSU end. If they should be elsewhere, or bigger than 40 mm, they need a different spot. A 60 mm fan does not fit the strip.
4. **Is the right strip strong enough?** It is a long 47.6 mm finger. Keep it, brace it, or narrow the opening.
5. **Keyboard retention method**, and whether it is acceptable for the keyboard's rear 20.5 mm to overhang the opening.
6. **Ethernet: keystone or the Maixbomr panel cable?** The default is a keystone.
7. **Arctic header rating.** What current can the Arctic fan's header supply? About 0.43 A max is on the chain (ESTIMATE 1 A header).
8. **Daisy-chain connector:** is it a 3 or 4-pin connector? Does the tach signal need to be cut?
9. **How will it be made, and on what printer or machine?** The plate does not fit a 350 mm bed. Say if you want a split into two or three pieces, and your kerf and bit size for a cut version.
10. **Case corner radius and wall inset (upper right).** What is the inside radius of the case wall corner, and how far is the inner wall from the plate edge? The defaults (12 and 3, `case_corner_r`, `case_wall_inset`) are guesses. With an inset of 3 the 38 mm opening is only 1.8 mm from the wall. If the wall is closer to the plate edge, fan #2 (and fan #1) may need to move left, but the 47.6 mm strip leaves no room to move a 40 mm fan sideways.
11. **Keyboard slot fit:** what is the real keyboard thickness where it passes through the plate (about 0.5 in below its top edge), which edge goes down, and is there 4.5 to 4.7 in of free depth below the plate inside the case? Is 12.7 mm enough, or should the slot be 13.2 mm?
12. **What does "keyed to 1 inch for 11 7/8" mean?** The owner first said the slot must be "keyed" to 1 inch for 11 7/8 in for the keyboard riser / battery, then said the overall length stays 11.75 in (298.45 mm), then scribbled out the web between the slot and the access hole (see the v0.9 render) and said "if you remove that with the right measurements it should work". v0.10 does that: the merged opening IS the key, 1 in or more deep behind the slot. Open: (a) is 11 7/8 in (301.6 mm) a length, a typo or a rough number? (b) must the wide part behind the slot be limited to about 1 in deep (Y 20.7 to 46.1), rather than the whole 240 mm wide access hole? (c) is the keyboard's riser / battery bump at one end only (a keyed slot, wider at one end)? A separate variant with a 1 in wide, 100 mm long keyed end exists in the working files, not in this release.
