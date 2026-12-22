"""Builds the street and yard props the game draws in place of its box-built ones close up (`Placer.dressed`,
Slipstream/Game/Decor/DecorDress.swift): crates, a standing-open container, bins, boxes, meters, sheds, fences, tyres.
Each is made of bevelled boards, turned and folded parts, with its colours and its soft shadows in its vertices, over
the tiling materials of `Tools/build_street_textures.py`; three levels of detail each, in the glTF the game reads.

    python3 -I Tools/build_street_props.py [name...]        (from the project root; needs numpy)

A model stands with its foot at y = 0 and faces +z, in the coordinates of the kit piece it stands for (x is u, z is v).

Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MODELS = os.path.join(ROOT, "Assets", "models")
T = "../prop_textures/dr_"

# material: colour picture, normal, arm; the game's paint or not; cut out by its alpha
MATS = {
    "wood": ("pine_d", "pine_n", "pine_arm", False, False),
    "paint": ("coat_paint_d", "coat_n", "coat_arm", True, False),
    "coat": ("coat_paint_d", "coat_n", "coat_arm", False, False),
    "plastic": ("plastic_paint_d", "plastic_n", "plastic_arm", True, False),
    "black": ("plastic_paint_d", "plastic_n", "plastic_arm", False, False),
    "siding": ("plastic_paint_d", "pine_n", "pine_arm", True, False),
    "trim": ("plastic_paint_d", "pine_n", "pine_arm", False, False),
    "steel": ("steel_d", "steel_n", "steel_arm", False, False),
    "rubber": ("rubber_d", "rubber_n", "rubber_arm", False, False),
    "brick": ("brick_d", "brick_n", "brick_arm", False, False),
    "concrete": ("concrete_d", "concrete_n", "concrete_arm", False, False),
    "shingle": ("shingle_d", "shingle_n", "shingle_arm", False, False),
    "soil": ("soil_d", "soil_n", "soil_arm", False, False),
    "canvas": ("canvas_paint_d", "canvas_n", "canvas_arm", True, False),
    "burlap": ("burlap_d", "burlap_n", "burlap_arm", False, False),
    "card": ("card_d", "card_n", "card_arm", False, False),
    "hay": ("hay_d", "hay_n", "hay_arm", False, False),
    "gravel": ("gravel_d", "gravel_n", "gravel_arm", False, False),
    "sand": ("sand_d", "sand_n", "sand_arm", False, False),
    "glass": ("plastic_paint_d", None, "gloss_arm", False, False),
    "pane": ("plastic_paint_d", None, "gloss_arm", False, False),           # a van's window, its cabin seen through it
    "marks": ("marks_d", None, "plastic_arm", False, True),
}
GRAIN = {"wood", "siding", "trim"}


def lin(h):
    """A colour written as sRGB hex, linear."""
    v = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return np.array([c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v])


WHITE = np.ones(3)
BLACK = np.array([0.045, 0.045, 0.048])


class Model:
    def __init__(self, name, lod):
        self.lod = lod
        self.rng = np.random.default_rng(abs(hash_name(name)))
        self.tris = {}                      # material -> [(P, N, UV, C, W)]
        self.occ = []                       # (inverse matrix, lo, hi)
        self.stack = [np.eye(4)]

    # -- placing

    def at(self, x=0, y=0, z=0, rx=0, ry=0, rz=0):
        m = np.eye(4)
        for a, (i, j) in ((rx, (1, 2)), (rz, (0, 1)), (ry, (2, 0))):
            if a:
                r = np.eye(4)
                c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
                r[i, i] = c; r[i, j] = -s; r[j, i] = s; r[j, j] = c
                m = r @ m
        m[:3, 3] = (x, y, z)
        return _At(self, m)

    def add(self, mat, P, N, UV, col=WHITE, wear=0.0):
        P, N, UV = np.asarray(P, float), np.asarray(N, float), np.asarray(UV, float)
        if not len(P):
            return
        W = np.broadcast_to(np.asarray(wear, float), P.shape[:2]).copy()
        # Every triangle faces the way its normals do.
        g = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
        flip = np.einsum("ij,ij->i", g, N.sum(1)) < 0
        for a in (P, N, UV, W):
            a[flip] = a[flip][:, ::-1]
        keep = np.linalg.norm(g, axis=1) > 1e-10
        m = self.stack[-1]
        P = P @ m[:3, :3].T + m[:3, 3]
        N = N @ m[:3, :3].T
        C = np.broadcast_to(np.asarray(col, float), P.shape).copy()
        self.tris.setdefault(mat, []).append((P[keep], N[keep], UV[keep], C[keep], W[keep]))

    def shade(self, lo, hi):
        """Something for the soft shadows to be cast by."""
        self.occ.append((np.linalg.inv(self.stack[-1]), np.asarray(lo, float), np.asarray(hi, float)))

    # -- parts

    def box(self, x0, x1, y0, y1, z0, z1, mat, col=WHITE, b=0.005, wear=1.0, grain=None, shade=True, tone=0.0):
        lo, hi = np.array([min(x0, x1), min(y0, y1), min(z0, z1)], float), np.array([max(x0, x1), max(y0, y1), max(z0, z1)], float)
        size = hi - lo
        if tone:
            col = np.asarray(col) * (1 + tone * (self.rng.random() - 0.5) * 2)
        off = self.rng.random(2)
        g = int(np.argmax(size)) if grain is None else grain
        b = 0 if self.lod > 0 else min(b, size.min() * 0.32)
        if shade and size.min() > 0.008:
            self.shade(lo + b, hi - b)

        def uv(p, a):
            if mat in GRAIN:
                o = [i for i in range(3) if i != a]
                if a == g:
                    return np.array([p[o[0]] * 0.25, p[o[1]] * 1.0]) + off
                t = [i for i in o if i != g][0]
                return np.array([p[g], p[t]]) + off
            if a == 1:
                return np.array([p[0], p[2]]) + off
            return np.array([p[2 if a == 0 else 0], -p[1]]) + off

        corner = {}
        for a in range(3):
            for s in (0, 1):
                n = np.zeros(3)
                n[a] = 1 if s else -1
                for i in range(8):
                    c = [(i >> k) & 1 for k in range(3)]
                    if c[a] != s:
                        continue
                    p = np.array([hi[k] if c[k] else lo[k] for k in range(3)])
                    for k in range(3):
                        if k != a:
                            p[k] += -b if c[k] else b
                    corner[(a, tuple(c))] = (p, n, uv(p, a))
        P, N, U, W = [], [], [], []

        def quad(v, w):
            for t in ((0, 1, 2), (0, 2, 3)):
                P.append([v[i][0] for i in t]); N.append([v[i][1] for i in t]); U.append([v[i][2] for i in t]); W.append([w] * 3)

        for a in range(3):
            o = [i for i in range(3) if i != a]
            for s in (0, 1):
                v = []
                for (i, j) in ((0, 0), (1, 0), (1, 1), (0, 1)):
                    c = [0, 0, 0]
                    c[a] = s; c[o[0]] = i; c[o[1]] = j
                    v.append(corner[(a, tuple(c))])
                quad(v, 0)
        if b > 0:
            for k in range(3):                                      # the edges along axis k
                i, j = [q for q in range(3) if q != k]
                for si in (0, 1):
                    for sj in (0, 1):
                        c0, c1 = [0] * 3, [0] * 3
                        c0[i] = c1[i] = si; c0[j] = c1[j] = sj; c0[k] = 0; c1[k] = 1
                        quad([corner[(i, tuple(c0))], corner[(i, tuple(c1))], corner[(j, tuple(c1))], corner[(j, tuple(c0))]], wear)
            for i in range(8):
                c = tuple((i >> k) & 1 for k in range(3))
                v = [corner[(a, c)] for a in range(3)]
                P.append([q[0] for q in v]); N.append([q[1] for q in v]); U.append([q[2] for q in v]); W.append([wear] * 3)
        self.add(mat, P, N, U, col, np.array(W))

    def lathe(self, prof, seg, mat, col=WHITE, c=(0, 0, 0), crease=35, wear=None, arc=(0, 360), shade=True, flat=False):
        """`prof`: (radius, height) from the bottom up the outside (and down the inside, if it has one)."""
        prof = np.asarray(prof, float)
        seg = max(5, int(seg / (1, 1.8, 3.2)[self.lod]))
        d = np.diff(prof, axis=0)
        L = np.linalg.norm(d, axis=1)
        n2 = np.stack([d[:, 1], -d[:, 0]], -1) / np.maximum(L, 1e-9)[:, None]
        k = len(d)
        lo, hi = n2.copy(), n2.copy()
        for i in range(k - 1):
            if L[i] > 0 and L[i + 1] > 0 and np.dot(n2[i], n2[i + 1]) > math.cos(math.radians(crease)):
                m = n2[i] + n2[i + 1]
                m /= np.linalg.norm(m)
                hi[i] = m; lo[i + 1] = m
        a = np.radians(np.linspace(arc[0], arc[1], seg + 1))
        rmax = prof[:, 0].max()
        run = np.concatenate([[0], np.cumsum(L)])
        P, N, U, W = [], [], [], []
        for i in range(k):
            for s in range(seg):
                v = []
                for (e, t) in ((0, 0), (0, 1), (1, 1), (1, 0)):
                    r, y = prof[i + e]
                    an = a[s + t]
                    nn = (hi if e else lo)[i]
                    am = (a[s] + a[s + 1]) / 2 if flat else an
                    v.append((np.array([math.sin(an) * r, y, math.cos(an) * r]), np.array([math.sin(am) * nn[0], nn[1], math.cos(am) * nn[0]]),
                              np.array([run[i + e], an * rmax] if mat in GRAIN else [an * rmax, -run[i + e]]), 0 if wear is None else wear[i + e]))
                for t in ((0, 1, 2), (0, 2, 3)):
                    P.append([v[q][0] for q in t]); N.append([v[q][1] for q in t]); U.append([v[q][2] for q in t]); W.append([v[q][3] for q in t])
        with self.at(*c):
            self.add(mat, P, N, U, col, np.array(W))
            if shade and rmax > 0.02 and arc[1] - arc[0] >= 360:
                q = rmax * 0.8
                self.shade((-q, prof[:, 1].min(), -q), (q, prof[:, 1].max(), q))

    def cyl(self, r, y0, y1, mat, col=WHITE, c=(0, 0, 0), seg=16, b=0.004, wear=0.8, shade=True):
        b = 0 if self.lod else min(b, r * 0.3, abs(y1 - y0) * 0.3)
        prof = [(0, y0), (r - b, y0), (r, y0 + b), (r, y1 - b), (r - b, y1), (0, y1)] if b else [(0, y0), (r, y0), (r, y1), (0, y1)]
        w = [0, wear, wear, wear, wear, 0] if b else None
        self.lathe(prof, seg, mat, col, c, 20, w, shade=shade)

    def rod(self, a, b, r, mat, col=WHITE, seg=8, shade=False):
        a, b = np.asarray(a, float), np.asarray(b, float)
        d = b - a
        L = np.linalg.norm(d)
        y = d / L
        x = np.cross(y, [0, 0, 1] if abs(y[2]) < 0.9 else [1, 0, 0])
        x /= np.linalg.norm(x)
        m = np.eye(4)
        m[:3, 0] = x; m[:3, 1] = y; m[:3, 2] = np.cross(x, y); m[:3, 3] = a
        with _At(self, m):
            self.cyl(r, 0, L, mat, col, seg=seg, b=0, shade=shade)

    def bent(self, pts, r, mat, col=WHITE, seg=8):
        for a, b in zip(pts[:-1], pts[1:]):
            self.rod(a, b, r, mat, col, seg)

    def prism(self, poly, lo, hi, axis, mat, col=WHITE, crease=30, wear=0.0, caps=True, shade=True):
        """`poly`: a convex outline, in the two other axes (in x, y, z order), run from `lo` to `hi` along `axis`."""
        poly = np.asarray(poly, float)
        k = len(poly)
        o = [i for i in range(3) if i != axis]
        area = 0.5 * np.sum(poly[:, 0] * np.roll(poly[:, 1], -1) - np.roll(poly[:, 0], -1) * poly[:, 1])
        if area < 0:
            poly = poly[::-1]
        d = np.roll(poly, -1, 0) - poly
        L = np.linalg.norm(d, axis=1)
        n2 = np.stack([d[:, 1], -d[:, 0]], -1) / np.maximum(L, 1e-9)[:, None]
        run = np.concatenate([[0], np.cumsum(L)])
        off = self.rng.random(2)
        P, N, U = [], [], []

        def v3(p, h):
            v = np.zeros(3)
            v[o[0]], v[o[1]], v[axis] = p[0], p[1], h
            return v

        def nrm(i, j):
            if np.dot(n2[i], n2[j]) > math.cos(math.radians(crease)):
                m = n2[i] + n2[j]
                return m / np.linalg.norm(m)
            return n2[i]

        for i in range(k):
            j = (i + 1) % k
            na, nb = nrm(i, i - 1), nrm(i, j)
            v = [(v3(poly[i], lo), v3(na, 0), (lo, run[i])), (v3(poly[j], lo), v3(nb, 0), (lo, run[i + 1])),
                 (v3(poly[j], hi), v3(nb, 0), (hi, run[i + 1])), (v3(poly[i], hi), v3(na, 0), (hi, run[i]))]
            for t in ((0, 1, 2), (0, 2, 3)):
                P.append([v[q][0] for q in t]); N.append([v[q][1] for q in t]); U.append([np.array(v[q][2]) + off for q in t])
        if caps:
            for h, s in ((lo, -1), (hi, 1)):
                n = np.zeros(3)
                n[axis] = s
                for i in range(1, k - 1):
                    t = (0, i, i + 1)
                    P.append([v3(poly[q], h) for q in t]); N.append([n] * 3)
                    U.append([(poly[q][1] + off[0], -poly[q][0] + off[1]) if axis == 0 else (poly[q][0] + off[0], -poly[q][1] + off[1]) for q in t])
        self.add(mat, P, N, U, col, wear)
        if shade:
            a, b = v3(poly.min(0), min(lo, hi)), v3(poly.max(0), max(lo, hi))
            self.shade(a + 0.004, b - 0.004)

    def sheet(self, path, y0, y1, mat, col=WHITE, thick=0.004, crease=20, axes="xz"):
        """A folded sheet standing up: `path` its line on the ground (x, z), seen from both sides."""
        path = np.asarray(path, float)
        d = np.diff(path, axis=0)
        L = np.linalg.norm(d, axis=1)
        n2 = np.stack([d[:, 1], -d[:, 0]], -1) / np.maximum(L, 1e-9)[:, None]
        run = np.concatenate([[0], np.cumsum(L)])
        P, N, U = [], [], []
        for i in range(len(d)):
            for s in (1, -1):
                n = np.array([n2[i][0], 0, n2[i][1]]) * s
                q = [np.array([path[e][0], y, path[e][1]]) + n * thick / 2 for e, y in ((i, y0), (i + 1, y0), (i + 1, y1), (i, y1))]
                u = [(run[i], -y0), (run[i + 1], -y0), (run[i + 1], -y1), (run[i], -y1)]
                for t in ((0, 1, 2), (0, 2, 3)):
                    P.append([q[k] for k in t]); N.append([n] * 3); U.append([u[k] for k in t])
        self.add(mat, P, N, U, col)

    def quad(self, p, mat, col=WHITE, uv=((0, 1), (1, 1), (1, 0), (0, 0))):
        """Four corners, from the lower left round."""
        p = np.asarray(p, float)
        n = np.cross(p[1] - p[0], p[3] - p[0])
        n /= np.linalg.norm(n)
        self.add(mat, [[p[i] for i in t] for t in ((0, 1, 2), (0, 2, 3))], [[n] * 3] * 2, [[uv[i] for i in t] for t in ((0, 1, 2), (0, 2, 3))], col)

    def mark(self, i, j, x, y, z, w, h=None, face="z", col=None, wide=1):
        """A printed mark (sheet cell i, j) on a face looking along +`face`, its middle at x, y, z."""
        if self.lod > 1:
            return
        h = w / wide if h is None else h
        col = np.array([0.03, 0.03, 0.03]) if col is None else col
        r, s = {"z": ((1, 0, 0), 1), "-z": ((-1, 0, 0), 1), "x": ((0, 0, -1), 1), "-x": ((0, 0, 1), 1)}[face]
        r = np.array(r) * w / 2
        u = np.array([0, h / 2, 0])
        c = np.array([x, y, z])
        q = 0.25
        e = 0.004
        uv = ((i * q + e, (j + 1) * q - e), ((i + wide) * q - e, (j + 1) * q - e), ((i + wide) * q - e, j * q + e), (i * q + e, j * q + e))
        self.quad([c - r - u, c + r - u, c + r + u, c - r + u], "marks", col, uv)

    # -- soft shadows

    def occlusion(self, P, N, reach=0.55, rays=56):
        rng = np.random.default_rng(3)
        i = np.arange(rays) + 0.5
        r, a = np.sqrt(i / rays), i * 2.399963
        d = np.stack([r * np.cos(a), r * np.sin(a), np.sqrt(np.maximum(0, 1 - r * r))], -1)
        t = np.cross(N, np.where(np.abs(N[:, 1:2]) < 0.9, [[0, 1.0, 0]], [[1.0, 0, 0]]))
        t /= np.linalg.norm(t, axis=1, keepdims=True)
        b = np.cross(N, t)
        D = d[None, :, 0:1] * t[:, None] + d[None, :, 1:2] * b[:, None] + d[None, :, 2:3] * N[:, None]
        O = P + N * 0.006
        near = np.full(D.shape[:2], reach)
        with np.errstate(divide="ignore", invalid="ignore"):
            g = np.where(D[..., 1] < -1e-4, (O[:, None, 1] + 0.01) / -D[..., 1], reach)
        near = np.minimum(near, np.maximum(g, 0) * 1.6)                  # (the ground gives some light back)
        for inv, lo, hi in self.occ:
            o = O @ inv[:3, :3].T + inv[:3, 3]
            q = D @ inv[:3, :3].T
            inside = np.all((o > lo) & (o < hi), axis=1)
            with np.errstate(divide="ignore", invalid="ignore"):
                t0, t1 = (lo - o)[:, None] / q, (hi - o)[:, None] / q
            a0, a1 = np.nanmax(np.minimum(t0, t1), axis=2), np.nanmin(np.maximum(t0, t1), axis=2)
            hit = (a1 > np.maximum(a0, 0)) & (a0 > 0) & ~inside[:, None]
            near = np.where(hit, np.minimum(near, a0), near)
        return 1 - 0.88 * np.mean(1 - near / reach, axis=1)


class _At:
    def __init__(self, m, t):
        self.m, self.t = m, t

    def __enter__(self):
        self.m.stack.append(self.m.stack[-1] @ self.t)
        return self.m

    def __exit__(self, *a):
        self.m.stack.pop()


def hash_name(s):
    h = 7
    for c in s:
        h = (h * 131 + ord(c)) % 1000003
    return h


# ---------------------------------------------------------------- the props

FRESH, GREYED, DARK = lin("ffffff"), lin("dcd8d0"), lin("b9a48c")
STEEL = lin("d8dadb")


def nails(m, pts, face, r=0.006):
    if m.lod:
        return
    for p in pts:
        with m.at(*p, rx=90 if face == "z" else 0, rz=-90 if face == "x" else 0):
            m.cyl(r, 0, 0.003, "steel", lin("77736c"), seg=6, b=0, shade=False)


def side(m, k):
    """The k-th side of something square standing at the middle: what is built facing +z is turned to it."""
    return m.at(ry=90 * k)


def crate_far(m, col, frame, mat="wood"):
    """A crate from far off: a box and the frame round its sides."""
    m.box(-0.475, 0.475, 0, 0.98, -0.475, 0.475, mat, col, b=0, grain=0)
    for k in range(4):
        with side(m, k):
            m.quad([(-0.4, 0.09, 0.4752), (0.4, 0.09, 0.4752), (0.4, 0.95, 0.4752), (-0.4, 0.95, 0.4752)], mat, col * 0.9)
            for s in (-1, 1):
                m.box(s * 0.5, s * 0.4, 0, 1.0, 0.4, 0.5, "wood", frame, b=0, grain=1)
            m.box(-0.4, 0.4, 0.9, 1.0, 0.475, 0.5, "wood", frame, b=0)


def crate_a(m):
    """A freight crate: lapped boards behind a frame, a diagonal brace on two sides, on skids."""
    if m.lod == 2:
        return crate_far(m, FRESH * 0.95, GREYED)
    m.box(-0.455, 0.455, 0.09, 0.95, -0.455, 0.455, "wood", lin("5a4a3a"), b=0)
    for x in (-0.36, 0, 0.36):
        m.box(x - 0.05, x + 0.05, 0, 0.09, -0.48, 0.48, "wood", DARK, tone=0.1)
    n = 6
    for k in range(4):
        with side(m, k):
            h = 0.86 / n
            for i in range(n):
                y = 0.09 + i * h
                m.box(-0.468, 0.468, y + 0.003, y + h - 0.003, 0.445, 0.468, "wood", FRESH, tone=0.13)
            for s in (-1, 1):
                a, b = (s * 0.5, s * 0.39) if k % 2 == 0 else (s * 0.468, s * 0.38)
                m.box(a, b, 0.09, 0.95, 0.468, 0.5, "wood", GREYED, tone=0.1)
            for y in (0.09, 0.85):
                m.box(-0.39 if k % 2 == 0 else -0.38, 0.39 if k % 2 == 0 else 0.38, y, y + 0.1, 0.468, 0.498, "wood", GREYED, tone=0.1)
            if k % 2 == 0:
                with m.at(0, 0.52, 0.483, rz=41.5):
                    m.box(-0.475, 0.475, -0.045, 0.045, -0.015, 0.012, "wood", GREYED, tone=0.1)
            nails(m, [(s * 0.445 + dx, y, 0.5) for s in (-1, 1) for y in (0.14, 0.3, 0.46, 0.62, 0.78, 0.9) for dx in (-0.02, 0.02)], "z")
    for i in range(7):
        x = -0.5 + i / 7
        m.box(x + 0.003, x + 1 / 7 - 0.003, 0.95, 0.975, -0.5, 0.5, "wood", FRESH, tone=0.13)
    for z in (-0.4, 0.4):
        m.box(-0.5, 0.5, 0.975, 1.0, z - 0.05, z + 0.05, "wood", GREYED, tone=0.1)
    m.mark(0, 0, 0.25, 0.32, 0.4705, 0.17)
    m.mark(1, 1, 0.471, 0.56, 0.0, 0.5, face="x")
    m.mark(0, 1, -0.471, 0.56, 0.0, 0.48, face="-x")


def crate_b(m):
    """A shipping case: ply sides painted drab, a batten frame, steel corners and straps."""
    drab, frame = lin("8b8c68"), lin("77775a")
    if m.lod == 2:
        return crate_far(m, drab, frame, "coat")
    for x in (-0.36, 0, 0.36):
        m.box(x - 0.06, x + 0.06, 0, 0.09, -0.49, 0.49, "wood", DARK, tone=0.1)
    m.box(-0.47, 0.47, 0.09, 0.96, -0.47, 0.47, "coat", drab, b=0.004)
    for k in range(4):
        with side(m, k):
            e = 0.5 if k % 2 == 0 else 0.471
            for s in (-1, 1):
                m.box(s * e, s * (e - 0.075), 0.09, 0.96, 0.47, 0.5, "wood", frame, tone=0.08)
            for y in (0.09, 0.485, 0.885):
                m.box(-e + 0.075, e - 0.075, y, y + 0.075, 0.47, 0.498, "wood", frame, tone=0.08)
            m.box(-0.0375, 0.0375, 0.165, 0.485, 0.47, 0.497, "wood", frame, tone=0.08)
            for s in (-1, 1):
                for y in (0.09, 0.86):
                    m.box(s * 0.503, s * 0.40, y, y + 0.1, 0.498, 0.503, "steel", lin("9a9a96"), b=0.001, shade=False)
            nails(m, [(s * (e - 0.037), y, 0.5) for s in (-1, 1) for y in (0.25, 0.4, 0.6, 0.75)], "z", 0.008)
    m.box(-0.5, 0.5, 0.96, 0.985, -0.5, 0.5, "coat", drab, b=0.004)
    for x in (-0.27, 0.27):
        m.box(x - 0.019, x + 0.019, 0.985, 0.989, -0.502, 0.502, "steel", lin("6f716f"), b=0.001, shade=False)
        for s in (-1, 1):
            m.box(x - 0.019, x + 0.019, 0.05, 0.988, s * 0.5, s * 0.5045, "steel", lin("6f716f"), b=0.001, shade=False)
    if m.lod < 2:                                                     # rope handles
        for s in (-1, 1):
            m.bent([(s * 0.505, 0.72, -0.11), (s * 0.53, 0.655, -0.07), (s * 0.535, 0.645, 0.0), (s * 0.53, 0.655, 0.07), (s * 0.505, 0.72, 0.11)], 0.011, "wood", lin("e2d3ae"), 6)
    pale = lin("d9d7c4")
    m.mark(3, 0, 0, 0.72, 0.4712, 0.42, 0.30, col=pale)
    m.mark(0, 1, 0.0, 0.725, -0.4712, 0.32, face="-z", col=pale)
    m.mark(1, 1, 0.4712, 0.725, 0.22, 0.26, face="x", col=pale)


def crate_c(m):
    """An open-slatted crate, sacks showing between the slats."""
    if m.lod == 2:
        return crate_far(m, FRESH * 0.8, FRESH * 0.9)
    for i, (x, y, z) in enumerate([(-0.2, 0.28, -0.2), (0.22, 0.27, 0.18), (-0.2, 0.3, 0.22), (0.2, 0.3, -0.22), (0.02, 0.62, 0.02), (-0.18, 0.66, -0.16), (0.2, 0.66, 0.14)]):
        r = 0.25
        prof = [(0, -0.17), (r * 0.75, -0.16), (r * 0.98, -0.07), (r, 0.03), (r * 0.8, 0.13), (0, 0.17)]
        m.lathe(prof, 12, "wood", lin("a8926e") * (0.75 + 0.07 * (i % 4)), (x, y, z), 80)
    # (A dark heart, so nobody is seen through it.)
    m.box(-0.40, 0.40, 0.1, 0.93, -0.40, 0.40, "wood", lin("3a2e24"), b=0, shade=False)
    for x in (-0.38, 0.38):
        m.box(x - 0.05, x + 0.05, 0, 0.08, -0.5, 0.5, "wood", DARK, tone=0.1)
    m.box(-0.47, 0.47, 0.08, 0.1, -0.47, 0.47, "wood", DARK, b=0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.box(sx * 0.468, sx * 0.395, 0.08, 0.97, sz * 0.468, sz * 0.395, "wood", GREYED, tone=0.1)
    for k in range(4):
        with side(m, k):
            e = 0.5 if k % 2 == 0 else 0.468
            for i in range(5):
                y = 0.09 + i * 0.178
                m.box(-e, e, y, y + 0.125, 0.468, 0.492, "wood", FRESH, tone=0.18)
            nails(m, [(s * 0.43 + dx, 0.15 + i * 0.178, 0.492) for s in (-1, 1) for i in range(5) for dx in (-0.018, 0.018)], "z")
    for i in range(6):
        x = -0.5 + i * 0.172
        m.box(x, x + 0.14, 0.97, 1.0, -0.5, 0.5, "wood", FRESH, tone=0.18)


def corrugated(L, pitch=0.278, deep=0.036, z=0.0):
    n = max(1, round(L / pitch))
    p = L / n
    out = [(-L / 2, z)]
    for i in range(n):
        x = -L / 2 + i * p
        out += [(x + p * 0.25, z), (x + p * 0.37, z - deep), (x + p * 0.75, z - deep), (x + p * 0.87, z)]
    return out + [(L / 2, z)]


def container_open(m, L=12.19):
    """A forty-foot box stood open at its +x end, its doors swung right back along its sides. x along it, z 0 to 2.44."""
    W, H = 2.44, 2.9
    x0, x1 = -L / 2, L / 2
    far = m.lod == 2
    grey, rail = lin("b9b8b0"), WHITE * 0.92
    # Walls: folded sheet, painted outside, in the makers' grey inside.
    for z, s in ((0.03, -1), (W - 0.03, 1)):
        path = [(x0 + 0.1, z), (x1 - 0.1, z)] if far else [(a, z + s * 0.012 - (b if s > 0 else -b)) for a, b in corrugated(L - 0.2, deep=0.036)]
        for mat, d, c in (("paint", 0.003 * s, WHITE), ("coat", -0.003 * s, grey)):
            m.sheet_side([(a, b + d) for a, b in path], 0.14, H - 0.1, mat, s if mat == "paint" else -s, c)
        m.shade((x0, 0.1, z - 0.02), (x1, H, z + 0.02))
    end = [(x0 + 0.05, 0.1), (x0 + 0.05, W - 0.1)] if far else [(x0 + 0.05 + b, a + W / 2) for a, b in corrugated(W - 0.2, pitch=0.28)]
    for mat, d, s, c in (("paint", -0.003, -1, WHITE), ("coat", 0.003, 1, grey)):
        m.sheet_side([(a + d, b) for a, b in end], 0.14, H - 0.1, mat, s, c, along="z")
    m.shade((x0 + 0.02, 0.1, 0), (x0 + 0.06, H, W))
    # Roof (ribs across it), floor of planks, rails, posts and castings.
    m.box(x0 + 0.05, x1 - 0.05, H - 0.055, H - 0.035, 0.04, W - 0.04, "paint", WHITE * 0.95, b=0)
    m.box(x0 + 0.05, x1 - 0.05, H - 0.075, H - 0.056, 0.05, W - 0.05, "coat", grey * 0.95, b=0)
    if not far:
        for i in range(int(L / 0.55)):
            x = x0 + 0.3 + i * 0.55
            m.box(x, x + 0.18, H - 0.04, H - 0.018, 0.1, W - 0.1, "paint", WHITE * 0.95, b=0.008, shade=False)
    n = 1 if far else 14
    for i in range(n):
        a = 0.05 + (W - 0.1) * i / n
        m.box(x0 + 0.05, x1 - 0.1, 0.12, 0.16, a + 0.002, a + (W - 0.1) / n - 0.002, "wood", lin("8d6f55"), b=0.002, grain=0, tone=0.12)
    for z in (0, W - 0.07):
        m.box(x0, x1, H - 0.1, H - 0.01, z, z + 0.07, "paint", rail, b=0.008)
        m.box(x0, x1, 0.0, 0.15, z, z + 0.07, "paint", rail, b=0.008)
    m.box(x0, x0 + 0.08, H - 0.12, H - 0.01, 0, W, "paint", rail, b=0.008)
    m.box(x0, x0 + 0.08, 0, 0.15, 0, W, "paint", rail, b=0.008)
    m.box(x1 - 0.1, x1, H - 0.24, H - 0.01, 0, W, "paint", rail, b=0.008)
    m.box(x1 - 0.1, x1, 0, 0.16, 0, W, "paint", rail, b=0.008)
    for x in (x0, x1 - 0.14):
        for z in (0, W - 0.14):
            m.box(x, x + 0.14, 0.1, H - 0.05, z, z + 0.14, "paint", rail, b=0.01)
            for y in (0, H - 0.118):
                m.box(x - 0.006, x + 0.146, y, y + 0.118, z - 0.006, z + 0.146, "paint", rail * 0.85, b=0.012)
                if not far:
                    zz = z - 0.0065 if z == 0 else z + 0.1465
                    m.box(x + 0.035, x + 0.105, y + 0.03, y + 0.09, zz - 0.0008, zz + 0.0008, "black", BLACK, b=0, shade=False)
    # The doors, back along the sides: four bars and their cams, handles, gaskets.
    leaf = W / 2 - 0.02
    for s, z in ((-1, -0.035), (1, W + 0.035)):
        m.box(x1 - leaf, x1 - 0.02, 0.16, H - 0.15, z - 0.022, z + 0.022, "paint", WHITE, b=0.006)
        o = z + s * 0.022
        if not far:
            for y in (0.45, 1.0, 1.55, 2.1):
                m.box(x1 - leaf + 0.09, x1 - 0.1, y, y + 0.32, o, o + s * 0.014, "paint", WHITE, b=0.012, shade=False)
            for k in (0.28, 0.82):
                q = o + s * 0.05
                m.rod((x1 - k, 0.18, q), (x1 - k, H - 0.17, q), 0.017, "steel", STEEL * 0.8, 10, shade=True)
                for y in (0.22, 0.95, 1.75, H - 0.25):
                    m.box(x1 - k - 0.05, x1 - k + 0.05, y - 0.03, y + 0.03, o, q + s * 0.022, "steel", STEEL * 0.7, b=0.004, shade=False)
                m.rod((x1 - k, 1.18, q), (x1 - k + 0.36, 1.18, q + s * 0.012), 0.012, "steel", STEEL * 0.8, 8)
        m.box(x1 - leaf - 0.012, x1 - leaf + 0.012, 0.16, H - 0.15, z - 0.03, z + 0.03, "black", BLACK, b=0.004)
        for y in (0.4, 1.1, 1.9, 2.55):
            m.cyl(0.02, y, y + 0.12, "steel", STEEL * 0.7, (x1 - 0.005, 0, z), 10)
    pale = lin("e9e8e2")
    for s, z, f in ((-1, 0.0, "-z"), (1, W, "z")):
        zz = z + s * 0.022
        m.mark(2, 1, s * (L / 2 - 1.1) if s < 0 else x0 + 1.1, H - 0.42, zz, 1.25, 0.42, face=f, col=pale, wide=2)
    m.mark(2, 1, x0 - 0.02, H - 0.5, W * 0.5, 1.2, 0.42, face="-x", col=pale, wide=2)


def _sheet_side(self, path, y0, y1, mat, s, col=WHITE, along="x"):
    """One side of a folded sheet: `s` is which way it looks, along z (or along x, for one that runs along z)."""
    path = np.asarray(path, float)
    P, N, U = [], [], []
    run = 0
    for a, b in zip(path[:-1], path[1:]):
        d = b - a
        L = np.linalg.norm(d)
        n = np.array([d[1], 0, -d[0]]) / L
        if (n[2] if along == "x" else n[0]) * s < 0:
            n = -n
        q = [np.array([e[0], y, e[1]]) for e, y in ((a, y0), (b, y0), (b, y1), (a, y1))]
        u = [(run, -y0), (run + L, -y0), (run + L, -y1), (run, -y1)]
        run += L
        for t in ((0, 1, 2), (0, 2, 3)):
            P.append([q[k] for k in t]); N.append([n] * 3); U.append([u[k] for k in t])
    self.add(mat, P, N, U, col)


Model.sheet_side = _sheet_side


def bin_round(m):
    """A park litter bin: steel strips round a liner, a spun hood on four posts. Its middle at z 0.3."""
    with m.at(0, 0, 0.3):
        m.cyl(0.215, 0.0, 0.05, "steel", STEEL * 0.35, seg=24)
        m.lathe([(0.2, 0.05), (0.2, 0.80), (0.19, 0.80), (0.185, 0.5), (0, 0.5)], 24, "black", BLACK * 1.4, crease=30)
        n = 24 if m.lod == 0 else 14
        if m.lod < 2:
            for i in range(n):
                with m.at(ry=360 * i / n):
                    m.box(-0.0175, 0.0175, 0.07, 0.80, 0.226, 0.234, "paint", WHITE, b=0.002, shade=i % 2 == 0)
        else:
            m.cyl(0.232, 0.07, 0.8, "paint", WHITE * 0.7, seg=24)
        for y in (0.07, 0.42, 0.78):
            m.lathe([(0.234, y), (0.246, y), (0.246, y + 0.035), (0.234, y + 0.035)], 28, "paint", WHITE * 0.95, crease=20, wear=[0.5] * 4, shade=False)
        # The bag folded over the liner's lip.
        m.lathe([(0.212, 0.735), (0.222, 0.76), (0.218, 0.805), (0.205, 0.815), (0.188, 0.80), (0.184, 0.7)], 30, "black", lin("2a2b2e"), crease=70, shade=False)
        for i in range(4):
            with m.at(ry=45 + 90 * i):
                m.box(-0.011, 0.011, 0.79, 0.92, 0.222, 0.232, "paint", WHITE * 0.95, b=0.002)
        m.lathe([(0.0, 0.905), (0.235, 0.905), (0.252, 0.905), (0.255, 0.92), (0.24, 0.945), (0.18, 0.985), (0.10, 1.01), (0.0, 1.02)], 32, "paint",
                WHITE, crease=50, wear=[0, 0, .8, .8, 0, 0, 0, 0])
        m.box(-0.07, 0.07, 0.52, 0.66, 0.2345, 0.2375, "coat", lin("e8e8e4"), b=0.001, shade=False)
        m.mark(3, 2, 0, 0.59, 0.2385, 0.12, col=lin("1e5c37"))


def postbox(m):
    """A street post box: sheet steel, a round top, a pull-down hopper, on four feet."""
    for x in (-0.25, 0.25):
        for z in (0.09, 0.61):
            m.box(x - 0.03, x + 0.03, 0, 0.14, z - 0.03, z + 0.03, "paint", WHITE * 0.9, b=0.004)
    n = 14 if m.lod == 0 else 8 if m.lod == 1 else 5
    arc = [(1.25 - 0.27 * (1 - math.sin(math.pi * i / n)) if 0 < i < n else 0.98, 0.35 + 0.31 * math.cos(math.pi * i / n)) for i in range(n + 1)]
    m.prism([(0.13, 0.66)] + arc + [(0.13, 0.04)], -0.30, 0.30, 0, "paint", crease=32)
    for x in (-0.302, 0.302):                                           # the flanges the sides are folded to
        k = [(0.13, 0.672)] + [(y + 0.006, 0.35 + (z - 0.35) * 1.03) for y, z in arc] + [(0.13, 0.028)]
        m.prism(k, x - 0.008, x + 0.008, 0, "paint", WHITE * 0.96, crease=32, wear=0.45, shade=False)
    # The hopper: a hood over the door, its handle.
    m.box(-0.22, 0.22, 0.90, 0.925, 0.60, 0.72, "paint", WHITE, b=0.006)
    m.box(-0.2, 0.2, 0.70, 0.90, 0.655, 0.677, "paint", WHITE * 0.92, b=0.008)
    m.rod((-0.13, 0.86, 0.71), (0.13, 0.86, 0.71), 0.009, "steel", STEEL, 10, shade=True)
    for x in (-0.12, 0.12):
        m.rod((x, 0.86, 0.67), (x, 0.86, 0.71), 0.007, "steel", STEEL, 8)
    m.box(-0.2, 0.2, 0.24, 0.56, 0.655, 0.667, "paint", WHITE * 0.96, b=0.006)
    m.cyl(0.018, 0, 0.012, "steel", STEEL, (0.15, 0.40, 0.663), 12) if m.lod else None
    m.box(-0.11, 0.11, 0.585, 0.675, 0.66, 0.664, "coat", lin("efeee8"), b=0.001, shade=False)
    m.mark(2, 2, 0, 0.63, 0.6652, 0.19, 0.085, col=lin("16305c"))
    m.mark(2, 2, 0.3112, 0.66, 0.35, 0.42, face="x", col=lin("e9e9e4"))
    m.mark(2, 2, -0.3112, 0.66, 0.35, 0.42, face="-x", col=lin("e9e9e4"))


def newsbox(m):
    """A coin newspaper box: a day's front page in its window, on a pedestal."""
    m.box(-0.13, 0.13, 0, 0.03, 0.1, 0.36, "steel", STEEL * 0.5)
    m.box(-0.045, 0.045, 0.03, 0.22, 0.19, 0.27, "steel", STEEL * 0.5)
    m.prism([(0.2, 0.0), (0.2, 0.44), (0.9, 0.44), (1.0, 0.36), (1.04, 0.0)], -0.255, 0.255, 0, "paint", crease=20)
    for x in (-0.255, 0.255):
        m.prism([(0.195, -0.006), (0.195, 0.448), (0.903, 0.448), (1.008, 0.365), (1.048, -0.006)], x - 0.007, x + 0.007, 0, "paint", WHITE * 0.95, crease=20, wear=0.5, shade=False)
    m.box(-0.215, 0.215, 0.47, 0.89, 0.436, 0.452, "paint", WHITE * 0.9, b=0.005)
    m.box(-0.18, 0.18, 0.55, 0.86, 0.449, 0.4535, "black", BLACK, b=0)
    m.mark(0, 3, 0, 0.695, 0.4555, 0.27, 0.30, col=lin("e6e2d6")) if m.lod < 2 else None
    m.rod((-0.12, 0.505, 0.475), (0.12, 0.505, 0.475), 0.008, "steel", STEEL, 8)
    m.box(0.09, 0.2, 0.90, 0.985, 0.36, 0.425, "steel", STEEL * 0.8, b=0.006)
    m.box(0.12, 0.17, 0.955, 0.96, 0.42, 0.427, "black", BLACK, b=0, shade=False)
    m.box(-0.2, 0.2, 0.28, 0.4, 0.4405, 0.443, "coat", lin("efece2"), b=0, shade=False)


def cabinet(m):
    """A roadside equipment cabinet 1.2 m wide, 1.4 m tall: two doors, louvres, hinges, on a plinth."""
    m.box(-0.63, 0.63, 0, 0.1, 0, 0.7, "concrete", WHITE * 0.9, b=0.012)
    m.box(-0.6, 0.6, 0.1, 1.38, 0.02, 0.64, "paint", WHITE, b=0.006)
    m.box(-0.63, 0.63, 1.38, 1.42, 0.0, 0.69, "paint", WHITE * 0.95, b=0.008)
    m.prism([(1.42, 0.0), (1.42, 0.69), (1.45, 0.4), (1.45, 0.3)], -0.62, 0.62, 0, "paint", WHITE * 0.95)
    for s in (-1, 1):
        a, b = (0.008, 0.575)
        m.box(s * a, s * b, 0.15, 1.34, 0.64, 0.655, "paint", WHITE, b=0.006)
        for lo in (0.24, 1.08):
            k = 6 if m.lod == 0 else 0
            for i in range(k):
                y = lo + i * 0.03
                with m.at(s * 0.29, y, 0.657, rx=38):
                    m.box(-0.17, 0.17, -0.002, 0.018, -0.003, 0.003, "paint", WHITE * 0.95, b=0.001)
            if m.lod < 2:
                m.box(s * 0.29 - 0.18, s * 0.29 + 0.18, lo - 0.012, lo + 0.182, 0.654, 0.6562, "black", BLACK * 1.2, b=0, shade=False)
        for y in (0.3, 0.75, 1.2):
            m.cyl(0.011, y - 0.045, y + 0.045, "steel", STEEL * 0.8, (s * 0.585, 0, 0.653), 8)
    m.box(0.03, 0.055, 0.70, 0.86, 0.655, 0.672, "steel", STEEL, b=0.004)
    m.rod((0.042, 0.80, 0.685), (0.042, 0.71, 0.70), 0.009, "steel", STEEL, 8)
    m.box(-0.40, -0.18, 0.78, 0.98, 0.655, 0.6575, "coat", lin("f0c62c"), b=0, shade=False)
    m.mark(1, 2, -0.29, 0.885, 0.6592, 0.17, col=lin("151515"))
    m.mark(0, 1, 0.3, 0.9, 0.6562, 0.16, 0.12, col=lin("202020"))


def meter(m):
    """A single-space parking meter."""
    m.cyl(0.055, 0, 0.02, "steel", STEEL * 0.5, (0, 0, 0.095), 14)
    m.cyl(0.025, 0.02, 1.06, "steel", STEEL * 0.72, (0, 0, 0.095), 14)
    m.lathe([(0.025, 1.04), (0.045, 1.05), (0.05, 1.075), (0.05, 1.09)], 16, "paint", WHITE * 0.9, (0, 0, 0.095), 50)
    # The head: a rounded slab, its glass up top in front, the slot and the dial below it.
    n = 12 if m.lod == 0 else 6
    top = [(0.088 * math.cos(math.pi * i / n), 1.255 + 0.095 * math.sin(math.pi * i / n)) for i in range(n + 1)]
    out = [(-0.07, 1.075), (0.07, 1.075), (0.088, 1.11)] + top + [(-0.088, 1.11)]
    m.prism(out, 0.012, 0.178, 2, "paint", crease=35)
    k = [((x) * 0.9, 1.21 + (y - 1.21) * 0.9) for x, y in out]
    m.prism(k, 0.0, 0.19, 2, "paint", WHITE * 0.95, crease=35, wear=0.25, shade=False)
    g = [(0.062 * math.cos(math.pi * i / n), 1.25 + 0.066 * math.sin(math.pi * i / n)) for i in range(n + 1)] + [(-0.062, 1.215), (0.062, 1.215)]
    m.prism(g, 0.18, 0.193, 2, "glass", BLACK, crease=30, shade=False)
    m.box(-0.035, 0.035, 1.225, 1.265, 0.1925, 0.1945, "coat", lin("aebc9c"), b=0, shade=False)
    m.box(-0.045, 0.045, 1.115, 1.195, 0.188, 0.196, "steel", STEEL * 0.8, b=0.003, shade=False)
    m.box(-0.018, 0.018, 1.165, 1.17, 0.1955, 0.197, "black", BLACK, b=0, shade=False)
    with m.at(0, 1.138, 0.196, rx=90):
        m.cyl(0.013, 0, 0.012, "steel", STEEL, seg=12, shade=False)


def bollard(m):
    """A cast iron bollard, 0.95 m, round, banded, with a domed head."""
    m.lathe([(0, 0), (0.105, 0), (0.105, 0.04), (0.098, 0.06), (0.09, 0.075), (0.088, 0.70), (0.094, 0.705), (0.094, 0.725), (0.088, 0.73), (0.088, 0.735),
             (0.0885, 0.81), (0.094, 0.815), (0.094, 0.84), (0.082, 0.85), (0.078, 0.90), (0.09, 0.915), (0.09, 0.935), (0.078, 0.965), (0.045, 0.99), (0, 1.0)],
            22, "paint", WHITE, crease=40, wear=[0, 0, .8, .4, 0, 0, .8, .8, 0, 0, 0, .8, .8, 0, 0, .8, .8, .2, 0, 0])
    m.lathe([(0.0888, 0.735), (0.0905, 0.738), (0.0905, 0.805), (0.0888, 0.808)], 22, "coat", lin("f1f0ea"), crease=20, shade=False)


def bollard_heavy(m):
    """A concrete-filled pipe in worn safety yellow."""
    m.lathe([(0, 0), (0.198, 0), (0.198, 0.80), (0.19, 0.815), (0.17, 0.83), (0.09, 0.85), (0, 0.855)], 28, "coat", lin("e0a91c"), crease=45,
            wear=[0, 0, 1, 1, .3, 0, 0])
    for y in (0.36, 0.60):
        m.lathe([(0.1985, y), (0.2, y + 0.002), (0.2, y + 0.108), (0.1985, y + 0.11)], 28, "coat", lin("26262a"), crease=20, shade=False)


def letterbox(m, y):
    """The box itself: a tunnel of galvanised sheet with a door in front and a flag."""
    n = 12 if m.lod == 0 else 6 if m.lod == 1 else 4
    arc = [(0.096 * math.cos(math.pi * i / n), y + 0.125 + 0.105 * math.sin(math.pi * i / n)) for i in range(n + 1)]
    m.prism([(-0.096, y + 0.004), (0.096, y + 0.004)] + arc, 0.06, 0.5, 2, "paint", crease=35)
    rim = [(-0.103, y), (0.103, y)] + [(0.103 * math.cos(math.pi * i / n), y + 0.125 + 0.112 * math.sin(math.pi * i / n)) for i in range(n + 1)]
    m.prism(rim, 0.492, 0.512, 2, "paint", WHITE * 0.95, crease=35, wear=0.5, shade=False)
    m.prism(rim, 0.055, 0.068, 2, "paint", WHITE * 0.95, crease=35, wear=0.5, shade=False)
    m.box(-0.014, 0.014, y + 0.19, y + 0.215, 0.512, 0.535, "steel", STEEL, b=0.003, shade=False)
    m.box(0.099, 0.104, y + 0.07, y + 0.255, 0.30, 0.318, "coat", lin("c22a1e"), b=0.001, shade=False)
    m.box(0.099, 0.104, y + 0.2, y + 0.262, 0.318, 0.395, "coat", lin("c22a1e"), b=0.001, shade=False)


def mailbox_post(m):
    m.box(-0.047, 0.047, 0, 0.99, 0.17, 0.265, "wood", GREYED, b=0.006)
    m.box(-0.04, 0.04, 0.90, 0.975, 0.02, 0.47, "wood", GREYED, b=0.006)
    with m.at(0, 0.78, 0.33, rx=-48):
        m.box(-0.03, 0.03, -0.14, 0.14, -0.022, 0.022, "wood", GREYED, b=0.004)
    m.box(-0.085, 0.085, 0.975, 1.0, 0.07, 0.49, "wood", DARK, b=0.004)
    letterbox(m, 1.0)
    m.mark(0, 1, 0, 0.62, 0.2665, 0.085, 0.07, col=lin("eceae2"))


def mailbox_brick(m):
    m.box(-0.22, 0.22, 0, 0.95, 0.05, 0.49, "brick", WHITE, b=0.006)
    m.box(-0.265, 0.265, 0.95, 1.0, 0.005, 0.535, "concrete", lin("e6dcc6"), b=0.012)
    letterbox(m, 1.0)


def boards(m, x0, x1, y0, y1, z, n, mat, col, horizontal=True, t=0.018, lap=0.35, tone=0.06):
    """A wall of boards facing +z, each lying over the one below it."""
    if m.lod == 2:
        m.box(x0, x1, y0, y1, z - 0.02, z + t, mat, col, b=0, grain=0 if horizontal else 1)
        return
    for i in range(n):
        if horizontal:
            h = (y1 - y0) / n
            with m.at(0, y0 + i * h, z, rx=math.degrees(math.atan2(t * lap, h)) * 1.6):
                m.box(x0, x1, 0, h * 1.08, -0.004, t - 0.004, mat, col, b=0.003, grain=0, tone=tone, shade=False)
        else:
            w = (x1 - x0) / n
            m.box(x0 + i * w + 0.0015, x0 + (i + 1) * w - 0.0015, y0, y1, z, z + t, mat, col, b=0.003, grain=1, tone=tone, shade=False)


def shed(m, w=1.2, d=2.0):
    """A garden shed, 2.4 by 2: lapped siding, white corners, shingles, a braced double door, a window."""
    m.box(-w - 0.05, w + 0.05, 0, 0.09, 0, d + 0.09, "concrete", WHITE * 0.85, b=0.01)
    m.box(-w + 0.02, w - 0.02, 0.09, 2.1, 0.02, d - 0.02, "siding", WHITE * 0.7, b=0)
    trim = lin("eeece4")
    for k, (cx, cz, half) in enumerate([(0, d / 2, w), (0, d / 2, d / 2), (0, d / 2, w), (0, d / 2, d / 2)]):
        with m.at(cx, 0, cz, ry=90 * k):
            z = (d / 2 if k % 2 == 0 else w) - 0.02
            boards(m, -half + 0.01, half - 0.01, 0.09, 2.12, z, 12, "siding", WHITE)
            for s in (-1, 1):
                m.box(s * half, s * (half - 0.09), 0.09, 2.12, z + 0.012, z + 0.032, "trim", trim, b=0.004)
    # Gables and the roof: two slopes of shingles in courses, a ridge cap, white barge boards.
    for x, s in ((-w, -1), (w, 1)):
        m.prism([(2.1, 0), (2.1, d), (2.70, d / 2 + 0.05)], x - 0.012, x + 0.012, 0, "siding", WHITE * 0.96)
    run, rise = d / 2 + 0.16, 0.65
    ang = math.degrees(math.atan2(rise, run))
    L = math.hypot(rise, run)
    n = 1 if m.lod == 2 else 9 if m.lod == 0 else 5
    for s in (-1, 1):
        with m.at(0, 2.75, d / 2 + 0.05, ry=0 if s > 0 else 180):
            with m.at(rx=ang):
                m.box(-w - 0.12, w + 0.12, -0.05, -0.015, 0, L, "wood", DARK, b=0)
                for i in range(n):
                    a = L * i / n
                    with m.at(0, -0.012, a, rx=1.6 if n > 1 else 0):
                        m.box(-w - 0.13, w + 0.13, 0, 0.012, 0, L / n * 1.06, "shingle", WHITE, b=0.003, shade=False)
                for x in (-w - 0.135, w + 0.115):
                    m.box(x, x + 0.02, -0.12, 0.0, 0, L, "trim", trim, b=0.003)
    m.box(-w - 0.13, w + 0.13, 2.735, 2.76, d / 2 - 0.04, d / 2 + 0.14, "shingle", WHITE * 0.85, b=0.008)
    # Door leaves: planks, a Z of braces, strap hinges, a hasp.
    z = d + 0.012
    m.box(-0.70, 0.70, 1.98, 2.07, z, z + 0.03, "trim", trim, b=0.004)
    for s in (-1, 1):
        m.box(s * 0.70, s * 0.62, 0.09, 1.98, z, z + 0.03, "trim", trim, b=0.004)
        boards(m, min(s * 0.006, s * 0.615), max(s * 0.006, s * 0.615), 0.11, 1.97, z, 5, "siding", WHITE * 0.82, horizontal=False)
        for y in (0.22, 1.72):
            m.box(s * 0.02, s * 0.6, y, y + 0.1, z + 0.018, z + 0.036, "trim", trim, b=0.003)
        with m.at(s * 0.31, 1.02, z + 0.026, rz=s * 67):
            m.box(-0.73, 0.73, -0.045, 0.045, -0.008, 0.008, "trim", trim, b=0.003)
        for y in (0.27, 1.77):
            m.box(s * 0.28, s * 0.66, y - 0.018, y + 0.018, z + 0.036, z + 0.041, "steel", BLACK * 3, b=0.001, shade=False)
    m.box(-0.05, 0.05, 0.98, 1.02, z + 0.036, z + 0.05, "steel", STEEL * 0.5, b=0.003)
    # A window in the right-hand wall.
    with m.at(w - 0.02, 1.52, d / 2, ry=90):
        m.box(-0.42, 0.42, -0.34, 0.34, 0.02, 0.05, "trim", trim, b=0.004)
        m.box(-0.35, 0.35, -0.27, 0.27, 0.045, 0.053, "glass", lin("232b2e"), b=0, shade=False)
        m.box(-0.012, 0.012, -0.27, 0.27, 0.05, 0.062, "trim", trim, b=0.002)
        m.box(-0.35, 0.35, -0.012, 0.012, 0.05, 0.062, "trim", trim, b=0.002)


def metal_shed(m, w=0.9, d=1.2):
    """A small steel shed: ribbed sheet, a low gable, sliding doors."""
    def ribs(half, z, y0, y1, s=1):
        path = [(-half, z), (half, z)] if m.lod == 2 else [(a, z + b * 0.35) for a, b in corrugated(half * 2, pitch=0.11, deep=0.03)]
        m.sheet_side(path, y0, y1, "paint", 1)
    m.box(-w + 0.03, w - 0.03, 0, 1.6, 0.03, d - 0.03, "paint", WHITE * 0.5, b=0)
    for k, half in ((0, w), (1, d / 2), (2, w), (3, d / 2)):
        with m.at(0, 0, d / 2, ry=90 * k):
            ribs(half, d / 2 if k % 2 == 0 else w, 0.05, 1.6)
            m.box(-half, half, 0, 0.07, (d / 2 if k % 2 == 0 else w) - 0.02, (d / 2 if k % 2 == 0 else w) + 0.008, "paint", WHITE * 0.85)
            for s in (-1, 1):
                e = d / 2 if k % 2 == 0 else w
                m.box(s * (half + 0.006), s * (half - 0.05), 0.05, 1.6, e - 0.01, e + 0.008, "coat", lin("d9d9d2"), b=0.003)
    for x in (-w, w):
        m.prism([(1.6, 0), (1.6, d), (1.9, d / 2 + 0.04)], x - 0.008, x + 0.008, 0, "coat", lin("cfcfc8"))
    run, rise = d / 2 + 0.06, 0.33
    ang, L = math.degrees(math.atan2(rise, run)), math.hypot(rise, run)
    for s in (-1, 1):
        with m.at(0, 1.95, d / 2 + 0.04, ry=0 if s > 0 else 180):
            with m.at(rx=ang):
                m.box(-w - 0.05, w + 0.05, -0.02, 0, 0, L, "coat", lin("a9aba6"), b=0.004)
                if m.lod < 2:
                    for i in range(8):
                        x = -w + i * (2 * w / 7)
                        m.box(x - 0.012, x + 0.012, 0, 0.018, 0, L, "coat", lin("a9aba6"), b=0.004, shade=False)
    m.box(-w - 0.05, w + 0.05, 1.935, 1.958, d / 2 - 0.02, d / 2 + 0.1, "coat", lin("9c9e99"), b=0.006)
    for (a, b, z) in ((-0.72, 0.05, d + 0.004), (0.0, 0.72, d + 0.016)):
        m.box(a, b, 0.07, 1.52, z, z + 0.012, "coat", lin("e2e2da"), b=0.004)
        for i in range(4):
            x = a + (b - a) * (i + 0.6) / 4.2
            m.box(x, x + 0.05, 0.12, 1.47, z + 0.012, z + 0.019, "coat", lin("e2e2da"), b=0.006, shade=False)
    m.box(-0.8, 0.8, 1.52, 1.58, d, d + 0.04, "coat", lin("b9bab4"), b=0.004)
    m.box(0.04, 0.065, 0.7, 0.86, d + 0.028, d + 0.045, "steel", STEEL * 0.6, b=0.004)


def wheelie(m):
    """A two-wheeled bin: tapered, ribbed, a lid with a lip, a bar and wheels at the back. Its middle at z 0.39."""
    with m.at(0, 0, 0.39):
        def taper(x, y, z):
            k = 0.84 + 0.16 * (y / 0.98)
            return x * k, y, z * k
        def slab(x0, x1, y0, y1, z0, z1, col, mat="plastic"):
            P, N, U = [], [], []
            c = lambda i: taper(x1 if i & 1 else x0, y1 if i & 2 else y0, z1 if i & 4 else z0)
            for f, n in (((0, 1, 3, 2), (0, 0, -1)), ((4, 5, 7, 6), (0, 0, 1)), ((0, 2, 6, 4), (-1, 0, 0)), ((1, 3, 7, 5), (1, 0, 0)), ((2, 3, 7, 6), (0, 1, 0)), ((0, 1, 5, 4), (0, -1, 0))):
                p = [np.array(c(i)) for i in f]
                nn = np.cross(p[1] - p[0], p[3] - p[0]); nn /= np.linalg.norm(nn)
                nn = nn if np.dot(nn, n) > 0 else -nn
                u = [((q[0] if n[0] == 0 else q[2]), -q[1] if n[1] == 0 else q[2]) for q in p]
                for t in ((0, 1, 2), (0, 2, 3)):
                    P.append([p[i] for i in t]); N.append([nn] * 3); U.append([u[i] for i in t])
            m.add(mat, P, N, U, col)
        n = 9 if m.lod == 0 else 5 if m.lod == 1 else 3
        r = 0.06
        # Body: a rounded square, drawn in toward the foot.
        ring = []
        for (cx, cz, a0) in ((0.235, 0.26, 0), (-0.235, 0.26, 90), (-0.235, -0.26, 180), (0.235, -0.26, 270)):
            for i in range(n if m.lod < 2 else 2):
                a = math.radians(a0 + 90 * i / ((n if m.lod < 2 else 2) - 1))
                ring.append((cx + r * math.cos(a), cz + r * math.sin(a), math.cos(a), math.sin(a)))
        lv = [(0.05, 0.83), (0.09, 0.85), (0.93, 0.985), (0.935, 1.03), (0.985, 1.035)]
        P, N, U, W = [], [], [], []
        for (y0, k0), (y1, k1) in zip(lv[:-1], lv[1:]):
            for i in range(len(ring)):
                a, b = ring[i], ring[(i + 1) % len(ring)]
                sl = (k0 - k1) * 0.3 / max(y1 - y0, 1e-3)
                q = [((a[0] * k0, y0, a[1] * k0), (a[2], sl, a[3])), ((b[0] * k0, y0, b[1] * k0), (b[2], sl, b[3])),
                     ((b[0] * k1, y1, b[1] * k1), (b[2], sl, b[3])), ((a[0] * k1, y1, a[1] * k1), (a[2], sl, a[3]))]
                for t in ((0, 1, 2), (0, 2, 3)):
                    P.append([q[j][0] for j in t]); N.append([np.array(q[j][1]) / np.linalg.norm(q[j][1]) for j in t])
                    U.append([(q[j][0][0] + q[j][0][2], -q[j][0][1]) for j in t]); W.append([0.0] * 3)
        m.add("plastic", P, N, U, WHITE, np.array(W))
        m.shade((-0.25, 0.05, -0.28), (0.25, 0.97, 0.28))
        if m.lod == 0:
            for s in (-1, 1):
                slab(s * 0.17 - 0.012, s * 0.17 + 0.012, 0.12, 0.88, 0.318, 0.327, WHITE)
            slab(-0.12, 0.12, 0.55, 0.74, 0.318, 0.322, WHITE * 0.92)
        m.box(-0.27, 0.27, 0.94, 1.02, -0.30, 0.30, "black", BLACK * 0.6, b=0, shade=False)
        # Lid: a shallow dome with a lip, hinged on a bar behind.
        lid = [(-0.335, 1.0), (0.355, 0.985), (0.36, 1.01), (0.30, 1.045), (0.05, 1.068), (-0.28, 1.058), (-0.335, 1.03)]
        m.prism([(y, z) for z, y in lid], -0.305, 0.305, 0, "plastic", WHITE * 0.96, crease=40, wear=0.2)
        m.box(-0.1, 0.1, 0.985, 1.0, 0.345, 0.385, "plastic", WHITE * 0.96, b=0.005)
        m.rod((-0.27, 0.985, -0.37), (0.27, 0.985, -0.37), 0.014, "plastic", WHITE * 0.9, 10)
        for x in (-0.25, 0.25):
            m.box(x - 0.018, x + 0.018, 0.93, 1.0, -0.375, -0.28, "plastic", WHITE * 0.9, b=0.004)
        for x in (-0.255, 0.255):
            with m.at(x, 0.1, -0.29, rz=90):
                m.lathe([(0, -0.024), (0.06, -0.024), (0.07, -0.02), (0.1, -0.022), (0.1, 0.022), (0.07, 0.02), (0.06, 0.024), (0, 0.024)], 20, "black", BLACK, crease=30)
        m.rod((-0.25, 0.1, -0.29), (0.25, 0.1, -0.29), 0.01, "steel", STEEL * 0.6, 8)
        m.mark(3, 2, 0, 0.62, 0.3215 * 0.965, 0.17, col=lin("dadad4"))


def fence(m, half=1.5, h=1.8):
    """Three metres of board fence: boards of odd shades with gaps, two rails behind, posts, a cap."""
    for s in (-1, 1):
        m.box(s * half, s * (half - 0.1), 0, h + 0.08, 0.005, 0.105, "wood", DARK, b=0.006, grain=1)
        m.box(s * (half + 0.008), s * (half - 0.108), h + 0.08, h + 0.115, -0.003, 0.113, "wood", DARK, b=0.01, grain=0)
    n = 20
    w = (half * 2 - 0.2) / n
    cedar = lin("d8c6ae")
    if m.lod == 2:
        m.box(-half + 0.1, half - 0.1, 0.03, h, 0.045, 0.063, "wood", cedar, b=0, grain=1)
    else:
        # (The boards don't quite meet; behind the gaps it is dark, so nobody is seen through it.)
        m.box(-half + 0.1, half - 0.1, 0.04, h - 0.01, 0.040, 0.0445, "wood", lin("3a2e24"), b=0, grain=1, shade=False)
        for i in range(n):
            x = -half + 0.1 + i * w
            dy = (m.rng.random() - 0.5) * 0.012
            c = cedar * (0.78 + 0.44 * m.rng.random()) * np.array([1, 1 + 0.05 * (m.rng.random() - 0.5), 1 + 0.12 * (m.rng.random() - 0.5)])
            m.box(x + 0.003, x + w - 0.003, 0.03 + dy, h + dy, 0.045, 0.063, "wood", c, b=0.003, grain=1, shade=i % 3 == 0)
            nails(m, [(x + w * k, y, 0.063) for k in (0.25, 0.75) for y in (0.33, h - 0.27)], "z", 0.005)
    for y in (0.28, h - 0.32):
        m.box(-half + 0.1, half - 0.1, y, y + 0.09, 0.01, 0.045, "wood", DARK, b=0.004, grain=0)
    m.box(-half + 0.1, half - 0.1, h - 0.005, h + 0.03, 0.0, 0.11, "wood", DARK, b=0.006, grain=0)


def tyre(m):
    """A bald car tyre, lying flat: 0.65 across, 0.2 deep."""
    R, r = 0.325, 0.2
    m.lathe([(r, 0.03), (r + 0.012, 0.012), (0.245, 0.002), (0.285, 0.008), (0.312, 0.03), (R, 0.052), (R, 0.148), (0.312, 0.17), (0.285, 0.192), (0.245, 0.198),
             (r + 0.012, 0.188), (r, 0.17), (r + 0.008, 0.165), (0.262, 0.16), (0.298, 0.13), (0.298, 0.07), (0.262, 0.04), (r + 0.008, 0.035), (r, 0.03)],
            40, "rubber", WHITE * 0.9, crease=50, shade=False)
    if m.lod == 0:
        n = 60
        for i in range(n):
            with m.at(ry=360 * i / n):
                for s in (-1, 1):
                    with m.at(0, 0.1 + s * 0.026, R, rz=s * 24):
                        m.box(-0.0115, 0.0115, -0.022, 0.022, -0.004, 0.003, "rubber", WHITE * 0.75, b=0.002, shade=False)
    for k in range(12):
        with m.at(ry=30 * k):
            m.shade((-0.07, 0.01, 0.215), (0.07, 0.19, 0.31))


def wheelbarrow(m):
    """A contractor's barrow: pressed tray with a load of soil, wooden shafts, one fat tyre in front."""
    # The tray: four sloped sides, inside and out.
    lo, hi = [(-0.17, 0.33, 0.62), (0.17, 0.33, 0.62), (0.17, 0.33, 1.0), (-0.17, 0.33, 1.0)], [(-0.3, 0.58, 0.42), (0.3, 0.58, 0.42), (0.3, 0.62, 1.26), (-0.3, 0.62, 1.26)]
    for i in range(4):
        j = (i + 1) % 4
        q = [np.array(p) for p in (lo[i], lo[j], hi[j], hi[i])]
        m.quad(q, "paint"); m.quad([q[1], q[0], q[3], q[2]], "paint", WHITE * 0.8)
        m.rod(hi[i], hi[j], 0.009, "paint", WHITE, 8)
    m.quad([lo[3], lo[2], lo[1], lo[0]], "paint", WHITE * 0.7)
    m.shade((-0.2, 0.34, 0.55), (0.2, 0.55, 1.1))
    m.lathe([(0.27, 0.0), (0.24, 0.05), (0.15, 0.10), (0.05, 0.13), (0, 0.13)], 14, "soil", WHITE * 0.8, (0, 0.52, 0.80), 80, shade=False)
    for s in (-1, 1):
        m.rod((s * 0.26, 0.52, 0.0), (s * 0.075, 0.23, 1.32), 0.018, "wood", FRESH, 8, shade=True)
        m.rod((s * 0.262, 0.525, -0.02), (s * 0.24, 0.49, 0.12), 0.022, "black", BLACK, 10)
        m.bent([(s * 0.2, 0.42, 0.44), (s * 0.23, 0.02, 0.5), (s * 0.23, 0.02, 0.62), (s * 0.17, 0.33, 0.74)], 0.011, "steel", BLACK * 3, 8)
        m.box(s * 0.07, s * 0.082, 0.16, 0.24, 1.18, 1.34, "steel", STEEL * 0.5, b=0.002)
    with m.at(0, 0.18, 1.27, rz=90):
        m.lathe([(0, -0.03), (0.09, -0.03), (0.1, -0.04), (0.15, -0.042), (0.178, -0.025), (0.182, 0), (0.178, 0.025), (0.15, 0.042), (0.1, 0.04), (0.09, 0.03), (0, 0.03)],
                24, "rubber", WHITE * 0.85, crease=50)


def firewood(m, half=1.0):
    """A roofed rack of split logs, two metres wide."""
    for s in (-1, 1):
        for z in (0.03, 0.44):
            m.box(s * half, s * (half - 0.07), 0, 1.3 + (0.12 if z < 0.2 else 0), z, z + 0.07, "wood", DARK, b=0.005)
    for z in (0.06, 0.42):
        m.box(-half, half, 0.1, 0.17, z, z + 0.07, "wood", DARK, b=0.005)
    if m.lod < 2:
        y, row = 0.17, 0
        while y < 1.14:
            x = -half + 0.08 + (row % 2) * 0.05
            while x < half - 0.17:
                r = 0.05 + 0.025 * m.rng.random()
                k = 6 if m.lod == 0 else 5
                a0 = m.rng.random() * 360
                cut = m.rng.random() < 0.55
                pts = [(x + r + r * math.cos(math.radians(a0 + a)), y + r * 0.92 + r * 0.96 * math.sin(math.radians(a0 + a))) for a in
                       (np.linspace(0, 180, k) if cut else np.linspace(0, 360 * (k - 1) / k, k))]
                z0, z1 = 0.03 + 0.04 * m.rng.random(), 0.47 + 0.06 * m.rng.random()
                bark = lin("7a6350") * (0.7 + 0.5 * m.rng.random())
                m.prism(pts, z0, z1, 2, "wood", bark, crease=50, caps=False, shade=True)
                m.prism(pts, z1 - 0.004, z1 + 0.001, 2, "wood", lin("f2dcb4") * (0.75 + 0.35 * m.rng.random()), crease=20, shade=False)
                x += 2 * r + 0.004
            y += 0.108
            row += 1
    m.box(-half + 0.08, half - 0.08, 0.17, 1.16, 0.06, 0.4 if m.lod < 2 else 0.48, "wood", lin("3a2f27") if m.lod < 2 else lin("9a8266"), b=0)
    ang = math.degrees(math.atan2(0.28, 0.75))
    with m.at(0, 1.6, -0.05, rx=ang):
        m.box(-half - 0.1, half + 0.1, -0.04, -0.012, 0, 0.8, "wood", DARK, b=0.003, grain=0)
        for i in range(5 if m.lod < 2 else 1):
            q = 0.8 / (5 if m.lod < 2 else 1)
            with m.at(0, -0.01, i * q, rx=2 if m.lod < 2 else 0):
                m.box(-half - 0.11, half + 0.11, 0, 0.012, 0, q * 1.07, "shingle", WHITE, b=0.003, shade=False)


def bed(m, half=1.2, d=1.0, h=0.4):
    """The timber of a raised bed, 2.4 by 1: two boards high, posts in the corners, soil inside."""
    for k in range(2):
        y0, y1 = 0.005 + k * h / 2, (k + 1) * h / 2 - 0.004
        for z in (0.0, d - 0.045):
            m.box(-half, half, y0, y1, z, z + 0.045, "wood", GREYED, tone=0.14, grain=0)
        for x in (-half, half - 0.045):
            m.box(x, x + 0.045, y0, y1, 0.047, d - 0.047, "wood", GREYED, tone=0.14, grain=2)
    for x in (-half + 0.045, half - 0.115):
        for z in (0.045, d - 0.115):
            m.box(x, x + 0.07, 0, h + 0.05, z, z + 0.07, "wood", DARK, tone=0.1, grain=1)
    nails(m, [(s * (half - 0.08), y, d) for s in (-1, 1) for y in (0.07, 0.14, 0.27, 0.34)], "z", 0.008)
    # Soil, heaped a little and lumpy.
    n, q = (14, 6) if m.lod == 0 else (6, 3) if m.lod == 1 else (1, 1)
    xs, zs = np.linspace(-half + 0.04, half - 0.04, n + 1), np.linspace(0.04, d - 0.04, q + 1)
    g = np.zeros((n + 1, q + 1))
    for i in range(n + 1):
        for j in range(q + 1):
            e = min(i, n - i, 1) * min(j, q - j, 1)
            g[i, j] = h - 0.07 + e * (0.03 + 0.05 * m.rng.random())
    P, N, U = [], [], []
    gx, gz = np.gradient(g, axis=0) / (xs[1] - xs[0]) if n > 1 else g * 0, np.gradient(g, axis=1) / (zs[1] - zs[0]) if q > 1 else g * 0
    for i in range(n):
        for j in range(q):
            v = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            for t in ((0, 1, 2), (0, 2, 3)):
                P.append([(xs[v[k][0]], g[v[k]], zs[v[k][1]]) for k in t])
                w = [np.array([-gx[v[k]], 1, -gz[v[k]]]) for k in t]
                N.append([a / np.linalg.norm(a) for a in w]); U.append([(xs[v[k][0]], zs[v[k][1]]) for k in t])
    m.add("soil", P, N, U, WHITE)


def planter(m, half=1.2, d=0.9, h=0.7):
    """A cast concrete street planter, 2.4 by 0.9: a shadow gap at its foot, a thick rim, soil a little below it."""
    m.box(-half + 0.05, half - 0.05, 0, 0.06, 0.05, d - 0.05, "concrete", WHITE * 0.5, b=0)
    m.box(-half + 0.012, half - 0.012, 0.05, h - 0.10, 0.012, d - 0.012, "concrete", WHITE, b=0.014)
    for z0, z1 in ((0, 0.085), (d - 0.085, d)):
        m.box(-half, half, h - 0.11, h, z0, z1, "concrete", WHITE * 1.03, b=0.014)
    for x0, x1 in ((-half, -half + 0.085), (half - 0.085, half)):
        m.box(x0, x1, h - 0.11, h, 0.07, d - 0.07, "concrete", WHITE * 1.03, b=0.014)
    m.box(-half + 0.08, half - 0.08, h - 0.12, h - 0.03, 0.08, d - 0.08, "soil", WHITE, b=0)
    if m.lod < 2:                                                     # rows of weep holes and lifting eyes
        for x in (-half * 0.55, half * 0.55):
            with m.at(x, 0.14, d - 0.012, rx=90):
                m.cyl(0.016, 0, 0.003, "black", BLACK * 0.6, seg=10, b=0, shade=False)


def wheel(m, x, y, z, R, w, out):
    """A road wheel on the side `out` (+1 or -1) of something: a tyre, a steel rim with holes, nuts."""
    with m.at(x, y, z, rz=-90 * out):
        k = R / 0.5
        m.lathe([(0.30 * k, -w), (0.46 * k, -w), (0.5 * k, -w + 0.04), (0.5 * k, -0.04), (0.46 * k, 0), (0.33 * k, 0.005), (0.30 * k, -0.01)], 32, "rubber", WHITE * 0.85, crease=50)
        m.lathe([(0.30 * k, -0.01), (0.29 * k, 0.006), (0.27 * k, -0.02), (0.22 * k, -0.05), (0.12 * k, -0.035), (0.11 * k, 0.01), (0.09 * k, 0.03), (0, 0.032)], 28,
                "coat", lin("c9c9c4"), crease=30, shade=False)
        if m.lod == 0:
            for i in range(8):
                with m.at(ry=45 * i):
                    m.cyl(0.011, -0.045, -0.02, "steel", STEEL * 0.8, (0, 0, 0.16 * k), 6, b=0, shade=False)


def food_truck(m, s=1):
    """A food truck, 6.4 m by 2.1 by 3, rear at z 0: a step van with its hatch open on side `s`, a steel counter, a
    striped awning on two poles, a menu, fans and a flue on its roof."""
    L, w = 6.4, 1.05

    def body(z0, z1, y1, r=0.09):
        q = 5 if m.lod == 0 else 2
        a = [(-w, 0.55), (w, 0.55)] + [(w - r + r * math.cos(t), y1 - r + r * math.sin(t)) for t in np.linspace(0, math.pi / 2, q)] + \
            [(-w + r + r * math.cos(t), y1 - r + r * math.sin(t)) for t in np.linspace(math.pi / 2, math.pi, q)]
        m.prism(a, z0, z1, 2, "paint", crease=40)

    body(0.06, 4.72, 3.0)
    # The cab: a snub nose and a raked screen.
    cab = [(0.55, 4.7), (0.55, 6.26), (0.95, 6.33), (1.32, 6.28), (1.42, 6.18), (2.42, 5.78), (2.62, 5.6), (2.68, 4.7)]
    m.prism(cab, -w + 0.02, w - 0.02, 0, "paint", crease=24)
    m.box(-0.8, 0.8, 0.28, 0.56, 0.3, L - 0.35, "black", BLACK * 0.7, b=0)

    def onscreen(x, t, d):                                           # a point on the raked screen, t from its foot to its top
        y, z = 1.42 + t * 1.0, 6.18 - t * 0.40
        return (x, y + d * 0.37, z + d * 0.93)
    m.quad([onscreen(-0.92, 0.06, 0.006), onscreen(0.92, 0.06, 0.006), onscreen(0.86, 0.94, 0.006), onscreen(-0.86, 0.94, 0.006)], "pane", BLACK * 0.6)
    for x in (-0.55, 0.25):
        m.rod(onscreen(x, 0.06, 0.02), onscreen(x + 0.45, 0.42, 0.02), 0.008, "black", BLACK * 0.5, 6)
    # Grille, lamps, bumper, indicators, plate.
    m.box(-0.52, 0.52, 0.80, 1.16, 6.29, 6.335, "black", BLACK * 0.6, b=0.004)
    for i in range(6 if m.lod < 2 else 0):
        m.box(-0.5, 0.5, 0.83 + i * 0.055, 0.85 + i * 0.055, 6.33, 6.345, "steel", STEEL, b=0.002, shade=False)
    for x in (-0.76, 0.76):
        with m.at(x, 1.0, 6.305, rx=88):
            m.cyl(0.118, 0, 0.03, "steel", STEEL, seg=24, shade=False)
            m.cyl(0.098, 0.03, 0.038, "glass", lin("d9dee0"), seg=24, shade=False)
        m.box(x - 0.1, x + 0.1, 0.77, 0.83, 6.30, 6.335, "glass", lin("d8741c"), b=0.004, shade=False)
    m.box(-w - 0.02, w + 0.02, 0.45, 0.68, 6.24, 6.40, "steel", STEEL * 0.75, b=0.02)
    m.box(-w - 0.02, w + 0.02, 0.45, 0.62, 0.0, 0.12, "steel", STEEL * 0.6, b=0.012)
    m.box(-0.2, 0.2, 0.7, 0.82, 0.05, 0.058, "coat", lin("e6e6e0"), b=0.001, shade=False)
    for x in (-0.9, 0.9):
        m.box(x - 0.07, x + 0.07, 0.95, 1.28, 0.045, 0.062, "glass", lin("8c1410"), b=0.004, shade=False)
    # Back: a door in two leaves, handles, a ladder, gas bottles on a shelf.
    m.box(-0.62, 0.62, 0.72, 2.6, 0.04, 0.058, "paint", WHITE * 0.96, b=0.008)
    m.box(-0.006, 0.006, 0.72, 2.6, 0.036, 0.045, "black", BLACK, b=0, shade=False)
    for x in (-0.5, 0.5):
        m.box(x - 0.09 * np.sign(x) - 0.12, x - 0.09 * np.sign(x) + 0.12, 1.75, 2.35, 0.034, 0.042, "glass", BLACK * 0.6, b=0, shade=False)
    m.rod((0.05, 1.3, 0.02), (0.05, 1.6, 0.02), 0.012, "steel", STEEL, 8)
    # Cab doors, their windows, mirrors, steps.
    for q in (-1, 1):
        x = q * (w - 0.02)
        for a, b, c, d in ((4.86, 0.72, 4.866, 2.5), (5.72, 0.72, 5.726, 1.4)):
            m.box(x, x + q * 0.002, b, d, a, c + 0.004, "black", BLACK, b=0, shade=False)
        p = [(x + q * 0.004, 1.45, 4.94), (x + q * 0.004, 1.45, 5.95), (x + q * 0.004, 2.36, 5.64), (x + q * 0.004, 2.42, 4.94)]
        m.quad(p if q < 0 else [p[1], p[0], p[3], p[2]], "pane", BLACK * 0.6)
        m.box(x, x + q * 0.02, 1.28, 1.31, 4.95, 5.1, "steel", STEEL, b=0.003, shade=False)
        m.bent([(x, 2.2, 5.85), (x + q * 0.16, 2.2, 5.95), (x + q * 0.16, 1.75, 5.95), (x, 1.7, 5.92)], 0.011, "steel", BLACK * 2, 6)
        m.box(x + q * 0.07, x + q * 0.23, 1.78, 2.16, 5.945, 5.985, "black", BLACK, b=0.01)
        for z in (1.35, L - 1.15):
            with m.at(q * (w + 0.003), 0.5, z, rz=-90 * q):
                m.cyl(0.62, -0.02, 0.0, "black", BLACK * 0.35, seg=28, b=0, shade=False)
            wheel(m, q * (w + 0.075), 0.5, z, 0.5, 0.28, q)
        m.box(q * (w - 0.01), q * (w + 0.012), 0.72, 0.8, 1.98, 4.6, "steel", STEEL * 0.8, b=0.003, shade=False)
    # The serving side.
    x = s * w
    d = lambda a: x + s * a
    m.box(d(0.002), d(0.012), 1.25, 2.42, 1.05, 3.75, "black", BLACK * 0.5, b=0, shade=False)
    for a, b, c, e in ((1.2, 1.28, 1.0, 3.8), (2.38, 2.46, 1.0, 3.8)):
        m.box(d(-0.02), d(0.035), a, b, c, e, "steel", STEEL, b=0.004, shade=False)
    for z in (1.0, 3.74):
        m.box(d(-0.02), d(0.035), 1.2, 2.46, z, z + 0.06, "steel", STEEL, b=0.004, shade=False)
    # (Seen in the hatch: steel shelves, a hood, bottles, trays in a warm light.)
    m.box(d(0.012), d(0.016), 1.28, 2.38, 1.06, 3.74, "coat", lin("6e5a40"), b=0, shade=False)
    if m.lod < 2:
        for y in (1.62, 1.98):
            m.box(d(0.016), d(0.034), y, y + 0.02, 1.08, 3.72, "steel", STEEL * 0.7, b=0.002, shade=False)
        g = m.rng
        for y in (1.64, 2.0):
            z = 1.14
            while z < 3.6:
                h, k = 0.10 + 0.14 * g.random(), 0.05 + 0.10 * g.random()
                c = [lin(c) for c in ("b3261a", "e2b21f", "e9e6da", "3f6b3a", "8a8f92", "6b4a2e")][int(g.random() * 6)]
                m.box(d(0.016), d(0.030), y, y + h, z, z + k, "black", c * 0.75, b=0.004, shade=False)
                z += k + 0.02 + 0.05 * g.random()
    m.box(d(0.0), d(0.42), 1.19, 1.225, 1.0, 3.8, "steel", STEEL, b=0.006)
    for z in (1.2, 2.4, 3.6):
        m.rod((d(0.0), 0.95, z), (d(0.36), 1.19, z), 0.012, "steel", STEEL * 0.8, 8)
    for z, c in ((1.3, "b3261a"), (1.38, "e2b21f"), (3.4, "e9e6da")):
        m.lathe([(0.028, 1.225), (0.03, 1.235), (0.03, 1.36), (0.02, 1.385), (0.007, 1.42), (0, 1.425)], 10, "black", lin(c), (d(0.3), 0, z), 40)
    m.box(d(0.15), d(0.30), 1.225, 1.33, 3.05, 3.18, "steel", STEEL * 0.8, b=0.004)
    # The awning: striped cloth on a frame, sagging a little, a scalloped edge; two poles.
    n = 10
    z0, z1 = 0.7, 4.1
    for i in range(n):
        a, b = z0 + (z1 - z0) * i / n, z0 + (z1 - z0) * (i + 1) / n
        mat, c = ("canvas_plain", lin("f2efe4")) if i % 2 else ("canvas_plain", lin("c4392b"))
        rows = [(0.0, 2.66), (0.35, 2.585), (0.7, 2.545), (1.0, 2.53), (1.005, 2.40)]
        for (u0, y0), (u1, y1) in zip(rows[:-1], rows[1:]):
            p = [(d(u1), y1, a), (d(u1), y1, b), (d(u0), y0, b), (d(u0), y0, a)]
            uv = [(q[2], q[0] + q[1]) for q in p]
            m.quad(p, mat, c * (1 if s < 0 else 0.62), uv)
            m.quad([p[1], p[0], p[3], p[2]], mat, c * (0.62 if s < 0 else 1), [uv[1], uv[0], uv[3], uv[2]])
    m.shade((min(d(0), d(1.0)), 2.54, z0), (max(d(0), d(1.0)), 2.6, z1))
    for z in (z0 + 0.03, z1 - 0.03):
        m.rod((d(0.975), 0, z), (d(0.975), 2.53, z), 0.018, "steel", STEEL, 10, shade=True)
        m.rod((d(0), 2.63, z), (d(0.975), 2.515, z), 0.012, "steel", STEEL, 8)
        m.cyl(0.07, 0, 0.012, "steel", STEEL * 0.6, (d(0.975), 0, z), 12)
    m.rod((d(0.985), 2.52, z0), (d(0.985), 2.52, z1), 0.014, "steel", STEEL, 8)
    # A band to paint the name on, bulbs along it, the menu.
    m.box(d(0.0), d(0.02), 2.70, 2.92, 0.7, 4.1, "coat", lin("f0e9d6"), b=0.004, shade=False)
    m.box(d(0.02), d(0.022), 2.73, 2.735, 0.76, 4.04, "coat", lin("c4392b"), b=0, shade=False)
    m.box(d(0.02), d(0.022), 2.885, 2.89, 0.76, 4.04, "coat", lin("c4392b"), b=0, shade=False)
    m.box(d(0.0), d(0.02), 1.2, 2.2, 4.08, 4.6, "black", lin("1d2320"), b=0.006)
    for z in (4.07, 4.59):
        m.box(d(0.0), d(0.028), 1.18, 2.22, z, z + 0.025, "wood", FRESH, b=0.003)
    if m.lod < 2:
        g = m.rng
        for i in range(9):
            y = 2.08 - i * 0.095
            e = 4.14 + 0.12 + 0.12 * g.random()
            m.box(d(0.02), d(0.0212), y, y + 0.016, 4.14, e, "coat", lin("e9e6da") * (0.6 if i else 1), b=0, shade=False)
            m.box(d(0.02), d(0.0212), y, y + 0.016, 4.48, 4.54, "coat", lin("e9c46a") * 0.8, b=0, shade=False)
    # The roof: a fan in a housing, an air conditioner, the flue with its cap.
    m.box(-0.42, 0.42, 3.0, 3.22, 1.35, 2.15, "steel", STEEL * 0.9, b=0.02)
    m.cyl(0.30, 3.22, 3.31, "steel", STEEL * 0.8, (0, 0, 1.75), 24)
    m.box(-0.5, 0.5, 3.0, 3.17, 0.32, 0.9, "coat", lin("dddcd4"), b=0.02)
    m.cyl(0.085, 3.0, 3.52, "steel", STEEL * 0.6, (0.0, 0, 3.14), 16)
    m.lathe([(0.0, 3.55), (0.15, 3.55), (0.155, 3.57), (0.02, 3.68), (0, 3.68)], 18, "steel", STEEL * 0.55, (0, 0, 3.14), 40)
    for z in (0.45, 4.55):
        m.rod((-w + 0.05, 3.02, z), (w - 0.05, 3.02, z), 0.012, "steel", STEEL, 6)


def food_cart(m):
    """A street vendor's cart: steel counter, painted body, spoked wheels, a grill and trays, a canvas umbrella."""
    m.box(-0.78, 0.78, 0.34, 0.93, 0.18, 0.92, "paint", WHITE, b=0.012)
    for s in (-1, 1):
        for x0, x1 in ((-0.74, -0.03), (0.03, 0.74)):
            z = 0.55 + s * 0.37
            m.box(x0, x1, 0.40, 0.87, z, z + s * 0.012, "paint", WHITE * 0.94, b=0.01)
            m.box(x0 + 0.3, x0 + 0.41, 0.80, 0.82, z + s * 0.012, z + s * 0.03, "steel", STEEL, b=0.003)
    m.box(-0.84, 0.84, 0.93, 0.97, 0.13, 0.98, "steel", STEEL, b=0.008)
    m.box(-0.8, 0.8, 0.28, 0.34, 0.2, 0.9, "steel", STEEL * 0.35, b=0.004)
    for x in (-0.86, 0.86):
        with m.at(x, 0.32, 0.55, rz=90):
            m.lathe([(0.27, -0.02), (0.31, -0.022), (0.318, 0), (0.31, 0.022), (0.27, 0.02), (0.27, -0.02)], 32, "rubber", WHITE * 0.8, crease=50, shade=False)
            m.lathe([(0.25, -0.012), (0.272, -0.012), (0.272, 0.012), (0.25, 0.012), (0.25, -0.012)], 32, "steel", STEEL * 0.8, crease=30, shade=False)
            m.cyl(0.04, -0.035, 0.035, "steel", STEEL * 0.8, seg=12)
            if m.lod < 2:
                for i in range(10):
                    a = math.radians(36 * i)
                    m.rod((0.03 * math.cos(a), 0, 0.03 * math.sin(a)), (0.255 * math.cos(a), 0, 0.255 * math.sin(a)), 0.005, "steel", STEEL * 0.8, 6)
    m.bent([(-0.8, 0.72, 0.25), (-1.05, 0.80, 0.25), (-1.05, 0.80, 0.85), (-0.8, 0.72, 0.85)], 0.014, "steel", STEEL, 10)
    for s in (-1, 1):
        m.rod((0.6, 0.3, 0.55 + s * 0.3), (0.6, 0.0, 0.55 + s * 0.3), 0.018, "steel", STEEL * 0.5, 8)
    # On top: a griddle, two lidded pans, bottles, a glass front.
    m.box(-0.74, -0.22, 0.97, 1.05, 0.28, 0.82, "steel", STEEL * 0.4, b=0.006)
    for i, x in enumerate((0.0, 0.3)):
        m.box(x - 0.13, x + 0.13, 0.97, 1.02, 0.3, 0.78, "steel", STEEL * 0.9, b=0.01)
        m.prism([(1.02, 0.31), (1.02, 0.77), (1.06, 0.68), (1.06, 0.40)], x - 0.12, x + 0.12, 0, "steel", STEEL, crease=20)
        m.box(x - 0.03, x + 0.03, 1.06, 1.08, 0.52, 0.56, "black", BLACK, b=0.004)
    for i, c in enumerate(("b3261a", "e2b21f", "e9e6da")):
        m.lathe([(0.028, 0.97), (0.03, 0.98), (0.03, 1.1), (0.022, 1.125), (0.008, 1.16), (0, 1.165)], 12, "black", lin(c), (0.56 + 0.075 * i, 0, 0.72), 40)
    m.box(-0.74, 0.46, 1.05, 1.32, 0.945, 0.95, "black", lin("5c6a6c"), b=0, shade=False) if False else None
    # The umbrella: eight sagging gores with a hanging edge, ribs and a pole.
    m.rod((0.0, 0.97, 0.45), (0.0, 2.52, 0.45), 0.02, "steel", STEEL, 12, shade=True)
    R, y0, y1 = 1.18, 2.08, 2.55
    n, q = 8, (5 if m.lod == 0 else 3 if m.lod == 1 else 1)
    for i in range(n):
        a0, a1 = 2 * math.pi * (i + 0.5) / n, 2 * math.pi * (i + 1.5) / n
        rows = []
        for j in range(q + 1):
            t = j / q
            y = y1 - (y1 - y0) * (t ** 1.25)
            r = R * t
            mid = 0.965 if j else 1
            rows.append([(r * math.sin(a0), y, 0.45 + r * math.cos(a0)), (r * mid * 0.985 * math.sin((a0 + a1) / 2) * math.cos((a1 - a0) / 2) / 1, y - 0.03 * t, 0.45 + r * mid * 0.985 * math.cos((a0 + a1) / 2) * math.cos((a1 - a0) / 2)),
                         (r * math.sin(a1), y, 0.45 + r * math.cos(a1))])
        rows.append([(x, y - 0.13, z) for x, y, z in rows[-1]])
        col = WHITE if i % 2 == 0 else None
        for j in range(len(rows) - 1):
            for k in range(2):
                p = [np.array(v) for v in (rows[j + 1][k], rows[j + 1][k + 1], rows[j][k + 1], rows[j][k])]
                uv = [(v[0], v[2] + v[1]) for v in p]
                mat, c = ("canvas", WHITE) if col is not None else ("canvas_plain", lin("f0ede2"))
                if j == 0:
                    p2 = [p[0], p[1], p[2]]
                    nn = np.cross(p2[1] - p2[0], p2[2] - p2[0])
                    nn /= np.linalg.norm(nn) + 1e-9
                    for s in (1, -1):
                        m.add(mat, [np.array(p2) + nn * 0.002 * s], [[nn * s] * 3], [uv[:3]], c * (1 if s > 0 else 0.7))
                else:
                    m.quad(p, mat, c, uv); m.quad([p[1], p[0], p[3], p[2]], mat, c * 0.7, [uv[1], uv[0], uv[3], uv[2]])
        if m.lod == 0:
            m.rod((0, y1 - 0.02, 0.45), (R * math.sin(a0), y0 - 0.012, 0.45 + R * math.cos(a0)), 0.005, "steel", STEEL * 0.7, 5)
    m.shade((-0.8, 2.2, -0.35), (0.8, 2.4, 1.25))
    m.cyl(0.03, 2.53, 2.6, "steel", STEEL, (0, 0, 0.45), 10)


MATS["canvas_plain"] = ("canvas_paint_d", "canvas_n", "canvas_arm", False, False)


def bag(m, x0, x1, y0, y1, z0, z1, col):
    """A filled sandbag lying along x: a slumped pillow, its ends drawn in, creased."""
    c, r = np.array([(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2]), np.array([(x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2])
    if m.lod == 2:
        m.box(x0 + 0.01, x1 - 0.01, y0, y1, z0 + 0.01, z1 - 0.01, "burlap", col, b=0)
        return
    na, nb = (18, 9) if m.lod == 0 else (10, 5)
    ph = m.rng.random(6) * 6.28
    P = np.zeros((na + 1, nb + 1, 3))
    U = np.zeros((na + 1, nb + 1, 2))

    def sg(v, e):
        return np.sign(v) * np.abs(v) ** e
    for i in range(na + 1):
        a = 2 * math.pi * i / na                                      # round the bag, about x
        for j in range(nb + 1):
            t = -math.pi / 2 + math.pi * j / nb                       # from end to end
            w = abs(math.cos(t)) ** 0.42
            q = np.array([sg(math.sin(t), 0.62), w * sg(math.sin(a), 0.55), w * sg(math.cos(a), 0.62)])
            lump = 1 + 0.035 * math.sin(3 * a + ph[0] + 2 * t) + 0.03 * math.sin(5 * t + ph[1]) * math.sin(2 * a + ph[2])
            q[1:] *= lump
            q[1] = max(q[1], -1.0)
            P[i, j] = c + q * r
            U[i, j] = ((P[i, j, 0]) * 3.0, a / (2 * math.pi) * 2.4)
    P[na] = P[0]
    du = np.roll(P[:-1], -1, 0) - np.roll(P[:-1], 1, 0)
    du = np.concatenate([du, du[:1]])
    dv = np.gradient(P, axis=1)
    N = np.cross(dv, du)
    N[:, 0], N[:, -1] = (-1, 0, 0), (1, 0, 0)
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-9)
    if np.sum(N[:, nb // 2] * (P[:, nb // 2] - c)) < 0:
        N[:, 1:-1] *= -1
    off = m.rng.random(2)
    tp, tn, tu = [], [], []
    for i in range(na):
        for j in range(nb):
            for t in (((i, j), (i + 1, j), (i + 1, j + 1)), ((i, j), (i + 1, j + 1), (i, j + 1))):
                tp.append([P[k] for k in t]); tn.append([N[k] for k in t]); tu.append([U[k] + off for k in t])
    m.add("burlap", tp, tn, tu, col)
    m.shade(c - r * (0.8, 0.85, 0.8), c + r * (0.8, 0.85, 0.8))
    if m.lod == 0:                                                    # the tied ear at one end
        e = c + r * (1.0, 0.1, 0)
        m.box(e[0] - 0.012, e[0] + 0.03, e[1] - 0.012, e[1] + 0.02, -0.035 + e[2], 0.035 + e[2], "burlap", col * 0.9, b=0.006, shade=False)


BAG = [lin("f3ead8"), lin("e4d8bf"), lin("d3cdb6"), lin("c9b99a"), lin("bcbfa4")]


def bags(m, n):
    """One course of a sandbag wall, `n` bags of 0.55 m along x and two deep: 0.6 m through, 0.18 high; its middle at 0."""
    L = 0.55 * n
    for i in range(n):
        for k, z in enumerate((-0.155, 0.155)):
            x = -L / 2 + 0.275 + i * 0.55 + (m.rng.random() - 0.5) * 0.02
            c = BAG[int(m.rng.random() * 5)] * (0.85 + 0.25 * m.rng.random())
            j = (m.rng.random() - 0.5) * 0.025
            bag(m, x - 0.285, x + 0.285, -0.012, 0.192, z - 0.16 + j, z + 0.16 + j, c)


def sandbag(m):
    """One bag, 0.55 along z by 0.3 by 0.18."""
    with m.at(ry=90):
        bag(m, -0.28, 0.28, -0.01, 0.19, -0.15, 0.15, BAG[1])


def cartons(m):
    """A pallet's load of taped cartons, 1.1 by 0.9 by 1, in three layers, not quite square."""
    tape = lin("a5793f")
    if m.lod == 2:
        return m.box(-0.55, 0.55, 0, 1.0, -0.45, 0.45, "card", WHITE, b=0)
    m.box(-0.5, 0.5, 0.01, 0.98, -0.4, 0.4, "card", WHITE * 0.25, b=0, shade=False)
    for k in range(3):
        y = k / 3
        cells = [(-0.55, -0.005, -0.45, -0.005), (0.005, 0.55, -0.45, -0.005), (-0.55, -0.005, 0.005, 0.45), (0.005, 0.55, 0.005, 0.45)] if k % 2 == 0 else \
            [(-0.55, -0.19, -0.45, -0.005), (-0.18, 0.18, -0.45, -0.005), (0.19, 0.55, -0.45, -0.005), (-0.55, -0.19, 0.005, 0.45), (-0.18, 0.18, 0.005, 0.45), (0.19, 0.55, 0.005, 0.45)]
        for (x0, x1, z0, z1) in cells:
            j = (m.rng.random(2) - 0.5) * 0.02
            c = WHITE * (0.86 + 0.2 * m.rng.random())
            with m.at((x0 + x1) / 2 + j[0] * 0.5, y, (z0 + z1) / 2 + j[1] * 0.5, ry=(m.rng.random() - 0.5) * 2.0):
                a, b, h = (x1 - x0) / 2 - 0.006, (z1 - z0) / 2 - 0.006, 1 / 3 - 0.003
                m.box(-a, a, 0, h, -b, b, "card", c, b=0.004)
                m.box(-a - 0.0006, a + 0.0006, h, h + 0.0012, -0.026, 0.026, "plastic_tape", tape, b=0, shade=False)
                m.box(-0.0012, 0.0012, h, h + 0.0014, -b, b, "card", c * 0.4, b=0, shade=False)
                for s in (-1, 1):
                    m.box(s * a, s * (a + 0.001), h - 0.07, h, -0.026, 0.026, "plastic_tape", tape, b=0, shade=False)
                    g = m.rng.random()
                    f = "z" if s > 0 else "-z"
                    m.mark(0 if g < 0.5 else 3, 0, s * a * 0.4, h * 0.45, s * (b + 0.003), 0.11 if g < 0.5 else 0.2, 0.11 if g < 0.5 else 0.12, face=f, col=lin("2b2018"))
                m.box(a - 0.17, a - 0.05, h * 0.55, h * 0.82, b, b + 0.001, "coat", lin("f2f1ec"), b=0, shade=False)
                m.box(a - 0.16, a - 0.09, h * 0.60, h * 0.66, b + 0.001, b + 0.0015, "black", BLACK * 1.5, b=0, shade=False)


MATS["plastic_tape"] = ("plastic_paint_d", None, "gloss_arm", False, False)


def pallet(m):
    """A wooden pallet, 1.2 by 1.0 by 0.14, its middle at 0."""
    for z in (-0.455, 0, 0.455):
        for x in (-0.53, 0, 0.53):
            m.box(x - 0.065, x + 0.065, 0.018, 0.1, z - 0.045, z + 0.045, "wood", DARK, b=0.004, tone=0.1)
        m.box(-0.6, 0.6, 0, 0.018, z - 0.045, z + 0.045, "wood", GREYED, b=0.003, tone=0.12)
        m.box(-0.6, 0.6, 0.1, 0.118, z - 0.045, z + 0.045, "wood", GREYED, b=0.003, tone=0.12)
    for i in range(7):
        x = -0.6 + i * (1.2 - 0.12) / 6
        m.box(x, x + 0.12, 0.118, 0.14, -0.5, 0.5, "wood", GREYED, b=0.003, tone=0.18)


def flamingo(m):
    """A plastic lawn flamingo on two wire legs, 0.95 m, looking along +z."""
    pink = lin("f06a92")
    for x in (-0.03, 0.03):
        m.rod((x, 0, 0.0), (x, 0.52, 0.0), 0.0045, "steel", STEEL * 0.4, 6)
    # Body, neck and head: rings along a curve.
    pts = [(0.52, -0.30, 0.012, 0.012), (0.56, -0.22, 0.045, 0.04), (0.595, -0.10, 0.085, 0.078), (0.60, 0.02, 0.09, 0.088), (0.61, 0.12, 0.062, 0.07),
           (0.65, 0.185, 0.035, 0.04), (0.72, 0.205, 0.024, 0.026), (0.80, 0.185, 0.02, 0.021), (0.87, 0.165, 0.019, 0.02), (0.925, 0.185, 0.021, 0.023), (0.95, 0.225, 0.028, 0.029), (0.935, 0.265, 0.022, 0.021)]
    ring(m, pts, "black", pink, 14)
    ring(m, [(0.935, 0.262, 0.021, 0.02), (0.92, 0.295, 0.015, 0.014), (0.895, 0.315, 0.010, 0.009), (0.865, 0.318, 0.004, 0.004)], "black", lin("e8dccb") * 0.9, 10)
    ring(m, [(0.90, 0.312, 0.011, 0.0105), (0.862, 0.3195, 0.004, 0.004)], "black", BLACK, 8)
    for s in (-1, 1):
        m.lathe([(0, -0.012), (0.05, -0.01), (0.075, 0), (0.05, 0.01), (0, 0.012)], 12, "black", pink * 0.82, (s * 0.078, 0.60, -0.04), 60, shade=False) if False else None
        m.box(s * 0.0255, s * 0.0285, 0.945, 0.953, 0.226, 0.234, "black", BLACK, b=0, shade=False)


def ring(m, pts, mat, col, seg):
    """A round body through (y, z, half width, half height) stations."""
    seg = max(5, int(seg / (1, 1.7, 2.6)[m.lod]))
    C = np.array([(0, p[0], p[1]) for p in pts], float)
    T = np.gradient(C, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    R = np.zeros((len(pts), seg + 1, 3))
    for i, p in enumerate(pts):
        up = np.cross(T[i], [1, 0, 0])
        for k in range(seg + 1):
            a = 2 * math.pi * k / seg
            R[i, k] = C[i] + np.array([1, 0, 0]) * math.cos(a) * p[2] + up * math.sin(a) * p[3]
    N = R - C[:, None]
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-9)
    N[0] = N[0] * 0.3 - T[0]; N[-1] = N[-1] * 0.3 + T[-1]
    N /= np.linalg.norm(N, axis=2, keepdims=True)
    P, Q, U = [], [], []
    for i in range(len(pts) - 1):
        for k in range(seg):
            v = [(i, k), (i, k + 1), (i + 1, k + 1), (i + 1, k)]
            for t in ((0, 1, 2), (0, 2, 3)):
                P.append([R[v[j]] for j in t]); Q.append([N[v[j]] for j in t]); U.append([(R[v[j]][2], R[v[j]][1]) for j in t])
    m.add(mat, P, Q, U, col)


def picket(m, half=1.5):
    """Three metres of white picket fence."""
    white = lin("f1efe8")
    for s in (-1, 1):
        m.box(s * half, s * (half - 0.09), 0, 1.14, 0.0, 0.09, "trim", white, b=0.006)
        m.prism([(1.14, -0.012), (1.14, 0.102), (1.17, 0.102), (1.21, 0.045), (1.17, -0.012)], min(s * (half + 0.012), s * (half - 0.102)), max(s * (half + 0.012), s * (half - 0.102)), 0, "trim", white)
    for y in (0.20, 0.80):
        m.box(-half + 0.09, half - 0.09, y, y + 0.08, 0.02, 0.055, "trim", white * 0.95, b=0.004)
    n = 20
    for i in range(n):
        x = -half + 0.09 + (i + 0.5) * (2 * half - 0.18) / n
        dy = (m.rng.random() - 0.5) * 0.01
        c = white * (0.93 + 0.09 * m.rng.random())
        if m.lod == 2:
            m.box(x - 0.036, x + 0.036, 0.05, 0.99, 0.055, 0.073, "trim", c, b=0)
        else:
            m.prism([(x - 0.037, 0.05 + dy), (x + 0.037, 0.05 + dy), (x + 0.037, 0.94 + dy), (x, 1.02 + dy), (x - 0.037, 0.94 + dy)], 0.055, 0.074, 2, "trim", c, crease=10, wear=0.1)


def birdbath(m):
    """A cast stone bird bath, its middle at z 0.3."""
    c = lin("e9e0cc")
    m.lathe([(0, 0), (0.19, 0), (0.195, 0.03), (0.17, 0.05), (0.165, 0.08), (0.10, 0.11), (0.075, 0.16), (0.095, 0.24), (0.092, 0.32), (0.062, 0.42), (0.058, 0.50), (0.085, 0.545),
             (0.09, 0.565), (0.16, 0.60), (0.26, 0.66), (0.30, 0.715), (0.305, 0.735), (0.292, 0.742), (0.275, 0.735), (0.22, 0.69), (0.10, 0.66), (0, 0.655)], 36, "concrete", c, (0, 0, 0.3), 32)
    m.cyl(0.262, 0.70, 0.717, "glass", lin("4d5d55"), (0, 0, 0.3), 32, b=0, shade=False)


def hoop(m):
    """A driveway basketball hoop: a water-filled base, a post, a braced backboard, a ring and its net."""
    m.prism([(0.02, 0.0), (0.02, 0.62), (0.16, 0.62), (0.36, 0.42), (0.42, 0.30), (0.42, 0.08), (0.2, 0.0)], -0.36, 0.36, 0, "black", BLACK * 1.3, crease=40)
    for x in (-0.28, 0.28):
        with m.at(x, 0.075, 0.66, rz=90):
            m.cyl(0.075, -0.03, 0.03, "black", BLACK, seg=16)
    m.cyl(0.045, 0.3, 3.25, "steel", BLACK * 2.6, (0, 0, 0.26), 14)
    m.rod((0, 3.2, 0.26), (0, 3.62, 0.92), 0.028, "steel", BLACK * 2.6, 10, shade=True)
    m.rod((0, 2.75, 0.26), (0, 3.12, 0.92), 0.028, "steel", BLACK * 2.6, 10, shade=True)
    m.box(-0.9, 0.9, 2.9, 3.95, 0.945, 0.97, "black", lin("eceeee"), b=0.004)
    e = lin("22262b")
    for y in (2.9, 3.92):
        m.box(-0.915, 0.915, y - 0.015, y + 0.035, 0.935, 0.98, "steel", e * 6, b=0.005)
    for x in (-0.9, 0.9):
        m.box(x - 0.02, x + 0.02, 2.9, 3.95, 0.935, 0.98, "steel", e * 6, b=0.005)
    o = lin("d9481c")
    for x0, x1, y0, y1 in ((-0.3, 0.3, 3.45, 3.495), (-0.3, 0.3, 3.05, 3.095), (-0.3, -0.255, 3.05, 3.495), (0.255, 0.3, 3.05, 3.495)):
        m.box(x0, x1, y0, y1, 0.97, 0.972, "black", o, b=0, shade=False)
    m.box(-0.09, 0.09, 2.97, 3.10, 0.97, 0.995, "black", o, b=0.004)
    n = 24 if m.lod == 0 else 12
    c = [(0.228 * math.sin(2 * math.pi * i / n), 3.05, 1.225 + 0.228 * math.cos(2 * math.pi * i / n)) for i in range(n + 1)]
    m.bent(c, 0.009, "black", o, 6 if m.lod == 0 else 4)
    if m.lod < 2:                                                     # the net: crossed cords, drawing in
        k = 12
        lv = [(3.045, 0.225), (2.93, 0.185), (2.81, 0.145), (2.70, 0.125), (2.60, 0.135)]
        for i in range(k):
            for d in (-1, 1):
                pts = [(r * math.sin(2 * math.pi * (i + d * j * 0.5) / k), y, 1.225 + r * math.cos(2 * math.pi * (i + d * j * 0.5) / k)) for j, (y, r) in enumerate(lv)]
                m.bent(pts, 0.0042, "black", lin("e6e3da"), 4)


def lounger(m):
    """A slatted pool lounger with a cushion, its back raised, head at z 0; 0.66 by 1.95."""
    f = lin("e9e4da")
    for x in (-0.3, 0.3):
        m.box(x - 0.02, x + 0.02, 0.24, 0.29, 0.03, 1.93, "trim", f, b=0.006)
        for z in (0.16, 1.78):
            m.box(x - 0.02, x + 0.02, 0, 0.25, z - 0.025, z + 0.025, "trim", f, b=0.006)
    for i in range(12 if m.lod < 2 else 1):
        z = 0.72 + i * 0.1 if m.lod < 2 else 0.72
        m.box(-0.3, 0.3, 0.27, 0.288, z, z + (0.075 if m.lod < 2 else 1.2), "trim", f * 0.95, b=0.004, shade=False)
    m.shade((-0.3, 0.26, 0.7), (0.3, 0.29, 1.92))

    def pad(z0, z1, y, t=0.07):
        q = 0.028
        m.prism([(y, z0 + 0.004), (y, z1 - 0.004), (y + t * 0.5, z1), (y + t - 0.008, z1 - q), (y + t, z1 - q * 2.5), (y + t, z0 + q * 2.5), (y + t - 0.008, z0 + q), (y + t * 0.5, z0)], -0.29, 0.29, 0, "canvas", crease=50)
    pad(0.70, 1.30, 0.29); pad(1.305, 1.91, 0.29)
    with m.at(0, 0.29, 0.71, rx=36):
        for x in (-0.3, 0.3):
            m.box(x - 0.02, x + 0.02, -0.03, 0.01, -0.72, 0.0, "trim", f, b=0.006)
        m.box(-0.3, 0.3, -0.018, 0, -0.72, 0, "trim", f * 0.8, b=0.002)
        pad(-0.72, -0.005, 0.0)
        with m.at(0, 0.075, -0.6):
            m.prism([(0, -0.10), (0, 0.10), (0.05, 0.085), (0.06, 0.0), (0.05, -0.085)], -0.24, 0.24, 0, "canvas", WHITE * 0.92, crease=60)


def table_top(m):
    """A round plank top for a barrel table, 0.8 across, from y 0 to 0.05."""
    m.lathe([(0, 0), (0.385, 0), (0.4, 0.012), (0.4, 0.04), (0.392, 0.05)], 36, "wood", DARK, crease=40, wear=[0, .5, .8, 1, 1])
    n = 7
    for i in range(n):
        x0, x1 = -0.39 + 0.78 * i / n, -0.39 + 0.78 * (i + 1) / n
        e = 4
        pts = [(x, math.sqrt(max(0.0, 0.393 ** 2 - x * x))) for x in np.linspace(x0 + 0.0015, x1 - 0.0015, e)]
        P = [(x, 0.05, -z) for x, z in pts] + [(x, 0.05, z) for x, z in pts[::-1]]
        off = m.rng.random(2)
        t = [(0, k, k + 1) for k in range(1, len(P) - 1)]
        m.add("wood", [[P[k] for k in q] for q in t], [[(0, 1, 0)] * 3] * len(t), [[(P[k][2] + off[0], P[k][0] + off[1]) for k in q] for q in t], GREYED * (0.85 + 0.3 * m.rng.random()))


def heap(m, mat, scale=1.0, col=WHITE):
    """A builder's heap by a smaller one, over the two pyramids the game bumps into: 2.6 by 2.4 and 1.3 high; its middle at 0."""
    n = (30, 15, 7)[m.lod]
    xs, zs = np.linspace(-1.46, 1.46, n + 1), np.linspace(-1.36, 1.36, n + 1)
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    ph = m.rng.random(8) * 6.28

    def one(cx, cz, hx, hz, h):
        a, b = np.abs(X - cx) / hx, np.abs(Z - cz) / hz
        return h * (1.03 - ((a ** 3.4 + b ** 3.4) + 0.0006) ** (1 / 3.4))
    a, b = one(0, 0, 1.3, 1.2, 1.3), one(0.95, 0.65, 0.45, 0.45, 0.8)
    g = np.maximum(a, b) + 0.03 * np.exp(-((a - b) / 0.1) ** 2)
    g = np.minimum(g, 1.24 + 0.06 * (g - 1.24)) if g.max() > 1.24 else g
    g += 0.028 * np.sin(X * 5.1 + ph[0] + Z * 2) * np.sin(Z * 4.7 + ph[1]) + 0.016 * np.sin(X * 11 + ph[2]) * np.sin(Z * 12 + ph[3] + X * 3)
    g += (m.rng.random(g.shape) - 0.5) * (0.03 if mat != "sand" else 0.012) * (m.lod == 0)
    g[[0, -1]] -= 0.2; g[:, [0, -1]] -= 0.2
    gx, gz = np.gradient(g, xs, axis=0), np.gradient(g, zs, axis=1)
    N = np.stack([-gx, np.ones_like(g), -gz], -1)
    N /= np.linalg.norm(N, axis=-1, keepdims=True)
    V = np.stack([X, g, Z], -1)
    run = np.stack([X + g * np.sign(X) * 0.35, Z - g * np.sign(Z) * 0.35], -1) * scale
    tp, tn, tu = [], [], []
    for i in range(n):
        for j in range(n):
            for t in (((i, j), (i + 1, j), (i + 1, j + 1)), ((i, j), (i + 1, j + 1), (i, j + 1))):
                tp.append([V[k] for k in t]); tn.append([N[k] for k in t])
                q = np.abs(sum(N[k] for k in t)) / 3
                a = 1 if q[1] > 0.6 else 0 if q[0] > q[2] else 2      # (laid on from the side where it is steep)
                tu.append([run[k] if a == 1 else (V[k][2 - a] * scale, -V[k][1] * scale) for k in t])
    m.add(mat, tp, tn, tu, col)
    if m.lod == 0:                                                    # what has rolled down off it
        for k in range(16 if mat != "sand" else 9):
            t = m.rng.random() * 6.28
            r = 1.0 + 0.16 * m.rng.random()
            c, s_ = math.cos(t), math.sin(t)
            q = max(abs(c), abs(s_)) ** 0.8
            e = 0.018 + 0.03 * m.rng.random()
            with m.at(c / q * 1.28 * r, e * 0.5, s_ / q * 1.18 * r, ry=m.rng.random() * 90, rx=m.rng.random() * 40, rz=m.rng.random() * 40):
                m.box(-e, e, -e * 0.7, e * 0.7, -e * 0.8, e * 0.8, mat, col * (0.8 + 0.3 * m.rng.random()), b=e * 0.3, shade=False)


def bale(m):
    """A hay bale, 1.2 by 0.6 by 0.8, bound with three strings; its middle at 0."""
    w, h, d = 0.597, 0.598, 0.398
    if m.lod == 2:
        return m.box(-w, w, 0, h, -d, d, "hay", WHITE, b=0, grain=0)
    na, nb = ((16, 9) if m.lod == 0 else (6, 4))
    ph = m.rng.random(6) * 6.28
    strings = (-0.33, 0.0, 0.33)

    def face(f, nu, nv, nrm):
        a, b = np.linspace(-1, 1, nu + 1), np.linspace(-1, 1, nv + 1)
        V = np.array([[f(u, v) for v in b] for u in a])
        U = np.array([[(q[0], q[1] + q[2] if abs(nrm[0]) < 0.5 else q[2]) for q in r] for r in V])
        if abs(nrm[0]) > 0.5:
            U = V[..., [2, 1]]
        du, dv = np.gradient(V, axis=0), np.gradient(V, axis=1)
        N = np.cross(du, dv)
        N /= np.linalg.norm(N, axis=-1, keepdims=True)
        if (N * np.array(nrm)).sum() < 0:
            N = -N
        tp, tn, tu = [], [], []
        for i in range(nu):
            for j in range(nv):
                for t in (((i, j), (i + 1, j), (i + 1, j + 1)), ((i, j), (i + 1, j + 1), (i, j + 1))):
                    tp.append([V[k] for k in t]); tn.append([N[k] for k in t]); tu.append([U[k] * 1.6 for k in t])
        m.add("hay", tp, tn, tu, WHITE * (0.94 + 0.1 * m.rng.random()))

    def sink(x, u, v):
        """How far the skin lies inside: rounded edges, pinched under the strings, lumpy between."""
        p = max(0.0, 1 - min(abs(x - s) for s in strings) / 0.055)
        return 0.016 * p * p * (3 - 2 * p) + 0.026 * (abs(u) ** 9 + abs(v) ** 9) + 0.007 * (1 + math.sin(x * 9 + ph[0]) * math.sin(v * 3 + ph[1]))
    m.shade((-w + 0.03, 0.02, -d + 0.03), (w - 0.03, h - 0.03, d - 0.03))
    for s in (-1, 1):
        face(lambda u, v: np.array([u * w * 0.985, h / 2 + v * h / 2 * 0.985, s * (d - sink(u * w, u, v))]), na, nb, (0, 0, s))
        face(lambda u, v: np.array([s * (w - 0.02 * (abs(u) ** 9 + abs(v) ** 9) - 0.008 * (1 + math.sin(u * 5 + ph[2]) * math.sin(v * 4))), h / 2 + v * h / 2 * 0.985, u * d * 0.985]), nb, nb, (s, 0, 0))
    face(lambda u, v: np.array([u * w * 0.985, h - sink(u * w, u, v), v * d * 0.985]), na, nb, (0, 1, 0))
    cord = lin("c0602a")
    for x in strings:
        y1, z1 = h - 0.013, d - 0.013
        m.bent([(x, 0, z1), (x, y1 - 0.015, z1), (x, y1, z1 - 0.015), (x, y1, -z1 + 0.015), (x, y1 - 0.015, -z1), (x, 0, -z1)], 0.0045, "black", cord, 5)
    if m.lod == 0:                                                    # stalks that stick out
        for k in range(70):
            a, b = m.rng.random(2) * 2 - 1
            top = m.rng.random() < 0.5
            c = np.array([a * w * 0.95, h - 0.02, b * d * 0.95]) if top else np.array([a * w * 0.95, h * (0.5 + 0.48 * b), d - 0.02 if k % 2 else -d + 0.02])
            v = m.rng.normal(size=3) * (1, 0.35, 0.35)
            v += (0, 0.5, 0) if top else (0, 0, 0.5 if k % 2 else -0.5)
            v *= (0.05 + 0.05 * m.rng.random()) / np.linalg.norm(v)
            q = np.cross(v, [0.3, 1, 0.2]); q *= 0.0016 / np.linalg.norm(q)
            for f in (1, -1):
                nn = np.cross(v, q) * f; nn /= np.linalg.norm(nn)
                m.add("sand", [[c - q, c + q, c + v]], [[nn] * 3], [[(0, 0), (0.01, 0), (0, 0.1)]], lin("fff0c0") * 1.1)


def block(m):
    """A cast interlocking block, 1.2 by 0.6 by 0.6, with its lifting eye let into the top; its middle at 0."""
    pale = WHITE * (0.92 + 0.1 * m.rng.random())
    if m.lod:
        return m.box(-0.597, 0.597, 0, 0.6, -0.3, 0.3, "concrete", pale, b=0)
    m.box(-0.597, 0.597, 0.0, 0.6, -0.3, 0.3, "concrete", pale, b=0.022, wear=0.9)
    m.box(-0.10, 0.10, 0.598, 0.6012, -0.05, 0.05, "concrete", pale * 0.35, b=0, shade=False)
    m.bent([(-0.055, 0.59, 0), (-0.05, 0.604, 0), (0.05, 0.604, 0), (0.055, 0.59, 0)], 0.008, "coat", lin("6b3a22"), 6)
    for s in (-1, 1):                                                 # form seams and a chamfered groove
        m.box(-0.58, 0.58, 0.296, 0.302, s * 0.3, s * 0.3012, "concrete", pale * 0.6, b=0, shade=False)
        for x in (-0.3, 0.3):
            m.box(x - 0.012, x + 0.012, 0.44, 0.464, s * 0.3, s * 0.3014, "concrete", pale * 0.3, b=0, shade=False)


def twall(m, h=3.4):
    """One precast blast wall, 1.19 wide, 3.4 high on a foot 1.5 deep; x from the middle, z from its front."""
    c = WHITE * (0.95 + 0.08 * m.rng.random())
    w = 0.592
    m.prism([(0.0, 0.0), (0.0, 1.5), (0.30, 1.5), (0.45, 1.42), (0.45, 0.08), (0.30, 0.0)] if m.lod < 2 else [(0.0, 0.0), (0.0, 1.5), (0.45, 1.5), (0.45, 0.0)], -w, w, 0, "concrete", c)
    if m.lod < 2:
        m.prism([(0.45, 0.34), (0.45, 1.16), (0.72, 1.0), (0.72, 0.5)], -w, w, 0, "concrete", c)
    m.box(-w, w, 0.45, h, 0.5, 1.0, "concrete", c, b=0.03, wear=0.9, grain=1)
    if m.lod < 2:
        for x in (-0.3, 0.3):                                         # lifting eyes
            m.bent([(x - 0.06, h - 0.01, 0.75), (x - 0.05, h + 0.05, 0.75), (x + 0.05, h + 0.05, 0.75), (x + 0.06, h - 0.01, 0.75)], 0.011, "coat", lin("6b3a22"), 6)
        for s, z in ((1, 1.0), (-1, 0.5)):
            for y in (1.55, 2.6):
                m.box(-w + 0.03, w - 0.03, y, y + 0.006, z, z + s * 0.0012, "concrete", c * 0.62, b=0, shade=False)
                for x in (-0.36, 0.36):
                    m.box(x - 0.017, x + 0.017, y + 0.18, y + 0.214, z, z + s * 0.0014, "concrete", c * 0.25, b=0, shade=False)
        m.mark(0, 1, 0.0, 2.1, 1.003, 0.42, 0.40, col=lin("3a3a38"))
        for x in (-0.33, 0.33):                                       # fork pockets
            m.box(x - 0.11, x + 0.11, 0.04, 0.15, 1.5, 1.5012, "black", BLACK * 0.3, b=0, shade=False)
            m.box(x - 0.11, x + 0.11, 0.04, 0.15, -0.0012, 0.0, "black", BLACK * 0.3, b=0, shade=False)


def ringed(m):
    """A precast shaft ring standing with its slab on: 1.34 across, 1 high; its middle at 0."""
    c = WHITE * 0.98
    m.lathe([(0.60, 0.0), (0.60, 0.86), (0.655, 0.88), (0.67, 0.895), (0.67, 0.985), (0.655, 1.0), (0.31, 1.0), (0.30, 0.988), (0, 0.988)], 40, "concrete", c,
            crease=30, wear=[0.4, 0, 0, 0.8, 0.8, 0.8, 0.6, 0, 0])
    if m.lod < 2:
        m.lathe([(0.285, 0.99), (0.285, 1.004), (0.27, 1.01), (0.0, 1.01)], 28, "coat", lin("3a3532"), crease=30, wear=[0.5, 0.8, 0.8, 0], shade=False)
        for y in (0.29, 0.58):
            m.lathe([(0.6012, y), (0.6012, y + 0.007)], 40, "concrete", c * 0.6, shade=False)
        for a in (0, 90, 180, 270):
            with m.at(ry=a + 20):
                m.box(-0.03, 0.03, 0.42, 0.48, 0.595, 0.603, "black", BLACK * 0.35, b=0, shade=False)
        with m.at(ry=60):
            m.mark(0, 1, 0, 0.7, 0.606, 0.2, 0.16, col=lin("2b2b2b"))


def spool(m):
    """A drum of cable on its side: 1.5 across, 0.87 high; its middle at 0."""
    wd = lin("d8c6a6")
    for y0, y1 in ((0.0, 0.07), (0.80, 0.87)):
        if m.lod == 2:
            m.cyl(0.75, y0, y1, "wood", wd, seg=48, b=0)
            continue
        n = 9                                                         # planks across, sawn to a round
        for i in range(n):
            a, b = -0.75 + 1.5 * i / n, -0.75 + 1.5 * (i + 1) / n
            k = 6 if m.lod == 0 else 3
            zs = np.linspace(a + 0.003, b - 0.003, k + 1)
            half = np.sqrt(np.maximum(0.7501 ** 2 - zs ** 2, 0.0004))
            poly = [(x, z) for x, z in zip(half, zs)] + [(-x, z) for x, z in zip(half[::-1], zs[::-1])]
            t = 1 + 0.2 * (m.rng.random() - 0.5)
            m.prism(poly, y0, y1, 1, "wood", wd * t, crease=30, shade=False)
        m.shade((-0.6, y0, -0.45), (0.6, y1, 0.45)); m.shade((-0.45, y0, -0.68), (0.45, y1, 0.68))
    m.cyl(0.42, 0.05, 0.82, "wood", wd * 0.7, seg=24, b=0)
    k = (15, 8, 1)[m.lod]
    prof = []
    for i in range(k):
        y, r = 0.07 + 0.73 * i / k, 0.73 / k / 2
        prof += [(0.585, y)] + ([(0.585 + r * 0.8, y + r * 0.45), (0.585 + r, y + r), (0.585 + r * 0.8, y + r * 1.55)] if m.lod == 0 else [(0.585 + r, y + r)])
    m.lathe(prof + [(0.585, 0.80)], 40, "black", BLACK * 0.8, crease=75, shade=False)
    m.shade((-0.5, 0.07, -0.5), (0.5, 0.8, 0.5))
    if m.lod < 2:
        m.lathe([(0.105, 0.871), (0.105, 0.876), (0.05, 0.876), (0.045, 0.84), (0, 0.84)], 20, "steel", WHITE * 0.6, shade=False)
        for i in range(6):
            a = math.radians(60 * i + 15)
            m.cyl(0.017, 0.87, 0.883, "steel", WHITE * 0.7, (math.sin(a) * 0.36, 0, math.cos(a) * 0.36), 6, b=0.003, shade=False)
        with m.at(0, 0.8715, 0, rx=-90):
            m.mark(0, 1, 0.0, 0.52, 0.0, 0.3, 0.24, col=lin("3a1c10"))


def skip(m):
    """A builder's skip full of rubble, 3.6 by 1.8 and 1.2 high, ribbed, on skids; x from the middle, z from its back edge."""
    w, d, h = 1.8, 1.8, 1.2
    grey = lin("55504a")
    m.box(-w, w, 0.03, 0.16, 0.0, d, "paint", WHITE * 0.7, b=0.01)
    for z in (0.35, d - 0.45):
        m.box(-w - 0.01, w + 0.01, 0.0, 0.06, z, z + 0.1, "coat", grey, b=0.01)
    t = 0.05
    m.box(-w, w, 0.16, h - 0.04, 0.0, t, "paint", b=0.008); m.box(-w, w, 0.16, h - 0.04, d - t, d, "paint", b=0.008)
    m.box(-w, -w + t, 0.16, h - 0.04, t, d - t, "paint", b=0.008); m.box(w - t, w, 0.16, h - 0.04, t, d - t, "paint", b=0.008)
    for z in (0.0, d):                                                # the rolled rim
        m.box(-w - 0.03, w + 0.03, h - 0.07, h + 0.02, z - 0.03 if z == 0 else z - 0.09, z + 0.09 if z == 0 else z + 0.03, "paint", b=0.018)
    for x in (-w, w):
        m.box(x - 0.03 if x < 0 else x - 0.09, x + 0.09 if x < 0 else x + 0.03, h - 0.07, h + 0.02, 0.09, d - 0.09, "paint", b=0.018)
    if m.lod < 2:
        for i in range(7):                                            # ribs, front and back; two at each end
            x = -1.62 + 3.24 * i / 6
            m.box(x - 0.045, x + 0.045, 0.1, h - 0.07, d, d + 0.03, "paint", WHITE * 0.92, b=0.01)
            m.box(x - 0.045, x + 0.045, 0.1, h - 0.07, -0.03, 0.0, "paint", WHITE * 0.92, b=0.01)
        for s in (-1, 1):
            for z in (0.45, d - 0.45):
                m.box(s * w, s * (w + 0.03), 0.1, h - 0.07, z - 0.045, z + 0.045, "paint", WHITE * 0.92, b=0.01)
            for z in (0.16, d - 0.16):                                # lifting lugs
                with m.at(s * (w + 0.02), 0.78, z, rz=90):
                    m.cyl(0.045, -0.03, 0.03, "coat", grey, seg=14)
        m.mark(0, 1, 1.35, 0.62, d + 0.004, 0.36, 0.30, col=lin("f3f1ea"))
        m.mark(0, 1, -1.35, 0.62, -0.004, 0.36, 0.30, face="-z", col=lin("f3f1ea"))
    g = m.rng
    m.box(-w + t, w - t, 0.16, 0.92, t, d - t, "gravel", lin("d9cfc0"), b=0)
    if m.lod == 2:
        return m.box(-1.3, 1.2, 0.92, 1.18, 0.35, 1.45, "gravel", lin("d9cfc0"), b=0)
    for k in range(46 if m.lod == 0 else 16):                         # broken concrete, bricks, laths
        x, z = g.uniform(-1.62, 1.62), g.uniform(0.18, 1.62)
        y = 0.93 + 0.16 * (1 - abs(x) / 1.8) * (1 - abs(z - 0.9) / 0.9) + g.uniform(-0.03, 0.05)
        q = g.random()
        with m.at(x, y, z, rx=g.uniform(-32, 32), ry=g.uniform(0, 180), rz=g.uniform(-32, 32)):
            if q < 0.45:
                a, b, c = g.uniform(0.09, 0.26), g.uniform(0.04, 0.09), g.uniform(0.08, 0.2)
                m.box(-a, a, -b, b, -c, c, "concrete", WHITE * g.uniform(0.75, 1.0), b=0.012)
            elif q < 0.85:
                m.box(-0.1, 0.1, -0.033, 0.033, -0.05, 0.05, "coat", lin(("9a4a34", "a85a40", "82402f")[k % 3]), b=0.004)
            elif abs(x) < 1.2 and 0.55 < z < 1.25:
                m.box(-0.4, 0.4, -0.012, 0.012, -0.045, 0.045, "wood", WHITE * 0.8, b=0.003)


def toilet(m):
    """A portable toilet: 1.2 square, 2.38 high, its door to +z; x from the middle, z from its back."""
    ivory = lin("dcdad2")
    m.box(-0.6, 0.6, 0.0, 0.12, 0.0, 1.2, "black", BLACK * 2.2, b=0.015)
    for z in (0.12, 0.95):
        m.box(-0.62, 0.62, 0.0, 0.07, z, z + 0.12, "black", BLACK * 1.6, b=0.01)
    m.box(-0.57, 0.57, 0.12, 2.24, 0.03, 1.15, "plastic", b=0.03)
    if m.lod < 2:
        for s in (-1, 1):                                             # pressed panels and corner posts
            for z in (0.03, 1.09):
                m.box(s * 0.545, s * 0.6, 0.12, 2.26, z, z + 0.085, "plastic", WHITE * 0.9, b=0.018)
            for i in range(5):
                z = 0.2 + i * 0.19
                m.box(s * 0.57, s * 0.585, 0.25, 1.72, z, z + 0.09, "plastic", b=0.007)
            for i in range(6):                                        # vents high up
                m.box(s * 0.57, s * 0.574, 1.86 + i * 0.045, 1.88 + i * 0.045, 0.24, 0.96, "black", BLACK, b=0, shade=False)
        for i in range(5):
            x = -0.45 + i * 0.2
            m.box(x, x + 0.1, 0.25, 2.05, 0.012, 0.03, "plastic", b=0.007)
        m.box(-0.47, 0.47, 0.13, 2.2, 1.15, 1.165, "black", ivory * 0.85, b=0.004)          # the door in its frame
        m.box(-0.42, 0.42, 0.17, 2.14, 1.16, 1.19, "plastic", WHITE * 1.05, b=0.012)
        for y0, y1 in ((0.28, 1.0), (1.25, 1.72)):
            m.box(-0.32, 0.32, y0, y1, 1.19, 1.198, "plastic", WHITE * 1.02, b=0.006)
        for i in range(5):
            m.box(-0.27, 0.27, 1.88 + i * 0.04, 1.898 + i * 0.04, 1.19, 1.192, "black", BLACK, b=0, shade=False)
        for y in (0.4, 1.15, 1.9):
            m.cyl(0.014, y, y + 0.12, "steel", WHITE * 0.7, (-0.435, 0, 1.19), 8, b=0)
        m.box(0.27, 0.37, 1.04, 1.18, 1.19, 1.21, "black", BLACK, b=0.006)
        m.box(0.295, 0.345, 1.13, 1.15, 1.21, 1.212, "coat", lin("3aa35a"), b=0, shade=False)
        m.bent([(0.32, 1.06, 1.205), (0.32, 1.06, 1.235), (0.24, 1.06, 1.235)], 0.009, "steel", WHITE * 0.8, 8)
        m.cyl(0.045, 2.2, 2.52, "black", BLACK * 1.4, (0.38, 0, 0.18), 14)
    # The roof: a pale shallow dome that lets the light in.
    m.box(-0.63, 0.63, 2.24, 2.30, -0.03, 1.23, "black", ivory, b=0.02)
    m.prism([(-0.58, 2.30), (-0.42, 2.355), (0.0, 2.38), (0.42, 2.355), (0.58, 2.30)], 0.03, 1.17, 2, "black", ivory * 1.05, crease=40)


def lumber(m):
    """Sawn boards on their pallet, seven high with laths between, strapped: 2.3 by 0.94, from 0.16 to 1.14; its middle at 0."""
    pine = lin("fff2dc")
    if m.lod == 2:
        return m.box(-1.15, 1.15, 0.16, 1.14, -0.46, 0.46, "wood", pine, b=0, grain=0)
    m.box(-1.08, 1.08, 0.17, 1.1, -0.42, 0.42, "black", BLACK * 0.4, b=0, shade=False)
    n = 6
    for k in range(7):
        y = 0.16 + k * 0.14
        for x in (-0.9, 0.0, 0.9):
            m.box(x - 0.025, x + 0.025, y, y + 0.022, -0.46, 0.46, "wood", pine * 0.7, b=0, grain=2, shade=False)
        for i in range(n):
            if k == 6 and i == 4:
                continue
            if m.lod and 0 < i < n - 1 and k < 6:
                continue
            z = -0.46 + 0.92 * i / n
            j = m.rng.random() - 0.5
            for s in range(2 if m.lod == 0 else 1):
                a = y + 0.022 + s * 0.059
                m.box(-1.15 + 0.03 * j, 1.15 + 0.04 * (m.rng.random() - 0.5), a, a + (0.057 if m.lod == 0 else 0.117), z + 0.002, z + 0.92 / n - 0.002, "wood", pine * (0.86 + 0.22 * m.rng.random()), b=0.003, grain=0)
    for x in (-0.6, 0.6):
        m.box(x - 0.016, x + 0.016, 0.1, 1.146, 0.462, 0.4645, "black", BLACK, b=0, shade=False)
        m.box(x - 0.016, x + 0.016, 0.1, 1.146, -0.4645, -0.462, "black", BLACK, b=0, shade=False)
        m.box(x - 0.016, x + 0.016, 1.1425, 1.146, -0.4645, 0.4645, "black", BLACK, b=0, shade=False)


def park_bins(m):
    """Two bins in a timber surround with a roof: 1.6 m wide."""
    boards(m, -0.8, 0.8, 0.03, 1.1, 0.02, 9, "wood", GREYED, True, t=0.02, tone=0.12)
    with m.at(0, 0, 0.055, ry=180):
        boards(m, -0.8, 0.8, 0.03, 1.1, 0.0, 9, "wood", GREYED, True, t=0.02, tone=0.12)
    for s in (-1, 1):
        for i in range(8 if m.lod < 2 else 1):
            h = 1.05 / (8 if m.lod < 2 else 1)
            m.box(s * 0.76, s * 0.785, 0.04 + i * h, 0.04 + (i + 1) * h - 0.006, 0.07, 0.74, "wood", GREYED, tone=0.12, grain=2)
        for z in (0.03, 0.68):
            m.box(s * 0.84, s * 0.76, 0, 1.1, z, z + 0.08, "wood", DARK, b=0.006, grain=1)
    for i in range(6):
        z = -0.04 + i * 0.14
        m.box(-0.88, 0.88, 1.1, 1.135, z + 0.003, z + 0.137, "wood", GREYED, tone=0.12, grain=0)
    for s, c, k in ((-1, lin("2f5d8c"), 3), (1, lin("3b3e40"), 2)):
        x0, x1 = (-0.7, -0.04) if s < 0 else (0.04, 0.7)
        cx = (x0 + x1) / 2
        m.box(x0, x1, 0.02, 0.9, 0.14, 0.68, "black", c, b=0.02)
        m.box(x0 - 0.01, x1 + 0.01, 0.88, 0.93, 0.13, 0.70, "black", c * 0.85, b=0.012)
        m.box(cx - 0.2, cx + 0.2, 0.62, 0.78, 0.678, 0.684, "black", BLACK * 0.5, b=0, shade=False)
        m.box(cx - 0.21, cx + 0.21, 0.77, 0.80, 0.68, 0.712, "black", c * 0.9, b=0.006)
        if k == 3:
            m.mark(3, 2, cx, 0.42, 0.6825, 0.2, col=lin("ecece6"))


PROPS = {
    "dr_crate_a": crate_a, "dr_crate_b": crate_b, "dr_crate_c": crate_c, "dr_container_open": container_open, "dr_bin_round": bin_round,
    "dr_postbox": postbox, "dr_newsbox": newsbox, "dr_cabinet": cabinet, "dr_meter": meter, "dr_bollard": bollard, "dr_bollard_heavy": bollard_heavy,
    "dr_mailbox_post": mailbox_post, "dr_mailbox_brick": mailbox_brick, "dr_shed": shed, "dr_metal_shed": metal_shed, "dr_wheelie": wheelie,
    "dr_fence": fence, "dr_tyre": tyre, "dr_wheelbarrow": wheelbarrow, "dr_firewood": firewood, "dr_bed": bed, "dr_planter": planter, "dr_food_cart": food_cart, "dr_food_truck_r": lambda m: food_truck(m, 1), "dr_food_truck_l": lambda m: food_truck(m, -1),
    "dr_bags": lambda m: bags(m, 2), "dr_bags_half": lambda m: bags(m, 1), "dr_sandbag": sandbag, "dr_cartons": cartons, "dr_pallet": pallet,
    "dr_flamingo": flamingo, "dr_picket": picket, "dr_birdbath": birdbath, "dr_hoop": hoop, "dr_lounger": lounger,
    "dr_table_top": table_top, "dr_park_bins": park_bins,
    "dr_heap_sand": lambda m: heap(m, "sand", 1.6), "dr_heap_gravel": lambda m: heap(m, "gravel", 1.5), "dr_heap_soil": lambda m: heap(m, "soil", 1.3),
    "dr_bale": bale, "dr_block": block, "dr_twall": twall, "dr_ring": ringed, "dr_spool": spool, "dr_skip": skip,
    "dr_toilet": toilet, "dr_lumber": lumber,
}


# ---------------------------------------------------------------- writing them

class Writer:
    def __init__(self):
        self.bin, self.views, self.accessors = b"", [], []

    def add(self, a, comp, kind, target, bounds=False):
        d = a.tobytes()
        self.views.append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": len(d), "target": target})
        acc = {"bufferView": len(self.views) - 1, "componentType": comp, "count": len(a), "type": kind}
        if bounds:
            acc["min"], acc["max"] = a.min(0).tolist(), a.max(0).tolist()
        self.accessors.append(acc)
        self.bin += d + b"\0" * (-len(d) % 4)
        return len(self.accessors) - 1


def weld(P, N, U, C, W):
    k = np.concatenate([np.rint(P * 2e4), np.rint(N * 200), np.rint(U * 4096), np.rint(C * 255), np.rint(W * 63)], 1).astype(np.int64)
    _, first, inv = np.unique(k, axis=0, return_index=True, return_inverse=True)
    return P[first], N[first], U[first], C[first], W[first], inv.reshape(-1).astype(np.uint32)


def write(name, build):
    w, meshes, counts = Writer(), [], []
    order = []
    models = []
    for lod in range(3):
        m = Model(name, lod)
        build(m)
        models.append(m)
        order += [k for k in m.tris if k not in order]
    for lod, m in enumerate(models):
        prims, n = [], 0
        for k in order:
            if k not in m.tris:
                continue
            P, N, U, C, W = [np.concatenate(a) for a in zip(*m.tris[k])]
            P, N, U, C, W, idx = weld(P.reshape(-1, 3), N.reshape(-1, 3), U.reshape(-1, 2), C.reshape(-1, 3), W.reshape(-1, 1))
            N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
            ao = np.concatenate([m.occlusion(P[i:i + 4000], N[i:i + 4000]) for i in range(0, len(P), 4000)])
            a = np.floor(np.clip(W[:, 0], 0, 1) * 63) + np.clip(ao, 0.02, 1) * 0.999
            col = np.concatenate([C, a[:, None]], 1).astype(np.float32)
            prims.append({"attributes": {"POSITION": w.add(P.astype(np.float32), 5126, "VEC3", 34962, True), "NORMAL": w.add(N.astype(np.float32), 5126, "VEC3", 34962),
                                         "TEXCOORD_0": w.add(U.astype(np.float32), 5126, "VEC2", 34962), "COLOR_0": w.add(col, 5126, "VEC4", 34962)},
                          "indices": w.add(idx, 5125, "SCALAR", 34963), "material": order.index(k)})
            n += len(idx) // 3
        counts.append(n)
        meshes.append({"name": f"{name}_lod{lod}", "primitives": prims})
    images, textures, materials = [], [], []

    def tex(f):
        images.append({"uri": T + f + ".ktx"})
        textures.append({"source": len(images) - 1})
        return {"index": len(textures) - 1}

    for k in order:
        d, n, a, paint, cut = MATS[k]
        mat = {"name": f"{name}_{k}", "pbrMetallicRoughness": {"baseColorTexture": tex(d), "metallicRoughnessTexture": tex(a), "metallicFactor": 1.0, "roughnessFactor": 1.0}}
        if n:
            mat["normalTexture"] = tex(n)
        if not paint:
            mat["extras"] = {"paint": False}
        if cut:
            mat.update({"alphaMode": "MASK", "alphaCutoff": 0.5})
        materials.append(mat)
    P = np.concatenate([t[0].reshape(-1, 3) for v in models[0].tris.values() for t in v])
    gltf = {"asset": {"version": "2.0", "generator": "Slipstream build_props (build_street_props.py)"}, "scene": 0, "scenes": [{"nodes": [0]}],
            "nodes": [{"name": name, "mesh": 0}], "meshes": meshes, "materials": materials, "images": images, "textures": textures,
            "buffers": [{"uri": name + ".bin", "byteLength": len(w.bin)}], "bufferViews": w.views, "accessors": w.accessors}
    d = os.path.join(MODELS, name)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, name + ".gltf"), "w") as f:
        json.dump(gltf, f, separators=(",", ":"))
    with open(os.path.join(d, name + ".bin"), "wb") as f:
        f.write(w.bin)
    print(f"{name:22s} tris {counts}  size {np.round(P.min(0), 2).tolist()} {np.round(P.max(0), 2).tolist()}  {len(w.bin) // 1024} KB")


if __name__ == "__main__":
    only = sys.argv[1:]
    for k, f in PROPS.items():
        if not only or any(o in k for o in only):
            write(k, f)
