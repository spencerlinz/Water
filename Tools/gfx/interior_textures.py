#!/usr/bin/env python3
"""Draws the finishes rooms are made of (Assets/textures/rooms/NN_name_diff.jpg and _nor.jpg), from nothing but noise:
original work. Each tiles. `diff` is the colour (sRGB); `nor` is the slope in red and green (OpenGL, green up the
picture) and the roughness in blue. `Shaders/Gfx/Interiors.msl` (ROOM_ layers) says how many metres each covers.

    python3 interior_textures.py <out dir> [name ...]
"""
import sys, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

N = 1024
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
ONLY = set(sys.argv[2:])


def rng(seed): return np.random.default_rng(seed)


def noise(seed, fx, fy=None, sharp=2.0, n=N):
    """Periodic noise, mean 0 and deviation 1, with features of 1/fx of the picture across and 1/fy down."""
    fy = fx if fy is None else fy
    w = np.fft.fft2(rng(seed).standard_normal((n, n)))
    ky = np.fft.fftfreq(n) * n
    kx = np.fft.fftfreq(n) * n
    r = np.sqrt((kx[None, :] / fx) ** 2 + (ky[:, None] / fy) ** 2)
    f = 1.0 / (1.0 + r ** (2 * sharp))
    f[0, 0] = 0
    v = np.real(np.fft.ifft2(w * f))
    return (v - v.mean()) / (v.std() + 1e-9)


def fbm(seed, f, octaves=5, gain=0.5, fy=None):
    s = 0
    a = 1.0
    for o in range(octaves):
        s = s + a * noise(seed + o * 17, f * 2 ** o, None if fy is None else fy * 2 ** o)
        a *= gain
    return s / s.std()


def warp(img, dx, dy):
    """The picture sampled (dx, dy) pixels away, wrapping, smoothly."""
    y, x = np.mgrid[0:N, 0:N].astype(np.float64)
    x = x + dx
    y = y + dy
    x0 = np.floor(x).astype(int)
    y0 = np.floor(y).astype(int)
    fx = x - x0
    fy = y - y0
    a = img[y0 % N, x0 % N]
    b = img[y0 % N, (x0 + 1) % N]
    c = img[(y0 + 1) % N, x0 % N]
    d = img[(y0 + 1) % N, (x0 + 1) % N]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def blur(v, r):
    k = np.exp(-(np.fft.fftfreq(N) * N) ** 2 * (2 * np.pi * r / N) ** 2 / 2)
    return np.real(np.fft.ifft2(np.fft.fft2(v) * k[None, :] * k[:, None]))


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    if np.ndim(a) == 1 or np.ndim(b) == 1 or np.ndim(a) == 3 or np.ndim(b) == 3:
        t = np.asarray(t)[..., None]
    return np.asarray(a) * (1 - t) + np.asarray(b) * t


def save(name, metres, albedo, height, rough):
    """`albedo` linear, `height` in metres, `rough` 0 to 1."""
    if ONLY and name not in ONLY and name.split("_", 1)[1] not in ONLY: return
    a = np.clip(np.broadcast_to(albedo, (N, N, 3)), 0, 1)
    s = np.where(a <= 0.0031308, a * 12.92, 1.055 * np.maximum(a, 1e-6) ** (1 / 2.4) - 0.055)
    Image.fromarray((s * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, name + "_diff.jpg"), quality=90)
    px = metres / N
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * px)
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * px)
    n = np.stack([-gx, gy, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    out = np.stack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, np.clip(np.broadcast_to(rough, (N, N)), 0, 1)], -1)
    Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(OUT, name + "_nor.jpg"), quality=92, subsampling=0)
    print(name, "mean", np.round(a.mean((0, 1)), 3), "rough", round(float(np.mean(rough)), 2))


Y, X = np.mgrid[0:N, 0:N].astype(np.float64)


def wood_field(seed, rings, along=1.0):
    """Flat-sawn grain running across the picture: 0 pale early wood to 1 dark late wood, with fine pores."""
    low = noise(seed, 0.8 * along, 5, 2.5)
    mid = noise(seed + 1, 2 * along, 24, 2.0)
    ph = Y / N * rings + low * 1.5 + mid * 0.22
    r = ph - np.floor(ph)
    late = smooth(0.15, 0.93, r) * (1 - smooth(0.95, 1.0, r))
    pores = noise(seed + 2, 14 * along, 420, 1.6)
    fine = noise(seed + 3, 5 * along, 200, 1.4)
    return late, pores, fine


def boards(name, metres, rows, joints, pale, dark, tone, gap, rough0, seed, cup=0.0004, worn=0.0, grain=0.55, rings=30):
    late, pores, fine = wood_field(seed, rings)
    r = rng(seed + 9)
    h = N / rows
    alb = np.zeros((N, N, 3))
    hgt = np.zeros((N, N))
    rgh = np.zeros((N, N))
    big = fbm(seed + 30, 3, 4)
    for k in range(rows):
        y0, y1 = int(round(k * h)), int(round((k + 1) * h))
        cuts = np.sort((r.random() + (np.arange(joints) + r.uniform(-0.22, 0.22, joints)) / joints) % 1.0) * N
        xs = np.arange(N)
        which = np.searchsorted(cuts, xs) % joints
        d = np.min(np.abs((xs[None, :] - cuts[:, None] + N / 2) % N - N / 2), 0)
        for j in range(joints):
            sel = which == j
            oy, ox = r.integers(0, N, 2)
            flip = r.random() < 0.5
            ys = np.arange(y0, y1)
            src = (ys + oy) % N if not flip else (oy - ys) % N
            L = late[np.ix_(src, (xs[sel] + ox) % N)]
            P = pores[np.ix_(src, (xs[sel] + ox) % N)]
            F = fine[np.ix_(src, (xs[sel] + ox) % N)]
            t = r.normal(0, tone)
            warm = r.normal(0, 0.03)
            c = mix(np.array(pale), np.array(dark), np.clip(L * grain + 0.12 * F + 0.16 + t, 0, 1))
            c = c * (1 + t * 0.7) * np.array([1 + warm, 1, 1 - warm])
            c = c * (1 - 0.28 * smooth(0.9, 2.0, -P))[..., None]
            ix = np.ix_(ys, np.where(sel)[0])
            alb[ix] = c
            across = (ys + 0.5 - (y0 + y1) / 2) / (h / 2)
            hgt[ix] = -cup * across[:, None] ** 2 + 0.00006 * F - 0.00012 * smooth(0.8, 2, -P) + r.normal(0, 0.00012)
            rgh[ix] = rough0 + 0.05 * L + 0.05 * t
        e = np.minimum(np.abs(Y[y0:y1] - y0 + 0.5), np.abs(y1 - Y[y0:y1] - 0.5))
        e = np.minimum(e, d[None, :])
        g = 1 - smooth(gap * 0.4, gap * 1.4, e)
        alb[y0:y1] *= (1 - 0.82 * g)[..., None]
        hgt[y0:y1] -= 0.0012 * g
        rgh[y0:y1] = rgh[y0:y1] * (1 - g) + 0.95 * g
    if worn > 0:
        w = smooth(0.3, 1.6, big) * worn
        alb = mix(alb, alb.mean((0, 1)) * 0.62 + 0.10, w)
        rgh = rgh + 0.2 * w
    alb *= (1 + 0.05 * big)[..., None]
    save(name, metres, alb, hgt, rgh + 0.03 * fbm(seed + 40, 9, 3))


# 00 Oak strip floor, 2 m: sixteen boards of 125 mm, oiled.
boards("00_oakfloor", 2.0, 16, 2, (0.44, 0.285, 0.155), (0.235, 0.13, 0.062), 0.12, 1.6, 0.42, 100, grain=0.42)


# 01 Rough planks, 2.4 m: twelve of 200 mm, sawn, knotted, weathered (barns, cabins, crates).
def planks():
    boards("01_planks", 2.4, 12, 2, (0.33, 0.235, 0.145), (0.15, 0.095, 0.055), 0.16, 3.0, 0.74, 140, cup=0.0012, worn=0.5, grain=0.6, rings=26)


planks()


# 02 Carpet tiles, 1 m: four of 500 mm, quarter-turned from each other, loop pile in three yarns. Grey, to be tinted.
def carpet():
    r = rng(7)
    p = 5.0   # pixels a loop
    row = Y / p
    stagger = (np.floor(row) % 2) * 0.5
    col = X / (p * 1.28) + stagger
    loop = np.sqrt(np.maximum(0, 1 - ((row % 1 - 0.5) * 2) ** 2)) * np.sqrt(np.maximum(0, 1 - ((col % 1 - 0.5) * 2) ** 2 * 0.85))
    R, C = np.floor(row).astype(int), np.floor(col).astype(int)
    rand = r.random((512, 512))
    yarn = rand[R % 512, C % 512]
    run = noise(21, 40, 220, 1.2)
    c = np.where(yarn < 0.17, 0.62, np.where(yarn < 0.55, 0.36, 0.47)) * (1 + 0.10 * run)
    c = c * (0.42 + 0.68 * loop)
    H = N // 2
    a, h = np.zeros((N, N)), np.zeros((N, N))
    for j in range(2):
        for i in range(2):
            s = (slice(j * H, (j + 1) * H), slice(i * H, (i + 1) * H))
            ox = (i * 131 + j * 77)
            qa, qh = np.roll(c, ox, 1)[:H, :H], np.roll(loop, ox, 1)[:H, :H]
            if (i + j) % 2: qa, qh = qa.T, qh.T
            a[s] = qa * (1.0 + (0.07 if (i + j) % 2 else -0.03))
            h[s] = qh
    e = np.minimum(np.minimum(X % H, H - 1 - X % H), np.minimum(Y % H, H - 1 - Y % H))
    a *= 0.72 + 0.28 * smooth(0, 3.5, e)
    a *= 1 + 0.05 * fbm(23, 3, 4)
    alb = a[..., None] * np.array([1.0, 1.0, 1.0])
    save("02_carpet", 1.0, alb, h * 0.0016, 0.97)


carpet()


# 03 Suspended ceiling, 1.2 m: four mineral-fibre tiles of 600 mm, pin-holed, on a white T-bar grid.
def ceiling():
    r = rng(11)
    im = Image.new("L", (N * 2, N * 2), 0)
    d = ImageDraw.Draw(im)
    for _ in range(5200):
        x, y, s = r.random() * N * 2, r.random() * N * 2, r.uniform(0.8, 2.2)
        for ox in (-N * 2, 0, N * 2):
            for oy in (-N * 2, 0, N * 2): d.ellipse((x + ox - s, y + oy - s, x + ox + s, y + oy + s), fill=int(r.uniform(120, 255)))
    for _ in range(900):   # fissures, all ways
        x, y, a, l = r.random() * N * 2, r.random() * N * 2, r.random() * np.pi, r.uniform(8, 26)
        pts = [(x, y)]
        for k in range(4):
            a += r.normal(0, 0.45)
            pts.append((pts[-1][0] + np.cos(a) * l / 4, pts[-1][1] + np.sin(a) * l / 4))
        for ox in (-N * 2, 0, N * 2):
            for oy in (-N * 2, 0, N * 2): d.line([(p + ox, q + oy) for p, q in pts], fill=int(r.uniform(140, 255)), width=int(r.integers(2, 5)))
    pit = np.asarray(im.resize((N, N), Image.LANCZOS)).astype(float) / 255
    H = N // 2
    e = np.minimum(np.minimum(X % H, H - X % H), np.minimum(Y % H, H - Y % H)) / N * 1.2   # metres to the grid's line
    bar = 1 - smooth(0.0115, 0.0135, e)
    reveal = smooth(0.012, 0.0145, e) * (1 - smooth(0.018, 0.0215, e))
    grainy = fbm(12, 60, 3)
    tone = np.array([[0.0, 0.012], [-0.014, 0.006]])[(Y // H).astype(int), (X // H).astype(int)]
    a = 0.77 + tone + 0.012 * grainy - 0.40 * pit
    a = a * (1 - bar) + 0.80 * bar
    a = a * (1 - 0.45 * reveal)
    h = (-0.007 * (1 - smooth(0.0, 1.0, bar)) * 1.0) + 0.0045 * smooth(0.018, 0.024, e) * (1 - bar) - 0.0016 * pit * (1 - bar) + 0.0001 * grainy
    save("03_ceiling", 1.2, a[..., None] * np.array([1.0, 0.995, 0.975]), blur(h, 0.6), 0.93 - 0.5 * bar)


ceiling()


# 04 Painted plasterboard, 1.5 m: roller stipple, long hollows, the odd scuff. Near white, to be tinted.
def paint():
    st = noise(31, 260, None, 1.3)
    lo = fbm(33, 3, 4)
    scuff = smooth(1.7, 2.6, noise(35, 9, 60, 2)) * smooth(0.2, 1.2, noise(36, 4))
    a = 0.80 + 0.007 * st + 0.018 * lo - 0.06 * scuff
    save("04_paint", 1.5, a[..., None] * np.ones(3), 0.00009 * st + 0.0009 * lo, 0.62 + 0.05 * lo - 0.12 * scuff)


paint()


# 05 Terrazzo, 1 m: marble chips in cream cement, ground and polished.
def terrazzo():
    r = rng(51)
    S = 2
    im = Image.new("RGB", (N * S, N * S), (201, 193, 178))
    hh = Image.new("L", (N * S, N * S), 0)
    d, dh = ImageDraw.Draw(im), ImageDraw.Draw(hh)
    cols = [(224, 218, 205), (120, 112, 104), (72, 68, 66), (168, 138, 112), (196, 176, 150), (150, 152, 148)]
    p = [0.34, 0.16, 0.12, 0.12, 0.16, 0.10]
    for size, count in ((17, 420), (9, 1700), (4.2, 6000), (2.0, 14000)):
        for _ in range(count):
            x, y = r.random(2) * N * S
            n = int(r.integers(4, 8))
            an = np.sort(r.random(n)) * 2 * np.pi
            rad = size * S * r.uniform(0.55, 1.1, n) * 0.5
            c = np.array(cols[r.choice(6, p=p)]) + r.normal(0, 7, 3)
            c = tuple(int(np.clip(v, 0, 255)) for v in c)
            for ox in (-N * S, 0, N * S):
                if not -30 * S < x + ox < N * S + 30 * S: continue
                for oy in (-N * S, 0, N * S):
                    if not -30 * S < y + oy < N * S + 30 * S: continue
                    q = [(x + ox + np.cos(t) * s, y + oy + np.sin(t) * s) for t, s in zip(an, rad)]
                    d.polygon(q, fill=c)
                    dh.polygon(q, fill=255)
    a = (np.asarray(im.resize((N, N), Image.LANCZOS)).astype(float) / 255) ** 2.2
    chip = np.asarray(hh.resize((N, N), Image.LANCZOS)).astype(float) / 255
    a = a * (1 + 0.035 * fbm(55, 4, 4))[..., None]
    save("05_terrazzo", 1.0, a, 0.00002 * chip, 0.20 + 0.05 * (1 - chip) + 0.025 * fbm(56, 5, 4))


terrazzo()


# 06 Honed limestone slabs, 2.4 m: 1200 x 600 mm, running bond, soft veins.
def stone():
    r = rng(61)
    wx, wy = noise(62, 4) * 60, noise(63, 4) * 60
    v1 = 1 - np.abs(warp(fbm(64, 3, 5), wx, wy))
    v2 = 1 - np.abs(warp(fbm(65, 7, 4), wx * 0.5, wy * 0.5))
    cloud = fbm(66, 3, 6)
    vein = smooth(0.86, 1.0, v1) * 0.8 + smooth(0.93, 1.0, v2) * 0.4
    base = mix(np.array([0.60, 0.545, 0.46]), np.array([0.50, 0.44, 0.355]), np.clip(0.5 + 0.28 * cloud, 0, 1))
    a = mix(base, np.array([0.335, 0.265, 0.19]), np.clip(vein, 0, 1) * 0.42)
    out, h = np.zeros((N, N, 3)), np.zeros((N, N))
    e = np.zeros((N, N))
    for j in range(4):
        for i in range(2):
            x0 = (i * 512 + (256 if j % 2 else 0)) % N
            ys = np.arange(j * 256, j * 256 + 256)
            xs = (np.arange(512) + x0) % N
            oy, ox = r.integers(0, N, 2)
            t = 1 + r.normal(0, 0.045)
            out[np.ix_(ys, xs)] = a[np.ix_((ys + oy) % N, (np.arange(512) + ox) % N)] * t
            ex = np.minimum(np.arange(512), 511 - np.arange(512))
            ey = np.minimum(np.arange(256), 255 - np.arange(256))
            e[np.ix_(ys, xs)] = np.minimum(ex[None, :], ey[:, None])
    g = 1 - smooth(0.3, 1.5, e)
    out = mix(out, np.array([0.24, 0.215, 0.18]), g)
    save("06_stone", 2.4, out, -0.0008 * g + 0.00002 * cloud, 0.24 + 0.03 * cloud + 0.4 * g)


stone()


# 07 Vinyl composition tile, 1.2 m: sixteen of 300 mm, each streaked its own way, two shades. To be tinted.
def vinyl():
    r = rng(71)
    s1, s2 = noise(72, 26, 90, 1.5), noise(73, 60, 150, 1.4)
    st = smooth(0.7, 1.9, s1) * 0.6 - smooth(0.8, 2.0, -s2) * 0.8
    H = N // 4
    a = np.zeros((N, N))
    for j in range(4):
        for i in range(4):
            oy, ox = r.integers(0, N - H, 2)
            q = st[oy:oy + H, ox:ox + H]
            if (i + j) % 2: q = q.T
            a[j * H:(j + 1) * H, i * H:(i + 1) * H] = 0.60 + 0.055 * q + r.normal(0, 0.012)
    e = np.minimum(np.minimum(X % H, H - 1 - X % H), np.minimum(Y % H, H - 1 - Y % H))
    g = 1 - smooth(0.2, 1.3, e)
    lo = fbm(74, 3, 5)
    scuff = smooth(1.9, 2.8, noise(75, 5, 80, 2)) + smooth(1.9, 2.8, noise(76, 80, 5, 2))
    a = a * (1 - 0.35 * g) * (1 + 0.03 * lo) - 0.05 * scuff
    save("07_vinyl", 1.2, a[..., None] * np.array([1.0, 0.985, 0.95]), -0.0003 * g + 0.00012 * lo, 0.30 + 0.05 * lo + 0.12 * scuff + 0.3 * g)


vinyl()


# 08 Glazed wall tile, 1.2 m: 200 x 100 mm, running bond, white, each set a hair out of true.
def tile():
    r = rng(81)
    rows, cols = 12, 6
    h = N / rows
    w = N / cols
    row = np.floor(Y / h).astype(int)
    xx = (X + (row % 2) * w / 2) % N
    col = np.floor(xx / w).astype(int)
    fx, fy = xx - col * w, Y - row * h
    e = np.minimum(np.minimum(fx, w - fx), np.minimum(fy, h - fy))
    g = 1 - smooth(1.2, 2.2, e)
    tx, ty, tn = r.normal(0, 1, (rows, cols)), r.normal(0, 1, (rows, cols)), r.normal(0, 1, (rows, cols))
    tilt = (tx[row, col] * (fx / w - 0.5) * w + ty[row, col] * (fy / h - 0.5) * h) * (1.2 / N) * 0.006
    pillow = -0.0012 * np.exp(-e / 4.0)
    a = 0.76 * (1 + 0.02 * tn[row, col]) * np.ones((N, N))
    a = a * (1 - g) + 0.46 * g * (1 + 0.12 * fbm(83, 12, 3))
    save("08_tile", 1.2, a[..., None] * np.array([1.0, 0.99, 0.965]), tilt * (1 - g) + pillow - 0.0014 * g + 0.00003 * noise(84, 14), 0.10 + 0.75 * g)


tile()


# 09 Veneer, 1.2 m: walnut, one flat-cut sheet, grain up the picture. For panelling, doors, beams, furniture.
def veneer():
    late, pores, fine = wood_field(91, 26, 0.35)
    late2, _, _ = wood_field(97, 60, 0.35)
    t = np.clip(0.55 * late + 0.25 * late2 + 0.10 * fine + 0.08, 0, 1)
    a = mix(np.array([0.285, 0.165, 0.088]), np.array([0.105, 0.052, 0.026]), t)
    a = a * (1 - 0.35 * smooth(0.8, 2, -pores))[..., None] * (1 + 0.06 * fbm(95, 2, 3))[..., None]
    a = np.transpose(a, (1, 0, 2))
    h = (0.00005 * fine - 0.0001 * smooth(0.8, 2, -pores)).T
    save("09_veneer", 1.2, a, h, 0.36 + 0.06 * late.T + 0.1 * smooth(0.8, 2, -pores).T)


veneer()


# 10 Wallpaper, 1.2 m: satin stripes 100 mm wide with a trellis of small sprigs over them. To be tinted.
def paper():
    im = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(im)
    s = N / 6
    for j in range(-1, 7):
        for i in range(-1, 7):
            x, y = (i + 0.5) * s, (j + (0.5 if i % 2 else 0)) * s
            for k in range(4):   # four petals and a stem's two leaves
                a = k * np.pi / 2 + np.pi / 4
                cx, cy = x + np.cos(a) * 9, y + np.sin(a) * 9
                d.ellipse((cx - 5.5, cy - 5.5, cx + 5.5, cy + 5.5), fill=255)
            d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=90)
            d.line((x, y + 14, x, y + 44), fill=200, width=2)
            for m in (-1, 1): d.polygon([(x, y + 38), (x + m * 13, y + 24), (x + m * 17, y + 30), (x + m * 5, y + 40)], fill=220)
    m = np.asarray(im.filter(ImageFilter.GaussianBlur(0.8))).astype(float) / 255
    t = (X / N * 6) % 1
    band = smooth(0.0, 0.01, t) - smooth(0.5, 0.51, t)
    line = np.exp(-((t - 0.04) / 0.008) ** 2) + np.exp(-((t - 0.46) / 0.008) ** 2)
    weave = noise(101, 340, 120, 1.2)
    lo = fbm(102, 2, 4)
    a = 0.60 + 0.055 * band + 0.10 * m + 0.07 * line + 0.012 * weave + 0.012 * lo
    save("10_wallpaper", 1.2, a[..., None] * np.array([1.0, 0.985, 0.95]), 0.00005 * m + 0.00003 * weave, 0.74 - 0.16 * band - 0.1 * m)


paper()


# 11 Painted concrete block, 1.6 m: 400 x 200 mm in running bond, open-pored under the paint. To be tinted.
def block():
    r = rng(111)
    rows, cols = 8, 4
    h, w = N / rows, N / cols
    row = np.floor(Y / h).astype(int)
    xx = (X + (row % 2) * w / 2) % N
    col = np.floor(xx / w).astype(int)
    wob = 0.9 * noise(112, 30)
    e = np.minimum(np.minimum(xx - col * w, w - xx + col * w), np.minimum(Y - row * h, h - Y + row * h)) + wob
    g = 1 - smooth(2.5, 6.5, e)
    pits = smooth(1.05, 2.0, noise(113, 150, None, 1.4)) * 0.9 + smooth(1.6, 2.5, noise(114, 70, None, 1.6))
    tn = r.normal(0, 1, (rows, cols))[row, col]
    lo = fbm(115, 3, 5)
    a = 0.66 * (1 + 0.02 * tn + 0.035 * lo) - 0.13 * pits * (1 - g) - 0.10 * g
    save("11_block", 1.6, a[..., None] * np.array([1.0, 0.99, 0.96]),
         blur(-0.0034 * g - 0.0022 * pits * (1 - g) + 0.0002 * noise(116, 220, None, 1.2), 0.7), 0.58 + 0.2 * pits + 0.04 * lo)


block()


# 12 Steel roof deck from beneath, 1.2 m: six ribs across the picture's height, galvanised, dusty.
def deck():
    t = (Y / N * 6) % 1
    prof = smooth(0.16, 0.26, t) - smooth(0.62, 0.72, t)
    r = rng(121)
    pts = r.random((900, 2)) * N
    # Spangle: which of the nearest crystals each point is of (at a quarter of the size, wrapped).
    q = N // 4
    yy, xx = np.mgrid[0:q, 0:q] * 4.0
    best = np.full((q, q), 1e9)
    idx = np.zeros((q, q), int)
    for i, (py, px) in enumerate(pts):
        dx = np.abs(xx - px); dx = np.minimum(dx, N - dx)
        dy = np.abs(yy - py); dy = np.minimum(dy, N - dy)
        dd = dx * dx + dy * dy
        s = dd < best
        best[s] = dd[s]
        idx[s] = i
    sp = np.repeat(np.repeat(r.normal(0, 1, 900)[idx], 4, 0), 4, 1)
    lo = fbm(122, 3, 5)
    rust = smooth(1.4, 2.6, fbm(123, 6, 5)) * 0.5
    a = mix(np.array([0.40, 0.41, 0.42]), np.array([0.22, 0.115, 0.06]), rust) * (1 + 0.05 * sp + 0.09 * lo)[..., None] * (0.62 + 0.38 * prof)[..., None]
    save("12_deck", 1.2, a, 0.030 * blur(prof, 1.5) * 0.6, 0.46 + 0.05 * sp + 0.25 * rust)


deck()


# 13 A rug: the picture is all of it, border to border, once (a third longer than wide when laid).
def rug():
    im = Image.new("RGB", (N, N), (92, 24, 22))
    d = ImageDraw.Draw(im)
    navy, red, cream, gold, teal = (26, 32, 52), (104, 26, 24), (196, 178, 142), (158, 112, 52), (54, 84, 82)

    def frame(m, c): d.rectangle((m, m, N - 1 - m, N - 1 - m), fill=c)
    frame(0, navy); frame(14, gold); frame(20, navy); frame(34, cream); frame(42, red); frame(120, cream); frame(128, navy); frame(146, gold); frame(152, red)
    # The border's flowers.
    for k in range(18):
        t = 81 + (N - 162) * (k + 0.5) / 18
        for x, y in ((t, 81), (t, N - 81), (81, t), (N - 81, t)):
            for s, c in ((25, navy), (18, gold if k % 2 else teal), (9, cream), (4, red)):
                d.polygon([(x, y - s), (x + s, y), (x, y + s), (x - s, y)], fill=c)
    # The field: rows of small lozenges, a stepped medallion with spandrels.
    for j in range(24):
        for i in range(24):
            x, y = 168 + (i + 0.5 + 0.5 * (j % 2)) * 29.5, 168 + (j + 0.5) * 29.2
            if x > N - 172: continue
            c = (gold, teal, cream)[(i + 2 * j) % 3]
            d.polygon([(x, y - 6), (x + 6, y), (x, y + 6), (x - 6, y)], fill=c)
    cx = N / 2

    def step(R, c, n=9):
        pts = []
        for q in range(4):
            for k in range(n):
                a, b = R * (1 - k / n), R * (k / n)
                p = [(a, b), (a, R * ((k + 1) / n))]
                for u, v in p:
                    for _ in range(q): u, v = -v, u
                    pts.append((cx + u, cx + v))
        d.polygon(pts, fill=c)
    for R, c in ((330, gold), (322, navy), (262, cream), (254, red), (196, gold), (188, teal), (128, cream), (120, navy), (66, gold), (56, red), (24, cream)): step(R, c)
    for k in range(8):
        a = k * np.pi / 4 + np.pi / 8
        for R, s in ((288, 15), (222, 12), (156, 10), (92, 9)):
            x, y = cx + np.cos(a) * R * 0.74, cx + np.sin(a) * R * 0.74
            d.polygon([(x, y - s), (x + s, y), (x, y + s), (x - s, y)], fill=cream if R in (288, 156) else gold)
    for sx in (0, 1):
        for sy in (0, 1):
            for R, c in ((150, gold), (142, navy), (96, cream), (88, teal), (44, gold)):
                X0, Y0 = (152 if not sx else N - 153), (152 if not sy else N - 153)
                mx, my = (1 if not sx else -1), (1 if not sy else -1)
                pts = [(X0, Y0)]
                for k in range(7): pts += [(X0 + mx * R * (1 - k / 7), Y0 + my * R * k / 7), (X0 + mx * R * (1 - k / 7), Y0 + my * R * (k + 1) / 7)]
                d.polygon(pts, fill=c)
    a = (np.asarray(im.filter(ImageFilter.GaussianBlur(1.1))).astype(float) / 255) ** 2.2
    k = noise(131, 300, 60, 1.1)
    abrash = noise(132, 0.6, 9, 2)
    a = a * (1 + 0.13 * k + 0.10 * abrash)[..., None] + 0.012
    save("13_rug", 2.0, a, 0.0004 * k, 0.98)


rug()


# 14 Power-floated concrete, 4 m: burnished swirls, hairline cracks, stains, a sawn joint each 4 m.
def slab():
    wx, wy = noise(141, 3) * 40, noise(142, 3) * 40
    cl = warp(fbm(143, 2.5, 6, 0.55), wx, wy)
    fine = noise(144, 200, None, 1.0)
    crack = np.minimum(np.abs(warp(fbm(145, 2, 6, 0.6), wx, wy)) / 0.012, 1)
    keep = smooth(0.3, 1.0, noise(146, 2.5))
    crack = 1 - (1 - crack) * keep
    stain = smooth(1.1, 2.0, fbm(147, 5, 4)) * 0.5
    e = np.minimum(np.minimum(X, N - 1 - X), np.minimum(Y, N - 1 - Y))
    j = 1 - smooth(0.4, 1.6, e)
    a = 0.335 * (1 + 0.115 * cl + 0.025 * fine) * (0.66 + 0.34 * crack) * (1 - 0.32 * stain) * (1 - 0.55 * j)
    save("14_slab", 4.0, a[..., None] * np.array([1.02, 1.0, 0.955]), -0.0015 * j - 0.0006 * (1 - crack) + 0.0006 * cl, 0.44 + 0.06 * cl + 0.2 * stain + 0.3 * j)


slab()


# 15 Beadboard, 1.2 m: twelve 100 mm boards up the picture, painted. To be tinted.
def bead():
    t = (X / N * 12) % 1
    g = np.exp(-((t - 0.04) / 0.018) ** 2) + np.exp(-((t - 0.115) / 0.014) ** 2) * 0.7
    st = noise(151, 30, 260, 1.3).T
    lo = fbm(152, 3, 4)
    a = 0.78 * (1 + 0.012 * lo + 0.008 * st) * (1 - 0.45 * np.clip(g, 0, 1))
    h = -0.0022 * np.clip(g, 0, 1) + 0.0014 * np.exp(-((t - 0.077) / 0.022) ** 2) + 0.00004 * st
    save("15_bead", 1.2, a[..., None] * np.ones(3), h, 0.40 + 0.03 * lo)


bead()
