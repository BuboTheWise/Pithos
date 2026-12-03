#!/usr/bin/env python3
"""Render preview.png from the exported SVGs plus the parameters in lip-plate.scad.

Usage: python3 preview.py cut.svg relief.svg preview.png
The plate outline and every cut come from the real OpenSCAD export; callouts come from the .scad parameters.
"""
import re, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.path import Path
from matplotlib.patches import PathPatch, Rectangle

here = __file__.rsplit("/", 1)[0] if "/" in __file__ else "."
SRC = open(f"{here}/lip-plate.scad").read()
OVR = {}
for a_ in sys.argv[4:]:
    if "=" in a_:
        k_, v_ = a_.split("=", 1)
        try: OVR[k_] = float(v_)
        except ValueError: pass
P = {}
for line in SRC.splitlines():
    m = re.match(r"^([a-z_0-9]+)\s*=\s*([^;]+);", line)
    if m:
        try:
            P[m.group(1)] = eval(m.group(2), {"cos": lambda d: __import__("math").cos(__import__("math").radians(d))}, dict(P))
        except Exception:
            pass
        if m.group(1) in OVR:
            P[m.group(1)] = OVR[m.group(1)]

for arg in sys.argv[4:]:                  # overrides, same as openscad -D: name=value
    if "=" in arg:
        k, v = arg.split("=", 1)
        try:
            P[k] = float(v)
        except ValueError:
            pass

def svg_path(fn):
    txt = open(fn).read()
    verts, codes = [], []
    for d in re.findall(r'd="([^"]+)"', txt):
        for sub in d.split("z"):
            pts = re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)
            if len(pts) < 3:
                continue
            xy = [(float(x), -float(y)) for x, y in pts]
            verts += xy + [xy[0]]
            codes += [Path.MOVETO] + [Path.LINETO] * (len(xy) - 1) + [Path.CLOSEPOLY]
    return Path(verts, codes)

cut, relief = svg_path(sys.argv[1]), svg_path(sys.argv[2])
W, D = P["plate_w"], P["plate_d"]
fig, ax = plt.subplots(figsize=(17, 12.5), dpi=110)
ax.add_patch(PathPatch(cut, fc="#e8eef5", ec="black", lw=1.3, fill=True))
ax.add_patch(PathPatch(relief, fc="none", ec="#c0392b", lw=0.8, ls="--"))

BLUE, GREEN, RED, GREY = "#1a3c6e", "#2c7a3f", "#c0392b", "#666"
ox, oy, ow, od = P["open_x"], P["open_y"], P["open_w"], P["open_d"]

# open area label
ax.text(ox + ow * 0.62, oy + 75, "OPEN AREA for the BC-250 case\\n(U-notch from the hinge edge)".replace("\\n", "\n"),
        ha="center", va="center", fontsize=15, color="#999", weight="bold")
ax.text(ox + ow * 0.62, oy + 52, f"{ow:.1f} x {od:.1f} mm ({ow/25.4:.1f} x {od/25.4:.1f} in), inner corners R{P['open_r']:g} (ESTIMATE)",
        ha="center", fontsize=10, color="#777")

def dim_h(x0, x1, y, txt, off=2, c="black"):
    ax.annotate("", (x0, y), (x1, y), arrowprops=dict(arrowstyle="<->", lw=0.8, color=c))
    ax.text((x0 + x1) / 2, y + off, txt, ha="center", fontsize=9, color=c)
def dim_v(x, y0, y1, txt, left=True, c="black"):
    ax.annotate("", (x, y0), (x, y1), arrowprops=dict(arrowstyle="<->", lw=0.8, color=c))
    ax.text(x - 2 if left else x + 2, (y0 + y1) / 2, txt, rotation=90, va="center", ha="right" if left else "left", fontsize=9, color=c)

dim_h(0, W, -14, f"{W:.2f} mm (17.25 in)")
dim_v(-14, 0, D, f"{D:.3f} mm (11.625 in)")
dim_h(0, ox, D + 8, f"{ox:.1f}", c=GREY)
dim_h(ox, ox + ow, D + 8, f"{ow:.1f} open", c=GREY)
dim_h(ox + ow, W, D + 8, f"{ox:.1f}", c=GREY)
dim_v(W + 12, oy, D, f"{od:.1f} open depth", left=False, c=GREY)

# keyboard footprint
kx, ky, kw, kd = P["kb_x"], P["kb_y"], P["kb_w"], P["kb_d"]
ax.add_patch(Rectangle((kx, ky), kw, kd, fc="none", ec=GREEN, lw=1.4, ls=":"))
over = ky + kd - oy
ax.text(kx + kw / 2, 74.5, f"MX Keys Mini footprint {kw:g} x {kd:g}\n(front margin {ky:g}; rear {over:.1f} mm overhangs the opening)",
        ha="center", fontsize=9.5, color=GREEN)
# merged keyboard-area opening (storage access hole + riser slot + open area)
rx0 = kx + kw / 2 - P["riser_len"] / 2
ry0 = ky + kd - P["riser_rear_inset"] - P["riser_wid"]
ax0 = kx + kw / 2 - P["access_w"] / 2
MERGED = bool(re.search(r"^kb_merge_web\s*=\s*true", SRC, re.M) and "kb_merge_web=false" not in " ".join(sys.argv[4:]) and re.search(r"^kb_slot_enable\s*=\s*true", SRC, re.M))
if MERGED:
    ax.text(kx + kw / 2, 49, f"storage access hole {P['access_w']:g} wide, joined to the riser slot and to the keyboard slot below\n(no web: ONE stepped opening, Y {P['kb_slot_y'] - P['kb_slot_w'] / 2:g} to {ry0:.2f}), ESTIMATE",
            ha="center", va="center", fontsize=9.5)
else:
    ax.text(kx + kw / 2, (P["access_y"] + ry0) / 2 + 4, f"storage access hole {P['access_w']:g} wide, now joined to the riser slot\n(Y {P['access_y']:g} to {ry0:.2f}), ESTIMATE",
            ha="center", va="center", fontsize=9.5)
ax.text(kx + kw / 2, ry0 + 8, f"riser slot {P['riser_len']:.1f} x {P['riser_wid']:.1f} (ESTIMATE), merged with the open area above y={oy:.1f}",
        ha="center", fontsize=9.5, color=RED)
ax.add_patch(Rectangle((rx0, ry0), P["riser_len"], P["riser_wid"], fc="none", ec=RED, lw=0.8, ls=":"))
if MERGED:
    ax.text(kx + kw / 2, 33, "The slot step at X %.1f and %.1f (Y %.1f) keys the keyboard." % (kx + kw / 2 - P["access_w"] / 2, kx + kw / 2 + P["access_w"] / 2, P["kb_slot_y"] + P["kb_slot_w"] / 2),
            ha="center", fontsize=8.5, color="#555")
else:
    ax.text(kx + kw / 2, P["access_y"] + 8, "ONE continuous opening: no bridge between hole and slot. Step at Y=%.2f keys the keyboard." % ry0,
            ha="center", fontsize=9, color="#555")

# keyboard storage slot (through-cut); merged with the access hole behind it since v0.10
if re.search(r"^kb_slot_enable\s*=\s*true", SRC, re.M):
    sx, sy, sl, sw_ = P["kb_slot_x"], P["kb_slot_y"], P["kb_slot_l"], P["kb_slot_w"]
    ax.text(sx, sy, f"KEYBOARD SLOT {sw_:g} x {sl:g} (0.5 x 11.75 in), centre x={sx:.1f}, y={sy:g}" + (", merged with the hole above" if MERGED else ""),
            ha="center", va="center", fontsize=8.5, color="#0b6b3a", weight="bold")
    fs = sy - sw_ / 2
    ax.text(sx + sl / 2 + 3, fs / 2, f"front strip {fs:g} mm" + ("\n(only link of the wings)" if MERGED else ""), fontsize=6.5, ha="left", va="center", color="#0b6b3a", linespacing=0.95)

# left port column
px = P["port_x"]
eth_ks = 'eth_style   = "keystone"' in SRC
names = ["Ethernet " + ("keystone" if eth_ks else "panel (Maixbomr)"), "USB 3.0 keystone #1", "USB 3.0 keystone #2",
         "DisplayPort panel (MysRuida)", "USB 2.0 panel #1 (StarTech)", "USB 2.0 panel #2 (StarTech)",
         f"power button (Ulincos U16F5 latching), hole {P['sw_hole_d']:g} (cut {P['sw_hole_d'] + 2 * P['cut_clr']:g}), head {P['sw_head_d']:g} dashed"]
flanges = {3: (P["dp_flange_l"], P["dp_flange_w"]), 4: (P["usb2_flange_l"], P["usb2_flange_w"]), 5: (P["usb2_flange_l"], P["usb2_flange_w"])}
rot90 = P["port_rot"] % 180 == 90
for i, name in enumerate(names):
    y = P["port_y_top"] - i * P["port_pitch"]
    if i in flanges:
        fl, fw = flanges[i]
        w, h = (fl, fw) if rot90 else (fw, fl)
        ax.add_patch(Rectangle((px - w / 2, y - h / 2), w, h, fc="none", ec="#888", lw=0.7, ls="-."))
    if i == 6:
        ax.add_patch(plt.Circle((px, y), P["sw_head_d"] / 2, fc="none", ec="#888", lw=0.7, ls="-."))
    ax.text(ox + 6, y, f"{i}  {name}   (x={px:.1f}, y={y:g})", fontsize=9.5, va="center", color=BLUE)
ax.text(ox + 6, P["port_y_top"] + 20, "Left port column, back to front (grey dash-dot = flange outline, not cut; red dashed = rear pockets)",
        fontsize=9, color=BLUE, weight="bold")

# right side: fans (FAN 1 and FAN 2) and the case corner keep-out
import math
from matplotlib.patches import Polygon
fans = [(P["fan_x"], P["fan_y0"])]
if int(P["fan_count"]) > 1:
    fans.append((P["fan2_x"], P["fan2_y"]))
for j, (fx, fy) in enumerate(fans):
    ax.add_patch(Rectangle((fx - P["fan_size"] / 2, fy - P["fan_size"] / 2), P["fan_size"], P["fan_size"], fc="none", ec="#888", lw=0.7, ls="-."))
    ax.text(ox + ow - 6, fy - (9 if j == 0 else 0), f"FAN {j + 1}  (Noctua NF-A4x10 12 V, 40 mm)\nopening O{P['fan_open_d']:g}, 4 holes at {P['fan_pitch']:g} mm pitch\n(centre x={fx:.1f}, y={fy:.1f}) ESTIMATE",
            fontsize=9.5, va="center", ha="right", color="#b00020", weight="bold")
# case corner keep-out: arc of radius case_corner_r, wall inset case_wall_inset from the plate edge
ccx, ccy, cr, ins = P["case_cx"], P["case_cy"], P["case_corner_r"], P["case_wall_inset"]
arc = [(ccx + cr * math.cos(math.radians(t)), ccy + cr * math.sin(math.radians(t))) for t in range(0, 91, 3)]
ax.add_patch(Polygon([(ccx, P["plate_d"] - ins)] + arc[::-1][:0] + [(x, y) for x, y in arc[::-1]] + [(P["plate_w"] - ins, P["plate_d"] - ins)],
                     closed=True, fc="none", ec="#d32f2f", hatch="////", lw=0.8, alpha=0.8))
ax.plot([a for a, b in arc], [b for a, b in arc], color="#d32f2f", lw=1.4)
ax.plot([ccx - 25, ccx], [P["plate_d"] - ins] * 2, color="#d32f2f", lw=0.8, ls=":")
ax.plot([P["plate_w"] - ins] * 2, [ccy - 25, ccy], color="#d32f2f", lw=0.8, ls=":")
ax.text(ox + ow - 6, P["plate_d"] - 10, f"case corner R{cr:g}, wall inset {ins:g} (both ESTIMATE)\nhatched = keep-out, fan 2 stays clear of the arc",
        fontsize=8.5, va="center", ha="right", color="#d32f2f")
# Powerpole cut-outs (labels only, the holes come from the SVG)
if re.search(r"^pp_enable\s*=\s*true", SRC, re.M) or any(a == "pp_enable=true" for a in sys.argv[4:]):
    pp_round = 'pp_style    = "round"' in SRC
    ppx = P["plate_w"] - P["pp_x_in"]
    for i in range(int(P["pp_count"])):
        y = P["pp_y"] - i * P["pp_pitch"]
        rail = "12 V" if i == 0 else "5 V (optional)"
        d = P["pp_hole_d"] if pp_round else P["pp_slot_h"]
        shape = f"O{P['pp_hole_d']:g} round" if pp_round else f"slot {P['pp_slot_w']:g} x {P['pp_slot_h']:g}"
        ax.text(ox + ow - 6, y - (P["pp_hole_d"] if pp_round else P["pp_slot_h"]) / 2 - 9,
                f"Powerpole pair #{i + 1}, {rail}\n{shape} (x={ppx:.1f}, y={y:g})", fontsize=8.5, va="center", ha="right", color=BLUE)
if re.search(r"^c14_enable\s*=\s*true", SRC, re.M) and "c14_enable=false" not in " ".join(sys.argv[4:]):
    ccx, ccy, rot = P["c14_x"], P["c14_y"], int(P["c14_rot"]) % 180
    fx, fy = (P["c14_flange_w"], P["c14_flange_l"]) if rot == 90 else (P["c14_flange_l"], P["c14_flange_w"])
    ax.add_patch(Rectangle((ccx - fx / 2, ccy - fy / 2), fx, fy, fc="none", ec="#1565c0", lw=0.8, ls="-."))
    ax.text(ox + ow - 6, ccy + 22, f"IEC C14 inlet (screw-mount): closed cut-out {P['c14_w']:g} x {P['c14_h']:g},\n2 holes O{P['c14_hole_d']:g} at {P['c14_hole_pitch']:g} mm, flange ~{P['c14_flange_l']:g} x {P['c14_flange_w']:g} (dash-dot)\n(centre x={ccx:.1f}, y={ccy:.1f}) ESTIMATE position",
            fontsize=9, va="center", ha="right", color="#1565c0", weight="bold")
if re.search(r"^pn_enable\s*=\s*true", SRC, re.M) or "pn_enable=true" in " ".join(sys.argv[4:]):
    ax.text(ox + ow - 6, P["pn_y"] + 14, f"old power cable notch {P['pn_w']:g} wide x {P['pn_d']:g} deep\n(centre y={P['pn_y']:.1f}) ESTIMATE", fontsize=9, va="center", ha="right", color=BLUE)

ax.text(W / 2, -27, "FRONT (user side)  |  view from above, +X right, +Y away from user (toward the hinge). Origin = front-left corner. Thickness 3.175 mm (1/8 in).",
        ha="center", fontsize=10)
ax.set_xlim(-30, W + 30); ax.set_ylim(-36, D + 25)
ax.set_aspect("equal"); ax.axis("off")
ax.set_title("Pithos lip plate, fit-test v0.11 (flat slab). Values marked ESTIMATE are unmeasured guesses.", fontsize=12)
fig.savefig(sys.argv[3], bbox_inches="tight")
