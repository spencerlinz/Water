#!/usr/bin/env python3
"""Makes the walls' and roofs' surfaces (Shaders/Gfx/Walls.msl): original work, all from noise and geometry.

    python3 Tools/build_wall_textures.py [name ...]      writes Assets/textures/walls/<nn>_<name>_nh.jpg and _d.jpg

Each surface is a height field in real metres that tiles. `_nh` holds its normal's x (right) and y (up) in red and green
and its height in blue; `_d` a grey detail (0.5 is no change) that the shader multiplies into the wall's own colour. The
colours, each brick's shade and the weathering are the shader's. Units (bricks, blocks, boards) lie on a known grid, so the
shader can tell one from another and shuffle them. Layer 14 isn't a surface: four noises, for the weathering.
"""
import os, sys
import numpy as np
from PIL import Image

N = 2048          # worked at, then halved
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Assets', 'textures', 'walls')

yy, xx = np.meshgrid((np.arange(N) + 0.5) / N, (np.arange(N) + 0.5) / N, indexing='ij')
yy = 1 - yy       # v up the wall
fx = np.fft.fftfreq(N) * N
FX, FY = np.meshgrid(fx, fx)


def noise(seed, lo, hi, slope=1.0, sx=1.0, sy=1.0):
    """Tiling noise, mean 0, deviation 1: `lo`..`hi` cycles across the tile, amplitude falling as 1/f^slope; sx, sy
    stretch it along an axis (4: four times longer)."""
    r = np.random.default_rng(seed)
    f = np.sqrt((FX * sx) ** 2 + (FY * sy) ** 2)
    f[0, 0] = 1
    amp = f ** -slope * (1 / (1 + (lo / f) ** 6)) * (1 / (1 + (f / hi) ** 6))
    amp[0, 0] = 0
    z = np.fft.ifft2(np.fft.fft2(r.standard_normal((N, N))) * amp).real
    return (z - z.mean()) / z.std()


def blur(a, px):
    g = np.exp(-2 * (np.pi * px / N) ** 2 * (FX ** 2 + FY ** 2))
    return np.fft.ifft2(np.fft.fft2(a) * g).real


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def rnd(seed, *ids):
    """A random 0..1 for each whole-number id."""
    h = np.full(np.broadcast(*ids).shape, seed * 7919 + 13, dtype=np.uint64)
    for k in ids:
        h = (h ^ np.asarray(k).astype(np.int64).astype(np.uint64)) * np.uint64(0x9E3779B97F4A7C15)
        h ^= h >> np.uint64(29)
    h *= np.uint64(0xBF58476D1CE4E5B9)
    h ^= h >> np.uint64(32)
    return (h % np.uint64(1 << 24)).astype(np.float64) / (1 << 24)


def save(i, name, w, h, height, depth, detail):
    """height 0..1 (1 the face), depth in metres it spans, w x h the tile's size in metres."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * depth / (2 * w / N)
    dy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * depth / (2 * h / N)   # up the picture
    z = 1 / np.sqrt(1 + dx * dx + dy * dy)
    raw(i, name, -dx * z * 0.5 + 0.5, -dy * z * 0.5 + 0.5, height, detail)


def raw(i, name, r, g, b, d):
    os.makedirs(OUT, exist_ok=True)
    def half(a):
        a = np.clip(a, 0, 1)
        return (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]) / 4
    rgb = np.stack([half(r), half(g), half(b)], -1)
    Image.fromarray((rgb * 255 + 0.5).astype(np.uint8)).save(f'{OUT}/{i:02d}_{name}_nh.jpg', quality=88, subsampling=0)
    Image.fromarray((half(d) * 255 + 0.5).astype(np.uint8)).save(f'{OUT}/{i:02d}_{name}_d.jpg', quality=86)
    print(i, name, 'height %.2f' % half(b).mean(), 'detail %.2f +- %.2f' % (half(d).mean(), half(d).std()),
          'slope %.2f' % np.std(half(r) * 2 - 1))


def box_field(px, py, w, h, rad):
    """How far inside a rounded rectangle centred on 0 (metres, negative outside)."""
    qx, qy = np.abs(px) - w / 2 + rad, np.abs(py) - h / 2 + rad
    return rad - np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) - np.minimum(np.maximum(qx, qy), 0)


def centre(d, spread=0.5):
    d = d - d.mean()
    return 0.5 + d * spread


def running(cols, rows, W, H, bond=0.5):
    """The unit each point is in: column, row, and where in it (metres from its middle)."""
    v = yy * rows
    r = np.floor(v)
    u = xx * cols - bond * (r % 2)
    c = np.floor(u)
    return c % cols, r, (u - c - 0.5) * W / cols, (v - r - 0.5) * H / rows


def brick():
    W = H = 1.6256
    c, r, px, py = running(8, 24, W, H)
    wob = noise(1, 20, 200, 1.0) * 0.0011
    a = rnd(1, c, r); b = rnd(2, c, r); t = rnd(3, c, r)
    px2 = px + (a - 0.5) * 0.004
    py2 = py + (b - 0.5) * 0.002 + (t - 0.5) * 0.02 * px
    d = box_field(px2, py2, 0.1925 - 0.003 * a, 0.0575 - 0.002 * b, 0.005) + wob
    chips = noise(4, 30, 300, 0.6)
    d -= np.maximum(chips - 1.7, 0) * 0.006
    face = ss(-0.001, 0.0045, d)
    pits = noise(5, 200, 900, 0.3)
    drag = noise(6, 60, 900, 0.5, sx=1, sy=7)
    tilt = (px2 / 0.1 * (a - 0.5) + py2 / 0.03 * (b - 0.5)) * 0.10
    fh = 0.86 + tilt + 0.035 * drag - 0.05 * np.maximum(pits - 1.3, 0)
    mh = 0.22 + 0.05 * noise(7, 40, 900, 0.4) - 0.10 * ss(-0.001, -0.005, d) * 0.6
    h = mh * (1 - face) + fh * face
    det = 0.5 + face * (0.05 * noise(8, 8, 200, 0.8) + 0.035 * drag - 0.09 * np.maximum(pits - 1.2, 0)) \
        + (1 - face) * (0.05 * noise(9, 100, 900, 0.3)) - 0.10 * np.exp(-(np.abs(d + 0.0005) / 0.0016) ** 2)
    save(0, 'brick', W, H, h, 0.010, det)


def ashlar():
    # Split-faced limestone in even courses of blocks of all lengths.
    W = H = 2.4
    rows = 12
    v = yy * rows
    r = np.floor(v)
    rs = np.random.default_rng(3)
    left = np.zeros_like(xx); right = np.zeros_like(xx); idn = np.zeros_like(xx)
    for k in range(rows):
        cuts = [rs.uniform(0, 0.4)]
        while cuts[-1] < cuts[0] + W - 0.62: cuts.append(cuts[-1] + rs.choice([0.2, 0.28, 0.36, 0.45, 0.55]) * rs.uniform(0.9, 1.1))
        cuts.append(cuts[0] + W)
        m = r == k
        x = xx * W
        x = np.where(x < cuts[0], x + W, x)
        i = np.clip(np.searchsorted(cuts, x[m], side='right') - 1, 0, len(cuts) - 2)
        cu = np.array(cuts)
        left[m] = x[m] - cu[i]; right[m] = cu[i + 1] - x[m]; idn[m] = i
    w = left + right
    px = (left - right) / 2
    py = (v - r - 0.5) * H / rows
    a = rnd(11, idn, r); b = rnd(12, idn, r)
    wob = noise(11, 10, 160, 1.1) * 0.0035
    d = box_field(px, py + (a - .5) * 0.004, w - 0.013, H / rows - 0.013, 0.012) + wob
    face = ss(-0.002, 0.007, d)
    big = noise(12, 6, 60, 1.5); mid = noise(13, 30, 300, 1.2); fine = noise(14, 150, 900, 0.6)
    pillow = ss(0, 0.05, d)
    ridge = -np.abs(noise(15, 12, 120, 1.3))
    fh = 0.52 + 0.20 * pillow + 0.07 * big + 0.09 * ridge + 0.035 * mid + 0.014 * fine + 0.10 * (a - .5) + (px / w * (b - .5) + py / 0.2 * (a - .5)) * 0.25
    mh = 0.26 + 0.02 * noise(16, 60, 900, 0.5)
    h = np.clip(mh * (1 - face) + np.maximum(fh, 0.3) * face, 0, 1)
    cav = h - blur(h, 14)
    det = 0.5 + 0.05 * mid * face + 0.03 * fine + 0.55 * np.clip(cav, -0.15, 0.12) + 0.04 * big * face + 0.16 * (b - .5) * face
    save(1, 'ashlar', W, H, h, 0.045, det)


def dressed():
    # Smooth-sawn blocks 80 x 40 cm with thin joints.
    W = H = 3.2
    c, r, px, py = running(4, 8, W, H)
    a = rnd(21, c, r); b = rnd(22, c, r)
    d = box_field(px, py, 0.8 - 0.007, 0.4 - 0.007, 0.004) + noise(21, 30, 300, 0.9) * 0.0008 - np.maximum(noise(22, 20, 260, 0.7) - 2.3, 0) * 0.012
    face = ss(-0.001, 0.005, d)
    fine = noise(23, 200, 1000, 0.3); veins = noise(24, 4, 80, 1.2, sx=1, sy=3)
    pores = np.maximum(noise(25, 80, 700, 0.4) - 1.9, 0)
    fh = 0.84 + (px / 0.8 * (a - .5) + py / 0.4 * (b - .5)) * 0.14 + 0.02 * fine - 0.10 * pores + 0.02 * noise(26, 10, 60, 1)
    h = (0.12 + 0.03 * fine) * (1 - face) + fh * face
    det = 0.5 + face * (0.045 * veins + 0.02 * fine - 0.10 * pores) - 0.12 * np.exp(-(np.abs(d) / 0.0035) ** 2)
    save(2, 'dressed', W, H, h, 0.008, det)


def stucco():
    W = H = 2.4
    sand = noise(31, 250, 1000, 0.1); float_ = noise(32, 6, 60, 1.4); sweep = noise(33, 20, 260, 1.0, sx=3, sy=1)
    crackn = np.abs(noise(34, 3, 40, 1.4))
    mask = ss(0.2, 1.2, noise(35, 1, 6, 1.2))
    crack = np.exp(-(crackn / 0.012) ** 2) * mask
    h = 0.62 + 0.085 * sand + 0.06 * float_ + 0.05 * sweep - 0.45 * crack
    det = 0.5 + 0.028 * noise(36, 2, 50, 1.1) + 0.018 * sweep + 0.018 * sand - 0.20 * crack
    save(3, 'stucco', W, H, h, 0.0045, det)


def grain(seed, along_x=True, scale=1.0):
    k = dict(sx=26, sy=1) if along_x else dict(sx=1, sy=26)
    return noise(seed, 30, 1000, 0.55, **k), noise(seed + 1, 8, 200, 1.0, **({'sx': 9, 'sy': 1} if along_x else {'sx': 1, 'sy': 9}))


def lapsiding():
    W = H = 2.4
    rows = 16
    v = yy * rows
    r = np.floor(v); f = v - r        # 0 at a board's bottom edge, 1 where the next covers it
    joint = np.floor(rnd(41, r) * 1000) / 1000
    dj = np.abs(((xx - joint + 0.5) % 1) - 0.5) * W
    g1, g2 = grain(42)
    off = rnd(43, r) - 0.5
    bow = noise(44, 1, 6, 1.0, sx=1, sy=0.3) * 0.02
    prof = 1.0 - 0.72 * f + bow
    lip = ss(0.0, 0.035, f)            # the rounded bottom edge, over the shadow gap
    h = prof * lip + 0.18 * (1 - lip)
    gap = ss(0.0035, 0.0012, dj)
    h = h + 0.022 * g1 + 0.02 * g2 - 0.35 * gap
    nails = np.exp(-((((xx * W + off * 0.1) % 0.4) - 0.2) ** 2 + ((f - 0.16) * H / rows) ** 2) / 0.0035 ** 2)
    det = 0.5 + 0.035 * g1 + 0.035 * g2 + 0.05 * off - 0.22 * gap - 0.16 * nails - 0.16 * (1 - lip) - 0.10 * ss(0.86, 1.0, f)
    save(4, 'lapsiding', W, H, np.clip(h, 0, 1), 0.016, det)


def boardbatten():
    W = H = 2.4
    cols = 8
    u = xx * cols
    c = np.floor(u); px = (u - c - 0.5) * W / cols
    g1, g2 = grain(52, along_x=False)
    wob = noise(54, 2, 20, 1.2, sx=1, sy=6) * 0.0012
    d = 0.024 - np.abs(px + wob)
    bat = ss(-0.0015, 0.002, d)
    cup = (px / 0.15) ** 2
    h = (0.30 + 0.08 * (1 - cup)) * (1 - bat) + 0.9 * bat + 0.03 * g1 + 0.025 * g2
    ed = np.exp(-((d + 0.004) / 0.004) ** 2)
    nails = np.exp(-(px ** 2 + (((yy * H) % 0.6) - 0.3) ** 2) / 0.004 ** 2)
    det = 0.5 + 0.04 * g1 + 0.04 * g2 + 0.06 * (rnd(55, c) - 0.5) - 0.16 * ed - 0.18 * nails
    save(5, 'boardbatten', W, H, np.clip(h, 0, 1), 0.020, det)


def corrugated():
    W = H = 2.28
    ribs = 30
    u = xx * ribs
    wave = 0.5 + 0.5 * np.cos(2 * np.pi * u)
    sheet = np.floor(xx * 3)
    lap = ((xx * 3) % 1) * W / 3
    edge = np.exp(-(lap / 0.0035) ** 2)
    dent = noise(61, 3, 24, 1.3)
    h = 0.12 + 0.72 * wave + 0.03 * dent + 0.06 * ss(0.05, 0.0, lap)
    crest = np.round(u / 3) * 3
    dx = (u - crest) * W / ribs
    dy = (((yy * 3) % 1) - 0.5) * H / 3
    dd = np.hypot(dx, dy)
    washer = ss(0.0095, 0.0075, dd)
    h += 0.12 * washer - 0.05 * np.exp(-((dd - 0.011) / 0.003) ** 2)
    hl = np.exp(-((yy * H - 0.02) / 0.003) ** 2)
    det = 0.5 + 0.03 * noise(62, 4, 120, 0.9, sx=1, sy=5) + 0.02 * noise(63, 200, 900, 0.2) - 0.20 * edge - 0.12 * hl \
        - 0.08 * np.exp(-((dd - 0.011) / 0.003) ** 2) + 0.05 * washer + 0.04 * (rnd(64, sheet) - 0.5)
    save(6, 'corrugated', W, H, np.clip(h, 0, 1), 0.019, det)


def rpanel():
    # A steel building's wall: a big rib every 30 cm, two small ones between.
    W = H = 2.4
    u = (xx * 8) % 1
    x = np.abs(u - 0.5) * 0.3
    big = ss(0.032, 0.017, x)
    small = sum(ss(0.013, 0.006, np.abs(np.abs(u - 0.5) * 0.3 - s)) for s in (0.085, 0.13)) * 0.22
    dent = noise(71, 2, 14, 1.4)
    h = 0.10 + 0.80 * big + small + 0.022 * dent
    dy = (((yy * 2) % 1) - 0.5) * H / 2
    x2 = np.abs(((u + 0.36) % 1) - 0.5) * 0.3
    dd = np.hypot(x2, dy)
    washer = ss(0.0095, 0.0075, dd)
    h += 0.10 * washer
    seam = np.exp(-(np.abs(((xx * 8 / 3) % 1) - 0.055) * 0.9 / 0.002) ** 2)
    det = 0.5 + 0.022 * noise(72, 3, 120, 1.0, sx=1, sy=6) + 0.014 * noise(73, 200, 900, 0.2) - 0.18 * seam \
        - 0.10 * np.exp(-((dd - 0.011) / 0.003) ** 2) - 0.05 * np.exp(-((x - 0.033) / 0.005) ** 2)
    save(7, 'rpanel', W, H, np.clip(h, 0, 1), 0.034, det)


def seam():
    # Standing seam roofing: pans 40 cm wide between folded seams.
    W = H = 2.4
    u = (xx * 6) % 1
    c = np.floor(xx * 6)
    x = np.abs(u - 0.5) * 0.4
    s = ss(0.010, 0.0055, x)
    can = noise(81, 2, 10, 1.2, sx=1, sy=0.6)
    h = 0.10 + 0.85 * s + 0.030 * can * (1 - s)
    cleat = np.exp(-(np.abs(((yy * 4) % 1) - 0.5) * 0.6 / 0.0035) ** 2) * s
    det = 0.5 + 0.022 * noise(82, 3, 100, 1.0, sx=1, sy=4) + 0.012 * noise(83, 200, 900, 0.2) + 0.05 * (rnd(84, c) - 0.5) \
        - 0.14 * np.exp(-((x - 0.013) / 0.004) ** 2) + 0.04 * s - 0.12 * cleat
    save(8, 'seam', W, H, np.clip(h, 0, 1), 0.030, det)


def cmu():
    W = H = 2.4
    c, r, px, py = running(6, 12, W, H)
    a = rnd(91, c, r); b = rnd(92, c, r)
    d = box_field(px, py, 0.4 - 0.010, 0.2 - 0.010, 0.003) + noise(91, 40, 400, 0.8) * 0.0009
    face = ss(-0.002, 0.004, d)
    pits = noise(92, 90, 800, 0.35); mid = noise(93, 20, 200, 0.9)
    fh = 0.82 - 0.16 * np.maximum(pits - 0.7, 0) + 0.02 * mid + (px / 0.4 * (a - .5) + py / 0.2 * (b - .5)) * 0.08
    h = np.clip((0.25 + 0.04 * pits) * (1 - face) + fh * face, 0, 1)
    det = 0.5 + face * (0.03 * mid - 0.10 * np.maximum(pits - 0.8, 0) + 0.02 * noise(94, 200, 1000, 0.1)) - 0.05 * (1 - face)
    save(9, 'cmu', W, H, h, 0.010, det)


def concrete():
    # Cast against sheets of ply 1.2 x 1.8 m: fins at their joints, tie holes, air holes, pour lines.
    W = H = 3.6
    u, v = xx * 3, yy * 2
    c, r = np.floor(u), np.floor(v)
    px, py = (u - c - 0.5) * 1.2, (v - r - 0.5) * 1.8
    edge = np.minimum(0.6 - np.abs(px), 0.9 - np.abs(py))
    fin = np.exp(-(edge / 0.0035) ** 2)
    ties = np.hypot(np.abs(px) - 0.36, np.abs(py) - 0.55)
    hole = ss(0.017, 0.012, ties); rim = np.exp(-((ties - 0.019) / 0.005) ** 2)
    air = np.maximum(noise(101, 60, 500, 0.5) - 2.35, 0)
    form = noise(102, 40, 900, 0.7, sx=1, sy=14)
    flat = noise(103, 2, 16, 1.2)
    step = (rnd(104, c, r) - 0.5)
    h = 0.70 + 0.03 * flat + 0.02 * form + 0.08 * step - 0.55 * hole - 0.35 * np.minimum(air, 1.2) + 0.10 * fin
    cloud = noise(105, 1, 24, 1.1); fine = noise(106, 150, 900, 0.2)
    pour = noise(107, 2, 60, 1.0, sx=7, sy=1)
    det = 0.5 + 0.035 * cloud + 0.020 * pour + 0.014 * fine + 0.014 * form + 0.05 * step - 0.13 * fin - 0.28 * hole + 0.03 * rim - 0.16 * np.minimum(air, 1.2)
    save(10, 'concrete', W, H, np.clip(h, 0, 1), 0.012, det)


def claytile():
    # Mission tile: rounded covers over pans, in courses that lap down the slope.
    W, H = 2.4, 2.8
    cols, rows = 8, 8
    u = xx * cols
    c = np.floor(u)
    shift = (rnd(111, c) - 0.5) * 0.12
    v = yy * rows + shift
    r = np.floor(v); f = v - r
    a = rnd(112, c, r % rows); b = rnd(113, c, r % rows)
    px = (u - c - 0.5) + (a - .5) * 0.03 * (f - .5)
    rad = 0.335 - 0.035 * f                    # wider at the lower end of each
    cover = np.sqrt(np.maximum(1 - (px / rad) ** 2, 0))
    inside = np.abs(px) < rad
    pan = np.abs(np.abs(px) - 0.5) / 0.22
    ph = 0.30 - 0.22 * np.sqrt(np.maximum(1 - pan ** 2, 0))
    slope = (1 - f)                            # each stands on the one below it
    ch = 0.30 + 0.48 * cover + 0.13 * slope + (b - .5) * 0.04
    h = np.where(inside, np.maximum(ch, ph), ph + 0.10 * ((yy * rows + 0.5) % 1 < 0) + 0.06 * slope)
    lip = np.exp(-(f / 0.03) ** 2) * inside
    grime = blur(h, 26) - h
    fine = noise(114, 100, 900, 0.4)
    h = h + 0.010 * fine
    det = 0.5 + 0.03 * noise(115, 6, 80, 0.9) + 0.025 * fine - 0.55 * np.clip(grime, 0, 0.3) - 0.14 * lip - 0.12 * (~inside) + 0.20 * (rnd(116, c, r % rows) - .5) * inside
    save(11, 'claytile', W, H, np.clip(h, 0, 1), 0.105, det)


def shingle():
    W = H = 2.0
    rows = 14
    v = yy * rows
    r = np.floor(v); f = v - r
    # Laminated tabs of random widths, some standing proud of the backing.
    rs = np.random.default_rng(12)
    idn = np.zeros_like(xx); dist = np.zeros_like(xx)
    for k in range(rows):
        cuts = [rs.uniform(0, 0.15)]
        while cuts[-1] < cuts[0] + W - 0.2: cuts.append(cuts[-1] + rs.uniform(0.09, 0.2))
        cuts.append(cuts[0] + W)
        cu = np.array(cuts); m = r == k
        x = xx[m] * W; x = np.where(x < cu[0], x + W, x)
        i = np.clip(np.searchsorted(cu, x, side='right') - 1, 0, len(cu) - 2)
        idn[m] = i; dist[m] = np.minimum(x - cu[i], cu[i + 1] - x)
    proud = (idn % 2 == 0)
    a = rnd(121, idn, r)
    gran = noise(122, 300, 1000, -0.2)
    side = np.where(proud, ss(0.0, 0.004, dist), 0)
    h = 0.62 - 0.42 * f + 0.22 * side + 0.05 * gran
    low = np.exp(-(f * H / rows / 0.006) ** 2)
    h -= 0.25 * np.exp(-(f * H / rows / 0.003) ** 2)
    det = 0.5 + 0.055 * gran + 0.16 * (a - 0.5) - 0.14 * low - 0.10 * (~proud) * ss(0.012, 0.0, dist) - 0.10 * ss(0.85, 1, f)
    save(12, 'shingle', W, H, np.clip(h, 0, 1), 0.010, det)


def gravel():
    W = H = 1.6
    n = 56
    u, v = xx * n, yy * n
    ci, ri = np.floor(u), np.floor(v)
    best = np.full_like(xx, 9.0); second = best.copy(); bid = np.zeros_like(xx)
    wx, wy = noise(131, 40, 400, 1.0) * 0.06, noise(132, 40, 400, 1.0) * 0.06
    for j in (-1, 0, 1):
        for i in (-1, 0, 1):
            cc, rr = (ci + i) % n, (ri + j) % n
            jx, jy = rnd(133, cc, rr), rnd(134, cc, rr)
            sz = 0.75 + 0.5 * rnd(135, cc, rr)
            d = np.hypot(u + wx - (ci + i + jx), (v + wy - (ri + j + jy)) * (0.8 + 0.4 * rnd(136, cc, rr))) / sz
            nearer = d < best
            second = np.where(nearer, best, np.minimum(second, d))
            bid = np.where(nearer, cc + rr * n, bid)
            best = np.where(nearer, d, best)
    gap = second - best
    dome = ss(0.0, 0.35, gap)
    a = rnd(137, bid)
    h = 0.15 + dome * (0.45 + 0.35 * a) + 0.03 * noise(138, 100, 900, 0.4)
    det = 0.5 + (a - 0.5) * 0.42 * dome - 0.20 * (1 - dome) + 0.03 * noise(139, 60, 900, 0.3)
    save(13, 'gravel', W, H, np.clip(h, 0, 1), 0.020, det)


def noises():
    # Not a surface: red clouds, green patches with ragged edges, blue streaks running down, grey fine grain.
    cloud = noise(141, 1.5, 200, 1.35)
    ragged = noise(142, 3, 400, 1.15)
    ragged = ragged - 0.35 * np.abs(noise(143, 12, 300, 1.0))
    streak = noise(144, 6, 400, 0.75, sx=1, sy=22) + 0.35 * noise(145, 3, 60, 1.0, sx=1, sy=5)
    def even(a):   # an even spread of values 0..1, so a threshold is a share of the wall
        o = np.empty(a.size); o[np.argsort(a.ravel())] = np.linspace(0, 1, a.size)
        return o.reshape(a.shape)
    raw(14, 'noise', even(cloud), even(ragged), even(streak), even(noise(146, 60, 1000, 0.35)))


ALL = dict(brick=brick, ashlar=ashlar, dressed=dressed, stucco=stucco, lapsiding=lapsiding, boardbatten=boardbatten,
           corrugated=corrugated, rpanel=rpanel, seam=seam, cmu=cmu, concrete=concrete, claytile=claytile, shingle=shingle,
           gravel=gravel, noise=noises)
if __name__ == '__main__':
    for n in sys.argv[1:] or ALL:
        ALL[n]()
