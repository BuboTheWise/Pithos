#!/usr/bin/env python3
"""Check split and quarter STL exports: manifold, size, and bed fit.

Usage: python3 verify_split.py [export_dir]
"""
import sys
from pathlib import Path

import trimesh

EXPORT = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent / "export")

# Documented bounding boxes (mm). Thickness is plate_t.
EXPECTED = {
    "lip-plate.stl": (438.15, 295.275, 3.175),
    "lip-plate-split-left.stl": (219.075, 295.275, 3.175),
    "lip-plate-split-right.stl": (219.075, 295.275, 3.175),
    "lip-plate-quarter-1.stl": (219.075, 107.475, 3.175),
    "lip-plate-quarter-2.stl": (219.075, 107.475, 3.175),
    "lip-plate-quarter-3.stl": (79.375, 187.800, 3.175),
    "lip-plate-quarter-4.stl": (79.375, 187.800, 3.175),
    "lip-plate-key-front.stl": (6.400, 5.200, 3.175),
    "lip-plate-key-finger.stl": (12.000, 13.000, 3.175),
}

BEDS = (120, 180, 220, 256, 300)
TOL = 0.05


def fits(extents, bed):
    return extents[0] <= bed + 1e-6 and extents[1] <= bed + 1e-6


def main():
    ok = True
    print("piece                         watertight  bbox mm                         120  180  220  256  300")
    for name, expect in EXPECTED.items():
        path = EXPORT / name
        if not path.is_file():
            print(f"MISSING {path}")
            ok = False
            continue
        mesh = trimesh.load(path, force="mesh")
        extents = tuple(float(x) for x in mesh.extents)
        wt = bool(mesh.is_watertight)
        size_ok = all(abs(extents[i] - expect[i]) <= TOL for i in range(3))
        flags = "  ".join("yes" if fits(extents, bed) else "no " for bed in BEDS)
        print(f"{name:28} {str(wt):10}  {extents[0]:7.3f} x {extents[1]:7.3f} x {extents[2]:5.3f}   {flags}")
        if not wt:
            print(f"  FAIL: {name} is not manifold / watertight")
            ok = False
        if not size_ok:
            print(f"  FAIL: {name} bbox {extents} expected {expect}")
            ok = False

    # Target beds from the split request. Geometry sets the real limits:
    # halves need 300 mm because the plate is 295.275 mm deep;
    # quarters need 220 mm because half the plate is 219.075 mm wide.
    halves = trimesh.load(EXPORT / "lip-plate-split-left.stl", force="mesh").extents
    quarter = trimesh.load(EXPORT / "lip-plate-quarter-1.stl", force="mesh").extents
    if fits(halves, 256):
        print("FAIL: a half should not fit a 256 mm bed")
        ok = False
    if not fits(halves, 300):
        print("FAIL: a half should fit a 300 mm bed")
        ok = False
    if fits(quarter, 180):
        print("FAIL: a front quarter should not fit a 180 mm bed")
        ok = False
    if not fits(quarter, 220):
        print("FAIL: a front quarter should fit a 220 mm bed")
        ok = False
    if fits(quarter, 120):
        print("FAIL: a front quarter should not fit a 120 mm bed")
        ok = False

    print("split checks", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
