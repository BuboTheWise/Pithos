#!/usr/bin/env python3
"""Render preview.png from the exported SVGs plus the parameters in lip-plate.scad.

Usage: python3 preview.py cut.svg relief.svg preview.png
The outline comes from the real OpenSCAD export; callouts come from the .scad parameters.
"""
import re, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.path import Path
from matplotlib.patches import PathPatch, Rectangle

here = __file__.rsplit("/", 1)[0] if "/" in __file__ else "."
P = {}
for line in open(f"{here}/lip-plate.scad"):
    m = re.match(r"^([a-z_0-9]+)\s*=\s*([^;]+);", line)
    if m:
        try:
            P[m.group(1)] = eval(m.group(2), {}, dict(P))
        except Exception:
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
fig, ax = plt.subplots(figsize=(16, 11.5), dpi=110)
ax.add_patch(PathPatch(cut, fc="#e8eef5", ec="black", lw=1.2, fill=True))
ax.add_patch(PathPatch(relief, fc="none", ec="#c0392b", lw=0.8, ls="--"))
W, D = P["plate_w"], P["plate_d"]
kx, ky, kw, kd = P["kb_x"], P["kb_y"], P["kb_w"], P["kb_d"]
ax.add_patch(Rectangle((kx, ky), kw, kd, fc="none", ec="#2c7a3f", lw=1.2, ls=":"))
ax.text(kx + kw / 2, ky + kd + 3, "MX Keys Mini footprint 295.99 x 131.95 (ESTIMATE position)", ha="center", color="#2c7a3f", fontsize=9)

def dim_h(x0, x1, y, txt, off=0):
    ax.annotate("", (x0, y), (x1, y), arrowprops=dict(arrowstyle="<->", lw=0.8))
    ax.text((x0 + x1) / 2, y + 2 + off, txt, ha="center", fontsize=9)
def dim_v(x, y0, y1, txt, left=True):
    ax.annotate("", (x, y0), (x, y1), arrowprops=dict(arrowstyle="<->", lw=0.8))
    ax.text(x - 2 if left else x + 2, (y0 + y1) / 2, txt, rotation=90, va="center",
            ha="right" if left else "left", fontsize=9)

dim_h(0, W, -14, f"{W:.2f} mm (17.25 in)")
dim_v(-14, 0, D, f"{D:.3f} mm (11.625 in)")
px = P["port_x"]
eth_ks = open(f"{here}/lip-plate.scad").read().find('eth_style   = "keystone"') >= 0
names = [("Ethernet " + ("keystone" if eth_ks else "panel (Maixbomr)")),
         "USB 3.0 keystone #1", "USB 3.0 keystone #2", "DisplayPort panel (MysRuida)",
         "USB 2.0 panel #1 (StarTech)", "USB 2.0 panel #2 (StarTech)"]
ys = [P["port_y0"] + i * P["port_pitch"] for i in range(6)]
# flange outlines (info only, not cut)
for i, (fw, fl) in {3: (P["dp_flange_w"], P["dp_flange_l"]), 4: (P["usb2_flange_w"], P["usb2_flange_l"]),
                    5: (P["usb2_flange_w"], P["usb2_flange_l"])}.items():
    ax.add_patch(Rectangle((px - fw / 2, ys[i] - fl / 2), fw, fl, fc="none", ec="#888", lw=0.7, ls="-."))
short = ["ETH", "USB3 #1", "USB3 #2", "DP", "USB2 #1", "USB2 #2"]
for sn, y in zip(short, ys):
    ax.text(px + 15, y, f"{sn}\ny={y:g}", fontsize=7.5, va="center", color="#1a3c6e")
ty = D - 20
ax.text(px + 90, ty, "Left port column (centre x=%g, front to back):" % px, fontsize=9, color="#1a3c6e", weight="bold")
for name, y in zip(names, ys):
    ty -= 12
    ax.text(px + 90, ty, f"y={y:g}   {name}", fontsize=9, color="#1a3c6e")
ax.text(px + 90, ty - 16, f"pitch {P['port_pitch']:g} mm. keystone cut {P['ks_w']} x {P['ks_h']}; red dashed = rear pockets (keystone relief, nut traps)",
        fontsize=8.5, color="#c0392b")
ax.text(px + 90, ty - 30, "grey dash-dot = panel flange outline (not cut). DP and Ethernet-panel sizes are ESTIMATE", fontsize=8.5, color="#555")
acx = kx + kw / 2
ax.text(acx, P["access_y"] + P["access_d"] / 2,
        f"storage access hole {P['access_w']:g} x {P['access_d']:g} (ESTIMATE)", ha="center", va="center", fontsize=9)
ry = ky + kd - P["riser_from_kb_rear"] - P["riser_d"] / 2
ax.text(acx, ry - 14, f"rear riser slot {P['riser_w']:g} x {P['riser_d']:g} (ESTIMATE)", ha="center", fontsize=9)
dim_h(0, kx, 6, f"{kx:.1f}")
ax.text(W / 2, -26, "FRONT (user side)  |  view from above, +X right, +Y away from user. Origin = front-left corner. Thickness 3.175 mm (1/8 in).",
        ha="center", fontsize=10)
ax.set_xlim(-30, W + 10); ax.set_ylim(-34, D + 12)
ax.set_aspect("equal"); ax.axis("off")
ax.set_title("Pithos lip plate, fit-test v0.2 (flat slab). Values marked ESTIMATE are unmeasured guesses.", fontsize=11)
fig.savefig(sys.argv[3], bbox_inches="tight")
