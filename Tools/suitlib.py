#!/usr/bin/env python3
"""Geometry, texture-atlas baking and glTF writing for Tools/build_suit_kit.py: the same way of working as
Tools/build_launchers.py (every flat face, bevel and turned band a chart of its own in one atlas, painted per texel from
where it is on the model), with the materials of the anti-mech suit and its weapons, and a third map for what glows.

Metres, +Y up. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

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


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s, 0], [0, 1, 0, 0], [-s, 0, c, 0], [0, 0, 0, 1]])


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0, 0], [s, c, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])


def translate(x, y, z):
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    return m


def apply(m, pts):
    pts = np.asarray(pts, dtype=np.float64)
    return pts @ m[:3, :3].T + m[:3, 3]


# MARK: materials

CYAN = np.array([0.22, 0.92, 1.0])
HOT = np.array([1.0, 0.36, 0.05])

MATS = {
    #              albedo (sRGB)        rough  metal  glow (linear, times the emissive strength)
    "gunmetal":   (lin(46, 48, 53), 0.36, 0.92, None),    # blued, parkerised steel: the guns' frames
    "panel":      (lin(58, 61, 68), 0.24, 0.96, None),    # the suit's gunmetal plates
    "chrome":     (lin(104, 107, 114), 0.12, 1.0, None),  # dark chrome: the suit's raised plates and trims
    "steel":      (lin(150, 153, 158), 0.2, 1.0, None),   # a ground bevel, bright
    "blade":      (lin(64, 66, 70), 0.34, 0.92, None),    # the sword's dark forged flats
    "black":      (lin(17, 17, 19), 0.62, 0.0, None),     # rubberised joints, seals, the undersuit
    "carbon":     (lin(27, 28, 31), 0.4, 0.25, None),     # woven carbon: grips' side plates, the pack's shell
    "polymer":    (lin(31, 32, 33), 0.62, 0.0, None),     # black grips
    "glow":       (lin(84, 226, 255), 0.22, 0.0, CYAN),   # the suit's cyan light lines
    "visor":      (lin(60, 200, 235), 0.05, 0.0, CYAN * 1.15),
    "hot":        (lin(255, 150, 60), 0.3, 0.0, HOT),     # the sword's heated edge
    "dark":       (lin(10, 10, 11), 0.9, 0.0, None),      # recesses
    "bore":       (lin(26, 26, 28), 0.5, 0.7, None),      # the inside of a barrel
    "warhead":    (lin(24, 25, 27), 0.42, 0.3, None),     # the rocket's black nose
    "motor":      (lin(78, 81, 87), 0.36, 0.75, None),    # the rocket's grey case
    "mechframe":  (lin(62, 64, 66), 0.46, 0.7, None),     # the mech's gunmetal structure (Tools/build_mech.py)
    "mechpaint":  (lin(90, 94, 80), 0.58, 0.0, None),     # the mech's grey-olive armour paint
    "copper":     (lin(186, 112, 72), 0.35, 1.0, None),
}
MAT_NAMES = list(MATS)
METALS = ("gunmetal", "panel", "chrome", "steel", "blade", "motor", "mechframe")
SCUFFS = ("polymer", "carbon", "black")
PAINTED = ("mechpaint", "warhead")
BARE = lin(132, 132, 128)
BRIGHT = lin(168, 170, 176)
STENCIL = lin(214, 210, 196)
BLACK = lin(22, 22, 20)
GRIME = lin(26, 25, 24)


# MARK: geometry
#
# A model is a list of charts. A chart is one flat polygon, one turned band or one curved panel: its own vertices,
# normals and 2D layout in metres. Charts share no vertices, so their edges are hard; within a chart the normals are
# smooth.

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

    def add_raw(self, mat, pos, nrm, loc, tris, edges, kind="face", tags=None):
        """A chart taken as it is: its triangles already wound the way they face. For a fitted piece, whose every
        character's copy must have the same triangles in the same order."""
        assert mat in MATS, mat
        ch = Chart(mat, np.asarray(pos, dtype=np.float64), np.asarray(nrm, dtype=np.float64), np.asarray(loc, dtype=np.float64),
                   np.asarray(tris, dtype=np.int64).reshape(-1, 3), edges, kind, dict(tags or {}), None)
        self.charts.append(ch)
        return ch

    def transformed(self, m, flip=False):
        """A copy moved by a 4x4 matrix (rotation and translation); `flip` mirrors the winding, for a mirrored copy."""
        out = Mesh()
        for ch in self.charts:
            c = Chart(ch.mat, apply(m, ch.pos), ch.nrm @ m[:3, :3].T, ch.loc.copy(), ch.tris[:, [0, 2, 1]] if flip else ch.tris.copy(),
                      ch.edges, ch.kind, ch.tags, ch.frame)
            c.band = ch.band
            out.charts.append(c)
        return out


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
    edge_mat = (face_mats or {}).get("edges", mat)
    for i in range(8):
        for bit in (1, 2, 4):
            if i & bit:
                continue
            j = i | bit
            f1, f2 = [f for f in faces_of[i] if f in faces_of[j]]
            quad = [inset[(i, f1)], inset[(j, f1)], inset[(j, f2)], inset[(i, f2)]]
            polygon(m, quad, edge_mat, np.mean(quad, 0) - centre, "edge", edge_tags)
        tri = [inset[(i, f)] for f in faces_of[i]]
        polygon(m, tri, edge_mat, np.mean(tri, 0) - centre, "corner", edge_tags)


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


def obox(m, centre, axes, half, mat, **kw):
    """A block with its own axes: `axes` three unit vectors, `half` its half sizes along them."""
    c = np.asarray(centre, dtype=np.float64)
    a = [unit(x) for x in axes]
    cs = [c + a[0] * half[0] * (1 if i & 1 else -1) + a[1] * half[1] * (1 if i & 2 else -1) + a[2] * half[2] * (1 if i & 4 else -1)
          for i in range(8)]
    hexa(m, cs, mat, **kw)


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
    """A band standing proud of a cylinder of radius r_in round the same axis, from t = x0 to x1: ends and outside only."""
    lathe(m, p0, axis, [(x0, r_in), (x0, r_out), (x1, r_out), (x1, r_in)], mat, sides, tags=tags, caps=False, phase=phase)


def prism(m, outline, z0, z1, mat, bevel=0.002, tags=None, face_mats=None, axis=2, cap_tags=None, side_tags=None):
    """A straight prism: a convex 2D outline (counter-clockwise, in the plane of the two axes other than `axis`, in
    x, y, z order) pushed from z0 to z1 along `axis`, its long edges and its ends' rims chamfered `bevel` wide.
    `face_mats`: a material for some sides by index, or for "cap0"/"cap1"; `side_tags`: tags for some sides by index."""
    pts = [np.asarray(p, dtype=np.float64) for p in outline]
    k = len(pts)
    others = [a for a in range(3) if a != axis]

    def at(p2, z):
        p = np.zeros(3)
        p[others[0]], p[others[1]], p[axis] = p2[0], p2[1], z
        return p

    def inset_outline(d):
        # Each side moved in by d; the new corners where neighbours meet.
        out = []
        for i in range(k):
            a, b, c = pts[i - 1], pts[i], pts[(i + 1) % k]
            n1 = unit(np.array([(b - a)[1], -(b - a)[0]]))
            n2 = unit(np.array([(c - b)[1], -(c - b)[0]]))
            bis = n1 + n2
            cosh = max(np.dot(unit(bis), n1), 0.2)
            out.append(b - unit(bis) * d / cosh)
        return out

    sign = 1.0 if z1 > z0 else -1.0
    zi0, zi1 = z0 + sign * bevel, z1 - sign * bevel
    inner = inset_outline(bevel) if bevel > 1e-5 else pts
    fm = face_mats or {}
    centre = np.mean([at(p, (z0 + z1) / 2) for p in pts], 0)
    ax3 = np.zeros(3)
    ax3[axis] = sign
    # Ends.
    ct = dict(tags or {})
    ct.update(cap_tags or {})
    polygon(m, [at(p, z0) for p in inner], fm.get("cap0", mat), -ax3, "face", ct)
    polygon(m, [at(p, z1) for p in inner], fm.get("cap1", mat), ax3, "face", ct)
    for i in range(k):
        j = (i + 1) % k
        st = dict(tags or {})
        st.update((side_tags or {}).get(i, {}))
        sm = fm.get(i, mat)
        quad = [at(pts[i], zi0), at(pts[j], zi0), at(pts[j], zi1), at(pts[i], zi1)]
        polygon(m, quad, sm, np.mean(quad, 0) - centre - ax3 * np.dot(np.mean(quad, 0) - centre, ax3), "face", st)
        if bevel > 1e-5:
            et = {kk: vv for kk, vv in st.items() if kk in ("role", "stipple")}
            for zz, zin in ((z0, zi0), (z1, zi1)):
                q = [at(inner[i], zz), at(inner[j], zz), at(pts[j], zin), at(pts[i], zin)]
                polygon(m, q, sm, np.mean(q, 0) - centre, "edge", et)


def strip(m, rows, mat, kind="face", tags=None, outward=None, edges_at=("first", "last")):
    """A ruled surface through rows of points: rows[i] is a polyline across, and successive rows run along. Smooth
    normals across the whole strip, its first and last rows real edges (or as `edges_at` says). `outward`: a vector
    (or function of a point) the normals should face."""
    rows = [np.asarray(r, dtype=np.float64) for r in rows]
    nr, nc = len(rows), len(rows[0])
    pos = np.concatenate(rows)
    tris = []
    for i in range(nr - 1):
        for j in range(nc - 1):
            a, b, c, d = i * nc + j, i * nc + j + 1, (i + 1) * nc + j + 1, (i + 1) * nc + j
            tris += [(a, b, c), (a, c, d)]
    tris = np.array(tris)
    g = np.cross(pos[tris[:, 1]] - pos[tris[:, 0]], pos[tris[:, 2]] - pos[tris[:, 0]])
    if outward is not None:
        cen = pos[tris].mean(1)
        want = np.array([outward(p) for p in cen]) if callable(outward) else np.broadcast_to(np.asarray(outward, float), cen.shape)
        if np.sum(np.einsum("ij,ij->i", g, want)) < 0:
            tris = tris[:, [0, 2, 1]]
            g = -g
    nrm = np.zeros_like(pos)
    for k in range(3):
        np.add.at(nrm, tris[:, k], g)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    # Layout: along the rows by arc length down the middle column, across by arc length along each row.
    mid = nc // 2
    along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.array([r[mid] for r in rows]), axis=0), axis=1))])
    loc = []
    for i, r in enumerate(rows):
        across = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(r, axis=0), axis=1))])
        across -= across[mid]
        for j in range(nc):
            loc.append((across[j], along[i]))
    loc = np.array(loc)
    edges = []
    if "first" in edges_at:
        edges.append(((loc[0, 0], 0.0), (loc[nc - 1, 0], 0.0)))
    if "last" in edges_at:
        edges.append(((loc[-nc, 0], along[-1]), (loc[-1, 0], along[-1])))
    if "sides" in edges_at:
        for i in range(nr - 1):
            edges.append((tuple(loc[i * nc]), tuple(loc[(i + 1) * nc])))
            edges.append((tuple(loc[i * nc + nc - 1]), tuple(loc[(i + 1) * nc + nc - 1])))
    return m.add(mat, pos, nrm, loc, tris, edges, kind, tags)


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

def layout(charts, size):
    """Turns each chart to lie long side across, then shelf-packs them all at the highest texel density that fits.
    Charts tagged `texel` get that many times the density of the rest."""
    for ch in charts:
        lo, hi = ch.loc.min(0), ch.loc.max(0)
        if (hi - lo)[1] > (hi - lo)[0] * 1.05:
            ch.loc = np.stack([ch.loc[:, 1], -ch.loc[:, 0]], 1)
            ch.edges = [((a[1], -a[0]), (b[1], -b[0])) for a, b in ch.edges]
            ch.turned = True
        else:
            ch.turned = False
        ch.lo, ch.hi = ch.loc.min(0), ch.loc.max(0)
    order = sorted(range(len(charts)), key=lambda i: -(charts[i].hi[1] - charts[i].lo[1]) * charts[i].tags.get("texel", 1.0))

    def attempt(dens):
        x = y = shelf = 0
        spots = {}
        for i in order:
            ch = charts[i]
            d = dens * ch.tags.get("texel", 1.0)
            w = int(math.ceil((ch.hi[0] - ch.lo[0]) * d)) + 1 + 2 * PAD
            h = int(math.ceil((ch.hi[1] - ch.lo[1]) * d)) + 1 + 2 * PAD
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
    for i, ch in enumerate(charts):
        x, y, w, h = best[i]
        d = dens * ch.tags.get("texel", 1.0)
        ch.dens = d
        ch.ox, ch.oy = x + PAD, y + PAD
        ch.px = np.stack([ch.ox + (ch.loc[:, 0] - ch.lo[0]) * d, ch.oy + (ch.hi[1] - ch.loc[:, 1]) * d], 1)
    return dens


def raster_uv(charts, size):
    """Draws every triangle into the atlas, carrying its position, normal and 2D layout to each texel it covers."""
    cid = np.full((size, size), -1, np.int32)
    pos = np.zeros((size, size, 3), np.float32)
    nrm = np.zeros((size, size, 3), np.float32)
    loc = np.zeros((size, size, 2), np.float32)
    for k, ch in enumerate(charts):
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
    """Blocky stencil letters `h` tall centred on the origin, as (x0, y0, x1, y1) cells with x to the right and y up."""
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
    """Where a stencil's cells fall in a flat chart's own 2D layout, as (u0, v0, u1, v1) boxes: `at` is a point on it."""
    cells = stencil_cells(spec["text"], spec["h"], spec.get("aspect", 0.75))
    c0, uax, vax = ch.frame
    at = np.asarray(spec["at"]) - c0
    cu, cv = at @ uax, at @ vax
    return [(cu + x0, cv + y0, cu + x1, cv + y1) for x0, y0, x1, y1 in cells]


def seg_dist(uv, a, b):
    a, b = np.asarray(a, float), np.asarray(b, float)
    e = b - a
    t = np.clip(((uv - a) @ e) / max(e @ e, 1e-12), 0, 1)
    return np.linalg.norm(uv - (a + t[:, None] * e), axis=1)


def paint(charts, size, maps, seed, wear_amount=1.0):
    """Colour, roughness, metalness, occlusion and glow for every texel the charts cover.

    Chart tags it reads: `screws` (small screws in a flat face's corners), `stipple` (a grip's texture), `ribs` (grooves
    round a band), `bore` (a dark round hole of that radius in a flat face), `stencil` (markings on a flat face),
    `lines` (seams and light lines in the chart's own layout: a list of (a, b, width, kind), kind "seam" a dark
    groove, "glow" a strip of light), `vents` (rows of dark slots), `weave` (carbon weave), `brushed` (a direction the
    metal is ground along)."""
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    C = cid[covered]
    p = pos[covered].astype(np.float64)
    n = nrm[covered].astype(np.float64)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    lc = loc[covered].astype(np.float64)
    count = len(C)
    rows, cols = np.nonzero(covered)
    mat_id = np.array([MAT_NAMES.index(ch.mat) for ch in charts])[C]
    kind = np.array([ch.kind for ch in charts])[C]
    texel = 1.0 / np.median([ch.dens for ch in charts])

    ao = bake_ao(p, n, texel)

    col = np.array([MATS[k][0] for k in MAT_NAMES])[mat_id].copy()
    rough = np.array([MATS[k][1] for k in MAT_NAMES])[mat_id].copy()
    metal = np.array([MATS[k][2] for k in MAT_NAMES])[mat_id].copy()
    glow_tab = np.array([MATS[k][3] if MATS[k][3] is not None else np.zeros(3) for k in MAT_NAMES])
    glow = glow_tab[mat_id].copy()
    in_set = lambda names: np.isin(mat_id, [MAT_NAMES.index(k) for k in names])
    metals, scuffs, painted = in_set(METALS), in_set(SCUFFS), in_set(PAINTED)
    glowing = glow.sum(1) > 0

    broad = fbm(p, 9, 3, seed + 1)
    grain = vnoise(p, 900, seed + 2) * 2 - 1
    col *= (1 + 0.05 * broad + 0.03 * grain)[:, None]
    rough += 0.04 * broad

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
                d = np.minimum(d, seg_dist(uv, a, b))
            edge_d[idx] = d
        size_u, size_v = ch.hi - ch.lo
        if ch.kind == "face" and ch.tags.get("screws"):
            ins, rs = ch.tags.get("screw_inset", 0.006), ch.tags.get("screw_r", 0.0022)
            for cu in (ch.lo[0] + ins, ch.hi[0] - ins):
                for cv in (ch.lo[1] + ins, ch.hi[1] - ins):
                    r = np.hypot(uv[:, 0] - cu, uv[:, 1] - cv)
                    head = r < rs
                    screw[idx[head]] = 1
                    screw_shade[idx[head]] = np.clip((cv - uv[head, 1] + uv[head, 0] - cu) / rs * 0.5, -1, 1)
                    slot = head & (np.abs(uv[:, 1] - cv - (uv[:, 0] - cu)) < rs * 0.22)
                    screw_shade[idx[slot]] = -0.8
        if ch.mat in METALS + PAINTED and ch.kind in ("face", "band") and min(size_u, size_v) > 0.012:
            # Fine scratches, scaled to the part (a sword's are long).
            scale = ch.tags.get("scratch_scale", 1.0)
            for _ in range(rng.integers(0, 4)):
                a = np.array([rng.uniform(ch.lo[0], ch.hi[0]), rng.uniform(ch.lo[1], ch.hi[1])])
                ang = rng.uniform(0, np.pi)
                L = rng.uniform(0.006, 0.03) * scale
                e = np.array([math.cos(ang), math.sin(ang)])
                t = np.clip((uv - a) @ e, 0, L)
                dist = np.linalg.norm(uv - (a + t[:, None] * e), axis=1)
                scratch[idx] = np.maximum(scratch[idx], (dist < 0.0003 * scale) * 0.8)
        if ch.tags.get("stipple"):
            st = vnoise(p[idx], 1400, seed + 20) * 2 - 1
            col[idx] *= (1 + 0.2 * st)[:, None]
            rough[idx] = np.clip(rough[idx] + 0.12 + 0.1 * st, 0, 1)
        if ch.tags.get("weave"):
            w = ch.tags["weave"]
            a = np.mod(np.floor(uv[:, 0] / w) + np.floor(uv[:, 1] / w), 2)
            fu = np.abs(np.mod(uv[:, 0] / w, 1) - 0.5)
            fv = np.abs(np.mod(uv[:, 1] / w, 1) - 0.5)
            sheen = np.where(a > 0, fu, fv)
            col[idx] *= (0.75 + 0.6 * sheen)[:, None]
            rough[idx] = np.clip(rough[idx] - 0.12 * sheen, 0.05, 1)
        if ch.tags.get("brushed") is not None:
            ang = ch.tags["brushed"]
            e = np.array([-math.sin(ang), math.cos(ang)])
            streak = vnoise(np.stack([uv @ e * 3000, uv @ np.array([math.cos(ang), math.sin(ang)]) * 25, np.zeros(len(uv))], 1), 1, seed + 50)
            col[idx] *= (0.92 + 0.16 * streak)[:, None]
            rough[idx] = np.clip(rough[idx] + 0.06 * (streak - 0.5), 0.04, 1)
        if ch.tags.get("ribs"):
            along = p[idx] @ ch.band["ax"] if ch.band is not None else p[idx][:, 0]
            groove = np.mod(along / ch.tags["ribs"], 1.0) < 0.35
            col[idx[groove]] *= 0.5
            rough[idx[groove]] = 0.9
        if ch.tags.get("vents"):
            # Rows of dark rounded slots across a face: (pitch, slot width, slot length).
            pitch, sw, sl = ch.tags["vents"]
            cu = np.round((uv[:, 0] - (ch.lo[0] + ch.hi[0]) / 2) / pitch)
            span = (size_u - 2 * pitch) / 2
            dx = uv[:, 0] - ((ch.lo[0] + ch.hi[0]) / 2 + cu * pitch)
            dy = uv[:, 1] - (ch.lo[1] + ch.hi[1]) / 2
            slot = (np.abs(dx) < sw / 2) & (np.abs(dy) < sl / 2 - sw / 2) | (np.hypot(dx, np.abs(dy) - (sl / 2 - sw / 2)) < sw / 2)
            slot &= np.abs(cu * pitch) <= span
            if ch.tags.get("vent_glow"):
                col[idx[slot]] = lin(8, 30, 36)
            else:
                col[idx[slot]] = lin(6, 6, 7)
            rough[idx[slot]], metal[idx[slot]] = 0.95, 0.0
            if ch.tags.get("vent_glow"):
                inner = slot & (np.abs(dx) < sw * 0.22)
                glow[idx[inner]] = CYAN * 0.6
        if "bore" in ch.tags:
            r = np.linalg.norm(uv, axis=1)
            inner = r < ch.tags["bore"]
            col[idx[inner]] = lin(6, 6, 6)
            rough[idx[inner]], metal[idx[inner]] = 0.95, 0.0
        lines = list(ch.tags.get("lines", []))
        if "lines3d" in ch.tags and ch.frame is not None:
            c0, uax, vax = ch.frame
            for a, b, w, what in ch.tags["lines3d"]:
                a, b = np.asarray(a) - c0, np.asarray(b) - c0
                lines.append(((a @ uax, a @ vax), (b @ uax, b @ vax), w, what))
        if lines:
            for a, b, w, what in lines:
                if ch.turned:
                    a, b = (a[1], -a[0]), (b[1], -b[0])
                dist = seg_dist(uv, a, b)
                if what == "seam":
                    on = dist < w / 2
                    col[idx[on]] = col[idx[on]] * 0.18
                    rough[idx[on]] = 0.8
                    lip = (dist >= w / 2) & (dist < w)
                    col[idx[lip]] *= 1.25
                elif what in ("glow", "hot"):
                    tone = CYAN if what == "glow" else HOT
                    on = dist < w / 2
                    core = np.clip(1 - dist[on] / (w / 2), 0, 1)
                    glow[idx[on]] = tone[None] * (0.55 + 0.45 * core[:, None])
                    col[idx[on]] = MATS["glow" if what == "glow" else "hot"][0]
                    rough[idx[on]], metal[idx[on]] = 0.2, 0.0
                    halo = (dist >= w / 2) & (dist < w * 1.2)
                    col[idx[halo]] *= 0.35
        if "stencil" in ch.tags:
            marks[k] = idx

    if marks:
        allowed = np.zeros(count, bool)
        for idx in marks.values():
            allowed[idx] = True
        for colour_key, target in (("light", STENCIL), ("dark", BLACK), ("cyan", MATS["glow"][0])):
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
                        d = ch.dens
                        x0, y0 = ch.ox + (u0 - ch.lo[0]) * d, ch.oy + (ch.hi[1] - v1) * d
                        x1, y1 = ch.ox + (u1 - ch.lo[0]) * d, ch.oy + (ch.hi[1] - v0) * d
                        dr.rectangle([x0, y0, max(x1 - 1, x0), max(y1 - 1, y0)], fill=255)
                    used = True
            if not used:
                continue
            mask = np.asarray(img.filter(ImageFilter.GaussianBlur(0.5)), dtype=np.float64)[rows, cols] / 255.0
            mask *= allowed * np.clip(0.8 + 0.5 * fbm(p, 120, 2, seed + 40), 0, 1)
            col = col * (1 - mask[:, None]) + target * mask[:, None]
            if colour_key == "cyan":
                glow = glow * (1 - mask[:, None]) + CYAN * 0.7 * mask[:, None]

    # Worn edges: dark metal rubbed bright, paint chipped to bare steel, polymer and rubber scuffed pale.
    chip = fbm(p, 170, 3, seed + 5)
    near = np.clip(1 - edge_d / 0.005, 0, 1)
    wear = np.where(kind == "edge", 0.34 + 0.32 * chip, np.where(kind == "corner", 0.5 + 0.3 * chip, near * (0.38 + 0.45 * chip)))
    wear = wear * wear_amount + 0.2 * np.clip(fbm(p, 40, 2, seed + 6), 0, 1) * near * wear_amount
    rub = metals & (wear > 0.6)
    t = np.clip((wear[rub] - 0.6) * 4, 0.35, 1.0)[:, None]
    col[rub] = col[rub] * (1 - t) + BRIGHT * t * (1 + 0.06 * grain[rub])[:, None]
    rough[rub] = np.clip(rough[rub] - 0.1, 0.06, 1)
    metal[rub] = 1.0
    # Fine scratches: a little brighter and smoother than what is round them.
    sc = metals & (scratch > 0) & ~rub
    col[sc] = col[sc] * 0.7 + BRIGHT * 0.3 * scratch[sc][:, None]
    rough[sc] = np.clip(rough[sc] - 0.05, 0.05, 1)
    bare = painted & ((wear > 0.6) | (scratch > 0))
    col[bare] = BARE * (1 + 0.12 * broad[bare] + 0.05 * grain[bare])[:, None]
    rough[bare] = 0.32 + 0.06 * grain[bare]
    metal[bare] = 0.95
    scuff = scuffs & (wear > 0.5)
    col[scuff] *= 1.6
    rough[scuff] = np.clip(rough[scuff] + 0.08, 0, 1)

    head = screw > 0
    col[head] = lin(70, 70, 72) * (1 + 0.5 * screw_shade[head])[:, None]
    rough[head], metal[head] = 0.35, 0.9

    # Grime in the crevices; what glows is not darkened by it.
    shade = (0.6 + 0.4 * ao)[:, None]
    dirty = col * shade * (1 - 0.25 * (1 - ao)[:, None]) + GRIME * (0.25 * (1 - ao)[:, None])
    col = np.where(glowing[:, None] | (glow.sum(1) > 0)[:, None], col, dirty)

    def full(values, fill):
        out = np.empty((size, size) + values.shape[1:], np.float32)
        out[...] = fill
        out[rows, cols] = values
        return out

    return (full(col, 0.0), full(np.clip(rough, 0.03, 1), 0.6), full(np.clip(metal, 0, 1), 0.0), full(ao, 1.0),
            full(np.clip(glow, 0, 1), 0.0), covered)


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


def bake(charts, size, seed, folder, stem, wear_amount=1.0):
    """Lays the charts out in one atlas, paints it and saves <stem>_albedo.jpg, _orm.jpg and _emissive.jpg in `folder`.
    Leaves each chart's place in the atlas on it (`px`). Returns the texel density and whether anything glows."""
    os.makedirs(folder, exist_ok=True)
    dens = layout(charts, size)
    maps = raster_uv(charts, size)
    col, rough, metal, ao, glow, covered = paint(charts, size, maps, seed, wear_amount)
    col, rough, metal, ao, glow = dilate([col, rough, metal, ao, glow], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, stem + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, stem + "_orm.jpg"), quality=92)
    glows = bool(glow.max() > 0)
    if glows:
        Image.fromarray((np.clip(glow, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, stem + "_emissive.jpg"), quality=92)
    return dens, glows


EMISSIVE_STRENGTH = 4.0


def write_gltf(folder, name, charts, size, image_stem, glows, generator="Slipstream build_suit_kit.py", double_sided=False):
    """Writes <name>.gltf and <name>.bin in `folder` from charts already placed in an atlas of `size` px whose maps are
    at `image_stem` (relative to the folder). The material carries the standard glTF emissive map for the light lines:
    the game's loader reads base colour and metal/roughness only, so until it reads the emissive map too the lines
    show as bright paint. Returns the vertices as written and how the loader will move them."""
    os.makedirs(folder, exist_ok=True)
    p = np.concatenate([ch.pos for ch in charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in charts]).astype(np.float32)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    uv = (np.concatenate([ch.px for ch in charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in charts])
    idx = np.concatenate([ch.tris + offsets[k] for k, ch in enumerate(charts)]).astype(np.uint32).reshape(-1)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    mat = {"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                  "metallicFactor": 1.0, "roughnessFactor": 1.0}}
    textures = [{"source": 0}, {"source": 1}]
    images = [{"uri": image_stem + "_albedo.jpg"}, {"uri": image_stem + "_orm.jpg"}]
    g = {"asset": {"version": "2.0", "generator": generator, "copyright": "CC0"}}
    if glows:
        mat["emissiveTexture"] = {"index": 2}
        mat["emissiveFactor"] = [1.0, 1.0, 1.0]
        mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": EMISSIVE_STRENGTH}}
        textures.append({"source": 2})
        images.append({"uri": image_stem + "_emissive.jpg"})
        g["extensionsUsed"] = ["KHR_materials_emissive_strength"]
    if double_sided:
        mat["doubleSided"] = True
    g.update({
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [mat], "textures": textures, "images": images,
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    })
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    # The loader's move, in 32-bit floats from the vertices as written: XZ middle to the origin, lowest point to y = 0.
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    shift = np.array([-(lo[0] + hi[0]) * half, -lo[1], -(lo[2] + hi[2]) * half], np.float32)
    return {"p": p, "offsets": offsets, "shift": shift, "lo": lo, "hi": hi, "tris": len(idx) // 3}


def write_model(root, name, mesh, size, seed, wear_amount=1.0):
    """A model with an atlas of its own, all in Assets/models/<name>/."""
    folder = os.path.join(root, "Assets", "models", name)
    dens, glows = bake(mesh.charts, size, seed, folder, name, wear_amount)
    out = write_gltf(folder, name, mesh.charts, size, name, glows)
    lo, hi = out["lo"], out["hi"]
    print("%-18s %6d triangles, %5.0f x %5.0f x %5.0f mm, %d px atlas at %.0f texels/m%s" %
          (name, out["tris"], *((hi - lo) * 1000), size, dens, ", glows" if glows else ""), flush=True)
    return out
