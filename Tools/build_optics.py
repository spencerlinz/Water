#!/usr/bin/env python3
"""Makes the sights a gun can be fitted with at a buy station: a holographic sight (a window on a box, with a ring and
dot), a tube red dot, a 2x magnified red dot, a 3x prism sight, and a small red dot for a handgun's slide.

Usage: python3 -I Tools/build_optics.py <project root>

Each lies along +X (the muzzle's way), with +Y up and the middle of its foot at the origin, as the game stands every
model it loads. Looking down a magnified sight, the game shows its eyepiece in the HUD instead of the model. The line through each sight is printed: how high above its foot and how long it is, which the game's
`Sight` keeps. Writes Assets/models/optic_<name>/. Needs numpy and Pillow. Original work, dedicated to the public
domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.abspath(sys.argv[1])


class Mesh:
    def __init__(self):
        self.p, self.uv, self.idx = [], [], []

    def grid(self, rows, wrap, flip=False):
        start, count = len(self.p), len(rows[0])
        for row in rows:
            for pos, uv in row:
                self.p.append(np.array(pos, dtype=np.float64))
                self.uv.append(uv)
        for r in range(len(rows) - 1):
            for c in range(count if wrap else count - 1):
                a, b = start + r * count + c, start + r * count + (c + 1) % count
                d, e = a + count, b + count
                self.idx += [(a, d, b), (b, d, e)] if flip else [(a, b, d), (b, e, d)]

    def finish(self):
        p = np.array(self.p)
        n = np.zeros_like(p)
        for a, b, c in self.idx:
            face = np.cross(p[b] - p[a], p[c] - p[a])
            n[a] += face
            n[b] += face
            n[c] += face
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
        return p.astype(np.float32), n.astype(np.float32), np.array(self.uv, dtype=np.float32), np.array(self.idx, dtype=np.uint32).reshape(-1)


# The picture is four squares: anodised aluminium, rubber, the flat black inside a tube, and bright steel.
ALU = lambda u, v: (0.02 + u * 0.46, 0.02 + v * 0.46)
RUBBER = lambda u, v: (0.52 + u * 0.46, 0.02 + v * 0.46)
INSIDE = lambda u, v: (0.02 + u * 0.46, 0.52 + v * 0.46)
STEEL = lambda u, v: (0.52 + u * 0.46, 0.52 + v * 0.46)


def lathe(m, profile, uv, sides=40, centre=(0.0, 0.0), squash=1.0):
    """Turns a profile of (x, radius) round an axis along X through `centre` (y, z). Faces point away from the
    axis where the profile runs forward (+X) and toward it where it runs back, so a profile that goes out along the
    outside and back along the inside makes a hollow tube seen from both sides."""
    cy, cz = centre
    n = len(profile)
    rows = []
    for k, (x, r) in enumerate(profile):
        rows.append([((x, cy + math.cos(2 * math.pi * s / sides) * r * squash, cz + math.sin(2 * math.pi * s / sides) * r), uv(s / sides, k / max(n - 1, 1)))
                     for s in range(sides + 1)])
    m.grid(rows, wrap=False)


def box(m, low, high, uv):
    (x0, y0, z0), (x1, y1, z1) = low, high
    faces = [
        [(x0, y1, z0), (x1, y1, z0), (x0, y1, z1), (x1, y1, z1)], [(x0, y0, z1), (x1, y0, z1), (x0, y0, z0), (x1, y0, z0)],
        [(x0, y0, z0), (x1, y0, z0), (x0, y1, z0), (x1, y1, z0)], [(x0, y1, z1), (x1, y1, z1), (x0, y0, z1), (x1, y0, z1)],
        [(x1, y0, z0), (x1, y0, z1), (x1, y1, z0), (x1, y1, z1)], [(x0, y0, z1), (x0, y0, z0), (x0, y1, z1), (x0, y1, z0)],
    ]
    for f in faces:
        m.grid([[(f[0], uv(0, 0)), (f[1], uv(1, 0))], [(f[2], uv(0, 1)), (f[3], uv(1, 1))]], wrap=False, flip=True)


def frame(m, x0, x1, outer, inner, uv):
    """A rectangular window frame along X: `outer` and `inner` are (y0, y1, z0, z1)."""
    oy0, oy1, oz0, oz1 = outer
    iy0, iy1, iz0, iz1 = inner
    box(m, (x0, iy1, oz0), (x1, oy1, oz1), uv)   # top
    box(m, (x0, oy0, oz0), (x1, iy0, oz1), uv)   # bottom
    box(m, (x0, iy0, oz0), (x1, iy1, iz0), uv)   # left
    box(m, (x0, iy0, iz1), (x1, iy1, oz1), uv)   # right


def cylinder_y(m, centre, radius, y0, y1, uv, sides=16):
    """An upright knob: a closed cylinder standing from y0 to y1."""
    cx, cz = centre
    rows = []
    for k, (y, r) in enumerate([(y0, 0.0001), (y0, radius), (y1, radius), (y1, 0.0001)]):
        rows.append([((cx + math.cos(2 * math.pi * s / sides) * r, y, cz - math.sin(2 * math.pi * s / sides) * r), uv(s / sides, k / 3)) for s in range(sides + 1)])
    m.grid(rows, wrap=False)


def cylinder_z(m, centre, radius, z0, z1, uv, sides=16):
    """A knob standing out sideways (+Z), from z0 to z1."""
    cx, cy = centre
    rows = []
    for k, (z, r) in enumerate([(z0, 0.0001), (z0, radius), (z1, radius), (z1, 0.0001)]):
        rows.append([((cx + math.cos(2 * math.pi * s / sides) * r, cy + math.sin(2 * math.pi * s / sides) * r, z), uv(s / sides, k / 3)) for s in range(sides + 1)])
    m.grid(rows, wrap=False)


def ring_mount(m, axis, xs, ring_r, width=0.011):
    """A rail clamp under a tube: a foot on the rail, a riser, and a ring round the tube at each of `xs`."""
    x0, x1 = min(xs) - width, max(xs) + width
    box(m, (x0 - 0.004, 0.0, -0.0115), (x1 + 0.004, 0.0085, 0.0115), ALU)             # the clamp on the rail
    box(m, (x0, 0.0085, -0.0075), (x1, axis - ring_r + 0.003, 0.0075), ALU)           # the riser
    box(m, (x0 + 0.004, 0.0015, 0.0115), (x0 + 0.020, 0.0075, 0.0145), STEEL)       # the throw lever
    for x in xs:
        lathe(m, [(x - width / 2, ring_r + 0.0025), (x + width / 2, ring_r + 0.0025)], ALU, centre=(axis, 0))
        lathe(m, [(x + width / 2, ring_r + 0.0025), (x + width / 2, ring_r)], ALU, centre=(axis, 0))
        lathe(m, [(x - width / 2, ring_r), (x - width / 2, ring_r + 0.0025)], ALU, centre=(axis, 0))
        # The ring's cap screws, either side of the top.
        for z in (-0.009, 0.009):
            cylinder_y(m, (x, z), 0.0018, axis + ring_r * 0.75, axis + ring_r + 0.0035, STEEL, sides=8)


def tube(m, axis, x0, x1, r_out, r_in, uv=ALU, inside=INSIDE):
    """A hollow tube from x0 to x1: its outside, its two end faces, and the flat black inside (none with `inside=None`)."""
    lathe(m, [(x0, r_in), (x0, r_out), (x1, r_out), (x1, r_in)], uv, centre=(axis, 0))
    if inside is not None:
        lathe(m, [(x1, r_in), (x0, r_in)], inside, centre=(axis, 0))


def red_dot():
    """An open reflex sight: a square window with no top, two thin posts standing up either side of the glass from
    a low body that holds the emitter, so looking through it there is little but the dot, the glass and two lines."""
    m = Mesh()
    axis = 0.044
    half, post, win_lo, win_hi, x0, x1 = 0.0195, 0.0022, 0.0230, 0.0640, 0.004, 0.012
    # The clamp on the rail, its throw lever, and the low body.
    box(m, (-0.026, 0.0, -0.0115), (0.022, 0.0085, 0.0115), ALU)
    box(m, (-0.020, 0.0015, 0.0115), (-0.004, 0.0075, 0.0145), STEEL)
    box(m, (-0.024, 0.0085, -half - post), (0.016, 0.0150, half + post), ALU)
    # The emitter, low at the back, and the brightness buttons on the body's side.
    box(m, (-0.022, 0.0150, -0.0045), (-0.012, 0.0195, 0.0045), ALU)
    for x in (-0.010, 0.000):
        box(m, (x, 0.0095, half + post), (x + 0.006, 0.0135, half + post + 0.0015), RUBBER)
    # The sill under the glass, and the two posts either side of it, open at the top.
    box(m, (x0, 0.0150, -half - post), (x1, win_lo, half + post), ALU)
    box(m, (x0, win_lo, -half - post), (x1, win_hi, -half), ALU)
    box(m, (x0, win_lo, half), (x1, win_hi, half + post), ALU)
    # The edge of the glass along the sill and up the posts.
    mid = (x0 + x1) / 2
    box(m, (mid - 0.0008, win_lo, -half), (mid + 0.0008, win_lo + 0.0008, half), INSIDE)
    box(m, (mid - 0.0008, win_lo, -half), (mid + 0.0008, win_hi - 0.002, -half + 0.0008), INSIDE)
    box(m, (mid - 0.0008, win_lo, half - 0.0008), (mid + 0.0008, win_hi - 0.002, half), INSIDE)
    return m, axis


def red_dot_2x():
    """A magnified red dot: a fatter, longer tube with a big objective bell and a rubber eyecup, 2x."""
    m = Mesh()
    axis = 0.050
    tube(m, axis, -0.046, 0.040, 0.0170, 0.0145)
    tube(m, axis, 0.040, 0.074, 0.0225, 0.0195)
    lathe(m, [(0.040, 0.0170), (0.046, 0.0225)], ALU, centre=(axis, 0))
    tube(m, axis, -0.070, -0.042, 0.0200, 0.0160)
    tube(m, axis, -0.082, -0.068, 0.0215, 0.0165, uv=RUBBER)
    cylinder_y(m, (-0.004, 0.0), 0.0082, axis + 0.013, axis + 0.0255, ALU)
    cylinder_y(m, (-0.004, 0.0), 0.0055, axis + 0.0255, axis + 0.028, STEEL)
    cylinder_z(m, (-0.004, axis), 0.0082, 0.013, 0.0255, ALU)
    cylinder_z(m, (-0.004, axis), 0.0055, 0.0255, 0.028, STEEL)
    cylinder_z(m, (0.0, axis), 0.0100, -0.029, -0.013, ALU)
    # A short rail along the top, for a light or a backup sight.
    box(m, (-0.030, axis + 0.016, -0.0055), (0.026, axis + 0.0215, 0.0055), ALU)
    ring_mount(m, axis, [-0.026, 0.024], 0.0170)
    return m, axis


def prism_3x():
    """A 3x prism sight: an objective tube in front of a squared-off prism housing, an eyepiece behind, on its own
    flat-top base."""
    m = Mesh()
    axis = 0.052
    # The prism housing: square, with chamfered top corners.
    box(m, (-0.034, axis - 0.0185, -0.0195), (0.016, axis + 0.0150, 0.0195), ALU)
    box(m, (-0.032, axis + 0.0150, -0.0150), (0.014, axis + 0.0195, 0.0150), ALU)
    # The objective: a tube flaring forward.
    tube(m, axis, 0.016, 0.032, 0.0165, 0.0140)
    tube(m, axis, 0.032, 0.068, 0.0205, 0.0175)
    lathe(m, [(0.032, 0.0165), (0.038, 0.0205)], ALU, centre=(axis, 0))
    # The eyepiece and its rubber.
    tube(m, axis, -0.064, -0.034, 0.0175, 0.0140)
    tube(m, axis, -0.074, -0.060, 0.0190, 0.0145, uv=RUBBER)
    # Turrets on top and right, the illumination dial on the left.
    cylinder_y(m, (-0.010, 0.0), 0.0080, axis + 0.0195, axis + 0.0275, ALU)
    cylinder_z(m, (-0.010, axis), 0.0080, 0.0195, 0.0275, ALU)
    cylinder_z(m, (-0.012, axis), 0.0105, -0.0290, -0.0195, ALU)
    cylinder_z(m, (-0.012, axis), 0.0070, -0.0310, -0.0290, STEEL)
    # Its own base: a block from the rail up to the housing, with two throw levers.
    box(m, (-0.036, 0.0, -0.0120), (0.018, 0.0085, 0.0120), ALU)
    box(m, (-0.032, 0.0085, -0.0100), (0.014, axis - 0.0180, 0.0100), ALU)
    for x in (-0.026, 0.004):
        box(m, (x, 0.0015, 0.0120), (x + 0.012, 0.0075, 0.0150), STEEL)
    return m, axis


def holo():
    """A holographic sight: a long, low box that carries the batteries, and over its back half a big window in a thin
    hood, open at the back, that the ring-and-dot is projected into."""
    m = Mesh()
    win_lo, win_hi, half = 0.0300, 0.0640, 0.0200
    axis = (win_lo + win_hi) / 2
    t = 0.0016
    # The clamp on the rail, the body under the window, and a nose that steps down at the front.
    box(m, (-0.046, 0.0, -0.0125), (0.046, 0.0085, 0.0125), ALU)
    box(m, (-0.046, 0.0085, -0.0175), (0.020, win_lo, 0.0175), ALU)
    box(m, (0.020, 0.0085, -0.0160), (0.050, 0.0240, 0.0160), ALU)
    # The hood: thin sides and roof, and a lip round the window at the front.
    box(m, (-0.040, win_lo - 0.002, -half - t), (0.016, win_hi, -half), ALU)
    box(m, (-0.040, win_lo - 0.002, half), (0.016, win_hi, half + t), ALU)
    box(m, (-0.040, win_hi, -half - t), (0.016, win_hi + t, half + t), ALU)
    frame(m, 0.012, 0.016, (win_lo - 0.002, win_hi + t, -half - t, half + t), (win_lo + 0.001, win_hi - 0.001, -half + 0.001, half - 0.001), ALU)
    # The glass's thin black edge, partway along the hood.
    frame(m, -0.004, -0.002, (win_lo, win_hi, -half, half), (win_lo + 0.0009, win_hi - 0.0009, -half + 0.0009, half - 0.0009), INSIDE)
    # The buttons on the back, the battery cap and the throw lever.
    for z in (-0.0085, 0.0085):
        box(m, (-0.050, 0.0130, z - 0.004), (-0.046, 0.0220, z + 0.004), RUBBER)
    cylinder_z(m, (0.034, 0.0165), 0.0070, 0.0160, 0.0200, ALU)
    box(m, (-0.030, 0.0015, 0.0125), (-0.006, 0.0075, 0.0158), STEEL)
    return m, axis


def mini_red_dot():
    """A small red dot for a pistol's slide: a sloped hood round an open window, on a low base."""
    m = Mesh()
    win_lo, win_hi = 0.0085, 0.0270
    axis = (win_lo + win_hi) / 2
    box(m, (-0.0235, 0.0, -0.0128), (0.0235, 0.0060, 0.0128), ALU)
    # The housing at the back that holds the emitter, and the hood round the window in front of it.
    box(m, (-0.0235, 0.0060, -0.0128), (-0.0130, 0.0115, 0.0128), ALU)
    frame(m, 0.0060, 0.0150, (0.0050, 0.0310, -0.0128, 0.0128), (win_lo, win_hi, -0.0098, 0.0098), ALU)
    box(m, (-0.0130, 0.0060, -0.0128), (0.0060, 0.0090, -0.0098), ALU)
    box(m, (-0.0130, 0.0060, 0.0098), (0.0060, 0.0090, 0.0128), ALU)
    # The glass's surround, and the two screws down through the base.
    frame(m, 0.0090, 0.0110, (win_lo - 0.001, win_hi + 0.001, -0.0102, 0.0102), (win_lo + 0.0008, win_hi - 0.0008, -0.0092, 0.0092), INSIDE)
    for x in (-0.018, 0.018):
        cylinder_y(m, (x, 0.0), 0.0022, 0.0055, 0.0068, STEEL, sides=8)
    return m, axis


def pistol_2x():
    """A 2x for a handgun's slide: a short, slim tube on one low clamp, with a small objective bell and an eyecup."""
    m = Mesh()
    axis = 0.024
    tube(m, axis, -0.030, 0.022, 0.0105, 0.0088)
    tube(m, axis, 0.022, 0.040, 0.0135, 0.0115)
    lathe(m, [(0.022, 0.0105), (0.027, 0.0135)], ALU, centre=(axis, 0))
    tube(m, axis, -0.042, -0.028, 0.0122, 0.0095, uv=RUBBER)
    cylinder_y(m, (0.0, 0.0), 0.0058, axis + 0.009, axis + 0.0175, ALU)
    cylinder_z(m, (0.0, axis), 0.0058, 0.009, 0.0175, ALU)
    # One low clamp on the slide, with a ring round the tube at each end of it.
    box(m, (-0.020, 0.0, -0.0105), (0.016, 0.0055, 0.0105), ALU)
    box(m, (-0.016, 0.0055, -0.0065), (0.012, axis - 0.0095, 0.0065), ALU)
    for x in (-0.012, 0.008):
        lathe(m, [(x - 0.004, 0.0128), (x + 0.004, 0.0128)], ALU, centre=(axis, 0))
        lathe(m, [(x + 0.004, 0.0128), (x + 0.004, 0.0105)], ALU, centre=(axis, 0))
        lathe(m, [(x - 0.004, 0.0105), (x - 0.004, 0.0128)], ALU, centre=(axis, 0))
    for x in (-0.017, 0.013):
        cylinder_y(m, (x, 0.0), 0.0018, 0.0045, 0.0062, STEEL, sides=8)
    return m, axis


def pistol_3x():
    """A 3x for a handgun's slide: a compact prism housing on its own low base, a short objective and eyepiece."""
    m = Mesh()
    axis = 0.027
    box(m, (-0.020, axis - 0.0115, -0.0125), (0.012, axis + 0.0105, 0.0125), ALU)
    box(m, (-0.018, axis + 0.0105, -0.0095), (0.010, axis + 0.0135, 0.0095), ALU)
    tube(m, axis, 0.012, 0.022, 0.0110, 0.0092)
    tube(m, axis, 0.022, 0.044, 0.0140, 0.0120)
    lathe(m, [(0.022, 0.0110), (0.027, 0.0140)], ALU, centre=(axis, 0))
    tube(m, axis, -0.036, -0.020, 0.0115, 0.0092)
    tube(m, axis, -0.044, -0.033, 0.0125, 0.0094, uv=RUBBER)
    cylinder_y(m, (-0.004, 0.0), 0.0060, axis + 0.0135, axis + 0.0195, ALU)
    cylinder_z(m, (-0.004, axis), 0.0060, 0.0125, 0.0185, ALU)
    cylinder_z(m, (-0.006, axis), 0.0075, -0.0195, -0.0125, ALU)
    box(m, (-0.022, 0.0, -0.0105), (0.014, 0.0055, 0.0105), ALU)
    box(m, (-0.018, 0.0055, -0.0090), (0.010, axis - 0.0110, 0.0090), ALU)
    for x in (-0.017, 0.009):
        cylinder_y(m, (x, 0.0), 0.0018, 0.0045, 0.0062, STEEL, sides=8)
    return m, axis


def pictures(out, name):
    size = 512
    rng = np.random.default_rng(11)
    grain = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.0)), dtype=np.float32) / 255.0
    blotch = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(10)), dtype=np.float32) / 255.0
    ys, xs = np.mgrid[0:size, 0:size] / size
    top, left = ys < 0.5, xs < 0.5
    colour = np.zeros((size, size, 3), dtype=np.float32)
    rough = np.zeros((size, size), dtype=np.float32)
    metal = np.zeros((size, size), dtype=np.float32)
    ao = np.ones((size, size), dtype=np.float32)
    # Black anodised aluminium: very dark, a faint blue-grey sheen, a little wear in the grain.
    alu = top & left
    colour[alu] = (np.array([0.034, 0.036, 0.040]) * (0.85 + 0.25 * grain[..., None] + 0.2 * (blotch[..., None] - 0.5)))[alu]
    rough[alu] = (0.40 + 0.12 * grain)[alu]
    metal[alu] = 0.35
    # Rubber: flatter and blacker.
    rub = top & ~left
    colour[rub] = (np.array([0.022, 0.022, 0.022]) * (0.9 + 0.2 * grain[..., None]))[rub]
    rough[rub] = 0.88
    metal[rub] = 0.0
    # The inside of a tube: as black as paint gets.
    ins = ~top & left
    colour[ins] = 0.008
    rough[ins] = 0.95
    metal[ins] = 0.0
    ao[ins] = 0.5
    # Bright steel: screws and levers.
    st = ~top & ~left
    colour[st] = (np.array([0.36, 0.36, 0.35]) * (0.85 + 0.3 * grain[..., None]))[st]
    rough[st] = 0.32
    metal[st] = 1.0
    Image.fromarray((np.clip(colour, 0, 1) * 255).astype(np.uint8)).save(os.path.join(out, name + "_albedo.jpg"), quality=92)
    Image.fromarray((np.clip(np.stack([ao, rough, metal], axis=-1), 0, 1) * 255).astype(np.uint8)).save(os.path.join(out, name + "_orm.jpg"), quality=92)


def write(name, mesh, axis):
    out = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(out, exist_ok=True)
    pictures(out, name)
    p, n, uv, idx = mesh.finish()
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(out, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_optics.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}, "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": name + "_albedo.jpg"}, {"uri": name + "_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(out, name + ".gltf"), "w"), separators=(",", ":"))
    lo, hi = p.min(0), p.max(0)
    # The game stands a model on the middle of its foot: say where the line of sight is from there.
    mid = (lo[0] + hi[0]) / 2
    print("%-16s %5d triangles  length %.1f mm  sight line %.1f mm over the foot, %.1f mm behind the middle  (x %.1f..%.1f)"
          % (name, len(idx) // 3, (hi[0] - lo[0]) * 1000, (axis - lo[1]) * 1000, mid * 1000, lo[0] * 1000, hi[0] * 1000))


def main():
    for name, make in [("optic_reddot", red_dot), ("optic_reddot2x", red_dot_2x), ("optic_prism3x", prism_3x), ("optic_holo", holo), ("optic_mini", mini_red_dot), ("optic_pistol2x", pistol_2x), ("optic_pistol3x", pistol_3x)]:
        mesh, axis = make()
        write(name, mesh, axis)


if __name__ == "__main__":
    main()
