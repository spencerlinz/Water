#!/usr/bin/env python3
"""Makes the two shoulder weapons a soldier carries against the mechs, and what they fire.

    rocket_launcher    a reusable 84 mm recoilless rifle: an olive tube flared into a steel venturi at the back, a
                       ribbed rubber grip wrap and a shoulder pad behind, a pistol grip and trigger under the front
                       third, a vertical front grip ahead of it, and a boxy electronic sight centred on top with dark
                       lenses front and back. The bore is a dark recess with a round's warhead seated in it.
    grenade_launcher   a six-shot revolver 40 mm grenade launcher: a fluted drum with a round in every chamber, a short
                       barrel in a railed handguard, pistol grip and trigger, a vertical foregrip, a collapsible stock
                       and a small open-tube reflex sight centred on the top rail.
    rocket_projectile  the 84 mm round in flight: probe-nosed warhead, motor and six flip-out fins
    launcher_grenade   the 40 mm grenade in flight

Usage: python3 -I Tools/build_launchers.py <project root> [model ...]     (no models named: all four)

Metres; each bore runs along +X (muzzle forward), +Y is up, and the guns are symmetric about z = 0 but for small details
(the gun's left side is -Z). The game's loader moves every model so that its XZ middle is at the origin and its lowest
point at y = 0, so the script ends by printing, for each gun, the points the game needs measured from the vertices as
written and then moved that way: the pistol grip and its axis, the front grip, the muzzle and bore radius, the sight's
rear and front lenses, the butt, and the bounds.

Each model gets one texture atlas (albedo + occlusion/roughness/metalness): every flat face, bevel and turned band has
its own patch of it at one texel density, painted per texel from where it is on the model: worn edges down to bare
metal, scuffed polymer, stippled and ribbed grips, stencilled markings, grime in the crevices from occlusion baked
against the model itself. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
PAD = 4


def lin(r, g, b):
    return np.array([(c / 255.0) ** 2.2 for c in (r, g, b)])


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0, 0], [0, c, -s, 0], [0, s, c, 0], [0, 0, 0, 1]])


def apply(m, pts):
    pts = np.asarray(pts, dtype=np.float64)
    return pts @ m[:3, :3].T + m[:3, 3]


# MARK: materials

MATS = {
    #             albedo (sRGB)       rough  metal
    "olive":     (lin(86, 88, 62), 0.6, 0.0),     # the launcher tube's olive paint
    "polymer":   (lin(36, 37, 36), 0.66, 0.0),    # black grips and furniture
    "sightbody": (lin(62, 64, 56), 0.58, 0.0),    # the fire-control sight's grey-green housing
    "polymer_od": (lin(70, 74, 56), 0.62, 0.0),   # olive-drab polymer stock and grips
    "steel":     (lin(62, 64, 66), 0.42, 0.85),   # phosphated steel: venturi, barrel, clamps
    "anodized":  (lin(34, 35, 37), 0.45, 0.3),    # black anodised aluminium frame and rails
    "rubber":    (lin(26, 26, 25), 0.88, 0.0),
    "lens":      (lin(20, 24, 44), 0.04, 0.0),    # coated optics, a violet-blue cast
    "dark":      (lin(12, 12, 12), 0.9, 0.0),     # recesses
    "bore":      (lin(30, 30, 31), 0.5, 0.7),     # the inside of a barrel
    "warhead":   (lin(80, 84, 58), 0.5, 0.0),     # olive drab ammunition paint
    "yellow":    (lin(206, 168, 40), 0.55, 0.0),  # ammunition marking band
    "gold":      (lin(178, 146, 70), 0.42, 0.0),  # the 40 mm round's painted ogive
    "motor":     (lin(104, 106, 98), 0.5, 0.2),   # the rocket motor's grey case
    "alu":       (lin(176, 176, 180), 0.32, 1.0),
    "copper":    (lin(186, 112, 72), 0.35, 1.0),
}
MAT_NAMES = list(MATS)
PAINTED = ("olive", "warhead", "yellow", "gold", "motor")
SCUFFS = ("polymer", "polymer_od", "sightbody", "rubber")
BARE = lin(132, 132, 128)
BRIGHT_ALU = lin(150, 152, 156)
STENCIL = lin(214, 206, 176)
BLACK = lin(22, 22, 20)
YELLOW = lin(206, 168, 40)
GRIME = lin(34, 31, 26)


# MARK: geometry
#
# A model is a list of charts. A chart is one flat polygon or one turned band: its own vertices, normals and 2D layout
# in metres. Charts share no vertices, so their edges are hard; within a band the normals are smooth.

class Chart:
    def __init__(self, mat, pos, nrm, loc, tris, edges, kind, tags, frame):
        self.mat, self.pos, self.nrm, self.loc, self.tris = mat, pos, nrm, loc, tris
        self.edges, self.kind, self.tags, self.frame = edges, kind, tags, frame
        self.band = None


class Mesh:
    def __init__(self):
        self.charts = []

    def add(self, mat, pos, nrm, loc, tris, edges, kind="face", tags=None, frame=None):
        pos = np.asarray(pos, dtype=np.float64)
        nrm = np.asarray(nrm, dtype=np.float64)
        nrm = nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
        tris = np.asarray(tris, dtype=np.int64).reshape(-1, 3)
        # Every triangle wound counter-clockwise seen from the side its normals face; slivers with no area dropped.
        a, b, c = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
        g = np.cross(b - a, c - a)
        area = np.linalg.norm(g, axis=1)
        facing = np.einsum("ij,ij->i", g, nrm[tris].sum(1))
        tris = np.where((facing < 0)[:, None], tris[:, [0, 2, 1]], tris)[area > 1e-12]
        if len(tris) == 0:
            return None
        assert mat in MATS, mat
        ch = Chart(mat, pos, nrm, np.asarray(loc, dtype=np.float64), tris, edges, kind, dict(tags or {}), frame)
        self.charts.append(ch)
        return ch


def newell(pts):
    n = np.zeros(3)
    for i in range(len(pts)):
        n += np.cross(pts[i], pts[(i + 1) % len(pts)])
    return n


def plane_frame(n):
    """Across a face: V is up (or forward, on a level face), U to the right as seen from outside."""
    n = unit(n)
    up = np.array([0.0, 1.0, 0.0]) if abs(n[1]) < 0.9 else np.array([-1.0, 0.0, 0.0])
    v = unit(up - n * np.dot(up, n))
    return np.cross(v, n), v


def planar(m, pts, tris, mat, outward, kind="face", tags=None, edge_loops=None):
    """A flat piece with its own triangles. `edge_loops`: lists of point indices whose consecutive pairs are real edges."""
    pts = np.asarray(pts, dtype=np.float64)
    n = unit(outward)
    u, v = plane_frame(n)
    c = pts.mean(0)
    loc = np.stack([(pts - c) @ u, (pts - c) @ v], 1)
    edges = []
    for loop in edge_loops or []:
        for i in range(len(loop) - 1):
            edges.append((loc[loop[i]], loc[loop[i + 1]]))
    m.add(mat, pts, np.repeat(n[None], len(pts), 0), loc, tris, edges, kind, tags, (c, u, v))


def polygon(m, pts, mat, outward=None, kind="face", tags=None):
    """A flat convex polygon, its normal turned to `outward`, every side of it a real edge."""
    pts = np.asarray(pts, dtype=np.float64)
    n = newell(pts)
    if np.linalg.norm(n) < 1e-14:
        return
    if outward is not None and np.dot(n, outward) < 0:
        pts, n = pts[::-1], -n
    k = len(pts)
    planar(m, pts, [(0, i, i + 1) for i in range(1, k - 1)], mat, n, kind, tags, [list(range(k)) + [0]])


FACE_CYCLES = {"-x": (0, 4, 6, 2), "+x": (1, 3, 7, 5), "-y": (0, 1, 5, 4), "+y": (2, 6, 7, 3), "-z": (0, 2, 3, 1), "+z": (4, 5, 7, 6)}


def hexa(m, corners, mat, bevel=0.003, tags=None, face_mats=None, face_tags=None, skip=()):
    """A six-sided block from its eight corners (corner i = x bit 1, y bit 2, z bit 4), every edge cut by a flat
    chamfer `bevel` wide. Faces are named by the way they actually face."""
    cs = np.asarray(corners, dtype=np.float64)
    centre = cs.mean(0)
    shortest = min(np.linalg.norm(cs[i] - cs[i ^ bit]) for i in range(8) for bit in (1, 2, 4))
    r = min(bevel, 0.3 * shortest)
    inset = {}
    for f, cyc in FACE_CYCLES.items():
        for k, ci in enumerate(cyc):
            prv, nxt = cs[cyc[k - 1]], cs[cyc[(k + 1) % 4]]
            inset[(ci, f)] = cs[ci] + r * unit(prv - cs[ci]) + r * unit(nxt - cs[ci])
    base = dict(tags or {})
    for f, cyc in FACE_CYCLES.items():
        pts = [inset[(ci, f)] for ci in cyc]
        out = np.mean(pts, 0) - centre
        k = int(np.argmax(np.abs(out)))
        label = ("+" if out[k] > 0 else "-") + "xyz"[k]
        if label in skip:
            continue
        ft = dict(base)
        ft.update((face_tags or {}).get(label, {}))
        polygon(m, pts, (face_mats or {}).get(label, mat), out, "face", ft)
    if r < 1e-4:
        return
    faces_of = {ci: [f for f, cyc in FACE_CYCLES.items() if ci in cyc] for ci in range(8)}
    edge_tags = {k: v for k, v in base.items() if k in ("role", "stipple")}
    for i in range(8):
        for bit in (1, 2, 4):
            if i & bit:
                continue
            j = i | bit
            f1, f2 = [f for f in faces_of[i] if f in faces_of[j]]
            quad = [inset[(i, f1)], inset[(j, f1)], inset[(j, f2)], inset[(i, f2)]]
            polygon(m, quad, mat, np.mean(quad, 0) - centre, "edge", edge_tags)
        tri = [inset[(i, f)] for f in faces_of[i]]
        polygon(m, tri, mat, np.mean(tri, 0) - centre, "corner", edge_tags)


def taper(m, axis, t0, t1, r0, r1, mat, **kw):
    """A block between two rectangles square to `axis`, at t0 and t1. Each rectangle is (a0, a1, b0, b1) over the other
    two axes in x, y, z order."""
    ax = "xyz".index(axis)
    others = [k for k in range(3) if k != ax]
    cs = []
    for i in range(8):
        bits = (i & 1, (i >> 1) & 1, (i >> 2) & 1)
        r = r1 if bits[ax] else r0
        p = [0.0, 0.0, 0.0]
        p[ax] = t1 if bits[ax] else t0
        p[others[0]] = r[bits[others[0]]]
        p[others[1]] = r[2 + bits[others[1]]]
        cs.append(p)
    hexa(m, cs, mat, **kw)


def box(m, x0, x1, y0, y1, z0, z1, mat, **kw):
    taper(m, "y", y0, y1, (x0, x1, z0, z1), (x0, x1, z0, z1), mat, **kw)


def lathe(m, p0, axis, profile, mats, sides=24, tags=None, caps=True, inside=False, cap_tags=None, phase=0.0, ref=None,
          seg_tags=None):
    """Turns an outline of (t along axis, radius) about an axis through p0. Walk the outline with the solid on the
    right (a plain cylinder goes up t at its radius); each step is a band of its own, so a change of slope is a hard
    edge. Caps close an end that does not reach the axis. `mats`: one material or one per step; `seg_tags`: extra tags
    for some steps, by index."""
    p0 = np.asarray(p0, dtype=np.float64)
    ax = unit(axis)
    hint = np.asarray(ref if ref is not None else ([0.0, 1.0, 0.0] if abs(ax[1]) < 0.9 else [1.0, 0.0, 0.0]), dtype=np.float64)
    a = unit(np.cross(ax, hint))
    b = np.cross(ax, a)
    th = phase + 2 * np.pi * np.arange(sides + 1) / sides
    radial = np.cos(th)[:, None] * a + np.sin(th)[:, None] * b
    s1 = sides + 1
    quads = [(j, j + 1, s1 + j + 1, s1 + j) for j in range(sides)]
    tris = [t for (p, q, r_, s) in quads for t in ((p, q, r_), (p, r_, s))]
    for k in range(len(profile) - 1):
        (t0, r0), (t1, r1) = profile[k], profile[k + 1]
        dt, dr = t1 - t0, r1 - r0
        length = math.hypot(dt, dr)
        if length < 1e-9:
            continue
        nrm = radial * dt - ax * dr
        if inside:
            nrm = -nrm
        ring0 = p0 + ax * t0 + radial * r0
        ring1 = p0 + ax * t1 + radial * r1
        mean_r = max((r0 + r1) / 2, 2e-4)
        u = (th - phase) * mean_r
        loc = np.concatenate([np.stack([u, np.zeros(s1)], 1), np.stack([u, np.full(s1, length)], 1)])
        span = u[-1]
        edges = [((0.0, 0.0), (span, 0.0)), ((0.0, length), (span, length))]
        mat = mats if isinstance(mats, str) else mats[k]
        st = dict(tags or {})
        st.update((seg_tags or {}).get(k, {}))
        ch = m.add(mat, np.concatenate([ring0, ring1]), np.concatenate([nrm, nrm]), loc, tris, edges, "band", st)
        if ch is not None:
            ch.band = {"p0": p0, "ax": ax, "a": a, "b": b, "phase": phase, "t0": t0, "dt": dt, "length": length, "r": mean_r}
    if caps and not inside:
        first, last = profile[0], profile[-1]
        cap_mat = mats if isinstance(mats, str) else mats[0]
        end_mat = mats if isinstance(mats, str) else mats[-1]
        ct = dict(tags or {})
        ct.update(cap_tags or {})
        if first[1] > 1e-6:
            polygon(m, (p0 + ax * first[0] + radial[:-1] * first[1])[::-1], cap_mat, -ax, "cap", ct)
        if last[1] > 1e-6:
            polygon(m, p0 + ax * last[0] + radial[:-1] * last[1], end_mat, ax, "cap", ct)


def ring(m, x0, x1, r_in, r_out, mat, sides=32, tags=None, axis=(1, 0, 0), p0=(0, 0, 0), phase=0.0):
    """A band standing proud of a cylinder of radius r_in round the same axis, from t = x0 to x1: ends and outside only
    (its inside lies on the cylinder)."""
    lathe(m, p0, axis, [(x0, r_in), (x0, r_out), (x1, r_out), (x1, r_in)], mat, sides, tags=tags, caps=False, phase=phase)


def ray_hit(c, d, poly):
    """Distance along d from c to the nearest crossing of a closed 2D polygon."""
    best = 1e9
    for i in range(len(poly)):
        p, q = poly[i], poly[(i + 1) % len(poly)]
        e = q - p
        den = d[0] * (-e[1]) - d[1] * (-e[0])
        if abs(den) < 1e-14:
            continue
        w = p - c
        t = (w[0] * (-e[1]) - w[1] * (-e[0])) / den
        s = (d[0] * w[1] - d[1] * w[0]) / den
        if t > 1e-9 and -1e-9 <= s <= 1 + 1e-9:
            best = min(best, t)
    return best


def holed_face(m, origin, u, v, normal, outline, hole, r, mat, tags=None, sides=20):
    """A flat face whose outline (2D, in the plane spanned by u and v from origin, star-shaped round the hole) has a
    round hole in it: each point round the hole joined to the outline straight out from the hole's centre."""
    outline = [np.asarray(p, dtype=np.float64) for p in outline]
    hole = np.asarray(hole, dtype=np.float64)
    angles = list(2 * np.pi * np.arange(sides) / sides)
    for p in outline:
        angles.append(math.atan2(p[1] - hole[1], p[0] - hole[0]) % (2 * np.pi))
    angles = sorted(set(round(a, 9) for a in angles))
    o, uu, vv = (np.asarray(x, dtype=np.float64) for x in (origin, u, v))
    inner, outer = [], []
    for a in angles:
        d = np.array([math.cos(a), math.sin(a)])
        i2 = hole + r * d
        o2 = hole + ray_hit(hole, d, outline) * d
        inner.append(o + uu * i2[0] + vv * i2[1])
        outer.append(o + uu * o2[0] + vv * o2[1])
    k = len(angles)
    pts = inner + outer
    tris = []
    for j in range(k):
        jn = (j + 1) % k
        tris += [(j, k + j, k + jn), (j, k + jn, jn)]
    planar(m, pts, tris, mat, normal, "face", tags, [list(range(k)) + [0]])


# MARK: layout and baking

def layout(mesh, size):
    """Turns each chart to lie long side across, then shelf-packs them all at the highest texel density that fits."""
    for ch in mesh.charts:
        lo, hi = ch.loc.min(0), ch.loc.max(0)
        if (hi - lo)[1] > (hi - lo)[0] * 1.05:
            ch.loc = np.stack([ch.loc[:, 1], -ch.loc[:, 0]], 1)
            ch.edges = [((a[1], -a[0]), (b[1], -b[0])) for a, b in ch.edges]
            ch.turned = True
        else:
            ch.turned = False
        ch.lo, ch.hi = ch.loc.min(0), ch.loc.max(0)
    order = sorted(range(len(mesh.charts)), key=lambda i: -(mesh.charts[i].hi[1] - mesh.charts[i].lo[1]))

    def attempt(dens):
        x = y = shelf = 0
        spots = {}
        for i in order:
            ch = mesh.charts[i]
            w = int(math.ceil((ch.hi[0] - ch.lo[0]) * dens)) + 1 + 2 * PAD
            h = int(math.ceil((ch.hi[1] - ch.lo[1]) * dens)) + 1 + 2 * PAD
            if w > size:
                return None
            if x + w > size:
                x, y, shelf = 0, y + shelf, 0
            if y + h > size:
                return None
            spots[i] = (x, y, w, h)
            x += w
            shelf = max(shelf, h)
        return spots

    lo_d, hi_d, best = 10.0, 20000.0, None
    for _ in range(30):
        mid = (lo_d + hi_d) / 2
        got = attempt(mid)
        if got is None:
            hi_d = mid
        else:
            lo_d, best = mid, got
    dens = lo_d
    for i, ch in enumerate(mesh.charts):
        x, y, w, h = best[i]
        ch.ox, ch.oy = x + PAD, y + PAD
        ch.px = np.stack([ch.ox + (ch.loc[:, 0] - ch.lo[0]) * dens, ch.oy + (ch.hi[1] - ch.loc[:, 1]) * dens], 1)
    return dens


def raster_uv(mesh, size):
    """Draws every triangle into the atlas, carrying its position, normal and 2D layout to each texel it covers."""
    cid = np.full((size, size), -1, np.int32)
    pos = np.zeros((size, size, 3), np.float32)
    nrm = np.zeros((size, size, 3), np.float32)
    loc = np.zeros((size, size, 2), np.float32)
    for k, ch in enumerate(mesh.charts):
        for t in ch.tris:
            q = ch.px[t]
            x0, x1 = max(int(math.floor(q[:, 0].min() - 1)), 0), min(int(math.ceil(q[:, 0].max() + 1)), size)
            y0, y1 = max(int(math.floor(q[:, 1].min() - 1)), 0), min(int(math.ceil(q[:, 1].max() + 1)), size)
            (ax, ay), (bx, by), (cx, cy) = q
            area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
            if abs(area) < 1e-9:
                continue
            X, Y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            w0 = ((bx - X) * (cy - Y) - (by - Y) * (cx - X)) / area
            w1 = ((cx - X) * (ay - Y) - (cy - Y) * (ax - X)) / area
            w2 = 1 - w0 - w1
            # Covered if within 0.6 texel of the triangle, so thin bevels still get texels.
            ha = abs(area) / max(math.hypot(cx - bx, cy - by), 1e-9)
            hb = abs(area) / max(math.hypot(ax - cx, ay - cy), 1e-9)
            hc = abs(area) / max(math.hypot(bx - ax, by - ay), 1e-9)
            inside = (w0 * ha >= -0.6) & (w1 * hb >= -0.6) & (w2 * hc >= -0.6)
            if not inside.any():
                continue
            w = np.stack([w0, w1, w2], -1)[inside]
            sl = (slice(y0, y1), slice(x0, x1))
            sub = cid[sl]
            sub[inside] = k
            for arr, src in ((pos, ch.pos), (nrm, ch.nrm), (loc, ch.loc)):
                view = arr[sl]
                view[inside] = w @ src[t]
    return cid, pos, nrm, loc


def _hash(ix, iy, iz, seed):
    h = (ix.astype(np.uint64) * np.uint64(0x9E3779B185EBCA87)) ^ (iy.astype(np.uint64) * np.uint64(0xC2B2AE3D27D4EB4F)) \
        ^ (iz.astype(np.uint64) * np.uint64(0x165667B19E3779F9)) ^ np.uint64((seed * 0x27D4EB2F165667C5) & 0xFFFFFFFFFFFFFFFF)
    h ^= h >> np.uint64(29)
    h *= np.uint64(0xBF58476D1CE4E5B9)
    h ^= h >> np.uint64(32)
    return (h >> np.uint64(40)).astype(np.float64) / float(1 << 24)


def vnoise(p, freq, seed):
    """Smooth value noise in 0-1 at 3D points; `freq` per metre, a number or one per axis."""
    q = p * np.asarray(freq, dtype=np.float64)
    i = np.floor(q)
    f = q - i
    f = f * f * (3 - 2 * f)
    i = i.astype(np.int64)
    out = np.zeros(len(p))
    for dx in (0, 1):
        wx = f[:, 0] if dx else 1 - f[:, 0]
        for dy in (0, 1):
            wy = f[:, 1] if dy else 1 - f[:, 1]
            for dz in (0, 1):
                wz = f[:, 2] if dz else 1 - f[:, 2]
                out += wx * wy * wz * _hash(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def fbm(p, freq, octaves, seed):
    """Layered noise, roughly -1 to 1."""
    total, amp, norm = np.zeros(len(p)), 1.0, 0.0
    for k in range(octaves):
        total += amp * (vnoise(p, np.asarray(freq) * 2 ** k, seed + 31 * k) * 2 - 1)
        norm += amp
        amp *= 0.5
    return total / norm * 1.6


def bake_ao(p, n, texel):
    """Ambient occlusion at each texel, against the model itself: depth maps from 64 directions made by splatting every
    texel, then each texel looks up whether something stands above it along each direction."""
    centre = (p.min(0) + p.max(0)) / 2
    rel = p - centre
    rad = np.linalg.norm(rel, axis=1).max() * 1.02
    res = int(min(1400, max(256, 2 * rad / (texel * 1.6))))
    pix = 2 * rad / res
    k = np.arange(64) + 0.5
    phi = np.arccos(1 - 2 * k / 64)
    theta = np.pi * (1 + 5 ** 0.5) * k
    dirs = np.stack([np.cos(theta) * np.sin(phi), np.cos(phi), np.sin(theta) * np.sin(phi)], 1)
    num, den = np.zeros(len(p)), np.zeros(len(p))
    for d in dirs:
        a = unit(np.cross(d, [0.3, 0.9, 0.2]))
        b = np.cross(d, a)
        cw = n @ d
        sel = cw > 0.06
        x = np.clip((rel @ a / pix + res / 2).astype(np.int64), 0, res - 1)
        y = np.clip((rel @ b / pix + res / 2).astype(np.int64), 0, res - 1)
        depth = np.full(res * res, -1e9)
        np.maximum.at(depth, y * res + x, rel @ d)
        q = rel[sel] + n[sel] * pix * 0.8
        qx = np.clip((q @ a / pix + res / 2).astype(np.int64), 0, res - 1)
        qy = np.clip((q @ b / pix + res / 2).astype(np.int64), 0, res - 1)
        c = cw[sel]
        slope = np.minimum(np.sqrt(np.maximum(1 - c * c, 0)) / c, 4.0)
        hit = depth[qy * res + qx] > q @ d + pix * (0.7 + 1.4 * slope)
        num[sel] += c * (~hit)
        den[sel] += c
    return num / np.maximum(den, 1e-6)


GLYPHS = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110",
    "C": "01110 10001 10000 10000 10000 10001 01110", "D": "11110 10001 10001 10001 10001 10001 11110",
    "E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
    "G": "01111 10000 10000 10111 10001 10001 01111", "H": "10001 10001 10001 11111 10001 10001 10001",
    "I": "01110 00100 00100 00100 00100 00100 01110", "J": "00111 00010 00010 00010 00010 10010 01100",
    "K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 10101 10011 10001 10001 10001",
    "O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
    "Q": "01110 10001 10001 10001 10101 10010 01101", "R": "11110 10001 10001 11110 10100 10010 10001",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "U": "10001 10001 10001 10001 10001 10001 01110", "V": "10001 10001 10001 10001 10001 01010 00100",
    "W": "10001 10001 10001 10101 10101 10101 01010", "X": "10001 10001 01010 00100 01010 10001 10001",
    "Y": "10001 10001 01010 00100 00100 00100 00100", "Z": "11111 00001 00010 00100 01000 10000 11111",
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
    "-": "00000 00000 00000 11111 00000 00000 00000", ".": "00000 00000 00000 00000 00000 01100 01100",
    "/": "00001 00010 00010 00100 01000 01000 10000", " ": "00000 00000 00000 00000 00000 00000 00000",
}


def stencil_cells(text, h, aspect=0.75):
    """Blocky stencil letters `h` tall centred on the origin, as (x0, y0, x1, y1) cells with x to the right and y up.
    Strokes are cut where a real stencil has its bridges."""
    ch_h = h / 7
    ch_w = ch_h * aspect
    width = len(text) * 5 * ch_w + (len(text) - 1) * ch_w
    cells = []
    for k, letter in enumerate(text):
        x0 = -width / 2 + k * 6 * ch_w
        for r, row in enumerate(GLYPHS[letter].split()):
            for c, bit in enumerate(row):
                if bit == "1":
                    gap = ch_h * 0.12 if r in (2, 4) else 0.0
                    cells.append((x0 + c * ch_w, h / 2 - (r + 1) * ch_h + gap, x0 + (c + 1) * ch_w, h / 2 - r * ch_h))
    return cells


def stencil_local(ch, spec):
    """Where a stencil's cells fall in a chart's own 2D layout, as (u0, v0, u1, v1) boxes. On a flat face `at` is a
    point on it; on a turned band, `theta` and `t` say where round and along, and the text runs along the axis the way
    that reads upright from outside."""
    cells = stencil_cells(spec["text"], spec["h"], spec.get("aspect", 0.75))
    if ch.band is None:
        c0, uax, vax = ch.frame
        at = np.asarray(spec["at"]) - c0
        cu, cv = at @ uax, at @ vax
        return [(cu + x0, cv + y0, cu + x1, cv + y1) for x0, y0, x1, y1 in cells]
    bd = ch.band
    theta = spec["theta"]
    rel = (theta - bd["phase"]) % (2 * np.pi)
    cu = rel * bd["r"]
    cv = (spec["t"] - bd["t0"]) * bd["length"] / bd["dt"]
    n = math.cos(theta) * bd["a"] + math.sin(theta) * bd["b"]
    tau = -math.sin(theta) * bd["a"] + math.cos(theta) * bd["b"]
    s_u = 1.0 if tau[1] > 0 else -1.0      # text up runs along +u or -u, whichever is up in the world
    up = s_u * tau
    right = np.cross(up, n)
    s_v = 1.0 if right @ bd["ax"] > 0 else -1.0
    out = []
    for x0, y0, x1, y1 in cells:
        ua, ub = cu + s_u * y0, cu + s_u * y1
        va, vb = cv + s_v * x0, cv + s_v * x1
        out.append((min(ua, ub), min(va, vb), max(ua, ub), max(va, vb)))
    return out


def paint(mesh, size, dens, maps, seed, wear_amount=1.0):
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    C = cid[covered]
    p = pos[covered].astype(np.float64)
    n = nrm[covered].astype(np.float64)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    lc = loc[covered].astype(np.float64)
    count = len(C)
    rows, cols = np.nonzero(covered)
    charts = mesh.charts
    mat_id = np.array([MAT_NAMES.index(ch.mat) for ch in charts])[C]
    kind = np.array([ch.kind for ch in charts])[C]

    ao = bake_ao(p, n, 1.0 / dens)

    col = np.array([MATS[k][0] for k in MAT_NAMES])[mat_id].copy()
    rough = np.array([MATS[k][1] for k in MAT_NAMES])[mat_id].copy()
    metal = np.array([MATS[k][2] for k in MAT_NAMES])[mat_id].copy()
    in_set = lambda names: np.isin(mat_id, [MAT_NAMES.index(k) for k in names])
    painted, scuffs = in_set(PAINTED), in_set(SCUFFS)
    anod, steel = in_set(("anodized",)), in_set(("steel",))
    glass = in_set(("lens",))

    broad = fbm(p, 9, 3, seed + 1)
    grain = vnoise(p, 900, seed + 2) * 2 - 1
    col *= (1 + 0.05 * broad + 0.03 * grain)[:, None]
    rough += 0.05 * broad

    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(charts)))])
    edge_d = np.full(count, 9.0)
    screw = np.zeros(count)
    screw_shade = np.zeros(count)
    scratch = np.zeros(count)
    rng = np.random.default_rng(seed)
    marks = {}
    for k, ch in enumerate(charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        uv = lc[idx]
        if ch.kind in ("edge", "corner"):
            edge_d[idx] = 0.0
        else:
            d = np.full(len(idx), 9.0)
            for a, b in ch.edges:
                a, b = np.asarray(a), np.asarray(b)
                e = b - a
                t = np.clip(((uv - a) @ e) / max(e @ e, 1e-12), 0, 1)
                d = np.minimum(d, np.linalg.norm(uv - (a + t[:, None] * e), axis=1))
            edge_d[idx] = d
        size_u, size_v = ch.hi - ch.lo
        if ch.kind == "face" and ch.tags.get("screws"):
            # Small screws just inside the face's corners.
            ins, rs = 0.006, 0.0022
            for cu in (ch.lo[0] + ins, ch.hi[0] - ins):
                for cv in (ch.lo[1] + ins, ch.hi[1] - ins):
                    r = np.hypot(uv[:, 0] - cu, uv[:, 1] - cv)
                    head = r < rs
                    screw[idx[head]] = 1
                    screw_shade[idx[head]] = np.clip((cv - uv[head, 1] + uv[head, 0] - cu) / rs * 0.5, -1, 1)
                    slot = head & (np.abs(uv[:, 1] - cv - (uv[:, 0] - cu)) < rs * 0.22)
                    screw_shade[idx[slot]] = -0.8
        if ch.mat in PAINTED + ("anodized",) and ch.kind in ("face", "band") and min(size_u, size_v) > 0.012:
            for _ in range(rng.integers(1, 5)):
                a = np.array([rng.uniform(ch.lo[0], ch.hi[0]), rng.uniform(ch.lo[1], ch.hi[1])])
                ang = rng.uniform(0, np.pi)
                L = rng.uniform(0.005, 0.03 if ch.mat in PAINTED else 0.018)
                e = np.array([math.cos(ang), math.sin(ang)])
                t = np.clip((uv - a) @ e, 0, L)
                dist = np.linalg.norm(uv - (a + t[:, None] * e), axis=1)
                scratch[idx] = np.maximum(scratch[idx], (dist < 0.0004) * (1.0 if ch.mat in PAINTED else 0.5))
        if ch.tags.get("stipple"):
            st = vnoise(p[idx], 1400, seed + 20) * 2 - 1
            col[idx] *= (1 + 0.18 * st)[:, None]
            rough[idx] = np.clip(rough[idx] + 0.12 + 0.1 * st, 0, 1)
        if ch.tags.get("ribs"):
            # Ribbed rubber: grooves round the tube, along its length.
            along = p[idx] @ ch.band["ax"] if ch.band is not None else p[idx][:, 0]
            groove = np.mod(along / 0.008, 1.0) < 0.35
            col[idx[groove]] *= 0.55
            rough[idx[groove]] = 0.95
        if ch.tags.get("slots"):
            # Cooling slots cut through a handguard's side: rounded dark slots in a row.
            cu = np.clip(np.round((uv[:, 0] - ch.lo[0] - 0.02) / 0.03), 0, max(int((size_u - 0.04) / 0.03), 0))
            dx = uv[:, 0] - (ch.lo[0] + 0.02 + cu * 0.03)
            dy = uv[:, 1] - (ch.lo[1] + ch.hi[1]) / 2
            slot = (np.abs(dx) < 0.0105) & (np.abs(dy) < 0.004) | (np.hypot(np.abs(dx) - 0.0105, dy) < 0.004)
            slot &= (uv[:, 0] > ch.lo[0] + 0.012) & (uv[:, 0] < ch.hi[0] - 0.012)
            col[idx[slot]] = lin(8, 8, 8)
            rough[idx[slot]], metal[idx[slot]] = 0.95, 0.0
            ring_ = (~slot) & ((np.abs(dx) < 0.0125) & (np.abs(dy) < 0.006))
            col[idx[ring_]] *= 0.7
        if ch.tags.get("railslots"):
            gap = np.mod(p[idx][:, 0] / 0.01, 1.0) > 0.53
            col[idx[gap]] *= 0.45
        if "bore" in ch.tags:
            r = np.linalg.norm(uv, axis=1)
            inner = r < ch.tags["bore"]
            col[idx[inner]] = lin(6, 6, 6)
            rough[idx[inner]], metal[idx[inner]] = 0.95, 0.0
        if "stencil" in ch.tags:
            marks[k] = idx

    # Stencilled markings, drawn in each face's own layout.
    if marks:
        allowed = np.zeros(count, bool)
        for idx in marks.values():
            allowed[idx] = True
        for colour_key, target in (("light", STENCIL), ("dark", BLACK), ("yellow", YELLOW)):
            img = Image.new("L", (size, size), 0)
            dr = ImageDraw.Draw(img)
            used = False
            for k, idx in marks.items():
                ch = charts[k]
                for spec in ch.tags["stencil"]:
                    if spec.get("colour", "light") != colour_key:
                        continue
                    for (u0, v0, u1, v1) in stencil_local(ch, spec):
                        if ch.turned:
                            u0, v0, u1, v1 = v0, -u1, v1, -u0
                        x0, y0 = ch.ox + (u0 - ch.lo[0]) * dens, ch.oy + (ch.hi[1] - v1) * dens
                        x1, y1 = ch.ox + (u1 - ch.lo[0]) * dens, ch.oy + (ch.hi[1] - v0) * dens
                        dr.rectangle([x0, y0, max(x1 - 1, x0), max(y1 - 1, y0)], fill=255)
                    used = True
            if not used:
                continue
            mask = np.asarray(img.filter(ImageFilter.GaussianBlur(0.5)), dtype=np.float64)[rows, cols] / 255.0
            mask *= allowed * np.clip(0.8 + 0.5 * fbm(p, 120, 2, seed + 40), 0, 1)
            col = col * (1 - mask[:, None]) + target * mask[:, None]

    # Worn edges: paint chipped to bare steel, anodising rubbed through to bright aluminium, polymer scuffed pale.
    chip = fbm(p, 170, 3, seed + 5)
    near = np.clip(1 - edge_d / 0.005, 0, 1)
    wear = np.where(kind == "edge", 0.34 + 0.32 * chip, np.where(kind == "corner", 0.5 + 0.3 * chip, near * (0.38 + 0.45 * chip)))
    wear = wear * wear_amount + 0.2 * np.clip(fbm(p, 40, 2, seed + 6), 0, 1) * near * wear_amount
    bare = painted & ((wear > 0.6) | (scratch > 0))
    col[bare] = BARE * (1 + 0.12 * broad[bare] + 0.05 * grain[bare])[:, None]
    rough[bare] = 0.32 + 0.06 * grain[bare]
    metal[bare] = 0.95
    rubbed = anod & (wear > 0.62)
    col[rubbed] = BRIGHT_ALU * (1 + 0.08 * grain[rubbed])[:, None]
    lightly = anod & ~rubbed & (scratch > 0)
    col[lightly] = col[lightly] * 0.5 + BRIGHT_ALU * 0.5 * 0.6
    rough[rubbed] = 0.3
    metal[rubbed] = 1.0
    scuff = scuffs & (wear > 0.5)
    col[scuff] *= 1.55
    rough[scuff] = np.clip(rough[scuff] + 0.08, 0, 1)
    polish = steel & (wear > 0.5)
    col[polish] = col[polish] * 0.5 + lin(130, 130, 128) * 0.5
    rough[polish] -= 0.12
    col[painted & ~bare] *= (1 + 0.1 * near[painted & ~bare])[:, None]

    head = screw > 0
    col[head] = lin(70, 70, 70) * (1 + 0.5 * screw_shade[head])[:, None]
    rough[head], metal[head] = 0.4, 0.9

    rough[glass] = 0.03 + 0.08 * np.clip(fbm(p[glass], 300, 2, seed + 7), 0, 1)

    # Grime in the crevices.
    col = col * (0.6 + 0.4 * ao)[:, None]
    col = col * (1 - 0.25 * (1 - ao)[:, None]) + GRIME * (0.25 * (1 - ao)[:, None])

    def full(values, fill):
        out = np.empty((size, size) + values.shape[1:], np.float32)
        out[...] = fill
        out[rows, cols] = values
        return out

    return full(col, 0.0), full(np.clip(rough, 0.03, 1), 0.6), full(np.clip(metal, 0, 1), 0.0), full(ao, 1.0), covered


def dilate(arrays, covered, steps=PAD + 3):
    """Spreads each patch's edge texels outward into the gaps, so filtering at a patch's edge stays in its colour."""
    have = covered.astype(np.float32)
    arrays = [a.copy() for a in arrays]
    for _ in range(steps):
        acc = [np.zeros_like(a) for a in arrays]
        wsum = np.zeros_like(have)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                w = np.roll(np.roll(have, dy, 0), dx, 1)
                wsum += w
                for a, s in zip(arrays, acc):
                    sh = np.roll(np.roll(a, dy, 0), dx, 1)
                    s += sh * (w if a.ndim == 2 else w[..., None])
        new = (have == 0) & (wsum > 0)
        for a, s in zip(arrays, acc):
            a[new] = s[new] / (wsum[new] if a.ndim == 2 else wsum[new][:, None])
        have[new] = 1
    return arrays


def write(name, mesh, size, seed, wear_amount=1.0):
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = layout(mesh, size)
    maps = raster_uv(mesh, size)
    col, rough, metal, ao, covered = paint(mesh, size, dens, maps, seed, wear_amount)
    col, rough, metal, ao = dilate([col, rough, metal, ao], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)

    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idx = np.concatenate([ch.tris + offsets[k] for k, ch in enumerate(mesh.charts)]).astype(np.uint32).reshape(-1)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_launchers.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                              "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": name + "_albedo.jpg"}, {"uri": name + "_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    # The loader's move, in 32-bit floats from the vertices as written: XZ middle to the origin, lowest point to y = 0.
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    shift = np.array([-(lo[0] + hi[0]) * half, -lo[1], -(lo[2] + hi[2]) * half], np.float32)
    print("%-18s %5d triangles, %4.0f x %4.0f x %4.0f mm, %d px atlas at %.0f texels/m" %
          (name, len(idx) // 3, *((hi - lo) * 1000), size, dens), flush=True)
    return {"p": p, "offsets": offsets, "shift": shift, "lo": lo + shift, "hi": hi + shift}


# MARK: measuring

def role_charts(mesh, role):
    return [k for k, ch in enumerate(mesh.charts) if ch.tags.get("role") == role]


def verts_of(out, ks):
    return np.concatenate([out["p"][out["offsets"][k]:out["offsets"][k + 1]] for k in ks]).astype(np.float64)


def measure(mesh, out):
    """The points the game needs, from the vertices as written, moved as the loader moves them."""
    shift = out["shift"].astype(np.float64)
    res = {}
    # Pistol grip: from its bottom face's middle up to its top face's middle (where it meets the gun); the hand covers it.
    ks = role_charts(mesh, "grip")
    faces = [k for k in ks if mesh.charts[k].kind == "face"]
    bottom = [k for k in faces if mesh.charts[k].nrm[0][1] < -0.9]
    top = [k for k in faces if mesh.charts[k].nrm[0][1] > 0.9]
    b, t = verts_of(out, bottom).mean(0), verts_of(out, top).mean(0)
    res["grip"] = (b + t) / 2 + shift
    res["gripAxis"] = unit(t - b)
    res["gripLength"] = float(np.linalg.norm(t - b))
    # Front grip: the turned body a hand closes round, from its top ring to its bottom ring.
    v = verts_of(out, role_charts(mesh, "foregrip"))
    lo, hi = v.min(0), v.max(0)
    res["support"] = (lo + hi) / 2 + shift
    res["supportLength"] = float(hi[1] - lo[1])
    # Muzzle: the bore's front ring.
    v = verts_of(out, role_charts(mesh, "bore"))
    front = v[v[:, 0] > v[:, 0].max() - 1e-5]
    c = (front.min(0) + front.max(0)) / 2
    res["muzzle"] = c + shift
    res["boreRadius"] = float(np.linalg.norm(front[:, 1:] - c[1:], axis=1).mean())
    for role, key in (("sight_rear", "sight"), ("sight_front", "sightFront"), ("butt", "butt")):
        v = verts_of(out, role_charts(mesh, role))
        res[key] = (v.min(0) + v.max(0)) / 2 + shift
    res["bounds"] = (out["lo"].astype(np.float64), out["hi"].astype(np.float64))
    return res


# MARK: the 84 mm round's shape, shared by the round seated in the launcher and the one in flight

OGIVE = [(0.07, 0.0405), (0.1, 0.0392), (0.125, 0.0352), (0.148, 0.0288), (0.166, 0.0212), (0.18, 0.012)]


def warhead_profile(dx):
    """The 84 mm warhead's outline from its body forward to the stand-off probe's tip at x = 0.24 + dx."""
    prof = [(-0.03 + dx, 0.0405), (0.02 + dx, 0.0405), (0.035 + dx, 0.0405)] + [(x + dx, r) for x, r in OGIVE]
    prof += [(0.18 + dx, 0.0085), (0.232 + dx, 0.0085), (0.238 + dx, 0.005), (0.24 + dx, 0.0)]
    mats = ["warhead", "yellow"] + ["warhead"] * (len(OGIVE)) + ["steel", "steel", "alu", "alu"]
    return prof, mats


# MARK: the rocket launcher

def rocket_launcher():
    m = Mesh()
    R, BORE = 0.056, 0.042
    seam = math.pi / 2          # every turned band's seam along the underside
    # The venturi: a steel bell flaring to the rear, sooted dark inside down to its throat.
    lathe(m, (0, 0, 0), (1, 0, 0), [(-0.43, 0.0), (-0.43, 0.028), (-0.53, 0.058), (-0.555, 0.062), (-0.555, 0.072), (-0.5, 0.069),
                                    (-0.445, 0.063), (-0.4, 0.063), (-0.4, 0.055)],
          ["dark", "dark", "dark", "steel", "steel", "steel", "steel", "steel"], 32, caps=False, phase=seam)
    # Its hinge on the left and latch lever on the right.
    box(m, -0.47, -0.43, -0.012, 0.012, -0.075, -0.062, "steel", bevel=0.002)
    box(m, -0.46, -0.405, -0.008, 0.008, 0.062, 0.075, "steel", bevel=0.002)
    # The tube: olive outside, a steel muzzle ring, the bore a dark recess back to the round seated in it.
    tube_marks = []
    for theta in (math.pi, 2 * math.pi):
        tube_marks += [{"text": "RCL 84MM", "theta": theta, "t": 0.32, "h": 0.02},
                       {"text": "DANGER BACKBLAST", "theta": theta, "t": -0.12, "h": 0.016, "colour": "yellow"},
                       {"text": "LOT 27-0419", "theta": theta + 0.3, "t": 0.31, "h": 0.011}]
    lathe(m, (0, 0, 0), (1, 0, 0), [(-0.41, 0.0), (-0.41, R), (0.525, R), (0.525, 0.0595), (0.555, 0.0595), (0.555, BORE),
                                    (0.285, BORE), (0.285, 0.0)],
          ["olive", "olive", "steel", "steel", "steel", "bore", "dark"], 32, caps=False, phase=seam,
          seg_tags={1: {"stencil": tube_marks}, 5: {"role": "bore"}})
    prof, mats = warhead_profile(0.31)
    prof[0] = (0.285, 0.0405)      # its body runs back to the bore's floor
    lathe(m, (0, 0, 0), (1, 0, 0), prof, mats, 24, caps=False, phase=seam)
    # The rear grip area: a ribbed rubber wrap, and clamp rings at the mounts.
    ring(m, -0.385, -0.25, R, 0.0605, "rubber", tags={"ribs": True}, phase=seam)
    for x0, w in ((-0.03, 0.016), (0.077, 0.016), (0.19, 0.022), (0.396, 0.022)):
        ring(m, x0, x0 + w, R, 0.0592, "steel", phase=seam)
    # The shoulder pad under the tube: a bracket and a rubber pad, its underside resting on the shoulder.
    box(m, -0.13, 0.06, -0.09, -0.05, -0.03, 0.03, "polymer", bevel=0.006)
    box(m, -0.135, 0.065, -0.108, -0.088, -0.036, 0.036, "rubber", bevel=0.007, face_tags={"-y": {"role": "butt"}})
    # The pistol grip under the front third: its mount, the grip leaning back, trigger and guard.
    box(m, 0.15, 0.26, -0.074, -0.05, -0.021, 0.021, "polymer", bevel=0.004, face_tags={"+z": {"screws": True}, "-z": {"screws": True}})
    taper(m, "y", -0.178, -0.074, (0.167, 0.21, -0.0145, 0.0145), (0.19, 0.235, -0.0155, 0.0155), "polymer", bevel=0.006,
          tags={"role": "grip", "stipple": True})
    box(m, 0.161, 0.215, -0.186, -0.176, -0.0165, 0.0165, "polymer", bevel=0.003)
    box(m, 0.226, 0.294, -0.118, -0.11, -0.006, 0.006, "polymer", bevel=0.002)
    box(m, 0.286, 0.294, -0.118, -0.074, -0.006, 0.006, "polymer", bevel=0.002)
    box(m, 0.246, 0.254, -0.093, -0.074, -0.004, 0.004, "steel", bevel=0.0015)
    taper(m, "y", -0.104, -0.093, (0.239, 0.247, -0.004, 0.004), (0.246, 0.254, -0.004, 0.004), "steel", bevel=0.0015)
    box(m, 0.2, 0.218, -0.07, -0.058, -0.026, -0.021, "steel", bevel=0.0015)
    # The vertical front grip ahead of it.
    box(m, 0.38, 0.435, -0.07, -0.05, -0.019, 0.019, "polymer", bevel=0.004)
    lathe(m, (0.4075, -0.07, 0), (0, -1, 0), [(0, 0.0165), (0.096, 0.0178), (0.096, 0.021), (0.106, 0.021), (0.106, 0.0)],
          "polymer", 20, seg_tags={0: {"role": "foregrip", "stipple": True}})
    # The fire-control sight, centred on top: a saddle on two clamps, a boxy housing, an objective in front and a
    # rubber eyecup behind, each round a dark lens.
    box(m, -0.03, 0.093, 0.05, 0.076, -0.024, 0.024, "anodized", bevel=0.004)
    ys = 0.1125
    box(m, -0.06, 0.12, 0.075, 0.15, -0.04, 0.04, "sightbody", bevel=0.007,
        face_tags={"+z": {"screws": True}, "-z": {"screws": True, "stencil": [{"text": "FCS-7", "at": (0.03, 0.135, -0.04), "h": 0.012}]}})
    lathe(m, (0.12, ys, 0), (1, 0, 0), [(0, 0.03), (0.022, 0.03), (0.022, 0.0255), (0.012, 0.024), (0.012, 0.0)],
          ["sightbody", "sightbody", "dark", "lens"], 32, caps=False, seg_tags={3: {"role": "sight_front"}})
    lathe(m, (-0.06, ys, 0), (-1, 0, 0), [(0, 0.021), (0.034, 0.024), (0.034, 0.017), (0.01, 0.016), (0.01, 0.0)],
          ["rubber", "rubber", "rubber", "lens"], 32, caps=False, seg_tags={3: {"role": "sight_rear"}})
    for k, x in enumerate((0.0, 0.025, 0.05)):
        box(m, x - 0.008, x + 0.008, 0.149, 0.155, -0.012, 0.012, "rubber", bevel=0.002)
    lathe(m, (0.07, 0.1, 0.04), (0, 0, 1), [(0, 0.015), (0.012, 0.015)], "sightbody", 20)
    lathe(m, (0.12, 0.088, 0.03), (1, 0, 0), [(-0.004, 0.007), (0.004, 0.007), (0.004, 0.0)], ["sightbody", "lens"], 14)
    return m


# MARK: the grenade launcher

def grenade_launcher():
    m = Mesh()
    cy, rp, rh = -0.052, 0.052, 0.0215     # the drum's axis height, the chambers' pitch radius and bore
    x0, x1 = -0.08, 0.045
    # The drum: six lobes, one over each chamber, smooth all round.
    N = 72
    phis = -np.pi / 2 + 2 * np.pi * np.arange(N + 1) / N
    rad = lambda f: 0.074 + 0.007 * np.cos(6 * (f - np.pi / 2))
    yz = np.stack([cy + rad(phis) * np.sin(phis), rad(phis) * np.cos(phis)], 1)
    d_y = np.gradient(yz[:, 0])
    d_z = np.gradient(yz[:, 1])
    nrm2 = np.stack([d_z, -d_y], 1)
    nrm2 /= np.linalg.norm(nrm2, axis=1, keepdims=True)
    outward = (yz - [cy, 0]) * 1.0
    nrm2 *= np.sign(np.sum(nrm2 * outward, 1))[:, None]
    nrm2[-1] = nrm2[0]
    seglen = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(yz, axis=0), axis=1))])
    pos = np.concatenate([np.stack([np.full(N + 1, x), yz[:, 0], yz[:, 1]], 1) for x in (x0, x1)])
    nrms = np.concatenate([np.stack([np.zeros(N + 1), nrm2[:, 0], nrm2[:, 1]], 1)] * 2)
    loc = np.concatenate([np.stack([seglen, np.full(N + 1, v)], 1) for v in (0.0, x1 - x0)])
    s1 = N + 1
    tris = [t for j in range(N) for t in ((j, j + 1, s1 + j + 1), (j, s1 + j + 1, s1 + j))]
    m.add("anodized", pos, nrms, loc, tris, [((0, 0), (seglen[-1], 0)), ((0, x1 - x0), (seglen[-1], x1 - x0))], "band")
    rear = [np.array([x0, y, z]) for y, z in yz[:-1]]
    planar(m, [np.array([x0, cy, 0.0])] + rear, [(0, j + 1, (j + 1) % N + 1) for j in range(N)], "anodized", (-1, 0, 0), "face",
           None, [list(range(1, N + 1)) + [1]])
    # Its front: one sector round each chamber's mouth; in each chamber a round, its gold nose just inside.
    for k in range(6):
        fk = np.pi / 2 + k * np.pi / 3
        arc = [fk - np.pi / 6 + j * np.pi / 36 for j in range(13)]
        outline = [np.array([0.0, 0.0])] + [np.array([rad(f) * math.cos(f), rad(f) * math.sin(f)]) for f in arc]
        hole = np.array([rp * math.cos(fk), rp * math.sin(fk)])
        holed_face(m, (x1, cy, 0), (0, 0, 1), (0, 1, 0), (1, 0, 0), outline, hole, rh, "anodized")
        c = np.array([x1, cy + rp * math.sin(fk), rp * math.cos(fk)])
        rt = rh / math.cos(math.pi / 16) + 0.0002
        lathe(m, c, (-1, 0, 0), [(0, rt), (0.036, rt)], "dark", 16, inside=True, caps=False)
        polygon(m, [c + np.array([-0.036, math.sin(t) * rt, math.cos(t) * rt]) for t in np.linspace(0, 2 * np.pi, 17)[:-1]], "dark",
                (1, 0, 0), "cap")
        lathe(m, c + np.array([-0.036, 0, 0]), (1, 0, 0), [(0, 0.0205), (0.006, 0.0205), (0.016, 0.018), (0.023, 0.0128),
                                                           (0.027, 0.0068), (0.027, 0.0055), (0.0285, 0.0)],
              ["gold", "gold", "gold", "gold", "alu", "alu"], 16, caps=False)
    # The frame round it: the standing breech behind, a plate in front carrying the barrel, a top strap over the drum
    # and a bar under it.
    box(m, -0.122, -0.082, -0.152, 0.05, -0.034, 0.034, "anodized", bevel=0.004, face_tags={"+z": {"screws": True}, "-z": {"screws": True}})
    box(m, 0.047, 0.072, -0.078, 0.05, -0.034, 0.034, "anodized", bevel=0.004)
    box(m, -0.083, 0.048, 0.032, 0.05, -0.028, 0.028, "anodized", bevel=0.003)
    box(m, -0.083, 0.048, -0.152, -0.138, -0.02, 0.02, "anodized", bevel=0.003)
    lathe(m, (0.072, cy, 0), (1, 0, 0), [(0, 0.012), (0.006, 0.012)], "steel", 16)
    # The barrel through a railed handguard: rails top and bottom, cooling slots in the sides.
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.05, 0.0), (0.05, 0.026), (0.33, 0.026), (0.33, 0.0285), (0.345, 0.0285), (0.345, 0.02),
                                    (0.29, 0.02), (0.29, 0.0)],
          ["steel", "steel", "steel", "steel", "steel", "bore", "dark"], 28, caps=False, phase=math.pi / 2, seg_tags={5: {"role": "bore"}})
    box(m, 0.072, 0.28, -0.036, 0.05, -0.03, 0.03, "anodized", bevel=0.007,
        face_tags={"+z": {"slots": True}, "-z": {"slots": True}})
    box(m, 0.1, 0.27, -0.05, -0.036, -0.0105, 0.0105, "anodized", bevel=0.002, face_tags={"-y": {"railslots": True}})
    box(m, -0.118, 0.278, 0.05, 0.06, -0.0105, 0.0105, "anodized", bevel=0.002)
    for k in range(39):
        x = -0.115 + k * 0.01
        box(m, x, x + 0.0052, 0.06, 0.0655, -0.0105, 0.0105, "anodized", bevel=0.0)
    # The reflex sight, centred on the rail: an open tube on a mount, to be looked through, a thin lip just inside each
    # end (where the eye lines the two up), knobs on top and right. The sight points are the middles of the two lips.
    box(m, -0.07, -0.022, 0.0655, 0.078, -0.0125, 0.0125, "anodized", bevel=0.002)
    ys = 0.094
    lathe(m, (-0.075, ys, 0), (1, 0, 0), [(0.0, 0.0125), (0.0, 0.017), (0.05, 0.017), (0.05, 0.0135), (0.045, 0.013), (0.045, 0.0115),
                                          (0.004, 0.0115), (0.004, 0.012), (0.0, 0.0125)],
          "anodized", 24, caps=False, seg_tags={4: {"role": "sight_front"}, 6: {"role": "sight_rear"}})
    lathe(m, (-0.052, ys + 0.016, 0), (0, 1, 0), [(0, 0.008), (0.006, 0.008)], "anodized", 14)
    lathe(m, (-0.052, ys, 0.016), (0, 0, 1), [(0, 0.008), (0.006, 0.008)], "anodized", 14)
    # The trigger group: a housing under the breech, the grip leaning back, the guard and trigger.
    box(m, -0.155, -0.082, -0.165, -0.12, -0.02, 0.02, "anodized", bevel=0.004)
    taper(m, "y", -0.268, -0.165, (-0.172, -0.13, -0.015, 0.015), (-0.15, -0.105, -0.016, 0.016), "polymer_od", bevel=0.006,
          tags={"role": "grip", "stipple": True})
    box(m, -0.176, -0.126, -0.276, -0.266, -0.017, 0.017, "polymer_od", bevel=0.003)
    box(m, -0.112, -0.03, -0.2, -0.192, -0.006, 0.006, "anodized", bevel=0.002)
    box(m, -0.038, -0.03, -0.2, -0.152, -0.006, 0.006, "anodized", bevel=0.002)
    box(m, -0.09, -0.082, -0.18, -0.165, -0.004, 0.004, "steel", bevel=0.0015)
    taper(m, "y", -0.19, -0.18, (-0.084, -0.076, -0.004, 0.004), (-0.09, -0.082, -0.004, 0.004), "steel", bevel=0.0015)
    # The vertical foregrip on the lower rail.
    box(m, 0.17, 0.21, -0.058, -0.048, -0.016, 0.016, "polymer_od", bevel=0.003)
    lathe(m, (0.19, -0.058, 0), (0, -1, 0), [(0, 0.0165), (0.092, 0.0178), (0.092, 0.021), (0.102, 0.021), (0.102, 0.0)],
          "polymer_od", 20, seg_tags={0: {"role": "foregrip", "stipple": True}})
    # The collapsible stock: buffer tube, sliding stock, rubber butt pad.
    lathe(m, (-0.122, -0.004, 0), (-1, 0, 0), [(0, 0.019), (0.012, 0.019), (0.012, 0.0155), (0.25, 0.0155)], ["steel", "steel", "anodized"], 24)
    taper(m, "x", -0.215, -0.385, (-0.03, 0.017, -0.019, 0.019), (-0.086, 0.029, -0.023, 0.023), "polymer_od", bevel=0.006,
          face_tags={"+z": {"stencil": [{"text": "40MM", "at": (-0.31, -0.012, 0.022), "h": 0.012, "colour": "dark"}]}})
    taper(m, "x", -0.3, -0.38, (-0.004, 0.026, -0.02, 0.02), (-0.004, 0.036, -0.021, 0.021), "polymer_od", bevel=0.006)
    box(m, -0.24, -0.2, -0.042, -0.03, -0.008, 0.008, "polymer_od", bevel=0.002)
    box(m, -0.4, -0.385, -0.09, 0.038, -0.025, 0.025, "rubber", bevel=0.006, face_tags={"-x": {"role": "butt"}})
    return m


# MARK: the rounds in flight

def rocket_projectile():
    m = Mesh()
    head, head_mats = warhead_profile(0.0)
    prof = [(-0.335, 0.0), (-0.335, 0.016), (-0.36, 0.022), (-0.36, 0.026), (-0.33, 0.03), (-0.06, 0.03)] + head
    mats = ["dark", "dark", "steel", "steel", "motor", "motor"] + head_mats
    lathe(m, (0, 0, 0), (1, 0, 0), prof, mats, 28, caps=False, phase=math.pi / 2,
          seg_tags={6: {"stencil": [{"text": "HEAT", "theta": t, "t": 0.0, "h": 0.016, "colour": "yellow"} for t in (math.pi, 2 * math.pi)]}})
    # Six fins flipped out round the tail, swept back.
    for k in range(6):
        rm = rot_x(k * np.pi / 3 + np.pi / 6)
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            r = 0.028 if iy == 0 else 0.078
            xs = (-0.33, -0.25) if iy == 0 else (-0.35, -0.305)
            cs.append((xs[ix], r, -0.0015 if iz == 0 else 0.0015))
        hexa(m, apply(rm, cs), "steel", bevel=0.0008)
    return m


def launcher_grenade():
    m = Mesh()
    lathe(m, (0, 0, 0), (1, 0, 0), [(-0.025, 0.0), (-0.025, 0.0185), (-0.021, 0.019), (-0.016, 0.019), (-0.016, 0.0205),
                                    (-0.008, 0.0205), (-0.008, 0.0198), (0.03, 0.0198), (0.042, 0.0192), (0.055, 0.0165),
                                    (0.066, 0.012), (0.073, 0.0075), (0.073, 0.006), (0.082, 0.0045), (0.085, 0.0)],
          ["alu", "alu", "alu", "alu", "copper", "copper", "warhead", "gold", "gold", "gold", "gold", "alu", "alu", "alu"], 28,
          caps=False, phase=math.pi / 2)
    return m


GUNS = [("rocket_launcher", rocket_launcher, 1024, 21), ("grenade_launcher", grenade_launcher, 1024, 22)]
ROUNDS = [("rocket_projectile", rocket_projectile, 512, 23), ("launcher_grenade", launcher_grenade, 512, 24)]


def fmt(v):
    return "[%s]" % ", ".join("%.4f" % (x + 0.0) for x in v)


def main():
    only = set(sys.argv[2:])
    for name, maker, size, seed in GUNS:
        if only and name not in only:
            continue
        mesh = maker()
        out = write(name, mesh, size, seed)
        r = measure(mesh, out)
        lo, hi = r["bounds"]
        print("    grip       %s   (grip %.3f m long)" % (fmt(r["grip"]), r["gripLength"]))
        print("    gripAxis   %s" % fmt(r["gripAxis"]))
        print("    support    %s   (foregrip body %.3f m long)" % (fmt(r["support"]), r["supportLength"]))
        print("    muzzle     %s   boreRadius %.4f" % (fmt(r["muzzle"]), r["boreRadius"]))
        print("    sight      %s" % fmt(r["sight"]))
        print("    sightFront %s" % fmt(r["sightFront"]))
        print("    butt       %s" % fmt(r["butt"]))
        print("    bounds     %s .. %s" % (fmt(lo), fmt(hi)))
    for name, maker, size, seed in ROUNDS:
        if only and name not in only:
            continue
        out = write(name, maker(), size, seed, wear_amount=0.35)
        print("    bounds     %s .. %s" % (fmt(out["lo"]), fmt(out["hi"])))


if __name__ == "__main__":
    main()
