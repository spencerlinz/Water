#!/usr/bin/env python3
"""Makes the battle royale's buy station: a military-surplus supply terminal, air-dropped into the city for the match on
a steel skid, that reads from down a street as "the shop".

    buy_station         the station: the steel skid (diamond-plate deck, C-channel frame in hazard stripes, fork pockets,
                        lashing rings); the armoured olive cabinet on it (angle-iron corner guards, a rain hood with
                        "SUPPLY" stencilled on its fascia, a tilted screen housing in a bolted bezel, a console with a
                        steel keypad, a card reader and a palm reader, a dispensing chute with its flap, intake and
                        exhaust louvres, access doors with hinges and handles, a junction box and galvanised conduit
                        down into the deck, lifting lugs, an antenna); a mast on its roof carrying the frame of a
                        four-sided "$" light box and the beacon's base and wire cage; a tan supply case with an olive ammo
                        case on it, and a fuel can, beside the cabinet on the deck. And, as a material with its own
                        light, the parts that shine: the touchscreen (a menu: rows of items with pictograms and prices,
                        a "$" header), the four faces of the "$" sign, the palm reader, the card reader's lamp, the
                        chute's ready light and the LED bar under the hood
    buy_station_beacon  the beacon's green lens alone, turned about its own upright axis and brighter on one side, so
                        the game can spin it

Usage: python3 -I Tools/build_buy_station.py <project root>

Metres, +Y up, the screen faces +Z, +X is to the right of someone using it. The station is built in its own frame:
origin on the ground at the middle of the skid, which is also where the game's loader puts it (it moves each model's
XZ middle to the origin and its lowest point to y = 0; the skid is the widest and lowest part, so nothing moves).
Assets/models/buy_station.json gives the beacon's pivot in that frame, with the collision boxes, the screen and the
points for real lights.

The lit parts carry glTF's emissive texture and KHR_materials_emissive_strength, which the engine's drawItems adds on
top of the lit colour; their pictures are painted as the light they give, and the HDR bloom (threshold 1.2) picks up
what the strength lifts above it. (SEPARATE_GLOW writes them the older way instead: their own model, whose colour is its
light, for DrawItem.baked = (E, E, E, 1).)

Previews: any glTF viewer shows the models, but their normal maps are written for this engine's tangent frame (red
mirrored against OpenGL's), so a viewer lights the bolts and seams from the wrong side unless red is inverted.

The station's other two materials: one 2048 atlas (colour, occlusion/roughness/metalness and a normal
map): every flat face (with its bevels unfolded onto it) and turned band has its own patch, at about 360 texels a metre
(half that on undersides and in cavities), and the paint is worked out per texel from where that texel is on the model,
as Tools/build_mech.py does it: rubbed edges and chips down to the undercoat and rusting steel, seams, bolts and rivets
(also in the normal map), hazard stripes, stencils and stickers, grime from occlusion baked against the model itself,
rain streaks down upright faces, mud splashed along the bottom, dust. Faces buried in other blocks (the back of a door,
the body's top under its roof) are dropped first so they take no room. The second material is the deck: Poly Haven's
scanned "metal plate" diamond plate (CC0), tiled every 75 cm. The streaks follow Poly Haven's "rusty painted metal"
(CC0). Both are read from Assets/textures. Needs numpy and Pillow. Everything else is original work, dedicated to the
public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(sys.argv[1])
TEXTURES = os.path.join(ROOT, "Assets", "textures")
PAD = 4
ATLAS = 2048
GLOW_ATLAS = 1024

# scene_fs (and perturb) build the tangent frame from screen-space derivatives. Metal's dfdy runs down the screen, so the
# frame comes out turned half round: +green points up the picture (as OpenGL maps expect) but +red points to the
# picture's left. (Measured 2026-11-23 with that exact code on this Mac's GPU: T = -du direction, B = up the picture.)
# The normal maps are written for the engine as it is; set this False if scene_fs ever negates its tangent.
ENGINE_RED_POINTS_LEFT = True


def lin(r, g, b):
    return np.array([(c / 255.0) ** 2.2 for c in (r, g, b)])


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


# MARK: materials

MATS = {
    #            albedo (sRGB)          rough  metal
    "paint":    (lin(86, 90, 62), 0.6, 0.0),      # sun-faded olive drab: the cabinet
    "paint2":   (lin(68, 74, 50), 0.62, 0.0),     # deeper olive: doors, the fuel can, the ammo case
    "frame":    (lin(50, 53, 52), 0.5, 0.0),      # dark gunmetal paint: skid, guards, hood, bezel, mast
    "yellow":   (lin(208, 160, 30), 0.55, 0.0),   # safety yellow: the grab handle
    "crate":    (lin(134, 117, 86), 0.68, 0.0),   # coyote-tan moulded polymer: the supply case
    "steel":    (lin(156, 156, 152), 0.36, 0.9),  # bare steel: hinges, keys, the chute's flap
    "zinc":     (lin(160, 162, 158), 0.52, 0.85), # galvanised conduit, gland and clamps
    "rubber":   (lin(24, 24, 23), 0.88, 0.0),     # mats, the antenna
    "plastic":  (lin(30, 31, 32), 0.45, 0.0),     # reader housings, latches
    "dark":     (lin(9, 9, 9), 0.95, 0.0),        # cavities and slots
    "glass":    (lin(8, 10, 11), 0.05, 0.0),      # the camera's lens
    "deck":     (lin(80, 90, 60), 0.6, 0.3),      # replaced texel by texel from the diamond-plate scan
}
MAT_NAMES = list(MATS)
PAINTED = ("paint", "paint2", "frame", "yellow")
BARE = lin(132, 132, 128)
PRIMER = lin(96, 84, 68)
RUST = lin(98, 56, 32)
YELLOW = lin(212, 162, 28)
BLACK = lin(24, 24, 22)
STENCIL = lin(214, 208, 186)
GRIME = lin(36, 33, 27)
DUST = lin(150, 134, 108)     # Austin's pale caliche dust

# The light the glowing parts give, as albedo at full strength (the game multiplies it by E).
GREEN_UI = (70, 255, 130)


# MARK: geometry
#
# A model is a list of charts. A chart is one flat polygon or one turned band: its own vertices, normals and 2D layout
# in metres. Charts share no vertices, so their edges are hard; within a band the normals are smooth.

class Chart:
    def __init__(self, mat, pos, nrm, loc, tris, edges, kind, tags, frame):
        self.mat, self.pos, self.nrm, self.loc, self.tris = mat, pos, nrm, loc, tris
        self.edges, self.kind, self.tags, self.frame = edges, kind, tags, frame


class Mesh:
    def __init__(self):
        self.charts = []
        self.solids = []     # each block's six bounding planes (outward normals, offsets), for finding hidden faces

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
            return None
        assert mat in MATS, mat
        self.charts.append(Chart(mat, pos, nrm, np.asarray(loc, dtype=np.float64), tris, edges, kind, dict(tags or {}), frame))
        return self.charts[-1]

    def triangles(self):
        return sum(len(c.tris) for c in self.charts)


def newell(pts):
    n = np.zeros(3)
    for i in range(len(pts)):
        n += np.cross(pts[i], pts[(i + 1) % len(pts)])
    return n


def plane_frame(n):
    """Across a face: V is up (or toward the back, on a level face), U to the right as seen from outside."""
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
    return m.add(mat, pts, np.repeat(n[None], len(pts), 0), loc, tris, edges, kind, tags, (c, u, v))


def polygon(m, pts, mat, outward=None, kind="face", tags=None):
    """A flat convex polygon, its normal turned to `outward`, every side of it a real edge."""
    pts = np.asarray(pts, dtype=np.float64)
    n = newell(pts)
    if np.linalg.norm(n) < 1e-12:
        return None
    if outward is not None and np.dot(n, outward) < 0:
        pts, n = pts[::-1], -n
    k = len(pts)
    return planar(m, pts, [(0, i, i + 1) for i in range(1, k - 1)], mat, n, kind, tags, [list(range(k)) + [0]])


FACE_CYCLES = {"-x": (0, 4, 6, 2), "+x": (1, 3, 7, 5), "-y": (0, 1, 5, 4), "+y": (2, 6, 7, 3), "-z": (0, 2, 3, 1), "+z": (4, 5, 7, 6)}


def hexa(m, corners, mat, bevel=0.02, tags=None, face_mats=None, face_tags=None, skip=()):
    """A six-sided block from its eight corners (corner i = x bit 1, y bit 2, z bit 4), every edge cut by a flat
    chamfer `bevel` wide. Faces are named by the way they actually face in the world ("+z" is the front)."""
    cs = np.asarray(corners, dtype=np.float64)
    centre = cs.mean(0)
    shortest = min(np.linalg.norm(cs[i] - cs[i ^ bit]) for i in range(8) for bit in (1, 2, 4))
    r = min(bevel, 0.3 * shortest)
    inset = {}
    for f, cyc in FACE_CYCLES.items():
        for k, ci in enumerate(cyc):
            prv, nxt = cs[cyc[k - 1]], cs[cyc[(k + 1) % 4]]
            inset[(ci, f)] = cs[ci] + r * unit(prv - cs[ci]) + r * unit(nxt - cs[ci])
    planes = []
    for f, cyc in FACE_CYCLES.items():
        q = cs[list(cyc)]
        nn = unit(newell(q))
        if np.dot(nn, q.mean(0) - centre) < 0:
            nn = -nn
        planes.append((nn, float(np.dot(nn, q.mean(0)))))
    m.solids.append((np.array([p_[0] for p_ in planes]), np.array([p_[1] for p_ in planes])))
    solid = len(m.solids) - 1
    first = len(m.charts)
    base = dict(tags or {})
    face_chart = {}
    for f, cyc in FACE_CYCLES.items():
        pts = [inset[(ci, f)] for ci in cyc]
        out = np.mean(pts, 0) - centre
        k = int(np.argmax(np.abs(out)))
        label = ("+" if out[k] > 0 else "-") + "xyz"[k]
        if label in skip:
            continue
        ft = dict(base)
        ft.update((face_tags or {}).get(label, {}))
        face_chart[f] = polygon(m, pts, (face_mats or {}).get(label, mat), out, "face", ft)
    if r < 1e-4:
        for ch in m.charts[first:]:
            ch.solid = solid
        return
    faces_of = {ci: [f for f, cyc in FACE_CYCLES.items() if ci in cyc] for ci in range(8)}
    edge_tags = {k: v for k, v in base.items() if k in ("hazard", "bolts3d", "nochips")}
    for i in range(8):
        for bit in (1, 2, 4):
            if i & bit:
                continue
            j = i | bit
            f1, f2 = [f for f in faces_of[i] if f in faces_of[j]]
            quad = [inset[(i, f1)], inset[(j, f1)], inset[(j, f2)], inset[(i, f2)]]
            strip = polygon(m, quad, mat, np.mean(quad, 0) - centre, "edge", edge_tags)
            if strip is not None:
                # The faces either side it could be unfolded onto, with the edge it shares with each.
                strip.attach = [(face_chart.get(f), inset[(i, f)], inset[(j, f)]) for f in (f1, f2)]
        tri = [inset[(i, f)] for f in faces_of[i]]
        polygon(m, tri, mat, np.mean(tri, 0) - centre, "corner", edge_tags)
    # Every piece of this block knows its block, so it is never found hidden inside itself (a chamfer lies inside the
    # block's unchamfered outline).
    for ch in m.charts[first:]:
        ch.solid = solid


def box(m, x0, x1, y0, y1, z0, z1, mat, **kw):
    cs = [(x1 if i & 1 else x0, y1 if i & 2 else y0, z1 if i & 4 else z0) for i in range(8)]
    hexa(m, cs, mat, **kw)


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


def torus(m, centre, axis, R, a, mat, sides=20, ring=8):
    """A ring of round bar: radius R to the middle of the bar, the bar's radius a."""
    prof = [(a * math.sin(2 * math.pi * k / ring - math.pi), R + a * math.cos(2 * math.pi * k / ring - math.pi)) for k in range(ring + 1)]
    lathe(m, centre, axis, prof, mat, sides, caps=False)


def vent(m, centre, right, up, out, w, h, slats=5, depth=0.035, mat="frame"):
    """A louvred grille standing proud of a surface: a frame, a dark back and angled slats across it."""
    c, r, u, n = (np.asarray(v, dtype=np.float64) for v in (centre, right, up, out))
    r, u, n = unit(r), unit(u), unit(n)
    slab(m, [c - r * w / 2 - u * h / 2, c + r * w / 2 - u * h / 2, c + r * w / 2 + u * h / 2, c - r * w / 2 + u * h / 2],
         0.008, "dark", n, bevel=0.002)
    bar = 0.03
    for sx, sy, hw, hh in ((0, h / 2 - bar / 2, w / 2, bar / 2), (0, -h / 2 + bar / 2, w / 2, bar / 2),
                           (w / 2 - bar / 2, 0, bar / 2, h / 2 - bar), (-w / 2 + bar / 2, 0, bar / 2, h / 2 - bar)):
        obox(m, c + r * sx + u * sy + n * depth / 2, (r, u, n), (hw, hh, depth / 2), mat, bevel=0.006)
    inner = h - 2 * bar
    for k in range(slats):
        y = -inner / 2 + inner * (k + 0.5) / slats
        tilt = unit(u * 0.8 + n * 0.6)
        obox(m, c + u * y + n * depth * 0.5, (r, tilt, np.cross(r, tilt)), (w / 2 - bar, inner / slats * 0.55, 0.004), mat,
             bevel=0.002)


class Plane:
    """A tilted working plane: (a, b, c) along its right, up and out directions from an origin."""

    def __init__(self, origin, right, up):
        self.o = np.asarray(origin, dtype=np.float64)
        self.r = unit(right)
        self.u = unit(up)
        self.n = np.cross(self.r, self.u)

    def at(self, a, b, c=0.0):
        return self.o + self.r * a + self.u * b + self.n * c

    def quad(self, a0, a1, b0, b1, c=0.0):
        return [self.at(a0, b0, c), self.at(a1, b0, c), self.at(a1, b1, c), self.at(a0, b1, c)]

    def block(self, m, a0, a1, b0, b1, c0, c1, mat, **kw):
        cs = [self.at(a1 if i & 1 else a0, b1 if i & 2 else b0, c1 if i & 4 else c0) for i in range(8)]
        hexa(m, cs, mat, **kw)


def bolt_line(p0, p1, step, r, ends=True):
    """Bolt heads from p0 to p1, about `step` apart."""
    p0, p1 = np.asarray(p0, dtype=np.float64), np.asarray(p1, dtype=np.float64)
    count = max(int(round(np.linalg.norm(p1 - p0) / step)), 1)
    ks = range(count + 1) if ends else range(1, count)
    return [(p0 + (p1 - p0) * k / count, r) for k in ks]


def bolt_rect(x0, x1, z0, z1, y, inset, step, r):
    """Bolt heads round a level rectangle, `inset` in from its edges."""
    a, b, c, d = (x0 + inset, z0 + inset), (x1 - inset, z0 + inset), (x1 - inset, z1 - inset), (x0 + inset, z1 - inset)
    out = []
    for (u0, v0), (u1, v1) in ((a, b), (b, c), (c, d), (d, a)):
        out += bolt_line((u0, y, v0), (u1, y, v1), step, r)[:-1]
    return out


def seam_rect(p, a0, a1, b0, b1, c=0.0, w=0.003):
    """A panel seam round a rectangle on a working plane."""
    q = p.quad(a0, a1, b0, b1, c)
    return [(q[k], q[(k + 1) % 4], w) for k in range(4)]


# MARK: layout and baking

def chart_samples(ch, step=0.012):
    """Points spread over a flat chart, about `step` apart, and along each of its edges a couple of millimetres in:
    whatever covers a face, a strip of it left showing round the edge must keep it."""
    c, u, v = ch.frame
    loc = ch.loc
    centre = ch.pos.mean(0)
    pts = [centre]
    for a, b in ch.edges:
        a, b = np.asarray(a), np.asarray(b)
        k = max(int(np.linalg.norm(b - a) / step), 1)
        for t in np.linspace(0, 1, k + 1):
            q = a + (b - a) * t
            q = q + (loc.mean(0) - q) * min(0.002 / max(np.linalg.norm(loc.mean(0) - q), 1e-9), 0.5)
            pts.append(c + u * q[0] + v * q[1])
    lo, hi = loc.min(0), loc.max(0)
    na = int(min(max((hi[0] - lo[0]) / step, 3), 120))
    nb = int(min(max((hi[1] - lo[1]) / step, 3), 120))
    ga, gb = np.meshgrid(np.linspace(lo[0], hi[0], na + 2)[1:-1], np.linspace(lo[1], hi[1], nb + 2)[1:-1])
    g = np.stack([ga.ravel(), gb.ravel()], 1)
    inside = np.zeros(len(g), bool)
    for t in ch.tris:
        a, b, cc = loc[t]
        d = (b[0] - a[0]) * (cc[1] - a[1]) - (b[1] - a[1]) * (cc[0] - a[0])
        if abs(d) < 1e-14:
            continue
        w1 = ((g[:, 0] - a[0]) * (cc[1] - a[1]) - (g[:, 1] - a[1]) * (cc[0] - a[0])) / d
        w2 = ((b[0] - a[0]) * (g[:, 1] - a[1]) - (b[1] - a[1]) * (g[:, 0] - a[0])) / d
        inside |= (w1 >= 0) & (w2 >= 0) & (w1 + w2 <= 1)
    pts += [c + u * a_ + v * b_ for a_, b_ in g[inside]]
    return np.array(pts)


def cull_hidden(mesh):
    """Drops every flat chart that lies wholly inside or against other blocks: the back of a door against the body,
    the body's top under its roof, a flange under the deck. Those would only take room in the atlas."""
    N = np.stack([s[0] for s in mesh.solids])          # (blocks, 6, 3)
    D = np.stack([s[1] for s in mesh.solids])          # (blocks, 6)
    kept, dropped = [], 0
    for ch in mesh.charts:
        if ch.frame is None:
            kept.append(ch)
            continue
        q = chart_samples(ch) + ch.nrm[0] * 0.0015
        side = np.einsum("sfj,kj->skf", N, q) - D[:, None, :]
        inside = np.all(side < -1e-6, axis=2)
        own = getattr(ch, "solid", None)
        if own is not None:
            inside[own] = False
        hidden = inside.any(axis=0)
        if hidden.all():
            dropped += 1
        else:
            kept.append(ch)
    mesh.charts = kept
    print("  %d hidden faces dropped" % dropped)


def merge_bevels(mesh):
    """Unfolds each bevel strip flat onto the face beside it (the larger one that is kept and of the same material),
    so the two share one patch of the atlas: no padding between them, and edge wear runs on across the bevel."""
    alive = set(id(c) for c in mesh.charts)
    kept, merged = [], 0

    def size_of(ch):
        lo, hi = ch.loc.min(0), ch.loc.max(0)
        return float(np.prod(hi - lo))

    for ch in mesh.charts:
        att = getattr(ch, "attach", None) if ch.kind == "edge" else None
        target = None
        for face, A, B in sorted([a for a in (att or []) if a[0] is not None], key=lambda a: -size_of(a[0])):
            if id(face) in alive and face.mat == ch.mat:
                target = (face, np.asarray(A), np.asarray(B))
                break
        if target is None:
            kept.append(ch)
            continue
        face, A, B = target
        c, u, v = face.frame
        to2 = lambda P: np.array([(P - c) @ u, (P - c) @ v])
        a2, b2 = to2(A), to2(B)
        e3 = unit(B - A)
        e2 = unit(b2 - a2)
        n2 = np.array([-e2[1], e2[0]])
        if (face.loc.mean(0) - a2) @ n2 > 0:
            n2 = -n2
        loc = []
        for q in ch.pos:
            t = (q - A) @ e3
            d = np.linalg.norm(q - A - t * e3)
            loc.append(a2 + t * e2 + d * n2)
        loc = np.array(loc)
        # The face's edge along the bevel is no longer an edge; the strip's other three sides are.
        face.edges = [(a, b) for a, b in face.edges
                      if not ((np.allclose(a, a2, atol=1e-7) and np.allclose(b, b2, atol=1e-7)) or
                              (np.allclose(a, b2, atol=1e-7) and np.allclose(b, a2, atol=1e-7)))]
        k = len(loc)
        for i in range(k):
            pa, pb = ch.pos[i], ch.pos[(i + 1) % k]
            shared = min(np.linalg.norm(pa - A), np.linalg.norm(pa - B)) < 1e-9 and min(np.linalg.norm(pb - A), np.linalg.norm(pb - B)) < 1e-9
            if not shared:
                face.edges.append((loc[i], loc[(i + 1) % k]))
        n0 = len(face.pos)
        face.pos = np.concatenate([face.pos, ch.pos])
        face.nrm = np.concatenate([face.nrm, ch.nrm])
        face.loc = np.concatenate([face.loc, loc])
        face.tris = np.concatenate([face.tris, ch.tris + n0])
        merged += 1
    mesh.charts = kept
    print("  %d bevels unfolded onto their faces" % merged)


def layout(mesh, size):
    """Turns each chart to lie long side across, then shelf-packs them all at the highest texel density that fits.
    The little corner triangles of the bevels share one patch per material: each is a few millimetres across."""
    shared = {}
    for ch in mesh.charts:
        # Only the small ones: on a big chamfer a corner is a few centimetres across and shows its own wear.
        ch.tiny = ch.kind == "corner" and np.ptp(ch.pos, axis=0).max() < 0.015
    for i, ch in enumerate(mesh.charts):
        if ch.tiny:
            shared.setdefault(ch.mat, i)
    for ch in mesh.charts:
        lo, hi = ch.loc.min(0), ch.loc.max(0)
        if (hi - lo)[1] > (hi - lo)[0] * 1.05 and "stencil" not in ch.tags and "decal" not in ch.tags:
            ch.loc = np.stack([ch.loc[:, 1], -ch.loc[:, 0]], 1)
            ch.edges = [((a[1], -a[0]), (b[1], -b[0])) for a, b in ch.edges]
        ch.lo, ch.hi = ch.loc.min(0), ch.loc.max(0)
        small = min(ch.hi - ch.lo) < 0.05 or ch.kind in ("edge", "corner")
        ch.pad = 2 if small else 3
        # Fewer texels where few are seen: undersides, cavities, the insides of the skid.
        ch.scale = 1.0
        if ch.frame is not None and ch.frame[0] is not None and ch.nrm[0][1] < -0.7:
            ch.scale = 0.5
        if ch.mat == "dark" or ch.tags.get("minor"):
            ch.scale = 0.5
    placed = [i for i, ch in enumerate(mesh.charts) if not ch.tiny] + list(shared.values())
    order = sorted(placed, key=lambda i: -(mesh.charts[i].hi[1] - mesh.charts[i].lo[1]))
    corner_size = 8

    def dims(ch, dens):
        if ch.tiny:
            return corner_size + 2 * ch.pad, corner_size + 2 * ch.pad
        return (int(math.ceil((ch.hi[0] - ch.lo[0]) * dens * ch.scale)) + 1 + 2 * ch.pad,
                int(math.ceil((ch.hi[1] - ch.lo[1]) * dens * ch.scale)) + 1 + 2 * ch.pad)

    def attempt(dens):
        """Skyline packing: each patch, tallest first, goes where its top ends lowest (then furthest left)."""
        sky = [[0, 0, size]]          # segments of the skyline: x, height, width
        spots = {}
        for i in sorted(order, key=lambda i: (-dims(mesh.charts[i], dens)[1], -dims(mesh.charts[i], dens)[0])):
            w, h = dims(mesh.charts[i], dens)
            if w > size:
                return None
            best = None
            for k in range(len(sky)):
                x = sky[k][0]
                if x + w > size:
                    break
                top, span, j = 0, 0, k
                while span < w:
                    top = max(top, sky[j][1])
                    span += sky[j][2]
                    j += 1
                if top + h <= size and (best is None or (top + h, x) < best[0]):
                    best = ((top + h, x), k, x, top)
            if best is None:
                return None
            _, k, x, top = best
            spots[i] = (x, top, w, h)
            # The new segment over [x, x + w), and whatever is left of the ones it covers.
            new = []
            for sx, sy, sw in sky:
                if sx + sw <= x or sx >= x + w:
                    new.append([sx, sy, sw])
                else:
                    if sx < x:
                        new.append([sx, sy, x - sx])
                    if sx + sw > x + w:
                        new.append([x + w, sy, sx + sw - (x + w)])
            new.append([x, top + h, w])
            new.sort()
            merged = [new[0]]
            for seg in new[1:]:
                if seg[1] == merged[-1][1] and merged[-1][0] + merged[-1][2] == seg[0]:
                    merged[-1][2] += seg[2]
                else:
                    merged.append(seg)
            sky = merged
        return spots

    lo_d, hi_d, best = 150.0, 600.0, None
    for _ in range(14):
        mid = (lo_d + hi_d) / 2
        got = attempt(mid)
        if got is None:
            hi_d = mid
        else:
            lo_d, best = mid, got
    dens = lo_d
    for i, ch in enumerate(mesh.charts):
        if ch.tiny:
            x, y, w, h = best[shared[ch.mat]]
            ch.ox, ch.oy, ch.rect = x + ch.pad, y + ch.pad, (x, y, w, h)
            k = corner_size - 1
            ch.px = np.array([[ch.ox + 0.5, ch.oy + 0.5], [ch.ox + k, ch.oy + 0.5], [ch.ox + 0.5, ch.oy + k]])[:len(ch.pos)]
            continue
        x, y, w, h = best[i]
        ch.ox, ch.oy, ch.rect = x + ch.pad, y + ch.pad, (x, y, w, h)
        ch.dens = dens * ch.scale
        ch.px = np.stack([ch.ox + (ch.loc[:, 0] - ch.lo[0]) * ch.dens, ch.oy + (ch.hi[1] - ch.loc[:, 1]) * ch.dens], 1)
    for ch in mesh.charts:
        if ch.tiny:
            ch.dens = dens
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
    """Ambient occlusion at each texel, against the model itself: depth maps from 64 directions made by splatting every
    texel, then each texel looks up whether something stands above it along each direction."""
    centre = (p.min(0) + p.max(0)) / 2
    rel = p - centre
    rad = np.linalg.norm(rel, axis=1).max() * 1.02
    res = int(min(1600, max(256, 2 * rad / (texel * 1.6))))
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
        # The ground: nothing below it is open sky (the street bounces some back, so it counts for a third).
        ground = d[1] < -0.05
        num[sel] += c * (~hit) * (0.35 if ground else 1.0)
        den[sel] += c
    return num / np.maximum(den, 1e-6)


GLYPHS = {
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
    "A": "01110 10001 10001 11111 10001 10001 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "P": "11110 10001 10001 11110 10000 10000 10000", "S": "01111 10000 10000 01110 00001 00001 11110",
    "U": "10001 10001 10001 10001 10001 10001 01110", "Y": "10001 10001 01010 00100 00100 00100 00100",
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


# MARK: scanned detail

DECK_TILE = 0.75      # metres the diamond-plate scan covers
STREAK_TILE = 1.6     # metres the rain-streak scan covers


def deck_source(dens):
    """Poly Haven's "metal plate" (green-painted diamond plate) at this atlas's texel size: colour (linear), the
    occlusion/roughness/metalness map, and its relief in metres, integrated from the scan's OpenGL normal map."""
    n_px = max(int(round(DECK_TILE * dens)), 32)
    load = lambda k: Image.open(os.path.join(TEXTURES, "metal_%s.jpg" % k)).convert("RGB").resize((n_px, n_px), Image.LANCZOS)
    col = (np.asarray(load("diff"), dtype=np.float64) / 255.0) ** 2.2
    arm = np.asarray(load("arm"), dtype=np.float64) / 255.0
    nn = np.asarray(load("nor"), dtype=np.float64) / 255.0 * 2 - 1
    nz = np.clip(nn[..., 2], 0.25, 1)
    gx, gy = -nn[..., 0] / nz, nn[..., 1] / nz          # height rising per pixel to the right, and down the picture
    ky = np.fft.fftfreq(n_px)[:, None] * 2 * np.pi
    kx = np.fft.fftfreq(n_px)[None, :] * 2 * np.pi
    den = kx ** 2 + ky ** 2
    den[0, 0] = 1
    H = (-1j * kx * np.fft.fft2(gx) - 1j * ky * np.fft.fft2(gy)) / den
    H[0, 0] = 0
    h = np.real(np.fft.ifft2(H))
    lo, hi = np.percentile(h, 1), np.percentile(h, 99)
    h = (h - lo) / max(hi - lo, 1e-9) * 0.0016     # the diamonds stand about 1.6 mm proud
    return col, arm, h


def streak_source():
    """Poly Haven's "rusty painted metal", its dark runs only: rain streaks, 0 to 1."""
    a = np.asarray(Image.open(os.path.join(TEXTURES, "wagon_diff.jpg")).convert("L").resize((512, 512), Image.LANCZOS), dtype=np.float64) / 255.0
    bg = np.percentile(a, 75)
    return np.clip((bg - a) / bg * 1.7 - 0.08, 0, 1)


# MARK: stickers and plates (pictures, no wording)

def _canvas(w, h, scale=4):
    W, H = max(int(w * scale), 8), max(int(h * scale), 8)
    return Image.new("RGBA", (W, H), (0, 0, 0, 0)), W, H


def _down(img, w, h):
    return img.resize((max(int(w), 1), max(int(h), 1)), Image.LANCZOS)


def sticker_electric(w, h):
    """The yellow warning triangle with a lightning bolt."""
    img, W, H = _canvas(w, h)
    d = ImageDraw.Draw(img)
    tri = [(W * 0.5, H * 0.04), (W * 0.97, H * 0.95), (W * 0.03, H * 0.95)]
    d.polygon(tri, fill=(20, 20, 18, 255))
    inner = [(W * 0.5, H * 0.17), (W * 0.865, H * 0.885), (W * 0.135, H * 0.885)]
    d.polygon(inner, fill=(232, 182, 22, 255))
    bolt = [(W * 0.53, H * 0.30), (W * 0.41, H * 0.60), (W * 0.50, H * 0.60), (W * 0.44, H * 0.83), (W * 0.61, H * 0.51),
            (W * 0.52, H * 0.51), (W * 0.60, H * 0.30)]
    d.polygon(bolt, fill=(20, 20, 18, 255))
    return _down(img, w, h)


def plate_data(w, h):
    """A riveted aluminium data plate: an emblem and rows of engraved marks too small to read."""
    img, W, H = _canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W - 1, H - 1], radius=W * 0.05, fill=(176, 178, 174, 255))
    d.rounded_rectangle([W * 0.04, H * 0.06, W * 0.96, H * 0.94], radius=W * 0.03, outline=(40, 42, 40, 255), width=max(2, W // 80))
    for cx, cy in ((0.08, 0.13), (0.92, 0.13), (0.08, 0.87), (0.92, 0.87)):
        r = W * 0.025
        d.ellipse([W * cx - r, H * cy - r, W * cx + r, H * cy + r], fill=(120, 122, 118, 255), outline=(60, 60, 58, 255))
    d.ellipse([W * 0.12, H * 0.22, W * 0.3, H * 0.22 + W * 0.18], outline=(40, 42, 40, 255), width=max(2, W // 60))
    star = [(W * 0.21 + W * 0.07 * math.cos(math.pi / 2 + k * math.pi / 5) * (1 if k % 2 == 0 else 0.42),
             H * 0.22 + W * 0.09 - W * 0.07 * math.sin(math.pi / 2 + k * math.pi / 5) * (1 if k % 2 == 0 else 0.42)) for k in range(10)]
    d.polygon(star, fill=(40, 42, 40, 255))
    rng = np.random.default_rng(5)
    for r, y in enumerate(np.linspace(0.25, 0.82, 6)):
        x = 0.36 if y < 0.5 else 0.12
        while x < 0.86:
            l = rng.uniform(0.03, 0.12)
            d.rectangle([W * x, H * y, W * min(x + l, 0.88), H * (y + 0.045)], fill=(48, 50, 48, 255))
            x += l + 0.025
    return _down(img, w, h)


def sticker_barcode(w, h):
    """A yellowed white asset label: a barcode and a row of marks."""
    img, W, H = _canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], fill=(226, 222, 204, 255))
    rng = np.random.default_rng(9)
    x = W * 0.07
    while x < W * 0.93:
        bw = W * rng.choice([0.008, 0.016, 0.024])
        d.rectangle([x, H * 0.12, x + bw, H * 0.66], fill=(22, 22, 22, 255))
        x += bw + W * rng.choice([0.008, 0.016])
    for k in range(9):
        d.rectangle([W * (0.1 + k * 0.09), H * 0.74, W * (0.1 + k * 0.09) + W * 0.05, H * 0.88], fill=(40, 40, 40, 255))
    return _down(img, w, h)


def sticker_up(w, h):
    """An orange handling label: "this way up" arrows."""
    img, W, H = _canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], fill=(222, 112, 30, 255))
    d.rectangle([W * 0.05, H * 0.07, W * 0.95, H * 0.93], outline=(20, 20, 20, 255), width=max(2, W // 50))
    for cx in (0.32, 0.68):
        d.polygon([(W * cx, H * 0.16), (W * (cx + 0.15), H * 0.45), (W * (cx + 0.05), H * 0.45), (W * (cx + 0.05), H * 0.78),
                   (W * (cx - 0.05), H * 0.78), (W * (cx - 0.05), H * 0.45), (W * (cx - 0.15), H * 0.45)], fill=(20, 20, 20, 255))
        d.rectangle([W * (cx - 0.15), H * 0.82, W * (cx + 0.15), H * 0.87], fill=(20, 20, 20, 255))
    return _down(img, w, h)


def sticker_dollar(w, h):
    """A round green inspection sticker with a "$" in it."""
    img, W, H = _canvas(w, h)
    d = ImageDraw.Draw(img)
    d.ellipse([0, 0, W - 1, H - 1], fill=(40, 140, 70, 255))
    d.ellipse([W * 0.08, H * 0.08, W * 0.92, H * 0.92], outline=(230, 230, 220, 255), width=max(2, W // 18))
    font = ImageFont.load_default(size=int(H * 0.62))
    d.text((W / 2, H / 2), "$", fill=(235, 235, 225, 255), font=font, anchor="mm", stroke_width=max(1, W // 40), stroke_fill=(235, 235, 225, 255))
    return _down(img, w, h)


# Each sticker: how it is drawn, and the roughness and metalness of what it is printed on.
STICKERS = {
    "electric": (sticker_electric, 0.45, 0.0),
    "dataplate": (plate_data, 0.32, 0.85),
    "barcode": (sticker_barcode, 0.5, 0.0),
    "up": (sticker_up, 0.5, 0.0),
    "dollar": (sticker_dollar, 0.45, 0.0),
}


# MARK: painting the atlas

def paint(mesh, size, dens, maps, seed):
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
    kind = np.array([ch.kind for ch in charts])[C]

    def is_(*names):
        return np.isin(mat_id, [MAT_NAMES.index(k) for k in names])

    print("    occlusion over %d texels" % count, flush=True)
    ao = bake_ao(p, n, 1.0 / dens)

    base = np.array([MATS[k][0] for k in MAT_NAMES])
    col = base[mat_id].copy()
    rough = np.array([MATS[k][1] for k in MAT_NAMES])[mat_id].copy()
    metal = np.array([MATS[k][2] for k in MAT_NAMES])[mat_id].copy()
    height = np.zeros(count)
    painted = is_(*PAINTED)
    crate = is_("crate")
    bare_metal = is_("steel", "zinc")
    deck = is_("deck")

    print("    paint", flush=True)
    broad = fbm(p, 1.6, 3, seed + 1)
    grain = vnoise(p, 160, seed + 2) * 2 - 1
    col *= (1 + 0.06 * broad + 0.03 * grain)[:, None]
    rough += 0.05 * broad
    # Each panel painted at its own time: a slightly different olive from the next.
    tint = 1 + 0.035 * np.random.default_rng(seed + 20).standard_normal((len(charts), 3)) * np.array([1.0, 0.8, 1.2])
    col[painted] *= tint[C][painted]
    # Paint touched up and faded unevenly: big soft patches of a slightly different olive.
    mott = fbm(p, 2.2, 3, seed + 3)
    col[painted] *= (1 + 0.08 * mott[painted])[:, None]
    # Sheet steel is never quite flat: the faces of the panels ripple a little.
    flat = painted & (kind == "face")
    height[flat] += 0.0003 * fbm(p[flat], 3.0, 2, seed + 4)
    # Moulded polymer: a fine pebble finish.
    height[crate] += 0.00006 * (vnoise(p[crate], 110, seed + 5) * 2 - 1)
    # Galvanising: a mottle of spangles in the colour and the shine.
    zinc = is_("zinc")
    spang = vnoise(p[zinc], 70, seed + 6)
    col[zinc] *= (0.88 + 0.22 * spang)[:, None]
    rough[zinc] += 0.12 * (spang - 0.5)

    # The deck: the diamond-plate scan, laid flat in metres from the skid's corner.
    if deck.any():
        d_col, d_arm, d_h = deck_source(dens)
        N = d_col.shape[0]
        q = p[deck]
        ix = np.floor((q[:, 0] + 0.9) / DECK_TILE * N).astype(np.int64) % N
        iy = np.floor((q[:, 2] + 0.7) / DECK_TILE * N).astype(np.int64) % N
        # A little darker and greyer than the scan's fresh green, to sit under the cabinet's faded olive.
        dc = d_col[iy, ix]
        lum = dc @ np.array([0.3, 0.6, 0.1])
        col[deck] = (dc * 0.7 + lum[:, None] * 0.3) * 0.85
        rough[deck] = d_arm[iy, ix, 1]
        metal[deck] = d_arm[iy, ix, 2] * 0.8
        ao[deck] *= 0.6 + 0.4 * d_arm[iy, ix, 0]
        height[deck] += d_h[iy, ix]

    # Per chart: how far each texel is from a real edge, and the chart's own marks.
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(charts)))])
    edge_d = np.full(count, 9.0)
    dome = np.zeros(count)          # 0-1 over a bolt head
    bolt_h = np.zeros(count)        # its height, metres
    collar = np.zeros(count)        # the crevice round one
    seam = np.zeros(count)
    scratch = np.zeros(count)
    ridge = np.zeros(count)         # the fuel can's pressed X
    nochips = np.zeros(count, bool)
    rng = np.random.default_rng(seed)
    marks = {}
    for k, ch in enumerate(charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        uv = lc[idx]
        if ch.tags.get("nochips"):
            nochips[idx] = True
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
        pp = p[idx]
        for P, rb in ch.tags.get("bolts3d", []):
            r = np.linalg.norm(pp - np.asarray(P), axis=1)
            prof = np.sqrt(np.clip(1 - (r / rb) ** 2, 0, 1))
            dome[idx] = np.maximum(dome[idx], prof)
            bolt_h[idx] = np.maximum(bolt_h[idx], prof * 0.42 * rb)
            collar[idx] = np.maximum(collar[idx], np.clip(1 - np.abs(r - rb * 1.12) / (rb * 0.3), 0, 1))
        for P0, P1, w in ch.tags.get("seams3d", []):
            P0, P1 = np.asarray(P0), np.asarray(P1)
            e = P1 - P0
            t = np.clip(((pp - P0) @ e) / max(e @ e, 1e-12), 0, 1)
            dist = np.linalg.norm(pp - (P0 + t[:, None] * e), axis=1)
            seam[idx] = np.maximum(seam[idx], np.clip(1 - dist / w, 0, 1))
        size_u, size_v = ch.hi - ch.lo
        if ch.mat in PAINTED + ("crate",) and ch.kind == "face" and min(size_u, size_v) > 0.12:
            for _ in range(rng.integers(1, 5)):
                a = np.array([rng.uniform(ch.lo[0], ch.hi[0]), rng.uniform(ch.lo[1], ch.hi[1])])
                ang = rng.uniform(0, np.pi)
                L = rng.uniform(0.04, 0.22)
                e = np.array([math.cos(ang), math.sin(ang)])
                t = np.clip((uv - a) @ e, 0, L)
                dist = np.linalg.norm(uv - (a + t[:, None] * e), axis=1)
                scratch[idx] = np.maximum(scratch[idx], dist < 0.0014)
        if "bore" in ch.tags:
            r = np.linalg.norm(uv, axis=1)
            rb = ch.tags["bore"]
            inner = r < rb
            col[idx[inner]] = lin(6, 6, 6)
            rough[idx[inner]], metal[idx[inner]] = 0.95, 0.0
            height[idx[inner]] -= 0.002
            near = (r >= rb) & (r < rb * 1.5)
            col[idx[near]] = col[idx[near]] * 0.6
        if "jerry_x" in ch.tags:
            # The pressed X across each broad face, inset from its edges, standing a few millimetres proud.
            c0, ua, va = ch.frame
            cu, cv = (pp - c0) @ ua, (pp - c0) @ va
            hu, hv = ch.tags["jerry_x"]
            dd = []
            for s in (1, -1):
                # Distance to the diagonal from (-hu, -s hv) to (hu, s hv).
                e = unit((2 * hu, 2 * s * hv))
                rel = np.stack([cu + hu, cv + s * hv], 1)
                dd.append(np.abs(rel[:, 0] * e[1] - rel[:, 1] * e[0]))
            dist = np.minimum(*dd)
            inside = (np.abs(cu) < hu) & (np.abs(cv) < hv)
            ridge[idx] = np.where(inside, np.clip(1 - dist / 0.024, 0, 1) ** 1.5, 0)
        if "stencil" in ch.tags or "decal" in ch.tags:
            marks[k] = idx

    # Hazard stripes, square to a fixed direction in space so they run on across bevels.
    hz = np.array([bool(ch.tags.get("hazard")) for ch in charts])[C]
    if hz.any():
        band = np.mod(p[hz] @ np.array([1.0, 1.15, 0.85]) / 0.085, 1.0) < 0.5
        col[hz] = np.where(band[:, None], YELLOW, BLACK)
        rough[hz] = 0.55
        metal[hz] = 0.0

    # Stencils and stickers, drawn in each face's own layout (those faces are never turned in the atlas).
    if marks:
        allowed = np.zeros(count, bool)
        for idx in marks.values():
            allowed[idx] = True
        worn = np.clip(0.72 + 0.5 * fbm(p, 9, 2, seed + 40), 0, 1)
        for colour_key in ("light", "dark", "yellow"):
            img = Image.new("L", (size, size), 0)
            dr = ImageDraw.Draw(img)
            used = False
            for k, idx in marks.items():
                ch = charts[k]
                c0, uax, vax = ch.frame
                for spec in ch.tags.get("stencil", []):
                    if spec.get("colour", "light") != colour_key:
                        continue
                    at = np.asarray(spec["at"]) - c0
                    cu, cv = at @ uax, at @ vax
                    cd = ch.dens
                    for (u0, v0, u1, v1) in stencil_rects(spec["text"], cu, cv, spec["h"], spec.get("aspect", 0.75)):
                        x0, y0 = ch.ox + (u0 - ch.lo[0]) * cd, ch.oy + (ch.hi[1] - v1) * cd
                        x1, y1 = ch.ox + (u1 - ch.lo[0]) * cd, ch.oy + (ch.hi[1] - v0) * cd
                        dr.rectangle([x0, y0, max(x1 - 1, x0), max(y1 - 1, y0)], fill=255)
                    used = True
            if not used:
                continue
            mask = np.asarray(img.filter(ImageFilter.GaussianBlur(0.6)), dtype=np.float64)[rows, cols] / 255.0
            mask *= allowed * worn
            target = {"light": STENCIL, "dark": BLACK, "yellow": YELLOW}[colour_key]
            col = col * (1 - mask[:, None]) + target * mask[:, None]
            rough = rough * (1 - mask) + 0.62 * mask
        layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        shine = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        used = False
        for k, idx in marks.items():
            ch = charts[k]
            c0, uax, vax = ch.frame
            for spec in ch.tags.get("decal", []):
                draw, r_, m_ = STICKERS[spec["kind"]]
                at = np.asarray(spec["at"]) - c0
                cu, cv = at @ uax, at @ vax
                w, h = spec["w"], spec["h"]
                cd = ch.dens
                x0, y0 = ch.ox + (cu - w / 2 - ch.lo[0]) * cd, ch.oy + (ch.hi[1] - (cv + h / 2)) * cd
                pic = draw(w * cd, h * cd)
                layer.alpha_composite(pic, (int(round(x0)), int(round(y0))))
                a = pic.split()[3]
                flat_shine = Image.new("RGBA", pic.size, (int(r_ * 255), int(m_ * 255), 0, 255))
                flat_shine.putalpha(a)
                shine.alpha_composite(flat_shine, (int(round(x0)), int(round(y0))))
                used = True
        if used:
            arr = np.asarray(layer, dtype=np.float64)[rows, cols] / 255.0
            sh = np.asarray(shine, dtype=np.float64)[rows, cols] / 255.0
            a = arr[:, 3] * allowed * np.clip(worn * 1.3, 0, 1)
            col = col * (1 - a[:, None]) + (arr[:, :3] ** 2.2) * a[:, None]
            rough = rough * (1 - a) + sh[:, 0] * a
            metal = metal * (1 - a) + sh[:, 1] * a
            height += 0.00008 * a

    print("    weathering", flush=True)
    # Seams: a dark gap with a little shadow beside it, cut into the normal map too.
    col *= (1 - 0.7 * seam)[:, None]
    height -= 0.0009 * seam

    # Edge wear: every exposed edge rubbed paler in a thin line, and here and there chipped through to the undercoat
    # and bare steel, in a few larger flakes rather than a row of dots. Bare steel has begun to rust.
    chip = fbm(p, 30, 3, seed + 5)
    flake = fbm(p, 9, 3, seed + 15)
    near = np.clip(1 - edge_d / 0.012, 0, 1)
    reach = np.clip(1 - edge_d / 0.028, 0, 1) ** 1.3
    rubbed = np.where(np.isin(kind, ["edge", "corner"]), 1.0, near ** 1.5) * np.clip(0.55 + 0.6 * chip, 0, 1)
    wear = np.where(kind == "corner", 0.5 + 0.35 * chip,
                    np.where(kind == "edge", 0.28 + 0.3 * chip + 0.3 * np.clip(flake, 0, 1), 0.0))
    wear = np.maximum(wear, reach * np.clip(flake - 0.25, 0, 1) * 2.0 + near * np.clip(chip - 0.1, 0, 1) * 1.1)
    # A few knocks out in the middle of the panels as well, low down where boots and crates hit.
    knock = np.clip(fbm(p, 9, 3, seed + 7) - 0.95 + 0.5 * np.clip(1 - p[:, 1] / 0.9, 0, 1) * 0.6, 0, 1)
    wear = np.maximum(wear, knock * 1.4)
    paintlike = (painted | hz) & ~nochips
    pale = paintlike & (rubbed > 0)
    col[pale] = col[pale] * (1 + 0.35 * rubbed[pale, None]) + 0.012 * rubbed[pale, None]
    primer = paintlike & (wear > 0.55)
    bare = paintlike & ((wear > 0.7) | (scratch > 0))
    col[primer] = PRIMER * (1 + 0.1 * grain[primer])[:, None]
    rough[primer] = 0.72
    rusty = np.clip(0.5 + 0.8 * fbm(p, 14, 2, seed + 8), 0, 1)
    steel_c = BARE * (1 + 0.12 * broad + 0.05 * grain)[:, None]
    col[bare] = steel_c[bare] * (1 - rusty[bare, None] * 0.75) + RUST * (rusty[bare, None] * 0.75)
    rough[bare] = 0.32 + 0.4 * rusty[bare] + 0.06 * grain[bare]
    metal[bare] = 0.95 - 0.7 * rusty[bare]
    height[primer] -= 0.00006
    height[bare] -= 0.00014
    # Polymer scuffs paler where it is knocked; it has no paint to lose.
    scuff = crate & ((wear > 0.55) | (scratch > 0))
    col[scuff] = col[scuff] * 1.18 + 0.02
    rough[scuff] += 0.08
    # Paint thins and lightens a little toward every edge.
    col[painted & ~bare] *= (1 + 0.1 * near[painted & ~bare])[:, None]

    # Bolt and rivet heads: painted over with the panel, worn bright on the crown, a dark ring round each.
    head = dome > 0
    col[head] = col[head] * 0.9
    crown = head & (dome > 0.72) & (chip > -0.3) & painted
    col[crown] = col[crown] * 0.5 + BARE * 0.5
    metal[crown] = 0.6
    rough[head] = np.minimum(rough[head], 0.45)
    ring = (~head) & (collar > 0)
    col[ring] *= (1 - 0.45 * collar[ring])[:, None]
    height += bolt_h
    height -= 0.0002 * collar * (~head)

    # The fuel can's X.
    height += 0.003 * ridge
    col *= (1 + 0.05 * ridge)[:, None]

    # Bare metal: grease and finger marks in the shine.
    rough[bare_metal] = rough[bare_metal] + 0.18 * np.clip(fbm(p[bare_metal], 18, 2, seed + 9), -0.5, 1)

    # Grime: dark in crevices, rain streaks running down the upright faces, dust low down and on what faces up.
    occl = 1 - ao
    col = col * (0.6 + 0.4 * ao)[:, None]
    col = col * (1 - 0.35 * occl[:, None]) + GRIME * (0.35 * occl[:, None])
    upright = np.clip(1 - np.abs(n[:, 1]) * 1.4, 0, 1)
    streaks = streak_source()
    S = streaks.shape[0]
    side = np.cross(np.array([0.0, 1.0, 0.0]), n)
    side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-9)
    s_u = np.einsum("ij,ij->i", p, side) + 0.37 * (n[:, 0] > 0.5) + 0.71 * (n[:, 2] < -0.5)
    sx = np.floor(s_u / STREAK_TILE * S).astype(np.int64) % S
    sy = np.floor(-p[:, 1] / STREAK_TILE * S).astype(np.int64) % S
    run = streaks[sy, sx]
    # Heavier under ledges and fixings: what stands proud above a face sheds the water that streaks it.
    run = run * (0.55 + 0.45 * np.clip(fbm(p, (3, 0.6, 3), 2, seed + 10) + 0.4, 0, 1))
    sk = (run * upright * 0.85)[:, None] * (painted | crate | hz)[:, None]
    col = col * (1 - sk) + GRIME * sk
    rough = rough + 0.1 * sk[:, 0]
    # Splashed mud along the foot of every upright face that stands on the deck or the street.
    above = np.where(p[:, 1] > DECK - 0.002, p[:, 1] - DECK, p[:, 1])
    splash = np.clip(1 - above / 0.3, 0, 1) ** 1.6 * upright * np.clip(0.45 + 0.6 * fbm(p, (11, 3, 11), 3, seed + 14), 0, 1)
    splash *= (painted | crate | hz | bare_metal)
    col = col * (1 - 0.45 * splash[:, None]) + lin(84, 72, 54) * (0.45 * splash[:, None])
    rough = rough + 0.15 * splash
    # Sun-faded tops: the paint on what faces the sky is paler and chalkier.
    top = np.clip(n[:, 1], 0, 1) * (painted | crate)
    lum = col @ np.array([0.3, 0.6, 0.1])
    col = col * (1 - 0.25 * top[:, None]) + (lum * 1.15)[:, None] * (0.25 * top[:, None])
    rough = rough + 0.08 * top
    world_y = p[:, 1]
    dust = np.clip(1 - world_y / 1.0, 0, 1) ** 1.8 * np.clip(0.55 + 0.5 * fbm(p, 4, 3, seed + 11), 0, 1)
    dust += 0.22 * np.clip(n[:, 1], 0, 1) * np.clip(0.5 + fbm(p, 7, 2, seed + 12), 0, 1) * ao
    # The deck collects it in the hollows between the diamonds.
    dust[deck] += 0.35 * np.clip(1 - height[deck] / 0.0012, 0, 1) * np.clip(0.6 + fbm(p[deck], 5, 2, seed + 13), 0, 1)
    dust = np.clip(dust, 0, 0.6) * ~is_("glass")
    col = col * (1 - 0.5 * dust[:, None]) + DUST * (0.5 * dust[:, None])
    rough = rough * (1 - dust) + 0.92 * dust
    metal = metal * (1 - 0.6 * dust)

    def full(values, fill):
        out = np.empty((size, size) + values.shape[1:], np.float32)
        out[...] = fill
        out[rows, cols] = values
        return out

    tex_dens = np.array([ch.dens for ch in charts])[C]
    return (full(col, 0.0), full(np.clip(rough, 0.03, 1), 0.6), full(np.clip(metal, 0, 1), 0.0), full(ao, 1.0),
            full(height, 0.0), full(tex_dens, dens), covered)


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


def normal_map(height, dens):
    """The relief as a tangent-space normal map, in the engine's frame (see ENGINE_RED_POINTS_LEFT)."""
    h = height.astype(np.float64)
    h = (2 * h + np.roll(h, 1, 0) + np.roll(h, -1, 0)) / 4
    h = (2 * h + np.roll(h, 1, 1) + np.roll(h, -1, 1)) / 4
    dcol = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * dens / 2     # rise per metre across the picture to the right
    drow = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * dens / 2     # and down it
    r = dcol if ENGINE_RED_POINTS_LEFT else -dcol
    g = drow
    v = np.stack([r, g, np.ones_like(r)], -1)
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v


def write_model(folder, name, prims, generator="Slipstream build_buy_station.py"):
    """One mesh as a .gltf beside its .bin and pictures: a primitive and a material for each of `prims`, each a dict of
    p, n, uv, idx, images (colour, occlusion/roughness/metalness, and a normal map if `normal`) and `emissive`."""
    blob, views, accessors, materials, textures, images, primitives = b"", [], [], [], [], [], []
    every = []
    for k, pr in enumerate(prims):
        p, n, uv = (np.asarray(pr[a], dtype=np.float32) for a in ("p", "n", "uv"))
        idx = np.asarray(pr["idx"], dtype=np.uint32).reshape(-1)
        every.append(p)
        a0 = len(accessors)
        for arr, typ, comp in ((p, "VEC3", 5126), (n, "VEC3", 5126), (uv, "VEC2", 5126), (idx, "SCALAR", 5125)):
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes})
            acc = {"bufferView": len(views) - 1, "componentType": comp, "count": len(arr), "type": typ}
            if arr is p:
                acc["min"], acc["max"] = p.min(0).tolist(), p.max(0).tolist()
            accessors.append(acc)
            blob += arr.tobytes()
        t0 = len(textures)
        for uri in pr["images"]:
            images.append({"uri": uri})
            textures.append({"source": len(images) - 1})
        mat = {"name": pr.get("material", name), "pbrMetallicRoughness": {"baseColorTexture": {"index": t0}, "metallicRoughnessTexture": {"index": t0 + 1},
                                                                         "metallicFactor": 1.0, "roughnessFactor": 1.0}}
        if pr.get("normal"):
            mat["normalTexture"] = {"index": t0 + 2}
        if pr.get("emissive"):
            # Its own light: the picture after the colour and shine (or, with no third picture, the colour itself),
            # times KHR_materials_emissive_strength, which the engine's drawItems adds on top of the lit colour.
            mat["emissiveTexture"] = {"index": t0 + 2 if len(pr["images"]) > 2 and not pr.get("normal") else t0}
            mat["emissiveFactor"] = [1.0, 1.0, 1.0]
            if pr.get("strength"):
                mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": pr["strength"]}}
        materials.append(mat)
        primitives.append({"attributes": {"POSITION": a0, "NORMAL": a0 + 1, "TEXCOORD_0": a0 + 2}, "indices": a0 + 3, "material": k})
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    g = {
        "asset": {"version": "2.0", "generator": generator, "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": primitives}], "materials": materials, "textures": textures, "images": images,
        "accessors": accessors, "bufferViews": views, "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    if any("extensions" in mt for mt in materials):
        g["extensionsUsed"] = ["KHR_materials_emissive_strength"]
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    allp = np.concatenate(every)
    lo, hi = allp.min(0), allp.max(0)
    # Where the loader will put this model's origin, in the frame it was built in: it moves the XZ middle to the origin
    # and the lowest point to y = 0, working in 32-bit floats from the vertices as written.
    half = np.float32(0.5)
    origin = [float((lo[0] + hi[0]) * half), float(lo[1]), float((lo[2] + hi[2]) * half)]
    tris = sum(len(np.asarray(pr["idx"]).reshape(-1)) // 3 for pr in prims)
    return origin, tris, lo, hi


def write_deck_textures(folder, name):
    """The deck's own tiling pictures, from the scan: greyed and darkened a little to sit under the cabinet's faded
    olive, dust settled between the diamonds, and the normal map turned into the engine's frame."""
    n_px = 1024
    load = lambda k: Image.open(os.path.join(TEXTURES, "metal_%s.jpg" % k)).convert("RGB").resize((n_px, n_px), Image.LANCZOS)
    col = (np.asarray(load("diff"), dtype=np.float64) / 255.0) ** 2.2
    arm = np.asarray(load("arm"), dtype=np.float64) / 255.0
    nn = np.asarray(load("nor"), dtype=np.float64) / 255.0 * 2 - 1
    _, _, h = deck_source(n_px / DECK_TILE)
    lum = col @ np.array([0.3, 0.6, 0.1])
    col = (col * 0.7 + lum[..., None] * 0.3) * 0.85
    low = np.clip(1 - h / 0.0011, 0, 1)
    rng = np.random.default_rng(17)
    blot = np.asarray(Image.fromarray((rng.random((n_px // 8, n_px // 8)) * 255).astype(np.uint8)).resize((n_px, n_px), Image.BICUBIC), dtype=np.float64) / 255.0
    dust = np.clip(low * (0.25 + 0.4 * blot), 0, 0.5)
    col = col * (1 - dust[..., None]) + DUST * dust[..., None]
    rough = arm[..., 1] * (1 - dust) + 0.92 * dust
    metal = arm[..., 2] * 0.8 * (1 - dust)
    if ENGINE_RED_POINTS_LEFT:
        nn[..., 0] = -nn[..., 0]
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_deck_albedo.jpg"), quality=92)
    Image.fromarray((np.clip(np.stack([arm[..., 0], rough, metal], -1), 0, 1) * 255 + 0.5).astype(np.uint8)).save(
        os.path.join(folder, name + "_deck_orm.jpg"), quality=92)
    Image.fromarray((np.clip(nn * 0.5 + 0.5, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_deck_normal.jpg"), quality=95)
    return [name + "_deck_albedo.jpg", name + "_deck_orm.jpg", name + "_deck_normal.jpg"]


def write_static(name, mesh, size, seed, extra=()):
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    cull_hidden(mesh)
    merge_bevels(mesh)
    # The deck tiles its own scan; everything else shares the atlas.
    deck = Mesh()
    deck.charts = [ch for ch in mesh.charts if ch.mat == "deck"]
    mesh.charts = [ch for ch in mesh.charts if ch.mat != "deck"]
    dens = layout(mesh, size)
    print("  %d charts, %d triangles, %.0f texels/m" % (len(mesh.charts), mesh.triangles(), dens), flush=True)
    maps = raster_uv(mesh, size)
    col, rough, metal, ao, height, tdens, covered = paint(mesh, size, dens, maps, seed)
    col, rough, metal, ao, height, tdens = dilate([col, rough, metal, ao, height, tdens], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)
    nm = normal_map(height, tdens)
    Image.fromarray((np.clip(nm * 0.5 + 0.5, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_normal.jpg"), quality=95)

    def arrays(charts, uv_of):
        p = np.concatenate([ch.pos for ch in charts])
        n = np.concatenate([ch.nrm for ch in charts])
        uv = np.concatenate([uv_of(ch) for ch in charts])
        offsets = np.cumsum([0] + [len(ch.pos) for ch in charts])
        idx = np.concatenate([ch.tris + offsets[k] for k, ch in enumerate(charts)])
        return {"p": p, "n": n, "uv": uv, "idx": idx}

    body = arrays(mesh.charts, lambda ch: ch.px / size)
    body.update(images=[name + "_albedo.jpg", name + "_orm.jpg", name + "_normal.jpg"], normal=True, material=name)
    plate = arrays(deck.charts, lambda ch: np.stack([(ch.pos[:, 0] + PX) / DECK_TILE, (ch.pos[:, 2] + PZ) / DECK_TILE], 1))
    plate.update(images=write_deck_textures(folder, name), normal=True, material=name + "_deck")
    origin, tris, lo, hi = write_model(folder, name, [body, plate] + list(extra))
    print("%-20s %6d triangles, %3.0f x %3.0f x %3.0f cm, %d px atlas at %.0f texels/m" % (name, tris, *((hi - lo) * 100), size, dens), flush=True)
    return origin, tris, lo, hi


# MARK: the station
#
# The skid fills the footprint, 1.8 m along X by 1.4 m deep; the cabinet stands on it left of middle with its front
# (+Z) toward the long edge; the cases and the fuel can stand on the right.

PX, PZ = 0.9, 0.7             # half the skid's size
DECK = 0.15                   # the deck's top
CX, CZ = -0.30, -0.12         # middle of the cabinet's base, on the deck
HW, HD = 0.5, 0.4             # half its width and depth
LEFT, RIGHT, BACK, FRONT = CX - HW, CX + HW, CZ - HD, CZ + HD
CAB_TOP = 1.90                # the body's top, above the deck (the roof cap adds 7.5 cm)


def Y(v):
    return DECK + v


# The screen: on the housing's face, which leans back a little toward someone standing in front.
SCREEN_PLANE = Plane((CX, Y(1.13), FRONT + 0.11), (1, 0, 0), (0, 0.62, -0.06))
SCREEN_A, SCREEN_B = (-0.33, 0.33), (0.08, 0.545)
# The console's sloping top, from its front edge up toward the cabinet.
CONSOLE_PLANE = Plane((CX, Y(1.045), FRONT + 0.165), (1, 0, 0), (0, 0.075, -0.165))
SIGN_Y = (Y(2.16), Y(2.54))
SIGN_HALF = 0.28              # half the width of each face of the light box, between its corner posts
SIGN_OUT = 0.302              # how far each lit face stands from the mast
SIGN_POST = 0.31              # the corner posts' outer faces
BEACON_HOUSING = Y(2.90)      # the top of the mast, where the beacon's housing stands
BEACON_BASE = BEACON_HOUSING + 0.062   # where the lens sits on its housing (the beacon's pivot)
BEACON_R = 0.068


def skid(m):
    # The deck: one plate of diamond plate over the frame, bolted down round its edge.
    deck_bolts = bolt_rect(-PX, PX, -PZ, PZ, DECK, 0.035, 0.3, 0.008)
    box(m, -PX, PX, DECK - 0.012, DECK, -PZ, PZ, "frame", bevel=0.003, face_mats={"+y": "deck"}, skip=("-y",),
        tags={"bolts3d": deck_bolts})
    # The frame: C-channel all round, its top flange striped, its web set back in shadow.
    stripes = {"hazard": True}
    pockets = (-0.5, 0.5)
    for s in (-1, 1):
        zo, zi = s * PZ, s * (PZ - 0.075)
        z0, z1 = min(zo, zi), max(zo, zi)
        box(m, -PX, PX, 0.098, DECK - 0.012, z0, z1, "frame", bevel=0.004, face_tags={"+z" if s > 0 else "-z": stripes})
        box(m, -PX, PX, 0.0, 0.018, z0, z1, "frame", bevel=0.003, skip=("-y",))
        wz0, wz1 = sorted((s * (PZ - 0.075), s * (PZ - 0.065)))
        # The web, broken where the fork pockets pass through.
        cuts = [-PX + 0.01] + [v for c in pockets for v in (c - 0.12, c + 0.12)] + [PX - 0.01]
        for k in range(0, len(cuts), 2):
            box(m, cuts[k], cuts[k + 1], 0.018, 0.098, wz0, wz1, "frame", bevel=0.002, tags={"minor": True})
        for c in pockets:
            # A fork pocket: a square tube running in under the deck, dark inside.
            tz0, tz1 = sorted((s * PZ, s * (PZ - 0.32)))
            for wx in (c - 0.128, c + 0.12):
                box(m, wx, wx + 0.008, 0.018, 0.098, tz0, tz1, "frame", bevel=0.002, tags={"minor": True})
            box(m, c - 0.12, c + 0.12, 0.092, 0.098, *sorted((s * (PZ - 0.075), s * (PZ - 0.32))), "frame", bevel=0.0, tags={"minor": True})
            box(m, c - 0.12, c + 0.12, 0.018, 0.024, *sorted((s * (PZ - 0.075), s * (PZ - 0.32))), "frame", bevel=0.0, tags={"minor": True})
            bz0, bz1 = sorted((s * (PZ - 0.32), s * (PZ - 0.315)))
            box(m, c - 0.12, c + 0.12, 0.018, 0.098, bz0, bz1, "dark", bevel=0.0)
    for s in (-1, 1):
        xo, xi = s * PX, s * (PX - 0.075)
        x0, x1 = min(xo, xi), max(xo, xi)
        zr = (-PZ + 0.075, PZ - 0.075)
        box(m, x0, x1, 0.098, DECK - 0.012, *zr, "frame", bevel=0.004, face_tags={"+x" if s > 0 else "-x": stripes})
        box(m, x0, x1, 0.0, 0.018, *zr, "frame", bevel=0.003, skip=("-y",))
        wx0, wx1 = sorted((s * (PX - 0.075), s * (PX - 0.065)))
        box(m, wx0, wx1, 0.018, 0.098, *zr, "frame", bevel=0.002, tags={"minor": True})
    # Lashing rings folded flat on the deck, one at the middle of each edge, each in its welded bracket.
    for x, z, along in ((PX - 0.07, 0.0, "z"), (-(PX - 0.07), 0.0, "z"), (0.0, PZ - 0.07, "x"), (0.0, -(PZ - 0.07), "x")):
        hx, hz = (0.012, 0.03) if along == "z" else (0.03, 0.012)
        box(m, x - hx, x + hx, DECK, DECK + 0.022, z - hz, z + hz, "frame", bevel=0.003)
        dx, dz = (np.sign(x) * -0.04, 0.0) if along == "z" else (0.0, np.sign(z) * -0.04)
        torus(m, (x + dx, DECK + 0.007, z + dz), (0, 1, 0), 0.032, 0.0065, "steel", sides=18, ring=8)


def cabinet(m):
    x0, x1, z0, z1 = LEFT, RIGHT, BACK, FRONT
    # The foot: a plinth set in under the body, and an angle bracket bolted to the deck at each corner.
    box(m, x0 + 0.02, x1 - 0.02, DECK, Y(0.08), z0 + 0.02, z1 - 0.02, "frame", bevel=0.006, skip=("-y",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            cx, cz = (x1 if sx > 0 else x0), (z1 if sz > 0 else z0)
            bolts = [((cx + sx * 0.045, Y(0.01), cz - sz * 0.03), 0.011), ((cx - sx * 0.03, Y(0.01), cz + sz * 0.045), 0.011)]
            box(m, cx - 0.065, cx + 0.065, DECK, Y(0.01), cz - 0.065, cz + 0.065, "frame", bevel=0.003, skip=("-y",),
                tags={"bolts3d": bolts})
    # The body.
    front_seams = seam_rect(Plane((CX, 0, z1), (1, 0, 0), (0, 1, 0)), -0.43, 0.43, Y(0.11), Y(0.41))
    body_tags = {
        "+z": {"seams3d": front_seams},
        "-x": {"decal": [{"kind": "dollar", "at": (x0, Y(1.36), CZ + 0.31), "w": 0.075, "h": 0.075}]},
    }
    box(m, x0, x1, Y(0.08), Y(CAB_TOP), z0, z1, "paint", bevel=0.022, skip=("-y",), face_tags=body_tags)
    # Angle-iron guards down every upright corner, riveted on.
    for sx in (-1, 1):
        for sz in (-1, 1):
            cx, cz = (x1 if sx > 0 else x0), (z1 if sz > 0 else z0)
            ys = (Y(0.08), Y(CAB_TOP))
            rv = bolt_line((cx - sx * 0.036, Y(0.2), cz + sz * 0.008), (cx - sx * 0.036, Y(CAB_TOP - 0.12), cz + sz * 0.008), 0.16, 0.0075)
            box(m, *sorted((cx - sx * 0.072, cx + sx * 0.006)), *ys, *sorted((cz, cz + sz * 0.008)), "frame", bevel=0.003,
                tags={"bolts3d": rv})
            rv = bolt_line((cx + sx * 0.008, Y(0.2), cz - sz * 0.036), (cx + sx * 0.008, Y(CAB_TOP - 0.12), cz - sz * 0.036), 0.16, 0.0075)
            box(m, *sorted((cx, cx + sx * 0.008)), *ys, *sorted((cz - sz * 0.072, cz + sz * 0.006)), "frame", bevel=0.003,
                tags={"bolts3d": rv})
    # The roof: a cap overhanging all round, bolted down.
    rx0, rx1, rz0, rz1 = x0 - 0.018, x1 + 0.018, z0 - 0.018, z1 + 0.018
    box(m, rx0, rx1, Y(CAB_TOP), Y(CAB_TOP + 0.075), rz0, rz1, "frame", bevel=0.01,
        tags={"bolts3d": bolt_rect(rx0, rx1, rz0, rz1, Y(CAB_TOP + 0.075), 0.035, 0.16, 0.009)})
    hood(m, rx0, rx1, z1)
    screen_housing(m)
    console(m)
    chute(m)
    # The intake louvre low on the front, in the lower service panel, and the panel's lock.
    vent(m, (CX, Y(0.25), z1), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.62, 0.22, slats=7)
    lathe(m, (CX + 0.39, Y(0.26), z1), (0, 0, 1), [(0, 0.02), (0.008, 0.02), (0.008, 0.014), (0.016, 0.014)], "steel", 18,
          cap_tags={"bore": 0.004})
    right_side(m)
    left_side(m)
    back_side(m)
    roof(m)


def hood(m, rx0, rx1, z1):
    """A rain hood over the screen: a sloping canopy, a fascia with "SUPPLY" on it, and a cheek either side."""
    hz0, hz1 = z1 + 0.018, z1 + 0.21
    yb, yf, t = Y(CAB_TOP + 0.072), Y(CAB_TOP + 0.035), 0.018
    hexa(m, [(rx0, yb - t, hz0), (rx1, yb - t, hz0), (rx0, yb, hz0), (rx1, yb, hz0),
             (rx0, yf - t, hz1), (rx1, yf - t, hz1), (rx0, yf, hz1), (rx1, yf, hz1)], "frame", bevel=0.006,
         tags={"bolts3d": bolt_line((rx0 + 0.06, yb - (yb - yf) * 0.03 / (hz1 - hz0), hz0 + 0.03),
                                    (rx1 - 0.06, yb - (yb - yf) * 0.03 / (hz1 - hz0), hz0 + 0.03), 0.14, 0.008)})
    fascia = {"stencil": [{"text": "SUPPLY", "at": (CX, Y(1.875), hz1), "h": 0.085}]}
    box(m, rx0, rx1, Y(1.80), yf + 0.006, hz1 - 0.02, hz1, "frame", bevel=0.006, face_tags={"+z": fascia})
    for xa, xb in ((rx0 - 0.004, rx0 + 0.008), (rx1 - 0.008, rx1 + 0.004)):
        hexa(m, [(xa, Y(1.60), z1 - 0.03), (xb, Y(1.60), z1 - 0.03), (xa, Y(CAB_TOP - 0.005), z1 - 0.03), (xb, Y(CAB_TOP - 0.005), z1 - 0.03),
                 (xa, Y(1.80), hz1 - 0.02), (xb, Y(1.80), hz1 - 0.02), (xa, yf - t, hz1 - 0.02), (xb, yf - t, hz1 - 0.02)],
             "frame", bevel=0.003)
    # The housing of the LED bar under the canopy, behind the fascia.
    box(m, CX - 0.42, CX + 0.42, Y(1.885), yf - t + 0.002, hz1 - 0.06, hz1 - 0.02, "plastic", bevel=0.004)


def screen_housing(m):
    sp = SCREEN_PLANE
    # The housing: a wedge out of the front, deeper at the bottom, so the screen leans back toward the user.
    zb, zt = FRONT + 0.11, FRONT + 0.05
    sx0, sx1 = CX - 0.428, CX + 0.428
    hexa(m, [(sx0, Y(1.13), FRONT), (sx1, Y(1.13), FRONT), (sx0, Y(1.75), FRONT), (sx1, Y(1.75), FRONT),
             (sx0, Y(1.13), zb), (sx1, Y(1.13), zb), (sx0, Y(1.75), zt), (sx1, Y(1.75), zt)], "frame", bevel=0.012)
    # The armoured bezel round the glass, held by a tamper-proof bolt at each corner.
    corner_bolts = [(sp.at(a, b, 0.022), 0.009) for a in (-0.365, 0.365) for b in (0.055, 0.57)]
    a0, a1 = SCREEN_A
    b0, b1 = SCREEN_B
    for qa0, qa1, qb0, qb1 in ((-0.40, a0, 0.03, 0.595), (a1, 0.40, 0.03, 0.595), (a0, a1, b1, 0.595), (a0, a1, 0.03, b0)):
        slab(m, sp.quad(qa0, qa1, qb0, qb1), 0.022, "frame", sp.n, bevel=0.006, tags={"bolts3d": corner_bolts})
    # A camera above the screen.
    lathe(m, sp.at(0.0, 0.57, 0.022), sp.n, [(0, 0.016), (0.008, 0.016), (0.008, 0.009)], "plastic", 18)
    lathe(m, sp.at(0.0, 0.57, 0.03), sp.n, [(0, 0.0085), (0.003, 0.0085), (0.006, 0.006), (0.0075, 0.0)], "glass", 18)


def console(m):
    cp = CONSOLE_PLANE
    cx0, cx1 = CX - 0.428, CX + 0.428
    hexa(m, [(cx0, Y(0.95), FRONT), (cx1, Y(0.95), FRONT), (cx0, Y(1.12), FRONT), (cx1, Y(1.12), FRONT),
             (cx0, Y(1.00), FRONT + 0.165), (cx1, Y(1.00), FRONT + 0.165), (cx0, Y(1.045), FRONT + 0.165), (cx1, Y(1.045), FRONT + 0.165)],
         "frame", bevel=0.012)
    # The keypad: twelve stainless keys in a black surround.
    cp.block(m, -0.335, -0.095, 0.022, 0.165, -0.002, 0.004, "plastic", bevel=0.003)
    for i in range(4):
        for j in range(3):
            a = -0.215 + (j - 1) * 0.072
            b = 0.04 + i * 0.034
            cp.block(m, a - 0.029, a + 0.029, b - 0.0125, b + 0.0125, 0.003, 0.011, "steel", bevel=0.003)
    # The card reader: a block with a slot in its face and a lamp on top.
    cp.block(m, -0.035, 0.085, 0.05, 0.155, -0.002, 0.05, "plastic", bevel=0.008)
    cp.block(m, -0.015, 0.065, 0.047, 0.0505, 0.022, 0.029, "dark", bevel=0.0)
    # The palm reader: a glass pad in a black frame (the pad itself is lit).
    cp.block(m, 0.12, 0.345, 0.03, 0.16, -0.002, 0.012, "plastic", bevel=0.005)


def chute(m):
    """The dispensing chute: a box out of the front with an opening, a steel flap hinged inside at the top swung back,
    a rubber mat on its floor and hazard stripes on its sill."""
    z1 = FRONT
    hx0, hx1 = CX - 0.31, CX + 0.31
    ox0, ox1 = CX - 0.25, CX + 0.25
    box(m, hx0, hx1, Y(0.82), Y(0.88), z1, z1 + 0.10, "frame", bevel=0.008)
    box(m, hx0, hx1, Y(0.44), Y(0.50), z1, z1 + 0.10, "frame", bevel=0.008, face_tags={"+z": {"hazard": True}})
    box(m, ox0, ox1, Y(0.50), Y(0.506), z1, z1 + 0.096, "rubber", bevel=0.002)
    box(m, hx0, ox0, Y(0.50), Y(0.82), z1, z1 + 0.10, "frame", bevel=0.006)
    box(m, ox1, hx1, Y(0.50), Y(0.82), z1, z1 + 0.10, "frame", bevel=0.006)
    box(m, ox0, ox1, Y(0.50), Y(0.82), z1, z1 + 0.003, "dark", bevel=0.0)
    hinge = np.array([CX, Y(0.812), z1 + 0.088])
    ang = math.radians(23)
    down = np.array([0.0, -math.cos(ang), -math.sin(ang)])
    L = 0.215
    outn = unit(np.cross(down, (1.0, 0.0, 0.0)))
    obox(m, hinge + down * L / 2, ((1, 0, 0), down, outn), (0.244, L / 2, 0.003), "steel", bevel=0.002)
    cylinder(m, (ox0 + 0.002, hinge[1], hinge[2]), (ox1 - 0.002, hinge[1], hinge[2]), 0.0075, "steel", 12)
    # The ready light's housing along the top of the opening.
    box(m, CX - 0.21, CX + 0.21, Y(0.842), Y(0.862), z1 + 0.10, z1 + 0.104, "plastic", bevel=0.0015)


def right_side(m):
    x1 = RIGHT
    door = {"+x": {"decal": [{"kind": "electric", "at": (x1 + 0.008, Y(1.36), CZ + 0.04), "w": 0.17, "h": 0.15},
                             {"kind": "dataplate", "at": (x1 + 0.008, Y(0.62), CZ + 0.09), "w": 0.13, "h": 0.085}]}}
    box(m, x1, x1 + 0.008, Y(0.30), Y(1.62), BACK + 0.10, FRONT - 0.10, "paint2", bevel=0.004, face_tags=door)
    for y in (0.45, 0.96, 1.47):
        cylinder(m, (x1 + 0.014, Y(y) - 0.045, BACK + 0.092), (x1 + 0.014, Y(y) + 0.045, BACK + 0.092), 0.011, "steel", 12)
        box(m, x1 + 0.008, x1 + 0.011, Y(y) - 0.04, Y(y) + 0.04, BACK + 0.098, BACK + 0.14, "steel", bevel=0.001)
    # A paddle handle with its lock.
    lathe(m, (x1 + 0.008, Y(0.98), FRONT - 0.16), (1, 0, 0), [(0, 0.032), (0.008, 0.032), (0.008, 0.026), (0.012, 0.024)], "steel", 20)
    box(m, x1 + 0.016, x1 + 0.032, Y(0.88), Y(1.03), FRONT - 0.172, FRONT - 0.148, "steel", bevel=0.005)


def left_side(m):
    x0 = LEFT
    # A bolted access panel over most of the side, with quarter-turn latches along its front edge.
    pz0, pz1, py0, py1 = BACK + 0.21, FRONT - 0.07, Y(0.14), Y(1.28)
    box(m, x0 - 0.006, x0, py0, py1, pz0, pz1, "paint", bevel=0.004,
        tags={"bolts3d": [((x0 - 0.006, y, z), 0.008) for y in (py0 + 0.03, py1 - 0.03) for z in np.linspace(pz0 + 0.03, pz1 - 0.03, 4)]},
        face_tags={"-x": {"stencil": [{"text": "07", "at": (x0 - 0.006, Y(0.56), CZ + 0.08), "h": 0.17}],
                          "decal": [{"kind": "electric", "at": (x0 - 0.006, Y(0.92), CZ + 0.08), "w": 0.13, "h": 0.115}]}})
    for y in (Y(0.35), Y(0.95)):
        lathe(m, (x0 - 0.006, y, pz1 - 0.035), (-1, 0, 0), [(0, 0.017), (0.006, 0.017), (0.006, 0.012), (0.009, 0.011)], "steel", 16,
              cap_tags={"bore": 0.0035})
    # The exhaust louvre high up.
    vent(m, (x0, Y(1.50), CZ + 0.05), (0, 0, 1), (0, 1, 0), (-1, 0, 0), 0.46, 0.28, slats=6)
    # A yellow grab handle: two stand-offs and a bar.
    for z in (CZ - 0.16, CZ + 0.16):
        cylinder(m, (x0, Y(1.06), z), (x0 - 0.06, Y(1.06), z), 0.012, "yellow", 12)
        lathe(m, (x0, Y(1.06), z), (-1, 0, 0), [(0, 0.03), (0.006, 0.03)], "yellow", 12)
    cylinder(m, (x0 - 0.06, Y(1.06), CZ - 0.172), (x0 - 0.06, Y(1.06), CZ + 0.172), 0.0125, "yellow", 12)
    # The junction box and its conduit down into the deck.
    jz = BACK + 0.15
    jb = [((x0 - 0.065, Y(y), jz + dz), 0.008) for y in (0.875, 0.985) for dz in (-0.055, 0.055)]
    box(m, x0 - 0.065, x0, Y(0.86), Y(1.00), jz - 0.07, jz + 0.07, "frame", bevel=0.008, tags={"bolts3d": jb})
    px = x0 - 0.034
    lathe(m, (px, Y(0.86), jz), (0, -1, 0), [(0, 0.024), (0.022, 0.024)], "zinc", 6)
    cylinder(m, (px, Y(0.84), jz), (px, DECK + 0.03, jz), 0.0175, "zinc", 14)
    lathe(m, (px, DECK, jz), (0, 1, 0), [(0, 0.032), (0.012, 0.032), (0.012, 0.027), (0.03, 0.027)], "zinc", 6)
    for y in (0.32, 0.62):
        lathe(m, (px, Y(y) - 0.012, jz), (0, 1, 0), [(0, 0.0205), (0.024, 0.0205)], "zinc", 14)
        for dz in (-1, 1):
            z0_, z1_ = sorted((jz + dz * 0.018, jz + dz * 0.045))
            box(m, x0 - 0.024, x0, Y(y) - 0.012, Y(y) + 0.012, z0_, z1_, "zinc", bevel=0.002,
                tags={"bolts3d": [((x0 - 0.024, Y(y), jz + dz * 0.034), 0.006)]})


def back_side(m):
    z0 = BACK
    back_tags = {"-z": {"stencil": [{"text": "A-4071", "at": (CX, Y(1.47), z0 - 0.008), "h": 0.07}],
                        "decal": [{"kind": "barcode", "at": (CX + 0.2, Y(1.10), z0 - 0.008), "w": 0.12, "h": 0.07},
                                  {"kind": "electric", "at": (CX - 0.22, Y(1.12), z0 - 0.008), "w": 0.15, "h": 0.13}]}}
    box(m, CX - 0.40, CX + 0.40, Y(0.22), Y(1.70), z0 - 0.008, z0, "paint2", bevel=0.004, face_tags=back_tags)
    for y in (0.4, 1.0, 1.5):
        cylinder(m, (CX + 0.412, Y(y) - 0.04, z0 - 0.014), (CX + 0.412, Y(y) + 0.04, z0 - 0.014), 0.011, "steel", 12)
    for y in (0.75, 1.3):
        lathe(m, (CX - 0.33, Y(y), z0 - 0.008), (0, 0, -1), [(0, 0.022), (0.01, 0.022), (0.01, 0.016), (0.018, 0.016)], "steel", 16,
              cap_tags={"bore": 0.005})
    vent(m, (CX, Y(0.48), z0 - 0.008), (-1, 0, 0), (0, 1, 0), (0, 0, -1), 0.5, 0.2, slats=6)


def roof(m):
    top = Y(CAB_TOP + 0.075)
    # Lifting lugs, one each end.
    for x in (CX - 0.38, CX + 0.38):
        box(m, x - 0.008, x + 0.008, top, top + 0.07, CZ - 0.045, CZ + 0.045, "frame", bevel=0.004,
            face_tags={"+x": {"bore": 0.016, "nochips": False}, "-x": {"bore": 0.016}})
        box(m, x - 0.03, x + 0.03, top, top + 0.008, CZ - 0.06, CZ + 0.06, "frame", bevel=0.003)
    # A whip antenna at the back corner.
    ax, az = RIGHT - 0.08, BACK + 0.08
    lathe(m, (ax, top, az), (0, 1, 0), [(0, 0.022), (0.012, 0.022), (0.03, 0.012), (0.05, 0.008)], "rubber", 14)
    cylinder(m, (ax, top + 0.05, az), (ax, top + 0.56, az), 0.0035, "rubber", 8)
    lathe(m, (ax, top + 0.56, az), (0, 1, 0), [(0, 0.006), (0.006, 0.006), (0.011, 0.0)], "rubber", 8)
    # The mast: a square tube on a bolted flange, braced by four gussets.
    box(m, CX - 0.08, CX + 0.08, top, top + 0.014, CZ - 0.08, CZ + 0.08, "frame", bevel=0.004,
        tags={"bolts3d": [((CX + sx * 0.058, top + 0.014, CZ + sz * 0.058), 0.009) for sx in (-1, 1) for sz in (-1, 1)]})
    box(m, CX - 0.035, CX + 0.035, top + 0.014, BEACON_HOUSING, CZ - 0.035, CZ + 0.035, "frame", bevel=0.006)
    for ax_, s in (("x", 1), ("x", -1), ("z", 1), ("z", -1)):
        a0, a1 = 0.035, 0.08
        yb, yt = top + 0.014, top + 0.12
        if ax_ == "x":
            cs = [(CX + s * a0, yb, CZ - 0.004), (CX + s * a1, yb, CZ - 0.004), (CX + s * a0, yt, CZ - 0.004), (CX + s * a1, yb + 0.01, CZ - 0.004),
                  (CX + s * a0, yb, CZ + 0.004), (CX + s * a1, yb, CZ + 0.004), (CX + s * a0, yt, CZ + 0.004), (CX + s * a1, yb + 0.01, CZ + 0.004)]
        else:
            cs = [(CX - 0.004, yb, CZ + s * a0), (CX + 0.004, yb, CZ + s * a0), (CX - 0.004, yt, CZ + s * a0), (CX + 0.004, yt, CZ + s * a0),
                  (CX - 0.004, yb, CZ + s * a1), (CX + 0.004, yb, CZ + s * a1), (CX - 0.004, yb + 0.01, CZ + s * a1), (CX + 0.004, yb + 0.01, CZ + s * a1)]
        hexa(m, cs, "frame", bevel=0.002)
    # The light box's frame: a base, a lid that overhangs a little, and a post at each corner.
    y0, y1 = SIGN_Y
    P, L_ = SIGN_POST, SIGN_HALF
    box(m, CX - P, CX + P, y0 - 0.024, y0, CZ - P, CZ + P, "frame", bevel=0.006)
    box(m, CX - P - 0.014, CX + P + 0.014, y1, y1 + 0.03, CZ - P - 0.014, CZ + P + 0.014, "frame", bevel=0.008,
        tags={"bolts3d": bolt_rect(CX - P - 0.014, CX + P + 0.014, CZ - P - 0.014, CZ + P + 0.014, y1 + 0.03, 0.035, 0.2, 0.009)})
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(m, *sorted((CX + sx * L_, CX + sx * P)), y0, y1, *sorted((CZ + sz * L_, CZ + sz * P)), "frame", bevel=0.005)
    # The beacon's housing on top of the mast, and the wire cage round its lens.
    lathe(m, (CX, BEACON_HOUSING, CZ), (0, 1, 0), [(0, 0.092), (0.012, 0.092), (0.012, 0.075), (0.054, 0.075), (0.054, 0.08), (0.062, 0.08)],
          "frame", 24)
    cage_r = 0.086
    rod = 0.0045
    top_y = BEACON_BASE + 0.10 + BEACON_R + 0.012
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        px, pz = CX + cage_r * math.cos(a), CZ + cage_r * math.sin(a)
        cylinder(m, (px, BEACON_BASE - 0.004, pz), (px, top_y - 0.012, pz), rod, "frame", 8)
        # Each rod bends in over the top to the middle.
        cylinder(m, (px, top_y - 0.012, pz), (CX + (px - CX) * 0.15, top_y, CZ + (pz - CZ) * 0.15), rod, "frame", 8)
    torus(m, (CX, BEACON_BASE + 0.05, CZ), (0, 1, 0), cage_r, rod, "frame", sides=24, ring=6)
    lathe(m, (CX, top_y - 0.004, CZ), (0, 1, 0), [(0, 0.014), (0.008, 0.014), (0.012, 0.0)], "frame", 12)


def supplies(m):
    # A tan hard case, its lid's rim standing out round it, latches on its face and a handle on its end.
    ax0, ax1, az0, az1 = 0.25, 0.84, -0.64, -0.08
    ytop = DECK + 0.40
    front = {"stencil": [{"text": "S-04", "at": ((ax0 + ax1) / 2 - 0.08, DECK + 0.155, az1), "h": 0.085, "colour": "dark"}],
             "decal": [{"kind": "up", "at": (ax1 - 0.12, DECK + 0.15, az1), "w": 0.1, "h": 0.075}]}
    box(m, ax0, ax1, DECK, ytop, az0, az1, "crate", bevel=0.03, skip=("-y",), face_tags={"+z": front})
    box(m, ax0 - 0.008, ax1 + 0.008, DECK + 0.28, DECK + 0.305, az0 - 0.008, az1 + 0.008, "crate", bevel=0.006)
    box(m, ax0 - 0.006, ax1 + 0.006, DECK + 0.02, DECK + 0.045, az0 - 0.006, az1 + 0.006, "crate", bevel=0.005, skip=("-y",))
    for x in (ax0 + 0.14, ax1 - 0.14):
        box(m, x - 0.03, x + 0.03, DECK + 0.24, DECK + 0.33, az1 + 0.008, az1 + 0.024, "plastic", bevel=0.004)
    box(m, ax1 + 0.012, ax1 + 0.032, DECK + 0.205, DECK + 0.232, -0.44, -0.28, "plastic", bevel=0.006)
    for z in (-0.455, -0.265):
        box(m, ax1, ax1 + 0.022, DECK + 0.19, DECK + 0.25, z - 0.012, z + 0.012, "plastic", bevel=0.004)
    # An olive steel ammunition case on top of it, turned a little.
    yaw = 0.12
    ex = np.array([math.cos(yaw), 0, -math.sin(yaw)])
    ez = np.array([math.sin(yaw), 0, math.cos(yaw)])
    ey = np.array([0.0, 1.0, 0.0])
    c = np.array([0.53, ytop, -0.37])
    hx, hy, hz = 0.22, 0.12, 0.16
    face_pt = c + ey * 0.1 + ez * hz
    obox(m, c + ey * hy, (ex, ey, ez), (hx, hy, hz), "paint2", bevel=0.012, skip=("-y",),
         face_tags={"+z": {"stencil": [{"text": "556", "at": face_pt, "h": 0.06, "colour": "yellow"}]}})
    obox(m, c + ey * (2 * hy - 0.025), (ex, ey, ez), (hx + 0.006, 0.02, hz + 0.006), "paint2", bevel=0.006)
    for s in (-1, 1):
        cylinder(m, c + ey * (2 * hy + 0.005) + ex * s * 0.09, c + ey * (2 * hy + 0.028) + ex * s * 0.09, 0.006, "steel", 8)
    cylinder(m, c + ey * (2 * hy + 0.028) - ex * 0.096, c + ey * (2 * hy + 0.028) + ex * 0.096, 0.009, "rubber", 10)
    obox(m, c + ey * (2 * hy - 0.05) + ex * (hx + 0.01), (ex, ey, ez), (0.008, 0.035, 0.05), "steel", bevel=0.003)
    fuel_can(m)


def fuel_can(m):
    """A NATO-pattern fuel can: the pressed X on each face, the welded seam round its sides, three handles, the spout."""
    yaw = -0.25
    ex = np.array([math.cos(yaw), 0, -math.sin(yaw)])
    ez = np.array([math.sin(yaw), 0, math.cos(yaw)])
    ey = np.array([0.0, 1.0, 0.0])
    c = np.array([0.67, DECK, 0.47])

    def L(x, y, z):
        return c + ex * x + ey * y + ez * z

    hx, H, hz = 0.17, 0.44, 0.0825
    tags = {"jerry_x": (hx - 0.035, H / 2 - 0.04)}
    stencil = {"stencil": [{"text": "20", "at": L(0.0, 0.07, hz), "h": 0.045, "colour": "yellow"}]}
    fz = dict(tags)
    fz.update(stencil)
    cs = [L(hx if i & 1 else -hx, H if i & 2 else 0.0, hz if i & 4 else -hz) for i in range(8)]
    hexa(m, cs, "paint2", bevel=0.02, skip=("-y",), face_tags={"+z": fz, "-z": tags})
    cs = [L(0.176 if i & 1 else -0.176, H + 0.006 if i & 2 else 0.012, 0.005 if i & 4 else -0.005) for i in range(8)]
    hexa(m, cs, "paint2", bevel=0.003)
    cs = [L(0.1 if i & 1 else -0.1, H + 0.018 if i & 2 else H, 0.03 if i & 4 else -0.03) for i in range(8)]
    hexa(m, cs, "paint2", bevel=0.004)
    for x in (-0.07, 0.0, 0.07):
        for z in (-0.045, 0.045):
            cylinder(m, L(x, H, z), L(x, H + 0.05, z), 0.007, "paint2", 8)
        cylinder(m, L(x, H + 0.05, -0.052), L(x, H + 0.05, 0.052), 0.0105, "paint2", 10)
    lathe(m, L(0.135, H - 0.004, 0), ey, [(0, 0.026), (0.03, 0.026), (0.03, 0.031), (0.05, 0.031), (0.055, 0.02)], "paint2", 16)
    obox(m, L(0.135, H + 0.058, -0.02), (ex, ey, ez), (0.008, 0.006, 0.035), "steel", bevel=0.002)


def build_static():
    m = Mesh()
    skid(m)
    cabinet(m)
    supplies(m)
    return m


# MARK: the lit parts

class Flat:
    """A plain mesh with hand-placed texture coordinates, for the lit parts."""

    def __init__(self, atlas_w, atlas_h):
        self.p, self.n, self.uv, self.idx = [], [], [], []
        self.w, self.h = atlas_w, atlas_h

    def quad(self, corners, rect):
        """Corners bottom-left, bottom-right, top-right, top-left as seen from the side that shows; rect in pixels
        (x0, y0, x1, y1), top-left origin, the picture's top at the quad's top."""
        c = [np.asarray(q, dtype=np.float64) for q in corners]
        nrm = unit(np.cross(c[1] - c[0], c[3] - c[0]))
        x0, y0, x1, y1 = rect
        uvs = [(x0, y1), (x1, y1), (x1, y0), (x0, y0)]
        base = len(self.p)
        for q, (u, v) in zip(c, uvs):
            self.p.append(q)
            self.n.append(nrm)
            self.uv.append((u / self.w, v / self.h))
        self.idx += [(base, base + 1, base + 2), (base, base + 2, base + 3)]

    def lathe(self, p0, profile, sides, rect):
        """Turned about +Y through p0: u round it, v up the profile."""
        p0 = np.asarray(p0, dtype=np.float64)
        x0, y0, x1, y1 = rect
        base = len(self.p)
        n_prof = len(profile)
        lengths = np.concatenate([[0], np.cumsum([math.hypot(profile[k + 1][0] - profile[k][0], profile[k + 1][1] - profile[k][1])
                                                   for k in range(n_prof - 1)])])
        for k, (t, r) in enumerate(profile):
            # The smooth normal: square to the profile, averaged where two steps meet.
            dirs = []
            for a, b in ((k - 1, k), (k, k + 1)):
                if 0 <= a and b < n_prof:
                    dt, dr = profile[b][0] - profile[a][0], profile[b][1] - profile[a][1]
                    dirs.append(unit((dt, -dr)))
            rn, yn = unit(np.sum(dirs, 0))
            for s in range(sides + 1):
                th = 2 * math.pi * s / sides
                radial = np.array([math.cos(th), 0.0, math.sin(th)])
                self.p.append(p0 + radial * r + np.array([0.0, t, 0.0]))
                self.n.append(unit(radial * rn + np.array([0.0, yn, 0.0])))
                v = lengths[k] / lengths[-1]
                self.uv.append(((x0 + (x1 - x0) * s / sides) / self.w, (y1 - (y1 - y0) * v) / self.h))
        for k in range(n_prof - 1):
            for s in range(sides):
                a = base + k * (sides + 1) + s
                b, cc, d = a + 1, a + sides + 2, a + sides + 1
                for tri in ((a, b, cc), (a, cc, d)):
                    pa, pb, pc = (self.p[i] for i in tri)
                    g = np.cross(pb - pa, pc - pa)
                    if np.linalg.norm(g) < 1e-12:
                        continue
                    if np.dot(g, self.n[tri[0]] + self.n[tri[1]] + self.n[tri[2]]) < 0:
                        tri = (tri[0], tri[2], tri[1])
                    self.idx.append(tri)

    def arrays(self):
        return np.array(self.p), np.array(self.n), np.array(self.uv), np.array(self.idx, dtype=np.int64)


# Regions of the glow atlas, in pixels.
R_SCREEN = (0, 0, 1024, 726)
R_SIGN = (0, 731, 432, 1024)
R_PALM = (438, 731, 658, 861)
R_LAMP = (668, 735, 728, 795)
R_LEDBAR = (738, 735, 1020, 755)
R_READY = (738, 765, 1020, 785)


def _rgb(c):
    return tuple(int(v) for v in c)


def draw_pictogram(d, kind, x, y, w, h, fill):
    """Simple item pictograms for the menu: no words."""
    X = lambda f: x + w * f
    Yy = lambda f: y + h * f
    if kind == "rifle":
        d.polygon([(X(0.02), Yy(0.42)), (X(0.22), Yy(0.38)), (X(0.30), Yy(0.30)), (X(0.66), Yy(0.30)), (X(0.68), Yy(0.38)),
                   (X(0.98), Yy(0.38)), (X(0.98), Yy(0.46)), (X(0.62), Yy(0.48)), (X(0.56), Yy(0.52)), (X(0.52), Yy(0.82)),
                   (X(0.44), Yy(0.82)), (X(0.44), Yy(0.54)), (X(0.36), Yy(0.54)), (X(0.30), Yy(0.72)), (X(0.22), Yy(0.70)),
                   (X(0.24), Yy(0.52)), (X(0.04), Yy(0.62))], fill=fill)
        d.rectangle([X(0.38), Yy(0.18), X(0.56), Yy(0.30)], fill=fill)
    elif kind == "pistol":
        d.polygon([(X(0.2), Yy(0.25)), (X(0.85), Yy(0.25)), (X(0.85), Yy(0.45)), (X(0.5), Yy(0.45)), (X(0.48), Yy(0.55)),
                   (X(0.42), Yy(0.85)), (X(0.26), Yy(0.85)), (X(0.32), Yy(0.45)), (X(0.2), Yy(0.45))], fill=fill)
    elif kind == "ammo":
        for k in range(3):
            cx = X(0.28 + k * 0.22)
            d.rectangle([cx - w * 0.07, Yy(0.4), cx + w * 0.07, Yy(0.85)], fill=fill)
            d.polygon([(cx - w * 0.07, Yy(0.38)), (cx + w * 0.07, Yy(0.38)), (cx + w * 0.04, Yy(0.2)), (cx, Yy(0.12)),
                       (cx - w * 0.04, Yy(0.2))], fill=fill)
    elif kind == "plate":
        d.polygon([(X(0.3), Yy(0.12)), (X(0.7), Yy(0.12)), (X(0.8), Yy(0.25)), (X(0.8), Yy(0.6)), (X(0.5), Yy(0.9)),
                   (X(0.2), Yy(0.6)), (X(0.2), Yy(0.25))], fill=fill)
    elif kind == "med":
        d.rounded_rectangle([X(0.18), Yy(0.15), X(0.82), Yy(0.85)], radius=w * 0.08, outline=fill, width=max(3, int(w * 0.06)))
        d.rectangle([X(0.44), Yy(0.28), X(0.56), Yy(0.72)], fill=fill)
        d.rectangle([X(0.3), Yy(0.44), X(0.7), Yy(0.56)], fill=fill)


def draw_screen(w, h):
    """The touchscreen's menu, as the light it gives (linear 0-1)."""
    S = 2
    W, H = w * S, h * S
    img = Image.new("RGB", (W, H), (3, 10, 6))
    d = ImageDraw.Draw(img)
    G, G2, DIM, BG2 = GREEN_UI, (40, 175, 92), (20, 78, 44), (8, 30, 17)
    f = lambda s: ImageFont.load_default(size=int(s * S))
    sx = lambda v: v * S
    # The panel's dead border, then the page.
    d.rectangle([sx(10), sx(10), W - sx(10), H - sx(10)], fill=(5, 18, 10))
    # Header: the "$" coin, the station's name, the player's balance.
    d.rectangle([sx(10), sx(10), W - sx(10), sx(96)], fill=(10, 44, 24))
    d.line([sx(10), sx(96), W - sx(10), sx(96)], fill=G2, width=sx(3))
    d.ellipse([sx(34), sx(20), sx(102), sx(88)], outline=G, width=sx(5))
    d.text((sx(68), sx(55)), "$", fill=G, font=f(48), anchor="mm", stroke_width=sx(2), stroke_fill=G)
    d.text((sx(124), sx(55)), "SUPPLY", fill=G, font=f(46), anchor="lm", stroke_width=sx(1), stroke_fill=G)
    d.text((W - sx(36), sx(55)), "$ 4750", fill=G, font=f(40), anchor="rm", stroke_width=sx(1), stroke_fill=G)
    # Category tabs, as pictograms.
    for k, kind in enumerate(("rifle", "ammo", "plate", "med")):
        x0 = sx(30 + k * 120)
        box_ = [x0, sx(110), x0 + sx(108), sx(156)]
        if k == 0:
            d.rounded_rectangle(box_, radius=sx(8), fill=G2)
            draw_pictogram(d, kind, x0 + sx(14), sx(112), sx(80), sx(42), (4, 26, 12))
        else:
            d.rounded_rectangle(box_, radius=sx(8), outline=DIM, width=sx(3))
            draw_pictogram(d, kind, x0 + sx(14), sx(112), sx(80), sx(42), G2)
    # The list: five items, the second chosen.
    rng = np.random.default_rng(3)
    items = (("rifle", "1200"), ("rifle", "1850"), ("pistol", "450"), ("ammo", "150"), ("plate", "900"))
    for i, (kind, price) in enumerate(items):
        y0 = sx(170 + i * 92)
        row = [sx(30), y0, sx(600), y0 + sx(80)]
        chosen = i == 1
        d.rounded_rectangle(row, radius=sx(10), fill=(18, 74, 40) if chosen else BG2, outline=G if chosen else DIM, width=sx(3))
        d.rounded_rectangle([sx(42), y0 + sx(8), sx(142), y0 + sx(72)], radius=sx(6), fill=(6, 22, 12))
        draw_pictogram(d, kind, sx(46), y0 + sx(10), sx(92), sx(60), G if chosen else G2)
        l1 = rng.uniform(150, 250)
        d.rounded_rectangle([sx(158), y0 + sx(18), sx(158 + l1), y0 + sx(34)], radius=sx(6), fill=G if chosen else G2)
        l2 = rng.uniform(90, 200)
        d.rounded_rectangle([sx(158), y0 + sx(46), sx(158 + l2), y0 + sx(58)], radius=sx(5), fill=DIM if not chosen else G2)
        d.text((sx(586), y0 + sx(41)), "$" + price, fill=G if chosen else G2, font=f(34), anchor="rm", stroke_width=sx(1),
               stroke_fill=G if chosen else G2)
    # The chosen item: its picture, three stat bars and the buy button with its price.
    d.rounded_rectangle([sx(620), sx(170), sx(994), sx(630)], radius=sx(12), fill=(6, 24, 13), outline=DIM, width=sx(3))
    draw_pictogram(d, "rifle", sx(640), sx(196), sx(334), sx(150), G)
    for k, frac in enumerate((0.78, 0.55, 0.66)):
        y0 = sx(372 + k * 46)
        d.rounded_rectangle([sx(646), y0, sx(716), y0 + sx(20)], radius=sx(5), fill=DIM)
        d.rounded_rectangle([sx(730), y0, sx(968), y0 + sx(20)], radius=sx(5), outline=DIM, width=sx(2))
        d.rounded_rectangle([sx(730), y0, sx(730 + 238 * frac), y0 + sx(20)], radius=sx(5), fill=G2)
    d.rounded_rectangle([sx(646), sx(530), sx(968), sx(608)], radius=sx(14), fill=G)
    d.text((sx(807), sx(569)), "$1850", fill=(4, 30, 12), font=f(50), anchor="mm", stroke_width=sx(2), stroke_fill=(4, 30, 12))
    # Footer: the player's loadout slots, two filled.
    for k in range(6):
        x0 = sx(30 + k * 98)
        d.rounded_rectangle([x0, sx(650), x0 + sx(86), sx(708)], radius=sx(8), outline=DIM if k > 1 else G2, width=sx(3))
        if k < 2:
            draw_pictogram(d, ("rifle", "plate")[k], x0 + sx(6), sx(654), sx(74), sx(50), G2)
    d.rounded_rectangle([sx(640), sx(660), sx(994), sx(698)], radius=sx(8), fill=BG2, outline=DIM, width=sx(2))
    d.rounded_rectangle([sx(646), sx(666), sx(646 + 230), sx(692)], radius=sx(6), fill=G2)
    img = img.resize((w, h), Image.LANCZOS)
    a = (np.asarray(img, dtype=np.float64) / 255.0) ** 2.2
    # The light spreads a little in the glass, the backlight is brighter in the middle, and fine scan lines.
    glow = (np.asarray(img.filter(ImageFilter.GaussianBlur(7)), dtype=np.float64) / 255.0) ** 2.2
    a = a + 0.35 * glow
    yy, xx = np.mgrid[0:h, 0:w]
    vign = 1 - 0.22 * (((xx / w - 0.5) * 2) ** 2 + ((yy / h - 0.5) * 2) ** 2) / 2
    a *= vign[..., None]
    a *= (1 - 0.08 * (yy % 3 == 0))[..., None]
    a += np.array([0.004, 0.012, 0.007])
    return np.clip(a, 0, 1)


def draw_sign(w, h):
    """One face of the light box: a big "$" in a ring on smoked acrylic, lit from inside."""
    S = 3
    W, H = w * S, h * S
    img = Image.new("RGB", (W, H), (0, 0, 0))
    d = ImageDraw.Draw(img)
    G = GREEN_UI
    d.rounded_rectangle([S * 10, S * 10, W - S * 10, H - S * 10], radius=S * 16, outline=G, width=S * 7)
    r = H * 0.36
    d.ellipse([W / 2 - r, H / 2 - r, W / 2 + r, H / 2 + r], outline=G, width=S * 9)
    d.text((W / 2, H / 2 + S * 2), "$", fill=G, font=ImageFont.load_default(size=int(H * 0.6)), anchor="mm", stroke_width=S * 6, stroke_fill=G)
    img = img.resize((w, h), Image.LANCZOS)
    a = (np.asarray(img, dtype=np.float64) / 255.0) ** 2.2
    glow = (np.asarray(img.filter(ImageFilter.GaussianBlur(9)), dtype=np.float64) / 255.0) ** 2.2
    # Smoked acrylic: dark, a faint green where the light inside reaches it.
    yy, xx = np.mgrid[0:h, 0:w]
    hot = np.exp(-(((xx / w - 0.5) / 0.45) ** 2 + ((yy / h - 0.5) / 0.6) ** 2))
    back = np.array([0.006, 0.03, 0.012])[None, None, :] * (0.5 + hot[..., None])
    return np.clip(np.maximum(a, back) + 0.45 * glow, 0, 1)


def draw_palm(w, h):
    S = 3
    W, H = w * S, h * S
    img = Image.new("RGB", (W, H), (4, 16, 9))
    d = ImageDraw.Draw(img)
    G, DIM = GREEN_UI, (16, 60, 32)
    for k in range(1, 12):
        d.line([W * k / 12, 0, W * k / 12, H], fill=DIM, width=S)
    for k in range(1, 8):
        d.line([0, H * k / 8, W, H * k / 8], fill=DIM, width=S)
    # A hand's outline: the palm and four fingers and a thumb.
    cx, cy = W * 0.46, H * 0.62
    d.rounded_rectangle([cx - W * 0.14, cy - H * 0.2, cx + W * 0.14, cy + H * 0.3], radius=W * 0.06, outline=G, width=S * 3)
    for k, (dx, lh) in enumerate(((-0.105, 0.36), (-0.035, 0.44), (0.035, 0.42), (0.105, 0.34))):
        d.rounded_rectangle([cx + W * dx - W * 0.03, cy - H * 0.2 - H * lh, cx + W * dx + W * 0.03, cy - H * 0.17], radius=W * 0.03,
                            outline=G, width=S * 3)
    d.rounded_rectangle([cx + W * 0.15, cy - H * 0.12, cx + W * 0.3, cy - H * 0.04], radius=W * 0.03, outline=G, width=S * 3)
    d.rectangle([0, H * 0.45, W, H * 0.5], fill=(150, 255, 190))
    img = img.resize((w, h), Image.LANCZOS)
    a = (np.asarray(img, dtype=np.float64) / 255.0) ** 2.2
    glow = (np.asarray(img.filter(ImageFilter.GaussianBlur(4)), dtype=np.float64) / 255.0) ** 2.2
    return np.clip(a + 0.4 * glow, 0, 1)


def glow_atlas():
    col = np.zeros((GLOW_ATLAS, GLOW_ATLAS, 3))
    rough = np.full((GLOW_ATLAS, GLOW_ATLAS), 0.3)

    def put(rect, arr, r):
        x0, y0, x1, y1 = rect
        col[y0:y1, x0:x1] = arr
        rough[y0:y1, x0:x1] = r

    put(R_SCREEN, draw_screen(R_SCREEN[2] - R_SCREEN[0], R_SCREEN[3] - R_SCREEN[1]), 0.1)
    put(R_SIGN, draw_sign(R_SIGN[2] - R_SIGN[0], R_SIGN[3] - R_SIGN[1]), 0.18)
    put(R_PALM, draw_palm(R_PALM[2] - R_PALM[0], R_PALM[3] - R_PALM[1]), 0.08)
    g = (np.array(GREEN_UI) / 255.0) ** 2.2
    w, h = R_LAMP[2] - R_LAMP[0], R_LAMP[3] - R_LAMP[1]
    yy, xx = np.mgrid[0:h, 0:w]
    rr = np.hypot(xx / w - 0.5, yy / h - 0.5) * 2
    put(R_LAMP, g * np.clip(1.25 - rr, 0.3, 1)[..., None], 0.2)
    # The LED bar: a row of hot white-green points in a diffuser.
    w, h = R_LEDBAR[2] - R_LEDBAR[0], R_LEDBAR[3] - R_LEDBAR[1]
    yy, xx = np.mgrid[0:h, 0:w]
    dots = 0.55 + 0.45 * np.cos((xx / w) * 2 * np.pi * 24) ** 8
    put(R_LEDBAR, ((np.array([190, 255, 210]) / 255.0) ** 2.2) * dots[..., None], 0.25)
    w, h = R_READY[2] - R_READY[0], R_READY[3] - R_READY[1]
    yy, xx = np.mgrid[0:h, 0:w]
    seg = ((xx / w * 10) % 1 < 0.82).astype(float) * 0.9 + 0.1
    put(R_READY, g * seg[..., None], 0.25)
    return col, rough


def build_glow():
    """The lit parts, where they sit on the station, each a little proud of the surface behind it."""
    f = Flat(GLOW_ATLAS, GLOW_ATLAS)
    inset = lambda r, k=2: (r[0] + k, r[1] + k, r[2] - k, r[3] - k)
    sp = SCREEN_PLANE
    a0, a1 = SCREEN_A
    b0, b1 = SCREEN_B
    f.quad(sp.quad(a0, a1, b0, b1, 0.003), inset(R_SCREEN, 1))
    # The light box: a face each way, each seen from outside.
    y0, y1 = SIGN_Y
    for k in range(4):
        th = k * math.pi / 2
        out = np.array([math.sin(th), 0.0, math.cos(th)])
        right = np.array([math.cos(th), 0.0, -math.sin(th)])
        c = np.array([CX, 0.0, CZ]) + out * SIGN_OUT
        bl = c - right * SIGN_HALF + np.array([0, y0, 0])
        br = c + right * SIGN_HALF + np.array([0, y0, 0])
        f.quad([bl, br, br + np.array([0, y1 - y0, 0]), bl + np.array([0, y1 - y0, 0])], inset(R_SIGN))
    cp = CONSOLE_PLANE
    f.quad(cp.quad(0.135, 0.33, 0.045, 0.145, 0.0125), inset(R_PALM))
    f.quad(cp.quad(0.015, 0.035, 0.115, 0.135, 0.0505), inset(R_LAMP, 4))
    # The chute's ready light, and the LED bar under the hood shining down on the screen and keypad.
    zf = FRONT + 0.1045
    f.quad([(CX - 0.2, Y(0.846), zf), (CX + 0.2, Y(0.846), zf), (CX + 0.2, Y(0.858), zf), (CX - 0.2, Y(0.858), zf)], inset(R_READY))
    yb = Y(1.885) - 0.0015
    hz1 = FRONT + 0.21
    f.quad([(CX - 0.40, yb, hz1 - 0.055), (CX + 0.40, yb, hz1 - 0.055), (CX + 0.40, yb, hz1 - 0.025), (CX - 0.40, yb, hz1 - 0.025)],
           inset(R_LEDBAR))
    return f


# The lit parts are a third material of the station, drawn with its own light (glTF emissive, which the engine's
# drawItems adds). Set this True to write them instead as their own model, buy_station_glow, whose colour is its light:
# for an engine without that, drawn with DrawItem.baked = (E, E, E, 1).
SEPARATE_GLOW = False
GLOW_STRENGTH = 2.5
BEACON_STRENGTH = 6.0


def glow_primitive(f, folder, name):
    """The lit parts: their look unlit (dark glass, smoked acrylic, diffusers), their shine, and the light they give."""
    light, rough = glow_atlas()
    # Unlit, each is mostly a dark pane; a little of its own picture shows in it, as a switched-off screen's does.
    unlit = np.full_like(light, 0.0) + np.array([0.012, 0.016, 0.014])
    unlit = unlit + 0.12 * light
    for rect, tone in ((R_LAMP, 0.25), (R_LEDBAR, 0.35), (R_READY, 0.25)):
        x0, y0, x1, y1 = rect
        unlit[y0:y1, x0:x1] = unlit[y0:y1, x0:x1] * 0.5 + tone * np.array([0.8, 0.9, 0.85])
    save = lambda arr, fn: Image.fromarray((np.clip(arr, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, fn))
    save(unlit, name + "_albedo.png")
    save(light, name + "_emissive.png")
    orm = np.stack([np.ones_like(rough), rough, np.zeros_like(rough)], -1)
    Image.fromarray((orm * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.png"))
    p, n, uv, idx = f.arrays()
    return {"p": p, "n": n, "uv": uv, "idx": idx, "images": [name + "_albedo.png", name + "_orm.png", name + "_emissive.png"],
            "emissive": True, "strength": GLOW_STRENGTH, "material": name}


def write_glow(f):
    """The old way: the lit parts as a model of their own, their colour their light."""
    name = "buy_station_glow"
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    col, rough = glow_atlas()
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.png"))
    orm = np.stack([np.ones_like(rough), rough, np.zeros_like(rough)], -1)
    Image.fromarray((orm * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.png"))
    p, n, uv, idx = f.arrays()
    origin, tris, lo, hi = write_model(folder, name, [{"p": p, "n": n, "uv": uv, "idx": idx, "images": [name + "_albedo.png", name + "_orm.png"],
                                                       "emissive": True}])
    print("%-20s %6d triangles" % (name, tris))
    return origin


def write_beacon():
    """The beacon's lens: a green dome turned about +Y, brighter over a quarter of its turn (where the reflector inside
    points), ribbed like a Fresnel lens. Built round its own axis, so the loader leaves its pivot at the origin."""
    name = "buy_station_beacon"
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    W, H = 256, 128
    f = Flat(W, H)
    prof = [(0.0, BEACON_R), (0.10, BEACON_R)]
    for k in range(1, 9):
        th = k / 8 * math.pi / 2
        prof.append((0.10 + BEACON_R * math.sin(th), max(BEACON_R * math.cos(th), 1e-4)))
    f.lathe((0.0, 0.0, 0.0), prof, 32, (0, 0, W, H))
    xx = np.arange(W)[None, :] / W
    yy = np.arange(H)[:, None] / H
    da = np.minimum(xx, 1 - xx)
    beam = np.exp(-(da / 0.085) ** 2)
    ribs = 0.82 + 0.18 * np.cos(yy * 2 * np.pi * 14) ** 2
    k = (0.16 + 0.84 * beam) * ribs
    g = (np.array([80, 255, 120]) / 255.0) ** 2.2
    col = np.clip(g[None, None, :] * k[..., None] + np.array([0.3, 0.3, 0.3]) * (beam ** 4)[..., None], 0, 1)
    save = lambda arr, fn: Image.fromarray((np.clip(arr, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, fn))
    images = [name + "_albedo.png", name + "_orm.png"]
    if SEPARATE_GLOW:
        save(col, name + "_albedo.png")
        prim = {"emissive": True}
    else:
        # Unlit, a pale green ribbed glass; lit, the picture of its light.
        save(np.clip(g * 0.35 * ribs[..., None] + 0.03, 0, 1) * np.ones((H, W, 3)), name + "_albedo.png")
        save(col, name + "_emissive.png")
        images.append(name + "_emissive.png")
        prim = {"emissive": True, "strength": BEACON_STRENGTH}
    orm = np.stack([np.ones((H, W)), np.full((H, W), 0.12), np.zeros((H, W))], -1)
    Image.fromarray((orm * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.png"))
    p, n, uv, idx = f.arrays()
    prim.update(p=p, n=n, uv=uv, idx=idx, images=images)
    origin, tris, lo, hi = write_model(folder, name, [prim])
    print("%-20s %6d triangles, the bright side toward +X at no turn" % (name, tris))
    return origin


# MARK: the manifest

def r3(v, digits=3):
    return [round(float(x), digits) + 0.0 for x in v]


def compact_json(obj, indent=0):
    """JSON with every list of numbers, and every small object, on one line."""
    pad = "  " * indent
    if isinstance(obj, dict):
        flat = json.dumps(obj)
        if len(flat) + len(pad) < 118 and not any(isinstance(v, (dict, list)) and len(json.dumps(v)) > 60 for v in obj.values()):
            return flat
        items = ['%s  "%s": %s' % (pad, k, compact_json(v, indent + 1)) for k, v in obj.items()]
        return "{\n" + ",\n".join(items) + "\n" + pad + "}"
    if isinstance(obj, list):
        flat = json.dumps(obj)
        if all(not isinstance(v, (dict, list)) for v in obj) or len(flat) + len(pad) < 118:
            return flat
        return "[\n" + ",\n".join(pad + "  " + compact_json(v, indent + 1) for v in obj) + "\n" + pad + "]"
    return json.dumps(obj)


def write_manifest(static_origin, lo, hi, glow_origin, beacon_origin, tris):
    assert all(abs(v) < 1e-4 for v in static_origin), "the station would be moved by the loader: %s" % (static_origin,)
    sp = SCREEN_PLANE
    a0, a1 = SCREEN_A
    b0, b1 = SCREEN_B
    screen_c = sp.at((a0 + a1) / 2, (b0 + b1) / 2, 0.003)
    green = [0.35, 1.0, 0.5]
    top = Y(CAB_TOP + 0.075)
    manifest = {
        "about": "The buy station (Tools/build_buy_station.py). Metres, in the station's own frame as loaded: origin on the "
                 "ground at the middle of the skid, +Y up, the screen facing +Z, +X to the right of someone using it. "
                 "Every point here is in that frame.",
        "model": "buy_station",
        "draw": "like the other props: baked = float4(lamp light, sky visibility), casting shadows. Two materials: the "
                "atlas (colour, occlusion/roughness/metalness, normal) and the deck's tiling diamond plate. Its normal maps "
                "are written for scene_fs's tangent frame as it is (see ENGINE_RED_POINTS_LEFT in the builder).",
        "triangles": tris,
        "footprint": {"min": [-PX, -PZ], "max": [PX, PZ], "note": "x and z; the skid fills it"},
        "height": round(float(hi[1]), 3),
        "deck": DECK,
        "collision": [
            {"name": "skid", "min": [-PX, 0.0, -PZ], "max": [PX, DECK, PZ]},
            {"name": "cabinet", "min": r3([LEFT - 0.075, DECK, BACK - 0.045]), "max": r3([RIGHT + 0.04, top, FRONT + 0.045])},
            {"name": "console", "min": r3([CX - 0.44, Y(0.44), FRONT]), "max": r3([CX + 0.44, Y(1.13), FRONT + 0.17])},
            {"name": "hood", "min": r3([LEFT - 0.025, Y(1.13), FRONT]), "max": r3([RIGHT + 0.025, top, FRONT + 0.215])},
            {"name": "mast", "min": r3([CX - 0.04, top, CZ - 0.04]), "max": r3([CX + 0.04, BEACON_HOUSING, CZ + 0.04])},
            {"name": "sign", "min": r3([CX - SIGN_POST - 0.014, SIGN_Y[0] - 0.024, CZ - SIGN_POST - 0.014]),
             "max": r3([CX + SIGN_POST + 0.014, SIGN_Y[1] + 0.03, CZ + SIGN_POST + 0.014])},
            {"name": "beacon", "min": r3([CX - 0.095, BEACON_HOUSING, CZ - 0.095]), "max": r3([CX + 0.095, float(hi[1]), CZ + 0.095])},
            {"name": "cases", "min": r3([0.24, DECK, -0.65]), "max": r3([0.88, DECK + 0.70, -0.07])},
            {"name": "fuel_can", "min": r3([0.48, DECK, 0.36]), "max": r3([0.86, DECK + 0.50, 0.58])},
        ],
        "use": {"stand": r3([CX, 0.0, FRONT + 0.75]), "look_at": r3(screen_c),
                "note": "where a player stands to use it (on the street, facing -Z) and the screen's middle"},
        "screen": {"centre": r3(screen_c, 4), "size": [round(a1 - a0, 3), round(b1 - b0, 3)], "normal": r3(sp.n, 4),
                   "right": [1.0, 0.0, 0.0], "up": r3(sp.u, 4),
                   "note": "the lit glass, leaning back 5.5 degrees; its picture's top is +up"},
        "glow": ({
            "model": "buy_station_glow",
            "origin": r3(glow_origin, 5),
            "draw": "DrawItem(model: glow, matrix: station * translate(origin), baked: float4(E, E, E, 1)); E about 5. "
                    "Its pictures are the colour of the light (albedo * E).",
        } if SEPARATE_GLOW else {
            "material": "buy_station_glow",
            "draw": "nothing extra: the lit parts are the station's third material, with their own light (emissive "
                    "texture, KHR_materials_emissive_strength %.0f), which drawItems adds" % GLOW_STRENGTH,
        }) | {"parts": ["screen", "sign faces (four, round the mast)", "palm reader", "card reader lamp", "chute ready light",
                        "LED bar under the hood"]},
        "beacon": {
            "model": "buy_station_beacon",
            "pivot": r3(beacon_origin, 5),
            "axis": [0.0, 1.0, 0.0],
            "draw": ("station * translate(pivot) * rotationY(spin), drawn like the station; its light is its own "
                     "(emissive strength %.0f). " % BEACON_STRENGTH if not SEPARATE_GLOW else
                     "station * translate(pivot) * rotationY(spin); baked: float4(E, E, E, 1) with E about 6. ")
                    + "Its bright side faces +X at no turn; about 1 turn a second looks like a rotating beacon. It "
                      "needs no shadow.",
        },
        "lights": [
            {"name": "screen", "pos": r3(sp.at(0.0, 0.31, 0.45), 3), "colour": [0.5, 1.6, 0.75], "radius": 3.0,
             "note": "45 cm out from the screen: lights the console, hood and the user"},
            {"name": "sign", "pos": r3([CX, (SIGN_Y[0] + SIGN_Y[1]) / 2, CZ]), "colour": [0.6, 2.4, 1.0], "radius": 6.0,
             "note": "inside the light box"},
            {"name": "beacon", "pos": r3([CX, BEACON_BASE + 0.1, CZ]), "colour": [0.5, 3.0, 0.9], "radius": 8.0,
             "note": "pulse it with the spin (max when the bright side faces the camera) if it is used at all"},
            {"name": "hood_bar", "pos": r3([CX, Y(1.86), FRONT + 0.17]), "colour": [0.9, 1.4, 1.0], "radius": 1.5,
             "note": "the LED bar under the hood; optional"},
        ],
        "green": green,
    }
    path = os.path.join(ROOT, "Assets", "models", "buy_station.json")
    with open(path, "w") as fh:
        fh.write(compact_json(manifest) + "\n")
    json.load(open(path))
    print("wrote", path)


def main():
    m = build_static()
    folder = os.path.join(ROOT, "Assets", "models", "buy_station")
    os.makedirs(folder, exist_ok=True)
    extra = [] if SEPARATE_GLOW else [glow_primitive(build_glow(), folder, "buy_station_glow")]
    static_origin, tris, lo, hi = write_static("buy_station", m, ATLAS, 41, extra)
    tris = {"buy_station": tris}
    glow_origin = write_glow(build_glow()) if SEPARATE_GLOW else None
    beacon_origin = write_beacon()
    beacon_origin = [CX + beacon_origin[0], BEACON_BASE + beacon_origin[1], CZ + beacon_origin[2]]
    write_manifest(static_origin, lo, hi, glow_origin, beacon_origin, tris)


if __name__ == "__main__":
    main()
