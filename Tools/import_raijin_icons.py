#!/usr/bin/env python3
"""Imports RAIJIN's five ability / upgrade icons into Assets/icons as raijin_core, raijin_armor, raijin_combo,
raijin_blade and raijin_stab. The art is one Ideogram strip (five icons side by side on black, in that order), from the
RAIJIN icon job in the Strike art folder, holo style (Strike/art/raijin-icons, made with the ideogram-ui skill).

Each fifth keeps its biggest piece with its holes filled, plus any other piece at least KEEP_FRAC of its size (so a
blade beside its motion arcs, or drops beside a spiral, stay; specks and glow dust go). Black becomes clear: alpha is how
bright a pixel is, the colour unmultiplied, as in import_round_icons.py. The entries are merged into index.json.

Tools/import_icons.py spares raijin_* (and round_*) when it clears out icons it no longer makes.

  /usr/bin/python3 Tools/import_raijin_icons.py [STRIP.png]   (Pillow, numpy and scipy, as for import_icons.py)
"""
import json, os, sys
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PICK = "s04_holo_a1.png"  # the holo style, the user's pick of the ten (2026-12-17)
CANDIDATES = [os.path.join(ROOT, "art", "raijin-icons", PICK),
              os.path.expanduser("~/Xcode Projects/Strike/art/raijin-icons/out/" + PICK)]
SRC = sys.argv[1] if len(sys.argv) > 1 else next((p for p in CANDIDATES if os.path.exists(p)), CANDIDATES[-1])
OUT = os.path.join(ROOT, "Assets", "icons")
NAMES = ["raijin_core", "raijin_armor", "raijin_combo", "raijin_blade", "raijin_stab"]
SIDE = 192
FLOOR = 40
KEEP_FRAC = 0.01

rgb = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
h, w, _ = rgb.shape
index_path = os.path.join(OUT, "index.json")
index = json.load(open(index_path)) if os.path.exists(index_path) else {}
for i, name in enumerate(NAMES):
    part = rgb[:, i * w // len(NAMES):(i + 1) * w // len(NAMES)]
    bright = part.max(axis=2)
    drawn = bright > FLOOR
    labels, n = ndimage.label(ndimage.binary_dilation(drawn, iterations=3))
    sizes = ndimage.sum(drawn, labels, range(1, n + 1))
    big = sizes.max()
    keep_full = ndimage.binary_fill_holes(np.isin(labels, [k + 1 for k in range(n) if sizes[k] >= KEEP_FRAC * big]))
    ys, xs = np.nonzero(keep_full)
    pad = 6
    y0, y1 = max(ys.min() - pad, 0), min(ys.max() + 1 + pad, h)
    x0, x1 = max(xs.min() - pad, 0), min(xs.max() + 1 + pad, part.shape[1])
    crop, b, keep = part[y0:y1, x0:x1], bright[y0:y1, x0:x1], keep_full[y0:y1, x0:x1]
    peak = float(np.percentile(b[b > FLOOR], 90))
    a = np.clip((b - 12) / max(peak - 12, 1), 0, 1) * keep
    col = np.clip(crop / np.maximum(b, 1)[..., None] * peak, 0, 255)
    img = Image.fromarray(np.dstack([col, a * 255]).round().astype(np.uint8))
    s = SIDE / max(img.size)
    img = img.resize((max(1, round(img.width * s)), max(1, round(img.height * s))), Image.Resampling.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"), optimize=True)
    index[name] = {"w": img.width, "h": img.height, "tint": False}
with open(index_path, "w") as fp:
    json.dump(dict(sorted(index.items())), fp, indent=1)
print("import_raijin_icons:", SRC, {n: (index[n]["w"], index[n]["h"]) for n in NAMES})
