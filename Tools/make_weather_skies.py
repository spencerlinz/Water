#!/usr/bin/env python3
"""Paints the skies of the weather the host can pick (Game/Weather.swift): Assets/textures/sky_overcast.jpg, sky_rain.jpg,
sky_storm.jpg and sky_city_night.jpg.

Equirectangular images, 4096 x 2048, laid out as the shaders read them (`equirect` in Shaders.msl):
u = atan2(d.x, -d.z) / 2pi + 0.5, v = acos(d.y) / pi. Written by hand, nothing taken from anywhere.

An overcast sky is lit from above through the cloud, so it is brightest overhead and about a third as bright at the
horizon (the CIE overcast sky, L = Lz (1 + 2 sin(elevation)) / 3). The cloud is a deck at a height: its texture is laid
on a plane over the ground and seen in perspective, so it crowds and flattens toward the horizon as real cloud does, and
each pixel takes it blurred as much as the patch of deck it covers, so the far cloud doesn't sparkle. Thick cloud is
darker from below and thin cloud lighter. The rain's and the storm's skies have a second, lower layer of ragged scud under
the deck, and the storm's is near black-slate with lighter breaks low down where the edge of it is.

The city's night is the night sky over a city: almost no stars, the haze overhead lit orange-grey from below by the
streets, brightest at the horizon, with a low moon where the weather's moon is (`Weather.night`).

    python3 Tools/make_weather_skies.py [name ...]
"""
import math
import os
import sys

import numpy as np
from PIL import Image

W, H = 4096, 2048
HERE = os.path.dirname(__file__)
OUT = os.path.join(HERE, "..", "Assets", "textures")


def directions():
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    phi = (u - 0.5) * 2 * math.pi
    theta = v * math.pi
    st, ct = np.sin(theta)[:, None], np.cos(theta)[:, None]
    x = st * np.sin(phi)[None, :]
    y = np.broadcast_to(ct, (H, W)).copy()
    z = -st * np.cos(phi)[None, :]
    return x, y, z


def to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def spectrum_noise(rng, n, beta, stretch=1.0):
    """A tiling noise, n x n, its power falling off as 1 / f^beta: the higher beta, the softer. `stretch` draws it out
    along x (wind-drawn cloud). Returns its spectrum, so it can be blurred as much as wanted before it is made."""
    fx = np.fft.fftfreq(n)[None, :] / stretch
    fy = np.fft.fftfreq(n)[:, None]
    f = np.sqrt(fx * fx + fy * fy)
    f[0, 0] = 1
    amp = f ** (-beta / 2)
    amp[0, 0] = 0
    phase = rng.random((n, n)) * 2 * math.pi
    return amp * np.exp(1j * phase), np.sqrt(np.fft.fftfreq(n)[None, :] ** 2 + fy * fy)


def levels(spec, f, count):
    """The noise sharp, then blurred twice as much at each level: a pyramid to take the far deck from."""
    out = []
    for k in range(count):
        sigma = 0.5 / (2 ** k)  # cycles per texel kept
        lp = spec * np.exp(-(f / max(sigma, 1e-6)) ** 2 * 1.5) if k else spec
        img = np.real(np.fft.ifft2(lp))
        out.append(img)
    s = out[0].std()
    m = out[0].mean()
    return [(o - m) / s for o in out]


def sample(img, u, v):
    """Bilinear, wrapping. u, v in texels."""
    n = img.shape[0]
    x0 = np.floor(u).astype(np.int64)
    y0 = np.floor(v).astype(np.int64)
    fx, fy = u - x0, v - y0
    x0 %= n
    y0 %= n
    x1, y1 = (x0 + 1) % n, (y0 + 1) % n
    a = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    b = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return a * (1 - fy) + b * fy


def deck(rng, x, y, z, height, tile, beta, stretch=1.0, n=1024, wind=0.0):
    """A layer of cloud `height` metres up, its texture `tile` metres across, as seen from the ground: -1..1-ish noise,
    blurred toward the horizon. Below the horizon it carries on as at the horizon."""
    spec, f = spectrum_noise(rng, n, beta, stretch)
    pyr = levels(spec, f, 7)
    up = np.maximum(y, 0.012)
    px = x / up * height
    pz = z / up * height
    ca, sa = math.cos(wind), math.sin(wind)
    px, pz = px * ca - pz * sa, px * sa + pz * ca
    u = px / tile * n
    v = pz / tile * n
    # How much deck one pixel of the image covers, in texels: an image pixel is pi / H radians.
    foot = (math.pi / H) * height / (up * up) / tile * n
    lev = np.clip(np.log2(np.maximum(foot, 1e-6)) + 0.5, 0, len(pyr) - 1)
    out = np.zeros_like(u)
    lo = np.floor(lev).astype(int)
    t = lev - lo
    for k in range(len(pyr)):
        mk = (lo == k)
        mk1 = (lo + 1 == k)
        if not mk.any() and not mk1.any():
            continue
        s = sample(pyr[k], u, v)
        out += np.where(mk, s * (1 - t), 0) + np.where(mk1, s * t, 0)
    # Far enough out it is all one grey: what is left of the texture fades with the angle.
    fade = np.clip(up / 0.06, 0, 1) ** 0.7
    return out * fade


def overcast_light(y, zenith):
    e = np.clip(y, 0, 1)
    return zenith * (1 + 2 * e) / 3


def write(name, sky, rng):
    img = (to_srgb(sky) * 255 + rng.random(sky.shape) * 0.9).astype(np.uint8)
    path = os.path.join(OUT, name)
    Image.fromarray(img).save(path, quality=94)
    print("wrote", os.path.normpath(path))


def finish_below(sky, y, color):
    below = np.clip(-y * 6, 0, 1)[..., None]
    return sky * (1 - below) + np.array(color) * below


def overcast(x, y, z):
    """A dull, even grey day: stratocumulus pressed together into one deck, lighter where it thins."""
    rng = np.random.default_rng(2101)
    c = deck(rng, x, y, z, 1400, 9000, 3.0, stretch=1.6, wind=0.5)
    c2 = deck(rng, x, y, z, 1400, 2600, 2.6, wind=0.5)
    dens = c * 0.75 + c2 * 0.35
    base = overcast_light(y, 0.62)[..., None]
    # Thick cloud is darker and a little bluer from below; thin a little warmer.
    thin = np.clip(-dens, 0, 3)[..., None]
    thick = np.clip(dens, 0, 3)[..., None]
    col = np.array([0.93, 0.95, 1.0]) * (1 + 0.20 * thin) * (1 - 0.17 * thick) + np.array([0.04, 0.03, 0.0]) * thin
    sky = base * col
    # Toward the horizon it goes into the haze, a pale grey.
    haze = np.clip(1 - y / 0.22, 0, 1)[..., None] ** 2
    sky = sky * (1 - haze * 0.7) + np.array([0.30, 0.315, 0.33]) * haze * 0.7
    return finish_below(sky, y, [0.17, 0.175, 0.18])


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def rain(x, y, z):
    """Nimbostratus: low, thick, dark and nearly featureless, with soft ragged scud drifting under it and the distance
    gone to rain."""
    rng = np.random.default_rng(2202)
    c = deck(rng, x, y, z, 900, 7000, 3.3, stretch=1.3, wind=1.1)
    scud = deck(rng, x, y, z, 380, 1800, 3.0, stretch=2.4, wind=1.1)
    b = 1 - 0.08 * np.clip(c, -2.5, 2.5)
    # Scud: darker, softer-edged rags where the low layer's noise is high.
    b *= 1 - 0.22 * smooth(0.2, 1.8, scud)
    sky = overcast_light(y, 0.36)[..., None] * b[..., None] * np.array([0.90, 0.93, 0.97])
    # Rain falling out of it in the distance: the horizon lost in grey a third of the way up.
    haze = np.clip(1 - y / 0.30, 0, 1)[..., None] ** 1.6
    sky = sky * (1 - haze * 0.8) + np.array([0.135, 0.145, 0.155]) * haze * 0.8
    return finish_below(sky, y, [0.08, 0.085, 0.09])


def storm(x, y, z):
    """A thunderstorm: slate-dark cloud in heavy soft rolls, darker still where it is thickest, ragged scud under it,
    and a paler break low on one side where the edge of the storm lets some daylight in."""
    rng = np.random.default_rng(2303)
    c = deck(rng, x, y, z, 1100, 7000, 3.2, stretch=2.8, wind=-0.35)
    c2 = deck(rng, x, y, z, 1100, 2200, 3.0, stretch=1.6, wind=-0.35)
    scud = deck(rng, x, y, z, 320, 1400, 3.0, stretch=2.6, wind=-0.6)
    b = 1 - 0.2 * np.clip(c, -2.5, 2.5) - 0.07 * np.clip(c2, -2.5, 2.5)
    b *= 1 - 0.3 * smooth(0.1, 1.9, scud)
    b = np.clip(b, 0.3, 1.8)
    sky = overcast_light(y, 0.20)[..., None] * b[..., None] * np.array([0.84, 0.89, 0.94])
    # The break at the storm's edge: low in one quarter, a cold pale light under the deck.
    az = np.arctan2(x, -z)
    edge = np.exp(-((az - 2.2 + math.pi) % (2 * math.pi) - math.pi) ** 2 / 0.6) * np.exp(-np.clip(y, 0, 1) / 0.06)
    sky += edge[..., None] * np.array([0.12, 0.13, 0.13]) * (1 - 0.4 * smooth(0.1, 1.9, scud))[..., None]
    haze = np.clip(1 - y / 0.25, 0, 1)[..., None] ** 1.7
    sky = sky * (1 - haze * 0.75) + np.array([0.07, 0.078, 0.084]) * haze * 0.75
    return finish_below(sky, y, [0.04, 0.043, 0.047])


CITY_MOON = np.array([0.62, 0.36, 0.70])
CITY_MOON /= np.linalg.norm(CITY_MOON)


def city_night(x, y, z):
    """Night over a city: the haze lit from below by the streets, a sodium-orange glow at the horizon fading to a dark
    brown-blue overhead, a thin high cloud catching the glow, very few stars, and a low moon."""
    rng = np.random.default_rng(2404)
    up = np.clip(y, -1, 1)
    e = np.clip(up, 0, 1)
    zenith = np.array([0.0045, 0.0062, 0.0125])
    glow = np.array([0.095, 0.060, 0.034])
    t = np.exp(-e / 0.11)[..., None]
    sky = zenith * (1 - t) + glow * t + np.array([0.012, 0.010, 0.010]) * np.exp(-e / 0.4)[..., None]
    # Thin high cloud: lit orange from the city, darker gaps showing the sky.
    c = deck(rng, x, y, z, 3000, 14000, 2.9, stretch=1.8, wind=0.9)
    thin = np.clip((c + 0.3) / 1.6, 0, 1)[..., None]
    sky += thin * np.array([0.020, 0.014, 0.010]) * (0.4 + 0.6 * np.exp(-e / 0.35))[..., None]
    # Moonlight in the air round the moon.
    cosm = x * CITY_MOON[0] + y * CITY_MOON[1] + z * CITY_MOON[2]
    ang = np.arccos(np.clip(cosm, -1, 1))
    sky += (0.04 * np.exp(-ang / 0.07) + 0.012 * np.exp(-ang / 0.4))[..., None] * np.array([0.62, 0.72, 1.0]) * (1 - 0.6 * thin)
    # A few hundred of the brightest stars only, where the cloud is thin.
    n = 2600
    sd = rng.normal(size=(n, 3))
    sd /= np.linalg.norm(sd, axis=1)[:, None]
    sd = sd[sd[:, 1] > 0.18]
    mag = rng.power(0.12, size=len(sd))
    for d, m in zip(sd, mag):
        if m < 0.55:
            continue
        u = math.atan2(d[0], -d[2]) / (2 * math.pi) + 0.5
        v = math.acos(max(-1, min(1, d[1]))) / math.pi
        cx, cy = u * W, v * H
        if thin[int(cy) % H, int(cx) % W, 0] > 0.5:
            continue
        b = 0.05 + 0.5 * (m - 0.55) ** 1.5
        stretch = 1 / max(math.sqrt(max(1 - d[1] ** 2, 0)), 0.05)
        for py in range(int(cy - 2), int(cy + 3)):
            for px in range(int(cx - 2 * stretch), int(cx + 2 * stretch) + 1):
                dx = (px + 0.5 - cx) / stretch
                dy = py + 0.5 - cy
                w = math.exp(-(dx * dx + dy * dy) / (2 * 0.5 * 0.5))
                if w > 0.01:
                    sky[py % H, px % W] += np.array([1, 0.97, 0.92]) * b * w
    # The moon, a little dimmed by the haze.
    MR = math.radians(1.4)
    rr = ang / MR
    limb = np.clip(1 - rr * rr, 0, 1) ** 0.25
    edge = np.clip((MR * 1.06 - ang) / (MR * 0.06), 0, 1)
    moon = (0.5 + 0.3 * limb) * edge
    sky = sky * (1 - edge[..., None]) + moon[..., None] * np.array([0.95, 0.93, 0.88])
    return finish_below(sky, y, [0.02, 0.016, 0.014])


def from_srgb(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def azimuth_u(d):
    return math.atan2(d[0], -d[2]) / (2 * math.pi) + 0.5


def turned(name, sun_from, sun_to):
    """A sky image in linear colour, turned about the vertical so that its sun, at `sun_from`, is at `sun_to`'s
    bearing (the same height)."""
    src = np.asarray(Image.open(os.path.join(OUT, name)).convert("RGB").resize((W, H), Image.BICUBIC)) / 255.0
    shift = int(round((azimuth_u(sun_to) - azimuth_u(sun_from)) * W))
    return from_srgb(np.roll(src, shift, axis=1))


def unit(v):
    v = np.array(v, dtype=float)
    return v / np.linalg.norm(v)


# Where the sun is in each: the image's own, and where the weather puts it (`Weather.swift`).
GOLDEN_FROM = unit([0.541, 0.250, -0.803])
GOLDEN_SUN = unit([-0.86, 0.25, -0.44])     # low in the west-north-west, an evening in summer
MIDDAY_FROM = unit([0.673, 0.504, -0.545])     # where sky.jpg has its sun (the default map sun)
MORNING_SUN = unit([0.79, 0.475, -0.39])     # thirty degrees up in the east-north-east


def golden(x, y, z):
    """Golden hour: Poly Haven's Qwantani Dusk 2 (CC0, the Foundry's sky) turned so its sun is in the west, and graded:
    gold round the sun, a clear pale blue away from it and overhead, amber along the horizon under the sun; and the sun
    itself, low."""
    sky = turned("sky_foundry.jpg", GOLDEN_FROM, GOLDEN_SUN)
    lum = (sky * np.array([0.3, 0.6, 0.1])).sum(-1, keepdims=True)
    cs = x * GOLDEN_SUN[0] + y * GOLDEN_SUN[1] + z * GOLDEN_SUN[2]
    ang = np.arccos(np.clip(cs, -1, 1))
    near = np.exp(-ang / 0.8)[..., None]
    low = np.exp(-np.clip(y, 0, 1) / 0.16)[..., None]
    # Away from the sun the lilac goes to a pale blue.
    blue = lum * np.array([0.78, 0.92, 1.22])
    sky = sky * near + (sky * 0.35 + blue * 0.65) * (1 - near)
    warm = np.array([1.75, 1.05, 0.42])
    sky = sky * (1 + (warm - 1) * np.clip(near * 1.3, 0, 1) * (0.6 + 0.4 * low))
    # The whole horizon a little warm, as the low sun's light comes through the haze all round.
    sky *= 1 + (np.array([1.22, 1.04, 0.86]) - 1) * low
    sky += (0.6 * np.exp(-ang / 0.05) + 0.3 * np.exp(-ang / 0.3))[..., None] * np.array([1.0, 0.66, 0.28])
    R = math.radians(0.55)
    disc = np.clip((R * 1.2 - ang) / (R * 0.2), 0, 1)[..., None]
    return sky * (1 - disc) + np.array([1.0, 0.86, 0.6]) * disc


def morning(x, y, z):
    """Morning: Poly Haven's Kloofendal 48d Partly Cloudy (CC0, the midday sky) turned so its sun is in the east, and
    graded to an early light: warm round the sun and low along the horizon, a softer, paler blue overhead, the clouds'
    undersides a little rosy."""
    sky = turned("sky.jpg", MIDDAY_FROM, MORNING_SUN)
    cs = x * MORNING_SUN[0] + y * MORNING_SUN[1] + z * MORNING_SUN[2]
    ang = np.arccos(np.clip(cs, -1, 1))
    near = np.exp(-ang / 0.6)[..., None]
    low = np.exp(-np.clip(y, 0, 1) / 0.2)[..., None]
    lum = (sky * np.array([0.3, 0.6, 0.1])).sum(-1, keepdims=True)
    # A paler, slightly hazier blue: the air is still damp from the night.
    sky = sky * 0.8 + lum * np.array([0.92, 0.97, 1.08]) * 0.2
    sky *= 1 + (np.array([1.3, 1.08, 0.8]) - 1) * np.clip(near * 1.2, 0, 1)
    sky *= 1 + (np.array([1.12, 1.03, 0.92]) - 1) * low
    sky += (0.25 * np.exp(-ang / 0.25))[..., None] * np.array([1.0, 0.8, 0.55])
    return sky


SKIES = {
    "sky_golden.jpg": golden,
    "sky_morning.jpg": morning,
    "sky_overcast.jpg": overcast,
    "sky_rain.jpg": rain,
    "sky_storm.jpg": storm,
    "sky_city_night.jpg": city_night,
}


def main():
    want = sys.argv[1:] or list(SKIES)
    x, y, z = directions()
    for name, make in SKIES.items():
        if any(w in name for w in want):
            sky = make(x, y, z)
            write(name, sky, np.random.default_rng(7))


if __name__ == "__main__":
    main()
