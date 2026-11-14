#!/usr/bin/env python3
"""Generates Austin's trees and the textures they and the grass are drawn with: live oak, cedar elm, pecan, Ashe
juniper, crepe myrtle and bald cypress, three variants each, every one at two levels of detail (the far level, an
impostor, is baked by the game from the near one at launch: `Engine/VegetationBake.swift`).

How a tree is made:
- Its skeleton is grown by space colonisation: thousands of points fill the species' crown (a low, wide dome for a
  live oak, a tall oval for a pecan, a cone for a cypress...), and branches grow from the trunk toward them, a short
  step at a time, until every point is reached. Limbs come out gnarled where the points pull them about, as real
  ones are, and the crown fills the shape it was given.
- Branch thickness follows the pipe model (the area of a limb is the sum of its branches'), tubes are wrapped in
  scanned bark from ambientCG.
- Leaves are alpha-cut cards: each a spray of real scanned leaves (ambientCG LeafSet009) laid along a twig, folded a
  little down its middle. Juniper's scale-leaf sprays and cypress's feathery ones are drawn here, there being no
  scans of them. Card normals are bent out from the crown's middle, so a crown is lit as one mass and not as a
  heap of flat cards; each card's sky light is how many others hang over it.
- Wind weights go into each vertex (`veglib.py`): branches sway more the further out they are; leaf cards flutter.
- The far version keeps the limbs, drops the twigs, and keeps a third of the leaf cards, each made larger.

Also writes the grass and weed cards (ambientCG Foliage001/003/006/007/008 and Poly Haven's dandelion), and
Assets/vegetation/trees.json, which lists what was built for each species. `build_veg_scans.py` adds the shrubs,
weeds, rocks and any Sketchfab trees to scans.json.

Usage: python3 -I Tools/build_austin_trees.py <project root> [species ...]
Needs numpy and Pillow; reads the ambientCG zips in Tools/raw (or the main checkout's). Original work, CC0.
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


def pinnate_spray(leaves, rng, target, keep, twig_color):
    """Pecan: compound leaves, nine to thirteen lance-shaped leaflets in pairs along a stalk, two or three per card."""
    cv = Canvas()
    s = CELL
    for c in range(3):
        base = np.array([s * 0.5 + rng.uniform(-30, 30), s * 0.98])
        ang = rng.uniform(-38, 38) + (c - 1) * 32
        L = rng.uniform(330, 440)
        t = math.radians(ang)
        tip = base + np.array([-math.sin(t), -math.cos(t)]) * L
        pts = curve(base, tip, rng.uniform(-0.12, 0.12), n=16, rng=rng)
        cv.stroke(pts, np.linspace(3.2, 1.2, len(pts) - 1), twig_color)
        pairs = rng.integers(4, 7)
        for k in range(pairs):
            f = 0.22 + 0.72 * k / max(1, pairs - 1)
            i = min(len(pts) - 2, int(f * (len(pts) - 1)))
            p = pts[i]
            d = pts[i + 1] - pts[i]
            a0 = math.degrees(math.atan2(-d[1], d[0])) - 90
            ll = rng.uniform(85, 120) * (1.0 - 0.25 * abs(f - 0.6))
            for side in (-1, 1):
                aa = a0 + side * rng.uniform(55, 75)
                lf = leaves[rng.integers(len(leaves))]
                place_leaf(cv, leaf_variant(lf, ll, 3.0, aa, target, keep, rng.uniform(0.85, 1.12), flip=side > 0), p, aa, ll)
        lf = leaves[rng.integers(len(leaves))]
        place_leaf(cv, leaf_variant(lf, 100, 3.0, a0, target, keep, 1.0), pts[-1], a0, 100)
    return cv


def scale_spray(rng, color, dark, berries=False):
    """Ashe juniper: no leaves as such, but branchlets covered in tiny scales, forking every few centimetres into a
    dense, ragged, blue-green spray."""
    cv = Canvas()
    s = CELL
    img = Image.new("RGBA", (s * 2, s * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    col = tuple(int(c * 255) for c in color)
    dk = tuple(int(c * 255) for c in dark)

    def branch(p, ang, length, width, depth):
        steps = max(2, int(length / 9))
        for i in range(steps):
            ang += rng.normal(0, 0.12)
            q = (p[0] + math.cos(ang) * length / steps, p[1] - math.sin(ang) * length / steps)
            shade = col if rng.random() > 0.35 else dk
            d.line([p, q], fill=shade + (255,), width=max(2, int(width)))
            # Scales: little bumps either side.
            for _ in range(2):
                o = rng.normal(0, width * 0.45, 2)
                r = width * rng.uniform(0.35, 0.6)
                c2 = tuple(int(v * rng.uniform(0.75, 1.15)) for v in (col if rng.random() > 0.3 else dk))
                d.ellipse([q[0] + o[0] - r, q[1] + o[1] - r, q[0] + o[0] + r, q[1] + o[1] + r], fill=tuple(min(255, v) for v in c2) + (255,))
            if depth > 0 and rng.random() < 0.34:
                side = rng.choice([-1, 1])
                branch(q, ang + side * rng.uniform(0.45, 0.85), length * rng.uniform(0.35, 0.6), width * 0.8, depth - 1)
            p = q
        if berries and depth == 0 and rng.random() < 0.25:
            r = rng.uniform(5, 8)
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=(70, 88, 120, 255))

    stem_col = (92, 70, 52, 255)
    d.line([(s, 2 * s - 4), (s, s * 1.4)], fill=stem_col, width=7)
    for k in range(3):
        a0 = math.pi / 2 + (k - 1) * 0.55 + rng.uniform(-0.2, 0.2)
        branch((s + rng.uniform(-14, 14), 2 * s - rng.uniform(60, 240)), a0, rng.uniform(380, 560), rng.uniform(8, 11), 3)
    small = img.resize((s, s), Image.LANCZOS)
    arr = vl.to_f(small)
    cv.rgb, cv.a = arr[..., :3], arr[..., 3]
    # Ragged clumps with sky between them, never the card's square outline.
    yy, xx = np.mgrid[0:s, 0:s] / s
    blob = np.zeros((s, s))
    for _ in range(46):
        a, rr = rng.uniform(0, 2 * math.pi), rng.uniform(0, 1) ** 0.6
        cx, cy, r = 0.5 + math.cos(a) * rr * 0.36, 0.42 + math.sin(a) * rr * 0.34, rng.uniform(0.04, 0.085)
        blob = np.maximum(blob, 1 - np.hypot(xx - cx, (yy - cy) * 1.1) / r)
    noise = vl.blur(rng.random((s, s)), 2)
    keep_mask = np.clip((blob + (noise - 0.5) * 1.6) * 5, 0, 1)
    keep_mask = np.maximum(keep_mask, (yy > 0.7) * (np.abs(xx - 0.5) < 0.02))
    cv.a = cv.a * keep_mask
    m = vl.blur(cv.a, 1.5)
    gx, gy = np.gradient(m, axis=1), np.gradient(m, axis=0)
    nn = np.stack([-gx * 4, gy * 4, np.ones_like(m)], -1)
    cv.n = nn / np.linalg.norm(nn, axis=-1, keepdims=True)
    return cv


def feather_spray(rng, color):
    """Bald cypress: flat feathery branchlets, two ranks of short soft needles along each, held out from a twig."""
    cv = Canvas()
    s = CELL
    img = Image.new("RGBA", (s * 2, s * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    stem = (110, 92, 64, 255)
    base = (s, 2 * s - 4)
    main_tip = (s + rng.uniform(-60, 60), 60)
    d.line([base, main_tip], fill=stem, width=6)
    for k in range(rng.integers(9, 13)):
        t = 0.12 + 0.85 * k / 12
        p = (base[0] + (main_tip[0] - base[0]) * t, base[1] + (main_tip[1] - base[1]) * t)
        side = -1 if k % 2 else 1
        ang = math.radians(90 + side * rng.uniform(40, 62))
        L = rng.uniform(260, 420) * (1.1 - 0.5 * t)
        q = (p[0] + math.cos(ang) * L, p[1] - math.sin(ang) * L)
        d.line([p, q], fill=stem, width=5)
        n = int(L / 11)
        for i in range(1, n):
            f = i / n
            c = (p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f)
            nl = 34 * (1 - 0.55 * abs(f - 0.45))
            for sd in (-1, 1):
                a2 = ang + sd * math.radians(rng.uniform(65, 85))
                e = (c[0] + math.cos(a2) * nl, c[1] - math.sin(a2) * nl)
                g = tuple(int(min(255, v * 255 * rng.uniform(0.82, 1.12))) for v in color)
                d.line([c, e], fill=g + (255,), width=7)
    small = img.resize((s, s), Image.LANCZOS)
    arr = vl.to_f(small)
    cv.rgb, cv.a = arr[..., :3], arr[..., 3]
    return cv


def myrtle_flowers(cv, rng, shoots):
    """Crepe myrtle's summer panicles: crinkled flowers in a cone at the shoot tips, watermelon pink."""
    for pts, wgt in shoots:
        tip = pts[-1]
        for i in range(70):
            u = rng.random()
            p = tip + np.array([rng.normal(0, 26 * (1 - u * 0.6)), u * 120 - 30])
            r = rng.uniform(5, 10)
            m = np.zeros((int(2 * r + 4), int(2 * r + 4)), np.float32)
            yy, xx = np.mgrid[0:m.shape[0], 0:m.shape[1]]
            ang = np.arctan2(yy - m.shape[0] / 2, xx - m.shape[1] / 2)
            rr = np.hypot(yy - m.shape[0] / 2, xx - m.shape[1] / 2)
            m = (rr < r * (0.75 + 0.25 * np.cos(ang * 6 + rng.uniform(0, 6)))).astype(np.float32)
            col = np.array([0.86, 0.30, 0.52]) * rng.uniform(0.8, 1.1)
            rgb = np.ones(m.shape + (3,)) * col * (0.8 + 0.2 * rng.random(m.shape + (1,)))
            n = np.zeros(m.shape + (3,))
            n[..., 2] = 1
            cv.paste(rgb, m, n, p[0], p[1], shadow=0.12)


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
    # Trunks: straight-ish chains up to where the crown starts.
    for (bx, bz, lx, lz, top) in sp.trunks(rng):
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


def build_tree(sp, variant, seed, leaf_mat, bark_mat):
    rng = np.random.default_rng(seed)
    sp = Species(**{**sp.__dict__, "phase": rng.uniform(0, 6.28)})
    t0 = time.time()
    pos, par, roots = grow(sp, rng)
    r, kids = radii(pos, par, sp)
    depth = depth_from_root(par)
    reach = depth / max(depth.max(), 1)
    sway = np.clip(reach ** 1.6, 0, 1)
    crown_c = np.array([0.0, sp.cy if sp.crown != "cone" else sp.base + (sp.H - sp.base) * 0.4, 0.0])
    # Leaf cards: at twig ends and along the thinnest wood.
    tips = [i for i in range(len(pos)) if not kids[i]]
    thin = [i for i in range(len(pos)) if kids[i] and r[i] < sp.leaf_r and rng.random() < sp.inner_leaves]
    spots = tips + thin
    cards = []
    for i in spots:
        for _ in range(sp.cards_per_tip if i in tips else 1):
            p = pos[i]
            d = p - pos[par[i]] if par[i] >= 0 else np.array([0, 1.0, 0])
            d = vl.normalize(d)
            out = vl.normalize((p - crown_c) * np.array([1, 0.6, 1]))
            up = vl.normalize(d * 0.55 + out * 0.45 + np.array([0, sp.card_lift, 0]) + rng.normal(0, 0.35, 3))
            size = sp.card * rng.uniform(0.8, 1.2)
            off = rng.normal(0, sp.D * 0.4, 3)
            cards.append((p + off, up, size, i))
    centers = np.array([c[0] for c in cards])
    leaf_ao = occlusion(centers, centers, scale=sp.ao_scale)
    # The outside of the crown sees more sky than its middle.
    rel = (centers - crown_c) / np.array([sp.R, max(sp.H * 0.5, 1), sp.R])
    outward = np.clip(np.linalg.norm(rel, axis=1), 0, 1.2)
    leaf_ao = np.clip(leaf_ao * (0.55 + 0.45 * outward), 0.12, 1.0)
    bark_ao_at = occlusion(pos, centers, scale=sp.ao_scale * 1.2, floor=0.22)

    lods = {}
    for lod in (0, 1):
        mb = vl.MeshBuilder()
        phase_of = {}
        for ch in chains(pos, par, kids, r):
            if r[ch[0]] < (sp.min_wood if lod == 0 else sp.min_wood_far):
                continue
            thin_wood = r[ch[0]] < 0.08
            idx = ch if (lod == 0 and not thin_wood) else ch[::2] + ([ch[-1]] if len(ch) % 2 == 0 else [])
            pts = smooth(pos[idx], 2 if len(idx) > 3 else 0)
            rr = r[idx]
            r0 = rr[0]
            sides = 9 if r0 > 0.18 else 6 if r0 > 0.07 else 4 if r0 > 0.03 else 3
            if lod == 1:
                sides = max(3, sides // 2 + 1)
            ph = phase_of.get(par[ch[0]] if ch[0] >= 0 else -1, rng.random())
            ph = (ph + rng.uniform(-0.08, 0.08)) % 1
            for k in ch:
                phase_of[k] = ph
            flare = None
            if par[ch[0]] < 0 and sp.flare > 0:
                fl = sp.flare
                flare = lambda y, ang, fl=fl: 1 + fl * math.exp(-max(y, 0) / 0.8) * (0.7 + 0.3 * math.cos(ang * 5))
            tube(mb, "bark", pts, rr, sides, bark_ao_at[idx], sway[idx], ph, flare=flare)
        keep = np.ones(len(cards), bool)
        grow_by = 1.0
        if lod == 1:
            # Fewer, bigger cards: a third of them, half again as big each way.
            keep = rng.random(len(cards)) < sp.far_keep
            grow_by = 1.0 / math.sqrt(sp.far_keep) * 0.92
        P, N, U, AO, W, I = [], [], [], [], [], []
        for ci, (c, up, size, node) in enumerate(cards):
            if not keep[ci]:
                continue
            s = size * grow_by
            out = vl.normalize((c - crown_c) * np.array([1, 0.5, 1]) + np.array([0, 0.25, 0]))
            # Face the card outward and a little up, turned at random about its own length.
            side = np.cross(up, out)
            if np.linalg.norm(side) < 1e-3:
                side = vl.frame_from(up)[0]
            side = vl.normalize(side)
            tw = rng.uniform(-0.9, 0.9)
            side = vl.normalize(side * math.cos(tw) + np.cross(up, side) * math.sin(tw))
            normal = vl.normalize(np.cross(side, up))
            if np.dot(normal, out) < 0:
                normal = -normal
            fold = 0.22
            cell = rng.integers(4)
            u0, v0 = (cell % 2) * 0.5, (cell // 2) * 0.5
            w, h = s * sp.card_aspect, s
            base = c - up * h * 0.12
            # Six corners: left edge, the fold down the middle, right edge; bottom and top.
            mid_lift = normal * w * 0.5 * math.sin(fold)
            corners = [
                (base - side * w * 0.5, (u0 + 0.0, v0 + 0.5), 0.0),
                (base + mid_lift, (u0 + 0.25, v0 + 0.5), 0.0),
                (base + side * w * 0.5, (u0 + 0.5, v0 + 0.5), 0.0),
                (base - side * w * 0.5 + up * h, (u0 + 0.0, v0 + 0.0), 1.0),
                (base + mid_lift + up * h, (u0 + 0.25, v0 + 0.0), 1.0),
                (base + side * w * 0.5 + up * h, (u0 + 0.5, v0 + 0.0), 1.0),
            ]
            k0 = len(P)
            sph = vl.normalize(c - crown_c + np.array([0, sp.R * 0.15, 0]))
            nrm = vl.normalize(normal * sp.card_normal + sph * (1 - sp.card_normal))
            ph = phase_of.get(node, 0.0)
            for (q, uv, flutter) in corners:
                P.append(q)
                N.append(nrm)
                U.append(uv)
                AO.append(leaf_ao[ci])
                W.append((sway[node], flutter, ph))
            for a_, b_, c_ in ((0, 3, 1), (1, 3, 4), (1, 4, 2), (2, 4, 5)):
                I += [k0 + a_, k0 + b_, k0 + c_]
        mb.add("leaf", P, N, U, AO, W, I)
        lods[lod] = mb
    mats = {
        "bark": {"kind": "bark", "color": bark_mat[0], "normal": bark_mat[1], "roughness": 0.9},
        "leaf": {"kind": "leaf", "color": leaf_mat[0], "normal": leaf_mat[1], "roughness": sp.leaf_rough,
                 "translucency": sp.translucency, "alphaCutoff": 0.45},
    }
    name = f"{sp.name}_{variant}"
    for lod, mb in lods.items():
        vl.write_gltf(os.path.join(TREES, f"{name}_lod{lod}.gltf"), mb, mats)
    P0 = np.concatenate(lods[0].parts["leaf"]["P"] + lods[0].parts["bark"]["P"])
    lo, hi = P0.min(0), P0.max(0)
    print(f"  {name}: {len(pos)} nodes, {len(cards)} cards, {lods[0].triangles()} / {lods[1].triangles()} triangles, "
          f"{hi[1]:.1f} m tall, {max(-lo[0], hi[0], -lo[2], hi[2]):.1f} m round, {time.time() - t0:.1f}s")
    return {"name": name, "lod0": f"trees/{name}_lod0.gltf", "lod1": f"trees/{name}_lod1.gltf",
            "height": float(hi[1]), "radius": float(max(-lo[0], hi[0], -lo[2], hi[2]))}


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
            cards_per_tip=1, card=0.9, card_aspect=1.0, card_lift=0.2, card_normal=0.3, ao_scale=22.0, far_keep=0.32,
            min_wood=0.02, min_wood_far=0.05, flare=0.25, leaf_rough=0.55, translucency=0.5, cone_power=1.0)

SPECIES = {
    # Live oak: a short, stout trunk that splits low into long, near-level limbs; a dense, dark evergreen dome twice
    # as wide as it is tall, its rim sweeping down toward the ground.
    "liveoak": Species(**{**BASE, "name": "liveoak", "H": 11.0, "R": 8.5, "cy": 6.0, "ry": 4.6, "base": 2.4,
                          "rim_drop": 2.6, "min_y": 1.3, "points": 5200, "trunks": one_trunk(2.4, 0.08), "trunk_r": 0.6, "cards_per_tip": 2,
                          "tropism": (0, -0.12, 0), "inertia": 0.45, "wiggle": 0.16, "card": 1.25, "ao_scale": 40.0,
                          "inner_leaves": 0.7, "leaf_rough": 0.42, "translucency": 0.35, "shell": 5.0, "lump": 0.16}),
    # Cedar elm: a straight trunk forking into upright limbs, an oval, slightly vase-shaped crown of small leaves,
    # its twig ends hanging a little.
    "cedarelm": Species(**{**BASE, "name": "cedarelm", "H": 13.0, "R": 6.0, "cy": 8.4, "ry": 4.8, "base": 3.4,
                           "points": 4200, "trunks": one_trunk(3.6, 0.05), "trunk_r": 0.32, "tropism": (0, 0.05, 0), "cards_per_tip": 3,
                           "inner_leaves": 0.7, "card": 1.1, "card_lift": -0.15, "ao_scale": 24.0, "translucency": 0.55}),
    # Pecan: tall, with a straight trunk running well up into a tall oval crown of big compound leaves.
    "pecan": Species(**{**BASE, "name": "pecan", "H": 19.0, "R": 7.5, "cy": 12.6, "ry": 6.6, "base": 5.6,
                        "points": 4800, "trunks": one_trunk(7.5, 0.04), "trunk_r": 0.40, "tropism": (0, 0.14, 0), "cards_per_tip": 3,
                        "inner_leaves": 0.7, "D": 0.5, "di": 3.8, "dk": 0.9, "card": 1.4, "ao_scale": 22.0, "translucency": 0.6, "lump": 0.18}),
    # Ashe juniper ("cedar"): several crooked stems from the ground, a dense, dark, ragged crown down to the ground.
    "juniper": Species(**{**BASE, "name": "juniper", "H": 9.0, "R": 4.0, "cy": 4.6, "ry": 4.4, "base": 0.6,
                          "points": 2300, "trunks": many_trunks(2, 4, 0.18, 0.14, 1.2), "trunk_r": 0.17, "tropism": (0, 0.1, 0),
                          "D": 0.34, "di": 2.4, "dk": 0.55, "wiggle": 0.22, "card": 0.8, "inner_leaves": 0.85, "cards_per_tip": 3,
                          "card_normal": 0.2, "ao_scale": 30.0, "leaf_rough": 0.7, "translucency": 0.15, "lump": 0.24,
                          "shell": 3.0, "flare": 0.2}),
    # Crepe myrtle: three to five smooth, sinewy stems from the ground in a vase, a small crown of little leaves and
    # pink summer flowers.
    "crepemyrtle": Species(**{**BASE, "name": "crepemyrtle", "H": 6.5, "R": 3.2, "cy": 4.5, "ry": 2.0, "base": 2.2,
                              "points": 1600, "trunks": many_trunks(3, 5, 0.12, 0.38, 2.4), "trunk_r": 0.09, "tropism": (0, 0.15, 0),
                              "D": 0.3, "di": 2.0, "dk": 0.5, "twig_r": 0.008, "leaf_r": 0.022, "card": 0.8, "cards_per_tip": 3, "inner_leaves": 0.7,
                              "ao_scale": 18.0, "flare": 0.1, "min_wood": 0.008, "min_wood_far": 0.025}),
    # Bald cypress: one straight trunk to the top with a flared, fluted foot, in a narrow cone of level branches and
    # soft feathery foliage.
    "cypress": Species(**{**BASE, "name": "cypress", "crown": "cone", "H": 22.0, "R": 5.5, "cy": 10.0, "ry": 9.0,
                          "base": 3.0, "cone_power": 1.1, "points": 3000, "trunks": one_trunk(20.5, 0.02), "trunk_r": 0.52,
                          "tropism": (0, -0.05, 0), "inertia": 0.5, "D": 0.45, "di": 3.0, "dk": 0.8, "card": 1.3, "cards_per_tip": 3, "inner_leaves": 0.8,
                          "ao_scale": 22.0, "translucency": 0.55, "flare": 0.9, "leaf_rough": 0.6}),
    # A yard shrub (yaupon holly, Texas sage): a dense, rounded mass of small dark leaves on many stems from the ground.
    "bush": Species(**{**BASE, "name": "bush", "H": 1.8, "R": 1.2, "cy": 0.95, "ry": 0.85, "base": 0.15, "min_y": 0.1,
                       "points": 1400, "trunks": many_trunks(4, 6, 0.08, 0.3, 0.25), "trunk_r": 0.03, "twig_r": 0.005,
                       "leaf_r": 0.012, "D": 0.12, "di": 0.7, "dk": 0.18, "card": 0.42, "cards_per_tip": 2, "inner_leaves": 0.8,
                       "ao_scale": 30.0, "flare": 0.0, "min_wood": 0.008, "min_wood_far": 0.02, "shell": 3.5, "lump": 0.15,
                       "translucency": 0.3, "leaf_rough": 0.45}),
}


def leaf_sets():
    print("leaves")
    np.random.seed(7)
    l9 = extract_leaves("LeafSet009")
    print(f"  {len(l9)} leaves from LeafSet009")
    out = {}
    rng = np.random.default_rng(11)
    twig = (0.30, 0.24, 0.18)
    # Live oak: small, leathery, dark glossy leaves, narrower than the scans.
    out["liveoak"] = build_atlas("liveoak", [twig_spray(l9, rng, 120, 44, 1.6, (0.20, 0.27, 0.11), 0.35, twig, spread=60, bright=0.95)
                                             for _ in range(4)])
    out["cedarelm"] = build_atlas("cedarelm", [twig_spray(l9, rng, 110, 42, 1.25, (0.29, 0.36, 0.13), 0.45, twig, spread=70)
                                               for _ in range(4)])
    out["pecan"] = build_atlas("pecan", [pinnate_spray(l9, rng, (0.33, 0.40, 0.14), 0.4, (0.36, 0.32, 0.22)) for _ in range(4)])
    out["crepemyrtle"] = build_atlas("crepemyrtle", [twig_spray(l9, rng, 90, 40, 1.35, (0.23, 0.33, 0.12), 0.45, (0.42, 0.33, 0.27),
                                                                spread=60, flowers=myrtle_flowers if k < 3 else None) for k in range(4)])
    out["juniper"] = build_atlas("juniper", [scale_spray(rng, (0.17, 0.23, 0.15), (0.10, 0.14, 0.10), berries=k % 2 == 0) for k in range(4)])
    out["bush"] = build_atlas("bush", [twig_spray(l9, rng, 140, 34, 1.3, (0.18, 0.26, 0.10), 0.35, twig, spread=65, bright=0.95)
                                       for _ in range(4)])
    out["cypress"] = build_atlas("cypress", [feather_spray(rng, (0.36, 0.45, 0.16)) for _ in range(4)])
    return out


def barks():
    print("bark")
    return {
        "liveoak": build_bark("liveoak", "Bark001", (0.24, 0.21, 0.18), 1.25),
        "cedarelm": build_bark("cedarelm", "Bark012", (0.40, 0.37, 0.32), 1.1),
        "pecan": build_bark("pecan", "Bark001", (0.36, 0.32, 0.27), 1.1),
        "juniper": build_bark("juniper", "Bark014", (0.40, 0.29, 0.22), 1.2),
        "crepemyrtle": build_bark("crepemyrtle", "Bark006", (0.62, 0.52, 0.42), 0.9),
        "cypress": build_bark("cypress", "Bark014", (0.45, 0.33, 0.25), 1.1),
        "bush": build_bark("bush", "Bark006", (0.36, 0.31, 0.26), 1.0, size=256),
    }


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
    only = set(sys.argv[2:])
    leaves = leaf_sets()
    bark = barks()
    grass = grass_cards() if not only or "grass" in only else None
    manifest_path = os.path.join(OUT, "trees.json")
    manifest = json.load(open(manifest_path)) if os.path.exists(manifest_path) else {"species": {}}
    for name, sp in SPECIES.items():
        if only and name not in only:
            continue
        print(name)
        variants = [build_tree(sp, v, 1000 + 97 * k + sum(map(ord, name)), leaves[name], bark[name]) for k, v in enumerate("abc")]
        manifest["species"][name] = {"variants": variants, "source": "generated"}
    if grass:
        manifest["grass"] = grass
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=1)
    print("wrote", manifest_path)


if __name__ == "__main__":
    main()
