#!/usr/bin/env python3
"""Makes the red bandana a player wears once they have reached level 100: one for each character, tied round
whatever is on their head at the brow (bare head, hair, hat or helmet), with a knot and two tails at the back.

Usage: python3 -I Tools/build_bandana.py <project root>

Each is fitted to the character's own body as the game draws it (Assets/human/<id>.bin): the outline of the head at
three heights, seen from above, is what the band follows. It is written in the body's own space, so the game draws
it carried by the head joint. Writes Assets/models/bandana_<id>/, Assets/textures/bandana_*.jpg and Assets/human/bandana.json, which says where on
the body each one goes. Needs numpy and
Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import struct
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import human_bin  # noqa: E402
from PIL import Image, ImageFilter

ROOT = os.path.abspath(sys.argv[1])
HUMAN = os.path.join(ROOT, "Assets", "human")
MODELS = os.path.join(ROOT, "Assets", "models")
TEXTURES = os.path.join(ROOT, "Assets", "textures")

LOW, HIGH = 1.728, 1.768     # the band's lower and upper edge, in metres above the feet: just over the brows
AROUND = 72                  # points round the head
OUT = 0.005                  # how far the cloth stands off what is under it
TAIL = 0.17                  # how long the tails hang


def outline(points, height, centre):
    """How far out the head reaches in each direction at this height, seen from above, smoothed."""
    near = points[np.abs(points[:, 1] - height) < 0.012]
    reach = np.zeros(AROUND)
    angle = np.arctan2(near[:, 2], near[:, 0] - centre)
    dist = np.hypot(near[:, 0] - centre, near[:, 2])
    slot = np.round(angle / (2 * math.pi) * AROUND).astype(int) % AROUND
    np.maximum.at(reach, slot, dist)
    # Gaps take their neighbours'; then the whole is eased, leaning outward so the cloth never cuts in.
    for _ in range(AROUND):
        empty = reach < 0.02
        if not empty.any():
            break
        reach[empty] = np.maximum(np.roll(reach, 1), np.roll(reach, -1))[empty]
    eased = reach.copy()
    for _ in range(3):
        eased = np.maximum(eased, (np.roll(eased, 1) + eased * 2 + np.roll(eased, -1)) / 4)
    return eased


class Mesh:
    def __init__(self):
        self.p, self.n, self.uv, self.idx = [], [], [], []

    def grid(self, rows, wrap, flip=False):
        """A sheet of points, `rows` of equal length. Each point is (position, uv)."""
        start = len(self.p)
        count = len(rows[0])
        for row in rows:
            for pos, uv in row:
                self.p.append(pos)
                self.uv.append(uv)
                self.n.append(np.zeros(3))
        for r in range(len(rows) - 1):
            for c in range(count if wrap else count - 1):
                a = start + r * count + c
                b = start + r * count + (c + 1) % count
                d = a + count
                e = b + count
                tris = [(a, b, d), (b, e, d)] if not flip else [(a, d, b), (b, d, e)]
                self.idx += tris

    def finish(self):
        p = np.array(self.p, dtype=np.float64)
        n = np.zeros_like(p)
        for a, b, c in self.idx:
            face = np.cross(p[b] - p[a], p[c] - p[a])
            n[a] += face
            n[b] += face
            n[c] += face
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        return p.astype(np.float32), n.astype(np.float32), np.array(self.uv, dtype=np.float32), np.array(self.idx, dtype=np.uint32).reshape(-1)


def build(points):
    front, back = points[np.abs(points[:, 1] - (LOW + HIGH) / 2) < 0.02][:, 0].max(), points[np.abs(points[:, 1] - (LOW + HIGH) / 2) < 0.02][:, 0].min()
    centre = (front + back) / 2
    heights = [LOW, (LOW + HIGH) / 2, HIGH]
    reach = [outline(points, h, centre) for h in heights]
    # A hat's brim just under the band doesn't push the lower edge out: it stays near the middle's line.
    reach[0] = np.minimum(reach[0], reach[1] + 0.008)
    reach[2] = np.minimum(reach[2], reach[1] + 0.008)
    # The middle of the band stands a little proud, as folded cloth does.
    swell = [0.0, 0.0025, 0.0]
    angles = np.arange(AROUND) / AROUND * 2 * math.pi
    m = Mesh()

    def ring(k, inset):
        row = []
        for i, a in enumerate(angles):
            r = reach[k][i] + OUT + swell[k] - inset
            row.append((np.array([centre + math.cos(a) * r, heights[k], math.sin(a) * r]), (i / AROUND * 6.0, k / 2 * 0.5)))
        return row

    outer = [ring(0, 0), ring(1, 0), ring(2, 0)]
    # Wound the way that faces out, with the edges turned in under it so no gap shows from above or below.
    m.grid([ring(0, 0.006)] + outer + [ring(2, 0.006)], wrap=True, flip=True)

    # The knot, at the back of the head, and two tails from it.
    behind = AROUND // 2
    knot = np.array([centre - (reach[1][behind] + OUT + 0.008), heights[1], 0.0])
    rows = []
    for j in range(7):
        lat = -math.pi / 2 + math.pi * j / 6
        row = []
        for i in range(12):
            lon = 2 * math.pi * i / 12
            row.append((knot + np.array([math.cos(lat) * math.cos(lon) * 0.016, math.sin(lat) * 0.019, math.cos(lat) * math.sin(lon) * 0.021]), (i / 12, 0.5 + j / 12)))
        rows.append(row)
    m.grid(rows, wrap=True, flip=True)
    for side, length in ((-1, TAIL), (1, TAIL * 0.82)):
        steps = 9
        for face in (1, -1):
            rows = []
            for j in range(steps + 1):
                t = j / steps
                # Out from the knot, then hanging: back a little and down, each to its own side, with a slight wave.
                mid = knot + np.array([-0.012 - 0.05 * t - 0.012 * math.sin(t * 5), -length * t ** 1.25, side * (0.008 + 0.035 * t)])
                half = 0.019 * (1 - 0.55 * t) * (0.45 + 0.55 * min(1.0, t * 5))
                across = np.array([0.35 * side, 0.0, 1.0])
                across /= np.linalg.norm(across)
                lift = np.array([-1.0, 0.0, 0.3 * side]) * 0.0012 * face
                rows.append([(mid - across * half + lift, (0.0, t * 3)), (mid + lift * 1.6, (0.25, t * 3)), (mid + across * half + lift, (0.5, t * 3))])
            m.grid(rows, wrap=False, flip=(face == 1) == (side == 1))
    return m.finish()


def write(name, p, n, uv, idx):
    folder = os.path.join(MODELS, name)
    os.makedirs(folder, exist_ok=True)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    offsets = [sum(sizes[:k]) for k in range(4)]
    g = {
        "asset": {"version": "2.0", "generator": "Strike build_bandana.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": "cloth", "doubleSided": True,
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}, "metallicFactor": 0.0, "roughnessFactor": 1.0},
                       "normalTexture": {"index": 2}}],
        "textures": [{"source": 0}, {"source": 1}, {"source": 2}],
        "images": [{"uri": "../../textures/bandana_diff.jpg"}, {"uri": "../../textures/bandana_arm.jpg"}, {"uri": "../../textures/bandana_nor.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": offsets[k], "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))


def cloth():
    """Red cotton: a fine weave, a little uneven in the dye."""
    rng = np.random.default_rng(100)
    size = 256
    y, x = np.mgrid[0:size, 0:size]
    weave = 0.5 + 0.25 * np.sin(x * math.pi / 2) * np.sin(y * math.pi / 2)
    blotch = np.asarray(Image.fromarray((rng.random((size, size)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(9)), dtype=np.float32) / 255.0
    shade = 0.86 + 0.14 * weave + 0.5 * (blotch - 0.5)
    colour = np.stack([0.50 * shade, 0.022 * shade, 0.026 * shade], axis=-1)
    Image.fromarray((np.clip(colour, 0, 1) * 255).astype(np.uint8)).save(os.path.join(TEXTURES, "bandana_diff.jpg"), quality=92)
    arm = np.zeros((size, size, 3), dtype=np.uint8)
    arm[..., 0] = 255
    arm[..., 1] = 225
    Image.fromarray(arm).save(os.path.join(TEXTURES, "bandana_arm.jpg"), quality=92)
    nor = np.zeros((size, size, 3), dtype=np.uint8)
    nor[...] = (128, 128, 255)
    Image.fromarray(nor).save(os.path.join(TEXTURES, "bandana_nor.jpg"), quality=95)


def main():
    cloth()
    d = json.load(open(os.path.join(HUMAN, "soldier.json")))
    head = [j["name"] for j in d["joints"]].index("Head")
    places = {}
    for o in d["outfits"]:
        if "@" in o["id"]:
            continue
        n = o["vertices"]
        verts, skin, _ = human_bin.read(os.path.join(HUMAN, o["id"] + ".bin"), n, o["indices"])
        lead = skin[np.arange(n), np.argmax(skin[:, 4:], axis=1)].astype(int)
        p, nn, uv, idx = build(verts[lead == head, :3].astype(np.float64))
        write("bandana_" + o["id"], p, nn, uv, idx)
        # The game stands every model on the middle of its base. Where that is on the body, to put it back.
        low, high = p.min(0), p.max(0)
        places[o["id"]] = [float((low[0] + high[0]) / 2), float(low[1]), float((low[2] + high[2]) / 2)]
        print("%-8s %d points, %d triangles" % (o["id"], len(p), len(idx) // 3))
    json.dump(places, open(os.path.join(HUMAN, "bandana.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
