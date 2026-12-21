#!/usr/bin/env python3
"""Generates the game's trees and the textures they and the grass are drawn with: Austin's (live oak, cedar elm, pecan, Ashe
juniper, crepe myrtle, three of each; bald cypress and fan palm), the team maps' (spruce, pine, birch, oak, olive, Italian
cypress, in place of the simple models of the same names in Assets/models) and the small ones decorators stand in pavements
and pots. Every one at two levels of detail (the far level, an impostor, is drawn by the game from the near one at launch:
`TreeImpostors` in Engine/Grove.swift).

How a tree is made:
- Its skeleton is grown by space colonisation: thousands of points fill the species' crown (a low, wide dome for a
  live oak, a tall oval for a pecan...), and branches grow from the trunk toward them, a short step at a time, until every
  point is reached. Limbs come out gnarled where the points pull them about, as real ones are, and the crown fills the
  shape it was given. A spruce, an Italian cypress and a palm are built by rule instead.
- Branch thickness follows the pipe model (the area of a limb is the sum of its branches'), tubes are wrapped in
  scanned bark from ambientCG.
- Leaves are alpha-cut cards, each a spray modelled and rendered by `render_tree_sprays.py`: scanned leaves (ambientCG
  LeafSet009, 010, 030) set on forking twigs, or needles, scales and fans modelled one by one. Card normals are bent out from
  the crown's middle, so a crown is lit as one mass and not as a heap of flat cards; each card's sky light is how many
  others hang over it and how deep in the crown it is.
- Wind weights go into each vertex (`veglib.py`): branches sway more the further out they are; leaf cards flutter.
- The far version keeps the limbs, drops the twigs, and keeps a third of the leaf cards, each made larger.

What is bumped into and shot is not made here: a city tree's trunk is Assets/vegetation/collision/ (`freeze_trunks.py`), a
team map's its old model. New trunks stand on the same lines, so keep the seeds, `trunks`, `trunk_r` and `flare`.

Also writes the grass and weed cards when asked for "grass" (ambientCG Foliage001/003/006/007/008 and Poly Haven's
dandelion), and Assets/vegetation/trees.json, which lists what was built. `build_veg_scans.py` adds the shrubs, weeds and
rocks to scans.json.

Usage, in turn (the middle one in Blender; <work> is any empty folder):
  python3 -I Tools/build_austin_trees.py <project root> --cuts <work>
  blender -b -P Tools/render_tree_sprays.py -- <work> [spray ...]
  python3 -I Tools/build_austin_trees.py <project root> --work <work> [species, prop or spray ...]
Needs numpy and Pillow; reads the ambientCG zips in Tools/raw (or the main checkout's, SLIPSTREAM_RAW). Original work, CC0.
"""
import json
import math
import os
import random
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.abspath(sys.argv[1])
sys.path.insert(0, os.path.join(ROOT, "Tools"))
import veglib as vl  # noqa: E402

RAW = vl.raw_dir(ROOT)
OUT = os.path.join(ROOT, "Assets", "vegetation")
TEX = os.path.join(OUT, "textures")
TREES = os.path.join(OUT, "trees")
os.makedirs(TEX, exist_ok=True)
os.makedirs(TREES, exist_ok=True)
CELL = 512        # one spray in the leaf atlas; the atlas is 2 x 2 of them


# =============================================================================================== leaves

class Leaf:
    """One scanned leaf, tip up, stem at the bottom middle: colour, alpha and a tangent-space normal (-1..1)."""

    def __init__(self, rgb, a, n):
        self.rgb, self.a, self.n = rgb, a, n


def label_components(mask):
    """Connected pieces of a small boolean mask, by flood fill: list of (ys, xs)."""
    h, w = mask.shape
    seen = np.zeros_like(mask, bool)
    out = []
    for y0 in range(h):
        for x0 in range(w):
            if not mask[y0, x0] or seen[y0, x0]:
                continue
            stack = [(y0, x0)]
            seen[y0, x0] = True
            ys, xs = [], []
            while stack:
                y, x = stack.pop()
                ys.append(y)
                xs.append(x)
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and mask[yy, xx] and not seen[yy, xx]:
                        seen[yy, xx] = True
                        stack.append((yy, xx))
            out.append((np.array(ys), np.array(xs)))
    return out


def rotate_leaf(rgb, a, n, angle_deg):
    """Rotates a leaf's pictures by an angle (counter-clockwise), turning its normals with it."""
    def rot(img, resample):
        return img.rotate(angle_deg, resample=resample, expand=True)
    R = vl.to_f(rot(vl.to_img(rgb), Image.BICUBIC))
    A = vl.to_f(rot(vl.to_img(a), Image.BICUBIC))
    nn = vl.to_f(rot(vl.to_img(n * 0.5 + 0.5), Image.BILINEAR)) * 2 - 1
    t = math.radians(angle_deg)
    # Image y runs down, so a counter-clockwise turn on screen turns (x, -y) by +t.
    c, s = math.cos(t), math.sin(t)
    x, y = nn[..., 0], -nn[..., 1]
    nx, ny = c * x - s * y, s * x + c * y
    N = np.stack([nx, -ny, nn[..., 2]], -1)
    return R, A, N


def extract_leaves(asset, max_leaves=12):
    """Cuts each leaf out of an ambientCG leaf set and stands it tip up (by its long axis; the stem end is the one that
    narrows to a thread)."""
    color = vl.to_f(vl.acg_image(RAW, asset, "Color"))
    alpha = vl.to_f(vl.acg_image(RAW, asset, "Opacity", "L"))
    normal = vl.to_f(vl.acg_image(RAW, asset, "NormalGL")) * 2 - 1
    H, W = alpha.shape
    small = np.asarray(vl.to_img(alpha).resize((W // 8, H // 8), Image.BILINEAR)) > 100
    leaves = []
    for ys, xs in label_components(small):
        if len(ys) < 60:
            continue
        y0, y1 = max(0, ys.min() * 8 - 12), min(H, ys.max() * 8 + 20)
        x0, x1 = max(0, xs.min() * 8 - 12), min(W, xs.max() * 8 + 20)
        a = alpha[y0:y1, x0:x1].copy()
        rgb, n = color[y0:y1, x0:x1], normal[y0:y1, x0:x1]
        py, px = np.nonzero(a > 0.5)
        if len(py) < 200:
            continue
        pts = np.stack([px - px.mean(), py - py.mean()], 1)
        ev, evec = np.linalg.eigh(pts.T @ pts)
        axis = evec[:, 1]
        proj = pts @ axis
        lo, hi = proj.min(), proj.max()
        # Width of the leaf near each end: the narrower end is the stem.
        perp = pts @ np.array([-axis[1], axis[0]])
        span = hi - lo
        w_lo = np.ptp(perp[proj < lo + span * 0.12]) if (proj < lo + span * 0.12).sum() > 3 else 0
        w_hi = np.ptp(perp[proj > hi - span * 0.12]) if (proj > hi - span * 0.12).sum() > 3 else 0
        tip = axis if w_lo < w_hi else -axis   # from the stem toward the tip, image coordinates
        # Turn the leaf so the tip points up (image -y).
        ang = math.degrees(math.atan2(tip[1], tip[0]))     # angle of tip in image coords (y down)
        rot = -(ang + 90)                                  # bring it to -90 (up)
        R, A, N = rotate_leaf(rgb, a, n, -rot)
        ys2, xs2 = np.nonzero(A > 0.4)
        if len(ys2) == 0:
            continue
        R, A, N = (q[ys2.min():ys2.max() + 1, xs2.min():xs2.max() + 1] for q in (R, A, N))
        leaves.append(Leaf(R, A, N))
        if len(leaves) >= max_leaves:
            break
    return leaves


def recolor(rgb, target, keep=0.55, bright=1.0, alpha=None):
    """Moves a leaf's colour toward a target (sRGB 0..1), keeping its own light and dark (measured over the leaf only,
    not the empty picture round it)."""
    lum = rgb @ np.array([0.3, 0.59, 0.11])
    m = (alpha > 0.5) if alpha is not None else (lum > 0.02)
    if m.sum() < 4:
        m = np.ones_like(lum, bool)
    ref = max(float(np.median(lum[m])), 0.05)
    mean = np.maximum(rgb[m].mean(0), 0.05)
    detail = np.clip(lum / ref, 0, 2.2)[..., None]
    tgt = np.asarray(target)[None, None, :]
    own = np.clip(rgb / mean, 0, 2.2) * tgt
    return np.clip((tgt * detail * (1 - keep) + own * keep) * bright, 0, 1)


class Canvas:
    """A spray being painted: colour, alpha, normal (-1..1), and how a leaf is laid on it."""

    def __init__(self, size=CELL):
        self.s = size
        self.rgb = np.zeros((size, size, 3), np.float32)
        self.a = np.zeros((size, size), np.float32)
        self.n = np.zeros((size, size, 3), np.float32)
        self.n[..., 2] = 1

    def paste(self, rgb, a, n, cx, cy, shadow=0.28):
        """Lays a picture over the spray with its top-left at the centre minus half its size. Leaves under it get a
        little of its shade."""
        h, w = a.shape
        x0, y0 = int(round(cx - w / 2)), int(round(cy - h / 2))
        X0, Y0, X1, Y1 = max(0, x0), max(0, y0), min(self.s, x0 + w), min(self.s, y0 + h)
        if X1 <= X0 or Y1 <= Y0:
            return
        sa = a[Y0 - y0:Y1 - y0, X0 - x0:X1 - x0]
        if shadow > 0:
            # A soft shade cast down and right onto what is already there.
            sh = np.zeros_like(self.a)
            sh[Y0:Y1, X0:X1] = sa
            sh = vl.blur(np.roll(sh, (5, 4), (0, 1)), 5)
            self.rgb *= (1 - shadow * sh)[..., None]
        k = sa[..., None]
        self.rgb[Y0:Y1, X0:X1] = rgb[Y0 - y0:Y1 - y0, X0 - x0:X1 - x0] * k + self.rgb[Y0:Y1, X0:X1] * (1 - k)
        self.n[Y0:Y1, X0:X1] = n[Y0 - y0:Y1 - y0, X0 - x0:X1 - x0] * k + self.n[Y0:Y1, X0:X1] * (1 - k)
        self.a[Y0:Y1, X0:X1] = np.maximum(self.a[Y0:Y1, X0:X1], sa)

    def stroke(self, pts, widths, color, nz_bulge=0.5):
        """A twig: a tapering line through points (pixels), round in its normal map."""
        img = Image.new("L", (self.s * 2, self.s * 2), 0)
        d = ImageDraw.Draw(img)
        for (p, q), w in zip(zip(pts[:-1], pts[1:]), widths):
            d.line([(p[0] * 2, p[1] * 2), (q[0] * 2, q[1] * 2)], fill=255, width=max(1, int(w * 2)))
            r = w
            d.ellipse([q[0] * 2 - r, q[1] * 2 - r, q[0] * 2 + r, q[1] * 2 + r], fill=255)
        m = vl.to_f(img.resize((self.s, self.s), Image.LANCZOS))
        k = m[..., None]
        col = np.asarray(color, np.float32)
        self.rgb = col * k * (0.75 + 0.25 * np.random.rand(*m.shape, 1)) + self.rgb * (1 - k)
        self.a = np.maximum(self.a, m)
        # A twig is round: its normal leans to either side across it.
        gx = np.gradient(vl.blur(m, 2), axis=1)
        gy = np.gradient(vl.blur(m, 2), axis=0)
        nn = np.stack([-gx * 6, gy * 6, np.ones_like(m)], -1)
        nn /= np.linalg.norm(nn, axis=-1, keepdims=True)
        self.n = nn * k + self.n * (1 - k)


def leaf_variant(leaf, length_px, stretch=1.0, angle=0.0, target=None, keep=0.55, bright=1.0, flip=False):
    """A leaf scaled to a length in pixels (narrowed by `stretch` > 1), recoloured and turned (degrees, ccw)."""
    h, w = leaf.a.shape
    s = length_px / h
    nw, nh = max(2, int(w * s / stretch)), max(2, int(length_px))
    def rs(x, m=Image.BILINEAR):
        return vl.to_f(vl.to_img(x).resize((nw, nh), m))
    rgb, a = rs(leaf.rgb, Image.LANCZOS), rs(leaf.a, Image.LANCZOS)
    n = rs(leaf.n * 0.5 + 0.5) * 2 - 1
    if flip:
        rgb, a, n = rgb[:, ::-1], a[:, ::-1], n[:, ::-1] * np.array([-1, 1, 1])
    if target is not None:
        rgb = recolor(rgb, target, keep, bright, a)
    # Pad so a turn doesn't clip the stem's end, then turn about the stem's foot.
    pad = nh
    big = lambda x, fill: np.pad(x, ((pad, pad), (pad, pad)) + ((0, 0),) * (x.ndim - 2), constant_values=fill)
    rgb, a, n = big(rgb, 0), big(a, 0), big(n, 0)
    n[..., 2][a == 0] = 1
    R, A, N = rotate_leaf(rgb, a, n, angle)
    return R, A, N


def place_leaf(cv, leaf_rgb_a_n, foot, angle_deg, length_px):
    """Pastes a turned leaf so the foot of its stem (the bottom middle before turning) sits at `foot`."""
    R, A, N = leaf_rgb_a_n
    h, w = A.shape
    # The leaf's centre was its stem foot + half its length up, before turning about the picture's middle; the
    # stem foot was length/2 below the middle. After turning by angle, the foot is at middle + rot(0, +L/2).
    t = math.radians(angle_deg)
    fx, fy = -math.sin(t) * length_px / 2, math.cos(t) * length_px / 2   # image coords (y down), ccw turn
    cx, cy = foot[0] - fx, foot[1] - fy
    cv.paste(R, A, N, cx, cy)


def curve(p0, p1, bend, n=12, rng=None):
    """Points along a gently bent line from p0 to p1 (pixels)."""
    p0, p1 = np.array(p0, float), np.array(p1, float)
    d = p1 - p0
    perp = np.array([-d[1], d[0]]) / max(np.linalg.norm(d), 1e-6)
    pts = []
    for i in range(n + 1):
        t = i / n
        q = p0 + d * t + perp * bend * math.sin(math.pi * t) * np.linalg.norm(d)
        if rng is not None and 0 < i < n:
            q += rng.normal(0, 1.2, 2)
        pts.append(q)
    return pts


def twig_spray(leaves, rng, n_leaves, leaf_len, stretch, target, keep, twig_color, spread=55, bright=1.0, fork=True,
               flowers=None):
    """A twig rising up the card that fans out into side shoots, each with leaves on short stalks to either side, so the
    spray fills most of the card."""
    cv = Canvas()
    s = CELL
    main = (np.array([s * 0.5, s * 0.99]), np.array([s * 0.5 + rng.uniform(-50, 50), s * 0.05]), 1.0)
    shoots = [main]
    if fork:
        n_side = rng.integers(4, 7)
        for k in range(n_side):
            t = 0.18 + 0.62 * (k + rng.uniform(0, 0.8)) / n_side
            base = main[0] + (main[1] - main[0]) * t
            side = -1 if k % 2 == 0 else 1
            reach = rng.uniform(150, 230) * (1.15 - 0.5 * t)
            up = rng.uniform(0.55, 1.1)
            tip = base + vl.normalize(np.array([side * 1.0, -up]))[:2] * reach
            tip = np.clip(tip, 18, s - 18)
            shoots.append((base, tip, 0.7))
            # A shoot off the shoot, now and then.
            if rng.random() < 0.45:
                b2 = base + (tip - base) * rng.uniform(0.4, 0.6)
                t2 = np.clip(b2 + vl.normalize(np.array([side * 0.4, -1.0]))[:2] * reach * 0.45, 18, s - 18)
                shoots.append((b2, t2, 0.5))
    all_pts = []
    lengths = []
    for p0, p1, wgt in shoots:
        pts = curve(p0, p1, rng.uniform(-0.1, 0.1), rng=rng)
        widths = np.linspace(4.0 * wgt, 1.2, len(pts) - 1)
        cv.stroke(pts, widths, twig_color)
        all_pts.append((pts, wgt))
        lengths.append(np.linalg.norm(p1 - p0) * (0.6 if wgt == 1.0 else 1.0))
    prob = np.array(lengths) / sum(lengths)
    for i in range(n_leaves):
        si = rng.choice(len(all_pts), p=prob)
        pts, wgt = all_pts[si]
        t = rng.uniform(0.2 if si == 0 else 0.1, 1.0) ** 0.7
        k = min(len(pts) - 2, int(t * (len(pts) - 1)))
        p = pts[k] + (pts[k + 1] - pts[k]) * rng.random()
        d = pts[k + 1] - pts[k]
        stem_ang = math.degrees(math.atan2(-d[1], d[0])) - 90   # ccw from up
        side = 1 if i % 2 == 0 else -1
        ang = stem_ang + side * rng.uniform(spread * 0.5, spread * 1.2)
        if t > 0.93:
            ang = stem_ang + rng.uniform(-15, 15)
        L = leaf_len * rng.uniform(0.75, 1.15) * (0.8 + 0.2 * wgt) * (1.05 - 0.2 * t)
        lf = leaves[rng.integers(len(leaves))]
        place_leaf(cv, leaf_variant(lf, L, stretch, ang, target, keep, bright * rng.uniform(0.82, 1.12), flip=rng.random() < 0.5), p, ang, L)
    if flowers:
        flowers(cv, rng, all_pts[:3])
    return cv


def build_atlas(name, sprays, alpha_cut=0.5):
    """Four sprays into a 2 x 2 atlas: colour with alpha, and normals."""
    S = CELL * 2
    rgb = np.zeros((S, S, 3), np.float32)
    a = np.zeros((S, S), np.float32)
    n = np.zeros((S, S, 3), np.float32)
    for i, cv in enumerate(sprays[:4]):
        y, x = (i // 2) * CELL, (i % 2) * CELL
        rgb[y:y + CELL, x:x + CELL] = cv.rgb
        a[y:y + CELL, x:x + CELL] = cv.a
        n[y:y + CELL, x:x + CELL] = cv.n
    a = np.clip((a - 0.5) * 1.6 + 0.5, 0, 1)
    vl.save_rgba(os.path.join(TEX, f"leaf_{name}_diff.png"), rgb, a)
    nn = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
    nn[a < 0.05] = (0, 0, 1)
    vl.to_img(vl.to_f(Image.fromarray((np.clip(nn * 0.5 + 0.5, 0, 1) * 255).astype(np.uint8)).resize((S // 2, S // 2), Image.BILINEAR))).save(
        os.path.join(TEX, f"leaf_{name}_nor.png"))
    return f"../textures/leaf_{name}_diff.png", f"../textures/leaf_{name}_nor.png"


def rendered_atlas(work, name):
    """The four sprays `render_tree_sprays.py` rendered, as the atlas the game reads: 1024 square colour with its cut-out, on
    256 colours (a leaf has few), and 512 square normals. Returns the two uris."""
    c = vl.to_f(Image.open(os.path.join(work, f"{name}_colour.png")).convert("RGBA"))
    n = vl.to_f(Image.open(os.path.join(work, f"{name}_normal.png")).convert("RGBA"))
    rgb, a = c[..., :3], c[..., 3]
    # Colour spread out under the clear part, so that no smaller copy of the picture darkens at the leaves' edges.
    rgb = vl.dilate_rgb(rgb, a, passes=5)
    im = vl.to_img(np.concatenate([rgb, a[..., None]], -1), "RGBA").quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    im.save(os.path.join(TEX, f"leaf_{name}_diff.png"), optimize=True)
    m = n[..., :3] * 2 - 1
    m[a < 0.3] = (0, 0, 1)
    m[..., 2] = np.abs(m[..., 2]) + 0.15   # a card is seen from both sides: its leaves always look out of it
    m = vl.normalize(m)
    vl.to_img(m * 0.5 + 0.5).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, f"leaf_{name}_nor.jpg"), quality=88)
    # Where each spray's leaves are in its square: cards are cut to that, so nothing is drawn of the empty margin.
    boxes = []
    for k in range(4):
        y, x = (k // 2) * 512, (k % 2) * 512
        q = a[y:y + 512, x:x + 512] > 0.3
        xs, ys = np.nonzero(q.any(0))[0], np.nonzero(q.any(1))[0]
        boxes.append((xs[0] / 512, (xs[-1] + 1) / 512, 1 - ys[0] / 512))   # left, right, top (up from the foot)
    return f"../textures/leaf_{name}_diff.png", f"../textures/leaf_{name}_nor.jpg", boxes


def build_atlas(name, sprays, alpha_cut=0.5):
    """Four sprays into a 2 x 2 atlas: colour with alpha, and normals."""
    S = CELL * 2
    rgb = np.zeros((S, S, 3), np.float32)
    a = np.zeros((S, S), np.float32)
    n = np.zeros((S, S, 3), np.float32)
    for i, cv in enumerate(sprays[:4]):
        y, x = (i // 2) * CELL, (i % 2) * CELL
        rgb[y:y + CELL, x:x + CELL] = cv.rgb
        a[y:y + CELL, x:x + CELL] = cv.a
        n[y:y + CELL, x:x + CELL] = cv.n
    a = np.clip((a - 0.5) * 1.6 + 0.5, 0, 1)
    vl.save_rgba(os.path.join(TEX, f"leaf_{name}_diff.png"), rgb, a)
    nn = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
    nn[a < 0.05] = (0, 0, 1)
    vl.to_img(vl.to_f(Image.fromarray((np.clip(nn * 0.5 + 0.5, 0, 1) * 255).astype(np.uint8)).resize((S // 2, S // 2), Image.BILINEAR))).save(
        os.path.join(TEX, f"leaf_{name}_nor.png"))
    return f"../textures/leaf_{name}_diff.png", f"../textures/leaf_{name}_nor.png"


def write_cuts(work):
    """The scanned leaves cut out and stood tip up in one picture for `render_tree_sprays.py`: their light and dark about a
    middle grey (the spray gives them their colour), with where each one is."""
    os.makedirs(work, exist_ok=True)
    G, n = 256, 8
    rgb = np.zeros((G * n, G * n, 3), np.float32)
    al = np.zeros((G * n, G * n), np.float32)
    places, i = {}, 0
    for asset, hue in (("LeafSet009", 0.45), ("LeafSet010", 0.45), ("LeafSet030", 0.0)):
        places[asset] = []
        for lf in extract_leaves(asset):
            h, w = lf.a.shape
            k = (G - 12) / max(h, w)
            hh, ww = max(2, int(h * k)), max(2, int(w * k))
            c = vl.to_f(vl.to_img(lf.rgb).resize((ww, hh), Image.LANCZOS))
            a = vl.to_f(vl.to_img(lf.a).resize((ww, hh), Image.LANCZOS))
            c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
            m = a > 0.6
            lum = c @ np.array([0.3, 0.59, 0.11])
            grey = (lum / max(np.median(lum[m]), 1e-3))[..., None]
            own = c / np.maximum(c[m].mean(0), 1e-3)
            d = np.clip((grey * (1 - hue) + own * hue) ** 0.8 * 0.5, 0, 1)
            y, x = (i // n) * G + (G - hh) // 2, (i % n) * G + (G - ww) // 2
            rgb[y:y + hh, x:x + ww] = d
            al[y:y + hh, x:x + ww] = a
            S = G * n
            places[asset].append([x / S, 1 - (y + hh) / S, (x + ww) / S, 1 - y / S])
            i += 1
    rgb = vl.dilate_rgb(rgb, al)
    out = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.maximum(rgb, 1e-6) ** (1 / 2.4) - 0.055)
    vl.to_img(np.concatenate([out, al[..., None]], -1), "RGBA").save(os.path.join(work, "cuts.png"))
    json.dump(places, open(os.path.join(work, "cuts.json"), "w"))
    print("cut leaves:", {k: len(v) for k, v in places.items()})


def build_bark(name, asset, tint, contrast=1.0, size=1024):
    """A bark scan from ambientCG, tinted toward the species' colour; with its normal map."""
    c = vl.to_f(vl.acg_image(RAW, asset, "Color").resize((size, size), Image.LANCZOS))
    lum = c @ np.array([0.3, 0.59, 0.11])
    mean = float(lum.mean())
    detail = ((lum - mean) * contrast + mean)[..., None] / max(mean, 1e-3)
    out = np.clip(np.asarray(tint)[None, None, :] * detail * 0.7 + c * (np.asarray(tint) / np.maximum(c.reshape(-1, 3).mean(0), 1e-3)) * 0.3, 0, 1)
    vl.to_img(out).save(os.path.join(TEX, f"bark_{name}_diff.jpg"), quality=90)
    nrm = vl.acg_image(RAW, asset, "NormalGL").resize((size // 2, size // 2), Image.LANCZOS)
    nrm.save(os.path.join(TEX, f"bark_{name}_nor.jpg"), quality=92)
    return f"../textures/bark_{name}_diff.jpg", f"../textures/bark_{name}_nor.jpg"


# ======================================================================================== tree growing

class Species:
    def __init__(self, **kw):
        self.__dict__.update(kw)


def sample_crown(sp, rng, n):
    """Attraction points filling the species' crown, crowded toward its surface where the leaves are."""
    pts = []
    while len(pts) < n:
        u = rng.normal(size=3)
        u /= np.linalg.norm(u)
        r = rng.random() ** (1 / sp.shell)  # shell > 3: crowded to the surface
        p = u * r
        y = p[1]
        if sp.crown == "cone":
            # Height 0..1 up the cone; radius shrinks toward the top.
            h = rng.random() ** 0.85
            rr = (1 - h) ** sp.cone_power * (0.55 + 0.45 * rng.random() ** 0.3)
            a = rng.uniform(0, 2 * math.pi)
            q = np.array([math.cos(a) * rr * sp.R, sp.base + h * (sp.H - sp.base), math.sin(a) * rr * sp.R])
        else:
            q = np.array([p[0] * sp.R, sp.cy + y * sp.ry, p[2] * sp.R])
            if q[1] < sp.base:
                continue
            # A live oak's dome sags at its rim, nearly to the ground.
            if sp.rim_drop:
                hd = math.hypot(q[0], q[2]) / sp.R
                q[1] -= sp.rim_drop * hd ** 3
                if q[1] < sp.min_y:
                    continue
        # Lumpy crowns: some sectors pushed in or out.
        ang = math.atan2(q[2], q[0])
        bump = 1 + sp.lump * (math.sin(ang * 3 + sp.phase) * 0.6 + math.sin(ang * 5 + sp.phase * 2.3) * 0.4)
        q[0] *= bump
        q[2] *= bump
        pts.append(q)
    return np.array(pts)


def grow(sp, rng):
    """Space colonisation: returns node positions, parents and the root ids."""
    P = sample_crown(sp, rng, sp.points)
    pos, par = [], []

    def add(p, parent):
        pos.append(np.asarray(p, float))
        par.append(parent)
        return len(pos) - 1

    roots = []
    sp.line_nodes = 0
    if sp.line is not None:
        # A trunk whose line is given: stepped along it.
        L = np.asarray(sp.line, float)
        seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(L[:, :3], axis=0), axis=1))]
        for i, d in enumerate(np.linspace(0, seg[-1], max(3, int(seg[-1] / sp.D) + 1))):
            add([np.interp(d, seg, L[:, k]) for k in range(3)], i - 1)
        roots.append(0)
        sp.line_nodes = len(pos)
    # Trunks: straight-ish chains up to where the crown starts.
    for (bx, bz, lx, lz, top) in sp.trunks(rng) if sp.line is None else []:
        prev = add((bx, 0.0, bz), -1)
        roots.append(prev)
        steps = max(2, int(top / sp.D))
        lean = np.array([lx, 0, lz])
        for i in range(1, steps + 1):
            t = i / steps
            q = np.array([bx, top * t, bz]) + lean * top * t ** 1.3 + rng.normal(0, sp.D * 0.08, 3) * (t > 0.2)
            prev = add(q, prev)
    N = len(pos)
    alive = np.ones(len(P), bool)
    closest = np.full(len(P), -1)
    cdist = np.full(len(P), np.inf)
    posA = np.array(pos)

    def update(new_ids):
        nonlocal closest, cdist
        if not len(new_ids):
            return
        Q = posA[new_ids]
        idx = np.nonzero(alive)[0]
        if not len(idx):
            return
        d = np.linalg.norm(P[idx, None, :] - Q[None, :, :], axis=-1)
        k = d.argmin(1)
        dm = d[np.arange(len(idx)), k]
        better = dm < cdist[idx]
        closest[idx[better]] = np.array(new_ids)[k[better]]
        cdist[idx[better]] = dm[better]
        kill = dm < sp.dk
        alive[idx[kill]] = False

    update(list(range(N)))
    trop = np.array(sp.tropism, float)
    for it in range(sp.iters):
        act = alive & (cdist < sp.di)
        if not act.any():
            break
        nodes = closest[act]
        dirs = P[act] - posA[nodes]
        dirs /= np.maximum(np.linalg.norm(dirs, axis=1, keepdims=True), 1e-9)
        acc = np.zeros((len(posA), 3))
        cnt = np.zeros(len(posA))
        np.add.at(acc, nodes, dirs)
        np.add.at(cnt, nodes, 1)
        grow_ids = np.nonzero(cnt > 0)[0]
        new = []
        for g in grow_ids:
            v = acc[g] / cnt[g]
            if np.linalg.norm(v) < 0.15:
                v = v + rng.normal(0, 0.3, 3)
            pd = posA[g] - posA[par[g]] if par[g] >= 0 else np.array([0, 1.0, 0])
            pd /= max(np.linalg.norm(pd), 1e-9)
            v = vl.normalize(v) + trop + pd * sp.inertia + rng.normal(0, sp.wiggle, 3)
            v = vl.normalize(v)
            q = posA[g] + v * sp.D
            new.append(add(q, int(g)))
        posA = np.array(pos)
        cdist_before = cdist.copy()
        update(new)
        # A node that grew toward points it can't reach gets stuck; drop those points.
        if it % 8 == 7:
            stuck = alive & (cdist >= cdist_before - 1e-6) & (cdist < sp.dk * 1.6)
            alive[stuck] = False
    return np.array(pos), np.array(par), roots


def radii(pos, par, sp):
    """Pipe model: each node as thick as all that hangs from it, then scaled so the trunk is the size it should be."""
    n = len(pos)
    r = np.zeros(n)
    kids = [[] for _ in range(n)]
    for i in range(n):
        if par[i] >= 0:
            kids[par[i]].append(i)
    e = sp.pipe
    for i in range(n - 1, -1, -1):
        if not kids[i]:
            r[i] = 1.0
        else:
            r[i] = sum(r[k] ** e for k in kids[i]) ** (1 / e)
    base = max(r[i] for i in range(n) if par[i] < 0)
    twig = sp.twig_r
    g = math.log(sp.trunk_r / twig) / math.log(max(base, 1.0001))
    out = twig * r ** g
    return out, kids


def chains(pos, par, kids, r):
    """Cuts the tree into branches: each continues through its thickest child; the rest start new branches."""
    out = []
    roots = [i for i in range(len(pos)) if par[i] < 0]
    stack = [(rt, -1) for rt in roots]
    while stack:
        start, from_node = stack.pop()
        ch = ([from_node] if from_node >= 0 else []) + [start]
        cur = start
        while kids[cur]:
            ks = sorted(kids[cur], key=lambda k: -r[k])
            for k in ks[1:]:
                stack.append((k, cur))
            cur = ks[0]
            ch.append(cur)
        out.append(ch)
    return out


def depth_from_root(par):
    d = np.zeros(len(par))
    for i in range(len(par)):
        if par[i] >= 0:
            d[i] = d[par[i]] + 1
    return d


def tube(mb, mat, pts, rads, sides, ao, wind, phase, v0=0.0, bark_tile=0.75, flare=None):
    """A tapering tube along points (parallel-transported rings), its texture running up it."""
    pts = np.asarray(pts, float)
    m = len(pts)
    if m < 2:
        return
    T = np.gradient(pts, axis=0)
    T = vl.normalize(T)
    a, b = vl.frame_from(T[0])
    rings_a, rings_b = [a], [b]
    for i in range(1, m):
        # Parallel transport: carry the frame with as little twist as possible.
        a = a - T[i] * np.dot(a, T[i])
        a = vl.normalize(a)
        b = np.cross(T[i], a)
        rings_a.append(a)
        rings_b.append(b)
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
    circ = 2 * math.pi * max(rads[0], 0.02)
    ureps = max(1, round(circ / bark_tile))
    P, N, U, AO, W = [], [], [], [], []
    for i in range(m):
        for j in range(sides + 1):
            ang = 2 * math.pi * j / sides
            dvec = rings_a[i] * math.cos(ang) + rings_b[i] * math.sin(ang)
            rr = rads[i]
            if flare is not None:
                rr *= flare(pts[i][1], ang)
            P.append(pts[i] + dvec * rr)
            N.append(dvec)
            U.append((j / sides * ureps, (v0 + seg[i]) / bark_tile))
            AO.append(ao[i])
            W.append((wind[i], 0.0, phase))
    I = []
    s1 = sides + 1
    for i in range(m - 1):
        for j in range(sides):
            p, q = i * s1 + j, i * s1 + j + 1
            I += [p, p + s1, q, q, p + s1, q + s1]
    mb.add(mat, P, N, U, AO, W, I)


def smooth(pts, k=2):
    pts = np.asarray(pts, float).copy()
    for _ in range(k):
        if len(pts) < 3:
            break
        pts[1:-1] = pts[1:-1] * 0.5 + (pts[:-2] + pts[2:]) * 0.25
    return pts


def occlusion(points, occluders, cone=0.75, scale=22.0, floor=0.18):
    """Sky light at each point: fewer leaves overhead (within a cone up from it), more light."""
    out = np.empty(len(points))
    Q = occluders
    for s in range(0, len(points), 512):
        p = points[s:s + 512]
        dy = Q[None, :, 1] - p[:, None, 1]
        dh = np.hypot(Q[None, :, 0] - p[:, None, 0], Q[None, :, 2] - p[:, None, 2])
        above = (dy > 0.25) & (dh < dy * cone + 0.6)
        out[s:s + 512] = above.sum(1)
    return floor + (1 - floor) * np.exp(-out / scale)


class Cards:
    """Leaf cards gathered up: each a square of the atlas stood on its foot, bent along its length and folded down its
    middle, cut to where its spray is."""

    def __init__(self, boxes):
        self.boxes = boxes
        self.P, self.N, self.U, self.AO, self.W, self.I = [], [], [], [], [], []

    def add(self, foot, up, face, size, cell, ao, sway, phase, crown, ball=0.65, rows=1, bend=0.0, fold=0.2, wide=1.0, dark=0.72):
        """`face`: which way the card looks. `crown`: the way out of the crown from here, which its light follows by
        `ball`. `ao`: sky light at the card's tip; `dark` of that at its foot. `bend`: how far the tip falls (or rises)."""
        up = vl.normalize(up)
        side = np.cross(up, face)
        if np.linalg.norm(side) < 1e-3:
            side = vl.frame_from(up)[0]
        side = vl.normalize(side)
        look = np.cross(side, up)
        left, right, top = self.boxes[cell]
        u0, v0 = (cell % 2) * 0.5, (cell // 2) * 0.5
        xs = (left, 0.5, right)
        k0 = len(self.P)
        for i in range(rows + 1):
            t = i / rows
            h = top * t
            mid = foot + up * (h * size) + np.array([0, bend * size * t * t, 0])
            for j, x in enumerate(xs):
                off = (x - 0.5) * size * wide
                q = mid + side * off - look * (abs(off) * fold)
                # The light on a card turns a little from one edge to the other and from foot to tip, as round a bough.
                own = vl.normalize(look + side * (x - 0.5) * 1.3 + up * (t - 0.3) * 0.6)
                n = vl.normalize(own * (1 - ball) + crown * ball)
                self.P.append(q)
                self.N.append(n)
                self.U.append((u0 + x * 0.5, v0 + 0.5 - h * 0.5))
                self.AO.append(min(1.0, ao * (dark + (1 - dark) * t)))
                self.W.append((sway, t * (0.6 + 0.4 * abs(x - 0.5) * 2), phase))
        for i in range(rows):
            for j in range(2):
                a = k0 + i * 3 + j
                self.I += [a, a + 3, a + 1, a + 1, a + 3, a + 4]

    def into(self, mb):
        if self.P:
            mb.add("leaf", self.P, self.N, self.U, self.AO, self.W, self.I)


def finish(name, lods, leaf_mat, bark_mat, rough, translucency, t0, sheen=0.0, collision=None):
    mats = {
        "bark": {"kind": "bark", "color": bark_mat[0], "normal": bark_mat[1], "roughness": 0.9},
        "leaf": {"kind": "leaf", "color": leaf_mat[0], "normal": leaf_mat[1], "roughness": rough,
                 "translucency": translucency, "sheen": sheen, "alphaCutoff": 0.42},
    }
    for lod, mb in enumerate(lods):
        vl.write_gltf(os.path.join(TREES, f"{name}_lod{lod}.gltf"), mb, mats)
    P0 = np.concatenate([p for part in lods[0].parts.values() for p in part["P"]])
    lo, hi = P0.min(0), P0.max(0)
    tri = [{m: sum(len(i) for i in p["I"]) // 3 for m, p in mb.parts.items()} for mb in lods]
    print(f"  {name}: near {tri[0]}, far {tri[1]}, {hi[1]:.1f} m tall, {max(-lo[0], hi[0], -lo[2], hi[2]):.1f} m round, {time.time() - t0:.1f}s")
    out = {"name": name, "lod0": f"trees/{name}_lod0.gltf", "lod1": f"trees/{name}_lod1.gltf",
           "height": float(hi[1]), "radius": float(max(-lo[0], hi[0], -lo[2], hi[2]))}
    if collision:
        out["collision"] = f"collision/{collision}.gltf"
    return out


def build_tree(sp, name, seed, leaf_mat, bark_mat, collision=None):
    rng = np.random.default_rng(seed)
    sp = Species(**{**sp.__dict__, "phase": rng.uniform(0, 6.28)})
    t0 = time.time()
    pos, par, roots = grow(sp, rng)
    r, kids = radii(pos, par, sp)
    if sp.line is not None:
        # A trunk whose place and thickness are given: held to them, whatever hangs from it.
        L = np.asarray(sp.line, float)
        for i in range(sp.line_nodes):
            r[i] = np.interp(pos[i][1], L[:, 1], L[:, 3])
        for i in range(sp.line_nodes, len(pos)):
            r[i] = min(r[i], r[par[i]] * 0.92)
    depth = depth_from_root(par)
    reach = depth / max(depth.max(), 1)
    sway = np.clip(reach ** 1.6, 0, 1)
    crown_c = np.array([0.0, sp.cy if sp.crown != "cone" else sp.base + (sp.H - sp.base) * 0.4, 0.0])
    # Leaf cards: at twig ends and along the thinnest wood.
    tips = [i for i in range(len(pos)) if not kids[i]]
    tipset = set(tips)
    thin = [i for i in range(len(pos)) if kids[i] and r[i] < sp.leaf_r and rng.random() < sp.inner_leaves]
    cards = []
    for i in tips + thin:
        for _ in range(sp.cards_per_tip if i in tipset else 1):
            p = pos[i]
            d = p - pos[par[i]] if par[i] >= 0 else np.array([0, 1.0, 0])
            d = vl.normalize(d)
            out = vl.normalize((p - crown_c) * np.array([1, 0.6, 1]))
            up = vl.normalize(d * 0.55 + out * 0.45 + np.array([0, sp.card_lift, 0]) + rng.normal(0, 0.38, 3))
            size = sp.card * rng.uniform(0.78, 1.22)
            cards.append((p + rng.normal(0, sp.D * 0.35, 3) - up * size * 0.1, up, size, i))
    centers = np.array([c[0] + c[1] * c[2] * 0.5 for c in cards])
    leaf_ao = occlusion(centers, centers, scale=sp.ao_scale * len(centers) / 1100)
    # The outside of the crown sees more sky than its middle.
    rel = (centers - crown_c) / np.array([sp.R, max((sp.H - sp.base) * 0.5, 0.3), sp.R])
    outward = np.clip(np.linalg.norm(rel, axis=1), 0, 1.15)
    leaf_ao = np.clip(leaf_ao * (0.35 + 0.65 * outward ** 1.5), 0.16, 1.0)
    bark_ao_at = occlusion(pos, centers, scale=sp.ao_scale * 1.2 * len(centers) / 1100, floor=0.25)

    lods = []
    ch_all = chains(pos, par, kids, r)
    phases = {}
    for ch in ch_all:
        ph = phases.get(ch[0], None)
        ph = rng.random() if ph is None else (ph + rng.uniform(-0.08, 0.08)) % 1
        for k in ch:
            phases[k] = ph
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        for ch in ch_all:
            root = par[ch[0]] < 0
            lead = r[ch[0]] if root else r[ch[1]]
            if lead < (sp.min_wood if lod == 0 else sp.min_wood_far):
                continue
            idx = ch if (lod == 0 and lead > 0.07) else ch[::2] + ([ch[-1]] if len(ch) % 2 == 0 else [])
            pts = smooth(pos[idx], 2 if len(idx) > 3 else 0)
            rr = r[idx].copy()
            if not root:
                # A limb leaves its parent at its own thickness, a little swollen at the crotch: not at the parent's, which
                # stood out of the trunk as a sawn-off stub.
                rr[0] = min(r[ch[0]] * 0.9, lead * 1.35)
            r0 = rr[0]
            sides = 12 if r0 > 0.25 else 9 if r0 > 0.13 else 6 if r0 > 0.06 else 4 if r0 > 0.03 else 3
            if lod == 1:
                sides = max(3, sides // 2 + 1)
            flare = None
            if root and sp.flare > 0:
                fl = sp.flare
                flare = lambda y, ang, fl=fl: 1 + fl * math.exp(-max(y, 0) / 0.8) * (0.7 + 0.3 * math.cos(ang * 5))
            tube(mb, "bark", pts, rr, sides, bark_ao_at[idx], sway[idx], phases[ch[0]], flare=flare, bark_tile=sp.bark_tile)
        keep, grow_by = np.ones(len(cards), bool), 1.0
        if lod == 1:
            # Fewer, bigger cards.
            keep = rng.random(len(cards)) < sp.far_keep
            grow_by = 1.0 / math.sqrt(sp.far_keep) * 0.9
        cs = Cards(leaf_mat[2])
        for ci, (c, up, size, node) in enumerate(cards):
            if not keep[ci]:
                continue
            s = size * grow_by
            out = vl.normalize((c - crown_c) * np.array([1, 0.5, 1]) + np.array([0, 0.25, 0]) * sp.R)
            # Face the card outward and a little up, turned at random about its own length.
            side = np.cross(up, out)
            side = vl.normalize(side) if np.linalg.norm(side) > 1e-3 else vl.frame_from(up)[0]
            tw = rng.uniform(-1.0, 1.0)
            face = np.cross(vl.normalize(side * math.cos(tw) + np.cross(up, side) * math.sin(tw)), up)
            if np.dot(face, out) < 0:
                face = -face
            sph = vl.normalize((centers[ci] - crown_c) / np.array([sp.R, sp.ry, sp.R]) + np.array([0, 0.2, 0]))
            cs.add(c, up, face, s, int(rng.integers(4)), leaf_ao[ci], sway[node], phases.get(node, 0.0), sph,
                   ball=1 - sp.card_normal, fold=0.22, wide=sp.card_aspect, bend=sp.card_bend * rng.uniform(0.5, 1.3))
        cs.into(mb)
        lods.append(mb)
    return finish(name, lods, leaf_mat, bark_mat, sp.leaf_rough, sp.translucency, t0, sp.sheen, collision)


def old_line(model, upto, step=0.25):
    """Where a team map's old trunk stands and how thick it is, height by height as far as `upto` (its first fork): rows of
    x, y, z, radius. The new tree's trunk is wrapped round the same line, for its collision was made from it."""
    j, parts = vl.read_gltf(os.path.join(ROOT, "Assets", "models", model, model + ".gltf"))
    T = np.concatenate([at["POSITION"][idx.reshape(-1, 3)] for mat, at, idx, _ in parts if mat.get("name") in ("bark", "wood")])
    rows = []
    for y in [0.08] + list(np.arange(step, upto + 0.01, step)):
        t = T[(T[..., 1].min(1) < y) & (T[..., 1].max(1) > y)]
        pts = []
        for a, b in ((0, 1), (1, 2), (2, 0)):
            p, q = t[:, a], t[:, b]
            m = (p[:, 1] - y) * (q[:, 1] - y) < 0
            f = (y - p[m, 1]) / (q[m, 1] - p[m, 1])
            pts.append((p[m] + (q[m] - p[m]) * f[:, None])[:, [0, 2]])
        pts = np.concatenate(pts)
        if len(pts):
            lo, hi = pts.min(0), pts.max(0)
            rows.append(((lo[0] + hi[0]) / 2, y, (lo[1] + hi[1]) / 2, float((hi - lo).mean()) / 2))
    rows[0] = (rows[0][0], 0.0, rows[0][2], rows[0][3])
    return np.array(rows)


def build_spruce(name, model, H, R, base, seed, leaf_mat, bark_mat):
    """A spruce: one straight stem, and round it, whorl over whorl from near the ground, level boughs that sag and turn up at
    their ends, each a flat fan of sprays with more hanging below it."""
    rng = np.random.default_rng(seed)
    t0 = time.time()
    line = old_line(model, min(H * 0.6, 8.0))
    top = line[-1]
    drift = (line[-1][[0, 2]] - line[0][[0, 2]]) / top[1]
    ys = np.r_[line[:, 1], np.linspace(top[1] + 0.8, H - 0.25, 8)]
    cx = np.r_[line[:, 0], top[0] + drift[0] * (ys[len(line):] - top[1])]
    cz = np.r_[line[:, 2], top[2] + drift[1] * (ys[len(line):] - top[1])]
    rad = np.r_[line[:, 3], np.interp(ys[len(line):], [top[1], H], [top[3], 0.015])]
    spine = np.c_[cx, ys, cz]
    boughs = []
    y, turn = base, rng.uniform(0, 6.28)
    while y < H - 0.5:
        t = (y - base) / (H - base)
        n = int(round(7 - 2.5 * t))
        L = R * ((1 - t) ** 0.82) * (0.82 + 0.18 * min(1, t * 6)) + 0.28
        turn += 0.6 + rng.uniform(0, 0.5)
        for i in range(n):
            a = turn + 2 * math.pi * i / n + rng.normal(0, 0.14)
            boughs.append((y + rng.uniform(-0.12, 0.12), a, L * rng.uniform(0.74, 1.12), t))
        y += (0.50 - 0.20 * t) * rng.uniform(0.85, 1.15) * (H / 13) ** 0.5
    lods = []
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        k = slice(None) if lod == 0 else slice(None, None, 3)
        s2, r2 = spine[k], rad[k]
        tube(mb, "bark", s2, r2, 12 if lod == 0 else 6, np.interp(s2[:, 1], [0, base, H], [0.9, 0.42, 0.7]), (s2[:, 1] / H) ** 2 * 0.35, 0.0,
             flare=lambda yy, ang: 1 + 0.12 * math.exp(-max(yy, 0) / 0.5) * math.cos(ang * 5), bark_tile=0.9)
        cs = Cards(leaf_mat[2])
        lr = np.random.default_rng(seed + 5)
        for (y, a, L, t) in boughs:
            ph = lr.random()
            tilt = -0.36 + 0.95 * t + lr.normal(0, 0.07)          # sagging at the foot of the tree, rising at its head
            out = np.array([math.cos(a), 0, math.sin(a)])
            along = vl.normalize(out + np.array([0, tilt, 0]))
            foot = np.array([np.interp(y, ys, cx), y, np.interp(y, ys, cz)])
            crown = vl.normalize(out + np.array([0, 0.35 + 0.4 * t, 0]))
            ao = 0.42 + 0.5 * t ** 0.7
            if lod == 0 and L > 1.0:
                end = foot + along * L * 0.8
                tube(mb, "bark", [foot, (foot + end) / 2 - [0, 0.04 * L, 0], end], [0.028 + 0.008 * L, 0.018, 0.006], 3, [0.3, 0.35, 0.5], [0.1, 0.3, 0.5], ph)
            sw = 0.25 + 0.5 * min(1, L / 2.5)
            flat = vl.normalize(np.array([0, 1.0, 0]) - along * along[1])
            roll = lr.normal(0, 0.22)
            side = np.cross(along, flat)
            face = flat * math.cos(roll) + side * math.sin(roll)
            up_end = 0.10 + 0.05 * (1 - t)
            if lod == 0:
                m = 1 if L < 1.5 else 2
                # The bough itself, then sprays off either side of it and one hanging under it.
                for q in range(m):
                    f0 = 0.10 if q == 0 else 0.42
                    ln = L * (1.0 - f0)
                    cs.add(foot + along * L * f0, along, face, ln, int(lr.integers(4)), ao, sw, ph, crown, ball=0.45, rows=2, bend=up_end, fold=0.22, wide=1.0 if q else 0.95, dark=0.45)
                for sg in (-1, 1):
                    if L < 0.8:
                        continue
                    d = vl.normalize(along + side * sg * lr.uniform(0.55, 0.9) + np.array([0, -0.22, 0]))
                    fc = vl.normalize(face + side * sg * 0.45)
                    cs.add(foot + along * L * lr.uniform(0.25, 0.45), d, fc, L * lr.uniform(0.42, 0.58), int(lr.integers(4)), ao * 0.9, sw, ph, crown, ball=0.45, bend=-0.06, dark=0.6)
                if L > 0.9:
                    d = vl.normalize(along * 0.9 + np.array([0, -0.55, 0]))
                    cs.add(foot + along * L * 0.2, d, side, L * 0.62, int(lr.integers(4)), ao * 0.62, sw, ph, crown, ball=0.6, bend=-0.05, wide=0.7, dark=0.6)
            else:
                cs.add(foot + along * L * 0.06, along, face, L * 1.02, int(lr.integers(4)), ao * 0.95, sw, ph, crown, ball=0.5, bend=up_end, wide=1.15, dark=0.45)
                if L > 1.0 and lr.random() < 0.6:
                    d = vl.normalize(along * 0.9 + np.array([0, -0.5, 0]))
                    cs.add(foot + along * L * 0.15, d, side, L * 0.8, int(lr.integers(4)), ao * 0.6, sw, ph, crown, ball=0.6, wide=0.9, dark=0.6)
        # The leader.
        tip = spine[-1]
        for a in (0.3, 1.9):
            cs.add(tip - [0, 0.75, 0], np.array([0, 1.0, 0]), np.array([math.cos(a), 0.1, math.sin(a)]), 0.95, 0, 0.95, 0.5, 0.2, np.array([0, 1.0, 0]), ball=0.3, wide=0.5)
        cs.into(mb)
        lods.append(mb)
    return finish(name, lods, leaf_mat, bark_mat, 0.62, 0.22, t0, 0.35)


def build_columnar(name, model, H, R, seed, leaf_mat, bark_mat):
    """An Italian cypress: a spindle of upright plumes round a stem hardly seen."""
    rng = np.random.default_rng(seed)
    t0 = time.time()
    line = old_line(model, 0.75)

    def prof(h):   # how wide at a height, 0..1
        return R * min(1, (h / 0.10 + 0.25) ** 0.6) * max(0.02, 1 - h ** 2.4) ** 0.8

    lumps = [(rng.uniform(0, 6.28), rng.uniform(0.1, 0.9), rng.uniform(0.08, 0.16)) for _ in range(16)]
    spots = []
    for i in range(int(620 * H / 10)):
        h = rng.random() ** 0.92
        a = rng.uniform(0, 6.283)
        d = rng.uniform(0.35, 1.0) ** 0.6
        k = 1 + sum(w * math.exp(-((math.remainder(a - la, 6.283)) / 0.5) ** 2 - ((h - lh) / 0.09) ** 2) for la, lh, w in lumps) - 0.05
        rr = max(0.0, prof(h) * k - 0.12) * d
        spots.append((np.array([math.cos(a) * rr, 0.18 + h * (H - 1.0), math.sin(a) * rr]), a, h, d))
    lods = []
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        ys = np.r_[line[:, 1], np.linspace(1.5, H * 0.8, 5)]
        spine = np.c_[np.interp(ys, line[:, 1], line[:, 0]), ys, np.interp(ys, line[:, 1], line[:, 2])]
        rad = np.r_[line[:, 3], np.linspace(line[-1][3] * 0.9, 0.02, 5)]
        tube(mb, "bark", spine, rad, 9 if lod == 0 else 5, np.full(len(ys), 0.45), (ys / H) ** 2 * 0.4, 0.1)
        cs = Cards(leaf_mat[2])
        lr = np.random.default_rng(seed + 9)
        for (p, a, h, d) in spots:
            if lod == 1 and lr.random() > 0.36:
                continue
            out = np.array([math.cos(a), 0, math.sin(a)])
            up = vl.normalize(np.array([0, 1.0, 0]) + out * lr.uniform(0.02, 0.30) * (1 - 0.6 * h) + lr.normal(0, 0.10, 3))
            face = vl.normalize(out + np.cross(out, [0, 1.0, 0]) * lr.uniform(-0.9, 0.9))
            size = lr.uniform(0.75, 1.15) * (1.0 - 0.25 * h) * (1.5 if lod == 1 else 1)
            crown = vl.normalize(out + np.array([0, 0.25 + 0.5 * h * h, 0]))
            cs.add(p, up, face, size, int(lr.integers(4)), (0.30 + 0.62 * d * d) * (0.72 + 0.28 * h), 0.15 + 0.5 * h * h, (a / 6.283 + h) % 1, crown, ball=0.6, fold=0.3, wide=0.95, dark=0.55)
        cs.into(mb)
        lods.append(mb)
    return finish(name, lods, leaf_mat, bark_mat, 0.7, 0.15, t0, 0.15)


def build_cypress(name, scan, seed, leaf_mat, bark_mat, per):
    """Bald cypress: the scanned tree's own trunk, knees and limbs, in our bark, with new foliage: where the scan hung one flat
    three-metre card, a bough with feathery sprays off it."""
    rng = np.random.default_rng(seed)
    t0 = time.time()
    j, parts = vl.read_gltf(os.path.join(ROOT, "Tools", "trees", scan + "_lod0.gltf"))
    wood, leaf = {"cypress_sf0": (("m0",), "m2"), "cypress_sf1": (("m0", "m1"), "m3")}[scan]
    boughs = []
    for mat, at, idx, _ in parts:
        if mat["name"] != leaf:
            continue
        P, T = at["POSITION"], at["TEXCOORD_0"]
        u, inv = np.unique((P * 1000).round().astype(int), axis=0, return_inverse=True)
        lab = vl.islands(inv.reshape(-1)[idx], len(u))[inv.reshape(-1)]
        for l in np.unique(lab):
            q, t = P[lab == l], T[lab == l]
            lo = q[t[:, 1] <= np.percentile(t[:, 1], 35)].mean(0)
            hi = q[t[:, 1] >= np.percentile(t[:, 1], 65)].mean(0)
            if np.hypot(hi[0], hi[2]) < np.hypot(lo[0], lo[2]):
                lo, hi = hi, lo
            boughs.append((lo.astype(float), hi.astype(float)))
    H = max(b[1][1] for b in boughs)
    base = min(b[1][1] for b in boughs)
    axis = np.mean([b[0] for b in boughs], 0) * [1, 0, 1]
    spots = []
    for (lo, hi) in boughs:
        d = hi - lo
        L = np.linalg.norm(d)
        d = d / L
        side = vl.normalize(np.cross(d, [0, 1.0, 0]))
        ph = rng.random()
        for q in range(per):
            f = (q + rng.uniform(0.3, 1.0)) / per
            sg = 1 if q % 2 else -1
            up = d if q == per - 1 else vl.normalize(d + side * sg * rng.uniform(0.35, 0.95) + [0, rng.uniform(-0.25, 0.18), 0])
            spots.append((lo + d * L * f * 0.86, up, rng.uniform(1.15, 1.7), f, ph))
    C = np.array([s[0] + s[1] * s[2] * 0.5 for s in spots])
    R = np.percentile(np.hypot(C[:, 0] - axis[0], C[:, 2] - axis[2]), 97)
    ao = occlusion(C, C, scale=len(C) / 46, floor=0.2)
    lods = []
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        for mat, at, idx, _ in parts:
            if mat["name"] not in wood:
                continue
            P, N, T = at["POSITION"], at["NORMAL"], at["TEXCOORD_0"]
            I = idx.reshape(-1, 3)
            if lod == 1:   # the trunk and the great limbs only
                u, inv = np.unique((P * 1000).round().astype(int), axis=0, return_inverse=True)
                lab = vl.islands(inv.reshape(-1)[idx], len(u))[inv.reshape(-1)]
                big = {l for l, c in zip(*np.unique(lab, return_counts=True)) if c > 40 or np.ptp(P[lab == l], axis=0).max() > 5}
                I = I[[lab[a] in big for a in I[:, 0]]]
            if not len(I):
                continue
            used, inv = np.unique(I, return_inverse=True)
            hgt = np.clip(P[used][:, 1] / H, 0, 1)
            mb.add("bark", P[used], N[used], T[used] * 1.4, np.interp(P[used][:, 1], [0, base, H], [0.9, 0.55, 0.6]), np.c_[hgt ** 2 * 0.35, hgt * 0, hgt * 0], inv.reshape(-1))
        if lod == 0:
            for (lo, hi) in boughs:
                mid = (lo + hi) / 2 + [0, 0.06, 0]
                tube(mb, "bark", [lo, mid, lo + (hi - lo) * 0.92], [0.035, 0.02, 0.006], 3, [0.35, 0.45, 0.6], [0.2, 0.35, 0.5], 0.3)
        cs = Cards(leaf_mat[2])
        lr = np.random.default_rng(seed + 3)
        far = 0.34
        for (p, up, size, f, ph), a, c in zip(spots, ao, C):
            if lod == 1 and lr.random() > far:
                continue
            out = vl.normalize((c - axis) * [1, 0, 1])
            h = (c[1] - base) / (H - base)
            r = min(1.0, np.hypot(*(c - axis)[[0, 2]]) / max(R * (1.05 - 0.7 * max(h, 0)), 0.5))
            face = vl.normalize(np.array([0, 1.0, 0]) + out * 0.35 + lr.normal(0, 0.42, 3))
            crown = vl.normalize(out * (0.4 + 0.6 * r) + [0, 0.45, 0])
            cs.add(p, up, face, size * (1.5 if lod == 1 else 1), int(lr.integers(4)), min(1, a * (0.45 + 0.6 * r)), 0.25 + 0.45 * f, ph, crown, ball=0.6,
                   rows=1, bend=-0.10, fold=0.18, dark=0.7)
        cs.into(mb)
        lods.append(mb)
    return finish(name, lods, leaf_mat, bark_mat, 0.6, 0.6, t0, 0.0, scan)


def build_palm(name, H, seed, leaf_mat, bark_mat, collision):
    """A Washingtonia fan palm: a slender trunk ringed with old leaf scars, a ball of stiff fans on long stalks, and under it a
    skirt of last year's, brown."""
    rng = np.random.default_rng(seed)
    t0 = time.time()
    ys = np.array([0, 0.25, 0.6, 1.0, 1.6, 2.5, 4, 6, 8, 10, H - 3.0, H - 2.5])
    rad = np.array([0.74, 0.69, 0.62, 0.56, 0.51, 0.47, 0.43, 0.39, 0.345, 0.31, 0.29, 0.33])
    cx = np.interp(ys, [0, 0.6, 2, 9, 13], [0.0, -0.02, 0.08, 0.10, 0.06])
    cz = np.interp(ys, [0, 0.6, 2, 9, 13], [0.02, -0.06, -0.10, -0.03, 0.02])
    spine = np.c_[cx, ys, cz]
    heart = np.array([cx[-1], H - 2.45, cz[-1]])
    live, dead = [], []
    n = 40
    for i in range(n):
        f = (i + 0.5) / n
        el = math.radians(84 - 118 * f ** 0.9)
        a = i * 2.39996 + rng.normal(0, 0.12)
        live.append((a, el, rng.uniform(2.75, 3.25) * (0.86 + 0.14 * math.sin(math.pi * min(1, f * 1.4))), f))
    for i in range(30):
        f = i / 30
        dead.append((i * 2.39996 + rng.normal(0, 0.2), math.radians(-58 - 20 * f + rng.normal(0, 4)), rng.uniform(1.7, 2.4), f))
    lods = []
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        k = slice(None) if lod == 0 else [0, 2, 4, 6, 8, 11]
        tube(mb, "bark", spine[k], rad[k], 14 if lod == 0 else 7, np.interp(ys[k], [0, H - 4, H - 2.5], [0.95, 0.9, 0.4]), (ys[k] / H) ** 2 * 0.5, 0.0, bark_tile=1.0,
             flare=lambda yy, ang: 1 + 0.07 * math.exp(-max(yy, 0) / 0.5) * math.cos(ang * 7))
        cs = Cards(leaf_mat[2])
        lr = np.random.default_rng(seed + 2)
        for i, (a, el, size, f) in enumerate(live):
            if lod == 1 and i % 2:
                continue
            out = np.array([math.cos(a), 0, math.sin(a)])
            up = vl.normalize(out * math.cos(el) + np.array([0, math.sin(el), 0]))
            # The blade looks up and in, and is turned a little on its stalk.
            face = vl.normalize(np.array([0, 1.0, 0]) * math.cos(el) - out * math.sin(el))
            face = vl.normalize(face + np.cross(up, face) * lr.normal(0, 0.45))
            crown = vl.normalize(up + [0, 0.4, 0])
            cs.add(heart + up * 0.12, up, face, size * (1.25 if lod else 1), i % 2, 0.62 + 0.38 * max(0, math.sin(el)), 0.55, (a / 6.283) % 1, crown, ball=0.35,
                   rows=3 if lod == 0 else 1, bend=-0.10 - 0.10 * max(0, math.cos(el)), fold=0.30, dark=0.6)
        for i, (a, el, size, f) in enumerate(dead):
            if lod == 1 and i % 2:
                continue
            out = np.array([math.cos(a), 0, math.sin(a)])
            up = vl.normalize(out * math.cos(el) + np.array([0, math.sin(el), 0]))
            face = vl.normalize(out + np.cross(out, [0, 1.0, 0]) * lr.normal(0, 0.4))
            cs.add(heart + np.array([0, -0.25 - 0.7 * f, 0]) + out * 0.24, up, face, size * (1.2 if lod else 1), 2 + i % 2, 0.42 + 0.2 * f, 0.25, (a / 6.283) % 1, out, ball=0.6, rows=2 if lod == 0 else 1,
                   bend=-0.05, fold=0.25, dark=0.7)
        cs.into(mb)
        lods.append(mb)
    return finish(name, lods, leaf_mat, bark_mat, 0.4, 0.25, t0, 0.6, collision)


# ===================================================================================== the species

def one_trunk(fork, lean=0.06):
    def f(rng):
        a = rng.uniform(0, 2 * math.pi)
        return [(0.0, 0.0, math.cos(a) * lean, math.sin(a) * lean, fork * rng.uniform(0.85, 1.15))]
    return f


def many_trunks(n_lo, n_hi, spread, lean, height):
    def f(rng):
        out = []
        n = rng.integers(n_lo, n_hi + 1)
        a0 = rng.uniform(0, 2 * math.pi)
        for k in range(n):
            a = a0 + 2 * math.pi * k / n + rng.uniform(-0.3, 0.3)
            out.append((math.cos(a) * spread, math.sin(a) * spread, math.cos(a) * lean * rng.uniform(0.6, 1.3),
                        math.sin(a) * lean * rng.uniform(0.6, 1.3), height * rng.uniform(0.7, 1.15)))
        return out
    return f


BASE = dict(crown="dome", shell=4.0, lump=0.12, rim_drop=0.0, min_y=0.5, D=0.42, di=3.2, dk=0.75, iters=140,
            inertia=0.35, wiggle=0.12, tropism=(0, 0, 0), pipe=2.45, twig_r=0.012, leaf_r=0.03, inner_leaves=0.35,
            cards_per_tip=1, card=0.9, card_aspect=1.0, card_lift=0.2, card_normal=0.35, card_bend=-0.05, ao_scale=22.0, far_keep=0.36,
            min_wood=0.02, min_wood_far=0.06, flare=0.25, leaf_rough=0.55, translucency=0.5, sheen=0.0, cone_power=1.0,
            bark_tile=0.75, line=None, trunk_r=0.3, trunks=None)

SPECIES = {
    # Live oak: a short, stout trunk that splits low into long, near-level limbs; a dense, dark evergreen dome twice
    # as wide as it is tall, its rim sweeping down toward the ground.
    "liveoak": Species(**{**BASE, "name": "liveoak", "H": 11.0, "R": 8.5, "cy": 6.0, "ry": 4.6, "base": 2.4,
                          "rim_drop": 2.6, "min_y": 1.3, "points": 5200, "trunks": one_trunk(2.4, 0.08), "trunk_r": 0.6, "cards_per_tip": 3,
                          "tropism": (0, -0.12, 0), "inertia": 0.45, "wiggle": 0.16, "card": 1.3, "ao_scale": 30.0,
                          "inner_leaves": 0.8, "leaf_rough": 0.38, "translucency": 0.35, "sheen": 1.0, "shell": 5.0, "lump": 0.16}),
    # Cedar elm: a straight trunk forking into upright limbs, an oval, slightly vase-shaped crown of small leaves,
    # its twig ends hanging a little.
    "cedarelm": Species(**{**BASE, "name": "cedarelm", "H": 13.0, "R": 6.0, "cy": 8.4, "ry": 4.8, "base": 3.4,
                           "points": 4200, "trunks": one_trunk(3.6, 0.05), "trunk_r": 0.32, "tropism": (0, 0.05, 0), "cards_per_tip": 4,
                           "inner_leaves": 0.7, "card": 1.15, "card_lift": -0.15, "card_bend": -0.12, "ao_scale": 24.0, "translucency": 0.6, "sheen": 0.25}),
    # Pecan: tall, with a straight trunk running well up into a tall oval crown of big compound leaves.
    "pecan": Species(**{**BASE, "name": "pecan", "H": 19.0, "R": 7.5, "cy": 12.6, "ry": 6.6, "base": 5.6,
                        "points": 4800, "trunks": one_trunk(7.5, 0.04), "trunk_r": 0.40, "tropism": (0, 0.14, 0), "cards_per_tip": 4,
                        "inner_leaves": 0.8, "D": 0.5, "di": 3.8, "dk": 0.9, "card": 1.5, "card_bend": -0.16, "ao_scale": 22.0, "translucency": 0.65, "lump": 0.18, "sheen": 0.3}),
    # Ashe juniper ("cedar"): several crooked stems from the ground, a dense, dark, ragged crown down to the ground.
    "juniper": Species(**{**BASE, "name": "juniper", "H": 9.0, "R": 4.0, "cy": 4.6, "ry": 4.4, "base": 0.6,
                          "points": 2300, "trunks": many_trunks(2, 4, 0.18, 0.14, 1.2), "trunk_r": 0.17, "tropism": (0, 0.1, 0),
                          "D": 0.34, "di": 2.4, "dk": 0.55, "wiggle": 0.22, "card": 0.74, "inner_leaves": 0.9, "cards_per_tip": 6, "card_lift": 0.45,
                          "card_normal": 0.3, "card_bend": 0.02, "ao_scale": 26.0, "leaf_rough": 0.7, "translucency": 0.2, "lump": 0.24,
                          "shell": 3.0, "flare": 0.2}),
    # Crepe myrtle: three to five smooth, sinewy stems from the ground in a vase, a small crown of little leaves and
    # pink summer flowers.
    "crepemyrtle": Species(**{**BASE, "name": "crepemyrtle", "H": 6.5, "R": 3.2, "cy": 4.5, "ry": 2.0, "base": 2.2,
                              "points": 1600, "trunks": many_trunks(3, 5, 0.12, 0.38, 2.4), "trunk_r": 0.09, "tropism": (0, 0.15, 0),
                              "D": 0.3, "di": 2.0, "dk": 0.5, "twig_r": 0.008, "leaf_r": 0.022, "card": 0.85, "cards_per_tip": 4, "inner_leaves": 0.8,
                              "ao_scale": 18.0, "flare": 0.1, "min_wood": 0.012, "min_wood_far": 0.03, "translucency": 0.55, "sheen": 0.4}),
    # A yard shrub (yaupon holly, Texas sage): a dense, rounded mass of small dark leaves on many stems from the ground.
    "bush": Species(**{**BASE, "name": "bush", "H": 1.8, "R": 1.2, "cy": 0.95, "ry": 0.85, "base": 0.15, "min_y": 0.1,
                       "points": 1400, "trunks": many_trunks(4, 6, 0.08, 0.3, 0.25), "trunk_r": 0.03, "twig_r": 0.005,
                       "leaf_r": 0.012, "D": 0.12, "di": 0.7, "dk": 0.18, "card": 0.42, "cards_per_tip": 2, "inner_leaves": 0.8,
                       "ao_scale": 30.0, "flare": 0.0, "min_wood": 0.008, "min_wood_far": 0.02, "shell": 3.5, "lump": 0.15,
                       "translucency": 0.3, "leaf_rough": 0.45}),
}


def grown(like, **kw):
    return Species(**{**BASE, **like, **kw})


# The team maps' trees, each in place of a simple model of the same name in Assets/models (which is still what is bumped
# into): its trunk stands on the old one's line as far as `fork`, and its crown fills the old one's room.
SMALL = dict(D=0.26, di=2.0, dk=0.46, twig_r=0.008, leaf_r=0.024, min_wood=0.014, min_wood_far=0.035, flare=0.0, inner_leaves=0.8, bark_tile=0.7)
PROPS = {
    "fr_birch_a": ("birch", "birch", 4.4, grown(SMALL, H=10.2, R=2.6, cy=7.0, ry=3.2, base=3.9, points=1500, shell=3.0, lump=0.2, tropism=(0, 0.16, 0), inertia=0.5,
                                                 cards_per_tip=4, card=0.95, card_lift=-0.35, card_bend=-0.2, translucency=0.7, sheen=0.25)),
    "fr_birch_b": ("birch", "birch", 3.5, grown(SMALL, H=8.2, R=2.3, cy=5.7, ry=2.6, base=3.2, points=1300, shell=3.0, lump=0.2, tropism=(0, 0.16, 0), inertia=0.5,
                                                 cards_per_tip=4, card=0.9, card_lift=-0.35, card_bend=-0.2, translucency=0.7, sheen=0.25)),
    "fr_oak_a": ("oak", "oak", 2.3, grown(BASE, H=9.9, R=6.0, cy=6.2, ry=3.7, base=2.9, points=3200, D=0.36, di=2.8, dk=0.64, tropism=(0, 0.0, 0), inertia=0.4, wiggle=0.17,
                                          shell=4.0, lump=0.18, cards_per_tip=3, inner_leaves=0.8, card=1.35, translucency=0.55, sheen=0.35, flare=0.0)),
    "fr_pine_a": ("pine", "pine", 7.2, grown(BASE, H=14.6, R=3.1, cy=11.6, ry=2.9, base=8.4, points=620, D=0.34, di=2.8, dk=0.7, shell=2.2, lump=0.3, tropism=(0, 0.14, 0),
                                             inertia=0.35, wiggle=0.2, cards_per_tip=5, inner_leaves=0.9, card=1.25, card_lift=0.45, card_bend=0.0, translucency=0.25, sheen=0.4, flare=0.0,
                                             card_normal=0.4, twig_r=0.014, leaf_r=0.04, min_wood=0.02, min_wood_far=0.04)),
    "fr_pine_b": ("pine", "pine", 6.6, grown(BASE, H=12.5, R=2.8, cy=9.9, ry=2.6, base=7.2, points=520, D=0.34, di=2.8, dk=0.7, shell=2.2, lump=0.3, tropism=(0, 0.14, 0),
                                             inertia=0.35, wiggle=0.2, cards_per_tip=5, inner_leaves=0.9, card=1.2, card_lift=0.45, card_bend=0.0, translucency=0.25, sheen=0.4, flare=0.0,
                                             card_normal=0.4, twig_r=0.014, leaf_r=0.04, min_wood=0.02, min_wood_far=0.04)),
    "cl_olive_a": ("olive", "olive", 1.6, grown(SMALL, H=4.8, R=2.5, cy=3.45, ry=1.3, base=2.15, points=1700, shell=3.0, lump=0.22, wiggle=0.24, cards_per_tip=4, card=0.8,
                                                 translucency=0.3, sheen=0.5, twig_r=0.009)),
    "cl_olive_b": ("olive", "olive", 1.6, grown(SMALL, H=4.2, R=2.2, cy=3.1, ry=1.15, base=1.95, points=1500, shell=3.0, lump=0.22, wiggle=0.24, cards_per_tip=4, card=0.78,
                                                 translucency=0.3, sheen=0.5, twig_r=0.009)),
}
# Trees the decorators stand in the pavement and in pots: a stem of the given radius, and a crown in the room of the round
# ones they were made with (`KitStreet.streetTree`, `KitRooftop.potTree`), a street tree 5.3 m tall.
STREET = {
    "street_a": ("maple", "cedarelm", [(0, 0, 0, 0.15), (0.02, 1.4, 0.01, 0.12), (0.0, 2.9, 0.02, 0.10)],
                 grown(SMALL, H=5.3, R=1.7, cy=4.05, ry=1.3, base=2.75, points=950, D=0.2, di=1.5, dk=0.36, shell=3.0, lump=0.16, tropism=(0, 0.12, 0), cards_per_tip=4, card=0.68,
                       twig_r=0.006, leaf_r=0.02, translucency=0.6, sheen=0.25, card_lift=0.05)),
    "street_b": ("cedarelm", "cedarelm", [(0, 0, 0, 0.15), (-0.02, 1.4, 0.02, 0.12), (0.01, 2.8, 0.0, 0.10)],
                 grown(SMALL, H=5.3, R=1.7, cy=4.0, ry=1.3, base=2.7, points=950, D=0.2, di=1.5, dk=0.36, shell=3.0, lump=0.22, tropism=(0, 0.12, 0), cards_per_tip=4, card=0.72,
                       twig_r=0.006, leaf_r=0.02, translucency=0.6, sheen=0.25, card_lift=-0.05)),
    "pot_a": ("olive", "olive", [(0, 0.6, 0, 0.055), (0.015, 1.1, 0.0, 0.045), (0.0, 1.62, 0.01, 0.038)],
              grown(SMALL, H=2.55, R=0.62, cy=2.05, ry=0.5, base=1.52, points=420, D=0.09, di=0.7, dk=0.17, shell=3.0, lump=0.14, cards_per_tip=3, card=0.42,
                    twig_r=0.004, leaf_r=0.012, min_wood=0.006, min_wood_far=0.012, translucency=0.35, sheen=0.5, bark_tile=0.3)),
}


def barks():
    print("bark")
    return {
        "liveoak": build_bark("liveoak", "Bark001", (0.33, 0.30, 0.26), 1.25),
        "cedarelm": build_bark("cedarelm", "Bark012", (0.44, 0.41, 0.36), 1.1),
        "pecan": build_bark("pecan", "Bark001", (0.42, 0.38, 0.33), 1.1),
        "juniper": build_bark("juniper", "Bark014", (0.47, 0.38, 0.31), 1.2),
        "crepemyrtle": build_bark("crepemyrtle", "Bark006", (0.64, 0.54, 0.44), 0.9),
        "cypress": build_bark("cypress", "Bark014", (0.50, 0.41, 0.33), 1.1),
        "bush": build_bark("bush", "Bark006", (0.36, 0.31, 0.26), 1.0, size=256),
        "spruce": build_bark("spruce", "Bark012", (0.40, 0.33, 0.27), 1.35, size=512),
        "pine": build_bark("pine", "Bark001", (0.52, 0.35, 0.24), 1.2, size=512),
        "oak": build_bark("oak", "Bark001", (0.38, 0.35, 0.29), 1.3, size=512),
        "olive": build_bark("olive", "Bark012", (0.47, 0.44, 0.38), 1.3, size=512),
        "birch": birch_bark(),
        "palm": palm_bark(),
    }


def birch_bark(size=512):
    """White, papery bark over a real one's relief: dark dashes round the stem, and black scars where boughs were."""
    rng = np.random.default_rng(3)
    c = vl.to_f(vl.acg_image(RAW, "Bark006", "Color").resize((size, size), Image.LANCZOS)) @ np.array([0.3, 0.59, 0.11])
    base = 0.80 + (c - c.mean()) * 0.35
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    dark = np.zeros((size, size), np.float32)
    for k in range(230):
        x, y, w, h = rng.uniform(0, size), rng.uniform(0, size), rng.uniform(8, 60), rng.uniform(0.8, 2.6)
        if k < 9:
            w, h = rng.uniform(26, 60), rng.uniform(9, 20)
        dx = np.abs((xx - x + size / 2) % size - size / 2)
        dy = np.abs((yy - y + size / 2) % size - size / 2)
        d = (dx / w) ** 2 + (dy / h) ** 2
        dark = np.maximum(dark, np.clip(1.5 - d, 0, 1) * rng.uniform(0.45, 0.95))
    noise = vl.blur(rng.random((size, size)).astype(np.float32), 2)
    dark = np.clip(dark * (0.6 + 1.2 * noise), 0, 1)[..., None]
    out = np.stack([base, base * 0.97, base * 0.90], -1) * (1 - dark) + np.array([0.12, 0.10, 0.09]) * dark
    vl.to_img(out).save(os.path.join(TEX, "bark_birch_diff.jpg"), quality=90)
    save_relief(base * 0.15 - dark[..., 0] * 0.25, "bark_birch_nor.jpg")
    return "../textures/bark_birch_diff.jpg", "../textures/bark_birch_nor.jpg"


def palm_bark(size=512):
    """A palm's trunk: grey-brown fibre, ringed close with the scars of leaves that have dropped."""
    rng = np.random.default_rng(4)
    c = vl.to_f(vl.acg_image(RAW, "Bark014", "Color").resize((size, size), Image.LANCZOS)) @ np.array([0.3, 0.59, 0.11])
    c = (c - c.mean()) / max(c.std(), 1e-3)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / size
    n = 16   # rings to a metre of trunk, each broken and faint: weathered nearly smooth
    wob = 0.010 * np.sin(xx * 2 * math.pi * 2 + 1) + 0.006 * np.sin(xx * 2 * math.pi * 5 + yy * 2 * math.pi * 2)
    patch = np.clip(0.5 + 2.2 * (vl.blur(rng.random((size, size)).astype(np.float32), 26) - 0.5) * 9, 0.1, 1)
    ph = ((yy + wob) * n) % 1
    groove = np.exp(-((ph - 0.5) / 0.10) ** 2) * patch
    lip = np.exp(-((ph - 0.68) / 0.12) ** 2) * patch
    # Fine cracks up and down.
    streak = vl.blur(rng.random((1, size)).astype(np.float32).repeat(size, 0) * 0.5 + rng.random((size, size)).astype(np.float32) * 0.5, 1)
    streak = (streak - streak.mean()) / streak.std()
    v = 0.50 + 0.035 * c + 0.022 * lip - 0.075 * groove + 0.022 * streak + 0.06 * (vl.blur(rng.random((size, size)).astype(np.float32), 12) - 0.5) * 6
    out = np.stack([v, v * 0.93, v * 0.84], -1)
    vl.to_img(np.clip(out, 0.05, 1)).save(os.path.join(TEX, "bark_palm_diff.jpg"), quality=90)
    save_relief(lip * 0.14 - groove * 0.22 + c * 0.05 + streak * 0.04, "bark_palm_nor.jpg")
    return "../textures/bark_palm_diff.jpg", "../textures/bark_palm_nor.jpg"


def save_relief(h, name, k=6.0):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k
    n = vl.normalize(np.stack([-gx, gy, np.ones_like(h)], -1))
    vl.to_img(n * 0.5 + 0.5).save(os.path.join(TEX, name), quality=90)


def bush_leaves():
    np.random.seed(7)
    l9 = extract_leaves("LeafSet009")
    rng = np.random.default_rng(11)
    d, n = build_atlas("bush", [twig_spray(l9, rng, 140, 34, 1.3, (0.18, 0.26, 0.10), 0.35, (0.30, 0.24, 0.18), spread=65, bright=0.95) for _ in range(4)])
    return d, n, [(0.0, 1.0, 1.0)] * 4


# ============================================================================================ grass

def grass_cards():
    """Tufts for the near ground, each a 512-square card: lawn, dry Texas grass gone to seed, a weedy mix, and lawn
    with dandelions. Blades and seed heads are cut from ambientCG's foliage scans."""
    print("grass")
    rng = np.random.default_rng(5)

    def pieces(asset, min_px=400, thin=True):
        c = vl.to_f(vl.acg_image(RAW, asset, "Color"))
        a = vl.to_f(vl.acg_image(RAW, asset, "Opacity", "L"))
        H, W = a.shape
        small = np.asarray(vl.to_img(a).resize((W // 8, H // 8), Image.BILINEAR)) > 40
        out = []
        for ys, xs in label_components(small):
            if len(ys) < 12:
                continue
            y0, y1 = max(0, ys.min() * 8 - 8), min(H, ys.max() * 8 + 16)
            x0, x1 = max(0, xs.min() * 8 - 8), min(W, xs.max() * 8 + 16)
            if (a[y0:y1, x0:x1] > 0.5).sum() < min_px:
                continue
            rgb, aa = c[y0:y1, x0:x1], a[y0:y1, x0:x1]
            if aa.shape[1] > aa.shape[0] * 1.6:   # lying down: stand it up, root at the bottom
                rgb, aa = np.rot90(rgb, 1), np.rot90(aa, 1)
            if thin and aa.shape[0] < aa.shape[1] * 3.5:
                continue
            out.append((np.ascontiguousarray(rgb), np.ascontiguousarray(aa)))
        return out

    blades = pieces("Foliage001") + pieces("Foliage006") + pieces("Foliage008")
    heads = pieces("Foliage003", 150, False) + pieces("Foliage007", 150, False)
    print(f"  {len(blades)} blades, {len(heads)} seed heads")
    flower = None
    dand = os.path.join(RAW, "polyhaven", "dandelion_01", "textures", "dandelion_01_diff_2k.jpg")
    if os.path.exists(dand):
        # The flower head in Poly Haven's dandelion scan (black ground round it).
        d = vl.to_f(Image.open(dand).convert("RGB"))
        H, W, _ = d.shape
        crop = d[int(H * 0.02):int(H * 0.27), int(W * 0.56):int(W * 0.78)]
        yellow = (crop[..., 0] > 0.45) & (crop[..., 1] > 0.3) & (crop[..., 2] < 0.35)
        flower = (crop, vl.soft_edge(vl.morph(yellow.astype(np.float32), 2, "min")))

    def tuft(n_blades, n_heads, height, tint, keep, flowers=0):
        cv = Canvas()
        s = CELL
        for _ in range(n_blades):
            rgb, a = blades[rng.integers(len(blades))]
            L = s * height * rng.uniform(0.55, 1.0)
            sc = L / a.shape[0]
            w = max(2, int(a.shape[1] * sc * rng.uniform(0.8, 1.3)))
            R = vl.to_f(vl.to_img(rgb).resize((w, int(L)), Image.LANCZOS))
            A = vl.to_f(vl.to_img(a).resize((w, int(L)), Image.LANCZOS))
            R = recolor(R, tint, keep, rng.uniform(0.8, 1.15), A)
            ang = rng.normal(0, 14)
            R2, A2, N2 = rotate_leaf(np.pad(R, ((0, int(L)), (0, 0), (0, 0))), np.pad(A, ((0, int(L)), (0, 0))),
                                     np.dstack([np.zeros((2 * int(L), w)), np.zeros((2 * int(L), w)), np.ones((2 * int(L), w))]), ang)
            foot = (s * 0.5 + rng.normal(0, s * 0.12), s - 4)
            cv.paste(R2, A2, N2, foot[0] - math.sin(math.radians(ang)) * 0, foot[1], shadow=0.15)
        for _ in range(n_heads):
            rgb, a = heads[rng.integers(len(heads))]
            L = s * height * rng.uniform(0.75, 1.0)
            sc = L / a.shape[0]
            w = max(2, int(a.shape[1] * sc))
            R = vl.to_f(vl.to_img(rgb).resize((w, int(L)), Image.LANCZOS))
            A = vl.to_f(vl.to_img(a).resize((w, int(L)), Image.LANCZOS))
            R = recolor(R, np.asarray(tint) * 1.15, keep, 1.0, A)
            cv.paste(R, A, np.dstack([np.zeros_like(A), np.zeros_like(A), np.ones_like(A)]), s * 0.5 + rng.normal(0, s * 0.14), s - L / 2, shadow=0.1)
        for _ in range(flowers):
            if flower is None:
                break
            rgb, a = flower
            size = rng.uniform(34, 52)
            R = vl.to_f(vl.to_img(rgb).resize((int(size), int(size)), Image.LANCZOS))
            A = vl.to_f(vl.to_img(a).resize((int(size), int(size)), Image.LANCZOS))
            x, y = s * 0.5 + rng.normal(0, s * 0.18), s * (1 - height * rng.uniform(0.35, 0.7))
            # A stalk under the flower.
            cv.stroke([(x, y), (x + rng.normal(0, 4), s - 2)], [2.2], (0.30, 0.38, 0.16))
            cv.paste(R, A, np.dstack([np.zeros_like(A), np.zeros_like(A), np.ones_like(A)]), x, y, shadow=0.1)
        return cv

    layers = [
        tuft(70, 0, 0.62, (0.25, 0.36, 0.12), 0.35),                   # lawn
        tuft(55, 9, 0.9, (0.55, 0.48, 0.30), 0.3),                     # dry grass gone to seed
        tuft(45, 6, 0.8, (0.33, 0.39, 0.16), 0.4),                     # weedy mix
        tuft(55, 0, 0.55, (0.26, 0.37, 0.12), 0.35, flowers=6),        # lawn with dandelions
    ]
    names = []
    for i, cv in enumerate(layers):
        a = np.clip((cv.a - 0.5) * 1.6 + 0.5, 0, 1)
        p = os.path.join(TEX, f"grass_{i}.png")
        vl.save_rgba(p, cv.rgb, a)
        names.append(f"textures/grass_{i}.png")
    return names


def main():
    if "--cuts" in sys.argv:
        return write_cuts(sys.argv[sys.argv.index("--cuts") + 1])
    args = sys.argv[2:]
    work = args.pop(args.index("--work") + 1) if "--work" in args else None
    only = {a for a in args if not a.startswith("--")}

    def wanted(*names):
        return not only or any(n in only for n in names)

    if not work:
        raise SystemExit("--work <folder>: where render_tree_sprays.py put the sprays")
    bark = barks()
    leaves = {}

    def leaf(name):
        if name not in leaves:
            leaves[name] = bush_leaves() if name == "bush" else rendered_atlas(work, name)
        return leaves[name]

    grass = grass_cards() if "grass" in only else None
    path = os.path.join(OUT, "trees.json")
    manifest = json.load(open(path)) if os.path.exists(path) else {"species": {}}
    species, props = manifest["species"], manifest.setdefault("props", {})
    street = manifest.setdefault("street", {})
    for name, sp in SPECIES.items():
        # The yard shrub is as it was: only made again when asked for by name.
        if not wanted(name) or (name == "bush" and "bush" not in only):
            continue
        print(name)
        species[name] = {"variants": [build_tree(sp, f"{name}_{v}", 1000 + 97 * k + sum(map(ord, name)), leaf(name), bark[name],
                                                 None if name == "bush" else f"{name}_{v}") for k, v in enumerate("abc")], "source": "generated"}
    if wanted("cypress"):
        print("cypress")
        species["cypress"] = {"variants": [build_cypress("cypress_a", "cypress_sf0", 41, leaf("cypress"), bark["cypress"], 5),
                                           build_cypress("cypress_b", "cypress_sf1", 42, leaf("cypress"), bark["cypress"], 3)], "source": "generated"}
    if wanted("palm"):
        print("palm")
        species["palm"] = {"variants": [build_palm("palm_a", 15.0, 51, leaf("fanpalm"), bark["palm"], "palm_sf0")], "source": "generated"}
    for name, (lf, bk, fork, sp) in PROPS.items():
        if wanted(name, lf):
            sp.line = old_line(name, fork)
            props[name] = build_tree(sp, name, 700 + sum(map(ord, name)), leaf(lf), bark[bk])
    for name, H, R, base in (("fr_spruce_a", 13.4, 2.75, 2.5), ("fr_spruce_b", 9.9, 2.15, 2.0), ("fr_spruce_c", 16.4, 3.0, 2.9)):
        if wanted(name, "spruce"):
            props[name] = build_spruce(name, name, H, R, base, sum(map(ord, name)), leaf("spruce"), bark["spruce"])
    for name, H, R in (("cl_cypress_a", 10.5, 1.0), ("cl_cypress_b", 8.5, 0.92)):
        if wanted(name, "columnar"):
            props[name] = build_columnar(name, name, H, R, sum(map(ord, name)), leaf("columnar"), bark["juniper"])
    for name, (lf, bk, line, sp) in STREET.items():
        if wanted(name, "street"):
            sp.line = line
            street[name] = build_tree(sp, name, 300 + sum(map(ord, name)), leaf(lf), bark[bk])
    if grass:
        manifest["grass"] = grass
    with open(path, "w") as f:
        json.dump(manifest, f, indent=1)
    print("wrote", path)


if __name__ == "__main__":
    main()
