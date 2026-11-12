#!/usr/bin/env python3
"""Imports Grok's wall art (art/austin-wall-art/out) into Assets/art for the game.

For each subject in the brief it takes the attempt marked best: a `_v2` (or later) only when it's listed in PICK,
otherwise the first. Writes one JPEG per picture (long side 1024) and Assets/art/index.json:
[{"id": "mural_01_bats_bridge", "kind": "mural", "aspect": 1.78}, ...] in a fixed order (the texture array's layers).
Re-runnable; run with python3 -I Tools/import_wall_art.py from the repo root.
"""
import json, os, re, sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "art", "austin-wall-art", "out")
DST = os.path.join(ROOT, "Assets", "art")
# Attempts chosen over the first (from out/DONE.md and a look at the contact sheets).
PICK = {"sign_02_taco": "sign_02_taco_v2", "poster_10_accordion": "poster_10_accordion_v2"}
KINDS = [("murals", "mural"), ("posters", "poster"), ("billboards", "billboard"), ("signs", "sign")]

os.makedirs(DST, exist_ok=True)
index = []
for folder, kind in KINDS:
    d = os.path.join(SRC, folder)
    if not os.path.isdir(d):
        continue
    bases = sorted({re.sub(r"_v\d+$", "", os.path.splitext(f)[0]) for f in os.listdir(d) if f.endswith(".png")})
    for base in bases:
        name = PICK.get(base, base)
        path = os.path.join(d, name + ".png")
        if not os.path.exists(path):
            path = os.path.join(d, base + ".png")
        im = Image.open(path).convert("RGB")
        w, h = im.size
        s = 1024 / max(w, h)
        if s < 1:
            im = im.resize((round(w * s), round(h * s)), Image.LANCZOS)
        im.save(os.path.join(DST, base + ".jpg"), quality=90)
        index.append({"id": base, "kind": kind, "aspect": round(w / h, 3)})
with open(os.path.join(DST, "index.json"), "w") as f:
    json.dump(index, f, indent=1)
print(f"{len(index)} pictures -> {DST}")
