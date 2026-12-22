"""Draws the shop signs' lettering (made-up names) into one picture: Assets/models/window_kit/signs.png, two columns of
fourteen boards, red the letters, green the rules, borders and shadows round them.

    python3 -I Tools/build_window_signs.py <project root>
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(sys.argv[1])
W, H, COLS, ROWS = 1024, 146, 2, 14
F = "/System/Library/Fonts/Supplemental/"
FONTS = {
    "slab": (F + "Rockwell.ttc", 2), "copper": (F + "Copperplate.ttc", 1), "deco": (F + "Futura.ttc", 2), "didot": (F + "Didot.ttc", 2),
    "block": (F + "Impact.ttf", 0), "book": (F + "Baskerville.ttc", 1), "bodoni": (F + "Bodoni 72.ttc", 2), "gill": (F + "GillSans.ttc", 1),
    "type": (F + "AmericanTypewriter.ttc", 1), "din": (F + "DIN Condensed Bold.ttf", 0),
}
# Pairs: a shop's name and what it does, which go up side by side.
SIGNS = [
    ("MARROW & FINCH", "slab"), ("DRY GOODS · HATS", "copper"), ("COPPERLINE", "deco"), ("COFFEE & PIE", "deco"),
    ("The Long Hour", "bodoni"), ("COCKTAILS", "didot"), ("PECAN STREET LOAN", "slab"), ("GOLD · GUITARS", "block"),
    ("NIGHT HERON", "din"), ("LIVE MUSIC", "block"), ("Quillfeather's", "book"), ("BOOKS & MAPS", "book"),
    ("HOLLIS HARDWARE", "block"), ("NAILS · ROPE · PAINT", "din"), ("RATTLEBOX", "slab"), ("RECORDS", "deco"),
    ("TIN LANTERN", "copper"), ("TAMALES · CHILI", "slab"), ("Osgood & Daughters", "bodoni"), ("TAILORS", "didot"),
    ("BLUE NORTHER", "gill"), ("ICE HOUSE", "gill"), ("THE BRASS MOTH", "copper"), ("CLOCKS REPAIRED", "type"),
    ("LIMESTONE LANES", "deco"), ("BOWLING", "block"), ("CICADA SOUND", "din"), ("RADIO · STEREO", "type"),
]


def font(key, size):
    path, index = FONTS[key]
    try:
        return ImageFont.truetype(path, size, index=index)
    except OSError:
        return ImageFont.truetype(path, size)


sheet = Image.new("RGB", (W * COLS, 2048), 0)
for k, (text, key) in enumerate(SIGNS):
    letters, extra = Image.new("L", (W, H), 0), Image.new("L", (W, H), 0)
    size = 104
    while True:
        f = font(key, size)
        l, t, r, b = ImageDraw.Draw(letters).textbbox((0, 0), text, font=f)
        track = 6 if text.isupper() else 0
        wide = r - l + track * (len(text) - 1)
        if wide < W - 190 and b - t < 92:
            break
        size -= 2
    d = ImageDraw.Draw(letters)
    x = (W - wide) / 2
    y = (H - (b - t)) / 2 - t
    if track:
        for ch in text:
            d.text((x, y), ch, font=f, fill=255)
            x += d.textlength(ch, font=f) + track
    else:
        d.text((x - l, y), text, font=f, fill=255)
    e = ImageDraw.Draw(extra)
    style = k // 2 % 4
    if style == 0:
        e.rounded_rectangle((12, 12, W - 13, H - 13), 10, outline=255, width=4)
    elif style == 1:
        e.rectangle((14, 14, W - 15, H - 15), outline=255, width=3)
        e.rectangle((22, 22, W - 23, H - 23), outline=160, width=2)
    elif style == 2:
        a, c = (W - wide) / 2 - 26, (W + wide) / 2 + 26
        for x0, x1 in ((30, a), (c, W - 30)):
            if x1 - x0 > 20:
                e.line((x0, H / 2, x1, H / 2), fill=255, width=5)
                m = x1 if x1 < W / 2 else x0
                e.polygon([(m - 9, H / 2), (m, H / 2 - 9), (m + 9, H / 2), (m, H / 2 + 9)], fill=255)
    # A dropped shade behind the letters.
    shade = Image.new("L", (W, H), 0)
    for i in range(1, 7):
        shade.paste(255, (i, i), letters)
    blue = shade
    sheet.paste(Image.merge("RGB", (letters, extra, blue)), ((k % COLS) * W, (k // COLS) * H))
out = os.path.join(ROOT, "Assets", "models", "window_kit", "signs.png")
sheet.save(out, optimize=True)
print(out, os.path.getsize(out) // 1024, "KB")
