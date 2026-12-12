#!/usr/bin/env python3
"""Makes the battle royale's loot: a thing of its own for each kind, at its real size, so each is known on the ground
by its shape before its colour.

    light rounds     a small olive steel ammo can with an amber band
    heavy rounds     a big wide ammo can, darker, with two green bands
    marksman rounds  an open carton of long brass rifle cartridges, blue label
    shells           an open box of twenty-five red 12-gauge shells standing crimp up, red label
    shield plate     a curved ceramic plate in a fabric cover, its binding and bars white (I), blue (II) or purple (III),
                     and thicker at each level
    patch kit        a vacuum-sealed field dressing with a gauze roll beside it
    med pack         a white hard first-aid case with a green cross on the lid
    shield cell      a metal-capped cylinder with a lit blue charge window
    shield pack      a heavy battery block with a lit blue charge bar and a strap handle
    cash             a strapped stack of greenish banknotes with a few loose ones fanned on top, built 1.6 times real
                     size so it is noticed on the ground

Usage: python3 -I Tools/build_loot.py <project root> [name ...]     (names like loot_ammo_shells; none: all of them)

Each lies on the ground at y = 0, centred, its long side along X. Writes Assets/models/loot_<kind>/. Needs numpy and
Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(sys.argv[1])
SIZE = 1024
RNG = np.random.default_rng(11)


# MARK: meshes

class Mesh:
    def __init__(self):
        self.p, self.n, self.uv, self.idx = [], [], [], []

    def grid(self, rows, wrap=False, flip=False):
        """rows of (position, uv) or (position, uv, normal)."""
        start, count = len(self.p), len(rows[0])
        for row in rows:
            for item in row:
                self.p.append(np.array(item[0], dtype=np.float64))
                self.uv.append(item[1])
                self.n.append(None if len(item) < 3 else np.array(item[2], dtype=np.float64))
        for r in range(len(rows) - 1):
            for c in range(count if wrap else count - 1):
                a, b = start + r * count + c, start + r * count + (c + 1) % count
                d, e = a + count, b + count
                self.idx += [(a, d, b), (b, d, e)] if flip else [(a, b, d), (b, e, d)]

    def transform(self, start, matrix):
        """Moves everything added since `start` by a 4x4 matrix."""
        rot = matrix[:3, :3]
        for i in range(start, len(self.p)):
            self.p[i] = rot @ self.p[i] + matrix[:3, 3]
            if self.n[i] is not None:
                self.n[i] = rot @ self.n[i]

    def finish(self):
        p = np.array(self.p)
        face_n = np.zeros_like(p)
        for a, b, c in self.idx:
            f = np.cross(p[b] - p[a], p[c] - p[a])
            face_n[a] += f
            face_n[b] += f
            face_n[c] += f
        n = np.array([given if given is not None else face_n[i] for i, given in enumerate(self.n)])
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
        return (p.astype(np.float32), n.astype(np.float32), np.array(self.uv, dtype=np.float32),
                np.array(self.idx, dtype=np.uint32).reshape(-1))


def translate(x, y, z):
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    return m


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0, 0], [0, c, -s, 0], [0, s, c, 0], [0, 0, 0, 1]])


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s, 0], [0, 1, 0, 0], [-s, 0, c, 0], [0, 0, 0, 1]])


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0, 0], [s, c, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])


FACES = {  # normal axis, sign, the two axes across it (u, v), and whether the winding flips
    "+x": (0, 1, 2, 1), "-x": (0, -1, 2, 1), "+y": (1, 1, 0, 2), "-y": (1, -1, 0, 2), "+z": (2, 1, 0, 1), "-z": (2, -1, 0, 1),
}


def rbox(m, centre, size, radius, uv, seg=3):
    """A box with rounded edges. `uv(face, a, b)` maps a face ("+x"...) and where on it (0-1 each way) to the picture."""
    c, h = np.array(centre, dtype=np.float64), np.array(size, dtype=np.float64) * 0.5
    r = min(radius, *(h * 0.98))
    inner = h - r

    def ts(axis):
        # From the edge (-h) in round the bevel to where the flat begins (-h + r), then out the other side. (In the
        # other order the rows fold back on themselves and every bevel strip comes out inside out.)
        lo = [-h[axis] + r * (1 - math.sin(math.pi / 2 * k / seg)) for k in range(seg, -1, -1)]
        return lo + [-x for x in reversed(lo)]

    for name, (axis, sign, ua, va) in FACES.items():
        rows = []
        for tb in ts(va):
            row = []
            for ta in ts(ua):
                p = np.zeros(3)
                p[axis], p[ua], p[va] = sign * h[axis], ta, tb
                q = np.clip(p, -inner, inner)
                d = p - q
                ln = np.linalg.norm(d)
                normal = d / ln if ln > 1e-9 else np.eye(3)[axis] * sign
                p = q + normal * r if ln > 1e-9 else p
                row.append((c + p, uv(name, (ta + h[ua]) / (2 * h[ua]), (tb + h[va]) / (2 * h[va])), normal))
            rows.append(row)
        # The two axes across a face make a right-handed pair with its normal for +x, +y, +z when listed as here.
        right_handed = np.dot(np.cross(np.eye(3)[ua], np.eye(3)[va]), np.eye(3)[axis] * sign) > 0
        m.grid(rows, flip=not right_handed)


def lathe(m, profile, sides, uv, axis_matrix=None, flip=False):
    """Turns a profile of (x, radius) round the X axis, closed at either end by a radius of 0. `uv(round, along)`."""
    start = len(m.p)
    rows = []
    n = len(profile)
    for k, (x, r) in enumerate(profile):
        rows.append([((x, math.cos(2 * math.pi * s / sides) * r, math.sin(2 * math.pi * s / sides) * r), uv(s / sides, k / (n - 1)))
                     for s in range(sides + 1)])
    m.grid(rows, flip=flip)
    if axis_matrix is not None:
        m.transform(start, axis_matrix)


# MARK: pictures

class Atlas:
    """One picture per model, cut into regions. Each region is painted on its own: colour, roughness, metalness."""

    def __init__(self):
        self.colour = np.zeros((SIZE, SIZE, 3), dtype=np.float32)
        self.rough = np.full((SIZE, SIZE), 0.6, dtype=np.float32)
        self.metal = np.zeros((SIZE, SIZE), dtype=np.float32)
        self.ao = np.ones((SIZE, SIZE), dtype=np.float32)

    @staticmethod
    def noise(blur, seed):
        rng = np.random.default_rng(seed)
        img = Image.fromarray((rng.random((SIZE, SIZE)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur))
        a = np.asarray(img, dtype=np.float32) / 255.0
        return (a - a.mean()) / max(a.std(), 1e-6)

    def fill(self, region, colour, rough, metal, grain=0.06, blotch=0.08, seed=1):
        x0, y0, x1, y1 = [int(round(v * SIZE)) for v in region]
        g = self.noise(1.0, seed)[y0:y1, x0:x1]
        b = self.noise(18, seed + 100)[y0:y1, x0:x1]
        k = 1 + grain * g + blotch * b
        self.colour[y0:y1, x0:x1] = np.array(colour, dtype=np.float32) * k[..., None]
        self.rough[y0:y1, x0:x1] = rough + 0.05 * b
        self.metal[y0:y1, x0:x1] = metal

    def stripe(self, region, v0, v1, colour, rough=None, metal=None, horizontal=True):
        """Paints a band across a region, from v0 to v1 of its height (or width)."""
        x0, y0, x1, y1 = region
        if horizontal:
            r = (x0, y0 + (y1 - y0) * v0, x1, y0 + (y1 - y0) * v1)
        else:
            r = (x0 + (x1 - x0) * v0, y0, x0 + (x1 - x0) * v1, y1)
        self.shape(r, colour, rough, metal)

    def shape(self, rect, colour, rough=None, metal=None, mask=None):
        x0, y0, x1, y1 = [int(round(v * SIZE)) for v in rect]
        sl = (slice(y0, y1), slice(x0, x1))
        g = 1 + 0.05 * self.noise(1.0, 5)[sl]
        if mask is None:
            self.colour[sl] = np.array(colour, dtype=np.float32) * g[..., None]
            if rough is not None:
                self.rough[sl] = rough
            if metal is not None:
                self.metal[sl] = metal
        else:
            mk = mask[..., None]
            self.colour[sl] = self.colour[sl] * (1 - mk) + np.array(colour, dtype=np.float32) * g[..., None] * mk
            if rough is not None:
                self.rough[sl] = self.rough[sl] * (1 - mask) + rough * mask
            if metal is not None:
                self.metal[sl] = self.metal[sl] * (1 - mask) + metal * mask

    def drawn(self, rect, draw, colour, rough=None, metal=None, blur=0.8):
        """Paints whatever `draw(ImageDraw, w, h)` draws in white into a mask over `rect`."""
        x0, y0, x1, y1 = [int(round(v * SIZE)) for v in rect]
        img = Image.new("L", (x1 - x0, y1 - y0), 0)
        draw(ImageDraw.Draw(img), x1 - x0, y1 - y0)
        mask = np.asarray(img.filter(ImageFilter.GaussianBlur(blur)), dtype=np.float32) / 255.0
        self.shape(rect, colour, rough, metal, mask=mask)

    def wear(self, region, amount, colour, width=0.06, seed=3):
        """Worn, brighter edges round a region: where paint rubs off the corners of a can."""
        x0, y0, x1, y1 = [int(round(v * SIZE)) for v in region]
        h, w = y1 - y0, x1 - x0
        yy, xx = np.mgrid[0:h, 0:w]
        edge = np.minimum(np.minimum(xx / w, 1 - xx / w), np.minimum(yy / h, 1 - yy / h))
        chips = self.noise(2.5, seed)[y0:y1, x0:x1]
        mask = np.clip((width - edge) / width, 0, 1) * np.clip(chips * 0.8 + 0.2, 0, 1) * amount
        self.shape(region, colour, 0.35, 0.9, mask=mask)

    def save(self, folder, name):
        os.makedirs(folder, exist_ok=True)
        Image.fromarray((np.clip(self.colour, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
        orm = np.stack([self.ao, np.clip(self.rough, 0.04, 1), np.clip(self.metal, 0, 1)], axis=-1)
        Image.fromarray((np.clip(orm, 0, 1) * 255).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)


def region_uv(region):
    x0, y0, x1, y1 = region
    return lambda a, b: (x0 + (x1 - x0) * a, y0 + (y1 - y0) * b)


def write(name, mesh, atlas):
    folder = os.path.join(ROOT, "Assets", "models", name)
    atlas.save(folder, name)
    p, n, uv, idx = mesh.finish()
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_loot.py", "copyright": "CC0"},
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
    lo, hi = p.min(0), p.max(0)
    print("%-20s %6d triangles, %3.0f x %3.0f x %3.0f cm" % (name, len(idx) // 3, *((hi - lo) * 100)))


# Linear colours (the pictures are saved with the usual gamma).
def lin(r, g, b):
    return tuple((c / 255.0) ** 2.2 for c in (r, g, b))


AMBER = lin(242, 178, 40)
TEAL = lin(70, 205, 150)
BLUE = lin(95, 135, 255)
GREEN_CROSS = lin(60, 200, 85)
CELL_BLUE = lin(110, 200, 255)
# A lit charge window: as bright a blue as a picture holds; the game adds the glow.
LIT_BLUE = lin(120, 215, 255)


# MARK: the ammo cans

def ammo_can(name, length, width, height, paint, bands, band_colour, seed):
    """A steel ammo can: the body, a lid lip standing proud round the top, the latch at one end and the carry handle
    folded flat on the lid."""
    m, a = Mesh(), Atlas()
    side, top, steel, black = (0, 0, 0.5, 0.62), (0.5, 0, 1, 0.62), (0, 0.66, 0.5, 1), (0.5, 0.66, 1, 1)
    a.fill(side, paint, 0.62, 0.15, seed=seed)
    a.fill(top, [c * 0.92 for c in paint], 0.6, 0.15, seed=seed + 1)
    a.fill(steel, lin(80, 82, 80), 0.42, 0.85, seed=seed + 2)
    a.fill(black, lin(22, 23, 22), 0.55, 0.3, seed=seed + 3)
    # Bands round the body near the top, in the colour of the rounds; then a little stencilled panel.
    for v0, v1 in bands:
        a.stripe(side, v0, v1, band_colour, 0.55, 0.1)
    # Stencilled lot marks: two short lines of yellowed paint, as on a real can.
    def stencil(d, w, h):
        for row, count in ((0.15, 9), (0.6, 6)):
            for i in range(count):
                x = w * (0.04 + 0.1 * i)
                d.rectangle([x, h * row, x + w * 0.065, h * (row + 0.25)], fill=255)
    a.drawn((0.10, 0.42, 0.40, 0.54), stencil, lin(190, 180, 140), 0.6, 0.05, blur=1.5)
    a.wear(side, 0.9, lin(120, 118, 110), seed=seed + 4)
    a.wear(top, 0.9, lin(120, 118, 110), seed=seed + 5)

    def body_uv(face, u, v):
        if face in ("+y", "-y"):
            return region_uv(top)(u, v)
        # Sides: across the face, and up it; the picture's top is the can's top.
        return region_uv(side)(u, 1 - v)

    lid = 0.022
    rbox(m, (0, (height - lid) / 2, 0), (length, height - lid, width), 0.006, body_uv)
    # The lid: a little wider and longer than the body, its edge a rolled lip.
    rbox(m, (0, height - lid / 2, 0), (length + 0.008, lid, width + 0.008), 0.005, lambda f, u, v: region_uv(top)(u, v))
    # The latch: a hinged lever up the end of the can.
    rbox(m, (length / 2 + 0.008, height - 0.05, 0), (0.012, 0.075, width * 0.42), 0.003, lambda f, u, v: region_uv(steel)(u, v))
    # The handle, folded flat along the top: a bar on two short posts.
    for x in (-length * 0.22, length * 0.22):
        rbox(m, (x, height + 0.006, 0), (0.012, 0.012, 0.012), 0.002, lambda f, u, v: region_uv(black)(u, v))
    rbox(m, (0, height + 0.015, 0), (length * 0.5, 0.01, 0.022), 0.004, lambda f, u, v: region_uv(black)(u, v))
    write(name, m, a)


# MARK: the marksman cartridges

def cartridges():
    m, a = Mesh(), Atlas()
    card, label, inside, brass, copper = (0, 0, 0.5, 0.5), (0.5, 0, 1, 0.5), (0, 0.5, 0.5, 1), (0.5, 0.5, 0.75, 1), (0.75, 0.5, 1, 1)
    a.fill(card, lin(150, 115, 72), 0.85, 0.0, grain=0.1, seed=21)
    a.fill(label, lin(236, 232, 220), 0.8, 0.0, seed=22)
    a.stripe(label, 0.0, 0.42, BLUE, 0.7, 0.0)
    a.stripe(label, 0.8, 0.9, BLUE, 0.7, 0.0)
    a.drawn((0.56, 0.24, 0.94, 0.36), lambda d, w, h: [d.rectangle([w * (0.04 + 0.12 * i), h * 0.2, w * (0.04 + 0.12 * i) + w * 0.08, h * 0.8], fill=255) for i in range(8)],
            lin(40, 40, 46), 0.7, 0.0)
    a.fill(inside, lin(70, 52, 30), 0.9, 0.0, seed=23)
    a.fill(brass, lin(205, 160, 70), 0.3, 1.0, grain=0.03, blotch=0.12, seed=24)
    a.fill(copper, lin(190, 105, 60), 0.32, 1.0, grain=0.03, seed=25)
    # A carton of twenty, its top torn open, the rounds standing in a 5 x 4 tray.
    L, W, H = 0.15, 0.082, 0.056

    def carton_uv(face, u, v):
        if face == "+y":
            return region_uv(inside)(u, v)
        if face in ("+z", "-z"):
            return region_uv(label)(u, 1 - v)
        return region_uv(card)(u, v)

    rbox(m, (0, H / 2, 0), (L, H, W), 0.002, carton_uv)
    # The torn-back lid, folded down flat beside it.
    rbox(m, (0, 0.0015, W / 2 + W * 0.45), (L, 0.003, W * 0.9), 0.001, lambda f, u, v: region_uv(label if f == "+y" else card)(u, v))
    # The rounds: a long bottlenecked case and a pointed bullet, standing up out of the tray.
    case_r, neck_r = 0.0062, 0.0043
    for i in range(5):
        for j in range(4):
            x, z = -L / 2 + L * (i + 0.5) / 5, -W / 2 + W * (j + 0.5) / 4
            prof = [(0.0, 0.0001), (0.0, case_r), (0.050, case_r), (0.054, neck_r), (0.060, neck_r)]
            lathe(m, prof, 10, region_uv(brass), rot_z(math.pi / 2) @ np.eye(4), flip=False)
            m.transform(len(m.p) - 11 * len(prof), translate(x, H - 0.035, z))
            tip = [(0.060, neck_r * 0.98), (0.068, neck_r * 0.92), (0.078, neck_r * 0.45), (0.082, 0.0001)]
            lathe(m, tip, 10, region_uv(copper), rot_z(math.pi / 2) @ np.eye(4))
            m.transform(len(m.p) - 11 * len(tip), translate(x, H - 0.035, z))
    write("loot_ammo_marksman", m, a)


# MARK: the shotgun shells

SHELL_RED = lin(242, 77, 64)    # the shells' loot colour


def shells():
    """An open box of twenty-five 12-gauge shells: a card box with a red label round it, its lid folded back flat
    beside it, the shells standing crimp up in five rows of five, a red hull and a brass head showing over the rim."""
    m, a = Mesh(), Atlas()
    card, label, inside, hull, crimp, brass = ((0, 0, 0.5, 0.5), (0.5, 0, 1, 0.5), (0, 0.5, 0.5, 1), (0.5, 0.5, 0.75, 0.75),
                                               (0.75, 0.5, 1, 0.75), (0.5, 0.75, 1, 1))
    a.fill(card, lin(232, 226, 210), 0.82, 0.0, grain=0.08, seed=41)
    a.fill(label, lin(236, 232, 220), 0.8, 0.0, seed=42)
    a.stripe(label, 0.0, 0.5, SHELL_RED, 0.7, 0.0)
    a.stripe(label, 0.84, 0.92, SHELL_RED, 0.7, 0.0)
    a.drawn((0.56, 0.30, 0.94, 0.42), lambda d, w, h: [d.rectangle([w * (0.04 + 0.12 * i), h * 0.2, w * (0.04 + 0.12 * i) + w * 0.08, h * 0.8], fill=255) for i in range(6)],
            lin(40, 40, 46), 0.7, 0.0)
    a.stripe(card, 0.0, 0.3, SHELL_RED, 0.7, 0.0)
    a.fill(inside, lin(120, 112, 98), 0.9, 0.0, seed=43)
    a.fill(hull, lin(168, 26, 22), 0.42, 0.0, grain=0.04, seed=44)
    # The hull's fine ribs, along it.
    x0, y0, x1, y1 = [int(round(v * SIZE)) for v in hull]
    for x in range(x0, x1, 4):
        a.colour[y0:y1, x:x + 1] *= 0.72
    a.fill(crimp, lin(150, 24, 20), 0.5, 0.0, seed=45)
    # The star crimp's six folds: the crimped end is turned with "round" across the region, so each fold is an upright line.
    a.drawn(crimp, lambda d, w, h: [d.line([w * (k + 0.5) / 6, h * 0.3, w * (k + 0.5) / 6, h], fill=255, width=max(2, w // 40)) for k in range(6)],
            lin(60, 10, 8), 0.6, 0.0)
    a.fill(brass, lin(205, 160, 70), 0.3, 1.0, grain=0.03, blotch=0.12, seed=46)
    L, W, H = 0.118, 0.118, 0.052

    def box_uv(face, u, v):
        if face == "+y":
            return region_uv(inside)(u, v)
        if face in ("+z", "-z", "+x", "-x"):
            return region_uv(label)(u, 1 - v)
        return region_uv(card)(u, v)

    rbox(m, (0, H / 2, 0), (L, H, W), 0.002, box_uv)
    # The lid, folded back flat on the ground beside the box.
    rbox(m, (0, 0.0015, W / 2 + W * 0.47), (L, 0.003, W * 0.92), 0.001, lambda f, u, v: region_uv(card if f == "+y" else inside)(u, v))
    # The shells: a red hull standing out of the box, its crimped end rounded over, a little brass showing at the rim.
    r = 0.0102
    for i in range(5):
        for j in range(5):
            x, z = -L / 2 + L * (i + 0.5) / 5, -W / 2 + W * (j + 0.5) / 5
            base = H - 0.044
            prof = [(0.0, r), (0.050, r), (0.0545, r * 0.93)]
            lathe(m, prof, 12, region_uv(hull), rot_z(math.pi / 2) @ np.eye(4))
            m.transform(len(m.p) - 13 * len(prof), translate(x, base, z))
            top = [(0.0545, r * 0.93), (0.0555, r * 0.6), (0.0545, 0.0001)]
            lathe(m, top, 12, region_uv(crimp), rot_z(math.pi / 2) @ np.eye(4))
            m.transform(len(m.p) - 13 * len(top), translate(x, base, z))
    write("loot_ammo_shells", m, a)


# MARK: shield plates

def plate(level, trim):
    m, a = Mesh(), Atlas()
    cover, binding, mark = (0, 0, 0.62, 1), (0.62, 0, 1, 0.5), (0.62, 0.5, 1, 1)
    a.fill(cover, lin(46, 48, 50), 0.92, 0.0, grain=0.12, blotch=0.05, seed=30 + level)
    # Woven fabric: a fine cross-hatch in the cover.
    x0, y0, x1, y1 = [int(round(v * SIZE)) for v in cover]
    yy, xx = np.mgrid[y0:y1, x0:x1]
    weave = 0.06 * (np.sin(xx * 0.9) * np.sin(yy * 0.9))
    a.colour[y0:y1, x0:x1] *= (1 + weave)[..., None]
    # Tier bars, the level's number of them, and a stitched name tape across the cover.
    def bars(d, w, h):
        for i in range(level):
            cx = w * (0.5 + (i - (level - 1) / 2) * 0.22)
            d.polygon([(cx - w * 0.08, h * 0.25), (cx + w * 0.02, h * 0.25), (cx + w * 0.08, h * 0.75), (cx - w * 0.02, h * 0.75)], fill=255)
    a.drawn((0.10, 0.62, 0.52, 0.80), bars, trim, 0.6, 0.0, blur=1.2)
    a.drawn((0.12, 0.18, 0.50, 0.30), lambda d, w, h: d.rectangle([0, 0, w - 1, h - 1], fill=255), lin(70, 72, 74), 0.85, 0.0)
    a.fill(binding, trim, 0.7, 0.0, grain=0.08, seed=40 + level)
    a.fill(mark, trim, 0.7, 0.0, seed=50 + level)
    # The plate: a shooter's cut (top corners clipped), curved across its width, lying on its back.
    W, Hh, T = 0.25, 0.31, 0.016 + 0.006 * level
    bend = 0.55       # radius of its curve across the width
    cut = 0.06        # the clipped corners

    def outline(t):
        """The plate's outline, from t = 0 to 1, anticlockwise from the bottom middle, in (x, y) on its face."""
        pts = [(0, -Hh / 2), (W / 2, -Hh / 2), (W / 2, Hh / 2 - cut), (W / 2 - cut, Hh / 2), (-W / 2 + cut, Hh / 2), (-W / 2, Hh / 2 - cut), (-W / 2, -Hh / 2), (0, -Hh / 2)]
        seg = np.array([math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1)])
        s = t * seg.sum()
        for i, l in enumerate(seg):
            if s <= l or i == len(seg) - 1:
                f = s / l if l > 0 else 0
                return (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * f, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * f)
            s -= l

    def place(x, y, z_off):
        # Curve across x: the face bows up in the middle, as a plate lies on its back. y on the face runs along -z.
        # Lifted so its curled-down sides rest on the ground.
        ang = x / bend
        lift = (bend - T) * (1 - math.cos(W / 2 / bend))
        return (math.sin(ang) * (bend + z_off), (bend + z_off) * math.cos(ang) - bend + T + lift, -y)

    ring = [outline(k / 64) for k in range(65)]
    # Front and back faces: rows from the middle line out to the outline.
    for z_off, flip, reg in ((0.0, True, cover), (-T, False, cover)):
        rows = []
        for f in np.linspace(0, 1, 9):
            row = []
            for (x, y) in ring:
                px, py = x * f, y * f + (-Hh / 2 + 0) * 0
                u, v = (px + W / 2) / W, (py + Hh / 2) / Hh
                row.append((place(px, py, z_off), region_uv(reg)(u * 0.98 + 0.01, 1 - v)))
            rows.append(row)
        m.grid(rows, flip=flip)
    # The edge all round, bound in the level's colour.
    rows = []
    for z_off in np.linspace(0, -T, 4):
        rows.append([(place(x, y, z_off), region_uv(binding)(k / 64, -z_off / T)) for k, (x, y) in enumerate(ring)])
    m.grid(rows, flip=True)
    write("loot_plate%d" % level, m, a)


# MARK: healing

def patch_kit():
    m, a = Mesh(), Atlas()
    pack, gauze, band = (0, 0, 0.6, 0.6), (0.6, 0, 1, 0.6), (0, 0.6, 1, 1)
    a.fill(pack, lin(92, 96, 70), 0.35, 0.0, grain=0.05, blotch=0.15, seed=60)
    # Shiny crinkled vacuum foil: streaks in the roughness.
    x0, y0, x1, y1 = [int(round(v * SIZE)) for v in pack]
    a.rough[y0:y1, x0:x1] = np.clip(0.3 + 0.15 * a.noise(4, 61)[y0:y1, x0:x1], 0.1, 0.7)
    a.drawn((0.18, 0.12, 0.42, 0.48), lambda d, w, h: (d.rectangle([w * 0.38, h * 0.1, w * 0.62, h * 0.9], fill=255), d.rectangle([w * 0.1, h * 0.38, w * 0.9, h * 0.62], fill=255)),
            GREEN_CROSS, 0.5, 0.0)
    a.fill(gauze, lin(235, 232, 222), 0.95, 0.0, grain=0.15, seed=62)
    yy = np.arange(int(0.6 * SIZE))[:, None]
    a.colour[0:int(0.6 * SIZE), int(0.6 * SIZE):] *= (1 - 0.08 * (np.sin(yy * 1.3) > 0.6))[..., None]
    a.fill(band, GREEN_CROSS, 0.6, 0.0, seed=63)
    # The sealed dressing: a flat pillow of a pack.
    rbox(m, (-0.02, 0.012, 0), (0.15, 0.024, 0.10), 0.011, lambda f, u, v: region_uv(pack)(u, v))
    # A roll of gauze lying beside it, a green band round it.
    def roll_uv(r, al):
        return region_uv(gauze)(r, al)
    prof = [(-0.045, 0.0001), (-0.045, 0.026), (0.045, 0.026), (0.045, 0.0001)]
    lathe(m, prof, 20, roll_uv, translate(0.02, 0.026, 0.085) @ rot_y(0.5))
    lathe(m, [(-0.012, 0.0272), (0.012, 0.0272)], 20, lambda r, al: region_uv(band)(r, al), translate(0.02, 0.026, 0.085) @ rot_y(0.5))
    write("loot_patch", m, a)


def med_pack():
    m, a = Mesh(), Atlas()
    shell, lid, dark = (0, 0, 0.5, 0.6), (0.5, 0, 1, 0.6), (0, 0.6, 1, 1)
    a.fill(shell, lin(228, 228, 222), 0.45, 0.0, grain=0.03, blotch=0.05, seed=70)
    a.stripe(shell, 0.0, 0.18, GREEN_CROSS, 0.45, 0.0)
    a.fill(lid, lin(232, 232, 226), 0.42, 0.0, grain=0.03, blotch=0.05, seed=71)
    a.drawn((0.58, 0.08, 0.92, 0.52), lambda d, w, h: (d.rectangle([w * 0.36, h * 0.1, w * 0.64, h * 0.9], fill=255), d.rectangle([w * 0.1, h * 0.36, w * 0.9, h * 0.64], fill=255)),
            GREEN_CROSS, 0.4, 0.0)
    a.fill(dark, lin(30, 32, 34), 0.5, 0.1, seed=72)
    L, W, H = 0.30, 0.20, 0.09

    def case_uv(face, u, v):
        return region_uv(lid)(u, v) if face == "+y" else region_uv(shell)(u, 1 - v)

    rbox(m, (0, H / 2, 0), (L, H, W), 0.018, case_uv)
    # The seam between lid and tray, the two latches and the handle on the front edge.
    rbox(m, (0, H * 0.62, 0), (L + 0.004, 0.008, W + 0.004), 0.004, lambda f, u, v: region_uv(dark)(u, v))
    for x in (-L * 0.28, L * 0.28):
        rbox(m, (x, H * 0.6, W / 2 + 0.006), (0.035, 0.03, 0.012), 0.004, lambda f, u, v: region_uv(dark)(u, v))
    rbox(m, (0, H * 0.45, W / 2 + 0.012), (0.12, 0.016, 0.018), 0.007, lambda f, u, v: region_uv(dark)(u, v))
    write("loot_medpack", m, a)


# MARK: shields

def shield_cell():
    m, a = Mesh(), Atlas()
    body, window, cap, contact = (0, 0, 1, 0.45), (0, 0.45, 1, 0.7), (0, 0.7, 0.5, 1), (0.5, 0.7, 1, 1)
    a.fill(body, lin(48, 52, 58), 0.45, 0.8, grain=0.04, seed=80)
    # Knurled grip: fine diagonal ridges.
    x0, y0, x1, y1 = [int(round(v * SIZE)) for v in body]
    yy, xx = np.mgrid[y0:y1, x0:x1]
    a.colour[y0:y1, x0:x1] *= (1 + 0.18 * np.sign(np.sin((xx + yy) * 0.6) * np.sin((xx - yy) * 0.6)))[..., None]
    # The window: lit cells of charge, bright enough to read as glowing.
    a.fill(window, lin(20, 40, 60), 0.15, 0.0, seed=81)
    a.drawn(window, lambda d, w, h: [d.rectangle([w * 0.02, h * (0.08 + 0.17 * i), w * 0.98, h * (0.08 + 0.17 * i) + h * 0.12], fill=255) for i in range(5)],
            LIT_BLUE, 0.1, 0.0, blur=2)
    a.fill(cap, lin(140, 145, 150), 0.3, 1.0, seed=82)
    a.fill(contact, lin(200, 165, 80), 0.25, 1.0, seed=83)
    R, half = 0.034, 0.078
    lying = translate(0, R + 0.004, 0)
    # The grip either side, the window in the middle, a cap and contact at each end.
    lathe(m, [(-half + 0.012, R), (-0.02, R)], 24, lambda r, al: region_uv(body)(r, al), lying)
    lathe(m, [(-0.02, R * 0.97), (0.02, R * 0.97)], 24, lambda r, al: region_uv(window)(al, r), lying)
    lathe(m, [(0.02, R), (half - 0.012, R)], 24, lambda r, al: region_uv(body)(r, al), lying)
    for sign in (-1, 1):
        prof = [(sign * (half - 0.014), R * 1.02), (sign * (half - 0.004), R * 1.08), (sign * half, R * 0.95), (sign * half, R * 0.4)]
        lathe(m, prof if sign > 0 else prof[::-1], 24, lambda r, al: region_uv(cap)(r, al), lying)
        tip = [(sign * half, R * 0.4), (sign * (half + 0.006), R * 0.35), (sign * (half + 0.006), 0.0001)]
        lathe(m, tip if sign > 0 else tip[::-1], 16, lambda r, al: region_uv(contact)(r, al), lying)
    write("loot_cell", m, a)


def shield_pack():
    m, a = Mesh(), Atlas()
    shell, top, window, strap, metal = (0, 0, 0.5, 0.6), (0.5, 0, 1, 0.6), (0, 0.6, 0.5, 0.8), (0.5, 0.6, 1, 0.8), (0, 0.8, 1, 1)
    a.fill(shell, lin(44, 47, 50), 0.62, 0.1, grain=0.05, seed=90)
    a.stripe(shell, 0.78, 0.86, CELL_BLUE, 0.4, 0.0)
    a.fill(top, lin(50, 53, 56), 0.6, 0.1, seed=91)
    a.drawn(top, lambda d, w, h: [d.rectangle([w * 0.06, h * 0.1, w * 0.94, h * 0.9], outline=255, width=6)], lin(25, 26, 28), 0.7, 0.0)
    a.fill(window, lin(15, 30, 45), 0.12, 0.0, seed=92)
    a.drawn(window, lambda d, w, h: [d.rectangle([w * (0.03 + 0.195 * i), h * 0.15, w * (0.03 + 0.195 * i) + w * 0.16, h * 0.85], fill=255) for i in range(5)],
            LIT_BLUE, 0.1, 0.0, blur=2)
    a.fill(strap, lin(28, 30, 30), 0.9, 0.0, grain=0.15, seed=93)
    a.fill(metal, lin(150, 150, 150), 0.3, 1.0, seed=94)
    L, W, H = 0.22, 0.12, 0.075

    def body_uv(face, u, v):
        return region_uv(top)(u, v) if face == "+y" else region_uv(shell)(u, 1 - v)

    rbox(m, (0, H / 2, 0), (L, H, W), 0.012, body_uv)
    # The charge bar let into the top, standing a hair proud so it reads from any side.
    rbox(m, (0, H + 0.002, 0), (L * 0.62, 0.006, W * 0.32), 0.002, lambda f, u, v: region_uv(window)(u, v))
    # The terminal block at one end.
    rbox(m, (L / 2 + 0.008, H * 0.5, 0), (0.016, H * 0.5, W * 0.5), 0.004, lambda f, u, v: region_uv(metal)(u, v))
    # A webbing strap over the top, as a handle.
    for x in (-L * 0.38, L * 0.38):
        rbox(m, (x, H + 0.012, 0), (0.03, 0.02, W + 0.006), 0.006, lambda f, u, v: region_uv(strap)(u, v))
    rbox(m, (0, H + 0.022, 0), (L * 0.8, 0.006, 0.03), 0.003, lambda f, u, v: region_uv(strap)(u, v))
    write("loot_battery", m, a)


# MARK: cash

PAPER = lin(158, 174, 148)
PAPER_BACK = lin(146, 168, 138)
INK = lin(46, 80, 58)
INK_DARK = lin(28, 40, 34)
STRAP = lin(206, 168, 62)


def cash():
    """A brick of banknotes in a paper strap, a few loose notes fanned on top. Built 1.6 times real size: loot is
    otherwise at its real size, and cash should be seen from a distance."""
    m, a = Mesh(), Atlas()
    face, back, edge, strap = (0, 0, 1, 0.5), (0, 0.5, 0.6, 1), (0.6, 0.5, 1, 0.75), (0.6, 0.75, 0.76, 1)
    S = 1.6
    L, W, H = 0.156 * S, 0.066 * S, 0.045 * S

    # The face of a note: pale green-grey paper, a fine printed border, wavy lathe-work, an oval vignette in the middle,
    # a seal either side and the value in each corner. Generic: no real portrait or wording.
    a.fill(face, PAPER, 0.86, 0.0, grain=0.05, blotch=0.06, seed=100)

    def lathework(d, w, h):
        d.rectangle([12, 12, w - 13, h - 13], outline=255, width=3)
        d.rectangle([44, 44, w - 45, h - 45], outline=255, width=2)
        for i in range(5):
            for y0 in (28, h - 29):
                d.line([(x, y0 + 9 * math.sin(x * 0.05 + i * 1.25)) for x in range(16, w - 16, 3)], fill=255, width=1)
            for x0 in (28, w - 29):
                d.line([(x0 + 9 * math.sin(y * 0.05 + i * 1.25), y) for y in range(16, h - 16, 3)], fill=255, width=1)
        # A faint field of fine wavy lines over the whole note, and rosettes behind the corners' values.
        for y0 in range(56, h - 56, 9):
            d.line([(x, y0 + 3 * math.sin(x * 0.11 + y0 * 0.3)) for x in range(50, w - 50, 4)], fill=110, width=1)
        for cx, cy in ((w * 0.12, h * 0.2), (w * 0.88, h * 0.2), (w * 0.12, h * 0.8), (w * 0.88, h * 0.8)):
            for k in range(14):
                t0 = k * math.pi / 7
                d.line([(cx + (40 + 14 * math.sin(6 * t + t0)) * math.cos(t), cy + (40 + 14 * math.sin(6 * t + t0)) * math.sin(t))
                        for t in np.linspace(0, 2 * math.pi, 90)], fill=255, width=1)
    a.drawn(face, lathework, INK, 0.8, 0.0, blur=0.7)

    def vignette(d, w, h):
        cx, cy, rx, ry = w * 0.5, h * 0.5, w * 0.12, h * 0.33
        for k in range(0, int(ry * 2), 5):
            y = cy - ry + k
            half = rx * math.sqrt(max(0.0, 1 - ((y - cy) / ry) ** 2))
            d.line([(cx - half, y), (cx + half, y)], fill=150, width=2)
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], outline=255, width=5)
        # A head-and-shoulders bust, an anonymous engraving: shaded in fine lines, not a solid shape.
        d.ellipse([cx - rx * 0.34, cy - ry * 0.6, cx + rx * 0.34, cy + ry * 0.02], fill=210)
        d.chord([cx - rx * 0.8, cy + ry * 0.02, cx + rx * 0.8, cy + ry * 1.3], 180, 360, fill=210)
        for k in range(int(cx - rx), int(cx + rx), 4):
            d.line([(k, cy - ry * 0.65), (k + 6, cy + ry * 0.68)], fill=120, width=1)
    a.drawn(face, vignette, INK_DARK, 0.8, 0.0, blur=0.8)

    def seals(d, w, h):
        cx, cy, r = w * 0.24, h * 0.52, h * 0.13
        d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=255, width=6)
        d.ellipse([cx - r * 0.55, cy - r * 0.55, cx + r * 0.55, cy + r * 0.55], fill=255)
    a.drawn(face, seals, INK_DARK, 0.8, 0.0, blur=0.8)

    def green_seal(d, w, h):
        cx, cy, r = w * 0.76, h * 0.52, h * 0.13
        d.polygon([(cx + r * (1.0 if k % 2 else 0.86) * math.cos(k * math.pi / 24), cy + r * (1.0 if k % 2 else 0.86) * math.sin(k * math.pi / 24))
                   for k in range(48)], outline=255, width=4)
        d.ellipse([cx - r * 0.5, cy - r * 0.5, cx + r * 0.5, cy + r * 0.5], outline=255, width=5)
        font = ImageFont.load_default(size=int(h * 0.15))
        for x, y in ((w * 0.12, h * 0.2), (w * 0.88, h * 0.2), (w * 0.12, h * 0.8), (w * 0.88, h * 0.8)):
            d.text((x, y), "100", fill=255, font=font, anchor="mm")
        small = ImageFont.load_default(size=int(h * 0.06))
        d.text((w * 0.3, h * 0.25), "K 41087263 B", fill=255, font=small, anchor="mm")
        d.text((w * 0.7, h * 0.78), "K 41087263 B", fill=255, font=small, anchor="mm")
        d.text((w * 0.5, h * 0.9), "ONE HUNDRED", fill=255, font=ImageFont.load_default(size=int(h * 0.08)), anchor="mm")
    a.drawn(face, green_seal, INK, 0.8, 0.0, blur=0.6)

    # The back: greener all over, a framed vignette of a columned building and a big value.
    a.fill(back, PAPER_BACK, 0.86, 0.0, grain=0.05, blotch=0.06, seed=101)

    def back_print(d, w, h):
        d.rectangle([10, 10, w - 11, h - 11], outline=255, width=8)
        for i in range(0, w, 7):
            d.line([(i, 22), (i + 30, h - 22)], fill=110, width=1)
        cx, cy = w * 0.42, h * 0.5
        d.ellipse([cx - w * 0.26, cy - h * 0.3, cx + w * 0.26, cy + h * 0.3], outline=255, width=6)
        d.rectangle([cx - w * 0.17, cy + h * 0.08, cx + w * 0.17, cy + h * 0.16], fill=255)
        d.polygon([(cx - w * 0.18, cy - h * 0.08), (cx, cy - h * 0.2), (cx + w * 0.18, cy - h * 0.08)], fill=255)
        for k in range(7):
            x = cx - w * 0.14 + k * w * 0.0467
            d.rectangle([x - 4, cy - h * 0.07, x + 4, cy + h * 0.08], fill=255)
        d.text((w * 0.84, h * 0.5), "100", fill=255, font=ImageFont.load_default(size=int(h * 0.2)), anchor="mm")
    a.drawn(back, back_print, INK, 0.8, 0.0, blur=0.7)

    # The stack's sides: hundreds of paper edges, each a slightly different shade.
    a.fill(edge, lin(176, 188, 164), 0.9, 0.0, grain=0.04, blotch=0.04, seed=102)
    x0, y0, x1, y1 = [int(round(v * SIZE)) for v in edge]
    layers = RNG.random(y1 - y0)
    a.colour[y0:y1, x0:x1] *= (0.82 + 0.22 * layers)[:, None, None]
    a.colour[y0:y1, x0:x1, 1] *= 1.02

    # The strap: mustard paper, two printed rules and its value, running round the stack.
    a.fill(strap, STRAP, 0.8, 0.0, grain=0.05, blotch=0.05, seed=103)

    def strap_print(d, w, h):
        d.line([(w * 0.14, 0), (w * 0.14, h)], fill=255, width=3)
        d.line([(w * 0.86, 0), (w * 0.86, h)], fill=255, width=3)
        label = Image.new("L", (h, w), 0)
        ImageDraw.Draw(label).text((h / 2, w / 2), "$10,000", fill=255, font=ImageFont.load_default(size=int(w * 0.42)), anchor="mm")
        d.bitmap((0, 0), label.rotate(90, expand=True), fill=255)
    a.drawn(strap, strap_print, lin(70, 45, 20), 0.75, 0.0, blur=0.6)

    def note_uv(face_name, u, v):
        if face_name == "+y":
            return region_uv(face)(u, v)
        if face_name == "-y":
            return region_uv(back)(u, v)
        return region_uv(edge)(u, 1 - v)

    # The brick of notes, and the strap round its middle standing a hair proud.
    rbox(m, (0, H / 2, 0), (L, H, W), 0.002 * S, note_uv, seg=2)
    rbox(m, (0.006 * S, H / 2, 0), (0.032 * S, H + 0.0016 * S, W + 0.0016 * S), 0.0012 * S,
         lambda f, u, v: region_uv(strap)(u, v), seg=2)
    # Loose notes fanned out on top, each a thin sheet turned a little further round.
    T = 0.0011 * S
    for k, (turn, dx, dz) in enumerate(((0.12, 0.010, -0.003), (-0.22, -0.014, 0.006), (0.38, 0.022, 0.008))):
        start = len(m.p)
        rbox(m, (0, 0, 0), (L, T, W), 0.0004 * S, note_uv, seg=1)
        m.transform(start, translate(dx * S, H + 0.0016 * S + T * (k + 0.5), dz * S) @ rot_y(turn))
    write("loot_cash", m, a)


def main():
    makers = [
        ("loot_ammo_light", lambda: ammo_can("loot_ammo_light", 0.27, 0.095, 0.17, lin(72, 78, 52), [(0.08, 0.20)], AMBER, 1)),
        ("loot_ammo_heavy", lambda: ammo_can("loot_ammo_heavy", 0.31, 0.155, 0.19, lin(58, 62, 44), [(0.06, 0.15), (0.20, 0.29)], TEAL, 9)),
        ("loot_ammo_marksman", cartridges),
        ("loot_plate1", lambda: plate(1, lin(225, 225, 220))),
        ("loot_plate2", lambda: plate(2, lin(80, 150, 255))),
        ("loot_plate3", lambda: plate(3, lin(175, 95, 255))),
        ("loot_patch", patch_kit),
        ("loot_medpack", med_pack),
        ("loot_cell", shield_cell),
        ("loot_battery", shield_pack),
        ("loot_cash", cash),
        ("loot_ammo_shells", shells),
    ]
    wanted = set(sys.argv[2:])
    for name, make in makers:
        if not wanted or name in wanted:
            make()


if __name__ == "__main__":
    main()
