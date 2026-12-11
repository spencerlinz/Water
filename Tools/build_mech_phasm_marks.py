#!/usr/bin/env python3
"""Makes what PHASM wears for its upgrades (Slipstream/Game/MechMarkLooks.swift): it molts. Each mark is an instar of the
same insect, a thing nearer the wraith it is turning into.

    armor    chitin: sharp overlapping scales shingled down its chest and thighs, spiked shoulders, then a cowl of scales
             round the neck, horns, and a mantis's scythes off the elbows of its climbing arms
    cannon   its revolver: a compensator, then a slab-sided shroud and vented rib, then a heavy octagonal barrel and a
             bayonet
    boost    solar wings off its back, a pair, then two, then three, veined in rift light; coils and spurs on its calves
    cloak    feelers on its head, and a tattered shroud of hexagonal mesh in two tails behind, longer each mark
    cluster  an abdomen: a tail from its hips whose segments are the grenades it carries, two to five

At Mk IV (on the tide) all the rift's violet turns to lit water, and every scale is rimmed with it.

Usage: python3 -I Tools/build_mech_phasm_marks.py <project root> [model ...]   (none named: all)
Writes Assets/models/phasm_mk_* and Assets/models/phasm_marks.json. Metres,
at the parts' scale, each model round the joint of the part it hangs on (the wings and the shroud round hinges of their
own on the torso, `WING_HINGE` and `SHROUD_HINGE`, as MarkLooksPhasm.swift has them). Original work, CC0.
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech_phasm as ph  # noqa: E402
from build_mech_phasm import ba, bm, sv  # noqa: E402

lin, unit, Mesh = bm.lin, bm.unit, bm.Mesh
polygon, lathe, box = bm.polygon, bm.lathe, bm.box

# The lights: the rift's violet, and the tide. (`ba.EMISSIVE_STRENGTH` times these, in the game.)
bm.MATS["rift"] = (lin(40, 16, 70), 0.2, 0.0)
bm.MATS["tide"] = (lin(8, 40, 70), 0.15, 0.0)
# Wet dark steel, and a honed edge.
bm.MATS["wet"] = (lin(26, 32, 42), 0.12, 0.85)
bm.MATS["honed"] = (lin(104, 110, 122), 0.36, 1.0)
bm.MAT_NAMES[:] = list(bm.MATS)
ba.GLOW["rift"] = np.array([0.085, 0.014, 0.27])
ba.GLOW["tide"] = np.array([0.005, 0.085, 0.23])

_glow_maps = ba.glow_maps


def glow_maps(mesh, size, maps):
    """As build_mech_anvil.py's, the tide's light rippled: water lit from under, not paint."""
    glow, lit = _glow_maps(mesh, size, maps)
    tide = np.isin(maps[0], [k for k, ch in enumerate(mesh.charts) if ch.mat == "tide"])
    if tide.any():
        p = maps[1][tide].astype(np.float64)
        a = 1 - np.abs(bm.fbm(p, 16, 2, 900)) * 2.6
        b = 1 - np.abs(bm.fbm(p + 3.7, 27, 2, 901)) * 2.6
        k = np.clip(np.maximum(a, b), 0, 1) ** 2
        glow[tide] *= (0.3 + 1.0 * k)[:, None]
    return glow, lit


ba.glow_maps = glow_maps

WING_HINGE = np.array([0.0, 0.64, 0.17])
SHROUD_HINGE = np.array([0.0, 0.40, 0.165])


def A(*v):
    return np.array(v, dtype=np.float64)


def mx(s, p):
    return A(s * p[0], p[1], p[2])


# MARK: shapes

def bez(a, c, b, t):
    return a * (1 - t) ** 2 + c * 2 * t * (1 - t) + b * t * t


def leaf(m, a, b, n, w, h, mat="solar2", ctrl=None, prof=(0.6, 1.0, 0.72, 0.0), glow=None, rim=0.006, lop=0.0, under="frame"):
    """A scale: a pointed blade from `a` to its tip `b`, bowed through `ctrl`, `w` wide, its outer face (toward `n`) two
    flats meeting at a ridge `h` proud. `lop` sweeps its widest part to one side. `glow`: rimmed with that light."""
    a, b, n = A(*a), A(*b), unit(n)
    c = (a + b) / 2 if ctrl is None else A(*ctrl)
    ts = np.linspace(0, 1, len(prof))
    C = [bez(a, c, b, t) for t in ts]
    secs = []
    for k, t in enumerate(ts):
        tan = unit((c - a) * (1 - t) + (b - c) * t)
        nn = unit(n - tan * np.dot(n, tan))
        s = np.cross(tan, nn)
        off = s * lop * w * math.sin(math.pi * t)
        hw = w / 2 * prof[k]
        secs.append((C[k] - s * hw + off, C[k] + nn * h * (0.35 + 0.65 * prof[k]) * (prof[k] > 0), C[k] + s * hw + off,
                     C[k] - nn * h * 0.4 * (prof[k] > 0), C[k], s, nn, tan))
    def face(pts, mt, out):
        q = []
        for p in pts:
            if not q or np.linalg.norm(p - q[-1]) > 1e-6:
                q.append(p)
        if len(q) > 2 and np.linalg.norm(q[0] - q[-1]) < 1e-6:
            q.pop()
        if len(q) > 2:
            polygon(m, q, mt, out)
    for k in range(len(secs) - 1):
        p, q = secs[k], secs[k + 1]
        for side, sg in ((0, -1), (2, 1)):
            face([p[side], p[1], q[1], q[side]], mat, p[6] + sg * p[5] * 0.6)
            face([p[side], p[3], q[3], q[side]], under, -p[6] + sg * p[5] * 0.6)
    p = secs[0]
    face([p[0], p[1], p[2], p[3]], "frame", -p[7])
    if glow:
        for k in range(len(secs) - 1):
            for g, lift, out in ((0.0016, 1, 1), (-0.0016, 1, -1)):
                pts = []
                for i, sd in ((k, -1), (k, 1), (k + 1, 1), (k + 1, -1)):
                    s = secs[i]
                    e = s[0] if sd < 0 else s[2]
                    tip = s[7] * (rim * 2.0) if prof[i] == 0 else 0
                    pts.append(e + s[5] * sd * rim * (1 if prof[i] > 0 else 0.15) + tip + s[6] * g)
                polygon(m, pts, glow, secs[k][6] * out)


def slabpoly(m, pts, thick, mat, n, rimmat="frame"):
    pts = np.asarray(pts, dtype=np.float64)
    n = unit(n)
    c = pts.mean(0)
    polygon(m, pts + n * thick / 2, mat, n)
    polygon(m, pts - n * thick / 2, mat, -n)
    for k in range(len(pts)):
        p, q = pts[k], pts[(k + 1) % len(pts)]
        polygon(m, [p + n * thick / 2, q + n * thick / 2, q - n * thick / 2, p - n * thick / 2], rimmat, (p + q) / 2 - c)


def whip(m, pts, r0, r1, mat, n=6, steps=10):
    """A tapering rod through three points (a quadratic curve)."""
    a, c, b = (A(*p) for p in pts)
    rings = []
    for t in np.linspace(0, 1, steps):
        tan = unit((c - a) * (1 - t) + (b - c) * t)
        x = np.cross(tan, (0, 0, 1) if abs(tan[2]) < 0.8 else (0, 1, 0))
        rings.append(ph.ring(bez(a, c, b, t), x, np.cross(tan, x), r0 + (r1 - r0) * t, r0 + (r1 - r0) * t, 2, 2, n))
    sv.loft(m, rings, mat)


def shard(m, c, axis, r, L, mat):
    """A crystal: a six-sided prism drawn to a point at both ends."""
    ax = unit(axis)
    x = unit(np.cross(ax, (0.3, 0.2, 1)))
    c = A(*c)
    rings = [ph.ring(c + ax * L * t, x, np.cross(ax, x), r * k, r * k, 2, 2, 6) for t, k in ((-0.5, 0.0), (-0.28, 1), (0.1, 1), (0.5, 0))]
    ph.facets(m, rings, mat)


def light(mark):
    return "tide" if mark >= 4 else "rift"


# MARK: armour

def armor_torso(mark):
    m = Mesh()
    g = "tide" if mark >= 4 else None
    # The shoulders: spikes out and up over each, one, two, then three to a side, each lying under the last.
    sp = {1: [(0.30, 0.86, 0.10, 0.085)], 2: [(0.40, 0.93, 0.13, 0.11), (0.35, 0.80, 0.16, 0.09)],
          3: [(0.50, 1.00, 0.15, 0.13), (0.46, 0.85, 0.18, 0.11), (0.33, 1.02, 0.12, 0.10)],
          4: [(0.60, 1.07, 0.17, 0.15), (0.56, 0.88, 0.20, 0.13), (0.40, 1.10, 0.13, 0.12)]}[mark]
    for s in (-1, 1):
        for k, (x, y, z, w) in enumerate(sp):
            a = mx(s, (0.13, 0.735 - 0.012 * k, 0.03 + 0.035 * k))
            b = mx(s, (x, y, z))
            leaf(m, a, b, mx(s, (-0.35, 1, -0.35)), w, 0.022, ctrl=mx(s, (0.7 * x + 0.03, 0.735, 0.02 + 0.4 * z)), mat="solar" if k == 0 else "solar2",
                 glow=g)
    # The chest: scales shingled down it either side of the keel, their points standing off it.
    if mark >= 2:
        rows = {2: 2, 3: 3, 4: 3}[mark]
        for r in range(rows):
            y = 0.71 - 0.135 * r
            zt = (-0.095, -0.135, -0.145)[r]
            stand = 0.035 + 0.012 * mark
            for s in (-1, 1):
                leaf(m, mx(s, (0.045, y, zt + 0.012)), mx(s, (0.098, y - 0.22, -0.145 - stand + 0.02 * r)), mx(s, (0.4, 0.25, -1)), 0.105, 0.022,
                     ctrl=mx(s, (0.085, y - 0.1, zt - 0.045)), glow=g)
            leaf(m, (0, y - 0.015, zt - 0.02), (0, y - 0.2, -0.17 - stand), (0, 0.2, -1), 0.07, 0.024, ctrl=(0, y - 0.1, zt - 0.045),
                 mat="solar", glow=g)
        # The flank: ribs swept back round the waist.
        for s in (-1, 1):
            for k in range(mark - 1):
                y = 0.335 - 0.07 * k
                leaf(m, mx(s, (0.09 - 0.02 * k, y, -0.04)), mx(s, (0.16 + 0.012 * mark - 0.012 * k, y - 0.10, 0.10)), mx(s, (1, 0.2, -0.3)), 0.05, 0.016,
                     ctrl=mx(s, (0.165 - 0.02 * k, y - 0.03, 0.0)), mat="solar")
    # The cowl: a ruff of scales up round the back of the neck and out, below the head's top.
    if mark >= 2:
        tips = {2: [(0.15, 1.02, 0.20)], 3: [(0.15, 1.10, 0.22), (0.28, 1.05, 0.20)],
                4: [(0.13, 1.17, 0.25), (0.25, 1.16, 0.24), (0.36, 1.06, 0.21)]}[mark]
        for s in (-1, 1):
            for k, t in enumerate(tips):
                leaf(m, mx(s, (0.05 + 0.03 * k, 0.77 - 0.01 * k, 0.115 - 0.02 * k)), mx(s, t), mx(s, (0.5 + 0.2 * k, 0.1, 1)), 0.1, 0.02,
                     ctrl=mx(s, (0.07 + 0.09 * k, 0.88, 0.19)), mat="solar" if k % 2 else "solar2", glow=g, under="solar2")
    # Spines down its back.
    if mark >= 3:
        for k, y in enumerate((0.72, 0.6, 0.48, 0.36)):
            leaf(m, (0, y, 0.165), (0, y - 0.04 + 0.02 * mark - 0.06, 0.25 + 0.02 * mark - 0.012 * k), (0, 1, 0.3), 0.05, 0.02, mat="frame",
                 ctrl=(0, y + 0.02, 0.22), glow=g)
    return m


def armor_head(mark):
    m = Mesh()
    g = "tide" if mark >= 4 else None
    # Mandibles, from the cheeks round to a point under the snout.
    for s in (-1, 1):
        leaf(m, mx(s, (0.06, 0.2, -0.04)), mx(s, (0.022, 0.1 - 0.01 * mark, -0.2 - 0.02 * mark)), mx(s, (1, -0.2, -0.3)), 0.05 + 0.005 * mark, 0.014,
             ctrl=mx(s, (0.095, 0.14, -0.13)), mat="honed", glow=None)
        # Horns swept up and back off the temples.
        tip = {2: (0.12, 0.43, 0.26), 3: (0.19, 0.53, 0.32), 4: (0.24, 0.64, 0.36)}[mark]
        leaf(m, mx(s, (0.05, 0.33, -0.02)), mx(s, tip), mx(s, (1, 0.35, -0.2)), 0.06 + 0.006 * mark, 0.022,
             ctrl=mx(s, (tip[0] * 0.95, 0.36, 0.17)), mat="solar", glow=g)
        if mark >= 3:
            t2 = {3: (0.16, 0.30, 0.24), 4: (0.21, 0.34, 0.30)}[mark]
            leaf(m, mx(s, (0.058, 0.26, 0.0)), mx(s, t2), mx(s, (1, 0.2, -0.3)), 0.055, 0.018, ctrl=mx(s, (t2[0], 0.24, 0.1)), glow=g)
    # A keel over the brow.
    leaf(m, (0, 0.375, 0.06), (0, 0.30, -0.2 - 0.012 * mark), (0, 1, -0.4), 0.07, 0.02, ctrl=(0, 0.405, -0.1), mat="solar2", glow=g)
    if mark >= 4:
        # A fin, as a fish's, low along the crown.
        for k in range(3):
            leaf(m, (0, 0.385, 0.0 + 0.04 * k), (0, 0.47 + 0.015 * k, 0.13 + 0.08 * k), (1, 0, 0), 0.045, 0.01, ctrl=(0, 0.43 + 0.01 * k, 0.02 + 0.05 * k),
                 mat="wet", glow=g, rim=0.005)
    return m


def armor_thigh(mark):
    m = Mesh()
    g = "tide" if mark >= 4 else None
    n = mark
    flare = 0.03 + 0.015 * mark
    for k in range(n):
        y = -0.1 - 0.46 * k / max(n - 1, 1) * (0.75 if n == 2 else 1)
        zf = -0.1 + 0.03 * k / n
        # Down the front, points forward; down the back, shorter.
        leaf(m, (0, y, zf + 0.008), (0, y - 0.26, zf - flare - 0.03), (0, 0.25, -1), 0.14 - 0.012 * k, 0.026, ctrl=(0, y - 0.1, zf - 0.035), mat="solar",
             glow=g if k % 2 == 0 else None)
        if mark >= 3:
            leaf(m, (0, y, 0.085 - 0.02 * k / n), (0, y - 0.2, 0.12 + flare * 0.7), (0, 0.25, 1), 0.1, 0.02, ctrl=(0, y - 0.1, 0.12))
    # Either side of it, lying close (the other leg is near).
    for s in (-1, 1):
        leaf(m, mx(s, (0.06, -0.11, -0.01)), mx(s, (0.088, -0.4, 0.0)), mx(s, (1, 0, 0)), 0.11, 0.012, ctrl=mx(s, (0.09, -0.22, -0.01)))
    return m




def armor_scythe(mark):
    """On the forearms of the climbing arms, which lie folded up its back: a mantis's scythe, back past the elbow on the
    side away from the upper arm."""
    m = Mesh()
    g = "tide" if mark >= 4 else None
    tip = {2: (0, 0.22, -0.17), 3: (0, 0.38, -0.24), 4: (0, 0.50, -0.30)}[mark]
    w = {2: 0.075, 3: 0.1, 4: 0.12}[mark]
    leaf(m, (0, -0.46, -0.04), tip, (1, 0, 0), w, 0.015, ctrl=(0, -0.08, -0.17 - 0.015 * mark), mat="honed", prof=(0.5, 0.95, 1.0, 0.75, 0.0), glow=g,
         under="honed", rim=0.007)
    for k in range(2 * mark - 3):
        y = -0.46 + 0.07 * k
        leaf(m, (0, y, -0.045), (0, y + 0.03, -0.11 - 0.006 * mark), (0, 1, 0), 0.028, 0.012, mat="frame")
    lathe(m, (0, -0.47, 0), (0, 1, 0), [(0, 0.052), (0.012, 0.056), (0.04, 0.056), (0.052, 0.052)], "frame", 10)
    return m


# MARK: gun

def pistol(mark):
    m = Mesh()
    by = ph.BORE_Y
    g = "tide" if mark >= 4 else None
    end = {1: -1.36, 2: -1.40, 3: -1.45, 4: -1.49}[mark]
    cr = {1: 0.076, 2: 0.096, 3: 0.118, 4: 0.126}[mark]
    # The compensator: baffles standing off a throat, so light shows between them.
    nb = {1: 2, 2: 3, 3: 3, 4: 4}[mark]
    z0 = -1.285 if mark > 1 else -1.262
    lathe(m, (0, by, z0), (0, 0, -1), [(0, ph.BARREL_R + 0.006), (z0 - end - 0.004, ph.BARREL_R + 0.006), (z0 - end, ph.BARREL_R - 0.004)], "blued", 20)
    lathe(m, (0, by, end + 0.001), (0, 0, -1), [(0, 0.034), (0.0025, 0.034), (0.0025, 0)], "dark", 14, caps=False)
    pitch = (z0 - end) / nb
    for k in range(nb):
        z = z0 - pitch * k
        grow = cr * (0.86 + 0.14 * (k + 1) / nb)
        lathe(m, (0, by, z), (0, 0, -1), [(0, grow - 0.012), (0.01, grow), (pitch * 0.55, grow), (pitch * 0.55 + 0.004, grow - 0.006)], "blued", 8,
              phase=math.pi / 8)
        if g:
            lathe(m, (0, by, z - pitch * 0.58), (0, 0, -1), [(0, ph.BARREL_R + 0.016), (pitch * 0.36, ph.BARREL_R + 0.016)], g, 16)
    # The front sight's blade stands clear over whatever's round the barrel: the rib under it stops short of the sights' line.
    if mark >= 2:
        hw = {2: 0.076, 3: 0.096, 4: 0.1}[mark]
        yt, yb = by + 0.066, {2: 0.262, 3: 0.232, 4: 0.225}[mark]
        zb, zf = -0.475, {2: -1.12, 3: -1.23, 4: -1.24}[mark]
        ch = hw * 0.55
        # The heavy barrel: slab sided, its corners cut, stepped down toward the muzzle.
        def sec(z, k=1.0):
            x, t, b = hw * k, by + (yt - by) * k, by - (by - yb) * k
            return [A(*p, z) for p in ((x, b + ch), (x, t - ch), (x - ch, t), (-x + ch, t), (-x, t - ch), (-x, b + ch), (-x + ch, b), (x - ch, b))]
        ph.facets(m, [sec(zb), sec(zb - 0.05, 1.0), sec((zb + zf) / 2, 0.98), sec(zf + 0.05, 0.9), sec(zf, 0.8)], "blued")
        # Cooling slots down each side.
        ns = {2: 4, 3: 6, 4: 6}[mark]
        for s in (-1, 1):
            for k in range(ns):
                z = zb - 0.11 - k * (zb - zf - 0.2) / ns
                L = (zb - zf - 0.2) / ns * 0.55
                d = hw * (1.0 if z > (zb + zf) / 2 else 0.97) + 0.001
                box(m, *ba.span(s * (d - 0.012), s * (d + 0.003)), by - 0.055, by + 0.012, z - L, z, g or "dark", bevel=0.0)
                sv.beam(m, (s * (d + 0.002), by - 0.07, z - L * 1.45), (s * (d + 0.002), by + 0.025, z - L * 1.2), 0.016, 0.016, "gunmetal", up=(s, 0, 0), bevel=0.003)
        # The vented rib.
        y0, y1 = yt - 0.006, 0.474
        nr = 7
        for k in range(nr):
            z = zb - 0.02 - k * (zb - zf - 0.08) / (nr - 1)
            box(m, -0.012, 0.012, y0, y1 - 0.006, z - 0.018, z + 0.018, "blued", bevel=0.002)
        box(m, -0.02, 0.02, y1 - 0.014, y1, zf + 0.02, zb + 0.0, "blued", bevel=0.003)
        if g:
            box(m, -0.006, 0.006, y1 - 0.004, y1 + 0.002, zf + 0.03, zb - 0.01, g, bevel=0.0)
    # Armour either side of the cylinder, standing off it: hooped plates with a window the chambers show through.
    if mark >= 2:
        cy, cz = ph.CYL_C[1], ph.CYL_C[2]
        rr = ph.CYL_R + 0.016
        for s in (-1, 1):
            bars = {2: (0.5, -0.5), 3: (0.62, 0.0, -0.62), 4: (0.62, 0.0, -0.62)}[mark]
            for a in bars:
                c = A(s * math.cos(a) * rr, cy + math.sin(a) * rr, 0)
                out = A(s * math.cos(a), math.sin(a), 0)
                sv.beam(m, c + A(0, 0, cz + 0.17), c + A(0, 0, cz - 0.23), 0.05, 0.016, "blued", up=out, bevel=0.005)
                if g:
                    sv.beam(m, c + out * 0.008 + A(0, 0, cz + 0.15), c + out * 0.008 + A(0, 0, cz - 0.2), 0.012, 0.004, g, up=out, bevel=0.0)
        # The straps that hold them, round the recoil shield and the frame's front.
        for z, r in ((cz + 0.165, rr + 0.002), (cz - 0.215, rr + 0.002)):
            for s in (-1, 1):
                for a0, a1 in ((-0.75, -0.25), (-0.25, 0.25), (0.25, 0.75)):
                    p = A(s * math.cos(a0) * r, cy + math.sin(a0) * r, z)
                    q = A(s * math.cos(a1) * r, cy + math.sin(a1) * r, z)
                    sv.beam(m, p, q, 0.03, 0.02, "gunmetal", up=A(s * math.cos((a0 + a1) / 2), math.sin((a0 + a1) / 2), 0), bevel=0.004)
                for a in (-0.75, 0.75):
                    p = A(s * math.cos(a) * r, cy + math.sin(a) * r, z)
                    sv.beam(m, p, A(s * 0.055, p[1] - 0.0, z + (0 if z > cz else -0.01)), 0.028, 0.02, "gunmetal", up=(0, 1, 0), bevel=0.004)
    # The bayonet under the muzzle: a long hooked blade.
    if mark >= 3:
        L = {3: 1.60, 4: 1.70}[mark]
        yb = {3: 0.232, 4: 0.225}[mark]
        box(m, -0.026, 0.026, yb - 0.045, yb + 0.02, -1.2, -0.98, "gunmetal", bevel=0.006)
        leaf(m, (0, yb - 0.02, -1.0), (0, yb + 0.015, -L), (1, 0, 0), 0.11 + 0.015 * (mark - 3), 0.016, ctrl=(0, yb - 0.10, -1.34), mat="honed", under="honed",
             prof=(0.5, 0.9, 1.0, 0.8, 0.0), glow=g, rim=0.006)
    return m


# MARK: blink

def wing(m, s, root, tip, drop, chord, n, g, spar=0.016, panels=5, bow=0.06, mark=1):
    """One wing: a spar from `root` to `tip`, hung with panels of solar cells along its trailing side (toward `drop`), each
    ending in a tooth, a vein of light between every two."""
    a, b = mx(s, root), mx(s, tip)
    d = mx(s, drop)
    n = mx(s, n)
    c = (a + b) / 2 + A(0, bow, 0) - mx(s, (bow * 0.8, 0, 0)) * 0.0
    whip(m, [a, c, b], spar, spar * 0.35, "gunmetal", 6, 9)
    tan = unit(b - a)
    d = unit(d - tan * np.dot(d, tan) * 0.6)
    nn = unit(np.cross(tan, d))
    if np.dot(nn, n) < 0:
        nn = -nn
    def ch(t):
        return chord * (0.55 + 1.1 * t) if t < 0.4 else chord * (0.99 - 1.2 * (t - 0.4))
    for k in range(panels):
        t0, t1 = 0.06 + 0.9 * k / panels, 0.06 + 0.9 * (k + 1) / panels
        p0, p1 = bez(a, c, b, t0), bez(a, c, b, t1)
        q0 = p0 + d * ch(t0) * 0.66 + tan * 0.012
        q1 = p0 + (p1 - p0) * 1.0 + d * ch(t1) + tan * 0.05
        slabpoly(m, [p0, p1, q1, q0], 0.009, "solar", nn)
        # The vein on the panel's edge, both faces.
        if g:
            for sg in (-1, 1):
                off = nn * sg * 0.0055
                w = 0.008 if g == "rift" else 0.011
                sv.beam(m, p0 + off + tan * 0.004, q0 + off + tan * 0.004, w, 0.003, g, up=nn * sg, bevel=0.0)
        if g and mark >= 3:
            for sg in (-1, 1):
                o = nn * sg * (spar * 0.8) + d * 0.004
                sv.beam(m, p0 + o, p1 + o, 0.006, 0.006, g, up=nn * sg, bevel=0.0)
        sv.beam(m, p1, q1 + (q1 - p1) * 0.12, 0.012, 0.014, "frame", up=nn, bevel=0.0)


WINGS = {
    # (root, tip, trailing way, chord, panels): right-hand ones, on the torso.
    1: [((0.07, 0.62, 0.185), (0.17, 1.00, 0.40), (0.1, -0.5, 1), 0.10, 3)],
    2: [((0.07, 0.66, 0.18), (0.44, 1.16, 0.46), (0.5, -0.9, 0.5), 0.2, 4)],
    3: [((0.07, 0.68, 0.18), (0.56, 1.36, 0.50), (0.6, -0.8, 0.5), 0.25, 5), ((0.07, 0.55, 0.19), (0.66, 0.92, 0.66), (0.3, -1, 0.4), 0.22, 4)],
    4: [((0.07, 0.70, 0.18), (0.60, 1.52, 0.50), (0.6, -0.8, 0.5), 0.29, 6), ((0.07, 0.60, 0.19), (0.84, 1.13, 0.64), (0.3, -1, 0.4), 0.27, 6),
        ((0.06, 0.48, 0.19), (0.66, 0.60, 0.78), (0.1, -1, 0.4), 0.23, 5)],
}


def boost_wings(mark):
    m = Mesh()
    g = light(mark)
    for root, tip, drop, chord, panels in WINGS[mark]:
        for s in (-1, 1):
            wing(m, s, root, tip, drop, chord, (0.3, 0.3, 1), g, spar=0.013 + 0.002 * mark, panels=panels, mark=mark)
            joint = mx(s, root)
            lathe(m, joint - A(s * 0.02, 0, 0.0), (s, 0, 0), [(0, 0.02 + 0.002 * mark), (0.05, 0.02 + 0.002 * mark)], "gunmetal", 10)
    # The rift's coil they grow from, on its spine.
    r = 0.045 + 0.006 * mark
    c = A(0, 0.62, 0.16)
    lathe(m, c, (0, 0.15, 1), [(0, r + 0.014), (0.03, r + 0.014), (0.045, r)], "frame", 12)
    lathe(m, c + A(0, 0.005, 0.04), (0, 0.15, 1), [(0, r * 0.85), (0.008, r * 0.85), (0.016, r * 0.5), (0.016, 0)], [g, g, "gunmetal"], 12, caps=False)
    for ch in m.charts:
        ch.pos = ch.pos - WING_HINGE
    return m


def boost_shin(mark):
    m = Mesh()
    g = light(mark)
    # Coils round the calf.
    for k in range(min(mark, 3)):
        y = -0.36 - 0.095 * k
        r = 0.084 - 0.012 * k
        zc = 0.005
        lathe(m, (0, y, zc), (0, -1, 0), [(0, r * 0.9), (0.006, r + 0.006), (0.014, r + 0.006), (0.018, r), (0.03, r), (0.034, r + 0.006), (0.042, r + 0.006),
                                          (0.048, r * 0.9)], ["frame", "frame", "frame", g, "frame", "frame", "frame"], 12)
    # Spurs off the back of it, down and away from the thigh it folds against.
    L0 = {1: 0.14, 2: 0.22, 3: 0.32, 4: 0.40}[mark]
    for k in range(min(mark, 3)):
        L = L0 * (1 - 0.27 * k)
        y = -0.36 - 0.095 * k
        for s in ((-1, 1) if mark >= 2 else (0,)):
            a = A(s * 0.035, y - 0.024, 0.07 - 0.012 * k)
            b = A(s * (0.06 + 0.012 * mark), y - 0.05 - L * 0.35, 0.09 + L)
            leaf(m, a, b, (s * 0.8, 1, 0.2), 0.06 + 0.006 * mark, 0.018, ctrl=(a + b) / 2 + A(0, 0.045, 0), mat="solar", glow="tide" if mark >= 4 else None, rim=0.006)
    return m


# MARK: cloak

def cloak_head(mark):
    m = Mesh()
    # Feelers: long and swept back, a bead of glass at the end of each.
    L = {1: 0.42, 2: 0.55, 3: 0.68, 4: 0.8}[mark]
    for s in (-1, 1):
        a, c, b = mx(s, (0.03, 0.365, -0.09)), mx(s, (0.1 + 0.08 * L, 0.36 + 0.62 * L, -0.12)), mx(s, (0.12 + 0.42 * L, 0.36 + 0.48 * L, 0.1 + 0.75 * L))
        lathe(m, a - A(0, 0.015, 0), c - a, [(0, 0.016), (0.03, 0.014)], "gunmetal", 8)
        whip(m, [a, c, b], 0.0085, 0.0035, "frame", 5, 14)
        for t in ((1.0,) if mark < 3 else (0.72, 1.0)):
            shard(m, bez(a, c, b, t), b - c, 0.014 + 0.002 * mark, 0.07 + 0.01 * mark, light(mark))
    return m


def hexes(m, P, cols, length, r, g, seed, fringe):
    """Two-sided hexagons over the sheet P(u, v) (metres across and down it): columns of them, each torn off at a length
    of its own, the last ones lit."""
    rng = np.random.default_rng(seed)
    dx, dy = 1.5 * r, math.sqrt(3) * r
    for c in range(cols):
        u = (c + 0.5) * dx
        torn = length * rng.uniform(0.62, 1.0)
        n = max(2, int(torn / dy))
        for i in range(n):
            v = (i + (0.5 if c % 2 else 0)) * dy
            f = v / length
            k = r * 0.94 * (1 - 0.35 * max(0, (i - n + 3) / 3))
            pts = np.array([P(u + math.cos(a) * k, v + math.sin(a) * k) for a in np.arange(6) * math.pi / 3])
            nrm = unit(np.cross(pts[2] - pts[0], pts[4] - pts[0]))
            last = i >= n - fringe
            hole = not last and 0 < i and rng.random() < 0.10 + 0.22 * f
            if hole:
                # A cell of it worn through: only its frame.
                ctr = pts.mean(0)
                for a in range(6):
                    p, q = pts[a], pts[(a + 1) % 6]
                    for sg in (-1, 1):
                        polygon(m, [p, q, ctr + (q - ctr) * 0.76, ctr + (p - ctr) * 0.76] + nrm * sg * 0.003, "frame", nrm * sg)
                continue
            mat = g if last else ("solar2" if rng.random() < 0.75 else "glass")
            for sg in (-1, 1):
                polygon(m, pts + nrm * sg * 0.003, mat if sg > 0 or last else "solar2", nrm * sg)


def cloak_shroud(mark):
    m = Mesh()
    g = light(mark)
    length = {1: 0.5, 2: 0.72, 3: 0.95, 4: 1.12}[mark]
    cols = {1: 4, 2: 5, 3: 5, 4: 6}[mark]
    r = 0.03
    W = cols * 1.5 * r
    for s in (-1, 1):
        def P(u, v):
            # Down its back, out behind its hips, spreading, with a fold in it.
            f = v / 1.1
            x = 0.09 + u * (0.78 + 0.35 * f) + 0.03 * f
            z = 0.175 + 0.10 * f + 0.30 * f * f + 0.016 * math.sin(u * 46 + 1.0) * (0.4 + f) - 0.10 * (u / 0.25) ** 2 * 0.3
            return A(s * x, 0.40 - v * (1 - 0.06 * f), z)
        hexes(m, P, cols, length, r, g, 40 + mark * 2 + s, 1 if mark < 3 else 2)
        # Its ribs, down the edges of it, barbed at the end.
        for u in (0.004, W * 0.5, W):
            end = length * (1.02 if u == W * 0.5 else 0.9)
            pts = [P(u, v) for v in np.linspace(-0.01, end, 8)]
            for p, q in zip(pts[:-1], pts[1:]):
                sv.beam(m, p, q, 0.012, 0.012, "gunmetal", up=(0, 0.2, 1), bevel=0.0)
            t = unit(pts[-1] - pts[-2])
            leaf(m, pts[-1] - t * 0.01, pts[-1] + t * (0.05 + 0.02 * mark), (0, 0.3, 1), 0.03, 0.01, mat="honed", under="honed")
        # The emitter it hangs from: a clasp and its prisms.
        sv.beam(m, P(-0.01, -0.005), P(W + 0.01, -0.005), 0.03, 0.028, "frame", up=(0, 1, 0), bevel=0.006)
        for k in range(mark):
            p = P(0.03 + (W - 0.05) * k / max(mark - 1, 1) if mark > 1 else W / 2, -0.012)
            shard(m, p + A(0, 0.015, 0.02), (s * 0.3, 1, 0.5), 0.014, 0.075, g)
    for ch in m.charts:
        ch.pos = ch.pos - SHROUD_HINGE
    return m


# MARK: cluster

def cluster_tail(mark):
    m = Mesh()
    n = {1: 2, 2: 3, 3: 4, 4: 5}[mark]
    g = "tide" if mark >= 4 else None
    # The abdomen: off the back of its hips, down and back and then curling up; every segment a grenade in its claw.
    p = A(0, 0.03, 0.10)
    box(m, -0.045, 0.045, -0.02, 0.075, 0.06, 0.11, "frame", bevel=0.008)
    ang = math.radians(-38)
    pitch = 0.2
    for k in range(n):
        d = A(0, math.sin(ang), math.cos(ang))
        q = p + d * pitch
        r = 0.088 - 0.004 * k
        up = A(0, d[2], -d[1])
        x = A(1, 0, 0)
        # The joint, then the grenade: end caps and two rows of bomblets round a core.
        lathe(m, p, d, [(0, 0.026), (0.03, 0.026)], "gunmetal", 8)
        lathe(m, p + d * 0.02, d, [(0, r * 0.55), (0.004, r * 0.8), (0.02, r * 0.8), (0.024, r * 0.5), (0.138, r * 0.5), (0.142, r * 0.8), (0.16, r * 0.8), (0.166, r * 0.5)],
              ["frame", "frame", "frame", "gunmetal", "frame", "frame", "frame"], 10)
        for row in range(2):
            for j in range(6):
                a = (j + 0.5 * row) * math.pi / 3
                o = x * math.cos(a) + up * math.sin(a)
                c = p + d * (0.06 + 0.044 * row) + o * r * 0.66
                ph.facets(m, [ph.ring(c + d * t * 0.026, o, np.cross(d, o), r * 0.36 * kk, r * 0.36 * kk, 2, 2, 6) for t, kk in ((-1, 0.45), (-0.4, 1), (0.4, 1), (1, 0.45))],
                          "solar2")
        # A dorsal scale over each, as an abdomen's.
        leaf(m, p + up * r * 0.9 + d * 0.005, q + up * (r + 0.045) + d * 0.02, up, 0.1 - 0.008 * k, 0.02, ctrl=(p + q) / 2 + up * (r + 0.05), mat="solar", glow=g)
        lathe(m, p + d * 0.17, d, [(0, r * 0.62), (0.022, r * 0.62)], g or "eye2", 8)
        p = q
        ang += math.radians(24)
    d = A(0, math.sin(ang), math.cos(ang))
    # The sting.
    leaf(m, p - d * 0.01, p + d * (0.12 + 0.02 * mark) + A(0, 0.04, 0), (1, 0, 0), 0.05, 0.016, ctrl=p + d * 0.08, mat="honed", under="honed", glow=g, rim=0.005)
    return m


bm.MATS["eye2"] = (lin(90, 30, 24), 0.3, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
ba.GLOW["eye2"] = np.array([0.25, 0.02, 0.01])

# MARK: the list

FITS = [
    # name, maker, the part it hangs on (None: MarkLooksPhasm.swift places it), feature, marks, atlas sizes, ground, seed
    ("torso", armor_torso, "torso", "armor", (1, 2, 3, 4), (256, 512, 1024, 1024), 1.78, 301),
    ("head", armor_head, "head", "armor", (2, 3, 4), (512, 512, 512), 2.58, 302),
    ("thigh", armor_thigh, "thigh", "armor", (2, 3, 4), (512, 512, 512), 1.64, 303),
    ("scythe", armor_scythe, "forearm", "armor", (2, 3, 4), (256, 256, 512), 1.78, 304),
    ("pistol", pistol, "pistol", "cannon", (1, 2, 3, 4), (512, 512, 1024, 1024), 1.6, 305),
    ("wings", boost_wings, None, "boost", (1, 2, 3, 4), (512, 512, 1024, 1024), 1.78, 306),
    ("shin", boost_shin, "shin", "boost", (1, 2, 3, 4), (256, 512, 512, 512), 0.86, 307),
    ("feelers", cloak_head, "head", "cloak", (1, 2, 3, 4), (256, 256, 256, 256), 2.58, 308),
    ("shroud", cloak_shroud, None, "cloak", (1, 2, 3, 4), (512, 512, 512, 512), 1.78, 309),
    ("tail", cluster_tail, "pelvis", "cluster", (1, 2, 3, 4), (512, 512, 512, 512), 1.64, 310),
]


def main():
    only = set(sys.argv[2:])
    path = os.path.join(ph.ROOT, "Assets", "models", "phasm_marks.json")
    parts = json.load(open(path))["parts"] if os.path.exists(path) else {}
    total = 0
    keep = {}
    for base, maker, on, feature, marks, sizes, ground, seed in FITS:
        for mark, size in zip(marks, sizes):
            name = "%s_%d" % (base, mark)
            model = "phasm_mk_" + name
            if (only and name not in only and base not in only) and name in parts:
                keep[name] = parts[name]
                continue
            mesh = maker(mark)
            # Flat lights and the undersides of things need few texels: the rest has them.
            for ch in mesh.charts:
                k = (0.35 if size >= 1024 else 0.2) if ch.mat == "tide" else 0.12 if ch.mat in ba.GLOW else 0.4 if ch.mat in ("frame", "gunmetal", "dark") else 1.0
                if k < 1:
                    ch.loc = np.asarray(ch.loc) * k
                    ch.edges = [(np.asarray(a) * k, np.asarray(b) * k) for a, b in ch.edges]
            pivot, tris = ph.write(model, mesh, size, ground, seed + mark * 20)
            total += tris
            e = {"model": model, "pivot": bm.r3(pivot, 5)}
            if base == "wings":
                e["points"] = {"tip%d%s" % (k, "LR"[s > 0]): bm.r3(mx(s, w[1]) - WING_HINGE) for k, w in enumerate(WINGS[mark]) for s in (-1, 1)}
            if on:
                e["on"] = on
            e.update({"feature": feature, "from": mark})
            if mark != marks[-1]:
                e["to"] = mark
            keep[name] = e
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (k, json.dumps(v)) for k, v in keep.items()) + "\n  }\n}\n")
    print("%d triangles" % total)


if __name__ == "__main__":
    main()
