#!/usr/bin/env python3
"""Makes what the first mech's upgrades put on it (Slipstream/Game/MechMarkLooks.swift): Assets/models/mech_mk_* and
Assets/models/mech_marks.json.

The plain soldier of the five, up-armoured in the field by a crew that loves it. Each upgrade is a job they did:

    armor    Mk I plates scrounged off other machines (some still sand or red primer) and a ram bow on the chest;
             Mk II reactive bricks, a hooded visor, hip skirts; Mk III a walking fortress: spaced shoulder shields,
             a shuttered visor, a high collar, ram knees, and the sealant tanks that close its wounds;
             Mk IV the same refitted as a warship: wet black steel, water-light in the seams, wave crests at its neck.
    cannon   Mk II heavier barrels in a cage; Mk III eight barrels in a finned radiator jacket, a second drum;
             Mk IV ten barrels in a water jacket.
    rockets  capped until bought; then as many tubes as a salvo has rockets: 4, 6, 8, 10.
    boost    plugged until bought; then as many nozzles as charges: 2, 3, 4, 5.
    sword    a blade that slides out of itself as it swings: each mark folds a longer blade into it. Mk III's edge arcs.

Usage: python3 -I Tools/build_mech_standard_marks.py <project root> [name ...]   (MARK_DRAFT=1: small textures;
MARK_PREVIEW=1: hang the sliding blades on the hinge too, for a build that doesn't place them itself)

Metres at the mech parts' own scale (drawn three times this), each part round the joint of the part it hangs on. The
geometry, atlas and painting are build_mech.py's own. Needs numpy and Pillow. Original work, dedicated to the public
domain (CC0).
"""
import io
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
from build_mech import Mesh, box, cylinder, hexa, lathe, obox, polygon, taper, unit, vent, lin  # noqa: E402

ROOT = bm.ROOT
DRAFT = bool(os.environ.get("MARK_DRAFT"))
PREVIEW = bool(os.environ.get("MARK_PREVIEW"))

# MARK: materials

bm.MATS.update({
    "sand": (lin(134, 116, 84), 0.62, 0.0),       # plates off a desert machine
    "primer": (lin(108, 60, 46), 0.7, 0.0),       # plates nobody has had time to paint
    "brick": (lin(74, 78, 64), 0.64, 0.0),        # reactive armour
    "wet": (lin(58, 70, 78), 0.2, 0.75),         # the tide's steel
    "wetedge": (lin(124, 138, 148), 0.24, 0.9),   # its edges, ground bright
    "heat": (lin(84, 72, 108), 0.28, 0.95),       # heat-blued pipes
    "straw": (lin(150, 112, 62), 0.3, 0.95),      # where they run hottest
    "copper": (lin(176, 104, 66), 0.35, 1.0),
    "blade": (lin(64, 66, 70), 0.34, 0.92),
    "steel": (lin(150, 153, 158), 0.2, 1.0),
    "tank": (lin(142, 120, 46), 0.5, 0.0),        # sealant bottles
    "nose": (lin(112, 32, 24), 0.6, 0.0),        # live warheads
    "cloth": (lin(84, 80, 60), 0.95, 0.0),
    "tide": (lin(8, 34, 60), 0.2, 0.0),
    "hot": (lin(255, 150, 60), 0.3, 0.0),
    "hotter": (lin(255, 150, 60), 0.3, 0.0),
    "arc": (lin(90, 60, 160), 0.2, 0.0),
    "seal": (lin(255, 170, 60), 0.3, 0.0),
})
bm.MAT_NAMES[:] = list(bm.MATS)
bm.PAINTED = ("paint", "paint2", "sand", "primer", "brick", "tank")
# Linear light, over the strength below.
STRENGTH = 3.0
GLOW = {"tide": (0.006, 0.11, 0.34), "hot": (1.0, 0.3, 0.04), "hotter": (1.0, 0.36, 0.05), "arc": (0.2, 0.09, 0.8), "seal": (0.6, 0.24, 0.02)}
bm.GLYPHS.update({
    "F": "11111 10000 10000 11110 10000 10000 10000", "L": "10000 10000 10000 10000 10000 10000 11111",
    "Y": "10001 10001 01010 00100 00100 00100 00100", "K": "10001 10010 10100 11000 10100 10010 10001",
    "C": "01110 10001 10000 10000 10000 10001 01110", "B": "11110 10001 10001 11110 10001 10001 11110",
    "H": "10001 10001 10001 11111 10001 10001 10001", "V": "10001 10001 10001 10001 10001 01010 00100",
})


def V(*a):
    return np.array(a, dtype=np.float64)


# MARK: shapes

def triangulate(q):
    """Ears cut off a simple 2D outline, counter-clockwise."""
    idx, out = list(range(len(q))), []
    cr = lambda a, b, c: (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    while len(idx) > 3:
        for k in range(len(idx)):
            i, j, l = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            if cr(q[i], q[j], q[l]) <= 1e-12:
                continue
            if any(cr(q[i], q[j], q[o]) > -1e-12 and cr(q[j], q[l], q[o]) > -1e-12 and cr(q[l], q[i], q[o]) > -1e-12
                   for o in idx if o not in (i, j, l)):
                continue
            out.append((i, j, l))
            idx.pop(k)
            break
        else:
            break
    if len(idx) >= 3:
        out += [(idx[0], idx[k], idx[k + 1]) for k in range(1, len(idx) - 1)]
    return out


def plate(m, pts, thick, mat, out, bevel=0.018, lift=0.0, tags=None, edge=None, back=False):
    """An armour plate of any outline (points of one plane, in order), standing `thick` out from them toward `out`, its
    outer edge chamfered."""
    if mat == "wet" and edge is None:
        edge = "wetedge"
    p = np.array(pts, dtype=np.float64)
    n = bm.newell(p)
    if np.dot(n, out) < 0:
        p, n = p[::-1], -n
    n = unit(n)
    p = p + n * lift
    k = len(p)
    u, v = bm.plane_frame(n)
    c = p.mean(0)
    q = np.stack([(p - c) @ u, (p - c) @ v], 1)
    r = min(bevel, thick * 0.7)
    inner = []
    for i in range(k):
        e0, e1 = unit(q[i] - q[i - 1]), unit(q[(i + 1) % k] - q[i])
        n0, n1 = V(-e0[1], e0[0]), V(-e1[1], e1[0])
        d = n0 + n1
        d = d / max(np.dot(d, n0), 0.35)
        inner.append(q[i] + d * r)
    inner = np.array(inner)
    tris = triangulate(inner)
    lid = np.array([c + a * u + b * v for a, b in inner]) + n * thick
    loop = list(range(k)) + [0]
    bm.planar(m, lid, tris, mat, n, "face", tags, [loop])
    if back:
        bm.planar(m, p, triangulate(q), mat, -n, "face", {"bolts": False, "seams": False}, [loop])
    hz = {a: b for a, b in (tags or {}).items() if a == "hazard"}
    rim = p + n * (thick - r)
    for i in range(k):
        j = (i + 1) % k
        o = np.cross(p[j] - p[i], n)
        polygon(m, [p[i], p[j], rim[j], rim[i]], mat, o, "face", dict(hz, bolts=False, seams=False))
        polygon(m, [rim[i], rim[j], lid[j], lid[i]], edge or mat, unit(o) + n, "edge", hz)


def quad_at(quad, uv):
    a, b, c, d = (np.asarray(x, dtype=np.float64) for x in quad)
    return [a * (1 - s) * (1 - t) + b * s * (1 - t) + c * s * t + d * (1 - s) * t for s, t in uv]


def clipped(quad, cut=0.12, corners=(0, 1, 2, 3), inset=0.0):
    """A four-sided plate's outline with corners cut off: `cut` in metres."""
    q = [np.asarray(x, dtype=np.float64) for x in quad]
    if inset:
        c = np.mean(q, 0)
        q = [p + unit(c - p) * inset * 1.4 for p in q]
    out = []
    for i in range(4):
        p, a, b = q[i], q[i - 1], q[(i + 1) % 4]
        if i in corners:
            out += [p + unit(a - p) * min(cut, 0.45 * np.linalg.norm(a - p)), p + unit(b - p) * min(cut, 0.45 * np.linalg.norm(b - p))]
        else:
            out.append(p)
    return out


def bricks(m, quad, nu, nv, thick, out, gap=0.1, mats=("brick",), lift=0.0, skip=(), seed=0):
    """Reactive bricks over a quad (a bottom corner, along the bottom, up, back): each a chamfered box with a lid."""
    rng = np.random.default_rng(seed)
    for i in range(nu):
        for j in range(nv):
            if (i, j) in skip:
                continue
            g = gap / 2
            s0, s1, t0, t1 = (i + g) / nu, (i + 1 - g) / nu, (j + g) / nv, (j + 1 - g) / nv
            cell = quad_at(quad, [(s0, t0), (s1, t0), (s1, t1), (s0, t1)])
            mat = mats[rng.integers(len(mats))]
            plate(m, cell, thick, mat, out, bevel=0.022, lift=lift, tags={"bolts": False, "seams": False})
            mid = quad_at(cell, [(0.3, 0.3), (0.7, 0.3), (0.7, 0.7), (0.3, 0.7)])
            plate(m, mid, 0.014, "frame", out, bevel=0.006, lift=lift + thick, tags={"bolts": False})


def seam(m, a, b, out, w=0.022, mat="tide", proud=0.0):
    """A lit channel from a to b on a surface facing `out`: a dark gutter and the light in it."""
    a, b, n = V(*a), V(*b), unit(out)
    t = unit(b - a)
    s = unit(np.cross(n, t))
    for k, (hw, h, mt, ext) in enumerate(((w * 1.1, 0.012, "dark", w * 0.5), (w * 0.5, 0.017, mat, 0.0))):
        o = n * (proud - 0.006)
        q = [a - t * ext - s * hw + o, b + t * ext - s * hw + o, b + t * ext + s * hw + o, a - t * ext + s * hw + o]
        plate(m, q, h, mt, n, bevel=0.003, tags={"bolts": False, "seams": False})


def slabx(m, outline, x, half, mat, bevel=0.012, tags=None):
    """A flat thing cut to an outline of (y, z), `half` thick either side of `x`."""
    for s in (1, -1):
        plate(m, [(x, y, z) for y, z in outline], half, mat, (s, 0, 0), bevel=bevel, tags=tags)


def bolt(m, p, out, r=0.03, h=0.025, mat="frame"):
    lathe(m, V(*p), out, [(0, r), (h, r * 0.9)], mat, 6)


# MARK: armour

def armor_torso(k):
    """k the mark. On the torso: a ram bow over the chest; with marks a belly plate, a hood over the visor, shutters, a
    collar, sealant tanks, and on the tide the wave crests."""
    m = Mesh()
    plates = {1: "paint", 2: "paint", 3: "paint2", 4: "wet"}[k]
    zc = {1: 1.1, 2: 1.18, 3: 1.3, 4: 1.32}[k]
    xe = {1: 0.9, 2: 1.0, 3: 1.06, 4: 1.06}[k]
    y0, y1 = (0.74, 1.2) if k < 3 else (0.68, 1.23)
    rise = V(0, y1 - y0, 0.1)
    # The bow: a solid wedge and the two plates of it.
    plate(m, [(-xe + 0.06, y0 + 0.03, -0.9), (0, y0 + 0.03, -zc + 0.13), (xe - 0.06, y0 + 0.03, -0.9)], y1 - y0 - 0.05, "frame", (0, 1, 0), bevel=0.01)
    for s in (-1, 1):
        a, b = V(0.012 * s, y0, -zc), V(xe * s, y0, -0.955)
        face = [a, b, b + rise, a + rise]
        out = np.cross(b - a, rise)
        out = out if out[2] < 0 else -out
        mid = np.mean(face, 0)
        # One side's bow plate came off something else, the first time.
        mat = "sand" if k == 1 and s < 0 else plates
        tags = {"stencil": [{"text": "27", "at": mid, "h": 0.2, "aspect": 0.62}]} if k == 1 and s < 0 else \
            {"emblem": {"at": mid, "r": 0.12}} if k == 1 else {}
        plate(m, clipped(face, 0.12, corners=(1, 2)), 0.06, mat, out, bevel=0.02, tags=tags)
        if k == 1:
            for t in (0.15, 0.5, 0.85):
                for h in (0.1, 0.9):
                    bolt(m, quad_at(face, [(t * 0.9, h)])[0] + unit(out) * 0.06, out, 0.026)
        if k == 2:
            bricks(m, quad_at(face, [(0.04, 0.06), (0.95, 0.06), (0.95, 0.94), (0.04, 0.94)]), 3, 2, 0.06, out, 0.1,
                   ("brick", "brick", "sand"), lift=0.06, seed=3 + s)
        if k >= 3:
            # A second, thicker skin over the lower half, stepped.
            low = quad_at(face, [(0.0, -0.08), (0.8, -0.08), (0.66, 0.52), (0.0, 0.52)])
            plate(m, low, 0.07, "wet" if k == 4 else "paint", out, bevel=0.025, lift=0.06,
                  tags={"stencil": [{"text": "27", "at": np.mean(low, 0) + V(0, -0.02, 0), "h": 0.2, "aspect": 0.62}]} if s < 0 else {"emblem": {"at": np.mean(low, 0), "r": 0.11}})
            if k == 4:
                e = quad_at(face, [(0.03, 0.6), (0.69, 0.6), (0.93, 0.86), (0.2, 0.86)])
                seam(m, e[0], e[1], out, 0.034, proud=0.06)
                seam(m, e[1], e[2], out, 0.034, proud=0.06)
            else:
                for t in (0.08, 0.7):
                    bolt(m, quad_at(face, [(t, 0.06)])[0] + unit(out) * 0.13, out, 0.032)
    # The ram: a bar down the bow's edge.
    if k >= 2:
        q = V(0, y0, -zc) + V(0, 0, 0.02)
        t = unit(rise)
        o = unit(np.cross((1, 0, 0), t))
        o = o if o[2] < 0 else -o
        L = np.linalg.norm(rise)
        obox(m, q + t * (L / 2) + o * 0.05, ((1, 0, 0), t, o), (0.06, L / 2 + 0.02, 0.085 if k > 2 else 0.06), "frame" if k < 4 else "wet", bevel=0.03)
        if k == 4:
            seam(m, q + t * 0.06 + o * 0.135, q + t * (L - 0.06) + o * 0.135, o, 0.05)
    # Spare track links hung under the bow.
    if k in (1, 2):
        kout, kup = unit((0, -0.38, -0.69)), unit((0, 0.69, -0.38))
        for i in range(-3, 4):
            c = V(i * 0.2, 0.63, -0.77) + kout * 0.05
            obox(m, c, ((1, 0, 0), kup, kout), (0.088, 0.1, 0.035), "gunmetal", bevel=0.02)
            obox(m, c + kout * 0.04, ((1, 0, 0), kup, kout), (0.06, 0.025, 0.025), "gunmetal", bevel=0.01)
    # The belly: the keel's front plated.
    if k >= 2:
        kout, kup = unit((0, -0.38, -0.69)), unit((0, 0.69, -0.38))
        foot, head = V(0, 0.08, -0.465), V(0, 0.70, -0.806)
        if k == 2:
            foot = V(0, 0.22, -0.54)
            head = V(0, 0.56, -0.729)
        q = [foot + V(-0.46, 0, 0), foot + V(0.46, 0, 0), head + V(0.8, 0, 0), head + V(-0.8, 0, 0)]
        plate(m, clipped(q, 0.12), 0.07, "paint2" if k < 4 else "wet", kout, lift=0.045, bevel=0.02)
        if k >= 3:
            bricks(m, quad_at(q, [(0.06, 0.1), (0.94, 0.1), (0.94, 0.86), (0.06, 0.86)]), 4, 2, 0.055, kout, 0.1, ("brick",) if k == 3 else ("wet",), lift=0.115)
        if k == 4:
            e = quad_at(q, [(0.06, 0.48), (0.94, 0.48)])
            seam(m, e[0], e[1], kout, 0.04, proud=0.116)
        # The keel's flanks.
        for s in (-1, 1):
            q = [V(s * 0.56, 0.18, -0.38), V(s * 0.6, 0.18, 0.4), V(s * 0.96, 0.66, 0.66), V(s * 0.9, 0.66, -0.7)]
            n = bm.newell(q)
            plate(m, clipped(q, 0.1), 0.06, plates, n if n[0] * s > 0 else -n, lift=0.03)
    # The cab's cheeks, either side of the visor (the hood over it swings up with it: `armor_canopy`).
    if k >= 2:
        reach = 0.96 if k == 2 else 1.06
        for s in (-1, 1):
            cheek = [(s * 0.83, 1.9, -0.5), (s * 0.83, 1.8, -reach + 0.04), (s * 0.83, 1.62, -reach + 0.06), (s * 0.83, 1.24, -0.97), (s * 0.83, 1.22, -0.84)]
            plate(m, cheek, 0.08, plates, (s, 0, 0), bevel=0.025, back=True)
    # The hull's back corners, plated.
    if k >= 2:
        for s in (-1, 1):
            q = [V(s * 0.84, 0.78, 0.9), V(s * 1.16, 0.78, 0.9), V(s * 1.08, 1.8, 0.88), V(s * 0.84, 1.8, 0.88)]
            q = [V(x, y, 0.9) for x, y, _ in q]
            plate(m, clipped(q, 0.1), 0.06, plates, (0, 0, 1))
            box(m, min(s * 0.86, s * 1.06), max(s * 0.86, s * 1.06), 0.85, 1.7, 0.72, 0.91, "frame", bevel=0.02)
    # Sealant: two bottles on its back corners, plumbed to the hull.
    if k >= 3:
        for s in (-1, 1):
            x, z = s * 0.99, 1.1
            lathe(m, (x, 0.86, z), (0, 1, 0), [(0, 0.05), (0.04, 0.13), (0.72, 0.13), (0.79, 0.06), (0.84, 0.06), (0.84, 0.04), (0.9, 0.04)],
                  ["tank"] * 3 + ["frame"] * 3, 18)
            for y in (0.98, 1.45):
                lathe(m, (x, y, z), (0, 1, 0), [(0, 0.13), (0, 0.15), (0.07, 0.15), (0.07, 0.13)], "frame", 18, caps=False)
                box(m, x - 0.05, x + 0.05, y, y + 0.07, 0.95, z - 0.1, "frame", bevel=0.01)
            lathe(m, (x, 1.22, z), (0, 1, 0), [(0, 0.132), (0.05, 0.132)], "seal" if k == 3 else "tide", 18, caps=False)
            for a, b in (((x, 1.75, z), (x, 1.9, z - 0.08)), ((x, 1.9, z - 0.08), (s * 0.9, 1.95, 0.6))):
                cylinder(m, a, b, 0.032, "rubber", 8)
    # The collar: shields either side of its neck; on the tide, they break like waves.
    if k >= 3:
        for s in (-1, 1):
            x = s * 1.0
            if k == 3:
                o = [(1.9, -0.52), (2.16, -0.4), (2.24, -0.1), (2.24, 0.3), (2.1, 0.56), (1.9, 0.62)]
                slabx(m, o, x, 0.05, "paint", bevel=0.03)
                slabx(m, [(1.96, -0.36), (2.1, -0.28), (2.15, -0.04), (2.15, 0.26), (2.04, 0.44), (1.96, 0.46)], s * 1.03, 0.05, "paint2", bevel=0.015)
            else:
                o = [(1.88, -0.62), (2.12, -0.5), (2.28, -0.2), (2.4, 0.2), (2.58, 0.52), (2.86, 0.8), (2.96, 1.12), (2.7, 1.02), (2.46, 0.82),
                     (2.28, 0.66), (2.0, 0.66), (1.88, 0.62)]
                slabx(m, o, x, 0.055, "wet", bevel=0.035)
                i = [(1.96, -0.44), (2.08, -0.36), (2.18, -0.06), (2.28, 0.24), (2.4, 0.5), (2.28, 0.54), (2.06, 0.5), (1.96, 0.46)]
                slabx(m, i, s * 1.015, 0.055, "paint", bevel=0.012)
                run = [(2.22, -0.34), (2.4, 0.06), (2.58, 0.42), (2.82, 0.76), (2.93, 0.97)]
                for a, b in zip(run, run[1:]):
                    for q in (1, -1):
                        seam(m, (x, a[0] - 0.13, a[1]), (x, b[0] - 0.13, b[1]), (q, 0, 0), 0.032, proud=0.055)
    return m


def armor_canopy(k):
    """k the mark. On the visor, swinging up with it on its hinge: a hood over it, and its glass shuttered to slits."""
    m = Mesh()
    plates = {1: "paint", 2: "paint", 3: "paint2", 4: "wet"}[k]
    # The hood over the visor.
    if k >= 2:
        reach = 0.96 if k == 2 else 1.06
        # (Narrower at the back than the cheeks it swings up between.)
        w0, w1 = 0.79, 0.74
        roof = [V(-w0, 1.89, -0.5), V(w0, 1.89, -0.5), V(w1, 1.76, -reach), V(-w1, 1.76, -reach)]
        plate(m, roof, 0.06 if k == 2 else 0.1, plates, (0, 1, -0.2), bevel=0.02, back=True)
        if k >= 3:
            plate(m, quad_at(roof, [(0.14, 0.15), (0.86, 0.15), (0.72, 0.9), (0.28, 0.9)]), 0.05, "paint" if k == 3 else "wet", (0, 1, -0.2), lift=0.1)
        if k == 4:
            a, b = quad_at(roof, [(0.05, 0.93), (0.95, 0.93)])
            seam(m, a, b, (0, 1, -0.2), 0.04, proud=0.1)
    # The visor shuttered to slits.
    if k >= 3:
        up, out = unit((0, 0.64, 0.34)), unit((0, 0.34, -0.64))
        base = V(0, 1.22, -0.9)
        L = np.linalg.norm((0.64, 0.34))
        # (On the visor itself, clear of the sill it closes on.)
        for x0, x1 in ((-0.72, -0.05), (0.05, 0.72)):
            for f0, f1 in ((0.16, 0.42), (0.52, 0.82)):
                q = [base + up * L * f + V(x, 0, 0) for x, f in ((x0, f0), (x1, f0), (x1, f1), (x0, f1))]
                plate(m, clipped(q, 0.05), 0.05, plates, out, lift=0.07, bevel=0.016)
            if k == 4:
                a, b = base + up * L * 0.45 + V(x0 + 0.06, 0, 0), base + up * L * 0.45 + V(x1 - 0.04, 0, 0)
                seam(m, a, b, out, 0.075, proud=0.055)
    return bm.shift(m, bm.HINGE)


def armor_pauldron(k, s):
    """Over a shoulder, on its arm: s = +1 the right. Everything within x 0.95 of the joint, clear of the sword."""
    m = Mesh()
    X = lambda x, y, z: V(s * x, y, z)
    body = {1: "paint", 2: "paint", 3: "paint", 4: "wet"}[k]
    out = X(0.97, 0.24, 0)
    out = unit(out)
    # The base shell's outer face: from (0.76, -0.2) up to (0.6, 0.44).
    face = lambda y, z, lift=0.0: X(0.76 - 0.16 * (y + 0.2) / 0.64, y, z) + out * lift
    if k == 1:
        plate(m, clipped([face(-0.14, -0.38), face(-0.14, 0.32), face(0.4, 0.24), face(0.4, -0.3)], 0.1), 0.07, "primer" if s > 0 else "paint", out,
              lift=0.0, bevel=0.02, tags={"emblem": {"at": face(0.13, -0.03, 0.07), "r": 0.11}} if s < 0 else
              {"stencil": [{"text": "27", "at": face(0.12, -0.03, 0.07), "h": 0.2, "aspect": 0.62}]})
        plate(m, clipped([X(0.16, 0.5, -0.36), X(0.62, 0.5, -0.36), X(0.62, 0.5, 0.3), X(0.16, 0.5, 0.3)], 0.1), 0.06, "paint2", (0, 1, 0))
    if k == 2:
        bricks(m, [face(-0.12, -0.42), face(-0.12, 0.36), face(0.42, 0.27), face(0.42, -0.33)], 3, 2, 0.09, out, 0.09, ("brick", "brick", "sand"), lift=0.01, seed=5)
        for z, d in ((-0.5, -1), (0.42, 1)):
            z1 = -0.37 if d < 0 else 0.31
            q = [X(0.18, -0.14, z), X(0.7, -0.14, z), X(0.6, 0.42, z1), X(0.18, 0.42, z1)]
            n = bm.newell(q)
            bricks(m, q, 2, 2, 0.08, n if n[2] * d > 0 else -n, 0.1, ("brick",), lift=0.005)
        plate(m, clipped([X(0.14, 0.5, -0.4), X(0.66, 0.5, -0.4), X(0.66, 0.5, 0.34), X(0.14, 0.5, 0.34)], 0.12), 0.08, "paint", (0, 1, 0))
        box(m, min(s * 0.14, s * 0.22), max(s * 0.14, s * 0.22), 0.56, 0.72, -0.34, 0.28, "paint2", bevel=0.03)
    if k >= 3:
        # A heavy cap with a raked rim, and a shield stood off outside it on posts, higher than the shoulder.
        for d, z0, z1 in ((-1, -0.5, -0.36), (1, 0.42, 0.3)):
            q = [X(0.14, -0.18, z0), X(0.76, -0.18, z0), X(0.6, 0.46, z1), X(0.14, 0.46, z1)]
            n = bm.newell(q)
            plate(m, clipped(q, 0.1), 0.1, body, n if n[2] * d > 0 else -n, lift=0.0, bevel=0.03)
        taper(m, "y", 0.48, 0.62, (min(s * 0.12, s * 0.72), max(s * 0.12, s * 0.72), -0.46, 0.4),
              (min(s * 0.12, s * 0.62), max(s * 0.12, s * 0.62), -0.36, 0.3), "paint2" if k == 3 else "wet", bevel=0.035)
        for y in (0.08, 0.34):
            for z in (-0.24, 0.18):
                c = face(y, z)
                cylinder(m, c - out * 0.02, c + out * 0.13, 0.04, "frame", 10)
    if k == 3:
        sh = [face(-0.1, -0.46), face(-0.1, 0.4), face(0.28, 0.5), face(0.72, 0.34), face(0.78, -0.06), face(0.7, -0.42), face(0.28, -0.58)]
        plate(m, sh, 0.06, "paint", out, back=True, lift=0.11, bevel=0.025, tags={"emblem": {"at": face(0.52, -0.06, 0.17), "r": 0.12}} )
        bricks(m, [face(-0.06, -0.42), face(-0.06, 0.36), face(0.34, 0.38), face(0.34, -0.44)], 3, 1, 0.06, out, 0.1, ("brick",), lift=0.17)
        box(m, min(s * 0.16, s * 0.6), max(s * 0.16, s * 0.6), 0.6, 0.66, -0.28, 0.22, "paint", bevel=0.02)
    if k == 4:
        # Three lames lapped like a wave coming in, light between them; the top one breaks.
        for i, (a, b) in enumerate(((-0.1, 0.22), (0.14, 0.48), (0.4, 0.98))):
            d = 0.10 + 0.035 * (2 - i)
            w = 0.5 - 0.02 * i
            if i < 2:
                q = [face(a, -w, d), face(a, w - 0.06, d), face(b, w - 0.02, d), face(b, -w - 0.06, d)]
                plate(m, clipped(q, 0.1, corners=(0, 1)), 0.045, "wet", out, bevel=0.02, back=True)
            else:
                q = [face(a, -w - 0.04, d), face(a, w, d), face(0.56, w + 0.14, d), face(0.78, w + 0.34, d), face(0.94, w + 0.6, d), face(0.82, w + 0.12, d),
                     face(0.86, -0.1, d), face(0.76, -w - 0.02, d), face(0.58, -w - 0.16, d)]
                plate(m, q, 0.05, "wet", out, bevel=0.028, back=True)
                seam(m, face(0.6, -w + 0.02, d + 0.05), face(0.66, w + 0.12, d + 0.05), out, 0.04)
                seam(m, face(0.66, w + 0.12, d + 0.05), face(0.82, w + 0.4, d + 0.05), out, 0.034)
            if i < 2:
                seam(m, face(a + 0.05, -w + 0.06, d + 0.045), face(a + 0.05, w - 0.12, d + 0.045), out, 0.045)
        for z in (-0.36, 0.3):
            seam(m, X(0.2, 0.625, z + (0.05 if z < 0 else -0.05)), X(0.58, 0.625, z + (0.05 if z < 0 else -0.05)), (0, 1, 0), 0.03)
    return m


def armor_pelvis(k):
    """Hip shields hung outside the legs on an axle, clear of their swing; and a heavier apron."""
    m = Mesh()
    body = {2: "paint", 3: "paint", 4: "wet"}[k]
    for s in (-1, 1):
        box(m, min(s * 0.28, s * 1.0), max(s * 0.28, s * 1.0), 0.275, 0.335, -0.13, 0.13, "frame", bevel=0.015)
        q = [(s * 0.96, 0.36, -0.26), (s * 0.96, 0.36, 0.26), (s * 0.96, 0.05, 0.42), (s * 0.96, -0.42, 0.36), (s * 0.96, -0.6, 0.12), (s * 0.96, -0.6, -0.2),
             (s * 0.96, -0.36, -0.42), (s * 0.96, 0.05, -0.42)]
        plate(m, q, 0.06, body, (s, 0, 0), bevel=0.025, back=True)
        if k == 2:
            bricks(m, [(s * 1.02, -0.44, -0.3), (s * 1.02, -0.44, 0.3), (s * 1.02, 0.22, 0.3), (s * 1.02, 0.22, -0.3)], 2, 3, 0.06, (s, 0, 0), 0.1, ("brick", "sand"), seed=9)
        else:
            plate(m, [(s * 1.02, 0.26, -0.2), (s * 1.02, 0.26, 0.2), (s * 1.02, 0.02, 0.3), (s * 1.02, -0.3, 0.26), (s * 1.02, -0.46, 0), (s * 1.02, -0.3, -0.28),
                      (s * 1.02, 0.02, -0.3)], 0.05, "paint2" if k == 3 else "paint", (s, 0, 0), bevel=0.02)
            # A lower leaf, flared, hinged under it.
            lo = [V(s * 1.0, -0.5, -0.34), V(s * 1.0, -0.5, 0.3), V(s * 1.07, -0.86, 0.24), V(s * 1.07, -0.86, -0.34)]
            plate(m, clipped(lo, 0.1, corners=(2, 3)), 0.05, body, (s, 0.3, 0), back=True)
            cylinder(m, (s * 1.02, -0.52, -0.3), (s * 1.02, -0.52, 0.28), 0.04, "frame", 10)
        if k == 4:
            for a, b in (((0.2, -0.26), (-0.05, -0.35)), ((-0.05, -0.35), (-0.36, -0.32)), ((0.2, 0.26), (-0.05, 0.35)), ((-0.05, 0.35), (-0.36, 0.3))):
                seam(m, (s * 1.02, a[0], a[1]), (s * 1.02, b[0], b[1]), (s, 0, 0), 0.034)
    if k >= 3:
        for d in (-1, 1):
            # Over the apron front and back: its face runs from (0.1, 0.54) out to (-0.48, 0.69).
            q = [V(-0.26, 0.06, d * 0.56), V(0.26, 0.06, d * 0.56), V(0.22, -0.56, d * 0.72), V(0, -0.7, d * 0.756), V(-0.22, -0.56, d * 0.72)]
            q[3] = V(0, -0.7, d * (0.56 + 0.16 * 0.76 / 0.62))
            plate(m, q, 0.06, body, (0, 0.25, d), lift=0.0, back=True)
            if k == 4:
                seam(m, V(0, 0.0, d * 0.64), V(0, -0.58, d * 0.79), (0, 0.25, d), 0.05)
    return m


def armor_thigh(k):
    m = Mesh()
    body = {1: "paint2", 2: "paint", 3: "paint", 4: "wet"}[k]
    # The front: from the base plate's face (z -0.43 at the top, -0.38 at the knee).
    zt, zb = -0.44, -0.39
    q = [V(-0.22, -0.84, zb), V(0.22, -0.84, zb), V(0.24, -0.22, zt), V(-0.24, -0.22, zt)]
    if k == 1:
        plate(m, clipped(q, 0.08), 0.07, body, (0, 0, -1), bevel=0.02)
    if k == 2:
        bricks(m, q, 2, 3, 0.085, (0, 0, -1), 0.08, ("brick", "brick", "sand"), seed=4)
    if k >= 3:
        # A keeled cuisse: two faces meeting at a ridge.
        for s in (-1, 1):
            f = [V(0, -0.9, zb - 0.16), V(s * 0.245, -0.84, zb - 0.02), V(s * 0.245, -0.2, zt - 0.02), V(0, -0.16, zt - 0.14)]
            f[3] = f[0] + (f[2] - f[1]) + (f[0] - f[1]) * 0 + V(0, 0.04, 0.0)
            n = np.cross(f[1] - f[0], f[2] - f[0])
            # (made flat)
            n = unit(n)
            f[3] = f[3] - n * np.dot(f[3] - f[0], n)
            plate(m, f, 0.05, body, n if n[2] < 0 else -n, bevel=0.02)
            if k == 4:
                nn = n if n[2] < 0 else -n
                a, b = quad_at(f, [(0.35, 0.16), (0.35, 0.84)])
                seam(m, a, b, nn, 0.045, proud=0.05)
        hexa(m, [(x, y, z) for z in (-0.34, -0.5) for y in (-0.84, -0.22) for x in (-0.2, 0.2)], "frame", bevel=0.02)
        # Straps round to the back.
        for y in (-0.34, -0.7):
            box(m, -0.275, 0.275, y - 0.04, y + 0.04, -0.37, -0.1, "frame", bevel=0.015)
    if k >= 2:
        plate(m, clipped([V(-0.2, -0.6, 0.38), V(0.2, -0.6, 0.38), V(0.22, -0.16, 0.4), V(-0.22, -0.16, 0.4)], 0.08), 0.05, body, (0, 0, 1))
    return m


def armor_shin(k):
    m = Mesh()
    body = {1: "sand", 2: "paint", 3: "paint", 4: "wet"}[k]
    zt, zb = -0.40, -0.34
    if k == 1:
        q = [V(-0.21, -1.04, zb), V(0.21, -1.04, zb), V(0.25, -0.4, zt), V(-0.25, -0.4, zt)]
        plate(m, clipped(q, 0.09), 0.065, body, (0, 0, -1), bevel=0.02)
        return m
    # A greave in two faces with a keel, flared wide over the ankle, and a knee cop.
    keel = {2: 0.1, 3: 0.17, 4: 0.18}[k]
    wide = {2: 0.31, 3: 0.37, 4: 0.37}[k]
    for s in (-1, 1):
        f = [V(0, -1.1, zb - keel), V(s * wide, -1.04, zb + 0.06), V(s * wide * 0.9, -0.36, zt + 0.06), V(0, -0.34, zt - keel)]
        n = unit(np.cross(f[1] - f[0], f[2] - f[0]))
        f[3] = f[3] - n * np.dot(f[3] - f[0], n)
        nn = n if n[2] < 0 else -n
        plate(m, f, 0.06, body, nn, bevel=0.022)
        # Wings back over the calf's flanks.
        w = [V(s * wide, -1.04, zb + 0.04), V(s * wide * 0.9, -0.36, zt + 0.04), V(s * wide * 0.92, -0.42, -0.0), V(s * wide * 0.98, -0.9, 0.16 if k > 2 else 0.0)]
        n2 = unit(np.cross(w[1] - w[0], w[2] - w[0]))
        w[3] = w[3] - n2 * np.dot(w[3] - w[0], n2)
        plate(m, w, 0.045, "paint2" if k < 4 else "wet", n2 if n2[0] * s > 0 else -n2, bevel=0.02, back=True)
        box(m, min(s * 0.2, s * (wide - 0.01)), max(s * 0.2, s * (wide - 0.01)), -0.8, -0.5, -0.24, -0.02, "frame", bevel=0.02)
        if k == 2:
            bricks(m, quad_at(f, [(0.12, 0.1), (0.9, 0.1), (0.9, 0.9), (0.12, 0.9)]), 1, 3, 0.05, nn, 0.1, ("brick",), lift=0.06)
        if k == 4:
            a, b, c = quad_at(f, [(0.3, 0.9), (0.3, 0.3), (0.75, 0.08)])
            seam(m, a, b, nn, 0.045, proud=0.06)
            seam(m, b, c, nn, 0.045, proud=0.06)
            # A fin trailing off the calf.
            fin = [(-0.42, 0.0), (-0.36, 0.2), (-0.3, 0.5), (-0.52, 0.4), (-0.78, 0.26), (-0.95, 0.1), (-0.8, -0.04)]
            slabx(m, fin, s * (wide * 0.94), 0.03, "wet", bevel=0.02)
    hexa(m, [(x, y, z) for z in (-0.2, zt - 0.02) for y in (-1.0, -0.37) for x in (-0.16, 0.16)], "frame", bevel=0.02)
    # The knee cop.
    zk = -0.40
    h = 0.2 if k == 2 else 0.24
    for s in (-1, 1):
        f = [V(0, -0.33, zk - 0.02), V(s * 0.21, -0.26, zk + 0.06), V(s * 0.21, 0.1, zk + 0.1), V(0, 0.16, zk)]
        n = unit(np.cross(f[1] - f[0], f[2] - f[0]))
        f[3] = f[3] - n * np.dot(f[3] - f[0], n)
        plate(m, f, 0.06, body if k < 4 else "paint", n if n[2] < 0 else -n, bevel=0.022)
    if k >= 3:
        # A ram on the knee.
        taper(m, "z", zk - 0.06, zk - h, (-0.075, 0.075, -0.2, 0.06), (-0.02, 0.02, -0.1, 0.02), "frame" if k == 3 else "wet", bevel=0.012)
    return m


def armor_foot(k):
    m = Mesh()
    for s in (-1, 1):
        # Shields along the foot's sides, and caps on the toes.
        q = [V(s * 0.39, -0.22, -0.5), V(s * 0.39, -0.22, 0.4), V(s * 0.39, 0.02, 0.22), V(s * 0.39, 0.02, -0.16)]
        plate(m, q, 0.05, "paint2" if k == 3 else "wet", (s, 0, 0))
        taper(m, "z", -0.6, -0.96, (s * 0.02, s * 0.4, -0.22, -0.02), (s * 0.06, s * 0.34, -0.22, -0.13), "paint" if k == 3 else "wet", bevel=0.03)
        if k == 4:
            seam(m, (s * 0.44, -0.15, -0.36), (s * 0.44, -0.15, 0.26), (s, 0, 0), 0.04)
    return m


# MARK: the cannon

GX, GY = 0.42, -0.55


def barrels_mk(k):
    """In place of the barrels: more and fatter, round the same axis (muzzles at about z -0.8)."""
    m = Mesh()
    n, ring, r, end = {2: (6, 0.135, 0.048, 0.88), 3: (8, 0.17, 0.05, 0.95), 4: (10, 0.2, 0.05, 0.98)}[k]
    R = ring + r
    lathe(m, (0, 0, 0), (0, 0, -1), [(0, 0.19), (0.05, 0.19), (0.09, R)], "frame", 24)
    lathe(m, (0, 0, -0.08), (0, 0, -1), [(0, ring - r - 0.005), (end - 0.2, ring - r - 0.005)], "frame", 14)
    for i in range(n):
        a = i * 2 * math.pi / n
        c = V(math.cos(a) * ring, math.sin(a) * ring, 0)
        lathe(m, c, (0, 0, -1), [(0.08, r * 0.8), (end - 0.12, r * 0.8), (end - 0.12, r), (end, r)], "gunmetal", 12, cap_tags={"bore": r * 0.55})
    for t in ((0.36, 0.7) if k == 2 else (0.5, 0.74)):
        lathe(m, (0, 0, -t), (0, 0, -1), [(0, R + 0.012), (0.05, R + 0.012)], "frame" if k < 4 else "wet", n * 2)
    if k == 3:
        # Depleted uranium: a band of straw-hot steel behind the muzzles.
        lathe(m, (0, 0, -end + 0.2), (0, 0, -1), [(0, R), (0.06, R + 0.005)], "straw", 24)
    if k == 4:
        lathe(m, (0, 0, -end + 0.22), (0, 0, -1), [(0, R + 0.006), (0.03, R + 0.006)], "tide", 24)
    return m


def gun_mk(k):
    """On the gun arm: the barrels' jacket, and what the receiver grows."""
    m = Mesh()
    c = lambda a, r, z: V(GX + math.cos(a) * r, GY + math.sin(a) * r, z)
    R, z1, n = {2: (0.25, -1.56, 4), 3: (0.3, -1.6, 12), 4: (0.33, -1.66, 8)}[k]
    z0 = -1.08
    # Rings and the bars between them, the barrels turning inside.
    lathe(m, (GX, GY, z0 + 0.04), (0, 0, -1), [(0, 0.22), (0.02, R + 0.03), (0.1, R + 0.03), (0.1, R - 0.04)], "paint" if k < 4 else "wet", 28, caps=False)
    lathe(m, (GX, GY, z1 + 0.08), (0, 0, -1), [(0, R - 0.04), (0, R + 0.02), (0.1, R + 0.02), (0.1, R - 0.04), (0, R - 0.04)], "frame" if k < 4 else "wet", 28, caps=False)
    for i in range(n):
        a = math.pi / 4 + i * 2 * math.pi / n
        if k == 2:
            cylinder(m, c(a, R - 0.01, z0), c(a, R - 0.01, z1), 0.028, "gunmetal", 8)
        elif k == 3:
            # Radiator fins.
            d, t = V(math.cos(a), math.sin(a), 0), V(-math.sin(a), math.cos(a), 0)
            obox(m, V(GX, GY, (z0 + z1) / 2) + d * (R + 0.015), (t, d, V(0, 0, 1)), (0.014, 0.055, (z0 - z1) / 2 - 0.03), "gunmetal", bevel=0.008, tags={"bolts": False})
        else:
            # The water jacket: lit glass between steel ribs.
            d, t = V(math.cos(a), math.sin(a), 0), V(-math.sin(a), math.cos(a), 0)
            obox(m, V(GX, GY, (z0 + z1) / 2) + d * R, (t, d, V(0, 0, 1)), (0.05, 0.045, (z0 - z1) / 2 - 0.02), "wet", bevel=0.02, tags={"bolts": False})
            b = a + math.pi / n
            cylinder(m, c(b, R - 0.005, z0), c(b, R - 0.005, z1), 0.034, "tide", 8)
    # The receiver's cheek, and a heat sink down its top.
    cheek = [V(0.685, -0.74, -0.9), V(0.685, -0.74, -0.24), V(0.685, -0.4, -0.3), V(0.685, -0.4, -0.84)]
    if k >= 3:
        plate(m, clipped(cheek, 0.08), 0.05, "paint" if k == 3 else "wet", (1, 0, 0), tags={"hazard": True} if k == 3 else None)
        for z in np.linspace(-0.52, -0.04, 6) if k == 3 else np.linspace(-0.52, -0.04, 6):
            box(m, 0.22, 0.4, -0.3, -0.16, z - 0.014, z + 0.014, "gunmetal", bevel=0.004)
        # A second drum outside the first.
        lathe(m, (0.95, -0.6, 0.12), (1, 0, 0), [(0, 0.2), (0.02, 0.36), (0.2, 0.36), (0.23, 0.33), (0.23, 0.16), (0.27, 0.16)],
              ["frame", "paint" if k == 3 else "wet", "frame", "paint2", "frame"], 28, cap_tags={"boltcircle": (0.1, 6)})
        if k == 4:
            lathe(m, (1.176, -0.6, 0.12), (1, 0, 0), [(0, 0.25), (0.012, 0.25), (0.012, 0.21)], "tide", 28, caps=False)
            # Its hoses forward to the jacket.
            for y in (-0.44, -0.52):
                cylinder(m, (0.76, y, -0.2), (0.74, y, -1.0), 0.03, "rubber", 8)
                cylinder(m, (0.74, y, -1.0), (0.69, y, -1.1), 0.03, "rubber", 8)
    else:
        plate(m, clipped(cheek, 0.08), 0.04, "paint2", (1, 0, 0))
    # Armour under the barrels' collar.
    taper(m, "z", -0.5, -1.0 if k == 2 else -1.16, (0.24, 0.6, -0.92, -0.8), (0.3, 0.54, -0.9, -0.84), "paint2" if k < 4 else "wet", bevel=0.02)
    return m


# MARK: the rockets

PX, PY, PH = -0.57, -0.62, 0.36


def tube(m, c, r, depth=0.14, nose=True, mat="frame", sides=16):
    """A launch tube's mouth at c, facing -Z, standing a little proud, with a live rocket's nose in it."""
    c = V(*c)
    lathe(m, c + V(0, 0, 0.04), (0, 0, -1), [(0, r * 1.16), (0.075, r * 1.16), (0.085, r), (0.05, r)], mat, sides, caps=False)
    lathe(m, c, (0, 0, 1), [(-0.03, r), (depth, r)], "dark", sides, inside=True, caps=False)
    polygon(m, [c + V(math.cos(t) * r, math.sin(t) * r, depth) for t in np.linspace(0, 2 * np.pi, sides + 1)[:-1]], "dark", (0, 0, -1), "cap")
    lathe(m, c + V(0, 0, depth), (0, 0, -1), [(0, r * 0.86), (0.05, r * 0.86), (0.07, r * 0.8), (0.15, r * 0.4), (0.18, 0.0)],
          ["warhead", "dark", "nose", "nose"], 14, caps=False)


def face_block(m, x0, x1, y0, y1, z0, z1, nu, nv, r, mat, bezel):
    """A block of tubes: its box open at the mouths (z1), with the tubes' rims standing in a bezel."""
    box(m, x0, x1, y0, y1, z1 + 0.13, z0, mat, bevel=0.03)
    b = 0.05
    for a in ((x0, x1, y1 - b, y1), (x0, x1, y0, y0 + b), (x0, x0 + b, y0 + b, y1 - b), (x1 - b, x1, y0 + b, y1 - b)):
        box(m, *a, z1, z1 + 0.14, bezel, bevel=0.012, tags={"hazard": True, "bolts": False} if bezel == "paint" else {"bolts": False})
    for i in range(nu):
        for j in range(nv):
            cx = x0 + b + (x1 - x0 - 2 * b) * (i + 0.5) / nu
            cy = y0 + b + (y1 - y0 - 2 * b) * (j + 0.5) / nv
            c = V(cx, cy, z1 + 0.05)
            lathe(m, c + V(0, 0, 0.082), (0, 0, -1), [(0, r * 1.18), (0.1, r * 1.18), (0.115, r * 1.04)], "frame", 18, caps=False)
            ringz = c[2] - 0.033
            th = np.linspace(0, 2 * np.pi, 19)
            lathe(m, V(cx, cy, ringz), (0, 0, 1), [(0, r * 1.04), (0.05, r * 0.96), (0.105, r * 0.96)], "dark", 18, inside=True, caps=False)
            lathe(m, V(cx, cy, ringz + 0.1), (0, 0, -1), [(0, r * 0.96), (0.001, r * 0.8), (0.05, r * 0.8), (0.055, r * 0.74), (0.1, r * 0.6), (0.16, r * 0.26), (0.165, r * 0.12), (0.2, r * 0.1)],
                  ["dark", "warhead", "dark", "nose", "nose", "frame", "frame"], 14, caps=False)


def pod_cap():
    """Not bought: the pod's face under a lashed tarpaulin."""
    m = Mesh()
    x0, x1, y0, y1 = PX - PH - 0.015, PX + PH + 0.015, PY - PH - 0.015, PY + PH + 0.015
    taper(m, "z", -0.6, -0.99, (x0, x1, y0, y1), (x0 + 0.03, x1 - 0.03, y0 + 0.03, y1 - 0.03), "cloth", bevel=0.06)
    for z in (-0.68, -0.86):
        for a in ((x0 - 0.012, x1 + 0.012, y1 - 0.02, y1 + 0.012), (x0 - 0.012, x1 + 0.012, y0 - 0.012, y0 + 0.02), (x0 - 0.012, x0 + 0.02, y0, y1), (x1 - 0.02, x1 + 0.012, y0, y1)):
            box(m, *a, z - 0.018, z + 0.018, "rubber", bevel=0.006)
    for a in ((x0 + 0.02, x1 - 0.02, PY - 0.02, PY + 0.02), (PX - 0.02, PX + 0.02, y0 + 0.02, y1 - 0.02)):
        box(m, *a, -1.0, -0.96, "rubber", bevel=0.006)
    return m


def pod_mk(k):
    m = Mesh()
    body = "paint" if k < 4 else "wet"
    # The pod's own face, rebored for four big ones.
    face_block(m, PX - PH, PX + PH, PY - PH, PY + PH, -0.9, -1.1, 2, 2, 0.115, body, "paint" if k < 4 else "wet")
    if k == 4:
        for x in (PX - PH + 0.025, PX + PH - 0.025):
            seam(m, (x, PY - PH + 0.04, -1.1), (x, PY + PH - 0.04, -1.1), (0, 0, -1), 0.03)
    y1 = PY - PH - (0.03 if k < 4 else 0.09)     # (clear of the sword's root as it swings)
    if k >= 2:
        nu, nv = {2: (2, 1), 3: (2, 2), 4: (3, 2)}[k]
        w = {2: 0.34, 3: 0.36, 4: 0.45}[k]
        h = 0.34 if nv == 1 else 0.64
        # Slung under it: on two hangers.
        face_block(m, PX - w, PX + w, y1 - h, y1, 0.34, -1.04, nu, nv, 0.115, body, "paint" if k < 4 else "wet")
        for z in (-0.55, 0.1):
            box(m, PX - 0.3, PX + 0.3, y1 - 0.03, PY - PH + 0.04, z - 0.06, z + 0.06, "frame", bevel=0.015)
        # Where their fire goes out behind.
        for i in range(nu):
            for j in range(nv):
                cx = PX - w + 0.05 + (2 * w - 0.1) * (i + 0.5) / nu
                cy = y1 - h + 0.05 + (h - 0.1) * (j + 0.5) / nv
                lathe(m, (cx, cy, 0.3), (0, 0, 1), [(0, 0.1), (0.12, 0.125), (0.12, 0.1), (0.05, 0.08), (0.05, 0.0)],
                      ["heat", "frame", "dark", "dark"], 16, caps=False)
        for s in (-1, 1):
            x = PX + s * w
            q = [V(x, y1 - h + 0.05, -0.8), V(x, y1 - h + 0.05, 0.25), V(x, y1 - 0.05, 0.25), V(x, y1 - 0.05, -0.8)]
            plate(m, clipped(q, 0.08), 0.035, "paint2" if k < 4 else "wet", (s, 0, 0))
            if k == 4:
                seam(m, (x + s * 0.035, y1 - h / 2, -0.7), (x + s * 0.035, y1 - h / 2, 0.16), (s, 0, 0), 0.05)
        if k >= 3:
            # A rangefinder on the pod's inner shoulder.
            box(m, PX + 0.16, PX + 0.32, -0.26, -0.12, -0.98, -0.66, "frame", bevel=0.02)
            lathe(m, (PX + 0.24, -0.19, -0.98), (0, 0, -1), [(0, 0.05), (0.02, 0.05)], "lens", 14)
    return m


# MARK: the thrusters

NDIR = unit((0, -0.55, 1))
UPDIR = unit((0, -0.42, 1))


def bell(m, p0, d, r, L, glow=None):
    """A thruster: a collar, a heat-blued bell of petals, dark inside, ending L along d."""
    p0, d = V(*p0), unit(d)
    lathe(m, p0, d, [(0, r * 0.72), (L * 0.2, r * 0.76), (L * 0.2, r * 0.92), (L * 0.34, r * 0.92), (L * 0.34, r * 0.8), (L * 0.62, r * 0.9),
                     (L * 0.62, r * 0.97), (L, r), (L, r * 0.86), (L * 0.3, r * 0.6)],
          ["frame", "frame", "gunmetal", "gunmetal", "heat", "heat", "straw", "gunmetal", "dark"], 22, caps=False)
    q = p0 + d * L * 0.3
    lathe(m, q, d, [(0, r * 0.6), (0.004, r * 0.3), (0.008, 0.0)], ["dark", glow or "dark"], 18, caps=False)
    if glow:
        lathe(m, p0 + d * L * 0.7, d, [(0, r * 0.745), (L * 0.1, r * 0.775)], glow, 22, inside=True, caps=False)
    a = unit(np.cross(d, (0, 1, 0)))
    b = np.cross(d, a)
    for i in range(8):
        t = 2 * math.pi * (i + 0.5) / 8
        u = a * math.cos(t) + b * math.sin(t)
        obox(m, p0 + d * L * 0.8 + u * r * 1.0, (np.cross(d, u), u, d), (r * 0.1, 0.016, L * 0.2), "frame", bevel=0.006, tags={"bolts": False})
    return p0 + d * L


def boost_plug():
    """Not bought: covers over the two nozzles, and their red streamers."""
    m = Mesh()
    for s in (-1, 1):
        e = V(s * 0.4, 0.66, 1.08) + NDIR * 0.32
        lathe(m, e - NDIR * 0.05, NDIR, [(0, 0.24), (0.07, 0.245), (0.1, 0.2)], "primer", 20)
        obox(m, e + NDIR * 0.06 + V(0, -0.24, 0), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.035, 0.17, 0.006), "nose", bevel=0.002)
    return m


def boost_mk(k):
    m = Mesh()
    pts = {}
    glow = "tide" if k == 4 else None
    r = {1: 0.28, 2: 0.29, 3: 0.31, 4: 0.33}[k]
    for i, s in enumerate((-1, 1)):
        p0 = V(s * 0.4, 0.66, 1.08) + NDIR * 0.2
        pts["nozzle%d" % i] = bell(m, p0, NDIR, r, 0.42, glow)
    trim = {1: "paint", 2: "paint", 3: "paint", 4: "wet"}[k]
    if k >= 2:
        # Scoops down the pack's flanks.
        for s in (-1, 1):
            taper(m, "y", 0.95, 1.55, (min(s * 0.78, s * 0.86), max(s * 0.78, s * 0.86), 0.84, 1.14), (min(s * 0.74, s * 0.96), max(s * 0.74, s * 0.96), 0.82, 1.16), trim, bevel=0.03,
                  face_mats={"+y": "dark"})
    if k in (2, 4):
        # The middle one: a main engine in a fairing between the vents.
        taper(m, "z", 1.18, 1.5, (-0.3, 0.3, 0.98, 1.62), (-0.24, 0.24, 1.0, 1.42), trim, bevel=0.05)
        for x in (-0.12, 0.0, 0.12):
            box(m, x - 0.03, x + 0.03, 1.3, 1.6, 1.36 if False else 1.3, 1.46, "frame", bevel=0.01)
        pts["nozzle2"] = bell(m, (0, 1.2, 1.42), UPDIR, 0.31 if k == 2 else 0.34, 0.5, glow)
    if k >= 3:
        # Two engines on the pack's shoulders, breathing through scoops on top, with fins.
        for i, s in enumerate((-1, 1)):
            q = V(s * 0.6, 1.8, 0.86)
            lathe(m, q, UPDIR, [(0, 0.18), (0, 0.22), (0.06, 0.28), (0.5, 0.28), (0.62, 0.24)], ["frame", "frame", trim, "frame"], 22)
            lathe(m, q - UPDIR * 0.004, -UPDIR, [(0, 0.18), (0.001, 0.0)], "dark", 18, caps=False)
            for t in (0.16, 0.36):
                lathe(m, q + UPDIR * t, UPDIR, [(0, 0.285), (0.05, 0.285)], "frame" if k == 3 else "tide", 22, caps=False)
            pts["nozzle%d" % (i + 3)] = bell(m, q + UPDIR * 0.5, UPDIR, 0.33, 0.5, glow)
            # Pipes from the pack up into it.
            for x in (0.44, 0.76):
                cylinder(m, (s * x, 1.0, 1.24), (s * x, 1.5, 1.24), 0.045, "heat", 10)
                cylinder(m, (s * x, 1.5, 1.24), (s * x, 1.66, 1.16), 0.045, "straw", 10)
                lathe(m, (s * x, 0.97, 1.24), (0, 1, 0), [(0, 0.065), (0.06, 0.065)], "frame", 10)
            # The fin: up, out and back.
            o = [(1.5, 0.95), (1.82, 0.95), (2.1, 1.4), (2.16, 1.85), (1.9, 1.66), (1.6, 1.45)] if k == 3 else \
                [(1.45, 0.92), (1.85, 0.92), (2.16, 1.4), (2.3, 2.15), (1.95, 1.8), (1.6, 1.5)]
            tilt = 0.5 if k == 3 else 0.62
            pl = [V(s * (0.82 + tilt * max(y - 1.5, 0)), y, z) for y, z in o]
            n = unit(V(s * 1.0, -tilt, 0))
            base = V(s * 0.82, 1.5, 0)
            pl = [p - n * np.dot(p - base, n) for p in pl]
            for sg in (1, -1):
                plate(m, pl, 0.026, trim, n * sg, bevel=0.018)
            if k == 4:
                for sg in (1, -1):
                    a, b, c = (pl[1] * 0.55 + pl[0] * 0.45), (pl[2] * 0.62 + pl[4] * 0.38), (pl[3] * 0.6 + pl[4] * 0.2 + pl[2] * 0.2)
                    off = n * sg * 0.026
                    seam(m, a + off, b + off, n * sg, 0.04)
                    seam(m, b + off, c + off, n * sg, 0.034)
    return m, {a: bm.r3(b) for a, b in pts.items()}


# MARK: the sword

BLADE = {2: dict(tip=3.6, slide=0.6, hot="hotter"), 3: dict(tip=4.0, slide=1.2, hot="arc"), 4: dict(tip=4.3, slide=1.9, hot="tide")}


def blade_numbers(k):
    b = BLADE[k]
    return b["tip"], b["tip"] - 0.9, b["slide"], b["hot"]


def sword_sheath(k):
    """The outer blade, round its hinge (forward -Z, edge down): two cheeks, a hot edge, and the inner blade's slot."""
    m = Mesh()
    tip, Lo, slide, hot = blade_numbers(k)
    flat = "blade" if k < 4 else "wet"
    edge = -0.22
    deep = {2: 0.36, 3: 0.4, 4: 0.42}[k]
    o = [(0.2, -0.3), (0.2, -Lo + 0.1), (0.08, -Lo - 0.12), (edge, -Lo + 0.34), (edge, -0.3)]
    for s in (1, -1):
        plate(m, [(s * 0.04, y, z) for y, z in o], 0.03, flat, (s, 0, 0), bevel=0.02, tags={"bolts": False, "seams": False})
        # A fuller with its light.
        seam(m, (s * 0.07, 0.02, -0.62), (s * 0.07, 0.02, -Lo + 0.3), (s, 0, 0), 0.034 if k < 4 else 0.05, hot)
    # The edge: steel, then what cuts.
    for dy, half, mat in ((deep - 0.12, 0.034, "steel"), (deep - 0.05, 0.02, hot), (deep, 0.008, hot)):
        e = [(edge + 0.02, -0.46), (edge + 0.02, -Lo + 0.36), (-dy + 0.05 * (dy - 0.2), -Lo + 0.62), (-dy, -Lo + 0.8), (-dy, -0.56)]
        slabx(m, e, 0, half, mat, bevel=0.006, tags={"bolts": False, "seams": False})
    # The spine.
    box(m, -0.045, 0.045, 0.19, 0.24, -Lo + 0.15, -0.4, "frame" if k < 4 else "wet", bevel=0.012)
    n = {2: 6, 3: 6, 4: 7}[k]
    for i in range(n):
        z = -0.62 - i * (Lo - 1.0) / n
        if k == 2:
            slabx(m, [(0.23, z), (0.23, z - 0.14), (0.34, z - 0.01)], 0, 0.022, "steel", bevel=0.006)
        elif k == 3:
            # Electrodes.
            lathe(m, (0, 0.23, z), (0, 1, 0), [(0, 0.05), (0.03, 0.05), (0.03, 0.03), (0.1, 0.03), (0.1, 0.045), (0.13, 0.03)], ["frame", "frame", "copper", "copper", "copper"], 10)
            lathe(m, (0, 0.295, z), (0, 1, 0), [(0, 0.036), (0.02, 0.036)], hot, 10, caps=False)
        else:
            slabx(m, [(0.23, z), (0.23, z - 0.28), (0.3, z - 0.1), (0.34, z + 0.1), (0.28, z + 0.02)], 0, 0.024, "wet", bevel=0.012)
    # The root and its knuckle, as the first blade's.
    box(m, -0.09, 0.09, -0.35, 0.25, -0.46, -0.02, "frame" if k < 4 else "wet", bevel=0.025)
    taper(m, "z", -0.44, -0.6, (-0.1, 0.1, -deep - 0.02, 0.28), (-0.075, 0.075, -deep + 0.02, 0.24), "gunmetal", bevel=0.02)
    for s in (-1, 1):
        if k >= 3:
            seam(m, (s * 0.09, -0.24, -0.1), (s * 0.09, -0.24, -0.4), (s, 0, 0), 0.04, hot)
        lathe(m, (s * 0.1, 0, 0), (s, 0, 0), [(0, 0.075), (0.025, 0.065), (0.03, 0.04)], "steel", 20)
    lathe(m, (-0.1, 0, 0), (1, 0, 0), [(0, 0.13), (0.02, 0.15), (0.18, 0.15), (0.2, 0.13)], "frame", 28)
    return m


def sword_tip(k):
    """The inner blade, where it lies when the sword is folded; it slides out along -Z as it swings."""
    m = Mesh()
    tip, Lo, slide, hot = blade_numbers(k)
    d0 = Lo - slide - 0.25
    flat = "steel" if k < 4 else "wet"
    o = [(0.16, -d0), (0.16, -tip + 0.6), (0.02, -tip), (-0.16, -tip + 0.42), (-0.16, -d0)]
    slabx(m, o, 0, 0.03, flat, bevel=0.02, tags={"bolts": False, "seams": False})
    e = [(-0.1, -d0), (-0.1, -tip + 0.5), (0.0, -tip + 0.1), (0.06, -tip - 0.12), (-0.06, -tip + 0.12), (-0.205, -tip + 0.42), (-0.205, -d0)]
    slabx(m, e, 0, 0.011, hot, bevel=0.004, tags={"bolts": False, "seams": False})
    for s in (1, -1):
        seam(m, (s * 0.03, 0.04, -d0 - 0.1), (s * 0.03, 0.04, -tip + 0.5), (s, 0, 0), 0.03, hot, proud=-0.008)
    return m


# MARK: writing

def save_jpg(path, quality):
    Image.open(path).convert("RGB").save(path, quality=quality, optimize=True)


def write(name, mesh, size, ground, seed):
    folder = os.path.join(ROOT, "Assets", "models", name)
    if DRAFT:
        size = min(size, 512)
    # (The painter's own print shows it as it goes.)
    pivot, tris = bm.write(name, mesh, size, ground, seed)
    for kind in ("albedo", "orm"):
        save_jpg(os.path.join(folder, "%s_%s.jpg" % (name, kind)), 86)
    path = os.path.join(folder, name + "_emissive.jpg")
    gl = [k for k, ch in enumerate(mesh.charts) if ch.mat in GLOW]
    if not gl:
        if os.path.exists(path):
            os.remove(path)
        return pivot, tris
    cid, pos, *_ = bm.raster_uv(mesh, size)
    table = np.zeros((len(mesh.charts) + 1, 3))
    for k in gl:
        table[k] = GLOW[mesh.charts[k].mat]
    glow = table[cid]
    tide = np.isin(cid, [k for k in gl if mesh.charts[k].mat == "tide"])
    if tide.any():
        # Light through moving water: bright threads where ripples cross, over deep blue.
        q = pos[tide].astype(np.float64)
        warp = np.stack([bm.fbm(q, 5, 2, 70 + a) for a in range(3)], 1) * 0.09
        a = 1 - np.abs(bm.fbm(q + warp, 7, 2, 81))
        b = 1 - np.abs(bm.fbm(q - warp, 10, 2, 82))
        web = np.clip(np.maximum(a, b) * 1.5 - 0.62, 0, 1) ** 3
        glow[tide] = np.array([0.0, 0.035, 0.19]) + web[:, None] * np.array([0.02, 0.17, 0.2])
    glow, = bm.dilate([glow.astype(np.float32)], cid >= 0)
    img = Image.fromarray((np.clip(glow, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8))
    img.save(path, quality=88, optimize=True, subsampling=0)
    gp = os.path.join(folder, name + ".gltf")
    g = json.load(open(gp))
    mat = g["materials"][0]
    mat["emissiveTexture"] = {"index": 2}
    mat["emissiveFactor"] = [1.0, 1.0, 1.0]
    mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": STRENGTH}}
    g["textures"].append({"source": 2})
    g["images"].append({"uri": name + "_emissive.jpg"})
    g["extensionsUsed"] = ["KHR_materials_emissive_strength"]
    g["asset"]["generator"] = "Slipstream build_mech_standard_marks.py"
    json.dump(g, open(gp, "w"), separators=(",", ":"))
    return pivot, tris


def parts():
    """name: (maker, atlas, height of its joint, what it hangs on and when)."""
    P = {}

    def add(name, make, size, ground, on, feature, a, b=None, **kw):
        e = {"feature": feature, "from": a}
        if on:
            e["on"] = on
        if b is not None:
            e["to"] = b
        e.update(kw)
        P[name] = (make, size, ground, e)

    for k in (1, 2, 3, 4):
        top = None if k == 4 else k
        add("torso_%d" % k, lambda k=k: armor_torso(k), 1024, 3.15, "torso", "armor", k, top)
        if k >= 2:
            add("canopy_%d" % k, lambda k=k: armor_canopy(k), 512, 4.95, "canopy", "armor", k, top)
        for side, s, on in (("r", 1, "arm_gun"), ("l", -1, "arm_rockets")):
            add("pauldron_%s_%d" % (side, k), lambda k=k, s=s: armor_pauldron(k, s), 512, 4.5, on, "armor", k, top)
        add("thigh_%d" % k, lambda k=k: armor_thigh(k), 512, 2.8, "thigh", "armor", k, top)
        add("shin_%d" % k, lambda k=k: armor_shin(k), 512, 1.55, "shin", "armor", k, top)
        if k >= 2:
            add("pelvis_%d" % k, lambda k=k: armor_pelvis(k), 512, 2.8, "pelvis", "armor", k, top)
            add("gun_%d" % k, lambda k=k: gun_mk(k), 512, 4.5, "arm_gun", "cannon", k, top)
            add("barrels_%d" % k, lambda k=k: barrels_mk(k), 512, 3.95, "barrels", "cannon", k, top, replaces=True)
            add("sword_%d" % k, lambda k=k: sword_sheath(k), 1024, 4.0, "sword", "sword", k, top, replaces=True)
            add("sword_tip_%d" % k, lambda k=k: sword_tip(k), 512, 4.0, "sword" if PREVIEW else None, "sword", k, top)
        if k >= 3:
            add("foot_%d" % k, lambda k=k: armor_foot(k), 512, 0.25, "foot", "armor", k, top)
        add("pod_%d" % k, lambda k=k: pod_mk(k), 512, 4.5, "arm_rockets", "rockets", k, top)
        add("boost_%d" % k, lambda k=k: boost_mk(k), 512 if k < 3 else 1024, 3.15, "torso", "boost", k, top)
    add("pod_0", pod_cap, 256, 4.5, "arm_rockets", "rockets", 0, 0)
    add("boost_0", boost_plug, 256, 3.15, "torso", "boost", 0, 0)
    return P


def main():
    only = sys.argv[2:]
    path = os.path.join(ROOT, "Assets", "models", "mech_marks.json")
    old = json.load(open(path))["parts"] if os.path.exists(path) else {}
    out, total = {}, {}
    for i, (name, (make, size, ground, entry)) in enumerate(parts().items()):
        e = {"model": "mech_mk_" + name}
        if only and not any(name.startswith(o) for o in only) and name in old:
            e["pivot"], e["points"] = old[name]["pivot"], old[name].get("points")
        else:
            got = make()
            mesh, pts = got if isinstance(got, tuple) else (got, None)
            if name.startswith("sword_tip"):
                k = int(name[-1])
                tip, Lo, slide, hot = blade_numbers(k)
                pts = {"slide": [0.0, 0.0, round(-slide, 3)], "tip": [0.0, 0.02, round(-tip, 3)]}
            pivot, tris = write("mech_mk_" + name, mesh, size, ground, 200 + i)
            e["pivot"], e["points"] = bm.r3(pivot, 5), pts
        if not e["points"]:
            e.pop("points")
        e.update(entry)
        out[name] = e
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (n, json.dumps(e)) for n, e in out.items()) + "\n  }\n}\n")


if __name__ == "__main__":
    main()
