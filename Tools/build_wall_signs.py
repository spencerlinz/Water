#!/usr/bin/env python3
"""Makes the old adverts painted on walls (Shaders/Gfx/Walls.msl): original work, names made up, set in the Mac's fonts.

    python3 Tools/build_wall_signs.py     writes Assets/textures/walls/15_signs_nh.jpg and _d.jpg

Eight bands, eight times as wide as they are tall, one above another: red the lettering, green the painted ground behind it,
blue the shade and the rules round it. The shader gives them their colours and wears them off the brick.
"""
import os
from PIL import Image, ImageDraw, ImageFont, ImageChops

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Assets', 'textures', 'walls')
F = '/System/Library/Fonts/Supplemental/'
W, H = 4096, 512
SIGNS = [  # words, font, index, second line, whether it has a ground of its own
    ('HOLLIS & WREN', 'Rockwell.ttc', 2, 'HARDWARE  ·  TIN WORK  ·  STOVES', True),
    ('TALLOW CREEK ICE CO.', 'SuperClarendon.ttc', 4, None, True),
    ("DRINK MARLO'S GINGER BEER", 'Rockwell.ttc', 2, None, False),
    ('OTTO FENSKE', 'SuperClarendon.ttc', 4, 'SADDLES  ·  BOOTS  ·  HARNESS', True),
    ('CASTELLAN COFFEE', 'Copperplate.ttc', 2, 'ROASTED ON THE PREMISES', True),
    ('ROOMS 75c  THE ALDERTON', 'Rockwell.ttc', 2, None, False),
    ('WENDLE BROS. SEED & FEED', 'SuperClarendon.ttc', 4, None, True),
    ('MERIDIAN TYPEWRITER EXCHANGE', 'Copperplate.ttc', 2, None, False),
]


def line(text, font, idx, w, h):
    """The words, filling w x h as a signwriter would: stretched to the wall they had."""
    f = ImageFont.truetype(F + font, 300, index=idx)
    b = f.getbbox(text)
    m = Image.new('L', (b[2] - b[0] + 8, b[3] - b[1] + 8), 0)
    ImageDraw.Draw(m).text((4 - b[0], 4 - b[1]), text, font=f, fill=255)
    k = min(w / m.width, h / m.height * 1.25)
    return m.resize((int(m.width * k), int(min(h, m.height * k * 1.05))), Image.LANCZOS)


rows = []
for text, font, idx, under, ground in SIGNS:
    r, g, b = (Image.new('L', (W, H), 0) for _ in range(3))
    top = line(text, font, idx, W - 420, 235 if under else 330)
    lay = [(top, 62 if under else (H - top.height) // 2)]
    if under:
        low = line(under, 'Rockwell.ttc', 1, W - 1500, 88)
        lay.append((low, 362))
    for m, y in lay:
        r.paste(m, ((W - m.width) // 2, y))
    big = r.crop((0, 0, W, 330 if under else H))
    shade = Image.new('L', (W, H), 0)
    for k in range(4, 22, 3):
        shade = ImageChops.lighter(shade, ImageChops.offset(Image.composite(r, Image.new('L', (W, H), 0), Image.new('L', (W, H), 255)), k, k))
    if under: ImageDraw.Draw(shade).rectangle((0, 345, W, H), fill=0)
    b = ImageChops.subtract(shade, r)
    if ground:
        ImageDraw.Draw(g).rectangle((40, 22, W - 40, H - 22), fill=255)
        d = ImageDraw.Draw(b)
        for o, t in ((62, 14), (90, 5)):
            d.rectangle((o, o - 22, W - o, H - o + 22), outline=255, width=t)
    rows.append((r, g, b))
size = 1024
out = [Image.new('L', (size, size), 0) for _ in range(3)]
for i, row in enumerate(rows):
    for c in range(3):
        out[c].paste(row[c].resize((size, size // 8), Image.LANCZOS), (0, i * size // 8))
Image.merge('RGB', out).save(f'{OUT}/15_signs_nh.jpg', quality=90, subsampling=0)
Image.new('L', (size, size), 128).save(f'{OUT}/15_signs_d.jpg', quality=80)
