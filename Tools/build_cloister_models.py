#!/usr/bin/env python3
"""Generates the architecture meshes used only by the Cloister map: pitched clay roofs, round arches, the
arcade, columns, fountain, cypress and olive trees. Everything in the game's box world is square; these are the
curved and sloped shapes it can't express. They are visual only: the map adds box colliders itself.

Usage: python3 -I build_cloister_models.py <project root> [folder holding foliage_diff/nor/arm.jpg]
Writes Assets/models/cl_*/cl_*.gltf (geometry embedded) and the small generated textures in Assets/textures
(leaf_nor, leaf_arm, shade_*, linen_*). Materials point at the map textures in Assets/textures, so run fetch_assets.py
first. Needs numpy and Pillow. Without the optional folder it downloads Poly Haven's forest_leaves_03 (CC0) to a
temporary one. Original work, dedicated to the public domain (CC0).
"""
import base64
import json
import math
import os
import random
import struct
import sys

import numpy as np
from PIL import Image

ROOT = sys.argv[1]
MODELS = os.path.join(ROOT, "Assets", "models")
TEXTURES = os.path.join(ROOT, "Assets", "textures")
TEX = "../../textures/"
# The forest_leaves_03 set from Poly Haven (CC0). Only small derived copies ship with the game.
def leaf_source():
    if len(sys.argv) > 2:
        return sys.argv[2]
    import tempfile
    import urllib.request
    headers = {"User-Agent": "StrikeGameDev/1.0"}
    info = json.loads(urllib.request.urlopen(urllib.request.Request("https://api.polyhaven.com/files/forest_leaves_03", headers=headers)).read())
    folder = tempfile.mkdtemp()
    for key, suffix in (("Diffuse", "diff"), ("nor_gl", "nor"), ("arm", "arm")):
        url = info[key]["2k"]["jpg"]["url"]
        with open(os.path.join(folder, f"foliage_{suffix}.jpg"), "wb") as f:
            f.write(urllib.request.urlopen(urllib.request.Request(url, headers=headers)).read())
    return folder


LEAF_SOURCE = leaf_source()
UV = {"roof": 3.0, "ashlar": 2.4, "dressed": 3.0, "wood": 2.5, "foliage": 2.0, "sandstone": 4.0, "iron": 2.5}


def v(*a):
    return np.array(a, dtype=np.float64)


def unit(a):
    n = np.linalg.norm(a)
    return a / n if n > 1e-12 else a


class Mesh:
    def __init__(self, name):
        self.name = name
        self.parts = {}
        self.images = {}
        self.extra_bounds = []

    def part(self, mat):
        return self.parts.setdefault(mat, ([], [], [], []))

    def add(self, mat, pts, nrm, uvs):
        """A convex polygon with per-vertex normals and UVs, wound counter-clockwise seen from outside."""
        P, N, T, I = self.part(mat)
        base = len(P)
        for p, n, t in zip(pts, nrm, uvs):
            P.append(tuple(float(x) for x in p))
            N.append(tuple(float(x) for x in n))
            T.append((float(t[0]), float(t[1])))
        for i in range(1, len(pts) - 1):
            I.extend([base, base + i, base + i + 1])

    def poly(self, mat, pts, scale=None, uvfn=None):
        """Flat polygon; the normal comes from the winding. Box-style world UVs unless a function is given."""
        pts = [np.asarray(p, dtype=np.float64) for p in pts]
        n = v(0, 0, 0)
        for i in range(len(pts)):
            a, b = pts[i], pts[(i + 1) % len(pts)]
            n += np.cross(a, b)
        n = unit(n)
        s = scale or UV.get(mat, 3.0)
        if uvfn:
            uvs = [uvfn(p) for p in pts]
        elif abs(n[1]) > 0.5:
            uvs = [(p[0] / s, p[2] / s) for p in pts]
        elif abs(n[0]) > 0.5:
            uvs = [(p[2] / s, -p[1] / s) for p in pts]
        else:
            uvs = [(p[0] / s, -p[1] / s) for p in pts]
        self.add(mat, pts, [n] * len(pts), uvs)

    def box(self, mat, x0, x1, y0, y1, z0, z1, top=True, bottom=True):
        a = [v(x0, y0, z1), v(x1, y0, z1), v(x1, y1, z1), v(x0, y1, z1)]
        self.poly(mat, a)
        self.poly(mat, [v(x1, y0, z0), v(x0, y0, z0), v(x0, y1, z0), v(x1, y1, z0)])
        self.poly(mat, [v(x1, y0, z1), v(x1, y0, z0), v(x1, y1, z0), v(x1, y1, z1)])
        self.poly(mat, [v(x0, y0, z0), v(x0, y0, z1), v(x0, y1, z1), v(x0, y1, z0)])
        if top:
            self.poly(mat, [v(x0, y1, z1), v(x1, y1, z1), v(x1, y1, z0), v(x0, y1, z0)])
        if bottom:
            self.poly(mat, [v(x0, y0, z0), v(x1, y0, z0), v(x1, y0, z1), v(x0, y0, z1)])

    def lathe(self, mat, profile, sides=16, center=(0, 0), scale=None, cap_top=True, cap_bottom=False):
        """Surface of revolution from (radius, y) pairs going upward, smooth around, flat along the profile."""
        s = scale or UV.get(mat, 3.0)
        cx, cz = center
        for j in range(len(profile) - 1):
            r0, y0 = profile[j]
            r1, y1 = profile[j + 1]
            slope = v(r1 - r0, y1 - y0)
            nr, ny = unit(v(slope[1], -slope[0]))
            for i in range(sides):
                a0 = 2 * math.pi * i / sides
                a1 = 2 * math.pi * (i + 1) / sides
                ca0, sa0, ca1, sa1 = math.cos(a0), math.sin(a0), math.cos(a1), math.sin(a1)
                pts = [v(cx + r0 * ca0, y0, cz + r0 * sa0), v(cx + r0 * ca1, y0, cz + r0 * sa1),
                       v(cx + r1 * ca1, y1, cz + r1 * sa1), v(cx + r1 * ca0, y1, cz + r1 * sa0)]
                nrm = [v(nr * ca0, ny, nr * sa0), v(nr * ca1, ny, nr * sa1), v(nr * ca1, ny, nr * sa1), v(nr * ca0, ny, nr * sa0)]
                # Winding: going round in +angle with up the profile faces outward when reversed.
                pts = [pts[1], pts[0], pts[3], pts[2]]
                nrm = [nrm[1], nrm[0], nrm[3], nrm[2]]
                uvs = [(a1 * 0.6 / s, -y0 / s), (a0 * 0.6 / s, -y0 / s), (a0 * 0.6 / s, -y1 / s), (a1 * 0.6 / s, -y1 / s)]
                self.add(mat, pts, nrm, uvs)
        if cap_top:
            r, y = profile[-1]
            if r > 1e-4:
                self.poly(mat, [v(cx + r * math.cos(2 * math.pi * i / sides), y, cz - r * math.sin(2 * math.pi * i / sides)) for i in range(sides)])
        if cap_bottom:
            r, y = profile[0]
            if r > 1e-4:
                self.poly(mat, [v(cx + r * math.cos(2 * math.pi * i / sides), y, cz + r * math.sin(2 * math.pi * i / sides)) for i in range(sides)])

    def pad_bounds(self, r):
        """The loader recentres a model on its bounds. Zero-area triangles at +-r keep the origin where we want it."""
        mat = next(iter(self.parts))
        P, N, T, I = self.part(mat)
        for sx in (-1.0, 1.0):
            base = len(P)
            for k in range(3):
                P.append((sx * r, 0.0, sx * r))
                N.append((0.0, 1.0, 0.0))
                T.append((0.0, 0.0))
            I.extend([base, base + 1, base + 2])

    def write(self):
        d = os.path.join(MODELS, self.name)
        os.makedirs(d, exist_ok=True)
        blob = bytearray()
        views, accessors, prims, materials, textures, images = [], [], [], [], [], []
        img_index = {}

        def image(uri):
            if uri not in img_index:
                img_index[uri] = len(images)
                images.append({"uri": uri})
                textures.append({"source": img_index[uri]})
            return img_index[uri]

        def push(data, comp, count, typ, mn=None, mx=None):
            while len(blob) % 4:
                blob.append(0)
            off = len(blob)
            blob.extend(data)
            views.append({"buffer": 0, "byteOffset": off, "byteLength": len(data)})
            acc = {"bufferView": len(views) - 1, "componentType": comp, "count": count, "type": typ}
            if mn is not None:
                acc["min"], acc["max"] = mn, mx
            accessors.append(acc)
            return len(accessors) - 1

        for mat, (P, N, T, I) in self.parts.items():
            pa = np.array(P, dtype=np.float32)
            a_p = push(pa.tobytes(), 5126, len(P), "VEC3", [float(x) for x in pa.min(0)], [float(x) for x in pa.max(0)])
            a_n = push(np.array(N, dtype=np.float32).tobytes(), 5126, len(N), "VEC3")
            a_t = push(np.array(T, dtype=np.float32).tobytes(), 5126, len(T), "VEC2")
            a_i = push(np.array(I, dtype=np.uint32).tobytes(), 5125, len(I), "SCALAR")
            prims.append({"attributes": {"POSITION": a_p, "NORMAL": a_n, "TEXCOORD_0": a_t}, "indices": a_i, "material": len(materials)})
            if mat in self.images:
                uris = self.images[mat]
            else:
                uris = (TEX + mat + "_diff.jpg", TEX + mat + "_nor.jpg", TEX + mat + "_arm.jpg")
            materials.append({
                "name": mat,
                "pbrMetallicRoughness": {
                    "baseColorTexture": {"index": image(uris[0])},
                    "metallicRoughnessTexture": {"index": image(uris[2])},
                    "metallicFactor": 0.0, "roughnessFactor": 1.0,
                },
                "normalTexture": {"index": image(uris[1])},
            })
        gltf = {
            "asset": {"version": "2.0", "generator": "Strike build_cloister_models.py", "copyright": "CC0"},
            "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": self.name}],
            "meshes": [{"primitives": prims}],
            "materials": materials, "textures": textures, "images": images,
            "accessors": accessors, "bufferViews": views,
            "buffers": [{"byteLength": len(blob), "uri": "data:application/octet-stream;base64," + base64.b64encode(bytes(blob)).decode()}],
        }
        with open(os.path.join(d, self.name + ".gltf"), "w") as f:
            json.dump(gltf, f, separators=(",", ":"))


# ------------------------------------------------------------------ roofs

def slope_uv(origin, along, up):
    """UVs for a sloped plane: u along the eave, v up the slope. The tile rows run along the eave."""
    def f(p):
        d = np.asarray(p) - origin
        return (float(np.dot(d, along)) / UV["roof"], -float(np.dot(d, up)) / UV["roof"])
    return f


def hip_roof(name, ratio, base_w=10.0, pitch=0.46):
    """Ridge along X. Fascia and soffit in wood, slopes in clay tile."""
    m = Mesh(name)
    W, L = base_w, base_w * ratio
    h = pitch * W / 2
    t = 0.14
    hw, hl = W / 2, L / 2
    ridge = max(hl - hw, 0.0)
    y = t
    a, b, c, d = v(-hl, y, hw), v(hl, y, hw), v(hl, y, -hw), v(-hl, y, -hw)
    r0, r1 = v(-ridge, y + h, 0), v(ridge, y + h, 0)
    up_s = unit(r0 - v(-ridge, y, hw))
    up_n = unit(r1 - v(ridge, y, -hw))
    up_e = unit(r1 - v(hl, y, 0))
    up_w = unit(r0 - v(-hl, y, 0))
    if ridge > 1e-6:
        m.poly("roof", [a, b, r1, r0], uvfn=slope_uv(a, v(1, 0, 0), up_s))
        m.poly("roof", [c, d, r0, r1], uvfn=slope_uv(c, v(-1, 0, 0), up_n))
    else:
        m.poly("roof", [a, b, r0], uvfn=slope_uv(a, v(1, 0, 0), up_s))
        m.poly("roof", [c, d, r0], uvfn=slope_uv(c, v(-1, 0, 0), up_n))
    m.poly("roof", [b, c, r1], uvfn=slope_uv(b, v(0, 0, -1), up_e))
    m.poly("roof", [d, a, r0], uvfn=slope_uv(d, v(0, 0, 1), up_w))
    m.box("wood", -hl, hl, 0, t, -hw, hw, top=False)
    m.write()


def gable_roof(name, L, W, pitch=0.5, end_mat="ashlar", overhang=0.0):
    """Ridge along X with stone gable ends. L and W are the wall footprint; slopes overhang the long walls."""
    m = Mesh(name)
    eave = 0.45
    hw, hl = W / 2, L / 2
    h = pitch * hw
    t = 0.16
    y = t
    a, b, c, d = v(-hl - overhang, y, hw + eave), v(hl + overhang, y, hw + eave), v(hl + overhang, y, -hw - eave), v(-hl - overhang, y, -hw - eave)
    rise = pitch * (hw + eave)
    r0, r1 = v(-hl - overhang, y + rise, 0), v(hl + overhang, y + rise, 0)
    up_s = unit(r0 - a)
    up_n = unit(r1 - c)
    m.poly("roof", [a, b, r1, r0], uvfn=slope_uv(a, v(1, 0, 0), up_s))
    m.poly("roof", [c, d, r0, r1], uvfn=slope_uv(c, v(-1, 0, 0), up_n))
    m.box("wood", -hl - overhang, hl + overhang, 0, t, -hw - eave, hw + eave, top=False)
    # Gable walls, set just inside the roof ends.
    e = hl + overhang - 0.03
    side = y + pitch * eave - 0.02
    apex = y + rise - 0.03
    m.poly(end_mat, [v(e, 0, hw), v(e, 0, -hw), v(e, side, -hw), v(e, apex, 0), v(e, side, hw)])
    m.poly(end_mat, [v(-e, 0, -hw), v(-e, 0, hw), v(-e, side, hw), v(-e, apex, 0), v(-e, side, -hw)])
    m.write()


def pyramid(name, W, h):
    m = Mesh(name)
    t = 0.2
    hw = W / 2
    y = t
    a, b, c, d = v(-hw, y, hw), v(hw, y, hw), v(hw, y, -hw), v(-hw, y, -hw)
    top = v(0, y + h, 0)
    for p, q, along in ((a, b, v(1, 0, 0)), (b, c, v(0, 0, -1)), (c, d, v(-1, 0, 0)), (d, a, v(0, 0, 1))):
        mid = (p + q) * 0.5
        m.poly("roof", [p, q, top], uvfn=slope_uv(p, along, unit(top - mid)))
    m.box("wood", -hw, hw, 0, t, -hw, hw, top=False)
    # A small iron finial
    m.box("iron", -0.05, 0.05, y + h - 0.2, y + h + 1.1, -0.05, 0.05)
    m.box("iron", -0.32, 0.32, y + h + 0.68, y + h + 0.76, -0.04, 0.04)
    m.write()


def cloister_roof(name, half_outer, half_inner, rise, thickness=0.14):
    """The lean-to ring over the walkways: high against the outer wall, low over the arcade, with mitred corners."""
    m = Mesh(name)
    O, I = half_outer, half_inner
    y0, y1 = thickness, thickness + rise
    # (outer edge a->b, inner edge c->d) for each of the four sides, wound upward from the inner eave.
    sides = [
        (v(-I, y0, I), v(I, y0, I), v(O, y1, O), v(-O, y1, O)),
        (v(I, y0, I), v(I, y0, -I), v(O, y1, -O), v(O, y1, O)),
        (v(I, y0, -I), v(-I, y0, -I), v(-O, y1, -O), v(O, y1, -O)),
        (v(-I, y0, -I), v(-I, y0, I), v(-O, y1, O), v(-O, y1, -O)),
    ]
    for a, b, c, d in sides:
        # The eave faces the garth; this winding gives an upward normal only if the outer edge comes after it.
        along = unit(b - a)
        up = unit(d - a)
        n = np.cross(along, up)
        if n[1] < 0:
            m.poly("roof", [b, a, d, c], uvfn=slope_uv(a, along, up))
        else:
            m.poly("roof", [a, b, c, d], uvfn=slope_uv(a, along, up))
    # Inner eave fascia
    for a, b in ((v(-I, 0, I), v(I, 0, I)), (v(I, 0, I), v(I, 0, -I)), (v(I, 0, -I), v(-I, 0, -I)), (v(-I, 0, -I), v(-I, 0, I))):
        c, d = b + v(0, thickness, 0), a + v(0, thickness, 0)
        # The fascia faces inward, toward the garth.
        m.poly("wood", [b, a, d, c])
    # Underside of the eave, seen from the garth.
    for a, b, c, d in ((v(-I, 0, I), v(I, 0, I), v(O, 0, O), v(-O, 0, O)), (v(I, 0, I), v(I, 0, -I), v(O, 0, -O), v(O, 0, O)),
                       (v(I, 0, -I), v(-I, 0, -I), v(-O, 0, -O), v(O, 0, -O)), (v(-I, 0, -I), v(-I, 0, I), v(-O, 0, O), v(-O, 0, -O))):
        m.poly("wood", [a, b, c, d] if np.cross(b - a, d - a)[1] < 0 else [b, a, d, c])
    m.write()


# ------------------------------------------------------------------ arches

def arc(r, n, cx=0.0, y=0.0, a0=math.pi, a1=0.0):
    return [(cx + r * math.cos(a0 + (a1 - a0) * i / n), y + r * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]


def arch_wall(m, cx, half, spring, r, top, z0, z1, wall="ashlar", ring="dressed", ring_w=0.3, ring_proud=0.04, seg=14, soffit="dressed"):
    """A wall panel between x = cx-half and cx+half from y=spring to y=top, with a round opening of radius r.
    Below the springing the panel is open. Front is +z (z1), back is -z (z0)."""
    pts = arc(r, seg, cx, spring)
    # Side strips from the panel edge to the opening edge at the springing.
    for z, sign in ((z1, 1), (z0, -1)):
        if half > r + 1e-4:
            for xa, xb in ((cx - half, cx - r), (cx + r, cx + half)):
                q = [v(xa, spring, z), v(xb, spring, z), v(xb, top, z), v(xa, top, z)]
                # The strips cover spring..top beside the arch.
                m.poly(wall, q if sign > 0 else q[::-1])
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            q = [v(x0, y0, z), v(x1, y1, z), v(x1, top, z), v(x0, top, z)]
            m.poly(wall, q if sign > 0 else q[::-1])
    # Soffit
    s = UV.get(soffit, 3.0)
    acc = 0.0
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        d = math.hypot(x1 - x0, y1 - y0)
        n0 = unit(v(cx - x0, spring - y0, 0))
        n1 = unit(v(cx - x1, spring - y1, 0))
        if np.linalg.norm(n0) < 1e-6:
            n0 = n1
        quad = [v(x0, y0, z0), v(x1, y1, z0), v(x1, y1, z1), v(x0, y0, z1)]
        uvs = [(acc / s, z0 / s), ((acc + d) / s, z0 / s), ((acc + d) / s, z1 / s), (acc / s, z1 / s)]
        m.add(soffit, quad, [n0, n1, n1, n0], uvs)
        acc += d
    # Voussoir ring, slightly proud on both faces.
    if ring_w > 0:
        outer = arc(r + ring_w, seg, cx, spring)
        for z, sign in ((z1 + ring_proud, 1), (z0 - ring_proud, -1)):
            for i in range(seg):
                a, b = pts[i], pts[i + 1]
                c, d = outer[i + 1], outer[i]
                q = [v(a[0], a[1], z), v(b[0], b[1], z), v(c[0], c[1], z), v(d[0], d[1], z)]
                # Radial UVs read as cut stones.
                um = (i + 0.5) / seg * 2.0
                uvs = [(i / seg * 2.0, 0.0), ((i + 1) / seg * 2.0, 0.0), ((i + 1) / seg * 2.0, ring_w / 3.0), (i / seg * 2.0, ring_w / 3.0)]
                n = v(0, 0, sign)
                if sign > 0:
                    m.add(ring, q, [n] * 4, uvs)
                else:
                    m.add(ring, q[::-1], [n] * 4, uvs[::-1])
            # Ring's outer edge, so it doesn't look paper thin.
            for i in range(seg):
                c, d = outer[i + 1], outer[i]
                zb = z1 if sign > 0 else z0
                q = [v(d[0], d[1], zb), v(c[0], c[1], zb), v(c[0], c[1], z), v(d[0], d[1], z)]
                nr = unit(v((c[0] + d[0]) / 2 - cx, (c[1] + d[1]) / 2 - spring, 0))
                pts3 = q if sign < 0 else q[::-1]
                m.add(ring, pts3, [nr] * 4, [(i / seg * 2, 0), ((i + 1) / seg * 2, 0), ((i + 1) / seg * 2, 0.02), (i / seg * 2, 0.02)])


def column(m, cx, cz, y0, y1, r, mat="dressed", cap=None, plinth=None, sides=14):
    """A round shaft with a torus-like base and a simple capital, between y0 and y1."""
    cap_w = cap or r * 2.6
    pl = plinth or r * 2.6
    cap_h = 0.32 * cap_w
    base_h = 0.22 * pl
    profile = [(r * 1.28, y0 + base_h), (r * 1.3, y0 + base_h + 0.08), (r * 1.06, y0 + base_h + 0.16), (r, y0 + base_h + 0.34),
               (r * 0.92, y1 - cap_h - 0.3), (r * 0.92, y1 - cap_h - 0.24), (r * 1.08, y1 - cap_h - 0.2), (r * 1.08, y1 - cap_h - 0.12), (cap_w * 0.42, y1 - cap_h)]
    m.lathe(mat, profile, sides=sides, center=(cx, cz), cap_top=False)
    m.box(mat, cx - pl / 2, cx + pl / 2, y0, y0 + base_h, cz - pl / 2, cz + pl / 2, bottom=False)
    m.box(mat, cx - cap_w / 2, cx + cap_w / 2, y1 - cap_h, y1, cz - cap_w / 2, cz + cap_w / 2, bottom=True, top=False)


def arcade(name, bays, bay, spring, top, thick, ends):
    """A run of round arches on columns along X, the first and last columns optional. y=0 is the floor."""
    m = Mesh(name)
    half_t = thick / 2
    total = bays * bay
    x0 = -total / 2
    r = (bay - 0.54) / 2
    for i in range(bays):
        cx = x0 + bay * (i + 0.5)
        arch_wall(m, cx, bay / 2, spring, r, top, -half_t, half_t, ring_w=0.26)
    for i in range(bays + 1):
        if not ends and i in (0, bays):
            continue
        column(m, x0 + i * bay, 0, 0, spring + 0.02, 0.2, cap=0.54, plinth=0.56)
    if ends:
        # Wall ends
        for x, flip in ((x0 - 0.0, -1), (x0 + total, 1)):
            q = [v(x, spring, half_t), v(x, spring, -half_t), v(x, top, -half_t), v(x, top, half_t)]
            m.poly("ashlar", q if flip > 0 else q[::-1])
    # Top string course and flat top
    m.box("dressed", x0 - 0.02, x0 + total + 0.02, top - 0.2, top, -half_t - 0.07, half_t + 0.07, bottom=True)
    m.write()


def gate(name, W, rise_extra, thick, rings=1, ring_w=0.34):
    """A round-arched panel for a wall opening of width W. y=0 is the springing line, y=top the top of the wall."""
    m = Mesh(name)
    r = W / 2
    top = r + rise_extra
    arch_wall(m, 0, r, 0, r, top, -thick / 2, thick / 2, ring_w=ring_w, ring_proud=0.05)
    if rings > 1:
        # A second, larger ring for the chapel's great door.
        for k in range(1, rings):
            arch_ring_only(m, r + ring_w * k + 0.01 * k, ring_w, thick / 2 + 0.05 + 0.05 * k)
    m.write()


def arch_ring_only(m, r, w, z, seg=16):
    inner, outer = arc(r, seg), arc(r + w, seg)
    for sign in (1, -1):
        for i in range(seg):
            a, b, c, d = inner[i], inner[i + 1], outer[i + 1], outer[i]
            zz = z * sign
            q = [v(a[0], a[1], zz), v(b[0], b[1], zz), v(c[0], c[1], zz), v(d[0], d[1], zz)]
            uvs = [(i / seg * 3, 0.1), ((i + 1) / seg * 3, 0.1), ((i + 1) / seg * 3, 0.1 + w / 3), (i / seg * 3, 0.1 + w / 3)]
            n = v(0, 0, sign)
            if sign > 0:
                m.add("dressed", q, [n] * 4, uvs)
            else:
                m.add("dressed", q[::-1], [n] * 4, uvs[::-1])
            # Inner edge from the wall out to this ring.
            zb = (z - 0.05) * sign
            e = [v(a[0], a[1], zb), v(b[0], b[1], zb), v(b[0], b[1], zz), v(a[0], a[1], zz)]
            nr = unit(v(-(a[0] + b[0]) / 2, -(a[1] + b[1]) / 2, 0))
            m.add("dressed", e if sign < 0 else e[::-1], [nr] * 4, [(i / seg * 3, 0), ((i + 1) / seg * 3, 0), ((i + 1) / seg * 3, 0.02), (i / seg * 3, 0.02)])


def tall_column(name, h, r):
    m = Mesh(name)
    column(m, 0, 0, 0, h, r, cap=r * 2.5, plinth=r * 2.5, sides=18)
    m.write()


def rose_window(name, r, depth=0.1):
    """A wheel window for the chapel's west front: dark glass behind stone tracery."""
    m = Mesh(name)
    seg = 32
    # Glass
    m.images["glass"] = ("textures/glass_diff.jpg", "textures/glass_nor.jpg", "textures/glass_arm.jpg")
    z = depth * 0.5
    pts = [(r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg)) for i in range(seg)]
    m.poly("glass", [v(x, y + r + 0.3, z) for x, y in pts], uvfn=lambda p: (p[0] / (2 * r) + 0.5, 1 - (p[1] - 0.3) / (2 * r)))
    # Ring
    cy = r + 0.3
    for rin, rout, zz in ((r * 0.9, r + 0.26, depth), (0.0, r * 0.2, depth)):
        for i in range(seg):
            a0, a1 = 2 * math.pi * i / seg, 2 * math.pi * (i + 1) / seg
            q = [v(rin * math.cos(a0), cy + rin * math.sin(a0), zz), v(rout * math.cos(a0), cy + rout * math.sin(a0), zz),
                 v(rout * math.cos(a1), cy + rout * math.sin(a1), zz), v(rin * math.cos(a1), cy + rin * math.sin(a1), zz)]
            if rin < 1e-3:
                q = q[1:]
            m.poly("dressed", q)
    # Spokes, 2 mm behind the rings they run into, so no two faces share a plane where they overlap (they would
    # flicker).
    zs = depth - 0.002
    for i in range(8):
        a = 2 * math.pi * i / 8 + math.pi / 8
        c, s = math.cos(a), math.sin(a)
        w = 0.05
        a0, a1 = r * 0.2, r * 0.92
        q = [v(c * a0 + s * w, cy + s * a0 - c * w, zs), v(c * a1 + s * w, cy + s * a1 - c * w, zs),
             v(c * a1 - s * w, cy + s * a1 + c * w, zs), v(c * a0 - s * w, cy + s * a0 + c * w, zs)]
        m.poly("dressed", q)
    # Make the flat back at y=0 so the model sits on a ledge. Its face is a little behind the ring's, for the same reason.
    m.box("dressed", -r * 0.5, r * 0.5, 0, 0.3, 0, depth - 0.004)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    size = 256
    yy, xx = np.mgrid[0:size, 0:size]
    a = np.arctan2(yy - size / 2, xx - size / 2)
    d = np.hypot(yy - size / 2, xx - size / 2) / (size / 2)
    wedge = ((a + math.pi) / (2 * math.pi) * 8).astype(int) % 8
    palette = np.array([[0.65, 0.16, 0.10], [0.12, 0.22, 0.52], [0.72, 0.52, 0.12], [0.12, 0.38, 0.22],
                        [0.65, 0.16, 0.10], [0.12, 0.22, 0.52], [0.72, 0.52, 0.12], [0.34, 0.12, 0.44]])
    col = palette[wedge] * (0.55 + 0.45 * np.sin(d * 18)[..., None] ** 2)
    Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)).save(os.path.join(tex, "glass_diff.jpg"), quality=88)
    Image.new("RGB", (4, 4), (128, 128, 255)).save(os.path.join(tex, "glass_nor.jpg"), quality=95)
    Image.new("RGB", (4, 4), (255, 40, 0)).save(os.path.join(tex, "glass_arm.jpg"), quality=95)


# ------------------------------------------------------------------ fountain, well, bell

def fountain(name, r=2.6, rim=0.72):
    m = Mesh(name)
    sides = 8
    rot = math.pi / sides
    # Octagonal basin wall, built as a lathe with few sides and hard edges.
    def ring(rad, y):
        return [v(rad * math.cos(rot + 2 * math.pi * i / sides), y, rad * math.sin(rot + 2 * math.pi * i / sides)) for i in range(sides)]
    outer0, outer1 = ring(r, 0.0), ring(r, rim)
    inner0, inner1 = ring(r - 0.34, 0.2), ring(r - 0.34, rim)
    lip0 = ring(r + 0.06, rim - 0.1)
    lip1 = ring(r + 0.06, rim)
    plinth0, plinth1 = ring(r + 0.2, 0.0), ring(r + 0.2, 0.16)
    for i in range(sides):
        j = (i + 1) % sides
        m.poly("dressed", [plinth1[i], plinth1[j], plinth0[j], plinth0[i]])
        m.poly("dressed", [plinth1[j], plinth1[i], outer0[i] + v(0, 0.16, 0), outer0[j] + v(0, 0.16, 0)])
        m.poly("dressed", [outer1[i], outer1[j], outer0[j], outer0[i]])
        m.poly("dressed", [lip1[i], lip1[j], lip0[j], lip0[i]])
        m.poly("dressed", [lip1[j], lip1[i], inner1[i], inner1[j]])
        m.poly("dressed", [inner0[i], inner0[j], inner1[j], inner1[i]])
    # Water
    m.images["water"] = ("textures/water_diff.jpg", "textures/water_nor.jpg", "textures/water_arm.jpg")
    wy = rim - 0.14
    wr = r - 0.34
    m.poly("water", [v(wr * math.cos(rot + 2 * math.pi * i / sides), wy, -wr * math.sin(rot + 2 * math.pi * i / sides)) for i in range(sides)],
           uvfn=lambda p: (p[0] / 0.9, p[2] / 0.9))
    # Pedestal and upper bowl
    m.lathe("dressed", [(0.62, 0.2), (0.62, 0.8), (0.42, 1.0), (0.34, 1.35), (0.34, 1.62), (0.5, 1.72), (1.22, 1.92), (1.3, 2.04), (1.14, 2.08), (0.3, 2.0)], sides=20, cap_top=False)
    m.lathe("dressed", [(0.3, 2.0), (0.24, 2.18), (0.72, 2.3), (0.72, 2.42)], sides=20, cap_top=True)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    rng = np.random.default_rng(7)
    size = 256
    n = rng.normal(size=(size, size))
    from_blur = np.fft.ifft2(np.fft.fft2(n) * np.exp(-(np.fft.fftfreq(size)[None, :] ** 2 + np.fft.fftfreq(size)[:, None] ** 2) * 900)).real
    from_blur /= np.abs(from_blur).max()
    gx = np.roll(from_blur, -1, 1) - from_blur
    gy = np.roll(from_blur, -1, 0) - from_blur
    nor = np.stack([0.5 - gx * 0.7, 0.5 - gy * 0.7, np.ones_like(gx)], -1)
    Image.fromarray((np.clip(nor, 0, 1) * 255).astype(np.uint8)).save(os.path.join(tex, "water_nor.jpg"), quality=90)
    base = np.zeros((16, 16, 3), dtype=np.uint8)
    base[..., 0], base[..., 1], base[..., 2] = 22, 40, 44
    Image.fromarray(base).save(os.path.join(tex, "water_diff.jpg"), quality=95)
    Image.new("RGB", (4, 4), (255, 22, 0)).save(os.path.join(tex, "water_arm.jpg"), quality=95)


def well(name):
    m = Mesh(name)
    m.lathe("dressed", [(1.02, 0.0), (1.02, 0.1), (0.94, 0.14), (0.94, 0.78), (1.0, 0.82), (1.0, 0.92), (0.72, 0.92), (0.72, 0.3)], sides=20, cap_top=False)
    m.poly("flagstone", [v(0.72 * math.cos(2 * math.pi * i / 20), 0.3, -0.72 * math.sin(2 * math.pi * i / 20)) for i in range(20)])
    m.write()


def bell(name):
    m = Mesh(name)
    m.images["bronze"] = ("textures/bronze_diff.jpg", "textures/bronze_nor.jpg", "textures/bronze_arm.jpg")
    m.lathe("bronze", [(0.72, 0.0), (0.76, 0.05), (0.6, 0.28), (0.44, 0.62), (0.38, 0.95), (0.3, 1.12), (0.1, 1.2)], sides=22, cap_top=True, scale=1.0)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    rng = np.random.default_rng(3)
    a = rng.normal(0, 1, (128, 128)).cumsum(0).cumsum(1)
    a = (a - a.mean()) / (a.std() + 1e-6)
    col = np.stack([0.20 + 0.03 * a, 0.27 + 0.05 * a, 0.22 + 0.04 * a], -1)
    Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)).save(os.path.join(tex, "bronze_diff.jpg"), quality=90)
    Image.new("RGB", (4, 4), (128, 128, 255)).save(os.path.join(tex, "bronze_nor.jpg"), quality=95)
    Image.new("RGB", (4, 4), (255, 120, 255)).save(os.path.join(tex, "bronze_arm.jpg"), quality=95)


# ------------------------------------------------------------------ trees

def smooth_noise(seed):
    rng = random.Random(seed)
    ph = [(rng.uniform(1.0, 2.2), rng.uniform(1.0, 2.2), rng.uniform(1.0, 2.2), rng.uniform(0, 6.28), rng.uniform(0.3, 1.0)) for _ in range(9)]
    tot = sum(p[4] for p in ph)

    def f(x, y, z, freq=1.0):
        s = 0.0
        for a, b, c, d, w in ph:
            s += w * math.sin(a * x * freq + b * y * freq + c * z * freq + d)
        return s / tot
    return f


def foliage_blob(m, mat, center, radii, seed, stacks=9, slices=14, bump=0.22, square=1.0, floor=None, tex=(5.0, 3.0), fine=0.5):
    """A lumpy ellipsoid with smooth normals. `square` below 1 pushes it toward a rounded box."""
    nz = smooth_noise(seed)
    cx, cy, cz = center
    rx, ry, rz = radii

    def sq(c):
        return math.copysign(abs(c) ** square, c)
    pos = []
    for j in range(stacks + 1):
        th = math.pi * j / stacks
        row = []
        for i in range(slices):
            ph = 2 * math.pi * i / slices
            st, ct, cp, sp = math.sin(th), math.cos(th), math.cos(ph), math.sin(ph)
            dx, dy, dz = sq(st) * sq(cp), sq(ct), sq(st) * sq(sp)
            ux, uy, uz = dx * rx, dy * ry, dz * rz
            k = 1 + bump * nz(ux * 1.6, uy * 1.6, uz * 1.6, 1.6) + bump * fine * nz(ux * 4, uy * 4, uz * 4, 2.2)
            y = cy + ry * dy * k
            if floor is not None:
                y = max(y, floor)
            row.append(v(cx + rx * dx * k, y, cz + rz * dz * k))
        pos.append(row)
    nrm = []
    for j in range(stacks + 1):
        row = []
        for i in range(slices):
            a = pos[j][(i + 1) % slices] - pos[j][(i - 1) % slices]
            b = pos[min(j + 1, stacks)][i] - pos[max(j - 1, 0)][i]
            n = unit(np.cross(a, b))
            if np.dot(n, pos[j][i] - v(cx, cy, cz)) < 0:
                n = -n
            row.append(n)
        nrm.append(row)
    for j in range(stacks):
        for i in range(slices):
            i2 = (i + 1) % slices
            a, b, c, d = pos[j][i], pos[j][i2], pos[j + 1][i2], pos[j + 1][i]
            na, nb, nc, nd = nrm[j][i], nrm[j][i2], nrm[j + 1][i2], nrm[j + 1][i]
            u0, u1 = i / slices * tex[0], (i + 1) / slices * tex[0]
            v0, v1 = j / stacks * tex[1], (j + 1) / stacks * tex[1]
            pts = [a, b, c, d]
            nn = [na, nb, nc, nd]
            uu = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
            f = np.cross(pts[1] - pts[0], pts[3] - pts[0]) if np.linalg.norm(pts[1] - pts[0]) > 1e-6 else np.cross(pts[2] - pts[1], pts[3] - pts[1])
            if np.dot(f, na + nb + nc + nd) < 0:
                pts, nn, uu = pts[::-1], nn[::-1], uu[::-1]
            m.add(mat, pts, nn, uu)


def trunk(m, mat, pts, r0, r1, sides=9):
    for k in range(len(pts) - 1):
        a, b = pts[k], pts[k + 1]
        ra = r0 + (r1 - r0) * k / (len(pts) - 1)
        rb = r0 + (r1 - r0) * (k + 1) / (len(pts) - 1)
        for i in range(sides):
            a0, a1 = 2 * math.pi * i / sides, 2 * math.pi * (i + 1) / sides
            c0, s0, c1, s1 = math.cos(a0), math.sin(a0), math.cos(a1), math.sin(a1)
            q = [v(a[0] + ra * c1, a[1], a[2] + ra * s1), v(a[0] + ra * c0, a[1], a[2] + ra * s0),
                 v(b[0] + rb * c0, b[1], b[2] + rb * s0), v(b[0] + rb * c1, b[1], b[2] + rb * s1)]
            n = [v(c1, 0, s1), v(c0, 0, s0), v(c0, 0, s0), v(c1, 0, s1)]
            uv = [(a[1] / 1.2, (i + 1) / sides * 0.8), (a[1] / 1.2, i / sides * 0.8), (b[1] / 1.2, i / sides * 0.8), (b[1] / 1.2, (i + 1) / sides * 0.8)]
            m.add(mat, q, n, uv)


def tinted(src, dst, gain, size=1024, gamma=1.0):
    im = Image.open(src).convert("RGB").resize((size, size), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float32) / 255.0
    lum = a.mean(-1, keepdims=True)
    a = lum ** gamma * np.array(gain, dtype=np.float32) + (a - lum) * 0.5
    Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(dst, quality=86)


def cypress(name, seed, h=9.5, r=0.85):
    """Mediterranean cypress: a tall, tight flame of dark foliage, closing to a point."""
    m = Mesh(name)
    nz = smooth_noise(seed)
    m.images["leaf"] = ("textures/leaf_diff.jpg", TEX + "leaf_nor.jpg", TEX + "leaf_arm.jpg")
    rings, slices = 30, 22
    pos = []
    trunk_h = 0.45
    for j in range(rings + 1):
        t = j / rings
        y = trunk_h + (h - trunk_h) * t
        prof = (math.sin(min(t * 3.2, 1.0) * math.pi * 0.5) ** 0.7) * (1 - t ** 2.2) ** 0.9 if t > 0 else 0.0
        row = []
        for i in range(slices):
            a = 2 * math.pi * i / slices
            ca, sa = math.cos(a), math.sin(a)
            bump = 1 + 0.28 * nz(ca * 1.6, y * 0.55, sa * 1.6, 1.3) + 0.2 * nz(ca * 4, y * 1.5, sa * 4, 1.7) + 0.08 * nz(ca * 9, y * 3.5, sa * 9, 1.0)
            lean = 0.018 * y * math.sin(seed)
            row.append(v(r * prof * bump * ca + lean, y, r * prof * bump * sa))
        pos.append(row)

    def n_at(jj, ii):
        tang = pos[jj][(ii + 1) % slices] - pos[jj][(ii - 1) % slices]
        up = pos[min(jj + 1, rings)][ii] - pos[max(jj - 1, 0)][ii]
        return unit(np.cross(up, tang))
    for j in range(rings):
        for i in range(slices):
            i2 = (i + 1) % slices
            a, b, c, d = pos[j][i2], pos[j][i], pos[j + 1][i], pos[j + 1][i2]
            uu = [((i + 1) / slices * 4, j / rings * 12), (i / slices * 4, j / rings * 12), (i / slices * 4, (j + 1) / rings * 12), ((i + 1) / slices * 4, (j + 1) / rings * 12)]
            nn = [n_at(j, i2), n_at(j, i), n_at(j + 1, i), n_at(j + 1, i2)]
            if np.linalg.norm(a - b) < 1e-5:
                m.add("leaf", [a, c, d], [nn[0], nn[2], nn[3]], [uu[0], uu[2], uu[3]])
            elif np.linalg.norm(c - d) < 1e-5:
                m.add("leaf", [a, b, c], nn[:3], uu[:3])
            else:
                m.add("leaf", [a, b, c, d], nn, uu)
    trunk(m, "wood", [v(0, 0, 0), v(0, trunk_h + 0.4, 0)], 0.15, 0.11)
    m.pad_bounds(r * 2)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    tinted(os.path.join(LEAF_SOURCE, "foliage_diff.jpg"), os.path.join(tex, "leaf_diff.jpg"), (0.36, 0.5, 0.26), size=512, gamma=0.72)


def olive(name, seed, h=5.4, spread=2.5):
    """A broad, silvery tree with a twisted trunk and a crown of many small clumps."""
    m = Mesh(name)
    m.images["leaf"] = ("textures/leaf_diff.jpg", TEX + "leaf_nor.jpg", TEX + "leaf_arm.jpg")
    m.images["bark"] = (TEX + "wood_diff.jpg", TEX + "wood_nor.jpg", TEX + "wood_arm.jpg")
    rng = random.Random(seed)
    lean = rng.uniform(0, 6.28)
    lx, lz = math.cos(lean), math.sin(lean)
    t = [v(0, 0, 0), v(0.05 * lx, 0.6, 0.05 * lz), v(0.1 * lx, 1.25, 0.1 * lz), v(0.04 * lx, 2.0, 0.04 * lz)]
    trunk(m, "bark", t, 0.26, 0.14)
    tips = []
    for k in range(5):
        a = lean + k * 1.3 + rng.uniform(-0.3, 0.3)
        tip = v(0.04 * lx + math.cos(a) * spread * 0.72, 2.0 + rng.uniform(0.8, 1.5), 0.04 * lz + math.sin(a) * spread * 0.72)
        trunk(m, "bark", [t[-1], (t[-1] + tip) * 0.5 + v(0, 0.14, 0), tip], 0.11, 0.035, sides=6)
    for k in range(17):
        a = lean + k * 2.39
        d = spread * (0.1 + 0.86 * math.sqrt((k + 0.5) / 17))
        y = h * (0.6 + 0.3 * (1 - d / spread) + rng.uniform(-0.05, 0.05))
        rad = spread * rng.uniform(0.24, 0.36)
        foliage_blob(m, "leaf", (math.cos(a) * d, y, math.sin(a) * d), (rad, rad * rng.uniform(0.5, 0.7), rad), seed + 10 + k, stacks=9, slices=14, bump=0.42, tex=(5.0, 3.0), fine=0.9)
    m.pad_bounds(spread * 1.5)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    tinted(os.path.join(LEAF_SOURCE, "foliage_diff.jpg"), os.path.join(tex, "leaf_diff.jpg"), (0.66, 0.74, 0.54), size=512, gamma=0.62)


def hedge(name, L, W, H, seed):
    """A clipped box hedge: a rounded, lumpy block, flat at the ground."""
    m = Mesh(name)
    m.images["leaf"] = ("textures/leaf_diff.jpg", TEX + "leaf_nor.jpg", TEX + "leaf_arm.jpg")
    foliage_blob(m, "leaf", (0, H * 0.42, 0), (L / 2, H * 0.62, W / 2), seed, stacks=14, slices=int(16 + L * 14), bump=0.07, square=0.34, floor=0.0, tex=(L * 1.2, 1.6), fine=0.6)
    m.write()
    tex = os.path.join(MODELS, name, "textures")
    os.makedirs(tex, exist_ok=True)
    tinted(os.path.join(LEAF_SOURCE, "foliage_diff.jpg"), os.path.join(tex, "leaf_diff.jpg"), (0.46, 0.62, 0.3), size=512, gamma=0.68)


def door(name, w=1.24, h=2.5, frame=True):
    """A round-headed plank door in a stone frame. Its back is at z=0, y=0 at the threshold."""
    m = Mesh(name)
    m.images["plank"] = (TEX + "wood_diff.jpg", TEX + "wood_nor.jpg", TEX + "wood_arm.jpg")
    r = w / 2
    spring = h - r
    seg = 12
    arc_pts = arc(r, seg, 0.0, spring)
    outline = [(-r, 0.0)] + arc_pts + [(r, 0.0)]
    # Planks run up the door: the texture's rows go along u, so u follows y.
    def plank_uv(p):
        return (p[1] / 2.5, p[0] / 2.5)
    z = 0.05
    # Fan from the middle of the door so the round head fills cleanly.
    centre = v(0, spring * 0.6, z)
    for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]):
        tri = [centre, v(x1, y1, z), v(x0, y0, z)]
        if np.cross(tri[1] - tri[0], tri[2] - tri[0])[2] < 0:
            tri = tri[::-1]
        m.poly("plank", tri, uvfn=plank_uv)
    if not frame:
        for y in (h * 0.2, h * 0.5):
            m.box("iron", -r + 0.1, r - 0.1, y, y + 0.12, z, z + 0.04)
        # Its back stands 2 mm off the planks, so it doesn't share a plane with the straps' backs where they cross.
        m.box("wood", -0.05, 0.05, 0, spring + r - 0.02, z + 0.002, z + 0.06)
        m.write()
        return
    # Frame
    fw = 0.17
    outer = arc(r + fw, seg, 0.0, spring)
    fz = 0.11
    for i in range(seg):
        a, b, c, d = arc_pts[i], arc_pts[i + 1], outer[i + 1], outer[i]
        m.poly("dressed", [v(a[0], a[1], fz), v(b[0], b[1], fz), v(c[0], c[1], fz), v(d[0], d[1], fz)],
               uvfn=lambda p: (math.atan2(p[1] - spring, p[0]) * 1.2, 0.2))
        m.poly("dressed", [v(d[0], d[1], 0.0), v(c[0], c[1], 0.0), v(c[0], c[1], fz), v(d[0], d[1], fz)][::-1])
        m.poly("dressed", [v(a[0], a[1], 0.0), v(b[0], b[1], 0.0), v(b[0], b[1], fz), v(a[0], a[1], fz)])
    m.box("dressed", -r - fw, -r, 0, spring, 0, fz, bottom=False, top=False)
    m.box("dressed", r, r + fw, 0, spring, 0, fz, bottom=False, top=False)
    # Iron straps and a ring
    for y in (0.5, spring - 0.25):
        m.box("iron", -r + 0.05, r - 0.28, y, y + 0.07, z, z + 0.025)
    m.write()


def extrude(m, mat, outline, z0, z1):
    """A prism from a convex outline in the XY plane."""
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(outline, outline[1:] + outline[:1]))
    if area < 0:
        outline = outline[::-1]
    m.poly(mat, [v(x, y, z1) for x, y in outline])
    m.poly(mat, [v(x, y, z0) for x, y in outline[::-1]])
    for a, b in zip(outline, outline[1:] + outline[:1]):
        m.poly(mat, [v(a[0], a[1], z0), v(b[0], b[1], z0), v(b[0], b[1], z1), v(a[0], a[1], z1)])


def headstone(name):
    """A round-topped stone slab with a cut cross, 0.9 m wide and 1.1 m tall, on a low kerb."""
    m = Mesh(name)
    w, h, t = 0.45, 1.1, 0.11
    spring = h - w
    outline = [(-w, 0.14)] + arc(w, 10, 0.0, spring) + [(w, 0.14)]
    extrude(m, "sandstone", outline, -t, t)
    m.box("dressed", -0.56, 0.56, 0, 0.14, -0.3, 0.3, bottom=False)
    for s in (1, -1):
        # The arm stands 2 mm prouder than the upright, which sinks 2 mm into the slab: where they cross, no two faces
        # share a plane (they would flicker).
        def span(a, b):
            return (t + a, t + b) if s > 0 else (-t - b, -t - a)
        m.box("dressed", -0.045, 0.045, 0.5, 0.92, *span(-0.002, 0.015), bottom=False)
        m.box("dressed", -0.17, 0.17, 0.72, 0.8, *span(0.0, 0.017), bottom=False)
    m.write()


def shade_material():
    """A nearly black, slightly glossy surface for window panes, and plain linen."""
    rng = np.random.default_rng(11)
    lin = rng.normal(0, 1, (128, 128))
    weave = (np.roll(lin, 1, 0) + lin + np.roll(lin, 1, 1)) / 3
    base = np.stack([0.80 + 0.03 * weave, 0.77 + 0.03 * weave, 0.69 + 0.03 * weave], -1)
    Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "linen_diff.jpg"), quality=88)
    Image.new("RGB", (8, 8), (128, 128, 255)).save(os.path.join(TEXTURES, "linen_nor.jpg"), quality=95)
    Image.new("RGB", (8, 8), (255, 235, 0)).save(os.path.join(TEXTURES, "linen_arm.jpg"), quality=95)
    Image.new("RGB", (8, 8), (20, 24, 30)).save(os.path.join(TEXTURES, "shade_diff.jpg"), quality=95)
    Image.new("RGB", (8, 8), (128, 128, 255)).save(os.path.join(TEXTURES, "shade_nor.jpg"), quality=95)
    Image.new("RGB", (8, 8), (255, 70, 0)).save(os.path.join(TEXTURES, "shade_arm.jpg"), quality=95)


def leaf_maps():
    Image.open(os.path.join(LEAF_SOURCE, "foliage_nor.jpg")).convert("RGB").resize((512, 512), Image.LANCZOS).save(os.path.join(TEXTURES, "leaf_nor.jpg"), quality=86)
    Image.open(os.path.join(LEAF_SOURCE, "foliage_arm.jpg")).convert("RGB").resize((256, 256), Image.LANCZOS).save(os.path.join(TEXTURES, "leaf_arm.jpg"), quality=86)


def main():
    leaf_maps()
    for r in (100, 125, 150, 175, 200, 225, 250, 275, 300, 350, 400):
        hip_roof(f"cl_hip_{r}", r / 100)
    # Chapel, refectory, dormitory: wall footprint L x W, ridge along X.
    gable_roof("cl_gable_chapel", 28.0, 24.0)
    gable_roof("cl_gable_refectory", 31.0, 18.0)
    gable_roof("cl_gable_dorm", 28.0, 6.0)
    gable_roof("cl_gable_infirmary", 21.0, 18.0)
    pyramid("cl_spire", 8.2, 7.5)
    cloister_roof("cl_cloister_roof", 13.2, 9.45, 1.5)
    arcade("cl_arcade_long", 5, 4.0, 2.6, 4.6, 0.5, True)
    arcade("cl_arcade_short", 5, 4.0, 2.6, 4.6, 0.5, False)
    # Wall openings: spring line at y=0.
    gate("cl_gate_4", 4.0, 1.6, 0.8)
    gate("cl_gate_3", 3.0, 1.0, 0.5)
    gate("cl_gate_3a", 3.0, 2.3, 0.8)
    gate("cl_gate_35", 3.5, 2.95, 0.9)
    gate("cl_gate_4t", 4.0, 4.2, 0.8)
    gate("cl_portal", 4.5, 2.2, 0.9, rings=3, ring_w=0.3)
    gate("cl_belfry", 3.0, 0.6, 0.7, ring_w=0.22)
    tall_column("cl_column", 5.9, 0.4)
    rose_window("cl_rose", 1.7)
    fountain("cl_fountain")
    well("cl_well")
    bell("cl_bell")
    cypress("cl_cypress_a", 3, h=10.5, r=0.9)
    cypress("cl_cypress_b", 11, h=8.5, r=0.8)
    olive("cl_olive_a", 5)
    olive("cl_olive_b", 21, h=4.6, spread=2.1)
    hedge("cl_hedge", 5.0, 0.9, 1.05, 31)
    hedge("cl_hedge_b", 5.0, 0.9, 1.05, 47)
    door("cl_door")
    door("cl_gate_leaf", w=6.4, h=6.7, frame=False)
    headstone("cl_headstone")
    shade_material()
    print("models written")


if __name__ == "__main__":
    main()
