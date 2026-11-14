"""Shared helpers for the vegetation tools (`build_austin_trees.py`, `build_veg_scans.py`): a small glTF writer and
reader for the vegetation meshes, image helpers (blur, dilation, mip-safe alpha), reading textures straight out of
the ambientCG zips, and recovering the cut-out of a leaf texture whose alpha was not shipped.

The vegetation glTFs carry two extra vertex attributes the game reads (`Engine/VegetationAssets.swift`):
  _AO    float   how much sky the point sees, 0..1 (inside a crown is darker)
  _WIND  vec3    x: how far the point sways with its branch (0 at the trunk's foot, 1 at the outer twigs),
                 y: how much it flutters on its own (0 where a leaf card is held, 1 at its free edge),
                 z: a phase, 0..1, so neighbouring branches don't move together
Materials say what they are in `extras.kind`: "bark", "leaf" (an alpha-cut card, lit through) or "solid".
Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import io
import json
import math
import os
import struct
import zipfile

import numpy as np
from PIL import Image

RAW = None  # set by the tools: <Slipstream checkout>/Tools/raw


def raw_dir(root):
    """Where the downloaded source packs are: this checkout's Tools/raw, or the main checkout's beside the worktrees."""
    here = os.path.join(root, "Tools", "raw")
    if os.path.isdir(os.path.join(here, "ambientcg")):
        return here
    env = os.environ.get("SLIPSTREAM_RAW")
    if env and os.path.isdir(env):
        return env
    # A worktree under "Slipstream-decor/<name>": the main checkout is "Slipstream" beside that folder.
    guess = os.path.join(os.path.dirname(os.path.dirname(root)), "Slipstream", "Tools", "raw")
    if os.path.isdir(guess):
        return guess
    raise SystemExit("Tools/raw not found: run Tools/fetch_swap_assets.py, or set SLIPSTREAM_RAW")


# ------------------------------------------------------------------------------------------------ images

def acg_image(raw, asset, suffix, mode="RGB"):
    """One map of an ambientCG pack, read from its zip: suffix is Color, NormalGL, Opacity, Roughness, ..."""
    z = os.path.join(raw, "ambientcg", f"{asset}_2K-JPG.zip")
    with zipfile.ZipFile(z) as f:
        name = f"{asset}_2K-JPG_{suffix}.jpg"
        if name not in f.namelist():
            return None
        return Image.open(io.BytesIO(f.read(name))).convert(mode)


def to_f(img):
    return np.asarray(img, dtype=np.float32) / 255.0


def to_img(a, mode=None):
    a = np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)
    return Image.fromarray(a, mode) if mode else Image.fromarray(a)


def box_blur(x, r):
    """Box blur of a 2D or 3D (H, W, C) float array, radius r pixels, edges clamped."""
    if r <= 0:
        return x
    k = 2 * r + 1
    pad = [(r + 1, r), (0, 0)] + [(0, 0)] * (x.ndim - 2)
    c = np.cumsum(np.pad(x, pad, mode="edge"), 0)
    x = (c[k:] - c[:-k]) / k
    pad = [(0, 0), (r + 1, r)] + [(0, 0)] * (x.ndim - 2)
    c = np.cumsum(np.pad(x, pad, mode="edge"), 1)
    return (c[:, k:] - c[:, :-k]) / k


def blur(x, r):
    """Close to a Gaussian: three box blurs."""
    r = max(1, int(round(r / 1.7)))
    for _ in range(3):
        x = box_blur(x, r)
    return x


def dilate_rgb(rgb, alpha, passes=6):
    """Fills the colour under transparent pixels from the nearest opaque ones, so mip levels don't bleed dark edges
    into the cut-out."""
    rgb = rgb.copy()
    w = (alpha > 0.5).astype(np.float32)
    filled = w.copy()
    acc = rgb * w[..., None]
    for p in range(passes):
        r = 2 ** p
        num = box_blur(acc, r)
        den = box_blur(filled, r)
        fresh = (filled < 0.5) & (den > 1e-4)
        rgb[fresh] = num[fresh] / den[fresh][..., None]
        filled = np.where(fresh, 1.0, filled)
        acc = rgb * filled[..., None]
    # Whatever is still empty: the average colour.
    if (filled < 0.5).any():
        mean = (rgb * w[..., None]).sum((0, 1)) / max(w.sum(), 1)
        rgb[filled < 0.5] = mean
    return rgb


def save_rgba(path, rgb, alpha):
    rgb = dilate_rgb(rgb, alpha)
    a = np.concatenate([rgb, alpha[..., None]], -1)
    to_img(a, "RGBA").save(path, optimize=True)


def morph(mask, r, op):
    """Binary dilation ('max') or erosion ('min') with a square of radius r, on a 0/1 float array."""
    b = box_blur(mask.astype(np.float32), r)
    return (b > 0.999).astype(np.float32) if op == "min" else (b > 1e-3).astype(np.float32)


def recover_alpha(rgb, open_r=4, threshold=2.0, black_bg=False):
    """The cut-out of a leaf texture shipped without its alpha. Outside the leaves, the texture was padded by smearing
    each edge pixel outward, so there the picture is smooth along some direction; a leaf's own surface (veins,
    speckle) is not smooth along any. Black backgrounds are simply dark. Thin seams left over are opened away."""
    L = rgb.mean(-1) * 255.0
    dirs = [(1, 0), (0, 1), (1, 1), (1, -1), (2, 1), (1, 2), (2, -1), (1, -2)]
    best = None
    for dx, dy in dirs:
        a = np.roll(L, (dy * 2, dx * 2), (0, 1))
        b = np.roll(L, (-dy * 2, -dx * 2), (0, 1))
        d = box_blur(np.abs(a - L) + np.abs(b - L), 3)
        best = d if best is None else np.minimum(best, d)
    m = (best > threshold).astype(np.float32)
    if black_bg:
        m *= (blur(L, 2) > 14).astype(np.float32)
    m = morph(morph(m, 2, "max"), 2, "min")          # close pinholes
    m = morph(morph(m, open_r, "min"), open_r, "max")  # open away seams and specks
    return m


def soft_edge(mask, r=1.5):
    """A hard mask with a pixel or two of soft edge, for a clean alpha test at every mip level."""
    return np.clip((blur(mask, r) - 0.5) * 2.2 + 0.5, 0, 1)


# ------------------------------------------------------------------------------------------------ glTF

class MeshBuilder:
    """Triangles grouped by material, with the extra vegetation attributes."""

    def __init__(self):
        self.parts = {}  # material name -> dict of lists

    def part(self, mat):
        if mat not in self.parts:
            self.parts[mat] = {"P": [], "N": [], "T": [], "AO": [], "W": [], "I": []}
        return self.parts[mat]

    def add(self, mat, P, N, T, AO, W, I):
        """Appends arrays: P (n,3), N (n,3), T (n,2), AO (n,), W (n,3), I (m,) indices local to these vertices."""
        p = self.part(mat)
        base = sum(len(x) for x in p["P"])
        p["P"].append(np.asarray(P, np.float32).reshape(-1, 3))
        p["N"].append(np.asarray(N, np.float32).reshape(-1, 3))
        p["T"].append(np.asarray(T, np.float32).reshape(-1, 2))
        p["AO"].append(np.asarray(AO, np.float32).reshape(-1))
        p["W"].append(np.asarray(W, np.float32).reshape(-1, 3))
        p["I"].append(np.asarray(I, np.uint32).reshape(-1) + base)

    def arrays(self, mat):
        p = self.parts[mat]
        return {k: (np.concatenate(v) if v else np.zeros((0,), np.float32)) for k, v in p.items()}

    def triangles(self):
        return sum(sum(len(i) for i in p["I"]) for p in self.parts.values()) // 3


def write_gltf(path, mesh, materials):
    """Writes `mesh` (MeshBuilder) to path (.gltf with a .bin beside it). `materials`: name -> dict with
    kind, color (uri), normal (uri), roughness, translucency, alphaCutoff, and any extras."""
    base = os.path.splitext(path)[0]
    bin_name = os.path.basename(base) + ".bin"
    blob = bytearray()
    views, accessors, prims, mats = [], [], [], []

    def push(arr, target, comp, typ, minmax=False):
        nonlocal blob
        while len(blob) % 4:
            blob += b"\0"
        data = arr.tobytes()
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), **({"target": target} if target else {})})
        blob += data
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": int(arr.shape[0]), "type": typ}
        if minmax:
            acc["min"] = [float(x) for x in arr.min(0)]
            acc["max"] = [float(x) for x in arr.max(0)]
        accessors.append(acc)
        return len(accessors) - 1

    images, textures = [], []

    def tex(uri):
        if uri not in images:
            images.append(uri)
            textures.append({"source": len(images) - 1})
        return images.index(uri)

    for name in mesh.parts:
        a = mesh.arrays(name)
        if len(a["I"]) == 0:
            continue
        m = materials[name]
        mat = {"name": name, "doubleSided": m.get("kind") == "leaf", "pbrMetallicRoughness": {"metallicFactor": 0.0,
               "roughnessFactor": float(m.get("roughness", 0.8))}, "extras": {k: v for k, v in m.items() if k not in ("color", "normal")}}
        if m.get("color"):
            mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": tex(m["color"])}
        if m.get("normal"):
            mat["normalTexture"] = {"index": tex(m["normal"])}
        if m.get("kind") == "leaf":
            mat["alphaMode"] = "MASK"
            mat["alphaCutoff"] = float(m.get("alphaCutoff", 0.5))
        mats.append(mat)
        attrs = {
            "POSITION": push(a["P"], 34962, 5126, "VEC3", True),
            "NORMAL": push(a["N"], 34962, 5126, "VEC3"),
            "TEXCOORD_0": push(a["T"], 34962, 5126, "VEC2"),
            "_AO": push(a["AO"].reshape(-1, 1), 34962, 5126, "SCALAR"),
            "_WIND": push(a["W"], 34962, 5126, "VEC3"),
        }
        prims.append({"attributes": attrs, "indices": push(a["I"].reshape(-1, 1), 34963, 5125, "SCALAR"), "material": len(mats) - 1})
    for acc in accessors:
        if acc["type"] == "SCALAR" and "min" in acc:
            del acc["min"], acc["max"]
    doc = {
        "asset": {"version": "2.0", "generator": "Slipstream vegetation tools"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": os.path.basename(base)}],
        "meshes": [{"primitives": prims}],
        "materials": mats,
        "textures": textures, "images": [{"uri": u} for u in images],
        "buffers": [{"byteLength": len(blob), "uri": bin_name}],
        "bufferViews": views, "accessors": accessors,
    }
    with open(base + ".bin", "wb") as f:
        f.write(blob)
    with open(base + ".gltf", "w") as f:
        json.dump(doc, f, indent=1)


def read_gltf(path):
    """Reads a glTF (with external buffers, as Poly Haven, Blender and Sketchfab write them) into a list of
    (material dict, attributes dict, indices), world transforms applied, materials as written."""
    d = os.path.dirname(path)
    j = json.load(open(path))
    bufs = []
    for b in j.get("buffers", []):
        uri = b.get("uri", "")
        if uri.startswith("data:"):
            import base64
            bufs.append(base64.b64decode(uri.split(",", 1)[1]))
        else:
            bufs.append(open(os.path.join(d, uri), "rb").read())
    comp = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2), 5121: ("B", 1), 5122: ("h", 2), 5120: ("b", 1)}
    ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        fmt, size = comp[a["componentType"]]
        n = ncomp[a["type"]]
        stride = v.get("byteStride", size * n)
        off = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        raw = bufs[v.get("buffer", 0)]
        dt = np.dtype(fmt).newbyteorder("<")
        if stride == size * n:
            arr = np.frombuffer(raw, dtype=dt, count=a["count"] * n, offset=off).reshape(a["count"], n)
        else:
            arr = np.stack([np.frombuffer(raw, dtype=dt, count=n, offset=off + k * stride) for k in range(a["count"])])
        arr = arr.astype(np.float32) if fmt == "f" else arr.astype(np.int64)
        if a.get("normalized") and fmt != "f":
            arr = arr.astype(np.float32) / float(np.iinfo(dt).max)
        return arr

    def local(n):
        if "matrix" in n:
            return np.array(n["matrix"], np.float64).reshape(4, 4).T
        m = np.eye(4)
        if "scale" in n:
            m = np.diag(list(n["scale"]) + [1.0]) @ m
        if "rotation" in n:
            x, y, z, w = n["rotation"]
            r = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                          [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                          [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
            rm = np.eye(4)
            rm[:3, :3] = r
            m = rm @ m
        if "translation" in n:
            t = np.eye(4)
            t[:3, 3] = n["translation"]
            m = t @ m
        return m

    out = []

    def visit(i, parent, name_hint):
        n = j["nodes"][i]
        w = parent @ local(n)
        nm = n.get("name", name_hint)
        if "mesh" in n:
            for p in j["meshes"][n["mesh"]]["primitives"]:
                at = {k: acc(v) for k, v in p["attributes"].items()}
                P = at["POSITION"]
                at["POSITION"] = (np.c_[P, np.ones(len(P))] @ w.T)[:, :3].astype(np.float32)
                if "NORMAL" in at:
                    nn = at["NORMAL"] @ np.linalg.inv(w[:3, :3]).T
                    at["NORMAL"] = (nn / np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-9)).astype(np.float32)
                idx = acc(p["indices"]).reshape(-1) if "indices" in p else np.arange(len(P))
                mat = j["materials"][p["material"]] if "material" in p else {}
                out.append((mat, at, idx.astype(np.int64), nm))
        for c in n.get("children", []):
            visit(c, w, nm)

    scene = j.get("scenes", [{}])[j.get("scene", 0)]
    for r in scene.get("nodes", range(len(j["nodes"]))):
        visit(r, np.eye(4), "")
    return j, out


def image_uri(j, mat, key):
    """The image file a material's texture slot points at."""
    if key == "normal":
        t = mat.get("normalTexture")
    else:
        t = mat.get("pbrMetallicRoughness", {}).get(key)
    if not t:
        return None
    src = j["textures"][t["index"]]["source"]
    return j["images"][src]["uri"]


# ------------------------------------------------------------------------------------------------ geometry

def normalize(v):
    v = np.asarray(v, np.float64)
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, 1e-12)


def frame_from(direction, hint=None):
    """Two unit vectors perpendicular to `direction` (and each other)."""
    d = normalize(direction)
    h = np.array([0.0, 1.0, 0.0]) if hint is None else normalize(hint)
    if abs(np.dot(d, h)) > 0.95:
        h = np.array([1.0, 0.0, 0.0])
    a = normalize(np.cross(d, h))
    b = np.cross(a, d)
    return a, b


def islands(I, n):
    """Connected pieces of a triangle list: a label per vertex (union-find over shared vertices)."""
    parent = np.arange(n)

    def find(x):
        r = x
        while parent[r] != r:
            r = parent[r]
        while parent[x] != r:
            parent[x], x = r, parent[x]
        return r
    T = I.reshape(-1, 3)
    for a, b, c in T:
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[find(rc)] = ra
    return np.array([find(i) for i in range(n)])
