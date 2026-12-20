#!/usr/bin/env python3
"""Makes the piloted mech: a five-metre, two-legged armoured walker with a cockpit hull, built as separate rigid parts
that the game puts together and turns about their joints.

    pelvis       the hip block: the two hip axles, the waist bearing the torso turns on, armour skirts front and back
    torso        the cockpit hull: a cab open at its raked front, with a seat, sticks and a dash inside; a roof hatch,
                 shoulder sockets, a jet pack and vents; the visor's hinge and rams' mountings; the crane's root
    canopy       the visor that closes the cab: its frame and brow, hinged under the roof; `canopy_glass` its panes
    ram_body     a ram that opens the visor, its sleeve; `ram_rod` its rod
    hand         the hand under the gun arm's collar that lifts the pilot in: its wrist, palm and knuckles; `finger` one of
                 its fingers (two on its outer side, the thumb the same turned over)
    thigh        hip knuckle, armoured thigh, side pistons and the knee fork
    shin         knee knuckle and cap, the front greave, pistons behind, the ankle knuckle
    foot         ankle lugs, an armoured foot, two toes and a heel spur on a rubber sole
    arm_gun      the right arm: shoulder, pauldron and a rotary chaingun forearm with its ammo drum and feed, and the
                 clevis under its collar that the hand hangs from
    barrels      the chaingun's six barrels, alone, so they can be spun
    arm_rockets  the left arm: shoulder, pauldron and a rocket pod with a grid of tubes in its face

Usage: python3 -I Tools/build_mech.py <project root>

Metres, +Y up, the mech faces -Z, +X is its right. Each part is built round its own joint (the pivot it turns about)
at the origin and written as it is; the game's loader then moves every model so that its XZ middle is at the origin
and its lowest point at y = 0. Assets/models/mech_parts.json records, for each part, where its pivot ends up after that
move (`pivot`, in the model as loaded) and its child joints and named points (`points`, in the part's own frame, pivot
at the origin). The thigh, shin and foot are symmetric about X = 0 and serve both legs.

Each part gets one texture atlas (albedo + occlusion/roughness/metalness). Every flat face, bevel and turned band has
its own patch of the atlas at one texel density, and the paint is worked out per texel from where that texel is on the
model: panel seams and bolts, chipped edges down to bare steel, hazard stripes, stencils, grime in the crevices (from
occlusion baked against the part itself), streaks and dust. Needs numpy and Pillow. Original work, dedicated to the
public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
PAD = 4


def lin(r, g, b):
    return np.array([(c / 255.0) ** 2.2 for c in (r, g, b)])


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


def translate(x, y, z):
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    return m


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0, 0], [0, c, -s, 0], [0, s, c, 0], [0, 0, 0, 1]])


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s, 0], [0, 1, 0, 0], [-s, 0, c, 0], [0, 0, 0, 1]])


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0, 0], [s, c, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])


def apply(m, pts):
    pts = np.asarray(pts, dtype=np.float64)
    return pts @ m[:3, :3].T + m[:3, 3]


# MARK: materials

MATS = {
    #            albedo (sRGB)       rough  metal
    "paint":    (lin(90, 94, 80), 0.58, 0.0),     # grey-olive armour paint
    "paint2":   (lin(68, 72, 62), 0.6, 0.0),       # the darker olive of the secondary plates
    "frame":    (lin(62, 64, 66), 0.46, 0.7),      # gunmetal structure
    "chrome":   (lin(214, 214, 218), 0.1, 1.0),    # piston rods and bearings
    "rubber":   (lin(26, 26, 25), 0.9, 0.0),       # joint boots, the sole
    "glass":    (lin(12, 17, 19), 0.04, 0.0),      # tinted visor
    "lens":     (lin(22, 40, 52), 0.05, 0.0),      # sensor lenses
    "dark":     (lin(13, 13, 12), 0.92, 0.0),      # recesses, the insides of tubes and nozzles
    "gunmetal": (lin(52, 54, 58), 0.32, 0.9),      # barrels
    "warhead":  (lin(132, 126, 98), 0.5, 0.1),     # rocket noses
    "screen":   (lin(7, 10, 10), 0.06, 0.0),       # the cab's displays and lamps, lit by their own glow
    "panel":    (lin(46, 48, 50), 0.74, 0.1),      # the cab's consoles: flat dark grey, white lettering
    "red":      (lin(138, 30, 24), 0.5, 0.0),      # fire bottle, emergency handles
}
MAT_NAMES = list(MATS)
PAINTED = ("paint", "paint2")
BARE = lin(128, 128, 124)
PRIMER = lin(96, 82, 70)
YELLOW = lin(212, 162, 28)
BLACK = lin(24, 24, 22)
STENCIL = lin(214, 208, 186)
GRIME = lin(36, 33, 27)
DUST = lin(112, 100, 82)
SOOT = lin(16, 15, 14)
# How worn the paint is: 1 the first mech's chipped edges; less, cleaner.
WEAR = 1.0


# MARK: geometry
#
# A part is a list of charts. A chart is one flat polygon or one turned band: its own vertices, normals and 2D layout
# in metres. Charts share no vertices, so their edges are hard; within a band the normals are smooth.

class Chart:
    def __init__(self, mat, pos, nrm, loc, tris, edges, kind, tags, frame):
        self.mat, self.pos, self.nrm, self.loc, self.tris = mat, pos, nrm, loc, tris
        self.edges, self.kind, self.tags, self.frame = edges, kind, tags, frame


class Mesh:
    def __init__(self):
        self.charts = []

    def add(self, mat, pos, nrm, loc, tris, edges, kind="face", tags=None, frame=None):
        pos = np.asarray(pos, dtype=np.float64)
        nrm = np.asarray(nrm, dtype=np.float64)
        nrm = nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
        tris = np.asarray(tris, dtype=np.int64).reshape(-1, 3)
        # Every triangle wound counter-clockwise seen from the side its normals face; slivers with no area dropped.
        a, b, c = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
        g = np.cross(b - a, c - a)
        area = np.linalg.norm(g, axis=1)
        facing = np.einsum("ij,ij->i", g, nrm[tris].sum(1))
        tris = np.where((facing < 0)[:, None], tris[:, [0, 2, 1]], tris)[area > 1e-10]
        if len(tris) == 0:
            return
        assert mat in MATS, mat
        self.charts.append(Chart(mat, pos, nrm, np.asarray(loc, dtype=np.float64), tris, edges, kind, dict(tags or {}), frame))

    def triangles(self):
        return sum(len(c.tris) for c in self.charts)


def newell(pts):
    n = np.zeros(3)
    for i in range(len(pts)):
        n += np.cross(pts[i], pts[(i + 1) % len(pts)])
    return n


def plane_frame(n):
    """Across a face: V is up (or forward, on a level face), U to the right as seen from outside."""
    n = unit(n)
    up = np.array([0.0, 1.0, 0.0]) if abs(n[1]) < 0.9 else np.array([0.0, 0.0, -1.0])
    v = unit(up - n * np.dot(up, n))
    return np.cross(v, n), v


def planar(m, pts, tris, mat, outward, kind="face", tags=None, edge_loops=None):
    """A flat piece with its own triangles. `edge_loops`: lists of point indices whose consecutive pairs are real edges."""
    pts = np.asarray(pts, dtype=np.float64)
    n = unit(outward)
    u, v = plane_frame(n)
    c = pts.mean(0)
    loc = np.stack([(pts - c) @ u, (pts - c) @ v], 1)
    edges = []
    for loop in edge_loops or []:
        for i in range(len(loop) - 1):
            edges.append((loc[loop[i]], loc[loop[i + 1]]))
    m.add(mat, pts, np.repeat(n[None], len(pts), 0), loc, tris, edges, kind, tags, (c, u, v))


def polygon(m, pts, mat, outward=None, kind="face", tags=None):
    """A flat convex polygon, its normal turned to `outward`, every side of it a real edge."""
    pts = np.asarray(pts, dtype=np.float64)
    n = newell(pts)
    if np.linalg.norm(n) < 1e-12:
        return
    if outward is not None and np.dot(n, outward) < 0:
        pts, n = pts[::-1], -n
    k = len(pts)
    planar(m, pts, [(0, i, i + 1) for i in range(1, k - 1)], mat, n, kind, tags, [list(range(k)) + [0]])


FACE_CYCLES = {"-x": (0, 4, 6, 2), "+x": (1, 3, 7, 5), "-y": (0, 1, 5, 4), "+y": (2, 6, 7, 3), "-z": (0, 2, 3, 1), "+z": (4, 5, 7, 6)}


def hexa(m, corners, mat, bevel=0.02, tags=None, face_mats=None, face_tags=None, skip=()):
    """A six-sided block from its eight corners (corner i = x bit 1, y bit 2, z bit 4), every edge cut by a flat
    chamfer `bevel` wide. Its faces need not be square: tapers, wedges and slanted plates all come from here."""
    cs = np.asarray(corners, dtype=np.float64)
    centre = cs.mean(0)
    shortest = min(np.linalg.norm(cs[i] - cs[i ^ bit]) for i in range(8) for bit in (1, 2, 4))
    r = min(bevel, 0.3 * shortest)
    inset = {}
    for f, cyc in FACE_CYCLES.items():
        for k, ci in enumerate(cyc):
            prv, nxt = cs[cyc[k - 1]], cs[cyc[(k + 1) % 4]]
            inset[(ci, f)] = cs[ci] + r * unit(prv - cs[ci]) + r * unit(nxt - cs[ci])
    base = dict(tags or {})
    for f, cyc in FACE_CYCLES.items():
        pts = [inset[(ci, f)] for ci in cyc]
        # Faces are named by the way they actually face ("-z" is the front), not by which corners they join.
        out = np.mean(pts, 0) - centre
        k = int(np.argmax(np.abs(out)))
        label = ("+" if out[k] > 0 else "-") + "xyz"[k]
        if label in skip:
            continue
        ft = dict(base)
        ft.update((face_tags or {}).get(label, {}))
        polygon(m, pts, (face_mats or {}).get(label, mat), out, "face", ft)
    if r < 1e-4:
        return
    faces_of = {ci: [f for f, cyc in FACE_CYCLES.items() if ci in cyc] for ci in range(8)}
    edge_tags = {k: v for k, v in base.items() if k in ("hazard",)}
    for i in range(8):
        for bit in (1, 2, 4):
            if i & bit:
                continue
            j = i | bit
            f1, f2 = [f for f in faces_of[i] if f in faces_of[j]]
            quad = [inset[(i, f1)], inset[(j, f1)], inset[(j, f2)], inset[(i, f2)]]
            polygon(m, quad, mat, np.mean(quad, 0) - centre, "edge", edge_tags)
        tri = [inset[(i, f)] for f in faces_of[i]]
        polygon(m, tri, mat, np.mean(tri, 0) - centre, "corner", edge_tags)


def taper(m, axis, t0, t1, r0, r1, mat, **kw):
    """A block between two rectangles square to `axis`, at t0 and t1. Each rectangle is (a0, a1, b0, b1) over the other
    two axes in x, y, z order."""
    ax = "xyz".index(axis)
    others = [k for k in range(3) if k != ax]
    cs = []
    for i in range(8):
        bits = (i & 1, (i >> 1) & 1, (i >> 2) & 1)
        r = r1 if bits[ax] else r0
        p = [0.0, 0.0, 0.0]
        p[ax] = t1 if bits[ax] else t0
        p[others[0]] = r[bits[others[0]]]
        p[others[1]] = r[2 + bits[others[1]]]
        cs.append(p)
    hexa(m, cs, mat, **kw)


def hull(m, y0, y1, bot, top, mat, **kw):
    """A block symmetric about X = 0 between two levels; each level is (half width at the front, half width at the
    back, z of the front, z of the back), so its flanks can draw in toward the front as well as toward the top."""
    cs = []
    for i in range(8):
        ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
        xf, xb, zf, zb = top if iy else bot
        cs.append(((1 if ix else -1) * (xb if iz else xf), y1 if iy else y0, zb if iz else zf))
    hexa(m, cs, mat, **kw)


def box(m, x0, x1, y0, y1, z0, z1, mat, **kw):
    taper(m, "y", y0, y1, (x0, x1, z0, z1), (x0, x1, z0, z1), mat, **kw)


def obox(m, centre, axes, half, mat, **kw):
    """A block centred at `centre` along three axes (unit vectors), `half` its half sizes along them."""
    c = np.asarray(centre, dtype=np.float64)
    cs = []
    for i in range(8):
        p = c.copy()
        for k in range(3):
            p = p + (1 if (i >> k) & 1 else -1) * half[k] * np.asarray(axes[k], dtype=np.float64)
        cs.append(p)
    hexa(m, cs, mat, **kw)


def slab(m, quad, thick, mat, out, **kw):
    """A plate standing `thick` out from a quad (four points in order) toward `out`."""
    q = [np.asarray(p, dtype=np.float64) for p in quad]
    n = unit(out) * thick
    cs = [q[0], q[1], q[3], q[2]]
    hexa(m, cs + [p + n for p in cs], mat, **kw)


def lathe(m, p0, axis, profile, mats, sides=16, tags=None, caps=True, inside=False, cap_tags=None, phase=0.0, ref=None):
    """Turns an outline of (t along axis, radius) about an axis through p0. Walk the outline with the solid on the
    right (a plain cylinder goes up t at its radius); each step is a band of its own, so a change of slope is a hard
    edge. Caps close an end that does not reach the axis. `mats`: one material, or one per step."""
    p0 = np.asarray(p0, dtype=np.float64)
    ax = unit(axis)
    hint = np.asarray(ref if ref is not None else ([0.0, 1.0, 0.0] if abs(ax[1]) < 0.9 else [1.0, 0.0, 0.0]), dtype=np.float64)
    a = unit(np.cross(ax, hint))
    b = np.cross(ax, a)
    th = phase + 2 * np.pi * np.arange(sides + 1) / sides
    radial = np.cos(th)[:, None] * a + np.sin(th)[:, None] * b
    s1 = sides + 1
    quads = [(j, j + 1, s1 + j + 1, s1 + j) for j in range(sides)]
    tris = [t for (p, q, r_, s) in quads for t in ((p, q, r_), (p, r_, s))]
    for k in range(len(profile) - 1):
        (t0, r0), (t1, r1) = profile[k], profile[k + 1]
        dt, dr = t1 - t0, r1 - r0
        length = math.hypot(dt, dr)
        if length < 1e-9:
            continue
        nrm = radial * dt - ax * dr
        if inside:
            nrm = -nrm
        ring0 = p0 + ax * t0 + radial * r0
        ring1 = p0 + ax * t1 + radial * r1
        mean_r = max((r0 + r1) / 2, 2e-3)
        u = (th - phase) * mean_r
        loc = np.concatenate([np.stack([u, np.zeros(s1)], 1), np.stack([u, np.full(s1, length)], 1)])
        span = u[-1]
        edges = [((0.0, 0.0), (span, 0.0)), ((0.0, length), (span, length))]
        mat = mats if isinstance(mats, str) else mats[k]
        m.add(mat, np.concatenate([ring0, ring1]), np.concatenate([nrm, nrm]), loc, tris, edges, "band", tags)
    if caps and not inside:
        first, last = profile[0], profile[-1]
        cap_mat = mats if isinstance(mats, str) else mats[0]
        end_mat = mats if isinstance(mats, str) else mats[-1]
        ct = dict(tags or {})
        ct.update(cap_tags or {})
        if first[1] > 1e-6:
            polygon(m, (p0 + ax * first[0] + radial[:-1] * first[1])[::-1], cap_mat, -ax, "cap", ct)
        if last[1] > 1e-6:
            polygon(m, p0 + ax * last[0] + radial[:-1] * last[1], end_mat, ax, "cap", ct)


def cylinder(m, p0, p1, r, mat, sides=16, **kw):
    p0, p1 = np.asarray(p0, dtype=np.float64), np.asarray(p1, dtype=np.float64)
    lathe(m, p0, p1 - p0, [(0, r), (np.linalg.norm(p1 - p0), r)], mat, sides, **kw)


def piston(m, top, bottom, r_sleeve, r_rod, frac=0.55, sides=12):
    """A hydraulic ram from `top` to `bottom`: a dark sleeve with a gland collar, then the chrome rod and its eye."""
    top, bottom = np.asarray(top, dtype=np.float64), np.asarray(bottom, dtype=np.float64)
    d = bottom - top
    L = np.linalg.norm(d)
    s = L * frac
    lathe(m, top, d, [(0, r_sleeve * 0.8), (0.02, r_sleeve), (s - 0.03, r_sleeve), (s - 0.03, r_sleeve * 1.18),
                      (s, r_sleeve * 1.18), (s, r_rod * 1.3)], ["frame", "frame", "frame", "frame", "frame"], sides)
    lathe(m, top, d, [(s - 0.01, r_rod), (L - 0.03, r_rod)], "chrome", sides, caps=False)
    lathe(m, top, d, [(L - 0.035, r_rod * 1.35), (L, r_rod * 1.35)], "frame", sides)


def vent(m, centre, right, up, out, w, h, slats=5, depth=0.035, mat="frame"):
    """A louvred grille standing proud of a surface: a frame, a dark back and angled slats across it."""
    c, r, u, n = (np.asarray(v, dtype=np.float64) for v in (centre, right, up, out))
    r, u, n = unit(r), unit(u), unit(n)
    slab(m, [c - r * w / 2 - u * h / 2, c + r * w / 2 - u * h / 2, c + r * w / 2 + u * h / 2, c - r * w / 2 + u * h / 2],
         0.008, "dark", n, bevel=0.002)
    bar = 0.03
    for sx, sy, hw, hh in ((0, h / 2 - bar / 2, w / 2, bar / 2), (0, -h / 2 + bar / 2, w / 2, bar / 2),
                           (w / 2 - bar / 2, 0, bar / 2, h / 2 - bar), (-w / 2 + bar / 2, 0, bar / 2, h / 2 - bar)):
        obox(m, c + r * sx + u * sy + n * depth / 2, (r, u, n), (hw, hh, depth / 2), mat, bevel=0.006, tags={"bolts": False})
    inner = h - 2 * bar
    for k in range(slats):
        y = -inner / 2 + inner * (k + 0.5) / slats
        tilt = unit(u * 0.8 + n * 0.6)
        obox(m, c + u * y + n * depth * 0.5, (r, tilt, np.cross(r, tilt)), (w / 2 - bar, inner / slats * 0.55, 0.004), mat,
             bevel=0.002, tags={"bolts": False})


def ring_face(m, centre, half, r, sides, mat, normal, tags=None):
    """A square face with a round hole: the square's outline joined to the circle by a band of triangles."""
    c, n = np.asarray(centre, dtype=np.float64), unit(normal)
    u, v = plane_frame(n)
    th = 2 * np.pi * np.arange(sides) / sides
    inner = [c + r * (math.cos(t) * u + math.sin(t) * v) for t in th]
    outer = []
    for t in th:
        ct, st = math.cos(t), math.sin(t)
        s = min(half / abs(ct) if abs(ct) > 1e-9 else 1e9, half / abs(st) if abs(st) > 1e-9 else 1e9)
        outer.append(c + s * (ct * u + st * v))
    pts = inner + outer
    tris = []
    for j in range(sides):
        k = (j + 1) % sides
        tris += [(j, sides + j, sides + k), (j, sides + k, k)]
    planar(m, pts, tris, mat, n, "face", dict(tags or {}, bolts=False), [list(range(sides)) + [0]])


# MARK: layout and baking

def layout(mesh, size):
    """Turns each chart to lie long side across, then shelf-packs them all at the highest texel density that fits."""
    for ch in mesh.charts:
        lo, hi = ch.loc.min(0), ch.loc.max(0)
        if (hi - lo)[1] > (hi - lo)[0] * 1.05 and "stencil" not in ch.tags and "emblem" not in ch.tags:
            ch.loc = np.stack([ch.loc[:, 1], -ch.loc[:, 0]], 1)
            ch.edges = [((a[1], -a[0]), (b[1], -b[0])) for a, b in ch.edges]
        ch.lo, ch.hi = ch.loc.min(0), ch.loc.max(0)
    order = sorted(range(len(mesh.charts)), key=lambda i: -(mesh.charts[i].hi[1] - mesh.charts[i].lo[1]))

    def attempt(dens):
        x = y = shelf = 0
        spots = {}
        for i in order:
            ch = mesh.charts[i]
            w = int(math.ceil((ch.hi[0] - ch.lo[0]) * dens)) + 1 + 2 * PAD
            h = int(math.ceil((ch.hi[1] - ch.lo[1]) * dens)) + 1 + 2 * PAD
            if w > size:
                return None
            if x + w > size:
                x, y, shelf = 0, y + shelf, 0
            if y + h > size:
                return None
            spots[i] = (x, y, w, h)
            x += w
            shelf = max(shelf, h)
        return spots

    lo_d, hi_d, best = 10.0, 6000.0, None
    for _ in range(26):
        mid = (lo_d + hi_d) / 2
        got = attempt(mid)
        if got is None:
            hi_d = mid
        else:
            lo_d, best = mid, got
    dens = lo_d
    for i, ch in enumerate(mesh.charts):
        x, y, w, h = best[i]
        ch.ox, ch.oy, ch.rect = x + PAD, y + PAD, (x, y, w, h)
        ch.px = np.stack([ch.ox + (ch.loc[:, 0] - ch.lo[0]) * dens, ch.oy + (ch.hi[1] - ch.loc[:, 1]) * dens], 1)
    return dens


def raster_uv(mesh, size):
    """Draws every triangle into the atlas, carrying its position, normal and 2D layout to each texel it covers."""
    cid = np.full((size, size), -1, np.int32)
    pos = np.zeros((size, size, 3), np.float32)
    nrm = np.zeros((size, size, 3), np.float32)
    loc = np.zeros((size, size, 2), np.float32)
    for k, ch in enumerate(mesh.charts):
        for t in ch.tris:
            q = ch.px[t]
            x0, x1 = max(int(math.floor(q[:, 0].min() - 1)), 0), min(int(math.ceil(q[:, 0].max() + 1)), size)
            y0, y1 = max(int(math.floor(q[:, 1].min() - 1)), 0), min(int(math.ceil(q[:, 1].max() + 1)), size)
            (ax, ay), (bx, by), (cx, cy) = q
            area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
            if abs(area) < 1e-9:
                continue
            X, Y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            w0 = ((bx - X) * (cy - Y) - (by - Y) * (cx - X)) / area
            w1 = ((cx - X) * (ay - Y) - (cy - Y) * (ax - X)) / area
            w2 = 1 - w0 - w1
            # Covered if within 0.6 texel of the triangle, so thin bevels still get texels.
            ha = abs(area) / max(math.hypot(cx - bx, cy - by), 1e-9)
            hb = abs(area) / max(math.hypot(ax - cx, ay - cy), 1e-9)
            hc = abs(area) / max(math.hypot(bx - ax, by - ay), 1e-9)
            inside = (w0 * ha >= -0.6) & (w1 * hb >= -0.6) & (w2 * hc >= -0.6)
            if not inside.any():
                continue
            w = np.stack([w0, w1, w2], -1)[inside]
            sl = (slice(y0, y1), slice(x0, x1))
            sub = cid[sl]
            sub[inside] = k
            for arr, src in ((pos, ch.pos), (nrm, ch.nrm), (loc, ch.loc)):
                view = arr[sl]
                view[inside] = w @ src[t]
    return cid, pos, nrm, loc


def _hash(ix, iy, iz, seed):
    h = (ix.astype(np.uint64) * np.uint64(0x9E3779B185EBCA87)) ^ (iy.astype(np.uint64) * np.uint64(0xC2B2AE3D27D4EB4F)) \
        ^ (iz.astype(np.uint64) * np.uint64(0x165667B19E3779F9)) ^ np.uint64((seed * 0x27D4EB2F165667C5) & 0xFFFFFFFFFFFFFFFF)
    h ^= h >> np.uint64(29)
    h *= np.uint64(0xBF58476D1CE4E5B9)
    h ^= h >> np.uint64(32)
    return (h >> np.uint64(40)).astype(np.float64) / float(1 << 24)


def vnoise(p, freq, seed):
    """Smooth value noise in 0-1 at 3D points; `freq` per metre, a number or one per axis."""
    q = p * np.asarray(freq, dtype=np.float64)
    i = np.floor(q)
    f = q - i
    f = f * f * (3 - 2 * f)
    i = i.astype(np.int64)
    out = np.zeros(len(p))
    for dx in (0, 1):
        wx = f[:, 0] if dx else 1 - f[:, 0]
        for dy in (0, 1):
            wy = f[:, 1] if dy else 1 - f[:, 1]
            for dz in (0, 1):
                wz = f[:, 2] if dz else 1 - f[:, 2]
                out += wx * wy * wz * _hash(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def fbm(p, freq, octaves, seed):
    """Layered noise, roughly -1 to 1."""
    total, amp, norm = np.zeros(len(p)), 1.0, 0.0
    for k in range(octaves):
        total += amp * (vnoise(p, np.asarray(freq) * 2 ** k, seed + 31 * k) * 2 - 1)
        norm += amp
        amp *= 0.5
    return total / norm * 1.6


def bake_ao(p, n, texel):
    """Ambient occlusion at each texel, against the part itself: depth maps from 64 directions made by splatting every
    texel, then each texel looks up whether something stands above it along each direction."""
    centre = (p.min(0) + p.max(0)) / 2
    rel = p - centre
    rad = np.linalg.norm(rel, axis=1).max() * 1.02
    res = int(min(1400, max(256, 2 * rad / (texel * 1.6))))
    pix = 2 * rad / res
    k = np.arange(64) + 0.5
    phi = np.arccos(1 - 2 * k / 64)
    theta = np.pi * (1 + 5 ** 0.5) * k
    dirs = np.stack([np.cos(theta) * np.sin(phi), np.cos(phi), np.sin(theta) * np.sin(phi)], 1)
    num, den = np.zeros(len(p)), np.zeros(len(p))
    for d in dirs:
        a = unit(np.cross(d, [0.3, 0.9, 0.2]))
        b = np.cross(d, a)
        cw = n @ d
        sel = cw > 0.06
        x = np.clip((rel @ a / pix + res / 2).astype(np.int64), 0, res - 1)
        y = np.clip((rel @ b / pix + res / 2).astype(np.int64), 0, res - 1)
        depth = np.full(res * res, -1e9)
        np.maximum.at(depth, y * res + x, rel @ d)
        q = rel[sel] + n[sel] * pix * 0.8
        qx = np.clip((q @ a / pix + res / 2).astype(np.int64), 0, res - 1)
        qy = np.clip((q @ b / pix + res / 2).astype(np.int64), 0, res - 1)
        c = cw[sel]
        slope = np.minimum(np.sqrt(np.maximum(1 - c * c, 0)) / c, 4.0)
        hit = depth[qy * res + qx] > q @ d + pix * (0.7 + 1.4 * slope)
        num[sel] += c * (~hit)
        den[sel] += c
    return num / np.maximum(den, 1e-6)


GLYPHS = {
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
    "A": "01110 10001 10001 11111 10001 10001 10001", "D": "11110 10001 10001 10001 10001 10001 11110",
    "E": "11111 10000 10000 11110 10000 10000 11111", "G": "01111 10000 10000 10111 10001 10001 01111",
    "I": "01110 00100 00100 00100 00100 00100 01110", "J": "00111 00010 00010 00010 00010 10010 01100",
    "M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 10101 10011 10001 10001 10001",
    "O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
    "R": "11110 10001 10001 11110 10100 10010 10001", "S": "01111 10000 10000 01110 00001 00001 11110",
    "T": "11111 00100 00100 00100 00100 00100 00100", "U": "10001 10001 10001 10001 10001 10001 01110",
    "B": "11110 10001 10001 11110 10001 10001 11110", "C": "01111 10000 10000 10000 10000 10000 01111",
    "F": "11111 10000 10000 11110 10000 10000 10000", "H": "10001 10001 10001 11111 10001 10001 10001",
    "K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "V": "10001 10001 10001 10001 10001 01010 00100", "W": "10001 10001 10001 10101 10101 11011 10001",
    "X": "10001 10001 01010 00100 01010 10001 10001", "Y": "10001 10001 01010 00100 00100 00100 00100",
    "-": "00000 00000 00000 11111 00000 00000 00000", " ": "00000 00000 00000 00000 00000 00000 00000",
}


def stencil_rects(text, cu, cv, h, aspect=0.75):
    """Blocky stencil letters centred on (cu, cv) in a face's layout, `h` tall: a list of (u0, v0, u1, v1) cells. The
    cells of each stroke are cut apart where a real stencil has its bridges."""
    ch_h = h / 7
    ch_w = ch_h * aspect
    width = len(text) * 5 * ch_w + (len(text) - 1) * ch_w
    rects = []
    for k, letter in enumerate(text):
        rows = GLYPHS[letter].split()
        u0 = cu - width / 2 + k * 6 * ch_w
        for r, row in enumerate(rows):
            for c, bit in enumerate(row):
                if bit == "1":
                    gap = ch_h * 0.12 if r in (2, 4) else 0.0
                    rects.append((u0 + c * ch_w, cv + h / 2 - (r + 1) * ch_h + gap, u0 + (c + 1) * ch_w, cv + h / 2 - r * ch_h))
    return rects


def paint(mesh, size, dens, maps, ground, seed):
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    C = cid[covered]
    p = pos[covered].astype(np.float64)
    n = nrm[covered].astype(np.float64)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    lc = loc[covered].astype(np.float64)
    count = len(C)
    rows, cols = np.nonzero(covered)
    charts = mesh.charts
    mat_id = np.array([MAT_NAMES.index(ch.mat) for ch in charts])[C]
    kinds = np.array([ch.kind for ch in charts])
    kind = kinds[C]

    print("    occlusion over %d texels" % count, flush=True)
    ao = bake_ao(p, n, 1.0 / dens)

    base = np.array([MATS[k][0] for k in MAT_NAMES])
    col = base[mat_id].copy()
    rough = np.array([MATS[k][1] for k in MAT_NAMES])[mat_id].copy()
    metal = np.array([MATS[k][2] for k in MAT_NAMES])[mat_id].copy()
    painted = np.isin(mat_id, [MAT_NAMES.index(k) for k in PAINTED])
    is_frame = mat_id == MAT_NAMES.index("frame")
    is_glass = np.isin(mat_id, [MAT_NAMES.index("glass"), MAT_NAMES.index("lens"), MAT_NAMES.index("screen")])
    is_chrome = mat_id == MAT_NAMES.index("chrome")

    broad = fbm(p, 1.6, 3, seed + 1)
    grain = vnoise(p, 160, seed + 2) * 2 - 1
    col *= (1 + 0.06 * broad + 0.035 * grain)[:, None]
    rough += 0.05 * broad

    # Per chart: how far each texel is from a real edge, and the chart's own markings.
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(charts)))])
    edge_d = np.full(count, 9.0)
    bolt = np.zeros(count)          # 1 on a bolt head
    bolt_shade = np.zeros(count)    # its lit and shadowed sides
    seam = np.zeros(count)
    scratch = np.zeros(count)
    rng = np.random.default_rng(seed)
    marks = {}
    for k, ch in enumerate(charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        uv = lc[idx]
        if ch.kind in ("edge", "corner"):
            edge_d[idx] = 0.0
        else:
            d = np.full(len(idx), 9.0)
            for a, b in ch.edges:
                a, b = np.asarray(a), np.asarray(b)
                e = b - a
                t = np.clip(((uv - a) @ e) / max(e @ e, 1e-12), 0, 1)
                d = np.minimum(d, np.linalg.norm(uv - (a + t[:, None] * e), axis=1))
            edge_d[idx] = d
        size_u, size_v = ch.hi - ch.lo
        big = min(size_u, size_v)
        if ch.kind == "face" and ch.mat in PAINTED + ("frame",) and ch.tags.get("bolts", True) and big > 0.22:
            # Bolts in a row just inside each long enough edge.
            ins, rb = 0.035, 0.012
            for a, b in ch.edges:
                a, b = np.asarray(a), np.asarray(b)
                e = b - a
                L = np.linalg.norm(e)
                if L < 0.24:
                    continue
                e /= L
                left = np.array([-e[1], e[0]])
                t = (uv - a) @ e
                s = (uv - a) @ left
                count_b = int((L - 2 * ins) / 0.17) + 1
                step = (L - 2 * ins) / max(count_b - 1, 1)
                j = np.clip(np.round((t - ins) / step), 0, count_b - 1)
                dt, ds = t - (ins + j * step), s - ins
                r = np.hypot(dt, ds)
                head = r < rb
                ring = (r >= rb) & (r < rb * 1.5)
                bolt[idx[head]] = 1
                bolt_shade[idx[head]] = np.clip((-dt[head] + ds[head]) / rb * 0.5, -1, 1)
                bolt_shade[idx[ring]] = np.minimum(bolt_shade[idx[ring]], -0.6 * (1 - (r[ring] - rb) / (rb * 0.5)))
        if ch.kind == "face" and ch.mat in PAINTED and ch.tags.get("seams", True) and max(size_u, size_v) > 0.6 and big > 0.25:
            # Panel seams: the face is several plates, with a dark gap between them.
            for axis, extent, lo in ((0, size_u, ch.lo[0]), (1, size_v, ch.lo[1])):
                if extent < 0.6:
                    continue
                for f in rng.uniform(0.3, 0.7, 1 if extent < 1.3 else 2):
                    x = lo + extent * f
                    dist = np.abs(uv[:, axis] - x)
                    seam[idx] = np.maximum(seam[idx], np.clip(1 - dist / 0.004, 0, 1))
                    # Bolts down either side of the seam.
                    other = 1 - axis
                    for side in (-1, 1):
                        bx = x + side * 0.028
                        step = 0.17
                        j = np.round((uv[:, other] - ch.lo[other]) / step)
                        bc = ch.lo[other] + j * step
                        r = np.hypot(uv[:, axis] - bx, uv[:, other] - bc)
                        ok = (bc > ch.lo[other] + 0.05) & (bc < ch.hi[other] - 0.05)
                        head = (r < 0.011) & ok
                        bolt[idx[head]] = 1
                        bolt_shade[idx[head]] = np.clip((uv[head, axis] - bx) / 0.011 * 0.5, -1, 1)
        if "cuts" in ch.tags:
            # Panel lines where planes (a point, a normal) cut the surface: drawn in space, so they run on across a
            # curved shell and from one face to the next.
            for q, nv in ch.tags["cuts"]:
                dist = np.abs((p[idx] - np.asarray(q, dtype=np.float64)) @ unit(np.asarray(nv, dtype=np.float64)))
                seam[idx] = np.maximum(seam[idx], np.clip(1 - dist / 0.0045, 0, 1))
        if ch.mat in PAINTED and ch.kind == "face" and big > 0.15:
            for _ in range(rng.integers(0, 4)):
                a = np.array([rng.uniform(ch.lo[0], ch.hi[0]), rng.uniform(ch.lo[1], ch.hi[1])])
                ang = rng.uniform(0, np.pi)
                L = rng.uniform(0.05, 0.25)
                e = np.array([math.cos(ang), math.sin(ang)])
                t = np.clip((uv - a) @ e, 0, L)
                dist = np.linalg.norm(uv - (a + t[:, None] * e), axis=1)
                scratch[idx] = np.maximum(scratch[idx], dist < 0.0016)
        if "bore" in ch.tags:
            r = np.linalg.norm(uv, axis=1)
            rb = ch.tags["bore"]
            inner = r < rb
            col[idx[inner]] = lin(6, 6, 6)
            rough[idx[inner]], metal[idx[inner]] = 0.95, 0.0
            near = (r >= rb) & (r < rb * 1.8)
            col[idx[near]] = col[idx[near]] * 0.45
        if "boltcircle" in ch.tags:
            rad, count_b = ch.tags["boltcircle"]
            ang = np.arctan2(uv[:, 1], uv[:, 0])
            j = np.round(ang / (2 * np.pi / count_b))
            ca = j * 2 * np.pi / count_b
            r = np.hypot(uv[:, 0] - rad * np.cos(ca), uv[:, 1] - rad * np.sin(ca))
            head = r < 0.013
            bolt[idx[head]] = 1
            bolt_shade[idx[head]] = np.clip((uv[head, 1] - rad * np.sin(ca[head])) / 0.013 * 0.5, -1, 1)
        if "stencil" in ch.tags or "emblem" in ch.tags:
            marks[k] = idx

    # Hazard stripes, square to a fixed direction in space so they run on across bevels.
    hz_charts = np.array([bool(ch.tags.get("hazard")) for ch in charts])
    hz = hz_charts[C]
    if hz.any():
        band = np.mod(p[hz] @ np.array([1.0, 1.15, 0.85]) / 0.09, 1.0) < 0.5
        col[hz] = np.where(band[:, None], YELLOW, BLACK)
        rough[hz] = 0.55

    # Stencilled numbers and marks, drawn in each face's own layout.
    if marks:
        for colour_key in ("light", "dark", "yellow"):
            img = Image.new("L", (size, size), 0)
            dr = ImageDraw.Draw(img)
            used = False
            for k, idx in marks.items():
                ch = charts[k]
                c0, uax, vax = ch.frame

                def to_px(u, v):
                    return (ch.ox + (u - ch.lo[0]) * dens, ch.oy + (ch.hi[1] - v) * dens)

                for spec in ch.tags.get("stencil", []):
                    if spec.get("colour", "light") != colour_key:
                        continue
                    at = np.asarray(spec["at"]) - c0
                    cu, cv = at @ uax, at @ vax
                    for (u0, v0, u1, v1) in stencil_rects(spec["text"], cu, cv, spec["h"], spec.get("aspect", 0.75)):
                        (x0, y0), (x1, y1) = to_px(u0, v1), to_px(u1, v0)
                        dr.rectangle([x0, y0, max(x0, x1 - 1), max(y0, y1 - 1)], fill=255)
                    used = True
                spec = ch.tags.get("emblem")
                if spec and spec.get("colour", "light") == colour_key:
                    at = np.asarray(spec["at"]) - c0
                    cu, cv, R = at @ uax, at @ vax, spec["r"]
                    (x0, y0), (x1, y1) = to_px(cu - R, cv + R), to_px(cu + R, cv - R)
                    dr.ellipse([x0, y0, x1, y1], outline=255, width=max(2, int(R * 0.16 * dens)))
                    tri = [to_px(cu, cv + R * 0.62), to_px(cu + R * 0.55, cv - R * 0.45), to_px(cu, cv - R * 0.12),
                           to_px(cu - R * 0.55, cv - R * 0.45)]
                    dr.polygon(tri, fill=255)
                    used = True
            if not used:
                continue
            mask = np.asarray(img.filter(ImageFilter.GaussianBlur(0.6)), dtype=np.float64)[rows, cols] / 255.0
            allowed = np.zeros(count, bool)
            for idx in marks.values():
                allowed[idx] = True
            mask *= allowed
            # Worn stencil paint: thinned in patches.
            mask *= np.clip(0.75 + 0.5 * fbm(p, 9, 2, seed + 40), 0, 1)
            target = {"light": STENCIL, "dark": BLACK, "yellow": YELLOW}[colour_key]
            col = col * (1 - mask[:, None]) + target * mask[:, None]

    # Seams: a dark gap with a little shadow beside it.
    col *= (1 - 0.75 * seam)[:, None]

    # Chipped edges down to primer and bare steel; chamfers wear most.
    chip = fbm(p, 22, 3, seed + 5)
    near = np.clip(1 - edge_d / 0.03, 0, 1)
    wear = np.where(kind == "edge", 0.38 + 0.3 * chip, np.where(kind == "corner", 0.55 + 0.3 * chip, near * (0.4 + 0.45 * chip)))
    wear += 0.25 * np.clip(fbm(p, 6, 2, seed + 6), 0, 1) * near
    wear *= WEAR
    paintlike = painted | hz
    primer = paintlike & (wear > 0.5)
    bare = paintlike & ((wear > 0.62) | (scratch > 0))
    col[primer] = PRIMER * (1 + 0.1 * grain[primer])[:, None]
    rough[primer] = 0.7
    col[bare] = BARE * (1 + 0.12 * broad[bare] + 0.05 * grain[bare])[:, None]
    rough[bare] = 0.3 + 0.08 * grain[bare]
    metal[bare] = 0.95
    # Unpainted structure polishes where it rubs.
    rub = is_frame & (wear > 0.55)
    col[rub] = col[rub] * 0.6 + lin(118, 118, 116) * 0.4
    rough[rub] -= 0.12
    # Paint thins and lightens a little toward every edge.
    col[painted & ~bare] *= (1 + 0.12 * near[painted & ~bare])[:, None]

    # Bolts: a domed head lit from above, a dark ring round it.
    head = bolt > 0
    col[head] = col[head] * 0.85 * (1 + 0.45 * bolt_shade[head])[:, None]
    rough[head] = 0.45
    ring = (~head) & (bolt_shade < 0)
    col[ring] *= (1 + 0.6 * bolt_shade[ring])[:, None]

    # Glass: smudges and a dusty lower edge in the roughness; chrome: faint water marks.
    rough[is_glass] = 0.04 + 0.12 * np.clip(fbm(p[is_glass], 14, 2, seed + 7), 0, 1)
    rough[is_chrome] = 0.08 + 0.08 * np.clip(fbm(p[is_chrome], 30, 2, seed + 8), 0, 1)

    # Grime: dark in crevices, streaks running down the upright faces, dust low down and on what faces up.
    occl = 1 - ao
    col = col * (0.55 + 0.45 * ao)[:, None]
    col = col * (1 - 0.35 * occl[:, None]) + GRIME * (0.35 * occl[:, None])
    upright = np.clip(1 - np.abs(n[:, 1]) * 1.4, 0, 1)
    streak = np.clip((vnoise(p, (34, 1.6, 34), seed + 9) - 0.55) * 2.6, 0, 1) * np.clip(0.5 + fbm(p, 3, 2, seed + 10), 0, 1)
    sk = (streak * upright * 0.45)[:, None] * (~is_glass)[:, None]
    col = col * (1 - sk) + GRIME * sk
    world_y = p[:, 1] + ground
    dust = np.clip(1 - world_y / 1.2, 0, 1) ** 1.6 * np.clip(0.55 + 0.5 * fbm(p, 4, 3, seed + 11), 0, 1)
    dust += 0.12 * np.clip(n[:, 1], 0, 1) * np.clip(0.5 + fbm(p, 7, 2, seed + 12), 0, 1)
    dust = np.clip(dust, 0, 0.6) * (~is_chrome)
    col = col * (1 - 0.5 * dust[:, None]) + DUST * (0.5 * dust[:, None])
    rough = rough * (1 - dust) + 0.9 * dust

    def full(values, fill):
        out = np.empty((size, size) + values.shape[1:], np.float32)
        out[...] = fill
        out[rows, cols] = values
        return out

    return full(col, 0.0), full(np.clip(rough, 0.03, 1), 0.6), full(np.clip(metal, 0, 1), 0.0), full(ao, 1.0), covered


def dilate(arrays, covered, steps=PAD + 3):
    """Spreads each patch's edge texels outward into the gaps, so filtering at a patch's edge stays in its colour."""
    have = covered.astype(np.float32)
    arrays = [a.copy() for a in arrays]
    for _ in range(steps):
        acc = [np.zeros_like(a) for a in arrays]
        wsum = np.zeros_like(have)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                w = np.roll(np.roll(have, dy, 0), dx, 1)
                wsum += w
                for a, s in zip(arrays, acc):
                    sh = np.roll(np.roll(a, dy, 0), dx, 1)
                    s += sh * (w if a.ndim == 2 else w[..., None])
        new = (have == 0) & (wsum > 0)
        for a, s in zip(arrays, acc):
            a[new] = s[new] / (wsum[new] if a.ndim == 2 else wsum[new][:, None])
        have[new] = 1
    return arrays


# MARK: glow
#
# The cab's displays and lamps draw their own light. A chart tagged "glow" carries where its picture sits in space (a
# centre `c`, unit axes `r` across and `u` up, half sizes `w` and `h`), what it shows (`kind`) and in what colour; the
# picture is drawn in those coordinates, so it reads the right way up whatever the atlas did to the chart.

GLOW_STRENGTH = 2.2
PHOSPHOR = np.array([0.22, 1.0, 0.42])
AMBER = np.array([1.0, 0.58, 0.1])
CYAN = np.array([0.3, 0.82, 1.0])
ALARM = np.array([1.0, 0.12, 0.06])
WHITE = np.array([0.85, 0.9, 0.85])


def _line(d, w):
    return np.clip(1 - np.abs(d) / w, 0, 1)


def _screen(kind, s, t, aspect, seed, ink):
    """One display's picture over (s, t), each 0 to 1 across and up; `aspect` its width over height."""
    rng = np.random.default_rng(seed)
    x, y = (s - 0.5) * aspect, t - 0.5
    lit = np.zeros(len(s))
    dim = 0.05 + 0.02 * (np.floor(t * 120) % 2)                       # the dark glass, faint scan lines
    # A frame just inside the edge, and the soft keys' labels along both sides, as short bars.
    edge = np.minimum(np.minimum(s, 1 - s) * aspect, np.minimum(t, 1 - t))
    lit = np.maximum(lit, 0.5 * _line(edge - 0.045, 0.006))
    for side in (0.08, 0.92):
        for k in range(5):
            tc = 0.18 + 0.16 * k
            bar = (np.abs(s - side) * aspect < 0.035 * (0.6 + 0.4 * rng.random())) & (np.abs(t - tc) < 0.018)
            lit = np.maximum(lit, 0.75 * bar)
    inner = (s > 0.15) & (s < 0.85) & (t > 0.08) & (t < 0.92)
    if kind == "radar":
        cx, cy = 0.0, -0.4
        dx, dy = x - cx, y - cy
        r = np.hypot(dx, dy)
        ang = np.arctan2(dx, dy)
        fan = (np.abs(ang) < 1.05) & (r < 0.86)
        for R in (0.28, 0.56, 0.84):
            lit = np.maximum(lit, 0.55 * _line(r - R, 0.006) * fan)
        for A in np.radians([-60, -30, 0, 30, 60]):
            lit = np.maximum(lit, 0.3 * _line(r * np.sin(ang - A), 0.004) * fan)
        sweep = 0.35
        behind = np.mod(sweep - ang, 2 * np.pi)
        lit = np.maximum(lit, 0.45 * np.exp(-behind * 3.5) * fan)
        for _ in range(6):
            br, ba = rng.uniform(0.2, 0.8), rng.uniform(-0.9, 0.9)
            bx, by = cx + br * np.sin(ba), cy + br * np.cos(ba)
            lit = np.maximum(lit, np.exp(-((x - bx) ** 2 + (y - by) ** 2) / 0.0004))
    elif kind == "status":
        # Lines of readouts on the left, as blocks of characters; bar gauges on the right.
        for j in range(9):
            tc = 0.84 - 0.083 * j
            row = np.abs(t - tc) < 0.022
            cell = np.floor((s - 0.17) * 46)
            n = rng.integers(6, 15)
            on = (cell >= 0) & (cell < n) & (np.mod(cell, 6) != 5)
            jitter = rng.random(64) > 0.12
            on &= jitter[np.clip(cell, 0, 63).astype(int)]
            lit = np.maximum(lit, 0.85 * (row & on & ((s - 0.17) * 46 % 1 < 0.78)))
        for k in range(4):
            sc = 0.6 + 0.075 * k
            hgt = rng.uniform(0.3, 0.8)
            box = (np.abs(s - sc) < 0.022) & (t > 0.12) & (t < 0.12 + 0.72 * hgt)
            out = (np.abs(s - sc) < 0.026) & (t > 0.1) & (t < 0.86) & ~((np.abs(s - sc) < 0.02) & (t > 0.11) & (t < 0.85))
            lit = np.maximum(lit, np.maximum(0.9 * box, 0.4 * out))
    elif kind == "map":
        v = np.sin(9 * x + 2.2 * np.sin(5 * y + seed)) + np.cos(7 * y - 1.7 * np.sin(4 * x))
        lit = np.maximum(lit, 0.32 * _line(np.mod(v * 2.5, 1) - 0.5, 0.06) * inner)
        grid = np.minimum(np.abs(np.mod(x * 8, 1) - 0.5), np.abs(np.mod(y * 8, 1) - 0.5))
        lit = np.maximum(lit, 0.18 * (grid > 0.47) * inner)
        pts = [(-0.5, -0.35), (-0.15, -0.1), (0.1, 0.05), (0.4, 0.3)]
        for (ax, ay), (bx, by) in zip(pts[:-1], pts[1:]):
            e = np.array([bx - ax, by - ay])
            L = np.hypot(*e)
            tt = np.clip(((x - ax) * e[0] + (y - ay) * e[1]) / L ** 2, 0, 1)
            lit = np.maximum(lit, 0.9 * _line(np.hypot(x - ax - tt * e[0], y - ay - tt * e[1]), 0.008))
        tri = (y > -0.06) & (y < 0.06) & (np.abs(x) < (0.06 - y) * 0.5)
        lit = np.maximum(lit, 1.0 * tri)
    elif kind == "attitude":
        roll = 0.12
        h = y * np.cos(roll) - x * np.sin(roll)
        sky = (h > 0) & inner
        base = np.where(sky, 0.14, 0.07)[:, None] * np.where(sky[:, None], CYAN, AMBER)
        lit = np.maximum(lit, 1.0 * _line(h, 0.006) * inner)
        for k in (-2, -1, 1, 2):
            rung = _line(h - 0.1 * k, 0.004) * (np.abs(x * np.cos(roll) + y * np.sin(roll)) < 0.12) * inner
            lit = np.maximum(lit, 0.7 * rung)
        cross = (_line(y, 0.006) * (np.abs(x) < 0.16) * (np.abs(x) > 0.05)) + _line(np.hypot(x, y) - 0.02, 0.005)
        out = np.clip(dim + lit, 0, 1)[:, None] * ink[None] + base
        return np.maximum(out, np.clip(cross, 0, 1)[:, None] * AMBER[None])
    elif kind == "engine":
        for k, cx in enumerate((-0.27, 0.27)):
            dx, dy = x - cx, y + 0.05
            r, ang = np.hypot(dx, dy), np.arctan2(dx, dy)
            arc = _line(r - 0.2, 0.008) * (np.abs(ang) < 2.2)
            ticks = _line(r - 0.17, 0.03) * (np.abs(np.mod(ang * 6 / np.pi, 1) - 0.5) > 0.42) * (np.abs(ang) < 2.2)
            a0 = -2.2 + 4.4 * (0.55 + 0.2 * k)
            needle = _line(r * np.sin(ang - a0), 0.007) * (r < 0.19) * (np.cos(ang - a0) > 0)
            lit = np.maximum.reduce([lit, 0.8 * arc, 0.6 * ticks, 1.0 * needle])
        bar = (np.abs(y + 0.36) < 0.03) & (np.abs(x) < 0.45) & (x < -0.45 + 0.9 * 0.62)
        lit = np.maximum(lit, 0.8 * bar)
    return np.clip(dim + lit, 0, 1.2)[:, None] * ink[None]


def _dial(s, t, seed, ink):
    rng = np.random.default_rng(seed)
    x, y = s - 0.5, t - 0.5
    r, ang = np.hypot(x, y), np.arctan2(x, y)
    face = r < 0.5
    ticks = (np.abs(np.mod(ang * 12 / np.pi, 1) - 0.5) > 0.4) & (r > 0.36) & (r < 0.45) & (np.abs(ang) < 2.4)
    a0 = rng.uniform(-1.8, 1.8)
    needle = _line(r * np.sin(ang - a0), 0.02) * (r < 0.42) * (np.cos(ang - a0) > 0)
    hub = r < 0.06
    lit = np.maximum.reduce([0.08 * face, 0.8 * ticks, 1.0 * needle, 0.6 * hub])
    return lit[:, None] * ink[None]


def glow_map(mesh, maps):
    """The light of every chart tagged "glow", over the atlas; None if none."""
    cid, pos = maps[0], maps[1]
    if not any("glow" in ch.tags for ch in mesh.charts):
        return None
    out = np.zeros(cid.shape + (3,), np.float64)
    for k, ch in enumerate(mesh.charts):
        g = ch.tags.get("glow")
        if not g:
            continue
        sel = cid == k
        if not sel.any():
            continue
        P = pos[sel].astype(np.float64) - np.asarray(g["c"], dtype=np.float64)
        s = (P @ np.asarray(g["r"])) / g["w"] * 0.5 + 0.5
        t = (P @ np.asarray(g["u"])) / g["h"] * 0.5 + 0.5
        ink = np.asarray(g.get("ink", PHOSPHOR), dtype=np.float64)
        kind = g["kind"]
        if kind == "lamp":
            r = np.hypot(s - 0.5, t - 0.5)
            out[sel] = (g.get("level", 1.0) * (0.75 + 0.25 * np.clip(1 - 2 * r, 0, 1)))[:, None] * ink[None]
        elif kind == "dial":
            out[sel] = _dial(s, t, g.get("seed", 0), ink)
        else:
            out[sel] = _screen(kind, s, t, g["w"] / g["h"], g.get("seed", 0), ink)
    return out


def write(name, mesh, size, ground, seed):
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = layout(mesh, size)
    maps = raster_uv(mesh, size)
    col, rough, metal, ao, covered = paint(mesh, size, dens, maps, ground, seed)
    glow = glow_map(mesh, maps)
    col, rough, metal, ao = dilate([col, rough, metal, ao], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)

    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idx = np.concatenate([ch.tris + offsets[k] for k, ch in enumerate(mesh.charts)]).astype(np.uint32).reshape(-1)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_mech.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                              "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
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
    if glow is not None:
        # Displays and lamps: glTF's emissive texture, times KHR_materials_emissive_strength, which the engine adds on
        # top of the lit colour.
        Image.fromarray((np.clip(glow, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_emissive.png"))
        g["materials"][0].update({"emissiveTexture": {"index": 2}, "emissiveFactor": [1.0, 1.0, 1.0],
                                  "extensions": {"KHR_materials_emissive_strength": {"emissiveStrength": GLOW_STRENGTH}}})
        g["textures"].append({"source": 2})
        g["images"].append({"uri": name + "_emissive.png"})
        g["extensionsUsed"] = ["KHR_materials_emissive_strength"]
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    # Where the loader will put the pivot: it moves the model's XZ middle to the origin and its lowest point to y = 0,
    # working in 32-bit floats from the vertices as written.
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    pivot = [float(-(lo[0] + hi[0]) * half), float(-lo[1]), float(-(lo[2] + hi[2]) * half)]
    print("%-18s %5d triangles, %3.0f x %3.0f x %3.0f cm, %d px atlas at %.0f texels/m" %
          (name, len(idx) // 3, *((hi - lo) * 100), size, dens), flush=True)
    return pivot, len(idx) // 3


# MARK: the parts

def r3(v, digits=4):
    return [round(float(x), digits) + 0.0 for x in v]


def shift(mesh, d):
    """Moves a part built where it sits on the torso to its own joint (`d` the joint, taken off): the canopy and what
    hangs on it are built in the torso's frame, where they are easiest to fit, and turn about the hinge."""
    d = np.asarray(d, dtype=np.float64)
    for ch in mesh.charts:
        ch.pos = ch.pos - d
        if ch.frame is not None:
            c, u, v = ch.frame
            ch.frame = (c - d, u, v)
        for k in ("stencil",):
            for t in ch.tags.get(k, []):
                t["at"] = tuple(np.asarray(t["at"]) - d)
        if "emblem" in ch.tags:
            ch.tags["emblem"] = dict(ch.tags["emblem"], at=tuple(np.asarray(ch.tags["emblem"]["at"]) - d))
        if "glow" in ch.tags:
            ch.tags["glow"] = dict(ch.tags["glow"], c=np.asarray(ch.tags["glow"]["c"]) - d)
    return mesh


# The cab and its visor (`torso`, `canopy`, `Docs/COCKPIT-ENTRY.md`). The front of the cab is raked back from the
# chest's top edge (y 1.22, z -0.9) to the roof's (y 1.86, z -0.56); the visor fills it but for a fixed strip along
# the sill and down each side, and turns up and out about a hinge under the roof's front edge, pushed by a ram either
# side inside the cab.
RAKE_UP = unit((0, 0.64, 0.34))
RAKE_OUT = unit((0, 0.34, -0.64))
RAKE_BASE = np.array([0.0, 1.22, -0.9])
RAKE_LEN = math.hypot(0.64, 0.34)
HINGE = np.array([0.0, 1.875, -0.535])
CANOPY_X = 0.765
CANOPY_F0 = 0.12
RAM_BASE = np.array([0.69, 1.28, -0.3])
RAM_LUG = (0.69, 0.65, -0.06)
SEAT_EYE = np.array([0.0, 1.55, -0.36])
# The visor's two mullions, from the middle (x of their inner and outer edges): thin, and out past the pilot's straight
# ahead, so the middle pane is wide.
MULLION = (0.325, 0.345)
# The hand under the gun arm's front collar (`arm_gun`, `hand`, `finger`) that lifts the pilot in: the pin it hangs
# from, in the arm's frame; where a pilot's chest is held in it, from that pin; its fingers' hinges.
GRAB = np.array([0.42, -0.85, -0.92])
HAND_CHEST = np.array([0.0, -0.27, 0.0])
FINGER_R = [np.array([0.13, -0.2, 0.08]), np.array([0.13, -0.38, 0.08])]
THUMB = np.array([-0.13, -0.29, 0.08])


def on_rake(x, f, lift=0.0):
    """A point on the cab's raked front: `x` across, `f` of the way up it, `lift` out of it."""
    return RAKE_BASE + RAKE_UP * (f * RAKE_LEN) + np.array([x, 0.0, 0.0]) + RAKE_OUT * lift


def front_half(f):
    """How wide the cab's front is, each side of the middle, `f` of the way up the rake."""
    return 0.98 - 0.14 * f


def pelvis():
    m = Mesh()
    # The hip block: wider at the top, where the waist bearing sits.
    taper(m, "y", -0.36, 0.18, (-0.2, 0.2, -0.27, 0.3), (-0.34, 0.34, -0.4, 0.42), "paint2", bevel=0.035)
    taper(m, "y", -0.44, -0.35, (-0.13, 0.13, -0.2, 0.22), (-0.19, 0.19, -0.26, 0.28), "frame", bevel=0.02)
    # Hip axles out to the thighs' knuckles, each with a flanged housing.
    for s in (-1, 1):
        lathe(m, (s * 0.1, 0, 0), (s, 0, 0), [(0, 0.2), (0.13, 0.2), (0.13, 0.235), (0.17, 0.235), (0.17, 0.15), (0.185, 0.15)],
              "frame", 20, cap_tags={"boltcircle": (0.105, 8)})
    # The waist bearing the torso turns on: a broad cone, a chrome race and the turntable.
    lathe(m, (0, 0.15, 0), (0, 1, 0), [(0, 0.32), (0.06, 0.46), (0.13, 0.46), (0.13, 0.43), (0.16, 0.43), (0.16, 0.44), (0.2, 0.44)],
          ["frame", "frame", "frame", "chrome", "chrome", "frame"], 28)
    # Armour skirts hanging in front and behind, a hazard band along the front one's lower edge.
    for s, tag in ((-1, {"hazard": True}), (1, {})):
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            x = (0.28 if iy else 0.24) * (1 if ix else -1)
            y = 0.1 if iy else -0.48
            z = s * ((0.45 if iy else 0.6) + (0.09 if (iz == (s > 0)) else 0))
            cs.append((x, y, z))
        hexa(m, cs, "paint", bevel=0.025, face_tags={"-y": tag})
        # The block it hangs from, and a hinge bar along its top.
        box(m, -0.22, 0.22, 0.02, 0.17, s * 0.34, s * 0.47, "frame", bevel=0.02)
        cylinder(m, (-0.26, 0.11, s * 0.5), (0.26, 0.11, s * 0.5), 0.04, "frame", 12)
    points = {"hipL": [-0.55, 0, 0], "hipR": [0.55, 0, 0], "waist": [0, 0.35, 0]}
    return m, points


def torso():
    m = Mesh()
    side_mark = lambda s: {"stencil": [{"text": "27", "at": (s * 1.12, 0.98, 0.6), "h": 0.26, "aspect": 0.62}]}
    # The keel below the chest, narrowing down to the waist bearing.
    hull(m, 0.07, 0.76, (0.45, 0.52, -0.46, 0.48), (0.92, 1.02, -0.84, 0.76), "paint2", bevel=0.035)
    lathe(m, (0, 0, 0), (0, 1, 0), [(0, 0.36), (0.08, 0.36), (0.08, 0.3), (0.12, 0.3)], "frame", 24, caps=(True))
    # The chest: a straight box, the number on its flanks behind the shoulder sockets.
    hull(m, 0.76, 1.22, (0.98, 1.12, -0.9, 0.8), (0.98, 1.12, -0.9, 0.8), "paint", bevel=0.04,
         face_tags={"+x": side_mark(1), "-x": side_mark(-1)})
    # The cab: walls each side and behind, the roof block over it and its front open for the visor (`canopy`).
    for sx in (-1, 1):
        q = [(sx * 0.98, 1.22, -0.9), (sx * 1.12, 1.22, 0.8), (sx * 1.02, 1.86, 0.76), (sx * 0.84, 1.86, -0.56)]
        slab(m, q, 0.06, "paint", (-sx, 0, 0), bevel=0.02)
    slab(m, [(-1.12, 1.22, 0.8), (1.12, 1.22, 0.8), (1.02, 1.86, 0.76), (-1.02, 1.86, 0.76)], 0.06, "paint", (0, 0, -1), bevel=0.02)
    hull(m, 1.86, 1.97, (0.84, 1.02, -0.56, 0.76), (0.78, 0.95, -0.49, 0.7), "paint2", bevel=0.03)
    # What stays of the raked front: a strip down each side of the visor, and the sill across under it, striped.
    for sx in (-1, 1):
        q = [on_rake(sx * CANOPY_X, 0), on_rake(sx * front_half(0), 0), on_rake(sx * front_half(1), 1), on_rake(sx * CANOPY_X, 1)]
        slab(m, q, 0.07, "paint", -RAKE_OUT, bevel=0.012)
        c = on_rake(sx * 0.875, 0.45, 0.05)
        obox(m, c, ((1, 0, 0), RAKE_UP, RAKE_OUT), (0.05, 0.08, 0.05), "frame", bevel=0.012)
        lathe(m, c + RAKE_OUT * 0.05, RAKE_OUT, [(0, 0.04), (0.012, 0.04)], "lens", 14)
    w0, w1 = front_half(0), front_half(CANOPY_F0)
    slab(m, [on_rake(-w0, 0), on_rake(w0, 0), on_rake(w1, CANOPY_F0), on_rake(-w1, CANOPY_F0)], 0.09, "paint2", -RAKE_OUT, bevel=0.01,
         tags={"hazard": True})
    # The sill's tread, where the pilot steps over: a chequered steel plate on its top, and the two latches the
    # visor's tongues drop into, each with its bolt.
    box(m, -0.62, 0.62, 1.22, 1.245, -0.86, -0.74, "frame", bevel=0.006)
    for x in (-0.45, 0.45):
        box(m, x - 0.05, x + 0.05, 1.22, 1.29, -0.8, -0.72, "frame", bevel=0.01)
        cylinder(m, (x - 0.06, 1.265, -0.76), (x + 0.06, 1.265, -0.76), 0.016, "chrome", 10)
    # The hinge's fixed knuckles under the roof's front edge, and its pin.
    for x0, x1 in ((-0.74, -0.5), (-0.12, 0.12), (0.5, 0.74)):
        cylinder(m, HINGE + (x0, 0, 0), HINGE + (x1, 0, 0), 0.03, "frame", 14)
        box(m, x0 + 0.02, x1 - 0.02, HINGE[1] - 0.01, HINGE[1] + 0.03, HINGE[2] + 0.0, HINGE[2] + 0.12, "frame", bevel=0.008)
    cylinder(m, HINGE + (-0.77, 0, 0), HINGE + (0.77, 0, 0), 0.012, "chrome", 10)

    # Inside (`cockpit`, `dash` have the rest, at a finer texture): the floor plate, and the visor rams' mountings,
    # each fed by a hose from the back wall.
    box(m, -0.9, 0.9, 1.22, 1.235, -0.74, 0.72, "frame", bevel=0.004)
    for sx in (-1, 1):
        b = RAM_BASE * (sx, 1, 1)
        box(m, b[0] - 0.05, b[0] + 0.05, 1.235, b[1] - 0.01, b[2] - 0.06, b[2] + 0.06, "frame", bevel=0.01)
        for dx in (-0.035, 0.035):
            box(m, b[0] + dx - 0.008, b[0] + dx + 0.008, b[1] - 0.04, b[1] + 0.04, b[2] - 0.035, b[2] + 0.035, "frame", bevel=0.004)
        cylinder(m, b + (-0.045, 0, 0), b + (0.045, 0, 0), 0.012, "chrome", 8)
        cylinder(m, b + (0, -0.02, 0.05), (b[0], 1.25, 0.72), 0.012, "rubber", 8)
    # Front glacis plates on the chest, a hazard band under them, a number and the unit's badge.
    for s in (-1, 1):
        tags = {"stencil": [{"text": "27", "at": (-0.5, 0.97, -0.96), "h": 0.2, "aspect": 0.62}]} if s < 0 else \
            {"emblem": {"at": (0.5, 0.97, -0.96), "r": 0.12}}
        taper(m, "z", -0.9, -0.96, (s * 0.06, s * 0.9, 0.8, 1.17), (s * 0.08, s * 0.87, 0.83, 1.14), "paint", bevel=0.015,
              face_tags={"-z": tags})
    box(m, -0.92, 0.92, 0.765, 0.8, -0.95, -0.88, "paint", bevel=0.008, tags={"hazard": True})
    # Chest vents low on either side of the keel's front.
    keel_out, keel_up = unit((0, -0.38, -0.69)), unit((0, 0.69, -0.38))
    for s in (-1, 1):
        vent(m, (s * 0.45, 0.45, -0.669), (1, 0, 0), keel_up, keel_out, 0.42, 0.26, 4)
    # Shoulder sockets: the arms' bearings in the flanks.
    for s in (-1, 1):
        lathe(m, (s * 0.98, 1.35, 0), (s, 0, 0), [(0, 0.44), (0.17, 0.44), (0.17, 0.37), (0.27, 0.37)], ["paint2", "frame", "frame"], 28,
              cap_tags={"boltcircle": (0.3, 10)})
        # An armour cowl over each socket.
        taper(m, "y", 1.79, 1.92, (s * 0.95, s * 1.2, -0.42, 0.42), (s * 0.95, s * 1.12, -0.34, 0.36), "paint2", bevel=0.02)
    # Rungs up the back, beside the jet pack, to the roof hatch.
    for y in (0.95, 1.25, 1.55):
        z = 0.8 if y < 1.22 else 0.8 - 0.04 * (y - 1.22) / 0.64
        for x in (-1.0, -0.86):
            box(m, x - 0.012, x + 0.012, y - 0.012, y + 0.012, z - 0.01, z + 0.07, "chrome", bevel=0.004)
        box(m, -1.012, -0.848, y - 0.013, y + 0.013, z + 0.055, z + 0.08, "chrome", bevel=0.005)
    # The roof: a raised hatch with its hinge and grab handles, a sensor head, an aerial.
    box(m, -0.44, 0.44, 1.96, 2.0, -0.02, 0.58, "paint", bevel=0.012,
        face_tags={"+y": {"stencil": [{"text": "NO STEP", "at": (0, 2.0, 0.1), "h": 0.06, "aspect": 0.7, "colour": "yellow"}]}})
    cylinder(m, (-0.38, 1.985, 0.62), (0.38, 1.985, 0.62), 0.03, "frame", 12)
    for s in (-1, 1):
        for x in (s * 0.32, s * 0.18):
            box(m, x - 0.012, x + 0.012, 1.99, 2.04, 0.32, 0.345, "chrome", bevel=0.004)
        box(m, s * 0.18, s * 0.32, 2.03, 2.05, 0.32, 0.345, "chrome", bevel=0.004)
    box(m, -0.2, 0.2, 1.96, 2.1, -0.44, -0.2, "frame", bevel=0.02)
    for x in (-0.1, 0.1):
        lathe(m, (x, 2.03, -0.44), (0, 0, -1), [(0, 0.035), (0.03, 0.035), (0.03, 0.028), (0.035, 0.028)], ["frame", "frame", "lens"], 14)
    lathe(m, (-0.8, 1.96, 0.55), (0, 1, 0), [(0, 0.05), (0.06, 0.05), (0.06, 0.012), (0.75, 0.008)], "frame", 8)
    # The jet pack on the back: a tapered block, louvres on its back, two nozzles angled down and back.
    taper(m, "z", 0.76, 1.2, (-0.8, 0.8, 0.42, 1.74), (-0.7, 0.7, 0.52, 1.66), "paint", bevel=0.035)
    for s in (-1, 1):
        vent(m, (s * 0.33, 1.3, 1.2), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.5, 0.5, 6)
    nozzle_dir = unit((0, -0.55, 1))
    exits = []
    for s in (-1, 1):
        p0 = np.array([s * 0.4, 0.66, 1.08])
        lathe(m, p0, nozzle_dir, [(0, 0.16), (0.08, 0.17), (0.08, 0.2), (0.32, 0.23), (0.32, 0.2), (0.12, 0.14), (0.12, 0.0)],
              ["frame", "frame", "gunmetal", "gunmetal", "dark", "dark"], 20, caps=False)
        exits.append(p0 + nozzle_dir * 0.32)
        # A collar where each nozzle leaves the pack.
        lathe(m, p0 - nozzle_dir * 0.08, nozzle_dir, [(0, 0.22), (0.1, 0.22)], "frame", 20)
    # Side vents on the pack's flanks.
    for s in (-1, 1):
        vent(m, (s * 0.76, 1.05, 0.98), (0, 0, -s), (0, 1, 0), (s, 0, 0), 0.3, 0.42, 5)
    back = (exits[0] + exits[1]) / 2
    points = {"shoulderL": [-1.25, 1.35, 0], "shoulderR": [1.25, 1.35, 0], "eye": r3(SEAT_EYE), "back": r3(back),
              "hinge": r3(HINGE), "ramR": r3(RAM_BASE), "ramL": r3(RAM_BASE * (-1, 1, 1))}
    return m, points


def canopy():
    """The visor: built where it sits closed, then moved to turn about its hinge."""
    m = Mesh()
    f0, f1 = 0.2, 0.84
    x = CANOPY_X
    # Its frame: a rim round it, two mullions between the panes, its lower bar with the latch tongues behind it.
    bars = [(-x, -0.66, CANOPY_F0, 1.0), (0.66, x, CANOPY_F0, 1.0), (-MULLION[1], -MULLION[0], f0, f1), (MULLION[0], MULLION[1], f0, f1),
            (-0.66, 0.66, CANOPY_F0, f0)]
    for x0, x1, g0, g1 in bars:
        slab(m, [on_rake(x0, g0), on_rake(x1, g0), on_rake(x1, g1), on_rake(x0, g1)], 0.055, "frame", RAKE_OUT, bevel=0.012,
             tags={"bolts": False})
    # The rim's inner lip, the seal it closes onto.
    for x0, x1, g0, g1 in ((-x, x, CANOPY_F0, CANOPY_F0 + 0.04), (-x, -x + 0.05, CANOPY_F0, 1.0), (x - 0.05, x, CANOPY_F0, 1.0)):
        slab(m, [on_rake(x0, g0), on_rake(x1, g0), on_rake(x1, g1), on_rake(x0, g1)], 0.03, "rubber", -RAKE_OUT, bevel=0.006)
    for xt in (-0.45, 0.45):
        obox(m, on_rake(xt, CANOPY_F0 + 0.02, -0.05), ((1, 0, 0), RAKE_UP, RAKE_OUT), (0.03, 0.03, 0.03), "chrome", bevel=0.008)
    # A brow over the glass, up to the hinge, and its knuckles between the roof's.
    slab(m, [on_rake(-x, f1), on_rake(x, f1), on_rake(x - 0.02, 1.0), on_rake(-x + 0.02, 1.0)], 0.07, "paint2", RAKE_OUT, bevel=0.02)
    for x0, x1 in ((-0.48, -0.14), (0.14, 0.48)):
        cylinder(m, HINGE + (x0, 0, 0), HINGE + (x1, 0, 0), 0.03, "frame", 14)
        top = on_rake((x0 + x1) / 2, 0.96, 0.05)
        obox(m, (HINGE + top) / 2 + (0, 0, 0), ((1, 0, 0), unit(HINGE - top), RAKE_OUT), ((x1 - x0) / 2 - 0.02, np.linalg.norm(HINGE - top) / 2 + 0.02, 0.022),
             "frame", bevel=0.008)
    # A lug behind each side of the rim for a ram's rod, braced to the rim.
    for sx in (-1, 1):
        lug = on_rake(sx * RAM_LUG[0], RAM_LUG[1], RAM_LUG[2])
        obox(m, lug, ((1, 0, 0), RAKE_UP, RAKE_OUT), (0.03, 0.05, 0.03), "frame", bevel=0.008)
        rim = on_rake(sx * 0.71, RAM_LUG[1], 0.0)
        obox(m, (lug + rim) / 2, (unit(rim - lug), RAKE_UP, np.cross(unit(rim - lug), RAKE_UP)), (np.linalg.norm(rim - lug) / 2 + 0.02, 0.06, 0.012),
             "frame", bevel=0.005)
    lugs = {"lugR": r3(on_rake(RAM_LUG[0], RAM_LUG[1], RAM_LUG[2]) - HINGE), "lugL": r3(on_rake(-RAM_LUG[0], RAM_LUG[1], RAM_LUG[2]) - HINGE)}
    return shift(m, HINGE), lugs


def canopy_glass():
    """The visor's three panes, by themselves: its pilot looks through them, so for them they are not drawn."""
    m = Mesh()
    f0, f1 = 0.2, 0.84
    for x0, x1 in [(-0.66, -MULLION[1]), (-MULLION[0], MULLION[0]), (MULLION[1], 0.66)]:
        slab(m, [on_rake(x0, f0), on_rake(x1, f0), on_rake(x1, f1), on_rake(x0, f1)], 0.02, "glass", RAKE_OUT, bevel=0.006)
    return shift(m, HINGE), {}


# MARK: the cab's inside
#
# What the pilot sees from the seat (`Docs/COCKPIT-ENTRY.md`). The instrument desk rides on the visor (`dash`): hung
# from the visor's lower bar on two brackets, it swings up and out with it, so the way in over the sill is clear, and
# docks onto two connectors in the floor as the visor shuts. The seat, the side consoles with the stick and the
# throttle, and the overhead panel stay put (`cockpit`).

def _axes_facing(n):
    """Across, up and out for a face whose outward normal is `n`, read the right way up from in front of it."""
    n = unit(n)
    up = np.array([0.0, 1.0, 0.0]) if abs(n[1]) < 0.95 else np.array([0.0, 0.0, 1.0])
    u = unit(up - n * np.dot(up, n))
    return np.cross(u, n), u, n


def _on(F, x, v, n=0.0):
    c, R, U, N = F
    return c + R * x + U * v + N * n


def _label(m, F, x, v, text, h):
    """A white stencilled label on a face, on a plate a hair proud of it."""
    c, R, U, N = F
    w = len(text) * 6 * (h / 7) * 0.75 / 2 + h * 0.4
    at = _on(F, x, v, 0.0018)
    pts = [at - R * w - U * h * 0.8, at + R * w - U * h * 0.8, at + R * w + U * h * 0.8, at - R * w + U * h * 0.8]
    polygon(m, pts, "panel", N, tags={"stencil": [{"text": text, "at": tuple(at), "h": h, "aspect": 0.75}], "bolts": False})


def _glow_quad(m, F, x, v, hw, hh, n, glow):
    c, R, U, N = F
    at = _on(F, x, v, n)
    pts = [at - R * hw - U * hh, at + R * hw - U * hh, at + R * hw + U * hh, at - R * hw + U * hh]
    polygon(m, pts, "screen", N, tags={"glow": dict(glow, c=at, r=R, u=U, w=hw, h=hh), "bolts": False})


def _mfd(m, F, x, v, hw, hh, kind, ink, seed):
    """A display in a bezel: soft keys down both sides and along the top, a rocker at each bottom corner."""
    c, R, U, N = F
    bw, bt, d = 0.024, 0.018, 0.006
    ax = (R, U, N)
    for sv in (-1, 1):
        obox(m, _on(F, x, v + sv * (hh + bt / 2), d), ax, (hw + bw, bt / 2, d), "panel", bevel=0.003)
    for sx in (-1, 1):
        obox(m, _on(F, x + sx * (hw + bw / 2), v, d), ax, (bw / 2, hh, d), "panel", bevel=0.003)
        for k in range(5):
            obox(m, _on(F, x + sx * (hw + bw / 2), v - hh * 0.72 + k * hh * 0.36, 2 * d + 0.002), ax, (0.0068, 0.0062, 0.0025),
                 "rubber", bevel=0.0015)
        cylinder(m, _on(F, x + sx * (hw + bw * 0.5), v - hh - bt / 2, 2 * d), _on(F, x + sx * (hw + bw * 0.5), v - hh - bt / 2, 2 * d + 0.008),
                 0.006, "rubber", 10)
    for k in range(4):
        obox(m, _on(F, x - hw * 0.66 + k * hw * 0.44, v + hh + bt / 2, 2 * d + 0.002), ax, (0.0075, 0.005, 0.0025), "rubber", bevel=0.0015)
    obox(m, _on(F, x, v, 0.002), ax, (hw + 0.002, hh + 0.002, 0.002), "dark", bevel=0.0005)
    _glow_quad(m, F, x, v, hw, hh, 0.0045, {"kind": kind, "ink": ink, "seed": seed})


def _dial_model(m, F, x, v, r, ink, seed):
    c, R, U, N = F
    at = _on(F, x, v)
    # Open, or its cap would close over the face (a dark disc).
    lathe(m, at, N, [(0, r + 0.006), (0.008, r + 0.006), (0.008, r + 0.001)], "frame", 20, caps=False, ref=U)
    ring = [at + N * 0.004 + R * (r * math.cos(a)) + U * (r * math.sin(a)) for a in np.linspace(0, 2 * np.pi, 20, endpoint=False)]
    polygon(m, ring, "screen", N, tags={"glow": {"kind": "dial", "c": at + N * 0.004, "r": R, "u": U, "w": r, "h": r, "ink": ink, "seed": seed},
                                        "bolts": False})


def _lamp(m, F, x, v, hw, hh, ink, level=1.0):
    obox(m, _on(F, x, v, 0.004), F[1:], (hw + 0.003, hh + 0.003, 0.004), "panel", bevel=0.0015)
    _glow_quad(m, F, x, v, hw, hh, 0.0085, {"kind": "lamp", "ink": ink, "level": level})


def _toggle(m, F, x, v, up=1, guard=False):
    c, R, U, N = F
    at = _on(F, x, v)
    lathe(m, at, N, [(0, 0.0075), (0.004, 0.0075), (0.004, 0.0045), (0.007, 0.0045)], "chrome", 6, ref=U)
    cylinder(m, at + N * 0.006, at + N * 0.028 + U * (0.009 * up), 0.0022, "chrome", 8)
    if guard:
        for sx in (-1, 1):
            obox(m, _on(F, x + sx * 0.012, v, 0.012), F[1:], (0.0015, 0.012, 0.012), "frame", bevel=0.001, tags={"hazard": True})


def _knob(m, F, x, v, r=0.013):
    at = _on(F, x, v)
    lathe(m, at, F[3], [(0, r + 0.003), (0.004, r + 0.003), (0.004, r), (0.017, r * 0.85)], "rubber", 14, ref=F[2])
    obox(m, _on(F, x, v + r * 0.5, 0.0175), F[1:], (0.0015, r * 0.45, 0.0006), "chrome", bevel=0.0003)


def _keypad(m, F, x, v, cols=3, rows=4, pitch=0.021):
    for i in range(cols):
        for j in range(rows):
            obox(m, _on(F, x + (i - (cols - 1) / 2) * pitch, v + ((rows - 1) / 2 - j) * pitch, 0.004), F[1:], (0.0085, 0.0075, 0.004),
                 "rubber", bevel=0.002)


def _strut(m, a, b, half_w, half_t, mat, side=(1.0, 0.0, 0.0)):
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    along = unit(b - a)
    s = unit(np.asarray(side) - along * np.dot(side, along))
    obox(m, (a + b) / 2, (along, s, np.cross(along, s)), (np.linalg.norm(b - a) / 2, half_w, half_t), mat, bevel=0.004)


# The desk's face, in the torso's frame with the visor shut: its top edge just under the glass's lower edge as the
# pilot sees it, its foot by the floor; it leans back to face the pilot's eye.
DESK_TOP = np.array([0.0, 1.378, -0.748])
DESK_FOOT = np.array([0.0, 1.262, -0.66])
DESK_HALF_W = 0.56


def dash():
    """The instrument desk, on the visor: built where it sits shut, then moved to turn about the visor's hinge."""
    m = Mesh()
    U = unit(DESK_TOP - DESK_FOOT)
    R = np.array([1.0, 0.0, 0.0])
    N = np.cross(R, U)
    D = (DESK_TOP + DESK_FOOT) / 2
    hh = np.linalg.norm(DESK_TOP - DESK_FOOT) / 2
    F = (D, R, U, N)
    # The desk's body and the housing behind it, hung on two brackets from the visor's lower bar.
    obox(m, D - N * 0.022, (R, U, N), (DESK_HALF_W, hh, 0.022), "panel", bevel=0.008)
    obox(m, D - N * 0.06 + U * 0.01, (R, U, N), (DESK_HALF_W - 0.03, hh * 0.85, 0.02), "frame", bevel=0.008)
    for sx in (-1, 1):
        a = D + R * (sx * 0.46) - N * 0.075 + U * 0.02
        b = on_rake(sx * 0.46, 0.15, -0.055)
        _strut(m, a, b, 0.03, 0.012, "frame", side=U)
        cylinder(m, b + R * (-0.04 * sx), b + R * (0.04 * sx), 0.014, "chrome", 10)
        # The docking connector at each end of its foot, which meets the floor's as the visor shuts.
        foot = D + R * (sx * 0.5) - U * (hh + 0.01) - N * 0.02
        obox(m, foot, (R, U, N), (0.03, 0.012, 0.02), "frame", bevel=0.004)
        for px in (-0.012, 0.0, 0.012):
            cylinder(m, foot + R * px - U * 0.01, foot + R * px - U * 0.024, 0.0035, "chrome", 6)
    # The glare shield over it, up to the visor's lower bar, with a rubber lip along its edge.
    back_y, front = DESK_TOP + U * 0.008 + N * 0.006, on_rake(0, 0.2, -0.05)
    hood = [np.array([-0.58, back_y[1], back_y[2]]), np.array([0.58, back_y[1], back_y[2]]),
            np.array([0.58, front[1], front[2]]), np.array([-0.58, front[1], front[2]])]
    slab(m, hood, 0.012, "panel", (0, 1, 0), bevel=0.004, tags={"bolts": False})
    cylinder(m, (-0.58, back_y[1] + 0.006, back_y[2]), (0.58, back_y[1] + 0.006, back_y[2]), 0.007, "rubber", 10)
    # Along the top of the face: the warning lamps, and the two master caution lamps either side.
    inks = [PHOSPHOR, PHOSPHOR, AMBER, PHOSPHOR, CYAN, PHOSPHOR, AMBER, PHOSPHOR, PHOSPHOR, ALARM]
    levels = [1, 1, 1, 0.15, 1, 1, 0.12, 1, 0.15, 0.1]
    for k, (ink, lv) in enumerate(zip(inks, levels)):
        _lamp(m, F, -0.2 + 0.0444 * k, hh - 0.013, 0.017, 0.0065, ink, lv)
    _lamp(m, F, -0.3, hh - 0.013, 0.03, 0.008, AMBER, 0.2)
    _lamp(m, F, 0.3, hh - 0.013, 0.03, 0.008, ALARM, 0.15)
    # Three displays, two pairs of dials between them.
    _mfd(m, F, 0.0, -0.014, 0.085, 0.038, "radar", PHOSPHOR, 3)
    _mfd(m, F, -0.27, -0.016, 0.072, 0.036, "attitude", PHOSPHOR, 4)
    _mfd(m, F, 0.27, -0.016, 0.072, 0.036, "map", PHOSPHOR, 5)
    for sx in (-1, 1):
        _dial_model(m, F, sx * 0.139, 0.016, 0.019, WHITE, 10 + sx)
        _dial_model(m, F, sx * 0.139, -0.035, 0.019, AMBER, 13 + sx)
    # The outer ends: arming switches under their guards on the left, a keypad and a knob on the right.
    _label(m, F, -0.47, hh - 0.014, "MASTER ARM", 0.011)
    for i, x in enumerate((-0.51, -0.47, -0.43)):
        _toggle(m, F, x, 0.02, 1, guard=True)
        _label(m, F, x, -0.004, ["GUN", "RKT", "JET"][i], 0.01)
    for i, x in enumerate((-0.51, -0.47, -0.43)):
        _toggle(m, F, x, -0.035, -1 if i == 1 else 1)
    _knob(m, F, -0.38, -0.04, 0.011)
    _label(m, F, 0.47, hh - 0.014, "DATA", 0.011)
    _keypad(m, F, 0.455, -0.012)
    _knob(m, F, 0.525, 0.03, 0.012)
    _knob(m, F, 0.525, -0.035, 0.012)
    _label(m, F, 0.0, -hh + 0.007, "27 VISOR SEALED", 0.01)
    return shift(m, HINGE), {}


def cockpit():
    """What stays in the cab: the floor, the seat, the side consoles with the stick and the throttle, the overhead."""
    m = Mesh()
    e = SEAT_EYE
    for z in np.linspace(-0.72, -0.64, 4):
        box(m, -0.26, 0.26, 1.235, 1.241, z - 0.008, z + 0.008, "rubber", bevel=0.002)
    for sx in (-1, 1):
        box(m, sx * 0.5 - 0.04, sx * 0.5 + 0.04, 1.235, 1.252, -0.72, -0.62, "frame", bevel=0.004)
    # The seat: its frame on two rails, split cushions, bolsters, a raked back in three pads, and the headrest.
    box(m, -0.15, 0.15, 1.235, 1.27, e[2] - 0.27, e[2] + 0.05, "frame", bevel=0.01)
    for sx in (-1, 1):
        cylinder(m, (sx * 0.11, 1.245, e[2] - 0.3), (sx * 0.11, 1.245, e[2] + 0.1), 0.009, "chrome", 8)
        box(m, sx * 0.128, sx * 0.158, 1.27, 1.33, e[2] - 0.25, e[2] + 0.03, "rubber", bevel=0.012)
    box(m, -0.125, 0.125, 1.27, 1.298, e[2] - 0.25, e[2] - 0.115, "rubber", bevel=0.012)
    box(m, -0.125, 0.125, 1.27, 1.296, e[2] - 0.105, e[2] + 0.035, "rubber", bevel=0.012)
    lean = unit((0, 1, 0.14))
    behind = unit((0, -0.14, 1))
    obox(m, (0, 1.45, e[2] + 0.12), ((1, 0, 0), lean, behind), (0.16, 0.17, 0.02), "frame", bevel=0.01)
    for k, y in enumerate((1.34, 1.44, 1.54)):
        obox(m, (0, y, e[2] + 0.08 + (y - 1.34) * 0.14), ((1, 0, 0), lean, behind), (0.14, 0.045, 0.022), "rubber", bevel=0.014)
    for sx in (-1, 1):
        obox(m, (sx * 0.15, 1.44, e[2] + 0.09), ((1, 0, 0), lean, behind), (0.02, 0.15, 0.035), "rubber", bevel=0.012)
    obox(m, (0, 1.64, e[2] + 0.1), ((1, 0, 0), lean, behind), (0.085, 0.05, 0.03), "rubber", bevel=0.015)
    for sx in (-1, 1):
        obox(m, (sx * 0.075, 1.64, e[2] + 0.07), ((1, 0, 0), lean, behind), (0.012, 0.05, 0.03), "rubber", bevel=0.008)
    # Its harness, unbuckled: the lap belt's halves lying on the cushion, the buckle on the right.
    for sx in (-1, 1):
        _strut(m, (sx * 0.13, 1.302, e[2] - 0.05), (sx * 0.05, 1.302, e[2] - 0.2), 0.016, 0.002, "rubber", side=(0, 0, 1))
    obox(m, (0.045, 1.305, e[2] - 0.21), ((1, 0, 0), (0, 0, 1), (0, 1, 0)), (0.02, 0.014, 0.004), "chrome", bevel=0.002)
    # The pull-ring under the seat's front edge that blows the visor off and fires the seat.
    obox(m, (0, 1.258, e[2] - 0.278), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.05, 0.01, 0.008), "frame", bevel=0.003, tags={"hazard": True})

    # The side consoles, each with a sloped display at its front facing the pilot.
    for sx in (-1, 1):
        box(m, sx * 0.17, sx * 0.32, 1.235, 1.37, -0.69, -0.3, "panel", bevel=0.012)
        top = (np.array([sx * 0.245, 1.37, -0.5]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]))
        pod_at = np.array([sx * 0.245, 1.405, -0.655])
        R, U, N = _axes_facing(e - pod_at)
        obox(m, pod_at - N * 0.02, (R, U, N), (0.07, 0.05, 0.02), "panel", bevel=0.006)
        box(m, sx * 0.2, sx * 0.29, 1.36, 1.39, -0.69, -0.62, "frame", bevel=0.006)
        P = (pod_at, R, U, N)
        _glow_quad(m, P, 0.0, 0.006, 0.052, 0.032, 0.002, {"kind": "status" if sx > 0 else "engine", "ink": AMBER if sx > 0 else PHOSPHOR,
                                                           "seed": 20 + sx})
        for k in range(4):
            obox(m, _on(P, -0.04 + k * 0.027, -0.04, 0.004), (R, U, N), (0.0085, 0.0055, 0.003), "rubber", bevel=0.0015)
        # Behind the controls: a row of switches, a knob or two and a label.
        for k in range(4):
            _toggle(m, top, -0.045 + k * 0.03, -0.14, 1 if k % 2 else -1)
        _knob(m, top, -0.03, -0.075)
        _knob(m, top, 0.035, -0.075)
        _label(m, top, 0.0, -0.17, "WEAPONS" if sx > 0 else "THROTTLE", 0.012)
    # The stick, on the right (a man's hand on it: the grip about 12 cm): its rubber boot, the shaft, and a grip with a
    # hat switch, a button and the trigger.
    base = np.array([0.245, 1.37, -0.55])
    lathe(m, base, (0, 1, 0), [(0, 0.026), (0.008, 0.025), (0.014, 0.019), (0.019, 0.012), (0.022, 0.008)], "rubber", 14)
    tip = base + np.array([0.0, 0.04, -0.006])
    cylinder(m, base + (0, 0.015, 0), tip, 0.005, "chrome", 10)
    gax = unit(np.array([0.0, 1.0, -0.15]))
    fwd = np.cross((1, 0, 0), gax)
    grip = tip + gax * 0.022
    obox(m, grip, ((1, 0, 0), gax, fwd), (0.0095, 0.022, 0.011), "rubber", bevel=0.007)
    hat = grip + gax * 0.022 + fwd * -0.003
    lathe(m, hat, gax, [(0, 0.004), (0.004, 0.004), (0.006, 0.0025)], "frame", 8)
    obox(m, grip - fwd * 0.012 + gax * 0.006, ((1, 0, 0), gax, fwd), (0.0045, 0.007, 0.003), "frame", bevel=0.0015)
    cylinder(m, grip + gax * 0.012 + np.array([-0.0095, 0, 0]), grip + gax * 0.012 + np.array([-0.0125, 0, 0]), 0.0028, "red", 8)
    # The throttle, on the left: a slotted quadrant and two levers with T-handles.
    for dx in (-0.022, 0.022):
        box(m, -0.245 + dx - 0.007, -0.245 + dx + 0.007, 1.37, 1.382, -0.61, -0.47, "frame", bevel=0.003)
    for k, (x, z) in enumerate(((-0.252, -0.55), (-0.238, -0.535))):
        a = np.array([x, 1.372, z])
        b = a + np.array([0.0, 0.042, -0.016])
        cylinder(m, a, b, 0.0035, "chrome", 8)
        cylinder(m, b + np.array([-0.012, 0, 0]), b + np.array([0.012, 0, 0]), 0.0055, "rubber", 10)
    # Overhead, under the roof behind the hinge: circuit breakers in rows, a dome lamp, and the visor's manual release.
    box(m, -0.26, 0.26, 1.82, 1.86, -0.47, -0.12, "panel", bevel=0.008)
    over = (np.array([0.0, 1.82, -0.3]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, 1.0]), np.array([0.0, -1.0, 0.0]))
    for j in range(3):
        for i in range(8):
            at = _on(over, -0.19 + i * 0.054, -0.12 + j * 0.05)
            cylinder(m, at, at + over[3] * 0.012, 0.0065, "dark", 8)
            cylinder(m, at + over[3] * 0.012, at + over[3] * 0.016, 0.0085, "rubber", 8)
    lathe(m, _on(over, 0.0, 0.13), over[3], [(0, 0.032), (0.006, 0.032), (0.006, 0.026)], "frame", 18, ref=over[2])
    ring = [_on(over, 0.026 * math.cos(a), 0.13 + 0.026 * math.sin(a), 0.004) for a in np.linspace(0, 2 * np.pi, 18, endpoint=False)]
    polygon(m, ring, "screen", over[3], tags={"glow": {"kind": "lamp", "c": _on(over, 0, 0.13, 0.004), "r": over[1], "u": over[2], "w": 0.026,
                                                        "h": 0.026, "ink": WHITE, "level": 0.5}, "bolts": False})
    handle = np.array([0.0, 1.78, -0.49])
    for sx in (-1, 1):
        cylinder(m, handle + (sx * 0.04, 0.04, 0), handle + (sx * 0.04, 0, 0), 0.005, "chrome", 8)
    obox(m, handle, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.055, 0.01, 0.012), "frame", bevel=0.004, tags={"hazard": True})
    return m, {}


def ram_body():
    """A visor ram's sleeve, from the eye it turns on at its base (the origin) out along -Z: closed, its rod is all but
    in it; open, a little of the rod is still inside."""
    m = Mesh()
    cylinder(m, (-0.03, 0, 0), (0.03, 0, 0), 0.028, "frame", 12)
    lathe(m, (0, 0, -0.02), (0, 0, -1), [(0, 0.02), (0.02, 0.03), (0.36, 0.03), (0.36, 0.036), (0.4, 0.036), (0.4, 0.02)], "frame", 14)
    cylinder(m, (0, 0.03, -0.06), (0, 0.03, -0.33), 0.008, "rubber", 6)
    return m, {"end": [0, 0, -0.4]}


def ram_rod():
    """A visor ram's rod, from its eye on the visor's lug (the origin) out along -Z, into the sleeve."""
    m = Mesh()
    cylinder(m, (-0.025, 0, 0), (0.025, 0, 0), 0.022, "frame", 12)
    lathe(m, (0, 0, -0.015), (0, 0, -1), [(0, 0.016), (0.44, 0.016)], "chrome", 12)
    return m, {"end": [0, 0, -0.44]}


def hand():
    """The hand that lifts a pilot into the cab, from the pin it hangs from under the gun's collar (the origin), kept
    upright: a wrist block, a palm that goes against the pilot's back (+Z), and the knuckles its fingers turn on."""
    m = Mesh()
    cylinder(m, (-0.055, 0, 0), (0.055, 0, 0), 0.035, "frame", 14)
    box(m, -0.05, 0.05, -0.13, -0.01, 0.0, 0.12, "frame", bevel=0.012)
    piston(m, (0, -0.03, 0.13), (0, -0.2, 0.15), 0.02, 0.01)
    taper(m, "z", 0.09, 0.135, (-0.135, 0.135, -0.46, -0.1), (-0.125, 0.125, -0.45, -0.11), "paint", bevel=0.015,
          face_tags={"+z": {"hazard": True}})
    box(m, -0.1, 0.1, -0.44, -0.12, 0.075, 0.09, "rubber", bevel=0.008)
    for c in FINGER_R + [THUMB]:
        cylinder(m, c + (0, -0.05, 0), c + (0, 0.05, 0), 0.028, "frame", 12)
    return m, {"chest": r3(HAND_CHEST), "fingerR0": r3(FINGER_R[0]), "fingerR1": r3(FINGER_R[1]), "thumb": r3(THUMB)}


def finger():
    """One finger, from its hinge (the origin; it turns about Y): out along -Z and curling round toward -X, three
    jointed links with rubber pads on their insides. Closed (as built) it wraps the front of a pilot's chest."""
    m = Mesh()
    pts = [np.array(v) for v in ((0, 0, 0), (0, 0, -0.1), (-0.05, 0, -0.17), (-0.12, 0, -0.19), (-0.17, 0, -0.15))]
    for k in range(len(pts) - 1):
        a, b = pts[k], pts[k + 1]
        along = unit(b - a)
        side = np.cross((0, 1, 0), along)
        obox(m, (a + b) / 2, (side, (0, 1, 0), along), (0.022, 0.032 - 0.004 * k, np.linalg.norm(b - a) / 2 + 0.012), "frame",
             bevel=0.008)
        obox(m, (a + b) / 2 - side * 0.022, (side, (0, 1, 0), along), (0.006, 0.024, np.linalg.norm(b - a) / 2 - 0.005), "rubber",
             bevel=0.003)
        cylinder(m, b + (0, -0.03, 0), b + (0, 0.03, 0), 0.02, "frame", 10)
    return m, {}


def thigh():
    m = Mesh()
    # The hip knuckle round the hip axle.
    lathe(m, (-0.27, 0, 0), (1, 0, 0), [(0, 0.21), (0.03, 0.26), (0.51, 0.26), (0.54, 0.21)], "frame", 24,
          cap_tags={"boltcircle": (0.14, 8)})
    # The armoured thigh, a heavier plate on its front and a ridge down that.
    taper(m, "y", -0.92, -0.1, (-0.25, 0.25, -0.29, 0.27), (-0.27, 0.27, -0.34, 0.32), "paint", bevel=0.04)
    taper(m, "y", -0.88, -0.18, (-0.21, 0.21, -0.38, -0.28), (-0.23, 0.23, -0.43, -0.32), "paint", bevel=0.025)
    taper(m, "y", -0.8, -0.26, (-0.06, 0.06, -0.405, -0.36), (-0.07, 0.07, -0.455, -0.41), "paint2", bevel=0.012)
    taper(m, "y", -0.8, -0.14, (-0.17, 0.17, 0.26, 0.35), (-0.19, 0.19, 0.31, 0.39), "frame", bevel=0.02)
    # Side pistons, one each side so the part stays symmetric, with their mounting lugs.
    for s in (-1, 1):
        box(m, s * 0.25, s * 0.39, -0.26, -0.14, -0.06, 0.1, "frame", bevel=0.015)
        box(m, s * 0.28, s * 0.39, -1.12, -1.0, -0.06, 0.1, "frame", bevel=0.015)
        piston(m, (s * 0.34, -0.2, 0.02), (s * 0.34, -1.06, 0.02), 0.055, 0.03)
    # The knee: a block below the armour, two fork plates with round bosses either side of the shin's knuckle,
    # and the axle through them.
    box(m, -0.29, 0.29, -1.02, -0.88, -0.26, 0.24, "frame", bevel=0.025)
    for s in (-1, 1):
        box(m, s * 0.19, s * 0.3, -1.25, -0.95, -0.22, 0.2, "frame", bevel=0.02)
        lathe(m, (s * 0.19, -1.25, 0), (s, 0, 0), [(0, 0.22), (0.11, 0.22)], "frame", 24, cap_tags={"boltcircle": (0.14, 6)})
    cylinder(m, (-0.34, -1.25, 0), (0.34, -1.25, 0), 0.075, "chrome", 16)
    return m, {"knee": [0, -1.25, 0]}


def shin():
    m = Mesh()
    lathe(m, (-0.18, 0, 0), (1, 0, 0), [(0, 0.18), (0.02, 0.2), (0.34, 0.2), (0.36, 0.18)], "frame", 24)
    # The knee cap, a ridge down its middle.
    taper(m, "y", -0.32, 0.1, (-0.175, 0.175, -0.4, -0.21), (-0.15, 0.15, -0.33, -0.18), "paint", bevel=0.03)
    taper(m, "y", -0.26, 0.04, (-0.05, 0.05, -0.425, -0.36), (-0.04, 0.04, -0.36, -0.3), "paint2", bevel=0.012)
    # The shin's frame, the greave on its front and armour on its flanks.
    taper(m, "y", -1.12, -0.12, (-0.15, 0.15, -0.15, 0.17), (-0.175, 0.175, -0.18, 0.23), "frame", bevel=0.025)
    taper(m, "y", -1.1, -0.36, (-0.23, 0.23, -0.3, -0.13), (-0.27, 0.27, -0.37, -0.16), "paint", bevel=0.035)
    taper(m, "y", -1.0, -0.44, (-0.07, 0.07, -0.33, -0.27), (-0.09, 0.09, -0.405, -0.35), "paint2", bevel=0.015)
    for s in (-1, 1):
        taper(m, "y", -0.9, -0.3, (s * 0.15, s * 0.24, -0.15, 0.15), (s * 0.17, s * 0.27, -0.16, 0.19), "paint2", bevel=0.02)
    # Twin pistons behind, from the knee down to the ankle, on lugs off the frame.
    for s in (-1, 1):
        box(m, s * 0.05, s * 0.15, -0.2, -0.08, 0.15, 0.32, "frame", bevel=0.015)
        box(m, s * 0.05, s * 0.15, -1.08, -0.98, 0.12, 0.32, "frame", bevel=0.015)
        piston(m, (s * 0.1, -0.14, 0.27), (s * 0.1, -1.03, 0.27), 0.055, 0.03)
    # The ankle: a narrow neck and the knuckle that sits between the foot's lugs.
    box(m, -0.12, 0.12, -1.3, -1.08, -0.13, 0.15, "frame", bevel=0.02)
    lathe(m, (-0.13, -1.3, 0), (1, 0, 0), [(0, 0.13), (0.02, 0.15), (0.24, 0.15), (0.26, 0.13)], "frame", 20)
    return m, {"ankle": [0, -1.3, 0]}


def foot():
    m = Mesh()
    # The ankle: two lugs with round bosses, the axle through them and a base block.
    for s in (-1, 1):
        box(m, s * 0.155, s * 0.255, -0.16, 0.0, -0.17, 0.17, "frame", bevel=0.015)
        lathe(m, (s * 0.155, 0, 0), (s, 0, 0), [(0, 0.17), (0.1, 0.17)], "frame", 20, cap_tags={"boltcircle": (0.11, 6)})
    cylinder(m, (-0.29, 0, 0), (0.29, 0, 0), 0.06, "chrome", 14)
    taper(m, "y", -0.2, -0.1, (-0.3, 0.3, -0.3, 0.3), (-0.26, 0.26, -0.24, 0.24), "frame", bevel=0.02)
    # The foot itself, sloping down toward the toes.
    taper(m, "y", -0.2, -0.09, (-0.38, 0.38, -0.56, 0.36), (-0.32, 0.32, -0.44, 0.27), "paint", bevel=0.025)
    slab(m, [(-0.27, -0.09, -0.46), (0.27, -0.09, -0.46), (0.25, -0.05, -0.18), (-0.25, -0.05, -0.18)], 0.045, "paint2",
         (0, 1, 0.15), bevel=0.015)
    # Two toes, hinged, their front faces striped, a cap plate on each.
    cylinder(m, (-0.37, -0.15, -0.5), (0.37, -0.15, -0.5), 0.045, "frame", 14)
    for s in (-1, 1):
        taper(m, "z", -0.5, -0.84, (s * 0.025, s * 0.38, -0.2, -0.075), (s * 0.05, s * 0.35, -0.2, -0.135), "paint", bevel=0.02,
              face_tags={"-z": {"hazard": True}})
        taper(m, "z", -0.53, -0.78, (s * 0.09, s * 0.32, -0.09, -0.06), (s * 0.11, s * 0.3, -0.14, -0.115), "paint2", bevel=0.01)
    # The heel spur.
    taper(m, "z", 0.3, 0.5, (-0.16, 0.16, -0.25, -0.07), (-0.08, 0.08, -0.25, -0.18), "paint2", bevel=0.02)
    # Rubber sole pads under the foot and each toe.
    box(m, -0.37, 0.37, -0.25, -0.2, -0.5, 0.33, "rubber", bevel=0.01)
    for s in (-1, 1):
        box(m, s * 0.035, s * 0.37, -0.25, -0.2, -0.82, -0.52, "rubber", bevel=0.01)
    return m, {"sole": [0, -0.25, 0]}


def shoulder_and_upper_arm(m, s):
    """The shoulder bearing, pauldron and upper arm; s = +1 for the right arm (out is +X), -1 for the left."""
    lathe(m, (s * -0.03, 0, 0), (s, 0, 0), [(0, 0.3), (0.05, 0.35), (0.22, 0.35), (0.22, 0.32), (0.3, 0.32)], "frame", 28)
    lathe(m, (s * 0.04, 0, 0), (s, 0, 0), [(0, 0.345), (0, 0.362), (0.03, 0.362), (0.03, 0.345), (0, 0.345)], "chrome", 28, caps=False)
    # The pauldron: a big raked armour shell over the shoulder, the unit's badge on its outer face.
    taper(m, "y", -0.2, 0.44, (min(s * 0.12, s * 0.76), max(s * 0.12, s * 0.76), -0.5, 0.42),
          (min(s * 0.12, s * 0.6), max(s * 0.12, s * 0.6), -0.36, 0.3), "paint", bevel=0.04,
          face_tags={("+x" if s > 0 else "-x"): {"emblem": {"at": (s * 0.7, 0.13, -0.02), "r": 0.11}}})
    taper(m, "y", 0.44, 0.5, (min(s * 0.2, s * 0.56), max(s * 0.2, s * 0.56), -0.3, 0.24),
          (min(s * 0.22, s * 0.52), max(s * 0.22, s * 0.52), -0.26, 0.2), "paint2", bevel=0.015)
    # A hazard-striped lip along the pauldron's lower front edge.
    box(m, min(s * 0.14, s * 0.74), max(s * 0.14, s * 0.74), -0.24, -0.19, -0.52, -0.44, "paint", bevel=0.01, tags={"hazard": True})
    # The upper arm: a frame block down from the shoulder, armour on its outside, a rubber boot at the top.
    box(m, min(s * 0.2, s * 0.56), max(s * 0.2, s * 0.56), -0.56, -0.15, -0.2, 0.2, "frame", bevel=0.025)
    taper(m, "x", s * 0.56, s * 0.63, (-0.5, -0.17, -0.17, 0.17), (-0.46, -0.2, -0.14, 0.14), "paint2", bevel=0.015)


def arm_gun():
    m = Mesh()
    shoulder_and_upper_arm(m, 1)
    ax_x, ax_y = 0.42, -0.55
    # The elbow, across the back of the gun.
    cylinder(m, (0.14, ax_y, 0.22), (0.7, ax_y, 0.22), 0.16, "frame", 20, cap_tags={"boltcircle": (0.1, 6)})
    # The receiver: a long armoured box, an armour plate on top, a rail beneath.
    taper(m, "z", 0.42, -0.95, (0.18, 0.66, -0.78, -0.34), (0.22, 0.62, -0.74, -0.38), "paint", bevel=0.035,
          face_tags={"+x": {"stencil": [{"text": "AMMO", "at": (0.66, -0.4, -0.62), "h": 0.06, "aspect": 0.7, "colour": "yellow"}]}})
    taper(m, "z", 0.36, -0.86, (0.24, 0.6, -0.34, -0.29), (0.26, 0.58, -0.38, -0.33), "paint2", bevel=0.015)
    box(m, 0.3, 0.54, -0.83, -0.76, -0.85, 0.3, "frame", bevel=0.015)
    vent(m, (0.665, -0.58, -0.62), (0, 0, -1), (0, 1, 0), (1, 0, 0), 0.4, 0.22, 4)
    # The ammo drum on the outside and the segmented feed up and over into the receiver.
    lathe(m, (0.66, -0.6, 0.12), (1, 0, 0), [(0, 0.29), (0.02, 0.31), (0.26, 0.31), (0.28, 0.29)], "paint2", 28,
          cap_tags={"boltcircle": (0.2, 10)})
    lathe(m, (0.65, -0.6, 0.12), (1, 0, 0), [(0, 0.1), (0.31, 0.1)], "frame", 16)
    a, b, c, d = (np.array(v) for v in ((0.8, -0.31, -0.02), (0.82, -0.12, -0.16), (0.62, -0.12, -0.38), (0.5, -0.29, -0.42)))
    pts = [(1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t ** 2 * c + t ** 3 * d for t in np.linspace(0, 1, 9)]
    for k in range(len(pts) - 1):
        tan = unit(pts[k + 1] - pts[k])
        side = unit(np.cross(tan, (0, 1, 0)))
        upv = np.cross(side, tan)
        obox(m, (pts[k] + pts[k + 1]) / 2, (tan, upv, side), (np.linalg.norm(pts[k + 1] - pts[k]) * 0.44, 0.045, 0.08), "frame",
             bevel=0.008, tags={"bolts": False})
    # A sight on top of the receiver.
    box(m, 0.36, 0.5, -0.29, -0.19, -0.78, -0.56, "frame", bevel=0.015)
    lathe(m, (0.43, -0.24, -0.78), (0, 0, -1), [(0, 0.035), (0.02, 0.035)], "lens", 14)
    # The front collar the barrels turn in, striped.
    lathe(m, (ax_x, ax_y, -0.9), (0, 0, -1), [(0, 0.21), (0.05, 0.24), (0.17, 0.24), (0.2, 0.21)], ["frame", "paint", "frame"], 28)
    lathe(m, (ax_x, ax_y, -0.96), (0, 0, -1), [(0, 0.236), (0, 0.244), (0.08, 0.244), (0.08, 0.236), (0, 0.236)], "paint", 28,
          caps=False, tags={"hazard": True})
    # The clevis under the collar the boarding hand hangs from, and its pin.
    for dx in (-0.065, 0.065):
        box(m, GRAB[0] + dx - 0.012, GRAB[0] + dx + 0.012, GRAB[1] - 0.04, -0.76, GRAB[2] - 0.05, GRAB[2] + 0.05, "frame", bevel=0.006)
    box(m, GRAB[0] - 0.08, GRAB[0] + 0.08, -0.79, -0.75, GRAB[2] - 0.07, GRAB[2] + 0.07, "frame", bevel=0.01)
    cylinder(m, GRAB + (-0.08, 0, 0), GRAB + (0.08, 0, 0), 0.016, "chrome", 10)
    points = {"muzzle": [ax_x, ax_y, -1.9], "barrels": [ax_x, ax_y, -1.1], "grab": r3(GRAB)}
    return m, points


def barrels():
    m = Mesh()
    lathe(m, (0, 0, 0), (0, 0, -1), [(0, 0.19), (0.07, 0.19), (0.1, 0.16)], "frame", 24, cap_tags={"boltcircle": (0.13, 6)})
    lathe(m, (0, 0, -0.1), (0, 0, -1), [(0, 0.06), (0.68, 0.06)], "frame", 12)
    for k in range(6):
        a = k * math.pi / 3
        c = np.array([math.cos(a) * 0.12, math.sin(a) * 0.12, 0])
        lathe(m, c, (0, 0, -1), [(0.08, 0.038), (0.71, 0.038), (0.71, 0.047), (0.8, 0.047)], "gunmetal", 12,
              cap_tags={"bore": 0.022})
    for t in (0.3, 0.62):
        lathe(m, (0, 0, -t), (0, 0, -1), [(0, 0.18), (0.045, 0.18)], "frame", 6, phase=math.pi / 6)
    return m, {}


def arm_rockets():
    m = Mesh()
    shoulder_and_upper_arm(m, -1)
    cx, cy, half = -0.57, -0.62, 0.36
    cylinder(m, (-0.14, cy + 0.1, 0.22), (-0.7, cy + 0.1, 0.22), 0.16, "frame", 20, cap_tags={"boltcircle": (0.1, 6)})
    # The pod: an armoured box, louvres on its back, a plate on top.
    box(m, cx - half, cx + half, cy - half, cy + half, -0.72, 0.4, "paint", bevel=0.04,
        face_tags={"-x": {"stencil": [{"text": "DANGER", "at": (cx - half, cy + 0.2, -0.1), "h": 0.07, "aspect": 0.7, "colour": "yellow"}]}})
    taper(m, "y", cy + half, cy + half + 0.05, (cx - half + 0.06, cx + half - 0.06, -0.6, 0.3), (cx - half + 0.1, cx + half - 0.1, -0.55, 0.25),
          "paint2", bevel=0.015)
    vent(m, (cx, cy, 0.4), (-1, 0, 0), (0, 1, 0), (0, 0, 1), 0.52, 0.52, 6)
    # The launcher face: a bezel round a 3 x 3 grid of tubes, each with a rocket's nose in it.
    bar = 0.075
    z0, z1 = -0.72, -0.93
    for (x0, x1, y0, y1) in ((cx - half, cx + half, cy + half - bar, cy + half), (cx - half, cx + half, cy - half, cy - half + bar),
                             (cx - half, cx - half + bar, cy - half + bar, cy + half - bar), (cx + half - bar, cx + half, cy - half + bar, cy + half - bar)):
        box(m, x0, x1, y0, y1, z1, z0, "paint", bevel=0.012, tags={"hazard": True, "bolts": False})
    cell = (2 * half - 2 * bar) / 3
    tube_r = cell * 0.37
    zf = -0.9
    for i in range(3):
        for j in range(3):
            c = np.array([cx - half + bar + cell * (i + 0.5), cy - half + bar + cell * (j + 0.5), zf])
            ring_face(m, c, cell / 2, tube_r, 16, "frame", (0, 0, -1))
            lathe(m, c, (0, 0, 1), [(0, tube_r), (0.16, tube_r)], "dark", 16, inside=True, caps=False)
            polygon(m, [c + np.array([math.cos(t) * tube_r, math.sin(t) * tube_r, 0.16]) for t in np.linspace(0, 2 * np.pi, 17)[:-1]],
                    "dark", (0, 0, -1), "cap")
            lathe(m, c + np.array([0, 0, 0.16]), (0, 0, -1), [(0, tube_r * 0.8), (0.04, tube_r * 0.78), (0.1, tube_r * 0.3), (0.12, 0.0)],
                  "warhead", 12, caps=False)
    points = {"muzzle": [cx, cy, zf]}
    return m, points


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 2.8, 11),
    ("torso", torso, 2048, 3.15, 12),
    ("thigh", thigh, 1024, 2.8, 13),
    ("shin", shin, 1024, 1.55, 14),
    ("foot", foot, 1024, 0.25, 15),
    ("arm_gun", arm_gun, 1024, 4.5, 16),
    ("arm_rockets", arm_rockets, 1024, 4.5, 17),
    ("barrels", barrels, 1024, 3.95, 18),
    ("canopy", canopy, 1024, 4.95, 19),
    ("canopy_glass", canopy_glass, 256, 4.95, 20),
    ("ram_body", ram_body, 256, 4.5, 21),
    ("ram_rod", ram_rod, 256, 4.6, 22),
    ("hand", hand, 512, 4.0, 23),
    ("finger", finger, 256, 4.0, 24),
    ("cockpit", cockpit, 2048, 3.15, 25),
    ("dash", dash, 2048, 4.95, 26),
]


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "mech_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        pivot, tris = write("mech_" + name, mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": "mech_" + name, "pivot": r3(pivot, 5),
                       "points": {k: r3(v) for k, v in points.items()}}
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, "," if k < len(ordered) - 1 else ""))
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all" % total)


if __name__ == "__main__":
    main()
