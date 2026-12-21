"""Assets/textures/road_grain.jpg: 1.3 m of asphalt close to, as a tile (original work, made here): crushed stone rolled
into black binder. Red: its tone, half grey on average. Green, blue: which way its surface leans (across x and z).
    python3 Tools/gfx/make_road_grain.py Assets/textures/road_grain.jpg"""
import sys
import numpy as np
from PIL import Image

N = 1024
rng = np.random.default_rng(8)

def stones(n, jitter, sharp, seed):
    """Distance to the nearest edge between stones (0 at it), which stone, and its middle's distance."""
    r = np.random.default_rng(seed)
    pts = np.stack(np.meshgrid(np.arange(n), np.arange(n)), -1) + .5 + r.uniform(-jitter, jitter, (n, n, 2))
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) * (n / N)
    ci, cj = x.astype(int), y.astype(int)
    d1 = np.full((N, N), 9., np.float32); d2 = d1.copy(); idx = np.zeros((N, N), int)
    st = r.uniform(.75, 1.35, (n, n)); an = r.uniform(0, np.pi, (n, n))
    for oj in range(-2, 3):
        for oi in range(-2, 3):
            i, j = ci + oi, cj + oj
            im, jm = i % n, j % n
            dx = x - (pts[jm, im, 0] + (i - im)); dy = y - (pts[jm, im, 1] + (j - jm))
            a = an[jm, im]; s = st[jm, im]
            u = dx * np.cos(a) + dy * np.sin(a); v = -dx * np.sin(a) + dy * np.cos(a)
            d = np.sqrt((u * s) ** 2 + (v / s) ** 2)
            new = d < d1
            d2 = np.where(new, d1, np.minimum(d2, d)); d1 = np.where(new, d, d1); idx = np.where(new, jm * n + im, idx)
    return d2 - d1, idx, d1

tone = np.zeros((N, N)); height = np.zeros((N, N))
e, i, d = stones(118, .45, 0, 1)
r = np.random.default_rng(2)
shade = r.beta(2.0, 2.6, 118 * 118); up = r.random(118 * 118)
s = np.clip((e - .10) * 4.5, 0, 1) * np.clip((.78 - d) * 4, 0, 1)
bare = np.clip((up[i] - .28) * 6, 0, 1)            # stones the binder still covers
tone = .20 + s * bare * (.18 + .80 * shade[i])
height = s * (.5 + .5 * up[i])
e2, i2, d2 = stones(300, .45, 0, 3)                # and the sand between them
sand = r.random(300 * 300)
fill = np.clip((e2 - .1) * 3, 0, 1) * sand[i2]
tone = np.where(s * bare > .15, tone + (sand[i2] - .5) * .10, .15 + .34 * fill)
height = np.maximum(height, fill * .35)
def blur(a, n):
    for _ in range(n):
        a = (a + np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 5
    return a
def even(a, sigma):
    """Nothing in it wider than a few stones, or the tile shows as it repeats."""
    f = np.fft.fftfreq(N)
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    return a - np.fft.ifft2(np.fft.fft2(a) * g).real
height = blur(height, 2); tone = even(blur(tone, 1), 14)
tone = .5 + (tone - tone.mean()) * (.15 / tone.std())
nx = (np.roll(height, 1, 1) - np.roll(height, -1, 1)); nz = (np.roll(height, 1, 0) - np.roll(height, -1, 0))
k = .55
out = np.stack([tone, .5 + nx * k, .5 + nz * k], -1)
Image.fromarray(np.clip(out * 255, 0, 255).astype(np.uint8)).save(sys.argv[1], quality=90, subsampling=0)
print(tone.mean(), tone.std(), np.abs(nx).mean())
