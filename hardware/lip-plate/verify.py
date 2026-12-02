#!/usr/bin/env python3
"""Check the cut SVG: each fan has its O-opening and four screw holes. Usage: verify.py export/lip-plate-cut.svg [name=value ...]"""
import re, sys, math
here = __file__.rsplit("/", 1)[0] if "/" in __file__ else "."
SRC = open(f"{here}/lip-plate.scad").read()
P = {}
for line in SRC.splitlines():
    m = re.match(r"^([a-z_0-9]+)\s*=\s*([^;]+);", line)
    if m:
        try:
            P[m.group(1)] = eval(m.group(2), {"cos": lambda d: math.cos(math.radians(d))}, dict(P))
        except Exception:
            pass
for a in sys.argv[2:]:
    if "=" in a:
        k, v = a.split("=", 1)
        try: P[k] = float(v)
        except ValueError: pass
txt = open(sys.argv[1]).read()
subs = []
for d in re.findall(r'd="([^"]+)"', txt):
    for sub in d.split("z"):
        pts = [(float(x), -float(y)) for x, y in re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)]
        if len(pts) > 5:
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            subs.append(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, max(xs) - min(xs), max(ys) - min(ys)))
def count(cx, cy, d):
    return sum(1 for x, y, w, h in subs if abs(x - cx) < 0.3 and abs(y - cy) < 0.3 and abs(w - d) < 0.4 and abs(h - d) < 0.4)
ok = True
fans = [(P["fan_x"], P["fan_y0"])] + ([(P["fan2_x"], P["fan2_y"])] if int(P["fan_count"]) > 1 else [])
for j, (fx, fy) in enumerate(fans):
    o = count(fx, fy, P["fan_open_d"])
    h = sum(count(fx + sx * P["fan_pitch"] / 2, fy + sy * P["fan_pitch"] / 2, P["fan_screw_d"]) for sx in (-1, 1) for sy in (-1, 1))
    print(f"fan {j + 1} at ({fx:.2f}, {fy:.2f}): openings {o}/1, screw holes {h}/4")
    ok = ok and o == 1 and h == 4
slot = [c for c in subs if abs(c[0] - 414.3) < 12 and abs(c[1] - 194) < 8 and c[2] < 20 and c[3] < 12]
print(f"pass-through slot contours near (414.3, 194): {len(slot)} (expected 0, removed in v0.8)")
ok = ok and not slot
print(f"total closed contours in the cut file: {len(subs)}")
sys.exit(0 if ok else 1)
