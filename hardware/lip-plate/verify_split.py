#!/usr/bin/env python3
"""Check split STL exports: manifold, bed fit, and cut-to-hole clearance.

Usage: python3 verify_split.py [export_dir]
"""
import math
import re
import sys
from pathlib import Path

import trimesh

HERE = Path(__file__).resolve().parent
EXPORT = Path(sys.argv[1] if len(sys.argv) > 1 else HERE / "export")
CLEAR = 10.0

# Cut segments in plate coordinates (mm). Each is a straight cut through solid plate.
CUTS = {
    "300mm": [
        ("front strip", (219.075, 0.0), (219.075, 8.0)),
    ],
    "256mm": [
        ("front strip", (219.075, 0.0), (219.075, 8.0)),
        ("left finger", (0.0, 112.5), (47.625, 112.5)),
        ("right finger", (390.525, 130.5), (438.15, 130.5)),
    ],
    "180mm": [
        ("front strip left", (146.05, 0.0), (146.05, 8.0)),
        ("front strip right", (292.10, 0.0), (292.10, 8.0)),
        ("left finger low", (0.0, 112.5), (47.625, 112.5)),
        ("left finger high", (0.0, 191.25), (47.625, 191.25)),
        ("right finger", (390.525, 130.5), (438.15, 130.5)),
    ],
}

# Forced exceptions: the front strip is only 8 mm deep, and the keyboard slot starts at Y 8.
# A cut across that strip cannot stay 10 mm from the slot.
FORCED = {"front strip", "front strip left", "front strip right", "left finger high"}


def contours(svg_path):
    text = Path(svg_path).read_text()
    out = []
    for d in re.findall(r'd="([^"]+)"', text):
        for sub in d.split("z"):
            pts = [(float(x), -float(y)) for x, y in re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)]
            if len(pts) > 2:
                out.append(pts)
    return out


def seg_dist(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = dx * dx + dy * dy
    t = 0 if length == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)


def on_outer_border(p, w=438.15, d=295.275, tol=0.4):
    return p[0] <= tol or p[1] <= tol or p[0] >= w - tol or p[1] >= d - tol


def hole_edges(polys, include_opening):
    """Separate hole contours. Optionally also the merged-opening edges of the outline."""
    def area(poly):
        xs = [p[0] for p in poly]
        ys = [p[1] for p in poly]
        return (max(xs) - min(xs)) * (max(ys) - min(ys))
    outline = max(polys, key=area)
    edges = []
    for poly in polys:
        if poly is outline:
            if include_opening:
                for q0, q1 in zip(poly, poly[1:] + poly[:1]):
                    if not (on_outer_border(q0) and on_outer_border(q1)):
                        edges.append((q0, q1))
        else:
            for q0, q1 in zip(poly, poly[1:] + poly[:1]):
                edges.append((q0, q1))
    return edges


def cut_clearance(cut, edges):
    a, b = cut
    best = 1e9
    length = math.hypot(b[0] - a[0], b[1] - a[1])
    samples = max(20, int(length * 2))
    for i in range(samples + 1):
        t = i / samples
        p = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        for q0, q1 in edges:
            best = min(best, seg_dist(p, q0, q1))
    return best


def main():
    ok = True
    svg = EXPORT / "lip-plate-cut.svg"
    polys = contours(svg)
    holes = hole_edges(polys, include_opening=False)
    opening = hole_edges(polys, include_opening=True)
    print("cut clearance to the nearest hole or cutout")
    for set_name, cuts in CUTS.items():
        worst = 1e9
        for label, a, b in cuts:
            gap = cut_clearance((a, b), holes)
            open_gap = cut_clearance((a, b), opening)
            worst = min(worst, gap)
            flag = "forced" if label in FORCED else ("ok" if gap + 1e-6 >= CLEAR else "FAIL")
            print(f"  {set_name:6} {label:18} holes {gap:6.2f} mm  opening {open_gap:6.2f} mm  {flag}")
            if gap + 1e-6 < CLEAR and label not in FORCED:
                ok = False
        print(f"  {set_name} minimum hole clearance {worst:.2f} mm")

    stls = sorted(EXPORT.glob("lip-plate*.stl"))
    if any("key" in p.name for p in stls):
        print("FAIL: key STL is still present")
        ok = False
    for path in stls:
        mesh = trimesh.load(path, force="mesh")
        ext = mesh.extents
        print(f"{path.name:28} watertight={mesh.is_watertight}  {ext[0]:.3f} x {ext[1]:.3f} x {ext[2]:.3f}")
        if not mesh.is_watertight:
            ok = False
        if "-s180-" in path.name and (ext[0] > 170.05 or ext[1] > 170.05):
            print(f"  FAIL: {path.name} exceeds 170 x 170 mm")
            ok = False

    one = trimesh.load(EXPORT / "lip-plate.stl", force="mesh").extents
    if abs(one[0] - 438.15) > 0.05 or abs(one[1] - 295.275) > 0.05:
        print("FAIL: one-piece bounding box changed")
        ok = False

    print("split checks", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
