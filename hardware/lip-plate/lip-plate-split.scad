// Split-print geometry for the lip plate. Included by lip-plate.scad.
// One-piece view="3d" does not use these modules.
//
// Joints are plain butt joints. Pieces meet flush and are edge-glued.
// There are no keys, pockets, or pin holes.
//
// 300 mm set: one cut at split_x, through the front strip only.
// 256 mm set: that same strip cut, plus one cut across each side finger.
// 180 mm set: two cuts across the front strip, one cut across the right finger,
// and two cuts across the left finger. The left finger has no gap wide enough
// for a second cut with 10 mm to the ports on both sides.

module keep_left()  { translate([-1, -1]) square([split_x + 1, plate_d + 2]); }
module keep_right() { translate([split_x, -1]) square([plate_w - split_x + 1, plate_d + 2]); }
module keep_below(y) { translate([-1, -1]) square([plate_w + 2, y + 1]); }
module keep_above(y) { translate([-1, y]) square([plate_w + 2, plate_d - y + 1]); }
module keep_x(x0, x1) { translate([x0, -1]) square([x1 - x0, plate_d + 2]); }
module keep_y(y0, y1) { translate([-1, y0]) square([plate_w + 2, y1 - y0]); }

module split_left() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) keep_left();
    }
}
module split_right() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) keep_right();
    }
}

module quarter_1() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) intersection() { keep_left(); keep_below(split_y_left); }
    }
}
module quarter_2() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) intersection() { keep_right(); keep_below(split_y_right); }
    }
}
module quarter_3() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) intersection() { keep_left(); keep_above(split_y_left); }
    }
}
module quarter_4() {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) intersection() { keep_right(); keep_above(split_y_right); }
    }
}

module s180_blank(x0, x1, y0, y1) {
    intersection() {
        slab3d();
        linear_extrude(plate_t + 0.2) intersection() {
            keep_x(x0, x1);
            keep_y(y0, y1);
        }
    }
}

module s180_1() { s180_blank(-1, s180_x1, -1, s180_y_left_low); }
module s180_2() { s180_blank(s180_x1, s180_x2, -1, kb_front_strip); }
module s180_3() { s180_blank(s180_x2, plate_w + 1, -1, s180_y_right); }
module s180_4() { s180_blank(-1, s180_x1, s180_y_left_low, s180_y_left_high); }
module s180_5() { s180_blank(-1, s180_x1, s180_y_left_high, plate_d + 1); }
module s180_6() { s180_blank(s180_x2, plate_w + 1, s180_y_right, plate_d + 1); }

module assembled_split() {
    color("#4a78b5") split_left();
    color("#3d6a4a") split_right();
}
module assembled_quarter() {
    color("#4a78b5") quarter_1();
    color("#3d6a4a") quarter_2();
    color("#6b4c9a") quarter_3();
    color("#a15c38") quarter_4();
}
module assembled_s180() {
    color("#4a78b5") s180_1();
    color("#c47b2b") s180_2();
    color("#3d6a4a") s180_3();
    color("#6b4c9a") s180_4();
    color("#3d5a80") s180_5();
    color("#a15c38") s180_6();
}
