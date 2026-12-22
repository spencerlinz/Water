"""The city's doors: leaves, frames, thresholds and what is fixed round them (Game/Doors.swift, Engine/DoorStream.swift).

Made here from nothing, in metres. A doorway's frame of reference: x to the right seen from outside, y up from the floor,
z out of the wall's outer face (an inner doorway's: out of the middle of the wall). A pair of leaves, each hung on a
post so that it swings both ways: `A` on the left, `B` on the right.

  gfx blender -b -P Tools/build_door_models.py            (Blender for its ray casts: each point's own shade)

Writes Assets/models/doors/doors.bin and doors.json. A vertex is 28 bytes: position (3 floats), normal and shade
(snorm8 x3, unorm8), uv (2 floats, metres; the grain runs up v), and what it is:
  bits 0-4 material (MAT), 5-6 part (0 stays, 1 leaf A, 2 leaf B), 7 a worn edge, 8-10 which of the door's signs
"""
import json
import math
import os
import random
import struct
import sys

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Assets", "models", "doors")

PAINT, TRIM, WOOD, WOODTRIM, BRIGHT, DARK, STEEL, STAINLESS, ALU, RUBBER, STONE, COIR, LAMP, SIGN, DIGIT, STEELTRIM = range(16)
GLASS, FROST, WIRED, GILT, GLOW, GILTDIGIT = range(16, 22)
# Blended over the rest, in this order: panes, what is stuck on them or on the door, then lamplight.
LAYER = {GLASS: 1, FROST: 1, WIRED: 1, SIGN: 2, DIGIT: 2, GILT: 2, GILTDIGIT: 2, GLOW: 3}


class Mesh:
    def __init__(self, near):
        self.near = near
        self.v = []       # (p, n, uv, info)
        self.t = []
        self.part = 0
        self.fx = lambda p: p         # places a point in the doorway
        self.fn = lambda n: n
        self.flip = False
        self.rnd = random.Random(7)
        self.lamps = []               # x, y, z and how bright

    # -- low level

    def vert(self, p, n, uv, mat, edge=0, slot=0):
        q, m = tuple(float(c) for c in self.fx(p)), self.fn(n)
        l = math.sqrt(sum(c * c for c in m)) or 1
        self.v.append((q, (m[0] / l, m[1] / l, m[2] / l), uv, mat | self.part << 5 | edge << 7 | slot << 8))
        return len(self.v) - 1

    def tri(self, a, b, c):
        """Wound to face the way its corners' normals do."""
        pa, pb, pc = (np.array(self.v[i][0]) for i in (a, b, c))
        g = np.cross(pb - pa, pc - pa)
        if np.dot(g, g) < 1e-14:
            return
        n = sum(np.array(self.v[i][1]) for i in (a, b, c))
        self.t.append((a, b, c) if np.dot(g, n) >= 0 else (a, c, b))

    def quad(self, a, b, c, d):
        self.tri(a, b, c)
        self.tri(a, c, d)

    # -- pieces

    def box(self, x0, x1, y0, y1, z0, z1, mat, r=0.004, grain="y", skip=""):
        """A block with its edges eased by r. `skip`: faces left off, of x X y Y z Z (small: the low side)."""
        off = (self.rnd.random() * 3, self.rnd.random() * 3)
        lo, hi = (x0, y0, z0), (x1, y1, z1)
        g = "xyz".index(grain)
        r = min(r, 0.45 * min(x1 - x0, y1 - y0, z1 - z0)) if self.near else 0
        idx = {}
        def ease(k, s):
            # (An end let into something else goes right up to it.)
            return 0 if ("XYZ" if s else "xyz")[k] in skip else r
        def uv(p, axis):
            along, across = (g, 3 - g - axis) if axis != g else ((axis + 1) % 3, (axis + 2) % 3)
            return (p[across] + off[0], p[along] + off[1])
        for axis in range(3):
            u, w = [k for k in range(3) if k != axis]
            for s in (0, 1):
                # (Up close even an end let into something is drawn: the eased edge beside it looks in on it.)
                if ("xyz"[axis] if s == 0 else "XYZ"[axis]) in skip and not self.near:
                    continue
                n = [0, 0, 0]
                n[axis] = 1 if s else -1
                c = []
                for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
                    p = [0, 0, 0]
                    p[axis] = hi[axis] if s else lo[axis]
                    p[u] = hi[u] - ease(u, 1) if a else lo[u] + ease(u, 0)
                    p[w] = hi[w] - ease(w, 1) if b else lo[w] + ease(w, 0)
                    k = self.vert(p, n, uv(p, axis), mat)
                    corner = [0, 0, 0]
                    corner[axis], corner[u], corner[w] = s, a, b
                    idx[(axis, tuple(corner))] = (p, n, uv(p, axis))
                    c.append(k)
                self.quad(*c)
        if r <= 0:
            return
        # The eased edges and corners, their normals turning from one face's to the next.
        def e(key):
            p, n, t = idx[key]
            return self.vert(p, n, t, mat, 1)
        for axis in range(3):
            u, w = [k for k in range(3) if k != axis]
            for a in (0, 1):
                for b in (0, 1):
                    c0, c1 = [0, 0, 0], [0, 0, 0]
                    c0[u] = c1[u] = a
                    c0[w] = c1[w] = b
                    c1[axis] = 1
                    keys = [(u, tuple(c0)), (u, tuple(c1)), (w, tuple(c1)), (w, tuple(c0))]
                    if all(k in idx for k in keys):
                        self.quad(*[e(k) for k in keys])
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1):
                    keys = [(k, (a, b, c)) for k in range(3)]
                    if all(k in idx for k in keys):
                        self.tri(*[e(k) for k in keys])

    def rect(self, x0, x1, y0, y1, z, mat, side=1, uv=None, slot=0, grain="y"):
        off = (self.rnd.random() * 3, self.rnd.random() * 3)
        c = []
        for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
            x, y = x1 if a else x0, y1 if b else y0
            if uv:
                t = (uv[0] + (uv[2] - uv[0]) * (a if side > 0 else 1 - a), uv[1] + (uv[3] - uv[1]) * (1 - b))
            else:
                t = (x + off[0], y + off[1]) if grain == "y" else (y + off[0], x + off[1])
            c.append(self.vert((x, y, z), (0, 0, side), t, mat, 0, slot))
        self.quad(*c)

    def frame(self, x0, x1, y0, y1, profile, mat, side=1, sharp=True):
        """A moulding mitred round a rectangle: `profile` its (inset, z) points from the outside in."""
        off = self.rnd.random() * 3
        segs = []
        for (d0, h0), (d1, h1) in zip(profile, profile[1:]):
            l = math.hypot(d1 - d0, h1 - h0) or 1
            segs.append(((h0 - h1) / l, (d1 - d0) / l))     # (toward the middle, out)
        def corner(k, d):
            return [(x0 + d, y0 + d), (x1 - d, y0 + d), (x1 - d, y1 - d), (x0 + d, y1 - d)][k % 4]
        run = 0
        for i, ((d0, h0), (d1, h1)) in enumerate(zip(profile, profile[1:])):
            na = nb = segs[i]
            if not sharp:
                if i > 0:
                    na = ((segs[i][0] + segs[i - 1][0]) / 2, (segs[i][1] + segs[i - 1][1]) / 2)
                if i < len(segs) - 1:
                    nb = ((segs[i][0] + segs[i + 1][0]) / 2, (segs[i][1] + segs[i + 1][1]) / 2)
            l = math.hypot(d1 - d0, h1 - h0)
            for k, inward in enumerate(((0, 1), (-1, 0), (0, -1), (1, 0))):
                c = []
                for (q, d, h, n, t) in ((k, d0, h0, na, run), (k + 1, d0, h0, na, run), (k + 1, d1, h1, nb, run + l), (k, d1, h1, nb, run + l)):
                    x, y = corner(q, d)
                    along = x if k % 2 == 0 else y
                    c.append(self.vert((x, y, h * side), (inward[0] * n[0], inward[1] * n[0], n[1] * side), (t + off, along + off), mat, 0))
                self.quad(*c)
            run += l

    def loop(self, pts, profile, mat, side=1, uvs=1.0):
        """A moulding round a closed curve of (x, y, nx, ny): `profile` its (out along the normal, z) points."""
        n = len(pts)
        rows = []
        for i, (d, h) in enumerate(profile):
            a, b = profile[max(i - 1, 0)], profile[min(i + 1, len(profile) - 1)]
            t = (b[0] - a[0], b[1] - a[1])
            l = math.hypot(*t) or 1
            m = (-t[1] / l, t[0] / l) if b[0] >= a[0] else (-t[1] / l, t[0] / l)
            if m[1] < 0 and abs(t[0]) > 1e-6:
                m = (-m[0], -m[1])
            rows.append([self.vert((x + nx * d, y + ny * d, h * side), (nx * m[0], ny * m[0], m[1] * side), (i * 0.01, k / n * uvs), mat)
                         for k, (x, y, nx, ny) in enumerate(pts)])
        for a, b in zip(rows, rows[1:]):
            for k in range(n):
                self.quad(a[k], a[(k + 1) % n], b[(k + 1) % n], b[k])

    def holed(self, x0, x1, y0, y1, pts, z, mat, side=1):
        """A flat face with a hole in it."""
        off = (self.rnd.random() * 3, self.rnd.random() * 3)
        cx, cy = sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)
        ring = sorted(pts, key=lambda p: math.atan2(p[1] - cy, p[0] - cx))
        corners = [(x, y) for x in (x0, x1) for y in (y0, y1)]
        inner = [(p[0], p[1]) for p in ring]
        outer = []
        for p in inner:
            dx, dy = p[0] - cx, p[1] - cy
            k = min(((x1 if dx > 0 else x0) - cx) / dx if abs(dx) > 1e-6 else 1e9, ((y1 if dy > 0 else y0) - cy) / dy if abs(dy) > 1e-6 else 1e9)
            outer.append((cx + dx * k, cy + dy * k))
        def v(p):
            return self.vert((p[0], p[1], z), (0, 0, side), (p[0] + off[0], p[1] + off[1]), mat)
        n = len(inner)
        for k in range(n):
            a, b, c, d = inner[k], inner[(k + 1) % n], outer[(k + 1) % n], outer[k]
            self.quad(v(a), v(b), v(c), v(d))
            for q in corners:   # a corner between two of the rays
                on_x = abs(c[0] - d[0]) > 1e-6 and abs(c[1] - d[1]) > 1e-6
                if on_x and min(c[0], d[0]) - 1e-6 <= q[0] <= max(c[0], d[0]) + 1e-6 and min(c[1], d[1]) - 1e-6 <= q[1] <= max(c[1], d[1]) + 1e-6:
                    self.tri(v(d), v(c), v(q))

    def lathe(self, c, axis, profile, mat, segs=20):
        """Turned: `profile` its (radius, along) points; `axis` a unit vector."""
        segs = segs if self.near else 6
        ax = np.array(axis, float)
        u = np.cross(ax, (0, 1, 0) if abs(ax[1]) < 0.9 else (1, 0, 0))
        u /= np.linalg.norm(u)
        w = np.cross(ax, u)
        rows = []
        for i in range(len(profile) - 1):
            (r0, h0), (r1, h1) = profile[i], profile[i + 1]
            l = math.hypot(r1 - r0, h1 - h0) or 1
            nr, nh = (h1 - h0) / l, (r0 - r1) / l
            row = []
            for r, h in ((r0, h0), (r1, h1)):
                line = []
                for k in range(segs):
                    a = 2 * math.pi * k / segs
                    d = u * math.cos(a) + w * math.sin(a)
                    p = np.array(c) + ax * h + d * r
                    line.append(self.vert(tuple(p), tuple(d * nr + ax * nh), (a * max(r0, r1), h), mat))
                row.append(line)
            for k in range(segs):
                self.quad(row[0][k], row[0][(k + 1) % segs], row[1][(k + 1) % segs], row[1][k])

    def tube(self, pts, r, mat, segs=10, caps=True):
        segs = segs if self.near else 4
        P = [np.array(p, float) for p in pts]
        prev = None
        rows = []
        run = 0
        for i, p in enumerate(P):
            a, b = P[max(i - 1, 0)], P[min(i + 1, len(P) - 1)]
            t = (b - a) / (np.linalg.norm(b - a) or 1)
            if prev is None:
                u = np.cross(t, (0, 0, 1) if abs(t[2]) < 0.9 else (1, 0, 0))
            else:
                u = prev - t * np.dot(prev, t)
            u /= np.linalg.norm(u)
            prev = u
            w = np.cross(t, u)
            if i:
                run += np.linalg.norm(p - P[i - 1])
            rows.append([self.vert(tuple(p + (u * math.cos(q) + w * math.sin(q)) * r), tuple(u * math.cos(q) + w * math.sin(q)), (q * r, run), mat)
                         for q in (2 * math.pi * k / segs for k in range(segs))])
        for a, b in zip(rows, rows[1:]):
            for k in range(segs):
                self.quad(a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k])
        if caps:
            for row, p, q in ((rows[0], P[0], P[1]), (rows[-1], P[-1], P[-2])):
                n = tuple((p - q) / (np.linalg.norm(p - q) or 1))
                m = self.vert(tuple(p), n, (0, 0), mat)
                ring = [self.vert(self_inv(self, self.v[k][0]), n, (0, 0), mat) for k in row]
                for k in range(segs):
                    self.tri(m, ring[k], ring[(k + 1) % segs])


def self_inv(m, q):
    """A placed point back in the piece's own frame (the placings used here undo themselves or only slide)."""
    return m.inv(q) if getattr(m, "inv", None) else q


def ellipse(cx, cy, rx, ry, n):
    out = []
    for k in range(n):
        a = 2 * math.pi * (k + 0.5) / n
        nx, ny = math.cos(a) / rx, math.sin(a) / ry
        l = math.hypot(nx, ny)
        out.append((cx + math.cos(a) * rx, cy + math.sin(a) * ry, nx / l, ny / l))
    return out


# ---------------------------------------------------------------- parts of doors, on a leaf from x 0 (its post) to w, middle z 0

def both(m, f):
    for s in (1, -1):
        f(s)


OVOLO = [(0, 0), (0.004, 0.003), (0.012, 0.001), (0.017, -0.005), (0.019, -0.011)]


def ovolo(zs):
    # (From under the eased edge of the frame it sits in.)
    return [(0, zs - 0.006)] + [(d, zs + h) for d, h in OVOLO]


def panel(m, x0, x1, y0, y1, zs, mat, raised=True):
    """A panel in its frame, both faces: a moulding down to it, then its raised middle."""
    zp = zs - 0.013
    for s in (1, -1):
        if not m.near:
            m.frame(x0, x1, y0, y1, [(0, zs), (0.016, zp)], mat, s)
            m.rect(x0 + 0.016, x1 - 0.016, y0 + 0.016, y1 - 0.016, zp * s, mat, s)
            continue
        m.frame(x0, x1, y0, y1, ovolo(zs), mat, s, sharp=False)
        if raised and min(x1 - x0, y1 - y0) > 0.13:
            i = 0.019
            m.frame(x0, x1, y0, y1, [(i, zs - 0.011), (i + 0.006, zp)], mat, s)
            m.frame(x0, x1, y0, y1, [(i + 0.006, zp), (i + 0.04, zs - 0.004)], mat, s)
            m.frame(x0, x1, y0, y1, [(i + 0.04, zs - 0.004), (i + 0.0425, zs - 0.0015)], mat, s)
            j = i + 0.0425
            m.rect(x0 + j, x1 - j, y0 + j, y1 - j, (zs - 0.0015) * s, mat, s)
        else:
            m.rect(x0 + 0.019, x1 - 0.019, y0 + 0.019, y1 - 0.019, (zs - 0.011) * s, mat, s)


def light(m, x0, x1, y0, y1, zs, mat, glass=GLASS, bead=0.012):
    """A pane in its frame, beaded both sides."""
    for s in (1, -1):
        prof = [(0, zs - 0.006), (0, zs), (bead * 0.4, zs - 0.001), (bead, zs - 0.007), (bead, 0.003)] if m.near else [(0, zs), (bead, 0.003)]
        m.frame(x0, x1, y0, y1, prof, mat, s)
    m.rect(x0 + bead * 0.6, x1 - bead * 0.6, y0 + bead * 0.6, y1 - bead * 0.6, 0, glass, 1)


def joined(m, w, y0, y1, t, stile, rows, mat, inner=None):
    """A framed leaf. `rows` from the bottom up: (y0, y1, kind, columns, bar between them); between them, rails."""
    z = t / 2
    r = 0.0035
    m.box(0, stile, y0, y1, -z, z, mat, r)
    m.box(w - stile, w, y0, y1, -z, z, mat, r)
    edges = [y0] + [e for row in rows for e in row[:2]] + [y1]
    for a, b in zip(edges[::2], edges[1::2]):
        m.box(stile, w - stile, a, b, -z, z, mat, 0.002 if m.near else 0, "x", "xX")
    for (a, b, kind, cols, bar) in rows:
        span = (w - 2 * stile - bar * (cols - 1)) / cols
        for k in range(cols):
            x0 = stile + k * (span + bar)
            if k:
                m.box(x0 - bar, x0, a, b, -z, z, mat, 0.002, "y", "yY")
            if kind == "panel":
                panel(m, x0, x0 + span, a, b, z, mat)
            elif kind == "flat":
                panel(m, x0, x0 + span, a, b, z, mat, False)
            elif kind == "louvre":
                n = max(3, int((b - a) / 0.045))
                for s in (1, -1):
                    m.frame(x0, x0 + span, a, b, [(0, z - 0.006), (0, z), (0.01, z - 0.004)] if m.near else [(0, z), (0.01, z - 0.004)], mat, s)
                for q in range(n):
                    y = a + (q + 0.5) * (b - a) / n
                    m.rect(x0, x0 + span, y - (b - a) / n * 0.5, y + (b - a) / n * 0.5, 0, DARK, 1)
                    m.rect(x0, x0 + span, y - (b - a) / n * 0.5, y + (b - a) / n * 0.5, 0, DARK, -1)
                    if m.near:
                        for s in (1, -1):
                            c = [m.vert((x, yy, zz * s), (0, 0.75, 0.66 * s), (x, yy), mat) for x, yy, zz in
                                 ((x0 + 0.01, y - 0.021, z - 0.003), (x0 + span - 0.01, y - 0.021, z - 0.003), (x0 + span - 0.01, y + 0.019, 0.004), (x0 + 0.01, y + 0.019, 0.004))]
                            m.quad(*c)
            else:
                light(m, x0, x0 + span, a, b, z, mat, {"glass": GLASS, "frost": FROST, "wired": WIRED}[kind])


def plate(m, x0, x1, y0, y1, z, s, mat, t=0.0025, screws=True):
    a, b = (z, z + t) if s > 0 else (-z - t, -z)
    m.box(x0, x1, y0, y1, a, b, mat, 0.0012, "x" if x1 - x0 > y1 - y0 else "y", "z" if s > 0 else "Z")
    if screws and m.near:
        for x in (x0 + 0.018, x1 - 0.018):
            for y in (y0 + 0.018, y1 - 0.018):
                m.lathe((x, y, (z + t) * s), (0, 0, s), [(0.0052, 0), (0.0045, 0.0014), (0, 0.0018)], mat, 8)


def rose(m, x, y, z, s, r, mat):
    m.lathe((x, y, z * s), (0, 0, s), [(r, 0), (r, 0.003), (r * 0.82, 0.007), (r * 0.45, 0.009)], mat, 24)


def knob(m, x, y, z, s, mat, r=0.029):
    rose(m, x, y, z, s, 0.034, mat)
    m.lathe((x, y, (z + 0.008) * s), (0, 0, s), [(0.011, 0), (0.0095, 0.018), (0.013, 0.024), (r * 0.86, 0.031), (r, 0.041), (r * 0.93, 0.051), (r * 0.6, 0.058), (0, 0.06)], mat, 22)


def lever(m, x, y, z, s, toward, mat):
    rose(m, x, y, z, s, 0.026, mat)
    k = -1 if toward < 0 else 1
    pts = [(x, y, z * s + 0.006 * s), (x, y, (z + 0.040) * s), (x + k * 0.006, y, (z + 0.050) * s), (x + k * 0.022, y, (z + 0.054) * s), (x + k * 0.118, y - 0.002, (z + 0.052) * s)]
    m.tube(pts, 0.0095, mat, 12)


def pull(m, x, y0, y1, z, s, r, mat, stand=0.055, bracket=True):
    """A bar on two feet."""
    m.tube([(x, y0, (z + stand) * s), (x, y1, (z + stand) * s)], r, mat, 14)
    for y in (y0 + (y1 - y0) * 0.14, y1 - (y1 - y0) * 0.14):
        m.tube([(x, y, z * s), (x, y, (z + stand) * s)], r * 0.62, mat, 10, False)
        if m.near and bracket:
            m.lathe((x, y, z * s), (0, 0, s), [(r * 1.7, 0), (r * 1.7, 0.004), (r * 0.8, 0.007)], mat, 16)


def hinges(m, y0, y1, z, mat, n=3):
    if not m.near:
        return
    for k in range(n):
        y = y0 + 0.2 + (y1 - y0 - 0.42) * k / (n - 1)
        for s in (1, -1):
            m.lathe((0.0, y - 0.05, z * s), (0, 1, 0), [(0, -0.006), (0.005, -0.004), (0.0075, 0), (0.0075, 0.1), (0.005, 0.104), (0, 0.106)], mat, 10)
            plate(m, 0.004, 0.038, y - 0.05, y + 0.05, z, s, mat, 0.0016)


def closer(m, w, y, z):
    """The arm and spring box at the top of the inside."""
    m.box(0.09, 0.33, y - 0.1, y - 0.045, -z - 0.05, -z, DARK, 0.006, "x")
    if m.near:
        m.tube([(0.14, y - 0.04, -z - 0.026), (0.40, y - 0.022, -z - 0.09), (0.18, y - 0.012, -z - 0.17)], 0.006, DARK, 8)
        m.lathe((0.14, y - 0.045, -z - 0.026), (0, 1, 0), [(0.014, 0), (0.014, 0.008), (0, 0.009)], DARK, 12)


def sign(m, cx, cy, width, z, s, slot, mat=SIGN):
    h = width / 2
    m.rect(cx - width / 2, cx + width / 2, cy - h / 2, cy + h / 2, z * s, mat, s, (0, 0, 1, 1), slot)


def digits(m, cx, cy, height, z, s=1, mat=DIGIT):
    """Four figures side by side; the shader puts in the door's number (and closes up a short one)."""
    w = height * 0.62
    for k in range(4):
        x = cx + (k - 2) * w
        m.rect(x, x + w, cy - height / 2, cy + height / 2, z * s, mat, s, (k, 0, k + 1, 1), 0)


# ---------------------------------------------------------------- what stays: linings, transoms, lamps

def lining(m, hx, H, z0, z1, mat, t=0.055, stop=None, head=True):
    """Posts and a head inside the opening, |x| from hx to 0.8 (or the opening's half width)."""
    for s in (-1, 1):
        a, b = (hx, hx + t) if s > 0 else (-hx - t, -hx)
        m.box(a, b, 0, H, z0, z1, mat, 0.003)
    if head:
        m.box(-hx, hx, H - t, H, z0, z1, mat, 0.003, "x", "xX")


def casing(m, w, H, z, s, mat, wide=0.085, thick=0.02, head=None):
    """An architrave round the opening on the wall's face at z, facing s."""
    prof = [(0, 0), (0, thick), (0.012, thick + 0.004), (0.02, thick), (wide - 0.026, thick * 0.72), (wide - 0.014, thick * 0.55), (wide, thick * 0.35), (wide, 0)]
    if not m.near:
        prof = [(0, 0), (0, thick), (wide, thick * 0.5), (wide, 0)]
    x, y = w + wide, H + wide
    for (d0, h0), (d1, h1) in zip(prof, prof[1:]):
        l = math.hypot(d1 - d0, h1 - h0) or 1
        a, b = (h0 - h1) / l, (d1 - d0) / l      # inward, out
        for side in (-1, 1):
            c = [m.vert((side * (x - d), yy, z + h * s), (-side * a, 0, b * s), (d + side, yy), mat) for d, h, yy in
                 ((d0, h0, 0), (d0, h0, y - d0), (d1, h1, y - d1), (d1, h1, 0))]
            m.quad(*c)
        c = [m.vert((xx, y - d, z + h * s), (0, -a, b * s), (d, xx + 3), mat) for d, h, xx in ((d0, h0, -x + d0), (d0, h0, x - d0), (d1, h1, x - d1), (d1, h1, -x + d1))]
        m.quad(*c)


def transom(m, hx, y0, y1, z, mat, bars=0, glass=GLASS, t=0.05, bar=0.055):
    """Over the leaves: a bar, and a fixed light in a frame."""
    m.box(-hx, hx, y0 - bar, y0, z - 0.04, z + 0.04, mat, 0.004, "x", "xX")
    fr = 0.035
    m.box(-hx, -hx + fr, y0, y1, z - t / 2, z + t / 2, mat, 0.002, "y", "yYx")
    m.box(hx - fr, hx, y0, y1, z - t / 2, z + t / 2, mat, 0.002, "y", "yYX")
    m.box(-hx + fr, hx - fr, y1 - fr, y1, z - t / 2, z + t / 2, mat, 0.002, "x", "xXY")
    m.box(-hx + fr, hx - fr, y0, y0 + fr, z - t / 2, z + t / 2, mat, 0.002, "x", "xXy")
    a, b = -hx + fr, hx - fr
    m.rect(a, b, y0 + fr, y1 - fr, z, glass, 1)
    for k in range(bars):
        x = a + (b - a) * (k + 1) / (bars + 1)
        m.box(x - 0.011, x + 0.011, y0 + fr, y1 - fr, z - t / 2 + 0.006, z + t / 2 - 0.006, mat, 0.003, "y", "yY")


def glow(m, cx, cy, r, z, s=1):
    m.rect(cx - r, cx + r, cy - r, cy + r, z * s, GLOW, s, (-1, -1, 1, 1))


def lantern(m, x, y, z0, reach=0.15, size=1.0):
    """A wall lantern on a bracket: a glazed cage with a roof, lit at night."""
    k = size
    zc = z0 + reach
    m.lathe((x, y, z0), (0, 0, 1), [(0.055 * k, 0), (0.055 * k, 0.008), (0.045 * k, 0.014), (0.02 * k, 0.018)], DARK, 20)
    m.tube([(x, y, z0 + 0.01), (x, y + 0.03 * k, z0 + 0.05), (x, y + 0.11 * k, z0 + 0.09), (x, y + 0.15 * k, zc - 0.02), (x, y + 0.14 * k, zc)], 0.008 * k, DARK, 8)
    top, bot = y + 0.085 * k, y - 0.16 * k
    a, b = 0.062 * k, 0.045 * k
    m.lathe((x, top + 0.05 * k, zc), (0, 1, 0), [(0.012 * k, -0.002), (0.018 * k, 0.008), (0.01 * k, 0.02), (0, 0.024)], DARK, 10)
    # The roof: four slopes; the cage: four corners, a base.
    roof = (x, top + 0.055 * k, zc)
    e = 0.082 * k
    for q in range(4):
        c, s = [(1, 0), (0, 1), (-1, 0), (0, -1)][q]
        p0 = (x + e * (c - s), top, zc + e * (s + c))
        p1 = (x + e * (c + s), top, zc + e * (s - c))
        n = (c * 0.6, 0.8, s * 0.6)
        m.tri(m.vert(roof, n, (0, 0), DARK), m.vert(p0, n, (0.1, 0), DARK), m.vert(p1, n, (0, 0.1), DARK))
    m.box(x - e, x + e, top - 0.008, top, zc - e, zc + e, DARK, 0.002)
    m.box(x - b * 1.12, x + b * 1.12, bot - 0.012, bot, zc - b * 1.12, zc + b * 1.12, DARK, 0.002)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.tube([(x + sx * a, top - 0.006, zc + sz * a), (x + sx * b, bot, zc + sz * b)], 0.0045 * k, DARK, 6)
    m.lathe((x, bot + 0.012, zc), (0, 1, 0), [(0.034 * k, 0), (0.042 * k, 0.03 * k), (0.046 * k, 0.12 * k), (0.03 * k, 0.17 * k), (0.012 * k, 0.2 * k)], LAMP, 16)
    glow(m, x, y - 0.12, 1.25, z0 + 0.004)
    m.lamps.append((x, y - 0.04, zc, 1.0 * k))


def bulkhead(m, x, y, z):
    """A caged oval lamp, the sort over every back door."""
    pts = ellipse(x, y, 0.13, 0.075, 28 if m.near else 8)
    m.loop(pts, [(0.02, z), (0.02, z + 0.022), (0.008, z + 0.034), (-0.004, z + 0.036)], DARK)
    n = 5 if m.near else 2
    prev = None
    for k in range(n):
        q = k / n * math.pi / 2
        s0, h0 = math.cos(q), math.sin(q) * 0.05
        q = (k + 1) / n * math.pi / 2
        s1, h1 = math.cos(q), math.sin(q) * 0.05
        for i in range(len(pts)):
            a, b = pts[i], pts[(i + 1) % len(pts)]
            def v(p, s, h):
                return m.vert((x + (p[0] - x) * s, y + (p[1] - y) * s, z + 0.03 + h), (p[2] * s, p[3] * s, 0.2 + h * 18), (0, 0), LAMP)
            m.quad(v(a, s0, h0), v(b, s0, h0), v(b, s1, h1), v(a, s1, h1))
    if m.near:
        for dx in (-0.06, 0, 0.06):
            h = 0.075 * math.sqrt(1 - (dx / 0.13) ** 2)
            m.tube([(x + dx, y - h - 0.01, z + 0.03), (x + dx, y - h * 0.7, z + 0.075), (x + dx, y, z + 0.09), (x + dx, y + h * 0.7, z + 0.075), (x + dx, y + h + 0.01, z + 0.03)], 0.004, DARK, 6)
        m.tube([(x - 0.14, y, z + 0.03), (x - 0.1, y, z + 0.075), (x, y, z + 0.093), (x + 0.1, y, z + 0.075), (x + 0.14, y, z + 0.03)], 0.004, DARK, 6)
    glow(m, x, y - 0.25, 1.35, z + 0.003)
    m.lamps.append((x, y, z + 0.12, 1.2))


def lightbar(m, x, y0, y1, z):
    m.box(x - 0.045, x + 0.045, y0 - 0.02, y1 + 0.02, z, z + 0.03, ALU, 0.004)
    m.box(x - 0.028, x + 0.028, y0, y1, z + 0.028, z + 0.062, LAMP, 0.01)
    glow(m, x, (y0 + y1) / 2, 0.85, z + 0.003)
    m.lamps.append((x, (y0 + y1) / 2, z + 0.15, 0.7))


def mat_(m, z0, z1, w=0.42, y=0.021):
    m.box(-w, w, y, y + 0.018, min(z0, z1), max(z0, z1), COIR, 0.004, "x", "y")


def number_plate(m, x, y, z):
    m.box(x - 0.14, x + 0.14, y - 0.062, y + 0.062, z, z + 0.012, DARK, 0.005, "x", "z")
    if m.near:
        m.frame(x - 0.132, x + 0.132, y - 0.054, y + 0.054, [(0, z + 0.0125), (0.002, z + 0.0145), (0.005, z + 0.0125)], BRIGHT)
    digits(m, x, y, 0.082, z + 0.0145)


# ---------------------------------------------------------------- the doors

class Style:
    """hx: how far out the posts' middles are; hz: how deep the leaves hang; y0..y1 a leaf's foot and head."""

    def __init__(self, name, hx, hz, y0, y1, t, split=0.5, H=2.5, W=0.8, timber=False, glazed=()):
        self.name, self.hx, self.hz, self.y0, self.y1, self.t, self.H, self.W, self.timber = name, hx, hz, y0, y1, t, H, W, timber
        gap = 0.004
        self.wa = 2 * hx * split - gap / 2
        self.wb = 2 * hx * (1 - split) - gap / 2
        self.holes = {1: [], 2: []}


def on_leaf(m, st, part):
    """Draw on a leaf: from x 0 at its post to its width toward the middle, y as in the doorway, z 0 at its middle."""
    m.part = part
    if part == 1:
        m.fx = lambda p: (p[0] - st.hx, p[1], p[2] + st.hz)
        m.inv = lambda q: (q[0] + st.hx, q[1], q[2] - st.hz)
        m.fn = lambda n: n
        return st.wa
    m.fx = lambda p: (st.hx - p[0], p[1], p[2] + st.hz)
    m.inv = lambda q: (st.hx - q[0], q[1], q[2] - st.hz)
    m.fn = lambda n: (-n[0], n[1], n[2])
    return st.wb


def fixed(m):
    m.part = 0
    m.fx = lambda p: p
    m.fn = lambda n: n
    m.inv = None


def block(m, st, leaf, trim):
    """What a door is from down the street: its frame and leaves, the same panes in them, and nothing else."""
    fixed(m)
    deep = st.W == 0.8
    z0, z1 = (-0.29, 0.02) if deep else (-0.09, 0.09)
    e = st.hx + 0.012
    for s in (-1, 1):
        m.box(min(s * e, s * (st.W + 0.08)), max(s * e, s * (st.W + 0.08)), 0, st.H, z0 if not deep else 0.0, z1 if not deep else 0.035, trim, 0)
        if deep:
            m.box(min(s * e, s * st.W), max(s * e, s * st.W), 0, st.H, z0, 0, trim, 0)
    m.box(-st.W - 0.08, st.W + 0.08, st.H - 0.06, st.H + (0.06 if deep else 0), z0, z1, trim, 0, "x")
    if deep and st.y1 < 2.2:
        m.box(-e, e, st.y1 + 0.01, st.y1 + 0.07, st.hz - 0.03, st.hz + 0.03, trim, 0, "x")
        m.rect(-e, e, st.y1 + 0.07, st.H - 0.06, st.hz, GLASS, 1)
    for part in (1, 2):
        w = on_leaf(m, st, part)
        z = st.t / 2
        holes = st.holes[part]
        if not holes:
            m.box(0, w, st.y0, st.y1, -z, z, leaf, 0)
            continue
        x0, x1 = min(h[0] for h in holes), max(h[1] for h in holes)
        y0, y1 = min(h[2] for h in holes), max(h[3] for h in holes)
        m.box(0, x0, st.y0, st.y1, -z, z, leaf, 0)
        m.box(x1, w, st.y0, st.y1, -z, z, leaf, 0)
        m.box(x0, x1, st.y0, y0, -z, z, leaf, 0, "x", "xX")
        m.box(x0, x1, y1, st.y1, -z, z, leaf, 0, "x", "xX")
        for a, b in zip(sorted(holes), sorted(holes)[1:]):
            m.box(a[1], b[0], y0, y1, -z, z, leaf, 0, "y", "yY")
        m.rect(x0, x1, y0, y1, 0, GLASS if st.name != "house_front" or part == 1 else FROST, 1)
    fixed(m)


def mirrored_sign(m, st, part, cx, cy, width, z, s, slot, mat=SIGN):
    """A sign on a leaf reads the right way round on either leaf."""
    w = on_leaf(m, st, part)
    h = width / 2
    left = 0 if (part == 1) == (s > 0) else 1
    c = []
    for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
        x, y = cx + (a - 0.5) * width, cy + (b - 0.5) * h
        c.append(m.vert((x, y, z * s), (0, 0, s), (abs(left - a), 1 - b), mat, 0, slot))
    m.quad(*c)


def shop_timber(m):
    st = Style("shop_timber", 0.705, -0.205, 0.07, 2.08, 0.046, timber=True)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        joined(m, w, st.y0, st.y1, st.t, 0.105, [(0.31, 0.74, "panel", 1, 0), (0.90, 1.965, "glass", 1, 0)], WOOD)
        st.holes[part] = [(0.105, w - 0.105, 0.90, 1.965)]
        for s in (1, -1):
            plate(m, 0.02, w - 0.02, 0.09, 0.27, z, s, BRIGHT)
        pull(m, w - 0.052, 0.98, 1.42, z, 1, 0.0115, BRIGHT)
        plate(m, w - 0.09, w - 0.016, 1.02, 1.36, z, -1, BRIGHT)
        if m.near:
            m.lathe((w - 0.052, 0.945, z), (0, 0, 1), [(0.017, 0), (0.017, 0.004), (0.011, 0.007), (0, 0.007)], BRIGHT, 16)
        hinges(m, st.y0, st.y1, z, BRIGHT)
        if part == 1 and m.near:
            m.box(0.2, w - 0.2, 0.79, 0.85, z, z + 0.004, BRIGHT, 0.0015, "x", "z")
            m.box(0.215, w - 0.215, 0.803, 0.837, z + 0.004, z + 0.009, BRIGHT, 0.003, "x", "z")
    mirrored_sign(m, st, 1, st.wa / 2, 1.66, 0.40, 0.005, 1, 0)
    mirrored_sign(m, st, 2, st.wb / 2, 1.68, 0.46, 0.004, 1, 1, GILT)
    mirrored_sign(m, st, 2, st.wb / 2, 1.06, 0.40, 0.005, 1, 2)
    fixed(m)
    # Over the iron frame that is there: a timber one, with pilasters and a head on the wall.
    for s in (-1, 1):
        a, b = (0.722, 0.80) if s > 0 else (-0.80, -0.722)
        m.box(a, b, 0, 2.5, -0.27, 0.03, WOODTRIM, 0.004)
        a, b = (0.795, 0.93) if s > 0 else (-0.93, -0.795)
        m.box(a, b, 0.02, 2.46, 0.0, 0.045, WOODTRIM, 0.005)
        m.box(a - 0.008, b + 0.008, -0.01, 0.24, 0.0, 0.06, WOODTRIM, 0.006)
        m.box(a - 0.008, b + 0.008, 2.33, 2.46, 0.0, 0.06, WOODTRIM, 0.006)
        for y0, y1 in ((0.32, 1.28), (1.36, 2.26)):
            m.frame(a + 0.022, b - 0.022, y0, y1, [(0, 0.0455), (0.006, 0.052), (0.014, 0.0455)], WOODTRIM)
    m.box(-0.95, 0.95, 2.44, 2.545, -0.02, 0.075, WOODTRIM, 0.006, "x")
    m.box(-0.98, 0.98, 2.53, 2.565, -0.02, 0.10, WOODTRIM, 0.006, "x")
    m.box(-0.722, 0.722, -0.012, 0.064, -0.27, 0.03, STONE, 0.006, "x")
    m.box(-0.70, 0.70, 0.064, 0.0675, -0.255, -0.155, BRIGHT, 0.001, "x", "y")
    m.box(-0.722, 0.722, 2.425, 2.5, -0.27, 0.03, WOODTRIM, 0.004, "x", "xX")
    transom(m, 0.722, 2.145, 2.43, -0.205, WOODTRIM)
    digits(m, 0.0, 2.29, 0.15, -0.200, 1, GILTDIGIT)
    lantern(m, -1.14, 2.02, 0.0)
    mat_(m, -0.36, -0.86)
    return st


def bar_timber(m):
    st = Style("bar_timber", 0.705, -0.205, 0.07, 2.08, 0.05, timber=True)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        cx, cy, r = w / 2, 1.52, 0.165
        joined(m, w, st.y0, st.y1, st.t, 0.10, [(0.36, 0.95, "panel", 2, 0.07)], WOOD) if False else None
        # Stiles and rails round two lower panels, and a wide upper one with a port in it.
        m.box(0, 0.10, st.y0, st.y1, -z, z, WOOD, 0.004)
        m.box(w - 0.10, w, st.y0, st.y1, -z, z, WOOD, 0.004)
        for a, b in ((st.y0, 0.36), (0.93, 1.08), (1.965, st.y1)):
            m.box(0.10, w - 0.10, a, b, -z, z, WOOD, 0.002, "x", "xX")
        mid = w / 2
        m.box(mid - 0.035, mid + 0.035, 0.36, 0.93, -z, z, WOOD, 0.002, "y", "yY")
        panel(m, 0.10, mid - 0.035, 0.36, 0.93, z, WOOD)
        panel(m, mid + 0.035, w - 0.10, 0.36, 0.93, z, WOOD)
        pts = ellipse(cx, cy, r, r, 40 if m.near else 12)
        for s in (1, -1):
            m.frame(0.10, w - 0.10, 1.08, 1.965, [(d, z + h) for d, h in OVOLO] if m.near else [(0, z), (0.019, z - 0.011)], WOOD, s, sharp=False)
            m.holed(0.119, w - 0.119, 1.099, 1.946, pts, (z - 0.011) * s, WOOD, s)
            m.loop(pts, [(0.034, z - 0.011), (0.034, z - 0.004), (0.022, z + 0.003), (0.006, z + 0.001), (0.0, z - 0.008), (0.0, 0.002)], BRIGHT, s)
            if m.near:
                for k in range(8):
                    a = 2 * math.pi * (k + 0.5) / 8
                    m.lathe((cx + math.cos(a) * (r + 0.02), cy + math.sin(a) * (r + 0.02), (z + 0.001) * s), (0, 0, s), [(0.006, 0), (0.005, 0.003), (0, 0.004)], BRIGHT, 8)
            plate(m, 0.015, w - 0.015, 0.085, 0.33, z, s, BRIGHT)
        c = m.vert((cx, cy, 0), (0, 0, 1), (cx, cy), GLASS)
        ring = [m.vert((p[0], p[1], 0), (0, 0, 1), (p[0], p[1]), GLASS) for p in pts]
        for k in range(len(ring)):
            m.tri(c, ring[k], ring[(k + 1) % len(ring)])
        st.holes[part] = [(cx - r * 0.86, cx + r * 0.86, cy - r * 0.86, cy + r * 0.86)]
        pull(m, w - 0.05, 0.92, 1.44, z, 1, 0.014, BRIGHT, 0.06)
        pull(m, w - 0.05, 0.92, 1.44, z, -1, 0.014, BRIGHT, 0.06)
        hinges(m, st.y0, st.y1, z, BRIGHT)
    mirrored_sign(m, st, 1, st.wa / 2 - 0.02, 1.215, 0.34, z - 0.008, 1, 2)
    mirrored_sign(m, st, 2, st.wb / 2 - 0.02, 1.215, 0.36, z - 0.008, 1, 3)
    fixed(m)
    for s in (-1, 1):
        a, b = (0.722, 0.80) if s > 0 else (-0.80, -0.722)
        m.box(a, b, 0, 2.5, -0.27, 0.03, WOODTRIM, 0.004)
        a, b = (0.795, 0.91) if s > 0 else (-0.91, -0.795)
        m.box(a, b, -0.01, 2.5, 0.0, 0.04, WOODTRIM, 0.005)
        m.box(a - 0.006, b + 0.006, -0.01, 0.2, 0.0, 0.055, WOODTRIM, 0.006)
    m.box(-0.93, 0.93, 2.44, 2.565, -0.02, 0.07, WOODTRIM, 0.008, "x")
    m.box(-0.722, 0.722, -0.012, 0.064, -0.27, 0.03, STONE, 0.006, "x")
    m.box(-0.722, 0.722, 2.425, 2.5, -0.27, 0.03, WOODTRIM, 0.004, "x", "xX")
    transom(m, 0.722, 2.145, 2.43, -0.205, WOODTRIM, 2)
    # The name, on a board on brackets over the door's side.
    m.box(1.02, 1.56, 1.62, 1.90, 0.0, 0.022, WOODTRIM, 0.004, "x", "z")
    sign(m, 1.29, 1.76, 0.50, 0.0235, 1, 4)
    lantern(m, -1.12, 2.02, 0.0, 0.16, 1.1)
    mat_(m, -0.36, -0.86)
    return st


def lobby_glass(m):
    st = Style("lobby_glass", 0.735, -0.15, 0.02, 2.09, 0.044)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        joined(m, w, st.y0, st.y1, st.t, 0.058, [(0.27, 2.01, "glass", 1, 0)], ALU)
        st.holes[part] = [(0.058, w - 0.058, 0.27, 2.01)]
        for s in (1, -1):
            pull(m, w - 0.10, 0.78, 1.72, z - 0.015, s, 0.0155, STAINLESS, 0.075)
            plate(m, 0.03, w - 0.03, 0.05, 0.24, z, s, STAINLESS, 0.0015, False)
        n = 6 if m.near else 0
        for k in range(n):
            x = 0.058 + (w - 0.116) * (k + 0.5) / n
            for y in (1.02, 1.52):
                m.rect(x - 0.02, x + 0.02, y - 0.02, y + 0.02, 0.0015, FROST, 1)
    mirrored_sign(m, st, 1, st.wa / 2 - 0.06, 1.28, 0.34, 0.005, 1, 2)
    fixed(m)
    lining(m, 0.747, 2.5, -0.29, -0.01, ALU, 0.052)
    m.box(-0.80, 0.80, -0.012, 0.016, -0.30, 0.02, STAINLESS, 0.004, "x")
    transom(m, 0.747, 2.155, 2.45, -0.15, ALU, 0, GLASS, 0.05, 0.05)
    digits(m, 0.0, 2.30, 0.17, -0.145, 1, GILTDIGIT)
    lightbar(m, -1.0, 1.55, 2.15, 0.002)
    lightbar(m, 1.0, 1.55, 2.15, 0.002)
    # The entry panel.
    m.box(0.90, 1.05, 1.16, 1.36, 0.0, 0.02, STAINLESS, 0.004, "y", "z")
    sign(m, 0.975, 1.26, 0.27, 0.0215, 1, 4)
    mat_(m, -0.42, -1.3, 0.66)
    return st


def house_front(m):
    st = Style("house_front", 0.735, -0.15, 0.03, 2.09, 0.046, split=0.615, timber=True)
    z = st.t / 2
    w = on_leaf(m, st, 1)
    joined(m, w, st.y0, st.y1, st.t, 0.115, [(0.27, 0.80, "panel", 2, 0.095), (0.98, 1.58, "panel", 2, 0.095), (1.69, 1.965, "glass", 2, 0.095)], PAINT)
    half = (w - 0.23 - 0.095) / 2
    st.holes[1] = [(0.115, 0.115 + half, 1.69, 1.965), (w - 0.115 - half, w - 0.115, 1.69, 1.965)]
    for s in (1, -1):
        knob(m, w - 0.058, 1.0, z, s, BRIGHT)
    if m.near:
        # A dead bolt over the knob, the letter plate, a knocker and a spy hole.
        m.lathe((w - 0.058, 1.13, z), (0, 0, 1), [(0.029, 0), (0.028, 0.008), (0.02, 0.013), (0, 0.013)], BRIGHT, 20)
        m.box(w / 2 - 0.14, w / 2 + 0.14, 0.855, 0.925, z, z + 0.005, BRIGHT, 0.002, "x", "z")
        m.box(w / 2 - 0.115, w / 2 + 0.115, 0.87, 0.91, z + 0.005, z + 0.011, BRIGHT, 0.004, "x", "z")
        rose(m, w / 2, 1.50, z, 1, 0.03, BRIGHT)
        ring = [(w / 2 + math.sin(a) * 0.044, 1.452 - math.cos(a) * 0.05, z + 0.02 + 0.004 * math.cos(a)) for a in (2 * math.pi * k / 20 for k in range(21))]
        m.tube(ring, 0.0062, BRIGHT, 8, False)
        m.lathe((w / 2, 1.40, z), (0, 0, 1), [(0.013, 0), (0.012, 0.01), (0, 0.013)], BRIGHT, 12)
        m.lathe((w / 2, 1.605, z), (0, 0, 1), [(0.009, 0), (0.008, 0.004), (0.004, 0.004), (0, 0.002)], BRIGHT, 12)
    hinges(m, st.y0, st.y1, z, BRIGHT)
    plate(m, 0.02, w - 0.02, 0.05, 0.2, z, 1, BRIGHT)
    w = on_leaf(m, st, 2)
    joined(m, w, st.y0, st.y1, st.t, 0.10, [(0.27, 0.80, "panel", 1, 0), (0.98, 1.965, "frost", 1, 0)], PAINT)
    if m.near:   # leading over the glass
        for s in (1, -1):
            for y in (1.226, 1.4725, 1.719):
                m.box(0.105, w - 0.105, y - 0.004, y + 0.004, 0.001 if s > 0 else -0.006, 0.006 if s > 0 else -0.001, DARK, 0.002, "x", "xX")
            m.box(w / 2 - 0.004, w / 2 + 0.004, 0.985, 1.96, 0.001 if s > 0 else -0.006, 0.0062 if s > 0 else -0.001, DARK, 0.002, "y", "yY")
    hinges(m, st.y0, st.y1, z, BRIGHT)
    fixed(m)
    lining(m, 0.747, 2.5, -0.295, 0.046, TRIM, 0.0545)
    m.box(-0.80, 0.80, -0.012, 0.026, -0.30, 0.035, WOODTRIM, 0.006, "x")
    transom(m, 0.747, 2.15, 2.45, -0.15, TRIM, 4)
    # Pilasters over the plain boards on the wall, and a hood on brackets.
    for s in (-1, 1):
        a, b = (0.802, 0.935) if s > 0 else (-0.935, -0.802)
        m.box(a, b, -0.01, 2.60, 0.0, 0.05, TRIM, 0.005)
        m.box(a - 0.008, b + 0.008, -0.01, 0.2, 0.0, 0.064, TRIM, 0.006)
        m.frame(a + 0.024, b - 0.024, 0.28, 2.38, [(0, 0.0505), (0.007, 0.056), (0.015, 0.0505)], TRIM)
        # A scrolled bracket.
        x0, x1 = (0.835, 0.90) if s > 0 else (-0.90, -0.835)
        for y0, y1, d in ((2.55, 2.63, 0.27), (2.47, 2.55, 0.17), (2.39, 2.47, 0.10)):
            m.box(x0, x1, y0, y1, 0.04, d, TRIM, 0.012)
    m.box(-1.02, 1.02, 2.625, 2.685, 0.0, 0.33, TRIM, 0.008, "x")
    m.box(-1.06, 1.06, 2.685, 2.715, 0.0, 0.37, TRIM, 0.008, "x")
    m.box(-0.90, 0.90, 2.50, 2.625, 0.0, 0.055, TRIM, 0.005, "x")
    lantern(m, 1.17, 1.98, 0.0)
    number_plate(m, -1.16, 1.62, 0.0)
    if m.near:
        m.box(-1.012, -0.962, 1.10, 1.20, 0.0, 0.012, BRIGHT, 0.004, "y", "z")
        m.lathe((-0.987, 1.15, 0.012), (0, 0, 1), [(0.012, 0), (0.011, 0.004), (0, 0.006)], RUBBER, 14)
    mat_(m, -0.34, -0.8)
    return st


def house_craftsman(m):
    st = Style("house_craftsman", 0.735, -0.15, 0.03, 2.09, 0.046, split=0.615, timber=True)
    z = st.t / 2
    for part, cols, lites in ((1, 2, 3), (2, 1, 2)):
        w = on_leaf(m, st, part)
        joined(m, w, st.y0, st.y1, st.t, 0.115, [(0.26, 1.42, "flat", cols, 0.10), (1.56, 1.96, "glass", lites, 0.028)], WOOD)
        span = (w - 0.23 - 0.028 * (lites - 1)) / lites
        st.holes[part] = [(0.115, w - 0.115, 1.56, 1.96)]
        # The shelf under the lights, on its blocks.
        m.box(0.06, w - 0.06, 1.505, 1.53, z, z + 0.034, WOOD, 0.004, "x", "z")
        if m.near:
            for k in range(int((w - 0.16) / 0.07)):
                x = 0.09 + k * 0.07
                m.box(x, x + 0.03, 1.478, 1.506, z, z + 0.022, WOOD, 0.003, "y", "zY")
        hinges(m, st.y0, st.y1, z, DARK)
    w = on_leaf(m, st, 1)
    for s in (1, -1):
        plate(m, w - 0.093, w - 0.028, 0.90, 1.18, z, s, DARK, 0.004)
    lever(m, w - 0.06, 1.0, z + 0.004, -1, -1, DARK)
    if m.near:
        m.tube([(w - 0.06, 0.93, z), (w - 0.06, 0.93, z + 0.035), (w - 0.06, 0.96, z + 0.05), (w - 0.06, 1.04, z + 0.05), (w - 0.06, 1.07, z + 0.035), (w - 0.06, 1.07, z)], 0.009, DARK, 10)
        m.lathe((w - 0.06, 1.13, z + 0.004), (0, 0, 1), [(0.02, 0), (0.019, 0.007), (0, 0.008)], DARK, 16)
    fixed(m)
    lining(m, 0.747, 2.5, -0.295, 0.041, WOODTRIM, 0.0545)
    m.box(-0.80, 0.80, -0.012, 0.026, -0.30, 0.035, WOODTRIM, 0.006, "x")
    transom(m, 0.747, 2.15, 2.45, -0.15, WOODTRIM, 5)
    for s in (-1, 1):
        a, b = (0.802, 0.955) if s > 0 else (-0.955, -0.802)
        m.box(a, b, -0.01, 2.52, 0.0, 0.045, WOODTRIM, 0.005)
    m.box(-1.03, 1.03, 2.50, 2.68, 0.0, 0.055, WOODTRIM, 0.006, "x")
    m.box(-1.08, 1.08, 2.68, 2.715, 0.0, 0.10, WOODTRIM, 0.006, "x")
    lantern(m, -1.19, 1.98, 0.0, 0.15, 1.05)
    number_plate(m, 1.18, 1.62, 0.0)
    mat_(m, -0.34, -0.8)
    return st


def apartment(m):
    st = Style("apartment", 0.735, -0.15, 0.02, 2.085, 0.05, timber=True)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        joined(m, w, st.y0, st.y1, st.t, 0.10, [(0.30, 0.78, "panel", 1, 0), (0.92, 1.965, "glass", 1, 0)], PAINT)
        # An iron grille over the glass: stand-ins for what holds it open to sight stay thin.
        st.holes[part] = [(0.10, w - 0.10, 0.92, 1.965)]
        n = 4
        for k in range(n):
            x = 0.10 + (w - 0.20) * (k + 0.5) / n
            m.tube([(x, 0.925, 0.016), (x, 1.96, 0.016)], 0.0055, DARK, 6, False)
        if m.near:
            for y in (1.05, 1.835):
                m.box(0.104, w - 0.104, y - 0.007, y + 0.007, 0.011, 0.021, DARK, 0.002, "x", "xX")
            for y in (0.985, 1.90):
                for k in range(n - 1):
                    x = 0.10 + (w - 0.20) * (k + 1) / n
                    ring = [(x + math.cos(a) * 0.043, y + math.sin(a) * 0.043, 0.016) for a in (2 * math.pi * q / 16 for q in range(17))]
                    m.tube(ring, 0.0045, DARK, 6, False)
        for s in (1, -1):
            plate(m, 0.02, w - 0.02, 0.045, 0.25, z, s, BRIGHT)
        pull(m, w - 0.05, 0.96, 1.34, z, 1, 0.012, BRIGHT)
        plate(m, w - 0.085, w - 0.015, 1.0, 1.3, z, -1, BRIGHT)
        hinges(m, st.y0, st.y1, z, BRIGHT)
        closer(m, w, st.y1, z)
    mirrored_sign(m, st, 2, st.wb / 2, 0.845, 0.16, z + 0.002, 1, 2)
    fixed(m)
    lining(m, 0.747, 2.14, -0.29, -0.06, TRIM, 0.053)
    m.box(-0.80, 0.80, -0.012, 0.016, -0.30, 0.03, STONE, 0.005, "x")
    digits(m, 0.146, 2.235, 0.068, -0.138, 1, GILTDIGIT)      # (inside one pane of the kit's fanlight)
    lantern(m, -1.30, 2.02, 0.0, 0.16, 1.15)
    lantern(m, 1.30, 2.02, 0.0, 0.16, 1.15)
    m.box(1.17, 1.31, 1.30, 1.50, 0.0, 0.018, STAINLESS, 0.004, "y", "z")
    sign(m, 1.24, 1.40, 0.26, 0.0195, 1, 4)
    mat_(m, -0.42, -1.1, 0.6)
    return st


def steel_service(m):
    st = Style("steel_service", 0.735, -0.15, 0.02, 2.09, 0.046)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        if part == 1:
            vx0, vx1, vy0, vy1 = w - 0.30, w - 0.15, 1.28, 1.88
            m.box(0, vx0, st.y0, st.y1, -z, z, STEEL, 0.003, "y", "X")
            m.box(vx1, w, st.y0, st.y1, -z, z, STEEL, 0.003, "y", "x")
            m.box(vx0, vx1, st.y0, vy0, -z, z, STEEL, 0.0, "y", "xX")
            m.box(vx0, vx1, vy1, st.y1, -z, z, STEEL, 0.0, "y", "xX")
            light(m, vx0, vx1, vy0, vy1, z, STEEL, WIRED)
            for s in (1, -1):
                m.frame(vx0 - 0.022, vx1 + 0.022, vy0 - 0.022, vy1 + 0.022, [(0, z), (0, z + 0.004), (0.022, z + 0.006), (0.026, z)], STEEL, s)
            st.holes[1] = [(vx0, vx1, vy0, vy1)]
        else:
            ly0, ly1 = 0.32, 0.72
            m.box(0, w, ly1, st.y1, -z, z, STEEL, 0.003)
            m.box(0, 0.13, st.y0, ly1, -z, z, STEEL, 0.003, "y", "Y")
            m.box(w - 0.13, w, st.y0, ly1, -z, z, STEEL, 0.003, "y", "Y")
            m.box(0.13, w - 0.13, st.y0, ly0, -z, z, STEEL, 0.0, "x", "xX")
            for s in (1, -1):
                m.frame(0.112, w - 0.112, ly0 - 0.018, ly1 + 0.018, [(0, z), (0, z + 0.004), (0.018, z + 0.005), (0.022, z - 0.004)], STEEL, s)
            n = 9
            for q in range(n):
                y = ly0 + (q + 0.5) * (ly1 - ly0) / n
                for s in (1, -1):
                    m.rect(0.13, w - 0.13, y - 0.0225, y + 0.0225, 0.001 * s, DARK, s)
                    if m.near:
                        c = [m.vert((x, yy, zz * s), (0, 0.6, 0.8 * s), (x, yy), STEEL) for x, yy, zz in
                             ((0.13, y - 0.02, z - 0.001), (w - 0.13, y - 0.02, z - 0.001), (w - 0.13, y + 0.017, 0.004), (0.13, y + 0.017, 0.004))]
                        m.quad(*c)
            # The strip over the gap between them.
            m.box(w - 0.02, w + 0.028, st.y0 + 0.01, st.y1 - 0.01, z, z + 0.004, STEEL, 0.001)
        plate(m, 0.02, w - 0.03, 0.04, 0.27, z, 1, STAINLESS, 0.0015)
        pull(m, w - 0.075, 0.92, 1.20, z, 1, 0.0095, STAINLESS, 0.05)
        if m.near:
            m.lathe((w - 0.075, 1.26 if part == 2 else 0.86, z), (0, 0, 1), [(0.02, 0), (0.019, 0.004), (0.012, 0.006), (0, 0.004)], STAINLESS, 16)
        # The bar across the inside.
        m.box(0.05, w - 0.05, 0.98, 1.05, -z - 0.035, -z, STAINLESS, 0.006, "x", "Z")
        m.box(0.12, w - 0.10, 0.995, 1.035, -z - 0.062, -z - 0.03, RUBBER, 0.008, "x")
        hinges(m, st.y0, st.y1, z, STAINLESS)
        closer(m, w, st.y1, z)
    mirrored_sign(m, st, 1, 0.21, 1.60, 0.32, z + 0.002, 1, 0)
    mirrored_sign(m, st, 2, st.wb / 2, 1.62, 0.44, z + 0.002, 1, 1)
    mirrored_sign(m, st, 2, st.wb / 2 - 0.03, 1.36, 0.34, z + 0.002, 1, 2)
    fixed(m)
    lining(m, 0.747, 2.5, -0.27, -0.03, STEELTRIM, 0.053)
    m.box(-0.80, 0.80, -0.012, 0.016, -0.30, 0.02, STAINLESS, 0.004, "x")
    transom(m, 0.747, 2.155, 2.45, -0.15, STEELTRIM, 1, WIRED)
    bulkhead(m, 0.0, 2.80, 0.03)
    # A conduit up to the lamp and a buzzer.
    m.box(0.93, 1.01, 1.12, 1.24, 0.0, 0.035, DARK, 0.006, "y", "z")
    if m.near:
        m.lathe((0.97, 1.18, 0.035), (0, 0, 1), [(0.016, 0), (0.015, 0.006), (0, 0.008)], BRIGHT, 14)
        m.tube([(0.97, 1.24, 0.016), (0.97, 2.72, 0.016), (0.955, 2.785, 0.03), (0.90, 2.80, 0.045), (0.15, 2.80, 0.045)], 0.0095, DARK, 8, False)
    return st


def yard(m):
    st = Style("yard", 0.70, -0.275, 0.08, 2.40, 0.05)
    z = 0.016
    for part in (1, 2):
        w = on_leaf(m, st, part)
        m.box(0, w, st.y0, st.y1, -0.004, 0.004, STEEL, 0.0)
        # An angle frame, a brace, and the sheet's ribs between.
        for a, b in ((0, 0.055), (w - 0.055, w)):
            m.box(a, b, st.y0, st.y1, -0.025, 0.025, STEEL, 0.003)
        for a in (st.y0, 0.86, 1.62, st.y1 - 0.06):
            m.box(0.055, w - 0.055, a, a + 0.06, -0.025, 0.025, STEEL, 0.003, "x", "xX")
        n = 6
        for lo, hi in ((st.y0 + 0.06, 0.86), (0.92, 1.62), (1.68, st.y1 - 0.06)):
            for k in range(n):
                x = 0.055 + (w - 0.11) * (k + 0.5) / n
                for s in (1, -1):
                    if m.near:
                        c = [(x - 0.034, 0.004), (x - 0.018, z), (x + 0.018, z), (x + 0.034, 0.004)]
                        for (xa, za), (xb, zb) in zip(c, c[1:]):
                            l = math.hypot(xb - xa, zb - za)
                            nn = ((za - zb) / l, 0, (xb - xa) / l * s)
                            m.quad(*[m.vert((q, y, h * s), nn, (q, y), STEEL) for q, y, h in ((xa, lo, za), (xb, lo, zb), (xb, hi, zb), (xa, hi, za))])
        for s in (1, -1):
            pull(m, w - 0.028, 1.0, 1.34, 0.025, s, 0.012, DARK, 0.06)
        hinges(m, st.y0, st.y1, 0.025, DARK, 4)
        if m.near:   # the bolt
            m.box(w - 0.26, w - 0.03, 1.50, 1.545, 0.025, 0.036, DARK, 0.002, "x", "z")
            m.tube([(w - 0.30, 1.522, 0.046), (w - 0.01, 1.522, 0.046)], 0.009, DARK, 10)
            m.tube([(w - 0.18, 1.522, 0.046), (w - 0.18, 1.47, 0.058)], 0.007, DARK, 8)
    mirrored_sign(m, st, 1, st.wa / 2, 2.01, 0.50, 0.0275, 1, 0)
    mirrored_sign(m, st, 2, st.wb / 2, 2.01, 0.44, 0.0275, 1, 1)
    mirrored_sign(m, st, 2, st.wb / 2, 1.24, 0.42, 0.018, 1, 2)
    fixed(m)
    for s in (-1, 1):
        a, b = (0.712, 0.80) if s > 0 else (-0.80, -0.712)
        m.box(a, b, 0, 2.5, -0.30, 0.03, STEELTRIM, 0.004)
        a, b = (0.80, 0.90) if s > 0 else (-0.90, -0.80)
        m.box(a, b, -0.01, 2.56, 0.0, 0.012, STEELTRIM, 0.002)
        if m.near:
            for k in range(6):
                m.lathe(((a + b) / 2, 0.16 + k * 0.44, 0.012), (0, 0, 1), [(0.016, 0), (0.016, 0.009), (0, 0.010)], STEELTRIM, 6)
    m.box(-0.712, 0.712, 2.412, 2.5, -0.30, 0.03, STEELTRIM, 0.004, "x", "xX")
    m.box(-0.712, 0.712, -0.012, 0.074, -0.30, 0.03, STEELTRIM, 0.004, "x")
    m.box(-0.80, 0.80, 2.50, 2.56, 0.0, 0.012, STEELTRIM, 0.002, "x", "xX")
    # The roller shutter that comes down over it at night, rolled up into its box: the guides it runs in, its last few
    # slats, and the bar along its foot with its two handles and the lock.
    for s in (-1, 1):
        a, b = (0.905, 0.965) if s > 0 else (-0.965, -0.905)
        m.box(a, b, -0.01, 2.95, 0.0, 0.007, STAINLESS, 0.0)
        m.box(*((0.958, 0.965) if s > 0 else (-0.965, -0.958)), -0.01, 2.95, 0.0, 0.062, STAINLESS, 0.0)
        m.box(a, b, -0.01, 2.95, 0.055, 0.062, STAINLESS, 0.002)
        if m.near:
            for k in range(5):
                m.lathe(((a + b) / 2, 0.25 + k * 0.55, 0.062), (0, 0, 1), [(0.009, 0), (0.007, 0.004), (0, 0.005)], STAINLESS, 8)
    n = 4
    for k in range(n):
        y = 2.60 + k * 0.078
        rows = [(y, 0.020), (y + 0.012, 0.036), (y + 0.039, 0.043), (y + 0.066, 0.036), (y + 0.078, 0.020)] if m.near else [(y, 0.020), (y + 0.039, 0.043), (y + 0.078, 0.020)]
        for (ya, za), (yb, zb) in zip(rows, rows[1:]):
            l = math.hypot(yb - ya, zb - za)
            nn = (0, (za - zb) / l, (yb - ya) / l)
            m.quad(*[m.vert((x, y_, z_), nn, (y_, x), STEEL) for x, y_, z_ in ((-0.93, ya, za), (0.93, ya, za), (0.93, yb, zb), (-0.93, yb, zb))])
    m.box(-0.93, 0.93, 2.545, 2.605, 0.014, 0.050, STAINLESS, 0.004, "x")
    m.box(-0.93, 0.93, 2.528, 2.546, 0.022, 0.042, RUBBER, 0.004, "x")
    if m.near:
        for x in (-0.42, 0.42):
            m.tube([(x - 0.06, 2.578, 0.050), (x - 0.055, 2.575, 0.078), (x + 0.055, 2.575, 0.078), (x + 0.06, 2.578, 0.050)], 0.006, DARK, 8)
        m.box(-0.05, 0.05, 2.553, 2.598, 0.050, 0.058, DARK, 0.002, "x", "z")
    bulkhead(m, 1.22, 2.18, 0.0)
    return st


def inner_panel(m):
    st = Style("inner_panel", 0.70, 0.0, 0.012, 2.135, 0.040, split=0.58, H=2.2, W=0.75, timber=True)
    z = st.t / 2
    for part, cols in ((1, 2), (2, 1)):
        w = on_leaf(m, st, part)
        joined(m, w, st.y0, st.y1, st.t, 0.10, [(0.23, 0.80, "panel", cols, 0.09), (0.96, 2.02, "panel", cols, 0.09)], PAINT)
        hinges(m, st.y0, st.y1, z, BRIGHT)
    w = on_leaf(m, st, 1)
    for s in (1, -1):
        knob(m, w - 0.055, 1.0, z, s, BRIGHT)
    fixed(m)
    lining(m, 0.712, 2.2, -0.08, 0.08, TRIM, 0.038)
    for s in (1, -1):
        casing(m, 0.712, 2.162, 0.08 * s, s, TRIM)
    return st


def inner_veneer(m):
    st = Style("inner_veneer", 0.70, 0.0, 0.012, 2.135, 0.044, split=0.58, H=2.2, W=0.75, timber=True)
    z = st.t / 2
    w = on_leaf(m, st, 1)
    x0, x1, y0, y1 = w - 0.27, w - 0.14, 1.06, 1.95
    m.box(0, x0, st.y0, st.y1, -z, z, WOOD, 0.002, "y", "X")
    m.box(x1, w, st.y0, st.y1, -z, z, WOOD, 0.002, "y", "x")
    m.box(x0, x1, st.y0, y0, -z, z, WOOD, 0.0, "y", "xX")
    m.box(x0, x1, y1, st.y1, -z, z, WOOD, 0.0, "y", "xX")
    light(m, x0, x1, y0, y1, z, WOOD, GLASS, 0.01)
    st.holes[1] = [(x0, x1, y0, y1)]
    for s in (1, -1):
        lever(m, w - 0.06, 1.0, z, s, -1, STAINLESS)
        plate(m, 0.015, w - 0.015, 0.03, 0.22, z, s, STAINLESS, 0.0015)
    hinges(m, st.y0, st.y1, z, STAINLESS)
    closer(m, w, st.y1, z)
    w = on_leaf(m, st, 2)
    m.box(0, w, st.y0, st.y1, -z, z, WOOD, 0.002)
    for s in (1, -1):
        plate(m, 0.015, w - 0.015, 0.03, 0.22, z, s, STAINLESS, 0.0015)
        plate(m, w - 0.09, w - 0.02, 0.95, 1.2, z, s, STAINLESS, 0.0015)
    hinges(m, st.y0, st.y1, z, STAINLESS)
    mirrored_sign(m, st, 2, st.wb / 2, 1.56, 0.30, z + 0.002, 1, 0)
    fixed(m)
    lining(m, 0.712, 2.2, -0.095, 0.095, STEELTRIM, 0.05)
    return st


def inner_swing(m):
    st = Style("inner_swing", 0.70, 0.0, 0.03, 2.10, 0.040, H=2.2, W=0.75, timber=True)
    z = st.t / 2
    for part in (1, 2):
        w = on_leaf(m, st, part)
        cx, cy, r = w / 2, 1.55, 0.14
        pts = ellipse(cx, cy, r, r, 36 if m.near else 12)
        for s in (1, -1):
            m.holed(0.003, w - 0.003, 1.2, st.y1 - 0.003, pts, z * s, STEEL, s)
            m.rect(0.003, w - 0.003, st.y0 + 0.003, 1.2, z * s, STEEL, s)
            m.loop(pts, [(0.028, z), (0.026, z + 0.006), (0.004, z + 0.005), (0.0, z - 0.004), (0.0, 0.002)], RUBBER, s)
            plate(m, 0.01, w - 0.01, 0.045, 0.62, z, s, STAINLESS, 0.0015)
            plate(m, w - 0.13, w - 0.02, 0.98, 1.32, z, s, STAINLESS, 0.0015)
        for a, b, c, d, sk in ((0, 0.004, st.y0, st.y1, ""), (w - 0.004, w, st.y0, st.y1, ""), (0, w, st.y0, st.y0 + 0.004, ""), (0, w, st.y1 - 0.004, st.y1, "")):
            m.box(a, b, c, d, -z, z, STEEL, 0.0015, "y", sk)
        c = m.vert((cx, cy, 0), (0, 0, 1), (cx, cy), GLASS)
        ring = [m.vert((p[0], p[1], 0), (0, 0, 1), (p[0], p[1]), GLASS) for p in pts]
        for k in range(len(ring)):
            m.tri(c, ring[k], ring[(k + 1) % len(ring)])
        st.holes[part] = [(cx - r * 0.86, cx + r * 0.86, cy - r * 0.86, cy + r * 0.86)]
        hinges(m, st.y0, st.y1, z, STAINLESS, 2)
    mirrored_sign(m, st, 1, st.wa / 2 - 0.03, 1.86, 0.40, z + 0.002, 1, 0)
    mirrored_sign(m, st, 2, st.wb / 2 - 0.03, 1.86, 0.40, z + 0.002, -1, 0)
    fixed(m)
    lining(m, 0.712, 2.2, -0.095, 0.095, STEELTRIM, 0.05)
    return st


STYLES = [shop_timber, bar_timber, lobby_glass, house_front, house_craftsman, apartment, steel_service, yard, inner_panel, inner_veneer, inner_swing]


# ---------------------------------------------------------------- shade and files

def shade(m, st, outer):
    """How much of the sky each point has over it, near enough: rays to a hand's length, each leaf by itself."""
    rnd = random.Random(3)
    dirs = []
    for k in range(28):
        z = (k + 0.5) / 28
        a = k * 2.399963
        r = math.sqrt(1 - z)
        dirs.append((r * math.cos(a), r * math.sin(a), math.sqrt(z)))
    out = [1.0] * len(m.v)
    for part in (0, 1, 2):
        tris = [t for t in m.t if (m.v[t[0]][3] >> 5 & 3) == part and (m.v[t[0]][3] & 31) not in LAYER]
        verts = [Vector(v[0]) for v in m.v]
        polys = [tuple(t) for t in tris]
        if part == 0 and outer:
            # The wall round the opening.
            b = len(verts)
            W, H = st.W, st.H
            for x0, x1, y0, y1 in ((-4, -W, -0.1, 5), (W, 4, -0.1, 5), (-W, W, H, 5)):
                verts += [Vector((x0, y0, 0)), Vector((x1, y0, 0)), Vector((x1, y1, 0)), Vector((x0, y1, 0))]
                polys.append((b, b + 1, b + 2, b + 3))
                b += 4
        if not polys:
            continue
        tree = BVHTree.FromPolygons(verts, polys)
        memo = {}
        for i, (p, n, _, info) in enumerate(m.v):
            if (info >> 5 & 3) != part or (info & 31) in LAYER:
                continue
            key = tuple(round(c, 4) for c in p + tuple(n))
            if key not in memo:
                N = Vector(n)
                T = N.cross(Vector((0, 1, 0)) if abs(N.y) < 0.9 else Vector((1, 0, 0))).normalized()
                B = N.cross(T)
                o = Vector(p) + N * 0.0015
                hit = 0.0
                for d in dirs:
                    q = tree.ray_cast(o, T * d[0] + B * d[1] + N * d[2], 0.16)
                    if q[0] is not None:
                        hit += 1 - 0.6 * q[3] / 0.16
                memo[key] = max(0.0, 1 - hit / len(dirs))
            out[i] = memo[key]
    # What stands on a wide flat face shades the face round it, not the whole of it.
    for t in m.t:
        a, b, c = (Vector(m.v[k][0]) for k in t)
        if (b - a).cross(c - a).length * 0.5 > 0.006:
            for k in t:
                out[k] = max(out[k], 0.86)
    return out


def pack(m, ao):
    rows, seen, remap = [], {}, []
    for (p, n, uv, info), a in zip(m.v, ao):
        b = struct.pack("<3f3bB2fI", *p, *(max(-127, min(127, round(c * 127))) for c in n), max(0, min(255, round(a * 255))), *uv, info)
        if b not in seen:
            seen[b] = len(rows)
            rows.append(b)
        remap.append(seen[b])
    solid, clear = [], []
    for t in sorted(m.t, key=lambda t: LAYER.get(m.v[t[0]][3] & 31, 0)):
        q = tuple(remap[k] for k in t)
        if len(set(q)) == 3:
            (clear if (m.v[t[0]][3] & 31) in LAYER else solid).extend(q)
    return b"".join(rows), len(rows), solid, clear


def main():
    os.makedirs(OUT, exist_ok=True)
    vb, ib, index = b"", [], {"styles": []}
    base = 0
    only = [a for a in sys.argv if a.startswith("--only=")]
    for f in STYLES:
        lods = []
        for lod in range(3):
            m = Mesh(lod == 0)
            st = f(m)
            if lod == 0:
                lamps = m.lamps
            if lod == 2:
                kinds = [v[3] & 31 for v in m.v if v[3] >> 5 & 3]
                leaf = max((PAINT, WOOD, STEEL, ALU), key=kinds.count)
                kinds = [v[3] & 31 for v in m.v if not v[3] >> 5 & 3]
                trim = max((TRIM, WOODTRIM, STEELTRIM, ALU), key=kinds.count)
                m = Mesh(False)
                block(m, st, leaf, trim)
            ao = shade(m, st, st.W == 0.8)
            rows, n, solid, clear = pack(m, ao)
            lods.append({"solid": [len(ib), len(solid)], "glass": [len(ib) + len(solid), len(clear)], "baseVertex": base, "vertices": n})
            ib += solid + clear
            vb += rows
            base += n
        index["styles"].append({"name": st.name, "near": lods[0], "far": lods[1], "block": lods[2], "lamps": [[round(c, 3) for c in l] for l in lamps], "inner": 0 if st.W == 0.8 else 1, "hx": st.hx, "hz": st.hz, "y0": st.y0, "y1": st.y1, "thick": st.t,
                                "widthA": round(st.wa, 4), "widthB": round(st.wb, 4), "timber": st.timber,
                                "glazedA": [[round(c, 4) for c in h] for h in st.holes[1]], "glazedB": [[round(c, 4) for c in h] for h in st.holes[2]]})
        print("%-16s near %5d tris, %4d glass; far %4d, %3d; block %3d, %d" % (st.name, *(l[k][1] // 3 for l in lods for k in ("solid", "glass"))))
    index["vertices"], index["indices"] = base, len(ib)
    with open(os.path.join(OUT, "doors.bin"), "wb") as fh:
        fh.write(vb)
        fh.write(np.array(ib, dtype=np.uint32).tobytes())
    with open(os.path.join(OUT, "doors.json"), "w") as fh:
        json.dump(index, fh, indent=1)
    print("doors.bin", os.path.getsize(os.path.join(OUT, "doors.bin")) // 1024, "KB,", base, "vertices")


main()
