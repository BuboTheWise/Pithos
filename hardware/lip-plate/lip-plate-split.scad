// Split-print geometry for the lip plate. Included by lip-plate.scad.
// One-piece view="3d" does not use these modules.
//
// Joint: a through-thickness bowtie (butterfly) key plus 1.75 mm filament pins.
// The plate is 3.175 mm thick, so M3 heat-set inserts do not fit. A male dovetail
// on the part would grow the bounding box; quarters are already 219 mm wide, so
// the keys are separate and every piece stays inside the original outline.
// Keys drop in from the top face and sit flush. Pins lock each key to both sides.

pin_hole_d = pin_d + print_tol;
front_key_y = kb_front_strip / 2;
front_pin_span = key_front_depth * 0.55;
finger_pin_span = key_finger_depth * 0.58;
finger_key_x_left = [finger_key_inset, finger_key_inset + finger_key_pitch];
finger_key_x_right = [plate_w - finger_key_inset - finger_key_pitch, plate_w - finger_key_inset];

module bowtie_2d(neck, head, depth) {
    polygon([
        [-depth, -head / 2],
        [0, -neck / 2],
        [depth, -head / 2],
        [depth,  head / 2],
        [0,  neck / 2],
        [-depth,  head / 2]
    ]);
}

module bowtie_pocket_2d(neck, head, depth) {
    offset(delta = print_tol) bowtie_2d(neck, head, depth);
}

module key_front_2d() {
    bowtie_2d(key_front_neck, key_front_head, key_front_depth);
}

module key_finger_2d() {
    bowtie_2d(key_finger_neck, key_finger_head, key_finger_depth);
}

module pin_holes_front() {
    // Pins pass through the bowtie wings and the plate, so they lock the key to both halves.
    for (sx = [-1, 1])
        translate([split_x + sx * front_pin_span, front_key_y])
            circle(d = pin_hole_d);
}

module pin_holes_finger(xs) {
    for (x = xs, sy = [-1, 1])
        translate([x, split_y + sy * finger_pin_span])
            circle(d = pin_hole_d);
}

module pockets_front() {
    translate([split_x, front_key_y])
        bowtie_pocket_2d(key_front_neck, key_front_head, key_front_depth);
    pin_holes_front();
}

module pockets_finger_left() {
    for (x = finger_key_x_left)
        translate([x, split_y]) rotate(90)
            bowtie_pocket_2d(key_finger_neck, key_finger_head, key_finger_depth);
    pin_holes_finger(finger_key_x_left);
}

module pockets_finger_right() {
    for (x = finger_key_x_right)
        translate([x, split_y]) rotate(90)
            bowtie_pocket_2d(key_finger_neck, key_finger_head, key_finger_depth);
    pin_holes_finger(finger_key_x_right);
}

module keep_left()  { translate([-1, -1]) square([split_x + 1, plate_d + 2]); }
module keep_right() { translate([split_x, -1]) square([plate_w - split_x + 1, plate_d + 2]); }
module keep_front() { translate([-1, -1]) square([plate_w + 2, split_y + 1]); }
module keep_rear()  { translate([-1, split_y]) square([plate_w + 2, plate_d - split_y + 1]); }
module keep_all()   { translate([-1, -1]) square([plate_w + 2, plate_d + 2]); }

module split_left() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_left(); keep_all(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) pockets_front();
    }
}

module split_right() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_right(); keep_all(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) pockets_front();
    }
}

module quarter_1() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_left(); keep_front(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) union() {
            pockets_front();
            pockets_finger_left();
        }
    }
}

module quarter_2() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_right(); keep_front(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) union() {
            pockets_front();
            pockets_finger_right();
        }
    }
}

module quarter_3() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_left(); keep_rear(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) pockets_finger_left();
    }
}

module quarter_4() {
    difference() {
        intersection() {
            slab3d();
            linear_extrude(plate_t + 0.2) intersection() { keep_right(); keep_rear(); }
        }
        translate([0, 0, -0.05]) linear_extrude(plate_t + 0.1) pockets_finger_right();
    }
}

module key_with_pins(pin_span) {
    for (sx = [-1, 1])
        translate([sx * pin_span, 0, -0.05])
            cylinder(d = pin_hole_d, h = plate_t + 0.1);
}

module key_front() {
    difference() {
        linear_extrude(plate_t) key_front_2d();
        key_with_pins(front_pin_span);
    }
}

module key_finger() {
    difference() {
        linear_extrude(plate_t) key_finger_2d();
        key_with_pins(finger_pin_span);
    }
}

module assembled_split() {
    color("#4a78b5") split_left();
    color("#3d6a4a") split_right();
    color("#c47b2b") translate([split_x, front_key_y, 0]) key_front();
}

module assembled_quarter() {
    color("#4a78b5") quarter_1();
    color("#3d6a4a") quarter_2();
    color("#6b4c9a") quarter_3();
    color("#a15c38") quarter_4();
    color("#c47b2b") {
        translate([split_x, front_key_y, 0]) key_front();
        for (x = finger_key_x_left) translate([x, split_y, 0]) rotate(90) key_finger();
        for (x = finger_key_x_right) translate([x, split_y, 0]) rotate(90) key_finger();
    }
}

if (split_x < key_front_depth + 8 || split_x > plate_w - key_front_depth - 8)
    echo("NOTE: split_x is too close to a plate edge for the front key");
if (split_y < 20 || split_y > open_y + 0.01)
    echo("NOTE: split_y should sit at or below the notch floor and above the keyboard opening");
if (port_y(6) - (sw_hole_d + 2 * cut_clr) / 2 - (split_y + key_finger_depth + print_tol) < min_web)
    echo("NOTE: a finger-key pocket is closer to the power-button hole than min_web");
if (key_front_head + 2 * print_tol + 1.6 > kb_front_strip)
    echo("NOTE: the front bowtie is too wide for the front strip");
