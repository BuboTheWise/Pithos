// Pithos lip plate, fit-test v0.11 (flat slab)
// License: see repository LICENSE.
//
// A flat 1/8 in slab that sits on the inner lip of the Koah 18x14x7 hard case.
// It has an OPEN U-shaped notch along the hinge edge (where the BC-250 case sits), a left-side
// port column, an IEC C14 inlet cut-out and two fan openings on the right, and the keyboard area at the front.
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
// FABRICATION: the file serves 3D printing and laser/CNC cutting. See README.md, "Fabrication".
//   print : defaults. Rear pockets (keystone_relief, nut_traps) are cut into the underside.
//   cut   : single sheet. Set keystone_relief = false and nut_traps = false; set plate_t to the sheet thickness;
//           export view="cut". Set kerf to your measured kerf. Two-layer stack: export "cut" and "backer".
//
// Export (see README.md): openscad -o out.stl -D 'view="3d"' lip-plate.scad
//                         openscad -o out.dxf -D 'view="cut"' lip-plate.scad
//                         openscad -o out.svg -D 'view="cut"' lip-plate.scad
//
// view = "3d"     : the printable slab (STL)
//        "cut"    : 2D through-cut outline for DXF/SVG (laser, CNC, printing a template)
//        "relief" : 2D outline of the rear pockets (keystone relief, nut traps; second layer)
//        "backer" : 2D profile of the BACKER sheet of a two-layer stack (cut profile with the pockets as through holes)
//        "split-left" / "split-right" : two-piece print, cut at split_x through the thin front strip
//        "quarter-1" .. "quarter-4"   : four-piece print (front-left, front-right, left finger, right finger)
//        "key-front" / "key-finger"   : bowtie keys for those joints
//        "assembled-split" / "assembled-quarter" : preview assemblies (not print exports)
view = "3d";

// =====================================================================================
// POWER BUTTON (change the button size here)
// Ulincos U16F5 latching push button, stainless, red LED ring (Amazon B07FWSWTJR, from the listing):
// 16 mm (5/8 in) mounting hole, M16 x 1 mm thread, head 18 mm, button 9 mm, 35 mm deep with the
// contacts, 5 A / 250 VAC, 1NO1NC latching, IP67 with rubber O-ring, LED 12 V 15 mA on separate lugs.
// Override from the command line: openscad -D sw_hole_d=22 ...   or   ./build.sh -D sw_hole_d=22
// =====================================================================================
sw_hole_d   = 16;            // POWER BUTTON HOLE DIAMETER. Nominal thread diameter of the switch (listing: 16 mm).
                             // cut_clr (0.1 per side) is added on top, so the cut hole is 16.2 mm. Use 16 for a
                             // 16 mm switch. Alternates: 22 for a 22 mm rocker (GQ22 / Gebildet), 12 for a 12 mm
                             // pushbutton, 19 for a 19 mm one. The position (port 6) and the web checks follow it.
sw_head_d   = 18;            // Head / flange diameter (listing: 18 mm). Reference only: drawn on the preview and used
                             // in the web checks. It sits above the plate and is not cut. Set it to the head of the alternate.
sw_nut_relief = false;       // PRINT only: true = also cut a hex pocket under the plate for the nut (only if the thread is
                             // too short for 3.175 mm; an M16 switch thread is usually 12 mm or more, so leave it off)
sw_nut_af   = 19;            // ESTIMATE: M16 x 1 hex nut across flats (about 19). Not in the listing. Used only when sw_nut_relief = true

// =====================================================================================
// OPTIONAL, OFF BY DEFAULT: POWERPOLE OUTPUT (panel mount) and optional second pair
// Dropped from the default build in v0.6. Set pp_enable = true to bring it back (for example for a fused
// 12 V output from an ATX breakout board, see README "Optional / future ideas").
// Default part: Powerwerx PanelPole2 (one housing = ONE red/black pair, 2 positions,
// round body that fits a standard 1-1/8 in = 28.6 mm panel hole, panel thickness 0.04 to 0.80 in, so 3.175 mm is fine).
// pp_count = 1 : one pair (12 V).   pp_count = 2 : a second pair, pp_pitch toward the front, for 5 V.
// =====================================================================================
pp_enable   = false;         // OFF by default. true = cut the Powerpole hole(s)
pp_count    = 1;             // 1 = 12 V pair only, 2 = 12 V pair and a 5 V pair (second pair toward the front)
pp_style    = "round";       // "round" = round hole for a threaded panel mount (PanelPole2, DX Store PowerPort), 1-1/8 in
                             // "slot"  = rectangular slot with two mounting holes (flange-style or printed holder; sizes below are ESTIMATE)
pp_hole_d   = 28.6;          // round style: hole diameter, 1-1/8 in = 28.575 from the Powerwerx and DX Store listings
                             // (cut_clr is added on top)
pp_slot_w   = 14;            // ESTIMATE, slot style: slot width (across the two housings' short side). A PP15-45 housing is about 0.5 in
pp_slot_h   = 26;            // ESTIMATE, slot style: slot length (a side-by-side red/black pair is about 1 in)
pp_mount_d  = 3.4;           // ESTIMATE, slot style: mounting screw hole diameter (M3 clearance)
pp_mount_pitch = 36;         // ESTIMATE, slot style: distance between the two mounting holes (along the slot length)
pp_slot_rot = 0;             // slot style: 0 = slot long along Y, 90 = long along X
pp_x_in     = 23.8;          // centre of the Powerpole column, measured IN from the RIGHT edge (the middle of the right strip, same column as the fan)
pp_y        = 55;            // centre Y of the first pair. Free plate: below fan #2 and beside the keyboard
pp_pitch    = 34;            // centre-to-centre distance to the next pair (toward the FRONT, low Y)

// The Arctic fan daisy-chain connector and the Noctua Y-cable are routed beneath the bezel, so
// the plate has no pass-through hole for them (removed in v0.8).

$fn = 48;

// ---------- Plate (from the owner) ----------
plate_w = 17.25 * 25.4;      // 438.15  X size. Inner lip of the bezel.
plate_d = 11.625 * 25.4;     // 295.275 Y size. Inner lip of the bezel.
plate_t = 0.125 * 25.4;      // 3.175   thickness.
corner_r = 3;                // ESTIMATE: small corner radius so the slab drops into the lip. Set 0 for sharp.
fit_gap  = 0;                // ESTIMATE: shrink the outline per side if the lip is tight (printed parts run ~0.2-0.4 large).

// ---------- Open area for the BC-250 case (from the owner) ----------
// A U-shaped notch from the hinge-side (high-Y) edge, centred left-right. The whole area is open.
open_w = 13.5 * 25.4;        // 342.9  width across X
open_d = 7 * 25.4;           // 177.8  depth measured down from the high-Y edge
open_r = 5;                  // ESTIMATE: radius of the two inner corners (avoids a sharp stress point)
open_x = (plate_w - open_w) / 2;   // left edge of the opening (47.625)
open_y = plate_d - open_d;         // front edge of the opening (117.475)
pp_x = plate_w - pp_x_in;          // centre X of the Powerpole cut-outs (414.35)

// =====================================================================================
// KEYBOARD STORAGE SLOT (v0.9): the Logitech MX Keys Mini stands on its long edge in this slot, so only about 0.5 in
// of it sticks up above the plate. The long axis runs along plate X (the 438.15 mm direction): the plate is only
// 295.275 mm deep, so a slot 298.45 mm long cannot run along Y. All values are ESTIMATE until the real keyboard is tried.
// =====================================================================================
kb_slot_enable = true;       // false = no keyboard storage slot
kb_slot_w  = 12.7;           // ESTIMATE (owner's request: 0.5 in). Across Y. A 0.4 in (10.2 mm) keyboard leaves only 2.5 mm (0.1 in) of play; add +0.5 mm or so if it binds
kb_slot_l  = 298.45;         // ESTIMATE (owner's request: 11 3/4 in). Along X. The keyboard is 295.99 mm long
kb_slot_x  = plate_w / 2;    // ESTIMATE: slot CENTRE X (219.075 = centred left-right, X 69.85 to 368.3)
kb_front_strip = 8;          // ESTIMATE: plate left between the front edge and the slot's front edge (Y 0 to 8). 8 mm is the ideal. With the merged
                             // opening this strip is the ONLY link between the left and right wings of the plate.
kb_slot_y  = kb_front_strip + kb_slot_w/2;   // slot CENTRE Y (14.35, so the slot spans Y 8.0 to 20.7). A number here overrides kb_front_strip
// MERGE (v0.10): the thin web between the slot and the storage access hole behind it is removed, so the slot and the hole are ONE
// stepped opening: the 0.5 in slot (X 69.85 to 368.30) at the front, running straight into the wider access area behind it
// (X 99.075 to 339.075, then the riser slot and the open notch). The step IS the keying. false = keep the web (v0.9, access_y applies).
kb_merge_web = true;
kb_slot_r  = 2;              // corner radius of the slot (min_inside_r applies if larger)
strip_w = open_x;                  // width of the plate strip left and right of the opening (47.625)

// ---------- Cutting tolerance and fabrication ----------
cut_clr = 0.10;              // ESTIMATE: extra clearance added to every cutout, per side (3D print and cut).
kerf = 0;                    // Kerf compensation for the 2D files ("cut", "relief", "backer" views only): the
                             // process removes this much width. The toolpath is offset by kerf/2: the outer outline
                             // grows, every hole shrinks. 0 = nominal sizes (the default). Typical CO2 laser on 3 mm acrylic: 0.15 to 0.25 (ESTIMATE, measure yours).
min_inside_r = 2;            // ESTIMATE: smallest inside corner radius on rectangular openings. 2 fits a 4 mm end mill or
                             // a 1/8 in (3.175 mm, radius 1.59) bit, and is fine for a laser. Keystone openings get dog-bone
                             // corners instead (the jack body is square), so the 14.9 x 19.2 rectangle stays complete.
min_web = 3;                 // ESTIMATE: thinnest web of plate left between openings. Only used for the warnings below.
keystone_relief = true;      // PRINT only: rear pocket under each keystone so just a ks_ledge-thick ledge remains
nut_traps = true;            // PRINT only: rear hex nut pockets under the panel-port screw holes
function ir(r) = max(r, min_inside_r);   // inside radius, never below the minimum

// ---------- Keystone cutout (standard snap-in module) ----------
// Sources: Delock (all modules 14.9 x 19.2), CommScope KJ series (14.79 x 19.31, 1.6 thick panel),
//          Samm drawing via KapyCAD (body 17.45 over wings, 22.1 over latch, latch/hook 1.6 apart).
ks_w = 14.9;                 // opening size across X (the short side)
ks_h = 19.2;                 // opening size along Y (the long side)
ks_ledge = 1.6;              // the panel the latch/hook grips must be about 1.6 thick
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

// ---------- Left port column (upper-left corner) ----------
// Seven items stacked along the left strip beside the opening, spaced evenly, back to front:
//   0 Ethernet, 1 USB 3.0 keystone, 2 USB 3.0 keystone, 3 DisplayPort, 4 USB 2.0, 5 USB 2.0, 6 power switch
// Every port is rotated by port_rot (90 = long side along X, so the stack is short in Y).
port_rot    = 90;            // 0 = long axis along Y (v0.2 layout), 90 = long axis along X
port_x      = strip_w / 2;   // centre X of the column (centred in the left strip)
port_y_top  = 275;           // ESTIMATE: centre Y of item 0 (Ethernet)
port_pitch  = 24;            // ESTIMATE: centre-to-centre spacing. Keystone pockets are 19.45 across, so a 4.5 gap.
function port_y(i) = port_y_top - i * port_pitch;

// USB 3.0: two standard keystone jacks. The order link could not be opened, so the exact
// product is unknown: ESTIMATE that it is the standard keystone body (14.9 x 19.2 opening above).

// ---------- Right edge: OLD power-cable notch (replaced by the C14 inlet in v0.11, OFF by default) ----------
// pn_enable = true brings back the 25 x 20 notch (set c14_enable = false with it, they would overlap at the default position).
// For the AC cord coming out of the Apevia ITX-PFC500W's inlet (IEC C14, so a C13 cord end).
// ESTIMATE: the cord end is about 20 mm; the notch is a rounded slot open to the right edge.
pn_enable = false;
pn_w = 25;                   // ESTIMATE: notch width, along Y
pn_d = 20;                   // ESTIMATE: notch depth, along X, measured in from the right edge
pn_y = plate_d * 0.75;       // ESTIMATE: centre Y, the middle of the high-Y half (221.5)
pn_r = 3;                    // ESTIMATE: inner corner radius

// ---------- Case corner keep-out (upper right) ----------
// The case has an inside corner radius in the upper right. Nothing may sit in the corner beyond that arc.
// ESTIMATE both values: measure the real case. The arc is drawn on the preview.
case_corner_r    = 12;       // ESTIMATE: inside radius of the case wall corner, upper right
case_wall_inset  = 3;        // ESTIMATE: how far the case's inner wall is inset from the plate edge (plate edge to wall)
case_cx = plate_w - case_wall_inset - case_corner_r;   // centre of the corner arc (X 423.15)
case_cy = plate_d - case_wall_inset - case_corner_r;   // centre of the corner arc (Y 280.275)

// ---------- Exhaust fan openings, right strip ----------
// TWO 40 x 40 x 10 mm exhaust fans (Noctua NF-A4x10 FLX, 12 V, 32 mm hole pitch), each a round opening plus 4 screw holes
// on a square. Fan #1 is at (fan_x, fan_y0), mid-height on the right strip. Fan #2 is at (fan2_x, fan2_y), the UPPER RIGHT
// CORNER of the plate. fan_count = 1 cuts only fan #1, 2 cuts both.
// Common square screw pitches: 40 mm fan = 32, 60 = 50, 80 = 71.5, 92 = 82.5, 120 = 105.
fan_count   = 2;             // 1 or 2
fan_size    = 40;            // fan frame size
fan_pitch   = 32;            // screw hole spacing (square). Noctua NF-A4x10: 32 x 32 mm. Change together with fan_size.
fan_open_d  = 38;            // ESTIMATE: round airflow opening (about fan_size - 2)
fan_screw_d = 3.4;           // M3 clearance, typical 40 mm fan holes are 3.2 to 4.3
fan_x       = plate_w - strip_w / 2;   // centre X of fan #1: the middle of the right strip
fan_y0      = 160;           // ESTIMATE: centre Y of fan #1
fan2_x      = plate_w - strip_w / 2;   // centre X of fan #2: same column as fan #1
fan2_y      = case_cy - fan_size / 2;  // centre Y of fan #2: its frame top sits where the case corner arc starts (Y 260.3), so the
                                       // frame, opening and holes are all clear of the arc. Override with a number (e.g. 268.3) to move it up.
                                       // The top web to the plate edge is then plate_d - fan2_y - fan_open_d/2 (16 mm)
if (fan_size + 6 > strip_w) echo("WARNING: fan is wider than the right strip, it would run into the open area");

// ---------- IEC C14 panel inlet, right strip (v0.11, replaces the power-cable notch) ----------
// Screw-mount C14 inlet (uxcell B0FC5QWD5K, Schurter 6061 series data sheet): rectangular cut-out 27.0 +0.2 x 19.5 +0.2 mm
// (cut at 27.2 x 19.7), two 3.5 mm screw holes on 40 mm centres along the cut-out's long axis, flange about 50 x 30 mm.
// A CLOSED hole, not an edge notch. The 50 mm flange is longer than the 47.6 mm right strip is wide, so the long axis runs
// along Y (c14_rot = 90) and the flange is 30 mm wide across the strip. The default centre is halfway between the two fan frames.
// ESTIMATE: the flange size (reference only, not cut) and the position. The cut-out and holes are from the data sheet.
c14_enable     = true;
c14_w          = 27.2;       // cut-out size along its long axis (data sheet 27.0 +0.2)
c14_h          = 19.7;       // cut-out size across (data sheet 19.5 +0.2)
c14_hole_d     = 3.5;        // mounting hole diameter
c14_hole_pitch = 40;         // mounting hole spacing, along the long axis, centred on the cut-out
c14_rot        = 90;         // 90 = long axis along Y (default, the flange fits the strip), 0 = long axis along X (the flange does not fit)
c14_r          = 2;          // cut-out corner radius (min_inside_r applies if larger)
c14_flange_l   = 50;         // ESTIMATE: flange length (reference, not cut, drawn on the preview)
c14_flange_w   = 30;         // ESTIMATE: flange width (reference, not cut)
c14_min_web    = 5;          // web wanted on all sides (edges, fans, case corner), warnings only
c14_x          = plate_w - strip_w / 2;                                    // centre X: the middle of the right strip
c14_y          = ((fan_y0 + fan_size/2) + (fan2_y - fan_size/2)) / 2;      // centre Y: halfway between the fan #1 and fan #2 frames (210.1)

// ---------- Logitech MX Keys Mini ----------
// Logitech data sheet: 295.99 W x 131.95 D x 20.97 H, 506.4 g.
kb_w = 295.99;
kb_d = 131.95;
kb_h = 20.97;
kb_front_margin = 6;         // ESTIMATE: gap from the front edge to the keyboard's front edge. Was 12 in v0.2; reduced so less of the keyboard hangs over the opening.
kb_x = (plate_w - kb_w) / 2; // centred left-right
kb_y = kb_front_margin;

// Rear riser slot: the MX Keys Mini has a raised hump (0.82 in tall) along its back edge, most of the
// keyboard width. This slot lets the hump drop in so the keyboard lies flat.
// ESTIMATE: 11 x 2 in from the owner; the exact hump outline is not published.
// The slot's rear edge lines up with the keyboard's rear edge (high-Y side), centred left-right.
// It overlaps the open notch, so the two merge into one opening (see README).
riser_slot  = true;
riser_len   = 11 * 25.4;     // 279.4 ESTIMATE, along X
riser_wid   = 2 * 25.4;      // 50.8  ESTIMATE, along Y
riser_rear_inset = 0;        // ESTIMATE: how far the slot's rear edge sits in front of the keyboard's rear edge

// Storage access hole. ESTIMATE: location and size are placeholders.
// v0.4: the bridge of plate between this hole and the riser slot is removed. With merge_access_riser = true the
// hole runs from access_y all the way to the riser slot's front edge, keeping its own width (access_w), so the
// outline keeps a step where the wider riser slot starts. That step is what locates the keyboard.
merge_access_riser = true;
// It sits under the keyboard footprint so the keyboard covers it.
access_hole = true;
access_w = 240;              // ESTIMATE, along X, centred on the keyboard
access_d = 58;               // ESTIMATE, along Y
access_y = 28;               // ESTIMATE: from the front edge to the hole's front edge. Only used when kb_merge_web = false (v0.9: 14 -> 28 so the keyboard slot fits in front of it)
access_r = 8;                // corner radius

// Keyboard retention rails (3D only). Off for the plain-slab test.
kb_rails = false;
rail_h = 6;                  // ESTIMATE
rail_t = 2.5;                // ESTIMATE
rail_clr = 1.0;              // ESTIMATE

// ---------- Split prints (v0.12). One-piece view="3d" ignores these. ----------
// The left and right wings meet only on the 8 mm front strip, so a two-piece cut goes through that strip.
// A four-piece cut also separates the two rear fingers at the U-notch floor, where each finger is 47.6 mm wide.
split_x = plate_w / 2;       // X of the front-strip cut (default: plate centre, 219.075)
split_y = open_y - 10;       // Y of the finger cut (default 107.475). 10 mm below the notch floor so the finger-key pockets clear the power-button hole.
print_tol = 0.20;            // ESTIMATE: clearance added to key pockets and pin holes, per the printed fit
pin_d = 1.75;                // alignment pin: 1.75 mm filament. Hole is pin_d + print_tol
key_front_neck = 3.0;        // bowtie neck at the cut, front-strip joint (strip is 8 mm)
key_front_head = 5.2;        // bowtie head, front-strip joint
key_front_depth = 3.2;       // how far the bowtie reaches into each half, along X
key_finger_neck = 8.0;       // bowtie neck, finger joint (strip is 47.6 mm)
key_finger_head = 13.0;      // bowtie head, finger joint
key_finger_depth = 6.0;      // how far the bowtie reaches into each piece, along Y
finger_key_inset = 12.0;     // first finger-key centre, measured in from the outer plate edge along the 47.6 mm strip
finger_key_pitch = 22.0;     // spacing of the two finger keys along the strip

// ---------- 180 mm print set (s180). Each piece must stay within 170 x 170 mm. ----------
// Three cuts across X split the 438 mm plate into strips no wider than 147 mm.
// The front body is cut from the fingers at s180_y_front. Each finger is then cut again
// so neither finger piece is taller than 170 mm. Cuts sit in solid plate, away from
// the switch, the ports, the fans, and the C14 inlet.
s180_x1 = plate_w / 3;           // 146.05
s180_x2 = 2 * plate_w / 3;       // 292.10
s180_y_front = open_y - 10;      // 107.475, same height as the quarter cut
s180_y_left = 168;               // between USB 2.0 #2 (Y 155) and DisplayPort (Y 203)
s180_y_right = 126;              // below fan #1 (opening starts near Y 141); upper piece stays under 170 mm: gap between keyboard and rail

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

// ----- port shapes, drawn centred on the origin with the long axis along Y -----
module keystone_open() {                     // full rectangle plus dog-bone ears so a round bit can reach the corners
    w = ks_w + 2*cut_clr; h = ks_h + 2*cut_clr; r = min_inside_r;
    square([w, h], center = true);
    for (sx = [-1, 1], sy = [-1, 1]) translate([sx * (w/2 - r/sqrt(2)), sy * (h/2 - r/sqrt(2))]) circle(r);
}
module keystone_pocket() { offset(1) square([ks_pocket_w - 2, ks_pocket_h - 2], center = true); }
module panel_cut(w, l, pitch) {              // body hole + two screw holes
    bw = w + 2*cut_clr; bl = l + 2*cut_clr; r = min(ir(1), bw/2 - 0.01);
    offset(r) square([bw - 2*r, bl - 2*r], center = true);
    for (d = [-pitch/2, pitch/2]) translate([0, d]) circle(d = screw_clr);
}
module nut_pockets(pitch, af) {              // hex nut traps on the rear (relief layer)
    for (d = [-pitch/2, pitch/2])
        translate([0, d]) rotate(30) circle(d = (af + 0.3) / cos(30), $fn = 6);
}
// place children at slot i of the left column, rotated by port_rot
module at_port(i) { translate([port_x, port_y(i)]) rotate(port_rot) children(); }

eth_keystone = (eth_style == "keystone");

module open_area() {                         // U-shaped notch open to the high-Y edge
    translate([open_x, open_y]) hull() {
        translate([ir(open_r), ir(open_r)]) circle(ir(open_r));
        translate([open_w - ir(open_r), ir(open_r)]) circle(ir(open_r));
        translate([0, open_d]) square([open_w, 1]);   // runs past the top edge
    }
}
module c14_cut() {                           // closed rectangular hole plus two screw holes
    translate([c14_x, c14_y]) rotate(c14_rot) {
        crect(0, 0, c14_w, c14_h, ir(c14_r));
        for (d = [-c14_hole_pitch/2, c14_hole_pitch/2]) translate([d, 0]) circle(d = c14_hole_d);
    }
}
module power_notch() {                       // rounded slot open to the right edge
    translate([plate_w - pn_d, pn_y - pn_w/2]) hull() {
        translate([ir(pn_r), ir(pn_r)]) circle(ir(pn_r));
        translate([ir(pn_r), pn_w - ir(pn_r)]) circle(ir(pn_r));
        translate([pn_d, 0]) square([1, pn_w]);
    }
}
function fan_pos(k) = k == 0 ? [fan_x, fan_y0] : [fan2_x, fan2_y];
module fans(holes_only = false) {
    for (k = [0 : min(fan_count, 2) - 1]) translate(fan_pos(k)) {
        circle(d = fan_open_d);
        for (sx = [-1, 1], sy = [-1, 1]) translate([sx * fan_pitch/2, sy * fan_pitch/2]) circle(d = fan_screw_d);
    }
}

// Access hole stretched back to the riser slot (front corners rounded, rear end square so it merges cleanly).
module access_merged() {
    y_front = (kb_slot_enable && kb_merge_web) ? kb_slot_y - kb_slot_w/2 + 1 : access_y;   // merged: the front corners start inside the slot
    y_rear  = kb_y + kb_d - riser_rear_inset - riser_wid + 1;      // 1 mm into the riser slot
    translate([kb_x + kb_w/2 - access_w/2, y_front]) hull() {
        translate([ir(access_r), ir(access_r)]) circle(ir(access_r));
        translate([access_w - ir(access_r), ir(access_r)]) circle(ir(access_r));
        translate([0, y_rear - y_front - 1]) square([access_w, 1]);
    }
}

module pp_cut() {                            // one Powerpole pair cut-out, centred on (0,0)
    if (pp_style == "round") circle(d = pp_hole_d + 2*cut_clr);
    else rotate(pp_slot_rot) {
        r = min(ir(1.5), (pp_slot_w + 2*cut_clr) / 2 - 0.01);
        offset(r) square([pp_slot_w + 2*cut_clr - 2*r, pp_slot_h + 2*cut_clr - 2*r], center = true);
        for (d = [-pp_mount_pitch/2, pp_mount_pitch/2]) translate([0, d]) circle(d = pp_mount_d + 2*cut_clr);
    }
}
function pp_y_at(i) = pp_y - i * pp_pitch;

// Keyboard slot. With kb_merge_web the slot also gets a block up into the access hole (X range of the hole), so the slot and the
// hole are one opening with no web between them. Closing (offset(r=-R) offset(delta=R)) rounds the plate corners at the step, opening
// (offset(r=R) offset(delta=-R)) rounds the opening's own corners, both with R = min_inside_r or more.
module kb_slot2d() {
    R = ir(kb_slot_r);
    sx0 = kb_slot_x - kb_slot_l/2; sy0 = kb_slot_y - kb_slot_w/2;
    ax0 = kb_x + kb_w/2 - access_w/2;
    offset(r = R) offset(delta = -R) offset(r = -R) offset(delta = R) union() {
        translate([sx0, sy0]) square([kb_slot_l, kb_slot_w]);
        if (kb_merge_web && access_hole && riser_slot && merge_access_riser)
            translate([ax0, sy0]) square([access_w, kb_slot_w + 4*R]);
    }
}

module cuts2d() {                            // every through-cut
    open_area();
    if (pn_enable) power_notch();
    if (c14_enable) c14_cut();
    fans();
    at_port(0) { if (eth_keystone) keystone_open(); else panel_cut(eth_cut_w, eth_cut_l, eth_pitch); }
    at_port(1) keystone_open();
    at_port(2) keystone_open();
    at_port(3) panel_cut(dp_cut_w, dp_cut_l, dp_pitch);
    at_port(4) panel_cut(usb2_cut_w, usb2_cut_l, usb2_pitch);
    at_port(5) panel_cut(usb2_cut_w, usb2_cut_l, usb2_pitch);
    at_port(6) circle(d = sw_hole_d + 2*cut_clr);
    if (pp_enable) for (i = [0 : pp_count - 1]) translate([pp_x, pp_y_at(i)]) pp_cut();
    if (kb_slot_enable) kb_slot2d();
    if (riser_slot)
        translate([kb_x + kb_w/2 - riser_len/2, kb_y + kb_d - riser_rear_inset - riser_wid]) rrect(riser_len, riser_wid, ir(3));
    if (access_hole) {
        if (merge_access_riser && riser_slot) access_merged();
        else translate([kb_x + kb_w/2 - access_w/2, access_y]) rrect(access_w, access_d, ir(access_r));
    }
}
module cut_profile() { difference() { outline2d(); cuts2d(); } }
module relief_profile(force = false) {       // rear pockets: keystone ledges and nut traps
    if (force || keystone_relief) {
        at_port(1) keystone_pocket();
        at_port(2) keystone_pocket();
        if (eth_keystone) at_port(0) keystone_pocket();
    }
    if (force || nut_traps) {
        if (!eth_keystone) at_port(0) nut_pockets(eth_pitch, eth_nut_af);
        at_port(3) nut_pockets(dp_pitch, dp_nut_af);
        at_port(4) nut_pockets(usb2_pitch, usb2_nut_af);
        at_port(5) nut_pockets(usb2_pitch, usb2_nut_af);
        if (sw_nut_relief) at_port(6) rotate(30) circle(d = (sw_nut_af + 0.3) / cos(30), $fn = 6);
    }
}
module kerf_comp() { if (kerf != 0) offset(delta = kerf / 2) children(); else children(); }

// Keyboard guide rails (3D only): left and right of the keyboard, over the solid part of the plate.
module rails3d() {
    y1 = min(kb_y + kb_d, open_y - 2);
    for (x = [kb_x - rail_clr - rail_t, kb_x + kb_w + rail_clr])
        translate([x, kb_y, plate_t]) cube([rail_t, y1 - kb_y, rail_h]);
}

module slab3d() {
    difference() {
        union() {
            linear_extrude(plate_t) cut_profile();
            if (kb_rails) rails3d();
        }
        translate([0, 0, -0.01]) linear_extrude(plate_t - ks_ledge + 0.01) relief_profile();
    }
    // note: with relief on, the keystone openings still pass through the top ledge.
}

include <lip-plate-split.scad>

if (view == "3d") slab3d();
else if (view == "cut") kerf_comp() cut_profile();
else if (view == "relief") kerf_comp() relief_profile(force = true);
else if (view == "backer") kerf_comp() difference() { cut_profile(); relief_profile(force = true); }
else if (view == "split-left") split_left();
else if (view == "split-right") split_right();
else if (view == "quarter-1") quarter_1();
else if (view == "quarter-2") quarter_2();
else if (view == "quarter-3") quarter_3();
else if (view == "quarter-4") quarter_4();
else if (view == "key-front") key_front();
else if (view == "key-finger") key_finger();
else if (view == "assembled-split") assembled_split();
else if (view == "assembled-quarter") assembled_quarter();
else if (view == "s180-1") s180_1();
else if (view == "s180-2") s180_2();
else if (view == "s180-3") s180_3();
else if (view == "s180-4") s180_4();
else if (view == "s180-5") s180_5();
else if (view == "s180-6") s180_6();
else if (view == "s180-7") s180_7();
else if (view == "assembled-s180") assembled_s180();

// ---------- checks (printed to the console) ----------
if (!keystone_relief && plate_t > ks_ledge + 0.3)
    echo("NOTE: no keystone relief and the plate is thicker than the 1.6 mm ledge. Keystone jacks will not latch. Use a two-layer stack, relief, or thinner sheet.");
if ((strip_w - fan_open_d) / 2 < min_web) echo("NOTE: web beside the fan opening is thinner than min_web");
if (port_x - usb2_pitch/2 - screw_clr/2 < min_web) echo("NOTE: USB 2.0 screw hole is closer to the left edge than min_web");
if ((strip_w - sw_hole_d - 2*cut_clr) / 2 < min_web) echo("NOTE: web beside the switch hole is thinner than min_web");
if (port_pitch - (sw_hole_d/2 + cut_clr) - usb2_flange_w/2 < min_web) echo("NOTE: the switch hole is closer to the USB 2.0 flange above it than min_web");
// Powerpole checks: extent of one cut-out, then its distance to the plate edges and neighbours
pp_ext_x = pp_style == "round" ? pp_hole_d + 2*cut_clr : (pp_slot_rot == 90 ? pp_slot_h : pp_slot_w) + 2*cut_clr;
pp_ext_y = pp_style == "round" ? pp_hole_d + 2*cut_clr : (pp_slot_rot == 90 ? pp_slot_w : pp_slot_h) + 2*cut_clr;
if (pp_enable && plate_w - pp_x - pp_ext_x/2 < min_web) echo("NOTE: the Powerpole cut-out is closer to the right edge than min_web");
if (pp_enable && pp_x - pp_ext_x/2 < kb_x + kb_w + rail_clr + rail_t) echo("NOTE: the Powerpole cut-out touches the keyboard area or its rail");
if (pp_enable && pp_count > 1 && pp_pitch - pp_ext_y < min_web) echo("NOTE: the two Powerpole cut-outs are closer than min_web");
if (pp_enable && pp_y_at(max(pp_count, 1) - 1) - pp_ext_y/2 < min_web) echo("NOTE: the last Powerpole cut-out is closer to the front edge than min_web");
// Fan checks: distances from each opening to the plate edges, the other fan and the power-cable notch
function box_dist(p, x0, x1, y0, y1) = norm([max(x0 - p[0], 0, p[0] - x1), max(y0 - p[1], 0, p[1] - y1)]);
if (fan_count > 2) echo("NOTE: fan_count is more than 2, only two fan positions exist (fan_pos)");
for (k = [0 : min(fan_count, 2) - 1]) {
    p = fan_pos(k); r = fan_open_d / 2;
    if (plate_w - p[0] - r < min_web) echo("NOTE: a fan opening is closer to the right edge than min_web", k + 1);
    if (p[0] - r - (plate_w - strip_w) < min_web) echo("NOTE: a fan opening is closer to the open notch than min_web", k + 1);
    if (plate_d - p[1] - r < min_web) echo("NOTE: a fan opening is closer to the top edge than min_web", k + 1);
    if (p[1] - r < min_web) echo("NOTE: a fan opening is closer to the front edge than min_web", k + 1);
    if (pn_enable && box_dist(p, plate_w - pn_d, plate_w, pn_y - pn_w/2, pn_y + pn_w/2) - r < min_web) echo("NOTE: a fan opening is closer to the power-cable notch than min_web", k + 1);
    if (p[1] - r < open_y && p[1] + r > open_y) echo("NOTE: a fan opening crosses the notch floor (open_y). The right strip is weakened at its root", k + 1);
}
// Case corner keep-out: the arc covers the corner quadrant x > case_cx, y > case_cy. Every point of a circle that lies in that
// quadrant must be at least min_web inside the arc: distance from (case_cx, case_cy) <= case_corner_r - min_web.
function circ_pts(p, r) = [for (t = [0 : 5 : 355]) [p[0] + r * cos(t), p[1] + r * sin(t)]];
function arc_reach(p, r) = max(concat([0], [for (q = circ_pts(p, r)) (q[0] > case_cx && q[1] > case_cy) ? norm([q[0] - case_cx, q[1] - case_cy]) : 0]));
for (k = [0 : min(fan_count, 2) - 1]) {
    p = fan_pos(k);
    if (arc_reach(p, fan_open_d/2) > case_corner_r - min_web) echo("NOTE: a fan opening is within min_web of the case corner arc", k + 1);
    for (sx = [-1, 1], sy = [-1, 1])
        if (arc_reach([p[0] + sx*fan_pitch/2, p[1] + sy*fan_pitch/2], fan_screw_d/2) > case_corner_r - min_web)
            echo("NOTE: a fan screw hole is within min_web of the case corner arc", k + 1);
    // the 40 mm frame corners, for information: a corner inside the quadrant but outside the arc would hit the case wall
    for (sx = [-1, 1], sy = [-1, 1]) let (q = [p[0] + sx*fan_size/2, p[1] + sy*fan_size/2])
        if (q[0] > case_cx && q[1] > case_cy && norm([q[0] - case_cx, q[1] - case_cy]) > case_corner_r) echo("NOTE: a fan frame corner is outside the case corner arc", k + 1);
}
if (fan_count > 1 && norm(fan_pos(1) - fan_pos(0)) - fan_open_d < min_web) echo("NOTE: web between the two fan openings is thinner than min_web");
if (pp_enable) for (k = [0 : min(fan_count, 2) - 1]) if (norm([pp_x, pp_y] - fan_pos(k)) - fan_open_d/2 - pp_ext_y/2 < min_web) echo("NOTE: a Powerpole cut-out may be too close to a fan opening");
// Keyboard storage slot checks (webs of plate left around the slot)
kbs_x0 = kb_slot_x - kb_slot_l/2; kbs_x1 = kb_slot_x + kb_slot_l/2;
kbs_y0 = kb_slot_y - kb_slot_w/2; kbs_y1 = kb_slot_y + kb_slot_w/2;
kb_merged = kb_slot_enable && kb_merge_web && access_hole && riser_slot && merge_access_riser;
if (kb_slot_enable) {
    ax0 = kb_x + kb_w/2 - access_w/2; ax1 = ax0 + access_w;
    if (kbs_y0 - fit_gap < min_web) echo("NOTE: the keyboard slot is closer to the front edge than min_web (the front strip is the link between the two wings)");
    if (kbs_x0 - fit_gap < min_web || plate_w - kbs_x1 - fit_gap < min_web) echo("NOTE: the keyboard slot is closer to the left or right edge than min_web");
    if (kbs_y0 - fit_gap < 8) echo("NOTE: the plate web between the keyboard slot and the front edge is under 8 mm (the ideal)");
    if (kb_merged) {
        if (ax0 - kbs_x0 < min_web || kbs_x1 - ax1 < min_web) echo("NOTE: the merged access hole is within min_web of the slot ends, the step is too small");
        if (ax0 < kbs_x0 || ax1 > kbs_x1) echo("NOTE: the access hole is wider than the keyboard slot, the opening is no longer stepped (slot narrower than the hole)");
    } else if (access_hole) {
        if (kbs_x1 > ax0 - min_web && kbs_x0 < ax1 + min_web && access_y - kbs_y1 < min_web && kbs_y0 < access_y + access_d) echo("NOTE: the keyboard slot is closer to the storage access hole than min_web");
    }
    if (!kb_merged && kbs_y1 + min_web > open_y && kbs_x1 > open_x - min_web && kbs_x0 < open_x + open_w + min_web) echo("NOTE: the keyboard slot is closer to the open area than min_web");
    for (k = [0 : min(fan_count, 2) - 1]) if (box_dist(fan_pos(k), kbs_x0, kbs_x1, kbs_y0, kbs_y1) - fan_open_d/2 < min_web) echo("NOTE: the keyboard slot is closer to a fan opening than min_web", k + 1);
    if (box_dist([port_x, port_y(6)], kbs_x0, kbs_x1, kbs_y0, kbs_y1) - (sw_hole_d + 2*cut_clr)/2 < min_web) echo("NOTE: the keyboard slot is closer to the power button hole than min_web");
}
// C14 inlet checks (c14_min_web of plate on all sides, including the flange and its screws)
function c14_ext(l, w) = [abs(cos(c14_rot)) * l/2 + abs(sin(c14_rot)) * w/2, abs(sin(c14_rot)) * l/2 + abs(cos(c14_rot)) * w/2];   // half X and Y extents
function c14_hole(i) = [c14_x + (i - 0.5) * c14_hole_pitch * cos(c14_rot), c14_y + (i - 0.5) * c14_hole_pitch * sin(c14_rot)];
function box_gap(a, b) = norm([max(b[0] - a[1], a[0] - b[1], 0), max(b[2] - a[3], a[2] - b[3], 0)]);   // a, b = [x0, x1, y0, y1]
if (c14_enable) {
    cw = c14_ext(c14_w, c14_h); fl = c14_ext(c14_flange_l, c14_flange_w);
    if (c14_rot != 0 && c14_rot != 90) echo("NOTE: c14_rot should be 0 or 90, the web checks assume it");
    for (e = [[cw, "cut-out"], [fl, "flange"]]) {
        if (plate_w - (c14_x + e[0][0]) < c14_min_web) echo("NOTE: the C14", e[1], "is closer to the right edge than c14_min_web");
        if ((c14_x - e[0][0]) - (plate_w - strip_w) < c14_min_web) echo("NOTE: the C14", e[1], "is closer to the open notch than c14_min_web (the right strip is too narrow, turn the inlet or move it)");
        if (plate_d - (c14_y + e[0][1]) < c14_min_web) echo("NOTE: the C14", e[1], "is closer to the top edge than c14_min_web");
        if ((c14_y - e[0][1]) - open_y < c14_min_web) echo("NOTE: the C14", e[1], "reaches the root of the right strip (notch floor)");
    }
    for (i = [0, 1]) {
        h = c14_hole(i);
        if (plate_w - (h[0] + c14_hole_d/2) < c14_min_web || (h[0] - c14_hole_d/2) - (plate_w - strip_w) < c14_min_web) echo("NOTE: a C14 screw hole is closer to an edge than c14_min_web");
        if (plate_d - (h[1] + c14_hole_d/2) < c14_min_web) echo("NOTE: a C14 screw hole is closer to the top edge than c14_min_web");
    }
    for (k = [0 : min(fan_count, 2) - 1]) {
        p = fan_pos(k);
        if (box_dist(p, c14_x - cw[0], c14_x + cw[0], c14_y - cw[1], c14_y + cw[1]) - fan_open_d/2 < c14_min_web) echo("NOTE: the C14 cut-out is closer to a fan opening than c14_min_web", k + 1);
        for (i = [0, 1]) if (norm(c14_hole(i) - p) - fan_open_d/2 - c14_hole_d/2 < c14_min_web) echo("NOTE: a C14 screw hole is closer to a fan opening than c14_min_web", k + 1);
        for (sx = [-1, 1], sy = [-1, 1], i = [0, 1]) if (norm(c14_hole(i) - (p + [sx * fan_pitch/2, sy * fan_pitch/2])) - fan_screw_d/2 - c14_hole_d/2 < c14_min_web) echo("NOTE: a C14 screw hole is closer to a fan screw hole than c14_min_web", k + 1);
        if (box_gap([c14_x - fl[0], c14_x + fl[0], c14_y - fl[1], c14_y + fl[1]], [p[0] - fan_size/2, p[0] + fan_size/2, p[1] - fan_size/2, p[1] + fan_size/2]) < c14_min_web) echo("NOTE: the C14 flange is closer to a fan frame than c14_min_web", k + 1);
    }
    // case corner keep-out: any corner of the flange inside the arc quadrant must stay c14_min_web inside the arc
    for (sx = [-1, 1], sy = [-1, 1]) {
        q = [c14_x + sx * fl[0], c14_y + sy * fl[1]];
        if (q[0] > case_cx && q[1] > case_cy && norm([q[0] - case_cx, q[1] - case_cy]) > case_corner_r - c14_min_web) echo("NOTE: the C14 flange is within c14_min_web of the case corner arc");
    }
    if (pn_enable) echo("NOTE: pn_enable and c14_enable are both on, the old notch and the C14 inlet overlap");
}
if (sw_head_d < sw_hole_d) echo("NOTE: sw_head_d is smaller than sw_hole_d, check the values");
if ((strip_w - sw_head_d) / 2 < 0) echo("NOTE: the switch head is wider than the left strip");
if (pn_enable && strip_w - pn_d < 2 * min_web) echo("NOTE: right strip beside the power notch is thinner than 2 x min_web");
