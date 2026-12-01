// Pithos lip plate, fit-test v0.2 (flat slab)
// License: see repository LICENSE.
//
// A flat 1/8 in slab that sits on the inner lip of the Koah 18x14x7 hard case.
// It carries the left-side port cutouts and the front keyboard area.
//
// UNITS: millimetres.
// FRAME: viewed from ABOVE with the user sitting at the FRONT edge.
//   Origin = front-left corner of the plate. +X = to the user's right,
//   +Y = away from the user (toward the hinge). "Left" = the X=0 edge.
//   Z = 0 is the underside, Z = plate_t is the top (user-facing) face.
//
// Every value marked ESTIMATE is a best guess from a datasheet or a typical
// spec. Nothing has been measured on real parts yet.
//
// Export (see README.md): openscad -o out.stl -D 'view="3d"' lip-plate.scad
//                         openscad -o out.dxf -D 'view="cut"' lip-plate.scad
//                         openscad -o out.svg -D 'view="cut"' lip-plate.scad
//
// view = "3d"     : the printable slab (STL)
//        "cut"    : 2D through-cut outline for DXF/SVG (laser, CNC, printing a template)
//        "relief" : 2D outline of the rear keystone relief pockets (second layer)
view = "3d";

$fn = 48;

// ---------- Plate (from the owner) ----------
plate_w = 17.25 * 25.4;      // 438.15  X size. Inner lip of the bezel.
plate_d = 11.625 * 25.4;     // 295.275 Y size. Inner lip of the bezel.
plate_t = 0.125 * 25.4;      // 3.175   thickness.
corner_r = 3;                // ESTIMATE: small corner radius so the slab drops into the lip. Set 0 for sharp.
fit_gap  = 0;                // ESTIMATE: shrink the outline per side if the lip is tight (printed parts run ~0.2-0.4 large).

// ---------- Cutting tolerance ----------
cut_clr = 0.10;              // ESTIMATE: extra clearance added to every cutout, per side.

// ---------- Keystone cutout (standard snap-in module) ----------
// Sources: Delock (all modules 14.9 x 19.2), CommScope KJ series (14.79 x 19.31, 1.6 thick panel),
//          Samm drawing via KapyCAD (body 17.45 over wings, 22.1 over latch, latch/hook 1.6 apart).
ks_w = 14.9;                 // opening size across X (the short side)
ks_h = 19.2;                 // opening size along Y (the long side)
ks_ledge = 1.6;              // the panel the latch/hook grips must be about 1.6 thick
keystone_relief = true;      // 3D mode: cut a rear pocket so only a 1.6 ledge remains
ks_pocket_w = 17.45 + 2.0;   // ESTIMATE: wings width + 1 mm each side
ks_pocket_h = 22.1 + 2.0;    // ESTIMATE: over-latch length + 1 mm each side

// ---------- Panel-mount ports (flange + 2 screws) ----------
// All panel ports have their long axis (the screw line) along Y.
screw_clr = 3.2;             // screw clearance hole diameter. M3 and #4-40 both pass 3.2.

// USB 2.0: StarTech USBPNLAFAM1 (Amazon B002M8RVKA), 1 ft panel-mount A-female to A-male, x2.
// Source: StarTech drawing USBPNLAFAMx_Diagram.pdf: flange 11.2 wide, 38 long, holes 30 +/-0.3 apart,
// 4-40 UNC screws/nuts. Instruction manual shows 15.5 mm, 3 mm and 8 mm.
usb2_pitch  = 30;            // screw spacing (datasheet)
usb2_flange_w = 11.2;        // flange across X (datasheet). Info only, not cut.
usb2_flange_l = 38;          // flange along Y (datasheet). Info only, not cut.
usb2_cut_w  = 8.0;           // ESTIMATE: body cross-section across X. Read from the manual's "8 mm".
usb2_cut_l  = 15.5;          // ESTIMATE: body cross-section along Y. Read from the manual's "15.5 mm".
usb2_nut_af = 6.5;           // ESTIMATE: 4-40 nut across flats, from the drawing's "NUT 4.75 x 6.5 mm".

// DisplayPort: MysRuida 1 ft DP 1.4 panel-mount extension (Amazon B0GSQWRLDD, Up Angle style shown).
// The listing gives NO flange size or screw pattern. ESTIMATE from comparable panel-mount DP
// parts: Delock 85123 (opening ca. 18 x 7 mm, screw pitch ca. 27 mm, #4-40) and Delock 87097 (M3, 27 mm).
dp_pitch    = 27;            // ESTIMATE
dp_flange_l = 35;            // ESTIMATE, info only
dp_flange_w = 12;            // ESTIMATE, info only
dp_cut_w    = 7.0;           // ESTIMATE: across X
dp_cut_l    = 18.0;          // ESTIMATE: along Y
dp_nut_af   = 5.5;           // ESTIMATE: M3 nut across flats

// Ethernet: choose "keystone" (default) or "panel" (Maixbomr Ma-194, Amazon B0FMHZYNF7, 30 cm).
// The Maixbomr listing gives no flange or hole dimensions, so "panel" is a pure ESTIMATE based on
// the usual screw-ear RJ45 jack (screw pitch 25 mm, 4-40; VPI and Adafruit panel-mount RJ45 cables).
eth_style   = "keystone";    // "keystone" | "panel"
eth_pitch   = 25;            // ESTIMATE (panel only)
eth_cut_w   = 14.5;          // ESTIMATE (panel only): across X
eth_cut_l   = 16.5;          // ESTIMATE (panel only): along Y, the same direction as the screw line
eth_nut_af  = 6.5;           // ESTIMATE (panel only)

// ---------- Left-side port column ----------
// Six ports, front to back, centres evenly spaced along Y (from the FRONT edge).
// ESTIMATE: the column position is a sensible default, not measured against the case/bezel.
port_x      = 22;            // centre X of every left port, from the left edge. ESTIMATE
port_y0     = 40;            // centre of the first port (Ethernet). ESTIMATE
port_pitch  = 42;            // centre-to-centre spacing. Fits the 38 mm USB 2.0 flange with 4 mm to spare.
// order: 0 Ethernet, 1 USB 3.0 keystone, 2 USB 3.0 keystone, 3 DisplayPort, 4 USB 2.0 panel, 5 USB 2.0 panel
function port_y(i) = port_y0 + i * port_pitch;

// USB 3.0: two standard keystone jacks. The order link could not be opened, so the exact
// product is unknown: ESTIMATE that it is the standard keystone body (14.9 x 19.2 opening above).

// ---------- Logitech MX Keys Mini ----------
// Logitech data sheet: 295.99 W x 131.95 D x 20.97 H, 506.4 g.
kb_w = 295.99;
kb_d = 131.95;
kb_h = 20.97;
kb_front_margin = 12;        // ESTIMATE: gap from the front edge to the keyboard's front edge
kb_x = (plate_w - kb_w) / 2; // centred left-right
kb_y = kb_front_margin;

// Rear riser slot: the keyboard's raised rear edge drops through so it lies flat.
// ESTIMATE: the riser geometry is not published. Slot width/depth are guesses.
riser_slot = true;
riser_w = 270;               // ESTIMATE, along X, centred on the keyboard
riser_d = 10;                // ESTIMATE, along Y
riser_from_kb_rear = 6;      // ESTIMATE: slot's rear edge sits this far in front of the keyboard's rear edge

// Storage access hole. ESTIMATE: location and size are placeholders.
// It sits under the keyboard footprint so the keyboard covers it.
access_hole = true;
access_w = 240;              // ESTIMATE, along X, centred on the keyboard
access_d = 70;               // ESTIMATE, along Y
access_y = 30;               // ESTIMATE: from the front edge to the hole's front edge
access_r = 8;                // corner radius

// Keyboard retention rails (3D only). Off for the plain-slab test.
kb_rails = false;
rail_h = 6;                  // ESTIMATE
rail_t = 2.5;                // ESTIMATE
rail_clr = 1.0;              // ESTIMATE: gap between keyboard and rail

// ====================== geometry ======================
module rrect(w, h, r) {
    if (r <= 0) square([w, h]);
    else hull() for (x = [r, w - r], y = [r, h - r]) translate([x, y]) circle(r);
}
module crect(cx, cy, w, h, r = 0) { translate([cx - w/2, cy - h/2]) rrect(w, h, r); }

module outline2d() {
    translate([fit_gap, fit_gap])
        rrect(plate_w - 2*fit_gap, plate_d - 2*fit_gap, corner_r);
}
module keystone_open(cx, cy) { crect(cx, cy, ks_w + 2*cut_clr, ks_h + 2*cut_clr); }
module keystone_pocket(cx, cy) { crect(cx, cy, ks_pocket_w, ks_pocket_h, 1); }

module panel_cut(cx, cy, w, l, pitch) {      // body hole + two screw holes, long axis along Y
    crect(cx, cy, w + 2*cut_clr, l + 2*cut_clr, 1);
    for (d = [-pitch/2, pitch/2]) translate([cx, cy + d]) circle(d = screw_clr);
}
module nut_pockets(cx, cy, pitch, af) {      // hex nut traps on the rear (relief layer)
    for (d = [-pitch/2, pitch/2])
        translate([cx, cy + d]) rotate(30) circle(d = (af + 0.3) / cos(30), $fn = 6);
}

eth_keystone = (eth_style == "keystone");

module cuts2d() {                    // every through-cut
    if (eth_keystone) keystone_open(port_x, port_y(0));
    else panel_cut(port_x, port_y(0), eth_cut_w, eth_cut_l, eth_pitch);
    keystone_open(port_x, port_y(1));
    keystone_open(port_x, port_y(2));
    panel_cut(port_x, port_y(3), dp_cut_w, dp_cut_l, dp_pitch);
    panel_cut(port_x, port_y(4), usb2_cut_w, usb2_cut_l, usb2_pitch);
    panel_cut(port_x, port_y(5), usb2_cut_w, usb2_cut_l, usb2_pitch);
    if (riser_slot)
        crect(kb_x + kb_w/2, kb_y + kb_d - riser_from_kb_rear - riser_d/2, riser_w, riser_d, 2);
    if (access_hole)
        crect(kb_x + kb_w/2, access_y + access_d/2, access_w, access_d, access_r);
}
module cut_profile() { difference() { outline2d(); cuts2d(); } }
module relief_profile() {            // rear pockets: keystone ledges and nut traps
    if (eth_keystone) keystone_pocket(port_x, port_y(0));
    else nut_pockets(port_x, port_y(0), eth_pitch, eth_nut_af);
    keystone_pocket(port_x, port_y(1));
    keystone_pocket(port_x, port_y(2));
    nut_pockets(port_x, port_y(3), dp_pitch, dp_nut_af);
    nut_pockets(port_x, port_y(4), usb2_pitch, usb2_nut_af);
    nut_pockets(port_x, port_y(5), usb2_pitch, usb2_nut_af);
}

module rails3d() {
    translate([0, 0, plate_t]) linear_extrude(rail_h) difference() {
        translate([kb_x - rail_clr - rail_t, kb_y]) square([kb_w + 2*(rail_clr + rail_t), kb_d + rail_clr + rail_t]);
        translate([kb_x - rail_clr, kb_y - 1]) square([kb_w + 2*rail_clr, kb_d + 1 + rail_clr]);
    }
}

module slab3d() {
    difference() {
        union() {
            linear_extrude(plate_t) cut_profile();
            if (kb_rails) rails3d();
        }
        if (keystone_relief)
            translate([0, 0, -0.01]) linear_extrude(plate_t - ks_ledge + 0.01) relief_profile();
    }
    // note: with relief on, the keystone openings still pass through the top ledge.
}

if (view == "3d") slab3d();
else if (view == "cut") cut_profile();
else if (view == "relief") relief_profile();
