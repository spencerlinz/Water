#!/usr/bin/env python3
"""Makes the two pictures every mech's surface is worked over with (`Shaders/Gfx/Mech.msl`):

    Assets/textures/mech_grunge.png   four tiling masks, one to a channel: R where paint chips first (evenly spread, so a
                                      threshold is a share of the surface), G scratches and scuffs, B runs and drips down
                                      from the top, A the fine lumps of cast steel and sprayed paint
    Assets/textures/mech_decals.png   what is stencilled on them, white on black: 40 labels (4 across, 10 down, 256 x 64
                                      each), a strip of 16 figures (64 x 64: 0 to 9, a point, a per cent, N E S W), 4 words for the cabs' displays, 4 signs
                                      (256 x 256). That is its red; its green holds the big markings (MARKS) as distances

Usage: python3 -I Tools/gfx/make_mech_textures.py <project root>. Needs numpy and Pillow. Original work, CC0.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
OUT = os.path.join(ROOT, "Assets", "textures")
N = 1024
rng = np.random.default_rng(207)


def band(lo, hi, slope=0.0, stretch=(1.0, 1.0), seed=0):
    """Tiling noise with waves of `lo` to `hi` cycles across the picture, mean 0, spread 1."""
    r = np.random.default_rng(seed)
    f = np.fft.fft2(r.standard_normal((N, N)))
    ky, kx = np.meshgrid(np.fft.fftfreq(N) * N, np.fft.fftfreq(N) * N, indexing="ij")
    k = np.hypot(kx * stretch[0], ky * stretch[1])
    w = np.where((k >= lo) & (k <= hi), np.maximum(k, 1e-6) ** -slope, 0.0)
    w *= np.exp(-(np.maximum(k / hi - 0.7, 0) * 3) ** 2)
    v = np.real(np.fft.ifft2(f * w))
    return (v - v.mean()) / v.std()


def even(v):
    """Spread evenly over 0 to 1, keeping the order."""
    o = np.empty(v.size)
    o[np.argsort(v, axis=None)] = np.linspace(0, 1, v.size)
    return o.reshape(v.shape)


def lines(count, length, width, angle, seed, parallel=1, gap=6.0, wobble=0.0):
    """Scratches drawn four times too big, wrapping round the edges."""
    r = np.random.default_rng(seed)
    S = 2
    img = Image.new("L", (N * S, N * S), 0)
    d = ImageDraw.Draw(img)
    for _ in range(count):
        x, y = r.uniform(0, N, 2)
        a = angle(r)
        L = r.uniform(*length)
        shade = int(r.uniform(70, 255))
        for k in range(1 if parallel == 1 else r.integers(2, parallel + 1)):
            ox, oy = -math.sin(a) * gap * k * r.uniform(0.5, 1.4), math.cos(a) * gap * k * r.uniform(0.5, 1.4)
            s0 = r.uniform(0, 0.2) * L
            pts = []
            bend = r.uniform(-1, 1) * wobble
            for t in np.linspace(0, 1, 7):
                q = s0 + (L - s0) * t
                pts.append((x + ox + math.cos(a + bend * t) * q, y + oy + math.sin(a + bend * t) * q))
            w = max(1, int(round(r.uniform(*width) * S)))
            for dx in (-N, 0, N):
                for dy in (-N, 0, N):
                    q = [((px + dx) * S, (py + dy) * S) for px, py in pts]
                    if max(p[0] for p in q) < 0 or min(p[0] for p in q) > N * S or max(p[1] for p in q) < 0 or min(p[1] for p in q) > N * S:
                        continue
                    d.line(q, fill=shade, width=w)
    return np.asarray(img.resize((N, N), Image.LANCZOS), dtype=np.float64) / 255


def chips():
    # Sharp islands in clusters: ridged noise, broken up, where a slower noise says paint is going.
    a, b = band(6, 34, 0.9, seed=1), band(50, 220, 0.6, seed=2)
    sharp = np.maximum(a, band(12, 60, 1.0, seed=3)) + 0.16 * b
    cluster = band(2, 6, 0.4, seed=4)
    return even(sharp + 0.7 * cluster)


def scratches():
    any_way = lines(230, (20, 170), (0.5, 1.3), lambda r: r.uniform(0, 2 * math.pi), 11, wobble=0.25)
    scuffs = lines(46, (40, 220), (0.5, 1.0), lambda r: r.normal(0, 0.35), 12, parallel=9, gap=4.0, wobble=0.1)
    long = lines(16, (260, 620), (0.6, 1.6), lambda r: r.uniform(0, 2 * math.pi), 13, wobble=0.12)
    v = np.maximum.reduce([any_way * 0.8, scuffs * 0.65, long])
    return np.clip(v * (0.75 + 0.35 * band(20, 120, seed=14)), 0, 1)


def runs():
    r = np.random.default_rng(21)
    out = np.zeros((N, N))
    yy = np.arange(N)
    for _ in range(420):
        x, y0 = r.uniform(0, N), r.uniform(0, N)
        L = r.uniform(90, 620) * r.uniform(0.4, 1)
        w = r.uniform(0.9, 5.0)
        strength = r.uniform(0.25, 1.0)
        down = np.mod(yy - y0, N)
        on = down < L
        t = down / L
        path = x + np.cumsum(r.normal(0, 0.12, N))
        width = w * (1 - 0.55 * t)
        fade = strength * np.where(on, np.clip(1 - t, 0, 1) ** 0.8, 0) * np.clip(down / 6, 0, 1)
        for k in range(-14, 15):
            c = np.mod(np.round(path).astype(int) + k, N)
            off = np.round(path) + k - path
            v = fade * np.exp(-(off / np.maximum(width, 0.6)) ** 2)
            out[yy, c] = np.maximum(out[yy, c], v)
    film = even(band(1, 200, 0.7, stretch=(0.35, 7.0), seed=22))
    return np.clip(out * (0.75 + 0.5 * film) + 0.22 * np.clip(film - 0.62, 0, 1) / 0.38, 0, 1)


def grain():
    v = 0.6 * band(60, 180, seed=31) + 0.55 * band(180, 420, seed=32) + 0.35 * band(8, 30, seed=33)
    pits = np.clip(band(90, 300, seed=34) - 2.3, 0, 1.2)
    return np.clip(0.5 + 0.14 * v - 0.4 * pits, 0, 1)


# ------------------------------------------------------------------------------------------------- lettering
# Cut like a sign-painter's stencil: straight strokes with their corners taken off, on a grid 4 across and 6 up.

C = 0.9   # how much of a corner is cut off
G = {
    "A": [[(0, 0), (0, 6 - C * 1.2), (C * 1.2, 6), (4 - C * 1.2, 6), (4, 6 - C * 1.2), (4, 0)], [(0, 2.5), (4, 2.5)]],
    "B": [[(0, 0), (0, 6), (4 - C, 6), (4, 6 - C), (4, 3.1 + C * 0.6), (4 - C * 0.6, 3.1), (4, 3.1 - C * 0.6), (4, C), (4 - C, 0), (0, 0)], [(0, 3.1), (3.4, 3.1)]],
    "C": [[(4, 4.6), (4, 6 - C), (4 - C, 6), (C, 6), (0, 6 - C), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 1.4)]],
    "D": [[(0, 0), (0, 6), (4 - C * 1.2, 6), (4, 6 - C * 1.2), (4, C * 1.2), (4 - C * 1.2, 0), (0, 0)]],
    "E": [[(4, 6), (0, 6), (0, 0), (4, 0)], [(0, 3.1), (3.1, 3.1)]],
    "F": [[(4, 6), (0, 6), (0, 0)], [(0, 3.1), (3.1, 3.1)]],
    "G": [[(4, 4.6), (4, 6 - C), (4 - C, 6), (C, 6), (0, 6 - C), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 2.8), (2.3, 2.8)]],
    "H": [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3.1), (4, 3.1)]],
    "I": [[(2, 0), (2, 6)]],
    "J": [[(0, 1.5), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 6)]],
    "K": [[(0, 0), (0, 6)], [(4, 6), (0.4, 2.7)], [(1.5, 3.6), (4, 0)]],
    "L": [[(0, 6), (0, 0), (4, 0)]],
    "M": [[(0, 0), (0, 6), (2, 3), (4, 6), (4, 0)]],
    "N": [[(0, 0), (0, 6), (4, 0), (4, 6)]],
    "O": [[(C, 0), (0, C), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, C), (4 - C, 0), (C, 0)]],
    "P": [[(0, 0), (0, 6), (4 - C, 6), (4, 6 - C), (4, 2.6 + C), (4 - C, 2.6), (0, 2.6)]],
    "Q": [[(C, 0), (0, C), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, C), (4 - C, 0), (C, 0)], [(2.4, 1.6), (4.2, -0.4)]],
    "R": [[(0, 0), (0, 6), (4 - C, 6), (4, 6 - C), (4, 2.6 + C), (4 - C, 2.6), (0, 2.6)], [(2.2, 2.6), (4, 0)]],
    "S": [[(4, 4.8), (4, 6 - C), (4 - C, 6), (C, 6), (0, 6 - C), (0, 3.1 + C * 0.7), (C * 0.7, 3.1), (4 - C * 0.7, 3.1), (4, 3.1 - C * 0.7), (4, C), (4 - C, 0), (C, 0), (0, C), (0, 1.2)]],
    "T": [[(0, 6), (4, 6)], [(2, 6), (2, 0)]],
    "U": [[(0, 6), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 6)]],
    "V": [[(0, 6), (2, 0), (4, 6)]],
    "W": [[(0, 6), (0.8, 0), (2, 3.4), (3.2, 0), (4, 6)]],
    "X": [[(0, 0), (4, 6)], [(0, 6), (4, 0)]],
    "Y": [[(0, 6), (2, 3), (4, 6)], [(2, 3), (2, 0)]],
    "Z": [[(0, 6), (4, 6), (0, 0), (4, 0)]],
    "0": [[(C, 0), (0, C), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, C), (4 - C, 0), (C, 0)]],
    "1": [[(0.8, 4.8), (2.2, 6), (2.2, 0)], [(0.9, 0), (3.5, 0)]],
    "2": [[(0, 4.8), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, 3.9), (0, 0.6), (0, 0), (4, 0)]],
    "3": [[(0, 5), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, 3.1 + C * 0.6), (4 - C * 0.6, 3.1), (1.4, 3.1)], [(4 - C * 0.6, 3.1), (4, 3.1 - C * 0.6), (4, C), (4 - C, 0), (C, 0), (0, C), (0, 1)]],
    "4": [[(3, 0), (3, 6), (0, 1.7), (4.2, 1.7)]],
    "5": [[(4, 6), (0, 6), (0, 3.4), (4 - C, 3.4), (4, 3.4 - C), (4, C), (4 - C, 0), (C, 0), (0, C), (0, 1)]],
    "6": [[(4, 5), (4, 6 - C), (4 - C, 6), (C, 6), (0, 6 - C), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 3.4 - C), (4 - C, 3.4), (0, 3.4)]],
    "7": [[(0, 6), (4, 6), (1.4, 0)]],
    "8": [[(C, 3.1), (0, 3.1 + C), (0, 6 - C), (C, 6), (4 - C, 6), (4, 6 - C), (4, 3.1 + C), (4 - C, 3.1), (C, 3.1), (0, 3.1 - C), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 3.1 - C), (4 - C, 3.1)]],
    "9": [[(0, 1), (0, C), (C, 0), (4 - C, 0), (4, C), (4, 6 - C), (4 - C, 6), (C, 6), (0, 6 - C), (0, 2.6 + C), (C, 2.6), (4, 2.6)]],
    "-": [[(0.6, 3), (3.4, 3)]], ".": [[(1.7, 0), (2.3, 0)]], "/": [[(0.2, -0.3), (3.8, 6.3)]], " ": [],
    "%": [[(0.2, 0), (3.8, 6)], [(0.4, 5.2), (0.5, 5.2)], [(3.5, 0.8), (3.6, 0.8)]], ":": [[(1.8, 1.4), (2.2, 1.4)], [(1.8, 4.6), (2.2, 4.6)]],
    "+": [[(0.4, 3), (3.6, 3)], [(2, 1.4), (2, 4.6)]], ">": [[(0.6, 5.4), (3.4, 3), (0.6, 0.6)]],
}


def lettering(d, text, x0, y0, w, h, weight=0.17, cap=0.62, bridges=False, S=1):
    """`text` centred in the box, its capitals `cap` of its height (less if it is too long)."""
    ch = h * cap
    unit = ch / 6
    pitch = 4 * unit * 0.86 + ch * (weight + 0.16)
    total = pitch * len(text) - ch * 0.16
    if total > w * 0.94:
        f = w * 0.94 / total
        ch, unit, pitch, total = ch * f, unit * f, pitch * f, total * f
    x = x0 + (w - total) / 2 + ch * weight / 2
    base = y0 + (h + ch) / 2
    lw = max(1, int(round(ch * weight)))
    for c in text:
        for stroke in G[c]:
            pts = [(x + px * unit * 0.86, base - py * unit) for px, py in stroke]
            d.line(pts, fill=255, width=lw, joint="curve")
            for px, py in (pts[0], pts[-1]):
                r = lw / 2
                d.rectangle([px - r, py - r, px + r - 1, py + r - 1], fill=255)
        if bridges and c in "ABDOPQR0689":
            # The stencil's bridges, which hold the middles of the letters in.
            mid = x + 2 * unit * 0.86
            d.rectangle([mid - lw * 0.28, base - 6 * unit - lw, mid + lw * 0.28, base + lw], fill=0)
        x += pitch


LABELS = ["NO STEP", "LIFT HERE", "HOT SURFACE", "CAUTION", "GROUND HERE", "JACK POINT", "HYD FLUID", "DO NOT PAINT",
          "COOLANT", "TOW 40 T", "EXHAUST", "ACCESS 14-C", "PNL 207", "FILL 90 L", "28V DC", "MAINT ONLY",
          "RESCUE >", "KEEP CLEAR", "PRESS TEST", "SN 0417-22", "LOCK", "VENT", "OIL LVL", "STA 118",
          "TORQUE 900", "BATT ISOL", "NO HOOK", "HAND HOLD", "FUSE", "DRAIN", "ARMED", "SAFE",
          "TRIM", "MASTER", "GEAR", "PUMP 2", "BLEED AIR", "CABIN", "RELIEF", "TEST"]
FIGURES = "0123456789.%NESW"
WORDS = ["ARMOR", "SYSTEMS", "SPEED", "HEADING"]


def decals():
    S = 4
    img = Image.new("L", (N * S, N * S), 0)
    d = ImageDraw.Draw(img)
    for i, t in enumerate(LABELS):
        lettering(d, t, (i % 4) * 256 * S, (i // 4) * 64 * S, 256 * S, 64 * S, bridges=True)
    for i, t in enumerate(FIGURES):
        lettering(d, t, i * 64 * S, 640 * S, 64 * S, 64 * S, weight=0.14, cap=0.7)
    for i, t in enumerate(WORDS):
        lettering(d, t, i * 256 * S, 704 * S, 256 * S, 64 * S, weight=0.14)
    # The signs: a warning triangle with a bolt in it, a lifting eye's arrow, a boot struck out, a roundel.
    y = 768 * S
    q = 256 * S

    def tri(cx, cy, r, w, f):
        p = [(cx + r * math.sin(a), cy - r * math.cos(a)) for a in (0, 2 * math.pi / 3, 4 * math.pi / 3)]
        if f:
            d.polygon(p, fill=255)
        else:
            d.line(p + p[:2], fill=255, width=w, joint="curve")
    cx, cy = q / 2, y + q * 0.56
    tri(cx, cy, q * 0.44, int(q * 0.055), False)
    d.polygon([(cx + q * s, cy + q * t) for s, t in ((0.03, -0.24), (-0.09, 0.02), (-0.01, 0.02), (-0.05, 0.19), (0.09, -0.06), (0.01, -0.06))], fill=255)
    cx = q * 1.5
    d.polygon([(cx + q * s, y + q * t) for s, t in ((0, 0.08), (0.22, 0.36), (0.09, 0.36), (0.09, 0.66), (-0.09, 0.66), (-0.09, 0.36), (-0.22, 0.36))], fill=255)
    d.rectangle([cx - q * 0.3, y + q * 0.76, cx + q * 0.3, y + q * 0.86], fill=255)
    cx, cy, r = q * 2.5, y + q / 2, q * 0.4
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=255, width=int(q * 0.055))
    d.polygon([(cx + q * s, cy + q * t) for s, t in ((-0.12, -0.22), (0.03, -0.22), (0.03, 0.02), (0.2, 0.09), (0.2, 0.17), (-0.12, 0.17))], fill=255)
    d.line([(cx - r * 0.7, cy + r * 0.7), (cx + r * 0.7, cy - r * 0.7)], fill=255, width=int(q * 0.055))
    cx = q * 3.5
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=255, width=int(q * 0.045))
    for k in range(4):
        a = k * math.pi / 2
        d.pieslice([cx - r * 0.7, cy - r * 0.7, cx + r * 0.7, cy + r * 0.7], math.degrees(a) + 8, math.degrees(a) + 52, fill=255)
    return img.resize((N, N), Image.LANCZOS)


# The big markings, cut from the same letters (Tools/gfx/make_mech_numbers.py puts them on the hulls): how far inside the
# paint's edge each place is, so that they are sharp however near you stand. Two to a row, then one to a row.
MARKS = [("27", 0, 0, 512), ("09", 512, 0, 512), ("A1", 0, 256, 512), ("ANVIL", 0, 512, 1024), ("DANGER", 0, 768, 1024)]
MARK_CAP, MARK_FAR = 0.74, 24       # a capital's share of its row's height; how far the distance is told, pixels


def distance(on):
    """How far each pixel is from the nearest that is set."""
    far = 1e4
    h = np.where(on, 0.0, far)
    for x in range(1, on.shape[1]):
        h[:, x] = np.minimum(h[:, x], h[:, x - 1] + 1)
    for x in range(on.shape[1] - 2, -1, -1):
        h[:, x] = np.minimum(h[:, x], h[:, x + 1] + 1)
    best = h ** 2
    R = MARK_FAR * 2 + 2
    for d in range(1, R + 1):
        best[d:] = np.minimum(best[d:], h[:-d] ** 2 + d * d)
        best[:-d] = np.minimum(best[:-d], h[d:] ** 2 + d * d)
    return np.sqrt(best)


def marks():
    S = 2
    img = Image.new("L", (N * S, N * S), 0)
    d = ImageDraw.Draw(img)
    for text, x0, y0, w in MARKS:
        w, h = w * S, 256 * S
        x0, y0 = x0 * S, y0 * S
        lettering(d, text, x0, y0, w, h, weight=0.19, cap=MARK_CAP)
        # The stencil's bridges: through top and bottom of the round ones, and the 7's stem held off its bar.
        ch = h * MARK_CAP
        pitch = 4 * ch / 6 * 0.86 + ch * 0.35
        total = pitch * len(text) - ch * 0.16
        f = min(1.0, w * 0.94 / total)
        ch, pitch, total = ch * f, pitch * f, total * f
        unit, lw = ch / 6, ch * 0.19
        x, base = x0 + (w - total) / 2 + ch * 0.095, y0 + (h + ch) / 2
        for c in text:
            mid, cut = x + 2 * unit * 0.86, ch * 0.028
            if c == "G":
                d.rectangle([mid - cut * 2, base - ch - lw, mid + cut, base + lw], fill=0)
            elif c in "0DOR":
                d.rectangle([mid - cut, base - ch - lw, mid + cut, base + lw], fill=0)
            elif c == "2":
                d.rectangle([mid - cut, base - ch - lw, mid + cut, base - ch + lw], fill=0)
                d.rectangle([mid - cut + unit * 0.5, base - lw * 0.62, mid + cut + unit * 0.5, base + lw], fill=0)
            elif c == "7":
                d.rectangle([x - lw, base - ch + lw * 0.5, x + 4 * unit * 0.86 + lw, base - ch + lw * 0.5 + cut * 2], fill=0)
            elif c == "9":
                d.rectangle([mid - cut, base - ch - lw, mid + cut, base + lw], fill=0)
            elif c == "A":
                d.rectangle([mid - cut, base - ch - lw, mid + cut, base], fill=0)
            x += pitch
    on = np.asarray(img) > 127
    far = distance(~on) - distance(on)
    far = far.reshape(N, S, N, S).mean((1, 3)) / S
    return np.clip(0.5 + far / (2 * MARK_FAR), 0, 1)


os.makedirs(OUT, exist_ok=True)
g = np.stack([chips(), scratches(), runs(), grain()], -1)
Image.fromarray((np.clip(g, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "mech_grunge.png"), optimize=True)
flat = np.stack([np.asarray(decals(), float) / 255, marks(), np.zeros((N, N))], -1)
Image.fromarray((flat * 255 + 0.5).astype(np.uint8), "RGB").save(os.path.join(OUT, "mech_decals.png"), optimize=True)
for f in ("mech_grunge.png", "mech_decals.png"):
    print(f, os.path.getsize(os.path.join(OUT, f)) // 1024, "KB")
