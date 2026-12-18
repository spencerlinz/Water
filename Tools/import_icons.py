#!/usr/bin/env python3
"""Imports Grok Bot's inventory icons (art/inventory-icons/out) into Assets/icons for the game (`Engine/Icons.swift`).

The style picked at the brief's first STOP decides the recipe for the whole set, read off reference/style_anchor.png:
  - a black silhouette (no colour in it): each picture becomes a mask, white with its coverage in alpha, which the game
    draws in the colour of the thing it stands for (light rounds amber, heavy green, ...): "tint": true;
  - a picture in colour: a sticker cut. The white paper is flood-filled in from the edges and made clear, and so is paper
    showing through small holes (a trigger guard, a pull ring); everything else stays solid (big pale parts inside the
    drawing too), and only the outline is softened: "tint": false.
Each is trimmed to the object plus a small pad, its long side capped, and written as PNG; index.json lists
{"name": {"w", "h", "tint"}}. For each name it takes the first attempt, or the `_vN` named in PICK.

Re-runnable. From the repo root:
  /usr/bin/python3 Tools/import_icons.py [--src art/inventory-icons] [--out Assets/icons] [--style auto|ink|color]
Needs Pillow, numpy and scipy (the system python3 has them, in its user packages, so no -I).
"""
import argparse, json, os, re, sys
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Attempts chosen over the first, by name: {"frag": "frag_v2"}.
PICK = {"plate_1": "plate_1_v2"}
FOLDERS = ["items", "guns"]
MAX_SIDE = 384


def is_ink(path):
    """Whether a picture is a black silhouette on white: next to no colour anywhere in it."""
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    drawn = rgb.min(axis=2) < 200
    if not drawn.any():
        return True
    spread = (rgb.max(axis=2) - rgb.min(axis=2))[drawn]
    return float(np.percentile(spread, 95)) < 24


def ink_mask(rgb, floor=0.06):
    gray = rgb.mean(axis=2)
    hi, lo = gray[gray > 200], gray[gray < 128]
    bg = float(np.median(hi)) if hi.size else 255.0
    ref = float(np.clip(np.percentile(lo, 5), 0, 90)) if lo.size else 20.0
    a = np.clip((bg - gray) / max(bg - ref, 1.0), 0.0, 1.0) ** 0.8
    a[a < floor] = 0.0
    out = np.full(gray.shape + (4,), 255, np.uint8)
    out[..., 3] = np.clip(np.rint(a * 255), 0, 255).astype(np.uint8)
    return out


def dilate(m):
    o = m.copy()
    o[1:] |= m[:-1]; o[:-1] |= m[1:]; o[:, 1:] |= m[:, :-1]; o[:, :-1] |= m[:, 1:]
    return o


def sticker(rgb, seed_d=8.0, grow_d=12.0, soft=48.0):
    h, w, _ = rgb.shape
    border = np.concatenate([rgb[:8].reshape(-1, 3), rgb[-8:].reshape(-1, 3), rgb[:, :8].reshape(-1, 3), rgb[:, -8:].reshape(-1, 3)])
    bg = np.median(border, axis=0).clip(200, 255)
    dist = (bg - rgb).max(axis=2).clip(0, 255)
    can = dist < grow_d
    edge0 = np.zeros((h, w), bool); edge0[0, :] = edge0[-1, :] = edge0[:, 0] = edge0[:, -1] = True
    bgm = edge0 & (dist < seed_d)
    while True:
        g = dilate(bgm) & can
        if (g == bgm).all():
            break
        bgm = g
    # Paper showing through holes in the drawing (inside a trigger guard, a pull ring, a handle, a chain loop) is paper
    # too: a pure white patch, not too big, ringed by the drawing's dark outline. A big white part (a med pack's case),
    # or a white highlight within a pale part, is the drawing's own, and stays.
    holes, n = ndimage.label((~bgm) & (dist < seed_d))
    drawn = float((~bgm).sum())
    for k, sl in enumerate(ndimage.find_objects(holes), start=1):
        if sl is None:
            continue
        y0, y1 = max(sl[0].start - 6, 0), min(sl[0].stop + 6, h)
        x0, x1 = max(sl[1].start - 6, 0), min(sl[1].stop + 6, w)
        m = holes[y0:y1, x0:x1] == k
        if m.sum() > drawn * 0.15:
            continue
        rim = ndimage.binary_dilation(m, iterations=5) & ~m
        if rim.any() and float(np.median(dist[y0:y1, x0:x1][rim])) > 60:
            bgm[y0:y1, x0:x1] |= m
    alpha = np.where(bgm, 0.0, 1.0)
    edge = (~bgm) & dilate(bgm)
    alpha = np.where(edge, np.clip(dist / soft, 0, 1), alpha)
    a = alpha[..., None]
    with np.errstate(divide="ignore", invalid="ignore"):
        color = np.where(edge[..., None] & (a > 0), (rgb - (1 - a) * bg) / a, rgb)
    out = np.zeros((h, w, 4), np.uint8)
    out[..., :3] = np.clip(np.rint(color), 0, 255)
    out[..., 3] = np.clip(np.rint(alpha * 255), 0, 255)
    return out


def trim(rgba, pad=0.04):
    ys, xs = np.nonzero(rgba[..., 3] > 25)
    if not len(xs):
        return rgba
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    px, py = int((x1 - x0) * pad) + 2, int((y1 - y0) * pad) + 2
    h, w = rgba.shape[:2]
    return rgba[max(0, y0 - py):min(h, y1 + py), max(0, x0 - px):min(w, x1 + px)]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(ROOT, "art", "inventory-icons"))
    ap.add_argument("--out", default=os.path.join(ROOT, "Assets", "icons"))
    ap.add_argument("--style", default="auto", choices=["auto", "ink", "color"])
    a = ap.parse_args()
    anchor = os.path.join(a.src, "reference", "style_anchor.png")
    if a.style == "auto":
        if not os.path.exists(anchor):
            sys.exit(f"no {anchor} yet: pick a style first (or pass --style)")
        ink = is_ink(anchor)
    else:
        ink = a.style == "ink"
    os.makedirs(a.out, exist_ok=True)
    index = {}
    for folder in FOLDERS:
        d = os.path.join(a.src, "out", folder)
        if not os.path.isdir(d):
            continue
        names = sorted({re.sub(r"_v\d+$", "", os.path.splitext(f)[0]) for f in os.listdir(d) if f.lower().endswith((".png", ".jpg", ".jpeg"))})
        for name in names:
            path = next((os.path.join(d, PICK.get(name, name) + e) for e in (".png", ".jpg", ".jpeg") if os.path.exists(os.path.join(d, PICK.get(name, name) + e))), None)
            if path is None:
                continue
            rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
            img = Image.fromarray(trim(ink_mask(rgb) if ink else sticker(rgb)))
            if max(img.size) > MAX_SIDE:
                s = MAX_SIDE / max(img.size)
                img = img.resize((max(1, round(img.width * s)), max(1, round(img.height * s))), Image.Resampling.LANCZOS)
            img.save(os.path.join(a.out, name + ".png"), optimize=True)
            index[name] = {"w": img.width, "h": img.height, "tint": ink}
    # Icons this script made before that are no longer in the set go (only those its last index.json listed). SYLVARA's
    # round icons (round_*) are Tools/import_round_icons.py's, RAIJIN's (raijin_*) Tools/import_raijin_icons.py's and PHASM's
    # (phasm_*) Tools/import_phasm_icons.py's, and stay.
    old_index = os.path.join(a.out, "index.json")
    if os.path.exists(old_index):
        for name, entry in json.load(open(old_index)).items():
            f = os.path.join(a.out, name + ".png")
            if name.startswith(("round_", "raijin_", "phasm_")):
                index[name] = entry
            elif name not in index and os.path.exists(f):
                os.remove(f)
    with open(os.path.join(a.out, "index.json"), "w") as fp:
        json.dump(dict(sorted(index.items())), fp, indent=1)
    print(f"import_icons: {len(index)} icons ({'masks' if ink else 'colour'}) in {a.out}")


if __name__ == "__main__":
    main()
