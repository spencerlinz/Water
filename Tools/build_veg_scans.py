#!/usr/bin/env python3
"""Turns the scanned plants and rock into the game's vegetation: Poly Haven's shrubs, weeds and dandelions, decimated
to two levels of detail; its layered rock face cut and closed into limestone ledges and boulders; and, if they have
been fetched (Tools/fetch_sketchfab.py), Sketchfab's bald cypresses and Mexican fan palm. Blender does the
decimating and cutting (`Tools/blender/veg_decimate.py`); this finishes them: the leaves' cut-out (Poly Haven ships
these as JPEGs, without their alpha, which is recovered here: `veglib.recover_alpha`), limestone's pale colour, wind
weights and sky light per vertex.

Writes Assets/vegetation/scans/*.gltf, Assets/vegetation/scans.json, and for the rocks also Assets/models/ls_*
(standard models, so they load as props too). Run after build_austin_trees.py.

Usage: python3 -I Tools/build_veg_scans.py <project root> [--blender /Applications/Blender.app/Contents/MacOS/Blender]
Needs numpy and Pillow, and Blender. Original work, CC0.
"""
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
sys.path.insert(0, os.path.join(ROOT, "Tools"))
import veglib as vl  # noqa: E402

BLENDER = sys.argv[sys.argv.index("--blender") + 1] if "--blender" in sys.argv else "/Applications/Blender.app/Contents/MacOS/Blender"
RAW = vl.raw_dir(ROOT)
PH = os.path.join(RAW, "polyhaven")
SF = os.path.join(RAW, "sketchfab")
OUT = os.path.join(ROOT, "Assets", "vegetation")
TEX = os.path.join(OUT, "textures")
SCANS = os.path.join(OUT, "scans")
MODELS = os.path.join(ROOT, "Assets", "models")
os.makedirs(SCANS, exist_ok=True)
os.makedirs(TEX, exist_ok=True)
WORK = tempfile.mkdtemp(prefix="vegscan")

# The Sketchfab trees, if fetched: species, uid, height to scale to (TreeSpecies.size in Game/Flora.swift).
SKETCHFAB_TREES = [
    ("cypress", "feb56a05db3546d390d0957e03cf48a3", 23.0),
    ("cypress", "dca97787b1b24fd8a0fb6bb536e383e3", 23.0),
    ("palm", "94e5b980cb164cc6a8d56a3d5a004580", 15.0),
]


def ph(name):
    return os.path.join(PH, name, f"{name}.gltf")


# ------------------------------------------------------------------------------------------------ textures

def cutout_texture(asset, size, black_bg=False, stems=None):
    """A Poly Haven plant's colour with its leaves' alpha recovered (and its stems, which are solid wood, kept)."""
    src = os.path.join(PH, asset, "textures", f"{asset}_diff_2k.jpg")
    rgb = vl.to_f(Image.open(src).convert("RGB"))
    a = vl.recover_alpha(rgb, open_r=3 if black_bg else 4, black_bg=black_bg)
    if stems is not None:
        a = np.maximum(a, stems)
    a = vl.soft_edge(a, 1.5)
    rgb = vl.to_f(vl.to_img(rgb).resize((size, size), Image.LANCZOS))
    a = vl.to_f(vl.to_img(a).resize((size, size), Image.LANCZOS))
    name = f"{asset}_diff.png"
    vl.save_rgba(os.path.join(TEX, name), rgb, a)
    nsrc = os.path.join(PH, asset, "textures", f"{asset}_nor_gl_2k.jpg")
    Image.open(nsrc).convert("RGB").resize((size // 2, size // 2), Image.LANCZOS).save(os.path.join(TEX, f"{asset}_nor.jpg"), quality=92)
    return f"../textures/{name}", f"../textures/{asset}_nor.jpg"


def stems_mask(npz_paths, size=2048):
    """Where in the texture the round wood (stems) is: islands whose normals point every way are tubes, not leaves.
    Painted opaque, so recovering the leaves' alpha doesn't cut the stems away."""
    from PIL import ImageDraw
    img = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(img)
    for p in npz_paths:
        z = np.load(p)
        P, N, T = z["P0"], z["N0"], z["UV0"]
        tris = len(P) // 3
        # Island by welding positions.
        key = np.round(P * 2000).astype(np.int64)
        _, inv = np.unique(key, axis=0, return_inverse=True)
        lab = vl.islands(inv.reshape(-1).astype(np.int64), inv.max() + 1)[inv.reshape(-1)]
        for L in np.unique(lab):
            idx = np.nonzero(lab == L)[0]
            mean_n = np.linalg.norm(N[idx].mean(0))
            if mean_n < 0.45 and len(idx) >= 12:
                for t in np.unique(idx // 3):
                    uv = T[t * 3:t * 3 + 3] * size
                    d.polygon([tuple(q) for q in uv], fill=255)
    return vl.to_f(img)


def limestone_texture():
    """The rock face's scan made pale: Austin's limestone is cream to light grey, so the scan's reds, blues and
    greens are mostly taken out, its light and dark and its layering kept."""
    src = os.path.join(PH, "rock_face_01", "textures", "rock_face_01_diff_2k.jpg")
    c = vl.to_f(Image.open(src).convert("RGB").resize((1024, 1024), Image.LANCZOS))
    lum = c @ np.array([0.3, 0.59, 0.11])
    mean = float(lum.mean())
    detail = ((lum - mean) * 1.15 + mean) / mean
    cream = np.array([0.6, 0.57, 0.5])
    out = np.clip(cream * detail[..., None] * 0.82 + c * 0.18 * cream / np.maximum(c.reshape(-1, 3).mean(0), 1e-3), 0, 1)
    vl.to_img(out).save(os.path.join(TEX, "limestone_diff.jpg"), quality=90)
    n = os.path.join(PH, "rock_face_01", "textures", "rock_face_01_nor_gl_2k.jpg")
    Image.open(n).convert("RGB").resize((1024, 1024), Image.LANCZOS).save(os.path.join(TEX, "limestone_nor.jpg"), quality=92)
    return "../textures/limestone_diff.jpg", "../textures/limestone_nor.jpg"


def limestone_tile():
    """A tiling limestone picture for the rocks' sides, laid on by position (triplanar) rather than by the scan's UVs, which
    stretch and smear where a rock was closed off past the scanned face: the cleanest square of the scan (the most of
    it real surface, not the padding round its islands), made to repeat by blending it with itself shifted half a tile."""
    src = os.path.join(PH, "rock_face_01", "textures", "rock_face_01_diff_2k.jpg")
    c = vl.to_f(Image.open(src).convert("RGB"))
    real = vl.recover_alpha(c, open_r=4)
    win = 512
    best, at = -1e9, (0, 0)
    cs = np.cumsum(np.cumsum(np.pad(real, ((1, 0), (1, 0))), 0), 1)
    L = c.mean(-1)
    gx, gy = np.abs(np.diff(L, axis=1)), np.abs(np.diff(L, axis=0))
    for y in range(0, c.shape[0] - win, 32):
        for x in range(0, c.shape[1] - win, 32):
            v = (cs[y + win, x + win] - cs[y, x + win] - cs[y + win, x] + cs[y, x]) / (win * win)
            if v < 0.97:
                continue
            # A seam between the scan's islands is a straight line of sharp change right across: count against it.
            col = gx[y:y + win, x:x + win - 1].mean(0)
            row = gy[y:y + win - 1, x:x + win].mean(1)
            line = max(col.max() / max(col.mean(), 1e-4), row.max() / max(row.mean(), 1e-4))
            score = v - 0.05 * line
            if score > best:
                best, at = score, (y, x)
    y, x = at
    tile = c[y:y + win, x:x + win]
    # What padding is left in it (smeared streaks), filled in from the real surface round it.
    keep = vl.recover_alpha(tile, open_r=6, threshold=3.0)
    tile = vl.dilate_rgb(tile, keep, passes=8)
    lum = tile @ np.array([0.3, 0.59, 0.11])
    mean = float(lum.mean())
    detail = ((lum - mean) * 1.2 + mean) / mean
    cream = np.array([0.5, 0.48, 0.43])
    tile = np.clip(cream * detail[..., None] * 0.85 + tile * 0.15 * cream / np.maximum(tile.reshape(-1, 3).mean(0), 1e-3), 0, 1)
    shifted = np.roll(tile, (win // 2, win // 2), (0, 1))
    yy, xx = np.mgrid[0:win, 0:win] / win
    # Weight of the shifted copy: 1 at the tile's edges (where the original would show its seam), 0 in the middle.
    # A soft, ragged boundary (no straight seam), and the blend's lost contrast put back.
    rng = np.random.default_rng(3)
    noise = vl.blur(rng.random((win, win)), 24)
    noise = (noise - noise.mean()) / max(noise.std(), 1e-6)
    d = np.maximum(np.abs(xx - 0.5), np.abs(yy - 0.5))
    # Fully the shifted copy from 0.38 out (so the edges match up), the ragged boundary inside that.
    w = np.clip((d + noise * 0.04 * np.clip((0.38 - d) / 0.1, 0, 1) - 0.18) / 0.2, 0, 1)
    w = (w * w * (3 - 2 * w))[..., None]
    out = tile * (1 - w) + shifted * w
    k = 1 / np.sqrt((1 - w) ** 2 + w ** 2)
    m = out.reshape(-1, 3).mean(0)
    out = np.clip(m + (out - m) * k, 0, 1)
    vl.to_img(out).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "limestone_tile_diff.jpg"), quality=90)
    print(f"  limestone tile from ({x}, {y}), score {best:.2f}")
    return "../textures/limestone_tile_diff.jpg"


# ------------------------------------------------------------------------------------------------ meshes

def run_blender(outputs):
    job = os.path.join(WORK, "job.json")
    json.dump({"outputs": outputs}, open(job, "w"))
    r = subprocess.run([BLENDER, "-b", "--factory-startup", "-P", os.path.join(ROOT, "Tools", "blender", "veg_decimate.py"), "--", job],
                       capture_output=True, text=True)
    for line in r.stdout.splitlines():
        if "triangles" in line or "nothing matched" in line or "Error" in line:
            print("  " + line.strip())
    if r.returncode != 0:
        print(r.stderr[-3000:])
        raise SystemExit("Blender failed")


def rotation_between(a, b):
    a, b = vl.normalize(a), vl.normalize(b)
    v = np.cross(a, b)
    c = float(np.dot(a, b))
    if c < -0.999:
        return np.diag([1.0, -1.0, -1.0])
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx / (1 + c)


def bottom_unevenness(P, cell=0.3):
    """How far a rock's underside rises above its lowest point, over its footprint: the median, over 0.3 m columns, of
    the lowest point in each above the lowest of all. A rock resting on its broad flat side scores near 0; one balanced
    on an edge with its underside slanting up, high."""
    ij = np.floor(P[:, [0, 2]] / cell).astype(np.int64)
    key = ij[:, 0] * 100003 + ij[:, 1]
    order = np.argsort(key)
    k, y = key[order], P[order, 1]
    starts = np.r_[0, np.nonzero(np.diff(k))[0] + 1]
    mins = np.minimum.reduceat(y, starts)
    # Mostly the worst of it: an overhanging lobe shows air under it however flat the rest is.
    d = mins - y.min()
    return (0.4 * float(np.median(d)) + 0.6 * float(np.percentile(d, 92))) / max(float(np.ptp(P[:, 1])), 1e-6)


def settle(P, pitch_roll_deg):
    """The turn (about x, then z) within the given range that lets the rock lie most flatly on its underside."""
    best, bestR = 1e9, np.eye(3)
    for ax in pitch_roll_deg:
        for az in pitch_roll_deg:
            a, b = np.radians(ax), np.radians(az)
            Rx = np.array([[1, 0, 0], [0, np.cos(a), -np.sin(a)], [0, np.sin(a), np.cos(a)]])
            Rz = np.array([[np.cos(b), -np.sin(b), 0], [np.sin(b), np.cos(b), 0], [0, 0, 1]])
            R = Rz @ Rx
            score = bottom_unevenness(P @ R.T) + 0.002 * (abs(ax) + abs(az))
            if score < best:
                best, bestR = score, R
    return bestR


def lens(z, front):
    """Closes a piece of the rock face into a boulder: a mirror copy of it, reflected through the plane at the back of
    its relief, makes its back, so both sides are scanned rock."""
    out = {}
    f = vl.normalize(front)
    for k in (0, 1):
        P, N, T, I, M = z[f"P{k}"], z[f"N{k}"], z[f"UV{k}"], z[f"I{k}"], z[f"M{k}"]
        # Only the biggest piece: a cut leaves slivers.
        key = np.round(P * 500).astype(np.int64)
        _, inv = np.unique(key, axis=0, return_inverse=True)
        inv = inv.reshape(-1)
        lab = vl.islands(inv.astype(np.int64), inv.max() + 1)[inv]
        tri_lab = lab[0::3]
        big = np.bincount(tri_lab).argmax()
        keep = np.repeat(tri_lab == big, 3)
        P, N, T, M = P[keep], N[keep], T[keep], M[keep]
        d = P @ f
        back = np.percentile(d, 3)
        Pm = P - 2 * np.outer(d - back, f)
        Nm = N - 2 * np.outer(N @ f, f)
        # Mirrored triangles wind the other way.
        Pm = Pm.reshape(-1, 3, 3)[:, ::-1].reshape(-1, 3)
        Nm = Nm.reshape(-1, 3, 3)[:, ::-1].reshape(-1, 3)
        Tm = T.reshape(-1, 3, 2)[:, ::-1].reshape(-1, 2)
        out[f"P{k}"] = np.concatenate([P, Pm]).astype(np.float32)
        out[f"N{k}"] = np.concatenate([N, Nm]).astype(np.float32)
        out[f"UV{k}"] = np.concatenate([T, Tm]).astype(np.float32)
        out[f"I{k}"] = np.arange(len(out[f"P{k}"]), dtype=np.uint32)
        out[f"M{k}"] = np.concatenate([M, M])
    return out


def finish(npz, name, mats, kind, scale_to=None, turn=None, size=None, ao_mode="plant", sway=1.0, wood_mats=(), close=None,
           flatten=None, settle_range=None, flat_base=False):
    """Normalises a decimated piece (foot at 0, centred), adds wind and sky light, writes both levels."""
    z = np.load(npz)
    if close is not None:
        z = lens(z, close)
    info = {}
    R = np.eye(3) if turn is None else turn
    if settle_range is not None:
        # Turned (a little, for a ledge; freely, for a boulder) to lie on its flattest side.
        R = settle(z["P0"] @ R.T, settle_range) @ R
    allP = np.concatenate([z["P0"]]) @ R.T
    lo, hi = allP.min(0), allP.max(0)
    shift = np.array([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])
    S = np.ones(3)
    if size is not None:
        S = np.asarray(size) / np.maximum(hi - lo, 1e-6)
    elif scale_to is not None:
        S = np.full(3, scale_to / max(hi[1] - lo[1], 1e-6))
    if flatten is not None:
        # No taller than `flatten` times its width: a ledge lies in its bed, it doesn't stand like a slab.
        ext = hi - lo
        S = S * np.array([1.0, min(1.0, flatten * max(ext[0], ext[2]) / max(ext[1], 1e-6)), 1.0])
    for k in (0, 1):
        P = (z[f"P{k}"] @ R.T + shift) * S
        N = vl.normalize((z[f"N{k}"] @ R.T) / S).astype(np.float32)
        if flat_base:
            # The underside pressed nearly flat: it is always in the ground, and a flat base lets the rock sit down
            # into it without its underside rising out of the far side.
            h = float(P[:, 1].max())
            low = (P[:, 1] < 0.45 * h) & (N[:, 1] < -0.2)
            P[low, 1] *= 0.25
            N[low] = vl.normalize(N[low] * np.array([0.5, 1.0, 0.5])).astype(np.float32)
        T, I, M = z[f"UV{k}"], z[f"I{k}"], z[f"M{k}"]
        H = max(float(P[:, 1].max()), 1e-3)
        h = np.clip(P[:, 1] / H, 0, 1)
        phase = (np.sin(P[:, 0] * 1.7 + P[:, 2] * 2.3) * 0.5 + 0.5) % 1.0
        if ao_mode == "plant":
            ao = 0.4 + 0.6 * h ** 0.8
            W = np.stack([np.clip(h, 0, 1) ** 1.5 * sway, h * sway, phase], 1)
        else:
            ao = 0.75 + 0.25 * np.clip(N[:, 1], 0, 1)
            W = np.zeros((len(P), 3))
        mb = vl.MeshBuilder()
        for mi, (mname, m) in enumerate(mats.items()):
            sel = np.nonzero(M == mi)[0] if len(mats) > 1 else np.arange(len(P))
            if not len(sel):
                continue
            tri = sel[(sel % 3) == 0]
            idx = np.stack([tri, tri + 1, tri + 2], 1).reshape(-1)
            mb.add(mname, P[idx], N[idx], T[idx], ao[idx], W[idx] if mname not in wood_mats else W[idx] * [1, 0, 1], np.arange(len(idx)))
        vl.write_gltf(os.path.join(SCANS, f"{name}_lod{k}.gltf"), mb, mats)
        if k == 0:
            info = {"name": name, "lod0": f"scans/{name}_lod0.gltf", "lod1": f"scans/{name}_lod1.gltf",
                    "height": float(P[:, 1].max()), "radius": float(np.abs(P[:, [0, 2]]).max()), "kind": kind}
    return info


def model_copy(name):
    """A rock also as a standard model (Assets/models/<name>), so a map can place it as a prop."""
    d = os.path.join(MODELS, name)
    os.makedirs(os.path.join(d, "textures"), exist_ok=True)
    j = json.load(open(os.path.join(SCANS, f"{name}_lod0.gltf")))
    for im in j["images"]:
        base = os.path.basename(im["uri"])
        shutil.copy(os.path.join(TEX, base), os.path.join(d, "textures", base))
        im["uri"] = f"textures/{base}"
    j["buffers"][0]["uri"] = f"{name}.bin"
    shutil.copy(os.path.join(SCANS, f"{name}_lod0.bin"), os.path.join(d, f"{name}.bin"))
    json.dump(j, open(os.path.join(d, f"{name}.gltf"), "w"), indent=1)


def sketchfab_trees(manifest):
    """Any of the Sketchfab trees that have been fetched: unzipped (each into its own new folder), decimated for the far
    level, scaled to the species' height, and listed for their species in place of the generated ones."""
    got = {}
    credits = []
    for species, uid, height in SKETCHFAB_TREES:
        z = os.path.join(SF, f"{uid}.zip")
        if not os.path.exists(z):
            continue
        dest = tempfile.mkdtemp(prefix=f"sf_{uid[:8]}_", dir=WORK)
        with zipfile.ZipFile(z) as f:
            for m in f.namelist():
                # Untrusted archive: nothing outside its own folder.
                if m.startswith("/") or ".." in m.split("/"):
                    continue
                f.extract(m, dest)
        gl = None
        for r, _, files in os.walk(dest):
            for fn in files:
                if fn.endswith(".gltf"):
                    gl = os.path.join(r, fn)
        if not gl:
            print("  no glTF in", z)
            continue
        npz = os.path.join(WORK, f"sf_{uid}.npz")
        run_blender([{"src": gl, "nodes": [], "out": npz, "tris": [60000, 8000]}])
        zz = np.load(npz)
        mats = {}
        wood = []
        for i, (img, cut, nm) in enumerate(zip(zz["images"], zz["cut"], zz["names"])):
            mname = f"m{i}"
            uri = None
            if img and os.path.exists(str(img)):
                base = f"sf_{uid[:8]}_{i}{os.path.splitext(str(img))[1].lower()}"
                im = Image.open(str(img))
                im.thumbnail((1024, 1024))
                if bool(cut):
                    base = os.path.splitext(base)[0] + ".png"
                    im.convert("RGBA").save(os.path.join(TEX, base))
                else:
                    im.convert("RGB").save(os.path.join(TEX, os.path.splitext(base)[0] + ".jpg"), quality=90)
                    base = os.path.splitext(base)[0] + ".jpg"
                uri = f"../textures/{base}"
            mats[mname] = {"kind": "leaf" if bool(cut) else "bark", "color": uri, "roughness": 0.7, "translucency": 0.5, "alphaCutoff": 0.45}
            if not bool(cut):
                wood.append(mname)
        n = len([k for k in got.get(species, [])])
        name = f"{species}_sf{n}"
        info = finish(npz, name, mats, "tree", scale_to=height, wood_mats=wood)
        got.setdefault(species, []).append(info)
        meta = os.path.join(SF, f"{uid}.json")
        if os.path.exists(meta):
            credits.append(json.load(open(meta)))
        print(f"  {name}: from Sketchfab {uid}")
    for species, variants in got.items():
        manifest["species"][species] = {"variants": variants, "source": "sketchfab"}
    manifest["sketchfab"] = credits


def main():
    print("Poly Haven plants and rock")
    jobs = []
    plan = [
        # (output name, source, node prefixes, tris lod0/lod1)
        ("wildshrub_a", "shrub_02", ["shrub_02_a"], [3600, 900]),
        ("wildshrub_b", "shrub_02", ["shrub_02_b"], [3000, 800]),
        ("wildshrub_c", "shrub_02", ["shrub_02_c"], [3600, 900]),
        ("wildshrub_d", "shrub_02", ["shrub_02_d"], [3000, 800]),
        ("forb_a", "shrub_03", ["shrub_03_a"], [1400, 350]),
        ("forb_b", "shrub_03", ["shrub_03_b"], [1300, 330]),
        ("forb_c", "shrub_03", ["shrub_03_c"], [1100, 300]),
        ("sprig_a", "shrub_04", [], [2600, 600]),
        ("weed_a", "weed_plant_02", ["weed_plant_02_a"], [900, 220]),
        ("weed_b", "weed_plant_02", ["weed_plant_02_b"], [800, 200]),
        ("weed_c", "weed_plant_02", ["weed_plant_02_c"], [700, 180]),
        ("dandelion_a", "dandelion_01", ["dandelion_01_c"], [900, 220]),
        ("dandelion_b", "dandelion_01", ["dandelion_01_d"], [800, 200]),
        ("dandelion_c", "dandelion_01", ["dandelion_01_a"], [1400, 350]),
    ]
    for name, src, nodes, tris in plan:
        jobs.append({"src": ph(src), "nodes": nodes, "out": os.path.join(WORK, f"{name}.npz"), "tris": tris, "planar": 4})
    rocks = [
        # Ledges: slabs of the face, closed (hull) so no cut or open back shows, then laid lower and longer: limestone
        # weathers out in level beds.
        ("ls_ledge_a", [0.0, 1.0], 0.9, [5000, 1100]),
        ("ls_ledge_b", [0.0, 0.58], 0.8, [3600, 900]),
        ("ls_ledge_c", [0.42, 1.0], 0.8, [3600, 900]),
        # Boulders: thick narrow pieces.
        ("ls_rock_a", [0.05, 0.42], 1.6, [2600, 600]),
        ("ls_rock_b", [0.35, 0.95], 1.8, [3400, 800]),
        ("ls_rock_c", [0.6, 0.85], 1.0, [1600, 400]),
    ]
    for name, cut, thick, tris in rocks:
        jobs.append({"src": ph("rock_face_01"), "nodes": [], "out": os.path.join(WORK, f"{name}.npz"), "tris": tris, "cut": cut,
                     "hull": True})
    run_blender(jobs)

    print("textures")
    shrub_stems = stems_mask([os.path.join(WORK, f"wildshrub_{c}.npz") for c in "abcd"])
    tex = {
        "shrub_02": cutout_texture("shrub_02", 1024, stems=shrub_stems),
        "shrub_03": cutout_texture("shrub_03", 512, stems=stems_mask([os.path.join(WORK, f"forb_{c}.npz") for c in "abc"])),
        "shrub_04": cutout_texture("shrub_04", 512, stems=stems_mask([os.path.join(WORK, "sprig_a.npz")])),
        "weed_plant_02": cutout_texture("weed_plant_02", 512, black_bg=True),
        "dandelion_01": cutout_texture("dandelion_01", 512, black_bg=True),
    }
    lime = limestone_texture()
    lime_tile = limestone_tile()

    manifest = {"species": {}, "shrubs": [], "small": [], "rocks": {}}
    print("meshes")
    for name, src, nodes, tris in plan:
        t = tex[src]
        mats = {"leaf": {"kind": "leaf", "color": t[0], "normal": t[1], "roughness": 0.7, "translucency": 0.55, "alphaCutoff": 0.45}}
        info = finish(os.path.join(WORK, f"{name}.npz"), name, mats, "plant", sway=1.0 if name.startswith("wild") else 0.4)
        (manifest["shrubs"] if name.startswith("wild") else manifest["small"]).append(info)
    for name, cut, thick, tris in rocks:
        # The way the scanned face looked, before it was closed (glTF axes).
        front = np.load(os.path.join(WORK, f"{name}.npz"))["front"]
        mats = {"rock": {"kind": "solid", "color": lime[0], "normal": lime[1], "roughness": 0.9, "triplanar": lime_tile, "tileMetres": 2.2}}
        if name.startswith("ls_ledge"):
            # Face out (+z, downhill once placed), leaning back a little, as a ledge does.
            turn = rotation_between(front, [0, 0.3, 1])
            info = finish(os.path.join(WORK, f"{name}.npz"), name, mats, "rock", turn=turn, ao_mode="rock", flatten=0.42,
                          settle_range=range(-20, 21, 5), flat_base=True)
        else:
            # Boulders: the scanned face mostly up, squeezed to the size the old boulders had (collision is sized
            # to that).
            turn = rotation_between(front, [0.4, 0.5, 0.75])
            size = {"ls_rock_a": (4.2, 1.83, 4.2), "ls_rock_b": (6.7, 2.56, 6.7), "ls_rock_c": (2.24, 0.89, 2.24)}[name]
            info = finish(os.path.join(WORK, f"{name}.npz"), name, mats, "rock", turn=turn, size=size, ao_mode="rock",
                          settle_range=range(-90, 91, 10), flat_base=True)
        manifest["rocks"][name] = info
        model_copy(name)
    print("Sketchfab trees")
    sketchfab_trees(manifest)
    if not manifest["species"]:
        print("  none fetched: cypress stays the generated one, palms are drawn as crepe myrtles until they are")
    json.dump(manifest, open(os.path.join(OUT, "scans.json"), "w"), indent=1)
    shutil.rmtree(WORK, ignore_errors=True)
    print("wrote", os.path.join(OUT, "scans.json"))


if __name__ == "__main__":
    main()
