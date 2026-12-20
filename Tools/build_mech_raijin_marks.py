#!/usr/bin/env python3
"""Makes what RAIJIN, the samurai mech (Tools/build_mech_raijin.py), is bought: the more armour it has, the more samurai it
looks. Each mark is parts of its own that the game hangs on the mech's (Slipstream/Game/MechMarkLooks.swift):

    armour   Mk I (it comes with it), as in the concept: big crescent kuwagata on its kabuto with a small crest
             spike between them, big layered sode hanging off both shoulders, and a kusazuri panel hanging outside each
             thigh (on the thigh, so it moves with the leg). Mk II: longer, wider sode with a crest on each, a menpo
             over its face (a nose, bronze whiskers) and haidate down the front of its thighs. Mk III:
             a bigger kabuto (twelve ribs, four lames of shikoro, big fukigaeshi), taller gold horns and a maedate
             between them, a lightning bolt in a ring; a do over its chest (plates laced round the open ring, a
             breastplate, lames round its waist); longer kusazuri; a sashimono banner on a pole at its back. Mk IV, on
             the tide: the Mk III pieces again in bright gold, the lightning lit.

Usage: python3 -I Tools/build_mech_raijin_marks.py <project root> [part ...]   (none named: all)
RAIJIN_DRAFT=1 writes small textures, for a quick look.

Writes Assets/models/raijin_mk_* and Assets/models/raijin_marks.json. Each piece is built in the frame of the part it
hangs on (its joint at the origin), with the mech's own script's shapes, livery and painting (imported). Needs numpy
and Pillow. Original work, dedicated to the public domain (CC0).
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
import build_mech_raijin as br  # noqa: E402

ROOT = bm.ROOT
Mesh, lathe, box, cylinder, lin, unit = bm.Mesh, bm.lathe, bm.box, bm.cylinder, bm.lin, bm.unit
loft, plate, sring, surface, ellipsoid = br.loft, br.plate, br.sring, br.surface, br.ellipsoid
fin, beam, light, spike, tg = br.fin, br.beam, br.light, br.spike, br.tg
gsheet, sheet, on_surface, mframe = br.gsheet, br.sheet, br.on_surface, br.mframe
revolve, sweep, crescent, panel, lame = br.revolve, br.sweep, br.crescent, br.panel, br.lame

# MARK: livery

# The gold of Mk IV: brighter and newer than the brass it came in.
bm.MATS["gilt"] = (lin(246, 190, 86), 0.26, 1.0)
bm.MAT_NAMES[:] = list(bm.MATS)


def gold(k):
    return "gilt" if k >= 4 else "gold"


def flat_ring(m, c, axis, r0, r1, t, mat, sides=28):
    """A flat band round `axis`, from r0 to r1 and `t` thick."""
    lathe(m, tuple(c), tuple(axis), [(-t / 2, r0), (-t / 2, r1), (t / 2, r1), (t / 2, r0), (-t / 2, r0)], mat, sides, caps=False)


def bolt(m, c, h, thick, mat, out=(0, 0, -1), up=(0, 1, 0)):
    """A lightning bolt `h` tall standing at `c`, flat across `out`: three slanted strokes."""
    M = mframe(np.asarray(c, dtype=np.float64), -np.asarray(out, dtype=np.float64), up)
    s = h / 6
    for poly in ([(-0.2 * s, 3 * s), (1.1 * s, 3 * s), (0.3 * s, 0.6 * s), (-0.9 * s, 0.6 * s)],
                 [(-1.0 * s, 1.0 * s), (1.0 * s, 1.0 * s), (0.9 * s, 0.0), (-1.1 * s, 0.0)],
                 [(-0.2 * s, 0.4 * s), (0.9 * s, 0.4 * s), (-0.8 * s, -3 * s)]):
        fin(m, poly, M, thick, mat, bevel=0.0)


def kamon(m, c, axis, R, k, thick=0.014):
    """RAIJIN's crest: a ring with a lightning bolt in it."""
    flat_ring(m, c, axis, R * 0.78, R, thick, gold(k))
    bolt(m, c, R * 1.4, thick * 1.1, "glow" if k >= 4 else gold(k), out=axis)


# MARK: Mk I: horns, sode, kusazuri (the concept)

def horns(k):
    """On the bowl, so they go up and back with it when the cab opens (built where they sit shut, then moved to the
    bowl's hinge)."""
    m = Mesh()
    # The holder from the brow of the bowl out to the horns' roots, a small crest spike standing on it.
    beam(m, (0, 1.735, -0.29), (0, 1.74, -0.375), 0.12, 0.07, gold(k), up=(0, 1, 0), bevel=0.012)
    spike(m, (0, 1.76, -0.375), (0, 1.9, -0.36), 0.06, 0.02, (0, 0, 1), gold(k), bevel=0.0, back=0.5)
    for s in (-1, 1):
        crescent(m, (s * 0.1, 1.92, -0.33), 0.19, -1.95, 1.3, s, 0.055, 0.02, gold(k), tilt=0.2, n=16)
    return bm.shift(m, br.LID_HINGE)


def arm_frame(s):
    """The game's upper arm frame, hanging, in body axes (Mech.clericSquareArm: its x is -(y x pole) with the pole
    MechRaijin gives each arm, so a hanging arm is turned about itself by some 130 degrees): its x, y and z."""
    pole = unit((s * 0.7, -0.3, 0.6))
    y = np.array([0.0, 1.0, 0.0])
    x = -np.cross(y, pole)
    x = unit(x - y * np.dot(x, y))
    return x, y, np.cross(x, y)


def sode(k, s, lames=5, half=0.14, R=0.5, rosette=True):
    """Built in body axes and turned into the game's upper arm frame (arm_frame) so it hangs where it should."""
    body = _sode(k, s, lames, half, R, rosette)
    x, y, z = arm_frame(s)
    M = np.eye(4)
    M[:3, :3] = np.stack([x, y, z])
    m = Mesh()
    ba.place(m, body, M)
    return m


def _sode(k, s, lames=5, half=0.14, R=0.5, rosette=True):
    """Sode over the shoulder, as in the concept: broad plates hanging over the front and outside of the shoulder,
    in from the joint over the chest's edge, gently curved (radius R): a crown plate, then `lames` laced lames, each
    wider and flared out more than the one above, bronze-edged; a bronze rosette, a small bronze horn on the crown."""
    m = Mesh()
    REF = unit((s * 0.6, 0, -1))
    C = np.array([-s * 0.1, 0.0, -0.17]) - REF * R
    a = half / R
    G = revolve(C + np.array([0, 0.16, 0]), (0, -1, 0), REF, [(-0.03, R - 0.26), (0.02, R - 0.04), (0.06, R + 0.01)],
                -a - 0.06, a + 0.06, 11)
    plate(m, G, 0.026, "paint", C + np.array([0, 0.6, 0]), tags={"engrave": True, "bolts": False})
    G = revolve(C + np.array([0, 0.16, 0]), (0, -1, 0), REF, [(0.045, R + 0.016), (0.07, R + 0.026)], -a - 0.08, a + 0.08, 11)
    plate(m, G, 0.018, gold(k), C + np.array([0, 0.6, 0]))
    for i in range(lames):
        y = 0.12 - 0.115 * i
        r = R + 0.025 * i
        ai = a * (1 + 0.13 * i)
        drop = 0.165
        G = revolve(C + np.array([0, y, 0]), (0, -1, 0), REF, [(0, r), (drop * 0.5, r + 0.025), (drop, r + 0.05)], -ai, ai, 11)
        plate(m, G, 0.024, "paint", C + np.array([0, y + 0.5, 0]), tags={"engrave": True, "bolts": False})
        G = revolve(C + np.array([0, y, 0]), (0, -1, 0), REF, [(drop - 0.022, r + 0.05 * 0.86 + 0.006), (drop, r + 0.056)],
                    -ai - 0.01, ai + 0.01, 11)
        plate(m, G, 0.016, gold(k), C + np.array([0, y + 0.5, 0]))
    r1 = np.cross((0, -1, 0), REF)
    for f in (-0.6, 0.0, 0.6):
        ang = f * a
        d = REF * math.cos(ang) + r1 * math.sin(ang)
        light(m, C + d * (R + 0.03) + np.array([0, 0.1, 0]), C + d * (R + 0.025 * lames + 0.03) + np.array([0, 0.14 - 0.115 * lames, 0]),
              0.022, d, "cord")
    if rosette:
        kamon(m, C + REF * (R + 0.06) + np.array([0, -0.08, 0]), REF, 0.055, k)
    top = C + REF * (R - 0.02) + np.array([0, 0.18, 0])
    spike(m, top, top + np.array([s * 0.04, 0.12, 0.0]), 0.045, 0.012, (0, 0, 1), gold(k), bevel=0.0, back=0.6)
    return m


def kusazuri(k, s, lames=5, length=0.92, half=0.175, flare=0.06):
    """A kusazuri panel over the front and outside of the thigh (s = 1 the right, -1 the left), as in the concept: from
    the waist down to the middle of the knee, close along the thigh, slanting a little out as it goes down; laced lames
    stepping out, each a little wider than the one above, bronze-edged."""
    m = Mesh()
    sub = Mesh()
    step = length / lames
    z = 0.0
    for i in range(lames):
        y0 = -step * i
        y1 = y0 - step - 0.03
        lame(sub, 0.0, half * (1 + flare * i), y0, y1, -1, z, 0.04, bulge=0.06, wrap=0.0, edge=gold(k), engrave=True)
        z += 0.04 * (step + 0.03) - 0.008
    th, ph = -s * 0.35, s * 0.07
    Ry = np.array([[math.cos(th), 0, math.sin(th)], [0, 1, 0], [-math.sin(th), 0, math.cos(th)]])
    Rz = np.array([[math.cos(ph), -math.sin(ph), 0], [math.sin(ph), math.cos(ph), 0], [0, 0, 1]])
    M = np.eye(4)
    M[:3, :3] = Ry @ Rz
    M[:3, 3] = (-s * 0.09, 0.45, -0.2)
    ba.place(m, sub, M)
    # The strap from the hip knuckle up to its top.
    beam(m, (-s * 0.02, 0.1, -0.12), (-s * 0.06, 0.43, -0.2), 0.08, 0.03, "frame", up=(0, 0, -1), bevel=0.0)
    return m


# MARK: Mk II: longer sode, menpo, haidate

def menpo(k):
    """A face mask over the lower face (the eyes left clear): a nose, bronze whiskers, a dark mouth. (No throat guard
    of its own: the gorget under the chin is one, and the mask drops forward with the face, the gorget stays.)"""
    m = Mesh()
    hat, hnorm = surface(br.HEAD, br.HEAD_E1, br.HEAD_E2)
    hf = on_surface(hat, hnorm)
    # (As wide as the face plate under it, which stops short of the desk inside: `br.face_reach`.)
    mask = [(-0.03, 1.33), (0.03, 1.33), (0.055, 1.4), (0.068, 1.45), (0.088, 1.47), (0.088, 1.515), (-0.088, 1.515),
            (-0.088, 1.47), (-0.068, 1.45), (-0.055, 1.4)]
    gsheet(m, hf, mask, 0.024, 0.028, "paint", trim=0.012, nu=7, nv=6, tags={"engrave": True})
    p0, n0 = hat(0, 1.5), hnorm(0, 1.5)
    p1, n1 = hat(0, 1.44), hnorm(0, 1.44)
    beam(m, p0 + n0 * 0.06, p1 + n1 * 0.09, 0.04, 0.05, "paint", up=(n0 + n1) / 2, bevel=0.01)
    for s in (-1, 1):
        a, na = hat(s * 0.02, 1.43), hnorm(s * 0.02, 1.43)
        b, nb = hat(s * 0.052, 1.405), hnorm(s * 0.052, 1.405)
        spike(m, a + na * 0.065, b + nb * 0.08 + np.array([s * 0.06, -0.05, -0.02]), 0.045, 0.014, na, gold(k), bevel=0.0,
              back=0.1)
    for y in (1.385, 1.365):
        a, na = hat(-0.035, y), hnorm(-0.035, y)
        b, nb = hat(0.035, y), hnorm(0.035, y)
        light(m, a + na * 0.058, b + nb * 0.058, 0.009, na, "frame")
    # (On the face, so it drops forward with it: built where it sits shut, then moved to the face's hinge.)
    return bm.shift(m, br.FACE_HINGE)


def haidate(k):
    """Thigh plates: three rows of small laced plates down the front of the thigh, each row over the one below, the
    last edged in bronze."""
    m = Mesh()
    at, normal = surface(br.THIGH_SHELL, br.THIGH_E1, br.THIGH_E2)
    f = on_surface(at, normal)
    for i, (y0, y1) in enumerate(((-0.1, -0.31), (-0.28, -0.49), (-0.46, -0.67))):
        lift = 0.085 - 0.012 * i
        for x0, x1 in ((-0.14, -0.05), (-0.045, 0.045), (0.05, 0.14)):
            poly = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
            if i == 2:
                gsheet(m, f, poly, lift, 0.022, "paint", trim=0.01, nu=3, nv=3, tags={"engrave": True})
            else:
                sheet(m, f, poly, lift, 0.022, "paint", nu=3, nv=3, tags={"engrave": i == 0})
        for x in (-0.095, 0.0, 0.095):
            p, n = f(x, y0 - 0.02)
            q, o = f(x, y1 + 0.03)
            light(m, p + n * (lift + 0.004), q + o * (lift + 0.004), 0.018, n, "cord")
    return m


# MARK: Mk III: kabuto, do, longer kusazuri, sashimono

def kabuto(k):
    """A bigger kabuto over the first, its fixed half: four lames of shikoro edged in gold and big fukigaeshi with the
    crest (the bowl, its brim and horns are kabuto_lid, which goes up with the cab's lid)."""
    m = Mesh()
    c = np.array([0.0, 1.625, -0.08])
    # (Its top lame a little under the bowl's rim, so the rim's back clears it as the bowl tips up on its hinge.)
    br.shikoro(m, c, [(1.6, 0.308, 0.07, 0.067), (1.565, 0.36, 0.075, 0.075), (1.505, 0.42, 0.075, 0.08),
                      (1.445, 0.48, 0.08, 0.09)], front_gap=0.95, gold_edge=True, edge_mat=gold(k))
    for s in (-1, 1):
        at = np.array([s * 0.43, 1.55, -0.3])
        br.fukigaeshi(m, at, s, 0.16, 0.16, trim=0.022)
        out = unit((s * 1.0, 0.12, -0.6))
        kamon(m, at + out * 0.03, out, 0.05, k)
    return m


def kabuto_lid(k):
    """The bigger kabuto's bowl (twelve ribs, a taller spike), its wider brim, tall gold kuwagata and a maedate between
    them: on the cab's lid, so they go up and back with it (built where they sit shut, then moved to its hinge)."""
    m = Mesh()
    c = np.array([0.0, 1.625, -0.08])
    br.bowl(m, c, (0.245, 0.315, 0.285), br.BOWL_T, ribs=12, rib_mat=gold(k), spike_h=0.13, rim_mat=gold(k))
    G = revolve((0, 1.63, c[2]), (0, 1, 0), (0, 0, -1), [(0.0, 0.3), (-0.016, 0.405)], -1.1, 1.1, 13)
    plate(m, G, 0.022, "paint", (0, 2.0, c[2]))
    G = revolve((0, 1.63, c[2]), (0, 1, 0), (0, 0, -1), [(-0.012, 0.395), (-0.019, 0.418)], -1.12, 1.12, 13)
    plate(m, G, 0.018, gold(k), (0, 2.0, c[2]))
    beam(m, (0, 1.73, -0.34), (0, 1.735, -0.43), 0.16, 0.08, gold(k), up=(0, 1, 0), bevel=0.014)
    R = 0.36 + 0.04 * (k >= 4)
    for s in (-1, 1):
        crescent(m, (s * 0.12, 1.73 + R * 0.93, -0.34), R, -1.95, 1.3, s, 0.064, 0.018, gold(k), tilt=0.2, n=16)
    beam(m, (0, 1.75, -0.425), (0, 1.86, -0.425), 0.04, 0.03, gold(k), up=(0, 0, -1), bevel=0.006)
    kamon(m, (0, 1.95, -0.425), (0, 0, -1), 0.09, k, thick=0.02)
    return bm.shift(m, br.LID_HINGE)


def ring_segments(m, k, back=False):
    """Eight plates round the open ring's face (or its back), a gold band at the hole, the lacing across the gaps."""
    core = np.array(br.CORE)
    rs = [0.32, 0.345, 0.37, 0.395, 0.43]
    if back:
        axis = (0, 0, 1)
        ts = [0.165, 0.165, 0.158, 0.14, 0.09]
    else:
        axis = (0, 0, -1)
        ts = [-br.ring_face(r) + 0.022 for r in rs]
    inside = core - np.asarray(axis, dtype=np.float64) * 0.6
    n = 8
    gap = 0.07
    r1 = np.cross(axis, (1, 0, 0))
    for i in range(n):
        a0 = i * 2 * math.pi / n + gap / 2 + math.pi / 8
        a1 = a0 + 2 * math.pi / n - gap
        G = revolve(core, axis, (1, 0, 0), list(zip(ts, rs)), a0, a1, 6)
        plate(m, G, 0.02, "paint", inside, tags={"engrave": True, "bolts": False})
        for r, t in zip(rs[1:4], ts[1:4]):
            g0, g1 = a1 - 0.02, a1 + gap + 0.02
            p = core + np.asarray(axis) * (t + 0.006)
            pa = p + r * (math.cos(g0) * np.array([1, 0, 0]) + math.sin(g0) * r1)
            pb = p + r * (math.cos(g1) * np.array([1, 0, 0]) + math.sin(g1) * r1)
            light(m, pa, pb, 0.02, axis, gold(k) if k >= 4 else "cord")
    G = revolve(core, axis, (1, 0, 0), [(ts[0] + 0.012, 0.318), (ts[0] + 0.006, 0.35)], 0, 2 * math.pi, 33)
    plate(m, G, 0.018, gold(k), inside)


def do(k):
    """The do: plates laced round the open ring before and behind (the ring left clear through), a breastplate across
    the top of the chest, lames round the waist below the ring, laced."""
    m = Mesh()
    ring_segments(m, k)
    ring_segments(m, k, back=True)
    at, normal = surface(br.YOKE, br.YOKE_E1, br.YOKE_E2)
    f = on_surface(at, normal)
    gsheet(m, f, [(-0.5, 1.13), (0.5, 1.13), (0.52, 1.24), (0.2, 1.31), (-0.2, 1.31), (-0.52, 1.24)], 0.065, 0.028,
           "paint", trim=0.018, nu=9, nv=4, tags={"engrave": True})
    for x in (-0.28, 0.28):
        p, n = f(x, 1.24)
        kamon(m, p + n * 0.1, n, 0.042, k)
    for i in range(3):
        y = 0.42 - 0.11 * i
        G = revolve((0, y, 0.02), (0, -1, 0), (0, 0, -1), [(0, 0.16 + 0.012 * i), (0.13, 0.175 + 0.012 * i)], -1.75, 1.75, 15)
        plate(m, G, 0.02, "paint", (0, y + 0.3, 0.02), tags={"engrave": i == 1, "bolts": False})
        G = revolve((0, y, 0.02), (0, -1, 0), (0, 0, -1), [(0.105, 0.183 + 0.012 * i), (0.13, 0.185 + 0.012 * i)], -1.77, 1.77, 15)
        plate(m, G, 0.016, gold(k) if (i == 2 or k >= 4) else "paint2", (0, y + 0.3, 0.02))
        for ang in (-1.0, -0.35, 0.35, 1.0):
            d = np.array([math.sin(ang), 0, -math.cos(ang)])
            light(m, d * (0.167 + 0.012 * i) + np.array([0, y - 0.01, 0.02]), d * (0.181 + 0.012 * i) + np.array([0, y - 0.1, 0.02]),
                  0.018, d, "cord")
    return m


def sashimono(k):
    """A banner on a pole at its back: a bracket above the ring (the ring left clear through), the pole, a crossbar at
    the top, the flag hanging from it with a gold border and the crest."""
    m = Mesh()
    # (Far enough back that the tallest horns clear the flag when the cab's lid is open.)
    zp = 0.66
    for y in (1.18, 1.36):
        beam(m, (0, y, 0.24), (0, y, zp), 0.07, 0.05, "frame", up=(0, 1, 0), bevel=0.012)
        lathe(m, (0, y - 0.03, zp), (0, 1, 0), [(0, 0.04), (0.06, 0.04)], gold(k), 12)
    cylinder(m, (0, 1.12, zp), (0, 2.98, zp), 0.024, "frame", 10)
    lathe(m, (0, 2.98, zp), (0, 1, 0), [(0, 0.035), (0.03, 0.03), (0.09, 0.0)], gold(k), 10)
    cylinder(m, (-0.01, 2.92, zp), (0.44, 2.92, zp), 0.016, "frame", 8)
    lathe(m, (0.44, 2.92, zp), (1, 0, 0), [(0, 0.022), (0.03, 0.0)], gold(k), 8)
    x0, x1, y0, y1 = 0.03, 0.42, 1.96, 2.9
    G = np.array([[(x, y, zp + 0.01 * math.sin(x * 14 + y * 4) * (x - x0) / (x1 - x0)) for x in np.linspace(x0, x1, 7)]
                  for y in np.linspace(y1, y0, 9)])
    plate(m, G, 0.014, "cloth", (0.2, 2.4, zp - 1.0), tags={"bolts": False, "seams": False})
    border = list(G[0]) + list(G[1:, -1]) + list(G[-1, ::-1][1:]) + list(G[::-1, 0][1:])
    for a, b in zip(border[:-1], border[1:]):
        light(m, np.array(a) + np.array([0, 0, -0.011]), np.array(b) + np.array([0, 0, -0.011]), 0.02, (0, 0, -1), gold(k))
        light(m, np.array(a) + np.array([0, 0, 0.011]), np.array(b) + np.array([0, 0, 0.011]), 0.02, (0, 0, 1), gold(k))
    kamon(m, (0.225, 2.55, zp), (0, 0, -1), 0.13, k, thick=0.05)
    return m


# MARK: all of them

PARTS = [
    # name, maker, marks (with the last mark each is drawn to), atlas, height of the joint standing, seed, its manifest
    ("horns_%d", horns, ((1, 2),), 512, 4.6, 401, {"on": "lid", "feature": "armor"}),
    ("sode_r_%d", lambda k: sode(k, 1), ((1, 1),), 1024, 3.8, 403, {"on": "upper_arm_r", "feature": "armor"}),
    ("sode_l_%d", lambda k: sode(k, -1), ((1, 1),), 1024, 3.8, 405, {"on": "upper_arm_l", "feature": "armor"}),
    ("sode_r_%d", lambda k: sode(k, 1, lames=6, half=0.16), ((2, 9),), 1024, 3.8, 407, {"on": "upper_arm_r", "feature": "armor"}),
    ("sode_l_%d", lambda k: sode(k, -1, lames=6, half=0.16), ((2, 9),), 1024, 3.8, 409, {"on": "upper_arm_l", "feature": "armor"}),
    ("kusazuri_r_%d", lambda k: kusazuri(k, 1), ((1, 2),), 512, 2.3, 411, {"on": "thigh", "side": "right", "feature": "armor"}),
    ("kusazuri_l_%d", lambda k: kusazuri(k, -1), ((1, 2),), 512, 2.3, 413, {"on": "thigh", "side": "left", "feature": "armor"}),
    ("kusazuri_r_%d", lambda k: kusazuri(k, 1, lames=6, length=1.1), ((3, 3), (4, 9)), 512, 2.3, 415,
     {"on": "thigh", "side": "right", "feature": "armor"}),
    ("kusazuri_l_%d", lambda k: kusazuri(k, -1, lames=6, length=1.1), ((3, 3), (4, 9)), 512, 2.3, 417,
     {"on": "thigh", "side": "left", "feature": "armor"}),
    ("menpo_%d", menpo, ((2, 9),), 512, 2.6, 419, {"on": "face", "feature": "armor"}),
    ("haidate_%d", haidate, ((2, 9),), 512, 2.3, 421, {"on": "thigh", "feature": "armor"}),
    ("kabuto_%d", kabuto, ((3, 3), (4, 9)), 1024, 2.6, 423, {"on": "torso", "feature": "armor"}),
    ("kabuto_lid_%d", kabuto_lid, ((3, 3), (4, 9)), 1024, 4.6, 429, {"on": "lid", "feature": "armor"}),
    ("do_%d", do, ((3, 3), (4, 9)), 1024, 2.6, 425, {"on": "torso", "feature": "armor"}),
    ("sashimono_%d", sashimono, ((3, 3), (4, 9)), 512, 2.6, 427, {"on": "torso", "feature": "armor"}),
]


def squeeze(model):
    """Its pictures saved again a little smaller on disk."""
    for kind in ("albedo", "orm", "emissive"):
        path = os.path.join(ROOT, "Assets", "models", model, "%s_%s.jpg" % (model, kind))
        if os.path.exists(path):
            picture = Image.open(path)
            picture.load()
            picture.save(path, quality=80)


def main():
    only = set(sys.argv[2:])
    path = os.path.join(ROOT, "Assets", "models", "raijin_marks.json")
    had = json.load(open(path))["parts"] if os.path.exists(path) else {}
    parts = {}
    total = 0
    for pattern, maker, marks, size, ground, seed, says in PARTS:
        for k, upto in marks:
            name = pattern % k
            if only and name not in only and pattern.split("_%")[0] not in only and name in had:
                parts[name] = had[name]
                continue
            mesh = maker(k)
            px = size
            if os.environ.get("RAIJIN_DRAFT"):
                px = 512
            pivot, tris = ba.write("raijin_mk_" + name, mesh, px, ground, seed + k)
            total += tris
            squeeze("raijin_mk_" + name)
            parts[name] = {"model": "raijin_mk_" + name, "pivot": bm.r3(pivot, 5), **says, "from": k, "to": upto}
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (n, json.dumps(e)) for n, e in parts.items()) + "\n  }\n}\n")
    json.load(open(path))
    print("%d parts, %d triangles" % (len(parts), total))


if __name__ == "__main__":
    main()
