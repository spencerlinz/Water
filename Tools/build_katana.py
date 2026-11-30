#!/usr/bin/env python3
"""Makes the anti-mech suit's katana, after an officer's sword of the 1930s and 40s: a 68 cm blade in a deep, sweeping
curve that runs on through the handle (shinogi-zukuri: a ridge line a third of the way down from the spine, polished
flats tapering to the edge, a soft straight temper line, a small point), its edge lit along its length by a thin laser
strip; a brass collar fitted to the blade, brass washers either side of an oval brass guard, a brass ring where the
handle meets them, a handle wrapped in olive cord over cream ray skin in diamonds, and a domed brass cap.

Usage: python3 -I Tools/build_katana.py <project root>

Metres. The blade runs along +X, its spine up (+Y) and its edge down (-Y), curving up toward the point; the handle runs
back along -X; symmetric about z = 0. The game's loader moves every model so that its XZ middle is at the origin and its
lowest point at y = 0, so the script ends by writing Assets/models/katana.json: where each hand closes on the handle,
the guard, the point, and the two ends of the lit edge, in the loaded model's space.

The laser strip is its own material with an emissive texture (`Engine/Assets.swift` reads `emissiveTexture`,
`emissiveFactor` and KHR_materials_emissive_strength): a cool blue, dim enough to be a line along the edge rather than
a light sabre. Writes Assets/models/katana/. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
NAME = "katana"

# MARK: dimensions (metres)

BLADE = 0.68             # from the collar's face to the point
SORI = 0.034             # the curve: how far the point rises over the line the sword leaves the guard on
HEIGHT0, HEIGHT1 = 0.034, 0.025   # spine to edge, at the collar and before the point
KISSAKI = 0.05           # the point's length
MUNE = 0.0065            # the spine's thickness
SHINOGI = 0.0078         # the thickness at the ridge line
SHINOGI_V = 0.3          # the ridge line, as a share of the height down from the spine
EDGE_T = 0.0004
LASER_H = 0.0016         # how far up the face the lit strip goes
LASER_FROM = 0.03

HABAKI = (-0.002, 0.034)
SEPPA = [(-0.0035, -0.0015), (-0.0115, -0.0095)]   # the washers either side of the guard
TSUBA = (-0.0095, -0.0035, 0.038, 0.033)  # x0, x1, half height, half width
FUCHI = (-0.0115, -0.026)                  # the brass ring where the handle meets the guard
TSUKA = (-0.026, -0.258, 0.0158, 0.0124)  # x0, x1, half height, half width at the guard
KASHIRA = (-0.258, -0.276)
GRIP_FRONT = -0.055      # where the right hand closes (by the guard)
GRIP_BACK = -0.205       # and the left (by the cap)
AXIS = -HEIGHT0 * 0.47   # the handle's axis, under the spine at the collar


def bend(x):
    """The sword's curve, one arc from the cap to the point: deepest just in front of the guard, the point and the cap
    both rising over the line it leaves the guard on (the edge on the outside of the curve)."""
    return SORI * ((x - 0.04) / (BLADE - 0.04)) ** 2 - SORI * (0.04 / (BLADE - 0.04)) ** 2


def centre_y(x):
    """The spine's height along the blade."""
    return bend(x)


def height(x):
    if x <= BLADE - KISSAKI:
        return HEIGHT0 + (HEIGHT1 - HEIGHT0) * x / (BLADE - KISSAKI)
    k = (x - (BLADE - KISSAKI)) / KISSAKI
    return HEIGHT1 * math.sqrt(max(0.0, 1 - k ** 2)) + 1e-4


def thin(x):
    """How much of its thickness the blade keeps: all of it to the point, then tapering to it."""
    if x <= BLADE - KISSAKI:
        return 1.0 - 0.25 * x / BLADE
    k = (x - (BLADE - KISSAKI)) / KISSAKI
    return (0.75 - 0.05 * KISSAKI / BLADE) * (1 - 0.85 * k)


class Part:
    """One material's triangles: positions, normals, texture places, indices."""

    def __init__(self):
        self.p, self.n, self.uv, self.idx = [], [], [], []

    def quad_strip(self, A, B, uvA, uvB, inside=None):
        """Two rows of points (A and B, the same count), joined into a strip, flat-shaded facet by facet, each facet
        wound to face away from `inside(x)` (a point within the solid at that x), as the game draws only front faces."""
        for k in range(len(A) - 1):
            pts = [A[k], A[k + 1], B[k + 1], B[k]]
            uvs = [uvA[k], uvA[k + 1], uvB[k + 1], uvB[k]]
            nrm = np.cross(np.subtract(pts[1], pts[0]), np.subtract(pts[3], pts[0]))
            l = np.linalg.norm(nrm)
            if l < 1e-14:
                nrm = np.cross(np.subtract(pts[2], pts[1]), np.subtract(pts[3], pts[1]))
                l = np.linalg.norm(nrm)
                if l < 1e-14:
                    continue
            nrm = nrm / l
            if inside is not None:
                c = np.mean(pts, 0)
                if np.dot(nrm, c - np.asarray(inside(c[0]))) < 0:
                    pts = [pts[0], pts[3], pts[2], pts[1]]
                    uvs = [uvs[0], uvs[3], uvs[2], uvs[1]]
                    nrm = -nrm
            base = len(self.p)
            self.p += [list(q) for q in pts]
            self.n += [list(nrm)] * 4
            self.uv += [list(u) for u in uvs]
            self.idx += [(base, base + 1, base + 2), (base, base + 2, base + 3)]

    def smooth_ring(self, rings, uvs, normals):
        """Rings of points round an axis (each ring the same count, closed), smooth-shaded."""
        rows, cols = len(rings), len(rings[0])
        base = len(self.p)
        for r in range(rows):
            for c in range(cols + 1):
                self.p.append(list(rings[r][c % cols]))
                self.n.append(list(normals[r][c % cols]))
                self.uv.append([uvs[r][0], c / cols])
        for r in range(rows - 1):
            for c in range(cols):
                a = base + r * (cols + 1) + c
                b, d, e = a + 1, a + cols + 1, a + cols + 2
                self.idx += [(a, b, e), (a, e, d)]

    def fan(self, centre, ring, normal, uv=(0.5, 0.5)):
        base = len(self.p)
        self.p.append(list(centre))
        self.n.append(list(normal))
        self.uv.append(list(uv))
        for q in ring:
            self.p.append(list(q))
            self.n.append(list(normal))
            self.uv.append(list(uv))
        m = len(ring)
        for k in range(m):
            a, b = base + 1 + k, base + 1 + (k + 1) % m
            g = np.cross(np.subtract(self.p[a], centre), np.subtract(self.p[b], centre))
            self.idx.append((base, a, b) if np.dot(g, normal) > 0 else (base, b, a))


def stations():
    xs = list(np.linspace(0.0, BLADE - KISSAKI, 40)) + list(np.linspace(BLADE - KISSAKI, BLADE, 14))[1:]
    return xs


def section(x):
    """The blade's outline round at `x`: the spine's peak, the spine's corners, the ridge lines, the edge."""
    y0 = centre_y(x)
    h = height(x)
    t = thin(x)
    return {
        "peak": (x, y0 + 0.0012 * t, 0.0),
        "spineL": (x, y0, MUNE / 2 * t), "spineR": (x, y0, -MUNE / 2 * t),
        "ridgeL": (x, y0 - h * SHINOGI_V, SHINOGI / 2 * t), "ridgeR": (x, y0 - h * SHINOGI_V, -SHINOGI / 2 * t),
        "edgeL": (x, y0 - h, EDGE_T / 2), "edgeR": (x, y0 - h, -EDGE_T / 2),
        "laserL": (x, y0 - h + LASER_H, (EDGE_T / 2 + (SHINOGI / 2 * t - EDGE_T / 2) * LASER_H / (h * (1 - SHINOGI_V))) + 5e-5),
        "laserR": (x, y0 - h + LASER_H, -(EDGE_T / 2 + (SHINOGI / 2 * t - EDGE_T / 2) * LASER_H / (h * (1 - SHINOGI_V))) - 5e-5),
    }


def blade_middle(x):
    """A point inside the blade at x: halfway down from the spine, on its middle plane."""
    x = min(max(x, 0.0), BLADE)
    return (x, centre_y(x) - height(x) * 0.45, 0.0)


def build_blade(steel, laser):
    xs = stations()
    secs = [section(x) for x in xs]
    u = [x / BLADE for x in xs]

    def row(key):
        return [s[key] for s in secs]

    def uvs(v):
        return [(uu, v) for uu in u]
    # The flats: spine to ridge (v 0 to 0.3), ridge to edge (0.3 to 1); the spine's two slopes.
    for side in "LR":
        steel.quad_strip(row("spine" + side), row("ridge" + side), uvs(0.02), uvs(SHINOGI_V), inside=blade_middle)
        steel.quad_strip(row("ridge" + side), row("edge" + side), uvs(SHINOGI_V), uvs(1.0), inside=blade_middle)
        steel.quad_strip(row("peak"), row("spine" + side), uvs(0.0), uvs(0.02), inside=blade_middle)
    # The lit strip along the edge, both faces, just proud of the steel.
    lx = [k for k, x in enumerate(xs) if x >= LASER_FROM]
    for side in "LR":
        edge = [secs[k]["edge" + side] for k in lx]
        top = [secs[k]["laser" + side] for k in lx]
        e = [(xs[k] / BLADE, 0.5) for k in lx]
        laser.quad_strip(top, edge, e, e, inside=blade_middle)
        # (Pushed a hair off the face so it never fights the steel for the same pixels.)
    # The blade's root, closed.
    s0 = secs[0]
    ring = [s0["peak"], s0["spineL"], s0["ridgeL"], s0["edgeL"], s0["edgeR"], s0["ridgeR"], s0["spineR"]]
    steel.fan(np.mean(ring, 0), ring, (-1.0, 0.0, 0.0), (0.0, 0.5))


def build_habaki(brass):
    """The collar: the blade's own outline, a little proud of it all round, from just behind the guard's washer to
    3.5 cm up the blade, its front face sloping back a little."""
    def outline(x, grow):
        s = section(max(x, 0.0))
        c = np.mean([s["spineL"], s["edgeL"], s["spineR"], s["edgeR"]], 0)
        pts = [s["peak"], s["spineL"], s["ridgeL"], s["edgeL"], s["edgeR"], s["ridgeR"], s["spineR"]]
        out = []
        for q in pts:
            d = np.subtract(q, c)
            d[0] = 0
            l = np.linalg.norm(d)
            out.append(tuple(np.add(q, d / max(l, 1e-9) * grow) * [0, 1, 1] + [x, 0, 0]))
        return out
    rows = [outline(x, g) for x, g in ((HABAKI[0], 0.0019), (HABAKI[1] - 0.004, 0.0019), (HABAKI[1], 0.0006))]
    for r in range(len(rows) - 1):
        a, b = rows[r] + [rows[r][0]], rows[r + 1] + [rows[r + 1][0]]
        brass.quad_strip(a, b, [(r / 2, k / 7) for k in range(8)], [((r + 1) / 2, k / 7) for k in range(8)], inside=blade_middle)
    back = rows[0]
    brass.fan(tuple(np.mean(back, 0)), back, (-1.0, 0.0, 0.0))


def ellipse_ring(x, ry, rz, cy, n=28):
    y0 = cy + bend(x)
    return [(x, y0 + ry * math.cos(a), rz * math.sin(a)) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]


def ring_normals(ry, rz, n=28):
    out = []
    for a in np.linspace(0, 2 * math.pi, n, endpoint=False):
        v = np.array([0.0, math.cos(a) / ry, math.sin(a) / rz])
        out.append(v / np.linalg.norm(v))
    return out


def build_body(part, x0, x1, ry0, rz0, ry1, rz1, cy, rows=12, n=28, caps=True):
    rings, uvs, normals = [], [], []
    for k in range(rows):
        t = k / (rows - 1)
        x = x0 + (x1 - x0) * t
        ry, rz = ry0 + (ry1 - ry0) * t, rz0 + (rz1 - rz0) * t
        rings.append(ellipse_ring(x, ry, rz, cy, n))
        uvs.append((t, 0))
        normals.append(ring_normals(ry, rz, n))
    part.smooth_ring(rings, uvs, normals)
    if caps:
        part.fan((x0, cy + bend(x0), 0.0), rings[0], (1.0 if x0 > x1 else -1.0, 0.0, 0.0))
        part.fan((x1, cy + bend(x1), 0.0), rings[-1], (-1.0 if x0 > x1 else 1.0, 0.0, 0.0))


def build_fittings(brass, guard, wrap):
    cy = AXIS
    build_habaki(brass)
    # The washers, and the guard between them: ovals round the blade's root.
    for x0, x1 in SEPPA:
        build_body(brass, x1, x0, 0.022, 0.0145, 0.022, 0.0145, cy, rows=2, n=36)
    build_body(guard, TSUBA[1], TSUBA[0], TSUBA[2], TSUBA[3], TSUBA[2], TSUBA[3], cy, rows=2, n=48)
    # A raised rim round the guard's edge, on both faces.
    for x in (TSUBA[1] + 0.0004, TSUBA[0] - 0.0004):
        build_body(guard, x, x - 0.0004 if x > TSUBA[0] else x + 0.0004, TSUBA[2] + 0.0008, TSUBA[3] + 0.0008, TSUBA[2] + 0.0008, TSUBA[3] + 0.0008, cy, rows=2, n=48)
    # The ring where the handle meets the guard.
    build_body(brass, FUCHI[0], FUCHI[1], TSUKA[2] + 0.0012, TSUKA[3] + 0.0012, TSUKA[2] + 0.001, TSUKA[3] + 0.001, cy, rows=4, n=32)
    # The handle: a touch fuller in the middle, narrower at the cap.
    rows = 26
    rings, uvs, normals = [], [], []
    for k in range(rows):
        t = k / (rows - 1)
        x = TSUKA[0] + (TSUKA[1] - TSUKA[0]) * t
        swell = 1 + 0.05 * math.sin(math.pi * t) - 0.06 * t
        ry, rz = TSUKA[2] * swell, TSUKA[3] * swell
        rings.append(ellipse_ring(x, ry, rz, cy))
        uvs.append((t, 0))
        normals.append(ring_normals(ry, rz))
    wrap.smooth_ring(rings, uvs, normals)
    # The cap: a brass cup, domed at its end.
    ry0, rz0 = TSUKA[2] * 0.94 * 1.03, TSUKA[3] * 0.94 * 1.03
    cap, cuvs, cnorm = [], [], []
    for k in range(10):
        t = k / 9
        x = KASHIRA[0] + (KASHIRA[1] - KASHIRA[0]) * t
        dome = math.sqrt(max(0.0, 1 - max(0.0, (t - 0.45) / 0.55) ** 2))
        ry, rz = ry0 * max(dome, 0.02), rz0 * max(dome, 0.02)
        cap.append(ellipse_ring(x, ry, rz, cy))
        cuvs.append((t, 0))
        cnorm.append([tuple(np.array(nv) * dome + np.array([-1.0, 0, 0]) * (1 - dome)) for nv in ring_normals(ry0, rz0)])
    brass.smooth_ring(cap, cuvs, cnorm)
    return cy


# MARK: pictures

def save(img, path, srgb=True):
    a = np.clip(img, 0, 1)
    if srgb:
        a = a ** (1 / 2.2)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8)).save(path)


def steel_maps(out):
    W, H = 1024, 128
    u = np.linspace(0, 1, W)[None, :]
    v = np.linspace(0, 1, H)[:, None]   # 0 at the spine, 1 at the edge
    rng = np.random.default_rng(3)
    # The temper line: straight and soft, two-thirds of the way down, with only a gentle wander; misty white below.
    wave = 0.66 + 0.012 * np.sin(u * 2 * math.pi * 6) + 0.006 * np.sin(u * 2 * math.pi * 17 + 1)
    hamon = np.clip((v - wave) / 0.06, 0, 1)
    # Polished steel: the upper flats a deeper, darker mirror, the lower a bright grey; fine lengthwise polish lines.
    upper = np.clip((0.3 - v) / 0.02, 0, 1)
    polish = 0.015 * np.sin(v * 900 + rng.standard_normal((1, W)) * 3)
    grey = 0.66 - 0.1 * upper + polish
    albedo = np.stack([grey, grey * 1.005, grey * 1.02], -1)
    albedo = albedo * (1 - hamon[..., None]) + np.array([0.86, 0.87, 0.88]) * hamon[..., None]
    save(albedo, os.path.join(out, NAME + "_steel.jpg"))
    rough = 0.12 + 0.06 * (1 - upper) + 0.22 * hamon
    orm = np.stack([np.ones_like(rough), rough, np.ones_like(rough)], -1)
    save(orm, os.path.join(out, NAME + "_steel_orm.png"), srgb=False)


def wrap_maps(out):
    W, H = 1024, 256
    u = np.linspace(0, 1, W)[None, :]   # along the handle
    v = np.linspace(0, 1, H)[:, None]   # round it
    # Olive cord crossing over and over down the handle, a cream diamond of ray skin showing in each gap: on the top
    # and the bottom, where the cord leaves them. The cord itself shows its twist.
    a = (u * 10 + v * 2) % 1
    b = (u * 10 - v * 2) % 1
    window = np.maximum(np.abs(a - 0.5), np.abs(b - 0.5))
    gap = np.clip((0.2 - window) / 0.025, 0, 1)
    twist = 0.85 + 0.15 * np.sin((u * 10 - v * 2) * 2 * math.pi * 9) * np.sin((u * 10 + v * 2) * 2 * math.pi * 9)
    cord = np.array([0.085, 0.072, 0.034]) * twist[..., None]
    nodules = 0.92 + 0.08 * np.random.default_rng(5).random((H, W, 1))
    skin = np.array([0.78, 0.72, 0.56]) * nodules
    albedo = cord * (1 - gap[..., None]) + skin * gap[..., None]
    save(albedo, os.path.join(out, NAME + "_wrap.jpg"))
    orm = np.stack([np.ones((H, W)), 0.8 - 0.2 * gap, np.zeros((H, W))], -1)
    save(orm, os.path.join(out, NAME + "_wrap_orm.png"), srgb=False)


def solid_maps(out, name, colour, rough, metal):
    save(np.ones((8, 8, 3)) * np.array(colour), os.path.join(out, f"{NAME}_{name}.png"))
    save(np.stack([np.ones((8, 8)), np.full((8, 8), rough), np.full((8, 8), metal)], -1), os.path.join(out, f"{NAME}_{name}_orm.png"), srgb=False)


# MARK: writing

def write():
    steel, laser, brass, iron, wrap = Part(), Part(), Part(), Part(), Part()
    build_blade(steel, laser)
    cy = build_fittings(brass, iron, wrap)   # (the guard is "iron": an older, darker brass)
    out = os.path.join(ROOT, "Assets", "models", NAME)
    os.makedirs(out, exist_ok=True)
    steel_maps(out)
    wrap_maps(out)
    solid_maps(out, "brass", (0.66, 0.47, 0.20), 0.36, 1.0)
    solid_maps(out, "iron", (0.58, 0.41, 0.17), 0.45, 1.0)
    solid_maps(out, "laser", (0.02, 0.05, 0.07), 0.3, 0.0)
    save(np.ones((8, 8, 3)) * np.array([0.30, 0.78, 1.0]), os.path.join(out, NAME + "_laser_glow.png"))

    parts = [("steel", steel, "steel.jpg", "steel_orm.png", None), ("laser", laser, "laser.png", "laser_orm.png", "laser_glow.png"),
             ("brass", brass, "brass.png", "brass_orm.png", None), ("iron", iron, "iron.png", "iron_orm.png", None),
             ("wrap", wrap, "wrap.jpg", "wrap_orm.png", None)]
    blob = b""
    views, accessors, prims, materials, textures, images = [], [], [], [], [], []
    allp = []
    for k, (mname, part, alb, orm, glow) in enumerate(parts):
        p = np.array(part.p, dtype=np.float32)
        n = np.array(part.n, dtype=np.float32)
        uv = np.array(part.uv, dtype=np.float32)
        idx = np.array(part.idx, dtype=np.uint32).reshape(-1)
        allp.append(p)
        attrs = {}
        for key, arr, typ in (("POSITION", p, "VEC3"), ("NORMAL", n, "VEC3"), ("TEXCOORD_0", uv, "VEC2"), (None, idx, "SCALAR")):
            data = arr.tobytes()
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
            blob += data
            acc = {"bufferView": len(views) - 1, "componentType": 5125 if key is None else 5126, "count": len(arr), "type": typ}
            if key == "POSITION":
                acc["min"] = p.min(0).tolist()
                acc["max"] = p.max(0).tolist()
            accessors.append(acc)
            if key:
                attrs[key] = len(accessors) - 1
        prims.append({"attributes": attrs, "indices": len(accessors) - 1, "material": k})
        ti = len(images)
        images += [{"uri": f"{NAME}_{alb}"}, {"uri": f"{NAME}_{orm}"}]
        textures += [{"source": ti}, {"source": ti + 1}]
        mat = {"name": mname, "pbrMetallicRoughness": {"baseColorTexture": {"index": ti}, "metallicRoughnessTexture": {"index": ti + 1},
                                                      "metallicFactor": 1.0, "roughnessFactor": 1.0}}
        if glow:
            images.append({"uri": f"{NAME}_{glow}"})
            textures.append({"source": ti + 2})
            mat["emissiveTexture"] = {"index": ti + 2}
            mat["emissiveFactor"] = [1.0, 1.0, 1.0]
            mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": 2.2}}
        materials.append(mat)
    open(os.path.join(out, NAME + ".bin"), "wb").write(blob)
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_katana.py", "copyright": "CC0"},
        "extensionsUsed": ["KHR_materials_emissive_strength"],
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": NAME}],
        "meshes": [{"primitives": prims}], "materials": materials, "textures": textures, "images": images,
        "accessors": accessors, "bufferViews": views, "buffers": [{"uri": NAME + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(out, NAME + ".gltf"), "w"), separators=(",", ":"))
    P = np.vstack(allp).astype(np.float64)
    lo, hi = P.min(0), P.max(0)
    shift = np.array([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])

    def placed(q):
        return [round(float(c), 5) for c in np.asarray(q, dtype=np.float64) + shift]
    edge0, edge1 = section(LASER_FROM), section(BLADE - KISSAKI * 0.4)
    info = {
        "note": "Katana (Tools/build_katana.py), in the loaded model's space (the loader centres X and Z and stands it on y = 0). The blade runs along +X, spine up (+Y), edge down (-Y), the handle back along -X. gripFront: where the right hand closes, by the guard; gripBack: the left, by the cap; guard: the guard's middle; tip: the point; edgeStart and edgeEnd: the lit edge's two ends.",
        "model": NAME,
        "gripFront": placed((GRIP_FRONT, cy + bend(GRIP_FRONT), 0)),
        "gripBack": placed((GRIP_BACK, cy + bend(GRIP_BACK), 0)),
        "guard": placed(((TSUBA[0] + TSUBA[1]) / 2, cy + bend((TSUBA[0] + TSUBA[1]) / 2), 0)),
        "tip": placed((BLADE, centre_y(BLADE) - 1e-4, 0)),
        "edgeStart": placed((LASER_FROM, edge0["edgeL"][1], 0)),
        "edgeEnd": placed((BLADE - KISSAKI * 0.4, edge1["edgeL"][1], 0)),
        "length": round(float(hi[0] - lo[0]), 4),
    }
    json.dump(info, open(os.path.join(ROOT, "Assets", "models", NAME + ".json"), "w"), indent=2)
    print("%s: %d triangles in %d parts, %.1f cm long; right hand at %s, left at %s, tip at %s"
          % (NAME, sum(len(p.idx) for _, p, _, _, _ in parts), len(parts), (hi[0] - lo[0]) * 100, info["gripFront"], info["gripBack"], info["tip"]))


if __name__ == "__main__":
    write()
