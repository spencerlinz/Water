"""Assets/textures/road_wear.jpg: what 24 m of old street has on it, as a tile (original work, made here).
Red: cracks sealed with tar. Green: open cracks and crazing. Blue: blotches, half grey where there is nothing.
    python3 Tools/gfx/make_road_wear.py Assets/textures/road_wear.jpg"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

N = 2048
rng = np.random.default_rng(24)

def noise(freq, seed):
    """Tiling smooth noise, `freq` cells across, 0..1."""
    r = np.random.default_rng(seed)
    g = r.random((freq, freq))
    t = np.arange(N) * freq / N
    i = t.astype(int); f = t - i; f = f * f * (3 - 2 * f)
    a = g[i][:, i]; b = g[i][:, (i + 1) % freq]; c = g[(i + 1) % freq][:, i]; d = g[(i + 1) % freq][:, (i + 1) % freq]
    fx = f[None, :]; fy = f[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

def fbm(freq, octaves, seed):
    s = np.zeros((N, N)); amp = .5; tot = 0
    for o in range(octaves):
        s += amp * noise(freq * 2 ** o, seed + o); tot += amp; amp *= .55
    return s / tot

def wrapped(draw_fn):
    big = Image.new('L', (N * 3, N * 3), 0)
    draw_fn(ImageDraw.Draw(big))
    a = np.asarray(big).astype(np.float32)
    out = np.zeros((N, N), np.float32)
    for j in range(3):
        for i in range(3):
            out = np.maximum(out, a[j * N:(j + 1) * N, i * N:(i + 1) * N])
    return out

def wander(x, y, ang, length, step, turn, pull):
    """A line that wanders about its heading."""
    pts = [(x, y)]; a = ang; n = int(length / step)
    for _ in range(n):
        a += rng.normal(0, turn); a += (ang - a) * pull
        x += np.cos(a) * step; y += np.sin(a) * step
        pts.append((x, y))
    return pts

PX = N / 24.0   # pixels a metre

def sealed(d):
    # Along the road (x), across it (y), and a few that go their own way.
    for _ in range(5):
        p = wander(N + rng.random() * N, N + rng.random() * N, rng.normal(0, .05), rng.uniform(5, 17) * PX, 9, .28, .10)
        blob(d, p, .035)
    for _ in range(7):
        p = wander(N + rng.random() * N, N + rng.random() * N, np.pi / 2 + rng.normal(0, .08), rng.uniform(2.5, 8) * PX, 9, .30, .10)
        blob(d, p, .035)
        if rng.random() < .5:
            q = p[len(p) // 2]
            blob(d, wander(q[0], q[1], rng.uniform(-.9, .9) + (np.pi if rng.random() < .5 else 0), rng.uniform(1, 3) * PX, 9, .3, .1), .03)

def blob(d, pts, r):
    w = r * PX
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        w += rng.normal(0, .25); w = min(max(w, r * PX * .65), r * PX * 1.5)
        for t in (0, .33, .66):
            x = x0 + (x1 - x0) * t; y = y0 + (y1 - y0) * t
            d.ellipse((x - w, y - w, x + w, y + w), fill=255)

def cracks(d):
    for k in range(26):
        along = k % 3 == 0
        a = (0 if along else np.pi / 2) + rng.normal(0, .2)
        p = wander(N + rng.random() * N, N + rng.random() * N, a, rng.uniform(1.2, 6) * PX, 7, .55, .12)
        d.line(p, fill=255, width=2)
        for _ in range(3):
            q = p[int(rng.integers(len(p)))]
            d.line(wander(q[0], q[1], a + rng.choice([-1, 1]) * rng.uniform(.5, 1.3), rng.uniform(.3, 1.4) * PX, 6, .6, .1), fill=210, width=1)

def crazing():
    """Alligator cracking: the edges of cells about 20 cm across, in a few worn places."""
    n = 110
    pts = (np.stack(np.meshgrid(np.arange(n), np.arange(n)), -1) + .5 + rng.uniform(-.42, .42, (n, n, 2))) / n * N
    y, x = np.mgrid[0:N, 0:N].astype(np.float32)
    x = x + (noise(64, 5) - .5) * 14; y = y + (noise(64, 6) - .5) * 14
    c = N / n; ci = (x // c).astype(int); cj = (y // c).astype(int)
    d1 = np.full((N, N), 1e9, np.float32); d2 = d1.copy()
    for oj in range(-1, 2):
        for oi in range(-1, 2):
            i = ci + oi; j = cj + oj
            q = pts[j % n, i % n]
            qx = q[..., 0] + (i - i % n) * c; qy = q[..., 1] + (j - j % n) * c
            dd = np.sqrt((x - qx) ** 2 + (y - qy) ** 2).astype(np.float32)
            new = dd < d1
            d2 = np.where(new, d1, np.minimum(d2, dd)); d1 = np.where(new, dd, d1)
    edge = np.clip(1.6 - (d2 - d1), 0, 1)
    where = np.clip((fbm(6, 3, 40) - .63) * 14, 0, 1)
    return edge * where

R = np.asarray(Image.fromarray(wrapped(sealed).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1))).astype(np.float32)
G = np.maximum(wrapped(cracks) * np.clip(noise(40, 9) * 1.6, 0, 1), crazing() * 215)
blotch = .5 + (fbm(5, 6, 70) - .5) * 1.25
def spots(d):
    for _ in range(300):
        x, y = N + rng.random(2) * N; r = rng.uniform(.02, .16) ** 1.0 * PX * rng.uniform(.3, 1)
        d.ellipse((x - r, y - r * rng.uniform(.7, 1), x + r, y + r), fill=int(rng.uniform(60, 200)))
sp = np.asarray(Image.fromarray(wrapped(spots).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.2))).astype(np.float32) / 255
blotch = np.clip(blotch - sp * .3, 0, 1)
out = np.stack([R, G, blotch * 255], -1)
Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(sys.argv[1], quality=88, subsampling=0)
