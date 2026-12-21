"""Paints the tiling materials the street props are made of (`Tools/build_street_props.py`), and their stencils:
sawn pine, painted steel (chipped and streaked), galvanised steel, tyre rubber, and a sheet of printed marks. Everything
is worked out here from noise; no source pictures. Written block compressed, as the other props' pictures are.

    python3 -I Tools/build_street_textures.py [preview.jpg]        (from the project root; needs numpy and Pillow)

Original work, dedicated to the public domain (CC0).
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(ROOT, "Tools"))
from bc_encode import write_ktx  # noqa: E402

OUT = os.path.join(ROOT, "Assets", "models", "prop_textures")
rng = np.random.default_rng(20261221)


def noise(n, sx, sy, seed=None, power=2.0):
    """Smooth noise that tiles, -1..1 or so (unit variance), its features about `sx` by `sy` of the picture across."""
    g = np.random.default_rng(seed) if seed is not None else rng
    white = np.fft.rfft2(g.standard_normal((n, n)))
    fy = np.fft.fftfreq(n)[:, None] * n
    fx = np.fft.rfftfreq(n)[None, :] * n
    k = (fx * sx) ** power + (np.abs(fy) * sy) ** power
    f = np.fft.irfft2(white * np.exp(-k), s=(n, n))
    f -= f.mean()
    return f / (f.std() + 1e-9)


def fbm(n, s, octaves=5, seed=0, stretch=1.0):
    out = np.zeros((n, n))
    a = 1.0
    for o in range(octaves):
        out += a * noise(n, s * stretch / 2 ** o, s / 2 ** o, seed + o * 101)
        a *= 0.55
    return out / out.std()


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    t = t[..., None] if np.ndim(t) == 2 else t
    return np.asarray(a) * (1 - t) + np.asarray(b) * t


def normal_from(h, strength):
    """A normal map (glTF's way up: +y up the picture) from a height in units of pixels."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n


def u8(a):
    return np.clip(np.rint(a * 255), 0, 255).astype(np.uint8)


def rgba(a, alpha=None):
    a = u8(a)
    al = np.full(a.shape[:2] + (1,), 255, np.uint8) if alpha is None else u8(alpha)[..., None]
    return np.concatenate([a, al], -1)


def half(a):
    h, w = a.shape[:2]
    return a.reshape(h // 2, 2, w // 2, 2, -1).mean((1, 3))


def save(name, d, n, rough, metal, ao=None, paint=False, fine=True):
    ao = np.ones_like(rough) if ao is None else ao
    n = n if fine else half(n)
    write_ktx(os.path.join(OUT, f"dr_{name}{'_paint' if paint else ''}_d.ktx"), rgba(d), "bc1_srgb")
    write_ktx(os.path.join(OUT, f"dr_{name}_n.ktx"), rgba(n * 0.5 + 0.5), "bc5")
    arm = half(np.stack([ao, rough, metal], -1))
    write_ktx(os.path.join(OUT, f"dr_{name}_arm.ktx"), rgba(arm), "bc1")
    return u8(d)


def pine(n=1024):
    """Sawn softwood, a metre across, its grain along x: rings, fibres, knots, checks and a year of weather."""
    y, x = np.mgrid[0:n, 0:n] / n
    warp = noise(n, 0.55, 0.10, 3) * 0.012 + noise(n, 0.22, 0.05, 4) * 0.004
    v = y + warp
    # Knots push the rings aside round them.
    knots = np.zeros((n, n))
    g = np.random.default_rng(5)
    push = np.zeros((n, n))
    for _ in range(9):
        cx, cy, r = g.random(), g.random(), g.uniform(0.007, 0.015)
        dx = (x - cx + 0.5) % 1 - 0.5
        dy = (y - cy + 0.5) % 1 - 0.5
        d = np.sqrt((dx / 1.7) ** 2 + dy ** 2)
        push += np.sign(dy) * r * 1.6 * np.exp(-(d / (r * 3.2)) ** 2)
        knots = np.maximum(knots, smooth(r * 1.15, r * 0.7, d))
    v = v - push
    rings = v * 46 + noise(n, 0.35, 0.035, 8) * 0.35
    f = rings - np.floor(rings)
    late = smooth(0.35, 0.93, f) * smooth(1.0, 0.95, f)       # the dark band each summer's end leaves
    fibre = noise(n, 0.05, 0.0016, 11) * 0.6 + noise(n, 0.12, 0.004, 12) * 0.4
    tone = noise(n, 0.4, 0.03, 13)
    pale, dark = np.array([0.665, 0.545, 0.395]), np.array([0.475, 0.350, 0.225])
    c = mix(pale, dark, np.clip(late * 0.75 + 0.10 * tone + 0.07 * fibre, 0, 1))
    c = mix(c, np.array([0.27, 0.165, 0.10]), knots * 0.85)
    # Weathered: greyed in patches, stained along the grain, dirt in the pores.
    grey = smooth(-0.6, 1.6, noise(n, 0.18, 0.09, 21) + 0.35 * fibre)
    c = mix(c, c.mean(-1, keepdims=True) * np.array([1.0, 0.965, 0.90]), grey * 0.7)
    stain = smooth(0.9, 2.4, noise(n, 0.16, 0.012, 22) + 0.3 * noise(n, 0.03, 0.01, 23))
    c = c * (1 - 0.26 * stain[..., None])
    checks = smooth(2.35, 2.9, noise(n, 0.075, 0.0011, 24) + 0.35 * noise(n, 0.2, 0.05, 25))
    c = c * (1 - 0.72 * checks[..., None]) * (1 + 0.045 * fibre[..., None])
    h = -late * 0.35 + fibre * 0.22 - checks * 2.6 - knots * 0.5
    rough = np.clip(0.80 + 0.05 * tone - 0.08 * late + 0.1 * grey, 0, 1)
    return save("pine", np.clip(c, 0, 1), normal_from(h, 0.9), rough, np.zeros((n, n)), 1 - 0.5 * checks)


def coat(n=1024):
    """Painted steel, a metre across, near white for the game to tint: orange peel, scuffs, chips gone to rust that has
    run a little down, and grime."""
    grime = fbm(n, 0.16, 5, 31)
    fine = noise(n, 0.004, 0.004, 32)
    c = np.full((n, n, 3), 0.86) * (1 - 0.055 * smooth(-0.5, 2.0, grime)[..., None]) * (1 + 0.012 * fine[..., None])
    run = smooth(0.5, 2.2, noise(n, 0.008, 0.16, 33) + 0.5 * noise(n, 0.03, 0.3, 34))
    c = c * (1 - 0.16 * run[..., None] * np.array([0.85, 1.0, 1.15]))
    field = fbm(n, 0.045, 5, 35) + 0.55 * noise(n, 0.3, 0.3, 36)
    chip = smooth(2.95, 3.1, field)
    ring = smooth(2.6, 3.0, field) * (1 - chip)
    bleed = np.zeros((n, n))
    for k in range(1, 90, 3):
        bleed = np.maximum(bleed, np.roll(chip, k, 0) * (1 - k / 90) ** 1.5)
    rust = mix(np.array([0.30, 0.135, 0.06]), np.array([0.50, 0.27, 0.12]), smooth(-1, 1, noise(n, 0.006, 0.006, 37)))
    c = mix(c, c * np.array([0.72, 0.56, 0.42]), np.clip(ring * 0.8 + bleed * 0.55, 0, 1))
    c = mix(c, rust, chip)
    scratch = smooth(3.0, 3.4, noise(n, 0.05, 0.0008, 38)) + smooth(3.1, 3.5, noise(n, 0.0009, 0.04, 39))
    c = mix(c, np.array([0.55, 0.55, 0.54]), np.clip(scratch, 0, 1) * 0.5)
    h = noise(n, 0.006, 0.006, 40) * 0.05 + ring * 0.8 - chip * 1.5 + chip * noise(n, 0.004, 0.004, 41) * 0.5 + 0.7 * noise(n, 0.12, 0.12, 42)
    rough = np.clip(0.40 + 0.09 * smooth(-1, 2, grime) + 0.12 * run + 0.45 * np.maximum(chip, bleed * 0.5) + 0.02 * fine, 0, 1)
    return save("coat", np.clip(c, 0, 1), normal_from(h, 0.8), rough, chip * 0.15, paint=True, fine=False)


def steel(n=512):
    """Galvanised steel gone dull: spangle, white bloom, a little dirt."""
    g = np.random.default_rng(51)
    pts = g.random((420, 2))
    tone = g.random(420)
    y, x = np.mgrid[0:n, 0:n] / n
    best = np.full((n, n), 9.0)
    who = np.zeros((n, n), int)
    for i, (px, py) in enumerate(pts):
        dx, dy = (x - px + 0.5) % 1 - 0.5, (y - py + 0.5) % 1 - 0.5
        a = tone[i] * 6.28
        d = (dx * np.cos(a) + dy * np.sin(a)) ** 2 + ((dy * np.cos(a) - dx * np.sin(a)) * 1.5) ** 2
        near = d < best
        best = np.where(near, d, best)
        who = np.where(near, i, who)
    s = tone[who]
    bloom = smooth(0.2, 2.0, fbm(n, 0.12, 4, 52))
    c = (0.60 + 0.07 * (s - 0.5))[..., None] * np.array([0.985, 1.0, 1.01])
    c = mix(c, np.array([0.70, 0.70, 0.685]), bloom * 0.45)
    dirt = smooth(0.8, 2.4, noise(n, 0.02, 0.2, 53) + 0.4 * noise(n, 0.1, 0.1, 54))
    c = c * (1 - 0.3 * dirt[..., None] * np.array([0.8, 1.0, 1.2]))
    h = noise(n, 0.01, 0.01, 55) * 0.12
    rough = np.clip(0.42 + 0.12 * (s - 0.5) + 0.22 * bloom + 0.15 * dirt, 0, 1)
    return save("steel", np.clip(c, 0, 1), normal_from(h, 0.8), rough, 0.92 - 0.5 * bloom - 0.3 * dirt)


def rubber(n=512):
    """A tyre's side: near black, greyed and dusty, fine rings moulded along x."""
    y, x = np.mgrid[0:n, 0:n] / n
    dust = smooth(-0.4, 2.0, fbm(n, 0.14, 5, 61))
    c = mix(np.array([0.115, 0.115, 0.118]), np.array([0.33, 0.30, 0.255]), dust * 0.55)
    c = c * (1 + 0.05 * noise(n, 0.004, 0.004, 62)[..., None])
    ribs = np.sin(y * 2 * np.pi * 24)
    h = ribs * 0.35 + noise(n, 0.006, 0.006, 63) * 0.12
    return save("rubber", np.clip(c, 0, 1), normal_from(h, 0.8), np.clip(0.80 + 0.1 * dust, 0, 1), np.zeros((n, n)))


def plastic(n=512):
    """Moulded plastic, near white for the game to tint: a fine grain, scuffs, a film of dirt."""
    film = smooth(-0.5, 2.2, fbm(n, 0.2, 5, 81))
    scuff = np.clip(smooth(2.3, 3.0, noise(n, 0.09, 0.0016, 82)) + smooth(2.6, 3.2, noise(n, 0.0016, 0.07, 83)), 0, 1)
    c = np.full((n, n, 3), 0.84) * (1 - 0.13 * film[..., None] * np.array([0.8, 1.0, 1.25]))
    c = mix(c, np.array([0.93, 0.93, 0.92]), scuff * 0.4)
    grain = noise(n, 0.004, 0.004, 84)
    return save("plastic", np.clip(c, 0, 1), normal_from(grain * 0.10 - scuff * 0.25, 0.9), np.clip(0.50 + 0.03 * grain + 0.2 * film + 0.12 * scuff, 0, 1), np.zeros((n, n)), paint=True)


def burlap(n=512):
    """Sacking, a third of a metre across: coarse uneven threads over and under, dust in the weave, damp stains."""
    y, x = np.mgrid[0:n, 0:n] / n
    k = 56
    wx, wy = noise(n, 0.12, 0.05, 131) * 0.0016, noise(n, 0.05, 0.12, 132) * 0.0016
    a, b = (x + wx) * k, (y + wy) * k
    over = ((np.floor(a) + np.floor(b)) % 2) * 1.0
    ta, tb = np.abs(np.sin(np.pi * a)), np.abs(np.sin(np.pi * b))
    h = np.where(over > 0, ta * (0.6 + 0.4 * tb), tb * (0.6 + 0.4 * ta))
    g = np.random.default_rng(133)
    row, col = g.random(k)[np.floor(b).astype(int) % k], g.random(k)[np.floor(a).astype(int) % k]
    tone = np.where(over > 0, col, row)
    blot = fbm(n, 0.3, 5, 134)
    c = mix(np.array([0.53, 0.45, 0.33]), np.array([0.80, 0.71, 0.55]), np.clip(h * 0.65 + tone * 0.35, 0, 1))
    c = c * (1 + 0.09 * blot[..., None]) * (0.62 + 0.38 * smooth(0.0, 0.5, h))[..., None]
    return save("burlap", np.clip(c, 0, 1), normal_from(h * 2.2, 0.8), np.full((n, n), 0.95), np.zeros((n, n)), 0.7 + 0.3 * h)


def card(n=512):
    """Brown carton board, half a metre across: the faint ribs of its core, scuffs, a water mark."""
    y, x = np.mgrid[0:n, 0:n] / n
    rib = np.sin(x * 2 * np.pi * 76)
    blot = fbm(n, 0.25, 5, 141)
    edge = np.abs(fbm(n, 0.35, 4, 142) - 1.1)
    c = np.array([0.655, 0.500, 0.340]) * (1 + 0.012 * rib + 0.05 * blot + 0.035 * noise(n, 0.004, 0.004, 143))[..., None]
    c = c * (1 - 0.18 * smooth(0.05, 0.0, edge))[..., None]
    scuff = smooth(2.2, 2.9, noise(n, 0.05, 0.003, 144))
    c = mix(c, np.array([0.76, 0.63, 0.47]), scuff * 0.6)
    return save("card", np.clip(c, 0, 1), normal_from(rib * 0.12 + 0.6 * noise(n, 0.08, 0.08, 145), 0.8), np.full((n, n), 0.84), np.zeros((n, n)))


def gloss(n=16):
    """What glass answers light with: smooth, not metal."""
    write_ktx(os.path.join(OUT, "dr_gloss_arm.ktx"), rgba(np.broadcast_to([1.0, 0.07, 0.0], (n, n, 3))), "bc1")


def canvas(n=512):
    """Awning cloth, half a metre of weave across the picture, faded and spotted."""
    y, x = np.mgrid[0:n, 0:n] / n
    weave = np.sin(x * 2 * np.pi * 128) * np.sin(y * 2 * np.pi * 128)
    fade = fbm(n, 0.25, 4, 91)
    spot = smooth(1.6, 2.6, fbm(n, 0.05, 4, 92))
    c = np.full((n, n, 3), 0.86) * (1 + 0.035 * fade[..., None] + 0.03 * weave[..., None])
    c = c * (1 - 0.25 * spot[..., None] * np.array([0.8, 1.0, 1.2]))
    return save("canvas", np.clip(c, 0, 1), normal_from(weave * 0.35, 0.8), np.full((n, n), 0.88), np.zeros((n, n)), paint=True)


def from_game(name, src, n=512, gain=1.0):
    """One of the game's own CC0 surfaces (CREDITS.md), smaller and block compressed for the props."""
    def load(kind):
        f = os.path.join(ROOT, "Assets", "textures", f"{src}_{kind}.jpg")
        return np.asarray(Image.open(f).convert("RGB").resize((n, n), Image.LANCZOS), np.float64) / 255
    d = np.clip(load("diff") * gain, 0, 1)
    arm = load("arm")
    write_ktx(os.path.join(OUT, f"dr_{name}_d.ktx"), rgba(d), "bc1_srgb")
    write_ktx(os.path.join(OUT, f"dr_{name}_n.ktx"), rgba(load("nor")), "bc5")
    write_ktx(os.path.join(OUT, f"dr_{name}_arm.ktx"), rgba(half(arm)), "bc1")
    return u8(d)


def shingle(n=512):
    """Asphalt shingles, a metre across: seven courses of tabs, granules of three greys and a brown."""
    y, x = np.mgrid[0:n, 0:n] / n
    rows, tabs = 8, 4
    r = np.floor(y * rows).astype(int)
    fx = (x * tabs + 0.5 * (r % 2)) % tabs
    t = np.floor(fx).astype(int)
    tone = np.random.default_rng(101).random((rows, tabs))[r, t]
    gap = np.minimum(fx - t, 1 - (fx - t)) / tabs
    slot = smooth(0.0035, 0.0015, gap) * (y * rows - r > 0.12)
    grit = noise(n, 0.0025, 0.0025, 102)
    c = mix(np.array([0.215, 0.205, 0.20]), np.array([0.31, 0.285, 0.26]), tone)
    c = c * (1 + 0.20 * grit[..., None]) * (1 + 0.08 * fbm(n, 0.2, 4, 103)[..., None])
    f = y * rows - r
    c = c * (1 - 0.35 * smooth(0.90, 1.0, f)[..., None]) * (1 - 0.7 * slot[..., None])
    return save("shingle", np.clip(c, 0, 1), normal_from(grit * 0.35 + f * 2.0 - slot * 3, 0.7), np.full((n, n), 0.93), np.zeros((n, n)), 1 - 0.5 * slot)


def concrete(n=512):
    """Cast concrete, a metre across: blotches, pinholes, a few hairline cracks."""
    a, b = fbm(n, 0.22, 5, 111), noise(n, 0.004, 0.004, 112)
    holes = smooth(2.7, 3.2, noise(n, 0.006, 0.006, 113))
    w = np.abs(fbm(n, 0.3, 5, 114))
    crack = smooth(0.012, 0.0, w) * smooth(0.6, 1.4, fbm(n, 0.4, 3, 115))
    c = np.array([0.60, 0.585, 0.55]) * (1 + 0.036 * a + 0.03 * b)[..., None] * (1 - 0.45 * np.maximum(holes, crack))[..., None]
    return save("concrete", np.clip(c, 0, 1), normal_from(b * 0.12 - holes * 1.6 - crack * 1.2, 0.9), np.clip(0.86 + 0.03 * a, 0, 1), np.zeros((n, n)))


def soil(n=512):
    """Dug earth, half a metre across: crumbs, dark and damp in the hollows, bits of bark and straw."""
    h = fbm(n, 0.07, 6, 121)
    crumb = np.abs(noise(n, 0.012, 0.012, 122))
    c = mix(np.array([0.13, 0.095, 0.07]), np.array([0.36, 0.27, 0.20]), smooth(-1.6, 1.9, h + 0.5 * crumb))
    bits = smooth(2.5, 2.9, noise(n, 0.02, 0.003, 123)) + smooth(2.6, 3.0, noise(n, 0.003, 0.018, 124))
    c = mix(c, np.array([0.50, 0.40, 0.27]), np.clip(bits, 0, 1) * 0.7)
    return save("soil", np.clip(c, 0, 1), normal_from(h * 1.2 + crumb * 0.9 + bits, 0.8), np.full((n, n), 0.95), np.zeros((n, n)), np.clip(0.75 + 0.2 * h, 0.4, 1))


def hay(n=512):
    """The side of a hay bale, half a metre across: stalks pressed flat, mostly along x, dark in the gaps."""
    g = np.random.default_rng(161)
    im = Image.new("L", (n * 2, n * 2), 0)
    hi = Image.new("L", (n * 2, n * 2), 0)
    d, e = ImageDraw.Draw(im), ImageDraw.Draw(hi)
    for i in range(5200):
        x, y = g.random(2) * n * 2
        a, L, t = g.normal(0, 0.42) + (np.pi / 2 if g.random() < 0.06 else 0), g.uniform(40, 190), int(g.integers(3, 7))
        v, h = int(g.uniform(120, 255)), int(60 + 195 * i / 5200)
        for ox in (-2 * n, 0, 2 * n):
            for oy in (-2 * n, 0, 2 * n):
                if -200 < x + ox < 2 * n + 200 and -200 < y + oy < 2 * n + 200:
                    q = [(x + ox, y + oy), (x + ox + np.cos(a) * L, y + oy + np.sin(a) * L)]
                    d.line(q, fill=v, width=t); e.line(q, fill=h, width=t)
    k, h = (np.asarray(q.resize((n, n), Image.LANCZOS), float) / 255 for q in (im, hi))
    c = mix(np.array([0.24, 0.17, 0.08]), np.array([0.83, 0.70, 0.42]), smooth(0.1, 1.0, k * (0.55 + 0.45 * h)))
    c = c * (1 + 0.07 * fbm(n, 0.3, 4, 162))[..., None]
    return save("hay", np.clip(c, 0, 1), normal_from(h * 5 + k * 2, 0.7), np.full((n, n), 0.9), np.zeros((n, n)), np.clip(0.45 + 0.6 * h, 0, 1))


def gravel(n=512):
    """Crushed stone, half a metre across: chips of greys and a few browns, dark between."""
    g = np.random.default_rng(171)
    k = 900
    p, r, o = g.random((k, 2)), g.uniform(0.8, 1.35, k), g.random(k)
    y, x = np.mgrid[0:n, 0:n] / n
    a, b, w = np.full((n, n), 9.0), np.full((n, n), 9.0), np.zeros((n, n), int)
    for i in range(k):
        dx, dy = np.abs(x - p[i, 0]), np.abs(y - p[i, 1])
        dx, dy = np.minimum(dx, 1 - dx), np.minimum(dy, 1 - dy)
        q = np.maximum(np.maximum(dx, dy), (dx + dy) * 0.74) * r[i]
        m = q < a
        b = np.where(m, a, np.minimum(b, q)); w[m] = i; a = np.minimum(a, q)
    edge = smooth(0.0005, 0.007, b - a)
    tone = np.array([[0.50, 0.49, 0.47], [0.62, 0.61, 0.58], [0.40, 0.40, 0.41], [0.55, 0.49, 0.42], [0.70, 0.69, 0.66]])[(o * 5).astype(int)][w]
    tilt = (g.random((k, 2)) - 0.5)[w]
    h = edge * (0.6 + 0.7 * o[w]) + ((x * n) % n * 0)
    c = tone * (0.30 + 0.70 * edge)[..., None] * (1 + 0.05 * noise(n, 0.004, 0.004, 172))[..., None]
    nm = normal_from(h * 4 + 0.4 * noise(n, 0.01, 0.01, 173), 0.8)
    nm[..., :2] += tilt * 0.8 * edge[..., None]
    nm /= np.linalg.norm(nm, axis=-1, keepdims=True)
    return save("gravel", np.clip(c, 0, 1), nm, np.full((n, n), 0.88), np.zeros((n, n)), 0.35 + 0.65 * edge)


def sand(n=256):
    """Builder's sand, a third of a metre across: grains, damp patches, little slips."""
    f, g = fbm(n, 0.3, 5, 181), noise(n, 0.006, 0.006, 182)
    c = mix(np.array([0.60, 0.48, 0.33]), np.array([0.79, 0.67, 0.49]), smooth(-2, 2, f + 0.7 * g))
    return save("sand", np.clip(c, 0, 1), normal_from(f * 1.5 + g * 0.35, 0.8), np.full((n, n), 0.93), np.zeros((n, n)))


def marks(n=1024):
    """Printed marks, white with their shape in the alpha, on a 4 x 4 sheet: this way up, a glass, an umbrella, FRAGILE,
    crate and container numbers, warnings, a news page, a mail slot's plate."""
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    q = n // 4
    path = next(p for p in ["/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"] if os.path.exists(p))

    def text(cx, cy, s, size, width=None):
        f = ImageFont.truetype(path, size)
        if width:
            while f.getlength(s) > width:
                size -= 2
                f = ImageFont.truetype(path, size)
        d.text((cx, cy), s, fill=255, font=f, anchor="mm")

    def at(i, j):
        return i * q + q // 2, j * q + q // 2

    cx, cy = at(0, 0)       # this way up
    for s in (-1, 1):
        ax = cx + s * 46
        d.polygon([(ax, cy - 92), (ax + 40, cy - 34), (ax - 40, cy - 34)], fill=255)
        d.rectangle([ax - 15, cy - 36, ax + 15, cy + 66], fill=255)
    d.rectangle([cx - 96, cy + 78, cx + 96, cy + 92], fill=255)
    cx, cy = at(1, 0)       # a glass
    d.polygon([(cx - 56, cy - 88), (cx + 56, cy - 88), (cx + 34, cy + 8), (cx - 34, cy + 8)], fill=255)
    d.rectangle([cx - 8, cy + 6, cx + 8, cy + 76], fill=255)
    d.rectangle([cx - 46, cy + 74, cx + 46, cy + 90], fill=255)
    d.line([(cx + 8, cy - 90), (cx - 12, cy - 58), (cx + 10, cy - 42), (cx - 6, cy - 14)], fill=0, width=7)
    cx, cy = at(2, 0)       # an umbrella
    d.pieslice([cx - 90, cy - 84, cx + 90, cy + 84], 180, 360, fill=255)
    for k in (-60, 0, 60):
        d.pieslice([cx + k - 30, cy - 16, cx + k + 30, cy + 16], 180, 360, fill=0)
    d.rectangle([cx - 6, cy - 2, cx + 6, cy + 70], fill=255)
    d.arc([cx - 6, cy + 48, cx + 42, cy + 92], 0, 180, fill=255, width=12)
    cx, cy = at(3, 0)
    text(cx, cy - 34, "FRAGILE", 74, 236)
    text(cx, cy + 38, "THIS SIDE UP", 44, 236)
    cx, cy = at(0, 1)
    text(cx, cy - 52, "LOT 0417", 60, 236)
    text(cx, cy + 6, "GROSS 212 KG", 40, 236)
    text(cx, cy + 56, "NET 188 KG", 40, 236)
    cx, cy = at(1, 1)
    text(cx, cy - 30, "PUMP PARTS", 52, 236)
    text(cx, cy + 34, "KEEP DRY", 52, 236)
    text(q * 3, q + q // 2 - 44, "TXRU 482913 6", 92, q * 2 - 40)     # two cells wide
    text(q * 3, q + q // 2 + 50, "45G1", 74)
    cx, cy = at(0, 2)
    for k, s in enumerate(["MAX GR  30,480 KG", "        67,200 LB", "TARE     3,980 KG", "NET     26,500 KG", "CU CAP   76.4 M3"]):
        text(cx, cy - 72 + k * 36, s, 28, 236)
    cx, cy = at(1, 2)       # a warning triangle
    d.polygon([(cx, cy - 96), (cx + 108, cy + 88), (cx - 108, cy + 88)], fill=255)
    d.polygon([(cx, cy - 66), (cx + 80, cy + 72), (cx - 80, cy + 72)], fill=0)
    d.polygon([(cx + 14, cy - 40), (cx - 24, cy + 20), (cx - 2, cy + 20), (cx - 14, cy + 64), (cx + 26, cy + 4), (cx + 4, cy + 4)], fill=255)
    cx, cy = at(2, 2)
    text(cx, cy - 44, "MAIL", 104, 236)
    text(cx, cy + 40, "PICKUP 5 PM", 40, 236)
    cx, cy = at(3, 2)       # recycling: three bent arrows
    for a in range(3):
        t = np.radians(a * 120 - 90)
        r = 62
        p = [(cx + np.cos(t + o) * r * k, cy + np.sin(t + o) * r * k) for o, k in ((-0.55, 1.0), (0.35, 1.0))]
        d.line(p, fill=255, width=26)
        e = t + 0.62
        d.polygon([(cx + np.cos(e - 0.32) * r * 0.62, cy + np.sin(e - 0.32) * r * 0.62), (cx + np.cos(e - 0.32) * r * 1.42, cy + np.sin(e - 0.32) * r * 1.42),
                   (cx + np.cos(e + 0.30) * r * 1.02, cy + np.sin(e + 0.30) * r * 1.02)], fill=255)
    cx, cy = at(0, 3)       # a front page
    d.rectangle([q * 0 + 14, q * 3 + 14, q - 14, q * 4 - 14], fill=255)
    f = ImageFont.truetype(path, 34)
    d.text((cx, q * 3 + 38), "RIVER HERALD", fill=0, font=f, anchor="mm")
    d.rectangle([28, q * 3 + 62, q - 28, q * 3 + 66], fill=0)
    d.rectangle([28, q * 3 + 78, q * 0.6, q * 3 + 156], fill=120)
    for k in range(9):
        d.rectangle([q * 0.64, q * 3 + 80 + k * 9, q - 28, q * 3 + 83 + k * 9], fill=90)
    for k in range(7):
        for c0 in (28, q // 2 + 6):
            d.rectangle([c0, q * 3 + 170 + k * 10, c0 + q // 2 - 42, q * 3 + 173 + k * 10], fill=90)
    a = np.asarray(im.filter(ImageFilter.GaussianBlur(0.7)), np.float64) / 255
    # Sprayed or printed on rough stuff: worn in places.
    wear = smooth(1.25, 1.9, fbm(n, 0.03, 4, 71))
    a = a * (1 - 0.9 * wear)
    img = np.ones((n, n, 3)) * 0.92
    write_ktx(os.path.join(OUT, "dr_marks_d.ktx"), rgba(img, a), "bc3_srgb")
    return u8(np.repeat(a[..., None], 3, -1))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    gloss()
    sheets = [pine(), coat(), steel(), rubber(), marks(), plastic(), canvas(), from_game("brick", "brick"), concrete(), shingle(), soil(), burlap(), card(), hay(), gravel(), sand()]
    if len(sys.argv) > 1:
        o = Image.new("RGB", (1024 * 3, 6144))
        for i, s in enumerate(sheets):
            o.paste(Image.fromarray(s).resize((1024, 1024)), ((i % 3) * 1024, (i // 3) * 1024))
        o.save(sys.argv[1], quality=90)
