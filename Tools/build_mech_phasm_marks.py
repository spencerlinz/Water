#!/usr/bin/env python3
"""Makes what PHASM wears for its upgrades (Slipstream/Game/MechMarkLooks.swift): it molts. Each mark is an instar of the
same insect, a thing nearer the wraith it is turning into.

    armor    thorns, longer each mark and in more places: shoulders and forearms; then its spine and knees; then a crown,
             its elbows, shins and hips; then everywhere, a thorn bush down its back
    cannon   its revolver, whole, bigger and bigger (`GUN_SIZE`, the game's `Mech.pistolSizes`): a compensator, then a
             slab-sided shroud and vented rib, then a heavy barrel and a bayonet
    boost    the rift's coil on its back, more rings each mark
    cloak    feelers on its head, and two tattered strips of hexagonal mesh behind, longer each mark
    cluster  an abdomen: a tail from its hips whose segments are the grenades it carries, two to five

At Mk IV (on the tide) all the rift's violet turns to lit water, and every thorn is wet steel with water in its point.

Usage: python3 -I Tools/build_mech_phasm_marks.py <project root> [model ...]   (none named: all)
Writes Assets/models/phasm_mk_* and Assets/models/phasm_marks.json. Metres,
at the parts' scale, each model round the joint of the part it hangs on (the shroud round a hinge of its
own on the torso, `SHROUD_HINGE`, as MarkLooksPhasm.swift has it). Original work, CC0.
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
bm.MATS["thorn"] = (lin(52, 54, 66), 0.34, 0.8)
bm.MATS["honed"] = (lin(150, 156, 168), 0.38, 1.0)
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

def thorn(m, root, d, L, mark, r=None, hook=(0, 0, 0)):
    """A thorn out of `root` along `d`, `L` long, its tip pulled over by `hook`: honed at the point; on the tide wet
    steel, water in the point."""
    root, d = A(*root), unit(d)
    # No two quite alike.
    q = np.modf(np.sin(root @ A(127.1, 311.7, 74.7) + A(0.0, 1.7, 3.1, 4.9)) * 43758.5453)[0]
    d = unit(d + 0.22 * q[:3])
    L *= 1 + 0.16 * q[3]
    r = 0.012 + 0.058 * L if r is None else r
    b = root + d * L
    hk = A(*hook)
    if np.linalg.norm(hk) > 0:
        b = b + unit(hk) * L * 0.22
    a = root - d * 0.02
    c = root + d * L * 0.55
    base, tip = ("wet", "tide") if mark >= 4 else ("thorn", "honed")
    cut = 0.64
    def rings(ts):
        out = []
        for t in ts:
            tan = unit((c - a) * (1 - t) + (b - c) * t)
            x = unit(np.cross(tan, (0.21, 0.13, 1) if abs(tan[2]) < 0.8 else (0.2, 1, 0.1)))
            k = r * (1 - t) ** 0.85
            out.append(ph.ring(bez(a, c, b, t), x, np.cross(tan, x), k, k, 2, 2, 5))
        return out
    sv.loft(m, rings((0, 0.34, cut)), base, caps=(False, False))
    sv.loft(m, rings((cut, 0.88, 1.0)), tip, caps=(False, False))
    lathe(m, root - d * 0.012, d, [(0, r * 1.4), (0.02, r * 1.05)], "frame", 5, caps=False)


def armor_torso(mark):
    m = Mesh()
    rng = np.random.default_rng(5)
    # Shoulders, at every mark: out, up and back.
    L = {1: 0.22, 2: 0.29, 3: 0.37, 4: 0.46}[mark]
    roots = [((0.19, 0.73, 0.02), (0.75, 0.75, 0.15), 1.0), ((0.145, 0.75, 0.06), (0.4, 0.95, 0.35), 0.8), ((0.185, 0.71, 0.085), (0.8, 0.35, 0.65), 0.85),
             ((0.12, 0.77, -0.005), (0.45, 0.95, -0.2), 0.6), ((0.205, 0.715, -0.01), (0.95, 0.35, -0.25), 0.65)]
    for s in (-1, 1):
        for root, d, k in roots[:{1: 3, 2: 4, 3: 5, 4: 5}[mark]]:
            thorn(m, mx(s, root), mx(s, d), L * k, mark, hook=(0, 0.2, 0.6))
    # The spine.
    if mark == 2:
        for k, y in enumerate((0.76, 0.69, 0.45, 0.37, 0.2)):
            thorn(m, (0, y, (0.12, 0.15, 0.16, 0.12, 0.05)[k]), (0, 0.45, 1), (0.34, 0.32, 0.3, 0.26, 0.18)[k], mark, hook=(0, 1, 0))
    elif mark >= 3:
        rows = [(0.78, 0.11), (0.71, 0.15), (0.64, 0.16), (0.57, 0.16), (0.50, 0.155), (0.43, 0.145), (0.35, 0.11), (0.2, 0.055), (0.08, 0.045)]
        if mark == 3:
            rows = rows[:2] + rows[4:8]
        for i, (y, z) in enumerate(rows):
            narrow = y < 0.3
            xs = (0,) if narrow and mark == 3 else (-0.03, 0.03) if narrow else (-0.06, 0, 0.06) if mark == 3 else (-0.115, -0.06, 0, 0.06, 0.115)
            for x in xs:
                if x == 0 and 0.53 < y < 0.69:
                    continue        # the rift's coil
                big = (0.40 if mark == 3 else 0.60) * (0.55 if narrow else 1) * (1 - 1.6 * abs(x))
                d = A(x * (4.0 if narrow else 3.2) + rng.uniform(-0.05, 0.05), 0.55 - 0.35 * i / len(rows) + rng.uniform(-0.08, 0.08), 1)
                thorn(m, (x, y + (0.02 if x else 0), z - abs(x) * 0.25), d, big * rng.uniform(0.85, 1.1), mark, hook=(0, 0.6, 0.1))
    # The chest and the flanks, on the tide: none on the hatch's glass, which its pilot looks out through (those on the
    # hatch's armour are on the hatch, `armor_hatch`); up either side of the window instead, raked out and forward.
    if mark >= 4:
        for i, y in enumerate((0.54, 0.46, 0.38, 0.31)):
            if y < ph.HINGE[1]:
                for x in ((-0.10, -0.045, 0.045, 0.10) if i < 3 else (-0.05, 0.05)):
                    thorn(m, chest_root(x, y), (x * 6, 0.45, -1), 0.17 - 0.012 * (i + 2), mark, hook=(0, 1, 0))
            for s in (-1, 1):
                thorn(m, (s * (0.15 - 0.015 * i), y - 0.04, 0.02), (s, 0.2, 0.55), 0.16, mark, hook=(0, 0.5, 0.5))
        for y in (0.58, 0.65, 0.72):
            for s in (-1, 1):
                x = s * (0.155 if y < 0.7 else 0.125)
                thorn(m, chest_root(x, y), (s * 1.0, 0.45, -0.55), 0.15, mark, hook=(0, 1, 0))
    return m


def chest_root(x, y):
    """A point a little into the thorax's face at (x, y), where a thorn goes in."""
    at, normal = sv.surface(ph.CHEST, ph.CHEST_E1, ph.CHEST_E2)
    return tuple(at(x, y) - normal(x, y) * 0.006)


def armor_hatch(mark):
    """The tide's thorns on the hatch's armour, below its glass, round its hinge as it turns: raked down, under its
    pilot's view."""
    m = Mesh()
    for x in (-0.10, -0.045, 0.045, 0.10):
        thorn(m, chest_root(x, 0.475), (x * 5, -0.3, -1), 0.158, mark, hook=(0, 0.2, 0))
    return bm.shift(m, ph.HINGE)


def armor_head(mark):
    """A crown of thorns."""
    m = Mesh()
    n, L = {3: (9, 0.29), 4: (13, 0.40)}[mark]
    rng = np.random.default_rng(9)
    for k in range(n):
        a = math.pi * (0.10 + 1.8 * k / (n - 1) + 0.0) + 0.0
        sx, cz = math.sin(a), -math.cos(a)
        # A ring tipped back: low on the brow, high behind.
        root = (0.058 * sx, 0.345 + 0.012 * cz, 0.0 + 0.085 * cz)
        d = (sx * 0.85, 0.85 + 0.1 * (k % 2), 0.35 + cz * 0.55)
        thorn(m, root, d, L * (1.0 if k % 2 else 0.7) * rng.uniform(0.9, 1.1), mark, hook=(0, 0.5, 0.5))
    for s in (-1, 1):
        # The jaw's.
        for y, z, k in ((0.18, 0.02, 0.4), (0.25, 0.05, 0.5)) if mark >= 4 else ((0.2, 0.03, 0.5),):
            thorn(m, (s * 0.05, y, z), (s * 0.7, 0.1, 1), L * k, mark, hook=(0, 0.3, 0.6))
    return m


def armor_forearm(mark):
    """On all four forearms: raked back toward the elbow, clear of the side the arm folds onto and of the gun."""
    m = Mesh()
    L = {1: 0.15, 2: 0.18, 3: 0.22, 4: 0.26}[mark]
    n = {1: 3, 2: 4, 3: 5, 4: 6}[mark]
    for k in range(n):
        y = -0.14 - 0.31 * k / (n - 1)
        for s in (-1, 1):
            thorn(m, (s * 0.04, y - 0.02 * (s > 0), -0.015), (s, 0.65, -0.35), L * (1 - 0.06 * k), mark, hook=(0, 1, 0))
        if mark >= 3 or k % 2 == 0:
            thorn(m, (0, y, -0.042), (0, 0.8, -1), L * 0.8, mark, hook=(0, 1, 0))
    if mark >= 3:
        # The elbow's: out past it.
        E = {3: 0.34, 4: 0.48}[mark]
        thorn(m, (0, -0.06, -0.03), (0, 1, -0.75), E, mark)
        for s in (-1, 1):
            thorn(m, (s * 0.034, -0.055, -0.01), (s * 0.75, 1, -0.35), E * 0.7, mark)
    return m


def armor_thigh(mark):
    """The knee's, on the end of the thigh; and on the tide all over it."""
    m = Mesh()
    L = {2: 0.25, 3: 0.31, 4: 0.38}[mark]
    thorn(m, (0, -0.71, -0.04), (0, 0.5, -1), L, mark, hook=(0, 1, 0.2))
    for s in (-1, 1):
        thorn(m, (s * 0.04, -0.70, -0.025), (s * 0.7, 0.4, -0.9), L * 0.7, mark, hook=(0, 1, 0))
    if mark >= 4:
        for k in range(5):
            y = -0.15 - 0.11 * k
            thorn(m, (0, y, -0.085 + 0.006 * k), (0, 0.55, -1), 0.2 - 0.012 * k, mark, hook=(0, 1, 0))
            for s in (-1, 1):
                thorn(m, (s * 0.06, y - 0.04, -0.03), (s * 0.55, 0.6, -0.75), 0.16, mark, hook=(0, 1, 0))
                thorn(m, (s * 0.05, y - 0.02, 0.05), (s * 0.45, 0.6, 1), 0.17, mark, hook=(0, 1, 0))
    return m


def armor_shin(mark):
    m = Mesh()
    L = {3: 0.23, 4: 0.28}[mark]
    n = {3: 3, 4: 5}[mark]
    for k in range(n):
        y = -0.24 - 0.4 * k / (n - 1)
        q = 1 - 0.4 * k / (n - 1)
        for s in (-1, 1):
            # Down and back, so the knee can fold.
            thorn(m, (s * 0.035 * q, y, 0.06 * q), (s * 0.6, -0.35, 1), L * (0.7 + 0.3 * q), mark, hook=(0, -0.2, 1))
            if mark >= 4:
                thorn(m, (s * 0.05 * q, y - 0.04, -0.015), (s, 0.4, -0.2), L * 0.6, mark, hook=(0, 1, 0))
        thorn(m, (0, y - 0.03, -0.05 * q - 0.008), (0, 0.55, -1), L * 0.75, mark, hook=(0, 1, 0))
    return m


def armor_pelvis(mark):
    """The hips': out over the thighs' joints."""
    m = Mesh()
    L = {3: 0.31, 4: 0.42}[mark]
    for s in (-1, 1):
        for root, d, k in (((0.10, 0.085, 0.0), (1, 0.45, 0.1), 1.0), ((0.095, 0.075, -0.045), (0.85, 0.4, -0.55), 0.8), ((0.095, 0.075, 0.045), (0.8, 0.4, 0.75), 0.9),
                           ((0.06, 0.09, 0.06), (0.35, 0.5, 1), 0.8))[:mark]:
            thorn(m, mx(s, root), mx(s, d), L * k, mark, hook=(0, 1, 0.2))
    return m


# MARK: gun

# How much bigger than stock it is at each mark (the game's `Mech.pistolSizes`, which says where its muzzle and sights
# are): all of it ahead of and over the hand about `GUN_PIVOT` (`Mech.phasmGunPivot`); the grip and the trigger as they
# were, in the hand.
GUN_SIZE = {1: 1.2, 2: 1.45, 3: 1.75, 4: 2.1}
GUN_PIVOT = A(0.0, 0.10, -0.06)


def pistol(mark):
    m, _ = ph.pistol()
    ph_fit(m, mark)
    k = GUN_SIZE[mark]
    for ch in m.charts:
        P = np.asarray(ch.pos, dtype=np.float64)
        t = np.clip((P[:, 1] - 0.06) / 0.14, 0, 1)
        w = (t * t * (3 - 2 * t))[:, None]
        ch.pos = P * (1 - w) + (GUN_PIVOT + (P - GUN_PIVOT) * k) * w
    return m


def ph_fit(m, mark):
    """What it has bolted on, at stock size."""
    by = ph.BORE_Y
    g = "tide" if mark >= 4 else None
    end = {1: -1.36, 2: -1.39, 3: -1.41, 4: -1.42}[mark]
    cr = {1: 0.076, 2: 0.092, 3: 0.104, 4: 0.106}[mark]       # (under the sights' line)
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
        L = {3: 1.45, 4: 1.46}[mark]
        yb = {3: 0.232, 4: 0.225}[mark]
        box(m, -0.026, 0.026, yb - 0.045, yb + 0.02, -1.2, -0.98, "gunmetal", bevel=0.006)
        leaf(m, (0, yb - 0.02, -1.0), (0, yb + 0.015, -L), (1, 0, 0), 0.11 + 0.015 * (mark - 3), 0.016, ctrl=(0, yb - 0.10, -1.25), mat="honed", under="honed",
             prof=(0.5, 0.9, 1.0, 0.8, 0.0), glow=g, rim=0.006)


# MARK: blink

def boost_coil(mark):
    """The rift's coil in the middle of its back: a ring of it more each mark."""
    m = Mesh()
    g = light(mark)
    r = 0.04 + 0.014 * mark
    d = A(0, 0.12, 1)
    c = A(0, 0.61, 0.15)
    lathe(m, c, d, [(0, r + 0.016), (0.03, r + 0.016), (0.04, r + 0.004)], "frame", 14)
    for k in range(mark):
        q = r * (1 - 0.8 * k / 4)
        z = 0.036 + 0.018 * k
        lathe(m, c + unit(d) * z, d, [(0, q), (0.010, q), (0.013, q - 0.008), (0.017, q - 0.012)], [g, "frame", "gunmetal"], 14)
    lathe(m, c + unit(d) * (0.036 + 0.018 * mark), d, [(0, r * 0.3), (0.012, r * 0.24), (0.02, 0)], g, 12, caps=False)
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
    cols = {1: 2, 2: 2, 3: 3, 4: 3}[mark]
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
    # name, maker, the parts it hangs on (None: MarkLooksPhasm.swift places it), feature, marks, atlas sizes, ground, seed
    ("torso", armor_torso, "torso", "armor", (1, 2, 3, 4), (256, 256, 512, 1024), 1.78, 301),
    ("hatch", armor_hatch, "hatch", "armor", (4,), (256,), 1.9, 312),
    ("forearm", armor_forearm, ("forearm", "forearm_gun", "forearm_support"), "armor", (1, 2, 3, 4), (256, 256, 256, 512), 1.78, 304),
    ("thigh", armor_thigh, "thigh", "armor", (2, 3, 4), (256, 256, 512), 1.64, 303),
    ("head", armor_head, "head", "armor", (3, 4), (256, 512), 2.58, 302),
    ("shin", armor_shin, "shin", "armor", (3, 4), (256, 512), 0.86, 307),
    ("pelvis", armor_pelvis, "pelvis", "armor", (3, 4), (256, 256), 1.64, 311),
    ("pistol", pistol, "pistol", "cannon", (1, 2, 3, 4), (1024, 1024, 1024, 1024), 1.6, 305),
    ("coil", boost_coil, "torso", "boost", (1, 2, 3, 4), (256, 256, 256, 256), 1.78, 306),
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
                keep.update({k: v for k, v in parts.items() if v["model"] == model})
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
            e.update({"feature": feature, "from": mark})
            if mark != marks[-1]:
                e["to"] = mark
            if base == "pistol":
                e["replaces"] = True
            for k, at in enumerate(on if isinstance(on, tuple) else (on,)):
                q = dict(e)
                if at:
                    q["on"] = at
                keep[name if k == 0 else "%s_%d_%d" % (base, mark, k)] = q
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (k, json.dumps(v)) for k, v in keep.items()) + "\n  }\n}\n")
    print("%d triangles" % total)


if __name__ == "__main__":
    main()
