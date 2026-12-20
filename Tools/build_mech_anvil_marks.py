#!/usr/bin/env python3
"""Makes what the ANVIL wears as it is upgraded (Slipstream/Game/MechMarkLooks.swift): a walking forge. Its armour is
riveted oxide-red plate and black slag iron, then a double-horned anvil for a jaw, then the furnace behind it lit and
running molten orange in its seams; on the tide (Mk IV) the whole of it is quenched: wet, dark steel with sea-blue light
in the same channels, and fins.

    armor    hull_1..4, pauldron_1..4 (one for each arm), shin_1/3/4, thigh_2/4, pelvis_2/4
    cannon   cannon_2..4 on each fist: focusing claws round the emitter, coils round the fist, a radiator on top
    sword    hammer_1..4 on each fist: knuckle studs, then a pile-driver's hammer head on rods out of the knuckle block
             (no "on": MarkLooksAnvil.swift draws it, and drives it out along its rods in a punch)
    rockets  pod_0 (a blank cover until they are bought), pod_2..4: an outboard bank of tubes, then a top deck
    boost    jets_0 (caps until they are bought), jets_1..4: bells, side thrusters, stacks and fins

Usage: python3 -I Tools/build_mech_anvil_marks.py <project root> [part ...]   (none named: all). ANVIL_DRAFT=1 writes
small textures, for a quick look; ANVIL_HANG=1 hangs the hammers on the fists, to see them in a build without the Swift.

Geometry, atlas and painting are build_mech.py's and build_mech_anvil.py's own (imported). Needs numpy and Pillow.
Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech_anvil as A  # noqa: E402

bm = A.bm
lin, unit, span = A.lin, A.unit, A.span
hexa, taper, box, obox, lathe, cylinder, piston, vent = A.hexa, A.taper, A.box, A.obox, A.lathe, A.cylinder, A.piston, A.vent
polygon, ring_face, rib, sphere_dir, prism_z, place, Mesh = A.polygon, A.ring_face, A.rib, A.sphere_dir, A.prism_z, A.place, A.Mesh
DOME_C, DOME_R = A.DOME_C, A.DOME_R

# MARK: materials

bm.MATS["slag"] = (lin(44, 41, 40), 0.48, 0.3)       # black cast iron
bm.MATS["steel"] = (lin(112, 110, 108), 0.36, 0.85)   # worked, worn steel: the anvil's face, the hammers'
bm.MATS["blued"] = (lin(86, 84, 100), 0.3, 0.85)     # heat-blued pipe
bm.MATS["wet"] = (lin(24, 36, 46), 0.16, 0.5)        # quenched steel, wet
bm.MATS["ember"] = (lin(255, 130, 40), 0.3, 0.0)
bm.MATS["tide"] = (lin(20, 120, 190), 0.1, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
bm.PAINTED = ("paint", "paint2", "slag", "wet")
bm.PAD = 2  # many small pieces: less of the atlas spent between them
A.GLOW["ember"] = np.array([0.6, 0.1, 0.006])
A.GLOW["tide"] = np.array([0.006, 0.1, 0.32])


class Look:
    """What a mark is made of: its main plate, its second, and what glows in its seams (nothing until Mk III)."""
    def __init__(self, k):
        self.k = k
        # Red first; then blackened by its own furnace; then quenched.
        self.main = {3: "slag", 4: "wet"}.get(k, "paint")
        self.dark = {3: "paint", 4: "paint2"}.get(k, "slag")
        self.iron = "wet" if k == 4 else "slag"
        self.trim = "steel"
        self.glow = {3: "ember", 4: "tide"}.get(k)


# MARK: geometry

def ext(m, pts, c, up, out, thick, mat, bevel=0.02, **kw):
    """A plate `thick` out from a convex outline (across, up) in the plane through `c` square to `out`."""
    out, w = unit(out), -unit(out)
    v = unit(np.asarray(up, float) - out * np.dot(up, out))
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = np.cross(v, w), v, w, c
    sub = Mesh()
    prism_z(sub, pts, 0.0, -thick, mat, bevel=bevel, **kw)
    place(m, sub, M)


def rect(w, h):
    return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]


def channel(m, a, b, out, w, glow, rail=0.016, height=0.03):
    """A channel from a to b on a face looking `out`: two rails and, between them, its light (dark iron without)."""
    a, b, out = np.asarray(a, float), np.asarray(b, float), unit(out)
    t = unit(b - a)
    side = np.cross(t, out)
    half = np.linalg.norm(b - a) / 2
    mid = (a + b) / 2
    obox(m, mid + out * 0.006, (t, out, side), (half, 0.01, w / 2), glow or "dark", bevel=0, tags={"bolts": False})
    for s in (-1, 1):
        obox(m, mid + out * height / 2 + side * s * (w / 2 + rail / 2), (t, out, side), (half + 0.012, height / 2, rail / 2), "frame",
             bevel=0, tags={"bolts": False})


def rivets(m, a, b, n, out, r=0.026, mat="frame"):
    a, b, out = np.asarray(a, float), np.asarray(b, float), unit(out)
    for t in np.linspace(0, 1, n):
        lathe(m, a + (b - a) * t - out * 0.004, out, [(0, r), (r * 0.5, r * 0.8), (r * 0.75, 0.0)], mat, 8, caps=False)


def horn(m, p, d, r, length, mat, steps=4, curve=(0, 0, 0), ring=None, sides=12):
    """A horn from p along d, drawn out to a point and bending toward `curve`."""
    p, d, curve = np.asarray(p, float), unit(d), np.asarray(curve, float)
    pts = [p + d * length * t + curve * t * t for t in np.linspace(0, 1, steps + 1)]
    rs = [r * (1 - t) ** 0.8 + 0.008 for t in np.linspace(0, 1, steps + 1)]
    for k in range(steps):
        e = pts[k + 1] - pts[k]
        L = np.linalg.norm(e)
        lathe(m, pts[k], e, [(-0.01, rs[k]), (L, rs[k + 1])], mat, sides, caps=False)
    lathe(m, p - d * 0.02, d, [(0, r * 1.3), (0.06, r * 1.3), (0.06, r)], "frame", sides)
    if ring:
        lathe(m, p + d * 0.06, d, [(0, r * 1.12), (0.03, r * 1.1), (0.03, r * 0.9)], ring, sides, caps=False)


def nozzle(m, p0, d, r, length, glow=None, vanes=0, lit=0.58):
    """A thruster's bell from p0 along d: collar, heat-blued bell, a dark (or lit) throat. Its mouth's middle."""
    p0, d = np.asarray(p0, float), unit(d)
    lathe(m, p0, d, [(-0.04, r * 0.82), (0.06, r * 0.82), (0.06, r * 0.7), (length * 0.4, r * 0.74), (length * 0.4, r * 0.86),
                     (length * 0.52, r * 0.88), (length * 0.97, r * 1.06), (length, r * 1.06), (length, r * 0.93), (length * 0.62, r * 0.7)],
          ["frame", "frame", "gunmetal", "frame", "frame", "blued", "blued", "frame", "dark"], 20, caps=False)
    c = p0 + d * length * 0.62
    ax = unit(np.cross(d, [1.0, 0, 0]))
    ay = np.cross(d, ax)
    disc = lambda at, rad: [at + (ax * math.cos(t) + ay * math.sin(t)) * rad for t in np.linspace(0, 2 * np.pi, 17)[:-1]]
    polygon(m, disc(c, r * 0.72), "dark", d, "cap")
    if glow:
        polygon(m, disc(c + d * 0.006, r * lit), glow, d, "cap", {"glow_core": True})
    if vanes:
        lathe(m, c, d, [(0, r * 0.24), (length * 0.14, 0.0)], "gunmetal", 12, caps=False)
    for k in range(vanes):
        t = k * 2 * np.pi / vanes
        rad = ax * math.cos(t) + ay * math.sin(t)
        obox(m, c + d * 0.02 + rad * r * 0.46, (rad, d, np.cross(rad, d)), (r * 0.25, 0.02, 0.008), "frame", bevel=0, tags={"bolts": False})
    return p0 + d * length


def fin(m, pts, thick, mat, out=(1, 0, 0), bevel=0.012, glow=None):
    """A fin: a four-cornered plate (3D corners in order, the first two its root) `thick` through, perhaps lit down its leading edge."""
    q = [np.asarray(p, float) for p in pts]
    n = unit(np.cross(q[1] - q[0], q[3] - q[0]))
    cs = [q[0], q[1], q[3], q[2]]
    hexa(m, [p - n * thick / 2 for p in cs] + [p + n * thick / 2 for p in cs], mat, bevel=bevel)
    if glow:
        c = sum(q) / 4
        for s in (-1, 1):
            a = q[0] + (c - q[0]) * 0.3
            b = q[3] + (c - q[3]) * 0.22
            channel(m, a + n * s * thick / 2, b + n * s * thick / 2, n * s, 0.035, glow, rail=0.01, height=0.016)


# MARK: armour

def anvil_jaw(m, L):
    """The jaw: a double-horned anvil bolted to the chin, the furnace's mouths either side of its waist."""
    k = L.k
    w = {2: 0.5, 3: 0.58, 4: 0.6}[k]
    zf = {2: -1.0, 3: -1.1, 4: -1.12}[k]
    top = 0.47
    # Its face: a slab of worked steel on a thick table.
    taper(m, "y", 0.32, top - 0.05, (-w * 0.86, w * 0.86, zf + 0.07, -0.72), (-w, w, zf, -0.74), L.iron, bevel=0.03)
    taper(m, "y", top - 0.055, top, (-w * 0.99, w * 0.99, zf + 0.015, -0.76), (-w * 0.96, w * 0.96, zf + 0.04, -0.76), L.trim, bevel=0.014)
    # The waist, and the foot.
    taper(m, "y", 0.15, 0.335, (-w * 0.58, w * 0.58, zf + 0.12, -0.66), (-w * 0.5, w * 0.5, zf + 0.14, -0.7), L.iron, bevel=0.025)
    taper(m, "y", -0.01, 0.16, (-w * 0.98, w * 0.98, zf + 0.1, -0.56), (-w * 0.72, w * 0.72, zf + 0.12, -0.6), L.iron, bevel=0.035)
    rivets(m, (-w * 0.8, 0.05, zf + 0.098), (w * 0.8, 0.05, zf + 0.098), 7, (0, 0.1, -1), 0.028)
    # The horns, off the ends of its face, forward and up.
    for s in (-1, 1):
        horn(m, (s * (w - 0.07), 0.4, zf + 0.12), (s * 0.6, 0.2, -0.6), {2: 0.1, 3: 0.12, 4: 0.125}[k], {2: 0.34, 3: 0.44, 4: 0.48}[k],
             L.trim if k < 4 else "wet", curve=(0, {2: 0.2, 3: 0.3, 4: 0.36}[k], -0.04))
        # The furnace's mouths: a barred grate in each gap between face and foot.
        cx, hw = s * w * 0.72, w * 0.17
        box(m, *span(cx - hw, cx + hw), 0.155, 0.325, -0.86, -0.66, L.glow or "dark", bevel=0.01, tags={"bolts": False})
        for x in np.linspace(cx - hw * 0.8, cx + hw * 0.8, 3):
            box(m, x - 0.014, x + 0.014, 0.15, 0.33, -0.9, -0.84, "frame", bevel=0, tags={"bolts": False})
    if L.glow:
        # Struck hot: a line of light along the front of its face.
        channel(m, (-w * 0.8, 0.372, zf + 0.036), (w * 0.8, 0.372, zf + 0.036), (0, -0.5, -1), 0.034, L.glow, rail=0.012, height=0.02)


def crest(m, ths, hs, L):
    """A blade standing along the spine (at `ths`, `hs` high), lit at its root; on the tide, a fin."""
    c = DOME_C
    for a in range(len(ths) - 1):
        p = [c + (DOME_R + 0.08 + h) * sphere_dir(np.float64(t), np.float64(math.pi / 2)) for t, h in ((ths[a], 0), (ths[a + 1], 0), (ths[a + 1], hs[a + 1]), (ths[a], hs[a]))]
        if max(hs[a], hs[a + 1]) < 0.02:
            continue
        p[2] = p[2] + unit(p[2] - c) * 0.012
        p[3] = p[3] + unit(p[3] - c) * 0.012
        fin(m, p, 0.05, L.dark, bevel=0.008)


def canopy_marks(k):
    """On the canopy, and up and over with it: the roll cage's hoops round it and its spine down the crown, from the
    hoops back, over and behind its pilot's head (the first hoop is 70° up from their eyes), out of their view ahead; from Mk III the crest on the spine. The hoops end above the canopy's
    bottom rails, inside the line of the cheeks and the collar plates, which they swing past. Built where they sit shut,
    then moved to the hinge as the canopy is."""
    L, m = Look(k), Mesh()
    lo = A.CANOPY_PH[0] + 0.3
    for th in (1.2, 1.52) if k == 2 else (1.2, 1.38, 1.56):
        rib(m, DOME_C, DOME_R + 0.02, [(th, p) for p in np.linspace(lo, math.pi - lo, 8)], 0.075, 0.07, L.dark, 0.012)
    ths = np.linspace(1.2, A.BOW_TH - 0.06, 5)
    rib(m, DOME_C, DOME_R + 0.02, [(t, math.pi / 2) for t in ths], 0.16, 0.085, L.main, 0.016)
    if k >= 3:
        crest(m, ths, [0.0, 0.09, 0.12, 0.1, 0.0] if k == 3 else [0.0, 0.14, 0.2, 0.22, 0.0], L)
    return bm.shift(m, A.HINGE), {}


def hull_marks(k):
    L, m = Look(k), Mesh()
    # The brow, a heavy visor over the eyes.
    d = 1.0 + 0.03 * k
    # (Its top under the canopy's hub, which lifts off it.)
    taper(m, "y", 0.925, 1.06, (-0.6, 0.6, -d, -0.8), (-0.64, 0.64, -0.92, -0.74), L.dark, bevel=0.03)
    for s in (-1, 1):
        # Outer eye guards, down from the brow.
        hexa(m, [(s * 0.5, 0.52, -0.86), (s * 0.66, 0.6, -0.8), (s * 0.5, 0.95, -0.86), (s * 0.66, 0.95, -0.8),
                 (s * 0.5, 0.56, -0.95), (s * 0.64, 0.62, -0.9), (s * 0.5, 0.95, -0.98), (s * 0.64, 0.95, -0.92)], L.main, bevel=0.018)
        # Plates on the slanted cheeks, up either side of the canopy.
        out = unit((0, 0.22, -0.46))
        ext(m, rect(0.25, 0.46), (s * 0.81, 1.28, -0.685), (0, 1, 0), (0, out[1], out[2]), 0.07 + 0.015 * k, L.main if k > 1 else L.dark, bevel=0.025)
        c = np.array([s * 0.81, 1.28, -0.685]) + out * (0.07 + 0.015 * k)
        up = unit((0, 0.46, 0.22))
        rivets(m, c + up * 0.16 - np.array([0.08, 0, 0]), c + up * 0.16 + np.array([0.08, 0, 0]), 2, out)
        rivets(m, c - up * 0.16 - np.array([0.08, 0, 0]), c - up * 0.16 + np.array([0.08, 0, 0]), 2, out)
        if L.glow:
            channel(m, c - up * 0.13, c + up * 0.13, out, 0.04, L.glow)
        # A plate low on each flank, ahead of the arm.
        ext(m, [(-0.2, -0.1), (0.2, -0.1), (0.2, 0.1), (-0.14, 0.1)][::1], (s * 0.945, 0.53, -0.52), (0, 1, 0), (s, 0, 0), 0.04, L.dark, bevel=0.014)
    if k == 1:
        # A riveted bib on the chin.
        hexa(m, [(-0.5, 0.05, -0.72), (0.5, 0.05, -0.72), (-0.64, 0.37, -0.84), (0.64, 0.37, -0.84),
                 (-0.5, 0.05, -0.55), (0.5, 0.05, -0.55), (-0.64, 0.37, -0.7), (0.64, 0.37, -0.7)], "slag", bevel=0.03)
        rivets(m, (-0.55, 0.32, -0.825), (0.55, 0.32, -0.825), 7, (0, -0.35, -1), 0.03)
        return m, {}
    anvil_jaw(m, L)
    # The roll cage is on the canopy (`canopy_marks`), and swings up with it; behind the hinge, the spine runs on down the
    # armoured back, and from Mk III the crest with it.
    ths = np.linspace(A.ROLL_TH + 0.12, 2.3, 4)
    rib(m, DOME_C, DOME_R + 0.02, [(t, math.pi / 2) for t in ths], 0.16, 0.085, L.main, 0.016)
    if k >= 3:
        crest(m, ths, [0.0, 0.1, 0.08, 0.0] if k == 3 else [0.0, 0.18, 0.14, 0.0], L)
        for s in (-1, 1):
            # The collar: tall plates guarding the canopy's sides.
            q = [(s * 0.7, 1.46, -0.52), (s * 0.7, 1.46, 0.3), (s * 0.7, 1.66, 0.3), (s * 0.7, 1.76, -0.2)]
            fin(m, q, 0.08, L.main, bevel=0.02)
        channel(m, (-0.5, 1.0, -d + 0.027), (0.5, 1.0, -d + 0.027), (0, 0.45, -1), 0.028, L.glow, rail=0.012, height=0.02)
    if k == 4:
        # The waterline: a channel round the hull.
        for s in (-1, 1):
            channel(m, (s * 0.948, 0.43, -0.72), (s * 0.948, 0.43, 0.67), (s, 0, 0), 0.04, "tide")
            channel(m, (s * 0.64, 0.415, -0.83), (s * 0.88, 0.415, -0.83), (0, 0, -1), 0.04, "tide")
            channel(m, (s * 0.948, 0.48, 0.64), (s * 0.948, 0.95, 0.64), (s, 0, 0), 0.04, "tide")
    # The back of the deck: a slab with the furnace's slots in it.
    th = 0.06 + 0.02 * k
    box(m, -0.4, 0.4, 1.06, 1.44, 0.74, 0.75 + th, L.dark, bevel=0.03)
    for y in (1.16, 1.25, 1.34):
        channel(m, (-0.28, y, 0.75 + th), (0.28, y, 0.75 + th), (0, 0, 1), 0.036, L.glow, height=0.022)
    for s in (-1, 1):
        # And up the corners behind.
        ext(m, rect(0.2, 0.5), (s * 0.85, 0.72, 0.745), (0, 1, 0), (0, 0, 1), th, L.main, bevel=0.02)
        rivets(m, (s * 0.85, 0.54, 0.745 + th), (s * 0.85, 0.9, 0.745 + th), 3, (0, 0, 1))
    return m, {}


def pauldron(k, s):
    """On an upper arm (its right for s 1): the shoulder's cap and lames on the outside of the arm, then an anvil's horn."""
    L, m = Look(k), Mesh()
    g = 0.015 * (k - 1)
    taper(m, "x", s * 0.17, s * (0.43 + g), (-0.22 - g, 0.27, -0.33 - g, 0.33 + g), (-0.14, 0.2, -0.23, 0.23), L.main, bevel=0.045)
    lathe(m, (s * (0.42 + g), 0.03, 0), (s, 0, 0), [(0, 0.15), (0.03, 0.15), (0.05, 0.11)], "frame", 16, cap_tags={"boltcircle": (0.08, 6)})
    if k >= 2:
        taper(m, "y", -0.46, -0.12, (*span(s * 0.36, s * (0.5 + g)), -0.3, 0.3), (*span(s * 0.31, s * (0.46 + g)), -0.34, 0.34), L.dark, bevel=0.035)
        rivets(m, (s * (0.485 + g), -0.29, -0.2), (s * (0.485 + g), -0.29, 0.2), 4, (s, 0, 0))
        taper(m, "y", -0.68, -0.42, (*span(s * 0.38, s * (0.47 + g)), -0.2, 0.2), (*span(s * 0.35, s * (0.48 + g)), -0.28, 0.28), L.main, bevel=0.03)
        for z in (-0.2, 0.2):
            box(m, *span(s * 0.1, s * 0.4), -0.4, -0.32, z - 0.03, z + 0.03, "frame", bevel=0.01)
    if k >= 3:
        # A spiked rim, and the horn out of the cap's boss.
        horn(m, (s * (0.45 + g), 0.04, 0), (s, 0.1, -0.1), 0.12, 0.42 if k == 3 else 0.5, L.trim if k == 3 else "wet", curve=(0, 0.1, -0.06))
        channel(m, (s * (0.485 + g), -0.17, -0.26), (s * (0.485 + g), -0.17, 0.26), (s, 0.1, 0), 0.04, L.glow)
        for z in (-1, 1):
            channel(m, (s * 0.24, -0.1, z * (0.318 + g)), (s * 0.24, 0.16, z * (0.318 + g)), (s * 0.35, 0, z), 0.035, L.glow, height=0.022)
    return m, {}


def shin_marks(k):
    L, m = Look(k), Mesh()
    g = {1: 0.0, 3: 0.03, 4: 0.04}[k]
    # The knee: a faceted cap with a boss in front of the ball.
    hexa(m, [(-0.2, -0.26, -0.36), (0.2, -0.26, -0.36), (-0.26, 0.16, -0.3), (0.26, 0.16, -0.3),
             (-0.12, -0.22, -0.5 - g), (0.12, -0.22, -0.5 - g), (-0.17, 0.1, -0.46 - g), (0.17, 0.1, -0.46 - g)], L.dark if k == 1 else L.main, bevel=0.03)
    for s in (-1, 1):
        box(m, *span(s * 0.19, s * 0.41), -0.3, -0.22, -0.4, -0.15, "frame", bevel=0.015)
    # The greave over the shin's own plate.
    taper(m, "y", -0.84, -0.28, (-0.2, 0.2, -0.42 - g, -0.27), (-0.29, 0.29, -0.47 - g, -0.3), L.main if k == 1 else L.dark, bevel=0.035)
    for s in (-1, 1):
        rivets(m, (s * 0.21, -0.36, -0.458 - g), (s * 0.15, -0.76, -0.42 - g), 4, (0, -0.1, -1))
    if k >= 3:
        # Side plates, a spike off the knee, and the seam down the greave lit.
        for s in (-1, 1):
            taper(m, "x", s * 0.3, s * 0.47, (-0.82, -0.44, -0.3, 0.22), (-0.74, -0.48, -0.24, 0.16), L.main, bevel=0.03)
            channel(m, (s * 0.47, -0.7, -0.04), (s * 0.47, -0.52, -0.04), (s, 0, 0), 0.045, L.glow)
        channel(m, (0, -0.76, -0.43 - g), (0, -0.36, -0.462 - g), (0, -0.09, -1), 0.06, L.glow, rail=0.022)
        horn(m, (0, -0.05, -0.47 - g), (0, 0.35, -1), 0.09, 0.2 if k == 3 else 0.27, L.trim if k == 3 else "wet", steps=3, curve=(0, 0.07, 0))
    return m, {}


def thigh_marks(k):
    L, m = Look(k), Mesh()
    taper(m, "y", -0.5, -0.2, (-0.25, 0.25, -0.46, -0.28), (-0.22, 0.22, -0.41, -0.26), L.main, bevel=0.035)
    taper(m, "y", -0.72, -0.46, (-0.2, 0.2, -0.4, -0.28), (-0.25, 0.25, -0.44, -0.28), L.dark, bevel=0.03)
    rivets(m, (-0.17, -0.26, -0.42), (0.17, -0.26, -0.42), 3, (0, 0.15, -1))
    return m, {}


def pelvis_marks(k):
    L, m = Look(k), Mesh()
    for s in (-1, 1):
        # The skirts doubled, an anvil cut out of plate on each.
        hexa(m, [(-0.3, -0.36, s * 0.62), (0.3, -0.36, s * 0.62), (-0.35, 0.04, s * 0.58), (0.35, 0.04, s * 0.58),
                 (-0.27, -0.33, s * 0.71), (0.27, -0.33, s * 0.71), (-0.32, 0.0, s * 0.68), (0.32, 0.0, s * 0.68)], L.main, bevel=0.025)
        f = lambda y: 0.71 - (y + 0.33) * 0.09
        for w0, w1, y0, y1 in ((0.13, 0.2, -0.1, -0.05), (0.065, 0.065, -0.17, -0.1), (0.15, 0.08, -0.23, -0.17)):
            ext(m, [(-w0, y0 + 0.14), (w0, y0 + 0.14), (w1, y1 + 0.14), (-w1, y1 + 0.14)], (0, -0.14, s * (f(-0.14) - 0.006)), (0, 1, -s * 0.09), (0, 0.0, s), 0.03,
                L.glow or "steel", bevel=0.006, tags={"bolts": False})
        # Caps on the hip housings.
        taper(m, "y", 0.17, 0.3, (*span(s * 0.44, s * 0.66), -0.3, 0.3), (*span(s * 0.46, s * 0.62), -0.24, 0.24), L.dark, bevel=0.03)
    return m, {}


# MARK: fists

def claws(m, n, r0, r1, z0, z1, w, mat, tip, phase):
    """Focusing claws in a ring round the emitter, leaning in to their tips."""
    for k in range(n):
        t = phase + k * 2 * np.pi / n
        rad, tan = np.array([math.cos(t), math.sin(t), 0]), np.array([-math.sin(t), math.cos(t), 0])
        zm = z1 + (z0 - z1) * 0.3
        rm = r0 + 0.02
        p = lambda r, z, a, hw: rad * r + tan * a * hw + np.array([0, 0, z])
        hexa(m, [p(r0 - 0.035, z0, -1, w), p(r0 - 0.035, z0, 1, w), p(r0 + 0.05, z0, -1, w), p(r0 + 0.05, z0, 1, w),
                 p(rm - 0.03, zm, -1, w * 0.8), p(rm - 0.03, zm, 1, w * 0.8), p(rm + 0.045, zm, -1, w * 0.8), p(rm + 0.045, zm, 1, w * 0.8)], mat, bevel=0.012)
        hexa(m, [p(rm - 0.028, zm, -1, w * 0.7), p(rm - 0.028, zm, 1, w * 0.7), p(rm + 0.04, zm, -1, w * 0.7), p(rm + 0.04, zm, 1, w * 0.7),
                 p(r1 - 0.012, z1, -1, w * 0.3), p(r1 - 0.012, z1, 1, w * 0.3), p(r1 + 0.012, z1, -1, w * 0.3), p(r1 + 0.012, z1, 1, w * 0.3)], tip, bevel=0.006)


def coil(m, z0, z1, r, mat, glow):
    n = 24
    L = z0 - z1
    lathe(m, (0, 0, z0), (0, 0, -1), [(0, r - 0.05), (0.012, r), (L * 0.36, r), (L * 0.36, r - 0.016), (L * 0.64, r - 0.016), (L * 0.64, r), (L - 0.012, r), (L, r - 0.05)],
          [mat, mat, glow, glow, glow, mat, mat], n)


def cannon_marks(k):
    L, m = Look(k), Mesh()
    glow = "tide" if k == 4 else "plasma"
    if k == 2:
        claws(m, 3, 0.335, 0.26, -1.18, -1.46, 0.06, "steel", "gunmetal", math.pi / 2)
        coil(m, -0.6, -0.7, 0.455, "slag", glow)
    else:
        claws(m, 6, 0.345, 0.21, -1.16, -1.54, 0.055, "steel" if k == 3 else "wet", "gunmetal" if k == 3 else "tide", math.pi / 6)
        coil(m, -0.6, -0.7, 0.47, "slag" if k == 3 else "wet", glow)
        coil(m, -1.1, -1.2, 0.45, "slag" if k == 3 else "wet", glow)
    # The radiator: plates standing on the fist's back, its heat lit at their roots.
    h = {2: 0.12, 3: 0.24, 4: 0.28}[k]
    xs = np.linspace(-0.16, 0.16, 5) + 0.035
    xs = xs[:-1] if k == 2 else np.linspace(-0.18, 0.18, 6)
    for x in xs:
        fin(m, [(x, 0.33, -1.06), (x, 0.33, -0.72), (x * 1.25, 0.35 + h, -0.62), (x * 1.25, 0.35 + h * 0.75, -0.94)], 0.022, "slag" if k < 4 else "wet", bevel=0.005)
    if k >= 3:
        box(m, -0.2, 0.2, 0.33, 0.375, -1.07, -0.71, glow, bevel=0.005, tags={"bolts": False})
    # Feeds: heavier pipes along the top of the forearm.
    if k >= 3:
        for s in (-1, 1):
            A.hose(m, (s * 0.15, 0.2, -0.14), (s * 0.24, 0.34, -0.24), (s * 0.24, 0.34, -0.42), (s * 0.2, 0.3, -0.6), 0.045, 6, "blued")
    return m, {}


def hammer(k):
    """The punch: under the emitter, on the knuckle block (y -0.58 to -0.35, z -0.64 to -1.16)."""
    L, m = Look(k), Mesh()
    if k == 1:
        box(m, -0.24, 0.24, -0.56, -0.37, -1.23, -1.1, "slag", bevel=0.025)
        for x in (-0.15, 0.0, 0.15):
            hexa(m, [(x - 0.06, -0.53, -1.22), (x + 0.06, -0.53, -1.22), (x - 0.06, -0.4, -1.22), (x + 0.06, -0.4, -1.22),
                     (x - 0.02, -0.49, -1.4), (x + 0.02, -0.49, -1.4), (x - 0.02, -0.45, -1.4), (x + 0.02, -0.45, -1.4)], "steel", bevel=0.01)
        return m, {}
    w = {2: 0.27, 3: 0.34, 4: 0.36}[k]
    y0, y1 = {2: -0.7, 3: -0.8, 4: -0.82}[k], -0.37
    z0, z1 = -1.24, {2: -1.5, 3: -1.62, 4: -1.66}[k]
    cy, hh = (y0 + y1) / 2, (y1 - y0) / 2
    # The head: an eight-sided sledge, its striking face of worn steel.
    def octagon(a, b, c):
        return [(-a + c, -b), (a - c, -b), (a, -b + c), (a, b - c), (a - c, b), (-a + c, b), (-a, b - c), (-a, -b + c)]
    sub = Mesh()
    prism_z(sub, octagon(w, hh, 0.07), z0, z1 + 0.1, L.iron, bevel=0.03)
    prism_z(sub, octagon(w * 1.06, hh * 1.06, 0.08), z1 + 0.12, z1, "steel", bevel=0.03)
    if L.glow:
        zm = (z0 + z1 + 0.1) / 2
        prism_z(sub, octagon(w + 0.008, hh + 0.008, 0.07), zm + 0.035, zm - 0.035, L.glow, bevel=0.006)
        for z in (zm + 0.05, zm - 0.05):
            prism_z(sub, octagon(w + 0.02, hh + 0.02, 0.075), z + 0.018, z - 0.018, "frame", bevel=0.006)
    place(m, sub, bm.translate(0, cy, 0))
    # Its face toothed like a tenderizer.
    if k >= 3:
        for x in (-0.21, -0.07, 0.07, 0.21):
            for y in (cy - 0.07, cy + 0.07):
                z2, b = z1 - (0.09 if k == 3 else 0.13), 0.052
                hexa(m, [(x - b, y - b, z1 + 0.01), (x + b, y - b, z1 + 0.01), (x - b, y + b, z1 + 0.01), (x + b, y + b, z1 + 0.01),
                         (x - 0.01, y - 0.01, z2), (x + 0.01, y - 0.01, z2), (x - 0.01, y + 0.01, z2), (x + 0.01, y + 0.01, z2)], "steel", bevel=0)
    if k == 4:
        # Fins back from its cheeks.
        for s in (-1, 1):
            fin(m, [(s * w, cy - 0.1, -1.3), (s * w, cy + 0.1, -1.3), (s * (w + 0.1), cy + 0.06, -0.98), (s * (w + 0.12), cy - 0.02, -0.95)], 0.03, "wet")
    # Its rods, through the knuckle block, and the ram's cylinders behind.
    for s in (-1, 1):
        cylinder(m, (s * 0.13, -0.46, -1.26), (s * 0.13, -0.46, -0.5), 0.05, "chrome", 12)
        lathe(m, (s * 0.13, -0.46, -0.52), (0, 0, 1), [(0, 0.075), (0.18, 0.075), (0.2, 0.05)], "frame", 12)
    box(m, -0.24, 0.24, -0.52, -0.4, -0.56, -0.5, "slag", bevel=0.015)
    return m, {}


# MARK: rockets

def tube(m, c, cell, r, glow=None, nose=0.0):
    c = np.asarray(c, float)
    ring_face(m, c, cell / 2, r, 14, "frame", (0, 0, -1))
    lathe(m, c, (0, 0, 1), [(0, r), (0.14, r)], "dark", 14, inside=True, caps=False)
    if glow:
        lathe(m, c, (0, 0, -1), [(0, r * 1.12), (0.01, r * 1.1), (0.01, r)], glow, 14, caps=False)
    polygon(m, [c + np.array([math.cos(t) * r, math.sin(t) * r, 0.14]) for t in np.linspace(0, 2 * np.pi, 15)[:-1]], "dark", (0, 0, -1), "cap")
    lathe(m, c + np.array([0, 0, 0.1]), (0, 0, -1), [(0, r * 0.82), (0.06 + nose, r * 0.8), (0.12 + nose, r * 0.35), (0.14 + nose, 0.0)], "warhead", 12, caps=False)


def bank(m, x0, x1, y0, y1, z0, z1, cols, rows, main, glow=None, nose=0.0):
    """A box of tubes with a striped bezel: its back at z0, its face at z1."""
    x0, x1 = span(x0, x1)
    box(m, x0, x1, y0, y1, z1 + 0.12, z0, main, bevel=0.03)
    b = 0.045
    for r in ((x0, x1, y1 - b, y1), (x0, x1, y0, y0 + b), (x0, x0 + b, y0 + b, y1 - b), (x1 - b, x1, y0 + b, y1 - b)):
        box(m, *r, z1, z1 + 0.14, main, bevel=0.01, tags={"hazard": True, "bolts": False} if not glow or glow == "ember" else {"bolts": False})
    cw, ch = (x1 - x0 - 2 * b) / cols, (y1 - y0 - 2 * b) / rows
    cell = min(cw, ch)
    xm, ym = (x0 + x1) / 2, (y0 + y1) / 2
    box(m, x0 + b * 0.5, x1 - b * 0.5, y0 + b * 0.5, y1 - b * 0.5, z1 + 0.034, z1 + 0.13, "frame", bevel=0.004, tags={"bolts": False}, skip=())
    for i in range(cols):
        for j in range(rows):
            tube(m, (xm + (i - (cols - 1) / 2) * cw, ym + (j - (rows - 1) / 2) * ch, z1 + 0.03), cell * 0.98, cell * 0.39, glow if glow == "tide" else None, nose)


def pod_marks(k, s):
    m = Mesh()
    L = Look(max(k, 1))
    if k == 0:
        # Not bought: a blank cover bolted over its tubes.
        taper(m, "z", -0.5, -0.575, (-0.345, 0.345, 0.155, 0.845), (-0.32, 0.32, 0.18, 0.82), "paint2", bevel=0.02)
        for a in (-1, 1):
            obox(m, (0, 0.5, -0.585), (unit((1, a, 0)), unit((-a, 1, 0)), (0, 0, 1)), (0.36, 0.035, 0.02), "frame", bevel=0.008, tags={"bolts": False})
        lathe(m, (0, 0.5, -0.59), (0, 0, -1), [(0, 0.1), (0.03, 0.1), (0.03, 0.06)], "frame", 16)
        return m, {}
    # A blast visor over its face.
    hexa(m, [(-0.42, 0.9, -0.3), (0.42, 0.9, -0.3), (-0.4, 0.95, -0.3), (0.4, 0.95, -0.3),
             (-0.44, 0.91, -0.66), (0.44, 0.91, -0.66), (-0.42, 0.95, -0.64), (0.42, 0.95, -0.64)], L.dark, bevel=0.015)
    # The outboard bank, on two arms.
    wide = 0.34 if k < 4 else 0.56
    x0 = 0.46
    for y in (0.3, 0.68):
        box(m, *span(s * 0.4, s * 0.5), y - 0.06, y + 0.06, -0.15, 0.3, "frame", bevel=0.015)
    bank(m, s * x0, s * (x0 + wide), 0.1, 0.9, 0.36, -0.5, 1 if k < 4 else 2, 3, L.main, L.glow)
    vent(m, (s * (x0 + wide / 2), 0.5, 0.36), (-1, 0, 0), (0, 1, 0), (0, 0, 1), wide - 0.1, 0.5, 5)
    xo = s * (x0 + wide)
    ext(m, rect(0.5, 0.5), (xo - s * 0.005, 0.5, -0.0), (0, 1, 0), (s, 0, 0), 0.035, L.dark, bevel=0.012,
        cap_tags={"stencil": [{"text": "09", "at": (xo + s * 0.03, 0.5, 0.0), "h": 0.2, "aspect": 0.62}]} if k == 2 else None)
    if L.glow:
        for z in (-0.18, 0.18):
            channel(m, (xo + s * 0.03, 0.32, z), (xo + s * 0.03, 0.68, z), (s, 0, 0), 0.035, L.glow)
    if k >= 3:
        # The top deck: three heavy missiles, their noses out.
        bank(m, -0.4, 0.4, 0.945, 1.245, 0.3, -0.5, 3, 1, L.main, L.glow, nose=0.1)
        taper(m, "y", 1.23, 1.275, (-0.3, 0.3, -0.25, 0.22), (-0.26, 0.26, -0.2, 0.18), L.dark, bevel=0.012)
        channel(m, (-0.28, 1.1, 0.3), (0.28, 1.1, 0.3), (0, 0, 1), 0.05, L.glow)
        for a in (-1, 1):
            box(m, *span(a * 0.39, a * 0.43), 0.82, 1.02, -0.2, 0.2, "frame", bevel=0.01)
    if k == 4:
        # A swept fin on the outboard corner.
        fin(m, [(xo - s * 0.08, 0.88, -0.2), (xo - s * 0.08, 0.88, 0.34), (xo + s * 0.1, 1.26, 0.62), (xo + s * 0.08, 1.24, 0.42)], 0.045, "wet", glow="tide")
    return m, {}


# MARK: thrusters

def jets(k):
    """On the hull's back: its own nozzles are at (+-0.36, 0.86, 0.95), 0.22 long, r 0.16, down and back."""
    L, m, pts = Look(max(k, 1)), Mesh(), {}
    d = unit((0, -0.35, 1))
    if k == 0:
        for s in (-1, 1):
            p = np.array([s * 0.36, 0.86, 0.95]) + d * 0.19
            lathe(m, p, d, [(0, 0.175), (0.05, 0.175), (0.07, 0.15)], "paint2", 18, cap_tags={"hazard": True})
        return m, pts
    glow = {1: "ember", 2: "ember", 3: "ember", 4: "tide"}[k]
    vanes = 8 if k >= 3 else 0
    lit = {1: 0.3, 2: 0.4}.get(k, 0.58)
    r, length = {1: (0.215, 0.4), 2: (0.23, 0.45), 3: (0.27, 0.56), 4: (0.28, 0.6)}[k]
    exits = []
    for s in (-1, 1):
        p = np.array([s * 0.36, 0.86, 0.96])
        box(m, *span(s * 0.14, s * 0.58), 0.68, 1.04, 0.95, 1.03, L.dark, bevel=0.025)
        exits.append(nozzle(m, p, d, r, length, glow, vanes, lit))
    if k >= 2:
        r2, l2 = {2: (0.15, 0.4), 3: (0.185, 0.5), 4: (0.2, 0.55)}[k]
        for s in (-1, 1):
            # A side thruster low on each back corner, in a faired housing with an intake ahead.
            c = np.array([s * 0.8, 0.5, 0.82])
            obox(m, c + np.array([0, 0, 0.02]), ((1, 0, 0), np.cross(d, [1.0, 0, 0]), d), (r2 * 1.05, r2 * 1.05, 0.16), L.main, bevel=0.04)
            exits.append(nozzle(m, c + d * 0.17, d + np.array([s * 0.12, 0, 0]), r2, l2, glow, vanes, lit))
            if k >= 3:
                # Hot-rod stacks up through the deck, swept back and out: two a side.
                for x, h in ((0.5, 0.5), (0.63, 0.4)):
                    a = np.array([s * x, 1.42, 0.55])
                    e = unit((s * 0.12, 1, 0.5))
                    lathe(m, a, e, [(0, 0.085), (0.06, 0.085), (0.06, 0.055), (h * 0.5, 0.055), (h * 0.5, 0.068), (h * 0.95, 0.068), (h, 0.062), (h, 0.05), (h - 0.1, 0.045)],
                          ["frame", "frame", "blued", "frame", "blued" if k == 3 else "wet", "frame", "frame", "dark"], 12, caps=False)
                    b = a + e * (h - 0.1)
                    lathe(m, b, e, [(0, 0.046), (0.004, 0.0)], glow, 12, caps=False)
                    for j in range(3):
                        lathe(m, a + e * h * (0.58 + j * 0.12), e, [(0, 0.071), (0.02, 0.071)], glow, 12, caps=False)
            # A fin, swept back off the housing.
            hgt = {2: 0.42, 3: 0.75, 4: 0.95}[k]
            root = np.array([s * 0.86, 0.62, 0.82])
            q = [root + (0, 0, -0.04), root + (0, 0, 0.3), root + (s * 0.22, hgt, 0.3 + hgt * 0.62), root + (s * 0.2, hgt * 0.96, 0.12 + hgt * 0.55)]
            q = [np.asarray(v, float) for v in q]
            fin(m, q, 0.06, L.main if k < 4 else "wet", bevel=0.014, glow=L.glow)
    if k == 4:
        # The turbine in the middle.
        box(m, -0.26, 0.26, 0.4, 0.72, 0.97, 1.06, "paint2", bevel=0.03)
        exits.append(nozzle(m, (0, 0.53, 1.02), d, 0.2, 0.5, glow, vanes))
    for i, e in enumerate(exits):
        pts["n%d" % i] = [float(v) for v in e]
    return m, pts


# MARK: all of it

PARTS = []


def part(name, maker, size, ground, seed, on, feature, lo, hi=None, side=None):
    PARTS.append((name, maker, size, ground, seed, on, feature, lo, hi, side))


SIDES = (("r", 1, "right"), ("l", -1, "left"))
for k in (1, 2, 3, 4):
    to = None if k == 4 else k
    part("hull_%d" % k, lambda k=k: hull_marks(k), 1024 if k > 1 else 512, 2.62, 130 + k, "hull", "armor", k, to)
    if k > 1:
        part("canopy_%d" % k, lambda k=k: canopy_marks(k), 512, 4.5, 135 + k, "canopy", "armor", k, to)
    for tag, s, side in SIDES:
        part("pauldron_%d%s" % (k, tag), lambda k=k, s=s: pauldron(k, s), 512, 3.62, 140 + k, "upper_arm", "armor", k, to, side)
    part("hammer_%d" % k, lambda k=k: hammer(k), 512, 2.8, 150 + k, None, "sword", k, to)
    part("jets_%d" % k, lambda k=k: jets(k), 1024 if k > 2 else 512, 2.62, 160 + k, "hull", "boost", k, to)
    if k > 1:
        part("cannon_%d" % k, lambda k=k: cannon_marks(k), 512, 2.8, 170 + k, "fist", "cannon", k, to)
        for tag, s, side in SIDES:
            part("pod_%d%s" % (k, tag), lambda k=k, s=s: pod_marks(k, s), 1024 if k > 2 else 512, 4.14, 180 + k, "pod", "rockets", k, to, side)
part("pod_0", lambda: pod_marks(0, 1), 256, 4.14, 190, "pod", "rockets", 0, 0)
part("jets_0", lambda: jets(0), 256, 2.62, 191, "hull", "boost", 0, 0)
part("shin_1", lambda: shin_marks(1), 512, 1.27, 192, "shin", "armor", 1, 2)
part("shin_3", lambda: shin_marks(3), 512, 1.27, 193, "shin", "armor", 3, 3)
part("shin_4", lambda: shin_marks(4), 512, 1.27, 194, "shin", "armor", 4)
part("thigh_2", lambda: thigh_marks(2), 512, 2.12, 195, "thigh", "armor", 2, 2)
part("thigh_3", lambda: thigh_marks(3), 512, 2.12, 196, "thigh", "armor", 3, 3)
part("thigh_4", lambda: thigh_marks(4), 512, 2.12, 196, "thigh", "armor", 4)
part("pelvis_2", lambda: pelvis_marks(2), 512, 2.12, 197, "pelvis", "armor", 2, 2)
part("pelvis_3", lambda: pelvis_marks(3), 512, 2.12, 198, "pelvis", "armor", 3, 3)
part("pelvis_4", lambda: pelvis_marks(4), 512, 2.12, 198, "pelvis", "armor", 4)


def main():
    only = set(sys.argv[2:])
    path = os.path.join(A.ROOT, "Assets", "models", "anvil_marks.json")
    old = json.load(open(path))["parts"] if os.path.exists(path) else {}
    out, tris = {}, {}
    for name, maker, size, ground, seed, on, feature, lo, hi, side in PARTS:
        model = "anvil_mk_" + name
        if only and name not in only and name in old:
            out[name] = old[name]
        else:
            mesh, points = maker()
            if os.environ.get("ANVIL_DRAFT"):
                size = min(size, 512)
            bm.WEAR = 0.6 if lo == 4 else 1.0
            pivot, tris[name] = A.write(model, mesh, size, ground, seed)
            out[name] = {"model": model, "pivot": bm.r3(pivot, 5), "points": {n: bm.r3(v) for n, v in points.items()}}
        e = {k: out[name][k] for k in ("model", "pivot", "points")}
        if name.startswith("hammer") and os.environ.get("ANVIL_HANG"):
            on = "fist"
        if on:
            e["on"] = on
        e["feature"], e["from"] = feature, lo
        if hi is not None:
            e["to"] = hi
        if side:
            e["side"] = side
        out[name] = e
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (n, json.dumps(e)) for n, e in out.items()) + "\n  }\n}\n")
    if not only:
        both = lambda n: 2 if n.split("_")[0] in ("shin", "thigh", "hammer", "cannon") or n in ("pod_0",) else 1
        four = [p for p in PARTS if p[7] == 4]
        print("Mk IV: %d draws, %d triangles" % (sum(both(p[0]) for p in four), sum(both(p[0]) * tris[p[0]] for p in four)))


if __name__ == "__main__":
    main()
