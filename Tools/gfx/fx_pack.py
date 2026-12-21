#!/usr/bin/env python3
# Packs the frames that fx_sim.py rendered into the picture books the game reads (Assets/fx/*.jpg, EffectsRenderer.swift).
#
#   python3 -I Tools/gfx/fx_pack.py <work folder> <fireball|puff|flame> [out folder]
#
#  <kind>_a.jpg   light from the right, the top and behind (r, g, b), as the square root of it, times how solid it is there
#  <kind>_b.jpg   light from the left, below and the front
#  <kind>_c.jpg   r how solid, g its own fire (square root), b nothing
#  flame.jpg      r fire, g soot (square roots); the last frames run into the first, so that it goes round for ever
#
# Eight by eight cells, read along the rows.
import os
import sys

import numpy as np
from PIL import Image

work, kind = sys.argv[1], sys.argv[2]
out = sys.argv[3] if len(sys.argv) > 3 else "Assets/fx"
CELL = {"fireball": 256, "puff": 192, "flame": 256}[kind]
folder = os.path.join(work, kind)
os.makedirs(out, exist_ok=True)


def linear(name, frame):
    a = np.asarray(Image.open(os.path.join(folder, "%s_%03d.png" % (name, frame))).convert("RGB")).astype(np.float32) / 255
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def soft_edge(h, w, by=0.045):
    """One in the middle, falling to nothing at a cell's edges, so that nothing is ever cut off straight."""
    y = np.minimum(np.arange(h) + 0.5, h - np.arange(h) - 0.5) / h
    x = np.minimum(np.arange(w) + 0.5, w - np.arange(w) - 0.5) / w
    f = lambda t: np.clip(t / by, 0, 1) ** 2 * (3 - 2 * np.clip(t / by, 0, 1))
    return f(y)[:, None] * f(x)[None, :]


def fit(a, w, h):
    chans = [np.asarray(Image.fromarray(a[..., k]).resize((w, h), Image.LANCZOS)) for k in range(a.shape[-1])]
    return np.clip(np.stack(chans, -1), 0, 1)


def solid(c):
    """How much of the backdrop is hidden (the denoiser leaves a little haze in the empty air: taken off)."""
    return np.clip((1 - c[..., 2] - 0.022) / 0.955, 0, 1)


def save(sheet, name, quality=88):
    path = os.path.join(out, name)
    Image.fromarray((np.clip(sheet, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path, quality=quality, subsampling=0)
    print(path, sheet.shape, "%d KB" % (os.path.getsize(path) // 1024))


if kind == "flame":
    w, h, first, count, lap = CELL // 2, CELL, 47, 64, 14
    sheet = np.zeros((h * 8, w * 8, 3), np.float32)

    def cell(f):
        c = linear("c", f)
        return np.stack([c[..., 0], solid(c), np.zeros_like(c[..., 0])], -1)

    for k in range(count):
        a = cell(first + k)
        if k >= count - lap:
            # The end of it turns into what comes before its beginning.
            t = (k - (count - lap) + 1) / (lap + 1)
            a = a * (1 - t) + cell(first + k - count) * t
        a = fit(a, w, h)
        edge = soft_edge(h, w, 0.06)
        edge[h // 2:] = soft_edge(h, w, 0.06)[h // 2, :][None, :]     # (it stands on its foot)
        edge[h - h // 32:] = 0                                        # (the denoiser's seam along the bottom)
        y, x = (k // 8) * h, (k % 8) * w
        sheet[y:y + h, x:x + w] = np.sqrt(a * edge[..., None])
    peak = np.percentile(sheet[..., 0][sheet[..., 0] > 0.05], 99.5)
    sheet[..., 0] = np.clip(sheet[..., 0] / peak, 0, 1)
    save(sheet, "flame.jpg")
else:
    n = CELL
    A, B, C = (np.zeros((n * 8, n * 8, 3), np.float32) for _ in range(3))
    edge = soft_edge(n, n)
    for k in range(64):
        a, b, c = linear("a", k + 1), linear("b", k + 1), linear("c", k + 1)
        s = solid(c)
        c = np.stack([s, c[..., 0], np.zeros_like(s)], -1)
        a, b, c = (fit(x, n, n) * edge[..., None] for x in (a, b, c))
        y, x = (k // 8) * n, (k % 8) * n
        at = (slice(y, y + n), slice(x, x + n))
        A[at], B[at] = np.sqrt(a), np.sqrt(b)
        C[at] = np.stack([c[..., 0], np.sqrt(c[..., 1]), c[..., 2]], -1)
    if kind == "fireball":
        peak = np.percentile(C[..., 1][C[..., 1] > 0.1], 99.5)
        print("heat peak", peak)
        C[..., 1] = np.clip(C[..., 1] / peak, 0, 1)
    top = np.percentile(np.maximum(A, B)[C[..., 0] > 0.5], 99.8)
    print("light peak", top)
    A, B = A / top, B / top
    save(A, kind + "_a.jpg")
    save(B, kind + "_b.jpg")
    save(C, kind + "_c.jpg")
