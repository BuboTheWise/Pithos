// Render helper for the 3D picture only (not an export). Adds red FAN labels and rings on top of the plate.
// Run:  xvfb-run -a openscad -o render.png --imgsize=1024,704 --projection=p --camera=219,147,0,48,0,18,1150 --colorscheme=Tomorrow render-3d.scad
include <lip-plate.scad>
module ring(p, d) { translate([p[0], p[1], plate_t]) difference() { cylinder(d = d + 3, h = 0.6, $fn = 64); translate([0, 0, -1]) cylinder(d = d, h = 3, $fn = 64); } }
color("red") {
    for (k = [0 : min(fan_count, 2) - 1]) ring(fan_pos(k), fan_open_d);
    translate([plate_w - strip_w - 6, fan_pos(0)[1] - 3.5, plate_t]) linear_extrude(0.8) text("FAN 1  >", size = 8, halign = "right");
    if (fan_count > 1) translate([plate_w - strip_w - 6, fan_pos(1)[1] - 3.5, plate_t]) linear_extrude(0.8) text("FAN 2  >", size = 8, halign = "right");
}
