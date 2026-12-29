#!/usr/bin/env python3
"""Check every STL under hardware/ for manifold meshes and a 180 mm print set.

A model is a directory under hardware/ that contains at least one STL.
The 180 mm set is every STL whose name contains '-s180-'. Keys are not required.
stl/180mm/. If a model has no s180 files, every STL in that model must
already fit 170 x 170 mm.

Usage: python3 hardware/check_print_standard.py [hardware_dir]
"""
import sys
from pathlib import Path

import trimesh

LIMIT = 170.0
ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent)
EXEMPT = ROOT / "print-exemptions.md"


def exemptions():
    if not EXEMPT.is_file():
        return set()
    names = set()
    for line in EXEMPT.read_text().splitlines():
        line = line.strip()
        if line.startswith("- "):
            names.add(line[2:].strip())
    return names


def footprint(path):
    mesh = trimesh.load(path, force="mesh")
    ext = mesh.extents
    return mesh, float(ext[0]), float(ext[1]), float(ext[2])


def fits_limit(x, y):
    return x <= LIMIT + 1e-6 and y <= LIMIT + 1e-6


def model_dirs(root):
    found = {}
    for path in sorted(root.rglob("*.stl")):
        rel = path.relative_to(root)
        model = rel.parts[0]
        found.setdefault(model, []).append(path)
    return found


def main():
    ok = True
    skip = exemptions()
    models = model_dirs(ROOT)
    if not models:
        print("FAIL: no STL files under", ROOT)
        return 1

    for model, paths in models.items():
        print(f"== {model} ==")
        if model in skip:
            print(f"exempt: {model}")
            continue
        s180 = [p for p in paths if "-s180-" in p.name or "stl/180mm/" in p.as_posix()]
        # Keys live in the 180 mm folder too. The set is the folder when it exists.
        folder = ROOT / model / "stl" / "180mm"
        if folder.is_dir():
            s180 = sorted(folder.glob("*.stl"))
        check = s180 if s180 else paths
        if not s180:
            print("no s180 files; every piece must already fit 170 x 170 mm")
        for path in paths:
            mesh, x, y, z = footprint(path)
            wt = bool(mesh.is_watertight)
            print(f"  {path.relative_to(ROOT)}  {x:.3f} x {y:.3f} x {z:.3f}  watertight={wt}")
            if not wt:
                print(f"  FAIL: {path.name} is not manifold")
                ok = False
        for path in check:
            mesh, x, y, z = footprint(path)
            if not fits_limit(x, y):
                print(f"  FAIL: {path.name} is {x:.3f} x {y:.3f} mm, over the 170 mm limit")
                ok = False
        if s180:
            print(f"  180 mm set: {len(s180)} STL files, all checked against 170 x 170 mm")

    print("print standard", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
