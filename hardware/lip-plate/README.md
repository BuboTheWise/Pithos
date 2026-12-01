# Pithos lip plate (fit-test v0.2)

A flat 1/8 in slab that sits on the inner lip of the Koah 18x14x7 case, under the keyboard and beside the nyacom case. This first version is only for checking fit. It has the left-side port column and the front keyboard area, and nothing else.

**Status:** nothing here is measured. The parts are chosen but not in hand yet. Every value marked **ESTIMATE** is a best guess from a datasheet or a typical spec. Check them against the real parts, then edit the named parameters at the top of [`lip-plate.scad`](lip-plate.scad).

![Preview](export/preview.png)

## Files

| File | What it is |
|---|---|
| [`lip-plate.scad`](lip-plate.scad) | Parametric OpenSCAD source. All dimensions are named parameters at the top. |
| [`export/lip-plate.stl`](export/lip-plate.stl) | The slab with the keystone rear relief pockets. For printing. |
| [`export/lip-plate-cut.dxf`](export/lip-plate-cut.dxf), [`.svg`](export/lip-plate-cut.svg) | Through-cut outline, 1:1 in mm. For laser, CNC, or a paper template. |
| [`export/lip-plate-keystone-relief.svg`](export/lip-plate-keystone-relief.svg) | Outline of the rear pockets (keystone relief and nut traps), 1:1 in mm. Only needed for a two-layer cut (see the keystone note). |
| [`export/preview.png`](export/preview.png) | Preview with dimension callouts. |
| [`preview.py`](preview.py) | Regenerates the preview from the exported SVGs and the `.scad` parameters. |
| [`build.sh`](build.sh) | Regenerates everything in `export/`. |

## Frame and size

- Viewed from above, with the user sitting at the front edge. Origin is the **front-left corner**. +X goes to the user's right, +Y goes away from the user. "Left" means the X = 0 edge.
- **438.15 x 295.275 x 3.175 mm** (17.25 x 11.625 x 0.125 in). The size comes from the owner's measurement of the bezel's inner lip. Corner radius 3 mm is an ESTIMATE.

## Parts

| Port | Part | Qty | Source |
|---|---|---|---|
| USB 2.0 | StarTech **USBPNLAFAM1**, 1 ft panel-mount USB-A female to A male, $6.95 each | 2 | [Amazon B002M8RVKA](https://www.amazon.com/dp/B002M8RVKA) |
| USB 3.0 | Snap-in USB 3.0 A-to-A keystone jack. Standard keystone body. **[UNVERIFIED]**: the listing could not be fetched, so there is no ASIN | 2 | No product link yet |
| DisplayPort | **MysRuida** 1 ft DP 1.4 panel-mount extension cable, $14.99 (Up Angle style on the fetched page; Left, Straight, Down and Right also exist) | 1 | [Amazon B0GSQWRLDD](https://www.amazon.com/dp/B0GSQWRLDD) |
| Ethernet | Default: a generic Cat6 keystone jack, **ASIN TBD**. Option: **Maixbomr Ma-194** 2-pack, 90 degree Cat6 RJ45 panel-mount cable, 30 cm, $9.39 | 1 (or 1 of the 2-pack) | Default has no listing. Option: [Amazon B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7) |

Set `eth_style = "keystone"` (default) or `"panel"` in `lip-plate.scad`. The Maixbomr listing gives **no flange or hole sizes**, so the `"panel"` option is a pure ESTIMATE until the part arrives. The angle style (Right, Down, Up) only changes where the cable goes, not the cutout.

The test plate is one **1/8 in (3.175 mm)** acrylic or similar sheet, **17-1/4 × 11-5/8 in**. Panel screws are **4-40 × 6.5 mm** (supplied with each StarTech cable); use **4-40 × 10 mm** if those are short, with **4-40 hex nuts** in the rear traps. Case magnets and the keyboard are in [HARDWARE.md](../../docs/HARDWARE.md), not in this port list.

## Cutout coordinates (mm, centres)

Six ports, front to back, evenly spaced 42 mm apart on one column at X = 22. Y is measured from the front edge.

| # | Port | Centre X, Y | Through-cut | Screw holes |
|---|---|---|---|---|
| 0 | Ethernet keystone | 22, 40 | 14.9 x 19.2 (+0.1 clearance per side) | none |
| 1 | USB 3.0 keystone #1 | 22, 82 | 14.9 x 19.2 | none |
| 2 | USB 3.0 keystone #2 | 22, 124 | 14.9 x 19.2 | none |
| 3 | DisplayPort panel | 22, 166 | 7.0 x 18.0 (X x Y), **ESTIMATE** | 2 x O3.2 at Y = 166 +/- 13.5 (27 mm pitch), **ESTIMATE** |
| 4 | USB 2.0 panel #1 | 22, 208 | 8.0 x 15.5 (X x Y), **ESTIMATE** | 2 x O3.2 at Y = 208 +/- 15 (30 mm pitch, datasheet) |
| 5 | USB 2.0 panel #2 | 22, 250 | 8.0 x 15.5, **ESTIMATE** | 2 x O3.2 at Y = 250 +/- 15 |

Other cutouts and the keyboard (unchanged from v0.1, all ESTIMATE positions):

| Cutout | Centre X, Y | Size |
|---|---|---|
| Rear riser slot | 219.1, 132.95 | 270 x 10 |
| Storage access hole | 219.1, 65 | 240 x 70, 8 mm corners |
| Keyboard footprint (not cut) | X 71.08 to 367.07, Y 12 to 143.95 | 295.99 x 131.95, 20.97 mm high (Logitech MX Keys Mini) |

Clearances between neighbouring ports (edge to edge, counting the larger of flange and rear pocket): 17.9 mm between Ethernet and the first USB 3.0, 17.9 mm between the USB 3.0 jacks, 12.5 mm to the DisplayPort flange, 5.5 mm to the first USB 2.0 flange, and 4 mm between the USB 2.0 flanges. The column is 28 mm from the front edge and 26 mm from the rear edge, and 71 mm from the keyboard footprint at the left.

The panel ports have their screw line along Y. If the Maixbomr `"panel"` option is chosen, its 2 holes sit at Y = 40 +/- 12.5 and its cutout is 14.5 x 16.5.

## Dimension sources

- **USB 2.0, StarTech USBPNLAFAM1.** [StarTech drawing](https://media.startech.com/downloads/image/USBPNLAFAMx_Diagram.pdf): flange 11.2 x 38 mm, **screw holes 30 +/- 0.3 mm apart**, 4-40 UNC screws (6.5 mm long) and nuts, 33 mm from the flange to the connector end. [Instruction manual](https://cdn3.evostore.io/documents/fusion/fus_608662_manual.pdf) shows 30 mm, 15.5 mm, 3 mm and 8 mm. [Data sheet](https://media.startech.com/cms/pdfs/usbpnlafam1_datasheet.pdf). I read 15.5 x 8 mm as the molded body's cross-section and 3 mm as the flange thickness. That is an ESTIMATE, because the drawing does not label them. The screw clearance hole of 3.2 mm is a standard size, not from the data sheet.
- **USB 3.0 keystone:** the product link could not be opened, so the standard keystone opening applies. Sources: [Delock](https://www.delock.com/infothek/Keystone_Modulabmessungen/keystone_kompatibilitaet_e.html) (14.9 x 19.2), [CommScope KJ](https://www.alldataresource.com/products/commscope-1-2291217-3-kj-series-keystone-modular-jack-8-position-category-5e-unshielded-utp-white) (14.79 x 19.31, 1.6 mm panel), [KapyCAD](https://kapycad.com/en/academy/standards/keystone-and-wall-plates) (summarizing a manufacturer drawing: body 17.45 wide over the wings, 22.1 long over the latch, latch and hook 1.6 mm apart). Typical USB 3.0 keystone listings, such as [Apoi B07XY7JMWH](https://www.amazon.com/dp/B07XY7JMWH), say they fit standard keystone plates and need about 1 in of room behind.
- **DisplayPort.** The fetched MysRuida listing (title, price, 1 ft, "Panel Mount", "Screw Panel Mount Cord") gives **no flange size or screw pattern**. The values are from comparable parts: [Delock 85123](https://www.delock.com/produkt/85123/merkmale.html) (mounting opening ca. 18 x 7 mm, screw pitch ca. 27 mm, #4-40) and [Delock 87097](https://www.delock.com/produkt/87097/merkmale.html) (M3, 27 mm screw distance). The flange outline (35 x 12 mm) is a guess and is drawn in the preview only.
- **Ethernet panel option.** [Maixbomr B0FMHZYNF7](https://www.amazon.com/dp/B0FMHZYNF7) lists no dimensions. The 25 mm screw pitch comes from other screw-ear RJ45 panel cables: [VPI](https://www.vpi.us/cat6-panel-mount-extension-cable/cat6-panel-mount-cable-v2-1990) (4-40 screws 25 mm apart, jack body 33.5 x 35.3 x 20.5 mm) and [Adafruit 909](https://www.adafruit.com/product/909). The 14.5 x 16.5 mm cutout is a guess.
- **Keyboard:** [Logitech MX Keys Mini data sheet](https://www.logitech.com/content/dam/logitech/en/business/pdf/mx-keys-mini-for-business-data-sheet-w11.pdf): 295.99 x 131.95 x 20.97 mm, 506.4 g.
- **Riser slot, access hole, port column position, corner radius:** no source. ESTIMATE.

## ESTIMATE list

Everything not taken directly from a data sheet:

1. Where the port column sits (X = 22, first port at Y = 40, 42 mm pitch).
2. The USB 2.0 body cutout (8 x 15.5) and nut size (6.5 across flats).
3. The whole DisplayPort geometry (cutout 7 x 18, 27 mm pitch, M3 nuts).
4. The whole Ethernet `"panel"` option (25 mm pitch, 14.5 x 16.5 cutout). The default Ethernet keystone uses the standard opening.
5. That the USB 3.0 keystone is a standard-body jack.
6. Rear nut-trap hex pockets (nut size + 0.3 mm), depth 1.575 mm.
7. Keyboard position, riser slot, storage access hole, plate corner radius.

## Keystone note: 3.175 mm is too thick as a plain hole

A keystone jack's latch and hook grip a panel about **1.6 mm** thick (1.5 to 1.6 mm in the sources). In a 3.175 mm plate with a plain through hole, the jack will not latch, or it pops out.

- **STL (3D print):** the file keeps a 1.6 mm ledge on the top face and cuts a **rear relief pocket** (19.45 x 24.1 mm, ESTIMATE margin, 1.575 mm deep) under each keystone. The jacks snap in from the top face. Turn it off with `keystone_relief = false`. Hex nut traps of the same depth go under each panel-port screw hole, which also leaves 1.6 mm of plate for the screws to cross.
- **DXF/SVG (flat sheet):** the through-cut file is only correct for **1.5 to 1.6 mm sheet**. For a 1/8 in cut, make it from two layers: a 1.6 mm top sheet with `lip-plate-cut`, and a 1.575 mm backer that uses the cut file plus the rear pocket outlines. Or print the STL.
- **StarTech USB 2.0 screws:** the supplied 4-40 screws are 6.5 mm long. The flange is about 3 mm, so a 3.175 mm plate leaves almost nothing for the nut. The nut traps fix this by cutting the plate down to 1.6 mm under the nut. If it is still tight, use 4-40 x 10 mm screws.
- The jack's face stands about 8 mm above the plate top and the body about 28 mm below it. Leave room under the plate. Port spacing is 42 mm, so neighbouring pockets do not collide.

## Keyboard

- The 296 x 132 mm keyboard footprint is centred left to right, 12 mm from the front edge (ESTIMATE). It covers the storage access hole, which sits under it.
- **Rear riser slot:** [HARDWARE.md](../../docs/HARDWARE.md) says the keyboard's rear riser drops through a slot so the board lies flat. The slot is on by default (`riser_slot`), sized as a guess.
- **Retention:** the plain slab has no retainer. Set `kb_rails = true` to add 6 mm rails along the left, right and rear of the keyboard (3D only), with the front open. Hook-and-loop pads on the plate also work.

## Build

Needs OpenSCAD 2021.01 or later.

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
3. Snap in each keystone jack from the top face. It should click and not rattle. If it will not latch, check the ledge is 1.6 mm. Adjust `ks_ledge`.
4. Seat both USB 3.0 keystones (they should click) and try the Ethernet jack.
5. Fit each panel part (2 x StarTech USB 2.0, MysRuida DisplayPort). The body should pass the cutout, and the screws should line up with the holes. If not, edit `usb2_*`, `dp_*`, `screw_clr`. Check that each nut sits in its trap.
6. Lay the keyboard on the footprint. Check the riser drops through its slot and the keyboard lies flat, with the storage access hole fully covered.
7. Reach the storage access hole through the keyboard footprint and check you can still pull out the stored cables.
8. Write the real numbers back into the parameters and remove the ESTIMATE marks.

## Open questions

1. **Which edge is "left"?** This design assumes the left edge as seen by the user sitting at the front. If the plate is viewed from the hinge side, mirror it.
2. **Do the keystones face up through this plate**, or do the ports go in the vertical bezels beside it, with this plate only carrying the cutouts as a test? The ports here point straight up.
3. **Keyboard retention, and the storage access hole's real size and position.** The riser slot size and the USB adapter body size are placeholders until the parts arrive.
