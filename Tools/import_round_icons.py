#!/usr/bin/env python3
"""Imports SYLVARA's three special-round icons (art/sylvara-round-icons/holo.png, drawn by Ideogram: MK-Ultra, Mend and
Surge side by side on black) into Assets/icons as round_ultra, round_mend and round_surge, for `drawRoundIcon`.

Each third keeps its biggest piece filled in (the hexagon, with the symbol inside it; the chevrons either side are dropped, as
they only shrink the symbol at HUD size). Black becomes clear: alpha is how bright a pixel is, the colour unmultiplied.
The entries are merged into index.json beside import_icons.py's, which leaves names starting round_ alone.

  /usr/bin/python3 Tools/import_round_icons.py   (Pillow, numpy and scipy, as for import_icons.py)
"""
import json, os
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "art", "sylvara-round-icons", "holo.png")
OUT = os.path.join(ROOT, "Assets", "icons")
NAMES = ["round_ultra", "round_mend", "round_surge"]
SIDE = 192

rgb = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
h, w, _ = rgb.shape
index_path = os.path.join(OUT, "index.json")
index = json.load(open(index_path)) if os.path.exists(index_path) else {}
for i, name in enumerate(NAMES):
    part = rgb[:, i * w // 3:(i + 1) * w // 3]
    bright = part.max(axis=2)
    drawn = bright > 40
    labels, n = ndimage.label(ndimage.binary_dilation(drawn, iterations=3))
    sizes = ndimage.sum(drawn, labels, range(1, n + 1))
    sl = ndimage.find_objects(labels)[int(np.argmax(sizes))]
    pad = 6
    y0, y1 = max(sl[0].start - pad, 0), min(sl[0].stop + pad, h)
    x0, x1 = max(sl[1].start - pad, 0), min(sl[1].stop + pad, part.shape[1])
    crop, b = part[y0:y1, x0:x1], bright[y0:y1, x0:x1]
    # The hexagon filled in: it and the symbol it frames (a separate piece), not the chevrons beside it.
    keep = ndimage.binary_fill_holes(labels[y0:y1, x0:x1] == int(np.argmax(sizes)) + 1)
    peak = float(np.percentile(b[b > 40], 90))
    a = np.clip((b - 12) / max(peak - 12, 1), 0, 1) * keep
    col = np.clip(crop / np.maximum(b, 1)[..., None] * peak, 0, 255)
    out = np.dstack([col, a * 255]).round().astype(np.uint8)
    img = Image.fromarray(out)
    s = SIDE / max(img.size)
    img = img.resize((round(img.width * s), round(img.height * s)), Image.Resampling.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"), optimize=True)
    index[name] = {"w": img.width, "h": img.height, "tint": False}
with open(index_path, "w") as fp:
    json.dump(dict(sorted(index.items())), fp, indent=1)
print("import_round_icons:", {n: (index[n]["w"], index[n]["h"]) for n in NAMES})
