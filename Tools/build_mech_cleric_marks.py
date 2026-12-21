#!/usr/bin/env python3
"""Makes what GABRIEL, the cleric (Tools/build_mech_cleric.py), is bought: the knight becomes a fortress. Each mark of
each of its upgrades is parts of its own that the game hangs on the mech's (Slipstream/Game/MechMarkLooks.swift):

    armour   plate over plate: Mk I (it comes with it) the first slabs on its chest, shoulders and shins; Mk II layered
             pauldrons, a breastplate, gauntlets, faulds, whole greaves and boots; Mk III twice as thick, its shoulders
             as wide as its shield, its helm sunk in a high gorget; Mk IV, on the tide, thicker still, in wet dark
             steel with water lit in its seams
    spear    Mk II side blades and a lit rib; Mk III its blade split round a burning core; Mk IV a trident of wet steel,
             a line of lit water wound up its haft
    bubble   a power pack on its back like a reliquary, growing from a shrine to a cathedral with its organ pipes; its
             shield thicker (every piece of it made again): a second rim, then straps, then a second slab; a halo behind
             its head, and from Mk III a wheel turning in it

The halo ("halo_N") and the wheel in it ("wheel_N") hang on nothing in the manifest: the game places them itself, and
turns them (Slipstream/Game/MarkLooksCleric.swift). The halo stands across Z.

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


def gem(m, c, axis, r, mat="gem", deep=0.6, sides=14):
    lathe(m, tuple(c), tuple(axis), [(0, r), (r * deep * 0.6, r * 0.72), (r * deep, 0.0)], mat, sides, caps=False, tags={"glow_core": True})


def rot2(a):
    return math.cos(a), math.sin(a)


# MARK: plate

# What each mark's heavy plates are of, its second plates, and the light in its seams.
def steel(k):
    return ("wet", "wet", "tide") if k == 4 else ("paint", "paint2", "glow")


def dome(m, c, axes, R, t0, t1, span, thick, mat, rim=0.07):
    """A thick curved plate on an ellipsoid, a heavy gold rim round its lower edge."""
    c = np.asarray(c, dtype=np.float64)
    T, P = np.meshgrid(np.linspace(t0, t1, 5), np.linspace(-span, span, 13), indexing="ij")
    plate(m, ellipsoid(c, axes, R, T, P), thick, mat, c)
    if rim:
        T, P = np.meshgrid(np.linspace(t1 - rim, t1 + rim * 0.6, 2), np.linspace(-span - 0.03, span + 0.03, 13), indexing="ij")
        plate(m, ellipsoid(c, axes, tuple(r + 0.035 for r in R), T, P), thick + 0.06, "gold", c)


def seam(m, f, pts, lift, mat, w=0.035):
    """A line of light along points (u, v) on a surface."""
    for a, b in zip(pts[:-1], pts[1:]):
        (p, n), (q, o) = f(*a), f(*b)
        light(m, p + n * lift, q + o * lift, w, n + o, mat)


def bolts(m, pts, z, r=0.035):
    for x, y in pts:
        lathe(m, (x, y, z), (0, 0, -1), [(0, r), (r * 0.5, r), (r * 0.8, r * 0.6)], "gold", 6, caps=True)


# MARK: its helm, neck and chest

# How high the gorgets' rims come in front: under the visor's hinge (`bc.HINGE`), so it opens over them.
GORGET_FRONT = 1.95

def gorget(m, r, low, front, rise, thick, mat):
    """A high collar of plate all round the neck, its rim lowest in front, highest behind. In front it is cut down
    under the helm's chin, wide enough for the visor to swing down over it and lie open (`bc.visor`)."""
    th = np.linspace(0, 2 * math.pi, 49)
    c, s = np.cos(th), np.sin(th)
    ahead = np.clip((s - 0.55) / 0.3, 0, 1)
    ahead = ahead * ahead * (3 - 2 * ahead)
    top = front + rise * (1 - ahead)
    def ring(y, grow):
        return np.stack([(0.56 + grow) * c, np.broadcast_to(y, th.shape), -0.02 - s * np.where(s >= 0, 0.6 + grow, 0.46 + grow)], 1)
    G = np.array([ring(low, r), ring((low + top) / 2, r * 0.45), ring(top, 0.0)])
    plate(m, G, thick, mat, v3(0, low - 0.4, 0))
    rim = np.array([ring(top - 0.05, 0.02), ring(top + 0.03, 0.02)])
    plate(m, rim, thick + 0.03, "gold", v3(0, low - 0.4, 0))


def torso_armor(k):
    m = Mesh()
    mat, mat2, glow = steel(k)
    at, normal = bc.surface(bc.CHEST, bc.CHEST_E1, bc.CHEST_E2)
    f = bc.on_surface(at, normal)
    lift = {1: 0.11, 2: 0.18, 3: 0.27, 4: 0.3}[k]
    thick = {1: 0.07, 2: 0.12, 3: 0.18, 4: 0.2}[k]
    # The slab over the chest, in two halves, bolted.
    for s in (-1, 1):
        gsheet(m, f, [(s * 0.07, 1.04), (s * 0.07, 1.8), (s * 0.92, 1.77), (s * 0.98, 1.36), (s * 0.68, 0.94)], lift, thick, mat, trim=0.045, nu=7, nv=6)
        if k >= 3:
            # A second slab on that.
            gsheet(m, f, [(s * 0.24, 1.42), (s * 0.24, 1.76), (s * 0.82, 1.72), (s * 0.84, 1.46)], lift + 0.1, 0.12, mat2 if k == 4 else "paint", trim=0.04, nu=5, nv=4)
            seam(m, f, [(s * 0.2, 1.3), (s * 0.5, 1.26), (s * 0.84, 1.36)], lift + 0.01, glow, 0.045)
        elif k == 2:
            seam(m, f, [(s * 0.2, 1.3), (s * 0.5, 1.26), (s * 0.84, 1.36)], lift + 0.005, glow)
        # The yoke, over the top of the shoulder.
        h = {1: 0.1, 2: 0.14, 3: 0.2, 4: 0.22}[k]
        beam(m, (s * 0.4, 2.0, -0.02), (s * 0.94, 1.95, -0.02), 0.86, h, mat2, up=Y, bevel=0.04)
        beam(m, (s * 0.88, 1.955, -0.02), (s * 0.96, 1.945, -0.02), 0.9, h + 0.05, "gold", up=Y, bevel=0.02)
        if k >= 3:
            # And down the flank.
            gsheet(m, f, [(s * 0.66, 0.6), (s * 0.7, 0.88), (s * 0.96, 1.12), (s * 0.82, 0.7)], 0.14, 0.1, mat2, trim=0.03, nu=4, nv=4)
    # A heavy cross down the middle, over both.
    cross_on(m, f, 0.0, 1.38, {1: 0.62, 2: 0.74, 3: 0.86, 4: 0.9}[k], {1: 0.11, 2: 0.14, 3: 0.18, 4: 0.18}[k], lift + 0.02, 0.1)
    if k >= 2:
        p, n = f(0.0, 1.38 + 0.15)
        gem(m, p + n * (lift + 0.07), n, 0.1, "tide" if k == 4 else "core")
        # The belly, in thick lames.
        at2, normal2 = bc.surface(bc.ABDOMEN, (2.8, 2.2), (2.8, 2.6))
        g = bc.on_surface(at2, normal2)
        for j, (y0, y1, w) in enumerate(((0.1, 0.33, 0.34), (0.36, 0.6, 0.4))):
            gsheet(m, g, [(-w, y1), (w, y1), (w * 0.86, y0 + 0.06), (0, y0), (-w * 0.86, y0 + 0.06)], 0.1 + 0.03 * j + 0.02 * (k - 2), 0.09, mat2 if j else mat, trim=0.03, nu=6, nv=4)
    # The neck.
    # (Their fronts no higher than GORGET_FRONT: under the visor's hinge, which it lies open over.)
    if k == 1:
        gorget(m, 0.12, 1.88, GORGET_FRONT, 0.12, 0.06, mat)
    elif k == 2:
        gorget(m, 0.2, 1.84, GORGET_FRONT, 0.3, 0.09, mat)
    else:
        gorget(m, 0.3, 1.8, GORGET_FRONT, 0.52, 0.13, mat)
        gorget(m, 0.42, 1.78, GORGET_FRONT - 0.03, 0.24, 0.1, mat2)
        # The helm: a brow of plate, cheeks, a bigger crest.
        hat, hn = bc.surface(bc.HEAD, bc.HEAD_E1, bc.HEAD_E2)
        hf = bc.on_surface(hat, hn)
        gsheet(m, hf, [(-0.31, 2.36), (0.31, 2.36), (0.28, 2.52), (0, 2.6), (-0.28, 2.52)], 0.03, 0.06, mat, trim=0.025, nu=6, nv=4)
        gem(m, hf(0, 2.46)[0] + hf(0, 2.46)[1] * 0.03, hf(0, 2.46)[1], 0.06, "tide" if k == 4 else "gem")
        M = frame((0, 0, 0), (0, 0, -1), (0, 1, 0))
        fin(m, [(0.5, 2.5), (0.42, 2.74), (0.14, 2.94), (-0.16, 2.96), (-0.4, 2.76), (-0.38, 2.5)], M, 0.11, "gold", bevel=0.025)
    return m


# MARK: its hips

def pelvis_armor(k):
    m = Mesh()
    mat, mat2, glow = steel(k)
    thick = {2: 0.11, 3: 0.15, 4: 0.17}[k]
    # A heavy belt.
    g = {2: 0.07, 3: 0.12, 4: 0.14}[k]
    rings = []
    at = spec_at(bc.PELVIS)
    for y, grow in ((0.06, g * 0.7), (0.1, g), (0.28, g), (0.32, g * 0.7)):
        hw, front, back, zc = at(min(y, 0.26))
        rings.append(sring((0, y, zc), X, -Z, hw + grow, (front + grow, back + grow), (2.6, 2.4), (2.6, 2.4), 28))
    loft(m, rings, mat2, caps=(True, True))
    lathe(m, (0, 0.19, -0.5), (0, 0, -1), [(0, 0.26), (0.12, 0.26), (0.17, 0.2)], "gold", 8, phase=math.pi / 8)
    gem(m, (0, 0.19, -0.67), (0, 0, -1), 0.12, "tide" if k == 4 else "core")
    for s in (-1, 1):
        n = {2: 3, 3: 4, 4: 4}[k]
        for j in range(n):
            w = {2: 0.5, 3: 0.56, 4: 0.58}[k] - 0.03 * j
            x = 1.24 + (0.05 if k > 2 else 0) + 0.07 * j
            M = frame((s * x, 0.06 - 0.33 * j, 0.02), (0, 0, -1), (-s * (0.2 + 0.03 * j), 1, 0))
            o = [(-w, 0.22), (w, 0.22), (w * 0.97, -0.16), (w * 0.5, -0.27), (-w * 0.5, -0.27), (-w * 0.97, -0.16)]
            gfin(m, o, M, thick, mat if j % 2 == 0 else mat2, trim=0.04, bevel=0.03, out=(s, 0, 0))
            z = M[:3, 2] * (1 if M[0, 2] * s > 0 else -1)
            Mi = M.copy()
            Mi[:3, 3] -= z * thick * 1.02
            fin(m, bc.offset_convex(o, 0.02), Mi, thick * 0.6, "frame", bevel=0.01)
            c = M[:3, 3] + z * (thick / 2 + 0.002)
            if j == 0:
                cross_on(m, lambda u, v, c=c, M=M, z=z: (c + M[:3, 0] * u + M[:3, 1] * v + z * 0.015, z), 0, 0.0, 0.4, 0.085, 0, 0.05)
            elif k >= 3:
                light(m, c - M[:3, 0] * w * 0.75 - M[:3, 1] * 0.02, c + M[:3, 0] * w * 0.75 - M[:3, 1] * 0.02, 0.04, z, glow)
        beam(m, (s * 0.7, 0.18, 0), (s * 1.26, 0.18, 0), 0.5, 0.18, "frame", up=Y, bevel=0.03)
    return m


# MARK: its shoulders and arms

def pauldron_armor(k, s):
    m = Mesh()
    mat, mat2, glow = steel(k)
    # (The left one less far out: the shield hangs close by it.)
    c = v3(s * ({1: 0.11, 2: 0.16, 3: 0.25, 4: 0.28}[k] - (0.05 * (k - 1) if s < 0 else 0)), {1: 0.02, 2: 0.04, 3: 0.08, 4: 0.1}[k], 0)
    axes = ((s * 0.35, 1, 0), (s, -0.35, 0), (0, 0, -1))
    R = {1: (0.56, 0.6, 0.61), 2: (0.6, 0.66, 0.72), 3: (0.68, 0.76, 0.86), 4: (0.71, 0.8, 0.92)}[k]
    thick = {1: 0.07, 2: 0.11, 3: 0.16, 4: 0.18}[k]
    # The great shell of it, its rim of gold; a smaller one over the top, a lame under.
    dome(m, c, axes, R, 0.0 if k == 1 else 0.5, {1: 0.8, 2: 1.5, 3: 1.6, 4: 1.6}[k], {1: math.pi, 2: 2.0, 3: 2.0, 4: 2.0}[k], thick, mat)
    if k >= 2:
        dome(m, c, axes, tuple(r + 0.07 for r in R), 0.0, 0.72, math.pi, thick, mat2 if k == 4 else "paint", rim=0.08)
        dome(m, c + v3(0, -0.12, 0), axes, tuple(r - 0.02 for r in R), 1.55, 2.0, 1.5, thick * 0.8, mat2)
    if k >= 3:
        dome(m, c, axes, tuple(r + 0.15 for r in R), 0.0, 0.4, math.pi, 0.1, "gold", rim=0)
        dome(m, c + v3(0, -0.3, 0), axes, tuple(r - 0.1 for r in R), 1.65, 2.1, 1.4, thick * 0.7, mat)
        # Light between its shells.
        sh = lambda u, v: (ellipsoid(c, axes, R, np.array(u), np.array(v)), unit(ellipsoid(c, axes, R, np.array(u), np.array(v)) - c))
        for t in (0.88, 1.42):
            seam(m, sh, [(t, q) for q in np.linspace(-1.5, 1.5, 8)], 0.01, glow, 0.045)
    # A slab on its face, a cross on that.
    if k >= 2:
        p0 = ellipsoid(c, axes, R, np.array(1.15), np.array(0.0))
        n0 = unit(v3(s, 0.35, 0))
        M = mframe(p0 + n0 * 0.06, n0)
        w = {2: 0.26, 3: 0.32, 4: 0.34}[k]
        gfin(m, [(-w, 0.28), (w, 0.28), (w, -0.16), (0, -0.36), (-w, -0.16)], M, 0.12, mat, trim=0.04, bevel=0.03, out=n0)
        cross_on(m, lambda u, v: (M[:3, 3] + M[:3, 0] * u + M[:3, 1] * v + n0 * 0.075, n0), 0, 0, 0.44, 0.09, 0, 0.05, "tide" if k == 4 else "gold")
    # The upper arm, cased.
    g = {1: 0.03, 2: 0.08, 3: 0.13, 4: 0.15}[k]
    spec = [(-0.5, 0.22 + g, 0.23 + g, 0.23 + g), (-0.72, 0.26 + g, 0.27 + g, 0.27 + g), (-0.98, 0.25 + g, 0.26 + g, 0.26 + g), (-1.04, 0.2 + g, 0.21 + g, 0.21 + g)]
    if k >= 2:
        loft(m, shell_y(spec, e1=(2.8, 2.8), e2=(2.8, 2.8), n=20), mat)
        ring_band(m, -0.99, -0.92, spec_at(spec), 0.03, "gold", n=20, e=(2.8, 2.8))
    return m


def forearm_armor(k, s):
    m = Mesh()
    mat, mat2, glow = steel(k)
    g = {2: 0.1, 3: 0.17, 4: 0.2}[k]
    # (On the inside no thicker than it was: the left one lies along the back of the shield.)
    def ring(y, q):
        out, inn, z = 0.22 + g * q, 0.25, 0.21 + g * q
        return sring((0, y, 0), X, -Z, (out, inn) if s > 0 else (inn, out), z, (3.0, 3.0), (3.0, 3.0), 24)
    loft(m, [ring(-0.3, 0.45), ring(-0.48, 1.0), ring(-0.84, 1.0), ring(-0.9, 0.8)], mat)
    for y0, y1 in ((-0.9, -1.04), (-0.4, -0.45)):
        loft(m, [ring(y0, 1.15), ring(y1, 1.15)], "gold")
    # A slab down its outside, the back of the hand plated, and the elbow.
    x = s * (0.22 + g)
    M = frame((x + s * 0.05, -0.66, 0), (0, 0, -1), (0, 1, 0))
    gfin(m, [(-0.2, 0.2), (0.2, 0.2), (0.22, -0.2), (-0.22, -0.2)], M, 0.1, mat2 if k == 4 else "paint", trim=0.035, bevel=0.025, out=(s, 0, 0))
    for z in (-0.12, 0.12):
        light(m, (x + s * 0.104, -0.5, z), (x + s * 0.104, -0.82, z), 0.04, (s, 0, 0), glow)
    if s < 0:
        back_of_hand(m, s, mat)
    c = v3(0, -0.02, 0.08)
    dome(m, c, ((0, 0.1, 1), (0, 1, 0), (1, 0, 0)), (0.2 + g, 0.25 + g * 0.6, 0.25 + g * 0.6), 0.0, 1.2, math.pi, 0.08, mat2)
    return m


def back_of_hand(m, s, mat):
    M = frame((s * 0.23, -1.26, 0), (0, 0, -1), (0, 1, 0))
    gfin(m, [(-0.22, 0.18), (0.22, 0.18), (0.23, -0.1), (0, -0.2), (-0.23, -0.1)], M, 0.1, mat, trim=0.03, bevel=0.025, out=(s, 0, 0))


def fingers_armor(k):
    """The right fist's back-of-the-hand plate: on its fingers (they open to let go of the spear and lift the pilot,
    `MechBoardingCleric.swift`), turning with them about the knuckles."""
    m = Mesh()
    mat, _, _ = steel(k)
    back_of_hand(m, 1, mat)
    bc.shift(m, -bc.KNUCKLE)
    return m


# MARK: its legs

def thigh_armor(k):
    m = Mesh()
    mat, mat2, glow = steel(k)
    at, normal = bc.surface(bc.THIGH_SHELL, bc.THIGH_E1, bc.THIGH_E2)
    f = bc.on_surface(at, normal)
    lift = {2: 0.12, 3: 0.17, 4: 0.19}[k]
    gsheet(m, f, [(-0.24, -0.3), (0.24, -0.3), (0.24, -1.1), (0.0, -1.28), (-0.24, -1.1)], lift, lift - 0.03, mat, trim=0.04, nu=5, nv=7)
    cross_on(m, f, 0.0, -0.68, 0.5, 0.1, lift + 0.03, 0.06)
    bat, bn = bc.back_surface(bc.THIGH_SHELL, bc.THIGH_E1, bc.THIGH_E2)
    sheet(m, bc.on_surface(bat, bn), [(-0.24, -0.35), (0.24, -0.35), (0.2, -1.1), (-0.2, -1.1)], lift * 0.7, lift * 0.6, mat2, nu=4, nv=5)
    if k >= 3:
        for sd in (-1, 1):
            seam(m, f, [(sd * 0.28, -0.4), (sd * 0.28, -1.0)], 0.02, glow, 0.04)
    return m


def shin_armor(k):
    m = Mesh()
    mat, mat2, glow = steel(k)
    g = {1: 0.0, 2: 0.07, 3: 0.14, 4: 0.16}[k]
    # A thicker cop over the knee.
    c = v3(0, 0.02, -0.14)
    axes = ((0, 0.1, -1), (0, 1, 0), (1, 0, 0))
    r = {1: 0.0, 2: 0.03, 3: 0.07, 4: 0.09}[k]
    T, P = np.meshgrid(np.linspace(0.5, 1.4, 5), np.linspace(-np.pi, np.pi, 17), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.31 + r, 0.42 + r, 0.4 + r), T, P), 0.09 + r * 0.5, mat, c)
    for t0, t1 in ((0.46, 0.6), (1.32, 1.46)):
        T, P = np.meshgrid(np.linspace(t0, t1, 2), np.linspace(-np.pi, np.pi, 17), indexing="ij")
        plate(m, ellipsoid(c, axes, (0.335 + r, 0.44 + r, 0.42 + r), T, P), 0.1, "gold", c)
    at, normal = bc.surface(bc.SHIN_SHELL, bc.SHIN_E1, bc.SHIN_E2)
    spec, e1, e2 = bc.SHIN_SHELL, bc.SHIN_E1, bc.SHIN_E2
    if k >= 2:
        # The greave: a whole casing, flared over the boot.
        e1, e2 = (2.6, 2.6), (2.6, 2.6)
        spec = [(-0.36, 0.3, 0.33, 0.3), (-0.56, 0.33 + g, 0.36 + g, 0.36 + g * 0.3), (-1.24, 0.31 + g, 0.34 + g, 0.31 + g * 0.5),
                (-1.58, 0.35 + g * 1.1, 0.38 + g, 0.33 + g * 0.6), (-1.64, 0.33 + g, 0.36 + g, 0.31 + g * 0.5)]
        loft(m, shell_y(spec, e1=e1, e2=e2, n=24), mat)
        ring_band(m, -1.6, -1.5, spec_at(spec), 0.035, "gold", n=24, e=(2.6, 2.6))
        ring_band(m, -0.64, -0.56, spec_at(spec), 0.03, "gold", n=24, e=(2.6, 2.6))
        at, normal = bc.surface(spec, e1, e2)
    f = bc.on_surface(at, normal)
    lift = {1: 0.11, 2: 0.1, 3: 0.14, 4: 0.15}[k]
    gsheet(m, f, [(-0.23, -0.62), (0.23, -0.62), (0.22, -1.3), (0, -1.46), (-0.22, -1.3)], lift, lift - 0.03, mat2 if k == 4 else "paint", trim=0.04, nu=5, nv=6)
    if k >= 2:
        seam(m, f, [(0, -0.75), (0, -1.28)], lift + 0.005, glow, 0.06)
    if k >= 3:
        for sd in (-1, 1):
            M = frame((sd * (0.36 + g), -1.0, 0.02), (0, 0, -1), (0, 1, 0))
            gfin(m, [(-0.2, 0.3), (0.2, 0.3), (0.2, -0.26), (0, -0.38), (-0.2, -0.26)], M, 0.08, mat2, trim=0.03, bevel=0.02, out=(sd, 0, 0))
    return m


def boot(k):
    m = Mesh()
    mat, mat2, glow = steel(k)
    g = {2: 0.06, 3: 0.11, 4: 0.13}[k]
    def ring(z, w, yc, top, bot):
        return sring((0, yc, z), X, Y, w, (top, bot), (3.0, 2.4), (3.4, 3.4), 20)
    body = [(0.42, 0.28 + g, -0.17, 0.1, 0.14), (0.22, 0.34 + g, -0.15, 0.15, 0.16), (-0.1, 0.38 + g, -0.14, 0.17 + g * 0.3, 0.17),
            (-0.36, 0.39 + g, -0.17, 0.15 + g * 0.9, 0.14), (-0.66, 0.38 + g, -0.2, 0.11 + g * 0.9, 0.11), (-0.92, 0.33 + g, -0.22, 0.08 + g * 0.8, 0.09),
            (-1.02, 0.24 + g, -0.23, 0.05 + g * 0.6, 0.07)]
    loft(m, [ring(*r) for r in body], mat)
    for (a, b, u) in ((3, 4, 0.1), (3, 4, 0.75)):
        z0, z1 = [tuple(p + (q - p) * t for p, q in zip(body[a], body[b])) for t in (u, u + 0.22)]
        loft(m, [ring(r[0], r[1] + 0.02, r[2], r[3] + 0.03, r[4]) for r in (z0, z1)], "gold")
    # A great cap on the toe, a heel behind, a thick sole.
    loft(m, [ring(r[0] - (0.02 if j else 0), r[1] + 0.025, r[2], r[3] + 0.03, r[4] + 0.005) for j, r in enumerate(body[-2:])], "gold")
    box(m, -0.24 - g * 0.6, 0.24 + g * 0.6, -0.31, -0.1, 0.36, 0.5, "gold", bevel=0.04, tags=tg())
    M = frame((0, -bc.ANKLE + 0.035, 0), (1, 0, 0), (0, 0, -1))
    w = 0.42 + g
    fin(m, [(-w * 0.7, -0.5), (w * 0.7, -0.5), (w, -0.2), (w, 0.66), (w * 0.8, 0.96), (w * 0.4, 1.06), (-w * 0.4, 1.06), (-w * 0.8, 0.96), (-w, 0.66), (-w, -0.2)],
        M, 0.07, "frame", bevel=0.02)
    if k >= 3:
        for sd in (-1, 1):
            light(m, (sd * (0.39 + g + 0.004), -0.15, 0.1), (sd * (0.39 + g + 0.004), -0.18, -0.55), 0.04, (sd, 0, 0), glow)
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
        n = 40
        pts = [v3(0.083 * math.cos(j * 0.82), 0.083 * math.sin(j * 0.82), -0.55 - 2.0 * j / n) for j in range(n + 1)]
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
    flat_ring(m, O, Z, R - 0.035, R + 0.045, 0.07, "gold", 40)
    torus(m, O, Z, R - 0.06, 0.02 if k < 3 else 0.028, glow, 40, 5)
    n = {1: 8, 2: 12, 3: 16, 4: 16}[k]
    for j in range(n):
        a = 2 * math.pi * j / n
        d = v3(*rot2(a), 0)
        c = v3(-d[1], d[0], 0)
        if k == 1:
            gem(m, d * (R + 0.03), d, 0.035, "gold", 1.6)
            continue
        L = {2: (0.2, 0.1), 3: (0.18, 0.11), 4: (0.16, 0.1)}[k][j % 2]
        feather(m, d * (R + 0.02), d, c, L * 1.15, 0.1 if j % 2 == 0 else 0.07, 0.05, "gold" if k < 4 or j % 2 else "wet", glow if k >= 3 and j % 2 == 0 else None)
    return m


def wheel(k):
    m = Mesh()
    O = v3(0, 0, 0)
    glow = "tide" if k == 4 else "glow"
    flat_ring(m, O, Z, 0.46, 0.53, 0.06, "gold", 32)
    torus(m, O, Z, 0.44, 0.018, glow, 32, 4)
    for j in range(8):
        a = 2 * math.pi * j / 8
        d = v3(*rot2(a), 0)
        # An eye on it, each way it faces.
        for s in (-1, 1):
            lathe(m, tuple(d * 0.495 + Z * s * 0.025), (0, 0, s), [(0, 0.07), (0.02, 0.07)], "gold", 8, caps=True)
            gem(m, d * 0.495 + Z * s * 0.045, (0, 0, s), 0.045, "tide" if k == 4 else "gem", sides=7)
        feather(m, d * 0.44, -d, v3(-d[1], d[0], 0), 0.16, 0.07, 0.04, "gold", None)
    return m


def reliquary(k):
    """Its power pack: a reliquary like a small cathedral, carried behind its shoulders over the cape, lit inside; and
    the halo's fork."""
    m = Mesh()
    mat, mat2, glow = steel(k)
    w = {1: 0.42, 2: 0.5, 3: 0.64, 4: 0.7}[k]
    y0, y1 = {1: (1.78, 2.34), 2: (1.72, 2.42), 3: (1.62, 2.54), 4: (1.6, 2.58)}[k]
    z1 = {1: 1.28, 2: 1.36, 3: 1.5, 4: 1.56}[k]
    # Over the cape from the back plate.
    for s in (-1, 1):
        beam(m, (s * 0.28, 1.84, 0.56), (s * 0.28, 2.08, 0.66), 0.2, 0.16, "frame", up=Z, bevel=0.03)
        beam(m, (s * 0.28, 2.06, 0.6), (s * 0.28, 2.06, 1.1), 0.2, 0.14, "gold", up=Y, bevel=0.03)
    # The body of it, drawn in below; its plinth and its roof.
    bm.taper(m, "y", y0, y1, (-w * 0.82, w * 0.82, 1.06, z1 - 0.08), (-w, w, 0.94, z1), mat, bevel=0.05, tags=tg())
    box(m, -w - 0.05, w + 0.05, y1 - 0.06, y1 + 0.04, 0.92, z1 + 0.05, "gold", bevel=0.02, tags=tg())
    bm.taper(m, "y", y0 - 0.07, y0 + 0.04, (-w * 0.7, w * 0.7, 1.1, z1 - 0.12), (-w * 0.88, w * 0.88, 1.05, z1 - 0.03), "gold", bevel=0.02, tags=tg())
    M = frame((0, y1 + 0.04, (0.94 + z1) / 2), X, Y)
    fin(m, [(-w, 0), (w, 0), (0, w * 0.5)], M, z1 - 0.9, mat2, bevel=0.03)
    M[:3, 3] = v3(0, y1 + 0.03, z1 + 0.02)
    fin(m, [(-w * 1.08, 0), (w * 1.08, 0), (0, w * 0.6)], M, 0.07, "gold", bevel=0.015)
    gem(m, (0, y1 + 0.03 + w * 0.2, z1 + 0.05), Z, 0.09, "tide" if k == 4 else "core")
    # Its windows: tall lights between pillars.
    n = {1: 2, 2: 2, 3: 3, 4: 3}[k]
    for j in range(n):
        x = (j - (n - 1) / 2) * 1.5 * w / n
        a = v3(x, y0 + 0.12, z1 - 0.055)
        b = v3(x, y1 - 0.14, z1 - 0.005)
        light(m, a, b, 0.1, Z, "tide" if k == 4 else "core")
    for j in range(n + 1):
        x = (j - n / 2) * 1.5 * w / n
        beam(m, (x, y0 + 0.02, z1 - 0.06), (x, y1 - 0.04, z1 + 0.0), 0.06, 0.07, "gold", up=Z, bevel=0.015)
    # Its towers: pipes of an organ, stepping down to each side.
    towers = {1: (), 2: ((0.15, 2.66, 0.13),), 3: ((0.17, 2.86, 0.16), (0.46, 2.56, 0.14)), 4: ((0.18, 2.92, 0.18), (0.5, 2.66, 0.16), (0.78, 2.38, 0.14))}[k]
    for x, top, r in towers:
        for s in (-1, 1):
            p = (s * (w + x), y0 + 0.12 + x * 0.3, 1.1 + (z1 - 1.1) * 0.45)
            h = top - p[1]
            lathe(m, p, (0, 1, 0), [(0, r * 0.5), (0.06, r), (h * 0.45, r), (h * 0.45, r * 1.2), (h * 0.45 + 0.08, r * 1.2), (h * 0.45 + 0.08, r), (h - 0.16, r),
                                    (h - 0.16, r * 1.25), (h, r * 1.25)],
                  [mat, mat, "gold", "gold", "gold", mat, "gold", "gold"], 8)
            lathe(m, (p[0], top - 0.005, p[2]), (0, 1, 0), [(0, r * 0.8), (0.03, r * 0.6), (0.03, 0)], glow, 8, caps=False)
            for dy in (0.1, h * 0.45 + 0.14):
                light(m, (p[0], p[1] + dy, p[2] + r * 0.93), (p[0], p[1] + dy + h * 0.28, p[2] + r * 0.93), 0.05, Z, glow)
    if towers:
        x = w + towers[-1][0]
        for y in (y0 + 0.4, ):
            beam(m, (-x, y, 1.1 + (z1 - 1.1) * 0.45), (x, y, 1.1 + (z1 - 1.1) * 0.45), 0.14, 0.14, "frame", up=Y, bevel=0.02)
    # The fork, up round the halo.
    for s in (-1, 1):
        beam(m, (s * 0.26, 2.06, 0.72), (s * 0.42, 2.5, 0.7), 0.09, 0.09, "gold", up=Z, bevel=0.02)
    return m


# MARK: its shield

HC = (0.0, -0.16 + 0.2 * 4.3)


def boss(m, k):
    """On the middle of the shield, over the crossing of its cross (in the shield as drawn)."""
    glow = "tide" if k == 4 else "glow"
    front = {1: -0.48, 2: -0.5, 3: -0.62, 4: -0.64}[k]
    c = v3(HC[0], HC[1], front)
    F = v3(0, 0, -1)
    r = {1: 0.34, 2: 0.42, 3: 0.52, 4: 0.55}[k]
    lathe(m, tuple(c), (0, 0, -1), [(-0.1, r * 1.12), (0.05, r * 1.12), (0.05, r), (0.14, r), (0.2, r * 0.82)], "gold", 8 if k >= 2 else 20, phase=math.pi / 8)
    flat_ring(m, c + F * 0.19, F, r * 0.64, r * 0.74, 0.05, glow, 28)
    gem(m, c + F * 0.17, F, r * 0.52, "tide" if k == 4 else "core", 0.7)


def wide_outline(o):
    """The shield's outline, `o` wider at each side and a little taller at the top; its point where it was."""
    return [(x * (bc.SHIELD_X + o) / bc.SHIELD_X, y + (o * 0.5 if y > 2 else 0)) for x, y in bc.shield_outline()]


def slab_quarters(k):
    """The second slab, in four quarters round the great cross: outlines."""
    out = []
    for sx in (-1, 1):
        for P in ([(0.42, 1.06), (0.5, 1.95), (0.66, 2.24), (1.52, 2.24), (1.52, 1.22), (1.2, 1.1)], [(0.4, 0.34), (1.2, 0.26), (1.5, 0.1), (1.4, -1.42), (0.46, -2.3), (0.42, -1.6)]):
            Q = [(sx * x, y) for x, y in P]
            out.append(Q if sx > 0 else Q[::-1])
    return out


def heavy_elements(k):
    """What its bubble's mark bolts on the shield, as `bc.shield_elements` has it: (outline, back, front, material, bevel)."""
    E = []
    mat, mat2, glow = steel(k)
    zf = bc.FACE_Z
    o = {1: 0.05, 2: 0.14, 3: 0.24, 4: 0.28}[k]
    deep = {1: -0.5, 2: -0.56, 3: -0.64, 4: -0.66}[k]
    # A rim outside the rim, as thick as the shield is and more.
    for poly in bc.rim_strips(wide_outline(o), o + 0.2):
        E.append((poly, bc.BACK_Z + 0.01, deep, mat2 if k == 4 else "paint", 0.04))
    for poly in bc.rim_strips(wide_outline(o * 0.45), o * 0.4 + 0.1):
        E.append((poly, deep + 0.01, deep - 0.035, "gold", 0.012))
    if k >= 3:
        for poly in bc.rim_strips(wide_outline(o * 0.82), 0.035):
            E.append((poly, deep + 0.01, deep - 0.012, glow, 0.0))
    # Straps across it, and its bottom shod in gold.
    if k >= 2:
        for y in (1.62, -1.5):
            hw = 1.66 if y > 0 else 1.5
            E.append((rect(-hw, hw, y - 0.12, y + 0.12), zf + 0.02, deep + 0.03, "gold", 0.03))
    E.append(([(0, bc.SHIELD_POINT), (0.62 + o, -2.72 + o * 0.5), (0.3, -2.3), (-0.3, -2.3), (-0.62 - o, -2.72 + o * 0.5)], zf + 0.02, deep - 0.05, "gold", 0.04))
    if k >= 3:
        z = -0.6 if k == 3 else -0.62
        for P in slab_quarters(k):
            E.append((bc.offset_convex(P, 0.05), zf + 0.02, z + 0.06, "gold", 0.02))
            E.append((P, zf + 0.02, z, mat, 0.03))
            inner = bc.offset_convex(P, -0.12)
            n = len(inner)
            for a, b in zip(inner, inner[1:] + inner[:1]):
                E.append((bc.quad_along(a, b, 0.035), z + 0.01, z - 0.012, glow, 0.0))
        # The cross again, over the slabs.
        for poly in bc.cross_pieces(4.38, 0.5, arm=2.7, cy=-0.16, flare=True):
            E.append((poly, zf - 0.02, z - 0.06, "gold", 0.03))
        # The crown of it: battlements half as high again.
        for x0, x1, top in ((-1.4, -0.9, 2.86), (0.9, 1.4, 2.86), (-0.46, 0.46, 2.98)):
            E.append((rect(x0, x1, 2.42, top), bc.BACK_Z, deep - 0.02, mat2 if k == 4 else "paint", 0.04))
            E.append((rect(x0 - 0.03, x1 + 0.03, top - 0.12, top + 0.02), bc.BACK_Z + 0.02, deep - 0.05, "gold", 0.03))
    elif k == 2:
        for sx in (-1, 1):
            E.append((rect(*sorted((sx * 1.1, sx * 1.5)), 0.2, 1.2), zf + 0.02, -0.5, "paint", 0.03))
            E.append((rect(*sorted((sx * 1.04, sx * 1.4)), -1.2, -0.1), zf + 0.02, -0.5, "paint", 0.03))
    return E


def shard(k, i):
    """Piece i of the shield (bc.shield_shard), with what its bubble's mark bolts on it."""
    if k >= 3:
        # What the second slab covers is left out: the first cross, and the light round it.
        whole = bc.shield_elements
        bc.shield_elements = lambda: [e for e in whole() if e[3] != "glow" and not (e[3] == "gold" and e[2] < bc.RIM_Z and e[1] < bc.FACE_Z + 0.05)]
        m, _ = bc.shield_shard(i)
        bc.shield_elements = whole
    else:
        m, _ = bc.shield_shard(i)
    r, c = divmod(i, 3)
    g = bc.SEAM / 2
    x0, x1, y1, y0 = bc.COLS[c], bc.COLS[c + 1], bc.ROWS[r], bc.ROWS[r + 1]
    cx0, cx1 = x0 + (g if c > 0 else -1.0), x1 - (g if c < 2 else -1.0)
    cy0, cy1 = y0 + (g if r < 3 else -1.0), y1 - (g if r > 0 else -1.0)
    more = Mesh()
    for poly, zb, zf, mat, bev in heavy_elements(k):
        prism(more, bc.clip(poly, cx0, cx1, cy0, cy1), zb, zf, mat, bev)
    if i == 4:
        boss(more, k)
    bc.shift(more, (-bc.HANDLE[0], -bc.HANDLE[1], -bc.HANDLE[2]))
    m.charts += more.charts
    return m


# MARK: all of them

PARTS = [
    # name, maker, marks, atlas, height of the joint standing, seed, then what the manifest says of it
    ("torso_armor_%d", torso_armor, (1, 2, 3, 4), 768, 4.09, 301, {"on": "torso", "feature": "armor"}),
    ("pelvis_armor_%d", pelvis_armor, (2, 3, 4), 512, 3.62, 305, {"on": "pelvis", "feature": "armor"}),
    ("pauldron_r_%d", lambda k: pauldron_armor(k, 1), (1, 2, 3, 4), 512, 5.89, 309, {"on": "upper_arm_r", "feature": "armor"}),
    ("pauldron_l_%d", lambda k: pauldron_armor(k, -1), (1, 2, 3, 4), 512, 5.89, 313, {"on": "upper_arm_l", "feature": "armor"}),
    ("forearm_r_%d", lambda k: forearm_armor(k, 1), (2, 3, 4), 512, 4.54, 317, {"on": "forearm_r", "feature": "armor"}),
    ("fingers_r_%d", fingers_armor, (2, 3, 4), 256, 4.54, 350, {"on": "fingers_r", "feature": "armor"}),
    ("forearm_l_%d", lambda k: forearm_armor(k, -1), (2, 3, 4), 512, 4.54, 321, {"on": "forearm_l", "feature": "armor"}),
    ("thigh_armor_%d", thigh_armor, (2, 3, 4), 512, 3.62, 325, {"on": "thigh", "feature": "armor"}),
    ("shin_armor_%d", shin_armor, (1, 2, 3, 4), 512, 2.0, 329, {"on": "shin", "feature": "armor"}),
    ("boot_%d", boot, (2, 3, 4), 512, 0.33, 333, {"on": "foot", "feature": "armor"}),
    ("spear_%d", spear_mark, (2, 3, 4), 768, 4.1, 80, {"on": "spear", "feature": "cannon", "replaces": True}),
    ("halo_%d", halo, (1, 2, 3, 4), 512, 7.0, 330, {"feature": "bubble"}),
    ("wheel_%d", wheel, (3, 4), 512, 7.0, 335, {"feature": "bubble"}),
    ("reliquary_%d", reliquary, (1, 2, 3, 4), 512, 6.1, 338, {"on": "torso", "feature": "bubble"}),
] + [("shard%02d_%%d" % i, (lambda k, i=i: shard(k, i)), (1, 2, 3, 4), 512, 4.4, 90 + i,
      {"on": "shard%02d" % i, "feature": "bubble", "replaces": True}) for i in range(12)]


def squeeze(model):
    """Its pictures saved again a little smaller on disk."""
    for kind in ("albedo", "orm", "emissive"):
        path = os.path.join(ROOT, "Assets", "models", model, "%s_%s.jpg" % (model, kind))
        if os.path.exists(path):
            picture = Image.open(path)
            picture.load()
            if "_shard" in model:
                picture = picture.resize((256, 256), Image.LANCZOS)
            picture.save(path, quality=76)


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
