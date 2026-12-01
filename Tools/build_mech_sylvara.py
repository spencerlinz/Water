#!/usr/bin/env python3
"""Makes SYLVARA: the third piloted mech, a tall, slender, winged sniper in pearl-white armour over grey, lit in blue.
It flies (for a while, then drops) and fires a long rifle that charges for two seconds behind a targeting laser. Built,
like the first mech (Tools/build_mech.py), as separate rigid parts that the game puts together and turns about their
joints, on the first mech's skeleton (pelvis, torso, two arms, thigh, shin, foot) plus a wing either side.

    pelvis      the hip block, the two hip axles, the waist bearing, and pointed armour faulds front and back, a blue
                light down the front one
    torso       a narrow waist widening to the chest, a round blue core in the breastplate, shoulder sockets, a slim
                helmet with a glowing visor and two long swept-back fins (the elf's ears), a thruster pack on its back
                with two nozzles, and the wing mounts
    thigh       hip knuckle, a slim frame in white armour, blue lights down its flanks, the knee fork
    shin        knee knuckle and cap, the greave with a light down its front, a calf jet, the ankle knuckle
    foot        ankle lugs and axle, a long pointed foot with a heel spur, on a rubber sole
    arm_rifle   the right arm: shoulder, swept pauldron, the arm bent to the grip of the rifle it holds: a long sniper
                rifle with a stock against the chest, a scope with blue lenses, a magazine, a handguard with blue lights,
                a fluted barrel, a muzzle brake and the targeting laser's emitter under it
    arm_left    the left arm: shoulder, pauldron, the arm reaching across to steady the rifle's handguard
    wing_r      the right wing, spread: a hinge, two spars out and up, and six long feather blades fanning from them,
                a blue light along each
    wing_l      the left, its mirror

Usage: python3 -I Tools/build_mech_sylvara.py <project root> [part ...]   (none named: all)

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/sylvara_parts.json records where that joint ends up when
the loader re-centres the model (`pivot`) and the part's child joints and named points (`points`). The two arms rotate
about one line through both shoulders (the game raises them together to aim), so the left hand stays on the handguard
at every angle.

The geometry, atlas and painting are build_mech.py's own; the glow map and writing are build_mech_anvil.py's (both
imported, not copied). Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit

# MARK: livery and glow

# Pearl white over light and mid grey; worn edges show a pale grey undercoat, not red primer.
bm.MATS["paint"] = (lin(226, 228, 231), 0.42, 0.0)
bm.MATS["paint2"] = (lin(132, 136, 142), 0.5, 0.0)
bm.MATS["frame"] = (lin(70, 73, 78), 0.4, 0.75)
bm.MATS["glow"] = (lin(150, 214, 255), 0.1, 0.0)
bm.MATS["visor"] = (lin(110, 190, 255), 0.06, 0.0)
bm.MATS["laser"] = (lin(255, 90, 80), 0.06, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
bm.PRIMER = lin(176, 178, 182)
bm.BARE = lin(150, 152, 156)
# Kept clean: a cool grey in the crevices and the streaks, pale dust, not the first mech's brown grime.
bm.GRIME = lin(96, 100, 108)
bm.DUST = lin(178, 176, 170)
# Saturated blue, so that after tone mapping the strips read blue, not white.
ba.GLOW.clear()
ba.GLOW.update({
    "glow": np.array([0.05, 0.3, 0.95]),
    "visor": np.array([0.12, 0.45, 1.0]),
    "laser": np.array([0.9, 0.06, 0.03]),
})
ba.EMISSIVE_STRENGTH = 4.0
bm.GLYPHS.update({
    "Y": "10001 10001 01010 00100 00100 00100 00100",
    "V": "10001 10001 10001 10001 10001 01010 00100",
    "L": "10000 10000 10000 10000 10000 10000 11111",
})

hexa, taper, hull, box, obox, slab = bm.hexa, bm.taper, bm.hull, bm.box, bm.obox, bm.slab
lathe, cylinder, piston, vent, polygon = bm.lathe, bm.cylinder, bm.piston, bm.vent, bm.polygon
Mesh = bm.Mesh

# The rifle's axis, in the right arm's frame (the right shoulder at the origin), and where the arms meet it.
SHOULDER_X = 0.72
RIFLE_X, RIFLE_Y = -0.5, -0.46
GRIP_Z = -1.08
SUPPORT_Z = -1.62
MUZZLE_Z = -3.5


# MARK: more geometry

def beam(m, a, b, w, h, mat, up=(0, 1, 0), bevel=0.02, tags=None):
    """A block from point a to point b, `w` wide and `h` deep across it, its depth as near `up` as it can be."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    tan = unit(b - a)
    upv = np.asarray(up, dtype=np.float64)
    upv = unit(upv - tan * np.dot(upv, tan))
    side = np.cross(tan, upv)
    obox(m, (a + b) / 2, (tan, upv, side), (np.linalg.norm(b - a) / 2, h / 2, w / 2), mat, bevel=bevel, tags=tags)


def blade(m, base, tip, width_dir, normal, w0, w1, thick, mat, bevel=0.008, tags=None):
    """A flat tapered blade from `base` (w0 across) to `tip` (w1 across), `thick` through along `normal`."""
    base, tip = np.asarray(base, dtype=np.float64), np.asarray(tip, dtype=np.float64)
    wd, n = unit(width_dir), unit(normal)
    cs = []
    for i in range(8):
        sx = 1 if i & 1 else -1
        end = tip if (i >> 1) & 1 else base
        half = (w1 if (i >> 1) & 1 else w0) / 2
        sz = 1 if (i >> 2) & 1 else -1
        cs.append(end + wd * sx * half + n * sz * thick / 2)
    hexa(m, cs, mat, bevel=bevel, tags=tags)


# MARK: parts

def pelvis():
    m = Mesh()
    taper(m, "y", -0.3, 0.15, (-0.15, 0.15, -0.2, 0.22), (-0.27, 0.27, -0.28, 0.3), "paint2", bevel=0.03)
    taper(m, "y", -0.36, -0.29, (-0.1, 0.1, -0.15, 0.17), (-0.15, 0.15, -0.2, 0.22), "frame", bevel=0.015)
    for s in (-1, 1):
        lathe(m, (s * 0.1, 0, 0), (s, 0, 0), [(0, 0.16), (0.12, 0.16), (0.12, 0.19), (0.16, 0.19), (0.16, 0.12), (0.2, 0.12)],
              "frame", 20, cap_tags={"boltcircle": (0.085, 6)})
        # Small white plates over the hip axles.
        taper(m, "x", s * 0.27, s * 0.31, (-0.16, 0.12, -0.18, 0.18), (-0.12, 0.09, -0.14, 0.14), "paint", bevel=0.012)
    lathe(m, (0, 0.12, 0), (0, 1, 0), [(0, 0.22), (0.05, 0.3), (0.12, 0.3), (0.12, 0.28), (0.15, 0.28), (0.2, 0.28)],
          ["frame", "frame", "frame", "chrome", "frame"], 28)
    # The faulds: pointed plates, raked out at the bottom, the front one with a light down its middle.
    for s, depth in ((-1, 0.62), (1, 0.42)):
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            x = (0.24 if iy else 0.05) * (1 if ix else -1)
            y = 0.1 if iy else -depth
            z = s * ((0.31 if iy else 0.4) + (0.05 if (iz == (s > 0)) else 0))
            cs.append((x, y, z))
        hexa(m, cs, "paint", bevel=0.018)
        box(m, -0.2, 0.2, 0.02, 0.15, s * 0.24, s * 0.33, "frame", bevel=0.015)
    # The light, standing proud of the front fauld's face.
    top, bot = np.array([0, 0.04, -0.36 - 0.05]), np.array([0, -0.5, -0.45 - 0.045])
    out = unit(np.cross(bot - top, (1, 0, 0)))
    if out[2] > 0:
        out = -out
    beam(m, top + out * 0.008, bot + out * 0.008, 0.035, 0.012, "glow", up=out, bevel=0.003, tags={"bolts": False})
    return m, {"hipL": [-0.45, 0, 0], "hipR": [0.45, 0, 0], "waist": [0, 0.32, 0]}


def torso():
    m = Mesh()
    lathe(m, (0, 0, 0), (0, 1, 0), [(0, 0.26), (0.08, 0.26), (0.08, 0.22), (0.12, 0.22)], "frame", 24)
    # The waist and abdomen, ribbed, widening up to the chest.
    hull(m, 0.08, 0.62, (0.26, 0.28, -0.26, 0.28), (0.38, 0.38, -0.4, 0.36), "paint2", bevel=0.03)
    for k, y in enumerate((0.18, 0.33, 0.48)):
        w = 0.2 + 0.05 * k
        z = -0.29 - 0.04 * k
        taper(m, "z", z, z - 0.05, (-w, w, y - 0.06, y + 0.06), (-w + 0.02, w - 0.02, y - 0.05, y + 0.05), "paint", bevel=0.012)
    # The chest, raked in toward the neck.
    hull(m, 0.62, 1.22, (0.4, 0.38, -0.44, 0.38), (0.62, 0.58, -0.5, 0.42), "paint", bevel=0.05,
         face_tags={"+x": {"stencil": [{"text": "SYLVARA", "at": (0.62, 0.95, 0.0), "h": 0.08, "aspect": 0.7, "colour": "dark"}]}})
    hull(m, 1.22, 1.6, (0.62, 0.58, -0.5, 0.42), (0.42, 0.42, -0.3, 0.34), "paint", bevel=0.03)
    # The breastplate: two raked plates meeting in a keel, the core between them.
    for s in (-1, 1):
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            outer = ix == (s > 0)
            x = s * ((0.5 if iy else 0.3) if outer else 0.07)
            y = 1.3 if iy else 0.72
            z = (-0.45 if iz else -0.52) if iy else (-0.43 if iz else -0.49)
            cs.append((x, y, z))
        hexa(m, cs, "paint", bevel=0.014)
    lathe(m, (0, 1.02, -0.5), (0, 0, -1), [(0, 0.15), (0.07, 0.15), (0.07, 0.12), (0.09, 0.12)], "frame", 28)
    lathe(m, (0, 1.02, -0.58), (0, 0, -1), [(0, 0.1), (0.015, 0.1), (0.035, 0.0)], "glow", 28, caps=False, tags={"glow_core": True})
    # The collar and the head: a slim helmet, its visor a slit of light, a pointed chin, a crest, and the fins.
    lathe(m, (0, 1.58, 0.02), (0, 1, 0), [(0, 0.17), (0.08, 0.15), (0.14, 0.12)], "frame", 20)
    hull(m, 1.7, 1.96, (0.16, 0.15, -0.25, 0.16), (0.13, 0.12, -0.18, 0.13), "paint", bevel=0.025)
    hull(m, 1.96, 2.04, (0.13, 0.12, -0.18, 0.13), (0.06, 0.08, -0.12, 0.1), "paint", bevel=0.015)
    taper(m, "y", 1.62, 1.72, (-0.06, 0.06, -0.28, -0.12), (-0.13, 0.13, -0.27, -0.06), "paint2", bevel=0.012)
    taper(m, "z", -0.255, -0.275, (-0.13, 0.13, 1.79, 1.85), (-0.12, 0.12, 1.795, 1.845), "visor", bevel=0.004)
    beam(m, (0, 2.04, -0.14), (0, 2.08, 0.2), 0.04, 0.05, "paint2", bevel=0.01)
    for s in (-1, 1):
        # The fins: long blades swept back and up from the sides of the helmet.
        root = np.array([s * 0.155, 1.86, -0.04])
        tip = np.array([s * 0.27, 2.24, 0.52])
        blade(m, root, tip, (0, 0.45, -0.2), (s, 0, 0), 0.14, 0.025, 0.026, "paint", bevel=0.006)
        blade(m, root + np.array([s * 0.016, -0.01, 0.02]), tip + np.array([s * 0.016, -0.02, -0.03]), (0, 0.45, -0.2), (s, 0, 0),
              0.03, 0.01, 0.012, "glow", bevel=0.002, tags={"bolts": False})
    # Shoulder sockets.
    for s in (-1, 1):
        lathe(m, (s * 0.5, 1.32, 0), (s, 0, 0), [(0, 0.3), (0.1, 0.3), (0.1, 0.24), (0.22, 0.24)], ["paint2", "frame", "frame"], 28,
              cap_tags={"boltcircle": (0.2, 8)})
    # The thruster pack on the back, its two nozzles angled down and back, blue inside.
    taper(m, "z", 0.38, 0.66, (-0.34, 0.34, 0.66, 1.42), (-0.28, 0.28, 0.72, 1.36), "paint2", bevel=0.03)
    nozzle_dir = unit((0, -0.6, 1))
    exits = []
    for s in (-1, 1):
        p0 = np.array([s * 0.17, 0.8, 0.6])
        lathe(m, p0, nozzle_dir, [(0, 0.12), (0.06, 0.13), (0.06, 0.15), (0.24, 0.17), (0.24, 0.15), (0.1, 0.1), (0.1, 0.0)],
              ["frame", "frame", "gunmetal", "gunmetal", "glow", "glow"], 20, caps=False)
        exits.append(p0 + nozzle_dir * 0.24)
        vent(m, (s * 0.15, 1.16, 0.665), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.2, 0.28, 4)
    # The wing mounts: a block on each shoulder blade.
    for s in (-1, 1):
        box(m, s * 0.18, s * 0.42, 1.12, 1.38, 0.38, 0.56, "frame", bevel=0.02)
    back = (exits[0] + exits[1]) / 2
    points = {"shoulderL": [-SHOULDER_X, 1.32, 0], "shoulderR": [SHOULDER_X, 1.32, 0], "eye": [0, 1.5, -0.4],
              "back": bm.r3(back), "wingL": [-0.3, 1.25, 0.56], "wingR": [0.3, 1.25, 0.56]}
    return m, points


def thigh():
    m = Mesh()
    lathe(m, (-0.2, 0, 0), (1, 0, 0), [(0, 0.17), (0.03, 0.2), (0.37, 0.2), (0.4, 0.17)], "frame", 24,
          cap_tags={"boltcircle": (0.11, 6)})
    taper(m, "y", -1.0, -0.1, (-0.14, 0.14, -0.16, 0.16), (-0.16, 0.16, -0.19, 0.19), "frame", bevel=0.025)
    taper(m, "y", -0.9, -0.14, (-0.19, 0.19, -0.26, 0.13), (-0.215, 0.215, -0.3, 0.17), "paint", bevel=0.035)
    taper(m, "y", -0.82, -0.24, (-0.05, 0.05, -0.285, -0.25), (-0.06, 0.06, -0.33, -0.29), "paint2", bevel=0.01)
    for s in (-1, 1):
        # A light down each flank.
        box(m, s * 0.214, s * 0.228, -0.78, -0.26, -0.05, 0.02, "glow", bevel=0.003, tags={"bolts": False})
        box(m, s * 0.12, s * 0.21, -1.2, -0.94, -0.17, 0.15, "frame", bevel=0.018)
        lathe(m, (s * 0.12, -1.2, 0), (s, 0, 0), [(0, 0.18), (0.09, 0.18)], "frame", 24, cap_tags={"boltcircle": (0.11, 6)})
    box(m, -0.22, 0.22, -0.98, -0.86, -0.2, 0.18, "frame", bevel=0.02)
    cylinder(m, (-0.26, -1.2, 0), (0.26, -1.2, 0), 0.06, "chrome", 16)
    return m, {"knee": [0, -1.2, 0]}


def shin():
    m = Mesh()
    lathe(m, (-0.11, 0, 0), (1, 0, 0), [(0, 0.15), (0.02, 0.17), (0.2, 0.17), (0.22, 0.15)], "frame", 24)
    taper(m, "y", -0.28, 0.1, (-0.14, 0.14, -0.34, -0.17), (-0.12, 0.12, -0.28, -0.15), "paint", bevel=0.026)
    taper(m, "y", -1.08, -0.1, (-0.12, 0.12, -0.13, 0.14), (-0.14, 0.14, -0.15, 0.19), "frame", bevel=0.022)
    taper(m, "y", -1.06, -0.32, (-0.17, 0.17, -0.25, -0.1), (-0.2, 0.2, -0.31, -0.12), "paint", bevel=0.03)
    box(m, -0.022, 0.022, -0.98, -0.42, -0.312, -0.296, "glow", bevel=0.004, tags={"bolts": False})
    for s in (-1, 1):
        taper(m, "y", -0.92, -0.32, (s * 0.12, s * 0.19, -0.12, 0.12), (s * 0.14, s * 0.21, -0.13, 0.16), "paint2", bevel=0.018)
    # The calf jet: a pod down the back of the shin, its nozzle pointing down.
    taper(m, "y", -0.9, -0.3, (-0.1, 0.1, 0.12, 0.26), (-0.12, 0.12, 0.15, 0.3), "paint", bevel=0.02)
    lathe(m, (0, -0.9, 0.2), (0, -1, 0), [(0, 0.075), (0.03, 0.08), (0.03, 0.095), (0.12, 0.11), (0.12, 0.09), (0.05, 0.06), (0.05, 0.0)],
          ["frame", "frame", "gunmetal", "gunmetal", "glow", "glow"], 16, caps=False)
    box(m, -0.1, 0.1, -1.25, -1.06, -0.11, 0.12, "frame", bevel=0.018)
    lathe(m, (-0.11, -1.25, 0), (1, 0, 0), [(0, 0.11), (0.02, 0.13), (0.2, 0.13), (0.22, 0.11)], "frame", 20)
    return m, {"ankle": [0, -1.25, 0], "jet": [0, -1.02, 0.2]}


def foot():
    m = Mesh()
    for s in (-1, 1):
        box(m, s * 0.13, s * 0.22, -0.13, 0.0, -0.14, 0.14, "frame", bevel=0.014)
        lathe(m, (s * 0.13, 0, 0), (s, 0, 0), [(0, 0.14), (0.09, 0.14)], "frame", 20, cap_tags={"boltcircle": (0.09, 6)})
    cylinder(m, (-0.25, 0, 0), (0.25, 0, 0), 0.05, "chrome", 14)
    taper(m, "y", -0.17, -0.09, (-0.24, 0.24, -0.24, 0.24), (-0.2, 0.2, -0.2, 0.2), "frame", bevel=0.018)
    # The foot, long and pointed.
    taper(m, "y", -0.18, -0.08, (-0.25, 0.25, -0.5, 0.28), (-0.2, 0.2, -0.42, 0.22), "paint", bevel=0.022)
    cs = []
    for i in range(8):
        ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
        front = iz == 0
        x = (0.03 if front else (0.2 if iy else 0.24)) * (1 if ix else -1)
        y = (-0.1 if front else -0.08) if iy else -0.18
        z = -0.86 if front else -0.48
        cs.append((x, y, z))
    hexa(m, cs, "paint", bevel=0.015)
    slab(m, [(-0.14, -0.085, -0.62), (0.14, -0.085, -0.62), (0.15, -0.075, -0.26), (-0.15, -0.075, -0.26)], 0.03, "paint2",
         (0, 1, 0.05), bevel=0.01)
    taper(m, "z", 0.26, 0.46, (-0.13, 0.13, -0.18, -0.06), (-0.06, 0.06, -0.18, -0.13), "paint2", bevel=0.016)
    box(m, -0.26, 0.26, -0.2, -0.17, -0.6, 0.3, "rubber", bevel=0.008)
    return m, {"sole": [0, -0.2, 0]}


def shoulder(m, s):
    """The shoulder bearing and a swept pauldron; s = +1 for the right arm (out is +X), -1 for the left."""
    lathe(m, (s * -0.02, 0, 0), (s, 0, 0), [(0, 0.22), (0.04, 0.25), (0.16, 0.25), (0.16, 0.23), (0.22, 0.23)], "frame", 28)
    cs = []
    for i in range(8):
        ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
        outer = ix == (s > 0)
        x = s * (0.42 if outer else 0.06) if not iy else s * (0.32 if outer else 0.06)
        y = 0.3 if iy else -0.14
        z = (0.26 if iz else -0.34) if not iy else (0.3 if iz else -0.22)
        cs.append((x, y, z))
    hexa(m, cs, "paint", bevel=0.07)
    # A fin swept back off its top.
    blade(m, (s * 0.2, 0.3, -0.05), (s * 0.3, 0.46, 0.42), (0, 0.4, -0.2), (s, 0.15, 0), 0.16, 0.03, 0.03, "paint2", bevel=0.008)
    box(m, *ba.span(s * 0.1, s * 0.36), -0.16, -0.12, -0.3, 0.22, "glow", bevel=0.004, tags={"bolts": False})


def arm_rifle():
    m = Mesh()
    s = 1
    shoulder(m, s)
    ax, ay = RIFLE_X, RIFLE_Y
    elbow = np.array([0.02, -0.58, -0.35])
    hand = np.array([ax, ay - 0.26, GRIP_Z + 0.02])
    # The upper arm, the elbow, the forearm down to the grip, and the hand round it.
    beam(m, (0.04, -0.12, -0.04), elbow, 0.2, 0.2, "frame", up=(0, 0, -1))
    beam(m, (0.08, -0.16, -0.06), elbow + np.array([0.06, 0.06, 0.02]), 0.14, 0.16, "paint", up=(1, 0, 0))
    lathe(m, elbow - np.array([0.11, 0, 0]), (1, 0, 0), [(0, 0.11), (0.22, 0.11)], "frame", 18)
    beam(m, elbow, hand, 0.17, 0.17, "frame", up=(0, 1, 0))
    beam(m, elbow + np.array([0, 0.05, -0.05]), hand + np.array([0.02, 0.07, 0.12]), 0.19, 0.08, "paint", up=(0, 1, 0))
    box(m, ax - 0.09, ax + 0.09, ay - 0.36, ay - 0.16, GRIP_Z - 0.09, GRIP_Z + 0.1, "paint2", bevel=0.02)
    rifle(m, ax, ay)
    points = {"muzzle": [ax, ay, MUZZLE_Z], "laser": [ax, ay - 0.135, -2.32], "scope": [ax, ay + 0.25, -1.0]}
    return m, points


def rifle(m, ax, ay):
    """The sniper rifle along -Z through (ax, ay)."""
    # The stock: a butt plate against the chest, a skeleton of two bars and a cheek rest.
    box(m, ax - 0.07, ax + 0.07, ay - 0.24, ay + 0.1, -0.58, -0.54, "rubber", bevel=0.01)
    box(m, ax - 0.06, ax + 0.06, ay + 0.0, ay + 0.1, -0.98, -0.58, "paint", bevel=0.015)
    box(m, ax - 0.05, ax + 0.05, ay - 0.22, ay - 0.14, -0.9, -0.58, "paint2", bevel=0.012)
    beam(m, (ax, ay - 0.16, -0.86), (ax, ay - 0.02, -0.98), 0.09, 0.05, "paint2", up=(0, 0, -1), bevel=0.01)
    box(m, ax - 0.075, ax + 0.075, ay + 0.1, ay + 0.14, -0.9, -0.66, "paint2", bevel=0.01)
    # The receiver, lights down its flanks and the name on the right.
    box(m, ax - 0.11, ax + 0.11, ay - 0.12, ay + 0.12, -1.56, -0.96, "paint", bevel=0.022,
        face_tags={"+x": {"stencil": [{"text": "SV-01", "at": (ax + 0.11, ay + 0.02, -1.38), "h": 0.05, "aspect": 0.7, "colour": "dark"}]}})
    for s in (-1, 1):
        box(m, *ba.span(ax + s * 0.11, ax + s * 0.122), ay - 0.06, ay - 0.035, -1.5, -1.02, "glow", bevel=0.003, tags={"bolts": False})
    box(m, ax - 0.05, ax + 0.05, ay + 0.12, ay + 0.15, -1.55, -0.98, "frame", bevel=0.008)
    # The grip and the magazine.
    beam(m, (ax, ay - 0.1, GRIP_Z + 0.02), (ax, ay - 0.42, GRIP_Z + 0.1), 0.08, 0.11, "rubber", up=(0, 0, -1), bevel=0.012)
    box(m, ax - 0.065, ax + 0.065, ay - 0.42, ay - 0.1, -1.4, -1.22, "paint2", bevel=0.012)
    # The scope: its rings, the tube, the bells, and blue lenses.
    sy = ay + 0.25
    for z in (-1.08, -1.42):
        box(m, ax - 0.05, ax + 0.05, ay + 0.14, sy - 0.03, z - 0.035, z + 0.035, "frame", bevel=0.008)
    lathe(m, (ax, sy, -0.9), (0, 0, -1), [(0, 0.06), (0.03, 0.08), (0.1, 0.08), (0.16, 0.055), (0.58, 0.055), (0.66, 0.09),
                                          (0.76, 0.095), (0.78, 0.085)], ["paint2", "paint2", "paint2", "frame", "paint2", "paint2", "frame"], 20)
    lathe(m, (ax, sy, -1.686), (0, 0, -1), [(0, 0.072), (0.004, 0.072), (0.01, 0.0)], "visor", 20, caps=False, tags={"glow_core": True})
    lathe(m, (ax, sy, -0.904), (0, 0, 1), [(0, 0.05), (0.004, 0.05), (0.008, 0.0)], "glass", 16, caps=False)
    box(m, ax + 0.05, ax + 0.1, sy - 0.03, sy + 0.03, -1.3, -1.22, "frame", bevel=0.008)
    # The handguard, lights down its flanks, and a bipod folded under it.
    taper(m, "z", -1.56, -2.36, (ax - 0.1, ax + 0.1, ay - 0.11, ay + 0.1), (ax - 0.085, ax + 0.085, ay - 0.095, ay + 0.085), "paint", bevel=0.02)
    for s in (-1, 1):
        box(m, *ba.span(ax + s * 0.097, ax + s * 0.108), ay - 0.02, ay + 0.01, -2.28, -1.66, "glow", bevel=0.002, tags={"bolts": False})
        cylinder(m, (ax + s * 0.05, ay - 0.13, -2.2), (ax + s * 0.05, ay - 0.13, -1.7), 0.018, "frame", 8)
    box(m, ax - 0.08, ax + 0.08, ay - 0.15, ay - 0.11, -2.26, -2.14, "frame", bevel=0.008)
    # The laser's emitter under the front of the handguard.
    box(m, ax - 0.04, ax + 0.04, ay - 0.17, ay - 0.1, -2.3, -2.12, "frame", bevel=0.008)
    lathe(m, (ax, ay - 0.135, -2.302), (0, 0, -1), [(0, 0.022), (0.003, 0.022), (0.006, 0.0)], "laser", 12, caps=False, tags={"glow_core": True})
    # The barrel, fluted with rings, and the muzzle brake with its ports.
    lathe(m, (ax, ay, -2.36), (0, 0, -1), [(0, 0.058), (0.08, 0.05), (0.96, 0.044)], "gunmetal", 16)
    for z in (-2.6, -2.8, -3.0):
        lathe(m, (ax, ay, z), (0, 0, -1), [(0, 0.052), (0.025, 0.052)], "frame", 16)
    box(m, ax - 0.075, ax + 0.075, ay - 0.065, ay + 0.065, MUZZLE_Z, -3.3, "frame", bevel=0.015)
    for z in (-3.37, -3.44):
        for s in (-1, 1):
            box(m, *ba.span(ax + s * 0.074, ax + s * 0.078), ay - 0.04, ay + 0.04, z - 0.022, z + 0.022, "dark", bevel=0.0)
    lathe(m, (ax, ay, MUZZLE_Z + 0.004), (0, 0, -1), [(0, 0.03), (0.004, 0.03), (0.008, 0.0)], "dark", 12, caps=False)


def arm_left():
    m = Mesh()
    s = -1
    shoulder(m, s)
    elbow = np.array([0.18, -0.52, -0.55])
    # The hand under the handguard: its middle, in this arm's frame (the left shoulder at the origin).
    hx = RIFLE_X + 2 * SHOULDER_X
    hand = np.array([hx, RIFLE_Y - 0.17, SUPPORT_Z])
    beam(m, (-0.04, -0.1, -0.04), elbow, 0.2, 0.2, "frame", up=(0, 0, -1))
    beam(m, (-0.08, -0.14, -0.08), elbow + np.array([-0.05, 0.05, 0.05]), 0.14, 0.16, "paint", up=(-1, 0, 0))
    lathe(m, elbow - np.array([0.1, 0, 0]), (1, 0, 0), [(0, 0.1), (0.2, 0.1)], "frame", 18)
    beam(m, elbow, hand + np.array([-0.04, -0.02, 0.1]), 0.15, 0.15, "frame", up=(0, 1, 0))
    beam(m, elbow + np.array([0, 0.04, -0.04]), hand + np.array([-0.08, 0.04, 0.18]), 0.17, 0.08, "paint", up=(0, 1, 0))
    box(m, hx - 0.12, hx + 0.12, RIFLE_Y - 0.25, RIFLE_Y - 0.11, SUPPORT_Z - 0.12, SUPPORT_Z + 0.1, "paint2", bevel=0.02)
    return m, {"hand": bm.r3(hand)}


def wing(s):
    """A wing, spread, its hinge at the origin; s = +1 for the right, -1 for the left."""
    m = Mesh()
    cylinder(m, (0, -0.14, 0), (0, 0.14, 0), 0.1, "frame", 18, cap_tags={"boltcircle": (0.06, 5)})
    wrist = np.array([s * 1.0, 0.7, 0.22])
    tip = np.array([s * 1.95, 1.12, 0.46])
    beam(m, (s * 0.04, 0.02, 0), wrist, 0.16, 0.12, "frame", up=(0, 0, 1))
    beam(m, (s * 0.06, 0.08, -0.02), wrist + np.array([0, 0.06, -0.02]), 0.13, 0.07, "paint", up=(0, 0, 1))
    lathe(m, wrist - np.array([0, 0, 0.09]), (0, 0, 1), [(0, 0.09), (0.18, 0.09)], "frame", 16)
    beam(m, wrist, tip, 0.11, 0.08, "frame", up=(0, 0, 1))
    beam(m, wrist + np.array([0, 0.05, -0.02]), tip + np.array([0, 0.03, -0.02]), 0.09, 0.05, "paint", up=(0, 0, 1))
    # A light along the leading edge, on top of the spars.
    for a, b in ((np.array([s * 0.1, 0.1, -0.03]), wrist + np.array([0, 0.1, -0.03])), (wrist + np.array([0, 0.08, -0.03]), tip + np.array([0, 0.055, -0.03]))):
        beam(m, a, b, 0.025, 0.012, "glow", up=(0, 0, 1), bevel=0.003, tags={"bolts": False})
    # The feathers: blades fanning from the spars, the inner hanging down, the outer swept out along the wing. Each lies a
    # little behind the one inside it, so no two share a plane where they overlap.
    spar = [np.array([s * 0.18, 0.12, 0.04]), wrist, tip]
    seg = [np.linalg.norm(spar[1] - spar[0]), np.linalg.norm(spar[2] - spar[1])]
    total = sum(seg)
    # The coverts: broad plates hanging just under the spars, in front of the feathers, filling the wing's leading part.
    span_dir0 = unit(tip)
    for a, b, depth in ((spar[0] + np.array([s * 0.05, 0, 0]), wrist, 0.42), (wrist, tip - (tip - wrist) * 0.1, 0.3)):
        along = unit(b - a)
        down = unit(np.array([s * 0.1, -1, 0.2]) - along * np.dot(np.array([s * 0.1, -1, 0.2]), along))
        n = unit(np.cross(along, down))
        if n[2] > 0:
            n = -n
        quad = [a - n * 0.03, b - n * 0.03, b + down * depth * 0.8 - n * 0.03, a + down * depth - n * 0.03]
        slab(m, quad, 0.03, "paint", -n, bevel=0.012)
    count = 9
    span_dir = unit(tip - np.array([0, 0, 0]))
    for k in range(count):
        f = (k + 0.4) / count * total
        base = spar[0] + (spar[1] - spar[0]) * (f / seg[0]) if f <= seg[0] else spar[1] + (spar[2] - spar[1]) * ((f - seg[0]) / seg[1])
        t = k / (count - 1)
        down = unit(np.array([s * 0.12, -1, 0.22]))
        out = unit(np.array([s * 1.0, -0.3, 0.32]))
        d = unit(down * (1 - t) + out * t)
        length = 1.0 + 0.65 * t
        n = unit(np.cross(span_dir, d)) * (1 if s > 0 else -1)
        if n[2] < 0:
            n = -n
        wd = unit(np.cross(n, d))
        base = base + n * (0.018 * k) + d * 0.04
        blade(m, base, base + d * length, wd, n, 0.34, 0.08, 0.03, "paint" if k % 3 != 1 else "paint2", bevel=0.01)
        blade(m, base + d * 0.12 + n * 0.022, base + d * (length - 0.14) + n * 0.022, wd, n, 0.024, 0.012, 0.012, "glow",
              bevel=0.002, tags={"bolts": False})
    return m, {"tip": bm.r3(tip)}


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 2.6, 51),
    ("torso", torso, 2048, 2.92, 52),
    ("thigh", thigh, 1024, 2.6, 53),
    ("shin", shin, 1024, 1.45, 54),
    ("foot", foot, 1024, 0.2, 55),
    ("arm_rifle", arm_rifle, 2048, 4.24, 56),
    ("arm_left", arm_left, 1024, 4.24, 57),
    ("wing_r", lambda: wing(1), 2048, 4.2, 58),
    ("wing_l", lambda: wing(-1), 2048, 4.2, 59),
]


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "sylvara_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        pivot, tris = ba.write("sylvara_" + name, mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": "sylvara_" + name, "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, "," if k < len(ordered) - 1 else ""))
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all" % total)


if __name__ == "__main__":
    main()
