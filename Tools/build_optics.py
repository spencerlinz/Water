#!/usr/bin/env python3
"""Makes the sights a gun can be fitted with at a buy station: a holographic sight (a window on a box, with a ring and
dot), a digital sight on the holographic's housing (its window a screen fed by a camera in the nose), a tube red dot,
a 2x magnified red dot, a 3x prism sight, and for a handgun's slide a small red dot and the digital sight at three
quarters of its size.

Usage: python3 -I Tools/build_optics.py <project root> [name ...]   (no names: all of them)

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


def cylinder_x(m, centre, radius, x0, x1, uv, sides=24):
    """A closed cylinder lying along X, from x0 to x1, round (y, z) `centre`."""
    cy, cz = centre
    rows = []
    for k, (x, r) in enumerate([(x0, 0.0001), (x0, radius), (x1, radius), (x1, 0.0001)]):
        rows.append([((x, cy + math.cos(2 * math.pi * s / sides) * r, cz + math.sin(2 * math.pi * s / sides) * r), uv(s / sides, k / 3)) for s in range(sides + 1)])
    m.grid(rows, wrap=False)


def cylinder_z(m, centre, radius, z0, z1, uv, sides=16):
    """A knob standing out sideways (+Z), from z0 to z1."""
    cx, cy = centre
    rows = []
    for k, (z, r) in enumerate([(z0, 0.0001), (z0, radius), (z1, radius), (z1, 0.0001)]):
        rows.append([((cx + math.cos(2 * math.pi * s / sides) * r, cy + math.sin(2 * math.pi * s / sides) * r, z), uv(s / sides, k / 3)) for s in range(sides + 1)])
    m.grid(rows, wrap=False)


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


def digital(scale=1.0, lever=True):
    """A digital sight, on the holographic's housing: the same long, low box and the same wide window in its thin hood,
    so it is looked through the same way, but the window is a screen, fed by a camera whose round lens looks out of a
    taller housing at the front, and that picks people out of the picture. It is the same size overall as the
    holographic, so it stands on a gun just where that does. Its finish (`pictures`, digital) is flat dark earth, with
    the lens's glass where the others have bright steel. `scale` makes it smaller all over; without `lever` it has no
    throw lever, being screwed down rather than clamped to a rail."""
    m = Mesh()
    win_lo, win_hi, half = 0.0300, 0.0640, 0.0200
    axis = (win_lo + win_hi) / 2
    t = 0.0016
    # The clamp on the rail, the body under the window, and the camera's housing at the front, square and taller than
    # the holographic's nose.
    box(m, (-0.046, 0.0, -0.0125), (0.046, 0.0085, 0.0125), ALU)
    box(m, (-0.046, 0.0085, -0.0175), (0.020, win_lo, 0.0175), ALU)
    box(m, (0.020, 0.0085, -0.0175), (0.044, 0.0290, 0.0175), ALU)
    # The lens: a ring standing out of the housing's front, open at its face, and the glass set back inside it.
    lens_y, ring, glass = 0.0190, 0.0086, 0.0066
    lathe(m, [(0.040, ring), (0.0500, ring), (0.0500, glass), (0.0475, glass)], ALU, sides=32, centre=(lens_y, 0.0))
    cylinder_x(m, (lens_y, 0.0), glass, 0.0470, 0.0478, STEEL, sides=32)
    # The hood: thin sides and roof, and a lip round the window at the front, as the holographic's.
    box(m, (-0.040, win_lo - 0.002, -half - t), (0.016, win_hi, -half), ALU)
    box(m, (-0.040, win_lo - 0.002, half), (0.016, win_hi, half + t), ALU)
    box(m, (-0.040, win_hi, -half - t), (0.016, win_hi + t, half + t), ALU)
    frame(m, 0.012, 0.016, (win_lo - 0.002, win_hi + t, -half - t, half + t), (win_lo + 0.001, win_hi - 0.001, -half + 0.001, half - 0.001), ALU)
    # The screen's black bezel, a little wider than the holographic's glass edge, partway along the hood.
    frame(m, -0.004, -0.002, (win_lo, win_hi, -half, half), (win_lo + 0.0014, win_hi - 0.0014, -half + 0.0014, half - 0.0014), INSIDE)
    # On the back, under the window: a small status screen in the lens's glass with a button either side; then the
    # battery cap on the body's side, and the throw lever, in black.
    box(m, (-0.050, 0.0120, -0.0085), (-0.046, 0.0230, 0.0085), STEEL)
    for z in (-0.0135, 0.0135):
        box(m, (-0.049, 0.0145, z - 0.0022), (-0.046, 0.0205, z + 0.0022), RUBBER)
    cylinder_z(m, (-0.022, 0.0190), 0.0065, 0.0175, 0.0205, ALU)
    if lever:
        box(m, (-0.030, 0.0015, 0.0125), (-0.006, 0.0075, 0.0158), RUBBER)
    if scale != 1.0:
        m.p = [q * scale for q in m.p]
    return m, axis * scale


def digital_mini():
    """The digital sight for a handgun's slide: the rifle's at three quarters of its size every way, so its screen is
    three quarters as wide and as tall, screwed to the slide through its foot (no lever)."""
    return digital(0.75, lever=False)


def mini_red_dot():
    """A small red dot for a handgun's slide, built as the rifle's is: a square window with no top, two thin posts
    either side of the glass on a low base that holds the emitter at the back."""
    m = Mesh()
    win_lo, win_hi, half, post = 0.0085, 0.0270, 0.0100, 0.0016
    axis = (win_lo + win_hi) / 2
    x0, x1 = 0.0080, 0.0130
    box(m, (-0.0235, 0.0, -half - post), (0.0235, 0.0060, half + post), ALU)
    # The emitter's housing at the back, low, and the sill under the glass.
    box(m, (-0.0235, 0.0060, -0.0060), (-0.0150, 0.0100, 0.0060), ALU)
    box(m, (x0, 0.0060, -half - post), (x1, win_lo, half + post), ALU)
    # The two posts, open at the top.
    box(m, (x0, win_lo, -half - post), (x1, win_hi, -half), ALU)
    box(m, (x0, win_lo, half), (x1, win_hi, half + post), ALU)
    # The glass's thin edge along the sill and up the posts, and the two screws down through the base.
    mid = (x0 + x1) / 2
    box(m, (mid - 0.0006, win_lo, -half), (mid + 0.0006, win_lo + 0.0006, half), INSIDE)
    box(m, (mid - 0.0006, win_lo, -half), (mid + 0.0006, win_hi - 0.0015, -half + 0.0006), INSIDE)
    box(m, (mid - 0.0006, win_lo, half - 0.0006), (mid + 0.0006, win_hi - 0.0015, half), INSIDE)
    for x in (-0.018, 0.000):
        cylinder_y(m, (x, 0.0), 0.0022, 0.0055, 0.0068, STEEL, sides=8)
    return m, axis


def pictures(out, name, digital=False):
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
    # The digital sight's: flat dark earth, matt, a cerakote rather than anodising.
    base = np.array([0.50, 0.43, 0.32]) if digital else np.array([0.034, 0.036, 0.040])
    colour[alu] = (base * (0.85 + 0.25 * grain[..., None] + 0.2 * (blotch[..., None] - 0.5)))[alu]
    rough[alu] = (0.55 + 0.12 * grain if digital else 0.40 + 0.12 * grain)[alu]
    metal[alu] = 0.0 if digital else 0.35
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
    if digital:
        # The camera's lens: coated glass, nearly black, a deep blue-violet in what it reflects.
        colour[st] = np.array([0.020, 0.024, 0.045])
        rough[st] = 0.06
        metal[st] = 0.0
    else:
        colour[st] = (np.array([0.36, 0.36, 0.35]) * (0.85 + 0.3 * grain[..., None]))[st]
        rough[st] = 0.32
        metal[st] = 1.0
    Image.fromarray((np.clip(colour, 0, 1) * 255).astype(np.uint8)).save(os.path.join(out, name + "_albedo.jpg"), quality=92)
    Image.fromarray((np.clip(np.stack([ao, rough, metal], axis=-1), 0, 1) * 255).astype(np.uint8)).save(os.path.join(out, name + "_orm.jpg"), quality=92)


def write(name, mesh, axis):
    out = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(out, exist_ok=True)
    pictures(out, name, digital=name.startswith("optic_digital"))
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
    wanted = set(sys.argv[2:])
    for name, make in [("optic_reddot", red_dot), ("optic_holo", holo), ("optic_digital", digital), ("optic_digital_mini", digital_mini), ("optic_mini", mini_red_dot)]:
        if wanted and name not in wanted:
            continue
        mesh, axis = make()
        write(name, mesh, axis)


if __name__ == "__main__":
    main()
