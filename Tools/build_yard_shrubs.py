"""The shrubs in Austin's yards and along its paths: yaupon holly, Texas sage, rosemary, lantana, century plant and
sotol. Draws their leaves (one atlas), builds the meshes, near and far, and lists them under "yard" in
Assets/vegetation/scans.json, where `Engine/Vegetation.swift` finds them.

    python3 Tools/build_yard_shrubs.py

Everything is made here: original work, dedicated to the public domain (CC0). Needs numpy and Pillow.
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import veglib as vl  # noqa: E402

OUT = os.path.join(HERE, "..", "Assets", "vegetation")
CELL = 256          # pixels a cell of the atlas, four by four: a row a species, the last column solid leaves
SS = 3              # drawn this much larger, then shrunk


def srgb(c):
    return np.asarray(c, np.float64) ** (1 / 2.2)


class Sheet:
    """One cell being drawn: colour (linear), cover and normal, leaf over leaf."""

    def __init__(self):
        n = CELL * SS
        self.n = n
        self.rgb = np.zeros((n, n, 3))
        self.a = np.zeros((n, n))
        self.nor = np.zeros((n, n, 3))
        self.nor[..., 2] = 1

    def leaf(self, root, angle, length, width, color, profile=1.0, fold=0.35, tilt=(0.0, 0.0), rib=0.35, wavy=0.0, shade=0.55, edge=0.0):
        """A leaf from `root` (0..1 across, 0..1 up the cell) along `angle` (0 up, + to the right)."""
        n = self.n
        d = np.array([math.sin(angle), math.cos(angle)])
        s = np.array([d[1], -d[0]])
        root = np.asarray(root, float)
        ends = np.array([root + s * width, root - s * width, root + d * length + s * width, root + d * length - s * width])
        x0, x1 = max(0, int(ends[:, 0].min() * n) - 8), min(n, int(ends[:, 0].max() * n) + 9)
        y0, y1 = max(0, int((1 - ends[:, 1].max()) * n) - 8), min(n, int((1 - ends[:, 1].min()) * n) + 9)
        if x0 >= x1 or y0 >= y1:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1]
        px, py = (xx + 0.5) / n - root[0], 1 - (yy + 0.5) / n - root[1]
        u = (px * d[0] + py * d[1]) / length
        v = (px * s[0] + py * s[1]) / (width * 0.5)
        uu = np.clip(u, 0, 1)
        w = np.sin(np.pi * uu ** profile) ** 0.8
        if wavy:
            w = w * (1 + wavy * np.sin(uu * 60))
        inside = (u > 0) & (u < 1) & (np.abs(v) < w)
        near = (u > -0.05) & (u < 1.08) & (np.abs(v) < w * 1.12 + 0.28)
        sub = np.s_[y0:y1, x0:x1]
        # What lies under it is in its shade.
        self.rgb[sub] = np.where((near & ~inside)[..., None], self.rgb[sub] * shade, self.rgb[sub])
        c = np.asarray(color, float)
        tone = 1 + 0.16 * np.sign(v) + 0.18 * (uu - 0.4)
        tone = tone * (1 - 0.25 * np.clip(np.abs(v) / np.maximum(w, 1e-3), 0, 1) ** 4)
        veins = 1 + 0.07 * np.sin((uu * 9 - np.abs(v) * 1.5) * 2 * np.pi)
        col = c * (tone * veins)[..., None]
        if rib:
            m = np.exp(-(v / 0.10) ** 2) * rib * (1 - uu * 0.6)
            col = col * (1 - m[..., None]) + (c * 1.9 + 0.015) * m[..., None]
        if edge:
            m = np.clip((np.abs(v) / np.maximum(w, 1e-3) - 0.72) / 0.2, 0, 1) * edge
            col = col * (1 - m[..., None]) + np.array([0.42, 0.40, 0.20]) * m[..., None]
        nx = s[0] * (np.sign(v) * fold) + tilt[0]
        ny = s[1] * (np.sign(v) * fold) + tilt[1]
        nr = np.stack([nx, ny, np.ones_like(nx)], -1)
        nr /= np.linalg.norm(nr, axis=-1, keepdims=True)
        self.rgb[sub] = np.where(inside[..., None], col, self.rgb[sub])
        self.nor[sub] = np.where(inside[..., None], nr, self.nor[sub])
        self.a[sub] = np.where(inside, 1.0, self.a[sub])

    def dot(self, at, r, color, petals=0, turn=0.0, center=None):
        n = self.n
        x0, x1 = max(0, int((at[0] - r) * n) - 2), min(n, int((at[0] + r) * n) + 3)
        y0, y1 = max(0, int((1 - at[1] - r) * n) - 2), min(n, int((1 - at[1] + r) * n) + 3)
        if x0 >= x1 or y0 >= y1:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1]
        px, py = (xx + 0.5) / n - at[0], 1 - (yy + 0.5) / n - at[1]
        q = np.hypot(px, py) / r
        th = np.arctan2(py, px) + turn
        lim = 1.0 if not petals else 0.62 + 0.38 * np.abs(np.cos(th * petals / 2))
        inside = q < lim
        c = np.asarray(color, float) * (0.72 + 0.4 * np.clip(q, 0, 1))[..., None]
        if center is not None:
            c = np.where((q < 0.28)[..., None], np.asarray(center, float), c)
        sub = np.s_[y0:y1, x0:x1]
        nr = np.stack([px / r * 0.6, py / r * 0.6, np.ones_like(px)], -1)
        nr /= np.linalg.norm(nr, axis=-1, keepdims=True)
        self.rgb[sub] = np.where(inside[..., None], c, self.rgb[sub])
        self.nor[sub] = np.where(inside[..., None], nr, self.nor[sub])
        self.a[sub] = np.where(inside, 1.0, self.a[sub])

    def stem(self, a, b, w, color):
        a, b = np.asarray(a, float), np.asarray(b, float)
        d = b - a
        L = np.hypot(*d)
        n = self.n
        pad = w * 2
        x0, x1 = max(0, int((min(a[0], b[0]) - pad) * n)), min(n, int((max(a[0], b[0]) + pad) * n) + 1)
        y0, y1 = max(0, int((1 - max(a[1], b[1]) - pad) * n)), min(n, int((1 - min(a[1], b[1]) + pad) * n) + 1)
        if x0 >= x1 or y0 >= y1:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1]
        px, py = (xx + 0.5) / n - a[0], 1 - (yy + 0.5) / n - a[1]
        t = np.clip((px * d[0] + py * d[1]) / (L * L), 0, 1)
        q = np.hypot(px - d[0] * t, py - d[1] * t) / (w * 0.5)
        inside = q < 1
        sub = np.s_[y0:y1, x0:x1]
        c = np.asarray(color, float) * (1.15 - 0.6 * q)[..., None]
        self.rgb[sub] = np.where(inside[..., None], c, self.rgb[sub])
        self.a[sub] = np.where(inside, 1.0, self.a[sub])

    def done(self):
        n = CELL
        def down(x):
            return x.reshape(n, SS, n, SS, -1).mean((1, 3))
        a = down(self.a[..., None])[..., 0]
        rgb = down(self.rgb * self.a[..., None]) / np.maximum(a, 1e-3)[..., None]
        nor = down(self.nor)
        nor /= np.linalg.norm(nor, axis=-1, keepdims=True)
        return rgb, a, nor


def vary(rng, c, amount=0.22):
    c = np.asarray(c, float) * rng.uniform(1 - amount, 1 + amount)
    return c * np.array([rng.uniform(0.88, 1.16), 1.0, rng.uniform(0.85, 1.1)])


def yaupon(rng, k, solid):
    """Small, oval, dark and leathery, alternate on grey twigs; berries on some."""
    s = Sheet()
    green, young = (0.050, 0.088, 0.022), (0.105, 0.150, 0.034)
    if solid:
        for _ in range(620):
            s.leaf((rng.uniform(-0.05, 1.05), rng.uniform(-0.1, 1.0)), rng.uniform(-3.1, 3.1), rng.uniform(0.11, 0.17), rng.uniform(0.055, 0.080),
                   vary(rng, green, 0.35), tilt=rng.uniform(-0.4, 0.4, 2), rib=0.25)
        return s
    twigs = [((0.5, 0.0), rng.uniform(-0.1, 0.1), 0.86)]
    for _ in range(6):
        y = rng.uniform(0.12, 0.62)
        twigs.append(((0.5, y), rng.choice([-1, 1]) * rng.uniform(0.45, 0.95), rng.uniform(0.28, 0.42)))
    for root, a, L in twigs:
        end = (root[0] + math.sin(a) * L, root[1] + math.cos(a) * L)
        s.stem(root, end, 0.010, (0.16, 0.14, 0.11))
    leaves = []
    for root, a, L in twigs:
        m = int(L / 0.045)
        for i in range(m):
            t = (i + 0.6) / m
            leaves.append((t, (root[0] + math.sin(a) * L * t, root[1] + math.cos(a) * L * t), a + (1 if i % 2 else -1) * rng.uniform(0.6, 1.15) * (1 - 0.5 * t)))
    rng.shuffle(leaves)
    for t, at, a in leaves:
        s.leaf(at, a, rng.uniform(0.10, 0.155), rng.uniform(0.052, 0.074), vary(rng, young if t > 0.82 and rng.random() < 0.7 else green), tilt=rng.uniform(-0.35, 0.35, 2), rib=0.3)
    if k == 2:
        for _ in range(16):
            _, at, _ = leaves[rng.integers(len(leaves))]
            s.dot((at[0] + rng.uniform(-0.02, 0.02), at[1]), 0.013, (0.42, 0.022, 0.012))
    return s


def sage(rng, k, solid):
    """Texas sage: felted silver leaves, close-set; in flower after rain, purple bells."""
    s = Sheet()
    silver = (0.175, 0.205, 0.130)
    if solid:
        for _ in range(900):
            s.leaf((rng.uniform(-0.05, 1.05), rng.uniform(-0.1, 1.0)), rng.uniform(-3.1, 3.1), rng.uniform(0.08, 0.12), rng.uniform(0.05, 0.07),
                   vary(rng, silver, 0.3), tilt=rng.uniform(-0.4, 0.4, 2), rib=0.1, profile=0.8)
        return s
    twigs = [((0.5, 0.0), rng.uniform(-0.1, 0.1), 0.9)] + [((0.5, rng.uniform(0.08, 0.6)), rng.choice([-1, 1]) * rng.uniform(0.3, 0.75), rng.uniform(0.3, 0.46)) for _ in range(7)]
    leaves = []
    for root, a, L in twigs:
        s.stem(root, (root[0] + math.sin(a) * L, root[1] + math.cos(a) * L), 0.010, (0.22, 0.20, 0.16))
        m = int(L / 0.022)
        for i in range(m):
            t = (i + 0.5) / m
            leaves.append((t, (root[0] + math.sin(a) * L * t, root[1] + math.cos(a) * L * t), a + rng.uniform(-1.2, 1.2)))
    rng.shuffle(leaves)
    for t, at, a in leaves:
        s.leaf(at, a, rng.uniform(0.065, 0.10), rng.uniform(0.040, 0.056), vary(rng, silver, 0.18), tilt=rng.uniform(-0.35, 0.35, 2), rib=0.1, profile=0.75)
    if k > 0:
        for _ in range(9 if k == 1 else 17):
            _, at, _ = leaves[rng.integers(len(leaves))]
            s.dot(at, rng.uniform(0.026, 0.036), vary(rng, (0.36, 0.14, 0.42), 0.15), petals=5, turn=rng.uniform(0, 6), center=(0.55, 0.40, 0.42))
    return s


def rosemary(rng, k, solid):
    """Needles up every stem, dark above and pale beneath; a few blue flowers."""
    s = Sheet()
    dark, pale = (0.062, 0.096, 0.044), (0.150, 0.180, 0.115)
    stems = [(rng.uniform(-0.05, 1.05), rng.uniform(-0.25, 0.3), rng.uniform(-0.35, 0.35), rng.uniform(0.5, 1.0)) for _ in range(44)] if solid else \
            [(0.5 + rng.uniform(-0.06, 0.06), 0.0, a + rng.uniform(-0.06, 0.06), rng.uniform(0.62, 0.95)) for a in np.linspace(-0.52, 0.52, 7)]
    order = list(range(len(stems)))
    rng.shuffle(order)
    for q in order:
        x, y, a, L = stems[q]
        curve = -a * 0.5
        def along(t):
            return (x + math.sin(a + curve * t * 0.5) * L * t, y + math.cos(a + curve * t * 0.5) * L * t)
        for i in range(8):
            s.stem(along(i * 0.12), along(i * 0.12 + 0.13), 0.010, (0.17, 0.13, 0.09))
        m = int(L / 0.0085)
        for i in range(m):
            t = i / m
            b = a + curve * t
            at = along(t)
            side = 1 if i % 2 else -1
            s.leaf(at, b + side * rng.uniform(0.35, 0.95), rng.uniform(0.065, 0.10) * (1 - 0.45 * t), 0.0135, vary(rng, pale if rng.random() < 0.28 else dark), tilt=(side * 0.3, 0.1), rib=0.25, profile=0.6, shade=0.7)
        if k == 2 and not solid:
            for _ in range(5):
                t = rng.uniform(0.35, 0.9)
                s.dot((along(t)[0] + rng.uniform(-0.03, 0.03), along(t)[1]), 0.013, (0.28, 0.30, 0.62), petals=4, turn=rng.uniform(0, 3))
    return s


def lantana(rng, k, solid):
    """Rough toothed leaves in pairs, and round heads of small flowers, yellow turning orange and pink."""
    s = Sheet()
    green = (0.078, 0.128, 0.030)
    if solid:
        for _ in range(380):
            s.leaf((rng.uniform(-0.05, 1.05), rng.uniform(-0.1, 1.0)), rng.uniform(-3.1, 3.1), rng.uniform(0.16, 0.24), rng.uniform(0.10, 0.15),
                   vary(rng, green, 0.32), tilt=rng.uniform(-0.4, 0.4, 2), rib=0.35, profile=0.72, wavy=0.05)
        return s
    twigs = [((0.5, 0.0), 0.0, 0.8), ((0.5, 0.1), -0.65, 0.62), ((0.5, 0.1), 0.65, 0.62)]
    leaves = []
    for root, a, L in twigs:
        s.stem(root, (root[0] + math.sin(a) * L, root[1] + math.cos(a) * L), 0.012, (0.13, 0.13, 0.06))
        for i in range(8):
            t = (i + 0.7) / 8
            for side in (-1, 1):
                leaves.append((t, (root[0] + math.sin(a) * L * t, root[1] + math.cos(a) * L * t), a + side * rng.uniform(0.7, 1.25)))
    leaves.sort(key=lambda q: q[0] + rng.uniform(-0.3, 0.3))
    for t, at, a in leaves:
        s.leaf(at, a, rng.uniform(0.15, 0.22) * (1.1 - 0.35 * t), rng.uniform(0.09, 0.125) * (1.1 - 0.35 * t), vary(rng, green), tilt=rng.uniform(-0.35, 0.35, 2), rib=0.4, profile=0.72, wavy=0.05)
    if k > 0:
        heads = [(0.5, 0.82), (0.5 - 0.37, 0.60), (0.5 + 0.37, 0.60)][: 3 if k == 1 else 2]
        outer = (0.62, 0.17, 0.03) if k == 1 else (0.60, 0.12, 0.20)
        for hx, hy in heads:
            hx += rng.uniform(-0.04, 0.04)
            for ring, count in ((0.074, 13), (0.047, 8), (0.018, 3)):
                for i in range(count):
                    t = i / count * 2 * math.pi + ring * 40
                    c = np.array(outer) * (ring / 0.074) + np.array((0.70, 0.46, 0.03)) * (1 - ring / 0.074)
                    s.dot((hx + math.cos(t) * ring, hy + math.sin(t) * ring * 0.8), 0.021, vary(rng, c, 0.12), petals=4, turn=rng.uniform(0, 3), center=(0.70, 0.30, 0.02))
    return s


SPECIES = [yaupon, sage, rosemary, lantana]


def atlas():
    n = CELL * 4
    rgb, a, nor = np.zeros((n, n, 3)), np.zeros((n, n)), np.zeros((n, n, 3))
    nor[..., 2] = 1
    for j, make in enumerate(SPECIES):
        for i in range(4):
            c, m, q = make(np.random.default_rng(100 * j + i + 3), i, i == 3).done()
            if i == 3:
                m = np.ones_like(m)
                low = c.sum(-1, keepdims=True) < 0.01
                c = np.where(low, c + 0.012, c)
            y, x = j * CELL, i * CELL
            rgb[y:y + CELL, x:x + CELL], a[y:y + CELL, x:x + CELL], nor[y:y + CELL, x:x + CELL] = c, m, q
    vl.save_rgba(os.path.join(OUT, "textures", "leaf_yard_diff.png"), srgb(np.clip(rgb, 0, 1)).astype(np.float32), a.astype(np.float32))
    # Up in the picture is up in the normal map (OpenGL's way round, as the other leaves).
    Image.fromarray(((nor * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, "textures", "leaf_yard_nor.jpg"), quality=90)


def succulent():
    """Colours for the long blades, across and along: century plant, blue-grey with pale margins; sotol; dry skirt; flower stalk."""
    h, w = 256, 256
    v = np.linspace(0, 1, h)[:, None]           # 0 the tip (top), 1 the base
    rgb = np.zeros((h, w, 3))
    rng = np.random.default_rng(9)
    strips = [((0.135, 0.185, 0.130), (0.46, 0.44, 0.27)), ((0.150, 0.180, 0.105), (0.34, 0.32, 0.17)), ((0.30, 0.225, 0.125), (0.20, 0.14, 0.075)), ((0.115, 0.165, 0.055), (0.24, 0.24, 0.10))]
    for k, (body, margin) in enumerate(strips):
        x = np.linspace(-1, 1, 64)[None, :]
        streak = np.interp(np.linspace(0, 40, 64), np.arange(41), rng.uniform(0.9, 1.1, 41))[None, :]
        band = 1 + 0.10 * np.sin(v * 22 + np.abs(x) * 5) * (k == 0)        # the prints of its neighbours, from the bud
        base = np.array(body)[None, None] * (streak * band * (0.80 + 0.35 * v))[..., None]
        m = np.clip((np.abs(x) - 0.86) / 0.06, 0, 1)[..., None] * (np.sin(v * 190) * 0.35 + 0.65)[..., None]
        c = base * (1 - m) + np.array(margin)[None, None] * m
        tip = np.clip((0.045 - v) / 0.02, 0, 1)[..., None]
        c = c * (1 - tip) + np.array((0.05, 0.022, 0.012))[None, None] * tip
        pale = np.clip((v - 0.86) / 0.14, 0, 1)[..., None] * 0.6
        c = c * (1 - pale) + np.array((0.32, 0.34, 0.20))[None, None] * pale
        rgb[:, k * 64:(k + 1) * 64] = c
    Image.fromarray((srgb(np.clip(rgb, 0, 1)) * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, "textures", "leaf_agave_diff.jpg"), quality=92)


# ------------------------------------------------------------------------------------------------ meshes

LEAF = {"yard": dict(kind="leaf", color="../textures/leaf_yard_diff.png", normal="../textures/leaf_yard_nor.jpg", roughness=0.6, translucency=0.45, alphaCutoff=0.42),
        "agave": dict(kind="leaf", color="../textures/leaf_agave_diff.jpg", roughness=0.6, translucency=0.15, alphaCutoff=0.1)}


def cell_uv(row, col, inset=0.004):
    return (col / 4 + inset, row / 4 + inset, (col + 1) / 4 - inset, (row + 1) / 4 - inset)


def lobes(rng, H, R, count, tight):
    """The shrub's outline: a few round masses that together make `H` by `R`."""
    out = [(np.array([0, H * 0.47, 0]), np.array([R * 0.86, H * 0.50, R * 0.86]))]
    for i in range(count):
        a = i / count * 2 * math.pi + rng.uniform(-0.4, 0.4)
        r = R * rng.uniform(0.40, 0.52) * (1 - tight)
        s = R * rng.uniform(0.42, 0.56)
        y = H * rng.uniform(0.30, 0.72)
        c = np.array([math.cos(a) * r, y, math.sin(a) * r])
        k = np.array([s, min(s * rng.uniform(0.85, 1.15), H - y, y), s])
        over = math.hypot(c[0], c[2]) + s
        if over > R:
            k[[0, 2]] *= R / over
        out.append((c, k))
    return out


def leafy(rng, row, H, R, cards, card, count=6, tight=0.0, upright=0.0, flowers=0.35, far=False):
    m = vl.MeshBuilder()
    L = lobes(rng, H, R, count, tight)
    # The dark inside, solid leaves: nothing is seen through a yard's shrub.
    u0, v0, u1, v1 = cell_uv(row, 3)
    seg, rings = (8, 5) if far else (12, 7)
    for c, k in L:
        P, N, T, AO = [], [], [], []
        for j in range(rings + 1):
            ph = j / rings * math.pi
            for i in range(seg + 1):
                th = i / seg * 2 * math.pi
                d = np.array([math.sin(ph) * math.cos(th), math.cos(ph), math.sin(ph) * math.sin(th)])
                wob = 0.80 + 0.06 * math.sin(th * 3 + j) if i < seg else 0.80 + 0.06 * math.sin(j)
                p = c + d * k * wob
                p[1] = max(p[1], 0.02)
                P.append(p)
                N.append(vl.normalize(d / k))
                # Laid on without mirroring at the seam: the cell repeats up and down its own middle.
                T.append((u0 + (u1 - u0) * abs((i / seg * 4) % 2 - 1), v0 + (v1 - v0) * abs((j / rings * 2) % 2 - 1)))
                AO.append(0.16 + 0.34 * max(0, p[1] / H) ** 1.2)
        I = []
        for j in range(rings):
            for i in range(seg):
                a = j * (seg + 1) + i
                I += [a, a + 1, a + seg + 1, a + 1, a + seg + 2, a + seg + 1]
        m.add("yard", P, N, T, AO, np.tile([0.4, 0.0, 0.3], (len(P), 1)), I)
    mid = np.array([0, H * 0.42, 0])
    made = 0
    while made < cards:
        c, k = L[rng.integers(len(L))] if rng.random() < 0.72 else L[0]
        d = vl.normalize(rng.normal(size=3))
        if d[1] < -0.55:
            continue
        p = c + d * k * rng.uniform(0.86, 1.0)
        # Not inside another mass.
        if any(np.sum(((p - c2) / k2) ** 2) < 0.72 for c2, k2 in L):
            continue
        p[1] = max(p[1], 0.03)
        made += 1
        out = vl.normalize(d / k)
        lean = rng.uniform(0.25, 1.0)
        a, b = vl.frame_from(out)
        t = rng.uniform(0, 2 * math.pi)
        along = vl.normalize((a * math.cos(t) + b * math.sin(t)) * (1.1 - lean) + out * lean + np.array([0, 0.45 + upright, 0]))
        across = vl.normalize(np.cross(along, out) + rng.normal(size=3) * 0.35)
        across = vl.normalize(across - along * np.dot(across, along))
        s = card * rng.uniform(0.75, 1.2)
        root = p - along * s * 0.45 - out * 0.02
        col = int(rng.integers(1, 3)) if rng.random() < flowers and p[1] > H * 0.3 else 0
        u0, v0, u1, v1 = cell_uv(row, col)
        face = np.cross(across, along)
        if np.dot(face, out) < 0:
            face = -face
        crown = vl.normalize((p - mid) / np.array([R, H * 0.6, R]))
        P, N, T, AO, W = [], [], [], [], []
        # Bent back a little at the tip: a card in two halves.
        # (Far off it is one flat piece.)
        for r, (h, bow) in enumerate(((0.0, 0.0), (1.0, 0.0)) if far else ((0.0, 0.0), (0.55, 0.05), (1.0, -0.05))):
            for side in (-0.5, 0.5):
                q = root + along * s * h + across * s * side + out * s * bow
                q[1] = max(q[1], 0.01)
                P.append(q)
                N.append(vl.normalize(crown * 0.75 + face * 0.55 + out * 0.3))
                T.append((u0 + (u1 - u0) * (side + 0.5), v1 + (v0 - v1) * h))
                AO.append((0.55 + 0.45 * h) * (0.45 + 0.55 * min(1, max(0, q[1] / H) * 1.5)))
                W.append((0.6, h, rng.random() if r == 0 and side < 0 else 0.37))
        m.add("yard", P, N, T, AO, W, [0, 1, 2, 1, 3, 2] if far else [0, 1, 2, 1, 3, 2, 2, 3, 4, 3, 5, 4])
    return m


def rosette(rng, H, R, leaves, width, strip, bend, stiff, far=False, skirt=0, thick=0.0):
    """Long blades from one heart: century plant, sotol."""
    m = vl.MeshBuilder()
    golden = math.pi * (3 - math.sqrt(5))
    segs = 3 if far else 7
    total = leaves + skirt
    for i in range(total):
        dead = i >= leaves
        t = (i + 0.5) / leaves if not dead else 1.0
        # From straight up in the heart to flat at the rim.
        rise = (1 - t) ** 0.85 * 1.45 + 0.10 if not dead else rng.uniform(-0.35, -0.05)
        a = i * golden + rng.uniform(-0.08, 0.08)
        out = np.array([math.cos(a), 0, math.sin(a)])
        d = out * math.cos(rise) + np.array([0, math.sin(rise), 0])
        L = math.hypot(R * math.cos(rise), H * math.sin(rise)) * rng.uniform(0.88, 1.05) * (0.75 if dead else 1)
        w = width * rng.uniform(0.85, 1.1)
        side = np.array([-out[2], 0, out[0]])
        up = np.cross(side, d)
        up = up if up[1] > 0 or abs(up[1]) < 0.2 else -up
        k = 2 if dead else strip
        P, N, T, AO, W, I = [], [], [], [], [], []
        for j in range(segs + 1):
            s = j / segs
            wide = w * 0.5 * ((0.62 + 1.25 * s - 0.5 * s * s) if s < 0.45 else 1.0813 * math.cos((s - 0.45) / 0.55 * math.pi / 2) ** 0.8 + 0.0) if strip == 0 else w * 0.5 * (1 - s) ** 0.6 * (1.5 if s < 0.12 else 1)
            c = np.array([0, 0.10, 0]) + d * L * s + np.array([0, -bend * L * s * s, 0]) + out * bend * L * 0.2 * s * s
            c[1] = max(c[1], 0.015)
            for x in (-1.0, 0.0, 1.0):
                # Cupped, like a gutter.
                q = c + side * wide * x + up * (abs(x) * wide * (0.55 if strip == 0 else 0.3))
                P.append(q)
                n = up - side * x * 0.6
                N.append(vl.normalize(n))
                T.append(((k + 0.5 + x * 0.47) / 4, 1 - s * 0.985 - 0.005))
                AO.append((0.30 + 0.70 * min(1, s * 1.8)) * (0.6 if dead else 1))
                W.append((s * stiff, 0.0, (i * 0.618) % 1))
            if j < segs:
                o = j * 3
                for z in (0, 1):
                    I += [o + z, o + z + 1, o + z + 3, o + z + 1, o + z + 4, o + z + 3]
        m.add("agave", P, N, T, AO, W, I)
    return m


def main():
    atlas()
    succulent()
    os.makedirs(os.path.join(OUT, "yard"), exist_ok=True)
    #        name, near, far: as large as the yard bushes they stand in for (2.2 m high, 1.7 m round, before their scale)
    plans = [
        ("yaupon_a", lambda r, far: leafy(r, 0, 2.2, 1.65, 420 if far else 1300, 0.62 if far else 0.40, flowers=0.12, far=far)),
        ("yaupon_b", lambda r, far: leafy(r, 0, 2.25, 1.6, 420 if far else 1300, 0.62 if far else 0.40, count=8, flowers=0.45, far=far)),
        ("yaupon_ball", lambda r, far: leafy(r, 0, 2.1, 1.55, 400 if far else 1500, 0.52 if far else 0.31, count=3, tight=0.75, flowers=0.0, far=far)),
        ("sage_a", lambda r, far: leafy(r, 1, 2.2, 1.65, 420 if far else 1300, 0.62 if far else 0.42, count=7, upright=0.4, flowers=0.6, far=far)),
        ("rosemary_a", lambda r, far: leafy(r, 2, 2.0, 1.7, 420 if far else 1200, 0.74 if far else 0.52, count=7, upright=1.1, flowers=0.3, far=far)),
        ("lantana_a", lambda r, far: leafy(r, 3, 2.0, 1.75, 380 if far else 1100, 0.66 if far else 0.46, count=8, upright=0.2, flowers=0.62, far=far)),
        ("agave_a", lambda r, far: rosette(r, 2.0, 1.75, 34 if far else 46, 0.44, 0, 0.10, 0.10, far=far, skirt=0 if far else 5)),
        ("sotol_a", lambda r, far: rosette(r, 1.9, 1.7, 110 if far else 260, 0.14 if far else 0.07, 1, 0.22, 0.6, far=far, skirt=0 if far else 30)),
    ]
    entries = []
    for k, (name, make) in enumerate(plans):
        tris = []
        for lod in (0, 1):
            m = make(np.random.default_rng(40 + k), lod == 1)
            vl.write_gltf(os.path.join(OUT, "yard", f"{name}_lod{lod}.gltf"), m, LEAF)
            tris.append(m.triangles())
            P = np.concatenate([np.concatenate(p["P"]) for p in m.parts.values()])
        entries.append({"name": name, "lod0": f"yard/{name}_lod0.gltf", "lod1": f"yard/{name}_lod1.gltf", "height": float(P[:, 1].max()),
                        "radius": float(np.hypot(P[:, 0], P[:, 2]).max()), "kind": "plant"})
        print(name, tris, round(entries[-1]["height"], 2), round(entries[-1]["radius"], 2))
    # And low wild ones, as large as the bush props they are drawn in place of (fr_bush_a, fr_bush_b).
    brush = {}
    for prop, name, H, R, near, card in (("fr_bush_a", "brush_a", 1.0, 1.95, 1700, 0.30), ("fr_bush_b", "brush_b", 0.66, 1.42, 1100, 0.24)):
        for lod in (0, 1):
            m = leafy(np.random.default_rng(80 + len(brush)), 0, H, R, 420 if lod else near, card * (1.75 if lod else 1), count=9, flowers=0.25, far=lod == 1)
            vl.write_gltf(os.path.join(OUT, "yard", f"{name}_lod{lod}.gltf"), m, LEAF)
            print(name, m.triangles())
        brush[prop] = {"name": name, "lod0": f"yard/{name}_lod0.gltf", "lod1": f"yard/{name}_lod1.gltf", "height": H, "radius": R, "kind": "plant"}
    p = os.path.join(OUT, "scans.json")
    doc = json.load(open(p))
    doc["yard"], doc["brush"] = entries, brush
    with open(p, "w") as f:
        json.dump(doc, f, indent=1)


if __name__ == "__main__":
    main()
