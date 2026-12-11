#!/usr/bin/env python3
"""Makes what GABRIEL, the cleric (Tools/build_mech_cleric.py), is bought: the knight becomes an archangel. Each mark of
each of its upgrades is parts of its own that the game hangs on the mech's (Slipstream/Game/MechMarkLooks.swift):

    armour   Mk II a pair of plate wings on its back, a gorget, a second shell on each pauldron, long faulds at the
             hips, winged knees; Mk III broad wings of eight feathers, a crown of rays, three-tiered pauldrons, hip wings
             and winged greaves; Mk IV, on the tide, six wings in all (a pair on its helm as well) of wet dark steel
             with lit water down every quill
    spear    Mk II side blades and a lit rib; Mk III its blade split round a burning core, four wings and a ring; Mk IV
             a trident of wet steel, a line of lit water wound up its haft
    bubble   Mk I a halo and the reliquary that holds it up, a boss on the shield; Mk II a rayed halo, a sunburst boss;
             Mk III a wheel turning in the halo, wings on the shield and a crown on it; Mk IV all of it lit like water

The wings ("wing_N"), the halo ("halo_N") and the wheel in it ("wheel_N") hang on nothing in the manifest: the game
places them itself, and moves them (Slipstream/Game/MarkLooksCleric.swift). A wing is made about its hub, its blade along
+X, the same in front as behind, so that turned round it is the left one as well. The halo stands across Z.

Usage: python3 -I Tools/build_mech_cleric_marks.py <project root> [part ...]   (none named: all)
CLERIC_DRAFT=1 writes half-size textures, for a quick look.

Writes Assets/models/cleric_mk_* and Assets/models/cleric_marks.json. Everything is built with the mech's own script's
shapes, livery and painting (imported). Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402
import build_mech_cleric as bc  # noqa: E402

ROOT = bm.ROOT
Mesh, lathe, box, cylinder, lin, unit = bm.Mesh, bm.lathe, bm.box, bm.cylinder, bm.lin, bm.unit
loft, plate, sring, shell_y = bc.loft, bc.plate, bc.sring, bc.shell_y
fin, beam, light, frame, ellipsoid, tg = bc.fin, bc.beam, bc.light, bc.frame, bc.ellipsoid, bc.tg
gsheet, gfin, sheet, ring_band, spec_at, cross_on = bc.gsheet, bc.gfin, bc.sheet, bc.ring_band, bc.spec_at, bc.cross_on
mframe, bulge, prism, rect = bc.mframe, bc.bulge, bc.prism, bc.rect

# MARK: livery

# The gold it is bought is newer than the gold it came in: bright enough to read as gold in its own shade.
bm.MATS["gold"] = (lin(248, 180, 74), 0.3, 0.62)
# On the tide: steel wet and dark, and water lit from under.
bm.MATS["wet"] = (lin(46, 66, 80), 0.16, 0.75)
bm.MATS["tide"] = (lin(6, 56, 130), 0.08, 0.0)
# A big gem, or the spear's core: deeper than a line of light, or it would burn white.
bm.MATS["core"] = (lin(40, 110, 220), 0.05, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
ba.GLOW["tide"] = np.array([0.01, 0.14, 0.46])
ba.GLOW["core"] = np.array([0.02, 0.12, 0.42])

X, Y, Z = np.eye(3)


def v3(*a):
    return np.array(a, dtype=np.float64)


# MARK: shapes

def feather(m, root, along, across, L, w, th, mat, rib="gold", bend=0.0, tip=None, hook=0.0):
    """A long blade of a feather, diamond in section: from `root` along `along`, `L` long and `w` wide (toward `across`),
    `th` thick; bent toward `across` by `bend` of its length at its end. `rib`: its quill's material. `tip`: its last
    third in another one."""
    d = unit(along)
    c = np.asarray(across, dtype=np.float64)
    c = unit(c - d * np.dot(c, d))
    n = np.cross(d, c)
    root = np.asarray(root, dtype=np.float64)

    def rings(prof, t):
        return [sring(root + d * s * L + c * (bend * L * s * s - hook * w * max(0.0, s - 0.5)), c, n, max(k * w / 2, 0), max(t * q, 0), 1.0, 1.0, 4) for s, k, q in prof]
    prof = [(0.0, 0.5, 1.0), (0.1, 0.85, 1.0), (0.5, 1.0, 0.95), (0.72, 0.8, 0.8), (1.0, 0.0, 0.0)]
    if tip:
        loft(m, rings(prof[:4], th / 2), mat, facet=True, caps=(True, False))
        loft(m, rings(prof[3:], th / 2), tip, facet=True, caps=(False, False))
    else:
        loft(m, rings(prof, th / 2), mat, facet=True, caps=(True, False))
    if rib:
        q = [(0.02, 0.2, 1.0), (0.45, 0.2, 1.0), (0.75, 0.16, 0.95), (0.93, 0.0, 0.3)]
        loft(m, rings(q, th * 0.5 + 0.014), rib, facet=True, caps=(True, False))


def torus(m, c, axis, R, r, mat, sides=40, around=8):
    """A ring round `axis`."""
    prof = [(-r * math.sin(2 * math.pi * k / around), R + r * math.cos(2 * math.pi * k / around)) for k in range(around + 1)]
    lathe(m, tuple(c), tuple(axis), prof, mat, sides, caps=False)


def flat_ring(m, c, axis, r0, r1, t, mat, sides=40):
    """A flat band round `axis`, from r0 to r1 and `t` thick."""
    lathe(m, tuple(c), tuple(axis), [(-t / 2, r0), (-t / 2, r1), (t / 2, r1), (t / 2, r0), (-t / 2, r0)], mat, sides, caps=False)


def gem(m, c, axis, r, mat="gem", deep=0.6):
    lathe(m, tuple(c), tuple(axis), [(0, r), (r * deep * 0.6, r * 0.72), (r * deep, 0.0)], mat, 14, caps=False, tags={"glow_core": True})


def rot2(a):
    return math.cos(a), math.sin(a)


# What each mark's feathers are made of: (blade, quill, tip).
def plume(k):
    return {2: ("paint", "gold", None), 3: ("paint", "gold", "gold"), 4: ("wet", "tide", None)}[k]


# MARK: the wings on its back

def wing(k):
    m = Mesh()
    mat, quill, tip = plume(k)
    size = {2: 0.9, 3: 1.0, 4: 1.12}[k]
    E, W = v3(0.6, 0.1, 0) * size, v3(1.12, 0.16, 0) * size
    H = W + v3(0.42, -0.02, 0) * size
    # The hub, its joints and the bone, plate over frame with a gold leading edge.
    for c, r in ((v3(0, 0, 0), 0.17), (E, 0.12), (W, 0.14)):
        lathe(m, tuple(c - Z * 0.13), (0, 0, 1), [(0, r * 0.6), (0.02, r), (0.24, r), (0.26, r * 0.6)], "gold", 14, caps=True)
        lathe(m, tuple(c - Z * 0.15), (0, 0, 1), [(0, r * 0.5), (0.3, r * 0.5)], "tide" if k == 4 else "frame", 12, caps=True)
    for a, b, w in ((v3(0, 0, 0), E, 0.2), (E, W, 0.22), (W, H, 0.19)):
        beam(m, a, b, 0.16, w, "wet" if k == 4 else "paint", up=Y, bevel=0.03)
        e = unit(b - a)
        up = v3(-e[1], e[0], 0)
        beam(m, a + up * (w / 2 + 0.012), b + up * (w / 2 + 0.012), 0.12, 0.045, "gold", up=up, bevel=0.012)
        for s in (-1, 1):
            light(m, a + e * 0.16 + Z * s * 0.08, b - e * 0.14 + Z * s * 0.08, 0.03, Z * s, "tide" if k == 4 else "glow")
    # The primaries, fanned from out to down about the wrist.
    n = {2: 5, 3: 8, 4: 9}[k]
    a0, a1 = {2: (-0.5, -1.4), 3: (-0.1, -1.42), 4: (-0.02, -1.45)}[k]
    for j in range(n):
        u = j / (n - 1)
        a = a0 + (a1 - a0) * u
        L = {2: 1.6, 3: 1.95, 4: 2.3}[k] * (0.86 + 0.22 * math.sin(math.pi * u))
        at = H + (W - H) * min(1.0, u * 1.2)
        d = v3(*rot2(a), 0)
        feather(m, at, d, v3(d[1], -d[0], 0), L, 0.31 * size, 0.075, mat, quill, bend=0.07, tip=tip, hook=0.5)
    # The secondaries, hanging from the forearm.
    for j in range({2: 1, 3: 2, 4: 3}[k]):
        at = W + (E - W) * (0.25 + 0.3 * j)
        a = -1.5 - 0.05 * j
        feather(m, at, v3(*rot2(a), 0), v3(-1, 0, 0), (1.05 if k == 2 else 1.2) - 0.16 * j, 0.26, 0.07, mat, quill, tip=tip)
    # Coverts over their roots, in front and behind.
    nc = {2: 3, 3: 5, 4: 6}[k]
    for j in range(nc):
        u = j / (nc - 1)
        a = a0 - 0.07 + (a1 - a0) * u
        at = H + (W - H) * min(1.0, u * 1.3)
        d = v3(*rot2(a), 0)
        for s in (-1, 1):
            feather(m, at + Z * s * 0.055, d + Z * s * 0.02, v3(d[1], -d[0], 0), (0.62 if k == 2 else 0.85) * size, 0.26 * size, 0.055,
                    "gold" if k == 3 else "paint", "gold" if k != 3 else "paint2")
    return m


# MARK: its helm, neck and chest

def collar_plate(m, spec, mat, th0, th1, thick, n=24):
    """A curved plate from rings of (y, half width, front, back, z): the part of each from th0 to th1 round it, 0 its right
    and a quarter turn its front."""
    th = np.linspace(th0, th1, n)
    G = []
    for y, w, f, b, zc in spec:
        c, s = np.cos(th), np.sin(th)
        G.append(np.stack([w * c, np.full(n, y), zc - s * np.where(s >= 0, f, b)], 1))
    G = np.array(G)
    plate(m, G, thick, mat, v3(0, spec[0][0] - 0.3, 0))


def torso_armor(k):
    m = Mesh()
    mat, quill, tip = plume(k)
    glow = "tide" if k == 4 else "glow"
    # The gorget: two flaring lames round the neck up to the chin, open behind.
    for j, (dy, g) in enumerate(((0.0, 0.0), (-0.1, 0.09))):
        spec = [(1.9 + dy, 0.72 + g, 0.58 + g, 0.5, 0.0), (2.02 + dy, 0.6 + g, 0.54 + g, 0.44, -0.01), (2.17 + dy * 1.3, 0.5 + g, 0.56 + g, 0.4, -0.02)]
        collar_plate(m, spec, "wet" if k == 4 and j else "paint", -0.5, math.pi + 0.5, 0.04)
        y, w, f, b, zc = spec[-1]
        collar_plate(m, [(y - 0.02, w + 0.012, f + 0.012, b, zc), (y + 0.035, w + 0.016, f + 0.016, b, zc)], "gold", -0.52, math.pi + 0.52, 0.05)
        if k < 3:
            break
    # The yoke on its back the wings' hubs are carried by, up over the top of the cape.
    for s in (-1, 1):
        beam(m, (s * 0.36, 1.86, 0.6), (s * 0.42, 2.1, 0.68), 0.16, 0.12, "frame", up=Z, bevel=0.02)
        beam(m, (s * 0.42, 2.08, 0.62), (s * 0.52, 2.08, 1.0), 0.18, 0.16, "gold", up=Y, bevel=0.03)
        cylinder(m, (s * 0.52, 1.95, 0.98), (s * 0.52, 2.22, 0.98), 0.13, "frame", 12)
    beam(m, (-0.42, 2.08, 0.68), (0.42, 2.08, 0.68), 0.1, 0.12, "gold", up=Y, bevel=0.02)
    # Over the chest: a gold-edged plate more on each side.
    at, normal = bc.surface(bc.CHEST, bc.CHEST_E1, bc.CHEST_E2)
    f = bc.on_surface(at, normal)
    for s in (-1, 1):
        gsheet(m, f, [(s * 0.3, 1.3), (s * 0.3, 1.76), (s * 0.88, 1.72), (s * 0.9, 1.4), (s * 0.62, 1.16)], 0.105, 0.05,
               "wet" if k == 4 else "paint", trim=0.035, nu=6, nv=5)
        a, b = f(s * 0.42, 1.36), f(s * 0.78, 1.5)
        light(m, a[0] + a[1] * 0.108, b[0] + b[1] * 0.108, 0.03, a[1] + b[1], glow)
    if k >= 3:
        # A crown of rays round the brow.
        for j in range(-4, 5):
            a = j * 0.36
            p = v3(0.35 * math.sin(a), 2.42 + 0.02 * abs(j), -0.06 - 0.4 * math.cos(a))
            d = v3(0.55 * math.sin(a), 1.0, -0.4 * math.cos(a))
            L = 0.6 - 0.04 * abs(j) if j % 2 == 0 else 0.3
            feather(m, p, d, v3(math.cos(a), 0, math.sin(a)), L, 0.085 if j % 2 == 0 else 0.07, 0.045, "gold", "tide" if k == 4 and j % 2 == 0 else None)
        band = [(2.38, 0.36, 0.45, 0.37, -0.05), (2.46, 0.355, 0.435, 0.37, -0.045)]
        collar_plate(m, band, "gold", -0.6, math.pi + 0.6, 0.03, 20)
        gem(m, (0, 2.42, -0.5), (0, 0.1, -1), 0.06, "tide" if k == 4 else "gem")
        # The belly: a pointed plate over the waist's lames.
        at2, normal2 = bc.surface(bc.ABDOMEN, (2.8, 2.2), (2.8, 2.6))
        g = bc.on_surface(at2, normal2)
        gsheet(m, g, [(-0.4, 0.6), (0.4, 0.6), (0.3, 0.3), (0, 0.1), (-0.3, 0.3)], 0.06, 0.045, "wet" if k == 4 else "paint", trim=0.03)
    if k == 4:
        # The highest of the six wings, up and back from the helm.
        for s in (-1, 1):
            root = v3(s * 0.4, 2.46, 0.06)
            for j, (L, ang) in enumerate(((1.45, 0.1), (1.3, 0.34), (1.1, 0.6), (0.85, 0.9))):
                d = unit(v3(s * 0.42, 0.92, 0.25)) * math.cos(ang) + unit(v3(s * 0.45, -0.25, 0.75)) * math.sin(ang)
                feather(m, root + v3(0, 0, 0.03 * j), d, v3(s * 0.3, -0.5, 0.8), L, 0.2, 0.06, mat, quill, bend=-0.06)
            lathe(m, tuple(root - X * s * 0.08), (s, 0, 0), [(0, 0.15), (0.1, 0.13), (0.14, 0.08)], "gold", 14)
            gem(m, root + X * s * 0.06, (s, 0, 0), 0.07, "tide")
    return m


# MARK: its hips

def pelvis_armor(k):
    m = Mesh()
    mat, quill, tip = plume(k)
    glow = "tide" if k == 4 else "glow"
    for s in (-1, 1):
        # Long faulds outside each thigh, lame over lame.
        n = {2: 3, 3: 4, 4: 4}[k]
        for j in range(n):
            w = 0.46 - 0.035 * j
            M = frame((s * (1.2 + 0.055 * j), 0.02 - 0.36 * j, 0.0), (0, 0, -1), (-s * (0.16 + 0.03 * j), 1, 0))
            o = [(-w, 0.22), (w, 0.22), (w * 0.97, -0.14), (0, -0.3), (-w * 0.97, -0.14)]
            gfin(m, o, M, 0.06, "wet" if k == 4 and j % 2 else "paint", trim=0.038, out=(s, 0, 0))
            z = M[:3, 2] * (1 if M[0, 2] * s > 0 else -1)
            Mi = M.copy()
            Mi[:3, 3] -= z * 0.062
            fin(m, bc.offset_convex(o, 0.02), Mi, 0.04, "paint2", bevel=0.008)
            c = M[:3, 3] + z * 0.034
            if j == 0:
                cross_on(m, lambda u, v, M=M, z=z: (M[:3, 3] + M[:3, 0] * u + M[:3, 1] * v + z * 0.04, z), 0, -0.02, 0.4, 0.07, 0, 0.03)
            elif k >= 3:
                light(m, c - M[:3, 0] * 0.3 - M[:3, 1] * 0.06, c - M[:3, 1] * 0.2, 0.03, z, glow)
                light(m, c - M[:3, 1] * 0.2, c + M[:3, 0] * 0.3 - M[:3, 1] * 0.06, 0.03, z, glow)
        beam(m, (s * 0.8, 0.16, 0), (s * 1.2, 0.16, 0), 0.4, 0.1, "frame", up=Y, bevel=0.02)
        if k >= 3:
            # The lowest pair of wings, swept down and back from the hip.
            root = v3(s * 1.2, 0.12, 0.42)
            lathe(m, tuple(root - X * s * 0.1), (s, 0, 0), [(0, 0.16), (0.14, 0.16), (0.18, 0.1)], "gold", 14)
            gem(m, root + X * s * 0.08, (s, 0, 0), 0.08, "tide" if k == 4 else "gem")
            for j in range(4 if k == 4 else 3):
                a = -0.1 - 0.34 * j
                d = v3(s * 0.42, math.sin(a), math.cos(a))
                feather(m, root + v3(s * 0.02 * j, 0, 0), d, v3(0, -1, 0.3), (1.35 if k == 4 else 1.05) - 0.1 * j, 0.24, 0.06, mat, quill, tip=tip)
    # A great buckle over the tabard's top.
    lathe(m, (0, 0.2, -0.44), (0, 0, -1), [(0, 0.2), (0.08, 0.2), (0.12, 0.15)], "gold", 8, phase=math.pi / 8)
    return m


# MARK: its shoulders

def pauldron_armor(k, s):
    m = Mesh()
    c = v3(s * 0.12, 0.02, 0)
    axes = ((s * 0.4, 1, 0), (s, -0.4, 0), (0, 0, -1))
    glow = "tide" if k == 4 else "glow"
    dark = "wet" if k == 4 else "paint2"

    def lame(g, t0, t1, span, mat, flare=0.0, edge=True):
        T, P = np.meshgrid(np.linspace(t0, t1, 5), np.linspace(-span, span, 13), indexing="ij")
        grow = 1 + flare * ((T - t0) / (t1 - t0)) ** 2
        G = ellipsoid(c, axes, (0.5 + g, 0.56 + g, 0.56 + g), T, P)
        G = c + (G - c) * grow[..., None]
        plate(m, G, 0.045, mat, c)
        if edge:
            T2, P2 = np.meshgrid(np.linspace(t1 - 0.07, t1 + 0.07, 2), np.linspace(-span - 0.04, span + 0.04, 13), indexing="ij")
            G2 = c + (ellipsoid(c, axes, (0.5 + g, 0.56 + g, 0.56 + g), T2, P2) - c) * (1 + flare) * 1.02
            plate(m, G2, 0.055, "gold", c)

    # A cap over the top, then lames stepping down and out under it.
    lame(0.09, 0.0, 0.66, math.pi, "paint")
    if k == 2:
        lame(0.06, 1.45, 2.0, 1.5, dark, 0.1)
    else:
        lame(0.15, 0.0, 0.46, math.pi, "gold" if k == 3 else "wet", edge=True)
        lame(0.07, 1.42, 1.9, 1.6, dark, 0.14)
        lame(0.05, 1.75, 2.22, 1.45, "paint", 0.26)
        # Three short feathers of plate fanned out and back behind the shoulder.
        mat, quill, tip = plume(k)
        for j in range(3):
            d = v3(s * (0.95 - 0.25 * j), 0.16 - 0.22 * j, 0.3 + 0.24 * j)
            feather(m, c + v3(s * 0.3, 0.12 - 0.08 * j, 0.3), d, (0, -1, 0.2), 0.78 - 0.08 * j, 0.2, 0.06, "gold" if k == 3 else mat, None if k == 3 else quill)
    # A crest over it, front to back, standing on the cap.
    pole = unit(axes[0])
    r = 0.5 + (0.1 if k == 2 else 0.16)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = v3(0, 0, -1), pole, np.cross(v3(0, 0, -1), pole), c + pole * r
    fin(m, [(-0.36, -0.14), (0.36, -0.14), (0.3, 0.04), (0, 0.1 if k == 2 else 0.13), (-0.3, 0.04)], M, 0.07, "gold", bevel=0.015)
    if k >= 3:
        # A lit cross on its face, and light under the lames.
        p0 = ellipsoid(c, axes, (0.5, 0.56, 0.56), np.array(1.02), np.array(0.0))
        n0 = unit(p0 - c)
        f = bulge(p0, n0, (0, 1, 0), 0.6, 0.6)
        for a, b in (((0, 0.24), (0, -0.22)), ((-0.15, 0.1), (0.15, 0.1))):
            pa, na = f(*a)
            pb, nb = f(*b)
            light(m, pa + na * 0.05, pb + nb * 0.05, 0.04, na + nb, glow)
        ph = np.linspace(-1.3, 1.3, 9)
        pts = [c + (ellipsoid(c, axes, (0.57, 0.63, 0.63), np.array(1.5), np.array(q)) - c) * 1.005 for q in ph]
        for a, b in zip(pts[:-1], pts[1:]):
            light(m, a, b, 0.035, (a + b) / 2 - c, glow)
    return m


# MARK: its legs

def shin_armor(k):
    m = Mesh()
    mat, quill, tip = plume(k)
    glow = "tide" if k == 4 else "glow"
    # A second cop over the knee, coming up to a point.
    c = v3(0, 0.02, -0.14)
    axes = ((0, 0.1, -1), (0, 1, 0), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0.55, 1.45, 5), np.linspace(-np.pi, np.pi, 17), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.31, 0.42, 0.4), T, P), 0.05, "wet" if k == 4 else "paint", c)
    T, P = np.meshgrid(np.linspace(0.48, 0.62, 2), np.linspace(-np.pi, np.pi, 17), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.325, 0.43, 0.41), T, P), 0.04, "gold", c)
    feather(m, (0, 0.18, -0.42), (0, 1, -0.2), X, 0.42 if k == 2 else 0.55, 0.28, 0.08, "gold", "tide" if k == 4 else None)
    # Over the greave: two lames and a keel.
    at, normal = bc.surface(bc.SHIN_SHELL, bc.SHIN_E1, bc.SHIN_E2)
    f = bc.on_surface(at, normal)
    gsheet(m, f, [(-0.24, -0.46), (0.24, -0.46), (0.22, -0.8), (0, -0.96), (-0.22, -0.8)], 0.085, 0.045, "paint", trim=0.03, nu=5, nv=5)
    gsheet(m, f, [(-0.2, -0.9), (0.2, -0.9), (0.19, -1.36), (0, -1.5), (-0.19, -1.36)], 0.06, 0.04, "wet" if k == 4 else "paint", trim=0.03, nu=5, nv=5)
    for s in (-1, 1):
        a, b = f(s * 0.16, -0.55), f(s * 0.14, -0.8)
        light(m, a[0] + a[1] * 0.088, b[0] + b[1] * 0.088, 0.03, a[1] + b[1], glow)
    # Wings at each side of it.
    for s in (-1, 1):
        root = v3(s * 0.31, -1.0 if k >= 3 else -0.6, 0.02)
        for j in range({2: 2, 3: 3, 4: 4}[k]):
            a = 1.35 - 0.3 * j
            d = v3(s * 0.26, math.sin(a), math.cos(a) * 0.8)
            feather(m, root + v3(0, -0.05 * j, 0), d, (0, -1, 1), {2: 0.45, 3: 0.72, 4: 0.85}[k] - 0.08 * j, 0.16, 0.05, mat if k != 2 else "gold",
                    quill if k != 2 else None, tip=tip)
        lathe(m, tuple(root - X * s * 0.05), (s, 0, 0), [(0, 0.11), (0.07, 0.11), (0.1, 0.05)], "gold", 12)
    return m


# MARK: its spear

def spear_mark(k):
    m, _ = bc.spear()
    if k >= 3:
        # Its first blade gives way to the split one.
        m.charts = [ch for ch in m.charts if not (ch.mat == "blade" or (ch.mat == "gold" and ch.pos[:, 2].max() < -3.12 and abs(ch.pos[:, 0]).max() < 0.06))]
    glow = "tide" if k == 4 else "glow"
    steel = "wet" if k == 4 else "blade"

    def tines(path, mat, rib=None):
        for s in (-1, 1):
            loft(m, [sring((s * x, 0, z), (1, 0, 0), (0, 1, 0), w, t, 1.0, 1.0, 4) for x, z, w, t in path], mat, facet=True)
            if rib:
                loft(m, [sring((s * x, 0, z), (1, 0, 0), (0, 1, 0), w * 0.22, t + 0.012 if w > 0 else 0, 1.0, 1.0, 4) for x, z, w, t in path], rib, facet=True)
    zc = -3.03
    if k == 2:
        # Side blades, a lit rib, a longer point over the first.
        loft(m, [sring((0, 0, z), (1, 0, 0), (0, 1, 0), w, t, 1.0, 1.0, 4) for z, w, t in
                 ((-3.2, 0.1, 0.05), (-3.45, 0.27, 0.058), (-3.8, 0.24, 0.056), (-4.25, 0.15, 0.045), (-4.6, 0.0, 0.0))], "blade", facet=True)
        tines([(0.16, -3.02, 0.06, 0.05), (0.36, -3.16, 0.1, 0.05), (0.5, -3.5, 0.085, 0.045), (0.5, -3.95, 0.0, 0.0)], "gold")
        for s in (-1, 1):
            light(m, (0, s * 0.072, -3.3), (0, s * 0.06, -4.1), 0.035, (0, s, 0), "glow")
    else:
        # The blade in two halves round a burning core.
        tines([(0.14, -3.1, 0.06, 0.06), (0.22, -3.35, 0.13, 0.065), (0.25, -3.7, 0.15, 0.06), (0.19, -4.1, 0.12, 0.05), (0.07, -4.5, 0.055, 0.03),
               (0.03, -4.65, 0.0, 0.0)], steel, "tide" if k == 4 else "gold")
        if k == 3:
            # Gold down its outer edges, barbed.
            tines([(0.28, -3.1, 0.05, 0.045), (0.4, -3.4, 0.07, 0.05), (0.46, -3.75, 0.075, 0.045), (0.56, -4.1, 0.0, 0.0)], "gold")
            tines([(0.4, -3.6, 0.05, 0.04), (0.32, -4.0, 0.045, 0.04), (0.2, -4.4, 0.0, 0.0)], "gold")
        loft(m, [sring((0, 0, z), (1, 0, 0), (0, 1, 0), w, w * 0.9, 2.0, 2.0, 10) for z, w in
                 ((-3.12, 0.04), (-3.3, 0.07), (-3.55, 0.08), (-3.85, 0.06), (-4.15, 0.03), (-4.35, 0.0))], "tide" if k == 4 else "core")
        # Four wings.
        for sy in (-1, 1):
            for j, (L, a) in enumerate(((0.6, 0.35), (0.48, 0.75), (0.36, 1.15))):
                feather(m, (0, sy * 0.1, zc - 0.02), (0, sy * math.sin(a), -math.cos(a)), (0, sy, 0.5), L, 0.13, 0.04, "gold", None)
        for s in (-1, 1):
            for j, (L, a) in enumerate(((0.85, 0.5), (0.72, 0.85), (0.56, 1.2))) if k == 3 else enumerate(((0.5, 1.5), (0.4, 1.9))):
                feather(m, (s * 0.12, 0.012 * j, zc - 0.02), (s * math.sin(a), 0, -math.cos(a)), (s, 0, 0.5), L, 0.15, 0.05, "gold", None)
    if k == 4:
        # The trident's outer tines, barbed, on a yoke; and the water wound up the haft.
        for s in (-1, 1):
            beam(m, (0, 0, -2.98), (s * 0.6, 0, -3.14), 0.13, 0.12, "wet", up=Y, bevel=0.03)
            beam(m, (s * 0.1, 0, -2.93), (s * 0.62, 0, -3.07), 0.06, 0.14, "gold", up=Y, bevel=0.015)
        tines([(0.6, -3.06, 0.07, 0.06), (0.64, -3.3, 0.07, 0.06), (0.66, -3.8, 0.085, 0.055), (0.7, -3.95, 0.14, 0.05), (0.69, -4.1, 0.09, 0.04),
               (0.64, -4.5, 0.0, 0.0)], "wet", "tide")
        n = 60
        pts = [v3(0.083 * math.cos(j * 0.55), 0.083 * math.sin(j * 0.55), -0.55 - 2.0 * j / n) for j in range(n + 1)]
        for a, b in zip(pts[:-1], pts[1:]):
            q = (a + b) / 2 * v3(1, 1, 0)
            light(m, a, b, 0.035, q, "tide")
    # The butt: fins round the spike.
    for j in range(4):
        a = math.pi / 4 + j * math.pi / 2
        o = v3(math.cos(a), math.sin(a), 0)
        feather(m, o * 0.06 + Z * 2.5, o * 0.45 + Z, o - Z * 0.3, 0.45 if k < 4 else 0.6, 0.14, 0.04, "gold" if k < 4 else "wet", None if k < 4 else "tide")
    return m


# MARK: its halo

def halo(k):
    m = Mesh()
    O = v3(0, 0, 0)
    glow = "tide" if k == 4 else "glow"
    R = {1: 0.6, 2: 0.66, 3: 0.72, 4: 0.76}[k]
    flat_ring(m, O, Z, R - 0.035, R + 0.045, 0.07, "gold", 48)
    torus(m, O, Z, R - 0.06, 0.02 if k < 3 else 0.028, glow, 48, 6)
    n = {1: 8, 2: 12, 3: 16, 4: 16}[k]
    for j in range(n):
        a = 2 * math.pi * j / n
        d = v3(*rot2(a), 0)
        c = v3(-d[1], d[0], 0)
        if k == 1:
            gem(m, d * (R + 0.03), d, 0.035, "gold", 1.6)
            continue
        L = {2: (0.26, 0.13), 3: (0.3, 0.18), 4: (0.36, 0.2)}[k][j % 2]
        feather(m, d * (R + 0.02), d, c, L * 1.15, 0.1 if j % 2 == 0 else 0.07, 0.05, "gold" if k < 4 or j % 2 else "wet", glow if k >= 3 and j % 2 == 0 else None)
    return m


def wheel(k):
    m = Mesh()
    O = v3(0, 0, 0)
    glow = "tide" if k == 4 else "glow"
    flat_ring(m, O, Z, 0.46, 0.53, 0.06, "gold", 40)
    torus(m, O, Z, 0.44, 0.018, glow, 40, 6)
    for j in range(8):
        a = 2 * math.pi * j / 8
        d = v3(*rot2(a), 0)
        # An eye on it, each way it faces.
        for s in (-1, 1):
            lathe(m, tuple(d * 0.495 + Z * s * 0.025), (0, 0, s), [(0, 0.07), (0.02, 0.07)], "gold", 10, caps=True)
            gem(m, d * 0.495 + Z * s * 0.045, (0, 0, s), 0.045, "tide" if k == 4 else "gem")
        feather(m, d * 0.44, -d, v3(-d[1], d[0], 0), 0.16, 0.07, 0.04, "gold", None)
    return m


def reliquary():
    m = Mesh()
    # A small shrine high on its back, behind its neck, a light behind its gates; and the fork that holds the halo up.
    beam(m, (0, 1.8, 0.5), (0, 2.06, 0.62), 0.4, 0.16, "frame", up=Z, bevel=0.03)
    box(m, -0.27, 0.27, 1.99, 2.06, 0.42, 0.84, "gold", bevel=0.02, tags=tg())
    box(m, -0.19, 0.19, 2.06, 2.3, 0.46, 0.8, "paint", bevel=0.02, tags=tg())
    M = frame((0, 2.3, 0.63), (1, 0, 0), (0, 1, 0))
    fin(m, [(-0.25, 0), (0.25, 0), (0, 0.2)], M, 0.38, "gold", bevel=0.015)
    for x in (-0.1, 0, 0.1):
        light(m, (x, 2.09, 0.802), (x, 2.26, 0.802), 0.05, (0, 0, 1), "glow")
    for s in (-1, 1):
        light(m, (s * 0.192, 2.09, 0.63), (s * 0.192, 2.26, 0.63), 0.1, (s, 0, 0), "glow")
        # The fork, up round the ring.
        beam(m, (s * 0.22, 2.04, 0.78), (s * 0.4, 2.36, 0.84), 0.07, 0.07, "gold", up=Z, bevel=0.015)
        feather(m, (s * 0.39, 2.33, 0.86), (s * 0.3, 1, 0.06), X, 0.34, 0.13, 0.09, "gold", None)
    return m


# MARK: its shield

HC = (0.0, -0.16 + 0.2 * 4.3)


def drawn(m):
    """From the shield as drawn to its own frame."""
    bc.shift(m, (-bc.HANDLE[0], -bc.HANDLE[1], -bc.HANDLE[2]))
    return m


def boss(k):
    """On the middle of the shield (shard04), over the crossing of its cross."""
    m = Mesh()
    glow = "tide" if k == 4 else "glow"
    c = v3(HC[0], HC[1], bc.FACE_Z - 0.1)
    F = v3(0, 0, -1)
    r = {1: 0.36, 2: 0.44, 3: 0.5, 4: 0.52}[k]
    lathe(m, tuple(c), (0, 0, -1), [(0, r), (0.06, r), (0.12, r * 0.82)], "gold", 24)
    torus(m, c + F * 0.1, F, r * 0.88, 0.03, glow, 28, 6)
    gem(m, c + F * 0.11, F, r * 0.5, "tide" if k == 4 else "core", 0.75)
    flat_ring(m, c + F * 0.13, F, r * 0.48, r * 0.6, 0.06, "gold", 24)
    for j in range(6):
        a = 2 * math.pi * j / 6 + math.pi / 6
        d = v3(*rot2(a), 0)
        feather(m, c + F * 0.14 + d * r * 0.86, -d + F * 0.5, np.cross(F, d), r * 0.34, 0.1, 0.05, "gold", None)
    if k >= 2:
        n = {2: 12, 3: 16, 4: 16}[k]
        for j in range(n):
            a = 2 * math.pi * (j + 0.5) / n
            d = v3(*rot2(a), 0)
            L = {2: 0.36, 3: 0.56, 4: 0.66}[k] * (1 if j % 2 == 0 else 0.62)
            feather(m, c + F * (0.06 if j % 2 == 0 else 0.03) + d * r * 0.9, d, np.cross(F, d), L, 0.17 if j % 2 == 0 else 0.12, 0.07,
                    "wet" if k == 4 and j % 2 == 0 else "gold", glow if k >= 3 and j % 2 == 0 else None)
    return drawn(m)


def shield_wing(k, s):
    """On an upper side piece of the shield (shard05 its +X, shard03 its -X): feathers fanned out past its edge."""
    m = Mesh()
    mat, quill, tip = plume(k)
    z = -0.3
    root = v3(s * 1.72, 0.55, z)
    beam(m, (s * 1.73, 0.2, z - 0.03), (s * 1.79, 1.55, z - 0.03), 0.4, 0.26, "gold", up=X, bevel=0.03)
    for y in (0.4, 1.35):
        gem(m, (s * (1.77), y, z - 0.2), (0, 0, -1), 0.07, "tide" if k == 4 else "gem")
    n = 6 if k == 4 else 5
    for j in range(n):
        a = 1.22 - 0.27 * j
        L = (1.4 if k == 4 else 1.15) * (1 - 0.1 * j)
        d = v3(s * math.cos(a), math.sin(a), 0)
        feather(m, root + v3(s * 0.06, 0.75 - 0.19 * j, 0.0), d, v3(s * math.sin(a), -math.cos(a), 0), L, 0.25, 0.08, mat, quill, tip=tip, hook=0.5, bend=0.06)
    return drawn(m)


def shield_crest(k):
    """On the top middle piece of the shield (shard01): a sun rising over its crest."""
    m = Mesh()
    glow = "tide" if k == 4 else "glow"
    c = v3(0, 2.56, -0.4)
    lathe(m, tuple(c + Z * 0.1), (0, 0, -1), [(0, 0.3), (0.2, 0.3), (0.24, 0.22)], "gold", 20)
    gem(m, c - Z * 0.13, (0, 0, -1), 0.15, "tide" if k == 4 else "core")
    for j in range(7):
        a = math.pi / 2 + (j - 3) * 0.46
        d = v3(*rot2(a), 0)
        feather(m, c + d * 0.2, d, v3(-d[1], d[0], 0), (0.52 if j % 2 else 0.36) * (1.15 if k == 4 else 1), 0.15, 0.08, "gold", glow if j % 2 else None)
    return drawn(m)


# MARK: all of them

PARTS = [
    # name, maker, atlas, height of the joint standing, seed, then what the manifest says of it
    ("torso_armor_%d", torso_armor, (2, 3, 4), 1024, 4.09, 301, {"on": "torso", "feature": "armor"}),
    ("pelvis_armor_%d", pelvis_armor, (2, 3, 4), 1024, 3.62, 305, {"on": "pelvis", "feature": "armor"}),
    ("pauldron_r_%d", lambda k: pauldron_armor(k, 1), (2, 3, 4), 512, 5.89, 309, {"on": "upper_arm_r", "feature": "armor"}),
    ("pauldron_l_%d", lambda k: pauldron_armor(k, -1), (2, 3, 4), 512, 5.89, 313, {"on": "upper_arm_l", "feature": "armor"}),
    ("shin_armor_%d", shin_armor, (2, 3, 4), 512, 2.0, 317, {"on": "shin", "feature": "armor"}),
    ("wing_%d", wing, (2, 3, 4), 1024, 6.2, 321, {"feature": "armor"}),
    ("spear_%d", spear_mark, (2, 3, 4), 1024, 4.1, 80, {"on": "spear", "feature": "cannon", "replaces": True}),
    ("halo_%d", halo, (1, 2, 3, 4), 512, 7.0, 330, {"feature": "bubble"}),
    ("wheel_%d", wheel, (3, 4), 512, 7.0, 335, {"feature": "bubble"}),
    ("reliquary", reliquary, (1,), 512, 4.09, 338, {"on": "torso", "feature": "bubble"}),
    ("boss_%d", boss, (1, 2, 3, 4), 512, 4.4, 340, {"on": "shard04", "feature": "bubble"}),
    ("shield_wing_r_%d", lambda k: shield_wing(k, 1), (3, 4), 512, 4.4, 345, {"on": "shard05", "feature": "bubble"}),
    ("shield_wing_l_%d", lambda k: shield_wing(k, -1), (3, 4), 512, 4.4, 348, {"on": "shard03", "feature": "bubble"}),
    ("shield_crest_%d", shield_crest, (3, 4), 512, 4.4, 351, {"on": "shard01", "feature": "bubble"}),
]


def squeeze(model):
    """Its pictures saved again a little smaller on disk."""
    for kind in ("albedo", "orm", "emissive"):
        path = os.path.join(ROOT, "Assets", "models", model, "%s_%s.jpg" % (model, kind))
        if os.path.exists(path):
            picture = Image.open(path)
            picture.load()
            picture.save(path, quality=85)


def main():
    only = set(sys.argv[2:])
    path = os.path.join(ROOT, "Assets", "models", "cleric_marks.json")
    had = json.load(open(path))["parts"] if os.path.exists(path) else {}
    parts = {}
    for pattern, maker, marks, size, ground, seed, says in PARTS:
        for k in marks:
            name = pattern % k if "%" in pattern else pattern
            if only and name not in only and pattern.split("_%")[0] not in only and name in had:
                parts[name] = had[name]
                continue
            mesh = maker(k) if "%" in pattern else maker()
            px = size[k] if isinstance(size, dict) else size
            if os.environ.get("CLERIC_DRAFT"):
                px = max(px // 2, 512)
            pivot, _ = ba.write("cleric_mk_" + name, mesh, px, ground, seed + k)
            squeeze("cleric_mk_" + name)
            entry = {"model": "cleric_mk_" + name, "pivot": bm.r3(pivot, 5), **says, "from": k}
            if "%" in pattern:
                # (The topmost of them also for any mark past it.)
                entry["to"] = k if k != marks[-1] else 9
            parts[name] = entry
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (n, json.dumps(e)) for n, e in parts.items()) + "\n  }\n}\n")
    print("%d parts" % len(parts))


if __name__ == "__main__":
    main()
