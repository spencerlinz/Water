#!/usr/bin/env python3
"""Makes the flashbang: a long, slender steel tube with rows of vent holes between two six-sided ends, a fuze, a
lever lying along it and a pull ring. Nothing like the round frag, so it is told apart at a glance in the hand, in
the air and on the ground.

Usage: python3 -I Tools/build_flashbang.py <project root>

It lies along +X with the fuze at that end, as the frag does, so the game holds and throws it the same way. Writes
Assets/models/flashbang/. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
OUT = os.path.join(ROOT, "Assets", "models", "flashbang")

RADIUS = 0.0165          # the tube
HALF = 0.058             # half its length
CAP = 0.0205             # the six-sided ends, across the corners
CAP_LONG = 0.011


class Mesh:
    def __init__(self):
        self.p, self.uv, self.idx = [], [], []

    def grid(self, rows, wrap, flip=False):
        start, count = len(self.p), len(rows[0])
        for row in rows:
            for pos, uv in row:
                self.p.append(np.array(pos, dtype=np.float64))
                self.uv.append(uv)
        for r in range(len(rows) - 1):
            for c in range(count if wrap else count - 1):
                a, b = start + r * count + c, start + r * count + (c + 1) % count
                d, e = a + count, b + count
                self.idx += [(a, d, b), (b, d, e)] if flip else [(a, b, d), (b, e, d)]

    def finish(self):
        p = np.array(self.p)
        n = np.zeros_like(p)
        for a, b, c in self.idx:
            face = np.cross(p[b] - p[a], p[c] - p[a])
            n[a] += face
            n[b] += face
            n[c] += face
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
        return p.astype(np.float32), n.astype(np.float32), np.array(self.uv, dtype=np.float32), np.array(self.idx, dtype=np.uint32).reshape(-1)


def lathe(m, profile, sides, uv, flat=False, turn=0.0):
    """Turns a profile of (x, radius) round the X axis. `uv` maps (how far round 0-1, how far along 0-1) to the
    picture. With `flat` each side is its own facet, as on a six-sided end."""
    rows = []
    n = len(profile)
    if flat:
        for s in range(sides):
            a0, a1 = turn + 2 * math.pi * s / sides, turn + 2 * math.pi * (s + 1) / sides
            rows = []
            for k, (x, r) in enumerate(profile):
                rows.append([((x, math.cos(a) * r, math.sin(a) * r), uv((s + j) / sides, k / (n - 1))) for j, a in enumerate((a0, a1))])
            m.grid(rows, wrap=False)
        return
    for k, (x, r) in enumerate(profile):
        rows.append([((x, math.cos(turn + 2 * math.pi * s / sides) * r, math.sin(turn + 2 * math.pi * s / sides) * r), uv(s / sides, k / (n - 1))) for s in range(sides + 1)])
    m.grid(rows, wrap=False)


def box(m, low, high, uv):
    (x0, y0, z0), (x1, y1, z1) = low, high
    faces = [
        [(x0, y1, z0), (x1, y1, z0), (x0, y1, z1), (x1, y1, z1)], [(x0, y0, z1), (x1, y0, z1), (x0, y0, z0), (x1, y0, z0)],
        [(x0, y0, z0), (x1, y0, z0), (x0, y1, z0), (x1, y1, z0)], [(x0, y1, z1), (x1, y1, z1), (x0, y0, z1), (x1, y0, z1)],
        [(x1, y0, z0), (x1, y0, z1), (x1, y1, z0), (x1, y1, z1)], [(x0, y0, z1), (x0, y0, z0), (x0, y1, z1), (x0, y1, z0)],
    ]
    for f in faces:
        m.grid([[(f[0], uv(0, 0)), (f[1], uv(1, 0))], [(f[2], uv(0, 1)), (f[3], uv(1, 1))]], wrap=False, flip=True)


def build():
    m = Mesh()
    body = lambda u, v: (u, 0.02 + v * 0.60)                 # the tube's own strip of the picture
    steel = lambda u, v: (0.05 + u * 0.4, 0.70 + v * 0.12)    # bare dark steel
    bright = lambda u, v: (0.55 + u * 0.4, 0.70 + v * 0.12)   # the lever and ring
    # The tube, between the ends.
    lathe(m, [(-HALF + CAP_LONG, RADIUS), (HALF - CAP_LONG, RADIUS)], 28, body)
    # The six-sided ends, each closed off, with a small chamfer.
    for sign in (-1, 1):
        inner, outer = sign * (HALF - CAP_LONG), sign * HALF
        profile = [(inner, RADIUS * 0.6), (inner, CAP), (outer - sign * 0.002, CAP), (outer, CAP - 0.003), (outer, 0.0001)]
        if sign < 0:
            profile = profile[::-1]
        lathe(m, profile, 6, steel, flat=True, turn=math.pi / 6)
    # The fuze: a collar and a narrower neck at the +X end.
    lathe(m, [(HALF, 0.0001), (HALF, 0.0105), (HALF + 0.008, 0.0105), (HALF + 0.008, 0.0075), (HALF + 0.021, 0.0075), (HALF + 0.021, 0.0001)], 14, steel)
    # The lever: from the fuze back along the top of the tube, standing a little off it.
    box(m, (HALF + 0.004, 0.0085, -0.0055), (HALF + 0.020, 0.0105, 0.0055), bright)
    box(m, (HALF + 0.002, 0.0100, -0.0055), (HALF + 0.006, CAP + 0.0030, 0.0055), bright)
    box(m, (-0.012, CAP + 0.0012, -0.0055), (HALF + 0.006, CAP + 0.0030, 0.0055), bright)
    # The pull ring, hanging to one side of the fuze.
    centre = np.array([HALF + 0.014, -0.004, 0.019])
    rows = []
    for i in range(19):
        a = 2 * math.pi * i / 18
        ring = []
        for j in range(7):
            b = 2 * math.pi * j / 6
            r = 0.0105 + math.cos(b) * 0.0011
            ring.append((centre + np.array([math.cos(a) * r, math.sin(a) * r * 0.9, math.sin(b) * 0.0011 + math.sin(a) * 0.004]), bright(i / 18, j / 6)))
        rows.append(ring)
    m.grid(rows, wrap=False)
    return m.finish()


def pictures():
    size = 1024
    rng = np.random.default_rng(7)
    grain = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)), dtype=np.float32) / 255.0
    streak = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14)), dtype=np.float32) / 255.0
    colour = np.zeros((size, size, 3), dtype=np.float32)
    rough = np.full((size, size), 0.5, dtype=np.float32)
    metal = np.full((size, size), 0.85, dtype=np.float32)
    ao = np.ones((size, size), dtype=np.float32)
    ys = np.arange(size)[:, None] / size
    body = (ys < 0.64)[..., 0][:, None] * np.ones((1, size), dtype=bool)
    # The tube: dark parkerized steel, a pale blue band near the fuze end, and vent holes in staggered rows.
    colour[...] = np.array([0.105, 0.11, 0.115])
    colour *= (0.82 + 0.22 * grain + 0.25 * (streak - 0.5))[..., None]
    band = (ys > 0.50) & (ys < 0.535)
    colour[(band * np.ones((1, size), dtype=bool))] = np.array([0.40, 0.62, 0.80])
    holes = Image.new("L", (size, size), 0)
    rim = Image.new("L", (size, size), 0)
    d, dr = ImageDraw.Draw(holes), ImageDraw.Draw(rim)
    around, along = 8, 5
    for j in range(along):
        v = 0.02 + 0.60 * (0.14 + 0.62 * j / (along - 1))
        for i in range(around + 1):
            u = (i + (0.5 if j % 2 else 0)) / around
            # A hole is round on the tube: the picture is wider round it (2 pi r) than along it.
            ry = 0.0052 / (2 * HALF - 2 * CAP_LONG) * 0.60 * size
            rx = 0.0052 / (2 * math.pi * RADIUS) * size
            for x in (u * size, u * size - size):
                d.ellipse([x - rx, v * size - ry, x + rx, v * size + ry], fill=255)
                dr.ellipse([x - rx * 1.35, v * size - ry * 1.35, x + rx * 1.35, v * size + ry * 1.35], fill=255)
    hole = np.asarray(holes.filter(ImageFilter.GaussianBlur(1)), dtype=np.float32) / 255.0
    edge = np.clip(np.asarray(rim.filter(ImageFilter.GaussianBlur(1.5)), dtype=np.float32) / 255.0 - hole, 0, 1)
    colour = colour * (1 - hole[..., None]) + np.array([0.008, 0.008, 0.008]) * hole[..., None]
    colour += edge[..., None] * 0.10
    ao *= 1 - 0.75 * hole
    rough = np.where(body, 0.62 - 0.2 * edge, rough)
    metal = np.where(body, 0.75, metal)
    # Below the tube's strip: the ends and fuze in dark steel, the lever and ring in brighter metal.
    plain = ~body
    left = plain & (np.arange(size)[None, :] < size * 0.5)
    right = plain & ~left
    colour[left] = (np.array([0.075, 0.078, 0.08]) * (0.8 + 0.4 * grain[..., None]))[left]
    colour[right] = (np.array([0.50, 0.50, 0.47]) * (0.8 + 0.4 * grain[..., None]))[right]
    rough[left] = 0.48
    rough[right] = 0.34
    metal[plain] = 0.95
    os.makedirs(OUT, exist_ok=True)
    Image.fromarray((np.clip(colour, 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, "flashbang_albedo.jpg"), quality=92)
    Image.fromarray((np.clip(np.stack([ao, rough, metal], axis=-1), 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, "flashbang_orm.jpg"), quality=92)


def main():
    pictures()
    p, n, uv, idx = build()
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(OUT, "flashbang.bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Strike build_flashbang.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "flashbang"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": "flashbang", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}, "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": "flashbang_albedo.jpg"}, {"uri": "flashbang_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": "flashbang.bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(OUT, "flashbang.gltf"), "w"), separators=(",", ":"))
    print("flashbang: %d points, %d triangles, %.0f mm long" % (len(p), len(idx) // 3, (p[:, 0].max() - p[:, 0].min()) * 1000))


if __name__ == "__main__":
    main()
