#!/usr/bin/env python3
"""The doors' textures (Game/Doors.swift, Shaders/Gfx/Doors.msl), all made here: nothing is taken from anywhere.

  detail.png   a square metre of surface: R wood grain (it runs up v), G scratches and rubbed patches, B brush strokes and
               orange peel (height), A soft dirt. Tiles.
  normal.png   RG the slope of the grain, BA the slope of the paint
  signs.png    4 by 7 signs, stickers and plates (512x256 each), then a row of the digits 0-9

  /opt/homebrew/bin/python3.14 -I Tools/build_door_textures.py [out dir]
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "Assets", "textures", "doors")
N = 1024
rng = np.random.default_rng(20261221)


def noise(sx, sy, power=0.0):
    """Periodic noise with features about sx by sy pixels, 0 mean, 1 deviation."""
    f = np.fft.fft2(rng.standard_normal((N, N)))
    y = np.fft.fftfreq(N)[:, None]
    x = np.fft.fftfreq(N)[None, :]
    g = np.exp(-2 * (math.pi ** 2) * ((x * sx) ** 2 + (y * sy) ** 2) * 0.18)
    if power:
        g = g / np.maximum(np.sqrt((x * sx) ** 2 + (y * sy) ** 2), 0.08) ** power
    r = np.real(np.fft.ifft2(f * g))
    r -= r.mean()
    return r / r.std()


def unit(a, lo=1, hi=99):
    p, q = np.percentile(a, [lo, hi])
    return np.clip((a - p) / (q - p), 0, 1)


def slope(h, k):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k
    n = 1 / np.sqrt(dx * dx + dy * dy + 1)
    return np.clip(-dx * n * 0.5 + 0.5, 0, 1), np.clip(-dy * n * 0.5 + 0.5, 0, 1)


def detail():
    y, x = np.mgrid[0:N, 0:N] / N
    # The figure: growth rings cut lengthwise, bunched up in cathedrals, then fine streaks and pores along the grain.
    warp = noise(300, 1700) * 1.15 + noise(110, 1300) * 0.2 + noise(22, 420) * 0.035
    ring = (x * 13 + warp) % 1.0
    figure = np.where(ring < 0.78, ring / 0.78, (1 - ring) / 0.22) ** 1.5
    streak = unit(noise(3.0, 260)) * 0.6 + unit(noise(1.4, 90)) * 0.4
    pores = np.clip(noise(1.3, 34) - 1.55, 0, 1.4) / 1.4
    grain = 0.24 * (1 - figure) + 0.52 * streak + 0.24 * unit(noise(60, 700)) - 0.55 * pores
    grain = unit(grain, 0.5, 99.5)
    # Rubbed patches at several sizes, with scratches over them.
    rub = unit(noise(10, 10, 1.2) + 0.5 * noise(3, 3) + 0.25 * noise(1.5, 1.5))
    img = Image.new("L", (N * 2, N * 2), 0)
    d = ImageDraw.Draw(img)
    for _ in range(420):
        px, py = rng.uniform(0, N * 2, 2)
        a = rng.normal(math.pi / 2, 0.75)
        n = rng.exponential(110) + 14
        bend = rng.normal(0, 0.25)
        pts = [(px + math.cos(a + bend * t) * n * t, py + math.sin(a + bend * t) * n * t) for t in (0, 0.33, 0.66, 1)]
        v = int(rng.uniform(70, 235))
        for ox in (-2 * N, 0, 2 * N):
            for oy in (-2 * N, 0, 2 * N):
                d.line([(p + ox, q + oy) for p, q in pts], fill=v, width=int(rng.integers(1, 3)))
    scratch = np.asarray(img.resize((N, N), Image.LANCZOS), dtype=np.float32) / 255
    wear = np.clip(rub * 0.72 + scratch * 0.5, 0, 1)
    # A brush drawn down the leaf, and the peel of sprayed paint.
    paint = 0.62 * unit(noise(3.2, 300)) + 0.2 * unit(noise(9, 9)) + 0.18 * unit(noise(40, 120))
    dirt = unit(noise(120, 160, 1.0) + 0.45 * noise(30, 60) + 0.2 * noise(8, 14))
    rgba = np.dstack([grain, wear, unit(paint), dirt])
    Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "detail.png"), optimize=True)
    a, b = slope(grain * 0.7 - pores * 0.5, 1.3)
    c, e = slope(unit(paint), 1.6)
    n = np.dstack([a, b, c, e])
    Image.fromarray((n * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "normal.png"), optimize=True)


F = "/System/Library/Fonts/Supplemental/"
FONTS = {
    "din": (F + "DIN Condensed Bold.ttf", 0), "dina": (F + "DIN Alternate Bold.ttf", 0), "rock": (F + "Rockwell.ttc", 2),
    "copper": (F + "Copperplate.ttc", 2), "futura": (F + "Futura.ttc", 2), "bodoni": (F + "Bodoni 72.ttc", 2),
    "impact": (F + "Impact.ttf", 0), "type": (F + "AmericanTypewriter.ttc", 1), "hand": (F + "Bradley Hand Bold.ttf", 0),
    "phos": (F + "Phosphate.ttc", 1), "narrow": (F + "Arial Narrow Bold.ttf", 0), "bask": (F + "Baskerville.ttc", 1),
    "chalk": (F + "Chalkduster.ttf", 0),
}
S = 2  # drawn twice the size
W, H = 512, 256


def font(n, size):
    p, i = FONTS[n]
    try:
        return ImageFont.truetype(p, int(size * S), index=i)
    except OSError:
        return ImageFont.truetype(p, int(size * S))


class Sign:
    def __init__(self):
        self.im = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)

    def box(self, x0, y0, x1, y1, fill, r=0, line=None, w=0):
        self.d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], r * S, fill=fill, outline=line, width=int(w * S))
        return self

    def text(self, s, x, y, f, size, fill, spread=0, fit=None):
        """Centred on (x, y); squeezed in to `fit` wide."""
        ft = font(f, size)
        def width(q):
            return sum(self.d.textlength(c, font=q) for c in s) + spread * S * (len(s) - 1)
        while fit and width(ft) > fit * S and size > 6:
            size *= 0.96
            ft = font(f, size)
        bb = self.d.textbbox((0, 0), s, font=ft)
        px, py = x * S - width(ft) / 2, y * S - (bb[1] + bb[3]) / 2
        if spread == 0:
            self.d.text((px, py), s, font=ft, fill=fill)
        else:
            for c in s:
                self.d.text((px, py), c, font=ft, fill=fill)
                px += self.d.textlength(c, font=ft) + spread * S
        return self

    def rule(self, x0, x1, y, fill, w=2):
        self.d.line([x0 * S, y * S, x1 * S, y * S], fill=fill, width=int(w * S))
        return self

    def paste(self, other, x, y, deg=0, scale=1.0):
        im = other.im.resize((int(W * S * scale), int(H * S * scale)), Image.LANCZOS).rotate(deg, expand=True, resample=Image.BICUBIC)
        self.im.alpha_composite(im, (max(0, int(x * S)), max(0, int(y * S))))
        self.d = ImageDraw.Draw(self.im)
        return self

    def aged(self, amount=0.35):
        a = np.asarray(self.im, dtype=np.float32).copy()
        h, w = a.shape[:2]
        big = np.kron(rng.random((h // 64 + 2, w // 64 + 2)), np.ones((64, 64)))[:h, :w]
        big = np.asarray(Image.fromarray((big * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(30)), dtype=np.float32) / 255
        fine = rng.random((h // 3 + 1, w // 3 + 1))
        fine = np.kron(fine, np.ones((3, 3)))[:h, :w]
        fine = np.asarray(Image.fromarray((fine * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.2)), dtype=np.float32) / 255
        k = 1 - amount * (0.35 * big + 0.5 * np.clip((fine - 0.56) * 6, 0, 1) * (big > 0.45))
        a[..., :3] = a[..., :3] * k[..., None] + np.array([96, 84, 66]) * (1 - k[..., None]) * 0.75
        self.im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")
        return self

    def small(self):
        return self.im.resize((W, H), Image.LANCZOS)


INK, CREAM, RED, GOLD = (24, 22, 21, 255), (232, 222, 198, 255), (168, 34, 26, 255), (214, 170, 84, 255)
NAVY, GREEN, WHITE, YELLOW = (20, 32, 58, 255), (22, 58, 42, 255), (238, 237, 230, 255), (236, 184, 28, 255)
TEAL, ORANGE, BRASS = (24, 96, 104, 255), (206, 92, 24, 255), (176, 138, 66, 255)


def star(d, cx, cy, r, fill):
    pts = []
    for k in range(10):
        q = r if k % 2 == 0 else r * 0.42
        a = -math.pi / 2 + k * math.pi / 5
        pts.append(((cx + math.cos(a) * q) * S, (cy + math.sin(a) * q) * S))
    d.polygon(pts, fill=fill)


def drop(d, cx, cy, r, fill):
    d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=fill)
    d.polygon([((cx - r * 0.93) * S, (cy - r * 0.36) * S), (cx * S, (cy - r * 2.3) * S), ((cx + r * 0.93) * S, (cy - r * 0.36) * S)], fill=fill)


def signs():
    out = []
    def add(s, age=0.35):
        out.append(s.aged(age) if age else s)
        return s
    # Row 0: hung in a shop's glass.
    add(Sign().box(20, 28, 492, 228, RED, 14, CREAM, 6).text("OPEN", 256, 112, "rock", 132, CREAM, 8).text("COME ON IN", 256, 198, "futura", 30, CREAM, 6))
    s = Sign().box(96, 6, 416, 250, WHITE, 6, INK, 3).text("HOURS", 256, 36, "copper", 40, INK, 6).rule(120, 392, 60, INK)
    for k, (a, b) in enumerate([("MON – THU", "9 – 6"), ("FRI – SAT", "9 – 8"), ("SUNDAY", "NOON – 5"), ("RATION DAY", "7 – 7")]):
        s.text(a, 190, 86 + k * 38, "narrow", 25, INK).text(b, 338, 86 + k * 38, "narrow", 25, RED if k == 3 else INK)
    add(s.text("CURFEW LAW APPLIES", 256, 236, "narrow", 15, INK, 2))
    s = Sign().box(20, 24, 492, 232, TEAL, 10, WHITE, 5)
    drop(s.d, 84, 146, 32, WHITE)
    add(s.text("WATER RATION", 306, 88, "din", 78, WHITE, fit=340).text("CARDS ACCEPTED", 306, 154, "din", 64, WHITE, fit=340).text("GALLONS NOT CARRIED OVER", 306, 202, "narrow", 22, WHITE, 1, fit=340))
    add(Sign().box(60, 34, 452, 222, CREAM, 4, INK, 3).text("NO REFILLS", 256, 88, "impact", 74, RED, fit=360).text("WITHOUT A PERMIT", 256, 146, "din", 50, INK, fit=360)
        .text("STATE WATER BOARD, RULE 11", 256, 194, "narrow", 24, INK, 1, fit=360))
    # Row 1: push, pull and the back of house.
    add(Sign().box(136, 88, 376, 168, BRASS, 6, (92, 66, 26, 255), 3).text("PULL", 256, 128, "copper", 58, INK, 10))
    add(Sign().box(136, 88, 376, 168, BRASS, 6, (92, 66, 26, 255), 3).text("PUSH", 256, 128, "copper", 58, INK, 10))
    add(Sign().box(16, 46, 496, 210, INK, 8, WHITE, 4).text("STAFF ONLY", 256, 130, "dina", 84, WHITE, 2, fit=430))
    add(Sign().box(16, 30, 496, 226, WHITE, 8, RED, 10).text("AUTHORIZED", 256, 96, "dina", 72, RED, 2, fit=430).text("PERSONNEL ONLY", 256, 168, "dina", 50, INK, 2, fit=430))
    # Row 2: works and warehouses.
    s = Sign().box(16, 20, 496, 236, YELLOW, 8, INK, 7)
    s.d.polygon([(96 * S, 58 * S), (164 * S, 188 * S), (28 * S, 188 * S)], fill=INK)
    s.d.polygon([(102 * S, 92 * S), (80 * S, 140 * S), (96 * S, 140 * S), (88 * S, 176 * S), (116 * S, 126 * S), (98 * S, 126 * S), (112 * S, 92 * S)], fill=YELLOW)
    add(s.text("DANGER", 330, 88, "impact", 82, INK, 2, fit=290).text("HIGH VOLTAGE", 330, 160, "din", 60, INK, fit=290))
    add(Sign().box(36, 56, 476, 200, RED, 6, WHITE, 4).text("FIRE DOOR", 256, 104, "dina", 62, WHITE, 2).text("KEEP SHUT", 256, 162, "dina", 46, WHITE, 4))
    s = Sign().box(6, 60, 506, 196, WHITE, 0)
    for k in range(-2, 16):
        for y0, y1 in ((60, 78), (178, 196)):
            s.d.polygon([((k * 40) * S, y1 * S), ((k * 40 + 18) * S, y0 * S), ((k * 40 + 38) * S, y0 * S), ((k * 40 + 20) * S, y1 * S)], fill=RED)
    add(s.text("LOADING – KEEP CLEAR", 256, 130, "din", 62, INK, 1, fit=470), 0.6)
    add(Sign().box(60, 40, 452, 216, NAVY, 6, WHITE, 4).text("PREMISES WATCHED", 256, 92, "dina", 42, WHITE, 1, fit=360).text("DAY & NIGHT", 256, 144, "dina", 50, YELLOW, 2, fit=360)
        .text("TROMMEL SECURITY CO.", 256, 190, "narrow", 24, WHITE, 2))
    # Row 3: the street door's paper.
    s = Sign().box(116, 4, 396, 252, CREAM, 0)
    star(s.d, 256, 40, 26, INK)
    add(s.text("CURFEW", 256, 94, "rock", 58, INK, fit=250).text("10 PM – 5 AM", 256, 142, "narrow", 40, RED, fit=250).text("BY ORDER OF THE", 256, 184, "type", 20, INK)
        .text("REPUBLIC OF TEXAS", 256, 208, "type", 20, INK).rule(140, 372, 228, INK), 0.5)
    s = Sign().box(136, 2, 376, 254, (214, 78, 46, 255), 0)
    s.d.ellipse([186 * S, 66 * S, 326 * S, 206 * S], fill=YELLOW)
    s.d.rectangle([136 * S, 150 * S, 376 * S, 254 * S], fill=(32, 26, 48, 255))
    add(s.text("DROUGHT", 256, 34, "phos", 48, CREAM, fit=220).text("CHOIR", 256, 176, "phos", 52, CREAM, fit=220).text("LIVE SATURDAY", 256, 224, "narrow", 24, YELLOW, 2), 0.5)
    add(Sign().box(150, 40, 362, 214, (244, 238, 178, 255), 0).text("back in", 256, 92, "hand", 46, (30, 40, 96, 255)).text("10 min", 256, 138, "hand", 50, (30, 40, 96, 255)).text("– Ruthie", 280, 188, "hand", 28, (30, 40, 96, 255)), 0.2)
    add(Sign().box(110, 66, 402, 190, WHITE, 60, INK, 4).text("NO SOLICITING", 256, 114, "copper", 34, INK, 1, fit=250).text("NO WATER SELLERS", 256, 148, "copper", 26, INK, 1, fit=250))
    # Row 4: stickers.
    def dot(text, sub, bg, fg, f="futura"):
        q = Sign()
        q.d.ellipse([136 * S, 8 * S, 376 * S, 248 * S], fill=bg, outline=fg, width=6 * S)
        return q.text(text, 256, 118, f, 66, fg, fit=196).text(sub, 256, 172, "narrow", 24, fg, 2, fit=170)
    def bar(text, bg, fg, f="impact"):
        return Sign().box(20, 78, 492, 178, bg, 12, fg, 4).text(text, 256, 128, f, 66, fg, 1, fit=430)
    a = Sign()
    a.paste(dot("RIO", "RUNS AGAIN", TEAL, WHITE), -20, 30, 12, 0.42).paste(bar("SAVE THE SPRINGS", GREEN, CREAM, "din"), 150, 6, -4, 0.5)
    a.paste(bar("DIG DEEPER", ORANGE, INK), 178, 106, 5, 0.44).paste(dot("DUST", "RADIO 91", INK, YELLOW, "phos"), 292, 92, -9, 0.52).paste(bar("GULLY RATS", WHITE, RED, "phos"), 64, 178, 2, 0.42)
    add(a, 0.7)
    a = Sign()
    a.paste(bar("WHOSE WATER? OURS", NAVY, WHITE, "din"), 20, 24, 3, 0.62).paste(dot("ATX", "STAYS WET", RED, CREAM), 280, 4, 14, 0.5)
    a.paste(dot("THE", "COBALT WELLS", WHITE, NAVY, "bodoni"), 60, 100, -11, 0.52).paste(bar("HONK IF THIRSTY", YELLOW, INK, "impact"), 226, 130, -6, 0.5)
    add(a, 0.7)
    a = Sign()
    a.paste(bar("I LIKE MUD", (120, 70, 40, 255), CREAM, "rock"), 30, 96, -3, 0.5)
    a.paste(dot("7", "CISTERN CREW", YELLOW, INK, "impact"), 250, 60, 6, 0.56)
    add(a, 0.7)
    add(Sign().box(56, 60, 456, 196, CREAM, 4, RED, 5).text("LIVE MUSIC", 256, 108, "rock", 62, RED, fit=350).text("TONIGHT · NO COVER", 256, 164, "narrow", 32, INK, 2, fit=350))
    # Rows 5 and 6: gilt names for the glass, and painted name boards.
    def gilt(a, b):
        return Sign().text(a, 256, 96, "copper", 74, GOLD, 2, fit=480).rule(80, 200, 146, GOLD, 3).rule(312, 432, 146, GOLD, 3).text("EST.", 256, 146, "copper", 26, GOLD, 2).text(b, 256, 196, "bask", 40, GOLD, 3, fit=440)
    add(gilt("SADDLER & ROWE", "DRY GOODS"), 0.25)
    add(gilt("HOLLIS BROS.", "BARBERS"), 0.25)
    add(gilt("PELLICAN & DAUGHTERS", "HARDWARE & PUMPS"), 0.25)
    add(gilt("MARIGOLD MERCER", "TAILORING"), 0.25)
    def board(a, b, bg, fg, f):
        return Sign().box(4, 24, 508, 232, bg, 10, fg, 6).text(a, 256, 104, f, 82, fg, 1, fit=460).text(b, 256, 184, "narrow", 34, fg, 5, fit=430)
    add(board("DRY CREEK", "TAPROOM", (52, 22, 16, 255), GOLD, "rock"), 0.5)
    add(board("LAST CISTERN", "BAR & POOL ROOM", (16, 38, 40, 255), CREAM, "phos"), 0.5)
    add(board("THE LOW WATER", "WHISKEY · CARDS", (28, 26, 30, 255), (226, 122, 60, 255), "bodoni"), 0.5)
    s = Sign().box(156, 8, 356, 248, (196, 198, 200, 255), 8, (90, 92, 96, 255), 3).text("LOBBY", 256, 44, "dina", 34, INK, 3)
    for k in range(4):
        s.box(182, 74 + k * 40, 330, 104 + k * 40, WHITE, 3, (120, 122, 126, 255), 1)
        s.text(["2  OKAFOR", "3  LINDQVIST", "4  REYES", "5  –"][k], 256, 89 + k * 40, "narrow", 20, INK, 1)
    add(s, 0.2)
    sheet = Image.new("RGBA", (W * 4, H * 8), (0, 0, 0, 0))
    assert len(out) == 28, len(out)
    for k, s in enumerate(out):
        sheet.paste(s.small(), ((k % 4) * W, (k // 4) * H))
    for k in range(10):
        c = Image.new("RGBA", (204 * S, H * S), (255, 255, 255, 0))
        d = ImageDraw.Draw(c)
        ft = font("rock", 250)
        t = str(k)
        bb = d.textbbox((0, 0), t, font=ft)
        d.text((102 * S - (bb[0] + bb[2]) / 2, 128 * S - (bb[1] + bb[3]) / 2), t, font=ft, fill=(255, 255, 255, 255))
        sheet.paste(c.resize((204, H), Image.LANCZOS), (k * 204, 7 * H))
    # What is see-through keeps the colour beside it, so its edges don't go dark in the smaller mips.
    a = np.asarray(sheet, dtype=np.float32)
    rgb, al = a[..., :3] * (a[..., 3:] / 255), a[..., 3:] / 255
    fill, w = rgb.copy(), al.copy()
    for r in (2, 6, 18):
        b = np.dstack([np.asarray(Image.fromarray(np.clip(fill[..., i], 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) for i in range(3)])
        bw = np.asarray(Image.fromarray((w[..., 0] * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), dtype=np.float32)[..., None] / 255
        hole = w < 0.02
        fill = np.where(hole, b, fill)
        w = np.where(hole, bw, w)
    c = np.where(al > 0.004, a[..., :3], np.clip(fill / np.maximum(w, 0.004), 0, 255))
    Image.fromarray(np.dstack([c, a[..., 3:]]).astype(np.uint8), "RGBA").save(os.path.join(OUT, "signs.png"), optimize=True)


os.makedirs(OUT, exist_ok=True)
detail()
signs()
for f in sorted(os.listdir(OUT)):
    print(f, os.path.getsize(os.path.join(OUT, f)) // 1024, "KB")
