#!/usr/bin/env python3
"""Draws the neon signs of the city's night streets (Assets/textures/neon_signs.jpg): bent glass tubes on black, two abreast
for the long names (12 of them, 1024x192), then ten hanging ones on end (204x896). Every name is made up.
    /opt/homebrew/bin/python3.14 -I Tools/make_neon_signs.py Assets/textures/neon_signs.jpg
`NightLights.signColors` has each one's light: the averages this prints."""
import sys
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

S = 2                                   # drawn at twice the size
F = "/System/Library/Fonts/Supplemental/"
FONTS = {"brush": F + "Brush Script.ttf", "futura": F + "Futura.ttc", "round": F + "Arial Rounded Bold.ttf", "din": F + "DIN Condensed Bold.ttf",
         "marker": "/System/Library/Fonts/MarkerFelt.ttc", "type": F + "AmericanTypewriter.ttc", "impact": F + "Impact.ttf", "snell": F + "SnellRoundhand.ttc"}
RED, PINK, ORANGE, AMBER = (1.0, .07, .04), (1.0, .12, .42), (1.0, .27, .04), (1.0, .55, .12)
GREEN, MINT, CYAN, BLUE, VIOLET, WHITE = (.08, 1.0, .25), (.2, 1.0, .65), (.08, .75, 1.0), (.06, .22, 1.0), (.5, .14, 1.0), (1.0, .86, .7)

def font(name, size):
    return ImageFont.truetype(FONTS[name], size)

class Sign:
    def __init__(self, w, h):
        self.w, self.h = w * S, h * S
        self.light = np.zeros((self.h, self.w, 3), np.float32)

    def tube(self, mask, color, bright=1.0):
        """`mask`: the middle line of the glass, a few pixels wide. White-hot along it, its colour round it, and its light on the board behind."""
        c = np.array(color, np.float32)
        core = np.asarray(mask.filter(ImageFilter.GaussianBlur(1.1 * S)), np.float32) / 255
        body = np.asarray(mask.filter(ImageFilter.MaxFilter(2 * S + 1)).filter(ImageFilter.GaussianBlur(1.2 * S)), np.float32) / 255
        near = np.asarray(mask.filter(ImageFilter.GaussianBlur(7 * S)), np.float32) / 255
        far = np.asarray(mask.filter(ImageFilter.GaussianBlur(22 * S)), np.float32) / 255
        hot = c * 0.55 + 0.45
        self.light += (body[..., None] * c * 0.62 + (core ** 1.6)[..., None] * hot * 0.5 + near[..., None] * c * 0.3 + far[..., None] * c * 0.16) * bright

    def blank(self):
        m = Image.new("L", (self.w, self.h), 0)
        return m, ImageDraw.Draw(m)

    def text(self, s, name, size, at, color, line=2.4, bright=1.0, fill=0.0, wide=None):
        """Letters as tubes round their outline."""
        f = font(name, size * S)
        big, d = self.blank()
        d.text((at[0] * S, at[1] * S), s, font=f, fill=255, anchor="mm")
        if wide:
            b = big.getbbox()
            k = wide * S / (b[2] - b[0])
            if k < 1:
                return self.text(s, name, int(size * k), at, color, line, bright, fill)
        k = int(line * S) | 1
        edge = ImageChops.subtract(big, big.filter(ImageFilter.MinFilter(max(3, k))))
        self.tube(edge, color, bright)
        if fill:
            self.light += (np.asarray(big, np.float32) / 255)[..., None] * np.array(color, np.float32) * fill

    def down(self, s, name, size, x, y0, y1, color, line=2.6, bright=1.0, fill=0.0):
        n = len(s)
        for i, ch in enumerate(s):
            if ch != " ":
                self.text(ch, name, size, (x, y0 + (y1 - y0) * (i + 0.5) / n), color, line, bright, fill)

    def path(self, pts, color, line=3.2, closed=False, bright=1.0):
        m, d = self.blank()
        p = [(x * S, y * S) for x, y in pts]
        if closed: p.append(p[0])
        w = int(line * S)
        d.line(p, fill=255, width=w, joint="curve")
        for x, y in p: d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=255)
        self.tube(m, color, bright)

    def ring(self, x, y, rx, ry, color, a0=0, a1=360, line=3.2, bright=1.0):
        t = np.radians(np.linspace(a0, a1, 60))
        self.path([(x + rx * np.cos(a), y + ry * np.sin(a)) for a in t], color, line, bright=bright)

    def frame(self, inset, color, r=22, line=3.0, bright=0.8):
        m, d = self.blank()
        d.rounded_rectangle((inset * S, inset * S, self.w - inset * S, self.h - inset * S), r * S, outline=255, width=int(line * S))
        self.tube(m, color, bright)

def longs():
    out = []
    def new():
        s = Sign(1024, 192); out.append(s); return s
    s = new(); s.text("The Lost Heron", "brush", 150, (512, 94), CYAN, wide=900); s.path([(90, 168), (930, 168)], PINK)
    s = new(); s.text("COPPER MOON", "futura", 120, (570, 98), ORANGE, wide=760); s.ring(100, 96, 62, 62, AMBER, 50, 310); s.ring(128, 96, 48, 54, AMBER, 70, 290)
    s = new(); s.text("Velvet Armadillo", "marker", 130, (512, 90), VIOLET, wide=880); s.frame(10, PINK)
    s = new(); s.text("LIVE MUSIC", "din", 170, (512, 106), RED, wide=700); [s.path([(x, 30), (x, 150), (x - 16, 162), (x - 30, 152), (x - 18, 140), (x, 146)], AMBER) for x in (110, 960)]; [s.path([(x, 30), (x + 34, 50)], AMBER) for x in (110, 960)]
    s = new(); s.text("Dos Coyotes", "brush", 150, (512, 88), GREEN, wide=800); s.path([(140, 172), (884, 172)], AMBER); s.path([(180, 160), (844, 160)], RED)
    s = new(); s.text("ICE HOUSE", "impact", 138, (512, 100), BLUE, wide=780); s.frame(10, CYAN, 80)
    s = new(); s.text("Rosalind's", "brush", 160, (512, 92), PINK, wide=760); [s.ring(x, 100, 24, 24, WHITE) for x in (70, 954)]
    s = new(); s.text("NINE VOLT", "futura", 126, (560, 98), MINT, wide=760); s.path([(110, 20), (60, 104), (104, 100), (70, 176), (150, 78), (106, 84), (140, 20)], AMBER, closed=True)
    s = new(); s.text("Pecan & Rye", "type", 120, (512, 92), AMBER, wide=820); s.path([(110, 168), (914, 168)], ORANGE)
    s = new(); s.text("TACOS", "round", 146, (420, 100), AMBER, wide=560); s.ring(850, 150, 120, 108, GREEN, 180, 360); s.path([(730, 152), (970, 152)], GREEN); s.path([(770, 88), (800, 60), (830, 84), (858, 50), (890, 78), (920, 64)], RED)
    s = new(); s.text("Blue Mesa Records", "marker", 116, (512, 94), CYAN, wide=880); s.path([(60, 170), (964, 170)], BLUE)
    s = new(); s.text("PAPER LANTERN", "din", 160, (512, 106), RED, wide=820); s.frame(10, AMBER, 30)
    return out

def talls():
    out = []
    def new():
        s = Sign(204, 896); out.append(s); return s
    s = new(); s.down("BAR", "futura", 170, 102, 60, 690, RED); s.path([(40, 730), (164, 730), (102, 800), (40, 730)], CYAN); s.path([(102, 800), (102, 856)], CYAN); s.path([(66, 858), (138, 858)], CYAN); s.frame(8, PINK, 30)
    s = new(); s.down("MERIDA", "din", 150, 102, 150, 870, AMBER); s.text("HOTEL", "futura", 48, (102, 80), CYAN, line=2.0, wide=160); s.frame(8, RED, 14)
    s = new(); s.down("BLUES", "impact", 150, 102, 40, 760, BLUE); s.path([(70, 860), (70, 790), (134, 776), (134, 846)], AMBER); s.ring(56, 860, 16, 12, AMBER); s.ring(120, 846, 16, 12, AMBER); s.frame(8, CYAN, 90)
    s = new(); s.down("EAT", "round", 170, 102, 60, 660, GREEN); s.path([(24, 690), (24, 800), (170, 800)], RED); s.path([(132, 762), (174, 800), (132, 838)], RED); s.path([(46, 690), (46, 778), (112, 778)], AMBER)
    s = new(); s.down("VINYL", "futura", 130, 102, 200, 880, PINK); s.ring(102, 100, 78, 78, VIOLET); s.ring(102, 100, 54, 54, VIOLET, line=2.0, bright=.6); s.ring(102, 100, 20, 20, AMBER)
    s = new(); s.down("OPEN LATE", "din", 104, 102, 30, 870, WHITE, line=2.2); s.frame(8, ORANGE, 24)
    s = new(); s.down("SODA", "round", 150, 102, 40, 660, MINT); s.path([(50, 700), (66, 870), (138, 870), (154, 700)], PINK, closed=True); s.path([(110, 740), (140, 670)], WHITE)
    s = new(); s.down("SALOON", "type", 112, 102, 30, 670, ORANGE); s.ring(102, 780, 62, 26, AMBER); s.path([(62, 766), (76, 706), (102, 722), (128, 706), (142, 766)], AMBER); s.frame(8, RED, 20)
    s = new(); s.down("BILLIARDS", "din", 106, 102, 30, 740, GREEN, line=2.2); s.ring(102, 816, 56, 56, WHITE); s.text("8", "round", 60, (102, 816), RED, line=2.0)
    s = new(); s.down("INK", "impact", 176, 102, 60, 600, VIOLET); s.path([(102, 640), (150, 720), (150, 780), (102, 830), (54, 780), (54, 720)], RED, closed=True); s.frame(8, BLUE, 40)
    return out

def main(path):
    sheet = np.zeros((2048, 2048, 3), np.float32)
    colors = []
    def put(sign, x, y):
        a = sign.light.reshape(sign.h // S, S, sign.w // S, S, 3).mean((1, 3))
        # Hot tubes keep their colour: what is over 1 is let down by the strongest channel, a little of it turning white.
        top = a.max(2, keepdims=True)
        over = np.maximum(top, 1)
        a = a / over + np.maximum(top - 1, 0) * 0.12
        fade = np.ones(a.shape[:2], np.float32)
        for k in range(5):
            fade[k, :] *= k / 5; fade[-1 - k, :] *= k / 5; fade[:, k] *= k / 5; fade[:, -1 - k] *= k / 5
        a = np.clip(a, 0, 1) * fade[..., None]
        sheet[y:y + a.shape[0], x:x + a.shape[1]] = a
        m = a.reshape(-1, 3).mean(0); colors.append(m / m.max())
    for i, s in enumerate(longs()): put(s, (i % 2) * 1024, (i // 2) * 192)
    for i, s in enumerate(talls()): put(s, i * 204, 1152)
    srgb = np.where(sheet <= 0.0031308, sheet * 12.92, 1.055 * np.maximum(sheet, 1e-6) ** (1 / 2.4) - 0.055)
    Image.fromarray((srgb * 255 + 0.5).astype(np.uint8)).save(path, quality=90, subsampling=0)
    print("signColors: [" + ", ".join("float3(%.2f, %.2f, %.2f)" % tuple(c) for c in colors) + "]")

main(sys.argv[1])
