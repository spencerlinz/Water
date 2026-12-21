#!/usr/bin/env python3
"""Makes what SYLVARA's upgrades put on it (Slipstream/Game/MechMarkLooks.swift): a bird that unfolds. It comes with one
pair of wings; each mark opens it further, and armours it in fluted plate laid like a hawk's feathers.

    wings       Mk II a fan of long pinions past each wing's own blades; Mk III longer ones, and a second pair of wings
                from the small of its back; Mk IV, on the tide, six wings: a third pair trailing from the waist, every
                quill running with lit water
    armor       Mk II fluted lames over the shoulders, feathered skirts, a beaked brow, winged greaves; Mk III more of
                all of it, cuisses, high collar, long crest plumes, and the light of its sealing in the flutes; Mk IV
                edged in wet dark steel, water lit in the flutes
    cannon      Mk II a caged barrel with charging coils, capacitors and a heavy brake; Mk III the heron's bill (three
                long blades closing on the muzzle), two accelerator rings, cooling quills; Mk IV three rings of lit water

Usage: python3 -I Tools/build_mech_sylvara_marks.py <project root> [part ...]   (none named: all)
SYLVARA_DRAFT=1: small textures, for a quick look.

Built as build_mech_sylvara.py builds the mech itself (imported: its livery, shapes, painting and writing), in the same
frames: each part round the joint of the part it hangs on. The second and third wings hang on nothing: the game turns
them at hinges of their own (Slipstream/Game/MarkLooksSylvara.swift holds the same hinges).
Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech_sylvara as sv  # noqa: E402

bm, ba = sv.bm, sv.ba
Mesh, unit, lin = bm.Mesh, bm.unit, bm.lin
box, lathe, beam, fin, frame, loft, plate, light, tg = sv.box, sv.lathe, sv.beam, sv.fin, sv.frame, sv.loft, sv.plate, sv.light, sv.tg

# The tide: wet dark steel, and water lit from under it (dark where it isn't lit, so the sun doesn't wash it out).
bm.MATS["steel"] = (lin(44, 54, 66), 0.2, 0.75)
bm.MATS["tide"] = (lin(6, 70, 110), 0.1, 0.0)
bm.MATS["quill"] = (lin(40, 110, 190), 0.1, 0.0)
bm.MATS["hot"] = (lin(74, 70, 96), 0.3, 0.9)
bm.MAT_NAMES[:] = list(bm.MATS)
ba.GLOW["tide"] = np.array([0.014, 0.17, 0.36])
ba.GLOW["quill"] = np.array([0.02, 0.15, 0.55])


class Look:
    """What a mark is made of."""

    def __init__(self, mark):
        self.mark = mark
        tide = mark >= 4
        self.main, self.under = "paint", "steel" if tide else "paint2"
        self.trim = "steel" if tide else "paint2"
        self.glow = "tide" if tide else "quill"
        self.tide = tide


# MARK: shapes

def v3(*a):
    return np.array(a, dtype=np.float64)


def tube(m, pts, r, mat, n=3):
    """A thin run along a line of points."""
    pts = [np.asarray(p, dtype=np.float64) for p in pts]
    rings = []
    for i, p in enumerate(pts):
        t = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        a = np.cross(t, (0.31, 0.87, 0.4))
        a = unit(a)
        b = np.cross(t, a)
        rings.append([p + (a * math.cos(q) + b * math.sin(q)) * r for q in (2 * math.pi * k / n for k in range(n))])
    loft(m, rings, mat, facet=True)


def feather(m, root, dr, L, w, n, lk, curve=0.1, bend=0.0, thick=0.02, tip="under", quill=True, clamp=True, main=None, split=0.62):
    """A pinion: a long blade from `root` along `dr`, ridged down the middle of both faces (which look along `n` and
    away from it), curving back by `curve` of its length toward its trailing edge and by `bend` along `n`; its point in
    the second colour, light down its quill."""
    x = unit(dr)
    n = np.asarray(n, dtype=np.float64)
    n = unit(n - x * np.dot(n, x))
    y = np.cross(n, x)
    if y[1] < 0:
        y = -y
    root = np.asarray(root, dtype=np.float64)
    ts = [0.0, 0.07, 0.2, 0.36, 0.5, split, split + (1 - split) * 0.4, split + (1 - split) * 0.75, 1.0]
    ws = np.interp(ts, [0, 0.07, 0.22, 0.45, 0.75, 0.9, 1], [0.34, 0.4, 0.86, 1.0, 0.82, 0.5, 0.0])

    def mid(t):
        return root + x * L * t - y * curve * L * t * t + n * bend * L * t * t

    def ring(t, wt):
        h = thick * (1 - 0.55 * t) * (1 if wt > 1e-6 else 0)
        c = mid(t)
        return [c + y * w * 0.4 * wt, c + n * h, c - y * w * 0.6 * wt, c - n * h]

    rings = [ring(t, wt) for t, wt in zip(ts, ws)]
    k = ts.index(split)
    loft(m, rings[:k + 1], main or lk.main, facet=True, caps=(True, False), rims=(True, False))
    loft(m, rings[k:], getattr(lk, tip) if tip in ("under", "main", "trim", "glow") else tip, facet=True, caps=(False, False), rims=(False, False))
    if quill:
        qr = []
        for t in np.linspace(0.1, 0.86, 6):
            c = mid(t)
            q = (0.016 if lk.tide else 0.0085) * (1 - 0.55 * t)
            h = thick * (1 - 0.55 * t) + 0.003
            qr.append([c + y * q, c + n * h, c - y * q, c - n * h])
        loft(m, qr, lk.glow, facet=True)
        if lk.tide:
            # Water along its leading edge, out to the point.
            tube(m, [mid(t) + y * w * 0.4 * np.interp(t, ts, ws) for t in (split, split + (1 - split) * 0.4, split + (1 - split) * 0.75, 1.0)], 0.011, lk.glow)
    if clamp:
        beam(m, root - x * 0.07, root + x * 0.1, w * 0.46, thick * 3.2, "frame", up=n, bevel=0.008)
    return mid


def fluted(m, root, tip, w, n, lk, arch=0.05, flutes=3, depth=0.012, curl=0.0, thick=0.022, rows=8, mat=None, trim=None, channel=None,
           prof=((0, 0.72), (0.3, 1.0), (0.65, 0.8), (0.88, 0.36), (1, 0.03))):
    """A lame of fluted plate from `root` to its point at `tip`, `w` half wide, its face toward `n`: arched across,
    flutes fanning down it, its point turned out by `curl`. `trim` a raised edge of that, `channel` light in its flutes."""
    root, tip = np.asarray(root, dtype=np.float64), np.asarray(tip, dtype=np.float64)
    L = np.linalg.norm(tip - root)
    x = unit(tip - root)
    n = np.asarray(n, dtype=np.float64)
    n = unit(n - x * np.dot(n, x))
    y = np.cross(n, x)
    px, py = zip(*prof)

    def at(t, v, lift=0.0):
        p = np.interp(t, px, py)
        fl = depth * math.cos(flutes * math.pi * v) * min(1.0, t / 0.12 + 0.3) * min(1.0, p * 1.6)
        return root + x * L * t + y * v * w * p + n * (-arch * v * v * p + fl + curl * t * t + lift)

    cols = flutes * 4 + 1
    G = [[at(t, v) for v in np.linspace(-1, 1, cols)] for t in np.linspace(0, 1, rows)]
    plate(m, G, thick, mat or lk.main, root + x * L * 0.4 - n * 3.0)
    if trim:
        edge = [at(t, -1, -thick / 2) for t in np.linspace(0, 1, 8)] + [at(t, 1, -thick / 2) for t in np.linspace(0.93, 0, 8)]
        tube(m, edge, 0.013, trim)
    if channel:
        for q in range(-flutes + 1, flutes, 2) if flutes % 2 == 0 else range(-flutes, flutes + 1, 2):
            v = q / flutes
            if abs(v) > 0.9:
                continue
            tube(m, [at(t, v, 0.001) for t in np.linspace(0.1, 0.8, 6)], 0.009 if lk.tide else 0.006, channel)
    return at


def hoop(m, c, axis, r, w, h, mats, sides=20):
    """A ring of rectangular section round `axis`, `r` to its middle, `h` deep and `w` along the axis: steel with light
    on its inside and round its middle."""
    body, lit = mats
    c = np.asarray(c, dtype=np.float64) - unit(axis) * w / 2
    lathe(m, c, axis, [(0, r - h / 2), (0, r + h / 2), (w * 0.35, r + h / 2), (w * 0.35, r + h / 2 + 0.004), (w * 0.65, r + h / 2 + 0.004),
                       (w * 0.65, r + h / 2), (w, r + h / 2), (w, r - h / 2)], [body, body, lit, lit, lit, body, body], sides, caps=False)
    # (Its inside.)
    lathe(m, c, axis, [(0, r - h / 2), (w, r - h / 2)], lit, sides, caps=False, inside=True)


# MARK: the wings (boost)

def pinions(s, mark):
    """Long feathers past a wing's own blades, on it (the wing's frame: its hinge at the origin, spread)."""
    lk = Look(mark)
    m = Mesh()
    end = v3(*sv.STRUT) * (s, 1, 1)
    n = unit((s * 0.5, -0.1, -0.85))
    # (rise, sweep back, length, width), from the top; low enough not to cross what its pilot aims at.
    fans = {2: [(0.36, 0.62, 1.18, 0.15), (0.18, 0.68, 1.3, 0.16), (-0.02, 0.74, 1.24, 0.16), (-0.24, 0.8, 1.06, 0.15)],
            3: [(0.4, 0.56, 1.42, 0.16), (0.25, 0.6, 1.62, 0.17), (0.09, 0.64, 1.66, 0.17), (-0.07, 0.69, 1.54, 0.17), (-0.25, 0.75, 1.36, 0.17),
                (-0.45, 0.82, 1.12, 0.16)]}
    fan = fans[min(mark, 3)]
    if mark == 4:
        fan = [(r, b, L * 1.1, w * 1.12) for r, b, L, w in fan]
    tip = None
    for k, (rise, back, L, w) in enumerate(fan):
        f = k / (len(fan) - 1)
        root = end * (1.0 - 0.45 * f) + v3(s * 0.02, 0.02 - 0.12 * f, 0.0) + v3(0, 0, -0.075 + 0.03 * f)
        mid = feather(m, root, (s, rise, back), L, w, n, lk, curve=0.07, bend=-0.06, thick=0.019)
        if k == min(1, len(fan) - 1):
            tip = mid(1.0)
    # The arm of the wing they're set in: a dark spar along the strut's front.
    beam(m, v3(s * 0.04, -0.06, -0.075), end * (1.08, 1, 1) + v3(0, 0.01, -0.07), 0.1, 0.07, "frame", up=(0, 0, 1), bevel=0.015)
    for k in range(3 if mark > 2 else 2):
        q = end * (0.25 + 0.3 * k) + v3(0, -0.02, -0.112)
        lathe(m, q, (0, 0, -1), [(0, 0.032), (0.012, 0.028), (0.014, 0.0)], lk.glow, 8, caps=False)
    # Covert feathers: short ones over the roots, behind.
    for k in range(3 if mark > 2 else 2):
        f = k / 2
        feather(m, end * (0.95 - 0.3 * f) + v3(0, -0.02 - 0.05 * f, 0.085), (s, 0.36 - 0.36 * f, 0.95), 0.5 + 0.12 * (mark > 2), 0.14, n, lk,
                tip="trim", quill=False, clamp=False)
    return m, {"tip": bm.r3(tip)}


# Where the second and third wings turn, on the torso (the right's; the left's its mirror).
WING2 = (0.2, 0.5, 0.26)
WING3 = (0.13, 0.2, 0.2)


def wing2(s, mark):
    """The second pair: out from the small of the back, spread low and wide (as flown; the hinge at the origin)."""
    lk = Look(mark)
    m = Mesh()
    n = unit((s * 0.55, 0.2, -0.8))
    lathe(m, (0, 0, -0.06), (0, 0, 1), [(0, 0.065), (0.03, 0.08), (0.12, 0.08), (0.14, 0.055)], "frame", 14)
    end = v3(s * 0.2, -0.05, 0.16)
    beam(m, (0, 0, 0.02), end, 0.09, 0.075, lk.under, up=(0, 1, 0), bevel=0.015)
    fan = [(0.02, 0.72, 1.3, 0.16), (-0.2, 0.74, 1.4, 0.165), (-0.46, 0.76, 1.32, 0.165), (-0.8, 0.78, 1.18, 0.155), (-1.3, 0.82, 0.98, 0.145)]
    if mark == 4:
        fan = [(r, b, L * 1.14, w * 1.1) for r, b, L, w in fan]
    for k, (rise, back, L, w) in enumerate(fan):
        f = k / (len(fan) - 1)
        root = end * (1 - 0.3 * f) + v3(0, 0.03 - 0.1 * f, 0.02 * k)
        feather(m, root, (s, rise, back), L, w, n, lk, curve=-0.06, bend=-0.04, thick=0.018)
    for k in range(2):
        feather(m, end + v3(0, -0.02 - 0.05 * k, -0.05), (s, -0.2 - 0.45 * k, 0.8), 0.46, 0.13, n, lk, quill=False, clamp=False, tip="trim")
    # A jet under it.
    jd = unit((s * 0.12, -0.72, 0.68))
    p0 = end * 0.55 + v3(0, -0.05, 0)
    lathe(m, p0, jd, [(0, 0.055), (0.1, 0.07), (0.1, 0.062), (0.2, 0.074), (0.2, 0.062), (0.13, 0.04), (0.13, 0.0)],
          [lk.under, "frame", "hot", "hot", "glow", "glow"], 14)
    return m, {"jet": bm.r3(p0 + jd * 0.2)}


def wing3(s):
    """The third, on the tide: plumes trailing from the waist."""
    lk = Look(4)
    m = Mesh()
    n = unit((s * 0.5, 0.75, -0.2))
    lathe(m, (0, 0, -0.04), (0, 0, 1), [(0, 0.05), (0.08, 0.06), (0.1, 0.04)], "frame", 12)
    end = v3(s * 0.16, -0.03, 0.14)
    beam(m, (0, 0, 0.0), end, 0.07, 0.06, "steel", up=(0, 1, 0), bevel=0.012)
    for k, (rise, back, L, w) in enumerate([(-0.28, 1.15, 1.2, 0.12), (-0.62, 1.1, 1.42, 0.125), (-1.0, 0.95, 1.2, 0.12)]):
        feather(m, end + v3(0, 0.02 - 0.035 * k, 0), (s * 0.95, rise, back), L, w, n, lk, curve=-0.1, bend=0.05, thick=0.016, main="steel",
                tip="main", split=0.7)
    return m, {}


# MARK: the armour

def pauldron(s, mark):
    """Over a shoulder, on its arm (which turns about the shoulder's line as it aims: so all of it keeps close round that
    line, and grows outward, not up into the wings)."""
    lk = Look(mark)
    m = Mesh()
    ch = lk.glow if mark >= 3 else None
    # The lames, outermost last: (rise, out, length, half width).
    sets = {2: [(0.06, 0.5, 0.17), (-0.1, 0.4, 0.16)], 3: [(0.14, 0.66, 0.18), (0.0, 0.56, 0.18), (-0.13, 0.46, 0.165)]}
    for k, (y, out, w) in enumerate(sets[min(mark, 3)]):
        if mark == 4:
            out *= 1.12
        rise = 0.12 - 0.17 * k + (0.08 if mark > 2 else 0)
        root = v3(s * (0.1 - 0.0 * k), 0.215 - 0.13 * k, 0.0)
        tip = v3(s * out, root[1] + rise * 0.8, 0.0)
        fluted(m, root, tip, w, (s * -0.35, 1, 0), lk, arch=0.1, flutes=3, depth=0.014, curl=0.05, trim=lk.trim, channel=ch if k < 2 else None,
               prof=((0, 0.8), (0.3, 1.0), (0.6, 0.78), (0.85, 0.36), (1, 0.03)))
    # A dark block they're bolted to, and a stud of light on the end of it.
    box(m, *ba.span(s * 0.06, s * 0.3), -0.05, 0.16, -0.09, 0.09, "frame", bevel=0.03, tags=tg())
    # Pointed plates hanging at the front and back of the arm.
    for z in (-1, 1) if mark > 2 else (-1,):
        fluted(m, v3(s * 0.3, 0.08, z * 0.14), v3(s * 0.36, -0.3, z * 0.2), 0.085, (s * 0.7, 0.1, z * 0.7), lk, arch=0.03, flutes=2, depth=0.008,
               mat=lk.under, curl=0.03)
    return m, {}


def torso(mark):
    lk = Look(mark)
    m = Mesh()
    hi = mark > 2
    # A fluted plate down the keel under the cab, over the core (the rest of the breastplate is on the cab's deck,
    # `deck`, and frames its canopy, `canopy`: they open with them).
    fluted(m, (0, 0.355, -0.228), (0, 0.08, -0.19), 0.11 if hi else 0.095, (0, 0.05, -1), lk, arch=0.04, flutes=3, depth=0.012, thick=0.026,
           trim=lk.trim, channel=lk.glow if hi else None, prof=((0, 0.95), (0.3, 1.0), (0.6, 0.8), (0.85, 0.4), (1, 0.03)))
    # The gorget: plates standing round the neck, higher each side at Mk III.
    for s in (-1, 1):
        fluted(m, v3(s * 0.13, 0.84, -0.05), v3(s * (0.3 if hi else 0.24), 1.16 if hi else 1.03, 0.1), 0.13 if hi else 0.11, (s * 1, 0.1, -0.35), lk,
               arch=0.04, flutes=2, depth=0.009, trim=lk.trim if hi else None, channel=lk.glow if hi else None)
    # The brow: a hawk's beak over the visor, and cheek plates swept back.
    fin(m, [(-0.02, 1.15), (-0.02, 1.2), (0.12, 1.2), (0.25, 1.1), (0.17, 1.1)], frame((0, 0, 0), (0, 0, -1), (0, 1, 0)), 0.05, lk.main, bevel=0.012)
    for s in (-1, 1):
        sv.spike(m, v3(s * 0.11, 1.1, -0.1), v3(s * 0.25, 1.2, 0.34), 0.085, 0.022, (s, -0.1, -0.25), lk.main, back=0.5)
        if hi:
            # Crest plumes, swept back from the temples: the heron's.
            feather(m, v3(s * 0.07, 1.25, 0.02), (s * 0.3, 0.4, 1.0), 0.66, 0.075, (s, -0.35, 0), lk, curve=0.16, thick=0.013, clamp=False)
            feather(m, v3(s * 0.1, 1.17, 0.06), (s * 0.5, 0.16, 1.0), 0.52, 0.07, (s, -0.35, 0), lk, curve=0.16, thick=0.012, clamp=False)
    # The back: a fluted plate over the pack, above its nozzles.
    fluted(m, (0, 0.9, 0.27), (0, 0.5, 0.365), 0.17, (0, 0.1, 1), lk, arch=0.06, flutes=3, depth=0.012, trim=lk.trim, channel=lk.glow if hi else None)
    if hi:
        # A tail of three plates over the small of the back.
        for k, (x, w) in enumerate(((0, 0.085), (-0.1, 0.07), (0.1, 0.07))):
            fluted(m, v3(x * 0.6, 0.28, 0.15 - 0.01 * abs(k)), v3(x * 1.5, 0.02, 0.24), w, (x * 2, 0.2, 1), lk, arch=0.02, flutes=1, depth=0.008, mat=lk.under)
    return m, {}


def deck(mark):
    """On the cab's lower leaf, letting down with it: the breastplate's upper half over its keel, the glow in its boss,
    clear of the hinge under it and the latches over it."""
    lk = Look(mark)
    m = Mesh()
    hi = mark > 2
    fluted(m, (0, 0.575, -0.305), (0, 0.405, -0.262), 0.12 if hi else 0.105, (0, 0.05, -1), lk, arch=0.05, flutes=3, depth=0.014, thick=0.028,
           trim=lk.trim, channel=lk.glow if hi else None, prof=((0, 0.85), (0.25, 1.0), (0.6, 0.9), (0.85, 0.55), (1, 0.08)))
    c = v3(0, 0.52, -0.318)
    lathe(m, c, (0, 0.1, -1), [(0, 0.05), (0.02, 0.046), (0.02, 0.032), (0.012, 0.0)], ["frame", "frame", lk.glow], 6, caps=False)
    return bm.shift(m, sv.DECK_HINGE), {}


def canopy(mark):
    """On the cab's upper leaf, swinging up with it: a fluted lame down each side of its frame, beside the glass and
    never over it, and from Mk III a beaked brow over its top edge."""
    lk = Look(mark)
    m = Mesh()
    hi = mark > 2
    for s in (-1, 1):
        th = sv.TH0 if s > 0 else sv.TH1
        root, tip = sv.chest_pt(th - s * 0.02, sv.CAB_Y1 - 0.03, 0.03), sv.chest_pt(th - s * 0.02, sv.CAB_SEAM + 0.01, 0.03)
        n = unit(root - v3(0, root[1], 0.05))
        fluted(m, root, tip, 0.04 if hi else 0.034, n, lk, arch=0.02, flutes=2, depth=0.008, thick=0.02, trim=lk.trim if hi else None,
               channel=lk.glow if hi else None, prof=((0, 0.8), (0.3, 1.0), (0.7, 0.9), (0.9, 0.5), (1, 0.1)))
    if hi:
        a = sv.chest_pt(math.pi / 2, sv.CAB_Y1 - 0.02, 0.03)
        fluted(m, a + v3(0, 0.0, 0.02), a + v3(0, -0.07, -0.04), 0.1, unit((0, 0.6, -1)), lk, arch=0.05, flutes=3, depth=0.01, thick=0.022,
               trim=lk.trim, prof=((0, 1.0), (0.4, 0.9), (0.8, 0.5), (1, 0.05)))
    return bm.shift(m, sv.CANOPY_HINGE), {}


def pelvis(mark):
    """Skirts of feathered plate outside its own, down each flank, and behind."""
    lk = Look(mark)
    m = Mesh()
    hi = mark > 2
    for s in (-1, 1):
        lames = [(0.0, 0.8 if hi else 0.66, 0.13), (0.13, 0.66 if hi else 0.54, 0.115)] + ([(0.25, 0.6, 0.11)] if hi else [])
        for k, (z, L, w) in enumerate(lames):
            root = v3(s * (0.545 - 0.03 * k), 0.06 - 0.02 * k, z - 0.03)
            fluted(m, root, root + v3(s * (0.16 + 0.03 * k), -L, 0.06 + 0.13 * k), w, (s, 0.18, 0.12 * k), lk, arch=0.03, flutes=3 if k == 0 else 2,
                   depth=0.011, curl=0.06, trim=lk.trim if k == 0 else None, channel=lk.glow if hi and k < 2 else None,
                   mat=lk.main if k == 0 else (lk.under if k == 1 else lk.main))
        box(m, *ba.span(s * 0.45, s * 0.53), 0.0, 0.055, -0.1, 0.26 if hi else 0.15, "frame", bevel=0.015, tags=tg())
        box(m, *ba.span(s * 0.22, s * 0.5), 0.02, 0.06, -0.06, 0.06, "frame", bevel=0.012, tags=tg())
    return m, {}


def thigh(mark):
    """A fluted cuisse down the front."""
    lk = Look(mark)
    m = Mesh()
    fluted(m, (0, -0.15, -0.325), (0, -0.7, -0.24), 0.17, (0, 0.05, -1), lk, arch=0.19, flutes=3, depth=0.013, trim=lk.trim, channel=lk.glow, curl=0.01)
    return m, {}


def shin(mark):
    """A fluted greave, its point over the knee, and wings swept back from it."""
    lk = Look(mark)
    m = Mesh()
    hi = mark > 2
    fluted(m, (0, -0.72, -0.19), (0, 0.34 if hi else 0.28, -0.235), 0.135, (0, 0, -1), lk, arch=0.1, flutes=3, depth=0.012, trim=lk.trim,
           channel=lk.glow if hi else None, rows=10, prof=((0, 0.7), (0.25, 0.85), (0.55, 1.0), (0.75, 0.85), (0.92, 0.3), (1, 0.03)))
    for s in (-1, 1):
        for k in range(2 if hi else 1):
            feather(m, v3(s * 0.135, -0.2 - 0.15 * k, 0.0), (s * 0.16, 0.42 - 0.2 * k, 1.0), (0.62 if hi else 0.5) - 0.14 * k, 0.125, (s, -0.1, -0.1), lk,
                    curve=-0.04, thick=0.016, clamp=False, quill=False)
    return m, {}


# MARK: the rifle

def rifle(mark):
    lk = Look(mark)
    m = Mesh()
    ax, ay = sv.RIFLE_X, sv.RIFLE_Y
    hi = mark > 2
    c = lambda a, r, z: v3(ax + math.cos(a) * r, ay + math.sin(a) * r, z)
    deg = math.radians
    # The cage round the barrel: rails, collars, and the coils inside it.
    for a in (45, 135, 225, 315):
        beam(m, c(deg(a), 0.085, -1.74), c(deg(a), 0.08, -2.5), 0.034, 0.04, lk.main, up=c(deg(a), 1, 0) - v3(ax, ay, 0), bevel=0.008)
    for z in (-1.78, -2.13, -2.48):
        lathe(m, (ax, ay, z + 0.025), (0, 0, -1), [(0, 0.055), (0, 0.115), (0.05, 0.115), (0.05, 0.055)], "frame", 8, caps=False, phase=deg(22.5))
    for z in np.linspace(-1.88, -2.4, 6):
        lathe(m, (ax, ay, z + 0.018), (0, 0, -1), [(0, 0.05), (0, 0.072), (0.036, 0.072), (0.036, 0.05)], lk.glow, 12, caps=False)
    # The brake: a heavy block, open to each side, swept ears on it.
    z0, z1 = -2.5, -2.92 if hi else -2.86
    box(m, ax - 0.095, ax + 0.095, ay - 0.085, ay + 0.085, z1, z0, "frame", bevel=0.025, tags=tg())
    for k in range(3):
        z = z0 - 0.09 - k * 0.11
        for s in (-1, 1):
            box(m, *ba.span(ax + s * 0.094, ax + s * 0.1), ay - 0.05, ay + 0.05, z - 0.03, z + 0.03, "dark", bevel=0.0, tags=tg())
            fin(m, [(0, -0.07), (0.0, 0.07), (0.09, 0.09), (0.09, -0.05)], frame(v3(ax + s * 0.09, ay, z + 0.035), (s * 0.7, 0, 0.7), (0, 1, 0)), 0.018, lk.main, bevel=0.004)
    lathe(m, (ax, ay, z1 - 0.001), (0, 0, -1), [(0, 0.045), (0.004, 0.045), (0.008, 0.0)], "dark", 12, caps=False)
    # Capacitors along the handguard's flanks.
    for s in (-1, 1):
        for k, y in enumerate((-0.045, 0.06) if hi else (0.06,)):
            q = v3(ax + s * 0.118, ay + y, -1.18)
            r = 0.048 if hi else 0.042
            lathe(m, q, (0, 0, -1), [(0, r * 0.7), (0.02, r), (0.14, r), (0.14, r * 0.9), (0.19, r * 0.9), (0.19, r), (0.33, r), (0.35, r * 0.7)],
                  ["frame", lk.under, lk.under, lk.glow, lk.under, lk.under, "frame"], 12)
            for z in (-1.23, -1.48):
                box(m, *ba.span(ax + s * 0.07, ax + s * 0.12), q[1] - 0.02, q[1] + 0.02, z - 0.02, z + 0.02, "frame", bevel=0.004, tags=tg())
    if hi:
        # The bill: three long blades round the barrel, drawing in to the muzzle; the laser looks out between the lower two.
        for a in (90, 208, 332):
            d = v3(math.cos(deg(a)), math.sin(deg(a)), 0)
            M = frame(v3(ax, ay, 0), (0, 0, -1), d)
            top = 0.175 if a == 90 else 0.22
            fin(m, [(1.26, 0.085), (1.42, top), (1.95, top), (2.95, 0.12), (2.95, 0.085)], M, 0.05, lk.main, bevel=0.014,
                tags={"cuts": [(v3(0, 0, -1.7), (0, 0, 1)), (v3(0, 0, -2.3), (0, 0.3, 1))]})
            for sd in (-1, 1):
                o = M[:3, 2] * sd * 0.028
                tube(m, [v3(ax, ay, -z) + d * r + o for z, r in ((1.5, 0.14), (1.95, 0.15), (2.8, 0.108))], 0.008 if not lk.tide else 0.011, lk.glow)
        # Accelerator rings round it.
        for z, r in ((-1.98, 0.25), (-2.36, 0.215)) if mark == 3 else ((-1.92, 0.29), (-2.26, 0.255), (-2.58, 0.22)):
            for a in (90, 208, 332):
                beam(m, c(deg(a), 0.12, z), c(deg(a), r, z), 0.034, 0.05, "frame", up=(0, 0, 1), bevel=0.006)
            hoop(m, (ax, ay, z), (0, 0, -1), r, 0.07, 0.034, ("steel" if lk.tide else "frame", lk.glow), 22)
        # Cooling quills swept back from the handguard.
        for s in (-1, 1):
            for k in range(3):
                feather(m, v3(ax + s * 0.1, ay + 0.05, -1.75 + 0.13 * k), (s * 0.62, 0.3 - 0.06 * k, 0.8), 0.52 - 0.05 * k, 0.09, (s * 0.2, 1, -0.1), lk,
                        curve=0.06, thick=0.011, clamp=False)
    return m, {}


PARTS = {}


def part(name, on, feature, lo, hi, make, size=512, ground=2.2, side=None):
    PARTS[name] = dict(on=on, feature=feature, lo=lo, hi=hi, make=make, size=size, ground=ground, side=side)


for _mk in (2, 3, 4):
    part("torso_%d" % _mk, "torso", "armor", _mk, _mk, lambda k=_mk: torso(k), 1024, 2.18)
    part("deck_%d" % _mk, "deck", "armor", _mk, _mk, lambda k=_mk: deck(k), 512, 2.7)
    part("canopy_%d" % _mk, "canopy", "armor", _mk, _mk, lambda k=_mk: canopy(k), 512, 2.9)
    part("pauldron_r_%d" % _mk, "arm_rifle", "armor", _mk, _mk, lambda k=_mk: pauldron(1, k), 512, 2.88)
    part("pauldron_l_%d" % _mk, "arm_left", "armor", _mk, _mk, lambda k=_mk: pauldron(-1, k), 512, 2.88)
    part("skirt_%d" % _mk, "pelvis", "armor", _mk, _mk, lambda k=_mk: pelvis(k), 512, 1.98)
    part("shin_%d" % _mk, "shin", "armor", _mk, _mk, lambda k=_mk: shin(k), 512, 1.18)
    if _mk > 2:
        part("thigh_%d" % _mk, "thigh", "armor", _mk, _mk, lambda k=_mk: thigh(k), 512, 1.98)
    for _s, _n in ((1, "r"), (-1, "l")):
        part("pinions_%s_%d" % (_n, _mk), "wing_" + _n, "boost", _mk, _mk, lambda s=_s, k=_mk: pinions(s, k), 1024, 3.02)
        if _mk > 2:
            part("wing2_%s_%d" % (_n, _mk), None, "boost", _mk, _mk, lambda s=_s, k=_mk: wing2(s, k), 1024, 2.7)
        if _mk == 4:
            part("wing3_%s" % _n, None, "boost", 4, 9, lambda s=_s: wing3(s), 512, 2.4)
    part("rifle_%d" % _mk, "arm_rifle", "cannon", _mk, _mk, lambda k=_mk: rifle(k), 1024, 2.88)


def main():
    only = set(sys.argv[2:])
    path = os.path.join(bm.ROOT, "Assets", "models", "sylvara_marks.json")
    out = json.load(open(path))["parts"] if only and os.path.exists(path) else {}
    total = {}
    for i, (name, p) in enumerate(PARTS.items()):
        if only and name not in only:
            continue
        mesh, points = p["make"]()
        size = p["size"] // (2 if os.environ.get("SYLVARA_DRAFT") else 1)
        pivot, tris = ba.write("sylvara_mk_" + name, mesh, size, p["ground"], 90 + i)
        total[p["lo"]] = total.get(p["lo"], 0) + tris * (2 if p["on"] in ("thigh", "shin") else 1)
        e = {"model": "sylvara_mk_" + name, "pivot": bm.r3(pivot, 5)}
        if points:
            e["points"] = {k: bm.r3(v) for k, v in points.items()}
        if p["on"]:
            e["on"] = p["on"]
        e.update({"feature": p["feature"], "from": p["lo"], "to": p["hi"]})
        out[name] = e
    out = {k: out[k] for k in PARTS if k in out}
    with open(path, "w") as f:
        f.write('{\n  "parts": {\n' + ",\n".join('    "%s": %s' % (k, json.dumps(v)) for k, v in out.items()) + "\n  }\n}\n")
    print("triangles drawn, by mark:", total)


if __name__ == "__main__":
    main()
