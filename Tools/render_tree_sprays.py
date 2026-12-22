"""Models the sprays the trees' leaf cards show, leaf by leaf and needle by needle, and renders each as a picture: its
colour (with the leaves' shade on one another in it), its cut-out, and its normals. Run by Blender, between the two
halves of `build_austin_trees.py`, which cuts the scanned leaves out for it and turns what it renders into the atlases:

  python3 -I Tools/build_austin_trees.py <root> --cuts <work folder>
  blender -b -P Tools/render_tree_sprays.py -- <work folder> [spray ...]
  python3 -I Tools/build_austin_trees.py <root> --work <work folder>

An atlas is 2 x 2 sprays. Each stands on the middle of its square's foot and is a metre of card tall. Original work, CC0.
"""
import json
import math
import os
import sys

import bpy
import numpy as np

args = sys.argv[sys.argv.index("--") + 1:]
WORK = args[0]
ONLY = set(args[1:])
CUTS = json.load(open(os.path.join(WORK, "cuts.json")))   # set -> list of [u0, v0, u1, v1] (v up), width / height
SIZE = 1024


def unit(v):
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-9)


def lin(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


class Spray:
    """Triangles with a colour each (linear) and, for leaves, where they are in the cut leaves' picture."""

    def __init__(self, rng):
        self.rng = rng
        self.P, self.F, self.C, self.T = [], [], [], []

    def fit(self):
        """Shrunk about its foot until all of it is on the card."""
        P = np.asarray(self.P)
        k = min(1.0, 0.485 / max(np.abs(P[:, 0]).max(), 1e-6), 0.985 / max(P[:, 1].max(), 1e-6))
        P = P * k
        low = P[:, 1] < 0.0
        P[low, 1] = 0.0
        self.P = [tuple(p) for p in P]

    def quads(self, pts, cols, uvs, faces):
        b = len(self.P)
        self.P += [tuple(p) for p in pts]
        self.C += [tuple(c) for c in cols]
        self.T += [tuple(t) for t in uvs]
        self.F += [tuple(b + i for i in f) for f in faces]

    def tube(self, pts, r0, r1, col, sides=5):
        pts = np.asarray(pts, float)
        n = len(pts)
        T = np.gradient(pts, axis=0)
        P, C, F = [], [], []
        a = None
        for i in range(n):
            t = unit(T[i])
            if a is None:
                a = unit(np.cross(t, (0.1, 0.2, 1.0)))
            a = unit(a - t * np.dot(a, t))
            b = np.cross(t, a)
            r = r0 + (r1 - r0) * i / (n - 1)
            for j in range(sides):
                g = 2 * math.pi * j / sides
                P.append(pts[i] + (a * math.cos(g) + b * math.sin(g)) * r)
                C.append(np.asarray(col) * self.rng.uniform(0.8, 1.2))
        for i in range(n - 1):
            for j in range(sides):
                k = (j + 1) % sides
                F.append((i * sides + j, i * sides + k, (i + 1) * sides + k, (i + 1) * sides + j))
        self.quads(P, C, [(-1, -1)] * len(P), F)

    def leaf(self, foot, along, face, length, width, col, cut, curl=0.25, fold=0.18):
        """A leaf from its foot, `along` its midrib, looking toward `face`, bent back along its length and folded a little."""
        along = unit(along)
        side = unit(np.cross(along, face))
        nrm = np.cross(side, along)
        u0, v0, u1, v1 = cut
        P, C, T, F = [], [], [], []
        rows = 4
        for i in range(rows + 1):
            t = i / rows
            back = -curl * t * t * length
            for j in range(3):
                x = (j - 1) * 0.5
                P.append(np.asarray(foot) + along * (t * length * (1 - 0.12 * curl * t)) + side * (x * width) + nrm * (back + fold * abs(x) * width))
                C.append(col)
                T.append((u0 + (u1 - u0) * (x + 0.5), v0 + (v1 - v0) * t))
        for i in range(rows):
            for j in range(2):
                a = i * 3 + j
                F.append((a, a + 1, a + 4, a + 3))
        self.quads(P, C, T, F)

    def needle(self, foot, along, length, width, col):
        along = unit(along)
        side = unit(np.cross(along, self.rng.normal(size=3)))
        up = np.cross(side, along)
        tip = np.asarray(foot) + along * length
        mid = np.asarray(foot) + along * length * 0.55
        P = [foot + side * width * 0.4, foot - side * width * 0.4, mid + side * width * 0.5 + up * width * 0.3,
             mid - side * width * 0.5 + up * width * 0.3, tip]
        self.quads(P, [np.asarray(col) * 0.85, np.asarray(col) * 0.85, col, col, np.asarray(col) * 1.12], [(-1, -1)] * 5, [(0, 1, 3, 2), (2, 3, 4)])


def path(rng, p, d, length, n, bend=(0, 0, 0), wander=0.05):
    """A twig's middle line: from p along d, pulled steadily by `bend`, wandering a little."""
    pts = [np.asarray(p, float)]
    d = unit(d)
    for _ in range(n):
        d = unit(d + np.asarray(bend) / n + rng.normal(0, wander, 3) * (1, 1, 0.7))
        pts.append(pts[-1] + d * length / n)
    return np.array(pts)


def at(pts, t):
    f = min(max(t, 0), 0.9999) * (len(pts) - 1)
    i = int(f)
    return pts[i] + (pts[i + 1] - pts[i]) * (f - i), unit(pts[i + 1] - pts[i])


def shoots(s, orders, bend=(0, 0, 0), twig=(0.09, 0.06, 0.04), width=0.0055, side_from=0.12, angle=(38, 62), z=0.35):
    """A twig branching in turn, mostly in the card's plane: every shoot's line and order, the first the main one.
    `orders`: for each order past the first (how many, length as a share of the last's, how that falls toward the tip)."""
    rng = s.rng
    main = path(rng, (0, 0.0, 0), (rng.uniform(-0.06, 0.06), 1, 0), 0.93, 14, bend, 0.05)
    out = [(main, 0)]
    level = [(main, 0.93)]
    s.tube(main, width, width * 0.35, twig)
    for k, (count, share, fall) in enumerate(orders):
        nxt = []
        for pts, L in level:
            n = max(1, int(round(count * (0.6 + 0.4 * L / level[0][1]))))
            sgn = rng.choice([-1, 1])
            for i in range(n):
                t = side_from + (0.97 - side_from) * (i + rng.uniform(0.1, 0.9)) / n
                p, d = at(pts, t)
                sgn = -sgn
                a = math.radians(rng.uniform(*angle)) * sgn
                c, sn = math.cos(a), math.sin(a)
                q = np.array([d[0] * c - d[1] * sn, d[0] * sn + d[1] * c, d[2] + rng.uniform(-z, z)])
                l2 = L * share * (1 - fall * t) * rng.uniform(0.7, 1.2)
                pt = path(rng, p, q, l2, 7, np.asarray(bend) + d * 0.35, 0.07)
                # Kept on the card.
                if np.abs(pt[:, 0]).max() > 0.47 or pt[:, 1].max() > 0.985 or pt[:, 1].min() < 0.01:
                    l2 *= 0.62
                    pt = path(rng, p, q, l2, 7, np.asarray(bend) + d * 0.5, 0.05)
                w = width * (0.62 ** (k + 1))
                s.tube(pt, w, w * 0.4, twig, 4)
                nxt.append((pt, l2))
                out.append((pt, k + 1))
        level = nxt
    return out


def leaf_colour(rng, base, spread=0.16, warm=0.05):
    c = np.asarray(base, float) * rng.uniform(1 - spread, 1 + spread)
    # New leaves toward yellow, old ones toward blue-green.
    return np.clip(c * (1 + rng.uniform(-warm, warm * 2.2), 1 + rng.uniform(0, warm), 1 - rng.uniform(-warm, warm * 1.5)), 0, 1)


def broad(s, cuts, base, length, ratio, gap, orders, angle=(35, 65), bend=(0, 0, 0), droop=0.0, twig=(0.09, 0.06, 0.04), opposite=False,
          curl=(0.1, 0.4), tilt=0.75, bare=0.0, width=0.0055, shoot_angle=(38, 62), spread=0.16, clump=0.0):
    rng = s.rng
    base = lin(base)
    lines = shoots(s, orders, bend, lin(twig), width, angle=shoot_angle)
    for pts, order in lines:
        L = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        t = (0.3 if order == 0 else 0.12) + bare
        sgn = 1
        while t < 1.0:
            p, d = at(pts, t)
            for sg in ((1, -1) if opposite else (sgn,)):
                a = math.radians(rng.uniform(*angle)) * sg * (1 - 0.55 * max(0, t - 0.8) / 0.2)
                c, sn = math.cos(a), math.sin(a)
                q = np.array([d[0] * c - d[1] * sn, d[0] * sn + d[1] * c - droop, d[2] + rng.uniform(-0.55, 0.55)])
                face = unit(np.array([rng.normal(0, tilt), rng.normal(0.25, tilt), 1.0]))
                l = length * rng.uniform(0.72, 1.15) * (1 - 0.15 * order * 0.5)
                cut = cuts[rng.integers(len(cuts))]
                col = leaf_colour(rng, base, spread)
                if rng.random() < 0.18:   # its paler underside
                    col = col * (1.25, 1.2, 1.45)
                foot = p + unit(q) * l * 0.12
                s.leaf(foot, q, face, l, l * ratio * rng.uniform(0.85, 1.1), col, cut, rng.uniform(*curl))
            sgn = -sgn
            t += gap / max(L, 0.05) * rng.uniform(0.6, 1.4) * (1 - clump * t)
        # One at the tip.
        p, d = at(pts, 0.999)
        s.leaf(p, d + rng.normal(0, 0.15, 3), unit((rng.normal(0, 0.4), rng.normal(0, 0.4), 1)), length, length * ratio, leaf_colour(rng, base, spread),
               cuts[rng.integers(len(cuts))])


def pinnate(s, cuts, base, twig):
    """Pecan: long compound leaves springing from a short twig, each nine to thirteen lance-shaped, sickled leaflets."""
    rng = s.rng
    base, twig = lin(base), lin(twig)
    main = path(rng, (0, 0, 0), (rng.uniform(-0.1, 0.1), 1, 0), 0.62, 10, (0, 0, 0), 0.05)
    s.tube(main, 0.007, 0.004, (0.12, 0.09, 0.06))
    n = 9
    for i in range(n):
        t = 0.12 + 0.88 * i / (n - 1)
        p, d = at(main, t)
        sg = 1 if i % 2 else -1
        a = math.radians(rng.uniform(48, 78) * (1.05 - 0.75 * t)) * sg
        q = np.array([d[0] * math.cos(a) - d[1] * math.sin(a), d[0] * math.sin(a) + d[1] * math.cos(a), rng.uniform(-0.3, 0.4)])
        L = rng.uniform(0.36, 0.46)
        rib = path(rng, p, q, L, 9, (0, -0.35, 0), 0.03)
        if np.abs(rib[:, 0]).max() > 0.44 or rib[:, 1].max() > 0.94:
            rib = path(rng, p, q, L * 0.72, 9, (0, -0.35, 0), 0.03)
        s.tube(rib, 0.003, 0.0015, twig, 4)
        pairs = rng.integers(5, 7)
        for k in range(pairs):
            tt = 0.24 + 0.68 * k / (pairs - 1)
            pp, dd = at(rib, tt)
            ll = 0.125 * (1 - 0.8 * abs(tt - 0.62)) * rng.uniform(0.9, 1.1)
            for sd in (-1, 1):
                b = math.radians(rng.uniform(52, 68)) * sd
                qq = np.array([dd[0] * math.cos(b) - dd[1] * math.sin(b), dd[0] * math.sin(b) + dd[1] * math.cos(b) - 0.15, dd[2] + rng.uniform(-0.35, 0.35)])
                s.leaf(pp, qq, unit((rng.normal(0, 0.5), rng.normal(0.1, 0.5), 1)), ll, ll * 0.3, leaf_colour(rng, base), cuts[rng.integers(len(cuts))], 0.3)
        pp, dd = at(rib, 0.999)
        s.leaf(pp, dd, unit((rng.normal(0, 0.4), 0.1, 1)), 0.12, 0.036, leaf_colour(rng, base), cuts[rng.integers(len(cuts))], 0.3)


def flowers(s, tips, base, count=300):
    """Crepe myrtle's summer panicles: a cone of crinkled little flowers at the end of a shoot."""
    rng = s.rng
    base = lin(base)
    for p, d in tips:
        for _ in range(count):
            h = rng.random() ** 0.8
            r = 0.092 * (1 - h * 0.7) * math.sqrt(rng.random())
            g = rng.uniform(0, 6.283)
            c = p + d * (h * 0.27 - 0.05) + np.array([math.cos(g) * r, math.sin(g) * r * 0.35, math.sin(g) * r])
            col = base * rng.uniform(0.75, 1.25) * np.array([1, rng.uniform(0.8, 1.3), rng.uniform(0.9, 1.1)])
            for _ in range(3):
                q = rng.normal(size=3)
                s.needle(c, q, 0.017, 0.016, np.clip(col, 0, 1))


def spruce(s, base, tip, twig):
    """A flat, layered spray: side shoots in pairs, shortening to the tip, each set all round with short stiff needles."""
    rng = s.rng
    base, tip, twig = lin(base), lin(tip), lin(twig)
    lines = [(path(rng, (0, 0, 0), (0, 1, 0), 0.95, 14, (0, 0, 0), 0.02), 0)]
    n = 15
    for i in range(n):
        t = 0.05 + 0.88 * i / n
        p, d = at(lines[0][0], t)
        for sg in (-1, 1):
            a = math.radians(rng.uniform(46, 58)) * sg
            q = np.array([-math.sin(a), math.cos(a), rng.uniform(-0.22, 0.12)])
            L = 0.5 * (1 - t) ** 0.75 * rng.uniform(0.8, 1.08) * min(1, 0.62 + 2.2 * t) + 0.05
            pt = path(rng, p, q, L, 8, (0, 0.12, -0.1), 0.03)
            lines.append((pt, 1))
            m = int(L / 0.075)
            for k in range(m):
                tt = 0.22 + 0.7 * (k + rng.uniform(0, 0.6)) / max(m, 1)
                p2, d2 = at(pt, tt)
                for s2 in (-1, 1):
                    if rng.random() < 0.18:
                        continue
                    b = math.radians(rng.uniform(40, 58)) * s2
                    q2 = np.array([d2[0] * math.cos(b) - d2[1] * math.sin(b), d2[0] * math.sin(b) + d2[1] * math.cos(b), rng.uniform(-0.3, 0.2)])
                    lines.append((path(rng, p2, q2, L * 0.36 * (1 - 0.6 * tt) + 0.03, 4, (0, 0, 0), 0.03), 2))
    for pts, order in lines:
        L = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        s.tube(pts, (0.0058, 0.0028, 0.0018)[order], 0.0012, twig * rng.uniform(0.8, 1.1), 4)
        step = 0.0019
        for i in range(int(L / step)):
            t = (i + rng.random()) * step / L
            p, d = at(pts, t)
            r = unit(np.cross(d, rng.normal(size=3)))
            q = d * rng.uniform(0.75, 1.4) + r + np.array([0, 0, 0.3])
            fresh = max(0.0, (t - 0.72) / 0.28) * (0.8 if order else 0.5)
            col = (base * (1 - fresh) + tip * fresh) * rng.uniform(0.72, 1.25)
            s.needle(p, q, rng.uniform(0.022, 0.032), 0.0042, col)


def pine(s, base, twig):
    """Long needles in brushes at the ends of upturned shoots."""
    rng = s.rng
    base, twig = lin(base), lin(twig)
    lines = shoots(s, [(9, 0.42, 0.55), (2, 0.42, 0.3)], (0, 0.15, 0), twig, 0.009, 0.2, (30, 58), 0.4)
    for pts, order in lines:
        a0 = 0.45 if order == 0 else 0.3
        L = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        n = int(L * (1 - a0) * 900) + 34
        for i in range(n):
            t = a0 + (1 - a0) * rng.random() ** 0.6
            p, d = at(pts, t)
            r = unit(np.cross(d, rng.normal(size=3)))
            q = d * rng.uniform(0.5, 1.5) + r
            col = base * rng.uniform(0.65, 1.3)
            if rng.random() < 0.02:
                col = lin((0.42, 0.33, 0.16))
            s.needle(p, q, rng.uniform(0.075, 0.115), 0.0030, col)


def scales(s, base, tip, twig, upright=0.0, berries=0.0):
    """Juniper and cypress: no leaves to see, but branchlets clad in scales, forking and forking into a ragged plume."""
    rng = s.rng
    base, tip, twig = lin(base), lin(tip), lin(twig)
    lines = shoots(s, [(14, 0.48, 0.5), (9, 0.42, 0.4), (6, 0.45, 0.35)], (0, upright, 0), twig, 0.0065, 0.06, (26, 54), 0.6)
    for pts, order in lines:
        if order == 0:
            continue
        L = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        shade = rng.uniform(0.7, 1.2)
        n = max(5, int(L / 0.0026))
        for i in range(n):
            t = 0.1 + 0.9 * (i + rng.random()) / n
            p, d = at(pts, t)
            r = unit(np.cross(d, rng.normal(size=3)))
            f = max(0.0, (t - 0.55) / 0.45) * (order / 3)
            col = (base * (1 - f) + tip * f) * shade * rng.uniform(0.8, 1.2)
            s.needle(p, d * 1.3 + r, rng.uniform(0.014, 0.024), 0.0072, col)
        if order == 3 and rng.random() < berries:
            p, _ = at(pts, 0.98)
            for _ in range(8):
                s.needle(p, rng.normal(size=3), 0.008, 0.009, lin((0.30, 0.38, 0.52)) * rng.uniform(0.8, 1.2))


def feather(s, base, tip, twig):
    """Bald cypress: soft branchlets like small feathers, two ranks of flat needles to each."""
    rng = s.rng
    base, tip, twig = lin(base), lin(tip), lin(twig)
    lines = shoots(s, [(13, 0.46, 0.45), (2, 0.5, 0.3)], (0, -0.12, 0), twig, 0.006, 0.06, (36, 64), 0.5)
    for pts, order in lines:
        L = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        n = int(L / 0.019)
        sg = 1
        for i in range(n):
            t = 0.08 + 0.92 * (i + rng.random() * 0.7) / n
            p, d = at(pts, t)
            sg = -sg
            a = math.radians(rng.uniform(35, 70)) * sg
            q = np.array([d[0] * math.cos(a) - d[1] * math.sin(a), d[0] * math.sin(a) + d[1] * math.cos(a) - 0.25, rng.uniform(-0.6, 0.6)])
            l = rng.uniform(0.07, 0.125) * (1 - 0.35 * t)
            rib = path(rng, p, q, l, 5, (0, -0.25, 0), 0.03)
            s.tube(rib, 0.0012, 0.0008, base * 0.9, 3)
            col = (base * (1 - 0.5 * t) + tip * 0.5 * t) * rng.uniform(0.75, 1.25)
            face = unit((rng.normal(0, 0.5), rng.normal(0, 0.5), 1))
            m = int(l / 0.0052)
            for k in range(m):
                tt = (k + 0.5) / m
                pp, dd = at(rib, tt)
                w = unit(np.cross(dd, face))
                nl = 0.026 * (1 - 0.75 * abs(tt - 0.42))
                for sd in (-1, 1):
                    s.needle(pp, w * sd + dd * 0.45, nl, 0.0046, col * rng.uniform(0.85, 1.15))


def fan(s, base, tip, dead=False):
    """A fan palm's leaf: a stalk and a round, pleated blade split into forty hanging-tipped fingers; or a dead one, folded
    down and brown."""
    rng = s.rng
    base, tip = lin(base), lin(tip)
    foot = np.array([0, 0.0, 0.0])
    hub = np.array([rng.uniform(-0.02, 0.02), 0.42 if not dead else 0.2, 0.0])
    s.tube(np.array([foot, (foot + hub) / 2 + (0.01, 0, 0), hub]), 0.013, 0.008, (base * 0.4 + tip * 0.6) * 0.9, 6)
    n = 46
    for i in range(n):
        f = i / (n - 1) * 2 - 1
        a = f * math.radians(128 if not dead else 46) + rng.normal(0, 0.02)
        q = np.array([math.sin(a), math.cos(a), rng.normal(0, 0.06)])
        L = (0.53 - 0.12 * abs(f) ** 1.5) * rng.uniform(0.92, 1.05) if not dead else 0.72 * rng.uniform(0.75, 1.05)
        L = min(L, 0.475 / max(abs(q[0]), 1e-3))
        fold = 1 if i % 2 else -1
        w0 = 0.036 if not dead else 0.016
        side = np.array([q[1], -q[0], 0])
        col = base * rng.uniform(0.8, 1.2)
        P, C, F = [], [], []
        rows = 9
        d = q.copy()
        p = hub.copy()
        for k in range(rows + 1):
            t = k / rows
            w = w0 * (0.25 + 1.5 * t if t < 0.5 else 1.0) * (1 - max(0, (t - 0.5) / 0.5) ** 1.4)
            for sd in (-1, 0, 1):
                P.append(p + side * sd * w * 0.5 + np.array([0, 0, 0.35 * w * (1 - abs(sd)) * fold]))
                C.append((col * (1 - t) + tip * t * rng.uniform(0.85, 1.1)) * (0.8 if sd == 0 else 1.0))
            d = unit(d + np.array([0, -0.34 * t * t, 0]) + rng.normal(0, 0.012, 3))
            p = p + d * L / rows
        for k in range(rows):
            for j in range(2):
                b = k * 3 + j
                F.append((b, b + 1, b + 4, b + 3))
        s.quads(P, C, [(-1, -1)] * len(P), F)


# ------------------------------------------------------------------------------------------- the sprays

def build(name, k, rng):
    s = Spray(rng)
    L9, L10, L30 = CUTS["LeafSet009"], CUTS["LeafSet010"], CUTS["LeafSet030"]
    if name == "liveoak":
        broad(s, L9, (0.30, 0.37, 0.17), 0.062, 0.42, 0.021, [(10, 0.42, 0.5), (4, 0.5, 0.35)], (30, 62), clump=0.35, twig=(0.40, 0.35, 0.29), curl=(-0.1, 0.35))
    elif name == "cedarelm":
        broad(s, L9, (0.37, 0.44, 0.17), 0.058, 0.58, 0.025, [(11, 0.42, 0.45), (4, 0.45, 0.35)], (45, 72), bend=(0, -0.12, 0), twig=(0.40, 0.34, 0.27))
    elif name == "pecan":
        pinnate(s, L9, (0.41, 0.48, 0.19), (0.45, 0.46, 0.24))
    elif name == "crepemyrtle":
        broad(s, L9, (0.33, 0.42, 0.16), 0.058, 0.55, 0.028, [(9, 0.42, 0.45), (3, 0.45, 0.3)], (45, 70), opposite=True, twig=(0.52, 0.40, 0.31))
        if k < 4:
            main = [np.asarray(p) for p in s.P]
            top = max(main, key=lambda p: p[1])
            tips = [(np.array([top[0], min(top[1], 0.86), 0.05]), unit((0.05, 1, 0)))]
            for sx in (-1, 1):
                far = max((p for p in main if p[1] > 0.45), key=lambda p: sx * p[0])
                tips.append((np.array([far[0] * 0.92, min(far[1], 0.84), 0.05]), unit((sx * 0.45, 1, 0))))
            flowers(s, tips, [(0.88, 0.30, 0.50), (0.86, 0.34, 0.56), (0.90, 0.42, 0.60), (0.87, 0.32, 0.53)][k])
    elif name == "juniper":
        scales(s, (0.30, 0.37, 0.23), (0.40, 0.47, 0.27), (0.42, 0.31, 0.24), 0.1, 0.10 if k % 2 == 0 else 0)
    elif name == "columnar":
        scales(s, (0.26, 0.35, 0.19), (0.37, 0.46, 0.24), (0.38, 0.29, 0.21), 0.5)
    elif name == "cypress":
        feather(s, (0.38, 0.47, 0.20), (0.48, 0.56, 0.24), (0.42, 0.32, 0.23))
    elif name == "spruce":
        spruce(s, (0.27, 0.36, 0.23), (0.40, 0.49, 0.27), (0.42, 0.30, 0.20))
    elif name == "pine":
        pine(s, (0.32, 0.41, 0.21), (0.45, 0.32, 0.21))
    elif name == "birch":
        broad(s, L9, (0.42, 0.50, 0.19), 0.055, 0.68, 0.030, [(10, 0.46, 0.4), (4, 0.42, 0.3)], (45, 75), bend=(0, -0.35, 0), droop=0.35, twig=(0.30, 0.22, 0.18), width=0.0042)
    elif name == "oak":
        broad(s, L30, (0.35, 0.43, 0.17), 0.115, 0.55, 0.036, [(8, 0.44, 0.45), (3, 0.45, 0.3)], (35, 65), clump=0.3, twig=(0.40, 0.34, 0.27))
    elif name == "maple":
        broad(s, L10, (0.38, 0.48, 0.18), 0.125, 0.92, 0.050, [(8, 0.42, 0.45), (3, 0.45, 0.3)], (45, 75), droop=0.25, opposite=True, twig=(0.40, 0.33, 0.27))
    elif name == "olive":
        broad(s, L9, (0.44, 0.49, 0.33), 0.072, 0.20, 0.019, [(10, 0.44, 0.45), (3, 0.45, 0.3)], (28, 58), opposite=True, twig=(0.52, 0.47, 0.40), spread=0.25)
    elif name == "fanpalm":
        if k < 2:
            fan(s, (0.40, 0.47, 0.22), (0.56, 0.57, 0.30))
        else:
            fan(s, (0.55, 0.43, 0.28), (0.66, 0.54, 0.37), dead=True)
    s.fit()
    return s


NAMES = ["liveoak", "cedarelm", "pecan", "crepemyrtle", "juniper", "columnar", "cypress", "spruce", "pine", "birch", "oak", "maple", "olive", "fanpalm"]


def material():
    m = bpy.data.materials.new("spray")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    n = nt.nodes.new
    out = n("ShaderNodeOutputMaterial")
    col = n("ShaderNodeVertexColor")
    col.layer_name = "Col"
    tex = n("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(WORK, "cuts.png"))
    uv = n("ShaderNodeUVMap")
    uv.uv_map = "UV"
    nt.links.new(uv.outputs[0], tex.inputs[0])
    sep = n("ShaderNodeSeparateXYZ")
    nt.links.new(uv.outputs[0], sep.inputs[0])
    leafy = n("ShaderNodeMath")
    leafy.operation = "GREATER_THAN"
    leafy.inputs[1].default_value = -0.5
    nt.links.new(sep.outputs[0], leafy.inputs[0])
    # The leaves' picture is their light and dark about a middle grey (linear 0.5).
    two = n("ShaderNodeVectorMath")
    two.operation = "SCALE"
    two.inputs["Scale"].default_value = 2.0
    nt.links.new(tex.outputs[0], two.inputs[0])
    det = n("ShaderNodeMix")
    det.data_type = "RGBA"
    det.inputs[6].default_value = (1, 1, 1, 1)
    nt.links.new(leafy.outputs[0], det.inputs[0])
    nt.links.new(two.outputs[0], det.inputs[7])
    mul = n("ShaderNodeVectorMath")
    mul.operation = "MULTIPLY"
    nt.links.new(col.outputs[0], mul.inputs[0])
    nt.links.new(det.outputs[2], mul.inputs[1])
    ao = n("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.09
    k = n("ShaderNodeMapRange")
    k.inputs[1].default_value, k.inputs[2].default_value, k.inputs[3].default_value, k.inputs[4].default_value = 0.0, 0.9, 0.42, 1.08
    nt.links.new(ao.outputs["AO"], k.inputs[0])
    shade = n("ShaderNodeVectorMath")
    shade.operation = "SCALE"
    nt.links.new(mul.outputs[0], shade.inputs[0])
    nt.links.new(k.outputs[0], shade.inputs["Scale"])
    em = n("ShaderNodeEmission")
    nt.links.new(shade.outputs[0], em.inputs[0])
    clear = n("ShaderNodeBsdfTransparent")
    mix = n("ShaderNodeMixShader")
    a1 = n("ShaderNodeMix")
    a1.data_type = "FLOAT"
    a1.inputs[2].default_value = 1.0
    nt.links.new(leafy.outputs[0], a1.inputs[0])
    nt.links.new(tex.outputs[1], a1.inputs[3])
    nt.links.new(a1.outputs[0], mix.inputs[0])
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    # The normals' picture.
    geo = n("ShaderNodeNewGeometry")
    half = n("ShaderNodeVectorMath")
    half.operation = "MULTIPLY_ADD"
    half.inputs[1].default_value = (0.5, 0.5, 0.5)
    half.inputs[2].default_value = (0.5, 0.5, 0.5)
    nt.links.new(geo.outputs["Normal"], half.inputs[0])
    return m, nt, em, shade, half, k


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        sc.cycles.device = "GPU"
    except Exception as e:
        print("on the processor:", e)
    sc.cycles.samples = 48
    sc.cycles.use_denoising = False
    sc.cycles.transparent_max_bounces = 48
    sc.cycles.max_bounces = 0
    sc.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = SIZE
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w")
    sc.world = w
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = 2.0
    co = bpy.data.objects.new("cam", cam)
    co.location = (0, 0, 10)
    sc.collection.objects.link(co)
    sc.camera = co
    mat, nt, em, shade, half, dark = material()
    for name in NAMES:
        if ONLY and name not in ONLY:
            continue
        objs = []
        for k in range(4):
            rng = np.random.default_rng(sum(map(ord, name)) * 31 + k)
            s = build(name, k, rng)
            me = bpy.data.meshes.new(name)
            off = np.array([(k % 2) - 0.5, 0.0 if k < 2 else -1.0, 0])
            me.from_pydata([tuple(np.asarray(p) + off) for p in s.P], [], s.F)
            ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
            ca.data.foreach_set("color", np.c_[np.asarray(s.C, np.float32), np.ones(len(s.C), np.float32)].ravel())
            uv = me.uv_layers.new(name="UV")
            li = np.empty(len(me.loops), np.int32)
            me.loops.foreach_get("vertex_index", li)
            uv.data.foreach_set("uv", np.asarray(s.T, np.float32)[li].ravel())
            me.materials.append(mat)
            for p in me.polygons:
                p.use_smooth = True
            ob = bpy.data.objects.new(f"{name}{k}", me)
            sc.collection.objects.link(ob)
            objs.append(ob)
        # Needles stand so close that they would shade one another nearly black: less of it for them.
        fine = name in ("juniper", "columnar", "spruce", "pine", "cypress")
        dark.inputs[3].default_value, dark.inputs[4].default_value = (0.72, 1.15) if fine else (0.5, 1.1)
        print(name, sum(len(o.data.polygons) for o in objs), "faces", flush=True)
        for what in ("colour", "normal"):
            for l in list(em.inputs[0].links):
                nt.links.remove(l)
            nt.links.new((shade if what == "colour" else half).outputs[0], em.inputs[0])
            sc.view_settings.view_transform = "Standard" if what == "colour" else "Raw"
            sc.render.filepath = os.path.join(WORK, f"{name}_{what}.png")
            bpy.ops.render.render(write_still=True)
        for o in objs:
            bpy.data.objects.remove(o, do_unlink=True)


main()
