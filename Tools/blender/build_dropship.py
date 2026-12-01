"""Builds the battle royale dropship: a big high-wing transport with four turboprops, a raised tail and its rear
cargo ramp lowered for the jump. Original work made for this game, dedicated to the public domain (CC0).

  Assets/models/dropship/       the airframe, with the open hold, and its paint, glass and trim textures
  Assets/models/dropship_prop/  one six-bladed propeller with its spinner, which the game spins on each engine

Everything is generated here: the shapes are lofted from cross-sections (fuselage, wings, tail, nacelles), the
windows, doors and stripes are thin decals laid on the skin, and the textures are painted with numpy. The panel
paint tiles every 4 m, so the UVs are in metres / 4. Each vertex carries its sky visibility (`_AO`, ray traced
here) for the game's ambient light, since tiled textures can't hold it.

Game axes: +X starboard, +Y up, nose toward -Z, metres. The fuselage axis is the origin, and two zero-area
triangles pad the bounds so that GLTFLoader's re-basing leaves the axis at the bounds' centre. The propeller turns
about +Y (spinner tip at +Y) with its hub at the bounds' centre.

Run from the project root:
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Tools/blender/build_dropship.py

It prints the propeller hub positions for Slipstream/Game/PresenterRoyale.swift (`Presenter.dropshipHubs`).
"""
import json
import math
import os

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODELS = os.path.join(ROOT, "Assets", "models")
TILE = 4.0  # metres per repeat of the panel textures


# ------------------------------------------------------------------------------------------------ helpers
def pchip(xs, ys):
    """Monotone cubic through the points: no overshoot between control values."""
    xs, ys = np.asarray(xs, float), np.asarray(ys, float)
    h = np.diff(xs)
    d = np.diff(ys) / h
    m = np.zeros_like(ys)
    m[0], m[-1] = d[0], d[-1]
    for k in range(1, len(xs) - 1):
        if d[k - 1] * d[k] <= 0:
            m[k] = 0
        else:
            w1, w2 = 2 * h[k] + h[k - 1], h[k] + 2 * h[k - 1]
            m[k] = (w1 + w2) / (w1 / d[k - 1] + w2 / d[k])

    def f(x):
        x = np.asarray(x, float)
        k = np.clip(np.searchsorted(xs, x) - 1, 0, len(xs) - 2)
        t = (x - xs[k]) / h[k]
        h00, h10 = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t
        h01, h11 = -2 * t**3 + 3 * t**2, t**3 - t**2
        return h00 * ys[k] + h10 * h[k] * m[k] + h01 * ys[k + 1] + h11 * h[k] * m[k + 1]

    return f


def spow(s, p):
    return np.sign(s) * np.abs(s) ** p


def unit(v):
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, 1e-9)


# ------------------------------------------------------------------------------------------------ builder
class Builder:
    """Triangles grouped by material, with smooth normals, UVs, and whether each blocks sky light."""

    def __init__(self):
        self.parts = {}

    def bucket(self, mat):
        return self.parts.setdefault(mat, {"P": [], "N": [], "T": [], "I": [], "occ": []})

    def grid(self, P, T, mat_fn, wrap=False, outward=None, occluder=True):
        """A quad grid P (rows, cols, 3). With wrap the last column joins the first and T has cols + 1 columns.
        outward(P) gives rough outward directions: the normals are flipped to agree with them. mat_fn(i, j,
        centre, normal) names each quad's material, or None to leave it out. Returns the vertex normals."""
        R, C = P.shape[:2]
        Pn = np.concatenate([P, P[:, :1]], axis=1) if wrap else P
        a, b, c, d = Pn[:-1, :-1], Pn[1:, :-1], Pn[1:, 1:], Pn[:-1, 1:]
        fn = np.cross(c - a, d - b)
        cols = Pn.shape[1]
        acc = np.zeros((R, cols, 3))
        for di, dj in ((0, 0), (1, 0), (1, 1), (0, 1)):
            acc[di:R - 1 + di, dj:cols - 1 + dj] += fn
        if wrap:
            acc[:, 0] += acc[:, -1]
            acc[:, -1] = acc[:, 0]
        N = unit(acc)
        flip = False
        if outward is not None:
            flip = float(np.sum(N[:, :C] * outward(P))) < 0
        if flip:
            N, fn = -N, -fn
        fnu = unit(fn)
        centres = (a + b + c + d) * 0.25
        maps = {}
        for i in range(R - 1):
            for j in range(cols - 1):
                mat = mat_fn(i, j, centres[i, j], fnu[i, j])
                if mat is None:
                    continue
                bk = self.bucket(mat)
                idmap = maps.setdefault(mat, {})
                ids = []
                for (ii, jj) in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                    k = idmap.get((ii, jj))
                    if k is None:
                        k = len(bk["P"])
                        idmap[(ii, jj)] = k
                        bk["P"].append(Pn[ii, jj])
                        bk["N"].append(N[ii, jj])
                        bk["T"].append(T[ii, jj])
                        bk["occ"].append(occluder)
                    ids.append(k)
                q0, q1, q2, q3 = ids
                bk["I"].extend([q0, q2, q1, q0, q3, q2] if flip else [q0, q1, q2, q0, q2, q3])
        return N[:, :C]

    def fan(self, mat, ring, centre, normal, occluder=True):
        """A flat cap over a convex ring of points, facing `normal`."""
        bk = self.bucket(mat)
        n = unit(np.asarray(normal, float))
        base = len(bk["P"])
        for p in [centre] + list(ring):
            bk["P"].append(np.asarray(p, float))
            bk["N"].append(n)
            bk["T"].append(((p[0] + p[2]) / TILE, p[1] / TILE))
            bk["occ"].append(occluder)
        m = len(ring)
        for j in range(m):
            a, b = base + 1 + j, base + 1 + (j + 1) % m
            facing = np.dot(np.cross(ring[j] - centre, ring[(j + 1) % m] - centre), n)
            bk["I"].extend([base, a, b] if facing >= 0 else [base, b, a])

    def quad(self, mat, pts, occluder=True):
        """A flat quad, wound to face the way its corners turn (counter-clockwise seen from the front)."""
        pts = [np.asarray(p, float) for p in pts]
        n = unit(np.cross(pts[1] - pts[0], pts[2] - pts[0]))
        bk = self.bucket(mat)
        base = len(bk["P"])
        ax = int(np.argmax(np.abs(n)))
        uaxes = [(2, 1), (0, 2), (0, 1)][ax]
        for p in pts:
            bk["P"].append(p)
            bk["N"].append(n)
            bk["T"].append((p[uaxes[0]] / TILE, p[uaxes[1]] / TILE))
            bk["occ"].append(occluder)
        bk["I"].extend([base, base + 1, base + 2, base, base + 2, base + 3])

    def box(self, x0, x1, y0, y1, z0, z1, mat_top, mat_rest):
        v = lambda x, y, z: np.array([x, y, z], float)
        self.quad(mat_top, [v(x0, y1, z0), v(x0, y1, z1), v(x1, y1, z1), v(x1, y1, z0)])
        self.quad(mat_rest, [v(x0, y0, z0), v(x1, y0, z0), v(x1, y0, z1), v(x0, y0, z1)])
        self.quad(mat_rest, [v(x1, y0, z0), v(x1, y1, z0), v(x1, y1, z1), v(x1, y0, z1)])
        self.quad(mat_rest, [v(x0, y0, z0), v(x0, y0, z1), v(x0, y1, z1), v(x0, y1, z0)])
        self.quad(mat_rest, [v(x0, y0, z1), v(x1, y0, z1), v(x1, y1, z1), v(x0, y1, z1)])
        self.quad(mat_rest, [v(x0, y0, z0), v(x0, y1, z0), v(x1, y1, z0), v(x1, y0, z0)])

    def arrays(self):
        out = {}
        for mat, bk in self.parts.items():
            if not bk["I"]:
                continue
            out[mat] = {k: np.array(bk[k], np.float32 if k != "I" else np.uint32) for k in ("P", "N", "T", "I")}
            out[mat]["occ"] = np.array(bk["occ"], bool)
        return out


def arc_uv(P, along):
    """UVs for a loft: u along its length, v the distance round each section, both in tiles."""
    seg = np.linalg.norm(np.diff(P, axis=1), axis=-1)
    v = np.concatenate([np.zeros((P.shape[0], 1)), np.cumsum(seg, axis=1)], axis=1)
    u = np.repeat(np.asarray(along, float)[:, None], P.shape[1], axis=1)
    return np.stack([u / TILE, v / TILE], axis=-1)


# ------------------------------------------------------------------------------------------------ the shape
# Fuselage profile: (z, top, bottom, half width). The nose droops to a radome, the cockpit rises behind it, the
# wing box makes a hump on top, and from the ramp hinge back the belly sweeps up to the tail.
FUS = np.array([
    (-17.00, -0.30, -0.62, 0.10),
    (-16.85, 0.10, -1.05, 0.80),
    (-16.50, 0.52, -1.52, 1.30),
    (-16.00, 0.90, -1.88, 1.68),
    (-15.50, 1.22, -2.08, 1.90),
    (-15.00, 1.60, -2.20, 2.04),
    (-14.40, 2.02, -2.26, 2.14),
    (-13.80, 2.24, -2.30, 2.20),
    (-13.00, 2.32, -2.30, 2.22),
    (-12.00, 2.34, -2.30, 2.22),
    (-8.00, 2.34, -2.30, 2.22),
    (-7.20, 2.42, -2.30, 2.22),
    (-6.00, 2.78, -2.30, 2.22),
    (2.20, 2.78, -2.30, 2.22),
    (3.60, 2.42, -2.30, 2.22),
    (4.60, 2.34, -2.30, 2.22),
    (5.60, 2.33, -2.28, 2.22),
    (7.50, 2.31, -1.78, 2.19),
    (9.50, 2.27, -0.98, 2.08),
    (11.50, 2.22, -0.18, 1.84),
    (13.50, 2.16, 0.58, 1.45),
    (15.50, 2.09, 1.22, 0.92),
    (16.60, 2.03, 1.58, 0.48),
    (17.05, 1.94, 1.74, 0.14),
])
FUS[:, 1:] *= 1.12   # the table was drawn for a 4.4 m hull; the hold is a little wider than that
f_top, f_bot, f_w = (pchip(FUS[:, 0], FUS[:, k]) for k in (1, 2, 3))
Z_NOSE, Z_TAIL = -17.0, 17.05
P_SIDE, P_TOP, P_BOT = 0.86, 0.86, 0.72   # superellipse powers: a round top, a flatter floor


def fuselage_point(z, phi):
    """phi = 0 at the top, pi/2 to starboard, pi underneath."""
    z = np.asarray(z, float)
    phi = np.asarray(phi, float)
    top, bot, w = f_top(z), f_bot(z), f_w(z)
    cy, hh = (top + bot) * 0.5, (top - bot) * 0.5
    c = np.cos(phi)
    yy = np.where(c >= 0, spow(c, P_TOP), spow(c, P_BOT))
    x = w * spow(np.sin(phi), P_SIDE)
    # The landing gear sponsons: a blister down each lower side, part of the skin so it blends in.
    from_top = np.abs(((phi + math.pi) % (2 * math.pi)) - math.pi)
    x = x + np.sign(np.sin(phi)) * sponson(z) * np.exp(-((from_top - 2.2) / 0.42) ** 2)
    y = cy + hh * yy
    return np.stack([x, y, np.broadcast_to(z, x.shape)], axis=-1)


def smoothstep(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def sponson(z):
    return 0.42 * smoothstep(-6.2, -4.4, z) * (1 - smoothstep(1.8, 3.5, z))


def fuselage_normal(z, phi):
    e = 1e-3
    dz = fuselage_point(z + e, phi) - fuselage_point(z - e, phi)
    dp = fuselage_point(z, phi + e) - fuselage_point(z, phi - e)
    n = unit(np.cross(dz, dp))
    # Outward: away from the section's centre line.
    c = np.stack([np.zeros_like(np.asarray(z, float)), (f_top(z) + f_bot(z)) * 0.5, np.asarray(z, float)], axis=-1)
    p = fuselage_point(z, phi)
    s = np.sign(np.sum(n * (p - c), axis=-1, keepdims=True))
    return n * np.where(s == 0, 1, s)


# Wing: high, slightly tapered, 1 degree of dihedral.
SPAN = 20.0
WING_Y = 3.30


def wing_le(x):
    return -4.6 + 0.045 * abs(x)


def wing_te(x):
    return 0.5 - 0.075 * abs(x)


def wing_y(x):
    return WING_Y + abs(x) * math.tan(math.radians(1.0))


def fuselage_top_at(x, z):
    """The height of the fuselage's upper skin at (x, z), or None beyond its sides."""
    w = float(f_w(z))
    if abs(x) >= w:
        return None
    phi = math.asin(min(1.0, (abs(x) / w) ** (1 / P_SIDE)))
    top, bot = float(f_top(z)), float(f_bot(z))
    return (top + bot) * 0.5 + (top - bot) * 0.5 * math.cos(phi) ** P_TOP


def inside_fuselage(p, margin=0.02):
    t = fuselage_top_at(p[0], p[2])
    return t is not None and p[1] < t - margin and p[1] > float(f_bot(p[2])) + margin


ROOT_THICK, ROOT_CAMBER = 0.17, 0.02


def wing_root_lower(z):
    """The underside of the wing where it crosses the fuselage, at z, or None off its chord."""
    le, te = wing_le(0.0), wing_te(0.0)
    if not le <= z <= te:
        return None
    s = naca(29, ROOT_THICK, ROOT_CAMBER)
    lower = s[len(s) // 2:]            # nose to trailing edge, under the wing
    return WING_Y + float(np.interp((z - le) / (te - le), lower[:, 0], lower[:, 1])) * (te - le)


ENGINES = [6.2, 11.6]
PROP_AHEAD = 2.75   # propeller plane ahead of the wing's leading edge
PROP_R = 2.05


def nacelle_axis(x):
    return wing_y(x) - 0.70


def naca(n, thick, camber=0.0, pos=0.4):
    """A closed NACA four-digit section as one strip: trailing edge, over the top to the nose, under and back.
    Returns (chord fraction, height) pairs, height in chords."""
    beta = np.linspace(0, math.pi, n)
    xc = 0.5 * (1 - np.cos(beta))
    yt = 5 * thick * (0.2969 * np.sqrt(xc) - 0.1260 * xc - 0.3516 * xc**2 + 0.2843 * xc**3 - 0.1036 * xc**4)
    if camber > 0:
        yc = np.where(xc < pos, camber / pos**2 * (2 * pos * xc - xc**2), camber / (1 - pos) ** 2 * ((1 - 2 * pos) + 2 * pos * xc - xc**2))
    else:
        yc = np.zeros_like(xc)
    upper = np.stack([xc, yc + yt], axis=-1)[::-1]
    lower = np.stack([xc, yc - yt], axis=-1)[1:]
    return np.concatenate([upper, lower], axis=0)


def build_airframe():
    b = Builder()
    TWO_PI = 2 * math.pi
    M = 64
    step = TWO_PI / M
    OPEN = 11 * step          # half the angle of the ramp opening, about the keel
    Z_HINGE, Z_OPEN_END = 5.6, 13.5
    Z_BULK = -2.0

    # Stations: dense round the nose and over the upswept tail.
    zs = np.unique(np.round(np.concatenate([
        np.linspace(Z_NOSE, -13.0, 36), np.linspace(-13.0, Z_HINGE, 48), np.linspace(Z_HINGE, Z_OPEN_END, 30),
        np.linspace(Z_OPEN_END, Z_TAIL, 14), [-7.2, -6.0, 2.2, 3.6]]), 4))
    phis = math.pi + np.arange(M) * step   # start under the keel, where the UV seam hides
    P = fuselage_point(zs[:, None], phis[None, :])
    # Close the nose and the tail on points.
    P[0] = np.array([0.0, (f_top(zs[0]) + f_bot(zs[0])) * 0.5, zs[0]])
    P[-1] = np.array([0.0, (f_top(zs[-1]) + f_bot(zs[-1])) * 0.5, zs[-1]])
    Pw = np.concatenate([P, P[:, :1]], axis=1)
    T = arc_uv(Pw, zs)

    def centreline(Q):
        z = Q[..., 2]
        c = np.stack([np.zeros_like(z), (f_top(z) + f_bot(z)) * 0.5, z], axis=-1)
        return Q - c

    def keel_dist(j):
        phi = (j + 0.5) * step            # from the keel
        return min(phi, TWO_PI - phi)

    def fus_mat(i, j, c, n):
        z = c[2]
        if Z_HINGE <= z <= Z_OPEN_END and keel_dist(j) < OPEN:
            return None
        if z < -16.05 and c[1] < 0.75:
            return "radome"
        if keel_dist(j) < 0.95 or (n[1] < -0.55 and z > 4):
            return "belly"
        return "hull"

    N = b.grid(P, T, fus_mat, wrap=True, outward=centreline)

    # The hold, seen through the open ramp: an inner skin 12 cm in, a floor, a bulkhead and the walls' cut edges.
    inside = (zs >= Z_BULK) & (zs <= Z_OPEN_END + 1e-6)
    zi = zs[inside]
    Pi = P[inside] - N[inside] * 0.12
    Ti = arc_uv(np.concatenate([Pi, Pi[:, :1]], axis=1), zi)
    b.grid(Pi, Ti, lambda i, j, c, n: "hold", wrap=True, outward=lambda Q: -centreline(Q))
    floor_y = -2.12
    b.quad("hold", [np.array([-2.3, floor_y, Z_BULK]), np.array([-2.3, floor_y, Z_HINGE]),
                    np.array([2.3, floor_y, Z_HINGE]), np.array([2.3, floor_y, Z_BULK])])
    ring = Pi[0]
    b.fan("hold", list(ring), ring.mean(axis=0), (0, 0, 1))
    ring = Pi[-1]
    b.fan("hold", list(ring), ring.mean(axis=0), (0, 0, -1))
    # The opening's edges: strips joining the outer skin to the inner one.
    io = np.where(inside)[0]
    k_open = [k for k, z in enumerate(zi) if Z_HINGE - 1e-6 <= z]
    edges = [M - 11, 11]   # the band is columns [M - 11, M) and [0, 11), round the keel
    for jcol in edges:
        for a0, a1 in zip(k_open[:-1], k_open[1:]):
            o0, o1 = P[io[a0], jcol], P[io[a1], jcol]
            i0, i1 = Pi[a0, jcol], Pi[a1, jcol]
            out = unit(np.array([o0[0], 0.0, 0.0]) + 1e-6)
            quad = [o0, o1, i1, i0]
            nq = np.cross(quad[1] - quad[0], quad[2] - quad[0])
            if np.dot(nq, -out) < 0:
                quad = quad[::-1]
            b.quad("hold", quad)
    for k, facing in ((k_open[0], (0, 0, 1)), (k_open[-1], (0, 0, -1))):
        for jj in list(range(M - 11, M)) + list(range(0, 11)):
            j2 = (jj + 1) % M
            quad = [P[io[k], jj], P[io[k], j2], Pi[k, j2], Pi[k, jj]]
            nq = np.cross(quad[1] - quad[0], quad[2] - quad[0])
            if np.dot(nq, facing) < 0:
                quad = quad[::-1]
            b.quad("hold", quad)
    # The ramp, lowered level with the floor for the jump.
    b.box(-1.62, 1.62, floor_y - 0.16, floor_y, Z_HINGE - 0.05, Z_HINGE + 4.4, "ramp", "belly")
    # Its side rails.
    for s in (-1, 1):
        b.box(s * 1.62 - 0.06, s * 1.62 + 0.06, floor_y, floor_y + 0.22, Z_HINGE, Z_HINGE + 4.4, "seam", "seam")

    # Wing.
    sect = naca(29, 1.0, 0.0)
    xs = np.unique(np.round(np.concatenate([np.linspace(-19.5, 19.5, 53), [-19.82, -19.96, -20.0, 19.82, 19.96, 20.0]]), 4))
    rows = []
    for x in xs:
        ax = abs(x)
        le, te = wing_le(x), wing_te(x)
        chord = te - le
        thick = 0.17 + (0.12 - 0.17) * ax / SPAN
        cam = 0.02
        tip = 1.0 if ax <= 19.5 else math.sqrt(max(0.0, 1 - ((ax - 19.5) / 0.52) ** 2))
        s = naca(29, thick * max(tip, 0.04), cam)
        shrink = 0.5 * (1 - max(tip, 0.25)) * 0.35
        zc = le + (s[:, 0] * (1 - 2 * shrink) + shrink) * chord
        yc = wing_y(x) + s[:, 1] * chord
        rows.append(np.stack([np.full_like(zc, x), yc, zc], axis=-1))
    W = np.array(rows)
    TW = arc_uv(W, xs)
    chord_frac = sect[:, 0]

    def wing_out(Q):
        mid = Q.mean(axis=1, keepdims=True)
        return Q - mid

    def wing_mat(i, j, c, n):
        if inside_fuselage(c):
            return None   # buried in the fuselage: the wing runs right across the top of it
        cf = 0.5 * (chord_frac[j] + chord_frac[j + 1])
        if cf < 0.045 and abs(c[0]) > 2.6:
            return "boot"
        return "belly" if n[1] < -0.3 else "hull"

    b.grid(W, TW, wing_mat, outward=wing_out)
    for side in (0, -1):
        ring = W[side]
        b.fan("hull", list(ring), ring.mean(axis=0), (np.sign(ring[0, 0]), 0, 0))

    # The wing-root fairing: the skin swept up from the fuselage's shoulders to the underside of the wing along its
    # root, and faired down onto the hump ahead of and behind it, so the wing is plainly built into the airframe
    # rather than resting on it.
    le0, te0 = wing_le(0.0), wing_te(0.0)
    FRONT, BACK, HALF = 1.8, 2.6, 2.35
    zs_f = np.linspace(le0 - FRONT, te0 + BACK, 44)
    us = np.linspace(-1, 1, 41)

    def fair_height(z):
        low = wing_root_lower(z)
        if low is not None:
            return low + 0.05
        if z < le0:
            k = smoothstep(le0 - FRONT, le0, z)
            return float(f_top(z)) + (WING_Y - 0.1 - float(f_top(z))) * float(k)
        k = smoothstep(te0, te0 + BACK, z)
        end = wing_root_lower(te0) + 0.05
        return end + (float(f_top(z)) - end) * float(k)

    FP = np.zeros((len(zs_f), len(us), 3))
    for i, z in enumerate(zs_f):
        target = fair_height(z)
        for j, u in enumerate(us):
            x = u * HALF
            skin = fuselage_top_at(x, z)
            k = 1 - float(smoothstep(1.3, HALF, abs(x)))
            FP[i, j] = (x, max(skin, skin + (target - skin) * k), z)

    def fair_out(Q):
        z = Q[..., 2]
        return Q - np.stack([np.zeros_like(z), (f_top(z) + f_bot(z)) * 0.5, z], axis=-1)

    def fair_mat(i, j, c, n):
        # Only where it stands proud of the fuselage: elsewhere the fuselage's own skin shows.
        skin = fuselage_top_at(c[0], c[2])
        return "hull" if skin is not None and c[1] > skin + 0.015 else None

    b.grid(FP, arc_uv(FP, zs_f), fair_mat, outward=fair_out)

    # Fin, with its swept leading edge, and a dorsal fillet blending it into the spine.
    sym = naca(25, 1.0)
    ys = np.unique(np.round(np.concatenate([np.linspace(1.5, 8.55, 26), [8.05, 8.75, 8.88, 8.92]]), 4))
    rows = []
    for y in ys:
        le = 9.0 + (y - 2.3) * 0.62
        chord = 7.6 - (y - 2.3) * 0.66
        tip = 1.0 if y <= 8.55 else math.sqrt(max(0.0, 1 - ((y - 8.55) / 0.38) ** 2))
        s = naca(25, 0.115 * max(tip, 0.05))
        zc = le + s[:, 0] * chord
        xc = s[:, 1] * chord
        rows.append(np.stack([xc, np.full_like(zc, y), zc], axis=-1))
    F = np.array(rows)
    TF = arc_uv(F, ys)

    def fin_mat(i, j, c, n):
        cf = 0.5 * (sym[j, 0] + sym[j + 1, 0])
        if c[1] > 8.05:
            return "accent"
        if cf < 0.04 and c[1] > 2.9:
            return "boot"
        return "hull"

    b.grid(F, TF, fin_mat, outward=wing_out)
    b.fan("accent", list(F[-1]), F[-1].mean(axis=0), (0, 1, 0))
    rows = []
    ysd = np.linspace(1.9, 3.45, 8)
    for y in ysd:
        t = (y - 1.9) / 1.55
        le = 5.6 + t * 3.75
        te = 10.6
        s = naca(25, 0.16 * (1 - 0.55 * t))
        zc = le + s[:, 0] * (te - le)
        xc = s[:, 1] * (te - le) * max(0.0, 1 - t) ** 0.5 * 0.9 + s[:, 1] * 0.6
        rows.append(np.stack([xc, np.full_like(zc, y), zc], axis=-1))
    D = np.array(rows)
    b.grid(D, arc_uv(D, ysd), lambda i, j, c, n: "hull", outward=wing_out)

    # Tailplane.
    xs_h = np.unique(np.round(np.concatenate([np.linspace(-7.4, 7.4, 25), [-7.6, -7.68, 7.6, 7.68]]), 4))
    rows = []
    for x in xs_h:
        ax = abs(x)
        le = 12.3 + ax * 0.26
        chord = 4.5 - ax * 0.28
        tip = 1.0 if ax <= 7.4 else math.sqrt(max(0.0, 1 - ((ax - 7.4) / 0.3) ** 2))
        s = naca(25, 0.11 * max(tip, 0.05))
        zc = le + s[:, 0] * chord
        yc = 2.0 + s[:, 1] * chord
        rows.append(np.stack([np.full_like(zc, x), yc, zc], axis=-1))
    H = np.array(rows)

    def stab_mat(i, j, c, n):
        if abs(c[0]) < 0.8:
            return None
        cf = 0.5 * (sym[j, 0] + sym[j + 1, 0])
        if cf < 0.04 and abs(c[0]) > 1.6:
            return "boot"
        return "belly" if n[1] < -0.3 else "hull"

    b.grid(H, arc_uv(H, xs_h), stab_mat, outward=wing_out)
    for side in (0, -1):
        b.fan("hull", list(H[side]), H[side].mean(axis=0), (np.sign(H[side][0, 0]), 0, 0))

    # Engines: nacelles slung under the wing, a chin intake under each, an exhaust on the outboard side.
    hubs = []
    for ex in ENGINES:
        for s in (-1, 1):
            x = s * ex
            zf = wing_le(x) - PROP_AHEAD
            zb = wing_te(x) + 1.1
            L = zb - zf
            ya = nacelle_axis(x)
            hubs.append((x, ya, zf))
            prof_t = [0, 0.08, 0.25, 0.45, 0.7, 0.9, 1.0]
            frx = pchip(prof_t, [0.52, 0.66, 0.75, 0.75, 0.64, 0.42, 0.12])
            fry = pchip(prof_t, [0.55, 0.80, 1.00, 1.00, 0.85, 0.55, 0.20])
            fcy = pchip(prof_t, [0.0, 0.0, 0.0, 0.0, -0.05, 0.0, 0.10])
            zz = zf + L * (1 - np.cos(np.linspace(0, math.pi, 34))) * 0.5
            Q = pod(b, zz, lambda t, x=x: x + 0 * t, lambda t, ya=ya: ya + fcy(t), frx, fry, 32, 0.92,
                    lambda c, n: "belly" if n[1] < -0.6 else "hull", cap_front="metal")
            # Chin intake.
            zi0 = zf + 0.42
            pod(b, np.linspace(zi0, zi0 + 3.0, 14), lambda t, x=x: x + 0 * t, lambda t, ya=ya: ya - 0.72 + 0.3 * t,
                lambda t: 0.30 * (1 - 0.55 * t**2), lambda t: 0.25 * (1 - 0.6 * t**2), 20, 0.85,
                lambda c, n: "belly" if n[1] < -0.5 else "hull", cap_front="soot")
            # Exhaust stack on the outboard side, angled slightly out.
            ez = wing_le(x) - 0.35
            pod(b, np.linspace(ez, ez + 1.0, 6), lambda t, x=x, s=s: x + s * (0.56 + 0.12 * t), lambda t, ya=ya: ya + 0.42 + 0.03 * t,
                lambda t: 0.19 + 0 * t, lambda t: 0.19 + 0 * t, 16, 1.0, lambda c, n: "metal", cap_back="soot")

    # Decals: glass, doors, the propeller warning stripe.
    decals(b)

    return b, hubs


def ends(t, k):
    """1 in the middle of a pod, rounding off to 0 at both ends over the fraction k."""
    t = np.asarray(t, float)
    a = np.clip(t / k, 0, 1)
    c = np.clip((1 - t) / k, 0, 1)
    return np.sqrt(np.clip(1 - (1 - a) ** 2, 0, 1)) * np.sqrt(np.clip(1 - (1 - c) ** 2, 0, 1))


def pod(b, zs, fx, fy, frx, fry, M, p, mat_fn, cap_front=None, cap_back=None):
    """A body of revolution-ish along z: elliptic (superellipse power p) sections, centre (fx(t), fy(t)), radii
    frx(t), fry(t), t from 0 at the front to 1 at the back."""
    zs = np.asarray(zs, float)
    t = (zs - zs[0]) / (zs[-1] - zs[0])
    ang = math.pi + np.arange(M) * 2 * math.pi / M
    full = lambda f: np.broadcast_to(np.asarray(f(t), float), t.shape).copy()
    cx, cy = full(fx), full(fy)
    rx, ry = np.maximum(full(frx), 1e-3), np.maximum(full(fry), 1e-3)
    X = cx[:, None] + rx[:, None] * spow(np.sin(ang)[None, :], p)
    Y = cy[:, None] + ry[:, None] * spow(np.cos(ang)[None, :], p)
    Z = np.repeat(zs[:, None], M, axis=1)
    P = np.stack([X, Y, Z], axis=-1)
    Pw = np.concatenate([P, P[:, :1]], axis=1)
    T = arc_uv(Pw, zs)
    centres = np.stack([cx, cy, zs], axis=-1)[:, None, :]
    b.grid(P, T, lambda i, j, c, n: mat_fn(c, n), wrap=True, outward=lambda Q: Q - centres)
    if cap_front:
        b.fan(cap_front, list(P[0]), centres[0, 0], (0, 0, -1))
    if cap_back:
        b.fan(cap_back, list(P[-1]), centres[-1, 0], (0, 0, 1))
    return P


def decal(b, mat, corners, n=6, lift=0.035, mirror=True):
    """A patch of the fuselage skin between four (z, phi) corners, lifted off it. Mirrored to port as well."""
    corners = np.asarray(corners, float)
    s = np.linspace(0, 1, n)
    a, c = np.meshgrid(s, s, indexing="ij")
    zp = ((1 - a) * (1 - c))[..., None] * corners[0] + (a * (1 - c))[..., None] * corners[1] + (a * c)[..., None] * corners[2] + ((1 - a) * c)[..., None] * corners[3]
    for side in ((1, -1) if mirror else (1,)):
        z, phi = zp[..., 0], zp[..., 1] * side
        P = fuselage_point(z, phi) + fuselage_normal(z, phi) * lift
        T = np.stack([a, c], axis=-1)
        nrm = fuselage_normal(z, phi)
        b.grid(P, T, lambda i, j, cc, nn: mat, outward=lambda Q, nrm=nrm: nrm, occluder=False)


def frame(b, mat, z0, z1, p0, p1, w=0.045, mirror=True):
    """A thin outline round a door: four strips."""
    pw = w / 2.2
    decal(b, mat, [(z0, p0), (z1, p0), (z1, p0 + pw), (z0, p0 + pw)], n=3, mirror=mirror)
    decal(b, mat, [(z0, p1 - pw), (z1, p1 - pw), (z1, p1), (z0, p1)], n=3, mirror=mirror)
    decal(b, mat, [(z0, p0), (z0 + w, p0), (z0 + w, p1), (z0, p1)], n=3, mirror=mirror)
    decal(b, mat, [(z1 - w, p0), (z1, p0), (z1, p1), (z1 - w, p1)], n=3, mirror=mirror)


def decals(b):
    # Windscreen: two big front panes, two side panes slanting back, and eyebrow windows above.
    decal(b, "glass", [(-15.62, 0.035), (-14.62, 0.035), (-14.56, 0.40), (-15.50, 0.44)])
    decal(b, "glass", [(-15.42, 0.50), (-14.52, 0.47), (-14.36, 0.92), (-15.12, 1.02)])
    decal(b, "glass", [(-14.50, 0.04), (-14.12, 0.04), (-14.10, 0.30), (-14.46, 0.33)], n=4)
    decal(b, "glass", [(-15.05, 1.10), (-14.45, 1.02), (-14.40, 1.30), (-14.98, 1.36)], n=4)
    # Cabin windows down the sides.
    for z in (-11.5, -9.2, -3.1, 0.4, 3.0, 9.0):
        decal(b, "glass", [(z - 0.17, 1.25), (z + 0.17, 1.25), (z + 0.17, 1.40), (z - 0.17, 1.40)], n=3)
    # Paratroop doors just ahead of the ramp, each with its window.
    frame(b, "seam", 3.9, 4.9, 1.32, 2.06)
    decal(b, "glass", [(4.22, 1.42), (4.58, 1.42), (4.58, 1.56), (4.22, 1.56)], n=3)
    # Crew door, port side forward.
    frame(b, "seam", -12.55, -11.65, 1.55, 2.28, mirror=False)
    decal(b, "glass", [(-12.28, 1.62), (-11.92, 1.62), (-11.92, 1.76), (-12.28, 1.76)], n=3, mirror=False)
    # Propeller warning stripe on both sides, in line with the inboard props.
    zp = wing_le(ENGINES[0]) - PROP_AHEAD - 0.18
    decal(b, "stripe", [(zp - 0.16, 0.62), (zp + 0.16, 0.62), (zp + 0.16, 2.3), (zp - 0.16, 2.3)], n=8)


# ------------------------------------------------------------------------------------------------ propeller
def build_prop():
    b = Builder()
    # Spinner, along +Y.
    prof = [(0.50, -0.30), (0.51, -0.05), (0.50, 0.15), (0.46, 0.38), (0.38, 0.62), (0.26, 0.84), (0.12, 0.98), (0.0, 1.03)]
    M = 32
    ang = np.arange(M) * 2 * math.pi / M
    rows = []
    for r, y in prof:
        rows.append(np.stack([r * np.cos(ang), np.full(M, y), r * np.sin(ang)], axis=-1))
    S = np.array(rows)
    S[-1] = np.array([0.0, prof[-1][1], 0.0])
    Sw = np.concatenate([S, S[:, :1]], axis=1)
    b.grid(S, arc_uv(Sw, [p[1] for p in prof]), lambda i, j, c, n: "spinner", wrap=True,
           outward=lambda Q: Q * np.array([1, 0, 1]))
    b.fan("spinner", list(S[0]), np.array([0, -0.30, 0]), (0, -1, 0))
    # Six scimitar blades.
    nb = 6
    rs = np.linspace(0.40, PROP_R, 22)
    sec = naca(13, 1.0, 0.03)
    for k in range(nb):
        a = k * 2 * math.pi / nb
        er = np.array([math.cos(a), 0, math.sin(a)])
        et = np.array([-math.sin(a), 0, math.cos(a)])
        ea = np.array([0, 1, 0])
        rows, uvs = [], []
        for r in rs:
            t = (r - rs[0]) / (rs[-1] - rs[0])
            chord = 0.28 + 0.24 * math.sin(math.pi * min(1.0, t * 1.1))
            if t > 0.96:
                chord *= math.sqrt(max(0.05, 1 - ((t - 0.96) / 0.04) ** 2))
            thick = 0.14 - 0.10 * t
            beta = math.radians(58 - 38 * t)
            sweep = 0.30 * t**2
            cd = math.cos(beta) * et + math.sin(beta) * ea
            td = -math.sin(beta) * et + math.cos(beta) * ea
            cx = (sec[:, 0] - 0.35) * chord
            ty = sec[:, 1] * chord * thick
            pts = r * er + 0.15 * ea - sweep * et + cx[:, None] * cd + ty[:, None] * td
            rows.append(pts)
            uvs.append(np.stack([sec[:, 0], np.full(len(sec), t)], axis=-1))
        Bl = np.array(rows)
        mid = (rs[:, None, None] * er + 0.15 * ea)

        b.grid(Bl, np.array(uvs), lambda i, j, c, n: "blade", outward=lambda Q, er=er, mid=mid: Q - (np.sum(Q * er, axis=-1, keepdims=True) * er + 0.15 * ea))
    return b


# ------------------------------------------------------------------------------------------------ occlusion
def sky_visibility(parts, rays=40, reach=9.0):
    """Ray traced: the share of each vertex's sky (cosine weighted, within reach) not blocked by the airframe."""
    verts, polys = [], []
    for mat, d in parts.items():
        base = len(verts)
        occ = d["occ"]
        verts.extend(map(tuple, d["P"].tolist()))
        I = d["I"].reshape(-1, 3)
        keep = occ[I].all(axis=1)
        polys.extend((I[keep] + base).tolist())
    tree = BVHTree.FromPolygons(verts, polys, all_triangles=True)
    rng = np.random.default_rng(7)
    # Cosine-weighted hemisphere directions about +Z, stratified.
    u1 = (np.arange(rays) + rng.random(rays)) / rays
    u2 = rng.permutation(rays) / rays + rng.random(rays) / rays
    rr, th = np.sqrt(u1), 2 * math.pi * u2
    local = np.stack([rr * np.cos(th), rr * np.sin(th), np.sqrt(1 - u1)], axis=-1)
    for mat, d in parts.items():
        out = np.ones(len(d["P"]), np.float32)
        for k, (p, n) in enumerate(zip(d["P"], d["N"])):
            n = n / max(np.linalg.norm(n), 1e-9)
            t = np.cross(n, [0, 0, 1] if abs(n[2]) < 0.9 else [1, 0, 0])
            t /= np.linalg.norm(t)
            bt = np.cross(n, t)
            dirs = local[:, :1] * t + local[:, 1:2] * bt + local[:, 2:3] * n
            o = Vector((p + n * 0.03).tolist())
            hit = 0
            for dv in dirs:
                if tree.ray_cast(o, Vector(dv.tolist()), reach)[0] is not None:
                    hit += 1
            out[k] = 1 - hit / rays
        d["AO"] = np.clip(0.2 + 0.8 * out, 0, 1).astype(np.float32)
        print(f"  sky visibility: {mat} ({len(out)} vertices)", flush=True)


# ------------------------------------------------------------------------------------------------ textures
def save_jpeg(a, path, quality=92):
    """Rows top first, values stored as they are."""
    h, w = a.shape[:2]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(a[..., :3], 0, 1)
    img = bpy.data.images.new(os.path.basename(path), w, h, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(rgba[::-1].ravel())
    img.filepath_raw = path
    img.file_format = "JPEG"
    img.save(filepath=path, quality=quality)
    bpy.data.images.remove(img)


def tile_noise(size, sx, sy, seed):
    """Tileable gaussian-filtered noise, unit deviation. sx, sy: blur in pixels along columns (u) and rows (v)."""
    rng = np.random.default_rng(seed)
    w = rng.standard_normal((size, size))
    f = np.fft.fftfreq(size)
    fv, fu = np.meshgrid(f, f, indexing="ij")
    g = np.exp(-2 * math.pi**2 * ((sx * fu) ** 2 + (sy * fv) ** 2))
    n = np.real(np.fft.ifft2(np.fft.fft2(w) * g))
    return (n - n.mean()) / (n.std() + 1e-9)


def panel_maps(size=1024):
    """Height, seam and rivet masks for 4 m of skin: rows run round the fuselage (v), columns along it (u)."""
    ppm = size / TILE
    u = (np.arange(size) + 0.5) / ppm
    v = (np.arange(size) + 0.5) / ppm
    V, U = np.meshgrid(v, u, indexing="ij")

    def line_dist(coord, at):
        d = np.full(coord.shape, 1e9)
        for a in at:
            dd = np.abs(((coord - a + TILE / 2) % TILE) - TILE / 2)
            d = np.minimum(d, dd)
        return d * ppm   # pixels

    seam_u = [0.0, 1.9]           # seams across the skin (constant u)
    seam_v = [0.0, 1.15, 2.55]    # seams along it (constant v)
    du, dv = line_dist(U, seam_u), line_dist(V, seam_v)
    groove = np.maximum(np.exp(-(du / 1.1) ** 2), np.exp(-(dv / 1.1) ** 2))
    # Access hatches.
    for (u0, u1, v0, v1) in ((2.55, 3.15, 1.45, 1.85), (0.35, 0.75, 3.05, 3.35), (3.35, 3.7, 0.3, 0.55)):
        inside_u = (U > u0) & (U < u1)
        inside_v = (V > v0) & (V < v1)
        e = np.minimum(np.minimum(np.abs(U - u0), np.abs(U - u1)) * ppm, 1e9)
        f = np.minimum(np.abs(V - v0), np.abs(V - v1)) * ppm
        groove = np.maximum(groove, np.where(inside_v, np.exp(-(e / 0.9) ** 2), 0))
        groove = np.maximum(groove, np.where(inside_u, np.exp(-(f / 0.9) ** 2), 0))
    # Rivets: rows beside each seam and along the frames between them.
    rivet = np.zeros((size, size))
    pitch = 0.055
    def rivet_rows(coord, other, at, offsets):
        out = np.zeros_like(coord)
        for a in at:
            for o in offsets:
                dline = np.abs(((coord - a - o + TILE / 2) % TILE) - TILE / 2) * ppm
                dalong = np.abs(((other + pitch / 2) % pitch) - pitch / 2) * ppm
                out = np.maximum(out, np.exp(-((dline**2 + dalong**2) / 1.1)))
        return out
    rivet = np.maximum(rivet, rivet_rows(U, V, seam_u, (-0.03, 0.03)))
    rivet = np.maximum(rivet, rivet_rows(U, V, [0.95, 2.85], (0.0,)))
    rivet = np.maximum(rivet, rivet_rows(V, U, seam_v, (-0.03, 0.03)))
    # A tone for each panel, the way repainted panels never quite match.
    rng = np.random.default_rng(3)
    cu = np.searchsorted(np.array(seam_u + [TILE]), U % TILE, side="right")
    cv = np.searchsorted(np.array(seam_v + [TILE]), V % TILE, side="right")
    tones = rng.normal(0, 1, (8, 8))
    tone = tones[cu % 8, cv % 8]
    return groove, rivet, tone


def normal_from_height(h, strength):
    dhdu = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
    dhdv = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
    n = np.stack([-dhdu * strength, -dhdv * strength, np.ones_like(h)], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def paint_textures(directory):
    os.makedirs(directory, exist_ok=True)
    size = 1024
    groove, rivet, tone = panel_maps(size)
    mottle = tile_noise(size, 40, 40, 11) * 0.7 + tile_noise(size, 9, 9, 12) * 0.3
    streak = tile_noise(size, 90, 7, 13)            # grime drawn aft by the slipstream
    height = -groove * 1.0 + rivet * 0.45 + tile_noise(size, 30, 30, 14) * 0.15
    nrm = normal_from_height(height, 1.3)
    save_jpeg(nrm, os.path.join(directory, "panel_normal.jpg"))
    rough = 0.58 + 0.06 * mottle + 0.1 * groove + 0.05 * np.clip(streak, 0, None)
    orm = np.stack([1 - 0.35 * groove, np.clip(rough, 0, 1), np.full_like(rough, 0.08)], axis=-1)
    save_jpeg(orm, os.path.join(directory, "panel_orm.jpg"))

    def paint(name, rgb, dirt=1.0, tone_amt=0.018):
        base = np.array(rgb, float)
        shade = 1 + 0.03 * mottle + tone_amt * tone - 0.28 * groove + 0.05 * rivet - 0.025 * dirt * np.clip(streak - 0.5, 0, None)
        save_jpeg(base[None, None, :] * shade[..., None], os.path.join(directory, name + "_albedo.jpg"))

    paint("hull", (0.40, 0.43, 0.46))
    paint("belly", (0.55, 0.585, 0.62), dirt=0.8, tone_amt=0.012)
    paint("hold", (0.20, 0.21, 0.19), dirt=0.5, tone_amt=0.04)
    # Ramp deck: dark non-slip with a yellow edge line at each side.
    grit = tile_noise(512, 1.2, 1.2, 21)
    deck = np.array([0.24, 0.24, 0.235])[None, None, :] * (1 + 0.12 * grit[..., None])
    # Yellow lines along the ramp's edges (x = +-1.5 m, so u = 0.375 and 0.625 of the 4 m tile).
    u = (np.arange(512) + 0.5) / 512
    edge = ((np.abs(u - 0.38) < 0.012) | (np.abs(u - 0.62) < 0.012))[None, :, None]
    deck = np.where(edge, np.array([0.85, 0.65, 0.1]), deck)
    save_jpeg(deck, os.path.join(directory, "ramp_albedo.jpg"))
    save_jpeg(normal_from_height(grit, 0.8), os.path.join(directory, "ramp_normal.jpg"))
    save_jpeg(np.stack([np.ones_like(grit), 0.85 + 0.05 * grit, np.zeros_like(grit)], axis=-1), os.path.join(directory, "ramp_orm.jpg"))
    # Plain finishes: (albedo sRGB, roughness, metalness).
    plain = {
        "radome": ((0.17, 0.18, 0.19), 0.5, 0.0),
        "boot": ((0.075, 0.077, 0.08), 0.75, 0.0),
        "glass": ((0.03, 0.04, 0.05), 0.05, 0.0),
        "seam": ((0.12, 0.13, 0.14), 0.7, 0.0),
        "stripe": ((0.62, 0.08, 0.06), 0.5, 0.0),
        "accent": ((0.93, 0.52, 0.10), 0.45, 0.0),
        "metal": ((0.42, 0.41, 0.40), 0.42, 0.85),
        "soot": ((0.025, 0.024, 0.022), 0.95, 0.0),
        "spinner": ((0.58, 0.60, 0.61), 0.35, 0.0),
    }
    for name, (rgb, r, m) in plain.items():
        n = tile_noise(64, 6, 6, sum(map(ord, name)))
        save_jpeg(np.array(rgb)[None, None, :] * (1 + 0.025 * n[..., None]), os.path.join(directory, name + "_albedo.jpg"))
        save_jpeg(np.stack([np.ones_like(n), np.full_like(n, r), np.full_like(n, m)], axis=-1), os.path.join(directory, name + "_orm.jpg"))
    # Blades: matt black with yellow tips. Rows run from root (top) to tip (bottom).
    h, w = 256, 32
    t = (np.arange(h) + 0.5) / h
    col = np.where(t[:, None, None] > 0.93, np.array([0.92, 0.70, 0.08]), np.array([0.05, 0.05, 0.055]))
    col = np.broadcast_to(col, (h, w, 3))
    save_jpeg(col, os.path.join(directory, "blade_albedo.jpg"))
    rr = np.where(t > 0.93, 0.5, 0.65)[:, None] * np.ones((1, w))
    save_jpeg(np.stack([np.ones_like(rr), rr, np.zeros_like(rr)], axis=-1), os.path.join(directory, "blade_orm.jpg"))


MATERIALS = {
    # name: (albedo file, orm file, normal file or None)
    "hull": ("hull_albedo.jpg", "panel_orm.jpg", "panel_normal.jpg"),
    "belly": ("belly_albedo.jpg", "panel_orm.jpg", "panel_normal.jpg"),
    "hold": ("hold_albedo.jpg", "panel_orm.jpg", "panel_normal.jpg"),
    "ramp": ("ramp_albedo.jpg", "ramp_orm.jpg", "ramp_normal.jpg"),
    "blade": ("blade_albedo.jpg", "blade_orm.jpg", None),
}
for _n in ("radome", "boot", "glass", "seam", "stripe", "accent", "metal", "soot", "spinner"):
    MATERIALS[_n] = (f"{_n}_albedo.jpg", f"{_n}_orm.jpg", None)


# ------------------------------------------------------------------------------------------------ glTF
def write_gltf(name, parts, tex_prefix):
    directory = os.path.join(MODELS, name)
    os.makedirs(directory, exist_ok=True)
    binary = bytearray()
    views, accessors, primitives, materials, textures, images = [], [], [], [], [], []

    def add(data, ctype, type_name, minmax=False):
        raw = data.tobytes()
        while len(binary) % 4:
            binary.append(0)
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": len(raw)})
        binary.extend(raw)
        acc = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(data), "type": type_name}
        if minmax:
            acc["min"] = [float(x) for x in data.min(axis=0)]
            acc["max"] = [float(x) for x in data.max(axis=0)]
        accessors.append(acc)
        return len(accessors) - 1

    def tex(fname):
        images.append({"uri": tex_prefix + fname})
        textures.append({"source": len(images) - 1})
        return len(textures) - 1

    for i, (mat, d) in enumerate(sorted(parts.items())):
        albedo, ormf, normal = MATERIALS[mat]
        m = {"name": mat, "pbrMetallicRoughness": {"baseColorTexture": {"index": tex(albedo)}, "metallicRoughnessTexture": {"index": tex(ormf)},
                                                   "metallicFactor": 1.0, "roughnessFactor": 1.0}}
        if normal:
            m["normalTexture"] = {"index": tex(normal)}
        materials.append(m)
        attrs = {"POSITION": add(d["P"], 5126, "VEC3", True), "NORMAL": add(d["N"], 5126, "VEC3"), "TEXCOORD_0": add(d["T"], 5126, "VEC2")}
        if "AO" in d:
            attrs["_AO"] = add(d["AO"], 5126, "SCALAR")
        primitives.append({"attributes": attrs, "indices": add(d["I"], 5125, "SCALAR"), "material": i})
    with open(os.path.join(directory, name + ".bin"), "wb") as f:
        f.write(binary)
    gltf = {
        "asset": {"version": "2.0", "generator": "Slipstream Tools/blender/build_dropship.py", "copyright": "CC0 1.0, made for Slipstream"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"name": name, "primitives": primitives}],
        "materials": materials, "textures": textures, "images": images,
        "buffers": [{"uri": name + ".bin", "byteLength": len(binary)}], "bufferViews": views, "accessors": accessors,
    }
    with open(os.path.join(directory, name + ".gltf"), "w") as f:
        json.dump(gltf, f, indent=1)


def pad_about_origin(parts, mat):
    """Two zero-area triangles at the far corners, so the bounds are centred on the origin."""
    allp = np.concatenate([d["P"] for d in parts.values()])
    ext = np.abs(allp).max(axis=0)
    d = parts[mat]
    base = len(d["P"])
    pts = np.array([[-ext[0], -ext[1], -ext[2]], [ext[0], -ext[1], -ext[2]], [0, -ext[1], -ext[2]],
                    [ext[0], ext[1], ext[2]], [-ext[0], ext[1], ext[2]], [0, ext[1], ext[2]]], np.float32)
    d["P"] = np.concatenate([d["P"], pts])
    d["N"] = np.concatenate([d["N"], np.tile(np.array([[0, 1, 0]], np.float32), (6, 1))])
    d["T"] = np.concatenate([d["T"], np.zeros((6, 2), np.float32)])
    if "AO" in d:
        d["AO"] = np.concatenate([d["AO"], np.ones(6, np.float32)])
    d["I"] = np.concatenate([d["I"], np.arange(base, base + 6, dtype=np.uint32)])


def main():
    ship_dir = os.path.join(MODELS, "dropship")
    tex_dir = os.path.join(ship_dir, "textures")
    for folder in (ship_dir, os.path.join(MODELS, "dropship_prop")):
        if os.path.isdir(folder):
            for root, _dirs, files in os.walk(folder):
                for f in files:
                    os.remove(os.path.join(root, f))
    paint_textures(tex_dir)
    print("textures painted", flush=True)

    b, hubs = build_airframe()
    parts = b.arrays()
    sky_visibility(parts)
    tris = sum(len(d["I"]) for d in parts.values()) // 3
    allp = np.concatenate([d["P"] for d in parts.values()])
    pad_about_origin(parts, "hull")
    write_gltf("dropship", parts, "textures/")
    print(f"[dropship] {tris} triangles, {sum(len(d['P']) for d in parts.values())} vertices, bounds {allp.min(axis=0).round(2)} .. {allp.max(axis=0).round(2)}")

    pb = build_prop()
    pparts = pb.arrays()
    ptris = sum(len(d["I"]) for d in pparts.values()) // 3
    pad_about_origin(pparts, "spinner")
    write_gltf("dropship_prop", pparts, "../dropship/textures/")
    print(f"[dropship_prop] {ptris} triangles")
    print("hubs:")
    for x, y, z in sorted(hubs):
        print(f"  float3({x:.3f}, {y:.3f}, {z:.3f}),")


# Imported by build_bomber.py for its helpers, it builds nothing.
if __name__ == "__main__":
    main()
