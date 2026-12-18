#!/usr/bin/env python3
"""Makes RAIJIN, the samurai mech: tall, lean and skeletal, about thirteen metres tall, as in the concept
(Strike/art/raijin/reference). Dark worn iron over exposed mechanism (stacked spine, ribs, rams, bundled cables), with
tarnished bronze at its edges and engraving in its plates; an open ring right through its chest, a thick torus lit blue
on its inner rim, that its beam comes out of, the chest curving round it and tapering to a thin waist; a slim neck, a
narrow skull of a face with two blue eye slits under a fluted kabuto with a flared shikoro and fukigaeshi; long thin
arms with clawed hands; long legs with pointed knee cops, greaves and big clawed feet; and a long katana with a round
tsuba and a wrapped handle, its blade cold polished steel (the game lights it
only for a moment when it strikes). Built, like the cleric
(Tools/build_mech_cleric.py), as separate rigid parts that the game puts together and turns about their joints.

What it wears that changes as armour is bought (its kuwagata horns, its sode, the kusazuri hanging outside each thigh)
is in Tools/build_mech_raijin_marks.py, Mk I included.

    pelvis        a narrow hip block, the hip axles, a stacked spine up to the waist, an engraved plate down the front
                  between the legs, cables, the small hinges the front and back plates hang from
    torso         the spine and the abdomen in stacked segments; the ring through the chest (a bronze bezel, dark ribs,
                  a blue band round its inner rim and coils across it); ribs either side curving round the ring from
                  the chest down to the waist, thin ribs under it, bundled cables; the chest over the ring out to the
                  shoulders with engraved plates; a slim stacked neck; the narrow face with its eye slits; the kabuto
                  (a fluted bowl, a brim, four lames of flared shikoro, fukigaeshi, the horns' holder, a spike); the
                  shoulder sockets; a spine behind
    thigh         hip knuckle, twin rods, rams, a narrow engraved plate down the front, cables, the knee's forks
    shin          the knee knuckle under a big pointed knee cop, a long greave, rods and a ram behind, the ankle
    foot          a big sabaton: a long body to a wedge toe, stacked plates edged in bronze, three clawed toes, a spur,
                  a sole
    upper_arm_r   the right upper arm, hanging: shoulder ball, twin rods, a ram, cables, the elbow
    upper_arm_l   the left, its mirror
    forearm_r     the right forearm, hanging: twin rods, an engraved vambrace, cables, and a clawed hand closed round a
                  handle running through it along the part's own Z
    forearm_l     the left, its mirror: its fist closes on the handle behind the right's (both hands hold the katana)
    katana        along Z from its grip (between the hands): a wrapped dark handle, a bronze pommel, a round bronze
                  tsuba, a habaki, and a long blade a little curved, its edge down (-Y), polished steel, a bright
                  honed edge, a frosted hamon, a fuller
    tabard        a small plate before the hips
    cape          two small plates behind them, short (the crotch shows through between the legs in the concept)

Usage: python3 -I Tools/build_mech_raijin.py <project root> [part ...]   (none named: all)
RAIJIN_DRAFT=1 writes quarter-size textures (no smaller than 512), for a quick look.

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/raijin_parts.json records where that joint ends up when
the loader re-centres the model (`pivot`) and the part's child joints and named points (`points`). The bones hang down
their own -Y; the fists close round a handle along their own Z; the katana points down -Z from its grip.

The painting is build_mech.py's own, the glow map and writing build_mech_anvil.py's, the shapes build_mech_sylvara.py's
and build_mech_cleric.py's (all imported, not copied). On top of them the iron is worked in small plates, engraved and
rubbed to bronze at its edges, the handle is wrapped over ray skin, and the blade is shaded as steel: a honed edge, a hamon, a
fuller. Needs
numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402
import build_mech_sylvara as bs  # noqa: E402
import build_mech_cleric as bc  # noqa: E402  (its shapes; its livery and painting are replaced below)

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit

# MARK: livery and glow

# Dark worn iron over a darker mechanism; tarnished bronze; dark lacing; the handle's wrap; the blade's light.
bm.MATS["paint"] = (lin(42, 41, 42), 0.48, 0.78)
bm.MATS["paint2"] = (lin(31, 30, 31), 0.52, 0.72)
bm.MATS["frame"] = (lin(27, 27, 29), 0.45, 0.85)
bm.MATS["chrome"] = (lin(120, 116, 108), 0.3, 1.0)
bm.MATS["rubber"] = (lin(22, 21, 21), 0.6, 0.2)
bm.MATS["gold"] = (lin(104, 84, 56), 0.52, 0.85)
bm.MATS["cord"] = (lin(30, 25, 22), 0.7, 0.0)
bm.MATS["tsuka"] = (lin(18, 19, 26), 0.72, 0.0)
bm.MATS["cloth"] = (lin(22, 24, 38), 0.85, 0.0)
bm.MATS["blade"] = (lin(150, 158, 172), 0.16, 1.0)
bm.MATS["glow"] = (lin(150, 214, 255), 0.1, 0.0)
bm.MATS["visor"] = (lin(40, 66, 100), 0.06, 0.0)
bm.MATS["gem"] = (lin(150, 215, 255), 0.04, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
# Worn, the iron shows bronze at its edges.
bm.PRIMER = lin(64, 54, 44)
bm.BARE = lin(146, 114, 74)
bm.GRIME = lin(34, 31, 28)
bm.DUST = lin(110, 102, 92)
bm.WEAR = 0.85
# Saturated, so that after tone mapping the lights read blue, not white.
ba.GLOW.clear()
ba.GLOW.update({
    "glow": np.array([0.05, 0.3, 0.95]),
    "visor": np.array([0.025, 0.09, 0.2]),  # a faint hint in the slits
    "gem": np.array([0.2, 0.55, 1.0]),
})
ba.EMISSIVE_STRENGTH = 4.0

Mesh = bm.Mesh
taper, box, lathe, cylinder, obox = bm.taper, bm.box, bm.lathe, bm.cylinder, bm.obox
loft, plate, sring, shell_y, surface = bs.loft, bs.plate, bs.sring, bs.shell_y, bs.surface
fin, beam, light, spike, ellipsoid, tg = bs.fin, bs.beam, bs.light, bs.spike, bs.ellipsoid, bs.tg
gfin, gsheet, sheet, ring_band, spec_at, mframe = bc.gfin, bc.gsheet, bc.sheet, bc.ring_band, bc.spec_at, bc.mframe
on_surface, back_surface = bc.on_surface, bc.back_surface
hose, ball = ba.hose, ba.ball

# MARK: the body's numbers (the game's `Mech.Spec.raijin` holds the same, times three)

HIP_HALF = 0.42
WAIST = 0.3
TABARD = (0.0, 0.22, -0.28)
CAPE = (0.0, 0.22, 0.3)
THIGH = 1.05
SHIN = 1.08
ANKLE = 0.22
SHOULDER = (0.86, 1.2, 0.0)
EYE = (0.0, 1.55, -0.3)
CORE = (0.0, 0.78, -0.05)
RING_IN = 0.30
UPPER = 0.92
GRIP = 0.85
# The katana, along Z from its grip: the tip, the guard, the pommel; where the hands hold it (`Mech.katanaRightHand`).
TIP = -2.5
TSUBA = -0.32
POMMEL = 0.5
HAND_R, HAND_L = -0.15, 0.3
HANDLE_R = 0.046
# The skirts: how long each hangs.
FRONT_LEN = 1.0
BACK_LEN = 0.95


# MARK: the painting: hammered black, brass engraving, the wrap, and the blade's steel

_paint = bc._paint
# What is engraved as brass is: the brass it comes in, and the brighter gold of the marks bought for it.
GOLDS = ("gold", "gilt")


def engraving(p, seed):
    """Fine scrolling lines (0 none, 1 a line), in patches: the contours of a warped noise."""
    warp = np.stack([bm.fbm(p, 4, 2, seed + 40 + k) for k in range(3)], 1) * 0.06
    q = p + warp
    f = bm.fbm(q, 5.5, 2, seed + 50) * 4.5
    d = np.abs(f - np.round(f))
    line = np.clip(1 - d / 0.09, 0, 1)
    keep = np.clip((bm.vnoise(q, 3.0, seed + 60) - 0.22) * 4, 0, 1)
    return line * keep


def paint(mesh, size, dens, maps, ground, seed):
    col, rough, metal, ao, covered = _paint(mesh, size, dens, maps, ground, seed)
    cid, pos, nrm, loc = maps
    charts = mesh.charts
    dark = np.array([ch.mat in bm.PAINTED for ch in charts] + [False])
    sel = dark[cid]
    if sel.any():
        p = pos[sel].astype(np.float64)
        # Worked in small plates, as in the concept: dark seams between them, each a little lighter or darker, a
        # faint shift between bronze and a cold violet, and bronze rubbed through here and there.
        hm = 1 + 0.16 * bm.fbm(p, 16.0, 2, seed + 10)
        tint = bm.fbm(p, 2.5, 2, seed + 12)
        seam = np.clip(1 - bc.worley_border(p, 13.0, seed + 16) / 0.0045, 0, 1)
        cell = 1 + 0.22 * (bm.vnoise(p, 13.0, seed + 18) - 0.5)
        rub = np.clip((bm.vnoise(p, 40.0, seed + 20) - 0.72) * 5, 0, 1) * np.clip(bm.fbm(p, 3.0, 2, seed + 22) + 0.3, 0, 1)
        c = col[sel] * (hm * cell * (1 - 0.6 * seam))[:, None] * (1 + tint[:, None] * np.array([0.07, -0.02, 0.09]))
        col[sel] = c * (1 - 0.6 * rub[:, None]) + np.asarray(bm.MATS["gold"][0]) * 0.7 * 0.6 * rub[:, None]
        rough[sel] = np.clip(rough[sel] + 0.08 * bm.fbm(p, 9.0, 2, seed + 14) + 0.15 * seam, 0, 1)
    gold = np.array([ch.mat in GOLDS for ch in charts] + [False])
    brass = bm.MATS["gold"][0]
    for k, ch in enumerate(charts):
        here = None
        if ch.mat in bm.PAINTED:
            # Engraved plates fully; everything else of the iron more faintly, so it all reads worked and ornate.
            here = cid == k
            e = engraving(pos[here].astype(np.float64), seed) * (1.0 if ch.tags.get("engrave") else 0.45)
            col[here] = col[here] * (1 - 0.85 * e[:, None]) + np.asarray(brass) * 0.95 * e[:, None]
            metal[here] = np.maximum(metal[here], e)
            rough[here] = rough[here] * (1 - e) + 0.3 * e
        pitch = ch.tags.get("wrap")
        if pitch:
            here = cid == k
            p = pos[here].astype(np.float64)
            # Cord wound both ways round the handle (along Z), ray skin showing in the diamonds between.
            th = np.arctan2(p[:, 1], p[:, 0]) / (2 * np.pi) * 3
            a, b = np.mod(th + p[:, 2] / pitch, 1.0), np.mod(th - p[:, 2] / pitch, 1.0)
            cord = np.maximum(np.clip(1 - np.abs(a - 0.5) / 0.32, 0, 1), np.clip(1 - np.abs(b - 0.5) / 0.32, 0, 1))
            skin = np.clip((0.35 - cord) * 6, 0, 1)
            shade = 0.55 + 0.45 * np.clip(cord * 1.6, 0, 1)
            col[here] = col[here] * shade[:, None] * (1 - skin[:, None]) + np.array(lin(196, 190, 172)) * skin[:, None]
            rough[here] = rough[here] * (1 - skin) + 0.5 * skin
        if ch.tags.get("steel"):
            # Cold polished steel: a bright honed edge, a frosted hamon wavering above it, a darker fuller along the
            # back; shading only, nothing lit.
            here = cid == k
            p = pos[here].astype(np.float64)
            y = p[:, 1] - sori(p[:, 2])
            hamon_y = -0.055 + 0.008 * np.sin(p[:, 2] * 38.0) + 0.006 * np.sin(p[:, 2] * 97.0 + 1.3)
            hone = np.clip((-0.082 - y) / 0.012, 0, 1)
            frost = np.clip((hamon_y - y) / 0.006, 0, 1) * (1 - hone)
            fuller = np.clip(1 - np.abs(y - 0.03) / 0.012, 0, 1) * (p[:, 2] < -0.45) * (p[:, 2] > -2.1)
            base = np.asarray(bm.MATS["blade"][0])
            c = base[None, :] * (1 + 0.25 * frost - 0.3 * fuller)[:, None]
            c = c * (1 - hone[:, None]) + np.array(lin(225, 230, 236))[None, :] * hone[:, None]
            col[here] = c
            metal[here] = 1.0
            rough[here] = 0.14 + 0.16 * frost + 0.06 * fuller - 0.06 * hone
    if gold.any():
        sel = gold[cid]
        e = engraving(pos[sel].astype(np.float64) * 1.3, seed + 7)
        col[sel] = col[sel] * (1 - 0.5 * e)[:, None]
        rough[sel] = np.clip(rough[sel] + 0.25 * e, 0, 1)
    return col, rough, metal, ao, covered


bm.paint = paint




# MARK: shapes

def revolve(c, axis, ref, profile, a0, a1, n):
    """A grid of points turned about `axis` through `c`: rows the profile's (t along the axis, radius), columns the
    angles from a0 to a1, measured from `ref` toward axis x ref."""
    ax = unit(axis)
    r0 = np.asarray(ref, dtype=np.float64)
    r0 = unit(r0 - ax * np.dot(r0, ax))
    r1 = np.cross(ax, r0)
    c = np.asarray(c, dtype=np.float64)
    G = []
    for t, r in profile:
        G.append([c + ax * t + r * (math.cos(a) * r0 + math.sin(a) * r1) for a in np.linspace(a0, a1, n)])
    return np.array(G)


def sweep(m, pts, widths, thicks, normal, mat, n=6, caps=(True, False), tags=None):
    """A blade swept along a line of points: `widths` across it (in the plane square to `normal`), `thicks` through it
    (along `normal`), each a half size."""
    P = np.asarray(pts, dtype=np.float64)
    N = unit(normal)
    rings = []
    for i, p in enumerate(P):
        t = unit(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])
        w = unit(np.cross(N, t))
        rings.append(sring(p, w, N, max(widths[i], 1e-5), max(thicks[i], 1e-5), 2.0, 2.0, n))
    loft(m, rings, mat, caps=caps, tags=tags)


def crescent(m, c, R, a0, a1, s, w, th, mat, tilt=0.25, n=14):
    """A kuwagata horn: an arc round `c` of radius R from angle a0 (its root) to a1 (its point), on the mech's right
    for s = 1 (mirrored for -1), leaning back by `tilt`; widest a third of the way along."""
    c = np.asarray(c, dtype=np.float64)
    ts = np.linspace(0, 1, n)
    pts, ws, hs = [], [], []
    for t in ts:
        a = a0 + (a1 - a0) * t
        p = c + np.array([s * R * math.cos(a), R * math.sin(a), 0.0])
        p[2] += tilt * (p[1] - c[1])
        pts.append(p)
        k = min(1.0, t / 0.33) * 0.35 + 0.65 if t < 0.33 else max(0.0, (1 - t) / 0.67) ** 0.8
        ws.append(w * k)
        hs.append(th * (0.4 + 0.6 * (1 - t)))
    sweep(m, pts, ws, hs, (0, -tilt, 1), mat, n=6, caps=(True, False))


def panel(m, c, out, outline, thick, mat="paint", trim=0.0, up=(0, 1, 0), bevel=0.01, tags=None):
    """A flat plate over an outline at `c`, facing `out`; the outline's x runs to the right as seen from in front of
    the mech for a forward-facing plate (its y up). With `trim`, edged in brass."""
    M = mframe(np.asarray(c, dtype=np.float64), -np.asarray(out, dtype=np.float64), up)
    if trim:
        gfin(m, outline, M, thick, mat, trim=trim, bevel=bevel, out=out, tags=tags)
    else:
        fin(m, outline, M, thick, mat, bevel=bevel, tags=tags)
    return M


def rect(x0, x1, y0, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def cables(m, a, d, out, n=3, r=0.022, spread=0.045, bulge=0.06, axis=(0, 0, 1), mat="rubber"):
    """A bundle of `n` hoses side by side from a to d, bowed toward `out`."""
    a, d, out, axis = (np.asarray(v, dtype=np.float64) for v in (a, d, out, axis))
    for k in range(n):
        o = axis * spread * (k - (n - 1) / 2)
        b = a + (d - a) * 0.3 + out * bulge
        c = a + (d - a) * 0.7 + out * bulge
        hose(m, a + o, b + o, c + o, d + o, r, pieces=4, mat=mat)


# MARK: kusazuri, for the skirts (and the marks that make them longer)

def lame_at(xc, w, y0, side, z0, tilt, bulge, wrap):
    """A kusazuri lame's surface: (u across from -w to w, v down from its top y0) to a point. side = -1 hangs it
    before the hips (bowed toward -Z), +1 behind; `wrap` turns its outer edge in toward the body."""
    sx = 1.0 if xc >= 0 else -1.0

    def f(u, v):
        out = z0 + tilt * (y0 - v) + bulge * (1 - (u / w) ** 2) - wrap * (u * sx / w)
        return np.array([xc + u, v, side * out])
    return f


def lame(m, xc, w, y0, y1, side, z0, tilt, bulge=0.035, wrap=0.05, mat="paint", edge="paint2", cords=True, thick=0.024,
         engrave=True):
    """One lame of plate: a curved strip, a raised rib along its bottom (brass if `edge` is "gold"), brass down its
    sides, the lacing down across it."""
    f = lame_at(xc, w, y0, side, z0, tilt, bulge, wrap)
    G = np.array([[f(u, v) for u in np.linspace(-w, w, 7)] for v in np.linspace(y0, y1, 3)])
    inside = np.array([xc, (y0 + y1) / 2, -side * 1.0])
    plate(m, G, thick, mat, inside, tags={"engrave": engrave, "bolts": False, "seams": False})
    o = np.array([0, 0, side * 0.007])
    if edge:
        G = np.array([[f(u, v) + o for u in np.linspace(-w - 0.006, w + 0.006, 7)] for v in (y1 + 0.028, y1 - 0.004)])
        plate(m, G, thick * 0.7, edge, inside)
    for u in (-w + 0.012, w - 0.012):
        light(m, f(u, y0 - 0.005) + o, f(u, y1 + 0.03) + o, 0.024, (0, 0, side), "gold")
    if cords:
        o = np.array([0, 0, side * 0.016])
        for u in (-0.45 * w, 0.45 * w):
            light(m, f(u, y0 - 0.02) + o, f(u, y1 + 0.03) + o, 0.024, (0, 0, side), "cord")


def skirt(m, side, length, xcs, w, n=5, z0=0.0, tilt=0.07, mat="paint", top=-0.03, start=0, last_gold=True):
    """Stacks of `n` lames each, hanging down to `length` below the hinge; each lame starts just behind the one above's
    bottom and tilts out a little more, so they step out as they go down. The last lame's rib is brass."""
    step = (length + top) / n
    for xc in xcs:
        z = z0
        for i in range(n):
            y0 = top - step * i
            y1 = y0 - step - 0.035
            edge = "gold" if (i == n - 1 and last_gold) else "paint2"
            lame(m, xc, w * (1 + 0.02 * (i + start)), y0, y1, side, z, tilt, mat=mat, edge=edge, engrave=(i % 2 == 0))
            z += tilt * (step + 0.035) - 0.012


# MARK: the parts

def curve(pts, n):
    """`n` points along a smooth curve (Catmull-Rom) through `pts`."""
    P = np.asarray(pts, dtype=np.float64)
    P = np.concatenate([P[:1] * 2 - P[1:2], P, P[-1:] * 2 - P[-2:-1]])
    out = []
    segs = len(P) - 3
    for t in np.linspace(0, segs, n):
        i = min(int(t), segs - 1)
        u = t - i
        p0, p1, p2, p3 = P[i], P[i + 1], P[i + 2], P[i + 3]
        out.append(0.5 * (2 * p1 + (p2 - p0) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (3 * p1 - p0 - 3 * p2 + p3) * u ** 3))
    return np.array(out)


def rod(m, pts, r, mat="frame", n=12, sides=8, caps=(True, True), tags=None):
    """A round bar along a smooth curve through `pts`."""
    C = curve(pts, n)
    rings = []
    for i, p in enumerate(C):
        t = unit(C[min(i + 1, n - 1)] - C[max(i - 1, 0)])
        a = unit(np.cross(t, (0, 0, 1)) if abs(t[2]) < 0.9 else np.cross(t, (1, 0, 0)))
        b = np.cross(t, a)
        rr = r(i / (n - 1)) if callable(r) else r
        rings.append(sring(p, a, b, rr, rr, 2.0, 2.0, sides))
    loft(m, rings, mat, caps=caps, tags=tags)


def spine(m, y0, y1, r, z=0.0, step=0.06, mat="frame"):
    """A stack of vertebrae from y0 to y1."""
    for y in np.arange(y0, y1 - 1e-6, step):
        lathe(m, (0, y, z), (0, 1, 0), [(0, r * 0.75), (step * 0.15, r), (step * 0.7, r), (step * 0.85, r * 0.75)], mat, 10)


def claw(m, root, tip, w, normal, mat="frame"):
    spike(m, root, tip, w, w * 0.5, normal, mat, bevel=0.0, back=0.5)


PELVIS = [(0.02, 0.09, 0.13, 0.12), (0.06, 0.2, 0.17, 0.15), (0.12, 0.19, 0.15, 0.14), (0.18, 0.13, 0.12, 0.11)]


def pelvis():
    m = Mesh()
    e1, e2 = (2.4, 2.2), (2.6, 2.4)
    taper(m, "y", -0.06, 0.12, (-0.08, 0.08, -0.1, 0.1), (-0.19, 0.19, -0.15, 0.15), "frame", bevel=0.02, tags=tg())
    for s in (-1, 1):
        lathe(m, (s * 0.17, 0, 0), (s, 0, 0), [(0, 0.1), (0.05, 0.1), (0.05, 0.12), (0.1, 0.12), (0.1, 0.08), (0.16, 0.08)],
              "frame", 14, cap_tags={"boltcircle": (0.05, 6)})
        bm.piston(m, (s * 0.12, 0.16, 0.08), (s * 0.3, -0.06, 0.06), 0.022, 0.014, sides=8)
    spine(m, 0.1, WAIST + 0.02, 0.1, z=0.02)
    loft(m, shell_y(PELVIS, e1=e1, e2=e2, n=20), "paint2", tags={"cuts": [((0, 0.02, 0), (0, 1, 0))]})
    ring_band(m, 0.1, 0.14, spec_at(PELVIS), 0.012, "gold", n=20, e=e2)
    # The plate down the front between the legs, engraved, edged in bronze.
    panel(m, (0, 0.0, -0.17), (0, -0.2, -1), [(-0.11, 0.1), (0.11, 0.1), (0.07, -0.04), (0, -0.09), (-0.07, -0.04)],
          0.035, "paint", trim=0.018, tags={"engrave": True})
    for y in (0.06, 0.0):
        light(m, (-0.07, y, -0.225), (0.07, y, -0.225), 0.018, (0, -0.2, -1), "paint2")
    # The small hinges the front and back plates hang from.
    for z, zb in ((TABARD[2], -0.15), (CAPE[2], 0.14)):
        cylinder(m, (-0.16, TABARD[1], z), (0.16, TABARD[1], z), 0.026, "frame", 10)
        for s in (-1, 1):
            beam(m, (s * 0.1, 0.12, zb), (s * 0.12, TABARD[1], z), 0.04, 0.035, "frame", up=(0, 0, 1))
    for s in (-1, 1):
        cables(m, (s * 0.08, 0.1, 0.13), (s * 0.26, -0.12, 0.1), (s, -0.3, 0.5), n=2, r=0.016, spread=0.035, bulge=0.05)
    return m, {"hipR": [HIP_HALF, 0, 0], "hipL": [-HIP_HALF, 0, 0], "waist": [0, WAIST, 0], "tabard": list(TABARD),
               "cape": list(CAPE)}


# The chest over the ring, out to the shoulders, and the head.
YOKE = [(1.1, 0.38, 0.17, 0.17, 0.0), (1.15, 0.54, 0.22, 0.19, 0.0), (1.2, 0.6, 0.23, 0.2, 0.0),
        (1.25, 0.5, 0.2, 0.18, 0.0), (1.29, 0.3, 0.15, 0.15, 0.0), (1.33, 0.16, 0.1, 0.1, 0.0)]
YOKE_E1, YOKE_E2 = (2.6, 2.2), (2.8, 2.6)
HEAD = [(1.29, 0.04, 0.056, 0.03, -0.27), (1.355, 0.08, 0.2, 0.08, -0.15), (1.44, 0.105, 0.27, 0.11, -0.13),
        (1.54, 0.115, 0.28, 0.12, -0.12), (1.62, 0.11, 0.25, 0.12, -0.1), (1.7, 0.08, 0.15, 0.09, -0.07)]
HEAD_E1, HEAD_E2 = (2.4, 1.5), (2.4, 2.4)
# The kabuto's bowl: its middle, radii (up, front-back, across), and the lowest it reaches (from its pole).
BOWL_C = (0.0, 1.62, -0.08)
BOWL_R = (0.2, 0.27, 0.24)
BOWL_T = 1.62
# The base shikoro: (top y, radius at the top, drop, flare) of each lame.
SHIKORO = [(1.61, 0.25, 0.09, 0.05), (1.555, 0.28, 0.09, 0.05), (1.5, 0.31, 0.09, 0.05), (1.445, 0.34, 0.09, 0.05)]
# The ring through the chest, as turned about its axis (t back along +Z from the core, radius): a thick torus.
RING = [(-0.15, RING_IN), (-0.165, 0.33), (-0.145, 0.37), (-0.1, 0.4), (-0.03, 0.415), (0.05, 0.415), (0.11, 0.395),
        (0.14, 0.35), (0.14, RING_IN), (-0.15, RING_IN)]
RING_OUT = 0.415


def ring_face(r):
    """Where the front of the ring is, at radius r: t along its axis."""
    rs = [p[1] for p in RING[1:5]]
    ts = [p[0] for p in RING[1:5]]
    return float(np.interp(r, rs, ts))


def bowl(m, c, R, tmax, mat="paint", ribs=16, rib_mat="paint2", thick=0.028, spike_h=0.08, rim=True, rim_mat="gold"):
    """The kabuto's bowl: a dome fluted by raised ribs from its crown, a band round its rim, a spike on its crown."""
    c = np.asarray(c, dtype=np.float64)
    axes = ((0, 1, 0), (0, 0, 1), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0.0, tmax, 6), np.linspace(-np.pi, np.pi, 25), indexing="ij")
    plate(m, ellipsoid(c, axes, R, T, P), thick, mat, c, tags={"bolts": False, "engrave": True})
    for k in range(ribs):
        ph = -np.pi + (k + 0.5) * 2 * np.pi / ribs
        ts = np.linspace(0.2, tmax - 0.08, 4)
        pts = ellipsoid(c, axes, tuple(r + 0.004 for r in R), ts, np.full(4, ph))
        for a, b in zip(pts[:-1], pts[1:]):
            beam(m, a, b, 0.022, 0.018, rib_mat, up=unit(a - c), bevel=0.0)
    if rim:
        T, P = np.meshgrid(np.linspace(tmax - 0.12, tmax, 2), np.linspace(-np.pi, np.pi, 25), indexing="ij")
        plate(m, ellipsoid(c, axes, tuple(r + 0.012 for r in R), T, P), thick * 0.8, rim_mat, c)
    top = c + np.array([0, R[0], 0])
    lathe(m, tuple(top - np.array([0, 0.02, 0])), (0, 1, 0), [(0, 0.05), (0.03, 0.045), (0.03, 0.03), (0.03 + spike_h, 0.0)],
          "gold", 10)


def shikoro(m, c, lames, front_gap=1.0, mat="paint", gold_edge=False, thick=0.02, edge_mat="gold"):
    """The neck guard: lames turned round the back and sides of the bowl, each flaring out below the one above; open
    in front by `front_gap` radians either side. `lames`: (top y, radius at the top, drop, flare)."""
    c = np.asarray(c, dtype=np.float64)
    a = math.pi - front_gap
    for y, r, drop, flare in lames:
        G = revolve((c[0], y, c[2]), (0, -1, 0), (0, 0, 1), [(0.0, r), (drop * 0.5, r + flare * 0.55), (drop, r + flare)],
                    -a, a, 15)
        plate(m, G, thick, mat, (c[0], y + 0.3, c[2]), tags={"engrave": True, "bolts": False})
        if gold_edge:
            G = revolve((c[0], y, c[2]), (0, -1, 0), (0, 0, 1), [(drop - 0.02, r + flare * 0.98 + 0.006), (drop, r + flare + 0.006)],
                        -a - 0.02, a + 0.02, 15)
            plate(m, G, thick * 0.8, edge_mat, (c[0], y + 0.3, c[2]))


def fukigaeshi(m, at, s, w, h, mat="paint", trim=0.02, tilt=0.6):
    """A turned-back flap at the front edge of the shikoro, facing forward and out."""
    out = unit((s * 1.0, 0.12, -tilt))
    panel(m, at, out, [(-w / 2, h / 2), (w / 2, h / 2 + 0.02 * s), (w / 2, -h / 2), (-w / 2, -h / 2 + 0.01)], 0.024, mat,
          trim=trim, tags={"engrave": True})


def torso():
    m = Mesh()
    core = np.array(CORE)
    # The spine and the abdomen: stacked vertebrae, segmented plates over the front, the bearing it turns on.
    lathe(m, (0, -0.02, 0.02), (0, 1, 0), [(0, 0.11), (0.04, 0.11), (0.04, 0.08)], "frame", 14)
    spine(m, 0.0, 0.4, 0.085, z=0.02)
    for i, y in enumerate((0.03, 0.12, 0.21, 0.3)):
        r = 0.105 + 0.012 * i
        G = revolve((0, y, 0.02), (0, 1, 0), (0, 0, -1), [(0, r), (0.04, r + 0.012), (0.075, r)], -1.05, 1.05, 7)
        plate(m, G, 0.018, "paint", (0, y + 0.04, 0.02), tags={"bolts": False})
    # The ring: its body, a bronze bezel on its face, dark ribs across that face, a band of light round its inner
    # rim and coils across the band.
    mats = ["gold", "paint", "paint", "paint", "paint", "paint2", "paint2", "frame", "frame"]
    lathe(m, tuple(core), (0, 0, 1), RING, mats, 32, caps=False, tags={"cuts": [(tuple(core), (1, 0, 0))]})
    lathe(m, tuple(core), (0, 0, 1), [(0.09, RING_IN - 0.004), (-0.11, RING_IN - 0.004)], "glow", 32, caps=False)
    for k in range(12):
        a = (k + 0.5) * 2 * math.pi / 12
        d = np.array([math.cos(a), math.sin(a), 0.0])
        beam(m, core + d * (RING_IN - 0.01) + np.array([0, 0, -0.14]), core + d * (RING_IN - 0.01) + np.array([0, 0, 0.13]),
             0.03, 0.026, "frame", up=d, bevel=0.0)
    for k in range(16):
        a = k * 2 * math.pi / 16 + math.pi / 16
        d = np.array([math.cos(a), math.sin(a), 0.0])
        p0 = core + d * 0.335 + np.array([0, 0, ring_face(0.335) - 0.01])
        p1 = core + d * 0.405 + np.array([0, 0, ring_face(0.405) - 0.01])
        beam(m, p0, p1, 0.028, 0.026, "frame", up=unit(p0 - p1 + np.array([0, 0, -0.4])), bevel=0.0)
    for s in (-1, 1):
        for a in (0.35, -0.35):
            d = np.array([s * math.cos(a), math.sin(a), 0.0])
            p = core + d * 0.37 + np.array([0, 0, ring_face(0.37) - 0.016])
            light(m, p - np.array([0, 0.035, 0]) * np.sign(a), p + np.array([0, 0.035, 0]) * np.sign(a), 0.026, (s * 0.3, 0, -1))
    # The chest over the ring out to the shoulders, engraved plates on it.
    loft(m, shell_y(YOKE, e1=YOKE_E1, e2=YOKE_E2, n=26), "paint2", tags={"cuts": [((0, 1.26, 0), (0, 1, 0.2))]})
    # The pecs: rounded plates laid over the chest from the ring out under the sode, layered, edged in bronze.
    yat, ynorm = surface(YOKE, YOKE_E1, YOKE_E2)
    yf = on_surface(yat, ynorm)
    for s in (-1, 1):
        o = [(s * x, y) for x, y in ((0.08, 1.28), (0.36, 1.26), (0.52, 1.2), (0.48, 1.13), (0.3, 1.11), (0.12, 1.16))]
        gsheet(m, yf, o if s > 0 else o[::-1], 0.012, 0.03, "paint", trim=0.016, nu=6, nv=4, tags={"engrave": True})
        o = [(s * x, y) for x, y in ((0.28, 1.22), (0.46, 1.2), (0.48, 1.15), (0.3, 1.15))]
        gsheet(m, yf, o if s > 0 else o[::-1], 0.04, 0.024, "paint", trim=0.012, nu=4, nv=2, tags={"engrave": True})
    # The chest round the ring: a broad disc of plate it sits in, ridged with ribs, tapering below in a V to the waist;
    # struts and thin ribs over it, cables down its sides.
    chest = [(-0.1, 0.39), (-0.115, 0.405), (-0.095, 0.42), (-0.04, 0.43), (0.04, 0.43), (0.1, 0.42), (0.125, 0.405),
             (0.125, 0.39), (-0.1, 0.39)]
    lathe(m, tuple(core), (0, 0, 1), chest, ["paint", "paint", "paint", "paint2", "paint2", "paint2", "frame", "frame"], 32,
          caps=False, tags={"engrave": True, "cuts": [(tuple(core), (0, 1, 0))]})
    vee = [(0.0, 0.12, 0.11, 0.1, 0.02), (0.1, 0.13, 0.12, 0.11, 0.01), (0.22, 0.16, 0.12, 0.12, 0.0),
           (0.32, 0.2, 0.12, 0.12, 0.0), (0.42, 0.27, 0.11, 0.12, 0.0)]
    loft(m, [sring((0, y, z), (1, 0, 0), (0, 0, -1), w, (f, b), (2.6, 2.2), (2.6, 2.4), 18) for y, w, f, b, z in vee], "paint",
         tags={"engrave": True})
    for s in (-1, 1):
        for r, a0, a1 in ((0.412, -1.2, 1.2),):
            pts = [core + np.array([s * r * math.cos(a), r * math.sin(a), ring_face(min(r, 0.46)) - 0.0]) for a in np.linspace(a0, a1, 6)]
            for p in pts:
                p[2] = core[2] + float(np.interp(r, [0.39, 0.405, 0.42, 0.43], [-0.1, -0.115, -0.095, -0.04])) - 0.012
            rod(m, pts, 0.016, "frame", n=10, sides=6)
        for k, y in enumerate((0.04, 0.11, 0.18, 0.25)):
            w = float(np.interp(y, [v[0] for v in vee], [v[1] for v in vee]))
            light(m, (s * 0.03, y, -0.14), (s * w * 0.95, y + 0.06, -0.12), 0.02, (s * 0.2, -0.2, -1), "frame")
        # Cables down the outside, from under the shoulder round the chest to the waist.
        for k in range(3):
            o = 0.028 * k
            rod(m, [(s * (0.34 + o), 1.14, 0.05 - 0.05 * k), (s * (0.42 + o * 0.3), 0.92, 0.04 - 0.05 * k), (s * (0.36 + o * 0.3), 0.62, 0.03 - 0.05 * k),
                    (s * (0.22 + o * 0.3), 0.4, 0.02 - 0.04 * k), (s * (0.12 + o * 0.3), 0.1, 0.02 - 0.03 * k)], 0.017, "rubber", n=12, sides=6)
    # The neck: slim and stacked, cables up it to the head.
    spine(m, 1.34, 1.5, 0.055, z=-0.06, step=0.045)
    for s in (-1, 1):
        rod(m, [(s * 0.1, 1.33, -0.08), (s * 0.08, 1.4, -0.12), (s * 0.06, 1.46, -0.18)], 0.014, "rubber", n=5, sides=6)
        rod(m, [(s * 0.09, 1.33, 0.02), (s * 0.07, 1.42, 0.0), (s * 0.05, 1.5, -0.02)], 0.014, "rubber", n=5, sides=6)
    # The head: a narrow skull of a face, slats down it either side of a ridge, two blue eye slits.
    loft(m, shell_y(HEAD, e1=HEAD_E1, e2=HEAD_E2, n=20), "frame")
    hat, hnorm = surface(HEAD, HEAD_E1, HEAD_E2)
    for x in (-0.06, -0.03, 0.03, 0.06):
        pts = [hat(x, y) + hnorm(x, y) * 0.006 for y in (1.36, 1.43, 1.5)]
        for a, b in zip(pts[:-1], pts[1:]):
            light(m, a, b, 0.012, hnorm(x, 1.43), "paint")
    pts = [hat(0, y) + hnorm(0, y) * 0.01 for y in (1.33, 1.43, 1.53, 1.6)]
    for a, b in zip(pts[:-1], pts[1:]):
        beam(m, a, b, 0.02, 0.025, "paint", up=hnorm(0, 1.45), bevel=0.0)
    for s in (-1, 1):
        a, na = hat(s * 0.03, 1.545), hnorm(s * 0.03, 1.545)
        b, nb = hat(s * 0.1, 1.567), hnorm(s * 0.1, 1.567)
        light(m, a + na * 0.01, b + nb * 0.01, 0.02, (na + nb) / 2, "visor")
        # Cheek plates either side of the face.
        p, n = hat(s * 0.1, 1.45), hnorm(s * 0.1, 1.45)
        panel(m, p + n * 0.01, n, [(-0.03, 0.07), (0.03, 0.07), (0.025, -0.06), (-0.02, -0.08)], 0.016, "paint")
    # The kabuto: a fluted bowl, a brim over the eyes, four lames of flared shikoro, a fukigaeshi each side, the horns'
    # holder.
    bowl(m, BOWL_C, BOWL_R, BOWL_T)
    c = np.array(BOWL_C)
    G = revolve((c[0], 1.615, c[2]), (0, 1, 0), (0, 0, -1), [(0.0, 0.25), (-0.014, 0.33)], -1.05, 1.05, 13)
    plate(m, G, 0.018, "paint", (0, 2.0, c[2]))
    G = revolve((c[0], 1.615, c[2]), (0, 1, 0), (0, 0, -1), [(-0.01, 0.32), (-0.016, 0.34)], -1.07, 1.07, 13)
    plate(m, G, 0.015, "gold", (0, 2.0, c[2]))
    shikoro(m, c, SHIKORO, front_gap=0.95, gold_edge=True)
    for s in (-1, 1):
        fukigaeshi(m, (s * 0.31, 1.575, -0.24), s, 0.1, 0.11)
    panel(m, (0, 1.72, -0.3), (0, 0.4, -1), [(-0.05, 0.03), (0.05, 0.03), (0.04, -0.04), (0, -0.06), (-0.04, -0.04)], 0.03,
          "gold")
    # The shoulder sockets.
    for s in (-1, 1):
        lathe(m, (s * 0.6, SHOULDER[1], SHOULDER[2]), (s, 0, 0), [(0, 0.15), (0.1, 0.14), (0.2, 0.1)], "frame", 12,
              cap_tags={"boltcircle": (0.04, 5)})
    # Behind: a spine above the ring (the ring left clear through) and a socket for a banner.
    spine(m, 1.1, 1.36, 0.06, z=0.2, step=0.065)
    loft(m, [sring((0, y, z), (1, 0, 0), (0, 0, 1), w, (b, f), (2.6, 2.2), (2.6, 2.2), 14)
             for y, w, f, b, z in ((1.12, 0.18, 0.06, 0.05, 0.17), (1.24, 0.24, 0.07, 0.06, 0.18), (1.36, 0.15, 0.06, 0.05, 0.15))],
         "paint", tags={"cuts": [((0, 1.25, 0), (0, 1, 0))]})
    lathe(m, (0, 1.16, 0.26), (0, 1, 0), [(0, 0.035), (0.14, 0.035)], "frame", 8)
    return m, {"shoulderR": list(SHOULDER), "shoulderL": [-SHOULDER[0], SHOULDER[1], SHOULDER[2]], "eye": list(EYE),
               "core": list(CORE)}


def upper_arm(s):
    m = Mesh()
    ball(m, (0, 0, 0), (1, 0, 0), 0.085, "frame", steps=6, sides=14)
    for x in (-0.035, 0.035):
        cylinder(m, (x, -0.06, 0), (x, -UPPER + 0.06, 0), 0.026, "frame", 8)
    for y in (-0.3, -0.6):
        box(m, -0.07, 0.07, y - 0.03, y + 0.03, -0.055, 0.055, "paint2", bevel=0.01, tags=tg())
    shell = [(-0.1, 0.085, 0.1, 0.1), (-0.3, 0.11, 0.11, 0.11), (-0.55, 0.115, 0.1, 0.1), (-0.78, 0.1, 0.09, 0.09)]
    loft(m, shell_y(shell, e1=(2.3, 2.3), e2=(2.3, 2.3), n=14), "paint")
    bm.piston(m, (0, -0.14, 0.085), (0, -0.8, 0.07), 0.022, 0.013, sides=8)
    cables(m, (s * 0.06, -0.1, -0.05), (s * 0.05, -0.84, -0.04), (s, 0, -0.3), n=2, r=0.014, spread=0.03, bulge=0.04)
    for x in (-0.09, 0.055):
        lathe(m, (x, -UPPER, 0), (1, 0, 0), [(0, 0.075), (0.035, 0.075)], "frame", 12, cap_tags={"boltcircle": (0.04, 6)})
    return m, {"elbow": [0, -UPPER, 0]}


def finger(m, s, z, y, r, start, end, w, n=4):
    """A finger round the handle at (0, y) along Z: from angle `start` to `end` (radians, from +X for the right hand,
    round the outside and under), a claw at its tip pointing on round."""
    angs = np.linspace(start, end, n)
    pts = [np.array([s * r * math.cos(a), y + r * math.sin(a), z]) for a in angs]
    for k, (p, q) in enumerate(zip(pts[:-1], pts[1:])):
        beam(m, p, q, w, w * 0.95, "frame", up=(s, 0, 0), bevel=0.0)
        lathe(m, tuple(p - np.array([0, 0, w * 0.55])), (0, 0, 1), [(0, w * 0.55), (w * 1.1, w * 0.55)], "paint2", 6)
    a = end
    t = np.array([-s * math.sin(a), math.cos(a), 0.0]) * (-1)
    tip = pts[-1] + unit(t + np.array([-s * math.cos(a), -math.sin(a), 0]) * 0.35) * 0.06
    claw(m, pts[-1], tip, w * 0.9, (0, 0, 1), "gold")


def fist(m, s):
    """A clawed hand closed round a handle along Z through (0, -GRIP, 0), the blade toward -Z: a dark palm, four
    long jointed fingers wrapped from the back of the hand (+X for the right hand, -X for the left, its mirror) round
    under the handle (the knuckles along -Y) to the palm, bronze claws at their tips, an engraved guard over the back
    of the hand, a clawed thumb over the top on the blade's side (-Z), the little finger toward the pommel (+Z). Deep,
    so the handle still reads as held with the wrist tipping it."""
    y = -GRIP
    box(m, *ba.span(-s * 0.09, -s * 0.035), y - 0.05, y + 0.1, -0.1, 0.1, "frame", bevel=0.015, tags=tg())
    box(m, *ba.span(-s * 0.09, s * 0.06), y + 0.05, y + 0.11, -0.1, 0.1, "frame", bevel=0.015, tags=tg())
    for k in range(4):
        z = -0.084 + 0.056 * k
        finger(m, s, z, y, 0.088, 1.25, -2.75, 0.05, n=6)
    panel(m, (s * 0.09, y + 0.04, 0), (s, 0.2, 0), [(-0.1, 0.06), (0.1, 0.06), (0.11, -0.03), (0, -0.06), (-0.11, -0.03)],
          0.025, "paint", trim=0.012, tags={"engrave": True})
    beam(m, (-s * 0.06, y + 0.08, -0.1), (-s * 0.0, y + 0.07, -0.15), 0.04, 0.04, "frame", bevel=0.0)
    claw(m, (-s * 0.0, y + 0.07, -0.15), (s * 0.03, y + 0.03, -0.19), 0.035, (0, 1, 0), "gold")


def forearm(s):
    m = Mesh()
    lathe(m, (-0.06, 0, 0), (1, 0, 0), [(0, 0.07), (0.12, 0.07)], "frame", 12)
    c = np.array([0.0, -0.01, 0.035])
    axes = ((0, 0.15, 1), (0, 1, 0), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0, 1.2, 4), np.linspace(-np.pi, np.pi, 11), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.1, 0.11, 0.1), T, P), 0.02, "paint", c)
    # Twin rods, a ram, cables; a vambrace down the outside and a plate down the front, engraved.
    for z in (-0.03, 0.03):
        cylinder(m, (0, -0.05, z), (0, -GRIP + 0.13, z), 0.024, "frame", 8)
    bm.piston(m, (-s * 0.04, -0.1, 0.06), (-s * 0.03, -0.6, 0.05), 0.02, 0.012, sides=8)
    G = revolve((0, -0.08, 0), (0, -1, 0), (s, 0, 0), [(0, 0.1), (0.25, 0.12), (0.5, 0.115), (0.62, 0.095)], -1.9, 1.9, 11)
    plate(m, G, 0.02, "paint", (0, -0.3, 0), tags={"engrave": True, "bolts": False})
    G = revolve((0, -0.08, 0), (0, -1, 0), (s, 0, 0), [(0.58, 0.1), (0.62, 0.1)], -1.92, 1.92, 11)
    plate(m, G, 0.016, "gold", (0, -0.3, 0))
    cables(m, (-s * 0.06, -0.08, -0.04), (-s * 0.05, -0.62, -0.03), (-s, 0, -0.2), n=2, r=0.012, spread=0.026, bulge=0.035)
    cylinder(m, (0, -0.62, 0), (0, -GRIP + 0.09, 0), 0.05, "frame", 10)
    # Gauntlet bands down the wrist.
    for i, y in enumerate((-0.66, -0.71)):
        G = revolve((0, y, 0), (0, -1, 0), (s, 0, 0), [(0, 0.1 - 0.008 * i), (0.06, 0.1 - 0.008 * i)], -2.2, 2.2, 11)
        plate(m, G, 0.018, "paint", (0, y + 0.3, 0), tags={"bolts": False, "engrave": True})
    fist(m, s)
    return m, {"grip": [0, -GRIP, 0]}


THIGH_SHELL = [(-0.06, 0.145, 0.14, 0.12), (-0.24, 0.165, 0.155, 0.13), (-0.5, 0.16, 0.15, 0.12), (-0.74, 0.14, 0.135, 0.11),
               (-0.9, 0.11, 0.115, 0.095)]
THIGH_E1, THIGH_E2 = (2.2, 2.2), (2.4, 2.4)


def thigh():
    m = Mesh()
    lathe(m, (-0.1, 0, 0), (1, 0, 0), [(0, 0.1), (0.01, 0.11), (0.19, 0.11), (0.2, 0.1)], "frame", 14,
          cap_tags={"boltcircle": (0.07, 6)})
    for x in (-0.04, 0.04):
        cylinder(m, (x, -0.06, 0.01), (x, -THIGH + 0.06, 0.01), 0.032, "frame", 8)
    for y in (-0.35, -0.65):
        box(m, -0.09, 0.09, y - 0.03, y + 0.03, -0.07, 0.08, "paint2", bevel=0.01, tags=tg())
    at, normal = surface(THIGH_SHELL, THIGH_E1, THIGH_E2)
    f = on_surface(at, normal)
    # The front of the thigh: a long engraved plate, two lames over it; rams down the sides; cables behind.
    loft(m, shell_y(THIGH_SHELL, e1=THIGH_E1, e2=THIGH_E2, n=14), "paint2", tags={"cuts": [((0, -0.5, 0), (1, 0, 0))]})
    gsheet(m, f, [(-0.135, -0.1), (0.135, -0.1), (0.12, -0.8), (0.0, -0.92), (-0.12, -0.8)], 0.01, 0.026, "paint", trim=0.016,
           nu=4, nv=7, tags={"engrave": True})
    for y0 in (-0.1, -0.27, -0.44, -0.61):
        gsheet(m, f, [(-0.145, y0), (0.145, y0), (0.14, y0 - 0.15), (-0.14, y0 - 0.15)], 0.04, 0.022, "paint", trim=0.012, nu=4, nv=2,
               tags={"engrave": True})
    for sd in (-1, 1):
        bm.piston(m, (sd * 0.15, -0.1, 0.05), (sd * 0.12, -0.86, 0.03), 0.024, 0.014, sides=8)
        lathe(m, (sd * 0.07, -THIGH, 0), (sd, 0, 0), [(0, 0.085), (0.05, 0.085)], "frame", 12, cap_tags={"boltcircle": (0.05, 6)})
        beam(m, (sd * 0.095, -0.86, 0), (sd * 0.095, -THIGH, 0), 0.045, 0.11, "frame", up=(0, 0, -1), bevel=0.0)
    cables(m, (0, -0.08, 0.1), (0, -0.92, 0.08), (0, 0, 1), n=3, r=0.016, spread=0.034, bulge=0.05, axis=(1, 0, 0))
    return m, {"knee": [0, -THIGH, 0]}


SHIN_SHELL = [(-0.12, 0.1, 0.12, 0.11), (-0.3, 0.115, 0.13, 0.12), (-0.55, 0.115, 0.13, 0.11), (-0.82, 0.12, 0.125, 0.1),
              (-0.98, 0.12, 0.12, 0.09)]
SHIN_E1, SHIN_E2 = (1.8, 2.2), (2.4, 2.4)


def shin():
    m = Mesh()
    lathe(m, (-0.07, 0, 0), (1, 0, 0), [(0, 0.08), (0.14, 0.08)], "frame", 12)
    for z in (-0.02, 0.06):
        cylinder(m, (0, -0.05, z), (0, -SHIN + 0.06, z), 0.03, "frame", 8)
    bm.piston(m, (0, -0.1, 0.12), (0, -0.9, 0.08), 0.026, 0.015, sides=8)
    at, normal = surface(SHIN_SHELL, SHIN_E1, SHIN_E2)
    f = on_surface(at, normal)
    # The knee cop: big and pointed, domed over the front of the knee, edged in bronze and engraved.
    c = np.array([0.0, 0.0, -0.1])
    axes = ((0, 0.1, -1), (0, 1, 0), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0, 1.35, 6), np.linspace(-np.pi, np.pi, 15), indexing="ij")
    G = ellipsoid(c, axes, (0.17, 0.3, 0.2), T, P)
    G[..., 1] = c[1] + (G[..., 1] - c[1]) * (1 + 0.45 * np.clip(-np.cos(P), 0, 1) ** 2)
    plate(m, G, 0.028, "paint", c, tags={"engrave": True})
    T2, P2 = np.meshgrid(np.linspace(1.2, 1.42, 2), np.linspace(-np.pi, np.pi, 15), indexing="ij")
    G2 = ellipsoid(c, axes, (0.166, 0.296, 0.196), T2, P2)
    G2[..., 1] = c[1] + (G2[..., 1] - c[1]) * (1 + 0.45 * np.clip(-np.cos(P2), 0, 1) ** 2)
    plate(m, G2, 0.022, "gold", c)
    # The greave: a long plate down the front over the rods, edged in bronze, a ridge down its middle; a calf plate.
    loft(m, shell_y(SHIN_SHELL[1:], e1=SHIN_E1, e2=SHIN_E2, n=14), "paint2", tags={"cuts": [((0, -0.6, 0), (1, 0, 0))]})
    gsheet(m, f, [(-0.1, -0.36), (0.1, -0.36), (0.12, -0.96), (0.0, -1.03), (-0.12, -0.96)], 0.012, 0.026, "paint", trim=0.016,
           nu=4, nv=6, tags={"engrave": True})
    pts = [at(0, y) + normal(0, y) * 0.03 for y in (-0.38, -0.66, -0.92)]
    for a, b in zip(pts[:-1], pts[1:]):
        beam(m, a, b, 0.02, 0.018, "paint2", up=normal(0, -0.6), bevel=0.0)
    bat, bnorm = back_surface(SHIN_SHELL, SHIN_E1, SHIN_E2)
    sheet(m, on_surface(bat, bnorm), [(-0.09, -0.2), (0.09, -0.2), (0.07, -0.62), (-0.07, -0.62)], 0.0, 0.024, "paint2", nu=3, nv=4)
    cables(m, (0.07, -0.12, 0.08), (0.05, -0.9, 0.06), (1, 0, 0.5), n=2, r=0.013, spread=0.03, bulge=0.03, axis=(0, 0, 1))
    lathe(m, (-0.065, -SHIN, 0), (1, 0, 0), [(0, 0.07), (0.13, 0.07)], "frame", 12, cap_tags={"boltcircle": (0.04, 6)})
    for sd in (-1, 1):
        panel(m, (sd * 0.125, -0.93, -0.01), (sd, -0.1, -0.2), [(-0.08, 0.06), (0.08, 0.05), (0.1, -0.08), (-0.07, -0.09)], 0.022,
              "paint", trim=0.012)
    return m, {"ankle": [0, -SHIN, 0]}


def foot():
    m = Mesh()
    for s in (-1, 1):
        box(m, *ba.span(s * 0.065, s * 0.12), -0.13, 0.0, -0.065, 0.065, "frame", bevel=0.012, tags=tg())
    cylinder(m, (-0.125, 0, 0), (0.125, 0, 0), 0.045, "chrome", 10)
    # A big sabaton: a long body in lames from the heel to a long wedge toe, stacked plates over it, three clawed toes
    # at its point, a spur behind.
    spec = [(0.22, 0.11, -0.1, 0.12, 0.1), (0.1, 0.17, -0.07, 0.19, 0.12), (-0.08, 0.19, -0.07, 0.17, 0.13),
            (-0.28, 0.185, -0.1, 0.12, 0.1), (-0.44, 0.16, -0.14, 0.07, 0.07), (-0.56, 0.12, -0.17, 0.04, 0.04)]
    loft(m, [sring((0, yc, z), (1, 0, 0), (0, 1, 0), w, (top, bot), (3.0, 2.2), (3.2, 3.2), 16) for z, w, yc, top, bot in spec],
         "paint", tags={"cuts": [((0, 0, -0.3), (0, 0.4, 1)), ((0, 0, 0.04), (0, -0.3, 1))], "engrave": True})
    for i, (z0, w, yt) in enumerate(((0.08, 0.2, 0.14), (-0.06, 0.21, 0.11), (-0.2, 0.2, 0.05), (-0.33, 0.18, -0.01),
                                     (-0.44, 0.15, -0.07))):
        r = w * 0.55
        c = np.array([0, yt - r + 0.035, z0])
        G = revolve(c, (0, -0.15, -1), (0, 1, 0), [(0, r), (0.15, r * 0.95)], -1.5, 1.5, 9)
        plate(m, G, 0.022, "paint", c + np.array([0, -0.3, 0]), tags={"bolts": False, "engrave": True})
        G = revolve(c, (0, -0.15, -1), (0, 1, 0), [(0.12, r * 0.95 + 0.01), (0.15, r * 0.95 + 0.01)], -1.52, 1.52, 9)
        plate(m, G, 0.016, "gold", c + np.array([0, -0.3, 0]))
    for x in (-0.075, 0.0, 0.075):
        claw(m, (x, -0.18, -0.55), (x * 1.1, -0.215, -0.63), 0.045, (1, 0, 0), "gold")
    claw(m, (0, -0.16, 0.22), (0, -0.2, 0.3), 0.05, (1, 0, 0), "frame")
    M = bs.frame((0, -ANKLE + 0.015, 0), (1, 0, 0), (0, 0, -1))
    fin(m, [(-0.14, -0.24), (0.14, -0.24), (0.18, -0.05), (0.19, 0.25), (0.15, 0.45), (0.0, 0.58), (-0.15, 0.45), (-0.19, 0.25),
            (-0.18, -0.05)], M, 0.03, "rubber", bevel=0.008)
    return m, {"sole": [0, -ANKLE, 0]}


# The blade: where it starts (out of the habaki), where the point begins.
BLADE_ROOT = -0.4
KISSAKI = -2.3
SORI = 0.035


def sori(z):
    """How far the blade's line dips below the grip's axis at z (a little curve, the edge on the outside of it)."""
    t = np.clip((np.asarray(z, dtype=np.float64) - BLADE_ROOT) / (TIP - BLADE_ROOT), 0, 1)
    return -SORI * np.sin(np.pi * t)


def blade_ring(z, back, ridge, edge, half):
    """A section of the blade: its back (+Y), the ridge lines either side, its edge (-Y); `half` the half thickness at
    the ridge."""
    y0 = float(sori(z))
    return np.array([[0.0, y0 + back, z], [half * 0.55, y0 + back - 0.01, z], [half, y0 + ridge, z],
                     [0.0, y0 + edge, z], [-half, y0 + ridge, z], [-half * 0.55, y0 + back - 0.01, z]])


def katana():
    m = Mesh()
    # The handle: a wrapped oval from the fuchi to the kashira, the pommel cap bronze, small menuki under the wrap.
    rings = [sring((0, 0, z), (1, 0, 0), (0, 1, 0), HANDLE_R * k, HANDLE_R * 1.2 * k, 2.0, 2.0, 12)
             for z, k in ((-0.29, 1.0), (0.0, 0.94), (0.3, 0.92), (0.46, 0.98))]
    loft(m, rings, "tsuka", tags={"wrap": 0.075, "bolts": False, "seams": False})
    lathe(m, (0, 0, POMMEL), (0, 0, -1), [(0, 0.0), (0.012, 0.035), (0.025, 0.05), (0.06, 0.054)], "gold", 14, caps=False)
    lathe(m, (0, 0, -0.27), (0, 0, -1), [(0, HANDLE_R * 1.2), (0.035, HANDLE_R * 1.25)], "gold", 14)
    for sy in (-1, 1):
        obox(m, (0, sy * HANDLE_R * 1.12, 0.08), ((0, 0, 1), (0, sy, 0), (1, 0, 0)), (0.05, 0.008, 0.018), "gold", bevel=0.004)
    # The tsuba: a round bronze guard, pierced in a ring of holes (drawn dark), a raised rim; the habaki.
    lathe(m, (0, 0, TSUBA + 0.016), (0, 0, -1), [(0, 0.16), (0.032, 0.16)], "gold", 28, cap_tags={"boltcircle": (0.1, 8)})
    lathe(m, (0, 0, TSUBA + 0.019), (0, 0, -1), [(0, 0.166), (0.038, 0.166)], "gold", 28, caps=False)
    for k in range(8):
        a = (k + 0.5) * 2 * math.pi / 8
        p = np.array([0.105 * math.cos(a), 0.105 * math.sin(a), TSUBA])
        lathe(m, tuple(p + np.array([0, 0, 0.02])), (0, 0, -1), [(0, 0.022), (0.04, 0.022)], "frame", 8)
    for z in (TSUBA + 0.026, TSUBA - 0.022):
        lathe(m, (0, 0, z + 0.004), (0, 0, -1), [(0, 0.06), (0.008, 0.06)], "gold", 14)
    lathe(m, (0, sori(BLADE_ROOT), TSUBA - 0.025), (0, 0, -1), [(0, 0.055), (0.075, 0.048)], "gold", 8)
    # The blade, its edge down: from the habaki to where the point begins, then the point. Cold steel.
    rings = []
    for z in np.linspace(TSUBA - 0.03, KISSAKI, 12):
        t = (z - BLADE_ROOT) / (KISSAKI - BLADE_ROOT)
        rings.append(blade_ring(z, 0.062 - 0.01 * t, 0.0 - 0.006 * t, -0.102 + 0.014 * t, 0.032 - 0.006 * t))
    for z, back, ridge, edge, half in ((-2.36, 0.048, -0.008, -0.072, 0.022), (-2.42, 0.04, -0.006, -0.05, 0.017),
                                       (-2.46, 0.028, -0.002, -0.028, 0.011), (-2.49, 0.014, 0.002, -0.009, 0.006)):
        rings.append(blade_ring(z, back, ridge, edge, half))
    rings.append(np.repeat(np.array([[0.0, 0.0, TIP]]), 6, 0))
    loft(m, rings, "blade", facet=True, tags={"steel": True, "bolts": False, "seams": False})
    return m, {"tip": [0, 0, TIP], "tsuba": [0, 0, TSUBA], "pommel": [0, 0, POMMEL]}


def tabard():
    """A small plate before the hips, hanging from its hinge over the plate down the pelvis."""
    m = Mesh()
    cylinder(m, (-0.14, 0, 0), (0.14, 0, 0), 0.03, "frame", 10)
    lame(m, 0.0, 0.09, -0.02, -0.11, -1, 0.02, 0.05, bulge=0.02, wrap=0.0, edge="gold", engrave=True)
    return m, {"bottom": [0, -FRONT_LEN, 0]}


def cape():
    """Two small plates behind the hips."""
    m = Mesh()
    cylinder(m, (-0.2, 0, 0), (0.2, 0, 0), 0.03, "frame", 10)
    for xc in (-0.1, 0.1):
        lame(m, xc, 0.09, -0.02, -0.14, 1, 0.02, 0.06, bulge=0.02, wrap=0.02, edge="gold", engrave=True)
    return m, {"bottom": [0, -BACK_LEN, 0]}


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 2.3, 171),
    ("torso", torso, 2048, 2.6, 172),
    ("thigh", thigh, 1024, 2.3, 173),
    ("shin", shin, 1024, 1.3, 174),
    ("foot", foot, 1024, 0.22, 175),
    ("upper_arm_r", lambda: upper_arm(1), 1024, 3.8, 176),
    ("upper_arm_l", lambda: upper_arm(-1), 1024, 3.8, 177),
    ("forearm_r", lambda: forearm(1), 1024, 2.9, 178),
    ("forearm_l", lambda: forearm(-1), 1024, 2.9, 179),
    ("katana", katana, 1024, 2.0, 180),
    ("tabard", tabard, 512, 2.5, 181),
    ("cape", cape, 512, 2.5, 182),
]


def model_name(part):
    return "raijin_" + part


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "raijin_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        if os.environ.get("RAIJIN_DRAFT"):
            size = max(size // 4, 512)
        pivot, tris = ba.write(model_name(name), mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": model_name(name), "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, "," if k < len(ordered) - 1 else ""))
    os.makedirs(os.path.dirname(manifest_path), exist_ok=True)
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all" % total)


if __name__ == "__main__":
    main()
