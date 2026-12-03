#!/usr/bin/env python3
"""Check the cut SVG: fans, keyboard slot (merged opening, one connected piece), C14 inlet. Usage: verify.py export/lip-plate-cut.svg [name=value ...]"""
import re, sys, math
here = __file__.rsplit("/", 1)[0] if "/" in __file__ else "."
SRC = open(f"{here}/lip-plate.scad").read()
OVR = {}
for a_ in sys.argv[2:]:
    if "=" in a_:
        k_, v_ = a_.split("=", 1)
        try: OVR[k_] = float(v_)
        except ValueError: pass
P = {}
for line in SRC.splitlines():
    m = re.match(r"^([a-z_0-9]+)\s*=\s*([^;]+);", line)
    if m:
        try:
            P[m.group(1)] = eval(m.group(2), {"cos": lambda d: math.cos(math.radians(d))}, dict(P))
        except Exception:
            pass
        if m.group(1) in OVR:
            P[m.group(1)] = OVR[m.group(1)]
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
# keyboard storage slot: present, dimensions, clear of every other cutout and the plate edge
import math
def rr_dist(px, py, cx, cy, hx, hy, r):
    qx, qy = abs(px - cx) - (hx - r), abs(py - cy) - (hy - r)
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r
slot_on = bool(re.search(r"^kb_slot_enable\s*=\s*true", SRC, re.M)) and "kb_slot_enable=false" not in "".join(sys.argv[2:])
def polys(text):
    out = []
    for d in re.findall(r'd="([^"]+)"', text):
        for sub in d.split("z"):
            pts = [(float(x), -float(y)) for x, y in re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)]
            if len(pts) > 5:
                out.append(pts)
    return out
import numpy as np
from matplotlib.path import Path as MPath
allp = polys(txt)
paths = [(MPath(p), (min(q[0] for q in p), max(q[0] for q in p), min(q[1] for q in p), max(q[1] for q in p))) for p in allp]
def material(X, Y):                                   # even-odd fill over every contour: True = plate material
    X, Y = np.asarray(X, float), np.asarray(Y, float)
    inside = np.zeros(X.shape, int)
    for pth, (bx0, bx1, by0, by1) in paths:
        m = (X >= bx0) & (X <= bx1) & (Y >= by0) & (Y <= by1)
        if m.any():
            inside[m] += pth.contains_points(np.c_[X[m], Y[m]]).astype(int)
    return inside % 2 == 1
def seg_dist(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    L = dx * dx + dy * dy
    t = 0 if L == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)
def poly_gap(A, B):                                   # exact gap between two polylines (minimum is at a vertex of one of them)
    g = 1e9
    for P1, P2 in ((A, B), (B, A)):
        segs = list(zip(P2, P2[1:] + P2[:1]))
        for p in P1:
            for a, b in segs:
                if min(a[0], b[0]) - g < p[0] < max(a[0], b[0]) + g and min(a[1], b[1]) - g < p[1] < max(a[1], b[1]) + g:
                    g = min(g, seg_dist(p, a, b))
    return g
over = " ".join(sys.argv[2:])
merged = bool(re.search(r"^kb_merge_web\s*=\s*true", SRC, re.M)) and "kb_merge_web=false" not in over
if slot_on and not merged:
    sx, sy, sl, sw_ = P["kb_slot_x"], P["kb_slot_y"], P["kb_slot_l"], P["kb_slot_w"]
    r = max(P["kb_slot_r"], P["min_inside_r"])
    me = [c for c in subs if abs(c[0] - sx) < 0.3 and abs(c[1] - sy) < 0.3 and abs(c[2] - sl) < 0.4 and abs(c[3] - sw_) < 0.4]
    print(f"keyboard slot {sl:g} x {sw_:g} centre ({sx:.2f}, {sy:.2f}): contours found {len(me)}/1, corner radius {r:g}")
    ok = ok and len(me) == 1
    # minimum gap from the slot to every other contour (all vertices) and to the plate edges
    gap = 1e9
    for d in re.findall(r'd="([^"]+)"', txt):
        for sub in d.split("z"):
            pts = [(float(x), -float(y)) for x, y in re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)]
            xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
            if len(pts) > 5 and abs((min(xs) + max(xs)) / 2 - sx) < 0.3 and abs((min(ys) + max(ys)) / 2 - sy) < 0.3 and abs(max(xs) - min(xs) - sl) < 0.4:
                continue
            for (x, y) in pts:
                if len(pts) > 5:
                    gap = min(gap, rr_dist(x, y, sx, sy, sl / 2, sw_ / 2, r))
    # other contours' segments vs sampled slot boundary (catches long edges between sparse vertices)
    segs = []
    for d in re.findall(r'd="([^"]+)"', txt):
        for sub in d.split("z"):
            pts = [(float(x), -float(y)) for x, y in re.findall(r"(-?[\d.e+-]+),(-?[\d.e+-]+)", sub)]
            if len(pts) > 5:
                xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
                if abs((min(xs) + max(xs)) / 2 - sx) < 0.3 and abs((min(ys) + max(ys)) / 2 - sy) < 0.3 and abs(max(xs) - min(xs) - sl) < 0.4:
                    continue
                segs += list(zip(pts, pts[1:] + pts[:1]))
    bnd = [(sx - sl / 2 + t * sl / 400, sy + s_ * sw_ / 2) for t in range(401) for s_ in (-1, 1)] + [(sx + s_ * sl / 2, sy - sw_ / 2 + t * sw_ / 20) for t in range(21) for s_ in (-1, 1)]
    def pseg(p, a, b):
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = dx * dx + dy * dy
        t = 0 if L == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L))
        return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)
    for p in bnd:
        for a, b in segs:
            if min(a[0], b[0]) - gap < p[0] < max(a[0], b[0]) + gap and min(a[1], b[1]) - gap < p[1] < max(a[1], b[1]) + gap:
                gap = min(gap, pseg(p, a, b))
    front = sy - sw_ / 2
    side = min(sx - sl / 2, P["plate_w"] - (sx + sl / 2))
    print(f"keyboard slot webs: to the front edge {front:.2f} mm, to the left/right edges {side:.2f} mm, to the nearest other cutout or outline feature {gap:.2f} mm (min_web {P['min_web']:g})")
    ok = ok and min(front, side, gap) >= P["min_web"] - 0.05
elif slot_on and merged:
    import numpy as np
    from collections import deque
    from matplotlib.path import Path as MPath
    sx, sy, sl, sw_ = P["kb_slot_x"], P["kb_slot_y"], P["kb_slot_l"], P["kb_slot_w"]
    x0, x1, y0, y1 = sx - sl / 2, sx + sl / 2, sy - sw_ / 2, sy + sw_ / 2
    ax0 = P["plate_w"] / 2 - P["access_w"] / 2          # access hole X range (centred on the keyboard, which is centred on the plate)
    ax1 = ax0 + P["access_w"]
    ry = P["kb_y"] + P["kb_d"] - P["riser_rear_inset"] - P["riser_wid"]
    allp = polys(txt)
    paths = [(MPath(p), (min(q[0] for q in p), max(q[0] for q in p), min(q[1] for q in p), max(q[1] for q in p))) for p in allp]
    def material(X, Y):                                   # even-odd fill over every contour: True = plate material
        X, Y = np.asarray(X, float), np.asarray(Y, float)
        inside = np.zeros(X.shape, int)
        for pth, (bx0, bx1, by0, by1) in paths:
            m = (X >= bx0) & (X <= bx1) & (Y >= by0) & (Y <= by1)
            if m.any():
                inside[m] += pth.contains_points(np.c_[X[m], Y[m]]).astype(int)
        return inside % 2 == 1
    tests = [  # (label, x, y, expect material)
        ("front strip under the slot", sx, y0 / 2, True),
        ("slot, middle", sx, sy, False), ("slot, left wing", x0 + 8, sy, False), ("slot, right wing", x1 - 8, sy, False),
        ("plate left of the slot end", x0 - 1.5, sy, True), ("plate right of the slot end", x1 + 1.5, sy, True),
        ("just under the slot front edge", sx, y0 - 0.5, True), ("just over the slot front edge", sx, y0 + 0.5, False),
        ("above the left wing (plate)", x0 + 8, y1 + 2, True), ("above the right wing (plate)", x1 - 8, y1 + 2, True),
        ("access hole, just behind the slot", sx, y1 + 3, False), ("access hole centre", sx, (y1 + ry) / 2, False),
        ("step: plate just outside the left hole edge", ax0 - 2, y1 + 3, True), ("step: opening just inside the left hole edge", ax0 + 2, y1 + 3, False),
        ("step: plate just outside the right hole edge", ax1 + 2, y1 + 3, True),
    ]
    res = material([t[1] for t in tests], [t[2] for t in tests])
    bad = [t[0] for t, r in zip(tests, res) if bool(r) != t[3]]
    print(f"merged keyboard slot + access hole: {len(tests) - len(bad)}/{len(tests)} point tests pass (slot X {x0:.2f} to {x1:.2f}, Y {y0:.2f} to {y1:.2f}; hole X {ax0:.2f} to {ax1:.2f} straight behind it)")
    for b_ in bad: print("   FAILED:", b_)
    ok = ok and not bad
    sep = [p for p in allp if abs(min(q[1] for q in p) - y0) < 0.3 and abs(max(q[0] for q in p) - min(q[0] for q in p) - sl) < 0.4 and max(q[1] for q in p) < y1 + 0.5]
    print(f"separate slot-only contours: {len(sep)} (expected 0, the slot is part of the outline)")
    ok = ok and not sep
    xs = np.arange(x0 + 2, x1 - 1.99, 1.0)               # skip the R2 slot ends
    ys = np.arange(0.025, y0 + 3, 0.05)
    XX, YY = np.meshgrid(xs, ys)
    M = material(XX.ravel(), YY.ravel()).reshape(XX.shape)
    runs = []
    for j in range(len(xs)):
        col = M[:, j]
        n = 0
        while n < len(col) and col[n]: n += 1
        runs.append(ys[n - 1] + 0.025 if n else 0)
    thick = min(runs)
    print(f"front strip: {thick:.2f} mm of plate under the slot over its whole length (min_web {P['min_web']:g}, ideal 8)")
    ok = ok and thick >= P["min_web"]
    gx = np.arange(0.25, P["plate_w"], 0.5); gy = np.arange(0.25, P["plate_d"], 0.5)
    GX, GY = np.meshgrid(gx, gy)
    G = material(GX.ravel(), GY.ravel()).reshape(GX.shape)
    lab = np.zeros(G.shape, int); n_comp = 0; sizes = []
    for i0, j0 in zip(*np.nonzero(G)):
        if lab[i0, j0]: continue
        n_comp += 1; lab[i0, j0] = n_comp; q = deque([(i0, j0)]); cnt = 0
        while q:
            i, j = q.popleft(); cnt += 1
            for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                a2, b2 = i + di, j + dj
                if 0 <= a2 < G.shape[0] and 0 <= b2 < G.shape[1] and G[a2, b2] and not lab[a2, b2]:
                    lab[a2, b2] = n_comp; q.append((a2, b2))
        sizes.append(cnt)
    print(f"plate connectivity: {n_comp} connected piece(s) of material on a 0.5 mm grid (expected 1)" + ("" if n_comp == 1 else f", cell counts {sizes}"))
    ok = ok and n_comp == 1
    lw, rw = lab[int(20 / 0.5), int(20 / 0.5)], lab[int(20 / 0.5), int((P["plate_w"] - 20) / 0.5)]
    print(f"left wing and right wing in the same piece (joined by the front strip only): {bool(lw == rw and lw != 0)}")
    ok = ok and lw == rw and lw != 0
    me = []
else:
    me = []
    print("keyboard slot disabled")
# IEC C14 inlet (v0.11): one closed rectangular hole plus two screw holes, no edge notch, clear of the fans and edges
c14_on = bool(re.search(r"^c14_enable\s*=\s*true", SRC, re.M)) and "c14_enable=false" not in " ".join(sys.argv[2:])
if c14_on:
    ccx, ccy = P["c14_x"], P["c14_y"]
    rot = int(P["c14_rot"]) % 180
    ew, eh = (P["c14_h"], P["c14_w"]) if rot == 90 else (P["c14_w"], P["c14_h"])      # X and Y size of the cut-out
    hd, hp = P["c14_hole_d"], P["c14_hole_pitch"]
    hpos = [(ccx, ccy - hp / 2), (ccx, ccy + hp / 2)] if rot == 90 else [(ccx - hp / 2, ccy), (ccx + hp / 2, ccy)]
    bb = lambda p: (min(q[0] for q in p), max(q[0] for q in p), min(q[1] for q in p), max(q[1] for q in p))
    cut_c = [p for p in allp if abs((bb(p)[0] + bb(p)[1]) / 2 - ccx) < 0.3 and abs((bb(p)[2] + bb(p)[3]) / 2 - ccy) < 0.3 and abs(bb(p)[1] - bb(p)[0] - ew) < 0.3 and abs(bb(p)[3] - bb(p)[2] - eh) < 0.3]
    hole_c = [p for h in hpos for p in allp if abs((bb(p)[0] + bb(p)[1]) / 2 - h[0]) < 0.3 and abs((bb(p)[2] + bb(p)[3]) / 2 - h[1]) < 0.3 and abs(bb(p)[1] - bb(p)[0] - hd) < 0.3 and abs(bb(p)[3] - bb(p)[2] - hd) < 0.3]
    print(f"C14 inlet at ({ccx:.2f}, {ccy:.2f}), rotation {rot}: closed cut-out {ew:g} x {eh:g} found {len(cut_c)}/1, screw holes O{hd:g} found {len(hole_c)}/2 on {hp:g} mm centres")
    ok = ok and len(cut_c) == 1 and len(hole_c) == 2
    # closed hole, not a notch: the plate material is unbroken at the right edge and over the old notch area
    edge_pts = [(P["plate_w"] - 1, ccy), (P["plate_w"] - 8, ccy), (P["plate_w"] - 12, ccy), (ccx + ew / 2 + 3, ccy)]
    em = material([q[0] for q in edge_pts], [q[1] for q in edge_pts])
    print(f"plate material between the cut-out and the right edge (point tests at X {', '.join(f'{q[0]:.1f}' for q in edge_pts)}): {'all material' if em.all() else 'BROKEN'}")
    ok = ok and bool(em.all())
    if cut_c and hole_c:
        mine = cut_c + hole_c
        fan_cs = [p for p in allp if abs(bb(p)[1] - bb(p)[0] - P["fan_open_d"]) < 0.3 and abs(bb(p)[3] - bb(p)[2] - P["fan_open_d"]) < 0.3] + \
                 [p for p in allp if abs(bb(p)[1] - bb(p)[0] - P["fan_screw_d"]) < 0.3 and abs(bb(p)[3] - bb(p)[2] - P["fan_screw_d"]) < 0.3 and bb(p)[0] > P["plate_w"] - P["strip_w"] and not any(p is m_ for m_ in mine)]
        g_fan = min(poly_gap(a_, b_) for a_ in mine for b_ in fan_cs)
        outline = max(allp, key=lambda p: (bb(p)[1] - bb(p)[0]) * (bb(p)[3] - bb(p)[2]))
        g_edge = min(poly_gap(a_, outline) for a_ in mine)
        g_own = poly_gap(cut_c[0], hole_c[0])
        fl_l, fl_w = P["c14_flange_l"], P["c14_flange_w"]
        fx, fy = (fl_w, fl_l) if rot == 90 else (fl_l, fl_w)
        fan_pos_ = [(P["fan_x"], P["fan_y0"])] + ([(P["fan2_x"], P["fan2_y"])] if int(P["fan_count"]) > 1 else [])
        g_fl = min(max(abs(ccx - f[0]) - fx / 2 - P["fan_size"] / 2, abs(ccy - f[1]) - fy / 2 - P["fan_size"] / 2) for f in fan_pos_)   # flange vs fan frames (box gap, same X column)
        g_fl_edge = min(P["plate_w"] - (ccx + fx / 2), (ccx - fx / 2) - (P["plate_w"] - P["strip_w"]))
        print(f"C14 webs: cut-out and holes to the fan openings and fan screw holes {g_fan:.2f} mm, to the plate edges / open notch {g_edge:.2f} mm; flange (about {fl_l:g} x {fl_w:g}, not cut) to the fan frames {g_fl:.2f} mm, to the edges {g_fl_edge:.2f} mm; screw hole to its own cut-out {g_own:.2f} mm (fixed by the data sheet)")
        w5 = P["c14_min_web"]
        ok = ok and g_fan >= w5 - 0.05 and g_edge >= w5 - 0.05 and g_fl >= w5 - 0.05 and g_fl_edge >= w5 - 0.05
        # case corner keep-out: the flange's upper right corner must be outside the arc quadrant, or at least c14_min_web inside the arc
        qx, qy = ccx + fx / 2, ccy + fy / 2
        cc = (P["case_cx"], P["case_cy"])
        arc_ok = not (qx > cc[0] and qy > cc[1]) or math.hypot(qx - cc[0], qy - cc[1]) <= P["case_corner_r"] - w5
        print(f"C14 flange upper right corner ({qx:.1f}, {qy:.1f}) vs the case corner arc (centre {cc[0]:.1f}, {cc[1]:.1f}, R{P['case_corner_r']:g}): {'clear' if arc_ok else 'INSIDE the keep-out'}")
        ok = ok and arc_ok
if not c14_on:
    print("C14 inlet disabled")
slot = [c for c in subs if abs(c[0] - 414.3) < 12 and abs(c[1] - 194) < 8 and abs(c[2] - 15) < 1.5 and abs(c[3] - 8) < 1.5]
print(f"pass-through slot contours near (414.3, 194): {len(slot)} (expected 0, removed in v0.8)")
ok = ok and not slot
print(f"total closed contours in the cut file: {len(subs)}")
sys.exit(0 if ok else 1)
