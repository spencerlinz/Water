"""Builds the city's window units and shop fronts from nothing: joinery drawn as mouldings run round rectangles, as a
joiner would. No downloads, no Blender:

    python3 -I Tools/build_window_models.py <project root>

Writes Assets/models/window_kit/window_kit.json and .bin (the units' frames, seen from the street and from the room)
and Shaders/Gfx/WindowTable.msl (where each unit's panes are, which the glass shader reads: it draws the bars of what
is too far off to be drawn as shapes, so the two must agree).

A unit's frame: x along the wall to the right seen from outside, y up from the bottom of the opening, z out of the
wall, whose outer face is z = 0 and inner face z = -0.3. Each is made for one opening of `FacadeStyle.styles`, exactly.

A unit is in groups, drawn if the city asks for them (`FacadePiece.options`, `WindowOption`): 0 always; 1-7 what is
over the opening; 8 shutters; 9 a flower box; 10 the sash shut and 11 the same one up; 12 an awning; 13 a sign.
"""
import json
import math
import os
import struct
import sys

import numpy as np

ROOT = os.path.abspath(sys.argv[1])
OUT = os.path.join(ROOT, "Assets", "models", "window_kit")
WALL = 0.30

# Materials (Shaders/Gfx/Windows.msl draws them).
PAINT, STEEL, ALU, STONE, CONCRETE, BRICK, INNER, ACCENT, LOUVRE, CLAY, LEAF, CANVAS, SIGN, PANEL, TILE = range(15)
# Vertex flags: thin bars (left to the glass shader past a few metres) and what is in the room (left out from afar).
FINE, ROOM = 1, 2

SHUT, OPEN, SHUTTERS, FLOWERS, AWNING, SIGNBOARD = 10, 11, 8, 9, 12, 13


class Unit:
    def __init__(self, name, w, h, kind):
        self.name, self.w, self.h, self.kind = name, w, h, kind
        self.lods = [{}, {}]      # group -> [verts, indices]
        self.leaves = []          # the glazed leaves: what the shader's table holds
        self.glass = []           # (group, leaf index, four corners, four plan positions, normal)
        self.group = 0
        self.flags = 0
        self.lod = 0

    # -- faces
    def quad(self, p, mat, ao=1.0, uv=None, n=None):
        """Four corners counter-clockwise seen from the front."""
        p = [np.array(q, float) for q in p]
        if n is None:
            n = np.cross(p[1] - p[0], p[3] - p[0])
            if np.linalg.norm(n) < 1e-10:
                n = np.cross(p[2] - p[1], p[0] - p[1])
            if np.linalg.norm(n) < 1e-10:
                return
        n = np.asarray(n, float)
        if n.ndim == 1:
            n = [n / np.linalg.norm(n)] * 4
        ao = [ao] * 4 if np.isscalar(ao) else ao
        if uv is None:
            uv = [(0, 0), (1, 0), (1, 1), (0, 1)]
        v, idx = self.lods[self.lod].setdefault(self.group, ([], []))
        b = len(v)
        for k in range(4):
            v.append((*p[k], *n[k], *uv[k], ao[k], mat | self.flags << 8))
        idx.extend([b, b + 1, b + 2, b, b + 2, b + 3])

    def box(self, x0, x1, y0, y1, z0, z1, mat, skip="", ao=1.0, lo=None):
        """`skip`: faces left out, of l r b t f k (left, right, bottom, top, front, back). `lo`: ao at the foot."""
        a, c = (ao if lo is None else lo), ao
        w, h, d = x1 - x0, y1 - y0, z1 - z0
        if "f" not in skip:
            self.quad([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], mat, [a, a, c, c], self.uv(x0, y0, w, h))
        if "k" not in skip:
            self.quad([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], mat, [a, a, c, c], self.uv(x0, y0, w, h))
        if "l" not in skip:
            self.quad([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], mat, [a, a, c, c], self.uv(z0, y0, d, h))
        if "r" not in skip:
            self.quad([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], mat, [a, a, c, c], self.uv(z0, y0, d, h))
        if "t" not in skip:
            self.quad([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], mat, c, self.uv(x0, z0, w, d))
        if "b" not in skip:
            self.quad([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], mat, a * 0.7, self.uv(x0, z0, w, d))

    @staticmethod
    def uv(a0, b0, w, h):
        """Metres along the longer side in u, across it in v: the grain runs along u."""
        if w >= h:
            return [(a0, b0), (a0 + w, b0), (a0 + w, b0 + h), (a0, b0 + h)]
        return [(b0, a0), (b0, a0 + w), (b0 + h, a0 + w), (b0 + h, a0)]

    def loft(self, steps, mat, sides="brtl"):
        """A moulding run round a rectangle. `steps`: (rectangle x0 y0 x1 y1, z, ao), each joined to the next by four
        strips. Going inward faces out of the wall; going back faces into the opening."""
        across = 0.0
        faces = []
        for (ra, za, aa), (rb, zb, ab) in zip(steps, steps[1:]):
            ca = [(ra[0], ra[1]), (ra[2], ra[1]), (ra[2], ra[3]), (ra[0], ra[3])]
            cb = [(rb[0], rb[1]), (rb[2], rb[1]), (rb[2], rb[3]), (rb[0], rb[3])]
            step = max(abs(rb[0] - ra[0]), abs(rb[1] - ra[1])) + abs(zb - za)
            for k, side in enumerate("brtl"):
                if side not in sides:
                    continue
                i, j = k, (k + 1) % 4
                ax = 0 if side in "bt" else 1
                u = lambda q: q[ax]
                faces.append((k, step, [(*ca[i], za), (*ca[j], za), (*cb[j], zb), (*cb[i], zb)], [aa, aa, ab, ab],
                              [(u(ca[i]), across), (u(ca[j]), across), (u(cb[j]), across + step), (u(cb[i]), across + step)]))
            across += step
        for k in range(4):
            self.strip([f[1:] for f in faces if f[0] == k], mat)

    def strip(self, faces, mat):
        """Faces of a moulding one after another, (length across, corners, ao, uv): the narrow ones, which are arrises and
        quirks more than faces, take a share of their neighbours' slope, as an arris worn round does. (Left square they
        are a line of black dashes from across a street.)"""
        ns = []
        for _, p, _, _ in faces:
            p = np.array(p, float)
            n = np.cross(p[1] - p[0], p[3] - p[0])
            if np.linalg.norm(n) < 1e-10:
                n = np.cross(p[2] - p[1], p[0] - p[1])
            l = np.linalg.norm(n)
            ns.append(n / l if l > 1e-10 else None)
        for i, (step, p, ao, uv) in enumerate(faces):
            if ns[i] is None:
                continue
            n = ns[i]
            if step < 0.022:
                near = [(ns[j], min(faces[j][0], 0.05)) for j in (i - 1, i + 1) if 0 <= j < len(faces) and ns[j] is not None]
                if near:
                    side = sum(m * l for m, l in near)
                    if np.linalg.norm(side) > 1e-6:
                        n = n * 0.45 + side / np.linalg.norm(side)
                        n = n / np.linalg.norm(n) if np.linalg.norm(n) > 1e-6 else ns[i]
                best = max((max(faces[j][2]) for j in (i - 1, i + 1) if 0 <= j < len(faces)), default=0)
                ao = [max(a, best * 0.8) for a in ao]
            self.quad(p, mat, ao, uv, n)

    def run(self, prof, x0, x1, mat, caps=True, close=False, smooth=False):
        """A profile (y, z, ao), going up its front, back over its top and down its back, run along x."""
        pts = prof + ([prof[0]] if close else [])
        across = 0.0
        faces = []
        for (ya, za, aa), (yb, zb, ab) in zip(pts, pts[1:]):
            step = math.hypot(yb - ya, zb - za)
            faces.append((step, [(x0, ya, za), (x1, ya, za), (x1, yb, zb), (x0, yb, zb)], [aa, aa, ab, ab],
                          [(x0, across), (x1, across), (x1, across + step), (x0, across + step)]))
            across += step
        self.strip(faces, mat)
        if caps:
            y0, z0, _ = prof[0]
            for k in range(1, len(prof) - 1):
                (ya, za, aa), (yb, zb, ab) = prof[k], prof[k + 1]
                a = 0.8
                uv = [(y0, z0), (ya, za), (yb, zb), (yb, zb)]
                self.quad([(x0, y0, z0), (x0, ya, za), (x0, yb, zb), (x0, yb, zb)], mat, a, uv, (-1, 0, 0))
                uv = [(y0, z0), (yb, zb), (ya, za), (ya, za)]
                self.quad([(x1, y0, z0), (x1, yb, zb), (x1, ya, za), (x1, ya, za)], mat, a, uv, (1, 0, 0))

    def bar(self, a, b, hw, zf, zb, mat, xf=None):
        """A glazing bar from a to b (x, y): putty's slope outside, a moulding inside."""
        a, b = np.array(a, float), np.array(b, float)
        d = (b - a) / np.linalg.norm(b - a)
        s = np.array([d[1], -d[0]])     # to its right, going up it
        zm = (zf + zb) / 2
        ring = [(hw, zm), (hw * 0.45, zf), (-hw * 0.45, zf), (-hw, zm), (-hw * 0.6, zb), (hw * 0.6, zb)]
        L = float(np.linalg.norm(b - a))
        for k in range(6):
            (o0, z0), (o1, z1) = ring[k], ring[(k + 1) % 6]
            p = [(*(a + s * o0), z0), (*(b + s * o0), z0), (*(b + s * o1), z1), (*(a + s * o1), z1)]
            if xf:
                p = [xf(q) for q in p]
            self.quad(p, mat, [0.8 if k in (0, 2, 3, 5) else 1.0] * 4, [(0, k * 0.02), (L, k * 0.02), (L, k * 0.02 + 0.02), (0, k * 0.02 + 0.02)])

    # -- glazed leaves
    def leaf(self, r, zf, zb, stile, top, bottom, nx=1, ny=1, mun=0.022, mat=PAINT, tilt=0.0, style="wood"):
        """A frame round panes: a sash, a casement, a fixed light. `tilt`: hung by its middle, let open by an angle."""
        x0, y0, x1, y1 = r
        inner = (x0 + stile, y0 + bottom, x1 - stile, y1 - top)
        zg = (zf + zb) / 2
        xf = None
        if tilt:
            yc, c, s = (y0 + y1) / 2, math.cos(tilt), math.sin(tilt)

            def xf(q):
                dy, dz = q[1] - yc, q[2] - zg
                return (q[0], yc + dy * c - dz * s, zg + dy * s + dz * c)
        if self.lod == 0:
            before = {g: len(v[0]) for g, v in self.lods[0].items()}
            def ins(k):
                return (x0 + stile * k, y0 + bottom * k, x1 - stile * k, y1 - top * k)
            if style == "wood":
                f = [(ins(0), zb, 0.6), (ins(0), zf - 0.004, 0.75), (ins(0.06), zf, 1), (ins(0.72), zf, 1), (ins(0.82), zf - 0.007, 0.85), (ins(1), zg + 0.004, 0.7)]
                k = [(ins(1), zg - 0.004, 0.45), (ins(0.8), zb + 0.006, 0.5), (ins(0.7), zb, 0.5), (ins(0), zb, 0.5)]
            elif style == "steel":
                f = [(ins(0), zb, 0.6), (ins(0), zf, 0.9), (ins(0.55), zf, 1), (ins(1), zg, 0.75)]
                k = [(ins(1), zg, 0.45), (ins(0.55), zb, 0.5), (ins(0), zb, 0.5)]
            else:
                f = [(ins(0), zb, 0.6), (ins(0), zf, 0.9), (ins(0.86), zf, 1), (ins(0.88), zf - 0.012, 0.7), (ins(1), zf - 0.014, 0.8), (ins(1), zg, 0.55)]
                k = [(ins(1), zg, 0.45), (ins(1), zb, 0.5), (ins(0), zb, 0.5)]
            self.loft(f, mat)
            self.loft(k, mat)
            if xf:
                for v in self.lods[0][self.group][0][before.get(self.group, 0):]:
                    pass
                vs = self.lods[0][self.group][0]
                for i in range(before.get(self.group, 0), len(vs)):
                    v = vs[i]
                    p = xf(v[:3])
                    n = (v[3], v[4] * c - v[5] * s, v[4] * s + v[5] * c)
                    vs[i] = (*p, *n, *v[6:])
            old = self.flags
            self.flags |= FINE
            ix0, iy0, ix1, iy1 = inner
            for i in range(1, nx):
                x = ix0 + (ix1 - ix0) * i / nx
                self.bar((x, iy0), (x, iy1), mun / 2, zg + 0.011, zg - 0.012, mat, xf)
            for j in range(1, ny):
                y = iy0 + (iy1 - iy0) * j / ny
                self.bar((ix0, y), (ix1, y), mun / 2, zg + 0.011, zg - 0.012, mat, xf)
            self.flags = old
            self.leaves.append((x0, y0, x1, y1, stile, top, bottom, mun, nx, ny))
            c4 = [(x0, y0, zg), (x1, y0, zg), (x1, y1, zg), (x0, y1, zg)]
            n = (0, 0, 1) if not tilt else (0, -math.sin(tilt), math.cos(tilt))
            self.glass.append((self.group, len(self.leaves) - 1, [xf(q) if xf else q for q in c4], [q[:2] for q in c4], n))

    # -- what the units share
    def room_trim(self, zin, mat=INNER, casing=0.085, stool=True, d=0.03, top=None):
        """The room side: jambs lined back to the inner face of the wall, an architrave round them, a stool and apron."""
        if self.lod:
            return
        w, h = self.w, self.h if top is None else top
        old, self.flags = self.flags, self.flags | ROOM
        y0 = 0.03 if stool else d
        self.loft([((d, y0, w - d, h - d), zin, 0.42), ((d, y0, w - d, h - d), -WALL - 0.002, 0.5)], mat, "rtl" if stool else "brtl")
        c = casing
        z = -WALL
        def o(k):
            return (-c * k + d * (1 - k) * 1.0, y0 if stool else -c * k + d * (1 - k), w + c * k - d * (1 - k), h + c * k - d * (1 - k))
        self.loft([(o(0), z - 0.002, 0.46), (o(0.08), z - 0.014, 0.5), (o(0.5), z - 0.017, 0.5), (o(0.62), z - 0.024, 0.5), (o(0.92), z - 0.026, 0.5), (o(1), z - 0.018, 0.48), (o(1), z, 0.4)],
                  mat, "rtl" if stool else "brtl")
        if stool:
            self.run([(0.004, zin, 0.4), (0.03, zin, 0.4), (0.03, z, 0.5)], 0.0, w, mat, caps=False)
            self.run([(0.03, z, 0.5), (0.03, z - 0.045, 0.55), (0.018, z - 0.056, 0.55), (0.004, z - 0.045, 0.4), (0.004, z, 0.35)], -c - 0.035, w + c + 0.035, mat)
            self.run([(0.004, z, 0.4), (0.004, z - 0.016, 0.4), (-0.075, z - 0.016, 0.46), (-0.085, z - 0.008, 0.44), (-0.085, z, 0.4)], -c, w + c, mat)
        self.flags = old

    def sill(self, mat=STONE, over=0.10, h=0.125, out=0.058, back=-0.10):
        """A stone sill: weathered on top, a drip under its nose."""
        x0, x1 = -over, self.w + over
        if self.lod:
            self.run([(-h, 0.0, 0.7), (-h, out, 0.8), (-0.016, out, 1), (0.0, back, 0.85)], x0, x1, mat, caps=False)
            return
        self.run([(-h, 0.0, 0.5), (-h, out - 0.022, 0.6), (-h + 0.012, out - 0.014, 0.4), (-h, out - 0.006, 0.7), (-h + 0.006, out, 0.9), (-0.026, out, 1),
                  (-0.016, out - 0.008, 1), (0.0, back, 0.75)], x0, x1, mat)

    def head_lintel(self, mat=STONE, h=0.21, over=0.2, out=0.022, key=False):
        w, y = self.w, self.h
        if self.lod:
            self.box(-over, w + over, y, y + h, 0, out, mat, "kb")
            return
        c = 0.01
        self.run([(y, 0.0, 0.6), (y, out - c, 0.7), (y + c, out, 0.9), (y + h - c, out, 1), (y + h, out - c, 1), (y + h, 0, 0.9)], -over, w + over, mat)
        # Its underside over the opening, back to the frame.
        self.quad([(0, y - 0.001, -0.1), (w, y - 0.001, -0.1), (w, y - 0.001, 0), (0, y - 0.001, 0)], mat, [0.4, 0.4, 0.6, 0.6], self.uv(0, 0, w, 0.1))
        if key:
            m, t = w / 2, 0.055
            self.quad([(m - 0.07, y - 0.02, t), (m + 0.07, y - 0.02, t), (m + 0.11, y + h + 0.03, t), (m - 0.11, y + h + 0.03, t)], mat, 1, self.uv(0, 0, 0.2, h))
            self.quad([(m - 0.07, y - 0.02, 0), (m - 0.07, y - 0.02, t), (m - 0.11, y + h + 0.03, t), (m - 0.11, y + h + 0.03, 0)], mat, 0.8, self.uv(0, 0, 0.05, h))
            self.quad([(m + 0.07, y - 0.02, t), (m + 0.07, y - 0.02, 0), (m + 0.11, y + h + 0.03, 0), (m + 0.11, y + h + 0.03, t)], mat, 0.8, self.uv(0, 0, 0.05, h))
            self.quad([(m - 0.11, y + h + 0.03, t), (m + 0.11, y + h + 0.03, t), (m + 0.11, y + h + 0.03, 0), (m - 0.11, y + h + 0.03, 0)], mat, 1, self.uv(0, 0, 0.2, 0.05))
            self.quad([(m - 0.07, y - 0.02, 0), (m + 0.07, y - 0.02, 0), (m + 0.07, y - 0.02, t), (m - 0.07, y - 0.02, t)], mat, 0.5, self.uv(0, 0, 0.14, 0.05))

    def head_arch(self, rise, ring=0.225, out=0.03):
        """A segmental brick arch over the opening, the segment under it filled with a boarded panel."""
        w, y = self.w, self.h
        half = w / 2 + 0.02
        R = (half * half + rise * rise) / (2 * rise)
        cy = y + rise - R
        a1 = math.asin(half / R)
        n = 6 if self.lod else 12
        A = [(-a1 + 2 * a1 * k / n) for k in range(n + 1)]
        inner = [(w / 2 + R * math.sin(a), cy + R * math.cos(a)) for a in A]
        outer = [(w / 2 + (R + ring) * math.sin(a), cy + (R + ring) * math.cos(a)) for a in A]
        for k in range(n):
            (ax, ay), (bx, by), (cx, cy2), (dx, dy) = inner[k], inner[k + 1], outer[k + 1], outer[k]
            s0, s1 = R * (A[k] + a1), R * (A[k + 1] + a1)
            self.quad([(ax, ay, out), (bx, by, out), (cx, cy2, out), (dx, dy, out)], BRICK, 1, [(s0, 0), (s1, 0), (s1, ring), (s0, ring)])
            self.quad([(dx, dy, out), (cx, cy2, out), (cx, cy2, 0), (dx, dy, 0)], BRICK, 1, [(s0, ring), (s1, ring), (s1, ring + out), (s0, ring + out)])
            if not self.lod:
                self.quad([(ax, ay, 0), (bx, by, 0), (bx, by, out), (ax, ay, out)], BRICK, 0.55, [(s0, 0), (s1, 0), (s1, 0.03), (s0, 0.03)])
            # The panel under it.
            self.quad([(ax, y, 0.006), (bx, y, 0.006), (bx, by, 0.006), (ax, ay, 0.006)], PAINT, [0.8, 0.8, 0.55, 0.55], [(ax, 0), (bx, 0), (bx, by - y), (ax, ay - y)])
        for (ix, iy), (ox, oy), s in ((inner[0], outer[0], 1), (inner[-1], outer[-1], -1)):
            p = [(ix, iy, 0), (ix, iy, out), (ox, oy, out), (ox, oy, 0)]
            self.quad(p if s > 0 else [p[1], p[0], p[3], p[2]], BRICK, 0.7, [(0, 0), (0.03, 0), (0.03, ring), (0, ring)])
        if not self.lod:
            self.run([(y - 0.02, 0.0, 0.7), (y - 0.02, 0.016, 0.8), (y + 0.012, 0.022, 1), (y + 0.02, 0.006, 0.9)], 0, w, PAINT, caps=False)

    def head_hood(self, mat=PAINT, h=0.32, out=0.15, over=0.12, brackets=True):
        """A moulded hood on brackets: a frieze, then a cornice stepping out."""
        w, y = self.w, self.h
        x0, x1 = -over, w + over
        t = y + h
        if self.lod:
            self.run([(y, 0.0, 0.7), (y, 0.03, 0.8), (t - 0.14, 0.03, 0.7), (t - 0.05, out, 0.9), (t - 0.02, out, 1), (t, 0, 1)], x0, x1, mat, caps=False)
            return
        self.run([(y, 0.0, 0.6), (y, 0.028, 0.8), (y + 0.03, 0.034, 0.9), (y + 0.036, 0.024, 0.8), (t - 0.15, 0.024, 0.7), (t - 0.145, 0.045, 0.55), (t - 0.115, 0.055, 0.6), (t - 0.10, 0.085, 0.6),
                  (t - 0.075, out - 0.03, 0.65), (t - 0.07, out - 0.01, 0.8), (t - 0.035, out - 0.006, 1), (t - 0.03, out, 1), (t - 0.018, out, 1), (t, 0.0, 1)], x0, x1, mat)
        if brackets:
            for x in (x0 + 0.02, x1 - 0.10):
                self.run([(y - 0.06, 0.0, 0.6), (y - 0.05, 0.035, 0.8), (y + 0.04, 0.045, 0.9), (y + 0.10, 0.075, 0.9), (t - 0.085, 0.10, 0.7)], x, x + 0.08, mat)

    def surround(self, mat=STONE, c=0.13, out=0.03, ears=False):
        """An architrave on the wall round the opening."""
        w, h = self.w, self.h
        def o(k):
            return (-c * k, -0.0, w + c * k, h + c * k)
        if self.lod:
            self.loft([(o(1), 0, 0.8), (o(1), out, 1), (o(0), out, 1)], mat, "rtl")
            return
        self.loft([(o(1), 0, 0.7), (o(1), out + 0.008, 0.9), (o(0.88), out + 0.012, 1), (o(0.78), out, 1), (o(0.4), out, 1), (o(0.38), out - 0.008, 0.9), (o(0.04), out - 0.008, 1), (o(0), out - 0.014, 0.9), (o(0), -0.07, 0.55)], mat, "rtl")


units = []


def unit(name, w, h, kind, build):
    u = Unit(name, w, h, kind)
    for lod in (0, 1):
        u.lod, u.group, u.flags = lod, 0, 0
        build(u)
    units.append(u)
    return u


# ------------------------------------------------------------------------------------------------ timber

def brickmould(u, d=0.05, z0=-0.075, zs=-0.112, mat=PAINT):
    """The moulded frame a sash runs in, set back in a masonry opening."""
    w, h = u.w, u.h
    def o(k):
        return (d * k, d * k * 0.6, w - d * k, h - d * k)
    if u.lod:
        u.loft([(o(0), z0, 0.6), (o(1), z0, 0.7), (o(1), zs, 0.5)], mat)
        return
    u.loft([(o(0), z0 - 0.02, 0.4), (o(0.05), z0, 0.55), (o(0.3), z0 + 0.006, 0.75), (o(0.55), z0 - 0.006, 0.7), (o(0.8), z0 - 0.022, 0.6), (o(1), z0 - 0.024, 0.65), (o(1), zs, 0.45)], mat)


def double_hung(u, r, zs, up, lo, stile=0.045, top=0.05, bottom=0.075, meet=0.034, mun=0.02, split=0.5, lift=0.42, movable=True):
    """Two sashes, the upper outside: the lower one shut (group 10) or up (group 11)."""
    if u.lod:
        return
    x0, y0, x1, y1 = r
    ym = y0 + (y1 - y0) * split
    t = 0.034
    base = u.group
    u.leaf((x0, ym - meet / 2, x1, y1), zs, zs - t, stile, top, meet, *up, mun)
    z2 = zs - t - 0.003
    if movable:
        u.group = SHUT
    u.leaf((x0, y0, x1, ym + meet / 2), z2, z2 - t, stile, meet, bottom, *lo, mun)
    if movable:
        u.group = OPEN
        u.leaf((x0, y0 + lift, x1, ym + meet / 2 + lift), z2, z2 - t, stile, meet, bottom, *lo, mun)
    u.group = base


def subsill(u, z0, z1, y=0.035, mat=PAINT):
    """The timber sill under the sashes, sloping out to the stone."""
    if u.lod:
        return
    u.run([(0.0, z1 + 0.012, 0.5), (0.012, z1 + 0.012, 0.6), (y, z0, 0.5)], 0.02, u.w - 0.02, mat, caps=False)


def shutters(u, sw=0.40):
    u.group = SHUTTERS
    w, h = u.w, u.h
    for x0 in (-sw - 0.135, w + 0.135):
        x1 = x0 + sw
        if u.lod:
            u.box(x0, x1, -0.01, h + 0.02, 0.0, 0.04, ACCENT, "kb")
            continue
        z0, z1 = 0.006, 0.04
        y0, y1 = -0.01, h + 0.02
        u.loft([((x0, y0, x1, y1), z0, 0.5), ((x0, y0, x1, y1), z1, 1)], ACCENT)
        ym = y0 + (y1 - y0) * 0.45
        s, b = 0.055, 0.075
        # Rails and stiles round two louvred panels.
        u.box(x0, x0 + s, y0, y1, z1 - 0.001, z1, ACCENT, "lrbtk")
        u.box(x1 - s, x1, y0, y1, z1 - 0.001, z1, ACCENT, "lrbtk")
        for a, c in ((y0, y0 + b), (ym - b / 2, ym + b / 2), (y1 - b, y1)):
            u.box(x0 + s, x1 - s, a, c, z1 - 0.001, z1, ACCENT, "lrbtk")
        for a, c in ((y0 + b, ym - b / 2), (ym + b / 2, y1 - b)):
            r0, r1 = (x0 + s, a, x1 - s, c), (x0 + s, a, x1 - s, c)
            u.loft([(r0, z1, 0.9), (r1, z1 - 0.016, 0.5)], ACCENT)
            u.quad([(r1[0], a, z1 - 0.016), (r1[2], a, z1 - 0.016), (r1[2], c, z1 - 0.016), (r1[0], c, z1 - 0.016)], LOUVRE, 0.9, [(r1[0], a), (r1[2], a), (r1[2], c), (r1[0], c)])
        # The holdback and hinges.
        for y in (y0 + 0.2, y1 - 0.2):
            hx = x1 - 0.03 if x0 < 0 else x0 - 0.03
            u.box(hx, hx + 0.06, y - 0.012, y + 0.012, z1, z1 + 0.006, STEEL, "k")
    u.group = 0


def flowers(u, seed=3):
    u.group = FLOWERS
    w = u.w
    x0, x1, y0, y1, z0, z1 = 0.0, w, -0.31, -0.13, 0.012, 0.20
    if u.lod:
        u.box(x0, x1, y0, y1, z0, z1, ACCENT, "kb")
        u.box(x0 + 0.02, x1 - 0.02, y1, y1 + 0.14, z0 + 0.02, z1 + 0.03, LEAF, "kb", 0.9)
        u.group = 0
        return
    c = 0.012
    u.loft([((x0 + c, y0, x1 - c, y1), z1 - c, 0.9), ((x0 + c + 0.02, y0 + 0.02, x1 - c - 0.02, y1 - 0.02), z1 - c, 1), ((x0 + c + 0.03, y0 + 0.03, x1 - c - 0.03, y1 - 0.03), z1 - c - 0.006, 0.8)], ACCENT)
    u.quad([(x0 + c + 0.03, y0 + 0.03, z1 - c - 0.006), (x1 - c - 0.03, y0 + 0.03, z1 - c - 0.006), (x1 - c - 0.03, y1 - 0.03, z1 - c - 0.006), (x0 + c + 0.03, y1 - 0.03, z1 - c - 0.006)], ACCENT, 0.9, Unit.uv(0, 0, w, 0.1))
    u.box(x0 + c, x1 - c, y0, y1, z0, z1 - c, ACCENT, "kf", 0.85, 0.7)
    u.run([(y1 - 0.004, 0.0, 0.8), (y1 - 0.004, z1, 0.9), (y1 + 0.012, z1, 1), (y1 + 0.012, z1 - 0.02, 0.9), (y1 - 0.02, z1 - 0.02, 0.3), (y1 - 0.02, 0.03, 0.3)], x0, x1, ACCENT)
    for x in (0.18, w - 0.22):
        u.run([(y0 - 0.12, 0.0, 0.7), (y0 - 0.10, 0.02, 0.8), (y0, 0.14, 0.6), (y0, 0.0, 0.5)], x, x + 0.04, ACCENT)
    rng = np.random.default_rng(seed)
    u.box(x0 + 0.03, x1 - 0.03, y1 - 0.02, y1 + 0.03, 0.03, z1 - 0.03, LEAF, "kb", 0.35)
    for k in range(150):
        # Leaves and blooms: bent slips, some hanging over the front.
        px = rng.uniform(x0 + 0.05, x1 - 0.05)
        hang = rng.random() < 0.38
        pz = rng.uniform(z1 - 0.005, z1 + 0.03) if hang else rng.uniform(z0 + 0.03, z1)
        py = y1 + (0.03 - 0.17 * rng.random() ** 1.7 if hang else 0.17 * rng.random() ** 1.3 * (0.75 + 0.25 * math.sin(px * 11)))
        bloom = rng.random() < (0.22 if hang else 0.42)
        s = rng.uniform(0.024, 0.036) if bloom else rng.uniform(0.036, 0.062)
        if bloom:
            pz += 0.03      # (Toward the light, clear of the leaves.)
        yaw, pitch = rng.uniform(0, 2 * math.pi), rng.uniform(-0.5, 0.9)
        a = np.array([math.cos(yaw), 0.0, math.sin(yaw)])
        b = np.array([-math.sin(yaw) * math.sin(pitch), math.cos(pitch), math.cos(yaw) * math.sin(pitch)])
        p = np.array([px, py, pz])
        q = [p - b * s, p + a * s * 0.6, p + b * s, p - a * s * 0.6]
        tone = rng.random()
        uv = [(k + (0.5 if bloom else 0.0), tone)] * 4
        n = np.array([0.3 * a[0], 0.8, 0.6])
        u.quad(q, LEAF, 0.6 + 0.4 * tone, uv, n)
        u.quad([q[0], q[3], q[2], q[1]], LEAF, 0.6 + 0.4 * tone, uv, n)
    u.group = 0


def house(u, up, lo, split=0.5):
    w, h = u.w, u.h
    # Flat casing boards on the siding, a drip cap over them, a sill with horns.
    c = 0.105
    if u.lod:
        u.loft([((-c, 0, w + c, h + c), 0, 0.8), ((-c, 0, w + c, h + c), 0.026, 1), ((0.03, 0, w - 0.03, h - 0.03), 0.026, 1), ((0.03, 0, w - 0.03, h - 0.03), -0.04, 0.6)], PAINT, "rtl")
        u.box(-c - 0.03, w + c + 0.03, -0.05, 0.0, 0, 0.07, PAINT, "kb")
    else:
        u.box(-c, 0.012, 0.0, h - 0.012, 0, 0.026, PAINT, "kbt", 1, 0.85)
        u.box(w - 0.012, w + c, 0.0, h - 0.012, 0, 0.026, PAINT, "kbt", 1, 0.85)
        u.box(-c - 0.02, w + c + 0.02, h - 0.012, h + c + 0.02, 0, 0.032, PAINT, "k", 1)
        u.run([(h + c + 0.02, 0.0, 0.6), (h + c + 0.02, 0.045, 0.8), (h + c + 0.034, 0.055, 1), (h + c + 0.045, 0.05, 1), (h + c + 0.055, 0.0, 0.9)], -c - 0.035, w + c + 0.035, PAINT)
        u.run([(-0.045, 0.0, 0.6), (-0.045, 0.062, 0.8), (-0.008, 0.072, 1), (0.004, 0.066, 1), (0.03, -0.045, 0.6)], -c - 0.03, w + c + 0.03, PAINT)
        u.box(-c, w + c, -0.12, -0.045, 0, 0.02, PAINT, "k", 0.75, 0.9)
        # The jambs, back from the casing to the sashes.
        r = (0.012, 0.0, w - 0.012, h - 0.012)
        u.loft([(r, 0.026, 0.9), (r, -0.02, 0.6), ((0.03, 0.03, w - 0.03, h - 0.03), -0.022, 0.6), ((0.03, 0.03, w - 0.03, h - 0.03), -0.045, 0.45)], PAINT, "rtl")
    if up == "slide":
        z = -0.045
        if not u.lod:
            m = w / 2
            u.leaf((0.03, 0.03, m + 0.02, h - 0.03), z, z - 0.028, 0.034, 0.034, 0.04, 1, 1, 0.02, ALU, style="alu")
            u.group = SHUT
            u.leaf((m - 0.02, 0.03, w - 0.03, h - 0.03), z - 0.031, z - 0.059, 0.034, 0.034, 0.04, 1, 1, 0.02, ALU, style="alu")
            u.group = OPEN
            u.leaf((m - 0.38, 0.03, w - 0.39, h - 0.03), z - 0.031, z - 0.059, 0.034, 0.034, 0.04, 1, 1, 0.02, ALU, style="alu")
            u.group = 0
    else:
        double_hung(u, (0.03, 0.03, w - 0.03, h - 0.03), -0.045, up, lo, stile=0.042, top=0.045, bottom=0.07, split=split, lift=0.36)
    u.room_trim(-0.118)
    shutters(u)
    flowers(u)


unit("house66", 1.3, 1.4, 1, lambda u: house(u, (3, 2), (3, 2)))
unit("house31", 1.3, 1.4, 1, lambda u: house(u, (4, 1), (1, 1), 0.56))
unit("houseSlide", 1.3, 1.4, 1, lambda u: house(u, "slide", None))


def masonry_heads(u, rise):
    """What can be over a masonry opening: 1 a brick arch, 2 a stone lintel, 3 the same with a keystone, 4 a hood."""
    u.group = 1
    u.head_arch(rise)
    u.group = 2
    u.head_lintel()
    u.group = 3
    u.head_lintel(h=0.24, over=0.16, out=0.03, key=True)
    u.group = 4
    u.head_hood()
    u.group = 5
    u.surround(STONE, 0.12, 0.028)
    u.group = 0


def apartment(u, up, lo):
    w, h = u.w, u.h
    u.sill()
    brickmould(u)
    double_hung(u, (0.05, 0.03, w - 0.05, h - 0.05), -0.112, up, lo)
    subsill(u, -0.115, -0.075)
    u.room_trim(-0.186)
    masonry_heads(u, 0.15)


unit("apt22", 1.3, 1.5, 0, lambda u: apartment(u, (2, 1), (2, 1)))
unit("apt66", 1.3, 1.5, 0, lambda u: apartment(u, (3, 2), (3, 2)))
unit("apt11", 1.3, 1.5, 0, lambda u: apartment(u, (1, 1), (1, 1)))


def mullion(u, x0, x1, z0=-0.075, zb=-0.186, mat=PAINT):
    w, h = u.w, u.h
    if u.lod:
        u.box(x0, x1, 0.02, h - 0.03, zb, z0, mat, "bt", 0.8)
        return
    m = (x0 + x1) / 2
    u.box(x0, x1, 0.02, h - 0.04, zb, z0 - 0.012, mat, "bt", 0.7)
    # A fluted face on it.
    k = (x1 - x0) * 0.32
    u.run_v([(x0 + 0.004, z0 - 0.012, 0.7), (m - k, z0, 0.9), (m - k * 0.4, z0 + 0.004, 1), (m, z0 - 0.004, 0.8), (m + k * 0.4, z0 + 0.004, 1), (m + k, z0, 0.9), (x1 - 0.004, z0 - 0.012, 0.7)], 0.03, h - 0.045, mat)


def run_v(self, prof, y0, y1, mat):
    """A profile (x, z, ao), left to right across its front, run up y."""
    across = 0.0
    for (xa, za, aa), (xb, zb, ab) in zip(prof, prof[1:]):
        step = math.hypot(xb - xa, zb - za)
        self.quad([(xa, y0, za), (xb, y0, zb), (xb, y1, zb), (xa, y1, za)], mat, [aa, ab, ab, aa],
                  [(y0, across), (y0, across + step), (y1, across + step), (y1, across)])
        across += step


Unit.run_v = run_v


def shop_upper(u, bays, grids, split=0.5):
    """The upper floors over a shop: one opening, two or three tall sashes with mullions between."""
    w, h = u.w, u.h
    u.sill(over=0.12)
    brickmould(u)
    e = 0.05
    m = 0.10
    inner = w - 2 * e - m * (len(bays) - 1)
    x = e
    for k, f in enumerate(bays):
        bw = inner * f / sum(bays)
        up, lo = grids[k]
        if up is None:
            if not u.lod:
                u.leaf((x, 0.03, x + bw, h - e), -0.115, -0.155, 0.05, 0.05, 0.085, *lo, 0.022)
        else:
            double_hung(u, (x, 0.03, x + bw, h - e), -0.112, up, lo, split=split, lift=0.62, movable=k == 0)
        if k < len(bays) - 1:
            mullion(u, x + bw - 0.004, x + bw + m + 0.004)
        x += bw + m
    subsill(u, -0.115, -0.075)
    u.room_trim(-0.186)
    masonry_heads(u, 0.24)


unit("shopPair", 2.6, 2.5, 0, lambda u: shop_upper(u, [1, 1], [((1, 1), (1, 1)), ((1, 1), (1, 1))]))
unit("shopTriple", 2.6, 2.5, 0, lambda u: shop_upper(u, [0.62, 1.4, 0.62], [((1, 1), (1, 1)), (None, (1, 1)), ((1, 1), (1, 1))]))
unit("shopPair22", 2.6, 2.5, 0, lambda u: shop_upper(u, [1, 1], [((2, 2), (2, 2)), ((2, 2), (2, 2))]))


# ------------------------------------------------------------------------------------------------ metal

def metal_frame(u, mat, d=0.035, zf=-0.10, zb=-0.17, sill=CONCRETE):
    w, h = u.w, u.h
    if sill is not None:
        u.sill(sill, over=0.06, h=0.09, out=0.05, back=-0.12)
    r0, r1 = (0, 0, w, h), (d, d, w - d, h - d)
    if u.lod:
        u.loft([(r0, zf, 0.6), (r1, zf, 0.7)], mat)
        return
    u.loft([(r0, zf - 0.01, 0.4), (r0, zf, 0.55), (r1, zf, 0.75), (r1, zb, 0.45), (r0, zb, 0.4)], mat)


def office_slide(u):
    w, h = u.w, u.h
    metal_frame(u, ALU)
    # Two sliding panels over a row of fixed lights.
    y = 0.50
    if not u.lod:
        u.box(0.035, w - 0.035, y - 0.025, y + 0.025, -0.165, -0.10, ALU, "lr", 0.8)
        m = w / 2
        u.leaf((0.035, 0.035, w - 0.035, y - 0.025), -0.118, -0.146, 0.022, 0.022, 0.022, 2, 1, 0.045, ALU, style="alu")
        u.leaf((0.035, y + 0.025, m + 0.024, h - 0.035), -0.106, -0.132, 0.042, 0.042, 0.05, 1, 1, 0.02, ALU, style="alu")
        u.group = SHUT
        u.leaf((m - 0.024, y + 0.025, w - 0.035, h - 0.035), -0.135, -0.161, 0.042, 0.042, 0.05, 1, 1, 0.02, ALU, style="alu")
        u.group = OPEN
        u.leaf((m - 0.50, y + 0.025, w - 0.51, h - 0.035), -0.135, -0.161, 0.042, 0.042, 0.05, 1, 1, 0.02, ALU, style="alu")
        u.group = 0
    u.room_trim(-0.17, casing=0.05)
    office_heads(u)


def office_heads(u):
    u.group = 2
    u.head_lintel(CONCRETE, h=0.16, over=0.1, out=0.03)
    u.group = 6
    # A sunshade: a thin concrete eyebrow over the window.
    y = u.h + 0.05
    u.run([(y, 0.0, 0.5), (y, 0.30, 0.8), (y + 0.012, 0.31, 1), (y + 0.075, 0.31, 1), (y + 0.10, 0.0, 1)], -0.14, u.w + 0.14, CONCRETE, caps=True)
    u.group = 5
    u.surround(CONCRETE, 0.10, 0.03)
    u.group = 0


def office_hopper(u):
    w, h = u.w, u.h
    metal_frame(u, ALU)
    y = 0.52
    if not u.lod:
        u.box(0.035, w - 0.035, y - 0.03, y + 0.03, -0.165, -0.10, ALU, "lr", 0.8)
        u.box(w / 2 - 0.025, w / 2 + 0.025, y + 0.03, h - 0.035, -0.165, -0.10, ALU, "bt", 0.8)
        u.box(w / 2 - 0.025, w / 2 + 0.025, 0.035, y - 0.03, -0.165, -0.10, ALU, "bt", 0.8)
        for a, b in ((0.035, w / 2 - 0.025), (w / 2 + 0.025, w - 0.035)):
            u.leaf((a, y + 0.03, b, h - 0.035), -0.118, -0.146, 0.02, 0.02, 0.02, 1, 1, 0.02, ALU, style="alu")
            u.group = SHUT
            u.leaf((a, 0.035, b, y - 0.03), -0.112, -0.146, 0.034, 0.034, 0.034, 1, 1, 0.02, ALU, style="alu")
            u.group = OPEN
            u.leaf((a, 0.035, b, y - 0.03), -0.112, -0.146, 0.034, 0.034, 0.034, 1, 1, 0.02, ALU, tilt=-0.42 if a < 0.1 else 0.0, style="alu")
            u.group = 0
    u.room_trim(-0.17, casing=0.05)
    office_heads(u)


unit("officeSlide", 1.8, 1.8, 2, office_slide)
unit("officeHopper", 1.8, 1.8, 2, office_hopper)


def factory(u, cols, rows, vc, vr, heads=True):
    """A steel sash of small panes with a pivoted vent in the middle: `vc` columns, `vr` rows of it."""
    w, h = u.w, u.h
    d = 0.03
    metal_frame(u, STEEL, d, -0.10, -0.15)
    if not u.lod:
        cw, ch = (w - 2 * d) / cols, (h - 2 * d) / rows
        X = lambda i: d + cw * i
        Y = lambda j: d + ch * j
        s, m = 0.013, 0.026
        kw = dict(mat=STEEL, style="steel")
        zf, zb = -0.112, -0.138
        a, b = vc
        p, q = vr
        u.leaf((X(0), Y(0), X(a), Y(rows)), zf, zb, s, s, s, a, rows, m, **kw)
        u.leaf((X(b), Y(0), X(cols), Y(rows)), zf, zb, s, s, s, cols - b, rows, m, **kw)
        if p > 0:
            u.leaf((X(a), Y(0), X(b), Y(p)), zf, zb, s, s, s, b - a, p, m, **kw)
        if q < rows:
            u.leaf((X(a), Y(q), X(b), Y(rows)), zf, zb, s, s, s, b - a, rows - q, m, **kw)
        u.group = SHUT
        u.leaf((X(a), Y(p), X(b), Y(q)), zf + 0.008, zb + 0.004, 0.026, 0.026, 0.026, b - a, q - p, m, **kw)
        u.group = OPEN
        u.leaf((X(a), Y(p), X(b), Y(q)), zf + 0.008, zb + 0.004, 0.026, 0.026, 0.026, b - a, q - p, m, tilt=-0.5, **kw)
        u.group = 0
    if not u.lod:
        old, u.flags = u.flags, ROOM
        # Bare to the wall inside: only a concrete stool.
        u.run([(0.0, -0.15, 0.4), (0.02, -0.15, 0.4), (0.02, -WALL - 0.03, 0.5), (-0.05, -WALL - 0.03, 0.45), (-0.05, -WALL, 0.4)], 0.0, w, CONCRETE, caps=True)
        u.flags = old
    u.group = 2
    u.head_lintel(CONCRETE, h=0.24, over=0.24, out=0.03)
    u.group = 5
    u.surround(CONCRETE, 0.16, 0.035)
    u.group = 1
    u.head_arch(0.2)
    u.group = 0


unit("officeSteel", 1.8, 1.8, 3, lambda u: factory(u, 4, 5, (1, 3), (1, 3)))
unit("whSteel", 2.4, 1.4, 3, lambda u: factory(u, 6, 4, (2, 4), (1, 3)))
unit("whSteel5", 2.4, 1.4, 3, lambda u: factory(u, 5, 3, (1, 4), (0, 2)))


# ------------------------------------------------------------------------------------------------ stone buildings

def stone_heads(u):
    u.group = 1
    u.head_arch(0.18, 0.26)
    u.group = 3
    u.head_lintel(h=0.28, over=0.2, out=0.035, key=True)
    u.group = 4
    u.surround(STONE, 0.15, 0.04)
    y = u.h
    u.h = y + 0.15
    u.head_hood(STONE, h=0.42, out=0.24, over=0.17, brackets=True)
    u.h = y
    u.group = 7
    # The same under a pediment.
    u.surround(STONE, 0.15, 0.04)
    u.h = y + 0.15
    u.head_hood(STONE, h=0.30, out=0.16, over=0.17, brackets=True)
    u.h = y
    x0, x1, yb = -0.17, u.w + 0.17, y + 0.45
    m, t = u.w / 2, yb + 0.30
    u.quad([(x0 + 0.05, yb, 0.05), (x1 - 0.05, yb, 0.05), (m, t - 0.03, 0.05), (m, t - 0.03, 0.05)], STONE, 0.75, [(0, 0), (1.6, 0), (0.8, 0.3), (0.8, 0.3)], (0, 0, 1))
    for (ax, ay), (bx, by) in (((x0 - 0.02, yb), (m, t)), ((m, t), (x1 + 0.02, yb))):
        k = 0.065
        u.quad([(ax, ay - 0.0, 0.17), (bx, by - 0.0, 0.17), (bx, by + k, 0.17), (ax, ay + k, 0.17)], STONE, 1, [(0, 0), (1, 0), (1, k), (0, k)], (0, 0, 1))
        u.quad([(ax, ay + k, 0.17), (bx, by + k, 0.17), (bx, by + k, 0.0), (ax, ay + k, 0.0)], STONE, 1, [(0, 0), (1, 0), (1, 0.17), (0, 0.17)])
        u.quad([(ax, ay, 0.0), (bx, by, 0.0), (bx, by, 0.17), (ax, ay, 0.17)], STONE, 0.45, [(0, 0), (1, 0), (1, 0.17), (0, 0.17)])
    u.group = 0


def tall(u, up, lo, split):
    w, h = u.w, u.h
    u.sill(over=0.17, h=0.15, out=0.075)
    brickmould(u)
    double_hung(u, (0.05, 0.03, w - 0.05, h - 0.05), -0.112, up, lo, split=split, lift=0.5)
    subsill(u, -0.115, -0.075)
    u.room_trim(-0.186, casing=0.12)
    stone_heads(u)


def casement(u):
    """A pair of tall casements under a fixed light."""
    w, h = u.w, u.h
    u.sill(over=0.17, h=0.15, out=0.075)
    brickmould(u)
    y = h - 0.62
    if not u.lod:
        u.run([(y - 0.04, -0.186, 0.5), (y - 0.04, -0.098, 0.6), (y - 0.01, -0.085, 0.9), (y + 0.025, -0.09, 1), (y + 0.04, -0.11, 0.9), (y + 0.04, -0.186, 0.5)], 0.045, w - 0.045, PAINT, caps=False, close=True)
        m = w / 2
        u.leaf((0.05, y + 0.04, w - 0.05, h - 0.05), -0.118, -0.155, 0.045, 0.045, 0.045, 4, 1, 0.022)
        u.leaf((0.05, 0.03, m, y - 0.04), -0.118, -0.158, 0.05, 0.05, 0.09, 2, 3, 0.022)
        u.leaf((m, 0.03, w - 0.05, y - 0.04), -0.118, -0.158, 0.05, 0.05, 0.09, 2, 3, 0.022)
        u.box(m - 0.018, m + 0.018, 0.03, y - 0.04, -0.118, -0.108, PAINT, "kbt", 0.95)
    subsill(u, -0.115, -0.075)
    u.room_trim(-0.186, casing=0.12)
    stone_heads(u)


unit("tall69", 1.4, 2.2, 0, lambda u: tall(u, (3, 2), (3, 3), 0.58))
unit("tall22", 1.4, 2.2, 0, lambda u: tall(u, (2, 1), (2, 1), 0.5))
unit("tallCasement", 1.4, 2.2, 0, casement)


# ------------------------------------------------------------------------------------------------ glassy buildings

def curtain(u, grid_y, spandrel=0.0, vent=False):
    """Aluminium framing with one tall light, a spandrel panel where the floor slab is."""
    w, h = u.w, u.h
    d = 0.05
    top = h - spandrel
    r0, r1 = (0, 0, w, h), (d, d, w - d, h - d)
    if u.lod:
        u.loft([(r0, 0.02, 1), (r1, 0.02, 1), (r1, -0.1, 0.6)], ALU)
    else:
        u.loft([(r0, 0.0, 0.8), (r0, 0.022, 1), ((d * 0.35, d * 0.35, w - d * 0.35, h - d * 0.35), 0.03, 1), ((d * 0.65, d * 0.65, w - d * 0.65, h - d * 0.65), 0.03, 1), (r1, 0.02, 0.95), (r1, -0.10, 0.6), (r0, -0.10, 0.45)], ALU)
    if spandrel:
        u.box(d, w - d, top - d, h - d, -0.09, -0.075, PANEL, "klrb", 0.8)
        if not u.lod:
            u.box(d, w - d, top - d - 0.03, top - d + 0.02, -0.10, 0.012, ALU, "lr", 0.85)
    if not u.lod:
        y1 = top - d - (0.03 if spandrel else 0)
        if grid_y:
            u.box(d, w - d, grid_y - 0.025, grid_y + 0.025, -0.10, 0.012, ALU, "lr", 0.85)
            u.leaf((d, d, w - d, grid_y - 0.025), -0.045, -0.075, 0.014, 0.014, 0.014, 1, 1, 0.02, ALU, style="alu")
            u.leaf((d, grid_y + 0.025, w - d, y1), -0.045, -0.075, 0.014, 0.014, 0.014, 1, 1, 0.02, ALU, style="alu")
        else:
            u.leaf((d, d, w - d, y1), -0.045, -0.075, 0.014, 0.014, 0.014, 1, 1, 0.02, ALU, style="alu")
        old, u.flags = u.flags, u.flags | ROOM
        r = (0.004, 0.004, w - 0.004, top - 0.02)
        u.loft([(r, -0.10, 0.4), (r, -WALL - 0.004, 0.5)], ALU)
        u.flags = old


unit("ribbon", 1.5, 1.7, 4, lambda u: curtain(u, 0))
unit("curtain", 1.42, 3.0, 4, lambda u: curtain(u, 0, 0.32))
unit("condo", 1.88, 2.85, 4, lambda u: curtain(u, 0.62, 0.32))


# ------------------------------------------------------------------------------------------------ shop fronts

def awning(u):
    u.group = AWNING
    w, h = u.w, u.h
    x0, x1 = -0.10, w + 0.10
    # (Wound most of the way in, over anyone's head: it is no more than looks, so it must not hide who stands by the wall
    # from a window above.)
    yt, zt, yf, zf, drop = h + 0.46, 0.03, h + 0.19, 0.34, 0.19
    uv = lambda x, v: (x, v)
    n = 1 if u.lod else 12
    for k in range(n):
        a, b = x0 + (x1 - x0) * k / n, x0 + (x1 - x0) * (k + 1) / n
        u.quad([(a, yf, zf), (b, yf, zf), (b, yt, zt), (a, yt, zt)], CANVAS, 1, [uv(a, 0), uv(b, 0), uv(b, 0.62), uv(a, 0.62)])
        u.quad([(b, yf - 0.008, zf - 0.01), (a, yf - 0.008, zf - 0.01), (a, yt - 0.012, zt), (b, yt - 0.012, zt)], CANVAS, 0.6, [uv(b, 2), uv(a, 2), uv(a, 2.62), uv(b, 2.62)])
        # The valance, scalloped.
        m = (a + b) / 2
        lo = yf - drop
        if u.lod:
            u.quad([(a, lo, zf), (b, lo, zf), (b, yf, zf), (a, yf, zf)], CANVAS, 1, [uv(a, 1 - drop), uv(b, 1 - drop), uv(b, 1), uv(a, 1)])
            continue
        up = lo + 0.045
        for (p, q, r, s) in (((a, up), (m, lo), (m, yf), (a, yf)), ((m, lo), (b, up), (b, yf), (m, yf))):
            g = [p, q, r, s]
            wob = lambda x: 0.006 * math.sin(x * 9.0)
            pts = [(x, y, zf + (wob(x) if y < yf else 0)) for x, y in g]
            t = [uv(x, 1 - (yf - y)) for x, y in g]
            u.quad(pts, CANVAS, 1, t)
            u.quad([pts[1], pts[0], pts[3], pts[2]], CANVAS, 0.6, [t[1], t[0], t[3], t[2]])
    if not u.lod:
        for x, s in ((x0, 1), (x1, -1)):
            p = [(x, yf - drop * 0.7, zf), (x, yf, zf), (x, yt, zt), (x, yf - drop * 0.7, zt)]
            uvs = [(x, 1.0), (x, 1.0), (x, 1.0), (x, 1.0)]
            u.quad(p if s > 0 else p[::-1], CANVAS, 0.8, uvs)
            u.quad(p[::-1] if s > 0 else p, CANVAS, 0.6, uvs)
            u.box(x - 0.01 * (s < 0), x + 0.01 * (s > 0), yf - 0.02, yf, zt, zf, STEEL, "", 0.6)
        u.run([(yt - 0.02, 0.0, 0.8), (yt - 0.02, 0.05, 0.9), (yt + 0.05, 0.05, 1), (yt + 0.07, 0.0, 1)], x0 - 0.03, x1 + 0.03, ACCENT)
    u.group = 0


def signboard(u):
    u.group = SIGNBOARD
    w, h = u.w, u.h
    x0, x1, y0, y1 = -0.14, w + 0.14, h + 0.14, h + 0.60
    z = 0.085
    if u.lod:
        u.quad([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], SIGN, 1, [(0, 0), (1, 0), (1, 1), (0, 1)])
        u.box(x0, x1, y0, y1, 0.0, z, ACCENT, "kf")
        u.group = 0
        return
    f = 0.035
    r = lambda k: (x0 + f * k, y0 + f * k, x1 - f * k, y1 - f * k)
    u.loft([(r(0), 0.0, 0.7), (r(0), z + 0.006, 1), (r(0.25), z + 0.016, 1), (r(0.6), z + 0.014, 1), (r(1), z, 0.8)], ACCENT)
    a, b, c, d = r(1)
    u.quad([(a, b, z), (c, b, z), (c, d, z), (a, d, z)], SIGN, [0.9, 0.9, 0.75, 0.75], [(0, 0), (1, 0), (1, 1), (0, 1)])
    # Gooseneck lamps over it.
    for x in (w * 0.25, w * 0.75):
        u.box(x - 0.008, x + 0.008, y1 + 0.055, y1 + 0.071, 0.0, 0.26, STEEL, "k", 0.9)
        u.box(x - 0.008, x + 0.008, y1 + 0.0, y1 + 0.06, 0.244, 0.26, STEEL, "", 0.9)
        u.run([(y1 - 0.045, 0.20, 0.5), (y1 - 0.045, 0.31, 0.8), (y1 + 0.01, 0.275, 1), (y1 + 0.01, 0.23, 1)], x - 0.055, x + 0.055, ACCENT, close=True)
    u.group = 0


def shop(u, mat, lights, slim):
    """A shop front, floor to fascia: a panelled riser, plate glass either side of a mullion, a row of small lights over
    a transom, pilasters. It takes in the frame the city's shots meet (`Planner.storefront`)."""
    w, h = u.w, u.h
    f = 0.075
    t0, t1 = h - 0.66, h - 0.58
    foot = -0.485
    r0, r1 = (0, 0, w, h), (f, f, w - f, h - f)
    if u.lod:
        u.loft([(r0, 0.024, 0.9), (r1, 0.024, 1), (r1, -0.09, 0.6)], mat)
        u.box(-0.06, w + 0.06, foot, 0.0, 0.0, 0.055, mat, "kb", 0.9)
        u.box(f, w - f, t0, t1, -0.14, -0.01, mat, "lrk", 0.9)
        u.box(w / 2 - 0.032, w / 2 + 0.032, f, t0, -0.14, -0.035, mat, "btk", 0.9)
    else:
        rk = lambda k: (f * k, f * k, w - f * k, h - f * k)
        u.loft([(rk(0), 0.0, 0.7), (rk(0), 0.024, 0.95), (rk(0.2), 0.03, 1), (rk(0.6), 0.026, 1), (rk(0.8), 0.012, 0.85), (rk(1), 0.008, 0.85), (rk(1), -0.075, 0.55)], mat)
        # The transom bar: a small cornice of its own.
        u.run([(t0, -0.14, 0.5), (t0, -0.02, 0.6), (t0 + 0.02, -0.012, 0.8), (t0 + 0.03, 0.006, 0.9), (t1 - 0.012, 0.012, 1), (t1, 0.0, 1), (t1 + 0.004, -0.14, 0.7)], f - 0.004, w - f + 0.004, mat, caps=False, close=True)
        m = w / 2
        u.box(m - 0.032, m + 0.032, f, t0, -0.14, -0.05, mat, "bt", 0.8)
        u.run_v([(m - 0.032, -0.05, 0.8), (m - 0.02, -0.036, 1), (m + 0.02, -0.036, 1), (m + 0.032, -0.05, 0.8)], f, t0, mat)
        zf, zb = -0.076, -0.104
        u.leaf((f, f, m - 0.032, t0), zf, zb, 0.018, 0.018, 0.03, 1, 1, 0.02, mat)
        u.leaf((m + 0.032, f, w - f, t0), zf, zb, 0.018, 0.018, 0.03, 1, 1, 0.02, mat)
        u.leaf((f, t1, w - f, h - f), zf, zb, 0.018, 0.018, 0.018, lights, 1, 0.026, mat)
        # The riser: two sunk panels between a plinth and the sill.
        x0, x1 = -0.062, w + 0.062
        ztop = 0.052
        u.box(x0, x1, foot, foot + 0.10, 0.0, ztop + 0.014, CONCRETE if slim else mat, "k", 0.8, 0.6)
        y0, y1 = foot + 0.10, -0.045
        u.box(x0, x1, y0, y1, 0.0, ztop, mat, "kbtf", 0.8)
        n = 2 if not slim else 3
        s = 0.075
        pw = (x1 - x0 - s) / n
        for k in range(n + 1):
            u.box(x0 + pw * k, x0 + pw * k + s, y0, y1, ztop - 0.001, ztop, mat, "lrbtk", 0.95, 0.75)
        for k in range(n):
            a, b = x0 + pw * k + s, x0 + pw * (k + 1)
            u.box(a, b, y0, y0 + 0.05, ztop - 0.001, ztop, mat, "lrbtk", 0.85, 0.75)
            u.box(a, b, y1 - 0.05, y1, ztop - 0.001, ztop, mat, "lrbtk", 0.95)
            q = lambda i: (a + i, y0 + 0.05 + i, b - i, y1 - 0.05 - i)
            u.loft([(q(0), ztop, 0.85), (q(0.016), ztop - 0.02, 0.55), (q(0.05), ztop - 0.02, 0.7), (q(0.075), ztop - 0.008, 0.95)], mat)
            c = q(0.075)
            u.quad([(c[0], c[1], ztop - 0.008), (c[2], c[1], ztop - 0.008), (c[2], c[3], ztop - 0.008), (c[0], c[3], ztop - 0.008)], mat, [0.85, 0.85, 1, 1], Unit.uv(c[0], c[1], c[2] - c[0], c[3] - c[1]))
        u.run([(-0.045, 0.0, 0.5), (-0.045, 0.08, 0.7), (-0.03, 0.094, 0.9), (0.008, 0.094, 1), (0.021, 0.084, 1), (0.024, 0.0, 0.8)], x0 - 0.02, x1 + 0.02, mat if slim else STONE)
        # Pilasters either side, standing on the plinth.
        if not slim:
            for a in (-0.25, w + 0.07):
                b = a + 0.18
                u.box(a, b, foot, h + 0.10, 0.0, 0.05, mat, "kb", 1, 0.7)
                u.box(a - 0.012, b + 0.012, foot, foot + 0.24, 0.05 - 0.05, 0.068, mat, "kb", 0.9, 0.6)
                q = lambda i: (a + 0.035 + i, foot + 0.30 + i, b - 0.035 - i, h - 0.10 - i)
                u.loft([(q(0), 0.0505, 1), (q(0.012), 0.036, 0.6)], mat)
                c = q(0.012)
                u.quad([(c[0], c[1], 0.036), (c[2], c[1], 0.036), (c[2], c[3], 0.036), (c[0], c[3], 0.036)], mat, 0.8, Unit.uv(c[0], c[1], c[2] - c[0], c[3] - c[1]))
                u.run([(h + 0.0, 0.05, 0.6), (h + 0.02, 0.066, 0.8), (h + 0.05, 0.07, 1), (h + 0.055, 0.09, 0.9), (h + 0.10, 0.095, 1), (h + 0.10, 0.0, 1)], a - 0.02, b + 0.02, mat)
        # Inside: lined to the wall, a display shelf at the foot of the glass.
        u.room_trim(-0.105, casing=0.07)
    awning(u)
    signboard(u)


unit("shopTimber", 2.6, 2.5, 5, lambda u: shop(u, PAINT, 6, False))
unit("shopTimber3", 2.6, 2.5, 5, lambda u: shop(u, PAINT, 2, False))
unit("shopSlim", 2.6, 2.5, 5, lambda u: shop(u, PAINT, 2, True))


# ------------------------------------------------------------------------------------------------ writing

os.makedirs(OUT, exist_ok=True)
buf = bytearray()
index = []
MAXLEAF = 8
rows = []
for u in units:
    assert len(u.leaves) <= MAXLEAF, (u.name, len(u.leaves))
    rec = {"name": u.name, "w": u.w, "h": u.h, "lods": []}
    lo, hi = np.full(3, 1e9), np.full(3, -1e9)
    for lod in u.lods:
        gs = []
        for g in sorted(lod):
            verts, idx = lod[g]
            # Weld what is the same.
            seen, vs, remap = {}, [], []
            for v in verts:
                key = tuple(round(float(c), 5) for c in v)
                if key not in seen:
                    seen[key] = len(vs)
                    vs.append(v)
                remap.append(seen[key])
            tris = []
            for t in range(0, len(idx), 3):
                a, b, c = (remap[idx[t + k]] for k in range(3))
                if a != b and b != c and a != c:
                    tris += [a, b, c]
            off = len(buf)
            for v in vs:
                buf += struct.pack("<9fI", *[float(c) for c in v[:9]], int(v[9]))
                lo, hi = np.minimum(lo, v[:3]), np.maximum(hi, v[:3])
            ioff = len(buf)
            buf += np.array(tris, dtype="<u4").tobytes()
            gs.append({"g": g, "v": off, "n": len(vs), "i": ioff, "m": len(tris)})
        rec["lods"].append(gs)
    rec["glass"] = [{"g": g, "leaf": k, "p": [round(float(c), 5) for q in p for c in q], "uv": [round(c, 5) for q in uv for c in q], "n": [round(float(c), 5) for c in n]}
                    for g, k, p, uv, n in u.glass]
    rec["lo"], rec["hi"] = [round(float(c), 4) for c in lo], [round(float(c), 4) for c in hi]
    index.append(rec)
    count = lambda lod: {g["g"]: g["m"] // 3 for g in lod}
    print(f"{u.name:14s} near {count(rec['lods'][0])}  far {count(rec['lods'][1])}  {len(u.leaves)} leaves, {len(u.glass)} panes of glass")

with open(os.path.join(OUT, "window_kit.bin"), "wb") as f:
    f.write(buf)
with open(os.path.join(OUT, "window_kit.json"), "w") as f:
    json.dump({"units": index}, f, separators=(",", ":"))

t = ["// Written by Tools/build_window_models.py: don't edit. Each window unit's opening (width, height), what it is (0 masonry",
     "// timber, 1 house, 2 aluminium, 3 steel sash, 4 curtain wall, 5 shop front) and its glazed leaves: the leaf's rectangle in",
     "// the opening, its stile, top rail, bottom rail and bar widths, and its panes across and up.",
     f"constant int WINDOW_LEAVES = {MAXLEAF};", f"constant float4 windowSize[{len(units)}] = {{"]
t += [f"    float4({u.w}, {u.h}, {u.kind}.0, 0.0),   // {u.name}" for u in units]
# How far what hangs behind the glass covers a window is a matter of who can be seen through it, so it is as it was when
# the windows were the kit's of the Poly Haven facades: (share of the opening either side, below, above that was not glass).
KEPT = {"house": (1.74, 1.6007, 0.7655, 0.07, 1.53), "apt": (1.12, 1.87, 0.32, 0.138, 1.597), "tall": (1.12, 1.87, 0.32, 0.138, 1.597),
        "shop": (2.12, 1.87, 0.815, 0.138, 1.597), "office": (1.56, 1.72, 0.638, 0.145, 1.565), "wh": (2.22, 1.72, 0.965, 0.145, 1.565)}
t += ["};", "// Where the glass was that its blinds, curtains and nets were measured over, and are (left, foot, right, top, metres).",
      f"constant float4 windowKept[{len(units)}] = {{"]
for u in units:
    if u.kind >= 4:
        m = 0.05 if u.kind == 4 else 0.07
        a = (m, m, u.w - m, u.h - m)
    else:
        ow, oh, gx, g0, g1 = next(v for k, v in KEPT.items() if u.name.startswith(k))
        a = (u.w * (0.5 - gx / ow), u.h * g0 / oh, u.w * (0.5 + gx / ow), u.h * g1 / oh)
    t.append("    float4(%.4f, %.4f, %.4f, %.4f),   // %s" % (*a, u.name))
t += ["};", f"constant float4 windowLeaf[{len(units) * MAXLEAF * 3}] = {{"]
for u in units:
    for k in range(MAXLEAF):
        x0, y0, x1, y1, s, a, b, m, nx, ny = u.leaves[k] if k < len(u.leaves) else (0, 0, 1, 1, 0, 0, 0, 0, 1, 1)
        t.append(f"    float4({x0:.4f}, {y0:.4f}, {x1:.4f}, {y1:.4f}), float4({s:.4f}, {a:.4f}, {b:.4f}, {m:.4f}), float4({nx}.0, {ny}.0, 0.0, 0.0),")
t += ["};", ""]
with open(os.path.join(ROOT, "Shaders", "Gfx", "WindowTable.msl"), "w") as f:
    f.write("\n".join(t))
print(len(buf) // 1024, "KB")
