#!/usr/bin/env python3
"""Makes the combat knife every soldier carries for the quick melee: a 7-inch clip-point blade with a blackened (black
oxide) finish and a bright, freshly sharpened edge bevel, a fuller along its upper flat, a swedge ground on the clip, an
oval steel guard, a grip of stacked leather washers with machined grooves, and a steel pommel with a peened tang nut.

Usage: python3 -I Tools/build_knife.py <project root>

Metres. The blade runs along +X, its spine up (+Y) and its edge down (-Y); the knife is symmetric about z = 0. The
game's loader moves every model so that its XZ middle is at the origin and its lowest point at y = 0, so the script ends
by writing Assets/models/combat_knife.json: where the middle of the grip is, the tip, the guard, the pommel and the
middle of the edge, in the loaded model's space.

The atlas (albedo, occlusion/roughness/metalness and a normal map) is painted per texel straight from where each texel
is on the knife: every part is laid out in the atlas by a mapping the script can run backwards (the blade's flats by
x and y, the grip and pommel by length and angle round them, the guard's faces flat), so wear sits on the edges and
high spots, grime in the grooves, and the edge bevel is exactly where the geometry has it. Writes
Assets/models/combat_knife/. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
NAME = "combat_knife"
SIZE = 1024

# MARK: dimensions (metres)

TIP = 0.178              # blade length, guard face to tip
SPINE_Y = 0.0105         # the spine's height over the grip's axis
EDGE_Y = -0.0235         # the edge's, along its straight part
TIP_Y = -0.0015
CLIP0 = 0.110            # where the clip leaves the spine
BELLY0 = 0.100           # where the edge starts to sweep up into the belly
RICASSO = 0.010          # unsharpened stretch in front of the guard
SPINE_HALF = 0.0022      # half the blade's thickness at the spine (4.4 mm)
EDGE_HALF = 0.00042      # half its thickness at the shoulder of the edge bevel
GRIND_V = 0.38           # where the flat grind starts, as a share of the blade's height down from the spine
BEVEL_W = 0.0016         # how tall the sharpened bevel is
FULLER_X = (0.014, 0.116)
FULLER_D = 0.0062        # the fuller's middle, below the spine
FULLER_HW = 0.0027
FULLER_DEPTH = 0.00055

GUARD_X0, GUARD_X1 = -0.0045, 0.0
GUARD_YC, GUARD_AY, GUARD_AZ, GUARD_N = -0.0050, 0.0310, 0.0080, 2.6
GUARD_CH = 0.0006

GRIP_X0, GRIP_X1 = -0.0045, -0.1135
GRIP_N = 2.3
WASHERS = 17
GROOVES = 9
SQUASH = 0.80            # the grip and pommel are this much narrower across than up and down

POMMEL = [(-0.1135, 0.0146), (-0.1137, 0.0155), (-0.1144, 0.0160), (-0.1262, 0.0160), (-0.1286, 0.0156),
          (-0.1306, 0.0146), (-0.1322, 0.0126), (-0.1333, 0.0098), (-0.1339, 0.0068), (-0.1341, 0.0044)]
NUT = [(-0.1341, 0.0044), (-0.1345, 0.0041), (-0.1350, 0.0032), (-0.1353, 0.0018), (-0.1354, 0.0)]

# Where the hand closes: the middle of the grip a hand's width behind the guard.
GRIP_CENTRE = (-0.052, 0.0, 0.0)


def smoothstep(a, b, x):
    t = np.clip((np.asarray(x, dtype=np.float64) - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lin(r, g, b):
    return np.array([(c / 255.0) ** 2.2 for c in (r, g, b)])


# MARK: the blade's shape

def spine_y(x):
    t = np.clip((np.asarray(x) - CLIP0) / (TIP - CLIP0), 0, 1)
    return SPINE_Y + (TIP_Y - SPINE_Y) * t ** 0.85


def edge_y(x):
    t = np.clip((np.asarray(x) - BELLY0) / (TIP - BELLY0), 0, 1)
    return EDGE_Y + (TIP_Y - EDGE_Y) * t ** 2.2


def taper(x):
    return 1 - 0.62 * smoothstep(0.09, TIP, x)


def tip_factor(x):
    return np.clip((TIP - np.asarray(x)) / 0.004, 0, 1) ** 0.5


def bevel_v(x):
    h = np.maximum(spine_y(x) - edge_y(x), 1e-6)
    return np.maximum(1 - BEVEL_W / h, GRIND_V + 0.08)


def fuller_depth(x, d):
    """How deep the fuller is cut at x, d below the spine: a channel with rounded ends, deepest along its middle."""
    a, b = FULLER_X[0] + FULLER_HW, FULLER_X[1] - FULLER_HW
    dx = np.maximum(np.maximum(a - x, x - b), 0)
    r = np.sqrt(dx * dx + (d - FULLER_D) ** 2) / FULLER_HW
    return FULLER_DEPTH * np.clip(1 - r * r, 0, 1)


def half(x, d):
    """Half the blade's thickness at x, d below the spine."""
    x = np.asarray(x, dtype=np.float64)
    h = np.maximum(spine_y(x) - edge_y(x), 1e-6)
    v = d / h
    t0 = SPINE_HALF * taper(x)
    vb = bevel_v(x)
    eh = EDGE_HALF * (0.6 + 0.4 * taper(x))
    flat = t0 - fuller_depth(x, d)
    grind = t0 + (eh - t0) * (v - GRIND_V) / (vb - GRIND_V)
    bevel = eh + (0.00003 - eh) * (v - vb) / np.maximum(1 - vb, 1e-6)
    out = np.where(v < GRIND_V, flat, np.where(v < vb, grind, bevel))
    # The swedge: the clip's top ground down to a narrow false edge.
    sw = smoothstep(CLIP0, CLIP0 + 0.016, x)
    reach = np.maximum(0.0048 * sw, 1e-6)
    swedge = 0.00035 + (t0 - 0.00035) * np.clip(d / reach, 0, 1)
    out = np.where(sw > 0, np.minimum(out, swedge), out)
    # A ricasso with no edge: the bevel only starts in front of it.
    unsharp = 1 - smoothstep(RICASSO - 0.002, RICASSO + 0.002, x)
    out = np.maximum(out, unsharp * np.minimum(t0, 0.0011))
    return out * tip_factor(x)


# MARK: mesh

class Mesh:
    def __init__(self):
        self.p, self.n, self.uv, self.idx = [], [], [], []
        self.count = 0

    def grid(self, P, N, UV, outward=None):
        """A grid of rows x cols points, triangulated, each triangle wound to face the way its normals do."""
        rows, cols = P.shape[:2]
        base = self.count
        self.p.append(P.reshape(-1, 3))
        self.n.append(N.reshape(-1, 3))
        self.uv.append(UV.reshape(-1, 2))
        self.count += rows * cols
        flatP, flatN = P.reshape(-1, 3), N.reshape(-1, 3)
        for r in range(rows - 1):
            for c in range(cols - 1):
                a, b, d, e = r * cols + c, r * cols + c + 1, (r + 1) * cols + c, (r + 1) * cols + c + 1
                for tri in ((a, b, e), (a, e, d)):
                    pa, pb, pc = flatP[list(tri)]
                    g = np.cross(pb - pa, pc - pa)
                    if np.linalg.norm(g) < 1e-14:
                        continue
                    if np.dot(g, flatN[list(tri)].sum(0)) < 0:
                        tri = (tri[0], tri[2], tri[1])
                    self.idx.append(tuple(base + k for k in tri))

    def fan(self, centre, ring, normal, uv_centre, uv_ring):
        base = self.count
        pts = np.vstack([centre[None], ring])
        self.p.append(pts)
        self.n.append(np.repeat(np.asarray(normal, dtype=np.float64)[None], len(pts), 0))
        self.uv.append(np.vstack([uv_centre[None], uv_ring]))
        self.count += len(pts)
        for k in range(len(ring)):
            a, b = 1 + k, 1 + (k + 1) % len(ring)
            g = np.cross(pts[a] - pts[0], pts[b] - pts[0])
            tri = (0, a, b) if np.dot(g, normal) > 0 else (0, b, a)
            self.idx.append(tuple(base + t for t in tri))

    def finish(self):
        return (np.vstack(self.p).astype(np.float32), np.vstack(self.n).astype(np.float32),
                np.vstack(self.uv).astype(np.float32), np.array(self.idx, dtype=np.uint32).reshape(-1))


def grid_normals(P, outward):
    """Smooth normals over a grid from its neighbours, turned to face `outward` (a vector, or one per point)."""
    du = np.gradient(P, axis=0)
    dv = np.gradient(P, axis=1)
    n = np.cross(du, dv)
    ln = np.linalg.norm(n, axis=-1, keepdims=True)
    n = np.where(ln > 1e-14, n / np.maximum(ln, 1e-14), np.asarray(outward) * np.ones_like(n))
    flip = np.einsum("...k,...k->...", n, np.asarray(outward) * np.ones_like(n)) < 0
    n[flip] *= -1
    return n


# Atlas regions, in pixels: (x0, y0, width, height).
R_BLADE_P = (16, 16, 992, 200)
R_BLADE_N = (16, 232, 992, 200)
R_SPINE = (16, 448, 992, 24)
R_GRIP = (16, 488, 600, 480)
R_GUARD_F = (640, 488, 90, 344)
R_GUARD_B = (746, 488, 90, 344)
R_GUARD_S = (852, 488, 30, 480)
R_POMMEL = (898, 488, 110, 480)

BX0, BX1 = -0.001, 0.180
BY0, BY1 = -0.0245, 0.0115


def to_uv(region, s, t):
    x0, y0, w, h = region
    return np.stack([(x0 + s * w) / SIZE, (y0 + t * h) / SIZE], -1)


def blade_uv(region, x, y):
    return to_uv(region, (x - BX0) / (BX1 - BX0), (BY1 - y) / (BY1 - BY0))


def stations():
    xs = np.concatenate([np.linspace(0, RICASSO + 0.003, 6), np.linspace(RICASSO + 0.003, 0.150, 70),
                         np.linspace(0.150, TIP, 26)])
    return np.unique(np.round(xs, 7))


def build_blade(m):
    xs = stations()
    spine, edge = spine_y(xs), edge_y(xs)
    h = np.maximum(spine - edge, 1e-6)
    vb = bevel_v(xs)
    groups = [np.linspace(0, 1, 18)[None, :] * GRIND_V * np.ones((len(xs), 1)),
              GRIND_V + np.linspace(0, 1, 5)[None, :] * (vb - GRIND_V)[:, None],
              vb[:, None] + np.linspace(0, 1, 3)[None, :] * (1 - vb)[:, None]]
    for side, region in ((1.0, R_BLADE_P), (-1.0, R_BLADE_N)):
        for v in groups:
            X = xs[:, None] * np.ones_like(v)
            d = v * h[:, None]
            Y = spine[:, None] - d
            Z = side * half(X, d)
            P = np.stack([X, Y, Z], -1)
            N = grid_normals(P, np.array([0.0, 0.0, side]))
            m.grid(P, N, blade_uv(region, X, Y))
    # The spine's top, a flat with the slightest crown, from one side to the other.
    s = np.linspace(-1, 1, 7)[None, :]
    h0 = half(xs, np.zeros_like(xs))[:, None]
    X = xs[:, None] * np.ones_like(s)
    Z = s * h0
    Y = spine[:, None] + 0.00012 * (1 - s * s)
    P = np.stack([X, Y, Z], -1)
    N = grid_normals(P, np.array([0.0, 1.0, 0.0]))
    m.grid(P, N, to_uv(R_SPINE, (X - BX0) / (BX1 - BX0), 0.5 - 0.5 * s * np.ones_like(X)))


def superellipse(theta, a, b, n):
    c, s = np.cos(theta), np.sin(theta)
    return np.sign(c) * np.abs(c) ** (2 / n) * a, np.sign(s) * np.abs(s) ** (2 / n) * b


def guard_outline(k=96, inset=0.0):
    th = np.linspace(0, 2 * np.pi, k, endpoint=False)
    y, z = superellipse(th, GUARD_AY - inset, GUARD_AZ - inset, GUARD_N)
    return np.stack([y + GUARD_YC, z], 1)


def build_guard(m):
    k = 96
    full, inner = guard_outline(k), guard_outline(k, GUARD_CH)
    # The side wall, round the outline: chamfer, flat, chamfer.
    prof = [(GUARD_X0, inner), (GUARD_X0 + GUARD_CH, full), (GUARD_X1 - GUARD_CH, full), (GUARD_X1, inner)]
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.vstack([full, full[:1]]), axis=0), axis=1))]
    perim = seg[-1]
    for j in range(3):
        (xa, oa), (xb, ob) = prof[j], prof[j + 1]
        ring_a = np.vstack([oa, oa[:1]])
        ring_b = np.vstack([ob, ob[:1]])
        P = np.stack([np.stack([np.full(k + 1, xa), ring_a[:, 0], ring_a[:, 1]], 1),
                      np.stack([np.full(k + 1, xb), ring_b[:, 0], ring_b[:, 1]], 1)], 1)
        out = np.stack([np.zeros(k + 1), ring_b[:, 0] - GUARD_YC, ring_b[:, 1]], 1)
        out /= np.linalg.norm(out, axis=1, keepdims=True)
        if j == 0:
            out = out + np.array([-1.0, 0, 0])
        if j == 2:
            out = out + np.array([1.0, 0, 0])
        N = grid_normals(P, out[:, None, :] * np.ones((1, 2, 1)))
        if j == 1:
            N = np.repeat(out[:, None, :], 2, 1)
        across = np.array([(xa - GUARD_X0) / (GUARD_X1 - GUARD_X0), (xb - GUARD_X0) / (GUARD_X1 - GUARD_X0)])
        S = across[None, :] * np.ones((k + 1, 1))
        T = (seg / perim)[:, None] * np.ones((1, 2))
        m.grid(P, N, to_uv(R_GUARD_S, S, T))
    # The flat faces, front and back.
    for x, normal, region in ((GUARD_X1, (1.0, 0, 0), R_GUARD_F), (GUARD_X0, (-1.0, 0, 0), R_GUARD_B)):
        ring = np.stack([np.full(k, x), inner[:, 0], inner[:, 1]], 1)
        centre = np.array([x, GUARD_YC, 0.0])
        uv = to_uv(region, (inner[:, 1] + GUARD_AZ) / (2 * GUARD_AZ), (GUARD_YC + GUARD_AY - inner[:, 0]) / (2 * GUARD_AY))
        uvc = to_uv(region, np.array(0.5), np.array(0.5))
        m.fan(centre, ring, normal, uvc, uv)


def grip_radius(x):
    """The grip's half height at x: narrow behind the guard, fuller toward the back, with machined grooves round it."""
    s = (GRIP_X0 - np.asarray(x)) / (GRIP_X0 - GRIP_X1)
    a = 0.0126 + 0.0026 * smoothstep(0, 0.72, s) - 0.0007 * smoothstep(0.86, 1, s)
    g = np.clip((s - 0.05) / 0.9, 0, 1)
    ridge = (0.5 - 0.5 * np.cos(2 * np.pi * GROOVES * g)) ** 1.6
    inside = (s > 0.05) & (s < 0.95)
    return a * (1 - 0.075 * ridge * inside), a


def build_grip(m):
    rows, sides = 150, 40
    xs = np.linspace(GRIP_X0, GRIP_X1, rows)
    th = np.linspace(0, 2 * np.pi, sides + 1)
    a, _ = grip_radius(xs)
    Y, Z = superellipse(th[None, :], a[:, None], SQUASH * a[:, None], GRIP_N)
    X = xs[:, None] * np.ones_like(Y)
    P = np.stack([X, Y, Z], -1)
    out = np.stack([np.zeros_like(Y), Y, Z / SQUASH ** 2], -1)
    N = grid_normals(P, out)
    S = ((GRIP_X0 - X) / (GRIP_X0 - GRIP_X1))
    T = (th / (2 * np.pi))[None, :] * np.ones_like(X)
    m.grid(P, N, to_uv(R_GRIP, S, T))


def build_pommel(m):
    sides = 40
    prof = POMMEL + NUT[1:]
    # Resample the outline finely so the dome is round.
    px = np.array([p[0] for p in prof])
    pr = np.array([p[1] for p in prof])
    seg = np.r_[0, np.cumsum(np.hypot(np.diff(px), np.diff(pr)))]
    total = seg[-1]
    th = np.linspace(0, 2 * np.pi, sides + 1)
    # Hard edges at the front shoulder and where the nut sits on the dome: each stretch its own grid.
    breaks = [0, 2, len(POMMEL) - 1, len(prof) - 1]
    for k in range(len(breaks) - 1):
        lo, hi = seg[breaks[k]], seg[breaks[k + 1]]
        t = np.linspace(lo, hi, max(4, int((hi - lo) / 0.0006)))
        x = np.interp(t, seg, px)
        r = np.interp(t, seg, pr)
        nut = k == len(breaks) - 2
        sq = 1.0 if nut else SQUASH
        n = 2.0 if nut else GRIP_N
        Y, Z = superellipse(th[None, :], r[:, None], sq * r[:, None], n)
        X = x[:, None] * np.ones_like(Y)
        P = np.stack([X, Y, Z], -1)
        out = np.stack([np.full_like(Y, -0.6), Y / np.maximum(r[:, None], 1e-5), Z / np.maximum(sq * r[:, None], 1e-5)], -1)
        N = grid_normals(P, out)
        S = (t / total)[:, None] * np.ones_like(X)
        T = (th / (2 * np.pi))[None, :] * np.ones_like(X)
        m.grid(P, N, to_uv(R_POMMEL, S, T))


# MARK: painting

rng = np.random.default_rng(7)


def _lattice(seed, n=4096):
    r = np.random.default_rng(seed)
    return r.random(n)


LAT = {s: _lattice(s) for s in range(40)}


def noise2(x, y, seed):
    """Smooth value noise in 0-1 over the plane, one unit a cell."""
    xi, yi = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    fx, fy = x - xi, y - yi
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    lat = LAT[seed % 40]

    def h(i, j):
        return lat[(i * 1619 + j * 31337 + seed * 1013) % len(lat)]

    a, b = h(xi, yi), h(xi + 1, yi)
    c, d = h(xi, yi + 1), h(xi + 1, yi + 1)
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(x, y, seed, octaves=4):
    total, amp, norm = 0.0, 1.0, 0.0
    for k in range(octaves):
        total = total + amp * (noise2(x * 2 ** k, y * 2 ** k, seed + 7 * k) * 2 - 1)
        norm += amp
        amp *= 0.5
    return total / norm


class Atlas:
    def __init__(self):
        self.albedo = np.zeros((SIZE, SIZE, 3))
        self.albedo[:] = lin(30, 30, 32)
        self.rough = np.full((SIZE, SIZE), 0.5)
        self.metal = np.zeros((SIZE, SIZE))
        self.ao = np.ones((SIZE, SIZE))
        self.normal = np.zeros((SIZE, SIZE, 3))
        self.normal[..., 2] = 1

    def region(self, r):
        x0, y0, w, h = r
        ys, xs = np.mgrid[0:h, 0:w]
        return (slice(y0, y0 + h), slice(x0, x0 + w)), (xs + 0.5) / w, (ys + 0.5) / h

    def put(self, r, albedo, rough, metal, ao, height, strength):
        sl, _, _ = self.region(r)
        self.albedo[sl] = albedo
        self.rough[sl] = rough
        self.metal[sl] = metal
        self.ao[sl] = ao
        gy, gx = np.gradient(height)
        n = np.stack([-gx * strength, -gy * strength, np.ones_like(gx)], -1)
        self.normal[sl] = n / np.linalg.norm(n, axis=-1, keepdims=True)


COAT = lin(44, 44, 46)
BARE = lin(176, 176, 172)
EDGE = lin(206, 206, 204)
LEATHER = lin(90, 60, 41)
PARK = lin(40, 40, 40)


def mix(a, b, w):
    w = np.asarray(w)[..., None]
    return a * (1 - w) + b * w


def paint_blade(atlas, region, side):
    sl, s, t = atlas.region(region)
    x = BX0 + s * (BX1 - BX0)
    y = BY1 - t * (BY1 - BY0)
    mm_x, mm_y = x * 1000, y * 1000
    sp, ed = spine_y(x), edge_y(x)
    h = np.maximum(sp - ed, 1e-6)
    d = sp - y
    v = d / h
    vb = bevel_v(x)
    seed = 3 if side > 0 else 11
    # Black oxide: very dark, a faint satin streak along the blade from the finishing, and a little mottling.
    streak = fbm(mm_x * 0.08, mm_y * 2.2, seed, 3)
    mottle = fbm(mm_x * 0.35, mm_y * 0.35, seed + 1, 4)
    albedo = COAT * (1 + 0.12 * mottle + 0.06 * streak)[..., None]
    rough = 0.52 + 0.07 * streak + 0.05 * mottle
    metal = np.full_like(x, 0.22)
    ao = np.ones_like(x)
    height = 0.04 * fbm(mm_x * 3.0, mm_y * 3.0, seed + 2, 2)
    # Wear through the finish to bright steel: along the spine's corners, round the tip, along the shoulder of the edge
    # bevel where the stone has overrun it, and in scattered scuffs on the flats from the sheath.
    scuff = fbm(mm_x * 0.9, mm_y * 0.9, seed + 3, 4)
    scratch = np.clip(fbm(mm_x * 0.12 + mm_y * 0.5, mm_y * 4.0 - mm_x * 0.3, seed + 4, 3) * 2.2 - 1.6, 0, 1)
    wear = np.clip((0.0007 - d) / 0.0006, 0, 1) * (0.55 + 0.45 * scuff)
    shoulder = np.clip(1 - np.abs((vb - v) * h) / 0.00025, 0, 1) * (0.5 + 0.5 * scuff)
    wear = np.maximum(wear, shoulder * (x > RICASSO))
    tip = smoothstep(TIP - 0.018, TIP, x) * np.clip(0.3 + 0.7 * scuff, 0, 1)
    wear = np.maximum(wear, tip * 0.8)
    wear = np.maximum(wear, np.clip(scuff * 2.4 - 1.8, 0, 1) * 0.6)
    wear = np.maximum(wear, scratch * 0.8)
    wear = np.clip(wear, 0, 1)
    albedo = mix(albedo, BARE * (0.9 + 0.1 * mottle)[..., None], wear)
    rough = rough * (1 - wear) + 0.38 * wear
    metal = metal * (1 - wear) + 1.0 * wear
    height = height - 0.15 * wear
    # The fuller: the same finish, a touch darker down in it.
    fd = fuller_depth(x, d) / FULLER_DEPTH
    ao = ao * (1 - 0.14 * fd)
    # Next to the guard the light gets in less.
    ao = ao * (0.78 + 0.22 * smoothstep(0.0, 0.006, x))
    # The edge bevel: bright steel from the stone, its grind lines running across it at a slant.
    bev = (v >= vb) & (x > RICASSO - 0.001)
    lines = fbm(mm_x * 9.0 + mm_y * 3.2, mm_y * 0.3, seed + 5, 2)
    albedo = np.where(bev[..., None], EDGE * (0.92 + 0.08 * lines)[..., None], albedo)
    rough = np.where(bev, 0.20 + 0.06 * lines, rough)
    metal = np.where(bev, 1.0, metal)
    height = np.where(bev, 0.25 * lines, height)
    # Off the blade (above the clip, under the belly): plain finish, so nothing bright bleeds onto its outline.
    off = (v < -0.03) | (v > 1.03) | (x > TIP)
    albedo = np.where(off[..., None], COAT, albedo)
    rough = np.where(off, 0.42, rough)
    metal = np.where(off, 0.18, metal)
    height = np.where(off, 0.0, height)
    # A maker's stamp on the ricasso, on one side: a small rectangle of shallow struck dots.
    if side > 0:
        stamp = (x > 0.0025) & (x < 0.0085) & (y < -0.004) & (y > -0.016)
        dots = (np.sin(mm_x * 9.0) * np.sin(mm_y * 7.0) > 0.55) & stamp
        height = np.where(dots, height - 0.35, height)
        albedo = np.where(dots[..., None], albedo * 0.75, albedo)
    atlas.put(region, albedo, rough, metal, ao, height, 3.0)


def paint_spine(atlas):
    sl, s, t = atlas.region(R_SPINE)
    x = BX0 + s * (BX1 - BX0)
    mm = x * 1000
    scuff = fbm(mm * 0.9, t * 6, 21, 4)
    wear = np.clip(scuff * 1.6 - 0.75, 0, 1) * 0.7
    albedo = mix(COAT * np.ones(x.shape + (1,)), BARE, wear)
    rough = 0.52 * (1 - wear) + 0.38 * wear
    metal = 0.22 * (1 - wear) + wear
    atlas.put(R_SPINE, albedo, rough, metal, np.ones_like(x), 0.1 * scuff, 2.0)


def paint_grip(atlas):
    sl, s, t = atlas.region(R_GRIP)
    x = GRIP_X0 + s * (GRIP_X1 - GRIP_X0)
    theta = t * 2 * np.pi
    a, base = grip_radius(x)
    groove = np.clip((base - a) / (0.075 * base), 0, 1)       # 0 on a ridge, 1 down in a groove
    w = (GRIP_X0 - x) / ((GRIP_X0 - GRIP_X1) / WASHERS)
    k = np.floor(w).astype(np.int64)
    f = w - k
    seam = np.clip(1 - np.minimum(f, 1 - f) * ((GRIP_X0 - GRIP_X1) / WASHERS) / 0.00028, 0, 1)
    # Each washer its own piece of hide: its own shade and warmth, and its own grain.
    shade = 0.82 + 0.3 * LAT[17][(k * 7 + 3) % 4096]
    warm = 0.92 + 0.16 * LAT[18][(k * 13 + 5) % 4096]
    around = theta * base * 1000          # millimetres round the grip
    along = (GRIP_X0 - x) * 1000
    grain = fbm(around * 1.6 + k * 17.0, along * 0.5, 23, 4) * 1.5
    pores = fbm(around * 6.0, along * 6.0, 24, 2)
    albedo = LEATHER * np.stack([shade * warm, shade, shade / warm], -1) * (1 + 0.12 * grain + 0.05 * pores)[..., None]
    # Years of hands: darker and polished where the fingers close (the middle and the side the palm wraps), grime in the
    # grooves and the seams.
    handled = smoothstep(0.05, 0.4, (GRIP_X0 - x) / (GRIP_X0 - GRIP_X1)) * (1 - smoothstep(0.75, 1.0, (GRIP_X0 - x) / (GRIP_X0 - GRIP_X1)))
    albedo = albedo * (1 - 0.22 * handled)[..., None]
    albedo = albedo * (1 - 0.4 * groove * (0.6 + 0.4 * grain))[..., None]
    albedo = albedo * (1 - 0.45 * seam)[..., None]
    rough = 0.74 - 0.12 * (1 - groove) * handled + 0.1 * groove + 0.05 * pores
    metal = np.zeros_like(x)
    ao = (1 - 0.3 * groove) * (1 - 0.25 * seam)
    # Next to the guard and the pommel, a little shadow.
    ao = ao * (0.8 + 0.2 * smoothstep(0.0, 0.004, GRIP_X0 - x)) * (0.85 + 0.15 * smoothstep(0.0, 0.003, x - GRIP_X1))
    height = 0.25 * pores + 0.2 * grain - 1.2 * seam
    atlas.put(R_GRIP, albedo, rough, metal, ao, height, 1.6)


def blackened(shape, seed, wear, pos_a, pos_b):
    mottle = fbm(pos_a * 0.4, pos_b * 0.4, seed, 4)
    albedo = PARK * (1 + 0.15 * mottle)[..., None]
    albedo = mix(albedo, BARE * (0.85 + 0.15 * mottle)[..., None], wear)
    rough = (0.64 + 0.06 * mottle) * (1 - wear) + 0.4 * wear
    metal = 0.3 * (1 - wear) + 1.0 * wear
    return albedo, rough, metal, mottle


def paint_guard(atlas):
    for region, seed in ((R_GUARD_F, 31), (R_GUARD_B, 33)):
        sl, s, t = atlas.region(region)
        z = (s * 2 - 1) * GUARD_AZ
        y = GUARD_YC + GUARD_AY - t * 2 * GUARD_AY
        # How far in from the outline, in the superellipse's own measure.
        r = (np.abs((y - GUARD_YC) / GUARD_AY) ** GUARD_N + np.abs(z / GUARD_AZ) ** GUARD_N) ** (1 / GUARD_N)
        edge = np.clip((r - 0.86) / 0.12, 0, 1)
        scuff = fbm(y * 1000 * 0.8, z * 1000 * 0.8, seed + 1, 4)
        wear = np.clip(edge * (0.3 + 0.5 * scuff) + np.clip(scuff * 2 - 1.4, 0, 1) * 0.4, 0, 1)
        albedo, rough, metal, mottle = blackened(s.shape, seed, wear, y * 1000, z * 1000)
        # Where the blade comes out of the front and the grip meets the back, in shadow.
        near = np.clip(1 - np.abs(y - (-0.0065)) / 0.02, 0, 1) * np.clip(1 - np.abs(z) / 0.006, 0, 1)
        ao = 1 - 0.25 * near
        atlas.put(region, albedo, rough, metal, ao, 0.05 * mottle - 0.1 * wear, 2.0)
    sl, s, t = atlas.region(R_GUARD_S)
    scuff = fbm(t * 140, s * 4, 35, 4)
    chamfer = np.clip(1 - np.minimum(s, 1 - s) / 0.14, 0, 1)
    wear = np.clip(chamfer * (0.6 + 0.5 * scuff) + 0.35 * np.clip(scuff * 2 - 0.6, 0, 1), 0, 1)
    albedo, rough, metal, mottle = blackened(s.shape, 36, wear, t * 140, s * 4.5)
    atlas.put(R_GUARD_S, albedo, rough, metal, np.ones_like(s), 0.05 * mottle - 0.1 * wear, 2.0)


def paint_pommel(atlas):
    sl, s, t = atlas.region(R_POMMEL)
    prof = POMMEL + NUT[1:]
    px = np.array([p[0] for p in prof])
    pr = np.array([p[1] for p in prof])
    seg = np.r_[0, np.cumsum(np.hypot(np.diff(px), np.diff(pr)))]
    total = seg[-1]
    d = s * total
    r = np.interp(d, seg, pr)
    shoulder_d = seg[2]
    nut_d = seg[len(POMMEL) - 1]
    around = t * 2 * np.pi * r * 1000
    scuff = fbm(d * 1000 * 0.8, around * 0.8, 41, 4)
    # Worn bright on the front shoulder's lip, on the crown of the dome (what it gets struck with), and the nut.
    lip = np.clip(1 - np.abs(d - shoulder_d) / 0.0012, 0, 1)
    crown = smoothstep(seg[6], nut_d, d)
    nut = d > nut_d
    wear = np.clip(lip * (0.55 + 0.5 * scuff) + crown * (0.35 + 0.6 * scuff) + 0.3 * np.clip(scuff * 2 - 1, 0, 1), 0, 1)
    wear = np.where(nut, 0.75 + 0.25 * scuff, wear)
    albedo, rough, metal, mottle = blackened(s.shape, 42, wear, d * 1000, around)
    ao = 1 - 0.25 * np.clip(1 - d / 0.0008, 0, 1) - 0.2 * np.clip(1 - np.abs(d - nut_d) / 0.0005, 0, 1)
    height = 0.05 * mottle - 0.12 * wear + np.where(nut, 0.2 * fbm(around * 3, d * 3000, 43, 2), 0)
    atlas.put(R_POMMEL, albedo, rough, metal, ao, height, 2.0)


def save_maps(atlas, out):
    def srgb(c):
        return np.clip(c, 0, 1) ** (1 / 2.2)
    Image.fromarray((srgb(atlas.albedo) * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, NAME + "_albedo.jpg"), quality=94)
    orm = np.stack([atlas.ao, atlas.rough, atlas.metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, NAME + "_orm.jpg"), quality=94)
    n = atlas.normal * 0.5 + 0.5
    Image.fromarray((np.clip(n, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, NAME + "_normal.png"))


def write():
    m = Mesh()
    build_blade(m)
    build_guard(m)
    build_grip(m)
    build_pommel(m)
    p, n, uv, idx = m.finish()
    out = os.path.join(ROOT, "Assets", "models", NAME)
    os.makedirs(out, exist_ok=True)
    atlas = Atlas()
    paint_blade(atlas, R_BLADE_P, 1)
    paint_blade(atlas, R_BLADE_N, -1)
    paint_spine(atlas)
    paint_grip(atlas)
    paint_guard(atlas)
    paint_pommel(atlas)
    save_maps(atlas, out)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(out, NAME + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_knife.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": NAME}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": NAME, "normalTexture": {"index": 2},
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
        "textures": [{"source": 0}, {"source": 1}, {"source": 2}],
        "images": [{"uri": NAME + "_albedo.jpg"}, {"uri": NAME + "_orm.jpg"}, {"uri": NAME + "_normal.png"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": NAME + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(out, NAME + ".gltf"), "w"), separators=(",", ":"))
    # The loader's move: XZ middle to the origin, lowest point to y = 0.
    lo, hi = p.min(0).astype(np.float64), p.max(0).astype(np.float64)
    shift = np.array([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])

    def placed(q):
        return [round(float(c), 5) for c in np.asarray(q, dtype=np.float64) + shift]
    info = {
        "note": "Combat knife (Tools/build_knife.py), in the loaded model's space (the loader centres X and Z and stands it on y = 0). The blade runs along +X, spine up (+Y), edge down (-Y). grip: the middle of where the hand closes; tip: the point; guard: the middle of the guard; pommel: the end of the tang nut; edge: the middle of the straight edge.",
        "model": NAME,
        "grip": placed(GRIP_CENTRE),
        "tip": placed((TIP, TIP_Y, 0)),
        "guard": placed(((GUARD_X0 + GUARD_X1) / 2, GUARD_YC, 0)),
        "pommel": placed((NUT[-1][0], 0, 0)),
        "edge": placed((0.06, EDGE_Y, 0)),
        "length": round(float(hi[0] - lo[0]), 4),
    }
    json.dump(info, open(os.path.join(ROOT, "Assets", "models", NAME + ".json"), "w"), indent=2)
    print("%s: %d triangles, %d vertices, %.1f cm long, %.1f mm across the guard; grip at %s, tip at %s"
          % (NAME, len(idx) // 3, len(p), (hi[0] - lo[0]) * 100, (hi[1] - lo[1]) * 1000, info["grip"], info["tip"]))


if __name__ == "__main__":
    write()
