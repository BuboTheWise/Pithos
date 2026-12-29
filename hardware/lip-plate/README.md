# Pithos lip plate (fit-test v0.13)

**Accessibility is a priority.** Print the [180 mm set](stl/180mm/) unless you choose a larger bed on purpose. The chooser is [../PRINT-GUIDE.md](../PRINT-GUIDE.md).

A flat 1/8 in plate, 3D printed or cut from sheet, that sits on the inner lip of the Koah 18x14x7 case. [nyacom](https://github.com/nyacom)'s [BC-250 case](../../third_party/nyacom-bc250-case/) stands in an **open U-shaped notch** along the hinge edge, the ports and power button are in the upper-left strip, an **IEC C14 inlet hole** and **two fan openings** are on the right, and the keyboard rests at the front. This version is for checking fit. The same file builds the printed version and the flat cut version (see [Fabrication](#fabrication)).

**Status:** nothing here is measured. The parts are chosen but not in hand yet. Every value marked **ESTIMATE** is a best guess from a datasheet or a typical spec. Edit the named parameters at the top of [`lip-plate.scad`](lip-plate.scad).

![Preview](export/preview.png)

## Intended use: server mode and detachable monitor

*This describes how the system can be used. It is intent, not a specification or a promise, and it needs no change to the plate design.*

The ARZOPA portable monitor is meant to be **removable**. It is magnet-mounted to the lid of the Koah case (see the magnet notes in [`docs/HARDWARE.md`](../../docs/HARDWARE.md)). When the system is not in use it is stored in its own **sleeve case** (BOM row 33), **with the screen facing the lid side of the case** so the screen is protected, and **together with all of its cables**, so it can be grabbed easily or set up on the lid. Where exactly the sleeve sits in the case is left to the builder.

That gives a Pithos box three ways to run:

- **Headless server.** The BC-250 runs its local AI and knowledge services and is reached over the network. No screen is needed, so the monitor stays in its sleeve.
- **Server with a borrowed screen.** When someone wants a screen, they take the monitor out of its sleeve and use it with a laptop to interact with the system.
- **Clamshell cyberdeck.** The monitor goes back on the lid, with the keyboard on this plate, for the all-in-one mode.

Which cables to use depends on the ports of the laptop or board and of the monitor. Running the monitor from a laptop over a single cable is **not verified here**.

The plate is the same in every mode: the keyboard slot, ports, fans and inlet do not change.

## What changed in v0.12

- **Split prints for smaller beds.** The one-piece STL is unchanged. Two extra print sets come from the same source:
  - **Two halves**, cut at `split_x` (default plate centre) through the thin 8 mm front strip. That strip is the only place the left and right wings meet.
  - **Four quarters**, same front-strip cut plus a second cut at `split_y` (default `open_y - 10` = 107.475 mm). The hinge side is an open U, so there is no rear strip to cut. The second cut sits 10 mm below the notch floor, where each side is still a wide ledge, and it keeps the finger-key pockets clear of the power-button hole.
- **Joint:** a flush bowtie (butterfly) key dropped in from the top, plus 1.75 mm filament pins through the key wings. `print_tol` defaults to 0.20 mm and is added to the pockets and pin holes. The plate is 3.175 mm thick, so M3 heat-set inserts do not fit. A male dovetail on the part would make a half wider than 219 mm; the separate keys keep every piece inside the original outline. The joints sit on the front strip and on the side ledges. They do not cut the lid-facing outline, the magnet positions on the lid, the keystone pockets, or the port and fan holes.
- **Bed fit, from the exported bounding boxes:**
  - One piece: 438.150 x 295.275 mm. Needs a bed of about 440 x 300 mm.
  - Each half: 219.075 x 295.275 mm. Fits a 300 mm bed. Does **not** fit 180, 220, or 256 mm beds, because the plate is 295.275 mm deep.
  - Quarters 1 and 2 (front): 219.075 x 107.475 mm. Quarters 3 and 4 (fingers): 79.375 x 187.800 mm. The set fits a 220 mm bed with almost no spare room (219.075 mm). A 256 mm bed is the comfortable choice. A 180 mm or 120 mm bed cannot take these four pieces: half of 438.15 mm is already 219.075 mm.
- `build.sh` and the Makefile export the split STLs, the keys, the preview PNGs, and run `verify_split.py` (manifold + bounding box + bed fit).

## What changed in v0.11

- **The power-cable notch is replaced by a panel-mount IEC C14 inlet** (`c14_*`), as the owner approved. A **closed** rectangular hole **27.2 x 19.7 mm** (data sheet 27.0 +0.2 x 19.5 +0.2, cut at the top of the tolerance) with **two O3.5 holes on 40 mm centres** along its long axis, centred on the hole. Part: uxcell B0FC5QWD5K, a screw-mount C14 inlet (Schurter 6061 series data sheet), flange about 50 x 30 mm.
- **It fits the strip as a closed hole, turned so the 50 mm flange runs along Y** (`c14_rot = 90`): the right strip is only 47.6 mm wide, so a flange along X (50 mm) would hang over both edges (the build warns, `c14_rot = 0`). With the long axis along Y the flange is 30 mm wide across the strip, 8.8 mm from each edge.
- **Position: centre X 414.34 (strip centre), Y 210.14**, halfway between the two fan frames. The old notch position (Y 221.5, "middle of the upper half") does not work: the 50 mm flange and the lower screw hole would run into fan #2 (the build warns). Cut-out X 404.49 to 424.19, Y 196.54 to 223.74. Screw holes at (414.34, 190.14) and (414.34, 230.14).
- **Webs (all at least 5 mm):** cut-out to the plate edge and the open notch **13.96 mm**, screw holes to the edges 22.06 mm, flange to the edges 8.81 mm; cut-out to the fan openings 17.5 mm; screw holes to the fan openings **9.39 mm** and to the fan screw holes 17.9 mm; **flange to the fan frames 5.14 mm** (the tightest; the flange is a reference outline, it is not cut); flange to the case corner arc: far (the flange top is at Y 235.1, the arc starts at Y 280.3); to the access hole: far. The screw holes are 4.65 mm from their own cut-out ends, which is fixed by the data sheet.
- **Strip strength gets better, not worse:** the old notch left a 27.6 mm strip. The C14 hole leaves **two 13.96 mm ribs**, about 93 % of the in-plane bending stiffness of a solid strip (ESTIMATE). The weakest sections of the right finger are now only the two fan openings (2 x 4.8 mm). The notch floor and the 27.6 mm neck are gone.
- **The old notch is kept as an option:** `pn_enable = true` (and `c14_enable = false`; the build warns if both are on) brings back the 25 x 20 notch at Y 221.5.
- `verify.py` now checks the C14 hole (one closed 19.7 x 27.2 contour, two O3.5 holes on 40 mm centres), that the plate edge is unbroken beside it (no notch), the webs to the fans and edges, and the corner keep-out. The plate is still **one connected piece** (flood fill on a 0.5 mm grid, left and right wings joined by the front strip). The cut file has **27** closed contours (24 before: the notch was part of the outline, the C14 adds three).
- Everything else is unchanged: both fans, the merged keyboard slot, the corner keep-out.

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


- **Open area for the BC-250 case.** A U-shaped notch from the hinge-side edge, 13.5 x 7 in (342.9 x 177.8 mm), centred left to right. It is open to the edge, not an enclosed hole. For reference, [nyacom's case](../../third_party/nyacom-bc250-case/), measured from its STLs, is 339 x 175 mm (length x width) ([repo notes](../../docs/archive/closed-case-apache-nyacom/HARDWARE-SINGLE.md)), so it clears the opening by about 2 mm per side if it lies flat. The opening does not depend on those numbers.
- **Port column rotated 90 degrees** and moved into the upper-left strip (47.6 mm wide). Seven items, evenly spaced 24 mm apart: Ethernet, 2 x USB 3.0, DisplayPort, 2 x USB 2.0, and the power switch.
- **Power button hole** (16 mm, see Power switch).
- **Power-cable notch** in the right edge, in the middle of the high-Y half (v0.3 to v0.10; replaced by the C14 inlet in v0.11).
- **Exhaust fan openings**, in the right strip (two from v0.6, fan #2 in the upper right corner from v0.7).
- **Rear riser slot** is now 11 x 2 in (279.4 x 50.8 mm) and merges with the open notch.
- Keyboard moved 6 mm closer to the front edge (front margin 12 to 6 mm). The storage access hole moved forward and got shorter. (v0.9 moved its front edge to Y 28.)

## Files

| File | What it is |
|---|---|
| [`lip-plate.scad`](lip-plate.scad) | Parametric OpenSCAD source. All dimensions are named parameters at the top. |
| [`lip-plate-split.scad`](lip-plate-split.scad) | Split, quarter, key, and assembly geometry. Included by `lip-plate.scad`. Unused by the one-piece `view="3d"` export. |
| [`export/lip-plate.stl`](export/lip-plate.stl) | The slab with the rear pockets (keystone relief and nut traps). For printing. |
| [`export/lip-plate-split-left.stl`](export/lip-plate-split-left.stl), [`-right.stl`](export/lip-plate-split-right.stl) | Two-piece print. Cut at `split_x` through the front strip. |
| [`export/lip-plate-quarter-1.stl`](export/lip-plate-quarter-1.stl) … [`quarter-4.stl`](export/lip-plate-quarter-4.stl) | Four-piece print. 1 front-left, 2 front-right, 3 left finger (ports and switch), 4 right finger (fans and C14). |
| [`export/lip-plate-key-front.stl`](export/lip-plate-key-front.stl), [`lip-plate-key-finger.stl`](export/lip-plate-key-finger.stl) | Bowtie keys. Print one front key, and four finger keys for the quartered plate. |
| [`export/lip-plate-s180-1.stl`](export/lip-plate-s180-1.stl) … [`s180-7.stl`](export/lip-plate-s180-7.stl) | 180 mm set. Seven pieces, each at most 170 x 170 mm. The same files are grouped in [`stl/180mm/`](stl/180mm/). |
| [`stl/180mm/`](stl/180mm/), [`stl/256mm/`](stl/256mm/), [`stl/300mm/`](stl/300mm/), [`stl/one-piece/`](stl/one-piece/) | Bed-size folders. Each folder has the pieces and keys for that choice. |
| [`export/preview-split-*.png`](export/preview-split-left.png), [`export/preview-quarter-*.png`](export/preview-quarter-1.png) | Split halves, quarters, and assembled joints. |
| [`export/lip-plate-cut.dxf`](export/lip-plate-cut.dxf), [`.svg`](export/lip-plate-cut.svg) | **Single-layer through-cut profile**, 1:1 in mm: outline, U-notch, merged opening, ports, screw holes, switch, fans, C14 inlet. 19 closed contours, no islands. For laser, CNC, waterjet, or a paper template. |
| [`export/lip-plate-keystone-relief.svg`](export/lip-plate-keystone-relief.svg) | Outline of the rear pockets (keystone relief and nut traps), 1:1 in mm. Only for printing or a two-layer stack. |
| [`export/lip-plate-backer.dxf`](export/lip-plate-backer.dxf), [`.svg`](export/lip-plate-backer.svg) | Backer sheet for a two-layer stack: the cut profile with the pockets cut through. |
| [`export/preview.png`](export/preview.png) | Labelled top view. |
| [`preview.py`](preview.py), [`preview_split.py`](preview_split.py), [`build.sh`](build.sh), [`Makefile`](Makefile) | `build.sh` (or `make`) rebuilds everything in `export/`. `preview.py` draws the one-piece preview. `preview_split.py` renders the split PNGs. |
| [`verify.py`](verify.py) | Run by `build.sh`: checks that the cut SVG has both fan openings and all eight fan screw holes, that the keyboard slot exists with the right size and position, , that the slot and the access hole are one merged opening, that the 8 mm front strip is intact along the whole slot, and that the plate is one connected piece at the expected positions. |
| [`verify_split.py`](verify_split.py) | Run by `build.sh`: checks that every print STL is watertight, matches the documented bounding box, and reports fit on 120 / 180 / 220 / 256 / 300 mm beds. |
| [`render-3d.scad`](render-3d.scad) | Render helper only (not an export): adds red FAN 1 / FAN 2 rings and labels and a green keyboard-slot outline and label for the 3D picture. |
| [`export/render-3d-v11.png`](export/render-3d-v11.png) | Labelled 3D view with FAN 1 / FAN 2 rings, keyboard-slot outline, and C14 inlet. |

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
| Power inlet | **uxcell** IEC C14 panel-mount power inlet, screw-mount flange (Schurter 6061 style), cut-out 27.0 x 19.5 mm (cut at 27.2 x 19.7), holes 40 mm apart | 1 | [Amazon B0FC5QWD5K](https://www.amazon.com/dp/B0FC5QWD5K), $9.29 |
| Power inlet (optional alternative) | **Schurter 6162.0159** C14 panel inlet, screw-mount flange | 1 (optional) | [Amazon B00DEFIQ3G](https://www.amazon.com/dp/B00DEFIQ3G), $6.19 |
| Keyboard | **Logitech MX Keys Mini for Business** (part 920-010594). Same keyboard as the MX Keys Mini; the box includes a Logi Bolt USB-A receiver. USB-C is **charge-only**. The receiver is what types at LUKS, BIOS/UEFI, boot menus, and GRUB | 1 | [Logitech](https://www.logitech.com/en-us/products/keyboards/mx-keys-mini-for-business.920-010594.html), $109.99 (Graphite, US page, 2026-12-06). Also [Amazon B09F94HTFY](https://www.amazon.com/dp/B09F94HTFY). Alternate: standard MX Keys Mini, [Amazon B098JCTY32](https://www.amazon.com/dp/B098JCTY32), $75.99. It is [Logi Bolt-compatible](https://support.logi.com/hc/en-us/articles/4409094334231-Specification-MX-Keys-Mini) but the box has no receiver, so pre-boot use needs the next row |
| Keyboard receiver (BOM row 32) | **Logitech Logi Bolt USB receiver**, model **956-000008** (USB-A), Black/Green. Only for the standard MX Keys Mini. The Business keyboard already includes one | 0 on the primary path | [Amazon B07W6HCKMM](https://www.amazon.com/Receiver-Logitech-W126584295-Black-Green/dp/B07W6HCKMM), $15.92 as seen Dec 3 2026 (sold by InfiniteTech, ships from Amazon). Plug it into a **USB-A port on the BC-250**. It is **not Unifying-compatible**. **Not confirmed at a Linux LUKS prompt specifically**, so keep any wired USB keyboard as a fallback. Linux pairing: `solaar pair`, hold an unused Easy-Switch key for 3 seconds, type the passkey shown. Alternatives: Logi Bolt **USB-C** receiver 956-000156 ([B0F9DWFSHP](https://www.amazon.com/dp/B0F9DWFSHP), $14.95), Logi Bolt USB-A 956-000007 ([B09JL9Y1WS](https://www.amazon.com/dp/B09JL9Y1WS), about $14) |
| Mouse | **Logitech M350s Pebble 2** Bluetooth wireless mouse, black, model 910-007168. Slim, quiet clicks (Silent Touch), 1 AA battery (included), Easy-Switch between 3 Bluetooth devices | 1 | [Amazon B0BT4GFFGR](https://www.amazon.com/dp/B0BT4GFFGR), $24.99 as seen Dec 3 2026 (sold and shipped by Amazon, in stock). Bluetooth only: used with the keyboard. The mouse is not needed at the LUKS prompt |
| Monitor sleeve (BOM row 33) | **ARZOPA 16.1 in portable monitor sleeve bag**, PU leather, grey, tight closure. The storage home of the detachable monitor and its cables (see Intended use) | 1 | [Amazon B0CFQW6T57](https://www.amazon.com/dp/B0CFQW6T57), $19.99 as seen Dec 3 2026. The listing says it is for portable monitors under 16.1 in, including the ARZOPA S1 Table, A1, Z1C, Z1FC and Z1RC. The monitor goes in with its screen toward the lid side of the case, and its cables are kept in or with the sleeve |

Set `eth_style = "keystone"` (default) or `"panel"` in `lip-plate.scad`. The Maixbomr listing gives **no flange or hole sizes**, so the `"panel"` option is a pure ESTIMATE until the part arrives. The angle style (Right, Down, Up) only changes where the cable goes, not the cutout.

The test plate is one **1/8 in (3.175 mm)** acrylic or similar sheet, **17-1/4 × 11-5/8 in**. Panel screws are **4-40 × 6.5 mm** (supplied with each StarTech cable); use **4-40 × 10 mm** if those are short, with **4-40 hex nuts** in the rear traps. Case magnets are in [HARDWARE.md](../../docs/HARDWARE.md). The keyboard and Logi Bolt receiver are listed here and as rows 9 and 32 there.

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
| **IEC C14 panel inlet** (right strip, closed hole, v0.11) | centre **414.34, 210.14**. Cut-out X 404.49 to 424.19, Y 196.54 to 223.74. Screw holes at (414.34, 190.14) and (414.34, 230.14) | 19.7 (X) x 27.2 (Y) cut-out, R2 corners; 2 x O3.5 on 40 mm centres along Y; flange about 50 x 30 (reference only) (`c14_*`) | Cut-out and holes from the Schurter 6061 data sheet. Position and flange size **ESTIMATE** |
| Old power-cable notch (off by default) | X 418.15 to 438.15, Y 208.96 to 233.96 (`pn_enable = true`) | 25 (Y) x 20 (X), R3 inner corners | **ESTIMATE** |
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
| Keyboard slot and the ports, power button (X 23.8, Y 131), fans, C14 inlet | 100 mm or more | The slot is in front of all of them (fan #1 frame bottom Y 140, button hole bottom Y 122.9, ports and keystone pockets Y 140 and up). No overlap with the keystone relief or nut traps (all rear pockets are Y 120 and up) |
| Keyboard slot and the keyboard length | slot 298.45 mm, keyboard 295.99 mm: **1.2 mm** of play at each end | Along X |
| Plate left of the opening | 69.85 mm (Y 8 to 20.7, slot end), 99.1 mm (Y 20.7 to 87.15), 79.4 mm (Y 87.15 to 117.5), then the 47.6 mm strip | Solid, no thin web apart from the front strip. |
| Plate right of the opening | 99.1 mm, 79.4 mm, then 47.6 mm (13.96 mm each side of the C14 hole) | Same. |
| Keyboard support (laid flat) | The keyboard's front edge (footprint Y 6 onward) rests on only **2 mm** of the front strip (Y 6 to 8). The rest of its front edge hangs over the slot. It sits on a 28 mm ledge on each side (X 71.08 to 99.075, Y 20.7 to 87.15), plus 8.3 mm side ledges up to Y 117.5 | Laid flat, the keyboard bridges the slot and the opening between the side ledges. It is rigid, so this should still be fine. Check the rocking. |
| Keyboard overhang | **The keyboard's rear 20.5 mm (and its raised hump) hangs over the opening.** | Front margin is 6 mm (was 12 in v0.2). |
| Keying features | Keyboard footprint unchanged. The step at Y 87.15 and the side ledges are intact. `kb_rails` rails (print only, X 67.58 to 70.08 on the left and 368.07 to 370.57 on the right, Y 6 to 115.5) stand on solid plate | |
| USB 2.0 flanges and the strip edges | the hole nut traps sit **4.9 mm** from the plate's left edge and 4.9 mm from the opening | The flange is 38 mm long in a 47.6 mm strip. Tight, but the strip is a full 3.175 mm thick. |
| Neighbouring ports | 4.5 mm between keystone pockets, 8 mm keystone to DisplayPort, about 10 mm for the rest | Pitch 24 mm. |
| Button hole and the left edge / opening | **15.7 mm each side** (strip 47.625, hole O16.2). 14.8 mm each side to the 18 mm head | Well above `min_web` |
| Button hole and the USB 2.0 above it | **10.3 mm** to the flange outline (USB at Y 155, button at Y 131), 11.8 mm to the body cutout, 9.4 mm to the head circle | Well above `min_web` (3) |
| Top port (Ethernet pocket) and the top edge | 10.5 mm | |
| Fan holes and the strip edges | 6.1 mm each side (4.8 mm beside each O38 opening) | A 40 mm fan is the largest that fits in the 47.6 mm strip. Same for fan #1 and #2. Bigger fans need a different spot (see open questions). |
| Fan #1 and fan #2 | **62.3 mm** of plate between the O38 openings (Y 179 to 241.275), carrying the C14 inlet | |
| C14 inlet and the fans | cut-out **17.5 mm** from each fan opening. Screw holes **9.39 mm** from the nearest opening, 17.9 mm from the nearest fan screw hole. Flange (50 x 30, not cut) **5.14 mm** from each fan frame | At least `c14_min_web` (5) everywhere |
| C14 inlet and the plate edges | cut-out **13.96 mm** from the right edge and from the open notch, screw holes 22.06 mm, flange 8.81 mm | The inlet is centred in the 47.6 mm strip. A closed hole, not a notch |
| C14 inlet and the case corner arc / access hole | far: flange top Y 235.1 vs arc start Y 280.3; the access hole is at the front (Y 8 to 87) | No conflict |
| Fan #2 and the top (hinge) edge | **16.0 mm** from the opening (Y 279.275) to the plate top (Y 295.275). Frame top 15 mm | Above the 8 mm aim |
| Fan #2 and the case corner arc | **9.9 mm** from the opening and **4.6 mm** from the nearest screw hole (the upper right one, X 430.34, Y 276.275, to the arc end at 435.15, 280.275). The whole 40 mm frame stays below the arc start (Y 280.275) | Both above `min_web`. **Frame to the assumed straight wall (X 435.15): 0.8 mm, opening 1.8 mm, nearest hole 3.1 mm** if the 3 mm inset is real (opening 1.8 mm for fan #1 too). ESTIMATE, measure the case |
| Right strip strength | Through either fan centre: 2 x 4.8 mm of plate, which is about **49 %** of the in-plane bending stiffness of a solid 47.6 mm strip (ESTIMATE from a rib calculation). Through the C14 hole two 13.96 mm ribs remain, about 93 % (ESTIMATE) | The finger has two weak sections (fan #1 and fan #2). The old 27.6 mm notch neck is gone. Fan #2 is near the free tip and carries little bending load. See the finger row below |
| C14 inlet and fan frames | 5.14 mm between the flange outline and each fan frame (Y 180 and Y 240.275) | The screw holes are 9.39 mm from the openings |
| C14 inlet and the open notch | 13.96 mm of plate between the cut-out and the open notch, 22 mm to the screw holes | The strip stays 47.6 mm wide beside the inlet apart from the hole |
| Right strip as a whole | 177.8 mm long, 47.6 mm wide, 2 x 13.96 mm ribs at the C14 hole, 2 x 4.8 mm at each fan | **Fragile.** It is a long free-standing finger beyond the front body of the plate, with three holes (fan, C14, fan). The weakest sections are the fans. It rests on the case lip. Printed in PETG it will flex. Consider a brace if it feels weak, or print it two layers thick. |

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
| C14 inlet (v0.11) | `c14_enable`, `c14_w`, `c14_h`, `c14_hole_d`, `c14_hole_pitch`, `c14_rot`, `c14_r`, `c14_flange_l`, `c14_flange_w`, `c14_min_web`, `c14_x`, `c14_y` | true, 27.2, 19.7, 3.5, 40, 90 (long axis along Y), 2, 50, 30, 5, strip centre (414.34), halfway between the fan frames (210.14) |
| Old power notch (off by default) | `pn_enable`, `pn_w`, `pn_d`, `pn_y`, `pn_r` | false, 25, 20, 221.5, 3 |
| Fan(s) | `fan_count`, `fan_size`, `fan_pitch`, `fan_open_d`, `fan_screw_d`, `fan_x`, `fan_y0`, `fan2_x`, `fan2_y` | **2**, 40, 32, 38, 3.4, strip centre (414.34), 160, strip centre (414.34), `case_cy - fan_size/2` = 260.275 |
| Case corner keep-out | `case_corner_r`, `case_wall_inset` | 12, 3 (both ESTIMATE) |
| Keyboard | `kb_w`, `kb_d`, `kb_h`, `kb_front_margin`, `kb_rails` | 295.99, 131.95, 20.97, 6, false |
| Riser slot | `riser_slot`, `riser_len`, `riser_wid`, `riser_rear_inset` | true, 279.4, 50.8, 0 |
| Access hole (merged) | `access_hole`, `merge_access_riser`, `access_w`, `access_y`, `access_r` (`access_d` only when not merged) | true, true, 240, **28**, 8 |
| Keyboard storage slot | `kb_slot_enable`, `kb_slot_w`, `kb_slot_l`, `kb_slot_x`, `kb_slot_y`, `kb_slot_r` | true, 12.7, 298.45, `plate_w / 2` (219.075, the slot centre), `kb_front_strip + kb_slot_w / 2` = 14.35 (the slot centre, derived; a number overrides), 2 |
| Slot front strip and merge (v0.10) | `kb_front_strip`, `kb_merge_web` | 8, true. `kb_merge_web = false` keeps the web and uses `access_y` (28) |
| Split prints (v0.12) | `split_x`, `split_y`, `print_tol`, `pin_d`, `key_front_*`, `key_finger_*`, `finger_key_inset`, `finger_key_pitch` | `plate_w/2`, `open_y-10`, 0.20, 1.75, front key 3.0 / 5.2 / 3.2, finger key 8 / 13 / 6, 12, 22 |

Fan sizes: 40 mm = 32 mm pitch, 60 = 50, 80 = 71.5, 92 = 82.5, 120 = 105. Fan #1 is at (`fan_x`, `fan_y0`) and fan #2 at (`fan2_x`, `fan2_y`); override `fan2_y` with a number to move it. The script prints a warning if a fan opening is within `min_web` of the plate edges, the other fan, the C14 inlet or the case corner arc, if a fan crosses the notch floor, or if a frame corner would hit the arc.

## Power switch

**Part:** Ulincos U16F5 latching push button, stainless, red LED ring, [Amazon B07FWSWTJR](https://www.amazon.com/dp/B07FWSWTJR), $8.99, seller Ulincos Direct. From the listing: 16 mm (5/8 in) mounting hole, 1 mm thread pitch (M16 x 1), head diameter 18 mm, button 9 mm, 35 mm deep including the contacts, 5 A / 250 VAC, 1NO1NC latching, IP67, rubber O-ring. The LED is 12 V 15 mA on separate lugs and is optional.

**Hole numbers:** `sw_hole_d` = 16 is the nominal thread diameter. The plate adds 0.1 mm clearance per side (`cut_clr`), so the cut hole is **16.2 mm**. `sw_head_d` = 18 is the head and is only drawn on the preview (dash-dot circle), not cut. The hole is at X 23.8, Y 131.

**Plate thickness vs thread length:** the plate is 3.175 mm (1/8 in). The nut needs the thread to stand out past the plate by at least the nut thickness. A 16 mm switch thread is typically 12 mm or more (the listing does not give the thread length, so this is an ESTIMATE), so it clears 3.175 mm with room to spare. `sw_nut_relief` stays off. It exists (print only, hex pocket under the plate, `sw_nut_af` = 19 ESTIMATE) in case the thread turns out short.

**Why latching is right:** it replaces the stock switch on [nyacom's case](../../third_party/nyacom-bc250-case/), which only shorts PS_ON (the green wire on the Apevia ATX connector) to ground. Closing PS_ON to ground turns the supply on, so a latching switch holds the supply on and off.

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


## Power inlet (IEC C14, v0.11)

The PSU is the Apevia ITX-PFC500W FlexATX supply inside [nyacom's case](../../third_party/nyacom-bc250-case/); its inlet is an IEC C14, so its cord end is a C13 connector. The plate now carries a **panel-mount C14 inlet** (uxcell B0FC5QWD5K, a Schurter 6061-style screw-mount inlet) in the right strip, so the plate has a normal mains socket and a wall cord plugs into it. The cut-out is a closed hole of 27.2 x 19.7 mm with two O3.5 screw holes 40 mm apart (c14_* parameters, position X 414.34, Y 210.14).

> **MAINS VOLTAGE HAZARD.** This wiring carries 120 / 230 V AC. Only wire it if you are confident working with mains, with the cord unplugged. Insulate every tab, keep the ground connected, and follow your local rules. If in doubt, have a qualified person do it.

- **Why a screw-mount flange:** the plate is 3.175 mm (1/8 in) thick. Snap-in C14 inlets are made for thin panels (about 1 to 2 mm) and will not hold in a plate this thick. A flange inlet is held by its two screws (M3, 3.5 mm holes, 40 mm apart), not by its snap-in clips. Use screws long enough for 3.175 mm plus the flange, and nuts or captive threads under the plate.
- **Wiring:** take a 90 degree C13 cord (the C13 end goes into the PSU inlet, as before) and cut its other end. Splice that cut end to the inlet tabs: **live and neutral to the two outer tabs, the green or green/yellow ground wire to the PE tab** (check the marking on the inlet: L, N and the earth symbol). Insulate each tab with a boot or heat shrink, and add strain relief to the cord inside the case. Keep the tabs and wires away from the fans and the plate edge.
- **Terminal type is unconfirmed:** the uxcell listing does not say whether the tabs are solder, 4.8 mm or 6.3 mm quick-connect. Check the parts when they arrive (check the Schurter 6162.0159 alternative too if you use it).
- **Depth behind the plate:** the inlet body and its tabs stand below the plate, around 20 to 30 mm (ESTIMATE, not in the listing). Check there is room inside the case, away from the keyboard slot and the fans.
- **Optional alternative:** the Schurter 6162.0159 (Amazon B00DEFIQ3G, $6.19) is another screw-mount C14 inlet. Check its cut-out against 27.2 x 19.7 before using it in place of the uxcell one.
- The old 25 x 20 notch is still in the file (`pn_enable = true`).

## Dimension sources

- **USB 2.0, StarTech USBPNLAFAM1.** [StarTech drawing](https://media.startech.com/downloads/image/USBPNLAFAMx_Diagram.pdf): flange 11.2 x 38 mm, **screw holes 30 +/- 0.3 mm apart**, 4-40 UNC screws (6.5 mm long) and nuts, 33 mm from the flange to the connector end. [Instruction manual](https://cdn3.evostore.io/documents/fusion/fus_608662_manual.pdf) shows 30 mm, 15.5 mm, 3 mm and 8 mm. [Data sheet](https://media.startech.com/cms/pdfs/usbpnlafam1_datasheet.pdf). I read 15.5 x 8 mm as the molded body's cross-section and 3 mm as the flange thickness. That is an ESTIMATE, because the drawing does not label them. The screw clearance hole of 3.2 mm is a standard size, not from the data sheet.
- **USB 3.0 keystone:** the product link could not be opened, so the standard keystone opening applies. Sources: [Delock](https://www.delock.com/infothek/Keystone_Modulabmessungen/keystone_kompatibilitaet_e.html) (14.9 x 19.2), [CommScope KJ](https://www.alldataresource.com/products/commscope-1-2291217-3-kj-series-keystone-modular-jack-8-position-category-5e-unshielded-utp-white) (14.79 x 19.31, 1.6 mm panel), [KapyCAD](https://kapycad.com/en/academy/standards/keystone-and-wall-plates) (summarizing a manufacturer drawing: body 17.45 wide over the wings, 22.1 long over the latch, latch and hook 1.6 mm apart). Typical USB 3.0 keystone listings, such as [Apoi B07XY7JMWH](https://www.amazon.com/dp/B07XY7JMWH), say they fit standard keystone plates and need about 1 in of room behind.
- **DisplayPort.** The fetched MysRuida listing (title, price, 1 ft, "Panel Mount", "Screw Panel Mount Cord") gives **no flange size or screw pattern**. The values are from comparable parts: [Delock 85123](https://www.delock.com/produkt/85123/merkmale.html) (mounting opening ca. 18 x 7 mm, screw pitch ca. 27 mm, #4-40) and [Delock 87097](https://www.delock.com/produkt/87097/merkmale.html) (M3, 27 mm screw distance). The flange outline (35 x 12 mm) is a guess and is drawn in the preview only.
- **Ethernet panel option.** [Maixbomr B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7) lists no dimensions. The 25 mm screw pitch comes from other screw-ear RJ45 panel cables: [VPI](https://www.vpi.us/cat6-panel-mount-extension-cable/cat6-panel-mount-cable-v2-1990) (4-40 screws 25 mm apart, jack body 33.5 x 35.3 x 20.5 mm) and [Adafruit 909](https://www.adafruit.com/product/909). The 14.5 x 16.5 mm cutout is a guess.
- **C14 inlet:** the Schurter 6061 series data sheet and the [uxcell B0FC5QWD5K](https://www.amazon.com/dp/B0FC5QWD5K) listing: rectangular cut-out 27.0 +0.2 x 19.5 +0.2 mm, two mounting holes on 40 mm centres, flange about 50 x 30 mm. The terminal type and body depth are not on the listing (unconfirmed). Amazon is not readable from the build box, so the sizes are the owner's, taken from the data sheet.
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
7. The C14 inlet position (Y 210.14, between the fans), the flange size (about 50 x 30), the 5 mm web target, and the terminal type and depth of the inlet. The cut-out (27.2 x 19.7) and the 3.5 mm holes at 40 mm are from the data sheet. The old notch (25 x 20) is off by default and was an ESTIMATE.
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
- **Keyboard receiver (BOM row 32):** the primary keyboard is the MX Keys Mini for Business, which includes a Logi Bolt receiver. USB-C only charges, and Bluetooth is not available at the LUKS prompt, in BIOS/UEFI setup, in boot menus, or in GRUB, so that included receiver is the pre-boot path. The standard MX Keys Mini is Logi Bolt-compatible but does not ship with a receiver; only that alternate needs a separate 956-000008 in a USB-A port on the BC-250. The receiver is not Unifying-compatible. It is **not confirmed to work at a Linux LUKS prompt specifically**, so keep a wired USB keyboard as a fallback. Which USB-A port holds it is open (see the open questions).
- **Retention:** the plain slab has no retainer. Set `kb_rails = true` to add 6 mm rails along the left and right of the keyboard (3D only, over solid plate). Hook-and-loop pads on the plate also work.

### Keyboard storage slot (v0.9)

The Logitech MX Keys Mini (about 11.6 x 5.0 x 0.4 in) overlaps the case by about 5/8 in when parked beside it, so it can be stored **standing on its long edge** in the slot (`kb_slot_*`), with about 0.5 in above the plate. The slot is 12.7 mm wide and 298.45 mm long, and its end clearance is 1.2 mm.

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
make                                         # same as ./build.sh
# or one file at a time, for example the Ethernet panel option:
openscad -o /tmp/lip-plate.stl -D 'view="3d"' -D 'eth_style="panel"' lip-plate.scad
openscad -o /tmp/lip-plate-split-left.stl -D 'view="split-left"' lip-plate.scad
```

The SVG is in millimetres, 1:1. Its page size is rounded up to whole millimetres. The DXF is in millimetres.

## Fit-test checklist

1. Print or cut the plate. Measure it: 438.15 x 295.275 x 3.175 mm.
2. Drop it on the case lip. It should sit flat without forcing. If it is tight, raise `fit_gap`. Printed parts usually run 0.2 to 0.4 mm large.
3. Stand [nyacom's case](../../third_party/nyacom-bc250-case/) in the open area. It should clear the opening, and the hinge-side edge should sit where you expect. Check its power and I/O ends against the left and right strips.
4. Snap in each keystone jack from the top face. It should click and not rattle. If it will not latch, check the ledge is 1.6 mm. Adjust `ks_ledge`.
5. Fit each panel part (2 x StarTech USB 2.0, MysRuida DisplayPort), and try the power button. Body holes, screws and nut traps should line up. Adjust `usb2_*`, `dp_*`, `sw_hole_d`, `screw_clr`.
6. Lay the keyboard on its footprint. The hump should drop in the riser slot and the keyboard should lie flat and not rock over the opening.
7. Reach the storage through the merged opening under the keyboard and check you can still pull out the stored cables.
7a. Stand the keyboard on its long edge in the keyboard slot, hump edge down. It should slide in and out without forcing, and about 0.5 in should stick up. Check the free depth below the plate (the keyboard goes about 4.5 in down). If it binds, raise `kb_slot_w` by 0.5 mm. Check the step at X 99.1 and X 339.1 (Y 20.7) against the keyboard's riser / battery, and flex the front strip by hand: it should not twist.
8. Wire the C14 inlet (mains hazard, cord unplugged), screw it to the plate, plug the C13 cord into the PSU, and mount both fans. Check the fan holes against the real Noctua fans, and that the Y-cable reaches both fans beneath the bezel. Check the inlet tabs and cord have room below the plate.
9. Write the real numbers back into the parameters and remove the ESTIMATE marks.

## Fabrication

All figures here are **ESTIMATE**s until you have tried them on your machine.

### 3D print

- **Material:** PETG or ASA. PLA softens in a hot car and inside a closed case. ASA wants an enclosure.
- **Which print to choose:**
  - **One piece** if the bed is about 440 x 300 mm or larger. Strongest, no joint.
  - **Two halves** if the bed is at least 300 x 220 mm. Each half is 219.075 x 295.275 mm. A 256 mm bed is still too short in Y.
  - **Four quarters** if the bed is 220 x 220 mm or 256 x 256 mm. Prefer 256 mm: the front quarters are 219.075 mm wide, so a 220 mm bed has under 1 mm spare and no room for a brim. A 180 mm bed (Prusa Mini, A1 mini) and a 120 mm bed cannot print these quarters.
- **Size of the one-piece plate:** 438 x 295 mm, which **does not fit a 350 mm bed**.
- **Orientation:** flat, **upside down** (the top face on the bed). The keystone ledges become the first layers, and the rear pockets and nut traps open upward, so nothing needs supports or bridging. Print the keys flat as well. Pin holes and bowtie pockets go right through, so they need no supports.
- **Settings:** 0.2 mm layers, 4 walls, 15 to 25% infill (at 3.175 mm thick the plate is nearly all walls). Use a brim on beds that have room, and print in an enclosure for ASA. A flat 440 mm part warps. Turn on elephant-foot compensation (about 0.1 to 0.2 mm) so the first layer does not grow past the lip. On a 220 mm bed, skip the brim for the front quarters.
- **Fit:** printers run 0.2 to 0.4 mm large on holes. `cut_clr` (0.1) is the extra clearance for every opening. `print_tol` (0.20) is the extra clearance on the split-joint pockets and pin holes. Adjust both after the first test piece. Relief pockets and nut traps stay on (`keystone_relief`, `nut_traps`).
- Optional keyboard rails: `kb_rails = true`.

### Split-plate assembly

Pins are short lengths of 1.75 mm filament. Glue is thin CA or epoxy. Dry-fit before any glue.

**Two halves**

1. Print `lip-plate-split-left.stl`, `lip-plate-split-right.stl`, and one `lip-plate-key-front.stl`.
2. Deburr the cut faces. Set both halves on a flat sheet, front strips touching.
3. Drop the front key into the bowtie pocket from the top. It should sit flush. If it binds, sand the key, or raise `print_tol` and reprint the key.
4. Push a filament pin through each key hole. The pins should pass through the key and the plate.
5. Lift the joint, wick CA or epoxy into the seam and the key, reassemble, and clamp until cured. Keep glue off the top face that meets the lid.
6. Check that the assembled plate is still 438.15 x 295.275 mm and still drops into the case lip.

**Four quarters**

1. Print quarters 1 to 4, one front key, and four finger keys.
2. Join quarter 1 to quarter 3 with two finger keys and four pins. Repeat with quarters 2 and 4. These joints are the wider ones; do them first.
3. Join the two L-shaped halves at the front strip with the front key, same as the two-half procedure.
4. Glue only after every key and pin dry-fits. Cure with the plate flat.
5. The assembled outline, ports, fans, C14 hole, and keyboard opening match the one-piece plate.

A splice plate under the front strip is optional and usually a poor fit: that strip sits on the case lip, so anything glued under it can stop the plate seating. Prefer the bowtie, the pins, and glue. After assembly, the 8 mm front strip is still the weak span; a metal brace under the front edge helps if it clears the lip.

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
3. **Which way does [nyacom's case](../../third_party/nyacom-bc250-case/) face, and where is its exhaust?** The two fans sit in the right strip near the PSU end. If they should be elsewhere, or bigger than 40 mm, they need a different spot. A 60 mm fan does not fit the strip.
4. **Is the right strip strong enough?** It is a long 47.6 mm finger. Keep it, brace it, or narrow the opening.
5. **Keyboard retention method**, and whether it is acceptable for the keyboard's rear 20.5 mm to overhang the opening.
6. **Ethernet: keystone or the Maixbomr panel cable?** The default is a keystone.
7. **Arctic header rating.** What current can the Arctic fan's header supply? About 0.43 A max is on the chain (ESTIMATE 1 A header).
8. **Daisy-chain connector:** is it a 3 or 4-pin connector? Does the tach signal need to be cut?
9. **How will it be made, and on what printer or machine?** The one-piece plate does not fit a 350 mm bed. Split and quarter STLs are in `export/`. Halves need a 300 mm bed. Quarters need 220 mm and are happier on 256 mm. Kerf and bit size still matter for a cut version.
10. **Case corner radius and wall inset (upper right).** What is the inside radius of the case wall corner, and how far is the inner wall from the plate edge? The defaults (12 and 3, `case_corner_r`, `case_wall_inset`) are guesses. With an inset of 3 the 38 mm opening is only 1.8 mm from the wall. If the wall is closer to the plate edge, fan #2 (and fan #1) may need to move left, but the 47.6 mm strip leaves no room to move a 40 mm fan sideways.
11. **Keyboard slot fit:** what is the real keyboard thickness where it passes through the plate (about 0.5 in below its top edge), which edge goes down, and is there 4.5 to 4.7 in of free depth below the plate inside the case? Is 12.7 mm enough, or should the slot be 13.2 mm?
12. **What does "keyed to 1 inch for 11 7/8" mean?** The owner first said the slot must be "keyed" to 1 inch for 11 7/8 in for the keyboard riser / battery, then said the overall length stays 11.75 in (298.45 mm), then scribbled out the web between the slot and the access hole (see the v0.9 render) and said "if you remove that with the right measurements it should work". v0.10 does that: the merged opening IS the key, 1 in or more deep behind the slot. Open: (a) is 11 7/8 in (301.6 mm) a length, a typo or a rough number? (b) must the wide part behind the slot be limited to about 1 in deep (Y 20.7 to 46.1), rather than the whole 240 mm wide access hole? (c) is the keyboard's riser / battery bump at one end only (a keyed slot, wider at one end)? A separate variant with a 1 in wide, 100 mm long keyed end exists in the working files, not in this release.
13. **C14 inlet:** which terminals does the uxcell B0FC5QWD5K have, how deep is the body below the plate, and does the flange screw pattern really match 40 mm? Check the part against the 27.2 x 19.7 cut-out and the 3.5 mm holes before cutting the plate.
14. **Logi Bolt receiver at the LUKS prompt:** does the Bolt receiver (956-000008) let the MX Keys Mini type the LUKS passphrase on this BC-250 (Linux)? Not confirmed. Test it before relying on it, and keep a wired USB keyboard as a fallback. Which USB-A port will hold the receiver?
