#!/usr/bin/env python3
"""Generates what only the forest map uses: spruces, pines, birches and oaks, bushes, boulders, logs and stumps, and
the picture of the forest's floor. They are built with the Cloister generator's mesh writer and foliage shapes
(`build_cloister_models.py`), from textures already in the project: nothing is downloaded.

Usage: python3 -I Tools/build_forest_models.py <project root>
Writes Assets/models/fr_*/fr_*.gltf with each tree's own tint of the leaf picture, and Assets/textures/forest_*.jpg, gravel_*.jpg and dirt_*.jpg.
Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import math
import os
import random
import sys
import tempfile

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
TEXTURES = os.path.join(ROOT, "Assets", "textures")
MODELS = os.path.join(ROOT, "Assets", "models")

# The Cloister generator tints a leaf picture it is given a folder of. Its own copies are already tinted and small, so
# one of them, brought back toward grey, stands in for the original.
_source = tempfile.mkdtemp()
_leaf = np.asarray(Image.open(os.path.join(MODELS, "cl_olive_a", "textures", "leaf_diff.jpg")).convert("RGB"), dtype=np.float32) / 255.0
_lum = _leaf.mean(-1, keepdims=True)
_grey = np.clip((_lum / max(float(_lum.mean()), 1e-3) * 0.5) ** 0.9 + (_leaf - _lum) * 0.6, 0, 1)
Image.fromarray((_grey * 255).astype(np.uint8)).save(os.path.join(_source, "foliage_diff.jpg"), quality=92)
sys.argv = [sys.argv[0], ROOT, _source]
sys.path.insert(0, os.path.join(ROOT, "Tools"))
import build_cloister_models as cl  # noqa: E402

v, unit = cl.v, cl.unit
LEAF = ("textures/leaf_diff.jpg", cl.TEX + "leaf_nor.jpg", cl.TEX + "leaf_arm.jpg")
BARK = (cl.TEX + "wood_diff.jpg", cl.TEX + "wood_nor.jpg", cl.TEX + "wood_arm.jpg")
BIRCH = (cl.TEX + "limewash_diff.jpg", cl.TEX + "limewash_nor.jpg", cl.TEX + "limewash_arm.jpg")
ROCK = (cl.TEX + "floor_diff.jpg", cl.TEX + "floor_nor.jpg", cl.TEX + "floor_arm.jpg")


def mend(m):
    """The very top and bottom point of a lump comes out of the Cloister generator with no normal at all, and is drawn
    black: a dark spot on top of every boulder. Give each the way its face looks, up or down."""
    for P, N, T, I in m.parts.values():
        for t in range(0, len(I), 3):
            tri = I[t:t + 3]
            bare = [k for k in tri if sum(c * c for c in N[k]) < 1e-12]
            if not bare:
                continue
            a, b, c = (np.asarray(P[k]) for k in tri)
            face = np.cross(b - a, c - a)
            if np.linalg.norm(face) < 1e-12:
                continue
            for k in bare:
                N[k] = (0.0, 1.0 if face[1] > 0 else -1.0, 0.0)


def finish(m, reach, tint=None, gamma=0.75):
    mend(m)
    m.pad_bounds(reach)
    m.write()
    if tint is not None:
        tex = os.path.join(MODELS, m.name, "textures")
        os.makedirs(tex, exist_ok=True)
        cl.tinted(os.path.join(_source, "foliage_diff.jpg"), os.path.join(tex, "leaf_diff.jpg"), tint, size=512, gamma=gamma)


def bough(m, y0, y1, radius, seed, turn, slices=11, droop=0.16):
    """One tier of a conifer: a skirt of needles from a wide, drooping hem up to a point, lumpy all the way, with a
    dark underside so that looking up into the tree doesn't look through it."""
    nz = cl.smooth_noise(seed)
    shape = [(1.0, -droop * radius), (0.66, 0.34), (0.3, 0.72), (0.03, 1.0)]
    pos = []
    for j, (wide, up) in enumerate(shape):
        y = y0 + (y1 - y0) * up if up >= 0 else y0 + up
        row = []
        for i in range(slices):
            a = turn + 2 * math.pi * i / slices
            ca, sa = math.cos(a), math.sin(a)
            lump = 1 + (0.24 if j < 3 else 0) * nz(ca * 2.1, y * 0.8, sa * 2.1, 1.4) + (0.1 if j < 2 else 0) * nz(ca * 6, y * 2, sa * 6, 1.1)
            row.append(v(radius * wide * lump * ca, y + (0.05 * radius * nz(ca * 3, 0, sa * 3) if j == 0 else 0), radius * wide * lump * sa))
        pos.append(row)
    rings = len(shape) - 1

    def n_at(jj, ii):
        tang = pos[jj][(ii + 1) % slices] - pos[jj][(ii - 1) % slices]
        up = pos[min(jj + 1, rings)][ii] - pos[max(jj - 1, 0)][ii]
        return unit(np.cross(up, tang))
    for j in range(rings):
        for i in range(slices):
            i2 = (i + 1) % slices
            a, b, c, d = pos[j][i2], pos[j][i], pos[j + 1][i], pos[j + 1][i2]
            uu = [((i + 1) / slices * 5, j * 1.1), (i / slices * 5, j * 1.1), (i / slices * 5, (j + 1) * 1.1), ((i + 1) / slices * 5, (j + 1) * 1.1)]
            m.add("leaf", [a, b, c, d], [n_at(j, i2), n_at(j, i), n_at(j + 1, i), n_at(j + 1, i2)], uu)
    # The underside, up to the trunk.
    hub = v(0, y0 + 0.12 * radius, 0)
    down = v(0, -1, 0)
    for i in range(slices):
        i2 = (i + 1) % slices
        m.add("leaf", [hub, pos[0][i], pos[0][i2]], [down, down, down], [(0.5, 0.5), (i / slices * 5, 0), ((i + 1) / slices * 5, 0)])


def spruce(name, seed, h, r, skirt, tiers, tint):
    """A spruce: a straight trunk in a cone of drooping tiers, the lowest at `skirt` off the ground."""
    m = cl.Mesh(name)
    m.images["leaf"], m.images["bark"] = LEAF, BARK
    rng = random.Random(seed)
    lean = v(rng.uniform(-0.12, 0.12), 0, rng.uniform(-0.12, 0.12))
    cl.trunk(m, "bark", [v(0, 0, 0), lean * 0.4 + v(0, h * 0.45, 0), lean + v(0, h * 0.96, 0)], 0.2 + h * 0.008, 0.035, sides=8)
    for k in range(tiers):
        f = k / (tiers - 1)
        y0 = skirt + (h - skirt) * (k / tiers) * 0.97
        tall = (h - skirt) / tiers * (2.0 - 0.5 * f)
        bough(m, y0, min(y0 + tall, h + 0.3), r * (1 - 0.84 * f ** 0.9) * rng.uniform(0.9, 1.1), seed * 7 + k, rng.uniform(0, 6.28))
    finish(m, r * 1.6, tint)


def pine(name, seed, h, spread, tint):
    """A Scots pine: a long bare trunk with a few dead stubs, and a flat, lumpy crown high up."""
    m = cl.Mesh(name)
    m.images["leaf"], m.images["bark"] = LEAF, BARK
    rng = random.Random(seed)
    lean = rng.uniform(0, 6.28)
    lx, lz = math.cos(lean) * 0.5, math.sin(lean) * 0.5
    top = v(lx, h * 0.78, lz)
    spine = [v(0, 0, 0), v(lx * 0.15, h * 0.3, lz * 0.15), v(lx * 0.6, h * 0.6, lz * 0.6), top]
    cl.trunk(m, "bark", spine, 0.27, 0.12, sides=9)
    for k in range(3):
        a = lean + 2.1 * k + rng.uniform(-0.4, 0.4)
        base = spine[1] + (spine[2] - spine[1]) * rng.uniform(0.1, 0.9)
        cl.trunk(m, "bark", [base, base + v(math.cos(a) * 0.7, 0.25, math.sin(a) * 0.7)], 0.05, 0.02, sides=5)
    for k in range(4):
        a = lean + k * 1.6 + rng.uniform(-0.3, 0.3)
        tip = top + v(math.cos(a) * spread * 0.6, rng.uniform(0.6, 1.6), math.sin(a) * spread * 0.6)
        cl.trunk(m, "bark", [top, (top + tip) * 0.5 + v(0, 0.2, 0), tip], 0.09, 0.03, sides=6)
    for k in range(9):
        a = lean + k * 2.39
        d = spread * (0.08 + 0.8 * math.sqrt((k + 0.5) / 9))
        y = h * (0.86 + 0.1 * (1 - d / spread)) + rng.uniform(-0.25, 0.25)
        rad = spread * rng.uniform(0.3, 0.42)
        cl.foliage_blob(m, "leaf", (lx + math.cos(a) * d, y, lz + math.sin(a) * d), (rad, rad * rng.uniform(0.42, 0.58), rad), seed + 20 + k,
                        stacks=6, slices=9, bump=0.36, tex=(5.0, 3.0), fine=0.8)
    finish(m, spread * 1.5, tint)


def broadleaf(name, seed, h, spread, fork, girth, clumps, tint, bark, tall=0.62, gamma=0.7):
    """A birch or an oak: a trunk up to a fork, limbs out from it, and a crown of clumps round them."""
    m = cl.Mesh(name)
    m.images["leaf"], m.images["bark"] = LEAF, bark
    rng = random.Random(seed)
    lean = rng.uniform(0, 6.28)
    lx, lz = math.cos(lean), math.sin(lean)
    t = [v(0, 0, 0), v(0.06 * lx, fork * 0.35, 0.06 * lz), v(0.16 * lx, fork * 0.7, 0.16 * lz), v(0.1 * lx, fork, 0.1 * lz)]
    cl.trunk(m, "bark", t, girth, girth * 0.55, sides=9)
    for k in range(5):
        a = lean + k * 1.3 + rng.uniform(-0.3, 0.3)
        tip = v(0.1 * lx + math.cos(a) * spread * 0.66, fork + (h - fork) * rng.uniform(0.3, 0.6), 0.1 * lz + math.sin(a) * spread * 0.66)
        cl.trunk(m, "bark", [t[-1], (t[-1] + tip) * 0.5 + v(0, 0.3, 0), tip], girth * 0.42, girth * 0.12, sides=6)
    for k in range(clumps):
        a = lean + k * 2.39
        d = spread * (0.08 + 0.84 * math.sqrt((k + 0.5) / clumps))
        y = fork + (h - fork) * (0.42 + 0.5 * (1 - d / spread) + rng.uniform(-0.08, 0.08))
        rad = spread * rng.uniform(0.3, 0.44)
        cl.foliage_blob(m, "leaf", (math.cos(a) * d, y, math.sin(a) * d), (rad, rad * rng.uniform(tall - 0.1, tall + 0.1), rad), seed + 10 + k,
                        stacks=6, slices=10, bump=0.4, tex=(5.0, 3.0), fine=0.9)
    finish(m, spread * 1.5, tint, gamma)


def live_oak(name, seed, h, spread, fork, girth, tint):
    """A Texas live oak: a short, thick trunk that splits low into long limbs reaching out and up, and a broad dome of
    many clumps over them, wider than it is tall, its underside ragged rather than cut flat, so it reads as a tree
    and not an umbrella."""
    m = cl.Mesh(name)
    m.images["leaf"], m.images["bark"] = LEAF, BARK
    rng = random.Random(seed)
    lean = rng.uniform(0, 6.28)
    lx, lz = math.cos(lean), math.sin(lean)
    t = [v(0, 0, 0), v(0.05 * lx, fork * 0.5, 0.05 * lz), v(0.12 * lx, fork, 0.12 * lz)]
    cl.trunk(m, "bark", t, girth, girth * 0.7, sides=10)
    tips = []
    for k in range(7):
        a = lean + k * 0.9 + rng.uniform(-0.25, 0.25)
        reach = spread * rng.uniform(0.55, 0.8)
        rise = (h - fork) * rng.uniform(0.25, 0.5)
        mid = t[-1] + v(math.cos(a) * reach * 0.45, rise * 0.35, math.sin(a) * reach * 0.45)
        tip = t[-1] + v(math.cos(a) * reach, rise, math.sin(a) * reach)
        cl.trunk(m, "bark", [t[-1], mid, tip], girth * 0.45, girth * 0.1, sides=7)
        tips.append(tip)
    # The dome: clumps spread by the golden angle, higher toward the middle, a few hanging lower at the rim.
    n = 46
    for k in range(n):
        a = lean + k * 2.39996
        d = spread * (0.1 + 0.9 * math.sqrt((k + 0.5) / n))
        dome = 1 - (d / spread) ** 2
        y = fork + (h - fork) * (0.38 + 0.55 * dome) + rng.uniform(-0.45, 0.45)
        if d > spread * 0.75 and rng.random() < 0.35:
            y -= rng.uniform(0.5, 1.2)
        rad = spread * rng.uniform(0.19, 0.3)
        cl.foliage_blob(m, "leaf", (math.cos(a) * d, y, math.sin(a) * d), (rad, rad * rng.uniform(0.55, 0.8), rad), seed + 10 + k,
                        stacks=6, slices=9, bump=0.45, tex=(4.0, 2.4), fine=1.0)
    # Clumps round the limbs' ends fill the crown out from inside, so you don't see through it to the sky.
    for k, tip in enumerate(tips):
        rad = spread * 0.26
        cl.foliage_blob(m, "leaf", (float(tip[0]), float(tip[1]) + rad * 0.3, float(tip[2])), (rad, rad * 0.6, rad), seed + 90 + k,
                        stacks=6, slices=9, bump=0.45, tex=(4.0, 2.4), fine=1.0)
    finish(m, spread * 1.5, tint, 0.7)


def bush(name, seed, spread, tint):
    m = cl.Mesh(name)
    m.images["leaf"] = LEAF
    rng = random.Random(seed)
    for k in range(5):
        a = k * 2.39 + rng.uniform(-0.3, 0.3)
        d = spread * (0.5 * math.sqrt(k / 5))
        rad = spread * rng.uniform(0.42, 0.6)
        cl.foliage_blob(m, "leaf", (math.cos(a) * d, rad * 0.55, math.sin(a) * d), (rad, rad * rng.uniform(0.7, 0.95), rad), seed + k,
                        stacks=5, slices=8, bump=0.34, floor=-0.012 * k, tex=(4.0, 2.5), fine=0.9)
    finish(m, spread * 1.6, tint)


def boulder(name, seed, size):
    """A lump of mossy rock, squarer than a ball, sunk a little into the ground."""
    rx, ry, rz = size
    # The first shape from `seed` on whose top is its top: some come out with a dent in the crown, like a bowl.
    for s in range(seed, seed + 60):
        m = cl.Mesh(name)
        m.images["rock"] = ROCK
        cl.foliage_blob(m, "rock", (0, ry * 0.42, 0), (rx, ry, rz), s, stacks=8, slices=12, bump=0.26, square=0.72, floor=0.0, tex=(2.4, 1.4), fine=0.5)
        points = m.parts["rock"][0]
        crown = max(p[1] for p in points if abs(p[0]) < 1e-6 and abs(p[2]) < 1e-6)
        if crown > max(p[1] for p in points) - 0.03:
            break
    finish(m, max(rx, rz) * 1.4)


def timber(m, a, b, r, sides=10, ends=True):
    """A log lying from `a` to `b`: bark round it, and the cut wood at each end."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    along = unit(b - a)
    side = unit(np.cross(along, v(0, 1, 0))) if abs(along[1]) < 0.9 else v(1, 0, 0)
    up = np.cross(side, along)
    length = float(np.linalg.norm(b - a))

    def ring(p):
        return [p + (side * math.cos(2 * math.pi * i / sides) + up * math.sin(2 * math.pi * i / sides)) * r for i in range(sides)]
    ra, rb = ring(a), ring(b)
    for i in range(sides):
        i2 = (i + 1) % sides
        n0 = unit(ra[i] - a)
        n1 = unit(ra[i2] - a)
        quad = [ra[i], ra[i2], rb[i2], rb[i]]
        nn = [n0, n1, n1, n0]
        uu = [(0, i / sides * 1.6), (0, (i + 1) / sides * 1.6), (length / 1.2, (i + 1) / sides * 1.6), (length / 1.2, i / sides * 1.6)]
        if np.dot(np.cross(quad[1] - quad[0], quad[3] - quad[0]), n0 + n1) < 0:
            quad, nn, uu = quad[::-1], nn[::-1], uu[::-1]
        m.add("bark", quad, nn, uu)
    if ends:
        for centre, rim, out in ((a, ra, -along), (b, rb, along)):
            for i in range(sides):
                tri = [centre, rim[i], rim[(i + 1) % sides]]
                if np.dot(np.cross(tri[1] - tri[0], tri[2] - tri[0]), out) < 0:
                    tri = tri[::-1]
                m.add("heart", tri, [out] * 3, [(0.5, 0.5), (0.5 + 0.4 * math.cos(i), 0.5 + 0.4 * math.sin(i)), (0.5 + 0.4 * math.cos(i + 1), 0.5 + 0.4 * math.sin(i + 1))])


def log_model(name, length, r):
    m = cl.Mesh(name)
    m.images["bark"] = BARK
    m.images["heart"] = (cl.TEX + "plaster_diff.jpg", cl.TEX + "plaster_nor.jpg", cl.TEX + "plaster_arm.jpg")
    timber(m, (-length / 2, r * 0.92, 0), (length / 2, r * 0.92, 0), r)
    for x, a in ((-length * 0.2, 0.9), (length * 0.28, -1.1)):
        timber(m, (x, r * 0.92, 0), (x + 0.15, r * 0.92 + 0.5 * math.cos(a), 0.55 * math.sin(a)), 0.05, sides=5, ends=False)
    finish(m, length * 0.6)


def log_pile(name, length, r):
    """Felled trunks stacked three, two, one."""
    m = cl.Mesh(name)
    m.images["bark"] = BARK
    m.images["heart"] = (cl.TEX + "plaster_diff.jpg", cl.TEX + "plaster_nor.jpg", cl.TEX + "plaster_arm.jpg")
    rng = random.Random(4)
    for row, count in enumerate((3, 2, 1)):
        for k in range(count):
            z = (k - (count - 1) / 2) * r * 2.02
            y = r + row * r * 1.74
            shift = rng.uniform(-0.25, 0.25)
            timber(m, (-length / 2 + shift, y, z), (length / 2 + shift, y, z), r * rng.uniform(0.93, 1.0))
    finish(m, length * 0.6)


def stump(name, r, h):
    m = cl.Mesh(name)
    m.images["bark"] = BARK
    m.images["heart"] = (cl.TEX + "plaster_diff.jpg", cl.TEX + "plaster_nor.jpg", cl.TEX + "plaster_arm.jpg")
    cl.trunk(m, "bark", [v(0, 0, 0), v(0, h * 0.5, 0), v(0, h, 0)], r * 1.25, r, sides=10)
    up = v(0, 1, 0)
    for i in range(10):
        a0, a1 = 2 * math.pi * i / 10, 2 * math.pi * (i + 1) / 10
        m.add("heart", [v(0, h, 0), v(r * math.cos(a1), h, r * math.sin(a1)), v(r * math.cos(a0), h, r * math.sin(a0))], [up] * 3,
              [(0.5, 0.5), (0.5 + 0.4 * math.cos(a1), 0.5 + 0.4 * math.sin(a1)), (0.5 + 0.4 * math.cos(a0), 0.5 + 0.4 * math.sin(a0))])
    finish(m, r * 2)


def forest_floor():
    """The ground under the trees: fallen leaves and needles gone brown, over dark earth. It repeats without a seam,
    as the two pictures it is made from do."""
    size = 1024
    leaf = np.asarray(Image.open(os.path.join(_source, "foliage_diff.jpg")).convert("RGB").resize((size // 2, size // 2), Image.LANCZOS), dtype=np.float32) / 255.0
    leaf = np.tile(leaf, (2, 2, 1))
    earth = np.asarray(Image.open(os.path.join(TEXTURES, "white_diff.jpg")).convert("RGB").resize((size, size), Image.LANCZOS), dtype=np.float32) / 255.0
    lum = leaf.mean(-1, keepdims=True)
    litter = (lum * 1.25) ** 0.85 * np.array([0.37, 0.30, 0.185], dtype=np.float32) + (leaf - lum) * 0.2
    soil = earth * np.array([0.44, 0.40, 0.31], dtype=np.float32)
    # More litter where the earth picture is darker, so the two don't just average to mud.
    mix = np.clip(0.62 + (0.5 - earth.mean(-1, keepdims=True)) * 0.8, 0.35, 0.85)
    out = np.clip(litter * mix + soil * (1 - mix), 0, 1)
    Image.fromarray((out * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "forest_diff.jpg"), quality=88)
    nor = Image.open(os.path.join(TEXTURES, "leaf_nor.jpg")).convert("RGB").resize((size // 2, size // 2), Image.LANCZOS)
    tiled = Image.new("RGB", (size, size))
    for x in (0, size // 2):
        for y in (0, size // 2):
            tiled.paste(nor, (x, y))
    tiled.save(os.path.join(TEXTURES, "forest_nor.jpg"), quality=88)
    arm = np.asarray(Image.open(os.path.join(TEXTURES, "leaf_arm.jpg")).convert("RGB").resize((256, 256), Image.LANCZOS), dtype=np.float32) / 255.0
    arm[..., 1] = np.clip(arm[..., 1] * 0.5 + 0.5, 0.8, 1.0)   # dry leaves: rough
    arm[..., 2] = 0
    Image.fromarray((arm * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "forest_arm.jpg"), quality=88)


def gravel():
    """The bed of a dry stream: the sandy ground picture gone grey and stony."""
    for kind in ("nor", "arm"):
        Image.open(os.path.join(TEXTURES, "ground_%s.jpg" % kind)).save(os.path.join(TEXTURES, "gravel_%s.jpg" % kind), quality=88)
    g = np.asarray(Image.open(os.path.join(TEXTURES, "ground_diff.jpg")).convert("RGB"), dtype=np.float32) / 255.0
    lum = g.mean(-1, keepdims=True)
    mean = float(lum.mean())
    stones = np.clip(mean + (lum - mean) * 1.9, 0, 1) * np.array([0.80, 0.80, 0.77], dtype=np.float32) + (g - lum) * 0.25
    Image.fromarray((np.clip(stones, 0, 1) * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "gravel_diff.jpg"), quality=88)


def dirt():
    """Trodden earth for the tracks and yards: the sandy ground picture, darker and browner."""
    for kind in ("nor", "arm"):
        Image.open(os.path.join(TEXTURES, "ground_%s.jpg" % kind)).save(os.path.join(TEXTURES, "dirt_%s.jpg" % kind), quality=88)
    g = np.asarray(Image.open(os.path.join(TEXTURES, "ground_diff.jpg")).convert("RGB"), dtype=np.float32) / 255.0
    lum = g.mean(-1, keepdims=True)
    mean = float(lum.mean())
    earth = np.clip(mean + (lum - mean) * 1.5, 0, 1) * np.array([0.62, 0.53, 0.40], dtype=np.float32) + (g - lum) * 0.3
    Image.fromarray((np.clip(earth, 0, 1) * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "dirt_diff.jpg"), quality=88)


def main():
    # ONLY=fr_oak_a remakes just that one.
    only = os.environ.get("ONLY")
    if only == "fr_oak_a":
        live_oak("fr_oak_a", 23, 9.0, 6.0, 2.3, 0.45, (0.30, 0.42, 0.19))
        return
    forest_floor()
    gravel()
    dirt()
    spruce("fr_spruce_a", 3, 13.0, 2.7, 3.0, 6, (0.20, 0.33, 0.22))
    spruce("fr_spruce_b", 8, 9.5, 2.2, 2.7, 5, (0.22, 0.36, 0.22))
    spruce("fr_spruce_c", 15, 16.0, 3.0, 3.6, 7, (0.18, 0.30, 0.21))
    pine("fr_pine_a", 5, 15.0, 3.4, (0.27, 0.40, 0.22))
    pine("fr_pine_b", 12, 12.5, 2.9, (0.30, 0.42, 0.21))
    broadleaf("fr_birch_a", 7, 11.0, 2.6, 4.2, 0.15, 11, (0.56, 0.68, 0.28), BIRCH, tall=0.8, gamma=0.62)
    broadleaf("fr_birch_b", 19, 9.0, 2.2, 3.4, 0.13, 9, (0.60, 0.70, 0.26), BIRCH, tall=0.8, gamma=0.62)
    live_oak("fr_oak_a", 23, 9.0, 6.0, 2.3, 0.45, (0.30, 0.42, 0.19))
    bush("fr_bush_a", 2, 1.25, (0.33, 0.48, 0.21))
    bush("fr_bush_b", 9, 0.9, (0.40, 0.52, 0.22))
    boulder("fr_rock_a", 4, (1.5, 1.2, 1.1))
    boulder("fr_rock_b", 13, (2.4, 1.7, 1.9))
    boulder("fr_rock_c", 22, (0.8, 0.55, 0.7))
    log_model("fr_log", 5.5, 0.32)
    log_pile("fr_logpile", 4.6, 0.3)
    stump("fr_stump", 0.36, 0.5)
    print("forest models written")


if __name__ == "__main__":
    main()
