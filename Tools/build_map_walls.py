#!/usr/bin/env python3
"""Makes the walls of the smaller maps (`Mat`, Game/World.swift): original work, from build_wall_textures.py's surfaces.

    python3 Tools/build_map_walls.py [name ...]     writes Assets/textures/map_<name>_diff/_nor/_arm.jpg

Unlike the big map's, whose shader colours its walls, these carry their colour with them: every stone and brick its own
shade, and the stains and mends of a wall a hundred years by the sea.
"""
import os, sys
import numpy as np
from PIL import Image
import build_wall_textures as b
from build_wall_textures import N, xx, yy, noise, ss, rnd, blur, box_field, running

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Assets', 'textures')


def hexc(c):
    v = np.array([(c >> 16) & 255, (c >> 8) & 255, c & 255]) / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def tone(a, c, t):
    return a * (1 - t[..., None]) + np.asarray(c) * t[..., None]


def write(name, w, h, height, depth, col, rough, ao=None, metal=None):
    """height 0..1 over `depth` metres, col linear."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * depth / (2 * w / N)
    dy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * depth / (2 * h / N)
    z = 1 / np.sqrt(1 + dx * dx + dy * dy)
    nor = np.stack([-dx * z, -dy * z, z], -1) * 0.5 + 0.5
    if ao is None: ao = np.clip(1 + (height - blur(height, 18)) * 2.2, 0.35, 1)
    arm = np.stack([ao, np.clip(rough, 0.05, 1), np.zeros_like(ao) if metal is None else metal], -1)
    col = np.clip(col, 0.012, 0.9)
    s = np.where(col <= 0.0031308, col * 12.92, 1.055 * col ** (1 / 2.4) - 0.055)
    def out(a, suffix, size, q):
        im = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
        if size != N: im = im.resize((size, size), Image.LANCZOS)
        im.save(f'{OUT}/map_{name}_{suffix}.jpg', quality=q, subsampling=0 if suffix == 'nor' else 2)
    out(s, 'diff', 2048, 84); out(nor, 'nor', 1024, 88); out(arm, 'arm', 512, 85)
    print(name, 'mean', (s.reshape(-1, 3).mean(0) * 255).astype(int), sum(os.path.getsize(f'{OUT}/map_{name}_{x}.jpg') for x in ('diff', 'nor', 'arm')) // 1024, 'KB')


def rank(a):
    o = np.empty(a.size); o[np.argsort(a.ravel())] = np.linspace(0, 1, a.size)
    return o.reshape(a.shape)


def plaster():
    # Lime render, many coats of wash gone chalky, fallen in places to the coat under it. 4.8 m.
    W = 4.8
    sand = noise(1, 300, 1000, 0.1); sweep = noise(2, 30, 500, 1.0, sx=3); lumps = noise(3, 6, 90, 1.4)
    cloud = rank(noise(4, 1.5, 200, 1.35)); mid = rank(noise(5, 6, 700, 1.1)); run = rank(noise(6, 10, 700, 0.8, sy=20))
    crackn = np.abs(noise(7, 4, 70, 1.4)); cm = ss(0.55, 0.9, rank(noise(8, 1, 8, 1.2)))
    crack = np.exp(-(crackn / 0.010) ** 2) * cm
    lost = noise(9, 2, 260, 1.35) - 0.25 * np.abs(noise(10, 12, 300, 1.0))
    lost = rank(lost); off = ss(0.962, 0.969, lost); lip = ss(0.935, 0.963, lost) * (1 - off)
    h = 0.70 + 0.030 * sand + 0.030 * lumps + 0.022 * sweep + 0.05 * lip - 0.25 * off + 0.05 * off * sand - 0.30 * crack
    c = np.ones((N, N, 3)) * hexc(0xD2C4AA)
    c = tone(c, hexc(0xBFA884), ss(0.45, 0.95, cloud) * 0.75)
    c = tone(c, hexc(0xDFD6C4), ss(0.60, 0.98, mid) * 0.55)
    c = tone(c, hexc(0x8F7E63), ss(0.72, 1.0, run) * 0.38)
    c = tone(c, hexc(0xAE9A7B), off * 0.9)
    c *= (1 + 0.035 * sand + 0.03 * sweep)[..., None]
    c *= (1 - 0.45 * crack - 0.22 * np.exp(-((lost - 0.9655) / 0.003) ** 2))[..., None]
    write('plaster', W, W, h, 0.012, c, 0.90 + 0.05 * off)


def blocks(cols, rows, W, H, joint, rad, seed, wob=0.0012):
    c, r, px, py = running(cols, rows, W, H)
    a, bb, t, k = (rnd(seed + i, c, r) for i in range(4))
    d = box_field(px + (a - .5) * joint * 0.4, py + (bb - .5) * joint * 0.3, W / cols - joint, H / rows - joint, rad) + noise(seed + 5, 12, 260, 1.0) * wob
    return c, r, px, py, a, bb, t, k, d


def sandstone():
    # Honey sandstone in big weathered blocks, 80 x 40 cm, edges worn round. 4 m.
    W = H = 4.0
    c0, r0, px, py, a, bb, t, k, d = blocks(5, 10, W, H, 0.014, 0.016, 20, 0.0022)
    d -= np.maximum(noise(26, 8, 200, 1.0) - 1.9, 0) * 0.03
    face = ss(-0.002, 0.010, d); pillow = ss(0, 0.07, d)
    bed = noise(27, 6, 500, 0.9, sx=9); fine = noise(28, 200, 1000, 0.3); mid = noise(29, 12, 200, 1.1)
    hole = np.maximum(noise(30, 40, 500, 0.6) - 1.9, 0)
    fh = 0.55 + 0.20 * pillow + 0.05 * bed + 0.03 * mid + 0.012 * fine - 0.14 * hole + (px / 0.8 * (a - .5) + py / 0.4 * (bb - .5)) * 0.14
    h = np.clip((0.26 + 0.02 * fine) * (1 - face) + np.maximum(fh, 0.3) * face, 0, 1)
    stone = np.ones((N, N, 3)) * hexc(0xB9A384)
    stone = tone(stone, hexc(0x9C8362), ss(0.55, 1.0, t))
    stone = tone(stone, hexc(0xCABDA2), ss(0.6, 1.0, k))
    stone *= (1 + (a - .5) * 0.24 + 0.05 * bed + 0.05 * mid + 0.025 * fine - 0.25 * hole)[..., None]
    col = stone * face[..., None] + hexc(0xA89A80) * (1 - face[..., None])
    run = rank(noise(33, 8, 600, 0.85, sy=18)); cloud = rank(noise(34, 1.5, 160, 1.3))
    col = tone(col, hexc(0x6E5F49), ss(0.70, 1.0, run) * 0.34 + ss(0.75, 1.0, cloud) * 0.18)
    col *= (1 - 0.35 * np.exp(-(np.abs(d) / 0.004) ** 2))[..., None]
    write('sandstone', W, H, h, 0.030, col, 0.90 + 0 * h)


def bricks(name, seed, faces, mortar, soot):
    # 12 x 36 bricks: 2.438 m.
    W = H = 2.4384
    c0, r0, px, py, a, bb, t, k, d = blocks(12, 36, W, H, 0.010, 0.004, seed, 0.0009)
    d -= np.maximum(noise(seed + 6, 30, 400, 0.7) - 1.8, 0) * 0.006
    face = ss(-0.001, 0.004, d); drag = noise(seed + 7, 80, 1000, 0.5, sy=6); fine = noise(seed + 8, 200, 1000, 0.2)
    h = np.clip((0.26 + 0.05 * fine) * (1 - face) + (0.85 + 0.04 * drag + (px / 0.2 * (a - .5) + py / 0.06 * (bb - .5)) * 0.16) * face, 0, 1)
    col = np.ones((N, N, 3)) * hexc(faces[0])
    col = tone(col, hexc(faces[1]), ss(0.45, 0.95, t)); col = tone(col, hexc(faces[2]), ss(0.86, 1.0, k) * 0.8)
    col *= (1 + (a - .5) * 0.34 + 0.05 * drag + 0.03 * fine)[..., None]
    col = col * face[..., None] + hexc(mortar) * (1 + 0.05 * fine)[..., None] * (1 - face[..., None])
    run = rank(noise(seed + 9, 6, 500, 0.85, sy=16)); cloud = rank(noise(seed + 10, 1.5, 160, 1.3)); mid = rank(noise(seed + 11, 5, 500, 1.1))
    col = tone(col, hexc(0x2E2823), (ss(0.6, 1.0, run) * 0.4 + ss(0.55, 1.0, cloud) * 0.35) * soot)
    col = tone(col, hexc(0xC2B9AA), ss(0.90, 1.0, mid) * 0.30)
    write(name, W, H, h, 0.010, col, 0.88 + 0 * h)


def concrete():
    # Cast against boards 15 cm wide, in lifts of 1.2 m. 4.8 m.
    W = H = 4.8
    u, v = xx * 4, yy * 32
    r = np.floor(v); f = v - r
    a = rnd(61, r, np.floor(u + rnd(62, r) * 4) % 4)
    grain = noise(63, 40, 1000, 0.6, sx=14); fine = noise(64, 200, 1000, 0.2); cloud = noise(65, 1, 40, 1.2)
    e = np.minimum(f, 1 - f) * H / 32
    lift = np.minimum((yy * 4) % 1, 1 - (yy * 4) % 1) * 1.2
    air = np.maximum(noise(66, 80, 700, 0.5) - 2.4, 0)
    ties = np.hypot((((xx * 8) % 1) - .5) * 0.6, (((yy * 4) % 1) - .5) * 1.2)
    hole = ss(0.016, 0.011, ties)
    h = 0.62 + (a - .5) * 0.16 + 0.05 * grain + 0.12 * np.exp(-(e / 0.002) ** 2) - 0.35 * np.exp(-(lift / 0.004) ** 2) - 0.4 * np.minimum(air, 1) - 0.5 * hole
    col = np.ones((N, N, 3)) * hexc(0xAFA99C)
    col *= (1 + (a - .5) * 0.12 + 0.045 * cloud + 0.03 * grain + 0.02 * fine - 0.10 * np.exp(-(e / 0.003) ** 2) - 0.25 * np.exp(-(lift / 0.004) ** 2) - 0.3 * np.minimum(air, 1) - 0.5 * hole)[..., None]
    run = rank(noise(67, 6, 600, 0.85, sy=18)); c2 = rank(noise(68, 1.5, 200, 1.3))
    col = tone(col, hexc(0x57514A), ss(0.72, 1.0, run) * 0.42 + ss(0.7, 1.0, c2) * 0.15)
    col = tone(col, hexc(0x8A6A4A), ss(0.93, 1.0, rank(noise(69, 5, 500, 0.9, sy=14))) * 0.35)
    write('concrete', W, H, np.clip(h, 0, 1), 0.012, col, 0.86 + 0 * h)


def limewash():
    # Whitewash over rubble stone, laid on thick for centuries. 3.2 m.
    W = H = 3.2
    c0, r0, px, py, a, bb, t, k, d = blocks(8, 16, W, H, 0.02, 0.03, 80, 0.006)
    under = blur(ss(-0.01, 0.03, d) * (0.7 + 0.5 * a), 7)
    sand = noise(86, 250, 1000, 0.1); lumps = noise(87, 8, 160, 1.3); brush = noise(88, 60, 900, 0.7, sx=5)
    lost = rank(noise(89, 3, 500, 1.15) - 0.3 * np.abs(noise(90, 14, 400, 1.0))); off = ss(0.968, 0.976, lost)
    h = 0.35 + 0.40 * under + 0.05 * lumps + 0.018 * sand + 0.015 * brush - 0.07 * off
    col = np.ones((N, N, 3)) * hexc(0xDBD5C8)
    cloud = rank(noise(91, 1.5, 200, 1.3)); run = rank(noise(92, 9, 700, 0.85, sy=18))
    col = tone(col, hexc(0xC9BEA8), ss(0.5, 1.0, cloud) * 0.6)
    col = tone(col, hexc(0x8D8168), ss(0.74, 1.0, run) * 0.34)
    col = tone(col, hexc(0xA08D6E), off)
    col *= (1 + 0.03 * brush + 0.02 * sand - 0.35 * np.clip(blur(under, 12) - under, 0, 1))[..., None]
    write('limewash', W, H, np.clip(h, 0, 1), 0.035, col, 0.92 + 0 * h)


ALL = dict(plaster=plaster, sandstone=sandstone, concrete=concrete, limewash=limewash,
           brick=lambda: bricks('brick', 40, (0x96604E, 0x7A4B3E, 0xAA8269), 0xB3A896, 0.5),
           sootbrick=lambda: bricks('sootbrick', 55, (0x7B5042, 0x5F4138, 0x94674F), 0x8C7F6E, 0.8))
if __name__ == '__main__':
    for n in sys.argv[1:] or ALL: ALL[n]()
