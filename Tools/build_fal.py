#!/usr/bin/env python3
"""Makes the FN FAL battle rifle, the 6x sniper scope that fits it, and the digital scope for it and the marksman rifle.

    fal_rifle      an L1A1-pattern FAL: a parkerized steel receiver with its dust cover, the aperture rear sight on it
                   and the folding carry handle and the cocking handle on its left; a pressed-steel 20-round box
                   magazine; the pistol grip, trigger and guard; an oiled wood handguard with its vent slots and an
                   oiled wood butt with a ridged steel butt plate; the barrel, the gas block with its front sight post
                   and ears, the gas regulator and plug, and the long slotted flash hider.
    optic_sniper   a PSO-style 6x scope on a side mount that clamps to the left of the FAL's receiver and reaches over
                   it: a long rubber eyecup, the eyepiece, the turret box with its range drum on top and windage drum on
                   the left, the objective bell under a sunshade.
    optic_sniper_digital   the digital scope on the same side mount: a squared body in flat dark earth carrying the
                   camera and the screen, a big round objective lens at the front, the PSO's rubber eyecup at the
                   back with the screen's eyepiece in it, three buttons on top, a focus wheel and a battery cap.
    optic_marksman_digital the same scope on a rail along the M62 marksman rifle's receiver and barrel, built in that
                   rifle's weapon space (it takes the place of the rifle's own scope).

Usage: python3 -I Tools/build_fal.py <project root> [model ...]     (no models named: all of them)

Built with the framework of `Tools/build_launchers.py` (charts, one texture atlas per model painted texel by texel from
where it is on the model, occlusion baked against the model itself), with what a rifle adds: oiled wood with its grain
and growth rings, worn pale and smooth where hands rub it; parkerized steel, speckled and worn through to bright metal at
its edges; slots and vents cut into the paint.

Metres. The bore runs along +X (muzzle forward) at y = z = 0, +Y is up, the gun's left is -Z. The scope is built in the
gun's own frame, where it sits on it. The game's loader moves every model so that its XZ middle is at the origin and its
lowest point at y = 0, so the script ends by printing what the game needs, in its weapon space (the loader's move, less
the grip): the grip and its lean, the muzzle, where the off hand goes, the sights, the magazine's pivot, and where the
scope's model goes on the gun.

The rifle's model has two materials on the one atlas: the gun, and the magazine, so the game can take the magazine out
and rock a fresh one in. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
_spec = importlib.util.spec_from_file_location("launchers", os.path.join(ROOT, "Tools", "build_launchers.py"))
L = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(L)

lin, unit, box, taper, lathe, ring, polygon, hexa = L.lin, L.unit, L.box, L.taper, L.lathe, L.ring, L.polygon, L.hexa

# MARK: materials

L.MATS.update({
    #              albedo (sRGB)          rough  metal
    "parkerized": (lin(50, 51, 48), 0.62, 0.55),   # phosphated steel: receiver, gas block, sights, mount
    "barrel":     (lin(42, 43, 44), 0.46, 0.75),   # the barrel's darker, smoother black
    "magsteel":   (lin(56, 57, 55), 0.58, 0.55),   # the magazine's pressed steel
    "wood":       (lin(116, 58, 30), 0.5, 0.0),     # oiled beech/walnut furniture
    "brass":      (lin(196, 150, 78), 0.34, 1.0),
    "anodblack":  (lin(26, 27, 28), 0.5, 0.3),     # the scope's black enamel
    "fde":        (lin(128, 110, 82), 0.6, 0.0),    # the digital scope's flat dark earth, as the digital sights'
})
for k in ("parkerized", "barrel", "magsteel", "wood", "brass", "anodblack", "fde"):
    if k not in L.MAT_NAMES:
        L.MAT_NAMES.append(k)
L.PAINTED = L.PAINTED + ("parkerized", "magsteel", "anodblack", "fde")


# MARK: geometry helpers

def rrect_ring(c, e1, e2, a_lo, a_hi, b_half, r_hi, r_lo, n=5):
    """A rounded rectangle about point c, in the plane of e1 (its height way) and e2 (across): from a_lo to a_hi along
    e1, +-b_half along e2, the corners at the a_hi end rounded by r_hi and at the a_lo end by r_lo. 4n + 4 points,
    going round the same way each time."""
    c, e1, e2 = (np.asarray(v, dtype=np.float64) for v in (c, e1, e2))
    pts = []

    def arc(ca, cb, r, t0, t1):
        for k in range(n + 1):
            t = t0 + (t1 - t0) * k / n
            pts.append(c + e1 * (ca + r * math.sin(t)) + e2 * (cb + r * math.cos(t)))

    r_hi = min(r_hi, b_half * 0.999, (a_hi - a_lo) * 0.499)
    r_lo = min(r_lo, b_half * 0.999, (a_hi - a_lo) * 0.499)
    arc(a_hi - r_hi, b_half - r_hi, r_hi, 0.0, math.pi / 2)            # top, +e2 side round to the top
    arc(a_hi - r_hi, -b_half + r_hi, r_hi, math.pi / 2, math.pi)      # top, -e2 side
    arc(a_lo + r_lo, -b_half + r_lo, r_lo, math.pi, 1.5 * math.pi)    # bottom, -e2 side
    arc(a_lo + r_lo, b_half - r_lo, r_lo, 1.5 * math.pi, 2 * math.pi)  # bottom, +e2 side
    return np.array(pts)


def loft(m, rings, mat, tags=None, caps=(True, True), cap_mat=None, cap_tags=None, edge_axes=None):
    """A smooth skin through closed rings of the same number of points, in order along its length: one chart, laid
    out by distance round each ring and along. `edge_axes` (two directions square to its length) say where its rounded
    edges are, for wear: where the normal leans between the two."""
    P = np.asarray(rings, dtype=np.float64)
    R, N = P.shape[0], P.shape[1]
    du = np.roll(P, -1, axis=1) - np.roll(P, 1, axis=1)
    dv = np.gradient(P, axis=0)
    n = np.cross(du, dv)
    cent = P.mean(1, keepdims=True)
    s = np.sign(np.sum(n * (P - cent), axis=2, keepdims=True))
    s[s == 0] = 1
    n = n * s
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-12)
    pos = np.concatenate([P, P[:, :1]], axis=1)
    nrm = np.concatenate([n, n[:, :1]], axis=1)
    seg = np.linalg.norm(np.diff(pos, axis=1), axis=2)
    u = np.concatenate([np.zeros((R, 1)), np.cumsum(seg, axis=1)], axis=1)
    centres = P.mean(1)
    v = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(centres, axis=0), axis=1))])
    loc = np.stack([u, np.repeat(v[:, None], N + 1, axis=1)], axis=2)
    W = N + 1
    tris = []
    for r in range(R - 1):
        for j in range(N):
            a, b, c, d = r * W + j, r * W + j + 1, (r + 1) * W + j + 1, (r + 1) * W + j
            tris += [(a, b, c), (a, c, d)]
    t = dict(tags or {})
    if edge_axes is not None:
        t["edge_axes"] = (np.asarray(edge_axes[0], dtype=np.float64), np.asarray(edge_axes[1], dtype=np.float64))
    m.add(mat, pos.reshape(-1, 3), nrm.reshape(-1, 3), loc.reshape(-1, 2), tris, [], "band", t)
    ct = dict(tags or {})
    ct.pop("role", None)
    ct.update(cap_tags or {})
    if caps[0]:
        polygon(m, P[0], cap_mat or mat, P[0].mean(0) - P[1].mean(0), "face", ct)
    if caps[-1]:
        polygon(m, P[-1], cap_mat or mat, P[-1].mean(0) - P[-2].mean(0), "face", ct)


def strap(m, path, half_w, half_t, mat, r=0.0013, tags=None):
    """A flat steel strap bent along a path in the XY plane: its width across Z, its thickness in the plane."""
    path = [np.array([q[0], q[1], 0.0]) for q in path]
    rings = []
    for i, c in enumerate(path):
        a = path[max(i - 1, 0)]
        b = path[min(i + 1, len(path) - 1)]
        t = unit(b - a)
        e1 = np.array([-t[1], t[0], 0.0])
        rings.append(rrect_ring(c, e1, (0, 0, 1), -half_t, half_t, half_w, r, r, n=3))
    loft(m, rings, mat, tags=tags, edge_axes=None)


def rod(m, a, b, r, mat, sides=12, tags=None):
    """A round bar from a to b."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    L_ = np.linalg.norm(b - a)
    lathe(m, a, b - a, [(0, 0.0), (0, r), (L_, r), (L_, 0.0)], mat, sides, tags=tags)


def disc(m, c, axis, r, h, mat, sides=16, tags=None, bevel=0.0):
    """A short round boss standing out from a face along `axis`."""
    if bevel > 0:
        lathe(m, c, axis, [(0, 0.0), (0, r), (h - bevel, r), (h, r - bevel), (h, 0.0)], mat, sides, tags=tags)
    else:
        lathe(m, c, axis, [(0, 0.0), (0, r), (h, r), (h, 0.0)], mat, sides, tags=tags)


# MARK: the rifle

MAG = {"part": "magazine"}


def fal_rifle():
    m = L.Mesh()
    seam = -math.pi / 2          # turned bands' seams along the underside

    # --- the barrel, from the receiver's front to the flash hider
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.045, 0.0), (0.045, 0.0135), (0.068, 0.0135), (0.074, 0.0108), (0.3, 0.0098),
                                    (0.53, 0.0088), (0.53, 0.0)],
          ["barrel", "barrel", "barrel", "barrel", "barrel", "barrel"], 28, caps=False, phase=seam)
    # The flash hider: a long tube with slots cut round it, its bore dark, on a short collar.
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.522, 0.0), (0.522, 0.0102), (0.528, 0.0112), (0.616, 0.0112), (0.62, 0.0104),
                                    (0.62, 0.0068), (0.585, 0.0068), (0.585, 0.0)],
          ["barrel", "barrel", "barrel", "barrel", "barrel", "bore", "dark"], 32, caps=False, phase=seam,
          seg_tags={2: {"fh_slots": True}, 5: {"role": "bore"}})
    ring(m, 0.523, 0.531, 0.0112, 0.0122, "barrel", phase=seam)

    # --- the gas block: a forging round the barrel and the gas cylinder over it, the front sight on its front, the
    # regulator sleeve and the gas plug ahead, a sling swivel under it.
    gy = 0.0215
    box(m, 0.302, 0.35, -0.0135, 0.0105, -0.0118, 0.0118, "parkerized", bevel=0.0035)
    box(m, 0.302, 0.35, 0.0105, 0.031, -0.0105, 0.0105, "parkerized", bevel=0.003,
        face_tags={"-z": {"stencil": [{"text": "GAS", "at": (0.318, 0.022, -0.0105), "h": 0.0045, "colour": "light"}]}})
    lathe(m, (0.35, gy, 0), (1, 0, 0), [(0, 0.0), (0, 0.0092), (0.012, 0.0092), (0.012, 0.0085), (0.016, 0.0085), (0.016, 0.0)],
          "parkerized", 24, seg_tags={1: {"ribs": True}})
    lathe(m, (0.366, gy, 0), (1, 0, 0), [(0, 0.0), (0, 0.0066), (0.008, 0.0066), (0.0095, 0.0055), (0.0095, 0.0)],
          ["steel", "steel", "steel", "steel"], 20, seg_tags={3: {"plugslot": True}})
    # The front sight: a tower, a square post to its tip, and the two ears that guard it.
    box(m, 0.333, 0.349, 0.031, 0.036, -0.0085, 0.0085, "parkerized", bevel=0.0015)
    box(m, 0.3395, 0.3435, 0.036, 0.0458, -0.00135, 0.00135, "parkerized", bevel=0.0004, tags={"role": "sight_front"})
    for zs in (-1, 1):
        taper(m, "y", 0.031, 0.0505, (0.332, 0.35, zs * 0.0068, zs * 0.0092), (0.334, 0.348, zs * 0.0068, zs * 0.0088),
              "parkerized", bevel=0.0008)
    # Its sling swivel, a loop under the block.
    box(m, 0.31, 0.322, -0.019, -0.0135, -0.004, 0.004, "parkerized", bevel=0.001)
    lathe(m, (0.316, -0.025, -0.006), (0, 0, 1), [(0, 0.0063), (0.0035, 0.0063), (0.0035, 0.0048), (0.0, 0.0048), (0, 0.0063)],
          "steel", 16, caps=False)
    lathe(m, (0.316, -0.025, 0.0025), (0, 0, 1), [(0, 0.0063), (0.0035, 0.0063), (0.0035, 0.0048), (0.0, 0.0048), (0, 0.0063)],
          "steel", 16, caps=False)

    # --- the handguard: oiled wood from the receiver to a steel cap at the gas block, rounded, its vents cut high
    # on each side, with the gas cylinder's tube hidden inside it.
    hg = []
    for k in range(13):
        t = k / 12
        x = 0.064 + (0.298 - 0.064) * t
        top = 0.0325 - 0.004 * t
        bot = -0.0235 + 0.003 * t
        hw = 0.0248 - 0.0028 * t
        hg.append(rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, hw, 0.014, 0.0085, n=6))
    loft(m, hg, "wood", tags={"vents": True, "grain_axis": (1, 0, 0)}, edge_axes=((0, 1, 0), (0, 0, 1)))
    # The steel cap holding its front, and the receiver's own ring behind it.
    cap = [rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), -0.0215, 0.0295, 0.0224, 0.0135, 0.008, n=6) for x in (0.298, 0.303)]
    loft(m, cap, "parkerized", edge_axes=((0, 1, 0), (0, 0, 1)))

    # --- the receiver: the upper with its dust cover, the lower (trigger frame) and magazine well.
    rx0, rx1 = -0.248, 0.046
    # Upper receiver, its front a rounder block where the barrel screws in.
    box(m, rx0, 0.032, -0.0145, 0.0205, -0.0166, 0.0166, "parkerized", bevel=0.0028,
        face_tags={"-z": {"stencil": [{"text": "7.62MM", "at": (-0.088, 0.0112, -0.0166), "h": 0.0048, "colour": "light"},
                                      {"text": "L1A1", "at": (-0.16, 0.0112, -0.0166), "h": 0.0048, "colour": "light"}]},
                   "+z": {"stencil": [{"text": "UE 41207", "at": (-0.15, 0.009, 0.0166), "h": 0.0042, "colour": "light"}]}})
    box(m, 0.03, 0.066, -0.0158, 0.0215, -0.0176, 0.0176, "parkerized", bevel=0.006)
    for zs in (-1, 1):
        box(m, -0.232, 0.028, 0.0138, 0.0198, min(zs * 0.0166, zs * 0.0172), max(zs * 0.0166, zs * 0.0172), "parkerized", bevel=0.0005)
        box(m, -0.24, 0.026, -0.0142, -0.0128, min(zs * 0.0176, zs * 0.0181), max(zs * 0.0176, zs * 0.0181), "parkerized", bevel=0.0004)
    box(m, -0.062, -0.004, -0.0035, 0.0118, 0.0161, 0.0168, "dark", bevel=0.0)
    box(m, -0.056, -0.01, -0.0012, 0.0095, 0.0166, 0.0171, "steel", bevel=0.0005)
    box(m, -0.05, -0.04, 0.0005, 0.0055, 0.0171, 0.0174, "dark", bevel=0.0)
    # The dust cover: a sheet-steel lid over the top, narrower, with a ridge down its middle.
    taper(m, "y", 0.0205, 0.0282, (-0.226, 0.03, -0.0152, 0.0152), (-0.226, 0.028, -0.0118, 0.0118), "parkerized", bevel=0.0018)
    box(m, -0.21, 0.02, 0.0282, 0.0295, -0.0035, 0.0035, "parkerized", bevel=0.0007)
    # The lower receiver: the trigger frame under it, the magazine well flaring at its mouth.
    box(m, rx0, 0.032, -0.0352, -0.0142, -0.0176, 0.0176, "parkerized", bevel=0.0028)
    taper(m, "y", -0.0468, -0.034, (-0.071, 0.028, -0.0192, 0.0192), (-0.07, 0.027, -0.0178, 0.0178), "parkerized", bevel=0.002)
    # The bolt carrier's slot down the left side, with the cocking handle at the front of it, folded out.
    box(m, -0.115, 0.03, -0.0128, -0.0072, -0.0168, -0.0162, "dark", bevel=0.0)
    box(m, 0.017, 0.028, -0.0124, -0.0076, -0.0205, -0.0164, "steel", bevel=0.0008)
    lathe(m, (0.0225, -0.0100, -0.0205), (0, 0, -1), [(0, 0.0), (0, 0.0032), (0.007, 0.0032), (0.0085, 0.0058), (0.0115, 0.0058),
                                                      (0.0125, 0.0045), (0.0125, 0.0)], "steel", 16)
    # The takedown lever at the back, the selector over the grip, the bolt hold-open and the pins.
    box(m, -0.244, -0.214, -0.0105, -0.0035, -0.0196, -0.0172, "steel", bevel=0.0012)
    disc(m, (-0.237, -0.007, -0.0172), (0, 0, -1), 0.0055, 0.0028, "steel", 16, bevel=0.0008)
    disc(m, (-0.124, -0.0225, -0.0176), (0, 0, -1), 0.0068, 0.0022, "steel", 20, bevel=0.0007)
    box(m, -0.136, -0.122, -0.0225, -0.0115, -0.0205, -0.0196, "steel", bevel=0.0008)
    box(m, -0.062, -0.05, -0.0275, -0.0175, -0.0192, -0.0176, "steel", bevel=0.0008)
    for x, y in ((-0.095, -0.026), (-0.152, -0.026), (-0.205, -0.024)):
        for zs in (-1, 1):
            disc(m, (x, y, zs * 0.0176), (0, 0, zs), 0.0034, 0.0009, "steel", 14)
    # The magazine release, a paddle behind the magazine.
    box(m, -0.084, -0.075, -0.052, -0.0352, -0.0075, 0.0075, "steel", bevel=0.0012)

    # --- the rear sight: a base on the receiver's rear, two low ears guarding it, and between them the aperture: a round
    # disc with a hole through it on a narrow slide, which the eye looks through as a ring with the front post in it.
    box(m, -0.247, -0.219, 0.0205, 0.0285, -0.0128, 0.0128, "parkerized", bevel=0.0015)
    for zs in (-1, 1):
        taper(m, "y", 0.0285, 0.0472, (-0.245, -0.222, zs * 0.0104, zs * 0.0128), (-0.243, -0.225, zs * 0.0106, zs * 0.0124),
              "parkerized", bevel=0.0009)
    ax0, ax1, ay, ar, dr = -0.2345, -0.2305, 0.0452, 0.0024, 0.0054
    disc_outline = [np.array([dr * math.cos(t), dr * math.sin(t)]) for t in np.linspace(0, 2 * np.pi, 29)[:-1]]
    for x, nx in ((ax1, 1.0), (ax0, -1.0)):
        L.holed_face(m, (x, ay, 0), (0, 0, nx), (0, 1, 0), (nx, 0, 0), disc_outline, (0.0, 0.0), ar, "parkerized",
                     tags={"role": "sight_rear"}, sides=28)
    lathe(m, (ax0, ay, 0), (1, 0, 0), [(0, dr), (ax1 - ax0, dr)], "parkerized", 28, caps=False)
    lathe(m, (ax0, ay, 0), (1, 0, 0), [(0, ar), (ax1 - ax0, ar)], "dark", 16, inside=True, caps=False)
    box(m, ax0 - 0.0006, ax1 + 0.0006, 0.0283, ay - dr + 0.0008, -0.0024, 0.0024, "parkerized", bevel=0.0006)
    # The elevation drum on the right of the base.
    disc(m, (-0.233, 0.0245, 0.0128), (0, 0, 1), 0.005, 0.003, "steel", 18)

    # --- the carry handle, folded down along the left: its hinge at the front of the receiver, a bent steel arm, and
    # the wooden grip running back from it.
    box(m, 0.032, 0.05, 0.004, 0.0205, -0.0206, -0.0166, "parkerized", bevel=0.0012)
    disc(m, (0.041, 0.0135, -0.0206), (0, 0, -1), 0.0042, 0.0022, "steel", 14)
    p0, p1 = np.array([0.041, 0.0125, -0.0222]), np.array([0.041, 0.0055, -0.0298])
    rod(m, p0, p1, 0.0029, "steel", 12)
    rod(m, p1, p1 + np.array([-0.008, 0, 0]), 0.0029, "steel", 12)
    hx0, hx1 = p1[0] - 0.006, p1[0] - 0.098
    lathe(m, (hx0, p1[1], p1[2]), (-1, 0, 0), [(0, 0.0), (0, 0.0062), (0.004, 0.0075), (0.088, 0.0075), (0.092, 0.0062), (0.092, 0.0)],
          ["wood", "wood", "wood", "wood", "wood"], 20, tags={"grain_axis": (1, 0, 0)})
    ring(m, 0.0, 0.0035, 0.0074, 0.0079, "steel", axis=(-1, 0, 0), p0=(hx0 + 0.0005, p1[1], p1[2]))

    # --- the trigger, its guard, and the pistol grip.
    strap(m, [(-0.0905, -0.0345), (-0.0905, -0.0485), (-0.0925, -0.0555), (-0.0985, -0.0603), (-0.107, -0.0618), (-0.139, -0.0618),
              (-0.1505, -0.0603), (-0.1585, -0.0558), (-0.1648, -0.049)], 0.0056, 0.0017, "parkerized")
    box(m, -0.096, -0.085, -0.0372, -0.0345, -0.0062, 0.0062, "parkerized", bevel=0.0008)
    taper(m, "y", -0.0505, -0.0352, (-0.119, -0.114, -0.0032, 0.0032), (-0.112, -0.106, -0.0032, 0.0032), "steel", bevel=0.0012)
    # The grip: wood, leaning back, fuller in the middle where the palm fills it.
    lean = math.radians(22)
    gax = np.array([-math.sin(lean), -math.cos(lean), 0.0])        # down its length
    gfw = np.array([math.cos(lean), -math.sin(lean), 0.0])         # its front, square to the length
    top_c = np.array([-0.1825, -0.034, 0.0])
    grings = []
    glen = 0.098
    for k in range(10):
        t = k / 9
        c = top_c + gax * (glen * t)
        front = 0.022 - 0.001 * t
        back = 0.0255 + 0.0065 * math.sin(math.pi * min(t * 1.15, 1.0)) - 0.0015 * t
        half = 0.0152 + 0.0017 * math.sin(math.pi * t)
        grings.append(rrect_ring(c, gfw, (0, 0, 1), -back, front, half, 0.0115, 0.0135, n=6))
    loft(m, grings, "wood", tags={"role": "grip", "grain_axis": tuple(gax)}, edge_axes=(gfw, (0, 0, 1)),
         caps=(True, True))
    # Its steel cap at the bottom, with a screw.
    bot_c = top_c + gax * glen
    cap = [rrect_ring(bot_c + gax * d, gfw, (0, 0, 1), -0.0256, 0.0222, 0.0157, 0.0115, 0.0135, n=6) for d in (-0.001, 0.0035)]
    loft(m, cap, "parkerized", edge_axes=(gfw, (0, 0, 1)), tags={"role": "gripcap"})

    # --- the butt: oiled wood from the receiver's back to a ridged steel butt plate, dropping at the heel, its
    # underside sweeping down to the toe.
    bx0, bx1 = rx0 + 0.002, -0.508
    st = []
    for k in range(16):
        t = k / 15
        x = bx0 + (bx1 - bx0) * t
        top = 0.0198 - 0.016 * t
        bot = -0.0345 - 0.083 * (t ** 1.25)
        hw = 0.0172 + 0.0048 * t
        st.append(rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, hw, 0.0095 + 0.004 * t, 0.007 + 0.005 * t, n=6))
    loft(m, st, "wood", tags={"grain_axis": (1, 0, 0), "stock": True}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(True, False))
    end = st[-1]
    plate = [end + np.array([d, 0, 0]) for d in (0.0, -0.002)]
    big = [rrect_ring((bx1 + d, 0, 0), (0, 1, 0), (0, 0, 1), -0.1185, 0.0045, 0.0225, 0.0135, 0.012, n=6) for d in (-0.002, -0.016)]
    loft(m, [plate[0]] + big, "parkerized", tags={"plateribs": True, "role": "butt"}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(False, True))
    # A sling swivel under the butt.
    box(m, -0.43, -0.415, -0.0905, -0.0835, -0.004, 0.004, "parkerized", bevel=0.001)
    lathe(m, (-0.4225, -0.0965, -0.004), (0, 0, 1), [(0, 0.0063), (0.008, 0.0063), (0.008, 0.0048), (0.0, 0.0048), (0, 0.0063)],
          "steel", 16, caps=False)

    # --- the magazine: pressed steel, two ribs down each side, a floor plate, its catch lug at the front and the top
    # round showing between the feed lips. Its own material, so the game can move it.
    first = len(m.charts)
    mx0, mx1, my0, my1, mz = -0.066, 0.0165, -0.168, -0.031, 0.0128
    box(m, mx0, mx1, my0, my1, -mz, mz, "magsteel", bevel=0.0018, tags=MAG,
        face_tags={"-z": {"stencil": [{"text": "20", "at": (-0.025, -0.15, -mz), "h": 0.006, "colour": "light"}]}})
    for xr in (-0.046, -0.012):
        for zs in (-1, 1):
            box(m, xr - 0.004, xr + 0.004, -0.152, -0.05, min(zs * mz, zs * (mz + 0.0009)), max(zs * mz, zs * (mz + 0.0009)), "magsteel",
                bevel=0.0008, tags=MAG)
    box(m, mx0 - 0.0025, mx1 + 0.0025, my0 - 0.0075, my0 + 0.0005, -mz - 0.0012, mz + 0.0012, "magsteel", bevel=0.0018, tags=MAG)
    box(m, mx1, mx1 + 0.005, -0.04, -0.031, -0.005, 0.005, "magsteel", bevel=0.001, tags=dict(MAG, role="maglug"))
    for zs in (-1, 1):
        box(m, mx0 + 0.006, mx1 - 0.016, my1, my1 + 0.004, zs * 0.0045, zs * 0.0105, "magsteel", bevel=0.0008, tags=MAG)
    lathe(m, (mx0 + 0.006, my1 + 0.0055, 0.002), (1, 0, 0), [(0, 0.0), (0, 0.0058), (0.05, 0.0058), (0.054, 0.0052), (0.06, 0.0046),
                                                           (0.072, 0.0028), (0.078, 0.0)],
          ["brass", "brass", "brass", "copper", "copper", "copper"], 14, tags=MAG)
    # Every piece made for it is the magazine's, the bevels round its boxes too (which `hexa` doesn't tag).
    for ch in m.charts[first:]:
        ch.tags["part"] = "magazine"
    return m


# MARK: the scope

SCOPE_Y = 0.0745


def side_mount(m):
    """The side mount: a plate clamped to the left of the receiver's rear, its two clamp levers, a riser up its side and
    a bridge over the top, and a dovetail rail along it, its top at y 0.0595."""
    box(m, -0.205, -0.118, -0.0045, 0.0195, -0.0238, -0.0168, "parkerized", bevel=0.0018,
        face_tags={"-z": {"screws": True}})
    for x in (-0.188, -0.135):
        disc(m, (x, 0.0075, -0.0238), (0, 0, -1), 0.0058, 0.0035, "steel", 18, bevel=0.0008)
        box(m, x - 0.003, x + 0.003, 0.0075, 0.03, -0.0292, -0.0262, "steel", bevel=0.0009)
    box(m, -0.198, -0.125, 0.0195, 0.0525, -0.0238, -0.0158, "parkerized", bevel=0.0025)
    box(m, -0.198, -0.125, 0.044, 0.0545, -0.0238, 0.0115, "parkerized", bevel=0.0025)
    box(m, -0.205, -0.045, 0.0545, 0.0595, -0.0095, 0.0095, "parkerized", bevel=0.0012)


def optic_sniper():
    m = L.Mesh()
    ay = SCOPE_Y
    seam = -math.pi / 2
    # The side mount, and two rings round the tube.
    side_mount(m)
    tube_r = 0.0136
    for x0 in (-0.19, -0.072):
        box(m, x0, x0 + 0.016, 0.0595, ay - tube_r * 0.6, -0.0085, 0.0085, "parkerized", bevel=0.0015)
        ring(m, x0, x0 + 0.016, tube_r, tube_r + 0.0036, "parkerized", sides=32, p0=(0, ay, 0), phase=seam)
        box(m, x0 + 0.004, x0 + 0.012, ay - 0.0025, ay + 0.0025, tube_r + 0.0025, tube_r + 0.0065, "steel", bevel=0.0008)
    # The tube, from the eyecup at the back to the sunshade in front.
    prof = [(-0.318, 0.0168), (-0.316, 0.0205), (-0.311, 0.0218), (-0.27, 0.0202), (-0.264, 0.0182),
            (-0.258, 0.0178), (-0.233, 0.0178), (-0.226, 0.0152), (-0.215, 0.0152), (-0.212, tube_r), (-0.024, tube_r),
            (0.004, 0.0205), (0.012, 0.0212), (0.072, 0.0212), (0.075, 0.0196), (0.075, 0.0182), (0.03, 0.0182), (0.03, 0.0)]
    mats = ["rubber"] * 4 + ["anodblack"] * 11 + ["dark", "lens"]
    lathe(m, (0, ay, 0), (1, 0, 0), prof, mats, 36, caps=False, phase=seam,
          seg_tags={5: {"ribs": True}, 2: {"ribs": True}, 16: {"role": "objective"},
                    9: {"stencil": [{"text": "6X42", "theta": math.pi, "t": -0.158, "h": 0.006, "colour": "light"}]},
                    12: {"stencil": [{"text": "PSO-6", "theta": math.pi, "t": 0.042, "h": 0.007, "colour": "light"}]}})
    # The eyepiece lens, sunk inside the eyecup.
    lathe(m, (-0.318, ay, 0), (1, 0, 0), [(0, 0.0168), (0.028, 0.0168)], "dark", 24, inside=True, caps=False)
    polygon(m, [np.array([-0.29, ay + math.sin(t) * 0.0168, math.cos(t) * 0.0168]) for t in np.linspace(0, 2 * np.pi, 25)[:-1]],
            "lens", (-1, 0, 0), "cap", {"role": "eyepiece"})
    # The turret box: the range drum on top, windage on the left, the reticle lamp's battery cap on the left front.
    box(m, -0.142, -0.084, ay - 0.0125, ay + 0.0155, -0.0158, 0.0158, "anodblack", bevel=0.004,
        face_tags={"+z": {"stencil": [{"text": "1-10", "at": (-0.113, ay + 0.002, 0.0158), "h": 0.0055, "colour": "light"}]}})
    lathe(m, (-0.113, ay + 0.0155, 0), (0, 1, 0), [(0, 0.0115), (0.003, 0.0115), (0.003, 0.0135), (0.0145, 0.0135), (0.016, 0.012), (0.016, 0.0)],
          ["anodblack", "anodblack", "anodblack", "anodblack", "anodblack"], 28, seg_tags={2: {"ribs_v": True}})
    lathe(m, (-0.113, ay, -0.0158), (0, 0, -1), [(0, 0.0105), (0.003, 0.0105), (0.003, 0.012), (0.0135, 0.012), (0.015, 0.0105), (0.015, 0.0)],
          ["anodblack", "anodblack", "anodblack", "anodblack", "anodblack"], 28, seg_tags={2: {"ribs_v": True}})
    lathe(m, (-0.072 + 0.03, ay - 0.004, -tube_r + 0.002), (0, 0, -1), [(0, 0.0065), (0.008, 0.0065), (0.009, 0.0055), (0.009, 0.0)],
          "anodblack", 18)
    # The focus ring's index mark and a lens cap hinge.
    box(m, -0.236, -0.232, ay + 0.0175, ay + 0.0182, -0.001, 0.001, "alu", bevel=0.0)
    return m


# MARK: the digital scope

# Its axis on the FAL: the side mount's rail top (0.0595), a clamp's 6 mm, then half the body.
DIGI_HALF_H, DIGI_HALF_W = 0.021, 0.0185
DIGI_Y = 0.0595 + 0.006 + DIGI_HALF_H
# Where its eyepiece lens is, from the back of the eyecup, and how long it is in all (the PSO's length).
DIGI_EYE, DIGI_LEN = 0.028, 0.393


def digital_scope_body(m, x_back, ay):
    """The digital scope, along +X from the back of its eyecup at x_back, its axis at height ay over z = 0: the PSO's
    rubber eyecup with the screen's eyepiece sunk in it; a squared body in flat dark earth that holds the screen, the
    electronics and the camera, three buttons on a raised deck on top, a focus wheel on the right and a battery cap on
    the left; and in front the camera's big round objective lens."""
    t = lambda d: x_back + d
    hb, wb = DIGI_HALF_H, DIGI_HALF_W
    prof = [(t(0.0), 0.0168), (t(0.002), 0.0205), (t(0.007), 0.0218), (t(0.044), 0.0204), (t(0.05), 0.0186), (t(0.058), 0.0186)]
    lathe(m, (0, ay, 0), (1, 0, 0), prof, ["rubber"] * 4 + ["anodblack"], 36, caps=False, seg_tags={2: {"ribs": True}})
    lathe(m, (t(0.0), ay, 0), (1, 0, 0), [(0, 0.0168), (DIGI_EYE, 0.0168)], "dark", 24, inside=True, caps=False)
    polygon(m, [np.array([t(DIGI_EYE), ay + math.sin(a) * 0.0168, math.cos(a) * 0.0168]) for a in np.linspace(0, 2 * np.pi, 25)[:-1]],
            "lens", (-1, 0, 0), "cap", {"role": "eyepiece"})
    x0, x1 = t(0.056), t(0.358)
    box(m, x0, x1, ay - hb, ay + hb, -wb, wb, "fde", bevel=0.005,
        face_tags={"-z": {"stencil": [{"text": "DS-6", "at": (t(0.15), ay + 0.006, -wb), "h": 0.0075, "colour": "dark"}]},
                   "+z": {"stencil": [{"text": "6X", "at": (t(0.15), ay + 0.006, wb), "h": 0.0075, "colour": "dark"}]}})
    # The deck of buttons on top: power, menu and the picture's brightness.
    box(m, t(0.09), t(0.172), ay + hb - 0.001, ay + hb + 0.0035, -0.012, 0.012, "fde", bevel=0.0015)
    for k in range(3):
        bx = t(0.097 + k * 0.024)
        box(m, bx, bx + 0.0145, ay + hb + 0.0035, ay + hb + 0.0062, -0.0068, 0.0068, "rubber", bevel=0.0011)
    # The focus wheel near the front on the right, ribbed; the battery cap on the left.
    lathe(m, (t(0.31), ay + 0.003, wb), (0, 0, 1), [(0, 0.011), (0.003, 0.011), (0.003, 0.0125), (0.0095, 0.0125), (0.011, 0.011), (0.011, 0.0)],
          "anodblack", 28, seg_tags={2: {"ribs_v": True}})
    lathe(m, (t(0.22), ay - 0.005, -wb), (0, 0, -1), [(0, 0.0085), (0.003, 0.0085), (0.003, 0.0098), (0.0085, 0.0098), (0.0095, 0.0085), (0.0095, 0.0)],
          "fde", 24, seg_tags={2: {"ribs_v": True}})
    # The objective: a short round housing a little wider than the body, the lens set back in its black rim.
    prof = [(t(0.356), 0.0176), (t(0.361), 0.0214), (t(0.387), 0.0214), (t(DIGI_LEN), 0.0198), (t(DIGI_LEN), 0.0174), (t(0.384), 0.0174)]
    lathe(m, (0, ay, 0), (1, 0, 0), prof, ["fde"] * 3 + ["anodblack", "dark"], 36, caps=False)
    polygon(m, [np.array([t(0.384), ay + math.sin(a) * 0.0174, math.cos(a) * 0.0174]) for a in np.linspace(0, 2 * np.pi, 33)[:-1]],
            "lens", (1, 0, 0), "cap", {"role": "objective"})


def scope_clamps(m, xs, y0, ay):
    """The two clamp blocks the body sits in, from y0 up under it, each with its nut on the right."""
    for x in xs:
        box(m, x, x + 0.016, y0, ay - DIGI_HALF_H + 0.001, -0.0115, 0.0115, "parkerized", bevel=0.0015)
        box(m, x + 0.004, x + 0.012, y0 + 0.0012, y0 + 0.0046, 0.0115, 0.0145, "steel", bevel=0.0008)


def optic_sniper_digital():
    """On the FAL: the PSO's side mount, the body in two clamps on its rail, the eyepiece where the PSO's is along the
    gun (x -0.29) but 12 mm higher."""
    m = L.Mesh()
    side_mount(m)
    scope_clamps(m, (-0.19, -0.072), 0.0595, DIGI_Y)
    digital_scope_body(m, -0.29 - DIGI_EYE, DIGI_Y)
    return m


# The M62 marksman rifle, in its weapon space (the grip at the origin): the top of its receiver and barrel along the
# middle is at about y 0.069-0.072 from the receiver's front (x -0.01) to past x 0.25. Its own scope reached back to
# x -0.057; this one's eyecup ends a little behind that, over the action, and its rail runs forward from just ahead of
# the loading port (x -0.005, `RoundsReload.port`) over the receiver and the barrel.
MARKSMAN_RAIL = (0.018, 0.25, 0.0695, 0.0755)
MARKSMAN_EYECUP_X = -0.062


def optic_marksman_digital():
    m = L.Mesh()
    x0, x1, y0, y1 = MARKSMAN_RAIL
    ay = y1 + 0.006 + DIGI_HALF_H
    box(m, x0, x1, y0, y1, -0.0085, 0.0085, "anodblack", bevel=0.0012, face_tags={"+y": {"railslots": True}})
    for x in (x0 + 0.03, x1 - 0.07):
        box(m, x, x + 0.01, y0 - 0.004, y0 + 0.001, -0.0095, 0.0095, "steel", bevel=0.0008)
    scope_clamps(m, (x0 + 0.022, x1 - 0.066), y1, ay)
    digital_scope_body(m, MARKSMAN_EYECUP_X, ay)
    return m, ay


def rifle_frame():
    """The FAL's loader move and its grip in model space, as `main` gets them from writing the rifle, without writing it."""
    mesh = fal_rifle()
    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    s = np.array([-(lo[0] + hi[0]) * half, -lo[1], -(lo[2] + hi[2]) * half], np.float32).astype(np.float64)
    g = chart_points(mesh, lambda ch: ch.tags.get("role") == "grip")
    grip = (g.min(0) + g.max(0)) / 2
    grip[2] = 0.0
    return s, grip + s


# MARK: painting what the framework doesn't

def finish(mesh, size, dens, maps, col, rough, metal, ao, seed):
    """Wood grain and wear, parkerizing's speckle, and the slots, vents and ridges painted onto the atlas."""
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    rows, cols_ = np.nonzero(covered)
    C = cid[covered]
    P = pos[covered].astype(np.float64)
    Nn = nrm[covered].astype(np.float64)
    Nn /= np.maximum(np.linalg.norm(Nn, axis=1, keepdims=True), 1e-9)
    lc = loc[covered].astype(np.float64)
    charts = mesh.charts
    c3 = col[rows, cols_].astype(np.float64)
    r1 = rough[rows, cols_].astype(np.float64)
    m1 = metal[rows, cols_].astype(np.float64)
    a1 = ao[rows, cols_].astype(np.float64)
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(charts)))])
    fbm, vnoise = L.fbm, L.vnoise
    for k, ch in enumerate(charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        p = P[idx]
        n = Nn[idx]
        if ch.mat == "wood":
            ax = unit(ch.tags.get("grain_axis", (1, 0, 0)))
            a = unit(np.cross(ax, [0.0, 0.0, 1.0] if abs(ax[2]) < 0.9 else [0.0, 1.0, 0.0]))
            b = np.cross(ax, a)
            along = p @ ax
            # Growth rings round a pith off below the piece, bent by slow noise; fine pores along the grain.
            warp = fbm(p * np.array([3.0, 14.0, 14.0]), 1.0, 3, seed + 60) * 0.004
            r = np.hypot(p @ a + 0.09, p @ b - 0.03) + warp + 0.0012 * np.sin(along * 37.0)
            rings_ = np.mod(r / 0.0021, 1.0)
            late = np.clip((rings_ - 0.62) / 0.3, 0, 1) ** 1.6
            pores = vnoise(np.stack([along * 160.0, p @ a * 2600.0, p @ b * 2600.0], 1), 1.0, seed + 61)
            streak = fbm(np.stack([along * 6.0, p @ a * 220.0, p @ b * 220.0], 1), 1.0, 3, seed + 62)
            tone = 1.0 - 0.42 * late - 0.1 * (pores > 0.8) + 0.09 * streak
            hue = np.stack([1.0 + 0.04 * streak, 1.0 - 0.02 * late, 1.0 - 0.1 * late], 1)
            base = c3[idx] * tone[:, None] * hue
            # Rubbed edges and the palm's places: oil worn off, paler and duller; the rest has an oiled sheen.
            edge = np.zeros(len(idx))
            if "edge_axes" in ch.tags:
                e1, e2 = ch.tags["edge_axes"]
                edge = np.clip(4.0 * np.abs(n @ unit(e1)) * np.abs(n @ unit(e2)) - 0.9, 0, 1)
            chip = np.clip(fbm(p, 120.0, 3, seed + 63) * 0.5 + 0.5, 0, 1)
            worn = np.clip(edge * (0.6 + 0.8 * chip) - 0.25, 0, 1)
            dents = (vnoise(p, 900.0, seed + 64) > 0.93) & (fbm(p, 40.0, 2, seed + 65) > 0.2)
            base = base * (1 + 0.55 * worn)[:, None] + lin(196, 150, 104) * (0.25 * worn)[:, None]
            base[dents] *= 0.72
            c3[idx] = base
            r1[idx] = np.clip(0.36 + 0.12 * (pores > 0.82) + 0.22 * worn + 0.06 * streak, 0.25, 0.85)
            m1[idx] = 0.0
            # End grain on a cap, darker.
            if ch.kind == "face" and abs(n[0] @ ax) > 0.8:
                c3[idx] *= 0.7
        if ch.mat in ("parkerized", "magsteel", "anodblack"):
            bare = m1[idx] > 0.9
            if bare.any():
                b = idx[bare]
                c3[b] = c3[b] * 0.45 + lin(84, 85, 86) * (0.55 * (0.4 + 0.6 * a1[b]))[:, None]
                r1[b] = 0.36
                m1[b] = 0.85
            speck = vnoise(p, 2600.0, seed + 70)
            c3[idx] = c3[idx] * (1 + 0.1 * (speck - 0.5))[:, None]
            r1[idx] = np.clip(r1[idx] + 0.08 * (speck - 0.5), 0.05, 1)
        if ch.tags.get("fh_slots") and ch.band is not None:
            bd = ch.band
            rel = p - bd["p0"]
            t = rel @ bd["ax"]
            ang = np.arctan2(rel @ bd["b"], rel @ bd["a"])
            k6 = np.round(ang / (np.pi / 3)) * (np.pi / 3)
            dang = np.abs(ang - k6) * bd["r"]
            slot = (dang < 0.0021) & (t > 0.54) & (t < 0.607)
            end = (t > 0.535) & (t < 0.612) & (np.hypot(dang, np.minimum(np.abs(t - 0.54), np.abs(t - 0.607))) < 0.0021)
            hole = slot | end
            c3[idx[hole]] = lin(6, 6, 6)
            r1[idx[hole]], m1[idx[hole]] = 0.95, 0.0
            rim = (~hole) & (dang < 0.0032) & (t > 0.533) & (t < 0.614)
            c3[idx[rim]] *= 0.6
        if ch.tags.get("vents"):
            # Three long oval vents high on each side.
            side = np.abs(n[:, 2]) > 0.55
            for xc in (0.105, 0.165, 0.225):
                dx = np.abs(p[:, 0] - xc) - 0.017
                dy = p[:, 1] - 0.017
                d = np.hypot(np.maximum(dx, 0), dy)
                hole = side & (d < 0.0042)
                c3[idx[hole]] = lin(10, 8, 6)
                r1[idx[hole]] = 0.95
                lip = side & ~hole & (d < 0.0058)
                c3[idx[lip]] *= 0.72
        if ch.tags.get("plateribs"):
            groove = np.mod((p[:, 1] + 0.2) / 0.0062, 1.0) < 0.32
            face = n[:, 0] < -0.6
            g = face & groove
            c3[idx[g]] *= 0.45
            r1[idx[g]] = 0.8
        if ch.tags.get("ribs_v") and ch.band is not None:
            rel = p - ch.band["p0"]
            ang = np.arctan2(rel @ ch.band["b"], rel @ ch.band["a"])
            g = np.mod(ang / (np.pi / 18), 1.0) < 0.4
            c3[idx[g]] *= 0.5
        if ch.tags.get("plugslot"):
            g = np.abs(p[:, 1] - SLOT_Y) < 0.0009
            c3[idx[g]] = lin(8, 8, 8)
    col = col.copy()
    rough = rough.copy()
    metal = metal.copy()
    col[rows, cols_] = c3
    rough[rows, cols_] = np.clip(r1, 0.03, 1)
    metal[rows, cols_] = np.clip(m1, 0, 1)
    return col, rough, metal, ao


SLOT_Y = 0.0215


def write(name, mesh, size, seed, wear_amount=1.0):
    """As `build_launchers.write`, with the finish above, and the magazine's charts as a second material."""
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = L.layout(mesh, size)
    maps = L.raster_uv(mesh, size)
    col, rough, metal, ao, covered = L.paint(mesh, size, dens, maps, seed, wear_amount)
    col, rough, metal, ao = finish(mesh, size, dens, maps, col, rough, metal, ao, seed)
    col, rough, metal, ao = L.dilate([col, rough, metal, ao], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)

    parts = [[k for k, ch in enumerate(mesh.charts) if ch.tags.get("part") != "magazine"],
             [k for k, ch in enumerate(mesh.charts) if ch.tags.get("part") == "magazine"]]
    parts = [p for p in parts if p]
    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idxs = [np.concatenate([mesh.charts[k].tris + offsets[k] for k in part]).astype(np.uint32).reshape(-1) for part in parts]
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + b"".join(i.tobytes() for i in idxs)
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes] + [i.nbytes for i in idxs]
    mat_names = [name, name + "_magazine"][:len(parts)]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_fal.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3 + k, "material": k}
                                   for k in range(len(parts))]}],
        "materials": [{"name": mn, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                            "metallicFactor": 1.0, "roughnessFactor": 1.0}} for mn in mat_names],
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
    print("%-14s %6d triangles, %4.0f x %4.0f x %4.0f mm, %d px atlas at %.0f texels/m" %
          (name, sum(len(i) for i in idxs) // 3, *((hi - lo) * 1000), size, dens), flush=True)
    return {"shift": shift.astype(np.float64), "lo": lo, "hi": hi}


# MARK: measuring

def chart_points(mesh, pred):
    pts = [ch.pos for ch in mesh.charts if pred(ch)]
    return np.concatenate(pts) if pts else np.zeros((0, 3))


def fmt(v):
    return "float3(%s)" % ", ".join("%.4f" % (x + 0.0) for x in v)


def main():
    only = set(sys.argv[2:])
    gun = None
    if not only or "fal_rifle" in only:
        mesh = fal_rifle()
        out = write("fal_rifle", mesh, 2048, 31)
        s = out["shift"]
        # The grip: the middle of the pistol grip's body, and its lean.
        g = chart_points(mesh, lambda ch: ch.tags.get("role") == "grip")
        grip = (g.min(0) + g.max(0)) / 2
        grip[2] = 0.0
        grip_ms = grip + s
        ws = lambda q: np.asarray(q, dtype=np.float64) + s - grip_ms
        lean = math.radians(22)
        print("    gripOffset  %s   (model space; the grip leans back %.0f degrees: thumb axis (%.3f, %.3f, 0))" %
              (fmt(grip_ms), math.degrees(lean), math.sin(lean), math.cos(lean)))
        print("    muzzle      %s" % fmt(ws((0.62, 0, 0))))
        print("    bore        y %.4f in weapon space" % ws((0, 0, 0))[1])
        for x in (0.15, 0.18, 0.2, 0.22):
            print("    handguard at x %.3f (ws %.3f): bottom y %.4f, top y %.4f" % (x, ws((x, 0, 0))[0], ws((0, -0.0235 + 0.003 * (x - 0.064) / 0.234, 0))[1],
                                                                              ws((0, 0.0325 - 0.004 * (x - 0.064) / 0.234, 0))[1]))
        rear = ws((-0.2325, 0.0452, 0))
        post = chart_points(mesh, lambda ch: ch.tags.get("role") == "sight_front")
        tip = ws((0.3415, post[:, 1].max(), 0))
        print("    rear aperture %s, front post tip %s, sightRise %.4f" % (fmt(rear), fmt(tip), (tip[1] - rear[1]) / (tip[0] - rear[0])))
        print("    aim.sight   %s" % fmt((rear[0], tip[1], 0)))
        mg = chart_points(mesh, lambda ch: ch.tags.get("part") == "magazine")
        print("    magazine    %s .. %s, pivot (front lip) %s" % (fmt(ws(mg.min(0))), fmt(ws(mg.max(0))), fmt(ws((0.0165, -0.031, 0)))))
        butt = chart_points(mesh, lambda ch: ch.tags.get("role") == "butt")
        print("    butt end    x %.4f" % ws(butt.min(0))[0])
        print("    bounds      %s .. %s (model space)" % (fmt(out["lo"] + s), fmt(out["hi"] + s)))
        gun = (s, grip_ms)
    if not only or "optic_sniper" in only:
        mesh = optic_sniper()
        out = write("optic_sniper", mesh, 1024, 37)
        so = out["shift"]
        if gun is None:
            # The rifle's move, from its model as written last time.
            gl = json.load(open(os.path.join(ROOT, "Assets/models/fal_rifle/fal_rifle.gltf")))["accessors"][0]
            lo, hi = np.array(gl["min"]), np.array(gl["max"])
            sg = np.array([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])
            g = None
            print("    (rifle not rebuilt: the mount below needs its gripOffset; pass both models)")
        else:
            sg, grip_ms = gun
            mount = sg - grip_ms - so
            eye = np.array([-0.29, SCOPE_Y, 0.0]) + sg - grip_ms
            print("    opticMount  %s   (where the scope model's origin goes, weapon space)" % fmt(mount))
            print("    scope axis  height %.4f over the model's origin; eyepiece lens at %s (weapon space); length %.3f" %
                  (SCOPE_Y + so[1], fmt(eye), 0.393))
        print("    bounds      %s .. %s (scope model space)" % (fmt(out["lo"] + so), fmt(out["hi"] + so)))
    if not only or "optic_sniper_digital" in only:
        mesh = optic_sniper_digital()
        out = write("optic_sniper_digital", mesh, 1024, 41, wear_amount=0.5)
        so = out["shift"]
        sg, grip_ms = gun if gun is not None else rifle_frame()
        print("    opticMount  %s   (where its model's origin goes on the FAL, weapon space)" % fmt(sg - grip_ms - so))
        print("    scope axis  height %.4f over the model's origin; eyepiece lens at %s (weapon space); length %.3f" %
              (DIGI_Y + so[1], fmt(np.array([-0.29, DIGI_Y, 0.0]) + sg - grip_ms), DIGI_LEN))
    if not only or "optic_marksman_digital" in only:
        mesh, ay = optic_marksman_digital()
        out = write("optic_marksman_digital", mesh, 1024, 43, wear_amount=0.5)
        so = out["shift"]
        print("    opticMount  %s   (where its model's origin goes on the M62, weapon space)" % fmt(-so))
        print("    scope axis  height %.4f over the model's origin; eyepiece lens at %s (weapon space)" %
              (ay + so[1], fmt((MARKSMAN_EYECUP_X + DIGI_EYE, ay, 0.0))))


if __name__ == "__main__":
    main()
