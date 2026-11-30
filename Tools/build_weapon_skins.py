#!/usr/bin/env python3
"""Paints every finish for every gun, and the knife: seven camouflages and gold. The models don't change: a finish is a second set
of pictures for the same model, written to Assets/models/<gun>/skins/<finish>/ under the names of the pictures they
stand in for.

Usage: python3 -I Tools/build_weapon_skins.py <project root> [gun ...] [--only finish,finish]

The pattern is made in the space the gun is in, not on its picture. Each point of the picture is traced back to
where it is on the gun, and the paint there is read from a pattern that fills space, so it runs unbroken across
the gun wherever the picture is cut into pieces. The paint goes over the gun's own picture, which keeps its
panel lines and grime, and comes off where that shows worn edges and markings. Painted parts stop being bare
metal: their own picture of how shiny they are is repainted too. Needs numpy and Pillow. The patterns are original
work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
MODELS = os.path.join(ROOT, "Assets", "models")

# Nodes the game leaves out of a model (`GLTFLoader.excludedNodes`).
EXCLUDED = {"service_pistol": ["_b", "magazine", "bullet"], "bolt_action_rifle_7_62": ["bolt_b", "bullet"]}


def rgb(r, g, b):
    return np.array([r, g, b], dtype=np.float32)


# Each gun: how long it really is in metres (patterns are sized in real centimetres), how much finer than a rifle's
# its patterns are drawn so a pistol shows a whole pattern too, and the materials that are never painted.
GUNS = {
    "ak_rifle": dict(length=0.88, seed=11, fine=1.0),
    "m4_carbine": dict(length=0.84, seed=23, fine=1.0),
    "mp5_smg": dict(length=0.68, seed=37, fine=1.15),
    "m249_lmg": dict(length=1.04, seed=41, fine=0.95),
    "bolt_action_rifle_7_62": dict(length=1.10, seed=53, fine=0.95, leave=["glass"]),
    "service_pistol": dict(length=0.20, seed=67, fine=2.3),
    "desert_eagle": dict(length=0.27, seed=79, fine=2.1, leave=["Grip", "Magazine", "Accessories"]),
    "fal_rifle": dict(length=1.14, seed=89, fine=0.95),
    # The knife: the same finishes on the blade's flats, guard and grip; its sharpened edge, bright against the rest,
    # comes through as a worn edge does.
    "combat_knife": dict(length=0.31, seed=97, fine=2.2),
}

# Each finish, by its folder: the colours from the ground up, with how much of the gun each later one covers and how
# big its patches are on a rifle (in patches to the metre), and anything about the pattern's shape. Gold is one coat
# of metal, polished, not paint.
FINISHES = {
    "woodland": dict(name="Woodland",
                     coats=[(rgb(0.29, 0.33, 0.19), None, None), (rgb(0.34, 0.25, 0.15), 0.36, 17), (rgb(0.57, 0.51, 0.35), 0.22, 21), (rgb(0.06, 0.07, 0.05), 0.17, 24)]),
    "desert": dict(name="Desert",
                   coats=[(rgb(0.66, 0.56, 0.39), None, None), (rgb(0.80, 0.72, 0.55), 0.30, 15), (rgb(0.42, 0.31, 0.20), 0.22, 19), (rgb(0.24, 0.18, 0.12), 0.07, 46)]),
    "night": dict(name="Night",
                  coats=[(rgb(0.17, 0.19, 0.23), None, None), (rgb(0.05, 0.06, 0.07), 0.38, 16), (rgb(0.33, 0.36, 0.41), 0.17, 20), (rgb(0.09, 0.15, 0.25), 0.15, 26)]),
    "tiger": dict(name="Tiger Stripe", stretch=(0.22, 1.0, 0.45), slant=0.42,
                  coats=[(rgb(0.25, 0.27, 0.15), None, None), (rgb(0.09, 0.14, 0.07), 0.42, 46), (rgb(0.37, 0.32, 0.20), 0.12, 52), (rgb(0.03, 0.04, 0.03), 0.22, 58)]),
    "arctic": dict(name="Arctic",
                   coats=[(rgb(0.84, 0.86, 0.88), None, None), (rgb(0.60, 0.65, 0.70), 0.30, 16), (rgb(0.33, 0.40, 0.47), 0.14, 22)]),
    "digital": dict(name="Digital", block=0.0095,
                    coats=[(rgb(0.36, 0.39, 0.32), None, None), (rgb(0.16, 0.20, 0.16), 0.36, 18), (rgb(0.56, 0.57, 0.49), 0.22, 24), (rgb(0.07, 0.08, 0.07), 0.10, 30)]),
    "copperhead": dict(name="Copperhead", stretch=(0.3, 1.0, 0.5), slant=-0.5,
                       coats=[(rgb(0.63, 0.50, 0.31), None, None), (rgb(0.31, 0.20, 0.10), 0.40, 52), (rgb(0.09, 0.07, 0.05), 0.14, 64)]),
    "gold": dict(name="Gold", metal=True, coats=[(rgb(1.0, 0.74, 0.30), None, None)]),
}


# MARK: the model

def load(name):
    """The gun's triangles: for each picture its materials use, the corners' places on the picture and on the gun."""
    folder = os.path.join(MODELS, name)
    g = json.load(open(os.path.join(folder, name + ".gltf")))
    blobs = [open(os.path.join(folder, b["uri"]), "rb").read() for b in g["buffers"]]

    def read(index):
        a = g["accessors"][index]
        view = g["bufferViews"][a["bufferView"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        kind = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        stride = view.get("byteStride") or np.dtype(kind).itemsize * width
        raw = np.frombuffer(blobs[view.get("buffer", 0)], dtype=np.uint8, count=stride * (a["count"] - 1) + np.dtype(kind).itemsize * width, offset=start)
        rows = np.lib.stride_tricks.as_strided(raw, shape=(a["count"], np.dtype(kind).itemsize * width), strides=(stride, 1))
        return np.frombuffer(np.ascontiguousarray(rows).tobytes(), dtype=kind).reshape(a["count"], width)

    def matrix(node):
        if "matrix" in node:
            return np.array(node["matrix"], dtype=np.float64).reshape(4, 4).T
        m = np.eye(4)
        if "translation" in node:
            t = np.eye(4)
            t[:3, 3] = node["translation"]
            m = m @ t
        if "rotation" in node:
            x, y, z, w = node["rotation"]
            r = np.eye(4)
            r[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
            m = m @ r
        if "scale" in node:
            m = m @ np.diag(list(node["scale"]) + [1])
        return m

    images = g.get("images", [])
    textures = g.get("textures", [])

    def picture(material, slot):
        m = g["materials"][material]
        ref = m.get("pbrMetallicRoughness", {}).get(slot) if slot != "normalTexture" else m.get(slot)
        return None if ref is None else images[textures[ref["index"]]["source"]]["uri"]

    pieces = []   # (albedo file, shine file, material name, uv[n,3,2], position[n,3,3])

    def visit(index, parent):
        node = g["nodes"][index]
        if any(part in node.get("name", "") for part in EXCLUDED.get(name, [])):
            return
        world = parent @ matrix(node)
        if "mesh" in node:
            for prim in g["meshes"][node["mesh"]]["primitives"]:
                a = prim["attributes"]
                if "TEXCOORD_0" not in a:
                    continue
                pos = read(a["POSITION"]).astype(np.float64)
                pos = pos @ world[:3, :3].T + world[:3, 3]
                uv = read(a["TEXCOORD_0"]).astype(np.float64)
                idx = read(prim["indices"]).reshape(-1).astype(np.int64) if "indices" in prim else np.arange(len(pos))
                idx = idx[: len(idx) // 3 * 3].reshape(-1, 3)
                material = prim.get("material", 0)
                albedo = picture(material, "baseColorTexture")
                if albedo is None:
                    continue
                pieces.append((albedo, picture(material, "metallicRoughnessTexture"), g["materials"][material].get("name", ""), uv[idx], pos[idx]))
        for child in node.get("children", []):
            visit(child, world)

    scene = g.get("scenes", [{}])[g.get("scene", 0)].get("nodes") if g.get("scenes") else None
    for r in scene if scene is not None else range(len(g["nodes"])):
        visit(r, np.eye(4))
    return folder, pieces


def trace(size, uv, pos):
    """For every point of a picture `size` across, where it is on the gun, and whether it is on it at all."""
    where = np.zeros((size, size, 3), dtype=np.float32)
    on = np.zeros((size, size), dtype=bool)
    uv = (uv % 1.0) if (uv.min() < -0.001 or uv.max() > 1.001) else uv
    px = uv * size - 0.5
    for t in range(len(px)):
        a, b, c = px[t]
        x0, x1 = int(math.floor(min(a[0], b[0], c[0]))), int(math.ceil(max(a[0], b[0], c[0])))
        y0, y1 = int(math.floor(min(a[1], b[1], c[1]))), int(math.ceil(max(a[1], b[1], c[1])))
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, size - 1), min(y1, size - 1)
        if x1 < x0 or y1 < y0:
            continue
        det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(det) < 1e-12:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        l0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / det
        l1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / det
        l2 = 1 - l0 - l1
        inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not inside.any():
            continue
        p = l0[..., None] * pos[t, 0] + l1[..., None] * pos[t, 1] + l2[..., None] * pos[t, 2]
        block = where[y0:y1 + 1, x0:x1 + 1]
        block[inside] = p[inside]
        on[y0:y1 + 1, x0:x1 + 1] |= inside
    return where, on


def spread(values, on, steps=10):
    """Carries what is on the gun a little way out past its edges on the picture, so that no seam of the old colour
    shows where the picture is shrunk for distance."""
    values, on = values.copy(), on.copy()
    for _ in range(steps):
        grown = on.copy()
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            near, source = np.roll(on, (dy, dx), axis=(0, 1)), np.roll(values, (dy, dx), axis=(0, 1))
            take = near & ~grown
            values[take] = source[take]
            grown |= take
        on = grown
    return values, on


# MARK: the pattern

def lattice(ix, iy, iz, seed):
    h = (ix * 374761393 + iy * 668265263 + iz * 2147483647 + seed * 1274126177) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    h ^= h >> 16
    return (h & 0xFFFFFF).astype(np.float32) / float(1 << 24)


def noise(p, seed):
    """Smooth noise filling space, 0 to 1."""
    base = np.floor(p).astype(np.int64)
    f = (p - base).astype(np.float32)
    f = f * f * (3 - 2 * f)
    total = np.zeros(p.shape[:-1], dtype=np.float32)
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                weight = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * (f[..., 2] if dz else 1 - f[..., 2])
                total += weight * lattice(base[..., 0] + dx, base[..., 1] + dy, base[..., 2] + dz, seed)
    return total


def patches(p, seed):
    """Noise with a finer layer on it: the uneven edge of a patch of paint."""
    return (noise(p, seed) + 0.45 * noise(p * 2.3 + 17.0, seed + 5) + 0.2 * noise(p * 5.1 + 3.0, seed + 9)) / 1.65


def camouflage(points, spec, gun):
    """The paint at each point on the gun, in metres: the first coat everywhere, each later one in its patches."""
    p = points.astype(np.float64)
    fine = gun["fine"]
    if "block" in spec:
        block = spec["block"] / fine
        p = np.floor(p / block) * block
    if "slant" in spec:
        c, s = math.cos(spec["slant"]), math.sin(spec["slant"])
        p = np.stack([p[..., 0] * c - p[..., 1] * s, p[..., 0] * s + p[..., 1] * c, p[..., 2]], axis=-1)
    if "stretch" in spec:
        p = p * np.array(spec["stretch"])
    colour = np.broadcast_to(spec["coats"][0][0], points.shape).copy()
    for k, (coat, cover, size) in enumerate(spec["coats"][1:]):
        n = patches(p * size * fine + 100.0 * (k + 1), gun["seed"] + 31 * k)
        # The level that leaves `cover` of the gun above it.
        level = np.quantile(n[:: max(1, n.size // 200000)] if n.ndim == 1 else n, 1 - cover)
        edge = 0.006 if "block" not in spec else 0.0005
        a = np.clip((n - level) / edge * 0.5 + 0.5, 0, 1)[..., None]
        colour = colour * (1 - a) + coat * a
    return colour


def paint(name, finishes):
    gun = GUNS[name]
    folder, pieces = load(name)
    everything = np.concatenate([pos.reshape(-1, 3) for _, _, _, _, pos in pieces])
    low, high = everything.min(0), everything.max(0)
    metres = gun["length"] / float((high - low).max())
    pictures = sorted({albedo for albedo, _, _, _, _ in pieces})
    for albedo in pictures:
        mine = [p for p in pieces if p[0] == albedo]
        original = Image.open(os.path.join(folder, albedo)).convert("RGB")
        size = original.size[0]
        was = np.asarray(original, dtype=np.float32) / 255.0
        painted = [p for p in mine if not any(skip in p[2] for skip in gun.get("leave", []))]
        if not painted:
            continue
        where, on = trace(size, np.concatenate([p[3] for p in painted]), np.concatenate([p[4] for p in painted]))
        # Parts that share the picture but keep their own look (a scope's glass) are cut back out.
        bare = [p for p in mine if not any(p is q for q in painted)]
        if bare:
            _, off = trace(size, np.concatenate([p[3] for p in bare]), np.concatenate([p[4] for p in bare]))
            on &= ~off
        where, covered = spread(where, on)
        # The gun's own picture under the paint: how light each point is against what is round it. Panel lines and
        # grime come through; edges worn to bright metal and stamped markings come through as themselves.
        light = was.mean(-1)
        around = np.asarray(Image.fromarray((light * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(size / 90)), dtype=np.float32) / 255.0
        detail = np.clip(light / np.maximum(around, 0.02), 0.45, 1.5) ** 0.85
        worn = np.clip((light / np.maximum(around, 0.02) - 1.45) / 0.5, 0, 1) * np.clip((light - 0.22) / 0.2, 0, 1)
        hollow = np.clip((0.035 - light) / 0.02, 0, 1)
        shine = next((p[1] for p in mine if p[1]), None)
        arm_was = None
        if shine:
            arm_was = np.asarray(Image.open(os.path.join(folder, shine)).convert("RGB").resize((size, size), Image.LANCZOS), dtype=np.float32) / 255.0
        for key in finishes:
            spec = FINISHES[key]
            out = os.path.join(folder, "skins", key)
            os.makedirs(out, exist_ok=True)
            metal = spec.get("metal", False)
            coat = np.zeros_like(was)
            coat[covered] = camouflage((where[covered] - low) * metres, spec, gun)
            if metal:
                # Gold all over, markings and all: only the deep hollows stay dark. Panel lines show, softly.
                skin = coat * (0.55 + 0.45 * np.clip(detail, 0, 1.15))[..., None]
                keep = (hollow * 0.8)[..., None]
            else:
                skin = coat * detail[..., None]
                keep = np.clip(np.maximum(worn * 0.9, hollow), 0, 1)[..., None]
            result = np.where(covered[..., None], skin * (1 - keep) + was * keep, was)
            Image.fromarray((np.clip(result, 0, 1) * 255).astype(np.uint8)).save(os.path.join(out, os.path.basename(albedo)), quality=88)

            # How shiny: paint is not bare metal, and is rougher than oiled steel. Gold is all metal, and polished.
            if arm_was is not None:
                arm = arm_was.copy()
                under = (covered[..., None] * (1 - keep))[..., 0]
                if metal:
                    arm[..., 1] = arm[..., 1] * (1 - under) + (0.24 + 0.12 * np.clip(1 - detail, 0, 1)) * under
                    arm[..., 2] = arm[..., 2] * (1 - under) + under
                else:
                    arm[..., 1] = arm[..., 1] * (1 - 0.7 * under) + 0.66 * 0.7 * under
                    arm[..., 2] = arm[..., 2] * (1 - 0.9 * under)
                small = min(size, 1024)
                Image.fromarray((np.clip(arm, 0, 1) * 255).astype(np.uint8)).resize((small, small), Image.LANCZOS).save(os.path.join(out, os.path.basename(shine)), quality=88)
    print("%-24s %d finishes, %d pictures each" % (name, len(finishes), len(pictures)))


if __name__ == "__main__":
    # Usage: build_weapon_skins.py <root> [gun ...] [--only finish,finish]
    args = sys.argv[2:]
    only = list(FINISHES)
    if "--only" in args:
        k = args.index("--only")
        only = args[k + 1].split(",")
        del args[k:k + 2]
    for gun in args or GUNS:
        paint(gun, only)
