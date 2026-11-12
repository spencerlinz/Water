#!/usr/bin/env python3
"""Draws the Strike app icon and writes the macOS AppIcon asset catalog.

Run from the project root:  python3 -I Tools/make_icon.py
"""
import json
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "Strike", "AppAssets.xcassets", "AppIcon.appiconset")
S = 2048  # working size; the final sizes are downsampled from this


def lerp(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


def draw_icon():
    # A dusk sky over a dark rooftop line, with an amber sight in front.
    sky = Image.new("RGB", (S, S))
    px = ImageDraw.Draw(sky)
    stops = [(0.0, (16, 24, 38)), (0.52, (42, 48, 62)), (0.76, (178, 88, 40)), (1.0, (240, 158, 62))]
    for y in range(S):
        t = y / (S - 1)
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t <= t1:
                px.line([(0, y), (S, y)], fill=lerp(c0, c1, (t - t0) / (t1 - t0)))
                break

    u = S / 1024
    d = ImageDraw.Draw(sky)
    # Compound skyline along the bottom
    dark = (14, 16, 22)
    blocks = [(0, 700, 250), (230, 760, 430), (410, 690, 640), (620, 745, 800), (780, 670, 1024)]
    for x0, top, x1 in blocks:
        d.rectangle([x0 * u, top * u, x1 * u, S], fill=dark)
    # Shuttered windows catching the last light
    for wx, wy in [(70, 765), (150, 765), (435, 745), (585, 745), (850, 735), (930, 735)]:
        d.rectangle([wx * u, wy * u, (wx + 34) * u, (wy + 46) * u], fill=(226, 138, 52))

    # Sight: glow layer first, then the crisp shapes
    amber = (255, 186, 72)
    white = (255, 244, 224)
    cx, cy = 512 * u, 440 * u
    r_outer, width = 232 * u, 34 * u

    def sight(draw, ring_color, dot_color):
        draw.ellipse([cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer], outline=ring_color, width=int(width))
        gap, far, t = 92 * u, 312 * u, 17 * u
        for sx, sy in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
            a = (cx + sx * gap, cy + sy * gap)
            b = (cx + sx * far, cy + sy * far)
            draw.rectangle(
                [min(a[0], b[0]) - (t if sy else 0), min(a[1], b[1]) - (t if sx else 0),
                 max(a[0], b[0]) + (t if sy else 0), max(a[1], b[1]) + (t if sx else 0)],
                fill=ring_color)
        draw.ellipse([cx - 30 * u, cy - 30 * u, cx + 30 * u, cy + 30 * u], fill=dot_color)

    glow = Image.new("RGB", (S, S), (0, 0, 0))
    sight(ImageDraw.Draw(glow), amber, amber)
    glow = glow.filter(ImageFilter.GaussianBlur(26 * u))
    sky = ImageChops.add(sky, glow)
    sight(ImageDraw.Draw(sky), amber, white)

    # Standard macOS icon shape: 824 of 1024 wide, rounded, with transparent margin and soft shadow.
    inset, radius = 100 * u, 185 * u
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([inset, inset, S - inset, S - inset], radius=radius, fill=255)

    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [inset, inset + 14 * u, S - inset, S - inset + 14 * u], radius=radius, fill=(0, 0, 0, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(16 * u))

    # Hairline highlight around the edge
    body = sky.convert("RGBA")
    ImageDraw.Draw(body).rounded_rectangle(
        [inset + 2 * u, inset + 2 * u, S - inset - 2 * u, S - inset - 2 * u],
        radius=radius - 2 * u, outline=(255, 255, 255, 26), width=int(3 * u))
    body.putalpha(mask)
    return Image.alpha_composite(shadow, body)


def main():
    os.makedirs(OUT, exist_ok=True)
    icon = draw_icon()
    images = []
    for pts in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pts * scale
            name = f"icon_{pts}x{pts}@{scale}x.png"
            icon.resize((px, px), Image.LANCZOS).save(os.path.join(OUT, name))
            images.append({"idiom": "mac", "size": f"{pts}x{pts}", "scale": f"{scale}x", "filename": name})
    info = {"author": "xcode", "version": 1}
    with open(os.path.join(OUT, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": info}, f, indent=2)
    with open(os.path.join(OUT, "..", "Contents.json"), "w") as f:
        json.dump({"info": info}, f, indent=2)


if __name__ == "__main__":
    main()
