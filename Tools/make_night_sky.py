#!/usr/bin/env python3
"""Paints the night sky for Timberfall at night (zombie mode): Assets/textures/sky_night.jpg.

An equirectangular image, 4096 x 2048, laid out as the shaders read it (`equirect` in Shaders.msl):
u = atan2(d.x, -d.z) / 2pi + 0.5, v = acos(d.y) / pi. A deep blue dark, lighter toward the horizon and round the
moon, a faint band of the galaxy, a few thousand stars and the moon itself where the map's `sunDirection` points
(GameMap.buildTimberfallNight), so the moonlight comes from it. Written by hand, nothing taken from anywhere.

    python3 Tools/make_night_sky.py
"""
import math
import os

import numpy as np
from PIL import Image

W, H = 4096, 2048
MOON = np.array([-0.42, 0.5, -0.76])
MOON /= np.linalg.norm(MOON)
MOON_RADIUS = math.radians(1.5)
OUT = os.path.join(os.path.dirname(__file__), "..", "Assets", "textures", "sky_night.jpg")


def directions():
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    phi = (u - 0.5) * 2 * math.pi
    theta = v * math.pi
    st, ct = np.sin(theta)[:, None], np.cos(theta)[:, None]
    x = st * np.sin(phi)[None, :]
    y = np.broadcast_to(ct, (H, W))
    z = -st * np.cos(phi)[None, :]
    return x, y, z


def to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def main():
    rng = np.random.default_rng(1307)
    x, y, z = directions()
    up = np.clip(y, -1, 1)
    # The dark: deep blue overhead, a little lighter and greyer toward the horizon.
    zenith = np.array([0.0035, 0.0055, 0.0135])
    horizon = np.array([0.018, 0.024, 0.036])
    t = np.power(np.clip(1 - up, 0, 1), 3.0)[..., None]
    sky = zenith * (1 - t) + horizon * t
    # Moonlight in the air: a broad glow round the moon, stronger low down.
    cosm = x * MOON[0] + y * MOON[1] + z * MOON[2]
    ang = np.arccos(np.clip(cosm, -1, 1))
    glow = 0.05 * np.exp(-ang / 0.09) + 0.016 * np.exp(-ang / 0.45) + 0.004 * np.exp(-ang / 1.2)
    sky += glow[..., None] * np.array([0.62, 0.72, 1.0])
    # A faint band of the galaxy across the sky, mottled.
    pole = np.array([0.55, 0.35, 0.76])
    pole /= np.linalg.norm(pole)
    band = np.abs(x * pole[0] + y * pole[1] + z * pole[2])
    noise = np.zeros((H // 16, W // 16))
    for scale, amp in [(1, 1.0), (2, 0.5), (4, 0.25), (8, 0.12)]:
        small = rng.random((H // 16 // scale + 2, W // 16 // scale + 2))
        big = np.array(Image.fromarray((small * 255).astype(np.uint8)).resize((W // 16, H // 16), Image.BICUBIC)) / 255.0
        noise += big * amp
    noise = np.array(Image.fromarray((noise / noise.max() * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)) / 255.0
    milky = np.exp(-(band / 0.16) ** 2) * (0.35 + 0.65 * noise) * 0.012
    sky += milky[..., None] * np.array([0.8, 0.85, 1.0]) * np.clip(up * 3, 0, 1)[..., None]

    # Stars: a few thousand, more of them faint, a little warmer or bluer, fewer near the horizon's haze. Each a small
    # soft dot, its size in pixels kept the same on the sky by widening it toward the poles of the image.
    stars = np.zeros((H, W, 3))
    n = 9000
    sd = rng.normal(size=(n, 3))
    sd /= np.linalg.norm(sd, axis=1)[:, None]
    sd = sd[sd[:, 1] > -0.05]
    mag = rng.power(0.18, size=len(sd))  # mostly faint
    for d, m in zip(sd, mag):
        if np.dot(d, MOON) > math.cos(math.radians(9)) and m < 0.8:
            continue  # washed out near the moon
        haze = min(1.0, (d[1] + 0.05) * 4)
        b = (0.03 + 0.9 * m ** 2.6) * haze
        if b < 0.02:
            continue
        tint = np.array([1.0, 0.92, 0.8]) if rng.random() < 0.25 else np.array([0.82, 0.9, 1.0]) if rng.random() < 0.3 else np.array([1, 1, 1])
        u = math.atan2(d[0], -d[2]) / (2 * math.pi) + 0.5
        v = math.acos(max(-1, min(1, d[1]))) / math.pi
        cx, cy = u * W, v * H
        stretch = 1 / max(math.sqrt(max(1 - d[1] ** 2, 0)), 0.05)
        r = 0.42 + 0.45 * m
        for py in range(int(cy - 2), int(cy + 3)):
            if py < 0 or py >= H:
                continue
            for px in range(int(cx - 2 * stretch), int(cx + 2 * stretch) + 1):
                dx = (px + 0.5 - cx) / stretch
                dy = py + 0.5 - cy
                w = math.exp(-(dx * dx + dy * dy) / (2 * r * r))
                if w > 0.01:
                    stars[py, px % W] += tint * b * w
    sky += stars

    # The moon: a bright disc, its limb a little darker, with soft grey seas on its face.
    face = ang < MOON_RADIUS * 1.15
    rr = ang / MOON_RADIUS
    limb = np.clip(1 - rr * rr, 0, 1) ** 0.25
    seas = np.ones((H, W))
    ys, xs = np.nonzero(face)
    if len(ys):
        y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        h, w = y1 - y0, x1 - x0
        blot = np.zeros((h, w))
        for _ in range(9):
            by, bx = rng.uniform(0.2, 0.8) * h, rng.uniform(0.2, 0.8) * w
            br = rng.uniform(0.12, 0.3) * min(h, w)
            yy, xx = np.mgrid[0:h, 0:w]
            blot += np.exp(-((yy - by) ** 2 + (xx - bx) ** 2) / (2 * br * br)) * rng.uniform(0.15, 0.35)
        seas[y0:y1, x0:x1] = 1 - np.clip(blot, 0, 0.45)
    edge = np.clip((MOON_RADIUS * 1.06 - ang) / (MOON_RADIUS * 0.06), 0, 1)
    moon = (0.62 + 0.38 * limb) * seas * edge
    sky = sky * (1 - edge[..., None]) + (moon[..., None] * np.array([0.93, 0.95, 1.0]))

    # Below the horizon the shaders fade to the fog: a dark, still.
    below = np.clip(-up * 8, 0, 1)[..., None]
    sky = sky * (1 - below) + np.array([0.006, 0.007, 0.01]) * below

    img = (to_srgb(sky) * 255 + rng.random(sky.shape) * 0.9).astype(np.uint8)
    Image.fromarray(img).save(OUT, quality=93)
    print("wrote", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
