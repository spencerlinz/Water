#!/usr/bin/env python3
"""The game's natural ground: seven materials that repeat, made here (no photographs of ground are used but the rock scan's
own grain), into Assets/textures/ground/<name>_{diff,nor,arm}.jpg:

  cliff     a face of Glen Rose limestone from the side: beds, joints, fallen blocks, pits, stains (10 m)
  pavement  the same rock from above: cracked slabs, solution hollows, lichen (6 m)
  gravel scree caliche soil litter    from Tools/blender/build_ground_scatter.py's <work>/<name>.npy (3, 4, 4, 2.5, 2.5 m)

diff: colour. nor: red and green the way the surface leans along the picture's right and down (0.5 is flat), blue its height
(0 lowest, 1 highest). arm: red sky light, green roughness. And noise.png: three smooth noises that repeat, for the shader's
large patches.

build_ground.py <work dir> <limestone tile jpg> [names...]
"""
import os, sys
import numpy as np
from PIL import Image

WORK, LIME = sys.argv[1:3]
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Assets", "textures", "ground")
METRES = {"cliff": 10.0, "pavement": 6.0, "gravel": 3.0, "scree": 4.0, "caliche": 4.0, "soil": 2.5, "litter": 2.5}
SIZE = 1024


def lin(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def enc(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def srgb(r, g, b):
    return lin(np.array([r, g, b]) / 255)


def fnoise(n, lo, hi, slope, seed, sx=1.0, sy=1.0):
    """Noise that repeats: waves lo to hi a tile, falling off as 1/f^slope; stretched sx along x, sy along y."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(n) * n
    fx, fy = np.meshgrid(f * sx, f * sy)
    k = np.hypot(fx, fy)
    a = np.where((k >= lo) & (k <= hi), 1 / np.maximum(k, 1) ** slope, 0)
    s = np.fft.ifft2(np.fft.fft2(r.standard_normal((n, n))) * a).real
    return s / s.std()


def blur(a, s):
    """A Gaussian blur that wraps, s in pixels."""
    f = np.fft.fftfreq(a.shape[0])
    g = np.exp(-2 * (np.pi * f * s) ** 2)
    return np.fft.ifft2(np.fft.fft2(a) * g[:, None] * g[None, :]).real


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cells(n, count, seed, warp=None, jitter=0.9):
    """Worley cells that repeat: distances to the nearest two points (in cells) and the nearest one's number."""
    r = np.random.default_rng(seed)
    px, py = r.random((count, count)) * jitter + (1 - jitter) / 2, r.random((count, count)) * jitter + (1 - jitter) / 2
    a = (np.arange(n) + 0.5) / n * count
    X, Y = np.meshgrid(a, a)
    if warp is not None:
        X, Y = X + warp[0], Y + warp[1]
    ix, iy = np.floor(X).astype(int), np.floor(Y).astype(int)
    d1 = np.full((n, n), 9.0)
    d2 = d1.copy()
    who = np.zeros((n, n), int)
    for oy in (-1, 0, 1):
        for ox in (-1, 0, 1):
            cx, cy = ix + ox, iy + oy
            wx, wy = cx % count, cy % count
            d = np.hypot(X - cx - px[wy, wx], Y - cy - py[wy, wx])
            near = d < d1
            d2 = np.where(near, d1, np.minimum(d2, d))
            who = np.where(near, wy * count + wx, who)
            d1 = np.where(near, d, d1)
    return d1, d2, who


def facets(n, nx, ny, seed, tilt, warp=None, depth=1.0):
    """A broken face: planes leaning this way and that, each cut off where the next stands further out. nx by ny of them,
    repeating. Gives the height (about 0, in units of a plane's own size times `tilt`) and which plane each point is on."""
    r = np.random.default_rng(seed)
    px, py = r.random((ny, nx)), r.random((ny, nx))
    off = r.normal(0, 0.35, (ny, nx)) * depth
    tx, ty = r.normal(0, 1, (ny, nx)), r.normal(0, 1, (ny, nx))
    X, Y = np.meshgrid((np.arange(n) + 0.5) / n * nx, (np.arange(n) + 0.5) / n * ny)
    if warp is not None:
        X, Y = X + warp[0], Y + warp[1]
    ix, iy = np.floor(X).astype(int), np.floor(Y).astype(int)
    best = np.full((n, n), -99.0)
    who = np.zeros((n, n), int)
    for oy in range(-2, 3):
        for ox in range(-2, 3):
            wx, wy = (ix + ox) % nx, (iy + oy) % ny
            dx, dy = X - ix - ox - px[wy, wx], Y - iy - oy - py[wy, wx]
            h = off[wy, wx] + tilt * (tx[wy, wx] * dx + ty[wy, wx] * dy) - 0.75 * (dx * dx + dy * dy)
            m = h > best
            best = np.where(m, h, best)
            who = np.where(m, wy * nx + wx, who)
    return best, who


def grain(n, repeats):
    """The rock scan's own light and dark, a tile of it repeated: 1 on average."""
    im = Image.open(LIME).convert("RGB")
    k = n // repeats
    a = lin(np.asarray(im.resize((k, k), Image.LANCZOS)) / 255).mean(2)
    a = np.tile(a, (repeats + 1, repeats + 1))[:n, :n] if n % repeats else np.tile(a, (repeats, repeats))
    a = a / blur(a, n / repeats / 6)
    return np.clip(a, 0.35, 1.9)


def skylight(h, px, up=None):
    """How much of the sky each point sees: from how far it lies under its surroundings, near and further; and, on a
    face (`up`), how far what is above it juts out over it."""
    ao = np.ones_like(h)
    for s, k in ((2, 0.55), (6, 0.6), (18, 0.6), (50, 0.5)):
        ao *= np.exp(-k * np.clip((blur(h, s) - h) / (s * px) * 1.2, 0, 3))
    if up:
        worst = np.zeros_like(h)
        for d in (2, 4, 7, 11, 16, 24, 34, 48, 66, 90):
            worst = np.maximum(worst, (np.roll(h, d, 0) - h) / (d * px))
        ao *= 1 - 0.55 * np.clip(worst / 1.6, 0, 1) ** 0.8
    return np.clip(ao, 0.04, 1)


def shrink(a, n=SIZE):
    k = a.shape[0] // n
    if k == 1:
        return a
    return a.reshape(n, k, n, k, *a.shape[2:]).mean((1, 3))


def save(name, colour, h, rough, ao, normal=None):
    """Colour linear; height in metres; the normal worked out from the height unless given (x right, y down, z out)."""
    n = h.shape[0]
    px = METRES[name] / n
    if normal is None:
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * px)
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * px)
        normal = np.stack([-gx, -gy, np.ones_like(h)], -1)
        normal /= np.linalg.norm(normal, axis=2)[:, :, None]
    lo, hi = np.percentile(h, 0.3), np.percentile(h, 99.7)
    h01 = np.clip((h - lo) / (hi - lo), 0, 1)
    c = shrink(colour)
    N = shrink(normal)
    N /= np.linalg.norm(N, axis=2)[:, :, None]
    os.makedirs(OUT, exist_ok=True)

    def put(kind, a, q):
        Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, f"{name}_{kind}.jpg"), quality=q, subsampling=0)
    put("diff", enc(c), 88)
    put("nor", np.stack([N[:, :, 0] * 0.5 + 0.5, N[:, :, 1] * 0.5 + 0.5, shrink(h01)], -1), 90)
    r = shrink(np.broadcast_to(rough, h.shape))
    put("arm", np.stack([shrink(ao), r, r * 0], -1), 85)
    print(f"{name}: height {hi - lo:.3f} m, colour {np.round(enc(c.mean((0, 1))) * 255)}, sky light {ao.mean():.2f}")


def mix(a, b, t):
    return a + (b - a) * t[:, :, None]


def cliff():
    n, W = 2048, METRES["cliff"]
    px = W / n
    r = np.random.default_rng(8)
    a = (np.arange(n) + 0.5) * px
    U, V = np.meshgrid(a, a)
    # The beds, down the face: massive ones, runs of thin platy ones, and soft marl that weathers back between them.
    y = V + 0.09 * fnoise(n, 1, 6, 1.0, 1, 1, 0.5) + 0.022 * fnoise(n, 5, 80, 0.9, 2)
    beds = [(2.1, 1.0), (0.16, 0.1), (0.34, 0.7), (0.22, 0.55), (0.30, 0.8), (0.12, 0.2), (1.35, 0.95), (0.42, 0.0), (0.26, 0.6), (0.18, 0.4),
            (0.9, 0.85), (0.10, 0.1), (0.62, 0.75), (0.55, 0.05), (1.6, 1.0), (0.14, 0.15), (0.24, 0.6), (0.4, 0.8)]
    thick = np.array([b[0] for b in beds]) * W / sum(b[0] for b in beds)
    hard = np.array([b[1] for b in beds])
    top = np.concatenate([[0], np.cumsum(thick)])
    y = y % W
    bed = np.clip(np.searchsorted(top, y, side="right") - 1, 0, len(thick) - 1)
    hrd = hard[bed]
    in_top, in_bot = y - top[bed], top[bed + 1] - y
    # How far each stands out, bed by bed, more here and less there along the face.
    reach = np.stack([fnoise(n, 1, 9, 0.7, 60 + b, 1, 0.02)[0] for b in range(len(beds))])
    H = 0.40 * hrd + 0.09 * reach[bed, np.arange(n)[None, :].repeat(n, 0)] * (0.3 + 0.7 * hrd) + 0.10 * fnoise(n, 1, 5, 0.7, 3)
    # Broken faces: big planes, smaller ones on them, wider than tall.
    w1 = (0.10 * fnoise(n, 3, 40, 0.9, 30), 0.10 * fnoise(n, 3, 40, 0.9, 31))
    f1, k1 = facets(n, 7, 11, 32, 0.55, w1)
    f2, k2 = facets(n, 24, 38, 33, 0.5, w1)
    f3, _ = facets(n, 70, 100, 34, 0.5)
    solid = step(0.3, 0.7, hrd)
    H += (0.16 * f1 + 0.055 * f2 + 0.014 * f3) * (0.35 + 0.65 * solid)
    # Upright joints, only here and there right through a bed.
    d1, d2, _ = cells(n, 5, 35, (0.12 * fnoise(n, 2, 30, 0.9, 36), 0.5 * fnoise(n, 1, 6, 0.9, 37)))
    joint = np.exp(-(d2 - d1) * W / 5 / 2 / 0.02) * step(-0.2, 0.9, fnoise(n, 1, 5, 0.7, 38)) * solid
    H -= 0.10 * joint
    # Each hard bed is rounded off at its top edge and eaten back at its foot; the partings between are deep and dark.
    H -= solid * (0.13 * np.exp(-in_top / 0.05) + 0.17 * np.exp(-in_bot / 0.045))
    H = blur(H, 2.0)
    H += 0.016 * fnoise(n, 8, 420, 1.05, 7)
    lam = fnoise(n, 20, 260, 0.7, 8, 0.05, 1.0)
    H += (0.004 + 0.010 * (1 - solid)) * lam
    p1, _, _ = cells(n, 120, 9, (0.5 * fnoise(n, 4, 60, 0.8, 10), 0.5 * fnoise(n, 4, 60, 0.8, 11)))
    p2, _, _ = cells(n, 44, 12, (0.4 * fnoise(n, 4, 40, 0.8, 13), 0.4 * fnoise(n, 4, 40, 0.8, 14)))
    H -= step(0.2, 1.3, fnoise(n, 1, 9, 0.8, 15, 1, 0.5)) * step(0.42, 0.12, p1) * 0.024 * solid
    H -= step(0.7, 1.7, fnoise(n, 1, 8, 0.8, 16)) * step(0.4, 0.1, p2) * 0.05 * solid
    H = blur(H, 0.8)
    ao = skylight(H, px, up=True)
    # Its colour: cream where it broke lately, grey where it has stood in the weather, stained below the ledges.
    kr = np.random.default_rng(40)
    tone = kr.normal(0, 1, 77)[k1] * 0.6 + kr.normal(0, 1, 24 * 38)[k2] * 0.4 + np.random.default_rng(41).normal(0, 0.7, len(beds))[bed]
    weather = step(-1.1, 1.1, fnoise(n, 1, 14, 0.9, 20) * 0.8 + tone * 0.6)
    c = mix(np.broadcast_to(srgb(214, 200, 170), (n, n, 3)), srgb(166, 160, 147), weather)
    c = mix(c, srgb(194, 166, 122), 0.5 * step(0.2, 1.8, fnoise(n, 1, 10, 0.9, 21, 1, 1.8) + tone * 0.4))
    c = mix(c, srgb(178, 158, 122), (1 - solid) * 0.7)
    runs = fnoise(n, 3, 200, 0.75, 22, 1.0, 0.07)
    where = step(-0.1, 1.3, fnoise(n, 1, 6, 0.7, 23, 1, 0.3))
    dark = where * step(0.1, 1.4, runs) * np.exp(-np.minimum(in_top, 1.6) / 1.1) * (0.4 + 0.6 * solid)
    c = mix(c, srgb(66, 63, 57), 0.7 * dark)
    seep = step(0.6, 1.7, fnoise(n, 1, 9, 0.7, 24, 1, 0.4)) * np.exp(-in_top / 0.14)
    c = mix(c, srgb(146, 104, 62), 0.5 * seep)
    c = mix(c, srgb(226, 218, 200), 0.4 * step(1.0, 2.2, fnoise(n, 2, 120, 0.7, 25, 1.0, 0.09)) * solid)
    lichen = step(1.1, 1.9, fnoise(n, 8, 200, 0.6, 26) * 0.8 + fnoise(n, 1, 6, 0.7, 27) * 0.7)
    c = mix(c, srgb(118, 120, 104), 0.55 * lichen)
    c *= (1 + 0.07 * fnoise(n, 30, 700, 0.5, 28) + 0.05 * lam)[:, :, None]
    c *= grain(n, 4)[:, :, None] ** 0.35
    c *= (0.40 + 0.60 * ao ** 0.8)[:, :, None]
    save("cliff", c, H, np.clip(0.86 - 0.1 * dark + 0.03 * lam, 0.6, 1), ao)


def pavement():
    n, W = 2048, METRES["pavement"]
    px = W / n
    warp = (0.045 * fnoise(n, 1, 40, 1.3, 1), 0.045 * fnoise(n, 1, 40, 1.3, 2))
    f1, who = facets(n, 5, 5, 3, 0.16, warp, 0.25)
    d1, d2, _ = cells(n, 5, 4, (warp[0] * 1.2, warp[1] * 1.2))
    H = 0.06 * f1 + 0.05 * fnoise(n, 1, 7, 0.9, 6)
    gap = (d2 - d1) * W / 5 / 2
    crack = np.exp(-gap / 0.022) * step(-0.7, 0.3, fnoise(n, 1, 6, 0.7, 5))
    H -= 0.085 * crack
    # Finer cracks within the slabs, here and there, and thin layers broken away.
    g1, g2, _ = cells(n, 14, 7, (0.06 * fnoise(n, 2, 60, 1.2, 8), 0.06 * fnoise(n, 2, 60, 1.2, 9)))
    fine = np.exp(-(g2 - g1) * W / 14 / 2 / 0.006) * step(0.0, 0.9, fnoise(n, 1, 6, 0.7, 10))
    H -= 0.016 * fine
    flake = step(0.25, 0.32, fnoise(n, 1, 40, 1.05, 17)) + step(0.9, 0.96, fnoise(n, 1, 40, 1.05, 18))
    H += 0.016 * flake
    # Hollows the rain has dissolved, their floors flat and full of dirt and grit; the rest rough and pitted.
    low = fnoise(n, 2, 26, 1.0, 11)
    pan = step(0.95, 1.25, low)
    H -= 0.040 * pan
    H += 0.004 * fnoise(n, 10, 500, 0.95, 12) * (1 - 0.6 * pan)
    f2, _ = facets(n, 60, 60, 19, 0.4)
    H += 0.004 * f2 * (1 - pan)
    p1, _, _ = cells(n, 150, 13, (0.5 * fnoise(n, 4, 70, 0.7, 14), 0.5 * fnoise(n, 4, 70, 0.7, 15)))
    H -= 0.012 * step(0.45, 0.15, p1) * step(-0.3, 1.0, fnoise(n, 2, 14, 0.8, 16)) * (1 - pan)
    H = blur(H, 0.8)
    ao = skylight(H, px)
    tone = np.random.default_rng(5).normal(0, 1, 25)[who] + 0.6 * flake
    c = mix(np.broadcast_to(srgb(200, 189, 164), (n, n, 3)), srgb(158, 153, 142), step(-1.2, 1.2, fnoise(n, 1, 12, 0.9, 20) + 0.4 * tone))
    c = mix(c, srgb(188, 164, 124), 0.5 * step(0.4, 1.8, fnoise(n, 1, 9, 0.8, 21)))
    dirt = np.clip(pan * step(-0.8, 0.6, fnoise(n, 3, 60, 0.8, 22) + low - 0.6) + step(0.35, 0.9, crack), 0, 1)
    d = mix(np.broadcast_to(srgb(132, 112, 84), (n, n, 3)), srgb(172, 152, 118), step(-1, 1, fnoise(n, 20, 700, 0.35, 23)))
    # Lichen: grey, near black, and a little orange, in rounded blotches.
    for seed, colour, amount, cut in ((30, srgb(96, 95, 88), 0.6, 0.9), (31, srgb(212, 209, 196), 0.5, 1.0), (32, srgb(176, 128, 66), 0.45, 2.0)):
        l1, _, w2 = cells(n, 34, seed, (0.35 * fnoise(n, 6, 90, 0.8, seed + 5), 0.35 * fnoise(n, 6, 90, 0.8, seed + 6)))
        size = np.random.default_rng(seed).uniform(0.05, 0.5, 34 * 34)[w2]
        c = mix(c, colour, amount * step(size, size * 0.75, l1) * step(cut - 0.7, cut, fnoise(n, 1, 9, 0.8, seed + 9)))
    c *= (1 + 0.07 * fnoise(n, 30, 700, 0.5, 28))[:, :, None]
    c *= grain(n, 3)[:, :, None] ** 0.3
    c = mix(c, d, dirt)
    c *= (0.5 + 0.5 * ao)[:, :, None]
    save("pavement", c, H, 0.86 + 0.08 * dirt, ao)


def scattered(name):
    a = np.load(os.path.join(WORK, name + ".npy")).astype(float)
    c, h, N, ao = a[:, :, :3], a[:, :, 3], a[:, :, 4:7].copy(), a[:, :, 7]
    N /= np.linalg.norm(N, axis=2)[:, :, None] + 1e-6
    N[:, :, 1] *= -1        # Blender's y is up the picture
    ao = np.clip(ao, 0, 1)
    c = c * (0.55 + 0.45 * ao)[:, :, None]
    save(name, c, h, {"gravel": 0.8, "scree": 0.86, "caliche": 0.92, "soil": 0.94, "litter": 0.88}[name], ao ** 1.2, N)


def noise():
    n = 512
    ch = [fnoise(n, 1, 40, 1.0, 41), fnoise(n, 2, 90, 0.85, 42), fnoise(n, 1, 12, 0.9, 43)]
    out = np.stack([np.clip(c * 0.2 + 0.5, 0, 1) for c in ch], -1)
    Image.fromarray((out * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, "noise.png"))


names = sys.argv[3:] or ["cliff", "pavement", "gravel", "scree", "caliche", "soil", "litter", "noise"]
for name in names:
    {"cliff": cliff, "pavement": pavement, "noise": noise}.get(name, lambda: scattered(name))()
