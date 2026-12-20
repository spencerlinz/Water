#!/usr/bin/env python3
"""Makes the cleric: the fourth piloted mech, a towering holy knight about twenty metres tall, the tank and healer of a
squad. White armour that reads as old cracked stone, edged in worn gold and lit in blue; gold crosses on its
pauldrons, chest, thighs and knees; a winged helm; a tabard down its front and a torn cape behind. In its right fist a
long winged spear, which it throws and calls back; on its left arm a tower shield from its feet to its head, which
breaks into twelve pieces to make a bubble round its squad. Built, like the other mechs (Tools/build_mech.py), as
separate rigid parts that the game puts together and turns about their joints, on the same skeleton (pelvis, torso,
thigh, shin, foot), with an elbow in each arm (as the ANVIL has) so the game can reach either hand where it wants it,
and the spear, the shield's pieces, the tabard and the cape as parts of their own.

    pelvis        the hip block and axles, the waist bearing, a belt in gold, a two-plate tasset over each thigh with a
                  gold cross, and a plate behind
    torso         a banded waist, a broad chest with a gold-edged plate over each side, a gold winged cross between
                  them and blue lights under them; a collar edged in gold, the helm (a dark face behind a white mask, two
                  blue eyes, a gold brow, a gold crest and gold wings either side, a blue T at the back), the shoulder
                  sockets and a plate on the back the cape hangs over
    thigh         hip knuckle, frame and shell, a gold-edged plate down the front with a gold cross, lights at the sides
    shin          knee knuckle, a domed knee cop edged in gold with a cross, the greave, a light down its front, ankle
                  guards
    foot          ankle lugs and axle, a broad sabaton in lames with a gold toe, a thick sole
    upper_arm_r   the right upper arm, hanging: shoulder ball, frame and shell, a great pauldron edged in gold with a
                  gold cross on it and a smaller plate under it, a light down its outside, the elbow
    upper_arm_l   the left, its mirror
    forearm_r     the right forearm, hanging: a gold-edged cop over the elbow, the gauntlet with blue lights and a gold
                  cuff, and a closed fist round a haft running through it along the part's own Z
    forearm_l     the left, its mirror
    spear         the winged spear along Z, held at its balance: a long leaf blade with a gold rib, a gold crossguard of
                  wings with a blue gem, a haft wrapped dark red above the hand and dark blue below, gold bands, a gold
                  butt spike
    shard00-11    the tower shield in twelve pieces (three across, four down, numbered across from the top left), all
                  in the shield's own frame so that together they are the whole shield: a gold frame round a white
                  stone face stepped like battlements at the top and pointed at the bottom, a great gold cross ringed in
                  blue with a halo and blue rays, two small crosses up top, blue lines down the edges, a gold crest
                  with a star, dark ribs and white panels on the back and a handle
    tabard        white cloth hanging from the belt to the knees, pointed, folded, a gold border, a blue star-cross and
                  a gold winged clasp
    cape          a long white cape hanging from high on the back, gold-edged, a gold winged emblem and a blue
                  star-cross on it, torn at the bottom

Usage: python3 -I Tools/build_mech_cleric.py <project root> [part ...]   (none named: all)
CLERIC_DRAFT=1 writes quarter-size textures (no smaller than 512), for a quick look.

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/cleric_parts.json records where that joint ends up when
the loader re-centres the model (`pivot`) and the part's child joints and named points (`points`). The bones (thigh,
shin, the arms) hang down their own -Y. The fists close round a haft along their own Z; the shield's handle runs along
its own Y. The shield's pieces each record their middle (`centre`, in the shield's frame), for flying apart.

The painting is build_mech.py's own, the glow map and writing build_mech_anvil.py's, the shapes build_mech_sylvara.py's
(all imported, not copied). On top of them the white plate gets a network of fine dark cracks, and the spear's wraps a
spiral. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402
import build_mech_sylvara as bs  # noqa: E402  (its shapes; its livery is replaced below)

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit

# MARK: livery and glow

# White plate like old glazed stone over a dark gunmetal frame; worn gold; white cloth; the spear's wraps.
bm.MATS["paint"] = (lin(226, 223, 215), 0.5, 0.0)
bm.MATS["paint2"] = (lin(176, 173, 166), 0.55, 0.0)
bm.MATS["frame"] = (lin(46, 48, 53), 0.38, 0.8)
bm.MATS["gold"] = (lin(224, 170, 78), 0.3, 1.0)
bm.MATS["cloth"] = (lin(230, 226, 216), 0.9, 0.0)
bm.MATS["wrapred"] = (lin(112, 26, 30), 0.62, 0.0)
bm.MATS["wrapblue"] = (lin(30, 42, 96), 0.62, 0.0)
bm.MATS["blade"] = (lin(230, 232, 236), 0.4, 1.0)
bm.MATS["glow"] = (lin(150, 214, 255), 0.1, 0.0)
bm.MATS["visor"] = (lin(110, 190, 255), 0.06, 0.0)
bm.MATS["gem"] = (lin(150, 215, 255), 0.04, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
# Chipped, the plate shows a duller body under its glaze, and the steel under that.
bm.PRIMER = lin(176, 172, 162)
bm.BARE = lin(122, 124, 128)
bm.GRIME = lin(96, 92, 84)
bm.DUST = lin(178, 170, 154)
bm.WEAR = 0.55
# Saturated, so that after tone mapping the lights read blue, not white.
ba.GLOW.clear()
ba.GLOW.update({
    "glow": np.array([0.05, 0.3, 0.95]),
    "visor": np.array([0.12, 0.45, 1.0]),
    "gem": np.array([0.2, 0.55, 1.0]),
})
ba.EMISSIVE_STRENGTH = 4.0

Mesh = bm.Mesh
taper, box, lathe, cylinder, polygon, obox = bm.taper, bm.box, bm.lathe, bm.cylinder, bm.polygon, bm.obox
loft, plate, sring, shell_y, surface = bs.loft, bs.plate, bs.sring, bs.shell_y, bs.surface
fin, beam, light, spike, frame, ellipsoid, tg = bs.fin, bs.beam, bs.light, bs.spike, bs.frame, bs.ellipsoid, bs.tg
prism_z = ba.prism_z

# MARK: the body's numbers (the game's `Mech.Spec.cleric` holds the same, times three)

HIP_HALF = 0.66
WAIST = 0.47
THIGH = 1.66
SHIN = 1.73
ANKLE = 0.33
SHOULDER = (1.42, 1.8, 0.0)
EYE = (0.0, 2.2, -0.45)
CAPE = (0.0, 1.95, 0.5)
TABARD = (0.0, 0.3, -0.42)
UPPER = 1.35
GRIP = 1.3
# The spear, along Z from its grip: the point of the blade, the butt spike's tip.
SPEAR_TIP = -4.45
SPEAR_BUTT = 3.05
# The shield as drawn (its face toward -Z): its sides, top and point; the front of its face, of its gold frame, and its
# back. Its handle is at HANDLE as drawn, and is the origin of the shield's own frame: high enough that with the
# forearm level the shield's point is just off the ground, and far enough behind that the forearm clears its back.
SHIELD_X = 1.8
SHIELD_TOP = 2.62
SHIELD_PEAK = 2.8
SHIELD_POINT = -3.4
FACE_Z = -0.38
RIM_Z = -0.45
BACK_Z = -0.17
# Where it is cut into twelve: three columns, four rows (top first).
COLS = [-SHIELD_X, -0.6, 0.6, SHIELD_X]
ROWS = [SHIELD_PEAK, 1.75, 0.0, -1.7, SHIELD_POINT]
SEAM = 0.016
HANDLE = (0.0, 1.0, 0.2)


# MARK: the painting: cracks in the white plate, a spiral round the wraps

_paint = bm.paint


def worley_border(p, freq, seed):
    """How far (in metres, roughly) each point is from the nearest border between the cells of a 3D Voronoi
    pattern `freq` cells to the metre."""
    q = p * freq
    i = np.floor(q).astype(np.int64)
    f1 = np.full(len(p), 9.0)
    f2 = np.full(len(p), 9.0)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                cx, cy, cz = i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz
                fx = cx + bm._hash(cx, cy, cz, seed)
                fy = cy + bm._hash(cx, cy, cz, seed + 1)
                fz = cz + bm._hash(cx, cy, cz, seed + 2)
                d = np.sqrt((q[:, 0] - fx) ** 2 + (q[:, 1] - fy) ** 2 + (q[:, 2] - fz) ** 2)
                f2 = np.where(d < f1, f1, np.minimum(f2, d))
                f1 = np.minimum(f1, d)
    return (f2 - f1) / (2 * freq)


def cracks(p, texel, seed):
    """Fine dark cracks across the white plate, 0 (none) to about 0.7: a few long ones between big cells and a craze of
    small ones in patches, each fading in and out along its length, jagged where the pattern is warped."""
    warp = np.stack([bm.fbm(p, 6, 3, seed + 70 + k) for k in range(3)], 1) * 0.035
    q = p + warp
    big = worley_border(q, 2.6, seed + 80)
    fine = worley_border(q, 9.0, seed + 90)
    # A crack has a width of its own (a few centimetres at the game's scale), and is never thinner than a texel.
    w_big, w_fine = max(0.9 * texel, 0.009), max(0.7 * texel, 0.005)
    line_big = np.clip(1 - big / w_big, 0, 1)
    line_fine = np.clip(1 - fine / w_fine, 0, 1)
    # Each border kept only here and there, and fading along its length, so the cracks run and stop.
    keep_big = np.clip((bm.vnoise(q, 1.8, seed + 100) - 0.36) * 4, 0, 1) * np.clip(bm.vnoise(q, 7, seed + 102) * 1.8 - 0.15, 0, 1)
    keep_fine = np.clip((bm.vnoise(q, 2.5, seed + 101) - 0.55) * 4, 0, 1) * np.clip(bm.vnoise(q, 14, seed + 103) * 1.7 - 0.25, 0, 1)
    return np.clip(0.68 * line_big * keep_big + 0.45 * line_fine * keep_fine, 0, 0.7)


def paint(mesh, size, dens, maps, ground, seed):
    col, rough, metal, ao, covered = _paint(mesh, size, dens, maps, ground, seed)
    cid, pos, nrm, loc = maps
    charts = mesh.charts
    stone = np.array([ch.mat in bm.PAINTED and not ch.tags.get("smooth") for ch in charts] + [False])
    sel = stone[cid]
    if sel.any():
        p = pos[sel].astype(np.float64)
        c = cracks(p, 1.0 / dens, seed)
        # A faint mottle in the stone, and the cracks.
        mott = 1 + 0.05 * bm.fbm(p, 4.0, 3, seed + 60)
        col[sel] = col[sel] * (mott * (1 - c))[:, None]
        rough[sel] = np.clip(rough[sel] + 0.25 * c, 0, 1)
    for k, ch in enumerate(charts):
        pitch = ch.tags.get("wrap")
        if not pitch:
            continue
        here = cid == k
        p = pos[here].astype(np.float64)
        # A strap wound round the haft (along Z): dark where each turn overlaps the last.
        s = np.mod(np.arctan2(p[:, 1], p[:, 0]) / (2 * np.pi) + p[:, 2] / pitch, 1.0)
        edge = np.minimum(s, 1 - s)
        shade = 0.68 + 0.32 * np.clip(edge / 0.16, 0, 1)
        col[here] = col[here] * shade[:, None]
        rough[here] = np.clip(rough[here] + 0.1 * (1 - shade), 0, 1)
    return col, rough, metal, ao, covered


bm.paint = paint


# MARK: shapes

def offset_convex(pts, d):
    """A convex outline pushed out by `d` all round (in by a negative `d`)."""
    P = np.asarray(pts, dtype=np.float64)
    n = len(P)
    area2 = sum(P[i, 0] * P[(i + 1) % n, 1] - P[(i + 1) % n, 0] * P[i, 1] for i in range(n))
    sgn = 1.0 if area2 > 0 else -1.0
    lines = []
    for i in range(n):
        a, b = P[i], P[(i + 1) % n]
        e = unit(b - a)
        out = np.array([e[1], -e[0]]) * sgn
        lines.append((a + out * d, e))
    res = []
    for i in range(n):
        (p1, e1), (p2, e2) = lines[i - 1], lines[i]
        A = np.array([e1, -e2]).T
        if abs(np.linalg.det(A)) < 1e-9:
            res.append(p2)
            continue
        t = np.linalg.solve(A, p2 - p1)[0]
        res.append(p1 + t * e1)
    return [tuple(r) for r in res]


def clip(poly, x0, x1, y0, y1):
    """A convex outline cut to a rectangle (Sutherland-Hodgman)."""
    def cut(pts, inside, meet):
        out = []
        for i in range(len(pts)):
            a, b = pts[i - 1], pts[i]
            ia, ib = inside(a), inside(b)
            if ib:
                if not ia:
                    out.append(meet(a, b))
                out.append(b)
            elif ia:
                out.append(meet(a, b))
        return out

    def at_x(x):
        return lambda a, b: (x, a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]))

    def at_y(y):
        return lambda a, b: (a[0] + (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]), y)

    pts = [tuple(p) for p in poly]
    for inside, meet in ((lambda p: p[0] >= x0, at_x(x0)), (lambda p: p[0] <= x1, at_x(x1)),
                         (lambda p: p[1] >= y0, at_y(y0)), (lambda p: p[1] <= y1, at_y(y1))):
        if not pts:
            return []
        pts = cut(pts, inside, meet)
    return pts


def area(poly):
    P = np.asarray(poly, dtype=np.float64)
    if len(P) < 3:
        return 0.0
    return 0.5 * abs(np.sum(P[:, 0] * np.roll(P[:, 1], -1) - np.roll(P[:, 0], -1) * P[:, 1]))


def prism(m, poly, z_back, z_front, mat, bevel=0.0, tags=None):
    """`ba.prism_z` over a convex outline, its bevel no wider than the outline allows; slivers left out."""
    P = np.asarray(poly, dtype=np.float64)
    if len(P) < 3 or area(P) < 2e-5:
        return
    c = P.mean(0)
    gaps = []
    for i in range(len(P)):
        e, q = P[(i + 1) % len(P)] - P[i], c - P[i]
        L = np.linalg.norm(e)
        if L < 1e-6:
            continue
        gaps.append(abs(e[0] * q[1] - e[1] * q[0]) / L)
    if not gaps or min(gaps) < 2e-3:
        return
    prism_z(m, [tuple(p) for p in P], z_back, z_front, mat, bevel=min(bevel, 0.4 * min(gaps)), tags=tg(tags))


def rect(x0, x1, y0, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def quad_along(a, b, w):
    """A strip `w` wide down the middle of the line from a to b (in 2D)."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    e = unit(b - a)
    n = np.array([-e[1], e[0]]) * w / 2
    return [tuple(a - n), tuple(b - n), tuple(b + n), tuple(a + n)]


def mframe(p, z, yhint=(0, 1, 0)):
    """A frame at `p`: z along `z` (out of a surface), y as near `yhint` as it can be, x across (right-handed)."""
    z = unit(z)
    y = np.asarray(yhint, dtype=np.float64)
    y = unit(y - z * np.dot(y, z))
    x = np.cross(y, z)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, p
    return M


def bulge(p0, n0, yhint, rx, ry):
    """A curved surface through `p0`, facing `n0`, bending away at radius `rx` across and `ry` up (a paraboloid): the
    point and its outward normal at (u, v) across it."""
    M = mframe(np.asarray(p0, dtype=np.float64), n0, yhint)
    xv, yv, n = M[:3, 0], M[:3, 1], M[:3, 2]

    def f(u, v):
        p = M[:3, 3] + u * xv + v * yv - n * (u * u / (2 * rx) + v * v / (2 * ry))
        return p, unit(n + xv * u / rx + yv * v / ry)
    return f


def on_surface(at, normal):
    """`bs.surface`'s shell as such a function, in the shell's own x and y."""
    return lambda u, v: (at(u, v), normal(u, v))


def outline_grid(poly, nu, nv):
    """A grid of (u, v) over a convex outline: rows across it from its bottom to its top, each spanning it."""
    P = np.asarray(poly, dtype=np.float64)
    v0, v1 = P[:, 1].min(), P[:, 1].max()
    vs = np.linspace(v0 + 1e-4, v1 - 1e-4, nv)
    rows = []
    for v in vs:
        xs = []
        for i in range(len(P)):
            a, b = P[i - 1], P[i]
            if (a[1] - v) * (b[1] - v) <= 0 and abs(b[1] - a[1]) > 1e-12:
                xs.append(a[0] + (b[0] - a[0]) * (v - a[1]) / (b[1] - a[1]))
        lo, hi = (min(xs), max(xs)) if xs else (0.0, 0.0)
        rows.append([(u, v) for u in np.linspace(lo, hi, nu)])
    return rows


def sheet(m, f, poly, lift, thick, mat, nu=7, nv=7, tags=None):
    """A curved plate over a convex outline laid on a surface (`f`: (u, v) to point and normal), `lift` off it."""
    G = []
    for row in outline_grid(poly, nu, nv):
        pts = []
        for u, v in row:
            p, n = f(u, v)
            pts.append(p + n * lift)
        G.append(pts)
    G = np.array(G)
    c = G.reshape(-1, 3).mean(0)
    _, n = f(*np.asarray(poly).mean(0))
    plate(m, G, thick, mat, c - n * 3.0, tags=tags)


def gsheet(m, f, poly, lift, thick, mat="paint", trim=0.03, nu=7, nv=7, tags=None):
    """A sheet edged in gold: a gold one a little bigger lying just under it."""
    sheet(m, f, offset_convex(poly, trim), lift - thick * 0.35, thick, "gold", nu, nv)
    sheet(m, f, poly, lift, thick, mat, nu, nv, tags)


def gfin(m, outline, M, thick, mat="paint", trim=0.03, bevel=0.012, out=None, tags=None):
    """A flat plate over a convex outline in M's x and y, edged in gold: a gold plate a little bigger just under it
    (toward `out`'s opposite; M's own z if not given)."""
    z = M[:3, 2]
    s = 1.0 if out is None or np.dot(z, out) >= 0 else -1.0
    Mg = M.copy()
    Mg[:3, 3] = M[:3, 3] - z * s * thick * 0.4
    fin(m, offset_convex(outline, trim), Mg, thick * 0.8, "gold", bevel=min(bevel, trim * 0.6))
    fin(m, outline, M, thick, mat, bevel=bevel, tags=tags)


def cross_pieces(h, bar, arm=None, cy=0.0, flare=True):
    """A cross's convex pieces, standing up in 2D round (0, cy): `h` tall, its arms `arm` across, crossing a fifth of
    its height above its middle; each end flared out and pointed."""
    arm = arm or 0.64 * h
    yc = cy + 0.2 * h
    top, bot = cy + h / 2, cy - h / 2
    fl = bar * 0.95 if flare else 0.0
    pieces = [rect(-bar / 2, bar / 2, bot + fl, top - fl), rect(-arm / 2 + fl, arm / 2 - fl, yc - bar / 2, yc + bar / 2)]
    if flare:
        for (ex, ey, dx, dy) in ((0, top, 0, 1), (0, bot, 0, -1), (arm / 2, yc, 1, 0), (-arm / 2, yc, -1, 0)):
            a, c = np.array([dx, dy], dtype=np.float64), np.array([-dy, dx], dtype=np.float64)
            e = np.array([ex, ey], dtype=np.float64)
            inner = e - a * (fl + bar * 0.15)
            outer = e - a * bar * 0.35
            pieces.append([tuple(inner + c * bar * 0.5), tuple(outer + c * bar * 0.95), tuple(e + a * bar * 0.12),
                           tuple(outer - c * bar * 0.95), tuple(inner - c * bar * 0.5)])
    return pieces


def cross_on(m, f, cx, cy, h, bar, lift, thick, mat="gold", flare=True, yhint=(0, 1, 0)):
    """A cross laid on a surface (`f`), each piece flat on the surface where it lies."""
    for poly in cross_pieces(h, bar, cy=0.0, flare=flare):
        P = np.asarray(poly)
        pc = P.mean(0)
        p, n = f(cx + pc[0], cy + pc[1])
        M = mframe(p + n * lift, n, yhint)
        fin(m, [tuple(q - pc) for q in P], M, thick, mat, bevel=0.0)


def feathers(m, root, along, toward, normal, lengths, angles, width, thick, mat="gold", bevel=0.0):
    """A wing: pointed feathers fanned from `root`, each `lengths[k]` long and turned `angles[k]` from `along` toward
    `toward`, lying flat across `normal`."""
    a = unit(along)
    t = np.asarray(toward, dtype=np.float64)
    u = unit(t - a * np.dot(t, a))
    root = np.asarray(root, dtype=np.float64)
    if normal is None:
        normal = np.cross(a, u)
    for k, (L, ang) in enumerate(zip(lengths, angles)):
        d = a * math.cos(ang) + u * math.sin(ang)
        spike(m, root + unit(normal) * (0.004 * k), root + d * L, width * (1 - 0.08 * k), thick, normal, mat, bevel=bevel,
              back=0.55)


def ring_band(m, y0, y1, spec_at, grow, mat, n=28, e=(2.4, 2.4)):
    """A band round a lofted shell between two heights, `grow` proud of it: a rim or a belt."""
    rings = []
    for y in (y0, y1):
        hw, front, back, zc = spec_at(y)
        rings.append(sring((0, y, zc), (1, 0, 0), (0, 0, -1), hw + grow, (front + grow, back + grow), e, e, n))
    loft(m, rings, mat, caps=(False, False))


def spec_at(spec):
    """The (half width, front, back, z of the middle) of a lofted shell's rings at any height between them."""
    spec = sorted(spec, key=lambda r: r[0])
    ys = np.array([r[0] for r in spec])

    def at(y):
        k = int(np.clip(np.searchsorted(ys, y) - 1, 0, len(ys) - 2))
        f = (y - ys[k]) / (ys[k + 1] - ys[k])
        r = [a + (b - a) * f for a, b in zip(spec[k], spec[k + 1])]
        return r[1], r[2], r[3], (r[4] if len(r) > 4 else 0.0)
    return at


def back_surface(spec, e1, e2):
    """Like `bs.surface`, for a shell's back (+Z): the point there at (x, y) and its outward normal."""
    front_at, _ = surface([(r[0], r[1], r[3], r[2], -(r[4] if len(r) > 4 else 0.0)) for r in spec], e2, e1)

    def at(x, y):
        p = front_at(x, y)
        return np.array([p[0], p[1], -p[2]])

    def normal(x, y):
        e = 1e-3
        tx = at(x + e, y) - at(x - e, y)
        ty = at(x, y + e) - at(x, y - e)
        n = unit(np.cross(tx, ty))
        return n if n[2] > 0 else -n
    return at, normal


# MARK: the parts

PELVIS = [(-0.34, 0.42, 0.36, 0.34), (-0.12, 0.56, 0.44, 0.42), (0.08, 0.6, 0.46, 0.44), (0.26, 0.57, 0.45, 0.43)]


def pelvis():
    m = Mesh()
    e1, e2 = (2.4, 2.2), (2.6, 2.4)
    # The hip block and the hip axles out to the thighs' knuckles, dark; the waist bearing on top.
    taper(m, "y", -0.42, 0.26, (-0.3, 0.3, -0.28, 0.28), (-0.44, 0.44, -0.36, 0.36), "frame", bevel=0.03, tags=tg())
    for s in (-1, 1):
        lathe(m, (s * 0.3, 0, 0), (s, 0, 0), [(0, 0.2), (0.12, 0.2), (0.12, 0.26), (0.2, 0.26), (0.2, 0.17)],
              "frame", 16, cap_tags={"boltcircle": (0.1, 8)})
    lathe(m, (0, 0.26, 0), (0, 1, 0), [(0, 0.34), (0.05, 0.42), (0.12, 0.42), (0.12, 0.38), (0.21, 0.38)],
          ["frame", "gold", "frame", "frame"], 20)
    # The shell over the hips, a gold belt round its top.
    loft(m, shell_y(PELVIS, e1=e1, e2=e2, n=28), "paint2", tags={"cuts": [((0, -0.05, 0), (0, 1, 0))]})
    ring_band(m, 0.15, 0.25, spec_at(PELVIS), 0.022, "gold", e=e2)
    # A tasset over each thigh: two gold-edged plates, the upper with a gold cross, a light along the lower.
    for s in (-1, 1):
        for k, (y, dy, w, h) in enumerate(((0.0, 0.0, 0.36, 0.5), (-0.52, 0.04, 0.32, 0.44))):
            M = frame((s * (1.1 + 0.05 * k), y - 0.12, -0.02), (0, 0, -1), (-s * 0.22, 1, 0))
            outline = [(-w, h / 2), (w, h / 2), (w, -h / 2 + 0.06), (0.0, -h / 2 - 0.06), (-w, -h / 2 + 0.06)]
            gfin(m, outline, M, 0.05, "paint", trim=0.032, out=(s, 0, 0))
            out = M[:3, 2] * (1 if M[0, 2] * s > 0 else -1)
            if k == 0:
                f = lambda u, v, M=M, out=out: (M[:3, 3] + M[:3, 0] * u + M[:3, 1] * v + out * 0.036, out)
                cross_on(m, f, 0.0, 0.0, 0.3, 0.055, 0.0, 0.022)
            else:
                c = M[:3, 3] + out * 0.027 + M[:3, 1] * 0.08
                light(m, c - M[:3, 0] * 0.2, c + M[:3, 0] * 0.2, 0.018, out)
        # The bracket that holds them to the hip.
        box(m, *ba.span(s * 0.6, s * 1.1), 0.02, 0.16, -0.12, 0.08, "frame", bevel=0.02, tags=tg())
    # A plate behind, under the cape.
    M = frame((0, -0.14, 0.47), (-1, 0, 0), (0, 1, -0.2))
    gfin(m, [(-0.38, 0.2), (0.38, 0.2), (0.32, -0.26), (0, -0.36), (-0.32, -0.26)], M, 0.05, "paint", out=(0, 0, 1))
    # And in front, under the tabard, a dark guard.
    M = frame((0, -0.18, -0.4), (1, 0, 0), (0, 1, 0.25))
    fin(m, [(-0.3, 0.2), (0.3, 0.2), (0.22, -0.2), (0, -0.3), (-0.22, -0.2)], M, 0.06, "frame", bevel=0.015)
    return m, {"hipL": [-HIP_HALF, 0, 0], "hipR": [HIP_HALF, 0, 0], "waist": [0, WAIST, 0], "tabard": list(TABARD)}


ABDOMEN = [(0.0, 0.46, 0.36, 0.34), (0.2, 0.5, 0.4, 0.37), (0.4, 0.55, 0.43, 0.4), (0.62, 0.62, 0.47, 0.43)]
# The chest: broadest high up under the shoulders, narrowing to the waist; square-ish, a low keel down its front.
CHEST = [(0.52, 0.6, 0.46, 0.42), (0.75, 0.78, 0.54, 0.48), (1.0, 0.92, 0.6, 0.54), (1.3, 1.02, 0.63, 0.57),
         (1.6, 1.08, 0.62, 0.58), (1.82, 1.06, 0.55, 0.54), (1.96, 0.94, 0.44, 0.46), (2.04, 0.6, 0.3, 0.36)]
CHEST_E1, CHEST_E2 = (3.2, 2.0), (3.2, 2.6)
# The helm: a little ridge down its face.
HEAD = [(1.98, 0.21, 0.25, 0.21, -0.04), (2.08, 0.3, 0.37, 0.3, -0.05), (2.24, 0.33, 0.42, 0.34, -0.05),
        (2.42, 0.33, 0.41, 0.35, -0.04), (2.56, 0.29, 0.35, 0.32, -0.03), (2.66, 0.2, 0.24, 0.24, -0.02),
        (2.71, 0.0, 0.0, 0.0, -0.02)]
HEAD_E1, HEAD_E2 = (3.0, 1.8), (2.8, 2.4)
PACK = [(0.85, 0.5, 0.1, 0.12, 0.44), (1.2, 0.68, 0.12, 0.24, 0.48), (1.7, 0.66, 0.12, 0.24, 0.5), (1.98, 0.44, 0.1, 0.1, 0.46)]


# MARK: the cab in the helm (Docs/COCKPIT-ENTRY.md, under GABRIEL)

# The helm is the cab. Its face, from the chin's top to under the brow, is the visor: one rigid piece hinged along its
# bottom edge, which swings out and down like a drawbridge to lie level in front of the chin, its inside a step. The
# shell is lofted round HELM_N points, so the visor is a block of that grid: VISOR_COLS columns either side of the
# front, rows from SILL_Y to BROW_Y; the window in it WINDOW_COLS either side, rows WIN_Y.
HELM_N = 48
FRONT_COL = HELM_N // 4
VISOR_COLS = 6
WINDOW_COLS = 5
SILL_Y = 2.08
BROW_Y = 2.335
WIN_Y = (2.17, 2.325)
HELM_T = 0.022
VISOR_T = 0.03
# The hinge's pin, along X under the visor's bottom edge; how far the visor opens about it.
HINGE = np.array([0.0, 2.074, -0.428])
VISOR_OPEN = math.radians(95)
# The pilot's eyes in the seat: at the window's middle, close behind the glass (7 cm of the parts' size), so that its
# frame is out past the edges of the pilot's view looking ahead (`--seat-views`): nothing of the cab in front of them.
SEAT_EYE = np.array([0.0, 2.245, -0.39])
# How far forward the saddle and the pads are, from where they were with the eyes further back: under the rider leaning
# in to the glass.
RIDE = -0.08
# The rams: each sleeve's eye on a clevis on the side wall, high and back; each rod's eye on a lug inside the visor.
RAM_BASE = np.array([0.255, 2.235, -0.06])
RAM_LUG = (0.19, 2.13)
RAM_SLEEVE, RAM_ROD = 0.27, 0.27


def helm_rows():
    """The heights of the helm's rings: its own, and closer ones over the face, so the visor's edges are rows."""
    ys = {r[0] for r in HEAD} | {SILL_Y, BROW_Y, *WIN_Y}
    ys |= set(np.round(np.linspace(SILL_Y, BROW_Y, 12), 4)) | {2.0, 2.03, 2.055, 2.36, 2.39}
    return sorted(ys)


def helm_grid():
    """The helm's outside as a grid: a ring at each of `helm_rows`, HELM_N + 1 points round (the first again last)."""
    at = spec_at(HEAD)
    G = []
    for y in helm_rows():
        hw, f, b, zc = at(y)
        ring = sring((0, y, zc), (1, 0, 0), (0, 0, -1), max(hw, 1e-5), (max(f, 1e-5), max(b, 1e-5)), HEAD_E1, HEAD_E2, HELM_N)
        G.append(np.concatenate([ring, ring[:1]]))
    return np.array(G)


def row_of(y):
    return helm_rows().index(y)


VISOR_C = (FRONT_COL - VISOR_COLS, FRONT_COL + VISOR_COLS)
WINDOW_C = (FRONT_COL - WINDOW_COLS, FRONT_COL + WINDOW_COLS)
HELM_MIDDLE = np.array([0.0, 2.3, -0.05])


def plate2(m, G, thick, mat, inner_mat, inside, tags=None):
    """`bs.plate`, its inner face of another material (the cab's lining)."""
    first = len(m.charts)
    plate(m, G, thick, mat, inside, tags=tags)
    m.charts[first + 1].mat = inner_mat


def helm_shell(m):
    """The helm round the opening the visor fills: below it, above it, and the sides round the back."""
    G = helm_grid()
    s, b = row_of(SILL_Y), row_of(BROW_Y)
    c0, c1 = VISOR_C
    plate2(m, G[:s + 1], HELM_T, "paint", "frame", HELM_MIDDLE)
    plate2(m, G[b:], HELM_T, "paint", "frame", HELM_MIDDLE,
           tags={"cuts": [((0, 2.5, 0), (0, 1, 0.35)), ((0.14, 0, 0), (1, 0, 0.15)), ((-0.14, 0, 0), (1, 0, -0.15))]})
    cols = list(range(c1, HELM_N + 1)) + list(range(1, c0 + 1))
    plate2(m, G[s:b + 1][:, cols], HELM_T, "paint", "frame", HELM_MIDDLE)


def inner_at(hf, depth):
    """Points on the helm's inside, `depth` in from its outside, facing into the cab."""
    def f(u, v):
        p, n = hf(u, v)
        return p - n * depth, -n
    return f


def inner_sheet(m, f, poly, lift, thick, mat, nu=6, nv=4):
    """`sheet` on a surface facing in (`inner_at`): a plate `lift` off it toward the cab."""
    G = np.array([[f(u, v)[0] + f(u, v)[1] * lift for u, v in row] for row in outline_grid(poly, nu, nv)])
    _, n = f(*np.asarray(poly).mean(0))
    plate(m, G, thick, mat, G.reshape(-1, 3).mean(0) - n * 3.0)


def cab(m, hf):
    """The helm's own fittings: the floor on the collar's top, the visor's fixed hinge knuckles on the chin, its
    latches' keepers under the brow and its rams' clevises on the side walls; and outside, the bevor over the chin below
    the visor. (The seat, the controls and the instruments are their own part, `cockpit`.)"""
    # The floor: a plate of chequered steel just over the collar's cap, inside the helm's lining.
    at = spec_at(HEAD)
    hw, f, b, zc = at(SILL_Y + 0.004)
    ring = sring((0, 0, zc), (1, 0, 0), (0, 0, -1), hw - HELM_T - 0.01, (f - HELM_T - 0.01, b - HELM_T - 0.01), HEAD_E1, HEAD_E2, 32)
    M = frame((0, SILL_Y + 0.006, 0), (1, 0, 0), (0, 0, -1))
    fin(m, [(p[0], -p[2]) for p in ring], M, 0.012, "frame", bevel=0.003)
    # The hinge on the chin: three fixed knuckles (outer pair and middle) on blocks bolted to the chin, the pin through
    # all five; the visor's two between them.
    for x0, x1 in ((-0.21, -0.14), (-0.045, 0.045), (0.14, 0.21)):
        cylinder(m, HINGE + (x0, 0, 0), HINGE + (x1, 0, 0), 0.016, "frame", 12)
        box(m, x0 + 0.008, x1 - 0.008, HINGE[1] - 0.03, HINGE[1] + 0.002, HINGE[2] + 0.006, HINGE[2] + 0.04, "frame", bevel=0.006)
    cylinder(m, HINGE + (-0.225, 0, 0), HINGE + (0.225, 0, 0), 0.007, "chrome", 8)
    # The bevor over the chin, below the hinge: a white plate edged in gold, a dark slot down its middle.
    gsheet(m, hf, [(-0.19, 2.04), (0.19, 2.04), (0.15, 1.995), (-0.15, 1.995)], 0.018, 0.025, "paint", trim=0.014, nu=6, nv=3)
    # The latches' keepers inside the brow, over the window's top corners; the stop the visor shuts against.
    fi = inner_at(hf, HELM_T)
    for x in (-0.15, 0.15):
        p, n = fi(x, BROW_Y + 0.012)
        bm.obox(m, p + n * 0.02, ((1, 0, 0), (0, 1, 0), n), (0.025, 0.012, 0.02), "frame", bevel=0.004)
    # The rams' clevises on the side walls, each with the hose that feeds it from behind.
    for sx in (-1, 1):
        c = RAM_BASE * (sx, 1, 1)
        box(m, c[0] + sx * 0.012, c[0] + sx * 0.05, c[1] - 0.03, c[1] + 0.03, c[2] - 0.03, c[2] + 0.03, "frame", bevel=0.006)
        for dz in (-0.022, 0.022):
            box(m, c[0] - 0.012, c[0] + 0.03 * sx, c[1] - 0.022, c[1] + 0.022, c[2] + dz - 0.006, c[2] + dz + 0.006, "frame", bevel=0.003)
        cylinder(m, c + (0, 0, -0.03), c + (0, 0, 0.03), 0.007, "chrome", 8)
        cylinder(m, c + (sx * 0.02, 0.0, 0.03), (sx * 0.2, 2.2, 0.2), 0.008, "rubber", 8)


# MARK: the cockpit
#
# What the pilot sees and handles (`Docs/COCKPIT-ENTRY.md`, "GABRIEL"). The helm is low, so its pilot rides as on a
# racing motorcycle: knees down on pads, hips on a saddle, chest on a pad, leaning well forward with their eyes at the
# window's middle and their hands on two grips ahead of their knees. Nothing rides on the visor (it is the step in):
# the instruments are fixed to the helm: a panel under the brow over the window, switches on the grips' consoles, and
# a panel overhead. Every display and lamp carries its own light (build_mech.py's "glow" tag), so this part is written by
# build_mech.py's `write`.

FLOOR_Y = SILL_Y + 0.012
CEILING_Y = 2.43
RIDER_GRIPS = {1: np.array([0.12, 2.165, -0.355]), -1: np.array([-0.12, 2.165, -0.355])}


def _facing(at, toward):
    R, U, N = bm._axes_facing(np.asarray(toward, dtype=np.float64) - np.asarray(at, dtype=np.float64))
    return (np.asarray(at, dtype=np.float64), R, U, N)


def _grip(m, sx):
    """A hand grip on its column, the top raked forward: on the right the spear's (a hat switch, the throw button under
    the thumb, the red jab trigger under the forefinger); on the left the shield's (a paddle along its front the
    fingers pull to raise it, and the bubble's button on top under a hinged guard)."""
    g = RIDER_GRIPS[sx]
    base = np.array([g[0], FLOOR_Y, g[2] + 0.02])
    # The column, from a console on the floor, through a rubber boot at its top. On the console's top, outboard of the
    # column: the grip's switches and their lamps (on the left the bubble's arming switch under its guard).
    box(m, base[0] - 0.03, base[0] + 0.03, FLOOR_Y, FLOOR_Y + 0.03, base[2] - 0.035, base[2] + 0.035, "panel", bevel=0.008)
    box(m, base[0] + sx * 0.025, base[0] + sx * 0.075, FLOOR_Y, FLOOR_Y + 0.026, base[2] - 0.02, base[2] + 0.09, "panel", bevel=0.008)
    deck = (np.array([base[0] + sx * 0.05, FLOOR_Y + 0.026, base[2] + 0.035]), np.array([-1.0, 0.0, 0.0]), np.array([0.0, 0.0, 1.0]),
            np.array([0.0, 1.0, 0.0]))
    if sx < 0:
        deck = (deck[0], np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]))
    for k, x in enumerate((-0.012, 0.012)):
        bm._toggle(m, deck, x, 0.02 * sx, 1, guard=(sx < 0 and k == 0))
        bm._lamp(m, deck, x, -0.008 * sx, 0.007, 0.0045, (bm.AMBER if sx < 0 else bm.ALARM) if k == 0 else bm.CYAN, 1.0 if k else 0.2)
    bm._knob(m, deck, 0.0, -0.035 * sx, 0.009)
    bm._label(m, deck, 0.0, 0.045 * sx, "BUBBLE" if sx < 0 else "SPEAR", 0.0075)
    top = np.array([g[0], FLOOR_Y + 0.03, base[2]])
    lathe(m, top, (0, 1, 0), [(0, 0.022), (0.006, 0.021), (0.012, 0.015), (0.016, 0.009), (0.019, 0.006)], "rubber", 14)
    gax = unit(np.array([0.0, 1.0, -0.35]))
    neck = g - gax * 0.022
    cylinder(m, top + (0, 0.01, 0), neck, 0.005, "chrome", 10)
    fwd = np.cross((1, 0, 0), gax)
    obox(m, g, ((1, 0, 0), gax, fwd), (0.0095, 0.022, 0.011), "rubber", bevel=0.007)
    obox(m, g + gax * 0.024, ((1, 0, 0), gax, fwd), (0.0105, 0.004, 0.012), "frame", bevel=0.003)
    if sx > 0:
        hat = g + gax * 0.028 - fwd * 0.003
        lathe(m, hat, gax, [(0, 0.004), (0.004, 0.004), (0.006, 0.0025)], "frame", 8)
        cylinder(m, g + gax * 0.018 + (-0.0105, 0, 0) - fwd * 0.004, g + gax * 0.018 + (-0.014, 0, 0) - fwd * 0.004, 0.0035, "frame", 8)
        obox(m, g + fwd * 0.012 + gax * 0.008, ((1, 0, 0), gax, fwd), (0.0045, 0.007, 0.003), "red", bevel=0.0015)
    else:
        obox(m, g + fwd * 0.016 - gax * 0.002, ((1, 0, 0), gax, fwd), (0.0085, 0.016, 0.0025), "frame", bevel=0.0015)
        cap = g + gax * 0.028
        cylinder(m, cap, cap + gax * 0.004, 0.0055, "red", 10)
        for gx in (-0.008, 0.008):
            obox(m, cap + (gx, 0, 0) + gax * 0.004, ((1, 0, 0), gax, fwd), (0.0012, 0.004, 0.008), "frame", bevel=0.0008,
                 tags={"hazard": True})


def cockpit():
    """The cab's fittings: the saddle, the knee and chest pads and harness, the two grips on their consoles, the brow
    panel and the overhead panel. In the torso's frame; it doesn't move."""
    m = Mesh()
    e = SEAT_EYE
    # The saddle, its knee pads in front and low, the chest pad the rider leans on, on posts from the floor.
    r = RIDE
    box(m, -0.02, 0.02, FLOOR_Y, 2.14, -0.075 + r, -0.035 + r, "frame", bevel=0.006)
    box(m, -0.075, 0.075, 2.14, 2.162, -0.105 + r, 0.0 + r, "rubber", bevel=0.012)
    for sx in (-1, 1):
        box(m, sx * 0.045, sx * 0.105, FLOOR_Y, FLOOR_Y + 0.012, -0.235 + r, -0.17 + r, "rubber", bevel=0.005)
        bm._strut(m, (sx * 0.075, FLOOR_Y + 0.006, -0.16 + r), (sx * 0.075, FLOOR_Y + 0.006, -0.05 + r), 0.02, 0.005, "rubber", side=(1, 0, 0))
    chest = np.array([0.0, 2.168, -0.19 + r])
    pad_up = unit(np.array([0.0, 0.948, 0.32]))
    along = unit(np.array([0.0, 0.32, -0.948]))
    obox(m, chest, ((1, 0, 0), along, pad_up), (0.07, 0.05, 0.012), "rubber", bevel=0.01)
    obox(m, chest - pad_up * 0.016, ((1, 0, 0), along, pad_up), (0.06, 0.042, 0.005), "frame", bevel=0.003)
    box(m, -0.014, 0.014, FLOOR_Y, chest[1] - 0.015, chest[2] - 0.014, chest[2] + 0.014, "frame", bevel=0.004)
    # The harness: two straps lying over the chest pad, and the buckle on the right.
    for sx in (-1, 1):
        bm._strut(m, chest + pad_up * 0.013 + (sx * 0.05, 0, 0) - along * 0.05, chest + pad_up * 0.013 + (sx * 0.035, 0, 0) + along * 0.045,
                  0.011, 0.0015, "rubber", side=(1, 0, 0))
    obox(m, chest + pad_up * 0.016 + (0.04, 0, 0), ((1, 0, 0), along, pad_up), (0.012, 0.016, 0.003), "chrome", bevel=0.0015)
    # The pull-ring at the saddle's nose that blows the visor off and throws the rider out.
    obox(m, (0, 2.135, -0.11 + r), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.03, 0.008, 0.006), "frame", bevel=0.003, tags={"hazard": True})
    _grip(m, 1)
    _grip(m, -1)

    # Under the brow, over the window: a panel in three faces round the helm's curve, each turned to the eye, hung low
    # enough that its lamps along the bottom frame the top of the view. The middle: the attitude display between two
    # stacks of lamps, the row of warning lamps under it; the wings, out past the visor's latch keepers: the master
    # caution (amber) on the left over the shield's display, the master warning (red) on the right over the spear's.
    # (Only up here and down at the grips is there anything to see: from the seat, the hull turns with the pilot's look,
    # so the side walls never come round into view.)
    mid = _facing((0.0, 2.352, -0.386), e)
    bm.obox(m, bm._on(mid, 0, 0, -0.012), mid[1:], (0.118, 0.042, 0.012), "panel", bevel=0.006)
    bm._mfd(m, mid, 0.0, 0.017, 0.062, 0.018, "attitude", bm.CYAN, 31)
    for sx in (-1, 1):
        for j, (ink, lv) in enumerate(((bm.CYAN, 1.0), (bm.PHOSPHOR, 1.0), (bm.AMBER, 0.15))):
            bm._lamp(m, mid, sx * 0.1, 0.03 - j * 0.017, 0.009, 0.0055, ink, lv)
    inks = [bm.PHOSPHOR, bm.CYAN, bm.PHOSPHOR, bm.AMBER, bm.PHOSPHOR, bm.CYAN, bm.PHOSPHOR]
    levels = [1, 1, 0.15, 1, 1, 0.12, 1]
    for k, (ink, lv) in enumerate(zip(inks, levels)):
        bm._lamp(m, mid, -0.066 + 0.022 * k, -0.031, 0.008, 0.005, ink, lv)
    for sx in (-1, 1):
        w = _facing((sx * 0.19, 2.36, -0.325), e)
        bm.obox(m, bm._on(w, 0, 0, -0.012), w[1:], (0.042, 0.042, 0.012), "panel", bevel=0.006)
        bm._label(m, w, 0.0, 0.033, "SHIELD" if sx < 0 else "SPEAR", 0.0085)
        bm._glow_quad(m, w, 0.0, 0.006, 0.032, 0.018, 0.004, {"kind": "status" if sx < 0 else "engine", "ink": bm.CYAN, "seed": 33 + sx})
        bm._lamp(m, w, 0.0, -0.026, 0.026, 0.008, bm.AMBER if sx < 0 else bm.ALARM, 0.25)

    # The lining round the cab's upper walls, from over the rams to the headliner, all round but the face (the wings'
    # bosses are behind it).
    at = spec_at(HEAD)
    rings = []
    for y in (2.28, CEILING_Y + 0.004):
        hw, f, b, zc = at(y)
        ring = sring((0, y, zc), (1, 0, 0), (0, 0, -1), hw - HELM_T - 0.012, (f - HELM_T - 0.012, b - HELM_T - 0.012), HEAD_E1, HEAD_E2,
                     HELM_N)
        rings.append(np.concatenate([ring, ring[:1]]))
    cols = list(range(FRONT_COL + 9, HELM_N + 1)) + list(range(1, FRONT_COL - 9 + 1))
    plate(m, np.array(rings)[:, cols], 0.008, "frame", HELM_MIDDLE)
    # The headliner: a flat ceiling across the helm under its crown (the crest's and the wings' roots are over it).
    hw, f, b, zc = spec_at(HEAD)(CEILING_Y)
    ring = sring((0, 0, zc), (1, 0, 0), (0, 0, -1), hw - HELM_T - 0.004, (f - HELM_T - 0.004, b - HELM_T - 0.004), HEAD_E1, HEAD_E2, 32)
    fin(m, [(p[0], -p[2]) for p in ring], frame((0, CEILING_Y + 0.008, 0), (1, 0, 0), (0, 0, -1)), 0.016, "frame", bevel=0.003)
    # Overhead, on the headliner: rows of circuit breakers, a dome lamp, and the visor's manual release handle (if the
    # rams lose pressure, pulling it unpins the latches and the visor falls open on its own weight).
    over = (np.array([0.0, CEILING_Y - 0.03, -0.2]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, 1.0]), np.array([0.0, -1.0, 0.0]))
    box(m, -0.17, 0.17, CEILING_Y - 0.03, CEILING_Y, -0.32, -0.04, "panel", bevel=0.008)
    for j in range(3):
        for i in range(7):
            at = bm._on(over, -0.12 + i * 0.04, -0.07 + j * 0.035)
            cylinder(m, at, at + over[3] * 0.012, 0.0065, "dark", 8)
            cylinder(m, at + over[3] * 0.012, at + over[3] * 0.016, 0.0085, "rubber", 8)
    lathe(m, bm._on(over, 0.0, 0.08), over[3], [(0, 0.026), (0.006, 0.026), (0.006, 0.021)], "frame", 18, ref=over[2])
    ring = [bm._on(over, 0.021 * math.cos(a), 0.08 + 0.021 * math.sin(a), 0.004) for a in np.linspace(0, 2 * np.pi, 18, endpoint=False)]
    polygon(m, ring, "screen", over[3], tags={"glow": {"kind": "lamp", "c": bm._on(over, 0, 0.08, 0.004), "r": over[1], "u": over[2],
                                                        "w": 0.021, "h": 0.021, "ink": bm.WHITE, "level": 0.5}, "bolts": False})
    bm._label(m, over, 0.0, -0.1, "VISOR RELEASE", 0.009)
    handle = bm._on(over, 0.0, -0.125, 0.03)
    for sx in (-1, 1):
        cylinder(m, handle + (sx * 0.035, 0.03, 0), handle + (sx * 0.035, 0, 0), 0.005, "chrome", 8)
    obox(m, handle, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.05, 0.009, 0.011), "frame", bevel=0.004, tags={"hazard": True})
    return m, {}



def visor_block(G, rows, cols):
    return G[rows[0]:rows[1] + 1, cols[0]:cols[1] + 1]


def visor():
    """The face that opens: built where it sits shut, in the torso's frame, then moved to turn about the hinge. The
    shell's block round the window, white outside and dark inside; the mask over its lower half with the slot down its
    middle and the slits in its cheeks; inside, a tread over the mask (the step, when it lies open), the rubber seal
    round its edges, two latch bolts at its top corners, the lugs the rams push on, and its two hinge knuckles."""
    m = Mesh()
    G = helm_grid()
    # Its outside a hair proud of where the shell's was, so the seam round it shows.
    N = np.cross(np.gradient(G, axis=0), np.gradient(G, axis=1))
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-12)
    N *= np.sign(np.einsum("ijk,ijk->ij", N, G - HELM_MIDDLE))[..., None]
    G = G + N * 0.003
    s, b, w0, w1 = row_of(SILL_Y), row_of(BROW_Y), row_of(WIN_Y[0]), row_of(WIN_Y[1])
    (c0, c1), (d0, d1) = VISOR_C, WINDOW_C
    for rows, cols in (((s, w0), (c0, c1)), ((w1, b), (c0, c1)), ((w0, w1), (c0, d0)), ((w0, w1), (d1, c1))):
        plate2(m, visor_block(G, rows, cols), VISOR_T, "paint", "frame", HELM_MIDDLE)
    hat, hnorm = surface(HEAD, HEAD_E1, HEAD_E2)
    hf = on_surface(hat, hnorm)
    # The mask: two cheek plates with the dark slot between them, three dark slits in each.
    sheet(m, hf, [(-0.035, SILL_Y + 0.008), (0.035, SILL_Y + 0.008), (0.035, WIN_Y[0]), (-0.035, WIN_Y[0])], 0.008, 0.012, "frame",
          nu=3, nv=3)
    for sx in (-1, 1):
        sheet(m, hf, [(sx * 0.035, WIN_Y[0]), (sx * 0.235, WIN_Y[0]), (sx * 0.2, 2.11), (sx * 0.07, SILL_Y + 0.01),
                      (sx * 0.035, SILL_Y + 0.012)], 0.02, 0.03, "paint", nu=4, nv=3)
    for y in (2.155, 2.13, 2.105):
        a, na = hat(-0.17, y), hnorm(-0.17, y)
        c, nc = hat(-0.075, y - 0.012), hnorm(-0.075, y - 0.012)
        light(m, a + na * 0.052, c + nc * 0.052, 0.012, (na + nc) / 2, "frame")
        light(m, (c + nc * 0.052) * (-1, 1, 1), (a + na * 0.052) * (-1, 1, 1), 0.012, (na + nc) / 2 * (-1, 1, 1), "frame")
    # Inside: the tread over the mask, which is the step when the visor lies open.
    fi = inner_at(hf, VISOR_T + 0.003)
    inner_sheet(m, fi, [(-0.17, SILL_Y + 0.012), (0.17, SILL_Y + 0.012), (0.2, WIN_Y[0] - 0.01), (-0.2, WIN_Y[0] - 0.01)],
                0.0, 0.008, "frame")
    def along_face(x0, x1, y, lift, w, mat, pieces=10):
        """A strip across the visor's inside at height `y`, in short pieces so it keeps to the curve."""
        xs = np.linspace(x0, x1, pieces + 1)
        for a, b in zip(xs[:-1], xs[1:]):
            pa, na = fi(a, y)
            pb, nb = fi(b, y)
            light(m, pa + na * lift, pb + nb * lift, w, (na + nb) / 2, mat)

    for k in range(4):
        along_face(-0.15, 0.15, SILL_Y + 0.025 + 0.018 * k, 0.008, 0.006, "rubber", 6)
    # The seal round its edges inside, and the latch bolts in its top corners.
    p, n = fi(0.0, BROW_Y - 0.008)
    for x in (-0.15, 0.15):
        p, n = fi(x, BROW_Y - 0.01)
        bm.obox(m, p + n * 0.016, ((1, 0, 0), (0, 1, 0), n), (0.022, 0.012, 0.014), "frame", bevel=0.004)
        bm.obox(m, p + n * 0.016 + (0, 0.014, 0), ((1, 0, 0), (0, 1, 0), n), (0.01, 0.008, 0.008), "chrome", bevel=0.002)
    along_face(-0.22, 0.22, WIN_Y[1], 0.004, 0.01, "rubber", 12)
    along_face(-0.2, 0.2, WIN_Y[0], 0.004, 0.01, "rubber", 12)
    # The lugs inside each side the rams' rods are pinned to.
    lugs = {}
    for sx, key in ((1, "lugR"), (-1, "lugL")):
        p, n = fi(sx * RAM_LUG[0], RAM_LUG[1])
        lug = p + n * 0.025
        bm.obox(m, lug, ((1, 0, 0), (0, 1, 0), n), (0.012, 0.025, 0.025), "frame", bevel=0.004)
        cylinder(m, lug - (0.016, 0, 0), lug + (0.016, 0, 0), 0.007, "chrome", 8)
        lugs[key] = bm.r3(lug - HINGE)
    # Its two hinge knuckles, between the chin's, each on a strap up the mask's inside.
    for x0, x1 in ((-0.135, -0.05), (0.05, 0.135)):
        cylinder(m, HINGE + (x0, 0, 0), HINGE + (x1, 0, 0), 0.016, "frame", 12)
        p, n = fi((x0 + x1) / 2, SILL_Y + 0.03)
        top = p + n * 0.006
        along = unit(top - HINGE)
        bm.obox(m, (HINGE + top) / 2, ((1, 0, 0), along, unit(np.cross((1, 0, 0), along))),
                ((x1 - x0) / 2 - 0.005, np.linalg.norm(top - HINGE) / 2 + 0.01, 0.008), "frame", bevel=0.003)
    return bm.shift(m, HINGE), lugs


def visor_glass():
    """The window in the visor, by itself (its pilot looks out through it, so for them it isn't drawn), and the two blue
    eyes lit on it."""
    m = Mesh()
    G = helm_grid()
    w0, w1 = row_of(WIN_Y[0]), row_of(WIN_Y[1])
    d0, d1 = WINDOW_C
    plate(m, visor_block(G, (w0, w1), (d0, d1)), 0.012, "glass", HELM_MIDDLE)
    hat, hnorm = surface(HEAD, HEAD_E1, HEAD_E2)
    for s in (-1, 1):
        a, na = hat(s * 0.045, 2.255), hnorm(s * 0.045, 2.255)
        b, nb = hat(s * 0.18, 2.285), hnorm(s * 0.18, 2.285)
        light(m, a + na * 0.006, b + nb * 0.006, 0.036, (na + nb) / 2, "visor")
    return bm.shift(m, HINGE), {}


def ram_body():
    """A visor ram's sleeve, from its eye on the clevis (the origin) along -Z, with its gland at the end."""
    m = Mesh()
    cylinder(m, (-0.02, 0, 0), (0.02, 0, 0), 0.016, "frame", 12)
    L = RAM_SLEEVE
    lathe(m, (0, 0, -0.012), (0, 0, -1), [(0, 0.012), (0.012, 0.02), (L - 0.03, 0.02), (L - 0.03, 0.024), (L, 0.024), (L, 0.012)],
          "frame", 14)
    cylinder(m, (0, 0.022, -0.04), (0, 0.022, -L + 0.05), 0.005, "rubber", 6)
    return m, {"end": [0, 0, -L]}


def ram_rod():
    """A visor ram's rod, from its eye on the visor's lug (the origin) along -Z, into the sleeve."""
    m = Mesh()
    cylinder(m, (-0.016, 0, 0), (0.016, 0, 0), 0.014, "frame", 12)
    lathe(m, (0, 0, -0.01), (0, 0, -1), [(0, 0.01), (RAM_ROD, 0.01)], "chrome", 12)
    return m, {"end": [0, 0, -RAM_ROD]}


def torso():
    m = Mesh()
    # The waist: a dark core under three white lames, each overlapping the one below; a light down each side.
    lathe(m, (0, -0.02, 0), (0, 1, 0), [(0, 0.36), (0.7, 0.36)], "frame", 20)
    at_abd = spec_at(ABDOMEN)
    for y0, y1 in ((0.03, 0.24), (0.2, 0.42), (0.38, 0.62)):
        rings = []
        for y, g in ((y0, -0.012), (y1, 0.014)):
            hw, f, b, zc = at_abd(y)
            rings.append(sring((0, y, zc), (1, 0, 0), (0, 0, -1), hw + g, (f + g, b + g), (2.8, 2.2), (2.8, 2.6), 24))
        loft(m, rings, "paint2")
    for s in (-1, 1):
        hw, f, _, _ = at_abd(0.3)
        light(m, (s * hw * 0.8, 0.06, -f * 0.76), (s * hw * 0.83, 0.56, -f * 0.78), 0.02, (s * 0.6, 0, -0.8))
    # The chest; a gold-edged plate over each side, a gold winged cross between them, lights under them.
    at, normal = surface(CHEST, CHEST_E1, CHEST_E2)
    f = on_surface(at, normal)
    loft(m, shell_y(CHEST, e1=CHEST_E1, e2=CHEST_E2, n=32), "paint2", tags={"cuts": [((0, 0.9, 0), (0, 1, 0.3))]})
    for s in (-1, 1):
        pec = [(s * 0.1, 1.08), (s * 0.12, 1.78), (s * 0.86, 1.74), (s * 0.96, 1.34), (s * 0.64, 0.98)]
        gsheet(m, f, pec, 0.03, 0.05, "paint", trim=0.04, nu=6, nv=5, tags={"cuts": [((0, 1.44, 0), (0, 1, 0.1))]})
        # A plate down the flank below it.
        flank = [(s * 0.6, 0.76), (s * 0.84, 0.88), (s * 0.94, 1.16), (s * 0.9, 0.84), (s * 0.68, 0.6)]
        sheet(m, f, flank, 0.02, 0.035, "paint", nu=4, nv=4)
        a, na = at(s * 0.2, 1.0), normal(s * 0.2, 1.0)
        b, nb = at(s * 0.6, 0.92), normal(s * 0.6, 0.92)
        light(m, a + na * 0.03, b + nb * 0.03, 0.024, (na + nb) / 2)
        # A light up the side of the chest, under the arm.
        a, na = at(s * 0.98, 1.2), normal(s * 0.98, 1.2)
        b, nb = at(s * 1.02, 1.62), normal(s * 1.02, 1.62)
        light(m, a + na * 0.012, b + nb * 0.012, 0.022, (na + nb) / 2)
    # The sternum: a gold winged cross.
    p, n = f(0.0, 1.34)
    cross_on(m, f, 0.0, 1.32, 0.6, 0.09, 0.06, 0.035)
    M = mframe(p + n * 0.06, n)
    for s in (-1, 1):
        feathers(m, p + n * 0.065 + M[:3, 0] * s * 0.07 + M[:3, 1] * 0.1, M[:3, 0] * s, M[:3, 1], n,
                 [0.38, 0.33, 0.27, 0.2], [0.6, 0.3, 0.0, -0.3], 0.075, 0.022)
    # The collar, edged in gold, round a dark neck.
    collar = [(1.88, 0.64, 0.42, 0.46), (1.99, 0.52, 0.35, 0.4), (2.08, 0.42, 0.29, 0.32)]
    loft(m, shell_y(collar, e1=(2.6, 2.0), e2=(2.6, 2.4), n=24), "paint", caps=(False, True))
    ring_band(m, 2.05, 2.1, spec_at(collar), 0.015, "gold", n=24, e=(2.6, 2.2))
    lathe(m, (0, 1.95, -0.02), (0, 1, 0), [(0, 0.2), (SILL_Y - 1.96 - 0.02, 0.19)], "frame", 16)
    # The helm: a white shell round the cab, open in front for the visor (`visor`), a gold brow and crest, great gold
    # wings; inside, the cab (`cab`).
    hat, hnorm = surface(HEAD, HEAD_E1, HEAD_E2)
    hf = on_surface(hat, hnorm)
    helm_shell(m)
    cab(m, hf)
    # (Its facets fine enough round the brow that none cuts in through the shell into the cab.)
    sheet(m, hf, [(-0.3, 2.34), (0.3, 2.34), (0.27, 2.41), (0.0, 2.45), (-0.27, 2.41)], 0.02, 0.035, "gold", nu=18, nv=3)
    # The crest over the top, brow to nape, in gold.
    M = frame((0, 0, 0), (0, 0, -1), (0, 1, 0))
    # (Its foot is over the cab's headliner, `CEILING_Y`, not down through the cab.)
    fin(m, [(0.45, 2.43), (0.37, 2.66), (0.14, 2.84), (-0.12, 2.87), (-0.32, 2.72), (-0.3, 2.5), (0.2, 2.445)], M, 0.06, "gold",
        bevel=0.014)
    # The wings, up and back from the temples (their roots at the helm's outside, not through into the cab).
    for s in (-1, 1):
        root = np.array([s * 0.355, 2.4, -0.04])
        feathers(m, root, (s * 0.42, 0.9, 0.3), (s * 0.1, -0.15, 1.0), None,
                 [0.98, 0.9, 0.78, 0.64, 0.5], [0.0, 0.26, 0.52, 0.8, 1.08], 0.17, 0.032, bevel=0.008)
        # A gold boss where they meet the helm.
        lathe(m, (s * 0.315, 2.4, -0.06), (s, 0, 0), [(0, 0.09), (0.05, 0.08), (0.075, 0.0)], "gold", 12, caps=False)
    # A blue T at the back of the helm.
    bat, bnorm = back_surface(HEAD, HEAD_E1, HEAD_E2)
    for a, b in (((-0.12, 2.44), (0.12, 2.44)), ((0.0, 2.44), (0.0, 2.24))):
        pa, pb = bat(*a), bat(*b)
        na = bnorm(*a)
        light(m, pa + na * 0.012, pb + bnorm(*b) * 0.012, 0.026, na)
    # The shoulder sockets.
    for s in (-1, 1):
        lathe(m, (s * 0.9, SHOULDER[1], SHOULDER[2]), (s, 0, 0), [(0, 0.24), (0.3, 0.24), (0.3, 0.27), (0.38, 0.27),
                                                                 (0.38, 0.2)],
              ["frame", "frame", "gold", "frame"], 16, cap_tags={"boltcircle": (0.13, 8)})
    # The back: a gold-edged plate between the shoulders, which the cape hangs over.
    loft(m, [sring((0, y, zc), (1, 0, 0), (0, 0, 1), w, (b, f), (2.6, 2.2), (2.6, 2.2), 20) for y, w, f, b, zc in PACK], "paint",
         tags={"cuts": [((0, 1.45, 0), (0, 1, 0))]})
    ring_band(m, 1.55, 1.6, spec_at(PACK), 0.012, "gold", n=20, e=(2.6, 2.2))
    points = {"shoulderL": [-SHOULDER[0], SHOULDER[1], SHOULDER[2]], "shoulderR": list(SHOULDER), "eye": bm.r3(SEAT_EYE),
              "cape": list(CAPE), "hinge": bm.r3(HINGE), "ramR": bm.r3(RAM_BASE), "ramL": bm.r3(RAM_BASE * (-1, 1, 1))}
    return m, points


def pauldron(m, s):
    """The great pauldron over the shoulder: a white dome edged in gold, a gold cross on its face, and a smaller plate
    under it; s = +1 for the right arm, -1 the left."""
    c = np.array([s * 0.1, 0.02, 0.0])
    axes = ((s * 0.4, 1, 0), (s, -0.4, 0), (0, 0, -1))
    radii = (0.5, 0.56, 0.56)
    th = np.linspace(0, 1.78, 6)
    ph = np.linspace(-1.95, 1.95, 10)
    T, P = np.meshgrid(th, ph, indexing="ij")
    plate(m, ellipsoid(c, axes, radii, T, P), 0.045, "paint", c, tags={"cuts": [(c, (s * 0.4, 1, 0.0))]})
    T2, P2 = np.meshgrid(np.linspace(1.4, 1.86, 3), np.linspace(-2.03, 2.03, 11), indexing="ij")
    plate(m, ellipsoid(c, axes, tuple(r - 0.025 for r in radii), T2, P2), 0.035, "gold", c)
    # A gold cross on its outside.
    p0 = ellipsoid(c, axes, radii, np.array(1.02), np.array(0.0))
    n0 = unit(p0 - c)
    f = bulge(p0, n0, (0, 1, 0), 0.55, 0.55)
    cross_on(m, f, 0.0, 0.02, 0.46, 0.075, 0.012, 0.03)
    # The plate under it.
    c2 = np.array([s * 0.2, -0.36, 0.0])
    T3, P3 = np.meshgrid(np.linspace(0.85, 1.75, 5), np.linspace(-1.75, 1.75, 9), indexing="ij")
    plate(m, ellipsoid(c2, ((0, 1, 0), (s, -0.15, 0), (0, 0, -1)), (0.42, 0.44, 0.44), T3, P3), 0.035, "paint", c2)
    T4, P4 = np.meshgrid(np.linspace(1.6, 1.8, 2), np.linspace(-1.8, 1.8, 9), indexing="ij")
    plate(m, ellipsoid(c2, ((0, 1, 0), (s, -0.15, 0), (0, 0, -1)), (0.425, 0.445, 0.445), T4, P4), 0.03, "gold", c2)


def upper_arm(s):
    m = Mesh()
    lathe(m, (-s * 0.22, 0, 0), (s, 0, 0), [(0, 0.2), (0.42, 0.2)], "frame", 16)
    beam(m, (0, -0.12, 0), (0, -UPPER + 0.1, 0), 0.2, 0.2, "frame", up=(0, 0, -1))
    shell = [(-0.5, 0.21, 0.23, 0.23), (-0.72, 0.25, 0.26, 0.26), (-1.0, 0.24, 0.25, 0.25), (-1.17, 0.19, 0.2, 0.2)]
    loft(m, shell_y(shell, e1=(2.3, 2.3), e2=(2.3, 2.3), n=20), "paint", tags={"cuts": [((0, -0.86, 0), (0, 1, 0))]})
    ring_band(m, -0.53, -0.5, spec_at(shell), 0.015, "gold", n=20, e=(2.3, 2.3))
    pauldron(m, s)
    light(m, (s * 0.255, -0.62, -0.05), (s * 0.245, -1.05, -0.05), 0.024, (s, 0, 0))
    lathe(m, (-0.17, -UPPER, 0), (1, 0, 0), [(0, 0.16), (0.34, 0.16)], "frame", 14, cap_tags={"boltcircle": (0.1, 6)})
    return m, {"elbow": [0, -UPPER, 0]}


def fist(m, s, part="all"):
    """A closed fist round a haft along Z through (0, -GRIP, 0): a dark palm and fingers wrapped from the outside
    (+X for the right hand) under the haft to the palm, a white guard edged in gold over the back of the hand, a
    thumb over the top. The right one opens, to put its pilot in (`MechBoardingCleric.swift`): its palm stays on the
    forearm's wrist and bends at it (`part` "palm": the palm and the wrist's drum), its fingers turn at their knuckles ("fingers": the first links of all four, with the guard
    over their backs) and their middle joints ("tips": the rest of them), its thumb at its root ("thumb")."""
    y = -GRIP
    if part in ("all", "palm"):
        box(m, *ba.span(-s * 0.15, s * 0.06), y - 0.08, y + 0.2, -0.17, 0.17, "frame", bevel=0.03, tags=tg())
    if part == "palm":
        # The wrist it bends at, across: a drum on a pin through the gauntlet's end.
        cylinder(m, (-0.17, WRIST[1], 0), (0.08, WRIST[1], 0), 0.105, "frame", 16)
        cylinder(m, (-0.19, WRIST[1], 0), (0.1, WRIST[1], 0), 0.04, "chrome", 10)
    for k in range(4):
        z = -0.15 + 0.1 * k
        a = np.array([s * 0.12, y + 0.08, z])
        b = np.array([s * 0.15, y - 0.1, z])
        c = np.array([-s * 0.02, y - 0.16, z])
        d = np.array([-s * 0.14, y - 0.08, z])
        links = {"all": ((a, b), (b, c), (c, d)), "fingers": ((a, b),), "tips": ((b, c), (c, d))}.get(part, ())
        for p, q in links:
            beam(m, p, q, 0.085, 0.09, "frame", up=(s, 0, 0), bevel=0.0)
    if part in ("fingers", "tips"):
        # The joints they turn on: a pin through all four.
        at = KNUCKLE if part == "fingers" else TIP_JOINT
        cylinder(m, (at[0], at[1], -0.2), (at[0], at[1], 0.2), 0.035, "frame", 12)
    if part in ("all", "fingers"):
        M = frame((s * 0.17, y + 0.06, 0), (0, 0, -1), (0, 1, 0))
        gfin(m, [(-0.18, 0.13), (0.18, 0.13), (0.19, -0.04), (0, -0.12), (-0.19, -0.04)], M, 0.04, "paint", trim=0.022,
             out=(s, 0, 0))
    if part in ("all", "thumb"):
        beam(m, (-s * 0.12, y + 0.1, -0.16), (-s * 0.04, y + 0.06, -0.23), 0.08, 0.08, "frame", bevel=0.016)


# The right fist's joints (`fist`), in the forearm's frame: the wrist, the knuckles, the fingers' middle joints, the
# thumb's root.
WRIST = np.array([0.0, -GRIP + 0.22, 0.0])
KNUCKLE = np.array([0.12, -GRIP + 0.08, 0.0])
TIP_JOINT = np.array([0.15, -GRIP - 0.1, 0.0])
THUMB_ROOT = np.array([-0.12, -GRIP + 0.1, -0.16])


def hand_part(part, at):
    """One of the right fist's moving parts, built where it sits closed and moved to turn about its joint."""
    m = Mesh()
    fist(m, 1, part)
    return bm.shift(m, at), {}


def forearm(s):
    m = Mesh()
    lathe(m, (-0.17, 0, 0), (1, 0, 0), [(0, 0.15), (0.34, 0.15)], "frame", 14)
    # The cop over the elbow, behind: a white dome edged in gold.
    c = np.array([0.0, -0.02, 0.06])
    axes = ((0, 0.15, 1), (0, 1, 0), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0, 1.2, 5), np.linspace(-np.pi, np.pi, 13), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.2, 0.24, 0.24), T, P), 0.03, "paint", c)
    T2, P2 = np.meshgrid(np.linspace(1.0, 1.3, 2), np.linspace(-np.pi, np.pi, 13), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.19, 0.235, 0.235), T2, P2), 0.025, "gold", c)
    # The gauntlet.
    beam(m, (0, -0.08, 0), (0, -GRIP + 0.2, 0), 0.18, 0.18, "frame", up=(0, 0, -1))
    shell = [(-0.14, 0.2, 0.2, 0.2), (-0.38, 0.25, 0.24, 0.25), (-0.72, 0.24, 0.23, 0.24), (-0.98, 0.19, 0.19, 0.19)]
    loft(m, shell_y(shell, e1=(2.3, 2.3), e2=(2.3, 2.3), n=20), "paint",
         tags={"cuts": [((0, -0.55, 0), (0, 1, 0.1)), ((s * 0.1, 0, 0), (1, 0, 0))]})
    ring_band(m, -1.03, -0.97, spec_at(shell + [(-1.06, 0.19, 0.19, 0.19)]), 0.03, "gold", n=20, e=(2.3, 2.3))
    for z in (-0.1, 0.1):
        light(m, (s * 0.245, -0.3, z), (s * 0.235, -0.84, z * 0.9), 0.02, (s, 0, 0))
    light(m, (s * 0.1, -0.36, -0.235), (s * 0.08, -0.8, -0.215), 0.02, (0, 0, -1))
    # The right fist is parts of its own, to bend at the wrist and open (`hand_part`).
    if s < 0:
        fist(m, s, "all")
    points = {"grip": [0, -GRIP, 0]}
    if s > 0:
        points.update(wrist=bm.r3(WRIST), knuckle=bm.r3(KNUCKLE), tipJoint=bm.r3(TIP_JOINT), thumb=bm.r3(THUMB_ROOT))
    return m, points


THIGH_SHELL = [(-0.1, 0.3, 0.3, 0.28), (-0.35, 0.37, 0.38, 0.33), (-0.75, 0.38, 0.4, 0.33), (-1.15, 0.33, 0.35, 0.28),
               (-1.42, 0.26, 0.28, 0.22), (-1.52, 0.2, 0.21, 0.17)]
THIGH_E1, THIGH_E2 = (2.2, 2.2), (2.4, 2.4)


def thigh():
    m = Mesh()
    lathe(m, (-0.25, 0, 0), (1, 0, 0), [(0, 0.22), (0.02, 0.24), (0.48, 0.24), (0.5, 0.22)], "frame", 16,
          cap_tags={"boltcircle": (0.14, 8)})
    beam(m, (0, -0.08, 0), (0, -THIGH + 0.1, 0), 0.24, 0.24, "frame", up=(0, 0, -1))
    loft(m, shell_y(THIGH_SHELL, e1=THIGH_E1, e2=THIGH_E2, n=24), "paint",
         tags={"cuts": [((0, -0.3, 0), (0, 1, -0.2)), ((0, -1.3, 0), (0, 1, 0.2))]})
    at, normal = surface(THIGH_SHELL, THIGH_E1, THIGH_E2)
    f = on_surface(at, normal)
    gsheet(m, f, [(-0.27, -0.36), (0.27, -0.36), (0.25, -1.16), (0.0, -1.3), (-0.25, -1.16)], 0.025, 0.04, "paint", trim=0.03,
           nu=5, nv=6)
    cross_on(m, f, 0.0, -0.74, 0.44, 0.075, 0.07, 0.03)
    bat, bnorm = back_surface(THIGH_SHELL, THIGH_E1, THIGH_E2)
    sheet(m, on_surface(bat, bnorm), [(-0.24, -0.3), (0.24, -0.3), (0.2, -1.2), (-0.2, -1.2)], 0.02, 0.035, "paint2", nu=4, nv=4)
    for sd in (-1, 1):
        a = np.array([sd * 0.385, -0.5, -0.02])
        light(m, a, a + np.array([-sd * 0.02, -0.5, 0.0]), 0.022, (sd, 0, 0))
    lathe(m, (-0.21, -THIGH, 0), (1, 0, 0), [(0, 0.18), (0.02, 0.2), (0.4, 0.2), (0.42, 0.18)], "frame", 16,
          cap_tags={"boltcircle": (0.11, 6)})
    return m, {"knee": [0, -THIGH, 0]}


SHIN_SHELL = [(-0.22, 0.27, 0.3, 0.3), (-0.45, 0.31, 0.34, 0.36), (-0.85, 0.3, 0.33, 0.33), (-1.25, 0.26, 0.29, 0.26),
              (-1.5, 0.24, 0.27, 0.22), (-1.6, 0.22, 0.24, 0.2)]
SHIN_E1, SHIN_E2 = (1.8, 2.2), (2.4, 2.4)


def shin():
    m = Mesh()
    lathe(m, (-0.19, 0, 0), (1, 0, 0), [(0, 0.17), (0.38, 0.17)], "frame", 14)
    beam(m, (0, -0.1, 0), (0, -SHIN + 0.08, 0), 0.2, 0.2, "frame", up=(0, 0, -1))
    loft(m, shell_y(SHIN_SHELL, e1=SHIN_E1, e2=SHIN_E2, n=24), "paint",
         tags={"cuts": [((0, -0.62, 0), (0, 1, -0.2)), ((0, -1.12, 0), (0, 1, 0.25))]})
    at, normal = surface(SHIN_SHELL, SHIN_E1, SHIN_E2)
    f = on_surface(at, normal)
    # The knee cop: a dome over the front of the knee, edged in gold, a gold cross on it.
    c = np.array([0.0, 0.02, -0.1])
    axes = ((0, 0.1, -1), (0, 1, 0), (1, 0, 0))
    T, P = np.meshgrid(np.linspace(0, 1.4, 6), np.linspace(-np.pi, np.pi, 15), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.3, 0.38, 0.36), T, P), 0.045, "paint", c)
    T2, P2 = np.meshgrid(np.linspace(1.2, 1.5, 2), np.linspace(-np.pi, np.pi, 15), indexing="ij")
    plate(m, ellipsoid(c, axes, (0.29, 0.375, 0.355), T2, P2), 0.035, "gold", c)
    p0 = ellipsoid(c, axes, (0.3, 0.38, 0.36), np.array(0.0), np.array(0.0))
    cross_on(m, bulge(p0, unit(np.array(axes[0])), (0, 1, 0), 0.36, 0.38), 0.0, 0.0, 0.36, 0.065, 0.006, 0.028)
    # A raised plate down the greave with a light in it.
    sheet(m, f, [(-0.13, -0.5), (0.13, -0.5), (0.13, -1.28), (0.0, -1.4), (-0.13, -1.28)], 0.02, 0.035, "paint", nu=3, nv=5)
    a, na = at(0.0, -0.66), normal(0.0, -0.66)
    b, nb = at(0.0, -1.18), normal(0.0, -1.18)
    light(m, a + na * 0.04, b + nb * 0.04, 0.024, (na + nb) / 2)
    # Guards flaring out over the ankle, gold at their edges.
    for s in (-1, 1):
        M = frame((s * 0.25, -1.48, 0.0), (0, 0, -1), (-s * 0.35, 1, 0))
        gfin(m, [(-0.2, 0.12), (0.22, 0.1), (0.26, -0.14), (-0.16, -0.16)], M, 0.035, "paint", trim=0.025, out=(s, 0, 0))
    lathe(m, (-0.17, -SHIN, 0), (1, 0, 0), [(0, 0.15), (0.34, 0.15)], "frame", 14, cap_tags={"boltcircle": (0.09, 6)})
    return m, {"ankle": [0, -SHIN, 0]}


def foot():
    m = Mesh()
    for s in (-1, 1):
        box(m, *ba.span(s * 0.13, s * 0.2), -0.2, 0.0, -0.12, 0.12, "frame", bevel=0.02, tags=tg())
    cylinder(m, (-0.21, 0, 0), (0.21, 0, 0), 0.075, "chrome", 14)
    # The sabaton: broad, in lames from the instep to the toe, its toe gold.
    spec = [(0.34, 0.2, -0.18, 0.1, 0.15), (0.22, 0.3, -0.16, 0.16, 0.17), (0.0, 0.36, -0.14, 0.2, 0.19),
            (-0.3, 0.38, -0.18, 0.16, 0.15), (-0.58, 0.36, -0.22, 0.11, 0.11), (-0.8, 0.31, -0.24, 0.075, 0.09),
            (-0.93, 0.2, -0.26, 0.045, 0.07)]
    loft(m, [sring((0, yc, z), (1, 0, 0), (0, 1, 0), w, (top, bot), (3.0, 2.2), (3.2, 3.2), 18) for z, w, yc, top, bot in spec[:-1]],
         "paint", tags={"cuts": [((0, 0, -0.3), (0, 0.4, 1)), ((0, 0, -0.5), (0, 0.4, 1)), ((0, 0, 0.12), (0, -0.3, 1))]})
    loft(m, [sring((0, yc, z), (1, 0, 0), (0, 1, 0), w + 0.01, (top + 0.01, bot + 0.005), (3.0, 2.2), (3.2, 3.2), 18)
             for z, w, yc, top, bot in spec[-2:]], "gold", caps=(False, True))
    # A gold band over the instep, and the sole.
    loft(m, [sring((0, yc, z), (1, 0, 0), (0, 1, 0), w + 0.012, (top + 0.012, bot + 0.004), (3.0, 2.2), (3.2, 3.2), 18)
             for z, w, yc, top, bot in ((0.06, 0.355, -0.143, 0.197, 0.187), (-0.02, 0.362, -0.141, 0.198, 0.189))],
         "gold", caps=(False, False))
    M = frame((0, -ANKLE + 0.02, 0), (1, 0, 0), (0, 0, -1))
    fin(m, [(-0.2, -0.36), (0.2, -0.36), (0.36, -0.1), (0.38, 0.3), (0.34, 0.62), (0.22, 0.86), (0.0, 0.93), (-0.22, 0.86),
            (-0.34, 0.62), (-0.38, 0.3), (-0.36, -0.1)], M, 0.05, "rubber", bevel=0.012)
    return m, {"sole": [0, -ANKLE, 0]}


HAFT_R = 0.065


def spear():
    m = Mesh()
    R = HAFT_R
    # The haft: dark blue below the hand, dark red above it, gold bands between and along it.
    cylinder(m, (0, 0, 2.55), (0, 0, 0.5), R, "wrapblue", 12, tags={"wrap": 0.09})
    cylinder(m, (0, 0, 0.5), (0, 0, -2.6), R, "wrapred", 12, tags={"wrap": 0.09})
    for z0, z1 in ((0.58, 0.44), (1.55, 1.48), (-1.0, -1.07), (-1.9, -1.97)):
        lathe(m, (0, 0, z0), (0, 0, -1), [(0, R + 0.004), (0.01, R + 0.014), (z0 - z1 - 0.01, R + 0.014),
                                          (z0 - z1, R + 0.004)], "gold", 10)
    # The butt: a gold ferrule and spike.
    lathe(m, (0, 0, SPEAR_BUTT), (0, 0, -1), [(0, 0.0), (0.3, 0.05), (0.32, 0.08), (0.52, 0.075), (0.54, R + 0.004)],
          "gold", 14, caps=False)
    # The socket up to the head.
    lathe(m, (0, 0, -2.58), (0, 0, -1), [(0, R + 0.004), (0.04, R + 0.02), (0.22, 0.085), (0.26, 0.11), (0.33, 0.11),
                                         (0.36, 0.09), (0.4, 0.09)], "gold", 16)
    # The crossguard: a gold boss, a blue gem each side, gold wings flaring toward the blade, two barbs below.
    zc = -3.03
    box(m, -0.14, 0.14, -0.1, 0.1, zc - 0.11, zc + 0.11, "gold", bevel=0.03, tags=tg())
    for sy in (-1, 1):
        lathe(m, (0, sy * 0.095, zc), (0, sy, 0), [(0, 0.085), (0.02, 0.085)], "gold", 16, caps=False)
        lathe(m, (0, sy * 0.115, zc), (0, sy, 0), [(0, 0.06), (0.03, 0.045), (0.045, 0.0)], "gem", 12, caps=False,
              tags={"glow_core": True})
    # The wings: a bone out and up from the boss each side, long feathers along it fanning from up the blade to out,
    # longest at the tip, and short ones over the bone.
    for s in (-1, 1):
        A = np.array([s * 0.1, 0.0, zc - 0.03])
        B = np.array([s * 0.44, 0.0, zc - 0.26])
        beam(m, A, B, 0.075, 0.07, "gold", up=(0, 1, 0), bevel=0.012)
        for k, t in enumerate(np.linspace(0.0, 1.0, 5)):
            root = A + (B - A) * t
            d = unit((s * (0.12 + 0.9 * t), 0.0, -1.0))
            L = 0.26 + 0.3 * t
            spike(m, root + np.array([0, 0.004 * k, 0]), root + d * L, 0.1, 0.032, (0, 1, 0), "gold", bevel=0.0,
                  back=0.4 if s > 0 else 0.6)
        for t in (0.15, 0.5, 0.85):
            root = A + (B - A) * (t - 0.12)
            d = unit((s * (0.5 + 0.6 * t), 0.0, -0.7))
            spike(m, root + np.array([0, 0.03, 0]), root + d * 0.2, 0.08, 0.02, (0, 1, 0), "gold", bevel=0.0, back=0.5)
            spike(m, root - np.array([0, 0.03, 0]), root + d * 0.2, 0.08, 0.02, (0, 1, 0), "gold", bevel=0.0, back=0.5)
    # The blade: a long leaf, diamond in section, a gold rib down its middle.
    blade = [(-3.12, 0.08, 0.046), (-3.3, 0.16, 0.052), (-3.6, 0.195, 0.052), (-3.95, 0.175, 0.046), (-4.2, 0.115, 0.036),
             (-4.37, 0.045, 0.018), (SPEAR_TIP, 0.0, 0.0)]
    loft(m, [sring((0, 0, z), (1, 0, 0), (0, 1, 0), w, t, 1.0, 1.0, 4) for z, w, t in blade], "blade", facet=True)
    rib = [(-3.14, 0.042, 0.07), (-3.6, 0.044, 0.074), (-4.02, 0.034, 0.064), (-4.32, 0.0, 0.034)]
    loft(m, [sring((0, 0, z), (1, 0, 0), (0, 1, 0), w, t, 1.0, 1.0, 4) for z, w, t in rib], "gold", facet=True)
    return m, {"tip": [0, 0, SPEAR_TIP], "butt": [0, 0, SPEAR_BUTT], "gem": [0, 0, zc]}


# MARK: the shield

def shield_field():
    """The shield's face as convex pieces: the body down to its point, the steps at the top, the battlements."""
    x, top = SHIELD_X, SHIELD_TOP
    body = [(-x, 2.38), (-x, 2.0), (-1.65, -1.6), (0.0, SHIELD_POINT), (1.65, -1.6), (x, 2.0), (x, 2.38)]
    return [body, rect(-1.35, 1.35, 2.38, 2.48), rect(0.95, 1.35, 2.48, top), rect(-1.35, -0.95, 2.48, top),
            rect(-0.42, 0.42, 2.48, top)]


def shield_outline():
    """The shield's outline, anticlockwise from its point."""
    x, top = SHIELD_X, SHIELD_TOP
    right = [(1.65, -1.6), (x, 2.0), (x, 2.38), (1.35, 2.38), (1.35, top), (0.95, top), (0.95, 2.48), (0.42, 2.48), (0.42, top)]
    left = [(-px, py) for px, py in reversed(right)]
    return [(0.0, SHIELD_POINT)] + right + left


def rim_strips(outline, w):
    """Strips `w` wide inside each side of an outline (anticlockwise), run on past the corners that turn inward."""
    P = [np.asarray(p, dtype=np.float64) for p in outline]
    n = len(P)
    strips = []
    for i in range(n):
        a, b = P[i], P[(i + 1) % n]
        e = unit(b - a)
        inward = np.array([-e[1], e[0]])
        prev, nxt = P[i - 1], P[(i + 2) % n]
        ea, eb = unit(a - prev), unit(nxt - b)
        # A corner that turns inward (a step's inside corner) needs the strip run on past it by its width.
        ra = (ea[0] * e[1] - ea[1] * e[0]) < -1e-6
        rb = (e[0] * eb[1] - e[1] * eb[0]) < -1e-6
        a2 = a - e * (w if ra else 0.0)
        b2 = b + e * (w if rb else 0.0)
        strips.append([tuple(a2), tuple(b2), tuple(b2 + inward * w), tuple(a2 + inward * w)])
    return strips


def shield_elements():
    """Everything on the shield as (convex outline, z of its back, z of its front, material, bevel), in the shield's
    frame, before it is cut into pieces."""
    E = []
    zf = FACE_Z
    for poly in shield_field():
        E.append((poly, BACK_Z, zf, "paint", 0.0))
    # The gold frame, standing proud of the face.
    for poly in rim_strips(shield_outline(), 0.15):
        E.append((poly, zf, RIM_Z, "gold", 0.02))
    # The crest on top, a star in it.
    E.append(([(-0.4, 2.5), (0.4, 2.5), (0.34, 2.68), (0.0, SHIELD_PEAK), (-0.34, 2.68)], zf + 0.06, RIM_Z - 0.03, "gold", 0.025))
    cy = 2.63
    for a, b, w in (((0, cy - 0.11), (0, cy + 0.11), 0.03), ((-0.11, cy), (0.11, cy), 0.03), ((-0.06, cy - 0.06), (0.06, cy + 0.06), 0.02),
                    ((-0.06, cy + 0.06), (0.06, cy - 0.06), 0.02)):
        E.append((quad_along(a, b, w), RIM_Z - 0.03, RIM_Z - 0.045, "glow", 0.0))
    # The great cross, ringed in blue; a halo round its crossing, blue rays out from it, a gem at its heart.
    H, CY = 4.3, -0.16
    big = cross_pieces(H, 0.52, arm=2.6, cy=CY, flare=True)
    hc = (0.0, CY + 0.2 * H)
    for poly in big:
        E.append((offset_convex(poly, 0.045), zf + 0.01, zf - 0.018, "glow", 0.0))
        E.append((poly, zf + 0.02, zf - 0.085, "gold", 0.025))
        # A raised inner line down each piece of the cross.
        E.append((offset_convex(poly, -0.13), zf - 0.08, zf - 0.105, "gold", 0.0))
    for k in range(24):
        a0, a1 = 2 * np.pi * k / 24, 2 * np.pi * (k + 1) / 24
        r0, r1 = 0.86, 0.93
        E.append(([(hc[0] + r0 * math.cos(a0), hc[1] + r0 * math.sin(a0)), (hc[0] + r1 * math.cos(a0), hc[1] + r1 * math.sin(a0)),
                   (hc[0] + r1 * math.cos(a1), hc[1] + r1 * math.sin(a1)), (hc[0] + r0 * math.cos(a1), hc[1] + r0 * math.sin(a1))],
                  zf + 0.01, zf - 0.02, "glow", 0.0))
    for k in range(16):
        ang = 2 * np.pi * (k + 0.5) / 16
        L = 1.45 if k % 2 == 0 else 1.2
        d = np.array([math.cos(ang), math.sin(ang)])
        E.append((quad_along(np.array(hc) + d * 1.0, np.array(hc) + d * L, 0.028), zf + 0.01, zf - 0.012, "glow", 0.0))
    # Small blue points at the cross's ends.
    for ex, ey in ((0, CY + H / 2 - 0.12), (0, CY - H / 2 + 0.12), (1.22, hc[1]), (-1.22, hc[1])):
        E.append(([(ex - 0.07, ey), (ex, ey - 0.07), (ex + 0.07, ey), (ex, ey + 0.07)], zf - 0.08, zf - 0.1, "glow", 0.0))
    # Two small crosses up top.
    for sx in (-1, 1):
        for poly in cross_pieces(0.5, 0.075, cy=1.85, flare=False):
            P = [(sx * 1.08 + px, py) for px, py in poly]
            E.append((offset_convex(P, 0.035), zf + 0.01, zf - 0.015, "glow", 0.0))
        for poly in cross_pieces(0.5, 0.075, cy=1.85):
            P = [(sx * 1.08 + px, py) for px, py in poly]
            E.append((P, zf + 0.01, zf - 0.05, "gold", 0.0))
    # Blue lines down the edges, inside the frame, stepping in near the bottom like a circuit.
    for sx in (-1, 1):
        path = [(sx * 1.55, 2.2), (sx * 1.55, 0.2), (sx * 1.47, 0.08), (sx * 1.47, -1.5), (sx * 0.28, -2.82)]
        for a, b in zip(path[:-1], path[1:]):
            E.append((quad_along(a, b, 0.026), zf + 0.01, zf - 0.012, "glow", 0.0))
        for y in (1.2, -0.6):
            E.append((quad_along((sx * 1.55, y), (sx * 1.3, y - 0.18), 0.02), zf + 0.01, zf - 0.012, "glow", 0.0))
    # Behind: dark ribs over white panels.
    for poly in shield_field()[:1]:
        E.append((offset_convex(poly, -0.2), BACK_Z + 0.04, BACK_Z, "paint2", 0.0))
    for x0 in (-1.05, 1.05):
        E.append((rect(x0 - 0.07, x0 + 0.07, -1.9, 2.25), BACK_Z + 0.1, BACK_Z + 0.02, "frame", 0.0))
    for y0 in (1.55, -1.15):
        E.append((rect(-1.55, 1.55, y0 - 0.06, y0 + 0.06), BACK_Z + 0.09, BACK_Z + 0.02, "frame", 0.0))
    return E


def shift(m, d):
    """Moves everything in a mesh by d."""
    d = np.asarray(d, dtype=np.float64)
    for ch in m.charts:
        ch.pos = ch.pos + d
        if ch.frame is not None:
            ch.frame = (np.asarray(ch.frame[0]) + d,) + tuple(ch.frame[1:])


def shield_shard(i):
    """Piece i of the shield (row i // 3 from the top, column i % 3 from the left)."""
    r, c = divmod(i, 3)
    x0, x1 = COLS[c], COLS[c + 1]
    y1, y0 = ROWS[r], ROWS[r + 1]
    # Its edges where it meets another piece are drawn in by half the seam; its outer edges are where they are.
    g = SEAM / 2
    cx0 = x0 + (g if c > 0 else -1.0)
    cx1 = x1 - (g if c < 2 else -1.0)
    cy0 = y0 + (g if r < 3 else -1.0)
    cy1 = y1 - (g if r > 0 else -1.0)
    m = Mesh()
    # The dark core, meeting the next piece's (so nothing shows through a seam).
    for poly in shield_field():
        part = clip(offset_convex(poly, -0.03), x0 if c > 0 else -9, x1 if c < 2 else 9, y0 if r < 3 else -9, y1 if r > 0 else 9)
        prism(m, part, BACK_Z + 0.02, FACE_Z + 0.05, "frame", 0.0)
    for poly, zb, zf, mat, bev in shield_elements():
        prism(m, clip(poly, cx0, cx1, cy0, cy1), zb, zf, mat, bev)
    hx, hy, hz = HANDLE
    if x0 < hx < x1 and y0 < hy < y1:
        # The handle, up and down the back at the grip, on two posts.
        cylinder(m, (hx, hy - 0.36, hz), (hx, hy + 0.36, hz), 0.05, "frame", 12)
        for y in (-0.4, 0.4):
            box(m, hx - 0.07, hx + 0.07, hy + y - 0.06, hy + y + 0.06, BACK_Z + 0.1, hz + 0.06, "frame", bevel=0.015, tags=tg())
    shift(m, (-hx, -hy, -hz))
    # Its middle: the middle of its face, in the shield's frame.
    region = [clip(poly, cx0, cx1, cy0, cy1) for poly in shield_field()]
    weights = [area(p) for p in region]
    mid = sum(np.asarray(p).mean(0) * w for p, w in zip(region, weights) if w > 0) / max(sum(weights), 1e-9)
    return m, {"centre": [float(mid[0] - hx), float(mid[1] - hy), (BACK_Z + FACE_Z) / 2 - hz]}


# MARK: cloth

def cloth_grid(width_at, length, nu, nv, z_at, bottom=None):
    """A sheet of cloth hanging down -Y from the origin: each row's half width (`width_at(t)`, t from 0 at the top to 1
    at the bottom), its z (`z_at(x, t)`), and where each column ends (`bottom(x)`, a fraction of `length`, for a torn
    edge)."""
    G = []
    for i in range(nv):
        t = i / (nv - 1)
        row = []
        for j in range(nu):
            s = -1 + 2 * j / (nu - 1)
            x = s * width_at(t)
            tt = t * (bottom(s) if bottom else 1.0)
            row.append((x, -tt * length, z_at(x, tt)))
        G.append(row)
    return np.array(G, dtype=np.float64)


def border(m, f, pts, w, lift, mat="gold", thick=0.012):
    """A strip `w` wide laid along a path of (x, y) points on the cloth's surface (`f`: (x, y) to point and normal)."""
    rows = []
    P = [np.asarray(p, dtype=np.float64) for p in pts]
    for k, p in enumerate(P):
        e = unit(P[min(k + 1, len(P) - 1)] - P[max(k - 1, 0)])
        side = np.array([-e[1], e[0]]) * w / 2
        row = []
        for q in (p - side, p + side):
            pt, n = f(*q)
            row.append(pt + n * lift)
        rows.append(row)
    G = np.array(rows)
    _, n = f(*P[len(P) // 2])
    plate(m, G, thick, mat, G.reshape(-1, 3).mean(0) - n * 3.0)


def tabard():
    m = Mesh()
    L = 2.4

    def width(t):
        return 0.475 - 0.03 * t if t < 0.84 else (0.475 - 0.03 * t) * max(0.0, 1 - (t - 0.84) / 0.16)

    def z_at(x, t):
        fold = 0.03 * math.cos(x / 0.475 * 2.6 * np.pi) * min(1.0, abs(x) / 0.2) * min(1.0, t * 4)
        return -0.075 - 0.05 * math.sin(np.pi * min(t, 1.0) * 0.9) + fold

    G = cloth_grid(width, L, 9, 10, z_at)
    plate(m, G, 0.03, "cloth", np.array([0.0, -1.2, 1.0]))

    def f(x, y):
        t = -y / L
        e = 1e-3
        p = np.array([x, y, z_at(x, t)])
        tx = np.array([2 * e, 0, z_at(x + e, t) - z_at(x - e, t)])
        ty = np.array([0, 2 * e, z_at(x, -(y + e) / L) - z_at(x, -(y - e) / L)])
        n = unit(np.cross(ty, tx))
        return p, (n if n[2] < 0 else -n)

    # The gold border down its sides and round its point, and a thinner line inside it.
    for inset, w in ((0.045, 0.05), (0.12, 0.018)):
        for s in (-1, 1):
            ys = np.linspace(-0.02, -0.84 * L, 7)
            pts = [(s * (width(-y / L) - inset), y) for y in ys]
            tip = (0.0, -L + inset * 2.2)
            pts += [(s * (width(0.84) - inset) * (1 - k / 3) + 0.0, -0.84 * L + (tip[1] + 0.84 * L) * k / 3) for k in range(1, 4)]
            border(m, f, pts, w, 0.012)
    # The blue star-cross.
    cy = -1.0
    for a, b, w in (((0, cy + 0.42), (0, cy - 0.7), 0.035), ((-0.3, cy), (0.3, cy), 0.035),
                    ((-0.12, cy + 0.12), (0.12, cy - 0.12), 0.02), ((-0.12, cy - 0.12), (0.12, cy + 0.12), 0.02)):
        pa, na = f(*a)
        pb, nb = f(*b)
        light(m, pa + na * 0.02, pb + nb * 0.02, w, (na + nb) / 2)
    # The clasp: a gold winged cross at the top.
    p = np.array([0.0, -0.08, -0.12])
    n = np.array([0.0, 0.0, -1.0])
    cross_on(m, bulge(p, n, (0, 1, 0), 5.0, 5.0), 0.0, 0.0, 0.26, 0.05, 0.0, 0.03)
    for s in (-1, 1):
        feathers(m, p + np.array([s * 0.04, 0.03, -0.02]), (s, 0, 0), (0, 1, 0), n,
                 [0.26, 0.22, 0.17], [0.35, 0.05, -0.25], 0.06, 0.02)
    return m, {"bottom": [0, -L, 0]}


def cape():
    m = Mesh()
    L = 4.4
    rng = np.random.default_rng(7)
    # Torn: each strip of the bottom ends at its own length, with a few deep rips.
    nu = 17
    tears = np.clip(1 - np.abs(rng.normal(0, 0.035, nu)), 0.88, 1.0)
    for k in (3, 7, 10, 14):
        tears[k] = 0.86 - 0.04 * rng.random()
    tears[::2] = np.minimum(tears[::2], 0.97)

    def bottom(s):
        j = (s + 1) / 2 * (len(tears) - 1)
        return float(np.interp(j, np.arange(len(tears)), tears))

    def width(t):
        return 1.1 + 0.4 * t

    def z_at(x, t):
        # Out from the hinge over the back plate, then straight down; its sides wrapped forward round the shoulders
        # at the top; folds deepening toward the bottom.
        out = 0.34 * min(1.0, t / 0.08) ** 0.7
        wrap = -0.3 * (x / 1.1) ** 2 * max(0.0, 1 - t / 0.3)
        fold = (0.02 + 0.07 * t) * math.cos(x / 1.5 * 3.0 * np.pi)
        return out + wrap + fold

    G = cloth_grid(width, L, nu, 11, z_at, bottom)
    plate(m, G, 0.03, "cloth", np.array([0.0, -1.0, -2.0]))

    def f(x, y):
        t = -y / L
        e = 1e-3
        p = np.array([x, y, z_at(x, t)])
        tx = np.array([2 * e, 0, z_at(x + e, t) - z_at(x - e, t)])
        ty = np.array([0, 2 * e, z_at(x, -(y + e) / L) - z_at(x, -(y - e) / L)])
        n = unit(np.cross(tx, ty))
        return p, (n if n[2] > 0 else -n)

    # Gold down its sides and along its top.
    for s in (-1, 1):
        ys = np.linspace(-0.02, -0.84 * L, 9)
        border(m, f, [(s * (width(-y / L) - 0.05), y) for y in ys], 0.07, 0.012)
    border(m, f, [(x, -0.05) for x in np.linspace(-1.05, 1.05, 11)], 0.07, 0.012)
    # A gold winged emblem high on it, a blue star-cross under it.
    p, n = f(0.0, -0.75)
    cross_on(m, lambda u, v: f(u, -0.75 + v), 0.0, 0.0, 0.42, 0.07, 0.015, 0.03)
    for s in (-1, 1):
        M = mframe(p, n)
        feathers(m, p + n * 0.03 + M[:3, 0] * s * 0.05 + M[:3, 1] * 0.08, M[:3, 0] * s, M[:3, 1], n,
                 [0.44, 0.38, 0.3, 0.22], [0.55, 0.22, -0.1, -0.42], 0.085, 0.02)
    cy = -1.75
    for a, b, w in (((0, cy + 0.42), (0, cy - 0.75), 0.04), ((-0.34, cy), (0.34, cy), 0.04),
                    ((-0.13, cy + 0.13), (0.13, cy - 0.13), 0.022), ((-0.13, cy - 0.13), (0.13, cy + 0.13), 0.022)):
        pa, na = f(*a)
        pb, nb = f(*b)
        light(m, pa + na * 0.02, pb + nb * 0.02, w, (na + nb) / 2)
    return m, {"bottom": [0, -L, 0]}


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 3.62, 71),
    ("torso", torso, 2048, 4.09, 72),
    ("thigh", thigh, 1024, 3.62, 73),
    ("shin", shin, 1024, 2.0, 74),
    ("foot", foot, 1024, 0.33, 75),
    ("upper_arm_r", lambda: upper_arm(1), 1024, 5.89, 76),
    ("upper_arm_l", lambda: upper_arm(-1), 1024, 5.89, 77),
    ("forearm_r", lambda: forearm(1), 1024, 4.54, 78),
    ("forearm_l", lambda: forearm(-1), 1024, 4.54, 79),
    ("hand_r", lambda: hand_part("palm", WRIST), 256, 4.54, 91),
    ("fingers_r", lambda: hand_part("fingers", KNUCKLE), 512, 4.54, 83),
    ("fingertips_r", lambda: hand_part("tips", TIP_JOINT), 512, 4.54, 84),
    ("thumb_r", lambda: hand_part("thumb", THUMB_ROOT), 256, 4.54, 85),
    ("visor", visor, 1024, 6.16, 86),
    ("cockpit", cockpit, 2048, 6.16, 92),
    ("visor_glass", visor_glass, 256, 6.16, 87),
    ("ram_body", ram_body, 256, 6.3, 88),
    ("ram_rod", ram_rod, 256, 6.3, 89),
    ("spear", spear, 1024, 4.1, 80),
    ("tabard", tabard, 1024, 3.92, 81),
    ("cape", cape, 1024, 6.04, 82),
] + [("shard%02d" % i, (lambda i=i: shield_shard(i)), 512, 4.4, 90 + i) for i in range(12)]


def model_name(part):
    return "cleric_" + (part.replace("shard", "shard_") if part.startswith("shard") else part)


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "cleric_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        if os.environ.get("CLERIC_DRAFT"):
            size = max(size // 4, 512)
        # (The cockpit's displays and lamps draw their own pictures: build_mech.py's writer, which reads the "glow" tags.)
        pivot, tris = (bm.write if name == "cockpit" else ba.write)(model_name(name), mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": model_name(name), "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, "," if k < len(ordered) - 1 else ""))
    os.makedirs(os.path.dirname(manifest_path), exist_ok=True)
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all" % total)


if __name__ == "__main__":
    main()
