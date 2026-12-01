# Pithos lip plate (fit-test v0.1)

A flat 1/8 in slab that sits on the inner lip of the Koah 18x14x7 case, under the keyboard and beside the nyacom case. This first version is only for checking fit. It has the left-side port cutouts and the front keyboard area, and nothing else.

**Status:** nothing here is measured. The user does not have the parts yet. Every value marked **ESTIMATE** is a best guess from a datasheet or a typical spec. Check them against the real parts, then edit the named parameters at the top of [`lip-plate.scad`](lip-plate.scad).

![Preview](export/preview.png)

## Files

| File | What it is |
|---|---|
| [`lip-plate.scad`](lip-plate.scad) | Parametric OpenSCAD source. All dimensions are named parameters at the top. |
| [`export/lip-plate.stl`](export/lip-plate.stl) | The slab with the keystone rear relief pockets. For printing. |
| [`export/lip-plate-cut.dxf`](export/lip-plate-cut.dxf), [`.svg`](export/lip-plate-cut.svg) | Through-cut outline, 1:1 in mm. For laser, CNC, or a paper template. |
| [`export/lip-plate-keystone-relief.svg`](export/lip-plate-keystone-relief.svg) | Outline of the rear keystone relief pockets, 1:1 in mm. Only needed for a two-layer cut (see the keystone note). |
| [`export/preview.png`](export/preview.png) | Preview with dimension callouts. |
| [`preview.py`](preview.py) | Regenerates the preview from the exported SVGs and the `.scad` parameters. |

## Frame and size

- Viewed from above, with the user sitting at the front edge. Origin is the **front-left corner**. +X goes to the user's right, +Y goes away from the user. "Left" means the X = 0 edge.
- **438.15 x 295.275 x 3.175 mm** (17.25 x 11.625 x 0.125 in). The size comes from the owner's measurement of the bezel's inner lip. Corner radius 3 mm is an ESTIMATE.

## Cutout coordinates (mm, centres)

| Cutout | Centre X | Centre Y | Cut size (X x Y) | Basis |
|---|---|---|---|---|
| Ethernet keystone | 22 | 50 | 14.9 x 19.2 (+0.1 clearance per side) | Keystone standard, below. Position ESTIMATE. |
| USB3 keystone | 22 | 90 | same | same |
| DisplayPort keystone coupler | 22 | 130 | same | DP keystone couplers use the same keystone body. Position ESTIMATE. |
| USB adapter slot 1 | 22 | 175 | 8.0 x 16.0 (+0.1) | **ESTIMATE placeholder** |
| USB adapter slot 2 | 22 | 205 | 8.0 x 16.0 (+0.1) | **ESTIMATE placeholder** |
| Rear riser slot | 219.1 | 132.95 | 270 x 10 | **ESTIMATE** |
| Storage access hole | 219.1 | 65 | 240 x 70, 8 mm corners | **ESTIMATE** |
| Keyboard footprint (not cut) | X 71.08 to 367.07 | Y 12 to 143.95 | 295.99 x 131.95 | Logitech data sheet. Position ESTIMATE. |

Y is measured from the front edge.

## Dimension sources

- **Keystone opening 14.9 x 19.2 mm**, ledge about 1.6 mm: [Delock keystone compatibility](https://www.delock.com/infothek/Keystone_Modulabmessungen/keystone_kompatibilitaet_e.html) (14.9 x 19.2 for all its modules), [CommScope KJ series](https://www.alldataresource.com/products/commscope-1-2291217-3-kj-series-keystone-modular-jack-8-position-category-5e-unshielded-utp-white) (14.79 x 19.31 mm, 1.6 mm panel), and [KapyCAD's keystone page](https://kapycad.com/en/academy/standards/keystone-and-wall-plates) (summarizing a manufacturer drawing: body 17.45 wide over the wings, 22.1 long over the latch, latch and hook 1.6 mm apart).
- **DisplayPort keystone coupler:** the [Delock 86387](https://www.delock.com/produkt/86387/merkmale.html) mini-DP coupler is made for the same 19.2 x 14.9 keystone port (module about 41.5 x 15.2 x 21.3 mm). The [Farnell DP/mini-DP couplers](https://www.farnell.com/datasheets/4758449.pdf) are in the keystone format too. Check that your coupler's body is no wider than about 16 mm so it fits the cutout.
- **Keyboard:** [Logitech MX Keys Mini data sheet](https://www.logitech.com/content/dam/logitech/en/business/pdf/mx-keys-mini-for-business-data-sheet-w11.pdf): 295.99 mm wide, 131.95 mm deep, 20.97 mm high, 506.4 g.
- **USB slots and riser slot:** no source. They are ESTIMATE placeholders. The riser geometry of the MX Keys Mini is not published.

## Keystone note: 3.175 mm is too thick as a plain hole

A keystone jack's latch and hook grip a panel about **1.6 mm** thick (1.5 to 1.6 mm in the sources). In a 3.175 mm plate with a plain through hole, the jack will not latch, or it pops out.

- **STL (3D print):** the file keeps a 1.6 mm ledge on the top face and cuts a **rear relief pocket** (19.45 x 24.1 mm, ESTIMATE margin, 1.575 mm deep) under each keystone. The jacks snap in from the top face. Turn it off with `keystone_relief = false`.
- **DXF/SVG (flat sheet):** the through-cut file is only correct for **1.5 to 1.6 mm sheet**. For a 1/8 in cut, make it from two layers: a 1.6 mm top sheet with `lip-plate-cut`, and a 1.575 mm backer that uses the cut file plus the keystone relief pockets. Or print the STL.
- The jack's face stands about 8 mm above the plate top and the body about 28 mm below it. Leave room under the plate. Pocket spacing is 40 mm, so neighbors do not collide.

## Keyboard

- The 296 x 132 mm keyboard footprint is centred left to right, 12 mm from the front edge (ESTIMATE). It covers the storage access hole, which sits under it.
- **Rear riser slot:** [HARDWARE.md](../../docs/HARDWARE.md) says the keyboard's rear riser drops through a slot so the board lies flat. The slot is on by default (`riser_slot`), sized as a guess.
- **Retention:** the plain slab has no retainer. Set `kb_rails = true` to add 6 mm rails along the left, right and rear of the keyboard (3D only), with the front open. Hook-and-loop pads on the plate also work.

## Build

Needs OpenSCAD 2021.01 or later.

```fish
cd hardware/lip-plate
openscad -o export/lip-plate.stl -D 'view="3d"' lip-plate.scad
openscad -o export/lip-plate-cut.dxf -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-cut.svg -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-keystone-relief.svg -D 'view="relief"' lip-plate.scad
python3 preview.py export/lip-plate-cut.svg export/lip-plate-keystone-relief.svg export/preview.png
```

The SVG is in millimetres, 1:1. Its page size is rounded up to whole millimetres. The DXF is in millimetres.

## Fit-test checklist

1. Print or cut the plate. Measure it: 438.15 x 295.275 x 3.175 mm.
2. Drop it on the case lip. It should sit flat without forcing. If it is tight, raise `fit_gap`. Printed parts usually run 0.2 to 0.4 mm large.
3. Snap in each keystone jack from the top face. It should click and not rattle. If it will not latch, check the ledge is 1.6 mm. Adjust `ks_ledge`.
4. Check the DisplayPort coupler and the USB3 keystone body against its cutout.
5. Plug each USB adapter through its slot. Resize `usb_slot_w` and `usb_slot_h`.
6. Lay the keyboard on the footprint. Check the riser drops through its slot and the keyboard lies flat, with the storage access hole fully covered.
7. Reach the storage access hole through the keyboard footprint and check you can still pull out the stored cables.
8. Write the real numbers back into the parameters and remove the ESTIMATE marks.

## Open questions

1. **Which edge is "left"?** This design assumes the left edge as seen by the user sitting at the front. If the plate is viewed from the hinge side, mirror it.
2. **Do the keystones face up through this plate**, or do the ports go in the vertical bezels beside it, with this plate only carrying the cutouts as a test? The ports here point straight up.
3. **Keyboard retention, and the storage access hole's real size and position.** The riser slot size and the USB adapter body size are placeholders until the parts arrive.
