// Pithos lip plate, fit-test v0.1 (flat slab)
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

// ---------- USB adapter slots ----------
// ESTIMATE: PLACEHOLDER SIZE. The exact adapters were not on hand, so this is a
// generic slot for a right-angle USB-C <-> USB-A adapter body (typical overmold
// about 14 x 7 mm). Replace with the real adapter's widest cross-section + 0.5 mm.
usb_slot_w = 8.0;            // ESTIMATE: across X
usb_slot_h = 16.0;           // ESTIMATE: along Y
usb_slot_r = 1.5;            // corner radius of the slot

// ---------- Left-side port column ----------
// ESTIMATE: positions are sensible defaults, not measured against the case/bezel.
port_x = 22;                 // centre of every left port, from the left edge. ESTIMATE
// centres along Y, measured from the FRONT edge. Front to back.
eth_y  = 50;                 // Ethernet keystone
usb3_y = 90;                 // USB3 keystone
dp_y   = 130;                // DisplayPort keystone coupler (same keystone profile)
usb1_y = 175;                // USB adapter slot 1
usb2_y = 205;                // USB adapter slot 2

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
module usb_slot(cx, cy) { crect(cx, cy, usb_slot_w + 2*cut_clr, usb_slot_h + 2*cut_clr, usb_slot_r); }

// keystone centres (Y from the front edge)
keystones = [[port_x, eth_y], [port_x, usb3_y], [port_x, dp_y]];
usb_slots = [[port_x, usb1_y], [port_x, usb2_y]];

module cuts2d() {                    // every through-cut
    for (k = keystones) keystone_open(k[0], k[1]);
    for (u = usb_slots) usb_slot(u[0], u[1]);
    if (riser_slot)
        crect(kb_x + kb_w/2, kb_y + kb_d - riser_from_kb_rear - riser_d/2, riser_w, riser_d, 2);
    if (access_hole)
        crect(kb_x + kb_w/2, access_y + access_d/2, access_w, access_d, access_r);
}
module cut_profile() { difference() { outline2d(); cuts2d(); } }
module relief_profile() { for (k = keystones) keystone_pocket(k[0], k[1]); }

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
