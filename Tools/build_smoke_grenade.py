#!/usr/bin/env python3
"""Makes the smoke grenade: a fat, olive-drab sheet-steel can with rolled seams at both ends, a pale band and black
stencilling round it, four vent holes in the top round the fuze, and the same fuze, lever and pull ring as the others.
Fatter than the flashbang and painted where it is bare steel, so it is told apart from it and from the round frag at a
glance, in the hand, in the air and lying on the ground pouring smoke.

Usage: python3 -I Tools/build_smoke_grenade.py <project root>

It lies along +X with the fuze at that end, as the frag and flashbang do, so the game holds and throws it the same way.
Writes Assets/models/smoke_grenade/. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0); the
stencilled letters are drawn with Pillow's own default font (Aileron, CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(sys.argv[1])
OUT = os.path.join(ROOT, "Assets", "models", "smoke_grenade")

RADIUS = 0.0305          # the can
HALF = 0.056             # half its length
SEAM = 0.0018            # how far a rolled seam stands proud
SEAM_LONG = 0.004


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


def lathe(m, profile, sides, uv, turn=0.0):
    """Turns a profile of (x, radius) round the X axis. `uv` maps (how far round 0-1, how far along 0-1) to the
    picture."""
    rows = []
    n = len(profile)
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
    body = lambda u, v: (u, 0.02 + v * 0.60)                    # the can's painted side
    top = lambda u, v: (0.05 + u * 0.40, 0.68 + v * 0.14)       # the painted ends, with the vents
    steel = lambda u, v: (0.05 + u * 0.40, 0.86 + v * 0.12)     # the fuze in dark steel
    bright = lambda u, v: (0.55 + u * 0.40, 0.86 + v * 0.12)    # the lever and ring
    seam = lambda u, v: (0.55 + u * 0.40, 0.68 + v * 0.14)      # the rolled seams, paint worn off the edges
    # The side of the can, between the seams.
    lathe(m, [(-HALF + SEAM_LONG, RADIUS), (HALF - SEAM_LONG, RADIUS)], 40, body)
    # A rolled seam at each end, then the end itself, a little dished.
    for sign in (-1, 1):
        a, b = sign * (HALF - SEAM_LONG), sign * HALF
        rim = [(a, RADIUS), (a + sign * 0.0008, RADIUS + SEAM), (b - sign * 0.0008, RADIUS + SEAM), (b, RADIUS - 0.0006), (b - sign * 0.0012, RADIUS - 0.0022)]
        end = [(b - sign * 0.0012, RADIUS - 0.0022), (b - sign * 0.0016, RADIUS * 0.55), (b - sign * 0.0012, 0.0001)]
        if sign < 0:
            rim, end = rim[::-1], end[::-1]
        lathe(m, rim, 40, seam)
        lathe(m, end, 40, top)
    # The fuze: a wide collar threaded into the top, then a narrower neck.
    lathe(m, [(HALF - 0.0012, 0.0001), (HALF - 0.0012, 0.0125), (HALF + 0.007, 0.0125), (HALF + 0.007, 0.0082),
              (HALF + 0.021, 0.0082), (HALF + 0.022, 0.0065), (HALF + 0.022, 0.0001)], 16, steel)
    # The lever: from the fuze, down over the seam, along the side of the can.
    box(m, (HALF + 0.004, 0.0090, -0.0062), (HALF + 0.020, 0.0112, 0.0062), bright)
    box(m, (HALF + 0.001, 0.0105, -0.0062), (HALF + 0.005, RADIUS + SEAM + 0.0024, 0.0062), bright)
    box(m, (HALF - 0.040, RADIUS + SEAM + 0.0004, -0.0062), (HALF + 0.005, RADIUS + SEAM + 0.0024, 0.0062), bright)
    box(m, (HALF - 0.044, RADIUS + 0.0002, -0.0062), (HALF - 0.039, RADIUS + SEAM + 0.0024, 0.0062), bright)
    # The pull ring, hanging to one side of the fuze.
    centre = np.array([HALF + 0.014, -0.004, 0.020])
    rows = []
    for i in range(19):
        a = 2 * math.pi * i / 18
        ring = []
        for j in range(7):
            b = 2 * math.pi * j / 6
            r = 0.011 + math.cos(b) * 0.0011
            ring.append((centre + np.array([math.cos(a) * r, math.sin(a) * r * 0.9, math.sin(b) * 0.0011 + math.sin(a) * 0.004]), bright(i / 18, j / 6)))
        rows.append(ring)
    m.grid(rows, wrap=False)
    return m.finish()


def pictures():
    size = 1024
    rng = np.random.default_rng(11)
    grain = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1)), dtype=np.float32) / 255.0
    blotch = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(22)), dtype=np.float32) / 255.0
    chips = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.5)), dtype=np.float32) / 255.0
    colour = np.zeros((size, size, 3), dtype=np.float32)
    rough = np.full((size, size), 0.6, dtype=np.float32)
    metal = np.zeros((size, size), dtype=np.float32)
    ao = np.ones((size, size), dtype=np.float32)
    ys = np.arange(size)[:, None] / size * np.ones((1, size))
    xs = np.arange(size)[None, :] / size * np.ones((size, 1))
    side = ys < 0.64
    # The side: olive-drab paint, matt and a little blotchy with handling, chipped to bare steel here and there.
    olive = np.array([0.20, 0.215, 0.135])
    colour[...] = olive
    colour *= (0.86 + 0.16 * grain + 0.22 * (blotch - 0.5))[..., None]
    # A pale band round the top (the fuze end, near v = 0.62 on the strip), and the black stencilling.
    v = (ys - 0.02) / 0.60
    band = side & (v > 0.80) & (v < 0.88)
    colour[band] = np.array([0.62, 0.62, 0.58]) * (0.9 + 0.12 * grain[band])[..., None]
    sten = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(sten)
    try:
        font = ImageFont.load_default(size=44)
        small = ImageFont.load_default(size=30)
    except TypeError:
        font = small = ImageFont.load_default()
    # The strip runs round the can left to right and along it bottom (the far end) to top (the fuze): letters stand
    # along the can, so they are drawn on their side and turned.
    words = Image.new("L", (int(0.60 * size), size // 2), 0)
    w = ImageDraw.Draw(words)
    w.text((30, 40), "SMOKE  HC", font=font, fill=255)
    w.text((30, 110), "GRENADE  M8", font=small, fill=255)
    w.text((30, 160), "LOT 27-6-114", font=small, fill=255)
    words = words.rotate(90, expand=True)
    sten.paste(words, (int(0.08 * size), -101))
    sten.paste(words, (int(0.58 * size), -101))
    stencil = np.asarray(sten.filter(ImageFilter.GaussianBlur(0.8)), dtype=np.float32) / 255.0
    # Stencil paint is patchy where it was sprayed thin.
    stencil *= np.clip(0.75 + 0.5 * (blotch - 0.5) + 0.3 * grain, 0, 1)
    stencil = np.where(side, stencil, 0)
    colour = colour * (1 - stencil[..., None]) + np.array([0.03, 0.03, 0.028]) * stencil[..., None]
    # Chips and scuffs to bare steel, most near the ends where it knocks about.
    ends = np.clip(1 - np.minimum(v, 1 - v) / 0.12, 0, 1)
    z = (chips - chips.mean()) / chips.std()
    chip = side & (z > 3.1 - 1.1 * ends)
    colour[chip] = np.array([0.36, 0.36, 0.35]) * (0.8 + 0.3 * grain[chip])[..., None]
    rough = np.where(side, 0.72 - 0.08 * blotch, rough)
    rough[chip] = 0.38
    metal[chip] = 0.9
    # The ends: the same paint, with four vent holes round the fuze, taped over (dark).
    endp = (ys >= 0.68) & (ys < 0.82) & (xs < 0.5)
    colour[endp] = (olive * (0.8 + 0.2 * grain[..., None]))[endp]
    rough[endp] = 0.7
    # The seams: paint worn off the rolled edge.
    seamp = (ys >= 0.68) & (ys < 0.82) & (xs >= 0.5)
    worn = np.clip(((ys - 0.68) / 0.14 - 0.25) / 0.35, 0, 1) * np.clip((0.95 - (ys - 0.68) / 0.14) / 0.3, 0, 1)
    colour[seamp] = (olive * (1 - worn[..., None]) + np.array([0.33, 0.33, 0.32]) * worn[..., None])[seamp]
    rough[seamp] = (0.7 - 0.3 * worn)[seamp]
    metal[seamp] = (0.85 * worn)[seamp]
    ao[seamp] = (0.75 + 0.25 * worn)[seamp]
    # The fuze, lever and ring.
    fuze = (ys >= 0.86) & (xs < 0.5)
    hand = (ys >= 0.86) & (xs >= 0.5)
    colour[fuze] = (np.array([0.075, 0.078, 0.08]) * (0.8 + 0.4 * grain[..., None]))[fuze]
    colour[hand] = (np.array([0.50, 0.50, 0.47]) * (0.8 + 0.4 * grain[..., None]))[hand]
    rough[fuze] = 0.48
    rough[hand] = 0.34
    metal[fuze | hand] = 0.95
    # The vent holes on the end: drawn into the end's strip (u round it, v from the rim inwards).
    holes = Image.new("L", (size, size), 0)
    dh = ImageDraw.Draw(holes)
    for k in range(4):
        for off in (0, 1):
            u = (k + 0.125) / 4 * 0.40 + 0.05
            x, y = u * size, (0.68 + 0.14 * 0.62) * size
            dh.ellipse([x - 14 + off * 0, y - 7, x + 14, y + 7], fill=255)
    hole = np.asarray(holes.filter(ImageFilter.GaussianBlur(1.2)), dtype=np.float32) / 255.0
    colour = colour * (1 - 0.85 * hole[..., None])
    ao *= 1 - 0.6 * hole
    os.makedirs(OUT, exist_ok=True)
    Image.fromarray((np.clip(colour, 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, "smoke_grenade_albedo.jpg"), quality=92)
    Image.fromarray((np.clip(np.stack([ao, rough, metal], axis=-1), 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, "smoke_grenade_orm.jpg"), quality=92)


def main():
    pictures()
    p, n, uv, idx = build()
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(OUT, "smoke_grenade.bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_smoke_grenade.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "smoke_grenade"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": "smoke_grenade", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}, "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": "smoke_grenade_albedo.jpg"}, {"uri": "smoke_grenade_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": "smoke_grenade.bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(OUT, "smoke_grenade.gltf"), "w"), separators=(",", ":"))
    print("smoke grenade: %d points, %d triangles, %.0f mm long, %.0f mm across" % (len(p), len(idx) // 3, (p[:, 0].max() - p[:, 0].min()) * 1000, (p[:, 1].max() - p[:, 1].min()) * 1000))


if __name__ == "__main__":
    main()
