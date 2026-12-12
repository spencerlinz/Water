#!/usr/bin/env python3
"""Makes the three shotguns and their shell.

    pistol_shotgun a double-barrelled 12-gauge break-action coach pistol, howdah style, a little modernised: two blued
                   side-by-side barrels (25 cm) on a raised rib with a fibre-optic bead, their lumps, and a short
                   walnut forend under them; the action body with its round knuckle and cross pin, a top lever, two
                   exposed hammers on the lock plates, two triggers in a steel guard, and a curved, hand-filling walnut
                   grip with checkered panels and a steel butt cap. The barrels, their lumps and the forend are a part
                   of their own (`pistol_shotgun_barrels`) so the game can tip them down about the hinge pin to load.
    pump_shotgun   a 12-gauge pump-action: a 47 cm barrel over a six-shell tube magazine with a knurled cap, a clamp
                   holding the two near the muzzle; a black anodised aluminium receiver with the ejection port on the
                   right and the loading port underneath, a short rail on top, a ghost-ring rear sight and a bead front
                   sight on a ramp; a polymer trigger group, pistol grip and fixed stock with a recoil pad. The ribbed
                   polymer pump forend and its action bars are a part of their own (`pump_shotgun_forend`), slid back
                   and forward for each pump.
    auto_shotgun   an original select-fire automatic 12-gauge, boxy and modern: a long receiver under a full-length top
                   rail, a vented square handguard with rails on its sides and underneath, a muzzle brake, a pistol
                   grip, a fixed stock with a cheek riser and pad, folding iron sights standing on the top rail, and an
                   eight-round box magazine as a part of its own (`auto_shotgun_magazine`) that rocks in on its front lug.
    shotgun_shell  a 12-gauge shell: a red ribbed plastic hull with a folded star crimp, a brass head and its primer.

Usage: python3 -I Tools/build_shotguns.py <project root> [model ...]     (no models named: all four)

Built with the framework of `Tools/build_launchers.py` and the helpers of `Tools/build_fal.py`, as `build_fifty.py` is.
Metres. The bore runs along +X (muzzle forward) at y = z = 0 (for the double, the middle between its two barrels), +Y is
up, the gun's left is -Z. The game's loader moves every model so that its XZ middle is at the origin and its lowest point
at y = 0, so the script prints what the game needs in its weapon space (the loader's move, less the grip).

Original work, dedicated to the public domain (CC0). Needs numpy and Pillow.
"""
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
_spec = importlib.util.spec_from_file_location("fal", os.path.join(ROOT, "Tools", "build_fal.py"))
F = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(F)
L = F.L

lin, unit, box, taper, lathe, ring, polygon, hexa = L.lin, L.unit, L.box, L.taper, L.lathe, L.ring, L.polygon, L.hexa
loft, rrect_ring, rod, disc = F.loft, F.rrect_ring, F.rod, F.disc


def smooth_path(path, k=4):
    """Catmull-Rom through the points, k pieces between each two."""
    P = [np.asarray(q, dtype=np.float64) for q in path]
    out = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for j in range(k):
            t = j / k
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(P[-1])
    return [tuple(q) for q in out]


def strap(m, path, half_w, half_t, mat, r=0.0013, tags=None):
    F.strap(m, smooth_path(path), half_w, half_t, mat, r=r, tags=tags)

L.MATS.update({
    #              albedo (sRGB)          rough  metal
    "wood":       (lin(66, 36, 21), 0.48, 0.0),     # here dark oiled walnut (the FAL's grain painter keys on "wood")
    "blued":      (lin(30, 32, 38), 0.34, 0.8),     # blued steel: the double's barrels and action
    "hull_red":   (lin(168, 26, 22), 0.42, 0.0),    # the shell's red plastic hull
    "fiber":      (lin(236, 48, 24), 0.18, 0.0),    # a fibre-optic bead
    "lightlens":  (lin(224, 230, 236), 0.05, 0.0),  # a weapon light's lens over its reflector: bright, for glowing
    "emitter":    (lin(120, 14, 12), 0.08, 0.0),    # a laser's emitter window
    "poly_grey":  (lin(46, 48, 46), 0.7, 0.0),      # the auto's slightly greyer polymer
    "casehard":   (lin(104, 100, 96), 0.32, 0.85),  # colour case-hardened steel: the double's action, locks, hammers
})
for k in ("wood", "blued", "hull_red", "fiber", "lightlens", "emitter", "poly_grey", "casehard"):
    if k not in L.MAT_NAMES:
        L.MAT_NAMES.append(k)
L.PAINTED = L.PAINTED + ("blued",)
L.SCUFFS = L.SCUFFS + ("hull_red", "poly_grey")


# MARK: helpers

def triangulate(P):
    """Ear-clips a simple 2D polygon; triangles as index triples."""
    P = np.asarray(P, dtype=np.float64)
    n = len(P)
    area = sum(P[i, 0] * P[(i + 1) % n, 1] - P[(i + 1) % n, 0] * P[i, 1] for i in range(n))
    idx = list(range(n)) if area > 0 else list(range(n))[::-1]

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    tris = []
    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1
        for k in range(len(idx)):
            a, b, c = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            if cross(P[a], P[b], P[c]) <= 1e-14:
                continue
            ok = True
            for j in idx:
                if j in (a, b, c):
                    continue
                if cross(P[a], P[b], P[j]) >= 0 and cross(P[b], P[c], P[j]) >= 0 and cross(P[c], P[a], P[j]) >= 0:
                    ok = False
                    break
            if ok:
                tris.append((a, b, c))
                idx.pop(k)
                break
        else:
            tris.append((idx[0], idx[1], idx[2]))
            idx.pop(1)
    tris.append(tuple(idx))
    return tris


def _offset(P, d):
    """Each corner of a counter-clockwise outline moved in by d (mitred, the mitre held to 3 d)."""
    n = len(P)
    out = []
    for i in range(n):
        d0, d1 = P[i] - P[i - 1], P[(i + 1) % n] - P[i]
        n0, n1 = unit((d0[1], -d0[0])), unit((d1[1], -d1[0]))
        bis = unit(n0 + n1)
        k = d / max(float(np.dot(bis, n0)), 0.33)
        out.append(P[i] - bis * k)
    return np.array(out)


def prism(m, outline, t0, t1, mat, frame=None, tags=None, smooth=35.0, caps=(True, True), bevel=0.0):
    """A flat plate cut to a 2D outline and given thickness: the outline in the plane of e1, e2 from o (by default the
    XY plane), from t0 to t1 along e3. Its walls are one chart, smooth round gentle turns and hard at sharp ones; with
    `bevel`, every edge of the faces is cut by a 45-degree chamfer that wears like an edge."""
    o, e1, e2, e3 = (np.asarray(v, dtype=np.float64) for v in (frame or ((0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1))))
    P = np.asarray(outline, dtype=np.float64)
    n = len(P)
    area = sum(P[i, 0] * P[(i + 1) % n, 1] - P[(i + 1) % n, 0] * P[i, 1] for i in range(n))
    if area < 0:
        P = P[::-1]
    bevel = min(bevel, (t1 - t0) * 0.4)
    to3 = lambda q, w: o + e1 * q[0] + e2 * q[1] + e3 * w
    Pin = _offset(P, bevel) if bevel > 0 else P
    tri = triangulate(P)
    loop = list(range(n)) + [0]
    for w, out, on in ((t1, e3, caps[1]), (t0, -e3, caps[0])):
        if on:
            L.planar(m, [to3(q, w) for q in Pin], tri, mat, out, "face", tags, [loop])
    seg_n = []
    for i in range(n):
        d = P[(i + 1) % n] - P[i]
        seg_n.append(unit((d[1], -d[0])))

    def band(A, wa, B, wb, tilt, kind):
        pos, nrm, loc, tris, edges = [], [], [], [], []
        u = 0.0
        depth = abs(wb - wa) * (1.4 if tilt else 1.0)
        for i in range(n):
            ln = float(np.linalg.norm(B[(i + 1) % n] - B[i]))
            na = seg_n[i]
            prev, nxt = seg_n[i - 1], seg_n[(i + 1) % n]
            sa = unit(na + prev) if np.dot(na, prev) > math.cos(math.radians(smooth)) else na
            sb = unit(na + nxt) if np.dot(na, nxt) > math.cos(math.radians(smooth)) else na
            if sa is na:
                edges.append(((u, 0.0), (u, depth)))
            base = len(pos)
            for j, nn, uu in ((i, sa, u), ((i + 1) % n, sb, u + ln)):
                for q, w, v in ((A[j], wa, 0.0), (B[j], wb, depth)):
                    pos.append(to3(q, w))
                    nrm.append(unit(e1 * nn[0] + e2 * nn[1] + e3 * tilt))
                    loc.append((uu, v))
            tris += [(base, base + 2, base + 3), (base, base + 3, base + 1)]
            u += ln
        edges += [((0.0, 0.0), (u, 0.0)), ((0.0, depth), (u, depth))]
        m.add(mat, pos, nrm, loc, tris, edges, kind, tags)

    band(P, t0 + bevel, P, t1 - bevel, 0.0, "band")
    if bevel > 0:
        band(Pin, t0, P, t0 + bevel, -1.0, "edge")
        band(P, t1 - bevel, Pin, t1, 1.0, "edge")


def arc(c, r, a0, a1, k):
    return [(c[0] + r * math.cos(a0 + (a1 - a0) * i / k), c[1] + r * math.sin(a0 + (a1 - a0) * i / k)) for i in range(k + 1)]


def tag_part(m, first, part):
    for ch in m.charts[first:]:
        ch.tags["part"] = part


def section_loft(m, stations, mat, tags=None, caps=(True, True), n=5, cap_mat=None):
    """A smooth body along X through rounded-rectangle sections (x, bottom, top, half width, top radius, bottom radius)."""
    rings = [rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, hw, rh, rl, n=n) for x, bot, top, hw, rh, rl in stations]
    loft(m, rings, mat, tags=tags, caps=caps, cap_mat=cap_mat, edge_axes=((0, 1, 0), (0, 0, 1)))


def grip_loft(m, path, sections, mat, tags=None, n=6, end_cap=True):
    """A grip along a bent path in the XY plane: each section (front, back, half width) square to the path, front
    being the way the path turns its tangent to +X."""
    path = [np.array([p[0], p[1], 0.0]) for p in path]
    rings = []
    for i, c in enumerate(path):
        t = unit(path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)])
        fw = np.array([-t[1], t[0], 0.0])
        if fw[0] < 0:
            fw = -fw
        front, back, hw = sections[i]
        rings.append(rrect_ring(c, fw, (0, 0, 1), -back, front, hw, 0.011, 0.012, n=n))
    loft(m, rings, mat, tags=tags, caps=(True, end_cap), edge_axes=None)
    return rings


def rail(m, x0, x1, y0, mat="anodized", frame=None, h=0.0085):
    """A Picatinny rail along X from x0 to x1: a spine with the lower flanks of its dovetail, and on it the lands,
    0.0048 long on the standard 10 mm pitch, the cross slots 0.0052 wide between them cut down to the flanks' edge.
    Its base at y0, or in a frame (o, along, up, across) whose `up` is the rail's top."""
    if frame is None:
        frame = ((0, y0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1))
    o, ax, up, ac = (np.asarray(v, dtype=np.float64) for v in frame)
    P = lambda x, y, z: o + ax * x + up * y + ac * z
    k = h / 0.0085

    def block(xa, xb, ya, yb, za, zb, bevel, tags=None):
        cs = []
        for i in range(8):
            x = xb if i & 1 else xa
            y = yb if i & 2 else ya
            z = (zb if i & 2 else za) * (1 if i & 4 else -1)
            cs.append(P(x, y, z))
        hexa(m, cs, mat, bevel=bevel, tags=tags)

    block(x0, x1, 0.0, 0.0035 * k, 0.0078, 0.0078, 0.0004)
    block(x0, x1, 0.0035 * k, 0.0058 * k, 0.0078, 0.0106, 0.0004)
    span = x1 - x0
    count = max(int((span - 0.003) // 0.010) + 1, 1)
    start = x0 + (span - (count - 1) * 0.010 - 0.0048) / 2
    for i in range(count):
        xa = start + i * 0.010
        block(xa, xa + 0.0048, 0.0058 * k, h, 0.0106, 0.0078, 0.0003, {"machined": True})


# MARK: the double-barrelled pistol

BZ0, BZ1 = 0.0118, 0.0104      # the barrels' centres either side, at the breech and at the muzzle
BL = 0.25                      # the barrels' length
HINGE = (0.052, -0.024)        # the cross pin, along z
TIP = 40.0                     # degrees the barrels tip down to load
SHELL_R = 0.0103


def pistol_shotgun():
    m = L.Mesh()
    seam = -math.pi / 2
    first = len(m.charts)
    # --- the barrels: each a tube from the breech face to the muzzle, the chamber at the breech, the bore at the muzzle,
    # the breech end (monoblock) a step proud; converging a little toward the muzzle, as a regulated pair does.
    for s in (-1, 1):
        a0 = np.array([0.0, 0.0, s * BZ0])
        ax = unit(np.array([BL, 0.0, s * (BZ1 - BZ0)]))
        prof = [(0.016, SHELL_R + 0.0002), (0.0, SHELL_R + 0.0002), (0.0, SHELL_R + 0.0011), (0.0006, 0.0131), (0.058, 0.0131),
                (0.064, 0.0126), (BL - 0.004, 0.0110), (BL, 0.0106), (BL, 0.0093), (BL - 0.012, 0.0093)]
        mats = ["dark", "blued", "blued", "blued", "blued", "blued", "blued", "blued", "dark"]
        lathe(m, a0, ax, prof, mats, 36, caps=True, phase=seam, seg_tags={6: {"polish": True}})
        # The breech end's rim, a hair bigger where the extractor's cut is.
        ring(m, 0.0006, 0.0035, 0.0131, 0.0134, "blued", sides=36, p0=a0, axis=ax, phase=seam)
    # The rib along the top: a concave sighting rib, its top matted against glare, a brass bead at the muzzle; the
    # bottom rib between the barrels under the forend's tip.
    taper(m, "x", 0.0035, BL - 0.001, (0.0045, 0.0141, -0.0040, 0.0040), (0.0035, 0.0121, -0.0032, 0.0032), "blued", bevel=0.0007,
          face_tags={"+y": {"matte": True}})
    lathe(m, (BL - 0.0075, 0.0121, 0), (0, 1, 0), [(0, 0.0), (0, 0.0011), (0.0004, 0.0016), (0.0016, 0.0020), (0.0030, 0.0016),
                                                   (0.0036, 0.0008), (0.0038, 0.0)], ["brass"] * 6, 14)
    taper(m, "x", 0.06, BL - 0.001, (-0.0135, -0.0040, -0.0034, 0.0034), (-0.0118, -0.0030, -0.0028, 0.0028), "blued", bevel=0.0006)
    # The lumps under the chambers: the front hook round the cross pin, the rear bite the bolt locks into.
    lump = [(0.004, -0.0065), (0.004, -0.0285), (0.010, -0.0315), (0.026, -0.0315), (0.030, -0.0270), (0.036, -0.0270),
            (0.040, -0.0315), (HINGE[0] - 0.006, -0.0330)] + arc(HINGE, 0.0098, math.radians(-115), math.radians(60), 7) + [(0.050, -0.0065)]
    prism(m, lump, -0.0092, 0.0092, "blued", tags={}, bevel=0.0008)
    # The extractor: a plate across the breech between the chambers, its ends turned to the rims, a small leg under it.
    rr = SHELL_R + 0.0011
    ext = [(-0.0075, -0.0175), (0.0075, -0.0175)]
    for z in np.linspace(0.0075, 0.0012, 6):
        ext.append((z, max(-math.sqrt(max(rr * rr - (BZ0 - z) ** 2, 0.0)), -0.0175)))
    ext.append((0.0, -0.0035))
    for z in np.linspace(-0.0012, -0.0075, 6):
        ext.append((z, max(-math.sqrt(max(rr * rr - (BZ0 + z) ** 2, 0.0)), -0.0175)))
    prism(m, ext, 0.0, 0.0002, "steel", frame=((0, 0, 0), (0, 0, 1), (0, 1, 0), (-1, 0, 0)), tags={})
    # --- the forend: walnut under the barrels from the knuckle forward, checkered, a schnabel tip; the forend iron
    # under its back end and the latch lever in it.
    fst = []
    for k, x in enumerate(np.linspace(0.064, 0.152, 12)):
        t = k / 11
        bot = -0.031 + 0.003 * t + 0.006 * max(0.0, (t - 0.8) / 0.2) ** 2
        hw = 0.0228 - 0.0018 * t - 0.002 * max(0.0, (t - 0.8) / 0.2) ** 2
        fst.append((x, bot, -0.0035, hw, 0.004, 0.010))
    fst.append((0.155, -0.0215, -0.0045, 0.0185, 0.004, 0.0075))
    fst.append((0.157, -0.0175, -0.0050, 0.0150, 0.0035, 0.0055))
    section_loft(m, fst, "wood", tags={"grain_axis": (1, 0, 0), "checker": (0.078, 0.140, -0.0285, -0.0075)}, n=6)
    iron = [(0.0630, -0.0300, -0.0040, 0.0222, 0.003, 0.009), (0.0960, -0.0322, -0.0040, 0.0218, 0.003, 0.010),
            (0.1010, -0.0322, -0.0040, 0.0170, 0.003, 0.010)]
    section_loft(m, [(x, b - 0.0009, t, w + 0.0006, rh, rl) for x, b, t, w, rh, rl in iron[:2]], "casehard", n=5)
    lever = [(0.114, -0.0300), (0.146, -0.0270), (0.149, -0.0262), (0.146, -0.0252), (0.112, -0.0284)]
    prism(m, lever, -0.0042, 0.0042, "blued", tags={}, bevel=0.0006)
    disc(m, (0.118, -0.0300, 0), (0, -1, 0), 0.0028, 0.0006, "steel", 12)
    for s in (-1, 1):
        disc(m, (0.072, -0.0180, s * 0.0226), (0, 0, s), 0.0022, 0.0004, "steel", 10)
    tag_part(m, first, "barrels")

    # --- the action: case-hardened, its bar walls with the knuckle round the cross pin and the pin's heads, the body
    # behind the breech face with the fences domed round the barrels' ends, the top strap and tang.
    for s in (-1, 1):
        zs = sorted((s * 0.0098, s * 0.0255))
        bar = [(-0.002, -0.0105), (-0.002, -0.0350), (HINGE[0] - 0.012, -0.0350)] + \
            arc(HINGE, 0.0110, math.radians(-115), math.radians(80), 8) + [(0.040, -0.0105)]
        prism(m, bar, zs[0], zs[1], "casehard", tags={"scroll": (0.004, 0.044, -0.033, -0.012)}, bevel=0.0012)
        disc(m, (HINGE[0], HINGE[1], s * 0.0255), (0, 0, s), 0.0044, 0.0007, "steel", 18, bevel=0.0004)
    box(m, -0.002, HINGE[0] - 0.004, -0.035, -0.0315, -0.0098, 0.0098, "casehard", bevel=0.0008)
    body = [(0.0, -0.035, 0.0168, 0.0255, 0.007, 0.004),
            (-0.006, -0.035, 0.0172, 0.0254, 0.0075, 0.004),
            (-0.014, -0.035, 0.0168, 0.0246, 0.0078, 0.004),
            (-0.024, -0.035, 0.0158, 0.0236, 0.0078, 0.004),
            (-0.036, -0.035, 0.0145, 0.0222, 0.0078, 0.004),
            (-0.050, -0.0345, 0.0125, 0.0205, 0.0075, 0.004),
            (-0.060, -0.0330, 0.0113, 0.0194, 0.0072, 0.004),
            (-0.066, -0.0310, 0.0105, 0.0185, 0.007, 0.004),
            (-0.074, -0.0265, 0.0096, 0.0176, 0.0068, 0.004),
            (-0.080, -0.0220, 0.0085, 0.0170, 0.0065, 0.004),
            (-0.090, -0.0120, 0.0060, 0.0158, 0.005, 0.004),
            (-0.098, -0.0060, 0.0030, 0.0128, 0.004, 0.004)]
    section_loft(m, body, "casehard", n=5, tags={"scroll": (-0.098, -0.080, -0.020, 0.008)})
    # The strikers in the breech face, behind each chamber, and their bushings on the fences' tops.
    for s in (-1, 1):
        disc(m, (0.0, 0.0, s * BZ0), (1, 0, 0), 0.0024, 0.0003, "steel", 14)
        lathe(m, (-0.0040, 0.0150, s * 0.0118), (0, 1, 0), [(0, 0.0), (0, 0.0023), (0.0030, 0.0023), (0.0038, 0.0014), (0.0038, 0.0)],
              "steel", 12)
    # The lock plates on each side behind the bar, engraved, their screws and the hammers' tumbler bosses.
    for s in (-1, 1):
        zs = sorted((s * 0.0190, s * 0.0212))
        outline = [(-0.0035, -0.0290), (-0.0035, 0.0055), (-0.0120, 0.0095), (-0.0300, 0.0100), (-0.0480, 0.0085), (-0.0620, 0.0040),
                   (-0.0720, -0.0040), (-0.0760, -0.0110), (-0.0730, -0.0160), (-0.0620, -0.0210), (-0.0420, -0.0260), (-0.0200, -0.0290)]
        prism(m, outline, zs[0], zs[1], "casehard", tags={"scroll": (-0.074, -0.006, -0.028, 0.009)}, bevel=0.0007)
        for q in ((-0.016, -0.012), (-0.060, -0.010)):
            disc(m, (q[0], q[1], s * 0.0212), (0, 0, s), 0.0024, 0.0005, "blued", 14, tags={"screwslot": True})
    # --- the hammers: rebounding hammers on the lock plates. Each a round tumbler body 6.5 mm thick with its edge
    # rounded, its screw in the middle; a neck tapering forward and up to the head, whose nose reaches in over the
    # striker; a spur from the body up and back, thinning, its end curled back into a checkered thumb pad.
    piv = (-0.045, 0.004)
    zin, thick = 0.0213, 0.0065

    def sweep(path, heights, halves, s, tags=None, k=3):
        pts = smooth_path(path, k)
        nn = len(pts)
        hs = np.interp(np.linspace(0, 1, nn), np.linspace(0, 1, len(heights)), heights)
        ws_ = np.interp(np.linspace(0, 1, nn), np.linspace(0, 1, len(halves)), halves)
        rings = []
        for i, c in enumerate(pts):
            pa, pb = np.array(pts[max(i - 1, 0)]), np.array(pts[min(i + 1, nn - 1)])
            t = unit(np.array([pb[0] - pa[0], pb[1] - pa[1], 0.0]))
            e1 = np.array([-t[1], t[0], 0.0])
            cz = s * (zin + ws_[i])
            rings.append(rrect_ring((c[0], c[1], cz), e1, (0, 0, 1), -hs[i] / 2, hs[i] / 2, ws_[i], min(hs[i], 2 * ws_[i]) * 0.45,
                                    min(hs[i], 2 * ws_[i]) * 0.45, n=3))
        loft(m, rings, "casehard", tags=tags or {})

    for s in (-1, 1):
        lathe(m, (piv[0], piv[1], s * zin), (0, 0, s), [(0, 0.0), (0, 0.0086), (thick - 0.0016, 0.0086), (thick - 0.0005, 0.0080),
                                                        (thick, 0.0068), (thick, 0.0)], "casehard", 28)
        lathe(m, (piv[0], piv[1], s * (zin + thick)), (0, 0, s), [(0, 0.0), (0, 0.0034), (0.0004, 0.0034), (0.0008, 0.0028), (0.0008, 0.0)],
              "steel", 16, cap_tags={"screwslot": True})
        # The neck, from the body forward and up to the head.
        sweep([(-0.0400, 0.0085), (-0.0330, 0.0140), (-0.0250, 0.0185), (-0.0160, 0.0213), (-0.0090, 0.0222)],
              [0.0100, 0.0082, 0.0066, 0.0060, 0.0062], [0.0031, 0.0027, 0.0024, 0.0023, 0.0024], s)
        # The head, rounded, its top the shell's last clearance.
        hd = [(-0.0105, 0.0175), (-0.0040, 0.0172), (-0.0016, 0.0188), (-0.0014, 0.0245), (-0.0030, 0.0262), (-0.0080, 0.0264),
              (-0.0112, 0.0248)]
        zs = sorted((s * zin, s * (zin + 0.0052)))
        prism(m, hd, zs[0], zs[1], "casehard", tags={}, bevel=0.0012)
        # The nose, reaching in over the striker.
        zs = sorted((s * 0.0098, s * 0.0218))
        nose = [(-0.0090, 0.0180), (-0.0022, 0.0184), (-0.0020, 0.0236), (-0.0060, 0.0250), (-0.0092, 0.0242)]
        prism(m, nose, zs[0], zs[1], "casehard", tags={}, bevel=0.0007)
        # The spur, curling back at its end.
        sweep([(-0.0470, 0.0100), (-0.0505, 0.0160), (-0.0545, 0.0215), (-0.0590, 0.0265), (-0.0640, 0.0305), (-0.0690, 0.0333),
               (-0.0735, 0.0345), (-0.0770, 0.0340), (-0.0792, 0.0325)],
              [0.0115, 0.0098, 0.0086, 0.0078, 0.0074, 0.0074, 0.0076, 0.0072, 0.0058], [0.0030, 0.0026, 0.0023, 0.0022, 0.0023, 0.0026,
                                                                                          0.0029, 0.0029, 0.0025], s, tags={"checker_spur": True})
    # --- the top lever on the top strap: its spindle at the breech, swept back to the right to a checkered thumbpiece;
    # the safety slide on the tang behind it; the tang screw.
    slope = (0.0170 - 0.0125) / 0.038
    e1 = unit((1.0, slope, 0.0))
    e3 = unit((-slope, 1.0, 0.0))
    lever = arc((0.0, 0.0), 0.0068, math.radians(-90), math.radians(100), 6) + \
        [(-0.0060, 0.0066), (-0.0140, 0.0072), (-0.0220, 0.0100), (-0.0290, 0.0145), (-0.0330, 0.0190), (-0.0352, 0.0222),
         (-0.0368, 0.0226), (-0.0388, 0.0206), (-0.0392, 0.0170), (-0.0380, 0.0120), (-0.0345, 0.0060), (-0.0290, 0.0010),
         (-0.0200, -0.0040), (-0.0100, -0.0066)]
    o = np.array([-0.014, 0.0166, 0.0])
    prism(m, lever, 0.0, 0.0034, "blued", frame=(o, e1, (0, 0, 1), e3), tags={"checker_lever": True}, bevel=0.0007)
    disc(m, o + e3 * 0.0034, e3, 0.0030, 0.0005, "steel", 14, tags={"screwslot": True})
    sp = np.array([-0.062, 0.0112, 0.0])
    sl = unit((1.0, (0.0113 - 0.0096) / 0.008 * 0.6, 0.0))
    prism(m, [(-0.006, -0.0035), (0.006, -0.0035), (0.0065, 0.0), (0.006, 0.0035), (-0.006, 0.0035), (-0.0065, 0.0)], 0.0, 0.0022, "blued",
          frame=(sp, sl, (0, 0, 1), unit((-sl[1], sl[0], 0.0))), tags={"checker_lever": True}, bevel=0.0005)
    disc(m, (-0.086, 0.0072, 0.0), (0, 1, 0), 0.0024, 0.0004, "steel", 12, tags={"screwslot": True})
    # --- the trigger guard, its long tang down the grip's front, and the two triggers (the front one for the right barrel).
    gp = [(-0.003, -0.0335), (-0.004, -0.044), (-0.009, -0.053), (-0.019, -0.0585), (-0.034, -0.0595), (-0.048, -0.0570),
          (-0.057, -0.0500), (-0.062, -0.0400)]
    strap(m, gp + [(-0.0655, -0.0330), (-0.0700, -0.0270)], 0.0052, 0.0016, "blued")
    box(m, -0.050, 0.0, -0.0365, -0.0335, -0.0068, 0.0068, "blued", bevel=0.0008)
    disc(m, (-0.006, -0.0365, 0.0), (0, -1, 0), 0.0022, 0.0004, "steel", 12, tags={"screwslot": True})
    for x0 in (-0.017, -0.033):
        tr = [(x0, -0.0345), (x0 + 0.0018, -0.0420), (x0 + 0.0010, -0.0490), (x0 - 0.0025, -0.0535), (x0 - 0.0055, -0.0545),
              (x0 - 0.0045, -0.0505), (x0 - 0.0028, -0.0460), (x0 - 0.0030, -0.0400), (x0 - 0.0040, -0.0345)]
        prism(m, tr, -0.0022, 0.0022, "blued", tags={"serrate": True}, bevel=0.0005)
    # --- the grip: walnut, from the action down and back, swelling to fill the palm and flaring to the butt cap.
    path = [(-0.068, -0.008), (-0.073, -0.022), (-0.079, -0.036), (-0.086, -0.050), (-0.094, -0.064), (-0.103, -0.077),
            (-0.113, -0.089), (-0.124, -0.099), (-0.135, -0.106)]
    secs = [(0.016, 0.014, 0.0150), (0.0155, 0.0150, 0.0148), (0.0150, 0.0162, 0.0150), (0.0150, 0.0174, 0.0156),
            (0.0156, 0.0182, 0.0162), (0.0164, 0.0186, 0.0166), (0.0172, 0.0186, 0.0168), (0.0182, 0.0180, 0.0170),
            (0.0190, 0.0172, 0.0170)]
    rings = grip_loft(m, path, secs, "wood", tags={"role": "grip", "grain_axis": (-0.55, -0.83, 0.0), "checker": (-0.115, -0.068, -0.085, -0.02)},
                      end_cap=False, n=8)
    # The butt cap: a steel cup closing the grip's end, domed, a lanyard ring through a loop at its heel.
    end = rings[-1]
    c = end.mean(0)
    t = unit(np.array(path[-1] + (0,)) - np.array(path[-2] + (0,)))
    cap = [end, end + t * 0.0015 + (end - c) * 0.05, end + t * 0.0040 + (end - c) * 0.02, c + (end - c) * 0.80 + t * 0.0065,
           c + (end - c) * 0.45 + t * 0.0080]
    loft(m, cap, "blued", caps=(False, True))
    lan = c + t * 0.008
    lathe(m, lan + t * 0.0035, (0, 0, 1), [(-0.0012, 0.0045), (-0.0012, 0.0060), (0.0012, 0.0060), (0.0012, 0.0045), (-0.0012, 0.0045)],
          "steel", 18, caps=False)
    disc(m, lan, t, 0.0022, 0.0030, "blued", 12)
    return m


# MARK: the pump

PUMP_TRAVEL = 0.09
TUBE_Y = -0.026
FOREND = (0.100, 0.272, -0.047, -0.0112)   # x from, x to, bottom, top, closed
P_SL = 0.031                               # the iron sights' line over the bore
P_RAIL = (-0.150, -0.022, 0.019)           # the rail: from x, to x, its base


def pump_shotgun():
    m = L.Mesh()
    seam = -math.pi / 2
    # --- the barrel: a thicker shank in the receiver's ring, then a plain tube to the crowned muzzle, the bore dark in it.
    lathe(m, (0, 0, 0), (1, 0, 0), [(-0.02, 0.0), (-0.02, 0.0122), (0.050, 0.0122), (0.056, 0.0112), (0.060, 0.0105), (0.467, 0.0104),
                                    (0.470, 0.0100), (0.470, 0.0092), (0.456, 0.0092)],
          ["barrel", "barrel", "barrel", "barrel", "barrel", "barrel", "barrel", "dark"], 32, phase=seam, seg_tags={4: {"polish": True}})
    # The magazine tube under it, its knurled cap with the sling swivel on its nose, and the clamp holding barrel and tube.
    lathe(m, (0, TUBE_Y, 0), (1, 0, 0), [(0.0, 0.0), (0.0, 0.0114), (0.404, 0.0114)], "anodized", 28, caps=False, phase=seam)
    lathe(m, (0, TUBE_Y, 0), (1, 0, 0), [(0.404, 0.0), (0.404, 0.0122), (0.4055, 0.0129), (0.4075, 0.0131), (0.4305, 0.0131),
                                         (0.4325, 0.0127), (0.4365, 0.0118), (0.4395, 0.0095), (0.4410, 0.0050), (0.4412, 0.0)],
          "anodized", 32, phase=seam, seg_tags={3: {"knurl": True}})
    lathe(m, (0.4410, TUBE_Y, 0), (1, 0, 0), [(0.0, 0.0), (0.0, 0.0032), (0.0045, 0.0032), (0.0055, 0.0024), (0.0055, 0.0)], "steel", 14)
    lathe(m, (0.4470, TUBE_Y - 0.0085, 0.0), (0, 0, 1), [(-0.0013, 0.0062), (-0.0013, 0.0080), (0.0013, 0.0080), (0.0013, 0.0062),
                                                         (-0.0013, 0.0062)], "steel", 20, caps=False)
    clamp = []
    for x in (0.372, 0.3725, 0.3915, 0.392):
        inset = 0.0006 if x in (0.372, 0.392) else 0.0
        clamp.append((x, -0.0405 + inset, 0.0130 - inset, 0.0138 - inset, 0.010, 0.010))
    section_loft(m, clamp, "anodized", n=6)
    box(m, 0.3715, 0.3925, -0.0137, -0.0129, -0.0140, 0.0140, "dark", bevel=0.0)
    for s in (-1, 1):
        for y in (0.0040, -0.0300):
            disc(m, (0.382, y, s * 0.0138), (0, 0, s), 0.0026, 0.0010, "steel", 14, bevel=0.0003, tags={"hexsocket": True})
    lathe(m, (0.382, -0.0405, 0.0), (0, -1, 0), [(0.0, 0.0), (0.0, 0.0050), (0.0030, 0.0050), (0.0034, 0.0042), (0.0034, 0.0020),
                                                (0.0034, 0.0)], ["anodized", "anodized", "anodized", "dark", "dark"], 18)
    # --- the receiver: black anodised aluminium, its top rounded and stepping down at the back into the stock, the barrel's
    # ring at its front; the roll marks on the left; the ports; the rail and the rear sight on top.
    rec = [(-0.190, -0.0405, 0.0110, 0.0155, 0.0060, 0.0025), (-0.184, -0.0405, 0.0165, 0.0155, 0.0065, 0.0025),
           (-0.176, -0.0405, 0.0185, 0.0155, 0.0065, 0.0025), (-0.006, -0.0405, 0.0185, 0.0155, 0.0065, 0.0025),
           (0.0, -0.0400, 0.0180, 0.0150, 0.0060, 0.0022)]
    section_loft(m, rec, "anodized", n=6)
    # The side plates of the receiver, 1.3 mm proud, the ejection port cut through the right one: its walls the port's
    # rim, the dark inside, the bolt standing back in it with the extractor's claw.
    px0, px1, py0, py1 = -0.118, -0.048, -0.0120, 0.0105
    sx_, sy_ = (-0.168, -0.008), (-0.0335, 0.0125)
    box(m, sx_[0], sx_[1], sy_[0], sy_[1], -0.0168, -0.0150, "anodized", bevel=0.0005,
        face_tags={"-z": {"stencil": [{"text": "12 GA 3 IN", "at": (-0.090, -0.0215, -0.0168), "h": 0.0042, "colour": "light"},
                                      {"text": "SERIAL 0417", "at": (-0.120, -0.0285, -0.0168), "h": 0.0030, "colour": "light"}]}})
    for xa, xb, ya, yb in ((sx_[0], sx_[1], sy_[0], py0), (sx_[0], sx_[1], py1, sy_[1]), (sx_[0], px0, py0, py1), (px1, sx_[1], py0, py1)):
        box(m, xa, xb, ya, yb, 0.0150, 0.0168, "anodized", bevel=0.0)
    box(m, px0, px1, py0, py1, 0.0150, 0.01555, "dark", bevel=0.0)
    box(m, px0, px0 + 0.030, -0.0090, 0.0090, 0.0150, 0.0161, "steel", bevel=0.0007, tags={"machined": True})
    box(m, px0 + 0.022, px0 + 0.0295, 0.0030, 0.0072, 0.0160, 0.01625, "steel", bevel=0.0003)
    lathe(m, (0.0, 0.0, 0.0), (1, 0, 0), [(0.0, 0.0122), (0.0, 0.0145), (0.0045, 0.0140), (0.0060, 0.0122)], "anodized", 32, caps=False, phase=seam)
    # The loading port underneath: its rim, the shell carrier (lifter) in it, the shell latch at its front left.
    lx0, lx1 = -0.080, -0.010
    box(m, lx0, lx1, -0.0412, -0.0404, -0.0112, 0.0112, "dark", bevel=0.0)
    for zz in ((-0.0132, -0.0112), (0.0112, 0.0132)):
        box(m, lx0 - 0.002, lx1 + 0.002, -0.0418, -0.0404, zz[0], zz[1], "anodized", bevel=0.0004)
    box(m, lx0 - 0.002, lx0, -0.0418, -0.0404, -0.0112, 0.0112, "anodized", bevel=0.0004)
    carrier = [(-0.078, -0.0085), (-0.034, -0.0085), (-0.028, -0.0050), (-0.026, 0.0), (-0.028, 0.0050), (-0.034, 0.0085), (-0.078, 0.0085)]
    prism(m, carrier, 0.0, 0.0012, "steel", frame=((0, -0.0410, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0)), tags={"machined": True}, bevel=0.0003)
    box(m, -0.050, -0.040, -0.0411, -0.0406, -0.0015, 0.0015, "dark", bevel=0.0)
    box(m, -0.016, -0.011, -0.0412, -0.0398, -0.0110, -0.0060, "steel", bevel=0.0003)
    # The action-bar lock release: a curved lever on the left, behind the trigger guard.
    rel = [(-0.0020, -0.0030), (0.0110, -0.0030), (0.0140, -0.0010), (0.0150, 0.0030), (0.0120, 0.0050), (0.0, 0.0030)]
    prism(m, rel, -0.0172, -0.0156, "steel", frame=((-0.098, -0.0372, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)), tags={"serrate": True}, bevel=0.0004)
    # The trigger group's two pins, through the receiver.
    for x in (-0.172, -0.104):
        for s in (-1, 1):
            disc(m, (x, -0.0370, s * 0.0155), (0, 0, s), 0.0022, 0.0006, "steel", 14, bevel=0.0002)
    rail(m, P_RAIL[0], P_RAIL[1], P_RAIL[2])
    for x in (-0.128, -0.044):
        for s in (-1, 1):
            disc(m, (x, 0.0225, s * 0.0106), (0, 0, s), 0.0018, 0.0004, "steel", 10)
    # The ghost ring: a base on the receiver's back, two protective ears with their tops swept back, the thick ring between
    # them on its post, the windage drum on the right, the base's two screws.
    box(m, -0.188, -0.158, 0.0165, 0.0235, -0.0108, 0.0108, "anodized", bevel=0.0014, tags={"machined": True})
    ear = [(-0.186, 0.0230), (-0.162, 0.0230), (-0.163, 0.0280), (-0.167, P_SL + 0.0060), (-0.171, P_SL + 0.0095), (-0.176, P_SL + 0.0100),
           (-0.180, P_SL + 0.0080), (-0.184, 0.0300)]
    for s in (-1, 1):
        zs = sorted((s * 0.0072, s * 0.0106))
        prism(m, ear, zs[0], zs[1], "anodized", tags={}, bevel=0.0006)
    box(m, -0.176, -0.170, 0.0230, P_SL - 0.0052, -0.0026, 0.0026, "anodized", bevel=0.0006)
    lathe(m, (-0.176, P_SL, 0), (1, 0, 0), [(0.0, 0.0029), (0.0, 0.0058), (0.0045, 0.0058), (0.0045, 0.0029), (0.0, 0.0029)], "anodized", 24,
          caps=False)
    lathe(m, (-0.173, 0.0200, 0.0108), (0, 0, 1), [(0, 0.0), (0, 0.0040), (0.0035, 0.0040), (0.0040, 0.0034), (0.0040, 0.0)], "anodized", 18,
          seg_tags={1: {"ribs_v": True}})
    for x in (-0.184, -0.162):
        disc(m, (x, 0.0235, 0.0), (0, 1, 0), 0.0018, 0.0003, "steel", 10, tags={"hexsocket": True})
    # The front sight: a ramp clamped round the barrel near the muzzle, its back face serrated, the bead on top.
    ring(m, 0.438, 0.462, 0.0104, 0.0122, "anodized", sides=32, phase=seam)
    ramp = [(0.440, 0.0100), (0.462, 0.0100), (0.4615, 0.0250), (0.4590, 0.0275), (0.4540, 0.0275), (0.4410, 0.0135)]
    prism(m, ramp, -0.0032, 0.0032, "anodized", tags={"serrate": True}, bevel=0.0006)
    lathe(m, (0.4565, 0.0272, 0), (0, 1, 0), [(0, 0.0), (0, 0.0016), (0.0014, 0.0019), (0.0030, 0.0016), (0.0038, 0.0)], "brass", 14)
    for s in (-1, 1):
        disc(m, (0.450, 0.0, s * 0.0122), (0, 0, s), 0.0015, 0.0004, "steel", 10, tags={"hexsocket": True})
    # --- the trigger group: its polymer housing under the receiver, the guard, the serrated trigger, the cross-bolt safety
    # (a red ring on its left end shows it ready to fire).
    box(m, -0.186, -0.084, -0.0520, -0.0395, -0.0135, 0.0135, "polymer", bevel=0.0022)
    strap(m, [(-0.087, -0.051), (-0.088, -0.062), (-0.093, -0.0705), (-0.104, -0.0752), (-0.122, -0.0762), (-0.142, -0.0748),
              (-0.152, -0.0695), (-0.157, -0.0600)], 0.0060, 0.0022, "polymer", r=0.0018)
    x0 = -0.124
    tr = [(x0, -0.052), (x0 + 0.0020, -0.0595), (x0 + 0.0012, -0.0665), (x0 - 0.0025, -0.0715), (x0 - 0.0060, -0.0725),
          (x0 - 0.0048, -0.0680), (x0 - 0.0030, -0.0625), (x0 - 0.0036, -0.0565), (x0 - 0.0050, -0.052)]
    prism(m, tr, -0.0028, 0.0028, "steel", tags={"serrate": True}, bevel=0.0006)
    lathe(m, (-0.098, -0.0470, 0.0), (0, 0, 1), [(-0.0170, 0.0), (-0.0170, 0.0030), (-0.0160, 0.0034), (-0.0145, 0.0034), (0.0135, 0.0034),
                                                (0.0150, 0.0034), (0.0168, 0.0030), (0.0168, 0.0)],
          ["steel", "steel", "fiber", "polymer", "steel", "steel", "steel"], 16)
    # --- the pistol grip, leaning back 18 degrees, stippled, its base capped and screwed.
    lean = math.radians(18)
    gax = np.array([-math.sin(lean), -math.cos(lean), 0.0])
    gfw = np.array([math.cos(lean), -math.sin(lean), 0.0])
    top_c = np.array([-0.176, -0.046, 0.0])
    grings = []
    for k in range(10):
        t = k / 9
        c = top_c + gax * (0.098 * t)
        front = 0.0185 - 0.001 * t + 0.0015 * math.sin(math.pi * t * 2.2) * (t < 0.46)
        back = 0.0215 + 0.0045 * math.sin(math.pi * min(t * 1.15, 1.0))
        half = 0.0145 + 0.0016 * math.sin(math.pi * t)
        grings.append(rrect_ring(c, gfw, (0, 0, 1), -back, front, half, 0.010, 0.012, n=6))
    loft(m, grings, "polymer", tags={"role": "grip", "stipple": True}, edge_axes=(gfw, (0, 0, 1)), caps=(True, False))
    bc = top_c + gax * 0.098
    cap = [grings[-1], grings[-1] + gax * 0.002, (grings[-1] - bc) * 0.85 + bc + gax * 0.0045]
    loft(m, cap, "polymer", caps=(False, True))
    disc(m, bc + gax * 0.0045, gax, 0.0030, 0.0005, "steel", 12, tags={"screwslot": True})
    # --- the stock: polymer, a raised comb straight back from the receiver, a slim wrist behind the grip, the belly
    # sweeping down to the toe, a ribbed rubber pad; a sling cup on its left and a swivel stud under the toe.
    sx0, sx1 = -0.188, -0.452
    st = []
    for k in range(18):
        t = k / 17
        x = sx0 + (sx1 - sx0) * t
        top = 0.0175 + 0.0035 * math.sin(math.pi * min(t / 0.35, 1.0) * 0.5) - 0.0045 * max(0.0, t - 0.75) / 0.25
        bot = -0.040 - 0.006 * math.sin(math.pi * min(t / 0.25, 1.0) * 0.5) - 0.080 * max(0.0, t - 0.08) ** 1.1 / 0.92 ** 1.1
        hw = 0.0142 + 0.0068 * min(t * 1.4, 1.0) - 0.0012 * max(0.0, (t - 0.9) / 0.1)
        rh = 0.0110 + 0.003 * t
        rl = 0.0070 + 0.006 * t
        st.append((x, bot, top, hw, rh, rl))
    section_loft(m, st, "polymer", caps=(True, False), n=7)
    # Moulded relief on each side: the cheek panel under the comb and the sweep along the belly.
    for s in (-1, 1):
        for outline, wz in (([(-0.215, 0.0110), (-0.420, 0.0100), (-0.425, -0.0080), (-0.330, -0.0200), (-0.215, -0.0060)], 0.0),
                            ):
            xs = [q[0] for q in outline]
            hz = max(0.0142 + 0.0068 * min((-(sum(xs) / len(xs)) - 0.188) / 0.264 * 1.4, 1.0) - 0.0006, 0.014)
            zs = sorted((s * hz, s * (hz + 0.0010)))
            prism(m, outline, zs[0], zs[1], "polymer", tags={"stipple": True} if outline[0][1] < -0.04 else {}, bevel=0.0005)
    xb, bot, top, hw, rh, rl = st[-1]
    end = rrect_ring((sx1, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, hw, rh, rl, n=7)
    pad = [rrect_ring((sx1 - d, 0, 0), (0, 1, 0), (0, 0, 1), bot - 0.0012 + g, top + 0.0008 - g, hw + 0.0008 - g, rh, rl, n=7)
           for d, g in ((0.0, 0.0), (0.0006, 0.0), (0.021, 0.0), (0.0245, 0.0020))]
    loft(m, [end] + pad, "rubber", tags={"padribs": (sx1 - 0.003, sx1 - 0.019, 0.0032)}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(False, True))
    lathe(m, (-0.400, -0.0080, -hw - 0.0002), (0, 0, -1), [(0, 0.0), (0, 0.0072), (0.0012, 0.0072), (0.0014, 0.0064), (0.0014, 0.0040),
                                                           (0.0004, 0.0040), (0.0004, 0.0)], ["polymer", "steel", "steel", "steel", "dark", "dark"], 20)
    ys = -0.040 - 0.006 - 0.080 * ((0.415 - 0.188) / 0.264 - 0.08) ** 1.1 / 0.92 ** 1.1
    lathe(m, (-0.415, ys + 0.003, 0), (0, -1, 0), [(0.0, 0.0), (0.0, 0.0042), (0.0070, 0.0042), (0.0080, 0.0034), (0.0080, 0.0)], "steel", 14)
    # --- the pump forend and its action bars: a part of their own, slid back and forward. Real grooves round it, a flare
    # at each end for the hand, the forend nut holding it on its tube at the front.
    first = len(m.charts)
    x0, x1, bot, top = FOREND
    fs = [(x0, bot + 0.0010, top, 0.0205, 0.006, 0.009), (x0 + 0.004, bot - 0.0028, top, 0.0226, 0.006, 0.012),
          (x0 + 0.014, bot - 0.0018, top, 0.0216, 0.006, 0.011), (x0 + 0.022, bot, top, 0.0198, 0.006, 0.010)]
    gx = x0 + 0.024
    while gx < x1 - 0.028:
        for dx, d in ((0.0, 0.0), (0.0008, 0.0013), (0.0032, 0.0013), (0.0040, 0.0)):
            fs.append((gx + dx, bot + d, top, 0.0198 - d, 0.006, 0.010))
        gx += 0.0075
    fs += [(x1 - 0.022, bot, top, 0.0198, 0.006, 0.010), (x1 - 0.014, bot - 0.0018, top, 0.0216, 0.006, 0.011),
           (x1 - 0.004, bot - 0.0028, top, 0.0226, 0.006, 0.012), (x1, bot + 0.0010, top, 0.0205, 0.006, 0.009)]
    section_loft(m, fs, "polymer", n=6)
    lathe(m, (x1, TUBE_Y, 0), (1, 0, 0), [(0.0, 0.0), (0.0, 0.0150), (0.0035, 0.0150), (0.0045, 0.0140), (0.0045, 0.0114)], "steel", 24,
          caps=False, seg_tags={1: {"ribs_v": True}})
    for s in (-1, 1):
        zs = sorted((s * 0.0112, s * 0.0138))
        box(m, -0.012, x0 + 0.02, -0.0215, -0.0165, zs[0], zs[1], "steel", bevel=0.0005, tags={"machined": True})
    tag_part(m, first, "forend")
    return m


# MARK: the automatic

A_SL = 0.0555          # the folding sights' line over the bore
A_TOP = 0.0300         # the receiver's and the handguard's top, where the top rail stands
A_RAIL_H = 0.0085
HG = (0.020, 0.300, -0.0365, A_TOP, 0.0245)   # the handguard: x from, x to, bottom, top, half width
MAG_TOP = (-0.0995, -0.0165, -0.0440)          # the magazine's top: back, front, y
MAG_RAKE = 0.007


def auto_shotgun():
    m = L.Mesh()
    seam = -math.pi / 2
    hx0, hx1, hb, ht, hw = HG
    # --- the barrel, through the handguard to the brake: a shoulder and a jam nut where it leaves the handguard.
    lathe(m, (0, 0, 0), (1, 0, 0), [(-0.05, 0.0), (-0.05, 0.0135), (0.336, 0.0130), (0.338, 0.0122), (0.36, 0.0122), (0.36, 0.0)],
          ["barrel", "barrel", "barrel", "barrel", "barrel"], 32, phase=seam, seg_tags={1: {"polish": True}})
    lathe(m, (0, 0, 0), (1, 0, 0), [(hx1, 0.0130), (hx1, 0.0170), (hx1 + 0.0015, 0.0180), (hx1 + 0.0105, 0.0180), (hx1 + 0.0120, 0.0168),
                                    (hx1 + 0.0120, 0.0130)], "steel", 6, caps=False, phase=math.pi / 6)
    # --- the muzzle brake: a block chamfered all round, two big ports each side with baffles between, two on top, wrench
    # flats at the back, the crown and bore dark in its face.
    box(m, 0.358, 0.432, -0.0165, 0.0165, -0.0185, 0.0185, "parkerized", bevel=0.0045, tags={"machined": True})
    for x0, x1 in ((0.368, 0.390), (0.398, 0.420)):
        for zs in (-1, 1):
            zz = sorted((zs * 0.0170, zs * 0.0189))
            box(m, x0, x1, -0.0110, 0.0110, zz[0], zz[1], "dark", bevel=0.0)
            zz = sorted((zs * 0.0186, zs * 0.0192))
            for ya, yb in ((0.0110, 0.0125), (-0.0125, -0.0110)):
                box(m, x0 - 0.0015, x1 + 0.0015, ya, yb, zz[0], zz[1], "parkerized", bevel=0.0004)
        box(m, x0 + 0.005, x1 - 0.005, 0.0158, 0.0169, -0.0045, 0.0045, "dark", bevel=0.0)
    lathe(m, (0.4325, 0, 0), (1, 0, 0), [(-0.0050, 0.0098), (0.0, 0.0098), (0.0, 0.0130), (0.0005, 0.0130)], ["dark", "parkerized", "parkerized"],
          32, caps=False, phase=seam)
    polygon(m, [np.array([0.4276, math.sin(t) * 0.0098, math.cos(t) * 0.0098]) for t in np.linspace(0, 2 * np.pi, 25)[:-1]], "dark", (1, 0, 0), "cap")
    # --- the upper receiver: square, its long edges chamfered; side plates proud with the ejection port cut through the
    # right one (the bolt carrier and the brass deflector behind it, the dust cover hanging open under it) and the charging
    # slot through the left one; the roll marks.
    section_loft(m, [(-0.228, -0.0110, A_TOP, 0.0190, 0.0030, 0.0020), (0.022, -0.0110, A_TOP, 0.0190, 0.0030, 0.0020)], "anodized", n=3,
                 tags={"machined": True})
    px0, px1, py0, py1 = -0.140, -0.062, -0.0060, 0.0170
    sx_, sy_ = (-0.214, 0.010), (-0.0085, 0.0270)
    for xa, xb, ya, yb in ((sx_[0], sx_[1], sy_[0], py0), (sx_[0], sx_[1], py1, sy_[1]), (sx_[0], px0, py0, py1), (px1, sx_[1], py0, py1)):
        box(m, xa, xb, ya, yb, 0.0182, 0.0198, "anodized", bevel=0.0)
    box(m, px0, px1, py0, py1, 0.0182, 0.0187, "dark", bevel=0.0)
    box(m, px0, px0 + 0.034, -0.0035, 0.0145, 0.0178, 0.0192, "steel", bevel=0.0008, tags={"machined": True})
    box(m, px0 + 0.006, px0 + 0.028, 0.0035, 0.0075, 0.0190, 0.01945, "dark", bevel=0.0)
    lathe(m, (px0 - 0.010, 0.0085, 0.0198), (0, 0, 1), [(0, 0.0), (0, 0.0062), (0.0018, 0.0058), (0.0030, 0.0040), (0.0034, 0.0)], "anodized", 20)
    hinge_y = py0 - 0.0010
    c30, s30 = math.cos(math.radians(30)), math.sin(math.radians(30))
    prism(m, [(px0 + 0.002, -0.020), (px1 - 0.002, -0.020), (px1 - 0.002, 0.0), (px0 + 0.002, 0.0)], 0.0, 0.0010, "anodized",
          frame=((0, hinge_y, 0.0199), (1, 0, 0), (0, c30, -s30), (0, s30, c30)), tags={}, bevel=0.0003)
    rod(m, (px0, hinge_y, 0.0200), (px1, hinge_y, 0.0200), 0.0010, "steel", 8)
    lx0, lx1, ly0, ly1 = -0.060, 0.010, 0.0050, 0.0110
    for xa, xb, ya, yb in ((sx_[0], sx_[1], sy_[0], ly0), (sx_[0], sx_[1], ly1, sy_[1]), (sx_[0], lx0, ly0, ly1), (lx1, sx_[1], ly0, ly1)):
        box(m, xa, xb, ya, yb, -0.0198, -0.0182, "anodized", bevel=0.0,
            face_tags={"-z": {"stencil": [{"text": "W12", "at": (-0.165, -0.0035, -0.0198), "h": 0.0060, "colour": "light"},
                                          {"text": "12 GA 3 IN", "at": (-0.100, -0.0035, -0.0198), "h": 0.0040, "colour": "light"}]}}
            if (ya, yb) == (sy_[0], ly0) else {})
    box(m, lx0, lx1, ly0, ly1, -0.0187, -0.0182, "dark", bevel=0.0)
    lathe(m, (0.004, 0.008, -0.0185), (0, 0, -1), [(0, 0.0), (0, 0.0028), (0.016, 0.0028), (0.016, 0.0062), (0.0175, 0.0066), (0.024, 0.0066),
                                                   (0.026, 0.0054), (0.026, 0.0)], ["steel", "steel", "polymer", "polymer", "polymer", "polymer", "polymer"],
          18, seg_tags={4: {"ribs_v": True}})
    # --- the lower receiver: the magazine well flared at its mouth, the trigger housing behind; takedown pins, the
    # selector over the grip on the left, the bolt catch, the paddle release behind the magazine.
    section_loft(m, [(-0.212, -0.0460, -0.0105, 0.0172, 0.0015, 0.0035), (-0.002, -0.0460, -0.0105, 0.0172, 0.0015, 0.0035)], "anodized", n=3,
                 tags={"machined": True})
    well = [(MAG_TOP[0] - 0.007, -0.0500, -0.0470, 0.0204, 0.0015, 0.0020), (MAG_TOP[1] + 0.007, -0.0500, -0.0470, 0.0204, 0.0015, 0.0020)]
    section_loft(m, [(MAG_TOP[0] - 0.007, -0.0440, -0.0400, 0.0180, 0.001, 0.001)] + well + [(MAG_TOP[1] + 0.007, -0.0440, -0.0400, 0.0180, 0.001, 0.001)],
                 "anodized", n=3)
    paddle = [(0.0, 0.0), (0.0070, 0.0), (0.0075, -0.0120), (0.0040, -0.0185), (-0.0010, -0.0190), (-0.0005, -0.0060)]
    prism(m, paddle, -0.0068, 0.0068, "steel", frame=((MAG_TOP[0] - 0.0135, -0.0465, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)),
          tags={"serrate": True}, bevel=0.0007)
    for x in (-0.200, -0.120, -0.012):
        for s in (-1, 1):
            lathe(m, (x, -0.0300, s * 0.0172), (0, 0, s), [(0, 0.0), (0, 0.0034), (0.0006, 0.0034), (0.0012, 0.0028), (0.0012, 0.0)], "steel", 16)
    sel = [(0.0, -0.0040), (0.0040, -0.0045), (0.0185, -0.0020), (0.0200, 0.0005), (0.0185, 0.0025), (0.0040, 0.0045), (0.0, 0.0040)]
    lathe(m, (-0.178, -0.020, -0.0172), (0, 0, -1), [(0, 0.0), (0, 0.0060), (0.0012, 0.0060), (0.0012, 0.0), ], "steel", 18)
    prism(m, sel, -0.0196, -0.0184, "steel", frame=((-0.178, -0.020, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)), tags={"serrate": True}, bevel=0.0004)
    catch = [(0.0, 0.0), (0.016, 0.0), (0.018, 0.0040), (0.012, 0.0060), (0.0, 0.0050)]
    prism(m, catch, -0.0190, -0.0175, "steel", frame=((-0.080, -0.0330, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)), tags={"serrate": True}, bevel=0.0004)
    # --- the handguard: a square tube, its corners chamfered, vented down its sides; QD sockets near its front; rails on
    # its sides and underneath near the front; the full-length top rail on the receiver and the handguard.
    section_loft(m, [(hx0, hb, ht, hw, 0.0045, 0.0050), (hx0 + 0.002, hb - 0.0006, ht, hw + 0.0006, 0.0045, 0.0050),
                     (hx1 - 0.002, hb - 0.0006, ht, hw + 0.0006, 0.0045, 0.0050), (hx1, hb, ht, hw, 0.0045, 0.0050)], "anodized",
                 tags={"hgvents": (hx0 + 0.018, 0.026, 10, (-0.0275, 0.0165), 0.0080, 0.0034), "machined": True}, n=4)
    polygon(m, [np.array([hx1 + 0.0002, math.sin(t) * 0.0168, math.cos(t) * 0.0168]) for t in np.linspace(0, 2 * np.pi, 25)[:-1]], "dark", (1, 0, 0), "cap")
    for s in (-1, 1):
        lathe(m, (hx0 + 0.030, -0.0080, s * (hw + 0.0006)), (0, 0, s), [(0, 0.0), (0, 0.0075), (0.0014, 0.0075), (0.0018, 0.0065),
                                                                         (0.0018, 0.0035), (0.0008, 0.0035), (0.0008, 0.0)],
              ["anodized", "anodized", "anodized", "anodized", "dark", "dark"], 22)
    rail(m, -0.228, hx1, A_TOP)
    rx0, rx1 = 0.150, 0.292
    ym = (hb + ht) / 2 - 0.006
    for s in (-1, 1):
        rail(m, rx0, rx1, 0, frame=((0, ym, s * (hw + 0.0006)), (1, 0, 0), (0, 0, s), (0, 1, 0)))
    rail(m, rx0, rx1, 0, frame=((0, hb - 0.0006, 0), (1, 0, 0), (0, -1, 0), (0, 0, 1)))
    # --- the folding sights, raised: each clamps across the rail with a screw, its leaf hinged on a pin; the rear with
    # its protected aperture, the front with its post between two ears.
    rt = A_TOP + A_RAIL_H
    rear = [(-0.2040, rt + 0.0055), (-0.1920, rt + 0.0055), (-0.1925, A_SL + 0.0030), (-0.1950, A_SL + 0.0075), (-0.2005, A_SL + 0.0082),
            (-0.2035, A_SL + 0.0060)]
    front = [(0.2640, rt + 0.0055), (0.2820, rt + 0.0055), (0.2790, A_SL + 0.0010), (0.2760, A_SL + 0.0042), (0.2700, A_SL + 0.0042),
             (0.2660, A_SL + 0.0010)]
    for x0, x1, leaf in ((-0.214, -0.186, rear), (0.258, 0.288, front)):
        box(m, x0, x1, rt, rt + 0.0060, -0.0118, 0.0118, "anodized", bevel=0.0014, tags={"machined": True})
        lathe(m, ((x0 + x1) / 2, rt + 0.0030, 0.0118), (0, 0, 1), [(0, 0.0), (0, 0.0030), (0.0016, 0.0030), (0.0016, 0.0)], "steel", 12,
              cap_tags={"hexsocket": True})
        rod(m, (leaf[0][0] + 0.002, rt + 0.0060, -0.0118), (leaf[0][0] + 0.002, rt + 0.0060, 0.0118), 0.0012, "steel", 10)
        for s in (-1, 1):
            zs = sorted((s * (0.0085 if leaf is rear else 0.0072), s * (0.0112 if leaf is rear else 0.0102)))
            prism(m, leaf, zs[0], zs[1], "anodized", tags={}, bevel=0.0006)
    prism(m, [(-0.2030, rt + 0.0055), (-0.1940, rt + 0.0055), (-0.1955, A_SL - 0.0040), (-0.2015, A_SL - 0.0040)], -0.0086, 0.0086, "anodized",
          tags={}, bevel=0.0005)
    lathe(m, (-0.2005, A_SL, 0), (1, 0, 0), [(0.0, 0.0012), (0.0, 0.0050), (0.0050, 0.0050), (0.0050, 0.0012), (0.0, 0.0012)], "anodized", 20,
          caps=False)
    prism(m, [(0.2665, rt + 0.0055), (0.2795, rt + 0.0055), (0.2780, rt + 0.0110), (0.2680, rt + 0.0110)], -0.0073, 0.0073, "anodized",
          tags={}, bevel=0.0005)
    taper(m, "y", rt + 0.0100, A_SL, (0.270, 0.2765, -0.0022, 0.0022), (0.2715, 0.2750, -0.0011, 0.0011), "steel", bevel=0.0003)
    # --- the trigger, its wide guard, the pistol grip and its storage cap.
    strap(m, [(-0.116, -0.0460), (-0.117, -0.058), (-0.124, -0.0668), (-0.136, -0.0710), (-0.158, -0.0716), (-0.170, -0.0684),
              (-0.176, -0.0600)], 0.0064, 0.0022, "anodized", r=0.0016)
    x0 = -0.142
    tr = [(x0, -0.046), (x0 + 0.0020, -0.0535), (x0 + 0.0014, -0.0605), (x0 + 0.0010, -0.0650), (x0 - 0.0035, -0.0660),
          (x0 - 0.0040, -0.0620), (x0 - 0.0040, -0.0565), (x0 - 0.0040, -0.0505), (x0 - 0.0050, -0.046)]
    prism(m, tr, -0.0030, 0.0030, "steel", tags={"serrate": True}, bevel=0.0006)
    lean = math.radians(20)
    gax = np.array([-math.sin(lean), -math.cos(lean), 0.0])
    gfw = np.array([math.cos(lean), -math.sin(lean), 0.0])
    top_c = np.array([-0.194, -0.0435, 0.0])
    grings = []
    for k in range(10):
        t = k / 9
        c = top_c + gax * (0.100 * t)
        front = 0.0170 + 0.0014 * math.sin(math.pi * t * 3.0) * (t < 0.67)
        back = 0.0215 + 0.0045 * math.sin(math.pi * min(t * 1.15, 1.0))
        half = 0.0148 + 0.0016 * math.sin(math.pi * t)
        grings.append(rrect_ring(c, gfw, (0, 0, 1), -back, front, half, 0.008, 0.011, n=6))
    loft(m, grings, "poly_grey", tags={"role": "grip", "stipple": True}, edge_axes=(gfw, (0, 0, 1)), caps=(True, False))
    bc = top_c + gax * 0.100
    loft(m, [grings[-1], grings[-1] + gax * 0.0005, (grings[-1] - bc) * 0.97 + bc + gax * 0.0040, (grings[-1] - bc) * 0.8 + bc + gax * 0.0055],
         "polymer", caps=(False, True))
    # --- the stock: fixed, straight back in line with the bore, the comb rising into a cheek rest, a slim waist, the
    # toe line down to a ribbed rubber pad; the end plate where it meets the receiver, QD sling cups and a sling slot.
    sx0, sx1 = -0.226, -0.466
    st = []
    for k in range(20):
        t = k / 19
        x = sx0 + (sx1 - sx0) * t
        top = 0.0255 + 0.0130 * (0.5 - 0.5 * math.cos(math.pi * min(max((t - 0.22) / 0.3, 0.0), 1.0))) - 0.002 * max(0.0, (t - 0.92) / 0.08)
        waist = 0.010 * math.exp(-((t - 0.35) / 0.14) ** 2)
        bot = -0.042 - 0.066 * t + waist
        hw = 0.0172 + 0.0040 * min(t * 2, 1.0) - 0.0020 * math.exp(-((t - 0.35) / 0.18) ** 2)
        st.append((x, bot, top, hw, 0.0070 + 0.003 * t, 0.0060 + 0.003 * t))
    section_loft(m, st, "poly_grey", caps=(True, False), n=6)
    box(m, -0.236, -0.224, -0.0400, 0.0260, -0.0200, 0.0200, "anodized", bevel=0.0018, tags={"machined": True})
    xb, bot, top, w, rh, rl = st[-1]
    end = rrect_ring((sx1, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, w, rh, rl, n=6)
    pad = [rrect_ring((sx1 - d, 0, 0), (0, 1, 0), (0, 0, 1), bot - 0.0010 + g, top + 0.0008 - g, w + 0.0010 - g, rh, rl, n=6)
           for d, g in ((0.0, 0.0), (0.0006, 0.0), (0.0215, 0.0), (0.0245, 0.0020))]
    loft(m, [end] + pad, "rubber", tags={"padribs": (sx1 - 0.003, sx1 - 0.020, 0.0032)}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(False, True))
    for s in (-1, 1):
        for x, y in ((-0.246, 0.006), (-0.440, 0.004)):
            t = (x - sx0) / (sx1 - sx0)
            w_ = 0.0172 + 0.0040 * min(t * 2, 1.0) - 0.0020 * math.exp(-((t - 0.35) / 0.18) ** 2)
            lathe(m, (x, y, s * (w_ - 0.0002)), (0, 0, s), [(0, 0.0), (0, 0.0075), (0.0012, 0.0075), (0.0016, 0.0066), (0.0016, 0.0036),
                                                            (0.0006, 0.0036), (0.0006, 0.0)],
                  ["poly_grey", "steel", "steel", "steel", "dark", "dark"], 22)
    box(m, -0.420, -0.395, -0.0905, -0.0860, -0.0215, 0.0215, "dark", bevel=0.0)
    # --- the magazine: a part of its own, raked a little forward, ribbed sides with witness holes, a gripped base plate,
    # steel feed lips, a steel lug at its front top.
    first = len(m.charts)
    bx, fx, y0 = MAG_TOP
    y1 = -0.152
    cs = []
    for i in range(8):
        top = bool(i & 2)
        x = (fx if i & 1 else bx) + (0.0 if top else MAG_RAKE)
        y = y0 + 0.004 if top else y1
        z = (0.0210 if i & 4 else -0.0210)
        cs.append((x, y, z))
    hexa(m, cs, "polymer", bevel=0.0035, face_tags={"-z": {"stencil": [{"text": "8", "at": (-0.052, -0.125, -0.021), "h": 0.008, "colour": "light"}]}})
    base = [(bx + MAG_RAKE - 0.004, y1 - 0.0085), (fx + MAG_RAKE + 0.006, y1 - 0.0085), (fx + MAG_RAKE + 0.006, y1 - 0.0030),
            (fx + MAG_RAKE + 0.002, y1 + 0.0015), (bx + MAG_RAKE - 0.004, y1 + 0.0015)]
    prism(m, base, -0.0232, 0.0232, "polymer", tags={"serrate": True}, bevel=0.0015)
    for s in (-1, 1):
        for yy in (-0.062, -0.084, -0.106):
            sh = (yy - y0) / (y1 - y0) * MAG_RAKE
            zs = sorted((s * 0.0205, s * 0.0221))
            box(m, bx + 0.010 + sh, fx - 0.010 + sh, yy - 0.0022, yy + 0.0022, zs[0], zs[1], "polymer", bevel=0.0008)
        for k, yy in enumerate((-0.073, -0.095, -0.117, -0.139)):
            sh = (yy - y0) / (y1 - y0) * MAG_RAKE
            lathe(m, (bx + 0.012 + sh, yy, s * 0.0208), (0, 0, s), [(0, 0.0028), (0.0006, 0.0028), (0.0006, 0.0), ], ["polymer", "dark"], 14,
                  caps=False)
    box(m, bx + 0.010, fx - 0.010, y0 + 0.003, y0 + 0.0065, -0.0130, 0.0130, "steel", bevel=0.0010)
    box(m, fx - 0.001, fx + 0.0055, y0 - 0.008, y0 + 0.002, -0.0085, 0.0085, "steel", bevel=0.0009)
    tag_part(m, first, "magazine")
    return m


# MARK: the shell

SHELL_LEN = 0.0700


def shotgun_shell():
    m = L.Mesh()
    seam = -math.pi / 2
    r, rim = SHELL_R - 0.0003, 0.0112
    # Along +X from the head: the rim, the brass head, the hull, its rolled shoulder, the crimp folded in to a shallow star.
    prof = [(0.0, 0.0), (0.0, rim - 0.0006), (0.0004, rim), (0.0014, rim), (0.0018, r + 0.0001), (0.0150, r + 0.0001), (0.0152, r),
            (SHELL_LEN - 0.0022, r), (SHELL_LEN - 0.0004, r - 0.0012), (SHELL_LEN, r - 0.0030), (SHELL_LEN - 0.0024, 0.0)]
    mats = ["brass"] * 6 + ["hull_red", "hull_red", "hull_red", "hull_red"]
    lathe(m, (0, 0, 0), (1, 0, 0), prof, mats, 32, caps=False, phase=seam,
          seg_tags={6: {"fineribs": True, "stencil": [{"text": "12 GA", "theta": 0.0, "t": 0.042, "h": 0.0042, "colour": "dark"}]},
                    9: {"crimp": True}, 4: {"headring": True}})
    polygon(m, [np.array([-0.0002, math.sin(t) * 0.0031, math.cos(t) * 0.0031]) for t in np.linspace(0, 2 * np.pi, 17)[:-1]], "copper", (-1, 0, 0), "cap")
    return m


# MARK: painting

def finish(mesh, maps, col, rough, metal, seed):
    """What these models add to the framework's paint: checkering, the shell's ribs and crimp, the forend's grooves,
    the handguard's vents, knurling."""
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    rows, cols_ = np.nonzero(covered)
    C = cid[covered]
    P = pos[covered].astype(np.float64)
    N = nrm[covered].astype(np.float64)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    c3 = col[rows, cols_].astype(np.float64)
    r1 = rough[rows, cols_].astype(np.float64)
    m1 = metal[rows, cols_].astype(np.float64)
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(mesh.charts)))])
    fbm = L.fbm
    for k, ch in enumerate(mesh.charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        p, n = P[idx], N[idx]
        if "checker" in ch.tags:
            # Fine diamond checkering in a panel on each side, a border line round it.
            x0, x1, y0, y1 = ch.tags["checker"]
            side = np.abs(n[:, 2]) > 0.55
            inside = side & (p[:, 0] > x0) & (p[:, 0] < x1) & (p[:, 1] > y0) & (p[:, 1] < y1)
            d1 = np.mod((p[:, 0] * 0.8 + p[:, 1] * 0.6) / 0.0011, 1.0)
            d2 = np.mod((p[:, 0] * 0.8 - p[:, 1] * 0.6) / 0.0011, 1.0)
            lines = (d1 < 0.3) | (d2 < 0.3)
            c3[idx[inside & lines]] *= 0.5
            c3[idx[inside & ~lines]] *= 1.08
            r1[idx[inside]] = 0.7
            border = side & ~inside & (p[:, 0] > x0 - 0.0012) & (p[:, 0] < x1 + 0.0012) & (p[:, 1] > y0 - 0.0012) & (p[:, 1] < y1 + 0.0012)
            c3[idx[border]] *= 0.55
        if ch.tags.get("checker_spur"):
            sp = (p[:, 0] < -0.066) & (n[:, 1] > 0.3)
            g = (np.mod((p[:, 0] - p[:, 1]) / 0.0009, 1.0) < 0.35) | (np.mod((p[:, 0] + p[:, 1]) / 0.0009, 1.0) < 0.35)
            c3[idx[sp & g]] *= 0.45
        if ch.tags.get("fineribs") and ch.band is not None:
            rel = p - ch.band["p0"]
            ang = np.arctan2(rel @ ch.band["b"], rel @ ch.band["a"])
            g = np.mod(ang / (2 * np.pi / 64), 1.0) < 0.3
            c3[idx[g]] *= 0.72
            r1[idx[g]] = np.clip(r1[idx[g]] + 0.12, 0, 1)
        if ch.tags.get("crimp") and ch.band is not None:
            rel = p - ch.band["p0"]
            ang = np.arctan2(rel @ ch.band["b"], rel @ ch.band["a"])
            rad = np.hypot(rel @ ch.band["a"], rel @ ch.band["b"])
            fold = np.abs(np.mod(ang / (2 * np.pi / 6) + 0.5, 1.0) - 0.5) * (2 * np.pi / 6) * rad
            g = fold < 0.00045 + 0.00004 / np.maximum(rad, 1e-4) * 0.0
            c3[idx] *= (0.82 + 0.25 * np.clip(rad / 0.009, 0, 1))[:, None]
            c3[idx[g]] *= 0.45
            hole = rad < 0.0012
            c3[idx[hole]] *= 0.4
        if ch.tags.get("headring"):
            c3[idx] *= 0.8
        if "grooves" in ch.tags:
            x0, x1, period, duty = ch.tags["grooves"]
            g = (p[:, 0] > x0) & (p[:, 0] < x1) & (np.mod((p[:, 0] - x0) / period, 1.0) < duty)
            c3[idx[g]] *= 0.45
            r1[idx[g]] = 0.92
            lip = (p[:, 0] > x0) & (p[:, 0] < x1) & (np.abs(np.mod((p[:, 0] - x0) / period, 1.0) - duty - 0.04) < 0.04)
            c3[idx[lip]] *= 1.3
        if "hgvents" in ch.tags:
            # Rows of long rounded slots down each side of the handguard.
            xs0, step, count, ycs, half, rad = ch.tags["hgvents"]
            side = np.abs(n[:, 2]) > 0.7
            xc = np.clip(np.round((p[:, 0] - xs0) / step), 0, count - 1) * step + xs0
            dx = np.abs(p[:, 0] - xc) - half
            hole = np.zeros(len(idx), bool)
            lip = np.zeros(len(idx), bool)
            for yc in ycs:
                d = np.hypot(np.maximum(dx, 0), p[:, 1] - yc)
                hole |= side & (d < rad)
                lip |= side & (d >= rad) & (d < rad + 0.0011)
            c3[idx[hole]] = lin(7, 7, 7)
            r1[idx[hole]], m1[idx[hole]] = 0.95, 0.0
            c3[idx[lip & ~hole]] = c3[idx[lip & ~hole]] * 0.6 + L.BRIGHT_ALU * 0.25
        if ch.tags.get("knurl") and ch.band is not None:
            rel = p - ch.band["p0"]
            t = rel @ ch.band["ax"]
            ang = np.arctan2(rel @ ch.band["b"], rel @ ch.band["a"]) * ch.band["r"]
            g = (np.mod((t + ang) / 0.0011, 1.0) < 0.3) | (np.mod((t - ang) / 0.0011, 1.0) < 0.3)
            c3[idx[g]] *= 0.45
        if ch.mat == "casehard":
            # Colour case-hardening: a grey steel ground with small, swirled, iridescent patches (straw, brown, purple,
            # blue, pale blue) where the bone charcoal touched it; the patches finer and closer at the edges.
            edge = ch.kind in ("edge", "corner")
            warp = np.stack([fbm(p, 260.0, 2, seed + 82), fbm(p + 0.37, 260.0, 2, seed + 83), fbm(p + 0.71, 260.0, 2, seed + 84)], 1)
            pw = p + warp * 0.0022
            f = 600.0 if edge else 330.0
            patch = fbm(pw, f, 3, seed + 80)
            mask = np.clip((patch + (0.2 if edge else 0.0)) / 0.5, 0, 1) ** 1.2 * 0.62
            t = np.mod(fbm(pw, f * 1.6, 2, seed + 81) * 0.9 + 0.5, 1.0) * 5.0
            ramp = np.array([lin(170, 142, 88), lin(132, 88, 62), lin(98, 66, 108), lin(58, 74, 132), lin(112, 126, 146), lin(170, 142, 88)])
            i0 = np.floor(t).astype(int)
            fr = (t - i0)[:, None]
            film = (ramp[i0] * (1 - fr) + ramp[i0 + 1] * fr) * 0.75 + lin(90, 90, 94) * 0.25
            grey = lin(78, 79, 83)[None, :] * (0.92 + 0.08 * (fbm(p, 70.0, 2, seed + 85) * 0.5 + 0.5))[:, None]
            c3[idx] = grey * (1 - mask[:, None]) + film * mask[:, None]
            r1[idx] = 0.30 + 0.05 * (patch * 0.5 + 0.5)
            m1[idx] = 0.85
            if edge:
                c3[idx] = c3[idx] * 0.7 + lin(140, 140, 138) * 0.3
        if "scroll" in ch.tags:
            # Scroll engraving in a bordered panel: a thin vine waving along it, curling into a spiral at each crest,
            # two leaves off each spiral; cut lines a quarter of a millimetre wide.
            x0, x1, y0, y1 = ch.tags["scroll"]
            side = np.abs(n[:, 2]) > 0.55
            x, y = p[:, 0], p[:, 1]
            ink = np.zeros(len(p))
            line = lambda d: np.clip(1.0 - np.abs(d) / 0.00022, 0, 1)
            for off in (0.0006, 0.0013):
                dd = np.minimum(np.minimum(x - (x0 + off), (x1 - off) - x), np.minimum(y - (y0 + off), (y1 - off) - y))
                ink = np.maximum(ink, line(dd) * (dd > -0.0003))
            inside = (x > x0 + 0.0022) & (x < x1 - 0.0022) & (y > y0 + 0.0022) & (y < y1 - 0.0022)
            ym, hh = (y0 + y1) / 2, (y1 - y0) / 2 - 0.0022
            R = min(0.0034, hh * 0.42)
            A = max(hh - 2 * R - 0.0004, 0.0)
            lam = max(min(0.015, (x1 - x0 - 0.0044) / 1.5), 4.4 * R)
            ph = 2 * np.pi * (x - x0 - 0.0022) / lam
            vy = ym + A * np.sin(ph)
            slope = A * 2 * np.pi / lam * np.cos(ph)
            ink = np.maximum(ink, line((y - vy) / np.sqrt(1 + slope ** 2)) * inside)
            nk = int((x1 - x0) / (lam / 2)) + 1
            for k in range(nk):
                xk = x0 + 0.0022 + lam * (0.25 + 0.5 * k)
                sg = 1.0 if k % 2 == 0 else -1.0
                cx, cy = xk, ym + sg * (A + R)
                if cx + R > x1 - 0.0022:
                    break
                du, dv = x - cx, y - cy
                rad = np.hypot(du, dv)
                th = np.mod(np.arctan2(dv, du) * sg + 0.5 * np.pi, 2 * np.pi)
                pitch = R / 2.6
                u = rad / pitch - th / (2 * np.pi)
                ds = (u - np.round(u)) * pitch
                ink = np.maximum(ink, line(ds) * (rad < R) * (rad > 0.0004) * inside)
                for la in (0.35, -0.55):
                    ang = (np.pi / 2 if sg > 0 else -np.pi / 2) + la * sg
                    ax_, ay_ = math.cos(ang + 0.6), math.sin(ang + 0.6)
                    bx_, by_ = cx + (R + 0.0003) * math.cos(ang), cy + (R + 0.0003) * math.sin(ang) * 0.6
                    lu = (x - bx_) * ax_ + (y - by_) * ay_
                    lv = -(x - bx_) * ay_ + (y - by_) * ax_
                    ln = 0.0042
                    w = 0.0011 * np.sin(np.pi * np.clip(lu / ln, 0, 1))
                    leaf = (lu > 0) & (lu < ln)
                    ink = np.maximum(ink, line(np.abs(lv) - w) * leaf * inside)
                    ink = np.maximum(ink, line(lv) * 0.6 * leaf * (lu < ln * 0.8) * inside)
            ink *= side
            c3[idx] *= (1 - 0.75 * ink)[:, None]
            r1[idx] = np.clip(r1[idx] + 0.25 * ink, 0, 1)
        if ch.tags.get("matte"):
            g = np.mod(p[:, 0] / 0.0008, 1.0) < 0.45
            c3[idx[g]] *= 0.6
            r1[idx] = 0.7
        if ch.tags.get("serrate"):
            g = np.mod(p[:, 1] / 0.0009, 1.0) < 0.4
            c3[idx[g]] *= 0.55
        if ch.tags.get("checker_lever"):
            g = (np.mod((p[:, 0] + p[:, 2]) / 0.0008, 1.0) < 0.35) | (np.mod((p[:, 0] - p[:, 2]) / 0.0008, 1.0) < 0.35)
            c3[idx[g]] *= 0.5
        if ch.tags.get("screwslot") and ch.kind == "cap":
            c0 = p.mean(0)
            rel = p - c0
            nn = n[0]
            a = unit(np.cross(nn, (0.3, 0.9, 0.2)))
            g = np.abs(rel @ a) < 0.00028
            c3[idx[g]] *= 0.25
        if ch.tags.get("hexsocket") and ch.kind == "cap":
            c0 = p.mean(0)
            rel = p - c0
            nn = n[0]
            a = unit(np.cross(nn, (0.3, 0.9, 0.2)))
            b = np.cross(nn, a)
            ang = np.arctan2(rel @ b, rel @ a)
            rad = np.hypot(rel @ a, rel @ b)
            hexr = np.cos(np.pi / 6) / np.cos(np.mod(ang, np.pi / 3) - np.pi / 6)
            g = rad < hexr * np.max(rad) * 0.45
            c3[idx[g]] = lin(10, 10, 10)
        if ch.tags.get("polish"):
            # A barrel's long polish lines.
            st = L.vnoise(np.stack([p[:, 0] * 30.0, p[:, 1] * 4000.0, p[:, 2] * 4000.0], 1), 1.0, seed + 95)
            c3[idx] *= (0.94 + 0.12 * st)[:, None]
        if ch.mat in ("anodized", "parkerized") or ch.tags.get("machined"):
            # Machining marks: fine streaks along the length.
            st = L.vnoise(np.stack([p[:, 0] * 60.0, p[:, 1] * 5000.0, p[:, 2] * 5000.0], 1), 1.0, seed + 96)
            c3[idx] *= (0.95 + 0.1 * st)[:, None]
            r1[idx] = np.clip(r1[idx] + 0.06 * (st - 0.5), 0.05, 1)
        if ch.tags.get("padribs"):
            x0, x1, period = ch.tags["padribs"]
            g = (p[:, 0] < x0) & (p[:, 0] > x1) & (np.mod(p[:, 0] / period, 1.0) < 0.4)
            c3[idx[g]] *= 0.5
            r1[idx[g]] = 0.95
        if ch.mat == "blued":
            # Bluing worn through to bright steel at the edges, a faint plum cast in the blue.
            bare = m1[idx] > 0.9
            c3[idx[bare]] = L.MATS["blued"][0] * 0.88 + lin(118, 120, 124) * 0.12
            r1[idx[bare]] = 0.3
            c3[idx[~bare]] *= np.array([1.0, 0.98, 1.06])
    col = col.copy()
    rough = rough.copy()
    metal = metal.copy()
    col[rows, cols_] = c3
    rough[rows, cols_] = np.clip(r1, 0.03, 1)
    metal[rows, cols_] = np.clip(m1, 0, 1)
    return col, rough, metal


def _paint_without_scratches():
    """The framework's paint with its long scratch strokes left out (they read as chalk at gun scale); `scratches`
    below draws fine short ones instead. Made from the framework's own source, so the rest stays exactly as it is."""
    import inspect
    src = inspect.getsource(L.paint)
    old = 'if ch.mat in PAINTED + ("anodized",) and ch.kind in ("face", "band") and min(size_u, size_v) > 0.012:'
    assert old in src, "build_launchers.paint changed: update _paint_without_scratches"
    src = src.replace(old, "if False:").replace("def paint(", "def paint_quiet(", 1)
    ns = {}
    exec(compile(src, L.__file__, "exec"), L.__dict__, ns)
    return ns["paint_quiet"]


paint_quiet = _paint_without_scratches()
SCRATCH_MATS = ("blued", "casehard", "barrel", "anodized", "parkerized", "steel", "magsteel", "anodblack")


def scratches(mesh, maps, col, rough, ao, seed, amount=1.0):
    """Fine scratches on bare and finished metal: a quarter of a millimetre wide, 2 to 7 mm long, few, only on edges
    and on high spots (where nothing shades them); a little brighter and smoother than the metal round them."""
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    rows, cols_ = np.nonzero(covered)
    C = cid[covered]
    P = pos[covered].astype(np.float64)
    N = nrm[covered].astype(np.float64)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    A = ao[rows, cols_]
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(mesh.charts)))])
    rng = np.random.default_rng(seed + 500)
    ink_all = np.zeros(len(C))
    for k, ch in enumerate(mesh.charts):
        if ch.mat not in SCRATCH_MATS:
            continue
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) < 40:
            continue
        edge = ch.kind in ("edge", "corner")
        cand = idx if edge else idx[A[idx] > 0.9]
        if len(cand) == 0:
            continue
        count = rng.poisson(len(cand) * amount * (1 / 2500 if edge else 1 / 14000))
        for _ in range(count):
            q = cand[rng.integers(len(cand))]
            a, nn = P[q], N[q]
            d = unit(np.cross(nn, rng.normal(size=3)))
            ln = rng.uniform(0.002, 0.007)
            near = idx[np.sum((P[idx] - a - d * ln / 2) ** 2, axis=1) < (ln / 2 + 0.0005) ** 2]
            rel = P[near] - a
            t = np.clip(rel @ d, 0, ln)
            dist = np.linalg.norm(rel - t[:, None] * d, axis=1)
            fade = np.clip(np.sin(np.pi * t / ln), 0, 1) ** 0.5
            ink_all[near] = np.maximum(ink_all[near], np.clip(1 - dist / 0.00014, 0, 1) * fade * rng.uniform(0.5, 1.0))
    hit = ink_all > 0
    r_, c_ = rows[hit], cols_[hit]
    ink = ink_all[hit][:, None]
    base = col[r_, c_]
    col[r_, c_] = base * (1 + 0.45 * ink) + 0.012 * ink
    rough[r_, c_] = np.clip(rough[r_, c_] - 0.1 * ink[:, 0], 0.05, 1)
    return col, rough


def write(name, mesh, size, seed, parts=(), wear_amount=1.0, generator="build_shotguns.py"):
    """As `build_fifty.write`, each of `parts` (charts tagged so) a material of its own, `<name>_<part>`."""
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = L.layout(mesh, size)
    maps = L.raster_uv(mesh, size)
    col, rough, metal, ao, covered = paint_quiet(mesh, size, dens, maps, seed, wear_amount)
    col, rough, metal, ao = F.finish(mesh, size, dens, maps, col, rough, metal, ao, seed)
    col, rough, metal = finish(mesh, maps, col, rough, metal, seed)
    col, rough = scratches(mesh, maps, col, rough, ao, seed)
    col, rough, metal, ao = L.dilate([col, rough, metal, ao], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)

    groups = [[k for k, ch in enumerate(mesh.charts) if ch.tags.get("part") not in parts]]
    names = [name]
    for pt in parts:
        groups.append([k for k, ch in enumerate(mesh.charts) if ch.tags.get("part") == pt])
        names.append(name + "_" + pt)
    keep = [i for i, g in enumerate(groups) if g]
    groups, names = [groups[i] for i in keep], [names[i] for i in keep]
    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idxs = [np.concatenate([mesh.charts[k].tris + offsets[k] for k in g]).astype(np.uint32).reshape(-1) for g in groups]
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + b"".join(i.tobytes() for i in idxs)
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes] + [i.nbytes for i in idxs]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream " + generator, "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3 + k, "material": k}
                                   for k in range(len(groups))]}],
        "materials": [{"name": mn, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                            "metallicFactor": 1.0, "roughnessFactor": 1.0}} for mn in names],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": name + "_albedo.jpg"}, {"uri": name + "_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
        ] + [{"bufferView": 3 + k, "componentType": 5125, "count": len(i), "type": "SCALAR"} for k, i in enumerate(idxs)],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(len(sizes))],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    shift = np.array([-(lo[0] + hi[0]) * half, -lo[1], -(lo[2] + hi[2]) * half], np.float32)
    print("%-20s %6d triangles, %4.0f x %4.0f x %4.0f mm, %d px atlas at %.0f texels/m; materials %s" %
          (name, sum(len(i) for i in idxs) // 3, *((hi - lo) * 1000), size, dens, ", ".join(names)), flush=True)
    return {"shift": shift.astype(np.float64), "lo": lo, "hi": hi}


# MARK: measuring

fmt = F.fmt


def frame_of(mesh, out, lean=None):
    s = out["shift"]
    g = F.chart_points(mesh, lambda ch: ch.tags.get("role") == "grip")
    grip = (g.min(0) + g.max(0)) / 2
    grip[2] = 0.0
    grip_ms = grip + s
    return grip_ms, (lambda q: np.asarray(q, dtype=np.float64) + s - grip_ms)


def rot_z(v, deg):
    a = math.radians(deg)
    c, s_ = math.cos(a), math.sin(a)
    return np.array([c * v[0] - s_ * v[1], s_ * v[0] + c * v[1], v[2]])


def main():
    only = set(sys.argv[2:])
    if not only or "pistol_shotgun" in only:
        mesh = pistol_shotgun()
        out = write("pistol_shotgun", mesh, 2048, 71, parts=("barrels",))
        grip_ms, ws = frame_of(mesh, out)
        hinge = np.array([HINGE[0], HINGE[1], 0.0])
        print("    gripOffset  %s   (model space; the grip's middle; it curves down and back about 30 degrees)" % fmt(grip_ms))
        for s, side in ((-1, "left "), (1, "right")):
            print("    muzzle %s %s   chamber mouth %s (closed)" % (side, fmt(ws((BL, 0, s * BZ1))), fmt(ws((0, 0, s * BZ0)))))
        print("    muzzle mid  %s   bore (between the barrels) y %.4f" % (fmt(ws((BL, 0, 0))), ws((0, 0, 0))[1]))
        rr, bt = ws((0.0035, 0.0141, 0.0)), ws((BL - 0.0075, 0.0121 + 0.0038, 0.0))
        print("    rib rear    %s (top of the rib's back end, over the breech: the rear sighting point; closed)" % fmt(rr))
        print("    bead tip    %s (brass bead on the rib at the muzzle; closed); sight line climbs %.4f over the run" % (fmt(bt), bt[1] - rr[1]))
        print("    hinge pin   %s, axis (0, 0, 1); barrels tip DOWN (muzzles down) by rotating -%.0f degrees about +Z there" % (fmt(ws(hinge)), TIP))
        for s, side in ((-1, "left "), (1, "right")):
            mouth = hinge + rot_z(np.array([0.0, 0.0, s * BZ0]) - hinge, -TIP)
            d = rot_z(np.array([-1.0, 0.0, 0.0]), -TIP)
            print("    open %s mouth %s, a shell goes in along %s" % (side, fmt(ws(mouth)), fmt(-d)))
        # How far the shell's path clears the breech's top edge and the hammers' noses at that angle.
        mouth = hinge + rot_z(np.array([0.0, 0.0, 0.0]) - hinge, -TIP)
        d = rot_z(np.array([-1.0, 0.0, 0.0]), -TIP)
        low = mouth + rot_z(np.array([0.0, -SHELL_R, 0.0]), -TIP)
        for name_, q in (("breech top", (0.0, 0.0168)), ("hammer head", (-0.0030, 0.0264)), ("hammer spur", (-0.0735, 0.0372))):
            tt = (q[0] - low[0]) / d[0]
            print("    clearance over the %s at %.0f deg: %.1f mm" % (name_, TIP, (low[1] + d[1] * tt - q[1]) * 1000))
        print("    bounds      %s .. %s (model space)" % (fmt(out["lo"] + out["shift"]), fmt(out["hi"] + out["shift"])))
    if not only or "pump_shotgun" in only:
        mesh = pump_shotgun()
        out = write("pump_shotgun", mesh, 2048, 73, parts=("forend",), wear_amount=0.6)
        grip_ms, ws = frame_of(mesh, out)
        x0, x1, bot, top = FOREND
        print("    gripOffset  %s   (model space; the grip leans back 18 degrees)" % fmt(grip_ms))
        print("    muzzle      %s   bore y %.4f" % (fmt(ws((0.47, 0, 0))), ws((0, 0, 0))[1]))
        print("    off hand    %s (the forend's underside, middle, closed)" % fmt(ws(((x0 + x1) / 2, bot, 0))))
        print("    forend      travel along (-1, 0, 0) by %.3f m (back), then forward again" % PUMP_TRAVEL)
        print("    loading port %s (middle of the receiver's underside opening)" % fmt(ws((-0.045, -0.0405, 0))))
        print("    ejection port %s (right side)" % fmt(ws((-0.083, 0.0008, 0.0157))))
        print("    rail top    %s (middle of the top rail's top), rail x %.4f .. %.4f" % (fmt(ws(((P_RAIL[0] + P_RAIL[1]) / 2, P_RAIL[2] + 0.0085, 0))),
                                                                                    ws((P_RAIL[0], 0, 0))[0], ws((P_RAIL[1], 0, 0))[0]))
        print("    sights      rear aperture %s, front bead tip %s (level, %.4f over the bore)" %
              (fmt(ws((-0.1738, P_SL, 0))), fmt(ws((0.4565, P_SL, 0))), P_SL))
        print("    tube        magazine axis y %.4f; 6 shells" % ws((0, TUBE_Y, 0))[1])
        print("    bounds      %s .. %s (model space)" % (fmt(out["lo"] + out["shift"]), fmt(out["hi"] + out["shift"])))
    if not only or "auto_shotgun" in only:
        mesh = auto_shotgun()
        out = write("auto_shotgun", mesh, 2048, 79, parts=("magazine",), wear_amount=0.55)
        grip_ms, ws = frame_of(mesh, out)
        hx0, hx1, hb, ht, hw = HG
        bx, fx, y0 = MAG_TOP
        print("    gripOffset  %s   (model space; the grip leans back 20 degrees)" % fmt(grip_ms))
        print("    muzzle      %s   bore y %.4f" % (fmt(ws((0.432, 0, 0))), ws((0, 0, 0))[1]))
        print("    off hand    %s (under the bottom rail, 2/3 along the handguard)" % fmt(ws((0.215, hb - A_RAIL_H, 0))))
        mid = ((bx + fx) / 2 + MAG_RAKE / 2, (y0 - 0.152) / 2, 0)
        print("    magazine    middle %s, lug (pivot, front top) %s; rock it forward-down about the lug (+Z axis) to free it" %
              (fmt(ws(mid)), fmt(ws((fx + 0.003, y0 - 0.003, 0)))))
        print("    top rail    %s (top middle over the receiver); rail x %.4f .. %.4f" % (fmt(ws((-0.100, A_TOP + A_RAIL_H, 0))),
                                                                               ws((-0.228, 0, 0))[0], ws((hx1, 0, 0))[0]))
        ym = (hb + ht) / 2 - 0.006
        print("    side rails  left %s, right %s (the rails' faces near the handguard's front, normals -Z / +Z)" %
              (fmt(ws((0.262, ym, -(hw + A_RAIL_H)))), fmt(ws((0.262, ym, hw + A_RAIL_H)))))
        print("    bottom rail %s (its face near the front, normal -Y)" % fmt(ws((0.262, hb - A_RAIL_H, 0))))
        print("    sights      rear aperture %s, front post tip %s (level, %.4f over the bore)" %
              (fmt(ws((-0.198, A_SL, 0))), fmt(ws((0.273, A_SL, 0))), A_SL))
        print("    bounds      %s .. %s (model space)" % (fmt(out["lo"] + out["shift"]), fmt(out["hi"] + out["shift"])))
    if not only or "shotgun_shell" in only:
        mesh = shotgun_shell()
        out = write("shotgun_shell", mesh, 512, 83)
        s = out["shift"]
        print("    shell       model origin shift %s; length %.4f along +X, head (base) at model x %.4f, crimp end x %.4f" %
              (fmt(s), SHELL_LEN, s[0], s[0] + SHELL_LEN))


if __name__ == "__main__":
    main()
