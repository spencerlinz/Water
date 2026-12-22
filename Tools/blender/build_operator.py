"""Builds Reyes, the defenders' point man, at many times the detail of the other characters.

    /Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_operator.py -- [--preview DIR] [--fast] [--dry]

He stands on the same skeleton and plays the same clips as everyone else: both are read from Assets/human/soldier.json,
which build_soldiers.py writes and which must exist first. build_soldiers.py leaves him out and keeps what this wrote;
build_fp_arms.py makes his first-person arms with everyone else's.

What is different from the others:

  - The head is the body's own, smoothed twice over, with its skin to itself: the head's part of MakeHuman's
    2048-pixel body skin is laid out again to fill a 2048 by 4096 picture, three times the detail each way, and
    pores, brows, lashes, stubble and cropped hair are painted into it hair by hair, with its own normal and
    roughness maps.
  - The uniform is cut from the body's fitted surface as the others' shirts are, but as separate panels with
    their own flat patterns, smoothed twice, with seams, stitching, pockets and wear painted where the panels meet.
  - The gear is modelled piece by piece rather than as boxes: a plate carrier with webbing sewn on in rows, pouches
    with flaps and what is in them, a belt with a holster, a high-cut helmet with rails, a headset and a strap, boots
    with soles and laces. Every piece is laid out in one picture at the same scale and painted by what it is made of.

`--fast` paints the pictures at a quarter of their size and skips the occlusion, for looking at shapes; `--dry` writes
nothing into Assets. Writes reyes.bin and two lighter versions for far away (reyes@1.bin, reyes@2.bin), their entries
in soldier.json, and Assets/human/textures/hd_*.

Game space: metres, +X forward, +Y up, +Z the soldier's right. Blender space: +Z up, the body faces -Y, his left is +X.
"""
import fcntl
import json
import math
import os
import sys
import tempfile
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_soldiers as bs  # noqa: E402
import build_fp_arms as fp  # noqa: E402
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import human_bin  # noqa: E402

from bl_ext.blender_org.mpfb.services.humanservice import HumanService  # noqa: E402

USER_DATA = os.path.join(bpy.utils.user_resource("EXTENSIONS"), ".user", "blender_org", "mpfb", "data")

PREFIX = bs.PREFIX
OUT, TEX_OUT = bs.OUT, bs.TEX_OUT
ARGS = bs.args
PREVIEW = ARGS[ARGS.index("--preview") + 1] if "--preview" in ARGS else None
FAST = "--fast" in ARGS
DRY = "--dry" in ARGS
# `--keep head,uniform` leaves those pictures as they were last painted, to try something else sooner.
KEEP = set(ARGS[ARGS.index("--keep") + 1].split(",")) if "--keep" in ARGS else set()
# Who to build: `--id varga`. Each is a look laid over the same kit (see STYLES).
ID = ARGS[ARGS.index("--id") + 1] if "--id" in ARGS else "reyes"
V = next(v for v in bs.CHARACTERS if v["id"] == ID)
# Where the lighter versions take over, in metres from the camera, and how much of the full one's triangles they keep.
LIGHTER = [(1, 7.0, 0.22), (2, 20.0, 0.055)]
# Skin: MakeHuman's, a shade more tanned. The others' skins average about (0.63, 0.36, 0.24), linear; much redder
# or darker than that turns orange under the game's sun.
TAN = np.array([0.96, 0.92, 0.88], np.float32)


# What differs between the characters built here: the colours of cloth, pack cloth, webbing and helmet (linear), what
# their patches say (two on the chest, the strip under them, one on each sleeve), whether they wear a headset, how
# full their beard is (the least is a day's stubble), and their hair and tan.
from people_styles import BLUE, ORANGE, STYLES, camouflage  # noqa: E402  (each one's colours and kit; the first-person arms use them too)
STYLE = STYLES[ID]


def accent():
    """The colour of his side."""
    return np.array(ORANGE if V["team"] == 0 else BLUE)


class Context:
    """What every part of the build needs: the body, its skeleton and its size."""
    basemesh = None
    rig = None
    scale = 1.0      # Blender units to game metres
    floor = 0.0
    parts = []


C = Context()
T0 = time.time()


def log(text):
    print(f"[reyes {time.time() - T0:6.1f}s] {text}")


def bone(name):
    return C.rig.matrix_world @ C.rig.data.bones[PREFIX + name].head_local


def mm(x):
    """Real millimetres, in Blender's units for this body (which stands 1.8 m in the game)."""
    return x * 0.001 / C.scale


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# MARK: the body

def build_human():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for block in (bpy.data.meshes, bpy.data.armatures, bpy.data.materials, bpy.data.images):
        for item in list(block):
            if item.users == 0:
                block.remove(item)
    phenotype = dict(bs.PHENOTYPE)
    phenotype.update(V["phenotype"])
    human = {
        "name": "Soldier", "phenotype": phenotype, "targets": list(V["targets"]), "rig": "mixamo",
        "eyes": "high-poly/high-poly.mhclo", "eyebrows": f"{V['brows'] or 'eyebrow010'}/{V['brows'] or 'eyebrow010'}.mhclo",
        "eyelashes": "eyelashes01/eyelashes01.mhclo", "hair": "", "teeth": "", "tongue": "",
        "skin_mhmat": f"{V['skin']}/{V['skin']}.mhmat", "skin_material_type": "MAKESKIN", "eyes_material_type": "MAKESKIN",
        "clothes": ["shoes03/shoes03.mhclo"],
        "proxy": "", "makeup": [], "expressions": [],
        "skin_material_settings": {}, "eyes_material_settings": {}, "color_adjustments": {},
        "alternative_materials": {"2c12f43b-1303-432c-b7ce-d78346baf2e6": f"materials/{V['eyes']}.mhmat"},
    }
    settings = HumanService.get_default_deserialization_settings()
    settings["subdiv_levels"] = 0
    settings["material_instances"] = "NEVER"
    return HumanService.deserialize_from_dict(human, settings)


def part(ob, material, detail=0, weights=None):
    """Registers a finished piece. `material` names what it is drawn with; `detail` is 0 for a piece every version
    has, 1 for one the lightest version leaves out and 2 for one only the full version has. `weights`, for a rigid
    piece, binds all of it to those bones."""
    ob["hd_material"] = material
    ob["hd_detail"] = detail
    if weights is not None:
        ob["hd_weights"] = json.dumps(weights)
    ob.parent = C.rig
    C.parts.append(ob)
    return ob


def coords(me):
    co = np.zeros(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    return co.reshape(-1, 3).astype(np.float64)


def loop_uvs(me):
    uv = np.zeros(len(me.loops) * 2, np.float32)
    me.uv_layers.active.data.foreach_get("uv", uv)
    return uv.reshape(-1, 2).astype(np.float64)


def set_loop_uvs(me, uv):
    me.uv_layers.active.data.foreach_set("uv", uv.astype(np.float32).ravel())
    me.update()


def triangles(me):
    """A mesh's triangles as corner positions, corner normals and UVs: (T, 3, 3), (T, 3, 3), (T, 3, 2)."""
    me.calc_loop_triangles()
    n = len(me.loop_triangles)
    loops = np.zeros(n * 3, np.int32)
    me.loop_triangles.foreach_get("loops", loops)
    verts = np.zeros(n * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", verts)
    normals = np.zeros(len(me.loops) * 3, np.float32)
    me.corner_normals.foreach_get("vector", normals)
    return coords(me)[verts].reshape(n, 3, 3), normals.reshape(-1, 3)[loops].reshape(n, 3, 3).astype(np.float64), loop_uvs(me)[loops].reshape(n, 3, 2)


# MARK: pictures

def upscale(image, height, width):
    """An image (H, W, C) resized with a Catmull-Rom filter, which keeps edges where a blur would lose them."""
    def taps(n_in, n_out):
        at = (np.arange(n_out) + 0.5) * n_in / n_out - 0.5
        i = np.floor(at).astype(int)
        f = (at - i).astype(np.float32)
        index = [np.clip(i + k, 0, n_in - 1) for k in (-1, 0, 1, 2)]
        weight = [((-0.5 * f + 1.0) * f - 0.5) * f, (1.5 * f - 2.5) * f * f + 1.0, ((-1.5 * f + 2.0) * f + 0.5) * f, (0.5 * f - 0.5) * f * f]
        return index, weight
    iy, wy = taps(image.shape[0], height)
    rows = sum(image[iy[k]] * wy[k][:, None, None] for k in range(4))
    ix, wx = taps(image.shape[1], width)
    return sum(rows[:, ix[k]] * wx[k][None, :, None] for k in range(4))


def noise(height, width, scale, rng, stretch=1.0):
    """Smooth noise of unit variance with features about `scale` texels across (`stretch` times longer across than
    down)."""
    fy = np.fft.fftfreq(height)[:, None]
    fx = np.fft.fftfreq(width)[None, :]
    k2 = (fx * stretch) ** 2 + fy ** 2
    n = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((height, width))) * np.exp(-k2 * (scale ** 2) * 2.0)))
    return ((n - n.mean()) / (n.std() + 1e-9)).astype(np.float32)


def normal_map(h, texel, strength=1.0):
    """Tangent-space normals from a height in metres, given the size of a texel in metres: x along a row, y down."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * texel) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * texel) * strength
    n = np.stack([-dx, -dy, np.ones_like(h)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return (n * 0.5 + 0.5).astype(np.float32)


def halve(img):
    """An image at half its size, each texel the average of four."""
    H, W = img.shape[0] // 2 * 2, img.shape[1] // 2 * 2
    img = img[:H, :W]
    return (img[0::2, 0::2] + img[1::2, 0::2] + img[0::2, 1::2] + img[1::2, 1::2]) / 4


# How many times each picture is halved before it is saved: it is painted finer than it is kept, so every line and
# thread in it is smooth. The heads' colour keeps every hair.
HALVES = {"albedo": 1, "normal": 1, "arm": 1}
HEAD_HALVES = {"albedo": 0, "normal": 1, "arm": 2}


def save_set(albedo, normal, arm, stem, halves):
    """Saves a surface's three pictures as JPEGs. `albedo` is linear, `normal` in [0, 1]. What the smaller normal map
    can no longer show (fine bumps averaged flat) goes into the roughness, so a surface shines the same from afar."""
    q = 0 if FAST else 1
    for _ in range(halves["albedo"] * q):
        albedo = halve(albedo)
    n = normal * 2 - 1
    for _ in range(halves["normal"] * q):
        n = halve(n)
    size = np.linalg.norm(n, axis=2, keepdims=True)
    lost = np.clip(1 / np.clip(size[..., 0], 0.5, 1) - 1, 0, 1)      # Toksvig: 1 / kappa of what was averaged away
    n = n / np.maximum(size, 1e-6)
    for _ in range(halves["arm"] * q):
        arm = halve(arm)
    while lost.shape[0] > arm.shape[0]:
        lost = halve(lost)
    if lost.shape == arm.shape[:2]:
        a2 = arm[..., 1] ** 4 + 0.8 * lost
        arm = np.stack([arm[..., 0], np.clip(a2, 0, 1) ** 0.25, arm[..., 2]], axis=2)
    return (save_picture(srgb(np.clip(albedo, 0, 1)).astype(np.float32), f"{stem}_albedo.jpg", "JPEG", 88),
            save_picture((n * 0.5 + 0.5).astype(np.float32), f"{stem}_normal.jpg", "JPEG", 91),
            save_picture(arm.astype(np.float32), f"{stem}_arm.jpg", "JPEG", 86))


def save_picture(img, fname, fmt="PNG", quality=93):
    """`img` is (H, W, 3) in [0, 1], first row at the top, already encoded as it should be stored."""
    if DRY and not PREVIEW:
        return fname
    H, W = img.shape[:2]
    out = bpy.data.images.new(fname, W, H, alpha=False)
    rgba = np.concatenate([np.clip(img[::-1], 0, 1), np.ones((H, W, 1), np.float32)], axis=2).astype(np.float32)
    out.pixels.foreach_set(rgba.ravel())
    out.filepath_raw = os.path.join(PREVIEW if DRY else TEX_OUT, fname)
    out.file_format = fmt
    bpy.context.scene.render.image_settings.quality = quality
    out.save()
    bpy.data.images.remove(out)
    return fname


def srgb(x):
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(np.clip(x, 0, None), 1 / 2.4) - 0.055)


def linear(x):
    return np.where(x <= 0.04045, x / 12.92, np.power((x + 0.055) / 1.055, 2.4))


# MARK: the head

HEAD_SIZE = (2048, 4096)      # across and down: the head's piece of the body's layout is twice as tall as wide
HAIR = np.array([0.024, 0.020, 0.018])    # cropped hair, brows and stubble, linear
# Which optional part gear being built belongs to: "base" for what every version wears; build_custom.py builds the
# helmet and the headset as parts a player can leave off.
GROUP = "base"


def head():
    """The head and neck, smoothed twice, laid out again to fill their own picture, and painted."""
    neck = bone("Neck")
    ob = bs.extract(C.basemesh, None, "HD.head", lambda co: co.z > neck.z - mm(52) and abs(co.x) < 0.2)
    bs.keep_largest_island(ob)
    me = ob.data
    W, H = HEAD_SIZE
    source = bs.texture_nodes(bs.skin_material(C.basemesh, C.basemesh.data))["diffuse"]
    src = bs.pixels_of(source)[::-1, :, :3]
    SH, SW = src.shape[:2]
    uv = loop_uvs(me)
    base = np.zeros((H, W, 3), np.float32)
    base[:] = src.reshape(-1, 3).mean(axis=0)
    islands = sorted(fp.uv_islands(me, uv.astype(np.float32)), key=len, reverse=True)
    # The head itself takes the picture down to a strip along the bottom, which the ears and the rest share.
    strip = 0.085
    regions = [(0.0, 0.0, 1.0, 1 - strip)] + [(k / max(1, len(islands) - 1), 1 - strip, 1 / max(1, len(islands) - 1), strip) for k in range(len(islands) - 1)]
    for loops, (rx, ry, rw, rh) in zip(islands, regions):
        lo, hi = uv[loops].min(axis=0), uv[loops].max(axis=0)
        margin = 8
        x0, x1 = int(lo[0] * SW) - margin, int(math.ceil(hi[0] * SW)) + margin
        y0, y1 = int((1 - hi[1]) * SH) - margin, int(math.ceil((1 - lo[1]) * SH)) + margin
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, SW), min(y1, SH)
        s = min(rw * W / (x1 - x0), rh * H / (y1 - y0))
        tw, th = int((x1 - x0) * s), int((y1 - y0) * s)
        tx, ty = int(rx * W + (rw * W - tw) / 2), int(ry * H + (rh * H - th) / 2)
        base[ty:ty + th, tx:tx + tw] = np.clip(upscale(src[y0:y1, x0:x1], th, tw), 0, 1)
        uv[loops, 0] = (tx + (uv[loops, 0] * SW - x0) * s) / W
        uv[loops, 1] = 1 - (ty + ((1 - uv[loops, 1]) * SH - y0) * s) / H
        log(f"head: a piece of {len(loops)} corners, {x1 - x0} by {y1 - y0} texels of the body's skin, now {tw} by {th}")
    set_loop_uvs(me, uv)
    fp.subdivide(ob, 2)
    return part(ob, "skin"), base


def eyes():
    ob = next(o for o in C.rig.children if "high-poly" in o.name.lower())
    # The eye has an outer cornea shell that needs real transparency; drawn opaque it hides the iris. Its UVs are all
    # in the corner of the picture.
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uvs = bm.loops.layers.uv.active
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if all(l[uvs].uv.x > 0.85 and l[uvs].uv.y < 0.15 for l in f.loops)], context="FACES")
    bm.to_mesh(ob.data)
    bm.free()
    for m in list(ob.modifiers):
        if m.type != "ARMATURE":
            ob.modifiers.remove(m)
    fp.subdivide(ob, 1)
    return part(ob, "eyes")


def face_landmarks(head_ob, eyes_ob):
    """Where things are on this face, in Blender space: the eyes, the tip of the nose and the mouth."""
    e = coords(eyes_ob.data)
    left, right = e[e[:, 0] > 0].mean(axis=0), e[e[:, 0] < 0].mean(axis=0)
    p = coords(head_ob.data)
    eye_z = (left[2] + right[2]) / 2
    mid = p[(np.abs(p[:, 0]) < 0.006) & (p[:, 2] > eye_z - 0.075) & (p[:, 2] < eye_z - 0.012)]
    nose = mid[np.argmin(mid[:, 1])]
    mouth = np.array([0.0, nose[1] + 0.012, nose[2] - 0.034])
    return {"eye_l": left, "eye_r": right, "eye_z": eye_z, "nose": nose, "mouth": mouth}


def lay_cards(head_ob, W, H, cards):
    """The brow and lash cards' pictures, laid onto the skin under them: for each card, the texels it covers and
    what it shows there (rows, columns, colour and cover)."""
    from mathutils.geometry import barycentric_transform
    me = head_ob.data
    me.calc_loop_triangles()
    verts = [v.co.copy() for v in me.vertices]
    tris = [tuple(t.vertices) for t in me.loop_triangles]
    uvl = me.uv_layers.active.uv
    tri_uv = [[uvl[l].vector.copy() for l in t.loops] for t in me.loop_triangles]
    tree = BVHTree.FromPolygons(verts, tris, epsilon=0.0)

    def skin_uv(p):
        loc, _, i, dist = tree.find_nearest(p)
        if i is None or dist > 0.02:
            return None
        a, b, c = (verts[k] for k in tris[i])
        ua, ub, uc = (Vector((u.x, u.y, 0.0)) for u in tri_uv[i])
        q = barycentric_transform(loc, a, b, c, ua, ub, uc)
        return (q.x * W, (1 - q.y) * H)

    out = []
    for card in cards:
        cm = card.data
        mat = cm.materials[0] if len(cm.materials) else None
        tex = bs.texture_nodes(mat).get("diffuse") if mat else None
        if tex is None:
            continue
        src = bs.pixels_of(tex)
        sh, sw = src.shape[:2]
        cm.calc_loop_triangles()
        cuv = cm.uv_layers.active.uv
        laid = {}
        rows, cols, colour, cover = [], [], [], []
        for t in cm.loop_triangles:
            dst = []
            for vi in t.vertices:
                if vi not in laid:
                    laid[vi] = skin_uv(card.matrix_world @ cm.vertices[vi].co)
                dst.append(laid[vi])
            if any(d is None for d in dst):
                continue
            (x0, y0), (x1, y1), (x2, y2) = dst
            det = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
            if abs(det) < 1e-9:
                continue
            xa, xb = int(min(x0, x1, x2)) - 1, int(max(x0, x1, x2)) + 2
            ya, yb = int(min(y0, y1, y2)) - 1, int(max(y0, y1, y2)) + 2
            xs, ys = np.meshgrid(np.arange(max(xa, 0), min(xb, W)) + 0.5, np.arange(max(ya, 0), min(yb, H)) + 0.5)
            b0 = ((y1 - y2) * (xs - x2) + (x2 - x1) * (ys - y2)) / det
            b1 = ((y2 - y0) * (xs - x2) + (x0 - x2) * (ys - y2)) / det
            b2 = 1 - b0 - b1
            inside = (b0 >= 0) & (b1 >= 0) & (b2 >= 0)
            if not inside.any():
                continue
            b = np.stack([b0[inside], b1[inside], b2[inside]], axis=1)
            suv = sum(b[:, [k]] * np.array(cuv[t.loops[k]].vector[:], np.float64) for k in range(3))
            # The card's picture is far coarser than the skin now: sample it smoothly.
            fx, fy = suv[:, 0] * sw - 0.5, suv[:, 1] * sh - 0.5
            ix, iy = np.clip(np.floor(fx).astype(int), 0, sw - 2), np.clip(np.floor(fy).astype(int), 0, sh - 2)
            wx, wy = (fx - ix)[:, None], (fy - iy)[:, None]
            texel = (src[iy, ix] * (1 - wx) + src[iy, ix + 1] * wx) * (1 - wy) + (src[iy + 1, ix] * (1 - wx) + src[iy + 1, ix + 1] * wx) * wy
            rows.append((ys[inside] - 0.5).astype(int))
            cols.append((xs[inside] - 0.5).astype(int))
            colour.append(texel[:, :3])
            cover.append(texel[:, 3])
        if rows:
            out.append((card.name.lower(), np.concatenate(rows), np.concatenate(cols), np.concatenate(colour), np.concatenate(cover)))
    return out


def streaks(field, rows, cols, du, dv, length):
    """Draws a field of random specks out into short lines along a direction that changes from texel to texel: at
    each of the given texels, the average of `field` along (du, dv) for `length` texels either way."""
    H, W = field.shape
    total = np.zeros(len(rows), np.float32)
    for k in range(-length, length + 1):
        r = np.clip(np.round(rows + dv * k).astype(int), 0, H - 1)
        c = np.clip(np.round(cols + du * k).astype(int), 0, W - 1)
        total += field[r, c]
    return total / (2 * length + 1)


def grain_of(H, W, rows, cols, du, dv, per_mm, rng):
    """Fine streaks along the way the hair lies, from -1 to 1, for hair thick enough to hide the skin."""
    g = streaks(rng.random((H, W)).astype(np.float32), rows, cols, du, dv, max(1, int(round(1.4 * per_mm))))
    return np.clip((g - 0.5) * 7.0, -1, 1)


def paint_head(head_ob, eyes_ob, base, cards):
    """Paints the head's skin over its upscaled original: colour, the fine surface that becomes its normal map, and
    how rough it is. Returns the three file names."""
    W, H = HEAD_SIZE
    q = 4 if FAST else 1
    if q > 1:
        W, H = W // q, H // q
        base = base[::q, ::q]
    rng = np.random.default_rng(41)
    me = head_ob.data
    pos, nor, uv = triangles(me)
    tri_uv = np.stack([uv[..., 0] * W, (1 - uv[..., 1]) * H], axis=-1)
    rows, cols, P, N, TU, TV = fp.rasterize(tri_uv, pos, nor, (W, H))
    covered = np.zeros((H, W), bool)
    covered[rows, cols] = True
    area = 0.5 * np.linalg.norm(np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0]), axis=1).sum()
    texel = math.sqrt(area / covered.sum())           # Blender units to a texel
    per_mm = mm(1) / texel                            # texels to a millimetre
    log(f"head: {len(pos)} triangles over {covered.sum()} texels, {1 / per_mm:.3f} mm to a texel")
    L = face_landmarks(head_ob, eyes_ob)
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    nose, mouth, eye_z = L["nose"], L["mouth"], L["eye_z"]
    below, back, up = nose[2] - z, y - nose[1], z - eye_z

    albedo = linear(base.astype(np.float64)).astype(np.float32)
    albedo *= TAN

    def at(values):
        """A per-texel value as a picture."""
        img = np.zeros((H, W), np.float32)
        img[rows, cols] = values
        return img

    # Where the blood shows: the cheeks, the nose and the ears; a little darker under the eyes.
    cheek = np.exp(-(((np.abs(x) - 0.038) / 0.022) ** 2 + ((below - 0.0) / 0.024) ** 2)) * (back < 0.07)
    nose_red = np.exp(-((x / 0.014) ** 2 + ((below - 0.004) / 0.016) ** 2))
    ear = smooth(0.074, 0.084, np.abs(x)) * (np.abs(up) < 0.045)
    flush = at(np.clip(0.5 * cheek + 0.55 * nose_red + 0.6 * ear, 0, 1))
    albedo *= 1 - flush[..., None] * np.array([0.0, 0.085, 0.10], np.float32)
    under_eye = np.exp(-(((np.abs(x) - 0.031) / 0.017) ** 2 + ((up + 0.013) / 0.007) ** 2)) * (back < 0.05)
    albedo *= 1 - at(under_eye)[..., None] * np.array([0.10, 0.13, 0.11], np.float32)
    # Uneven in the way skin is: blotches a centimetre across, finer mottling, and a few moles.
    blotch = noise(H, W, 9 * per_mm, rng) * 0.035 + noise(H, W, 2.2 * per_mm, rng) * 0.022
    albedo *= 1 + blotch[..., None] * np.array([0.7, 1.0, 1.15], np.float32)
    moles = np.clip(noise(H, W, 1.1 * per_mm, rng) - 3.3, 0, 1) * 2.2
    albedo *= 1 - np.clip(moles, 0, 0.55)[..., None] * np.array([0.5, 0.62, 0.68], np.float32)

    # Lips: fuller in colour, with fine lines running up and down them.
    lips = 1 - smooth(0.72, 1.08, np.sqrt(((x - mouth[0]) / 0.027) ** 2 + ((z - mouth[2]) / 0.0118) ** 2))
    lips *= back < 0.03
    lip_img = at(lips)
    albedo *= 1 - lip_img[..., None] * np.array([0.02, 0.22, 0.20], np.float32)

    # The fine surface, as height in Blender units: pores everywhere, wider on the nose and cheeks; lines fanning from
    # the corners of the eyes, across the forehead and down the lips.
    pore_size = at(0.45 + 0.75 * np.clip(nose_red + 0.6 * cheek, 0, 1))
    fine = noise(H, W, 0.14 * per_mm, rng)
    pits = np.clip(noise(H, W, 0.22 * per_mm, rng) - 0.7, 0, None)
    height = (fine * 0.35 - pits * (0.6 + pore_size)) * mm(0.035)
    weave = noise(H, W, 0.6 * per_mm, rng, stretch=3.0) * mm(0.018)       # the skin's own grain, running across
    height += weave
    crow = np.zeros(len(P), np.float32)
    for sx in (1.0, -1.0):
        corner = np.array([sx * 0.047, L["eye_l"][1] + 0.012, eye_z])
        d = P - corner
        r = np.linalg.norm(d, axis=1)
        ang = np.arctan2(d[:, 2], d[:, 0] * sx)
        fan = np.maximum(0, np.cos(ang * 9.0)) ** 6 * np.exp(-((r - 0.012) / 0.009) ** 2) * (d[:, 0] * sx > 0) * (np.abs(ang) < 0.9)
        crow += fan.astype(np.float32)
    height -= at(crow) * mm(0.05)
    brow_lines = np.maximum(0, np.sin((up - 0.03) / 0.0075 * 2 * np.pi)) ** 8 * smooth(0.028, 0.036, up) * (1 - smooth(0.058, 0.066, up)) * (np.abs(x) < 0.05) * (back < 0.05)
    height -= at(brow_lines) * mm(0.03) * (0.6 + 0.4 * noise(H, W, 6 * per_mm, rng))
    lip_lines = noise(H, W, 0.35 * per_mm, rng, stretch=0.12)
    height += lip_img * lip_lines * mm(0.05)

    rough = np.full((H, W), 0.56, np.float32)
    t_zone = np.clip(nose_red + np.exp(-((x / 0.03) ** 2 + ((up - 0.045) / 0.02) ** 2)) * (back < 0.06), 0, 1)
    rough -= at(t_zone) * 0.12
    rough = rough * (1 - lip_img) + 0.34 * lip_img
    rough += blotch * 0.6

    # Hair, as it grows: cropped on the scalp, a day's stubble on the jaw. Each is thousands of single dark hairs,
    # short lines drawn along the way they lie, over a faint shadow of the hair under the skin.
    hairline = 0.064 - 0.046 * smooth(0.045, 0.09, back) - 0.11 * smooth(0.115, 0.17, back)
    scalp = smooth(hairline - 0.003, hairline + 0.007, up) * (1 - ear)
    # With a full beard the sideburns run down into it, and the hair is as thick and dark as the beard is.
    shaved = STYLE["beard"] is None
    stubble = 0.0 if shaved else STYLE["beard"]
    bearded = stubble > 0.5
    grey_hair = HAIR.astype(np.float32)
    low = (-0.115, -0.09) if bearded else (-0.03, -0.01)
    sideburn = smooth(0.070 if bearded else 0.078, 0.084 if bearded else 0.088, back) * (1 - smooth(0.098, 0.108, back)) * smooth(low[0], low[1], up) * (up < hairline + 0.01)
    scalp = np.clip(scalp + sideburn, 0, 1)
    top = 0.013 - 0.016 * smooth(0.04, 0.09, back)
    beard = smooth(top, top + 0.016, below) * (1 - smooth(0.08, 0.104, below)) * (1 - smooth(0.075, 0.098, back)) * smooth(-0.025, -0.01, back)
    beard *= np.clip(smooth(0.75, 1.15, np.sqrt(((x - mouth[0]) / 0.026) ** 2 + ((z - mouth[2]) / 0.0115) ** 2)) + smooth(0.03, 0.045, back), 0, 1)
    # Hair lies down and back over the scalp, and downward on the face: that direction in the picture's own axes.
    lie = np.stack([np.zeros(len(P)), np.where(scalp > 0.05, 0.75, 0.15), np.full(len(P), -1.0)], axis=1)
    lie -= N * np.sum(lie * N, axis=1, keepdims=True)
    lie /= np.linalg.norm(lie, axis=1, keepdims=True) + 1e-9
    du, dv = np.sum(lie * TU, axis=1), np.sum(lie * TV, axis=1)
    norm = np.sqrt(du * du + dv * dv) + 1e-9
    du, dv = du / norm, dv / norm
    # Cropped hair covers most of the scalp, the skin showing between the hairs; stubble is sparser and shorter, over
    # the shadow of the hair still under the skin. Both thin out in patches.
    # The scalp: hair all over it, cut to a few millimetres, the skin only just showing between the hairs.
    grain = streaks(rng.random((H, W)).astype(np.float32), rows, cols, du, dv, max(1, int(round(0.9 * per_mm))))
    grain = np.clip((grain - 0.5) * 7.0, -1, 1)
    # Skin is fifty times brighter than dark hair: a tenth of it showing through turns the hair brown, so very little does.
    thick = 0.985 if bearded else 0.95
    cover = np.clip(at(scalp * np.clip(thick + (1 - thick) * grain, 0, 1)) * (0.99 + 0.01 * noise(H, W, 4 * per_mm, rng)), 0, 1)
    albedo = albedo * (1 - cover[..., None]) + HAIR.astype(np.float32) * cover[..., None]
    height += at(scalp * grain) * mm(0.008)
    hairy = at(scalp)
    rough = rough * (1 - hairy) + 0.97 * hairy
    if shaved:
        beard = beard * 0.0
    if bearded:
        # A full beard: grown in thick over the jaw and the lip, the skin gone under it, before the single hairs.
        lip = np.exp(-((x / 0.03) ** 2 + ((below - 0.024) / 0.0075) ** 2)) * (back < 0.03)
        beard = np.clip(np.clip(beard * 1.8, 0, 1) + lip * 1.3, 0, 1) * (1 - lips)
        hairs = grain_of(H, W, rows, cols, du, dv, per_mm, rng)
        # Its edge is where the hairs thin out, not a line: each one stands or not as the beard fades.
        beard = np.clip((beard - 0.5 + 0.42 * hairs) * 2.6 + 0.5, 0, 1) * (beard > 0.02) * (1 - lips)
        full = at(beard * (0.90 + 0.10 * hairs))
        albedo = albedo * (1 - full[..., None]) + HAIR.astype(np.float32) * full[..., None]
        hairy = at(beard)
        rough = rough * (1 - hairy) + 0.97 * hairy
    # The jaw: single short hairs over the grey of the ones still under the skin.
    specks = (rng.random((H, W)) > 0.88).astype(np.float32)
    strands = np.clip(streaks(specks, rows, cols, du, dv, max(1, int(round(0.6 * per_mm)))) * 4.5, 0, 1)
    cover = at(beard * np.clip(stubble + (1 - stubble) * strands, 0, 1)) * (0.86 + 0.14 * noise(H, W, 5 * per_mm, rng))
    albedo = albedo * (1 - cover[..., None]) + HAIR.astype(np.float32) * cover[..., None]
    height += at(beard * strands) * mm(0.008 if bearded else 0.03)
    rough += at(beard) * 0.12

    # Brows and lashes from MakeHuman's cards, laid on the skin; then single brow hairs over them.
    for name, r, c, colour, cover in cards:
        lash = "eyelash" in name
        # The lashes as the dark line they make along the lid; the brows as the shade of the hair in them.
        a = np.clip(cover * (1.5 if lash else 0.7), 0, 0.9)[:, None].astype(np.float32)
        tint = HAIR.astype(np.float32) * (0.45 if lash else 0.9)
        albedo[r, c] = albedo[r, c] * (1 - a) + tint * a
        if not lash:
            # Hairs: specks drawn out along the brow, outward and a little up.
            brow = np.zeros((H, W), np.float32)
            brow[r, c] = cover
            idx = np.flatnonzero(brow[rows, cols] > 0.08)
            flow = np.stack([np.sign(P[idx, 0]) * 0.94, np.zeros(len(idx)), np.full(len(idx), 0.34)], axis=1)
            flow -= N[idx] * np.sum(flow * N[idx], axis=1, keepdims=True)
            bu, bv = np.sum(flow * TU[idx], axis=1), np.sum(flow * TV[idx], axis=1)
            bn = np.sqrt(bu * bu + bv * bv) + 1e-9
            hairs = streaks((rng.random((H, W)) > 0.72).astype(np.float32), rows[idx], cols[idx], bu / bn, bv / bn, max(1, int(round(1.8 * per_mm))))
            k = np.clip(hairs * 3.2, 0, 1) * np.clip(brow[rows[idx], cols[idx]] * 2.2, 0, 1) * 0.95
            albedo[rows[idx], cols[idx]] = albedo[rows[idx], cols[idx]] * (1 - k[:, None]) + HAIR.astype(np.float32) * 0.6 * k[:, None]
            height[rows[idx], cols[idx]] += k * mm(0.04)

    normal = normal_map(height, texel)
    arm = np.stack([np.ones_like(rough), np.clip(rough, 0.2, 1), np.zeros_like(rough)], axis=2)
    names = save_set(fp.dilate(albedo, covered, 8), fp.dilate(normal, covered, 8), fp.dilate(arm, covered, 8), f"hd_{ID}_head", HEAD_HALVES)
    log(f"head: painted {names}")
    return names


# MARK: laying surfaces out flat

class Chart:
    """A piece of surface laid flat, `w` by `h` in Blender units, and where the atlas put it (in texels)."""

    def __init__(self, index, w, h, name, kind):
        self.index, self.w, self.h, self.name, self.kind = index, max(w, 1e-4), max(h, 1e-4), name, kind
        self.x = self.y = self.pw = self.ph = 0
        # Painted from the mesh lying in it, which leaves the rest of its rectangle empty; or painted whole.
        self.surface = kind in ("cloth", "knit", "glove", "boot")


class Tile:
    """A rectangle of an atlas's pictures to paint on, with its own coordinates: `X` across and `Y` down, in Blender
    units, as (rows, columns) arrays."""

    def __init__(self, atlas, x, y, w, h):
        self.atlas, self.d = atlas, atlas.density
        self.sl = (slice(y, y + h), slice(x, x + w))
        self.w, self.h = w, h
        self.Y, self.X = np.mgrid[0:h, 0:w].astype(np.float32)
        self.X, self.Y = (self.X + 0.5) / self.d, (self.Y + 0.5) / self.d
        self.rng = np.random.default_rng(x * 7919 + y * 104729 + 17)

    def __getattr__(self, name):
        if name in ("albedo", "height", "rough", "metal", "ao", "covered"):
            return getattr(self.atlas, name)[self.sl]
        raise AttributeError(name)

    def noise(self, scale, stretch=1.0):
        """Smooth noise over the tile with features `scale` Blender units across."""
        return noise(self.h, self.w, scale * self.d, self.rng, stretch)

    def blend(self, colour, cover):
        """Paints `colour` (linear) over the tile where `cover` is 1."""
        self.albedo[:] = self.albedo * (1 - cover[..., None]) + np.asarray(colour, np.float32) * cover[..., None]


class Atlas:
    """One set of pictures (colour, normals, and occlusion with roughness and metal) shared by many pieces, each laid
    out at the same scale. A mesh keeps, for each face, which chart it is in (the face attribute "chart"), and in its
    UVs where it lies in that chart in Blender units, across and down; `lay` turns those into places in the picture
    once every chart is known."""
    PAD = 6

    def __init__(self, name, size):
        # Pictures kept from an earlier run were laid out at full size; a quick run must lay them out the same.
        self.name, self.size = name, size // (4 if FAST and name not in KEEP else 1)
        self.charts, self.raster, self.stamps, self.objects = [], [], [], []
        self.density = None

    def chart(self, w, h, name="", kind=""):
        c = Chart(len(self.charts), w, h, name, kind)
        self.charts.append(c)
        return c

    def pack(self):
        """Places every chart, tallest first along shelves, at the largest scale that fits."""
        S, pad = self.size, Atlas.PAD

        def fits(d):
            x = y = shelf = 0
            for c in sorted(self.charts, key=lambda c: -c.h):
                w, h = int(math.ceil(c.w * d)) + 2 * pad, int(math.ceil(c.h * d)) + 2 * pad
                if w > S:
                    return False
                if x + w > S:
                    x, y, shelf = 0, y + shelf, 0
                if y + h > S:
                    return False
                c.x, c.y, c.pw, c.ph = x + pad, y + pad, w - 2 * pad, h - 2 * pad
                x, shelf = x + w, max(shelf, h)
            return True
        big = max(self.charts, key=lambda c: max(c.w, c.h))
        if max(big.w, big.h) > 3.0:
            raise ValueError(f"{self.name}: the chart '{big.name}' is {big.w:.2f} by {big.h:.2f}: something it was measured from is far off")
        lo, hi = 20.0, 40000.0
        for _ in range(48):
            mid = (lo + hi) / 2
            if fits(mid):
                lo = mid
            else:
                hi = mid
        fits(lo)
        self.density = lo
        used = sum(c.pw * c.ph for c in self.charts) / (S * S)
        log(f"{self.name}: {len(self.charts)} charts at {1000 * C.scale / lo:.3f} mm to a texel, {used * 100:.0f}% of the picture used")
        if self.name in KEEP:
            return
        self.albedo = np.zeros((S, S, 3), np.float32)
        self.height = np.zeros((S, S), np.float32)
        self.rough = np.full((S, S), 0.8, np.float32)
        self.metal = np.zeros((S, S), np.float32)
        self.ao = np.ones((S, S), np.float32)
        self.covered = np.zeros((S, S), bool)

    def lay(self, ob):
        """A mesh's chart coordinates into the atlas's UVs."""
        me = ob.data
        n = len(me.polygons)
        which = np.zeros(n, np.int32)
        me.attributes["chart"].data.foreach_get("value", which)
        total = np.zeros(n, np.int32)
        me.polygons.foreach_get("loop_total", total)
        per_loop = np.repeat(which, total)
        cx = np.array([c.x for c in self.charts], np.float64)[per_loop]
        cy = np.array([c.y for c in self.charts], np.float64)[per_loop]
        uv = loop_uvs(me)
        uv[:, 0] = (cx + uv[:, 0] * self.density) / self.size
        uv[:, 1] = 1 - (cy + uv[:, 1] * self.density) / self.size
        set_loop_uvs(me, uv)

    def tile(self, chart, x=0.0, y=0.0, w=None, h=None):
        """The part of a chart from (x, y), `w` by `h`, all in Blender units."""
        d = self.density
        px, py = chart.x + int(round(x * d)), chart.y + int(round(y * d))
        pw = chart.pw - int(round(x * d)) if w is None else int(round(w * d))
        ph = chart.ph - int(round(y * d)) if h is None else int(round(h * d))
        return Tile(self, px, py, max(pw, 1), max(ph, 1))

    def paint_surfaces(self):
        """Paints the meshes whose look depends on where each point is on the body: `surface(P, N, tile info)` returns
        pictures' values for the texels it is given."""
        S = self.size
        for ob, surface in self.raster:
            pos, nor, uv = triangles(ob.data)
            tri_uv = np.stack([uv[..., 0] * S, (1 - uv[..., 1]) * S], axis=-1)
            rows, cols, P, N, TU, TV = fp.rasterize(tri_uv, pos, nor, (S, S))
            for start in range(0, len(P), 2_000_000):
                sl = slice(start, start + 2_000_000)
                out = surface(P[sl], N[sl], rows[sl], cols[sl])
                r, c = rows[sl], cols[sl]
                self.albedo[r, c] = out["albedo"]
                self.height[r, c] = out.get("height", 0.0)
                self.rough[r, c] = out.get("rough", 0.8)
                self.metal[r, c] = out.get("metal", 0.0)
                self.ao[r, c] = out.get("ao", 1.0)
                self.covered[r, c] = True
            log(f"{self.name}: painted {ob.name} over {len(P)} texels")

    def edge_distance(self, reach):
        """How far each covered texel is from the edge of its piece, in Blender units, up to `reach`."""
        steps = int(reach * self.density) + 1
        inside = self.covered.copy()
        dist = np.zeros(self.covered.shape, np.float32)
        for _ in range(steps):
            eroded = inside & np.roll(inside, 1, 0) & np.roll(inside, -1, 0) & np.roll(inside, 1, 1) & np.roll(inside, -1, 1)
            dist += inside
            inside = eroded
        return dist / self.density

    def save(self):
        d = self.density
        normal = np.zeros((self.size, self.size, 3), np.float32)
        normal[..., 2] = 1.0
        for c in self.charts:
            sl = (slice(c.y, c.y + c.ph), slice(c.x, c.x + c.pw))
            h = self.height[sl]
            if c.surface:
                # Past the edge of the piece the height carries on level, so the edge itself isn't a cliff.
                h = fp.dilate(h[..., None], self.covered[sl], 4)[..., 0]
            else:
                self.covered[sl] = True
            h = np.pad(h, 1, mode="edge")
            dx = (h[1:-1, 2:] - h[1:-1, :-2]) * d / 2
            dy = (h[2:, 1:-1] - h[:-2, 1:-1]) * d / 2
            n = np.stack([-dx, -dy, np.ones_like(dx)], axis=2)
            normal[sl] = n / np.linalg.norm(n, axis=2, keepdims=True)
        arm = np.stack([np.clip(self.ao, 0, 1), np.clip(self.rough, 0.04, 1), np.clip(self.metal, 0, 1)], axis=2)
        mask = self.covered
        names = save_set(fp.dilate(self.albedo, mask, 6), fp.dilate(normal * 0.5 + 0.5, mask, 6), fp.dilate(arm, mask, 6), f"hd_{ID}_{self.name}", HALVES)
        log(f"{self.name}: saved {names}")
        return names


def set_charts(ob, chart_of_face, local_uv):
    """Stores each face's chart and each corner's place in it on a mesh."""
    me = ob.data
    if "chart" in me.attributes:
        me.attributes.remove(me.attributes["chart"])
    me.attributes.new("chart", "INT", "FACE").data.foreach_set("value", np.asarray(chart_of_face, np.int32))
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")
    set_loop_uvs(me, local_uv)


def face_loops(me):
    """For each face its first corner and how many it has; for each corner its vertex."""
    n = len(me.polygons)
    start, total = np.zeros(n, np.int32), np.zeros(n, np.int32)
    me.polygons.foreach_get("loop_start", start)
    me.polygons.foreach_get("loop_total", total)
    vert = np.zeros(len(me.loops), np.int32)
    me.loops.foreach_get("vertex_index", vert)
    return start, total, vert


class Limb:
    """An arm or a leg as two bones end to end, to measure cloth round it: for a point, how far along the limb it is
    from the top joint (negative above it), the angle round the limb (zero toward `out`, the outside of the limb), and
    how far it is from the bone."""

    def __init__(self, top, mid, end, out):
        self.joints = [np.array(x, dtype=np.float64) for x in (top, mid, end)]
        self.out = np.array(out, dtype=np.float64)
        self.upper = np.linalg.norm(self.joints[1] - self.joints[0])
        self.length = self.upper + np.linalg.norm(self.joints[2] - self.joints[1])

    def coords(self, p, above=0.35):
        best = np.full(len(p), np.inf)
        s, theta, radius = np.zeros(len(p)), np.zeros(len(p)), np.zeros(len(p))
        for k, base in ((0, 0.0), (1, self.upper)):
            a, b = self.joints[k], self.joints[k + 1]
            axis = (b - a) / np.linalg.norm(b - a)
            # The first bone carries on above its joint (the shoulder cap, the hip); the last one past its end.
            t = np.clip((p - a) @ axis, -above if k == 0 else 0.0, np.linalg.norm(b - a) + (0.3 if k == 1 else 0.0))
            radial = p - (a + np.outer(t, axis))
            d = np.linalg.norm(radial, axis=1)
            e1 = self.out - axis * (self.out @ axis)
            e1 /= np.linalg.norm(e1)
            e2 = np.cross(axis, e1)
            nearer = d < best
            best = np.where(nearer, d, best)
            s = np.where(nearer, base + t, s)
            theta = np.where(nearer, np.arctan2(radial @ e2, radial @ e1), theta)
            radius = np.where(nearer, d, radius)
        return s, theta, radius

    def ray(self, s, theta):
        """The point of the bone `s` along the limb, and the way out from it at the angle `theta` round it."""
        k, base = (0, 0.0) if s < self.upper else (1, self.upper)
        a, b = self.joints[k], self.joints[k + 1]
        axis = (b - a) / np.linalg.norm(b - a)
        e1 = self.out - axis * (self.out @ axis)
        e1 /= np.linalg.norm(e1)
        return a + axis * (s - base), e1 * math.cos(theta) + np.cross(axis, e1) * math.sin(theta)

    def folds(self, s, theta, wavelength, phase=0.0):
        """Zig-zag fold ridges round the limb: 0 between folds, 1 on a crest."""
        wander = 1.7 * np.sin(theta + 0.6 + phase) + 0.8 * np.sin(2 * theta + 2.1 + phase)
        return np.maximum(0, np.sin(2 * np.pi * s / wavelength + wander)) ** 1.6


# MARK: the uniform

# Linear colours. The uniform is a dark navy ripstop, its body a knit of nearly the same shade; thread a little paler.
NAVY = np.array([0.0200, 0.0310, 0.0700])
TROUSERS = None           # the trousers' colour, if not the sleeves' (NAVY)
KNIT = np.array([0.0240, 0.0320, 0.0580])
DUST = np.array([0.30, 0.25, 0.19])
SLEEVE_END = -0.048       # where the sleeve stops, past the wrist along the forearm
ROLLED_END = -0.150       # and where a rolled one does
TROUSER_END = 0.205       # and the trouser leg, above the floor: inside the top of the boot
ARMHOLE = -0.028          # where the sleeve is set in, along the upper arm from the shoulder joint
SHOULDER_IN = 0.013        # how far the cap of the shoulder is taken in
SIDE_SEAM = -0.004        # the plane the front and back of the shirt are joined in


def cut(name, group, keep):
    """A copy of the body's `group` helper (None for its own skin), keeping the vertices where `keep(points)` is true,
    with the body's shape fixed in and still weighted to the rig."""
    ob = bs.extract(C.basemesh, group, name, lambda co: True)
    mask = keep(coords(ob.data))
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[w for w in bm.verts if not mask[w.index]], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    bs.keep_largest_island(ob)
    return ob


def pattern(P, base):
    """The uniform's colour at each point of the body: plain, or printed with the STYLE's camouflage."""
    return camouflage(P, base, STYLE.get("camo", ()), fp.fbm)


def trousers_colour():
    return NAVY if TROUSERS is None else TROUSERS


def limbs():
    arms = {s: Limb(bone(f"{s}Arm"), bone(f"{s}ForeArm"), bone(f"{s}Hand"), (x, 0.0, 0.9)) for s, x in (("Left", 1.0), ("Right", -1.0))}
    legs = {s: Limb(bone(f"{s}UpLeg"), bone(f"{s}Leg"), bone(f"{s}Foot"), (x, 0.0, 0.0)) for s, x in (("Left", 1.0), ("Right", -1.0))}
    return arms, legs


def in_sleeve(limb, p, left):
    """How far inside the sleeve each point is, in Blender units: positive in the sleeve, negative on the trunk, zero
    along the armhole, which runs over the shoulder square to the arm and round under the armpit."""
    s, theta, radius = limb.coords(p)
    inside = np.minimum(s - ARMHOLE, 0.105 - radius)
    return np.where((p[:, 0] > 0) == left, inside, -1.0), s, theta, radius


def tube_chart(atlas, name, limb, co, vert, faces, kind="cloth"):
    """Lays the faces of a sleeve or a trouser leg out flat: across is round the limb (cut along its inside), down is
    along it. Returns the chart and each of those faces' four corners' places in it."""
    loops = (faces[:, None] * 4 + np.arange(4)).reshape(-1)
    p = co[vert[loops]]
    s, theta, radius = limb.coords(p)
    # The limb's own girth at each height, so the cloth lies flat without stretching.
    edges = np.linspace(s.min(), s.max() + 1e-6, max(4, int((s.max() - s.min()) / 0.03)))
    girth = np.array([radius[(s >= a) & (s < b)].mean() if ((s >= a) & (s < b)).any() else np.nan for a, b in zip(edges, edges[1:])])
    centres = (edges[:-1] + edges[1:]) / 2
    ok = ~np.isnan(girth)
    r = np.interp(s, centres[ok], np.convolve(np.pad(girth[ok], 2, mode="edge"), np.ones(5) / 5, "valid"))
    theta = theta.reshape(-1, 4)
    wraps = (theta.max(axis=1) - theta.min(axis=1)) > math.pi
    theta = np.where(wraps[:, None] & (theta < 0), theta + 2 * math.pi, theta).reshape(-1)
    a, b = -theta * r, s
    a -= a.min()
    b -= b.min()
    return atlas.chart(a.max(), b.max(), name, kind), loops, np.stack([a, b], axis=1)


class Sewing:
    """Seams drawn on cloth: each is a line the cloth is folded under along and sewn down beside. Given how far each
    point is from the line and how far along it, adds the fold's thickness, the rows of stitches and the join."""

    def __init__(self, n):
        self.height, self.stitch, self.join = np.zeros(n), np.zeros(n), np.zeros(n)

    def seam(self, d, along, fold=0.0095, rows=(0.0025, 0.0078), on=1.0):
        d = np.abs(d)
        folded = smooth(fold + 0.0012, fold - 0.0004, d) * on
        row = sum(np.exp(-((d - at) / 0.0004) ** 2) for at in rows) * on
        dash = (0.5 + 0.5 * np.cos(2 * np.pi * along / 0.0027)) ** 3
        join = np.exp(-(d / 0.0007) ** 2) * on
        self.height += folded * 0.0004 - row * 0.00012 + row * dash * 0.0001 - join * 0.00035
        self.stitch = np.maximum(self.stitch, row * dash)
        self.join = np.maximum(self.join, join + 0.35 * row * (1 - dash))

    def patch(self, inside, d, along, thick=0.0003):
        """A second layer sewn on: `inside` is 1 over it, `d` how far each point is from its edge."""
        self.height += inside * thick
        self.seam(d, along, fold=0.0, rows=(0.003,), on=smooth(0.006, 0.004, np.abs(d)))


def set_shoulders(shirt, arms):
    """Weights the shirt round each shoulder so that the arm turns inside it. As fitted, half of the arm's turn reached
    in along the collarbone to the neck: with the arms hung the yoke rose into a hump, and with them raised it sank."""
    me = shirt.data
    co = coords(me)
    groups = {g.name: g for g in shirt.vertex_groups}
    for side, limb in arms.items():
        arm = groups[f"{PREFIX}{side}Arm"]
        shoulder, chest = groups[f"{PREFIX}{side}Shoulder"], groups[PREFIX + "Spine2"]
        near = np.flatnonzero(((co[:, 0] > 0) == (side == "Left")) & (np.abs(co[:, 0]) > 0.03))
        s, _, _ = limb.coords(co[near])
        joint = limb.joints[0]
        axis = (limb.joints[1] - joint) / np.linalg.norm(limb.joints[1] - joint)
        off = co[near] - joint - np.outer(s, axis)
        up = np.array([0.0, 0.0, 1.0]) - axis[2] * axis
        top = np.clip(off @ (up / np.linalg.norm(up)) / np.maximum(np.linalg.norm(off, axis=1), 1e-6), 0, 1)
        most = smooth(-0.095 + 0.04 * top, 0.048, s)
        for i, cap in zip(near, most):
            if cap >= 1:
                continue
            mix = {g.group: g.weight for g in me.vertices[int(i)].groups}
            a, total = mix.get(arm.index, 0.0), sum(mix.values())
            if total <= 0 or a <= cap * total:
                continue
            spare = a - cap * total
            i = [int(i)]
            arm.add(i, cap * total, "REPLACE")
            shoulder.add(i, mix.get(shoulder.index, 0.0) + 0.65 * spare, "REPLACE")
            chest.add(i, mix.get(chest.index, 0.0) + 0.35 * spare, "REPLACE")


def over_boots(trousers, boot_top):
    """Stands the end of each trouser leg off the boot under it all round, so that no boot top comes through the cloth.
    (The boots are still to be thickened, by up to 11 mm: `boots`.)"""
    boot = next(o for o in C.rig.children if "shoes" in o.name)
    verts = coords(boot.data)
    tree = BVHTree.FromPolygons([tuple(v) for v in verts.tolist()], [tuple(q.vertices) for q in boot.data.polygons])
    me = trousers.data
    co = coords(me).astype(np.float64)
    for left in (True, False):
        shaft = verts[((verts[:, 0] > 0) == left) & (verts[:, 2] > boot_top - 0.012)].mean(axis=0)
        for i in np.flatnonzero(((co[:, 0] > 0) == left) & (co[:, 2] < boot_top + 0.03)):
            p = co[i]
            away = np.array([p[0] - shaft[0], p[1] - shaft[1], 0.0])
            r = np.linalg.norm(away)
            away /= max(r, 1e-6)
            centre = np.array([shaft[0], shaft[1], min(p[2], boot_top - 0.002)])
            hit = tree.ray_cast(Vector((centre + away * 0.2).tolist()), Vector((-away).tolist()), 0.2)
            if hit[0] is None:
                continue
            boot_r = np.linalg.norm(np.array(hit[0])[:2] - shaft[:2])
            short = boot_r + 0.0155 - r
            if short > 0:
                co[i] += away * short * float(smooth(boot_top + 0.03, boot_top + 0.004, p[2]))
    me.vertices.foreach_set("co", co.astype(np.float32).ravel())
    me.update()


def uniform(atlas):
    """The combat shirt and trousers: the body's fitted surface, smoothed twice, hung loose with folds, cut into the
    panels a real one is sewn from, each laid out flat on its own, with seams painted where they join."""
    global TROUSER_END
    arms, legs = limbs()
    spine, neck, hips = bone("Spine"), bone("Neck"), bone("Hips")
    # The boots are as tall as the feet they were fitted to: the trouser leg always comes down over their tops.
    boot_top = float(coords(next(o for o in C.rig.children if "shoes" in o.name).data)[:, 2].max())
    TROUSER_END = min(0.205, boot_top - 0.026)
    waist = spine.z - 0.02
    crotch = min(bone("LeftUpLeg").z, bone("RightUpLeg").z) - 0.105
    X0 = lambda p: p[:, 0] > 0

    def arm_s(p):
        """How far along its arm each point is; points on the trunk say -1."""
        out = np.full(len(p), -1.0)
        for side, limb in arms.items():
            mine = (X0(p) == (side == "Left")) & (np.abs(p[:, 0]) > 0.15)
            if mine.any():
                out[mine] = limb.coords(p[mine])[0]
        return out

    rolled = STYLE.get("sleeve") == "rolled"
    sleeve_stop = arms["Left"].length + (ROLLED_END if rolled else SLEEVE_END)
    C.sleeve_stop, C.rolled = sleeve_stop, rolled
    shirt = cut("HD.shirt", "helper-tights", lambda p: (p[:, 2] > waist - 0.07) & (arm_s(p) < sleeve_stop + 0.012))
    trousers = cut("HD.trousers", "helper-tights", lambda p: (p[:, 2] < waist + 0.012) & (p[:, 2] > TROUSER_END - 0.03) & (np.abs(p[:, 0]) < 0.3))

    # Straight cuffs and hems: the cut leaves a stair-stepped edge.
    def trim(ob, snap):
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        edge = [w for w in bm.verts if w.is_boundary]
        moved = snap(np.array([w.co[:] for w in edge]))
        for w, c in zip(edge, moved):
            w.co = c
        bm.to_mesh(ob.data)
        bm.free()

    def shirt_trim(p):
        p = p.copy()
        for side, limb in arms.items():
            mine = (X0(p) == (side == "Left")) & (np.abs(p[:, 0]) > 0.3)
            if mine.any():
                s = limb.coords(p[mine])[0]
                axis = limb.joints[2] - limb.joints[1]
                p[mine] += np.outer(sleeve_stop - s, axis / np.linalg.norm(axis))
        return p

    def trouser_trim(p):
        p = p.copy()
        low = p[:, 2] < TROUSER_END + 0.04
        p[low, 2] = TROUSER_END
        high = p[:, 2] > waist - 0.03
        p[high, 2] = waist + 0.012
        return p
    trim(shirt, shirt_trim)
    trim(trousers, trouser_trim)
    bs.push_out(shirt, 0.006)
    bs.push_out(trousers, 0.006)
    for ob in (shirt, trousers):
        fp.subdivide(ob, 2)
    set_shoulders(shirt, arms)

    # Cloth hangs: loose on the limbs, folds where they bend, gathered where it is fastened.
    def shirt_hang(p, n):
        p = p.astype(np.float64)
        out = np.zeros(len(p))
        for k, (side, limb) in enumerate(arms.items()):
            mine = (X0(p) == (side == "Left")) & (np.abs(p[:, 0]) > 0.16)
            if not mine.any():
                continue
            s, theta, radius = limb.coords(p[mine])
            # Only the sleeve: the side of the chest under the arm is as near the arm as this, and is not loose.
            edge = smooth(0.16, 0.2, np.abs(p[mine][:, 0]))
            on = smooth(-0.03, 0.06, s) * smooth(0.112, 0.09, radius) * edge
            # Close on the upper arm, fuller toward the elbow, where a sleeve has to give.
            loose = (0.006 + 0.005 * smooth(limb.upper - 0.09, limb.upper + 0.02, s)) * smooth(0.0, 0.12, s) * (1 - (0.35 if rolled else 0.7) * smooth(sleeve_stop - 0.085, sleeve_stop - 0.012, s))
            # The body is built broad for a man who stands with his arms out: with them hung, the cap of the shoulder
            # stood proud of the arm like a pad. It is taken in over the top and the outside.
            outside = smooth(-0.35, 0.55, n[mine][:, 2] * 0.75 + np.abs(n[mine][:, 0]) * 0.65)
            loose = loose - SHOULDER_IN * outside * edge * smooth(-0.075, 0.015, s) * smooth(0.19, 0.07, s)
            crook = np.exp(-((s - limb.upper) / 0.055) ** 2)
            gather = np.exp(-((s - (sleeve_stop - 0.05)) / 0.05) ** 2)
            big = limb.folds(s, theta, 0.052, 1.3 * k)
            small = limb.folds(s, theta * 2, 0.021, 2.1 + k)
            out[mine] = on * (np.where(loose < 0, 0, loose) + (0.0018 + 0.0055 * crook + 0.0038 * gather) * big + 0.0011 * small * (0.35 + crook + gather)) + np.minimum(loose, 0)
        trunk = np.abs(p[:, 0]) < 0.2
        ang = np.arctan2(p[trunk, 1], p[trunk, 0])
        bunch = np.maximum(0, np.sin(2 * np.pi * p[trunk, 2] / 0.024 + 2.2 * np.sin(3 * ang))) ** 1.5
        out[trunk] += 0.003 * bunch * smooth(waist + 0.09, waist + 0.02, p[trunk, 2])
        return out.astype(np.float32)

    def leg_end(limb):
        return limb.length - (TROUSER_END - 0.075)

    def trouser_hang(p, n):
        p = p.astype(np.float64)
        out = np.zeros(len(p))
        for k, (side, limb) in enumerate(legs.items()):
            mine = X0(p) == (side == "Left")
            s, theta, _ = limb.coords(p[mine])
            end = leg_end(limb)
            hang = smooth(0.0, 0.13, s)
            knee = np.exp(-((s - limb.upper) / 0.075) ** 2)
            # Bloused over the boot: the cloth balloons a little above it and is drawn in at the top of the boot.
            blouse = np.exp(-((s - (end - 0.075)) / 0.045) ** 2)
            drawn = smooth(end - 0.035, end, s)
            hip = np.exp(-((s - 0.03) / 0.06) ** 2) * np.clip(np.cos(theta - (math.pi / 2 if side == "Left" else -math.pi / 2)), 0, 1)
            big = limb.folds(s, theta, 0.058, 0.4 + 1.6 * k)
            small = limb.folds(s, theta * 2, 0.024, 1.1 + k)
            # Cut full, as field trousers are: they stand well off the thigh and the calf, and hang in folds.
            full = smooth(0.02, 0.16, s) * (1 - drawn)
            loose = 0.0085 + 0.0075 * full + 0.005 * knee + 0.012 * blouse - 0.006 * drawn
            out[mine] = hang * (loose + (0.0030 + 0.0055 * knee + 0.0065 * blouse + 0.005 * hip) * big + 0.0018 * small * (0.6 + knee + blouse))
        return out.astype(np.float32)
    fp.displace(shirt, shirt_hang)
    fp.displace(trousers, trouser_hang)
    over_boots(trousers, boot_top)

    # Panels, each laid flat. The shirt: two sleeves, set in at the shoulder, and a front and a back joined down the
    # sides and over the shoulders. The trousers: a left and a right half, each one piece from waist to hem, joined
    # down the inside of the leg and up the middle.
    me = shirt.data
    start, total, vert = face_loops(me)
    assert (total == 4).all()
    co = coords(me)
    centre = co[vert].reshape(-1, 4, 3).mean(axis=1)
    which = np.zeros(len(total), np.int32)
    uv = np.zeros((len(vert), 2))
    taken = np.zeros(len(total), bool)
    for side, limb in arms.items():
        faces = np.flatnonzero(in_sleeve(limb, centre, side == "Left")[0] > 0)
        chart, loops, local = tube_chart(atlas, f"sleeve {side}", limb, co, vert, faces)
        which[faces], uv[loops], taken[faces] = chart.index, local, True
    y0 = float(np.median(co[np.abs(co[:, 0]) < 0.12, 1]))
    girth = float(np.hypot(co[np.abs(co[:, 0]) < 0.2, 0], co[np.abs(co[:, 0]) < 0.2, 1] - y0).mean())
    for name, front in (("shirt front", True), ("shirt back", False)):
        faces = np.flatnonzero(~taken & ((centre[:, 1] < SIDE_SEAM) == front))
        loops = (faces[:, None] * 4 + np.arange(4)).reshape(-1)
        p = co[vert[loops]]
        phi = np.arctan2(p[:, 0], -(p[:, 1] - y0)) if front else np.arctan2(-p[:, 0], p[:, 1] - y0)
        a, b = phi * girth, -p[:, 2]
        a -= a.min()
        b -= b.min()
        chart = atlas.chart(a.max(), b.max(), name, "knit")
        which[faces], uv[loops] = chart.index, np.stack([a, b], axis=1)
    set_charts(shirt, which, uv)

    me = trousers.data
    start, total, vert = face_loops(me)
    assert (total == 4).all()
    co = coords(me)
    centre = co[vert].reshape(-1, 4, 3).mean(axis=1)
    which = np.zeros(len(total), np.int32)
    uv = np.zeros((len(vert), 2))
    for side, limb in legs.items():
        faces = np.flatnonzero(X0(centre) == (side == "Left"))
        chart, loops, local = tube_chart(atlas, f"leg {side}", limb, co, vert, faces)
        which[faces], uv[loops] = chart.index, local
    set_charts(trousers, which, uv)

    def finish(P, base, wear, dust, wrinkle, rough, sew):
        """Dye, wear and dust over a base colour, then the seams."""
        dye = 0.9 + 0.2 * fp.fbm(P / 0.07, 3)
        rubbed = np.clip(wear * (0.45 + 0.9 * fp.fbm(P / 0.012, 3)), 0, 1)
        albedo = base * dye[:, None]
        # Sweat dries in tide marks and grease darkens what is handled: broad, faint stains.
        albedo *= (1 - 0.22 * smooth(0.54, 0.72, fp.fbm(P / 0.11 + 5.0, 3)))[:, None]
        # Worn cloth fades toward grey; dust settles pale and matt on top of that. Seams wear first, along their ridges.
        rubbed = np.clip(rubbed + 0.25 * sew.stitch + 0.1 * (sew.height > 0.0003), 0, 1)
        grey = albedo.mean(axis=1, keepdims=True)
        albedo = albedo + (grey * 2.6 - albedo) * (0.55 * rubbed)[:, None]
        dusty = np.clip(dust * (0.25 + 1.1 * fp.fbm(P / 0.03, 3)) - 0.12, 0, 1) * 0.34
        albedo = albedo * (1 - dusty[:, None]) + DUST * dusty[:, None]
        thread = np.clip(sew.stitch, 0, 1)[:, None] * 0.6
        albedo = albedo * (1 - thread) + (albedo * 2.0 + 0.012) * thread
        albedo *= (1 - 0.4 * np.clip(sew.join, 0, 1))[:, None]
        return {"albedo": albedo.astype(np.float32), "height": (wrinkle * 0.00038 + sew.height).astype(np.float32),
                "rough": (rough + 0.06 * dusty - 0.1 * rubbed).astype(np.float32), "ao": (1 - 0.3 * np.clip(sew.join, 0, 1)).astype(np.float32)}

    def shirt_surface(P, N, rows, cols):
        n = len(P)
        base = np.tile(KNIT, (n, 1))
        printed = pattern(P, np.tile(NAVY, (n, 1)))
        wear, dust, rough = np.zeros(n), np.zeros(n), np.full(n, 0.82)
        wrinkle = np.full(n, 0.3)
        sew = Sewing(n)
        trunk = np.ones(n, bool)
        for k, side in enumerate(("Left", "Right")):
            limb = arms[side]
            inside, s, theta, radius = in_sleeve(limb, P, side == "Left")
            sleeve = inside > 0
            trunk &= ~sleeve
            back = np.clip(np.cos(theta - (-math.pi / 2 if side == "Left" else math.pi / 2)), 0, 1)
            elbow = np.exp(-((s - limb.upper) / 0.06) ** 2) * sleeve
            wear += 0.85 * elbow * back + 0.3 * smooth(limb.upper, limb.length, s) * sleeve
            dust += 0.35 * elbow * back + 0.25 * smooth(limb.upper + 0.05, limb.length, s) * sleeve
            wrinkle = np.where(sleeve, limb.folds(s, theta * 3, 0.010, 0.3 + k) * (0.3 + elbow), wrinkle)
            base[sleeve] = printed[sleeve]
            rough[sleeve] = 0.9
            around = theta * radius
            near = np.abs(inside) < 0.03
            # The armhole, from both sides; the seam under the arm; the cuff's hem; a patch over the elbow.
            sew.seam(inside, around, on=near * ((P[:, 0] > 0) == (side == "Left")))
            sew.seam((math.pi - np.abs(theta)) * radius, s, on=sleeve * (inside > 0.012))
            sew.seam(s - (sleeve_stop - 0.026), around, fold=0.0, rows=(0.0, 0.004), on=sleeve)
            sew.height += 0.0004 * sleeve * (s > sleeve_stop - 0.026)
            oval = 1 - np.sqrt(((s - limb.upper - 0.01) / 0.095) ** 2 + (np.arccos(np.clip(back, -1, 1)) / 1.05) ** 2)
            sew.patch(smooth(-0.02, 0.02, oval) * sleeve, oval * 0.09, around + s)
        # Front to back, down the sides and over the shoulders.
        sew.seam(P[:, 1] - SIDE_SEAM, P[:, 2] + P[:, 0], on=trunk * (np.abs(P[:, 0]) > 0.075))
        return finish(P, base, wear, dust, wrinkle, rough, sew)

    def trouser_surface(P, N, rows, cols):
        n = len(P)
        base = np.tile(trousers_colour(), (n, 1))
        base = pattern(P, base) if STYLE.get("camo") and np.allclose(trousers_colour(), NAVY, atol=0.03) else base
        wear, dust, wrinkle, rough = np.zeros(n), np.zeros(n), np.zeros(n), np.full(n, 0.9)
        sew = Sewing(n)
        z = P[:, 2]
        for k, side in enumerate(("Left", "Right")):
            mine = X0(P) == (side == "Left")
            limb = legs[side]
            s, theta, radius = limb.coords(P)
            towards = math.pi / 2 if side == "Left" else -math.pi / 2
            front = np.clip(np.cos(theta - towards), 0, 1)
            knee = np.exp(-((s - limb.upper - 0.01) / 0.07) ** 2)
            seat = np.exp(-((s + 0.02) / 0.09) ** 2) * (P[:, 1] > 0.02)
            wear += mine * (0.9 * knee * front + 0.45 * seat + 0.3 * smooth(0.12, 0.3, s) * front * (1 - knee))
            dust += mine * (0.75 * smooth(0.62, 0.12, z) + 0.4 * knee * front)
            wrinkle += mine * limb.folds(s, theta * 3, 0.011, 0.7 + k) * (0.25 + knee + np.exp(-((s - 0.02) / 0.07) ** 2))
            around = theta * radius
            below = mine * (z < crotch)
            # Down the inside of the leg and down the outside.
            sew.seam((math.pi - np.abs(theta)) * radius, s, on=below)
            sew.seam(around, s, on=mine * (s > -0.085))
            # The knee: a shaped second layer, with two darts across it so that it bends.
            across = np.arctan2(np.sin(theta - towards), np.cos(theta - towards))
            panel = np.minimum(np.minimum(s - (limb.upper - 0.1), (limb.upper + 0.13) - s), (1.15 - np.abs(across)) * radius)
            sew.patch(smooth(-0.002, 0.002, panel) * mine, panel, around + s)
            for at in (-0.03, 0.045):
                sew.seam(s - (limb.upper + at), around, fold=0.0, rows=(0.0025,), on=mine * (panel > 0.006))
            # The slanted opening of the front pocket, from the waistband out to the side seam.
            slant = (s + 0.105) - 0.16 * np.clip(1 - across / (-1.1 if side == "Left" else 1.1), 0, 1)
            run = (across * (-1 if side == "Left" else 1) < 1.05) & (across * (-1 if side == "Left" else 1) > 0.0) & (s < 0.08)
            sew.seam(slant, around, fold=0.012, rows=(0.002, 0.008), on=mine * run * front)
        # Up the middle, front and back, and the fly beside it; the waistband.
        middle = z > crotch - 0.01
        sew.seam(P[:, 0], z, on=middle)
        fly = (P[:, 1] < 0) & (z > waist - 0.17)
        sew.seam(np.hypot(np.maximum(P[:, 0] - 0.0, 0) - 0.034, np.minimum(z - (waist - 0.14), 0)) if False else (P[:, 0] - 0.034), z,
                 fold=0.0, rows=(0.0,), on=fly * (z > waist - 0.145) * (P[:, 0] > 0))
        band = waist + 0.012 - 0.042
        sew.seam(z - band, P[:, 0] + P[:, 1], fold=0.0, rows=(0.002, 0.0), on=1.0)
        sew.height += 0.0005 * (z > band)
        return finish(P, base, wear, dust, wrinkle, rough, sew)
    atlas.raster.append((shirt, shirt_surface))
    atlas.raster.append((trousers, trouser_surface))
    part(shirt, "uniform")
    part(trousers, "uniform")
    return shirt, trousers


def finish_cloth(atlas):
    """The weave over every panel of cloth. The sleeves and trousers are ripstop: a fine plain weave with a heavier
    thread every 6 mm each way standing proud of it. The shirt's body is a knit, in fine ribs."""
    for c in atlas.charts:
        if c.kind not in ("cloth", "knit"):
            continue
        t = atlas.tile(c)
        inside = t.covered
        if c.kind == "knit":
            rib = np.sin(2 * np.pi * t.X / 0.0017)
            loops = t.noise(0.0006, stretch=0.4)
            t.height[:] += (rib * 0.00004 + loops * 0.00002) * inside
            t.albedo[:] *= (1 + 0.05 * rib + 0.05 * loops)[..., None]
            continue
        period = 0.006
        grid = np.maximum(np.exp(-(((t.X / period + 0.5) % 1.0 - 0.5) * period / 0.00045) ** 2),
                          np.exp(-(((t.Y / period + 0.5) % 1.0 - 0.5) * period / 0.00045) ** 2))
        fine = t.rng.standard_normal((t.h, t.w)).astype(np.float32)
        thread = t.noise(0.0007, stretch=0.25) * 0.5 + t.noise(0.0007, stretch=4.0) * 0.5
        t.height[:] += (grid * 0.00006 + fine * 0.000012 + thread * 0.00002) * inside
        t.albedo[:] *= (1 + 0.05 * thread + 0.035 * fine - 0.05 * grid)[..., None]


# MARK: gloves and boots

GLOVE_START = -0.072      # where the glove's gauntlet ends, past the wrist along the forearm: under the sleeve
LEATHER = np.array([0.0150, 0.0140, 0.0135])
BOOT_NYLON = np.array([0.0210, 0.0215, 0.0235])
RUBBER = np.array([0.0300, 0.0295, 0.0290])


def island_charts(atlas, ob, kind, name):
    """Gives a mesh that already has UVs its charts: each piece of its own layout becomes one, scaled to the size it is
    on the body. Returns nothing; the mesh's faces and corners are marked for `Atlas.lay`."""
    me = ob.data
    uv = loop_uvs(me)
    start, total, vert = face_loops(me)
    co = coords(me)
    which = np.zeros(len(total), np.int32)
    local = np.zeros_like(uv)
    face_of_loop = np.repeat(np.arange(len(total)), total)
    pos, _, tuv = triangles(me)
    for k, loops in enumerate(sorted(fp.uv_islands(me, uv.astype(np.float32)), key=len, reverse=True)):
        faces = np.unique(face_of_loop[loops])
        lo, hi = uv[loops].min(axis=0), uv[loops].max(axis=0)
        # How big it really is against how big it is drawn: from the triangles inside its part of the layout.
        mid = tuv.mean(axis=1)
        mine = (mid[:, 0] >= lo[0]) & (mid[:, 0] <= hi[0]) & (mid[:, 1] >= lo[1]) & (mid[:, 1] <= hi[1])
        real = 0.5 * np.linalg.norm(np.cross(pos[mine, 1] - pos[mine, 0], pos[mine, 2] - pos[mine, 0]), axis=1).sum()
        drawn = 0.5 * np.abs(np.cross(tuv[mine, 1] - tuv[mine, 0], tuv[mine, 2] - tuv[mine, 0])).sum()
        scale = math.sqrt(real / max(drawn, 1e-12))
        local[loops, 0] = (uv[loops, 0] - lo[0]) * scale
        local[loops, 1] = (hi[1] - uv[loops, 1]) * scale
        chart = atlas.chart((hi[0] - lo[0]) * scale, (hi[1] - lo[1]) * scale, f"{name} {k}", kind)
        which[faces] = chart.index
    set_charts(ob, which, local)


def gloves(atlas):
    """Tactical gloves: the hands' own surface pushed out, padded over the knuckles and fingers, with a knit back, a
    leather palm and fingertips, seams and stitching painted on them (as on the first-person arms)."""
    hands = [fp.Hand(C.rig, "Left"), fp.Hand(C.rig, "Right")]
    by_side = {h.side: h for h in hands}

    def keep(co, bone_name):
        side = "Left" if co.x > 0 else "Right"
        if not bone_name.startswith(side):
            return False
        rest = bone_name[len(side):]
        h = by_side[side]
        past = float(np.dot(np.array(co) - h.wrist, h.forearm))
        return (rest.startswith("Hand") or rest == "ForeArm") and past > GLOVE_START
    ob = fp.cut(C.basemesh, None, "HD.gloves", keep)
    fp.drop_fragments(ob)

    def straight_end(co):
        h = by_side["Left" if co.x > 0 else "Right"]
        past = float(np.dot(np.array(co) - h.wrist, h.forearm))
        if abs(past - GLOVE_START) < 0.03:
            co += Vector(h.forearm) * (GLOVE_START - past)
        return co
    bs.snap_edges(ob, straight_end)
    bs.push_out(ob, 0.0024)
    fp.subdivide(ob, 1)
    island_charts(atlas, ob, "glove", "glove")
    colours = fp.GLOVES[V["id"]] if V["id"] in fp.GLOVES else fp.GLOVES[ID]

    def surface(P, N, rows, cols):
        albedo, rough, ao, height = np.zeros((len(P), 3)), np.zeros(len(P)), np.ones(len(P)), np.zeros(len(P))
        for h in hands:
            mine = (P[:, 0] > 0) == (h.side == "Left")
            if mine.any():
                albedo[mine], rough[mine], ao[mine], height[mine] = fp.glove_surface(h, colours, P[mine], N[mine])
        return {"albedo": albedo.astype(np.float32), "rough": rough.astype(np.float32), "ao": ao.astype(np.float32), "height": height.astype(np.float32)}
    atlas.raster.append((ob, surface))

    def shape():
        def coarse(p, n):
            out = np.zeros(len(p))
            for h in hands:
                mine = (p[:, 0] > 0) == (h.side == "Left")
                out[mine] = fp.glove_coarse(h, p[mine].astype(np.float64), n[mine].astype(np.float64))
            return out.astype(np.float32)
        fp.displace(ob, coarse)
    # Painted where the hand's own surface is, then padded out.
    C.after_paint.append(shape)
    return part(ob, "uniform")


def bare_arms(hands):
    """The skin of the forearms below rolled sleeves, and of the hands on whoever wears no gloves, in the body's own
    layout and skin."""
    by_side = {h.side: h for h in hands}
    arms, _ = limbs()
    gloved = V["id"] in fp.GLOVES

    def keep(co, bone_name):
        side = "Left" if co.x > 0 else "Right"
        if not bone_name.startswith(side):
            return False
        rest = bone_name[len(side):]
        h = by_side[side]
        past = float(np.dot(np.array(co) - h.wrist, h.forearm))
        from_ = (ROLLED_END if C.rolled else SLEEVE_END) - 0.035
        return (rest.startswith("Hand") or rest == "ForeArm") and past > from_ and (not gloved or past < GLOVE_START + 0.02)
    ob = fp.cut(C.basemesh, None, "HD.arms", keep)
    fp.drop_fragments(ob)
    fp.subdivide(ob, 1)
    return part(ob, "arms")


def boots(atlas):
    """Lace-up boots on MakeHuman's ankle boot: a leather toe and heel, nylon sides, a padded collar, a lugged rubber
    sole, and laces through eyelets up the front, all painted from where each point is on the foot."""
    ob = next(o for o in C.rig.children if "shoes" in o.name)
    for m in list(ob.modifiers):
        if m.type != "ARMATURE":
            ob.modifiers.remove(m)
    ob.data.materials.clear()
    fp.subdivide(ob, 1)
    feet = {}
    for side in ("Left", "Right"):
        ankle, toe = np.array(bone(f"{side}Foot")), np.array(bone(f"{side}ToeBase"))
        ahead = (toe - ankle) * np.array([1.0, 1.0, 0.0])
        ahead /= np.linalg.norm(ahead)
        feet[side] = (ankle, ahead, np.cross(ahead, [0.0, 0.0, 1.0]) * (1.0 if side == "Right" else -1.0))
    floor = coords(ob.data)[:, 2].min()

    def foot(P):
        """Each point on its own foot: how far out to the side of the ankle, how far ahead of it, how high off the sole."""
        side_of = P[:, 0] > 0
        out, ahead, high = np.zeros(len(P)), np.zeros(len(P)), P[:, 2] - floor
        for side, (ankle, fwd, lateral) in feet.items():
            mine = side_of == (side == "Left")
            rel = P[mine] - ankle
            out[mine], ahead[mine] = rel @ lateral, rel @ fwd
        return out, ahead, high

    def swell(p, n):
        # A thicker sole, standing out past the upper, and a shaft with room for the trouser leg tucked into it.
        out, ahead, high = foot(p.astype(np.float64))
        return (0.004 * smooth(0.03, 0.018, high) + 0.007 * smooth(0.11, 0.17, high) + 0.004 * np.exp(-((high - 0.215) / 0.012) ** 2)).astype(np.float32)
    fp.displace(ob, swell)
    island_charts(atlas, ob, "boot", "boot")

    def surface(P, N, rows, cols):
        out, ahead, high = foot(P)
        n = len(P)
        up = N[:, 2]
        # What each part is made of: 0 leather, 1 nylon, 2 rubber.
        sole = smooth(0.031, 0.027, high)
        welt = np.exp(-((high - 0.031) / 0.0035) ** 2)
        toe = smooth(0.115, 0.125, ahead) * (1 - sole)
        heel = smooth(-0.018, -0.03, ahead) * smooth(0.105, 0.095, high) * (1 - sole)
        collar = smooth(0.2, 0.207, high)
        # The front, from the toe cap up over the instep to the top: how far along it, and how far across.
        along = np.where(ahead > 0.04, 0.125 - ahead, 0.085 + (high - 0.105))
        facing = np.where(ahead > 0.04, up, -(N @ np.array([0.0, 1.0, 0.0])) * 0 + smooth(0.2, 0.6, np.sum(N * np.stack([feet["Left"][1]] * n), axis=1)))
        throat = smooth(0.027, 0.023, np.abs(out + 0.004)) * smooth(0.0, 0.006, along) * (1 - collar) * (1 - sole) * (facing > 0.3)
        stay = (smooth(0.04, 0.036, np.abs(out + 0.004)) - smooth(0.027, 0.023, np.abs(out + 0.004))) * smooth(0.0, 0.006, along) * (1 - collar) * (1 - sole) * (facing > 0.3)
        back = smooth(-0.03, -0.045, ahead) * smooth(0.02, 0.01, np.abs(out)) * (1 - sole)
        leather = np.clip(toe + heel + stay + back, 0, 1)
        albedo = np.tile(BOOT_NYLON, (n, 1))
        rough = np.full(n, 0.86)
        height = np.zeros(n)
        grain = fp.fbm(P / 0.0012, 3) - 0.5
        weave_ = np.sin(2 * np.pi * (P[:, 2] + out) / 0.0016) * np.sin(2 * np.pi * (ahead - out) / 0.0016)
        height += (1 - leather) * weave_ * 0.00004 + leather * grain * 0.00008
        albedo = albedo * (1 - leather[:, None]) + LEATHER * leather[:, None]
        albedo *= (1 + 0.06 * weave_ * (1 - leather) + 0.1 * grain * leather)[:, None]
        rough = rough * (1 - leather) + 0.5 * leather
        height += leather * 0.0006 + collar * 0.0012
        # Stitching round every piece of leather.
        for piece in (toe, heel, stay, back):
            edge = piece * (1 - piece) * 4
            stitch = edge * (0.5 + 0.5 * np.cos(2 * np.pi * (ahead + high + out) / 0.0028)) ** 3
            albedo = albedo * (1 - 0.5 * stitch[:, None]) + (albedo * 2 + 0.02) * 0.5 * stitch[:, None]
            height -= edge * 0.00012
        # The tongue under the laces, the eyelets down each side of it, and the laces crossing between them.
        pitch = 0.0165
        tongue = throat
        albedo = albedo * (1 - tongue[:, None]) + BOOT_NYLON * 0.75 * tongue[:, None]
        height -= tongue * 0.0012
        k = along / pitch
        across = (out + 0.004) / 0.0255
        eyelet = np.exp(-(((np.abs(across) - 1.08) * 0.0255) ** 2 + ((k - np.round(k)) * pitch) ** 2) / 0.0000055) * smooth(0.0, 0.006, along) * (1 - collar) * (1 - sole) * (facing > 0.3)
        hole = np.exp(-(((np.abs(across) - 1.08) * 0.0255) ** 2 + ((k - np.round(k)) * pitch) ** 2) / 0.0000012)
        albedo = albedo * (1 - eyelet[:, None]) + np.array([0.18, 0.18, 0.19]) * eyelet[:, None]
        metal = np.clip(eyelet - hole, 0, 1)
        rough = rough * (1 - eyelet) + 0.35 * eyelet
        height += eyelet * 0.0006 - hole * 0.0008 * eyelet
        zig = 1 - 2 * np.abs(k % 1.0 - 0.5) * 2
        lace = np.maximum(np.exp(-(((across - zig) * 0.0255) / 0.0017) ** 2), np.exp(-(((across + zig) * 0.0255) / 0.0017) ** 2)) * tongue * (np.abs(across) < 1.1)
        braid = np.sin(2 * np.pi * (along + out) / 0.0016)
        albedo = albedo * (1 - lace[:, None]) + np.array([0.022, 0.022, 0.024]) * (1 + 0.25 * braid)[:, None] * lace[:, None]
        height += lace * 0.0022
        rough = rough * (1 - lace) + 0.8 * lace
        # The sole: rubber, a welt where the upper meets it, lugs on its edge and underneath.
        albedo = albedo * (1 - sole[:, None]) + RUBBER * sole[:, None]
        rough = rough * (1 - sole) + 0.92 * sole
        lug = smooth(0.2, -0.2, np.sin(2 * np.pi * ahead / 0.017)) * sole * (smooth(0.016, 0.012, high) + (up < -0.5))
        height += sole * 0.0008 - lug * 0.0028 - welt * 0.0005
        ao = 1 - 0.5 * lug - 0.35 * welt - 0.3 * tongue * (1 - lace)
        # Dust, thickest low down and on the toe.
        dusty = np.clip((smooth(0.14, 0.0, high) * 0.6 + toe * 0.25) * (0.3 + 1.1 * fp.fbm(P / 0.02, 3)) - 0.1, 0, 1) * 0.45
        albedo = albedo * (1 - dusty[:, None]) + DUST * dusty[:, None]
        rough = np.clip(rough + 0.2 * dusty, 0.05, 1)
        return {"albedo": albedo.astype(np.float32), "rough": rough.astype(np.float32), "ao": np.clip(ao, 0.3, 1).astype(np.float32),
                "height": height.astype(np.float32), "metal": metal.astype(np.float32)}
    atlas.raster.append((ob, surface))
    return part(ob, "boots")


# MARK: what gear is made of

FONT = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110", "C": "01110 10001 10000 10000 10000 10001 01110",
    "D": "11110 10001 10001 10001 10001 10001 11110", "E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
    "G": "01110 10001 10000 10111 10001 10001 01111", "H": "10001 10001 10001 11111 10001 10001 10001", "I": "01110 00100 00100 00100 00100 00100 01110",
    "J": "00111 00010 00010 00010 00010 10010 01100", "K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 10101 10011 10001 10001 10001", "O": "01110 10001 10001 10001 10001 10001 01110",
    "P": "11110 10001 10001 11110 10000 10000 10000", "Q": "01110 10001 10001 10001 10101 10010 01101", "R": "11110 10001 10001 11110 10100 10010 10001",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100", "U": "10001 10001 10001 10001 10001 10001 01110",
    "V": "10001 10001 10001 10001 10001 01010 00100", "W": "10001 10001 10001 10101 10101 11011 10001", "X": "10001 10001 01010 00100 01010 10001 10001",
    "Y": "10001 10001 01010 00100 00100 00100 00100", "Z": "11111 00001 00010 00100 01000 10000 11111",
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110", "2": "01110 10001 00001 00010 00100 01000 11111",
    "3": "11110 00001 00001 01110 00001 00001 11110", "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000", "8": "01110 10001 10001 01110 10001 10001 01110",
    "9": "01110 10001 10001 01111 00001 00010 01100", " ": "00000 00000 00000 00000 00000 00000 00000", "-": "00000 00000 00000 11111 00000 00000 00000",
    "+": "00000 00100 00100 11111 00100 00100 00000", ".": "00000 00000 00000 00000 00000 01100 01100", "/": "00001 00001 00010 00100 01000 10000 10000",
}


def lettering(text, height, width):
    """Block letters filling a picture `height` by `width` texels: 1 on a letter, 0 off it, soft at the edges."""
    rows = [[] for _ in range(7)]
    for ch in text.upper():
        glyph = FONT.get(ch, FONT[" "]).split()
        for r in range(7):
            rows[r] += [float(c) for c in glyph[r]] + [0.0]
    bitmap = np.array(rows, np.float32)[:, :-1]
    big = upscale(np.repeat(np.repeat(bitmap, 4, axis=0), 4, axis=1)[..., None], height, width)[..., 0]
    return smooth(0.35, 0.65, big).astype(np.float32)


def edge_of(t):
    """How far each texel of a tile is from the tile's nearest edge, in Blender units."""
    return np.minimum(np.minimum(t.X, t.w / t.d - t.X), np.minimum(t.Y, t.h / t.d - t.Y))


def weave(t, pitch=0.0012):
    """A coarse plain weave, as nylon pack cloth has: height in Blender units and a shade to multiply colour by. The
    threads are a whole number of texels across, or they would beat against the texels in bands."""
    n = max(3, int(round(pitch * t.d)))
    j, i = np.meshgrid(np.arange(t.w), np.arange(t.h))
    over = np.sin(2 * np.pi * j / n) * np.sin(2 * np.pi * i / n)
    fibre = t.rng.standard_normal((t.h, t.w)).astype(np.float32)
    return over * 0.00005 + fibre * 0.000014, 1 + 0.07 * over + 0.045 * fibre


def stitches(t, d, along, at, pitch=0.0028):
    """A row of stitches `at` Blender units from a line, where `d` is how far each texel is from it and `along` how far
    along it: sunk a little into the cloth, the thread standing out of it."""
    row = np.exp(-((d - at) / 0.0004) ** 2)
    dash = (0.5 + 0.5 * np.cos(2 * np.pi * along / pitch)) ** 3
    t.height[:] += row * (dash * 0.0001 - 0.00012)
    thread = np.clip(row * dash, 0, 1)[..., None] * 0.55
    t.albedo[:] = t.albedo * (1 - thread) + (t.albedo * 1.9 + 0.01) * thread
    t.ao[:] *= 1 - 0.25 * row * (1 - dash)


def worn(t, amount, edge=None):
    """Use: the colour rubbed pale along edges and in scuffs, and dust lying in the weave."""
    if amount <= 0:
        return
    edge = edge_of(t) if edge is None else edge
    rub = smooth(0.004, 0.0, edge) * (0.35 + 0.5 * np.clip(t.noise(0.005), -0.5, 1))
    scuff = np.clip(t.noise(0.005, stretch=4.0) - 2.3, 0, 1) * 0.8
    k = np.clip((rub + scuff) * amount, 0, 0.5)[..., None]
    grey = t.albedo.mean(axis=2, keepdims=True)
    t.albedo[:] = t.albedo + (grey * 2.4 + 0.01 - t.albedo) * k
    dusty = np.clip(t.noise(0.05) * 0.4 + 0.1, 0, 1)[..., None] * 0.045 * amount
    t.albedo[:] = t.albedo * (1 - dusty) + DUST.astype(np.float32) * dusty
    t.rough[:] = np.clip(t.rough - 0.08 * k[..., 0] + 0.05 * dusty[..., 0], 0.05, 1)


def paint_fabric(t, colour, binding=0.007, hem=0.004, wear=0.6, rough=0.86, velcro=(), rows=(), zips=(), print_=False):
    """Nylon pack cloth. `binding` is the width of the tape folded round its edge and sewn down (0 for none, when
    `hem` is how far in from a plain edge its row of stitches runs). `velcro` is a list of loop-tape rectangles
    (x, y, w, h); `rows` a list of (y, height) bands of webbing sewn across it; `zips` a list of (x, y, length) coil
    zips running across it. Negative x or y count from the right or the bottom."""
    wide, high = t.w / t.d, t.h / t.d
    velcro = [((x if x >= 0 else wide + x), (y if y >= 0 else high + y), w, hh) for x, y, w, hh in velcro]
    zips = [((x if x >= 0 else wide + x), (y if y >= 0 else high + y), length) for x, y, length in zips]
    h, shade = weave(t)
    ground = np.asarray(colour, np.float32)
    if print_:
        place = np.stack([t.X.ravel() + 3.1, np.full(t.X.size, 0.37), t.Y.ravel() + 1.7], axis=1).astype(np.float64)
        ground = pattern(place, np.tile(np.asarray(colour, np.float64), (t.X.size, 1))).reshape(t.X.shape + (3,)).astype(np.float32)
    t.albedo[:] = ground * (shade * (1 + 0.05 * t.noise(0.05)))[..., None]
    t.height[:] = h
    t.rough[:] = rough
    t.metal[:] = 0
    t.ao[:] = 1
    edge = edge_of(t)
    along = np.where(np.minimum(t.X, t.w / t.d - t.X) < np.minimum(t.Y, t.h / t.d - t.Y), t.Y, t.X)
    for y, height in rows:
        band = smooth(0.0, 0.0012, np.minimum(t.Y - y, y + height - t.Y))
        tack = np.exp(-((((t.X / 0.038) % 1.0) - 0.5) * 0.038 / 0.0016) ** 2)
        arch = np.sin(np.pi * ((t.X / 0.038 + 0.5) % 1.0)) ** 2
        t.height[:] += band * (0.0009 + 0.0007 * arch - 0.0006 * tack)
        ribs = np.sin(2 * np.pi * t.X / (3.0 / t.d))
        t.albedo[:] *= (1 + band * (0.1 + 0.05 * ribs - 0.3 * tack))[..., None]
        t.rough[:] -= 0.12 * band
        under = np.exp(-((t.Y - (y + height + 0.0015)) / 0.002) ** 2) + np.exp(-((t.Y - (y - 0.0015)) / 0.002) ** 2)
        t.ao[:] *= 1 - 0.35 * under * (1 - band)
    for x, y, w, hh in velcro:
        inside = smooth(0.0, 0.001, np.minimum(np.minimum(t.X - x, x + w - t.X), np.minimum(t.Y - y, y + hh - t.Y)))
        fuzz = t.rng.standard_normal((t.h, t.w)).astype(np.float32)
        t.height[:] += inside * (0.0007 + fuzz * 0.00009)
        t.albedo[:] = t.albedo * (1 - inside[..., None]) + np.asarray(colour, np.float32) * 1.25 * (1 + 0.16 * fuzz)[..., None] * inside[..., None]
        t.rough[:] = t.rough * (1 - inside) + 0.97 * inside
        ring = np.exp(-((np.minimum(np.minimum(t.X - x, x + w - t.X), np.minimum(t.Y - y, y + hh - t.Y)) - 0.0018) / 0.0005) ** 2)
        t.albedo[:] *= (1 - 0.3 * ring)[..., None]
    for x, y, length in zips:
        on = smooth(0.0, 0.002, np.minimum(t.X - x, x + length - t.X))
        tape = np.exp(-((t.Y - y) / 0.0085) ** 4) * on
        teeth = np.exp(-((t.Y - y) / 0.0022) ** 2) * on
        coil = 0.5 + 0.5 * np.sin(2 * np.pi * t.X / (4.0 / t.d))
        t.height[:] += tape * 0.0003 + teeth * (0.0005 + coil * 0.0003)
        t.albedo[:] *= (1 - 0.18 * tape - teeth * (0.35 - 0.3 * coil))[..., None]
        t.rough[:] -= teeth * 0.3
        for at in (-0.0068, 0.0068):
            stitches(t, np.abs(t.Y - y - at) + (1 - on) * 1.0, t.X, 0.0)
    if binding > 0:
        tape = smooth(binding + 0.0006, binding - 0.0002, edge)
        ribs = np.sin(2 * np.pi * along / (3.0 / t.d))
        t.height[:] += tape * (0.00045 + ribs * 0.00003)
        t.albedo[:] *= (1 - tape * (0.14 - 0.04 * ribs))[..., None]
        t.rough[:] -= 0.14 * tape
        stitches(t, edge, along, binding - 0.0016)
        t.ao[:] *= 1 - 0.3 * np.exp(-((edge - binding - 0.0008) / 0.0008) ** 2)
    elif hem > 0:
        stitches(t, edge, along, hem)
    worn(t, wear, edge)


def paint_webbing(t, colour, wear=0.5, tack=0.038):
    """A length of nylon webbing running along the tile: ribbed across, a selvage each side, sewn down every `tack`
    with a block of zig-zag (which is where a strip of it dips to touch the cloth under it)."""
    ribs = np.sin(2 * np.pi * t.X / (3.0 / t.d))
    twill = np.sin(2 * np.pi * (t.X + t.Y) / (4.0 / t.d))
    wide = t.h / t.d
    selvage = smooth(0.0016, 0.0006, np.minimum(t.Y, wide - t.Y))
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.07 * ribs + 0.035 * twill - 0.12 * selvage + 0.04 * t.noise(0.02))[..., None]
    t.height[:] = ribs * 0.00004 + selvage * 0.00008
    t.rough[:] = 0.7
    t.metal[:] = 0
    t.ao[:] = 1
    if tack:
        near = (((t.X / tack) + 0.5) % 1.0 - 0.5) * tack
        block = smooth(0.0026, 0.0018, np.abs(near))
        zig = np.abs(((t.Y / 0.0024) % 1.0) - 0.5) * 2
        thread = block * np.exp(-((near / 0.0018 - (zig - 0.5) * 1.6)) ** 2 * 3.0)
        t.height[:] += thread * 0.00012 - block * 0.00006
        t.albedo[:] = t.albedo * (1 - 0.5 * thread[..., None]) + (t.albedo * 1.8 + 0.01) * 0.5 * thread[..., None]
        t.ao[:] *= 1 - 0.2 * block
    worn(t, wear)


def paint_polymer(t, colour, rough=0.5, grain=1.0, wear=0.5, ribs=0.0, lines=()):
    """Moulded plastic: a fine pebbled grain, glossier where it has been handled. `ribs` is the pitch of grip ribs
    across it (0 for none); `lines` are (x, y, w, h) panel lines moulded in."""
    pebble = t.noise(0.0005)
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.04 * pebble + 0.03 * t.noise(0.03))[..., None]
    t.height[:] = pebble * 0.000012 * grain
    t.rough[:] = rough + 0.04 * pebble
    t.metal[:] = 0
    t.ao[:] = 1
    if ribs:
        r = np.cos(2 * np.pi * t.Y / ribs)
        t.height[:] += smooth(-0.2, 0.6, r) * 0.0006
        t.ao[:] *= 1 - 0.25 * smooth(0.2, -0.8, r)
    for x, y, w, hh in lines:
        d = np.abs(np.minimum(np.minimum(t.X - x, x + w - t.X), np.minimum(t.Y - y, y + hh - t.Y)))
        groove = np.exp(-(d / 0.0005) ** 2)
        t.height[:] -= groove * 0.0004
        t.ao[:] *= 1 - 0.5 * groove
        t.albedo[:] *= (1 - 0.3 * groove)[..., None]
    edge = edge_of(t)
    rubbed = np.clip(smooth(0.004, 0.0, edge) * (0.5 + t.noise(0.004)) + np.clip(t.noise(0.01, stretch=4.0) - 1.7, 0, 1), 0, 1) * wear
    t.albedo[:] *= (1 + 0.9 * rubbed)[..., None]
    t.rough[:] = np.clip(t.rough - 0.2 * rubbed, 0.08, 1)


def paint_metal(t, colour, rough=0.38, wear=0.5, finish=None):
    """Metal: `finish` is a coat over it (black oxide, paint), worn back to the bare `colour` along the edges."""
    brushed = t.noise(0.0006, stretch=14.0)
    bare = np.asarray(colour, np.float32)
    t.albedo[:] = bare * (1 + 0.06 * brushed)[..., None]
    t.height[:] = brushed * 0.000006
    t.rough[:] = rough + 0.05 * brushed
    t.metal[:] = 1
    t.ao[:] = 1
    if finish is not None:
        edge = edge_of(t)
        gone = np.clip(smooth(0.0035, 0.0, edge) * (0.4 + t.noise(0.003)) + np.clip(t.noise(0.006, stretch=3.0) - 1.5, 0, 1), 0, 1) * wear
        coat = (1 - gone)[..., None]
        t.albedo[:] = t.albedo * (1 - coat) + np.asarray(finish, np.float32) * (1 + 0.05 * t.noise(0.01))[..., None] * coat
        t.metal[:] = gone
        t.rough[:] = t.rough * gone + 0.62 * (1 - gone)


def paint_rubber(t, colour, rough=0.9, tread=0.0):
    grain = t.noise(0.0007)
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.05 * grain + 0.05 * t.noise(0.02))[..., None]
    t.height[:] = grain * 0.00002
    t.rough[:] = rough
    t.metal[:] = 0
    t.ao[:] = 1
    if tread:
        lug = np.minimum(np.abs(((t.X / tread) % 1.0) - 0.5), np.abs((((t.Y + 0.4 * tread * np.sin(2 * np.pi * t.X / (2 * tread))) / tread) % 1.0) - 0.5)) * 2
        gap = smooth(0.35, 0.15, lug)
        t.height[:] -= gap * 0.004
        t.ao[:] *= 1 - 0.6 * gap
        t.albedo[:] = t.albedo * (1 - 0.35 * gap[..., None]) + DUST.astype(np.float32) * 0.5 * 0.35 * gap[..., None]


def paint_leather(t, colour, rough=0.55, wear=0.5):
    grain = np.clip(t.noise(0.0009) + 0.5 * t.noise(0.0004), -2, 2)
    crease = np.clip(1 - np.abs(t.noise(0.012, stretch=2.5)), 0, 1) ** 6
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.07 * grain - 0.25 * crease + 0.06 * t.noise(0.03))[..., None]
    t.height[:] = grain * 0.00004 - crease * 0.00025
    t.rough[:] = rough + 0.06 * grain
    t.metal[:] = 0
    t.ao[:] = 1 - 0.25 * crease
    worn(t, wear * 0.7)


def paint_elastic(t, colour):
    """Elastic or shock cord: fine ribs along its length, a tracer thread through it."""
    ribs = np.sin(2 * np.pi * t.Y / (3.0 / t.d))
    tracer = smooth(0.6, 0.9, np.sin(2 * np.pi * (t.X * 3 + t.Y) / 0.012))
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.1 * ribs)[..., None] * (1 + 0.8 * tracer)[..., None]
    t.height[:] = ribs * 0.00008
    t.rough[:] = 0.75
    t.metal[:] = 0
    t.ao[:] = 1


def paint_glass(t, colour, rough=0.08):
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.03 * t.noise(0.02))[..., None]
    t.height[:] = 0
    t.rough[:] = rough + np.clip(t.noise(0.004, stretch=6.0) - 1.6, 0, 1) * 0.3
    t.metal[:] = 0
    t.ao[:] = 1


def paint_patch(t, text, ground, thread, border=None, lines=1):
    """An embroidered patch: a twill ground, letters in raised satin stitch, a rolled border."""
    twill = np.sin(2 * np.pi * (t.X - t.Y) / (4.0 / t.d))
    t.albedo[:] = np.asarray(ground, np.float32) * (1 + 0.07 * twill + 0.03 * t.noise(0.01))[..., None]
    t.height[:] = twill * 0.00004
    t.rough[:] = 0.82
    t.metal[:] = 0
    t.ao[:] = 1
    edge = edge_of(t)
    rim = smooth(0.0022, 0.0012, edge)
    stitch = np.sin(2 * np.pi * np.where(np.minimum(t.X, t.w / t.d - t.X) < np.minimum(t.Y, t.h / t.d - t.Y), t.Y, t.X) / (3.0 / t.d))
    colour = np.asarray(border if border is not None else thread, np.float32)
    t.albedo[:] = t.albedo * (1 - rim[..., None]) + colour * (1 + 0.12 * stitch)[..., None] * rim[..., None]
    t.height[:] += rim * (0.0005 + stitch * 0.00005)
    words = text.split("|")
    margin = int(0.0042 * t.d)
    slot = (t.h - 2 * margin) // len(words)
    for k, word in enumerate(words):
        hh = int(slot * 0.82)
        ww = min(t.w - 2 * margin, int(hh * (len(word) * 6 - 1) / 7 * 0.92))
        y0 = margin + k * slot + (slot - hh) // 2
        x0 = (t.w - ww) // 2
        if hh < 5 or ww < 5:
            continue
        m = lettering(word, hh, ww)
        satin = np.sin(2 * np.pi * np.arange(ww) / 3.0)[None, :]
        sl = (slice(y0, y0 + hh), slice(x0, x0 + ww))
        t.albedo[sl] = t.albedo[sl] * (1 - m[..., None]) + np.asarray(thread, np.float32) * (1 + 0.12 * satin)[..., None] * m[..., None]
        t.height[sl] += m * (0.00035 + satin * 0.00004)
        t.rough[sl] -= 0.12 * m


# MARK: building gear

# Linear colours of the kit: nylon pack cloth, the webbing sewn to it, moulded plastic, and bare and blacked metal.
CORDURA = np.array([0.0190, 0.0225, 0.0320])
WEBBING = np.array([0.0250, 0.0290, 0.0400])
PLASTIC = np.array([0.0330, 0.0335, 0.0350])   # nothing real is much darker than 3%
STEEL = np.array([0.55, 0.56, 0.58])
FIRST_AID = np.array([0.022, 0.150, 0.066])    # the green of a first-aid sign, its cross white
RIGID = {"Spine2": 0.7, "Spine1": 0.3}


class Gear:
    """One object of gear built up from pieces. Every face is in a chart of the gear atlas, its UVs in that chart's
    own units until the atlas is packed (`Atlas.lay`)."""

    def __init__(self, atlas, name, material, weights, detail=0):
        self.atlas, self.name, self.material, self.weights, self.detail = atlas, name, material, weights, detail
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.ch = self.bm.faces.layers.int.new("chart")

    def face(self, verts, chart, uvs, flip=False):
        if flip:
            verts, uvs = verts[::-1], uvs[::-1]
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        f[self.ch] = chart.index
        for loop, uv in zip(f.loops, uvs):
            loop[self.uv].uv = uv
        f.smooth = True
        return f

    def painted(self, w, h, paint, params, name=""):
        chart = self.atlas.chart(w, h, name or self.name, "panel")
        self.atlas.stamps.append((chart, paint, params))
        return chart

    def slab(self, P, N, thick, paint=None, chart=None, round_=0.004, side=None, bulge=None, rim=3, sink=0.0015, outward=None, **params):
        """A padded panel lying on a surface. `P` is its footprint, a grid of points (rows down, columns to the right as
        seen from outside) and `N` the way out from each. The top is `thick` above the footprint, more by
        `bulge(u, v)` (each from 0 to 1 across and down); its edge is rounded over with radius `round_` and comes down
        to the surface. With `side`, the sides get their own chart painted by it; otherwise they take the colour of the
        top's edge. Returns the chart of the top and the top's own grid of points."""
        P, N = np.asarray(P, np.float64), np.asarray(N, np.float64)
        R, C = P.shape[:2]
        rho = min(thick * 0.95, round_)
        out = np.zeros_like(P)
        out[0] += P[0] - P[1]
        out[-1] += P[-1] - P[-2]
        out[:, 0] += P[:, 0] - P[:, 1]
        out[:, -1] += P[:, -1] - P[:, -2]
        size = np.linalg.norm(out, axis=2, keepdims=True)
        out = np.where(size > 1e-9, out / np.maximum(size, 1e-9), 0.0)
        A = np.concatenate([[0.0], np.cumsum(np.linalg.norm(P[:, 1:] - P[:, :-1], axis=2).mean(axis=0))])
        B = np.concatenate([[0.0], np.cumsum(np.linalg.norm(P[1:] - P[:-1], axis=2).mean(axis=1))])
        if max(A[-1], B[-1]) > 3.0 or not np.isfinite(P).all():
            raise ValueError(f"a panel of {self.name} is {A[-1]:.2f} by {B[-1]:.2f}: its footprint is far off")
        if chart is None:
            chart = self.painted(A[-1], B[-1], paint, params)
        lift = np.full((R, C), float(thick))
        if bulge is not None:
            lift = lift + bulge(A[None, :] / A[-1] + 0 * B[:, None], B[:, None] / B[-1] + 0 * A[None, :])
        inset = -out * rho
        near = min(float(np.linalg.norm(x, axis=1).min()) for x in (P[0] - P[1], P[-1] - P[-2], P[:, 0] - P[:, 1], P[:, -1] - P[:, -2]))
        if outward is not None:
            out = np.asarray(outward, np.float64)       # (which way the edge faces, given by who knows, and less of it further in)
            inset = -out * rho
        elif rho > 0.7 * near and R > 2 and C > 2:
            # The edge is rounded over further than its first row lies from it: the rows inside move in with it, or it folds.
            u, v = np.linspace(0, 1, C)[None, :, None], np.linspace(0, 1, R)[:, None, None]
            e = inset
            inset = ((1 - v) * e[:1] + v * e[-1:] + (1 - u) * e[:, :1] + u * e[:, -1:]
                     - (1 - v) * ((1 - u) * e[0, 0] + u * e[0, -1]) - v * ((1 - u) * e[-1, 0] + u * e[-1, -1]))
        top = P + N * lift[..., None] + inset
        V = [[self.bm.verts.new(top[r, c]) for c in range(C)] for r in range(R)]
        # (Over the whole of it: one that goes right round, like a scarf, ends where it began.)
        flip = float((np.cross(np.gradient(P, axis=1), np.gradient(P, axis=0)) * N).sum()) < 0
        for r in range(R - 1):
            for c in range(C - 1):
                self.face([V[r][c], V[r][c + 1], V[r + 1][c + 1], V[r + 1][c]], chart,
                          [(A[c], B[r]), (A[c + 1], B[r]), (A[c + 1], B[r + 1]), (A[c], B[r + 1])], flip)
        # Round the edge over and down to the surface.
        loop = [(0, c) for c in range(C)] + [(r, C - 1) for r in range(1, R)] + [(R - 1, c) for c in range(C - 2, -1, -1)] + [(r, 0) for r in range(R - 2, 0, -1)]
        n = len(loop)
        Pb = np.array([P[r, c] for r, c in loop])
        Nb = np.array([N[r, c] for r, c in loop])
        Ob = np.array([out[r, c] for r, c in loop])
        Lb = np.array([lift[r, c] for r, c in loop])
        rings = [[V[r][c] for r, c in loop]]
        depth = [0.0]
        for k in range(1, rim + 1):
            phi = k / rim * math.pi / 2
            pos = Pb - Ob * (rho * (1 - math.sin(phi))) + Nb * (Lb - rho * (1 - math.cos(phi)))[:, None]
            rings.append([self.bm.verts.new(x) for x in pos])
            depth.append(rho * phi)
        if thick - rho > 1e-4:
            rings.append([self.bm.verts.new(x) for x in Pb - Nb * sink])
            depth.append(depth[-1] + thick - rho + sink)
        if side is not None:
            seg = np.linalg.norm(np.roll(Pb, -1, axis=0) - Pb, axis=1)
            U = np.concatenate([[0.0], np.cumsum(seg)])
            side_chart = self.painted(U[-1], depth[-1], side, params, self.name + " side")
            uv_of = lambda k, i: (U[i], depth[k])
        else:
            reach = min(0.008, 0.4 * min(A[-1], B[-1]))
            dirs = []
            for r, c in loop:
                d = np.array([-1.0 if c == 0 else 1.0 if c == C - 1 else 0.0, -1.0 if r == 0 else 1.0 if r == R - 1 else 0.0])
                dirs.append(d / np.linalg.norm(d))
            side_chart = chart
            uv_of = lambda k, i: (A[loop[i % n][1]] - dirs[i % n][0] * reach * depth[k] / depth[-1], B[loop[i % n][0]] - dirs[i % n][1] * reach * depth[k] / depth[-1])
        for k in range(len(rings) - 1):
            for i in range(n):
                j = (i + 1) % n
                self.face([rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]], side_chart,
                          [uv_of(k, i), uv_of(k, i + 1), uv_of(k + 1, i + 1), uv_of(k + 1, i)], not flip)
        return chart, top

    def box(self, base, right, up, w, h, depth, paint=None, nu=3, nv=3, oval=0.0, **more):
        """A rounded box standing `depth` out from a flat base, `w` wide and `h` high, centred on `base`. `oval` rounds
        its outline too: 0 leaves it a rectangle, 1 makes it an ellipse."""
        base, right, up = (np.asarray(x, np.float64) for x in (base, right, up))
        out = np.cross(right, up)
        U, V = np.meshgrid(np.linspace(-1, 1, nu), np.linspace(1, -1, nv))
        if oval > 0:
            power = 2 / oval
            k = np.maximum(np.abs(U), np.abs(V)) / np.maximum((np.abs(U) ** power + np.abs(V) ** power) ** (1 / power), 1e-9)
            U, V = U * k, V * k
        P = base + (U * w / 2)[..., None] * right + (V * h / 2)[..., None] * up
        if oval > 0:
            more.setdefault("outward", U[..., None] * right + V[..., None] * up)
        return self.slab(P, np.broadcast_to(out, P.shape), depth, paint, **more)

    def strip(self, P, N, across, width, thick, chart, tile, arch=None):
        """A length of webbing along the points `P`, lying `across` them, tiled along the shared `chart` every `tile`
        units. `arch(a)` lifts it off the surface as a function of the distance along it."""
        P, N, across = (np.asarray(x, np.float64) for x in (P, N, across))
        a = np.concatenate([[0.0], np.cumsum(np.linalg.norm(P[1:] - P[:-1], axis=1))])
        lift = thick + (arch(a) if arch is not None else 0.0)
        mid = P + N * np.broadcast_to(lift, a.shape)[:, None]
        rows = []
        for i in range(len(P)):
            l, r = mid[i] - across[i] * width / 2, mid[i] + across[i] * width / 2
            rows.append([self.bm.verts.new(l - N[i] * thick), self.bm.verts.new(l), self.bm.verts.new(r), self.bm.verts.new(r - N[i] * thick)])
        flip = float((np.cross(across, np.gradient(P, axis=0)) * N).sum()) < 0       # (out, or the game does not draw it)
        vs = [0.0, 0.0, width, width]
        for i in range(len(P) - 1):
            a0 = a[i] % tile
            a1 = a0 + (a[i + 1] - a[i])
            for k in range(3):
                self.face([rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k]], chart,
                          [(a0, vs[k]), (a0, vs[k + 1]), (a1, vs[k + 1]), (a1, vs[k])], flip)

    def tube(self, path, radius, paint=None, chart=None, segs=10, caps=True, tile=None, squash=1.0, start=None, **params):
        """A round (or, with `squash`, flattened) tube along `path`. With `tile`, its skin repeats along it."""
        path = np.asarray(path, np.float64)
        radius = np.broadcast_to(np.asarray(radius, np.float64), (len(path),))
        seg = np.linalg.norm(path[1:] - path[:-1], axis=1)
        L = np.concatenate([[0.0], np.cumsum(seg)])
        girth = 2 * math.pi * float(radius.max())
        if chart is None:
            chart = self.painted(girth, (tile + seg.max()) if tile else L[-1], paint, params)
        tangent = np.gradient(path, axis=0)
        tangent /= np.linalg.norm(tangent, axis=1, keepdims=True)
        e1 = np.asarray(start, np.float64) if start is not None else np.cross(tangent[0], [0.0, 0.0, 1.0])
        if np.linalg.norm(e1) < 1e-6:
            e1 = np.cross(tangent[0], [1.0, 0.0, 0.0])
        rings = []
        for i in range(len(path)):
            e1 = e1 - tangent[i] * np.dot(e1, tangent[i])
            e1 /= np.linalg.norm(e1)
            e2 = np.cross(tangent[i], e1)
            rings.append([self.bm.verts.new(path[i] + (e1 * math.cos(2 * math.pi * k / segs) + e2 * math.sin(2 * math.pi * k / segs) * squash) * radius[i]) for k in range(segs)])
        for i in range(len(path) - 1):
            b0 = (L[i] % tile) if tile else L[i]
            b1 = b0 + seg[i]
            for k in range(segs):
                u0, u1 = girth * k / segs, girth * (k + 1) / segs
                self.face([rings[i][k], rings[i][(k + 1) % segs], rings[i + 1][(k + 1) % segs], rings[i + 1][k]], chart,
                          [(u0, b0), (u1, b0), (u1, b1), (u0, b1)])
        if caps:
            for ring, b, flip in ((rings[0], 0.0, True), (rings[-1], (L[-1] % tile) if tile else L[-1], False)):
                self.face(list(ring), chart, [(girth * k / segs, b) for k in range(segs)], flip)
        return chart

    def lathe(self, origin, axis, profile, paint=None, chart=None, segs=24, start=None, **params):
        """A turned shape: `profile` is a list of (radius, height along the axis), from the bottom up."""
        origin, axis = np.asarray(origin, np.float64), np.asarray(axis, np.float64)
        axis = axis / np.linalg.norm(axis)
        e1 = np.asarray(start, np.float64) if start is not None else np.cross(axis, [0.0, 0.0, 1.0])
        if np.linalg.norm(e1) < 1e-6:
            e1 = np.cross(axis, [1.0, 0.0, 0.0])
        e1 = e1 - axis * np.dot(e1, axis)
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(axis, e1)
        prof = np.asarray(profile, np.float64)
        run = np.concatenate([[0.0], np.cumsum(np.linalg.norm(prof[1:] - prof[:-1], axis=1))])
        girth = 2 * math.pi * float(prof[:, 0].max())
        if chart is None:
            chart = self.painted(girth, run[-1], paint, params)
        rings = []
        for r, z in prof:
            if r < 1e-6:
                rings.append([self.bm.verts.new(origin + axis * z)] * segs)
            else:
                rings.append([self.bm.verts.new(origin + axis * z + (e1 * math.cos(2 * math.pi * k / segs) + e2 * math.sin(2 * math.pi * k / segs)) * r) for k in range(segs)])
        for j in range(len(prof) - 1):
            for k in range(segs):
                u0, u1 = girth * k / segs, girth * (k + 1) / segs
                quad = [rings[j][k], rings[j][(k + 1) % segs], rings[j + 1][(k + 1) % segs], rings[j + 1][k]]
                uvs = [(u0, run[j]), (u1, run[j]), (u1, run[j + 1]), (u0, run[j + 1])]
                keep = [i for i in range(4) if quad[i] is not quad[i - 1]]
                if len(keep) >= 3:
                    self.face([quad[i] for i in keep], chart, [uvs[i] for i in keep])
        return chart

    def finish(self):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.collection.objects.link(ob)
        self.atlas.objects.append(ob)
        # Most gear is stiff and moves with a bone or two; what is sewn to cloth or hangs between two things is not.
        w = self.weights
        if w == "follow":
            follow(ob, C.follow)
            w = None
        elif w == "cloth":
            follow(ob, C.follow[:1])
            w = None
        elif isinstance(w, tuple) and w[0] == "settle":
            settle(ob, *w[1:])
            w = None
        elif isinstance(w, tuple) and w[0] == "blend":
            blend(ob, *w[1:])
            w = None
        elif isinstance(w, tuple) and w[0] == "average":
            w = average_weights(w[1], C.follow)
        ob["cc_group"] = getattr(self, "group", "base")
        return part(ob, self.material, self.detail, w)


class Plate:
    """A stiff curved plate in front of or behind the trunk to build on: a patch of a cylinder. `right` is to the right
    as seen from outside and `up` up it; `u` runs round it and `v` up it, in Blender units from its middle."""

    def __init__(self, centre, right, up, radius):
        self.c, self.right, self.up = (np.asarray(x, np.float64) for x in (centre, right, up))
        self.out = np.cross(self.right, self.up)
        self.radius = radius

    def at(self, u, v, lift=0.0):
        a = np.asarray(u, np.float64) / self.radius
        n = np.sin(a)[..., None] * self.right + np.cos(a)[..., None] * self.out
        p = self.c + (self.radius * np.sin(a))[..., None] * self.right + (self.radius * (np.cos(a) - 1))[..., None] * self.out + np.asarray(v, np.float64)[..., None] * self.up
        lift = np.asarray(lift, np.float64)
        return p + n * (lift[..., None] if lift.ndim else lift), n

    def grid(self, u0, u1, v0, v1, nu, nv, lift=0.0, shape=None):
        """Points and normals over a rectangle of it, rows from the top down. `shape(u, v)` can draw the sides in."""
        u, v = np.meshgrid(np.linspace(u0, u1, nu), np.linspace(v1, v0, nv))
        if shape is not None:
            u = shape(u, v)
        return self.at(u, v, lift)

    def frame(self, u, v, lift=0.0):
        """A place on it: the point, and the directions right, up and out there."""
        p, n = self.at(np.array(u), np.array(v), lift)
        a = u / self.radius
        return p, math.cos(a) * self.right - math.sin(a) * self.out, self.up, n


class Body:
    """The dressed trunk and hips as something to wrap gear round: a direction is an angle about the upright through
    his middle (0 to the front, positive round toward his left) and a height."""

    def __init__(self, obs):
        verts, polys, base = [], [], 0
        for ob in obs:
            co = coords(ob.data)
            verts.extend(map(tuple, co.tolist()))
            polys.extend(tuple(i + base for i in p.vertices) for p in ob.data.polygons)
            base += len(co)
        self.tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)
        trunk = np.array([v for v in verts if abs(v[0]) < 0.12])
        zs = np.linspace(trunk[:, 2].min(), trunk[:, 2].max(), 40)
        mid = []
        for z in zs:
            near = trunk[np.abs(trunk[:, 2] - z) < 0.03]
            mid.append((near[:, 1].min() + near[:, 1].max()) / 2 if len(near) else 0.0)
        self.zs, self.mid = zs, np.array(mid)

    def axis(self, z):
        return np.array([0.0, float(np.interp(z, self.zs, self.mid)), z])

    def reach(self, angle, z):
        """How far out the surface is from the upright in a direction, and that direction."""
        d = np.array([math.sin(angle), -math.cos(angle), 0.0])
        hit = self.tree.ray_cast(self.axis(z).tolist(), d.tolist(), 1.0)
        return (hit[3] if hit[0] is not None else 0.15), d

    def grid(self, a0, a1, z0, z1, na, nz, lift=0.0, relax=2):
        """Points and normals over a patch of the surface, rows from the top down, columns round to the right as seen
        from outside. The cloth's own folds are smoothed out of it `relax` times."""
        angles, heights = np.linspace(a0, a1, na), np.linspace(z1, z0, nz)
        r = np.array([[self.reach(a, z)[0] for a in angles] for z in heights])
        for _ in range(relax):
            p = np.pad(r, 1, mode="edge")
            r = (p[1:-1, 1:-1] * 4 + p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 8
        P = np.zeros((nz, na, 3))
        for i, z in enumerate(heights):
            for j, a in enumerate(angles):
                P[i, j] = self.axis(z) + np.array([math.sin(a), -math.cos(a), 0.0]) * (r[i, j] + lift)
        across = np.gradient(P, axis=1)
        down = np.gradient(P, axis=0)
        N = np.cross(across, -down)
        N /= np.linalg.norm(N, axis=2, keepdims=True)
        return P, N

    def behind(self, point, out, far=0.3):
        """How far the surface lies behind a point, looking back along `out`: negative if the point is inside it."""
        origin = np.asarray(point) + np.asarray(out) * far
        hit = self.tree.ray_cast(origin.tolist(), (-np.asarray(out)).tolist(), far * 2)
        return (hit[3] - far) if hit[0] is not None else far


RED = np.array([0.30, 0.018, 0.016])
PALE = np.array([0.55, 0.62, 0.72])
# What each group of pieces moves with.
WEIGHTS = {"chest": RIGID, "hips": {"Hips": 1.0}, "head": {"Head": 1.0}, "neck": {"Neck": 0.6, "Spine2": 0.4}, "collar": "follow", "hem": "cloth",
           "thigh_L": {"LeftUpLeg": 1.0}, "thigh_R": {"RightUpLeg": 1.0}, "shin_L": {"LeftLeg": 1.0}, "shin_R": {"RightLeg": 1.0},
           "arm_L": {"LeftArm": 1.0}, "arm_R": {"RightArm": 1.0}, "fore_L": {"LeftForeArm": 1.0}, "fore_R": {"RightForeArm": 1.0},
           "foot_L": {"LeftFoot": 1.0}, "foot_R": {"RightFoot": 1.0}}


def surface_weights(points, sources):
    """How the nearest of the given surfaces to each point is weighted: a list of {bone's full name: weight}."""
    points = np.asarray(points, np.float64)
    lo, hi = points.min(axis=0) - 0.03, points.max(axis=0) + 0.03
    verts, polys, weights, base = [], [], [], 0
    for src in sources:
        co = coords(src.data)
        names = {g.index: g.name for g in src.vertex_groups if g.name.startswith(PREFIX)}
        near = np.all((co > lo) & (co < hi), axis=1)
        index = np.cumsum(near) - 1
        for i in np.flatnonzero(near):
            weights.append({names[g.group]: g.weight for g in src.data.vertices[i].groups if g.group in names and g.weight > 0})
        verts.extend(map(tuple, co[near].tolist()))
        for poly in src.data.polygons:
            if all(near[i] for i in poly.vertices):
                polys.append(tuple(int(index[i]) + base for i in poly.vertices))
        base += int(near.sum())
    tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)
    verts = np.array(verts)
    out = []
    for p in points:
        at, _, face, _ = tree.find_nearest(p.tolist())
        corners = polys[face]
        share = np.array([1 / (np.linalg.norm(verts[i] - np.array(at)) + 1e-4) for i in corners])
        share /= share.sum()
        mix = {}
        for i, f in zip(corners, share):
            for name, w in weights[i].items():
                mix[name] = mix.get(name, 0.0) + w * f
        out.append(mix)
    return out


def follow(ob, sources):
    """Weights a piece as the nearest of the surfaces it lies on is weighted, so that it bends with them."""
    groups = {}
    for v, mix in zip(ob.data.vertices, surface_weights(coords(ob.data), sources)):
        for name, w in mix.items():
            if name not in groups:
                groups[name] = ob.vertex_groups.new(name=name)
            groups[name].add([v.index], w, "REPLACE")


def average_weights(points, sources):
    """One set of weights for a stiff thing strapped to something that bends: the average of the surface's at the
    given points, so that it goes where the surface does without bending itself."""
    total = {}
    mixes = surface_weights(points, sources)
    for mix in mixes:
        for name, w in mix.items():
            total[name[len(PREFIX):]] = total.get(name[len(PREFIX):], 0.0) + w / len(mixes)
    return {name: w for name, w in total.items() if w > 0.02}


def settle(ob, z_top, z_bottom):
    """Weights a thing wound round the neck: at and above `z_top` it bends as what it lies on does, at and below
    `z_bottom` it rests on the vest and goes with that, straps and all."""
    follow(ob, C.follow)
    stiff = {k: ob.vertex_groups.get(PREFIX + k) or ob.vertex_groups.new(name=PREFIX + k) for k in RIGID}
    for v in ob.data.vertices:
        f = float(smooth(z_bottom, z_top, v.co.z))
        if f >= 1:
            continue
        mix = {g.group: g.weight for g in v.groups}
        total = sum(mix.values()) or 1.0
        for g, w in mix.items():
            ob.vertex_groups[g].add([v.index], w / total * f, "REPLACE")
        for k, w in RIGID.items():
            group = stiff[k]
            group.add([v.index], mix.get(group.index, 0.0) / total * f + (1 - f) * w, "REPLACE")


def blend(ob, top, bottom, z_top, z_bottom):
    """Weights a piece that hangs between two things: as `top` at and above `z_top`, as `bottom` at and below
    `z_bottom`, and part of each between."""
    groups = {name: ob.vertex_groups.new(name=PREFIX + name) for name in {**top, **bottom}}
    for v in ob.data.vertices:
        f = float(smooth(z_bottom, z_top, v.co.z))
        for name, group in groups.items():
            w = f * top.get(name, 0.0) + (1 - f) * bottom.get(name, 0.0)
            if w > 0:
                group.add([v.index], w, "REPLACE")


class Kit:
    """Hands out the object each piece of gear goes into: one for each of soft or hard, what it moves with, and how
    fine a detail it is (0 for what every version has, 1 for what the lightest leaves out, 2 for the full one only)."""

    def __init__(self, atlas):
        self.atlas, self.gears = atlas, {}

    def __call__(self, material, moves_with, detail=0):
        key = (material, moves_with, detail, GROUP)
        if key not in self.gears:
            suffix = "" if GROUP == "base" else f".{GROUP}"
            self.gears[key] = Gear(self.atlas, f"HD.{moves_with}.{material}.{detail}{suffix}", material, WEIGHTS[moves_with], detail)
            self.gears[key].group = GROUP
        return self.gears[key]

    def finish(self):
        for g in self.gears.values():
            if len(g.bm.faces):
                g.finish()


def body_frame(body, angle, z, lift=0.0):
    """A place on the body's surface: the point, and the directions to the right (as seen from outside), up and out."""
    r, d = body.reach(angle, z)
    right = np.array([math.cos(angle), math.sin(angle), 0.0])
    return body.axis(z) + d * (r + lift), right, np.array([0.0, 0.0, 1.0]), d


def body_patch(body, angle, z, w, h, nu=5, nv=5, lift=0.0):
    """A patch of the body's surface `w` wide and `h` high about a direction and a height."""
    r = body.reach(angle, z)[0] + lift
    return body.grid(angle - w / (2 * r), angle + w / (2 * r), z - h / 2, z + h / 2, nu, nv, lift=lift)


def pillow(amount):
    """A bulge for a pouch's face: fullest in the middle."""
    return lambda u, v: amount * np.sin(np.pi * np.clip(u, 0, 1)) ** 0.6 * np.sin(np.pi * np.clip(v, 0, 1)) ** 0.6


def load(kit, back, tall, face, web):
    """What he carries on his back, by the STYLE: a zipped pouch, a flat hydration carrier, three pouches on a panel, a
    medic's pack, a satchel of charges, or a breacher's bar and rolled strips. It is drawn on its own ("pack"), since
    the anti-mech suit's thrusters take its place."""
    what = STYLE.get("back", "pouch")
    soft, hard = kit("pack", "chest"), kit("packhard", "chest", 1)
    fine = kit("pack", "chest", 1)

    def pouch(u0, u1, v0, v1, deep, lift=face, nu=9, nv=7, **more):
        P, N = back.grid(u0, u1, v0, v1, nu, nv, lift=lift)
        values = dict(round_=0.012, side=paint_fabric, colour=CORDURA, binding=0.006, wear=0.8, bulge=pillow(0.006))
        values.update(more)
        soft.slab(P, N, deep, paint_fabric, **values)

    def buckle(u, v, lift, drop=0.12):
        P, N = back.grid(u - 0.0095, u + 0.0095, v - drop, v + 0.012, 2, 6, lift=lift)
        fine.slab(P, N, 0.0018, paint_webbing, round_=0.0008, colour=WEBBING, tack=0)
        p, right, up, out = back.frame(u, v - drop * 0.45, lift + 0.0016)
        kit("packhard", "chest", 2).box(p, right, up, 0.028, 0.034, 0.007, paint_polymer, round_=0.0025, colour=PLASTIC * 1.2, rough=0.42, wear=0.8,
                                        lines=((0.004, 0.005, 0.02, 0.012),))
    low = -tall / 2
    if what == "pouch":
        pouch(-0.105, 0.105, low + 0.02, low + 0.185, 0.038, zips=((0.02, 0.026, 0.17),), rows=((0.06, 0.025), (0.111, 0.025)))
    elif what == "slim":
        pouch(-0.088, 0.088, low + 0.02, tall / 2 - 0.115, 0.026, nv=9, zips=((0.02, 0.022, 0.136),), rows=((0.07, 0.025), (0.121, 0.025), (0.172, 0.025)), bulge=pillow(0.010))
        # The drinking hose, over his right shoulder.
        top = back.frame(0.045, tall / 2 - 0.118, face + 0.018)
        path = spline([top[0], top[0] + top[2] * 0.05 + top[3] * 0.012, back.frame(0.062, tall / 2 - 0.018, face + 0.016)[0],
                       back.frame(0.070, tall / 2 + 0.028, face - 0.012)[0]], 16)
        kit("packhard", "chest", 2).tube(path, 0.0058, paint_rubber, segs=8, colour=PLASTIC * 1.5, rough=0.7)
    elif what == "zip":
        pouch(-0.118, 0.118, low + 0.012, tall / 2 - 0.105, 0.007, nv=9, round_=0.003, bulge=None, rows=((0.012, 0.025),))
        for k in (-1, 0, 1):
            pouch(k * 0.076 - 0.034, k * 0.076 + 0.034, low + 0.024, low + (0.190 if k else 0.170), 0.040, lift=face + 0.007, nu=5, nv=7, round_=0.010)
            pouch(k * 0.076 - 0.0355, k * 0.076 + 0.0355, low + (0.140 if k else 0.120), low + (0.196 if k else 0.176), 0.005, lift=face + 0.046, nu=5, nv=4, round_=0.0024,
                  side=None, bulge=pillow(0.004))
            buckle(k * 0.076, low + (0.150 if k else 0.130), face + 0.053, drop=0.07)
    elif what == "medic":
        pouch(-0.118, 0.118, low + 0.012, tall / 2 - 0.122, 0.075, nu=11, nv=11, round_=0.026, bulge=pillow(0.012), zips=((0.02, 0.05, 0.19),))
        pouch(-0.092, 0.092, low + 0.03, low + 0.155, 0.030, lift=face + 0.080, round_=0.014, zips=((0.02, 0.024, 0.144),))
        P, N = back.grid(-0.036, 0.036, low + 0.052, low + 0.124, 5, 5, lift=face + 0.116)
        fine.slab(P, N, 0.0018, paint_patch, round_=0.0008, text="+", ground=FIRST_AID, thread=PALE * 1.3, border=PALE * 1.1)
        for u in (-0.104, 0.104):
            buckle(u, tall / 2 - 0.150, face + 0.082, drop=0.13)
        # A folded stretcher sheet strapped under its lid.
        p, right, up, out = back.frame(-0.105, tall / 2 - 0.121, face + 0.052)
        soft.tube(np.array([p + right * x for x in np.linspace(0.0, 0.21, 9)]), 0.026, paint_fabric, segs=16, colour=accent() * 0.55 + CORDURA * 0.4, binding=0, hem=0.004, wear=0.6)
    elif what == "satchel":
        pouch(-0.115, 0.115, low + 0.0, low + 0.205, 0.070, nu=11, nv=9, round_=0.020, bulge=pillow(0.014), wear=1.0)
        pouch(-0.121, 0.121, low + 0.085, low + 0.215, 0.006, lift=face + 0.074, nu=11, nv=7, round_=0.003, side=None, bulge=pillow(0.012), wear=1.0)
        for u in (-0.062, 0.062):
            buckle(u, low + 0.118, face + 0.084, drop=0.09)
        # Its sling, across his back; and two charges taped together under the flap's edge.
        P, N = back.at(np.linspace(-0.112, 0.085, 22), np.linspace(low + 0.200, tall / 2 - 0.006, 22), face + 0.0035)
        way = np.gradient(P, axis=0)
        across = np.cross(way, N)
        soft.strip(P, N, across / np.linalg.norm(across, axis=1, keepdims=True), 0.036, 0.0022, web, 0.152)
        for k in (-1, 0, 1):
            p, right, up, out = back.frame(k * 0.045, tall / 2 - 0.135, face + 0.020)
            hard.tube(np.array([p - right * 0.0195, p + right * 0.0195]), 0.019, paint_polymer, segs=16, colour=np.array([0.155, 0.120, 0.070]), rough=0.62, wear=0.5)
        P, N = back.at(np.linspace(-0.075, 0.075, 12), np.full(12, tall / 2 - 0.135), face + 0.0395)
        soft.strip(P, N, np.tile(back.up, (12, 1)), 0.022, 0.0016, web, 0.152)
    elif what == "charges":
        pouch(-0.105, 0.030, low + 0.02, low + 0.165, 0.042, nu=7, zips=((0.014, 0.026, 0.107),), rows=((0.06, 0.025),))
        # Two rolled strips of breaching charge, and a forcible-entry bar in a sleeve down his right side.
        for v in (low + 0.200, low + 0.246):
            p, right, up, out = back.frame(-0.105, v, face + 0.022)
            soft.tube(np.array([p + right * x for x in np.linspace(0.0, 0.135, 7)]), 0.021, paint_fabric, segs=14, colour=np.array([0.13, 0.115, 0.085]), binding=0, hem=0.004, wear=0.8)
            for x in (0.03, 0.105):
                ring = np.array([p + right * x + (up * math.cos(t) + out * math.sin(t)) * 0.0220 for t in np.linspace(0, 2 * math.pi, 15)])
                fine.tube(ring, 0.008, paint_webbing, segs=6, caps=False, squash=0.16, start=right, colour=WEBBING, tack=0)
        p, right, up, out = back.frame(0.078, 0.0, face + 0.016)
        hard.tube(np.array([p + up * x for x in np.linspace(low - 0.03, tall / 2 + 0.035, 9)]), 0.0115, paint_metal, segs=10, colour=STEEL * 0.55,
                  finish=np.array([0.05, 0.048, 0.045]), rough=0.42, wear=1.0)
        head = p + up * (tall / 2 + 0.035)
        hard.box(head + up * 0.012 - out * 0.010, right, up, 0.038, 0.036, 0.022, paint_metal, round_=0.004, side=paint_metal, colour=STEEL * 0.55, finish=np.array([0.05, 0.048, 0.045]), wear=1.0)
        hard.box(head + up * 0.012 + right * 0.034 - out * 0.004, right, up, 0.040, 0.020, 0.008, paint_metal, round_=0.003, colour=STEEL * 0.6, finish=np.array([0.05, 0.048, 0.045]), wear=1.0)
        foot = p + up * (low - 0.055)
        for dx in (-0.009, 0.009):
            hard.box(foot + right * dx - out * 0.004, right, up, 0.010, 0.060, 0.008, paint_metal, round_=0.0025, colour=STEEL * 0.6, finish=np.array([0.05, 0.048, 0.045]), wear=1.0)
        for v in (low + 0.06, low + 0.20):
            P, N = back.at(np.linspace(0.050, 0.106, 9), np.full(9, v), face + 0.004 + 0.026 * np.sin(np.linspace(0, math.pi, 9)) ** 0.6)
            fine.strip(P, N, np.tile(back.up, (9, 1)), 0.03, 0.002, web, 0.152)


def carrier(kit, body):
    """The plate carrier: a stiff bag for a plate front and back, straps over the shoulders, a band round each side
    with rows of webbing sewn on, and what is carried on it."""
    soft, hard = kit("soft", "chest"), kit("hard", "chest", 1)
    fine_soft, fine_hard = kit("soft", "chest", 2), kit("hard", "chest", 2)
    spine, neck = bone("Spine"), bone("Neck")
    top, bottom = neck.z - 0.088, spine.z + 0.012
    half, tall = 0.137, top - bottom
    bag = STYLE.get("bag", 0.027)     # how thick it is: a plate and its pads, or a slick rig
    plates = {}
    for name, angle, right in (("front", 0.0, (1.0, 0.0, 0.0)), ("back", math.pi, (-1.0, 0.0, 0.0))):
        # The slope of the chest or the back, from the surface down its middle.
        zs = np.linspace(bottom + 0.03, top - 0.03, 9)
        line = np.array([body.axis(z) + body.reach(angle, z)[1] * body.reach(angle, z)[0] for z in zs])
        fit = np.polyfit(line[:, 2], line[:, 1], 1)
        up = np.array([0.0, fit[0], 1.0]) / math.hypot(fit[0], 1.0)
        z_mid = (top + bottom) / 2
        plate = Plate(np.array([0.0, np.polyval(fit, z_mid), z_mid]), right, up, 0.30)
        # Out until it clears the body everywhere by the thickness of the bag's back.
        P, N = plate.grid(-half, half, -tall / 2, tall / 2, 9, 11)
        gap = min(body.behind(p, plate.out) for p in P.reshape(-1, 3))
        plate.c = plate.c + plate.out * (0.006 - gap)
        plates[name] = plate

        def shape(u, v, tall=tall):
            # Cut in toward the top, so the arms can come forward; eased in a little at the bottom corners.
            return u * (1 - 0.40 * smooth(tall / 2 - 0.115, tall / 2, v)) * (1 - 0.10 * smooth(-tall / 2 + 0.05, -tall / 2, v))
        P, N = plate.grid(-half, half, -tall / 2, tall / 2, 17, 21, shape=shape)
        soft.slab(P, N, bag, paint_fabric, round_=min(0.009, bag * 0.45), side=paint_fabric, colour=CORDURA, binding=0.009, wear=0.7)
    C.plates = plates
    front, back = plates["front"], plates["back"]
    face = bag        # how far the bags' faces stand off their plates

    # Shoulder straps: padded, sewn to the face of the front bag below its top, up over its edge and the shoulder and
    # down onto the back bag the same way. Each lies on whatever is outermost under it, pulled straight between.
    def on_bag(plate, x, o, d):
        """How far along a ray in the plane a strap runs in the face of a bag is, if the ray meets it below its top."""
        u = plate.radius * math.asin(x / plate.radius) * (1.0 if plate.right[0] > 0 else -1.0)
        q0, q1 = (plate.at(np.array(u), np.array(v), face)[0] for v in (0.0, 0.1))
        along = (q1 - q0) / 0.1
        m = np.array([[d[1], -along[1]], [d[2], -along[2]]])
        if abs(np.linalg.det(m)) < 1e-9:
            return None
        r, v = np.linalg.solve(m, np.array([q0[1] - o[1], q0[2] - o[2]]))
        return r if (r > 0 and v < tall / 2 - 0.004) else None
    for side in (1.0, -1.0):
        sewn = side * 0.054
        f_end = front.at(np.array(sewn), np.array(tall / 2 - 0.055), face)[0]
        b_end = back.at(np.array(-sewn), np.array(tall / 2 - 0.055), face)[0]
        f_top = front.at(np.array(sewn), np.array(tall / 2), face)[0]
        b_top = back.at(np.array(-sewn), np.array(tall / 2), face)[0]
        # Swept about a point inside his chest, low enough that both ends are above it: from the front, up and over.
        pivot = np.array([0.0, (f_top[1] + b_top[1]) / 2, min(f_end[2], b_end[2]) - 0.03])
        f0 = math.atan2(f_end[2] - pivot[2], -(f_end[1] - pivot[1]))
        f1 = math.atan2(b_end[2] - pivot[2], -(b_end[1] - pivot[1]))
        assert 0 < f0 < f1 < math.pi, (f0, f1)
        count, across = 29, np.linspace(-0.027, 0.027, 5)
        R = np.zeros((count, len(across)))
        O, D = np.zeros((count, len(across), 3)), np.zeros((count, 3))
        for i, t in enumerate(np.linspace(0, 1, count)):
            phi = f0 + (f1 - f0) * t
            D[i] = d = np.array([0.0, -math.cos(phi), math.sin(phi)])
            # Sewn on nearer the neck than it runs over the shoulder.
            middle = sewn + side * 0.034 * float(smooth(0.18, 0.5, t) * smooth(0.82, 0.5, t))
            for k, dx in enumerate(across):
                O[i, k] = o = pivot + np.array([middle + dx * side, 0.0, 0.0])
                hit = body.tree.ray_cast((o + d * 0.5).tolist(), (-d).tolist(), 0.5)
                r = (0.5 - hit[3] + 0.003) if hit[0] is not None else 0.1
                for plate in (front, back):
                    bag = on_bag(plate, o[0], o, d)
                    if bag is not None:
                        r = max(r, bag + 0.0015)
                R[i, k] = r
        # Pulled taut: no dips between the edge of a bag and the shoulder.
        for _ in range(60):
            R[1:-1] = np.maximum(R[1:-1], (R[:-2] + R[2:]) / 2 - 0.0002)
        P = O + R[..., None] * D[:, None, :]
        N = np.cross(np.gradient(P, axis=1), np.gradient(P, axis=0))
        N /= np.linalg.norm(N, axis=2, keepdims=True)
        if float((N * D[:, None, :]).sum()) < 0:
            N = -N
        soft.slab(P, N, 0.009, paint_fabric, round_=0.0045, colour=CORDURA, binding=0.006, wear=0.6)

    # The cummerbund: a band from the back bag round each side to the front, under the bags' edges, with three rows
    # of webbing sewn down every inch and a half and standing clear of the band between.
    web = soft.painted(0.152 + 0.02, 0.025, paint_webbing, {"colour": WEBBING}, "webbing")
    C.web = web
    arch = lambda a: 0.0004 + 0.0024 * np.sin(np.pi * ((a / 0.038) % 1.0)) ** 2
    z0, z1 = spine.z - 0.002, spine.z + 0.15
    for side in (1.0, -1.0):
        a0, a1 = (0.42, 2.72) if side > 0 else (-2.72, -0.42)
        P, N = body.grid(a0, a1, z0, z1, 25, 7, lift=0.004)
        soft.slab(P, N, 0.008, paint_fabric, round_=0.004, colour=CORDURA, binding=0.007, wear=0.6)
        for row in (1, 3, 5):
            soft.strip(P[row, 2:-2] + N[row, 2:-2] * 0.008, N[row, 2:-2], np.tile([0.0, 0.0, 1.0], (21, 1)), 0.025, 0.0012, web, 0.152, arch=arch)
    band = 0.004 + 0.008 + 0.003    # how far the outside of the cummerbund and its webbing is off the body
    mid = (z0 + z1) / 2

    # The front. A panel across the lower chest holds three rifle magazines, each under a loop of shock cord with a
    # pull tab; above it a field of loop tape carries his patches.
    pouch_top = min(-tall / 2 + 0.15, tall / 2 - 0.088 - 0.034 - 0.066)     # (on a short body, lower: the name stays clear)
    P, N = front.grid(-0.118, 0.118, -tall / 2 + 0.012, pouch_top + 0.025, 9, 7, lift=face)
    soft.slab(P, N, 0.005, paint_fabric, round_=0.003, colour=CORDURA, binding=0.006, rows=((0.012, 0.025),), wear=0.6)
    carried = {"grenades": "gmg", "medic": "mma"}.get(STYLE.get("front"), "mmm")
    for k, what in zip((-1, 0, 1), carried):
        u = k * 0.074
        if what == "g":
            # Two fragmentation grenades standing in a double pouch, a strap over each lever.
            P, N = front.grid(u - 0.035, u + 0.035, pouch_top - 0.118, pouch_top - 0.03, 5, 5, lift=face + 0.005)
            kit("soft", "chest", 1).slab(P, N, 0.034, paint_fabric, round_=0.009, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8, bulge=pillow(0.004))
            for dx in (-0.0175, 0.0175):
                p, right, up, out = front.frame(u + dx, pouch_top - 0.038, face + 0.024)
                hard.lathe(p, up, [(0.0, 0.0), (0.0145, 0.002), (0.0172, 0.014), (0.0172, 0.030), (0.0140, 0.042), (0.0075, 0.047), (0.0075, 0.060), (0.0, 0.061)],
                           paint_polymer, segs=16, colour=np.array([0.060, 0.066, 0.036]), rough=0.55, wear=0.9)
                fine_hard.box(p + up * 0.036 + out * 0.0165, right, up, 0.008, 0.05, 0.002, paint_metal, round_=0.0008, colour=STEEL * 0.6, finish=PLASTIC * 1.8, wear=1.0)
                ring = np.array([p + up * 0.056 - right * 0.016 + up * (0.009 * math.cos(t)) + out * (0.009 * math.sin(t)) for t in np.linspace(0, 2 * math.pi, 14)])
                fine_hard.tube(ring, 0.0010, paint_metal, segs=5, caps=False, colour=STEEL, rough=0.3)
                P, N = front.grid(u + dx - 0.0075, u + dx + 0.0075, pouch_top - 0.05, pouch_top + 0.028, 2, 5, lift=face + 0.042)
                fine_soft.slab(P, N, 0.0018, paint_webbing, round_=0.0008, colour=WEBBING * 1.1, tack=0)
            continue
        if what == "a":
            # A zipped pouch for dressings, marked with a cross.
            P, N = front.grid(u - 0.034, u + 0.034, pouch_top - 0.118, pouch_top + 0.018, 5, 6, lift=face + 0.005)
            kit("soft", "chest", 1).slab(P, N, 0.036, paint_fabric, round_=0.011, side=paint_fabric, colour=CORDURA * 1.15, binding=0.005, wear=0.6,
                                         zips=((0.008, 0.02, 0.052),), bulge=pillow(0.005))
            p, right, up, out = front.frame(u, pouch_top - 0.058, face + 0.0455)
            fine_soft.box(p, right, up, 0.036, 0.036, 0.0016, paint_patch, round_=0.0008, text="+", ground=FIRST_AID, thread=PALE * 1.3, border=PALE * 1.1)
            continue
        P, N = front.grid(u - 0.034, u + 0.034, max(pouch_top - 0.118, -tall / 2 + 0.006), pouch_top, 5, 6, lift=face + 0.005)
        kit("soft", "chest", 1).slab(P, N, 0.027, paint_fabric, round_=0.006, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8,
                                     bulge=pillow(0.003))
        # The magazine standing out of it: ribbed polymer, its floor plate on top.
        P, N = front.grid(u - 0.0305, u + 0.0305, pouch_top - 0.015, pouch_top + 0.05, 3, 4, lift=face + 0.0085)
        hard.slab(P, N, 0.0195, paint_polymer, round_=0.003, side=paint_polymer, colour=PLASTIC * 1.5, rough=0.42, ribs=0.0085, wear=0.8)
        # Shock cord over the top of it, and the tab to pull it off by.
        t = np.linspace(0, 1, 13)
        path = np.array([front.at(np.array(u + (x - 0.5) * 0.058), np.array(pouch_top + 0.054 - (2 * x - 1) ** 2 * 0.075), face + 0.02)[0] for x in t])
        fine_soft.tube(path, 0.0022, paint_elastic, segs=6, caps=False, colour=PLASTIC * 1.6)
        P, N = front.grid(u - 0.007, u + 0.007, pouch_top + 0.034, pouch_top + 0.064, 2, 3, lift=face + 0.0285)
        fine_soft.slab(P, N, 0.0018, paint_webbing, round_=0.0008, colour=WEBBING * 1.2, tack=0)
    patch_v = tall / 2 - 0.088
    P, N = front.grid(-0.072, 0.072, patch_v - 0.034, patch_v + 0.034, 7, 4, lift=face)
    soft.slab(P, N, 0.0022, paint_fabric, round_=0.001, colour=CORDURA * 1.2, binding=0, hem=0.003, velcro=((0.003, 0.003, 0.138, 0.062),), wear=0.3)
    for (u0, u1, v0, v1, text, ground, thread) in ((-0.066, 0.012, patch_v - 0.014, patch_v + 0.028, STYLE["patches"][0], CORDURA * 0.8, PALE),
                                                   (0.02, 0.066, patch_v - 0.014, patch_v + 0.028, STYLE["patches"][1], CORDURA * 0.8, PALE * 0.9),
                                                   (-0.066, 0.066, patch_v - 0.03, patch_v - 0.018, STYLE["patches"][2], accent() * 0.8, PALE * 1.1)):
        P, N = front.grid(u0, u1, v0, v1, 4, 3, lift=face + 0.0022)
        fine_soft.slab(P, N, 0.0016, paint_patch, round_=0.0008, text=text, ground=ground, thread=thread)

    # Side-release buckles where the cummerbund comes up onto the front bag, each on a tail of webbing.
    # A cloth panel in his side's colour across the top of the front, and a larger one on his back.
    for plate, w, v, words in ((front, 0.10, tall / 2 - 0.036, None), (back, 0.13, tall / 2 - 0.066, STYLE["patches"][3].split("|")[0])):
        P, N = plate.grid(-w / 2, w / 2, v - (0.009 if words is None else 0.024), v + (0.009 if words is None else 0.024), 7, 3, lift=face + 0.002)
        if words is None:
            soft.slab(P, N, 0.0020, paint_webbing, round_=0.0009, colour=accent(), tack=0, wear=0.6)
        else:
            soft.slab(P, N, 0.0022, paint_patch, round_=0.0009, text=words, ground=accent() * 0.9, thread=PALE * 1.2, border=accent() * 0.6)
    for side in (1.0, -1.0):
        u, v = side * 0.098, -tall / 2 + 0.215
        P, N = front.grid(u - 0.035, u + 0.035, v - 0.0125, v + 0.0125, 4, 2, lift=face)
        fine_soft.slab(P, N, 0.0016, paint_webbing, round_=0.0008, colour=WEBBING, tack=0.02)
        P, N = front.grid(u - 0.021, u + 0.021, v - 0.016, v + 0.016, 4, 3, lift=face + 0.0016)
        fine_hard.slab(P, N, 0.0085, paint_polymer, round_=0.003, colour=PLASTIC * 1.3, rough=0.4,
                       lines=((0.006, 0.006, 0.014, 0.02), (0.022, 0.004, 0.016, 0.024)), wear=0.9)

    # Push-to-talk on the left of the chest, with its cable to the radio.
    p, right, up, out = front.frame(0.103, 0.035, face)
    fine_hard.box(p, right, up, 0.04, 0.052, 0.019, paint_polymer, round_=0.005, side=paint_polymer, colour=PLASTIC * 1.2, rough=0.45,
                  lines=((0.006, 0.006, 0.028, 0.02),), wear=0.7)
    fine_hard.lathe(p + out * 0.019 - up * 0.01, out, [(0.0, 0.0), (0.011, 0.0), (0.011, 0.003), (0.008, 0.005), (0.0, 0.005)], paint_rubber,
                    segs=16, colour=PLASTIC * 2.2, rough=0.7)
    C.ptt = p + out * 0.01 - up * 0.026

    # Behind his left arm: the radio in its pouch, aerial up past the shoulder. Behind his right: a first-aid pouch with
    # a red pull. The sides themselves stay slim, where his arms hang.
    a = 2.02
    P, N = body_patch(body, a, mid - 0.004, 0.082, 0.135, 5, 6, lift=band)
    kit("soft", "chest", 1).slab(P, N, 0.046, paint_fabric, round_=0.007, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8,
                                 rows=((0.05, 0.025),), bulge=pillow(0.002))
    p, right, up, out = body_frame(body, a, mid + 0.105, band + 0.006)
    hard.box(p, right, up, 0.066, 0.1, 0.038, paint_polymer, round_=0.005, side=paint_polymer, colour=PLASTIC, rough=0.48,
             lines=((0.008, 0.012, 0.05, 0.03), (0.008, 0.05, 0.05, 0.04)), wear=0.8)
    crown = p + up * 0.05 + out * 0.019
    for dx, r, h in ((-0.018, 0.0075, 0.013), (0.0, 0.006, 0.009)):
        fine_hard.lathe(crown + right * dx, up, [(0.0, 0.0), (r, 0.0), (r, h * 0.7), (r * 0.8, h), (0.0, h)], paint_polymer, segs=14,
                        colour=PLASTIC * 1.4, rough=0.4, ribs=0.0, wear=0.9)
    base = crown + right * 0.02
    aerial = np.array([base + up * z + out * (0.03 * (z / 0.3) ** 2) - right * (0.02 * (z / 0.3) ** 2) for z in np.linspace(0, 0.3, 12)])
    hard.tube(aerial, np.linspace(0.0052, 0.0028, 12), paint_rubber, segs=8, colour=PLASTIC * 0.9, rough=0.6)
    C.radio = crown - right * 0.026

    a = -2.02
    P, N = body_patch(body, a, mid, 0.12, 0.14, 6, 6, lift=band)
    kit("soft", "chest", 1).slab(P, N, 0.052, paint_fabric, round_=0.012, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8,
                                 zips=((0.012, 0.03, 0.096),), bulge=pillow(0.005))
    p, right, up, out = body_frame(body, a, mid + 0.058, band + 0.058)
    fine_soft.box(p - up * 0.02, right, up, 0.022, 0.05, 0.002, paint_webbing, round_=0.0008, colour=RED, tack=0)
    p, right, up, out = body_frame(body, a, mid - 0.02, band + 0.057)
    fine_soft.box(p, right, up, 0.032, 0.032, 0.0016, paint_patch, round_=0.0008, text="+", ground=FIRST_AID, thread=PALE * 1.3, border=PALE * 1.1)

    # Between front and side on his left, a flash-bang in an open pouch; on his right, a small zipped pouch.
    a = 0.86
    P, N = body_patch(body, a, mid - 0.02, 0.054, 0.095, 4, 5, lift=band)
    kit("soft", "chest", 1).slab(P, N, 0.046, paint_fabric, round_=0.008, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8)
    p, right, up, out = body_frame(body, a, mid + 0.02, band + 0.024)
    hard.lathe(p, up, [(0.0, 0.0), (0.0205, 0.0), (0.0205, 0.055), (0.019, 0.058), (0.012, 0.06), (0.012, 0.078), (0.0, 0.078)], paint_metal, segs=16,
               colour=STEEL * 0.6, finish=PLASTIC * 1.1, rough=0.45, wear=0.5)
    ring = np.array([p + up * 0.082 + right * (0.011 * math.cos(t)) + up * (0.011 * math.sin(t)) + out * 0.01 for t in np.linspace(0, 2 * math.pi, 14)])
    fine_hard.tube(ring, 0.0011, paint_metal, segs=5, caps=False, colour=STEEL, rough=0.3)
    fine_hard.box(p + up * 0.045 + out * 0.0205, right, up, 0.012, 0.06, 0.002, paint_metal, round_=0.0008, colour=STEEL * 0.7, finish=PLASTIC, wear=0.5)
    a = -0.86
    if STYLE.get("side") == "shells":
        # A card of shotgun shells in elastic loops, brass up.
        P, N = body_patch(body, a, mid - 0.004, 0.125, 0.085, 7, 4, lift=band)
        kit("soft", "chest", 1).slab(P, N, 0.004, paint_fabric, round_=0.002, colour=CORDURA, binding=0.004, wear=0.7)
        for k in range(5):
            r = body.reach(a, mid)[0] + band
            p, right, up, out = body_frame(body, a + (k - 2) * 0.0235 / r, mid - 0.040, band + 0.0142)
            hard.lathe(p, up, [(0.0, 0.0), (0.0098, 0.0), (0.0100, 0.052), (0.0, 0.052)], paint_polymer, segs=12, colour=np.array([0.30, 0.035, 0.022]), rough=0.4, wear=0.3)
            hard.lathe(p + up * 0.052, up, [(0.0101, 0.0), (0.0101, 0.0150), (0.0112, 0.0152), (0.0112, 0.0170), (0.0, 0.0172)], paint_metal, segs=12,
                       colour=np.array([0.62, 0.43, 0.17]), rough=0.32, wear=0.3)
            ring = np.array([p + up * 0.028 + (right * math.cos(t) + out * math.sin(t)) * 0.0112 for t in np.linspace(0, 2 * math.pi, 13)])
            kit("soft", "chest", 1).tube(ring, 0.014, paint_elastic, segs=6, caps=False, squash=0.09, start=up, colour=CORDURA * 0.9)
    elif STYLE.get("side") == "mags":
        # Two long magazines side by side, for a marksman's rifle.
        for k in (-0.5, 0.5):
            r = body.reach(a, mid)[0] + band
            P, N = body_patch(body, a + k * 0.066 / r, mid - 0.015, 0.060, 0.105, 4, 5, lift=band)
            kit("soft", "chest", 1).slab(P, N, 0.030, paint_fabric, round_=0.007, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8, bulge=pillow(0.003))
            p, right, up, out = body_frame(body, a + k * 0.066 / r, mid + 0.048, band + 0.006)
            fine_hard.box(p, right, up, 0.046, 0.03, 0.021, paint_polymer, round_=0.003, side=paint_polymer, colour=PLASTIC * 1.5, rough=0.45, ribs=0.0085, wear=0.9)
    else:
        P, N = body_patch(body, a, mid - 0.015, 0.075, 0.095, 5, 5, lift=band)
        kit("soft", "chest", 1).slab(P, N, 0.036, paint_fabric, round_=0.009, side=paint_fabric, colour=CORDURA, binding=0.005, wear=0.8,
                                     zips=((0.008, 0.022, 0.059),), bulge=pillow(0.004))

    # The back: rows of webbing across the bag, a zipped pouch on the lower half, and a drag handle at the top.
    for row in range(3):
        v = tall / 2 - 0.05 - row * 0.0508
        u = np.linspace(-0.1, 0.1, 22)
        P, N = back.at(u, np.full_like(u, v), face)
        soft.strip(P, N, np.tile(back.up, (len(u), 1)), 0.025, 0.0012, web, 0.152, arch=arch)
    load(kit, back, tall, face, web)
    t = np.linspace(0, 1, 12)
    P, N = back.at((t - 0.5) * 0.11, tall / 2 - 0.012 + np.sin(np.pi * t) * 0.022, face + 0.002 + np.sin(np.pi * t) * 0.012)
    soft.strip(P, N, np.tile(back.out, (len(t), 1)) * 0.3 + np.tile(back.up, (len(t), 1)) * 0.95, 0.03, 0.003, web, 0.152)


def limb_patch(body, limb, theta, s, w, h, nu=5, nv=5, lift=0.0, relax=1):
    """A patch of the cloth round a limb, `w` wide about the angle `theta` round it and `h` long about `s` along it:
    points and normals, rows down the limb, columns to the right as seen from outside."""
    def reach(si, ti):
        o, d = limb.ray(si, ti)
        hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.4)
        return o, d, (hit[3] if hit[0] is not None else 0.07)
    r0 = reach(s, theta)[2] + lift
    thetas = np.linspace(theta + w / (2 * r0), theta - w / (2 * r0), nu)
    ss = np.linspace(s - h / 2, s + h / 2, nv)
    rays = [[reach(si, ti) for ti in thetas] for si in ss]
    r = np.array([[x[2] for x in row] for row in rays])
    for _ in range(relax):
        q = np.pad(r, 1, mode="edge")
        r = (q[1:-1, 1:-1] * 4 + q[:-2, 1:-1] + q[2:, 1:-1] + q[1:-1, :-2] + q[1:-1, 2:]) / 8
    P = np.array([[rays[i][j][0] + rays[i][j][1] * (r[i, j] + lift) for j in range(nu)] for i in range(nv)])
    N = np.cross(np.gradient(P, axis=1), -np.gradient(P, axis=0))
    N /= np.linalg.norm(N, axis=2, keepdims=True)
    return P, N


def limb_frame(body, limb, theta, s, lift=0.0):
    """A place on a limb's cloth: the point, and the directions right (as seen from outside), up the limb and out."""
    o, d = limb.ray(s, theta)
    hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.4)
    o2, d2 = limb.ray(s, theta - 0.01)
    k = 0 if s < limb.upper else 1
    up = limb.joints[k] - limb.joints[k + 1]
    up /= np.linalg.norm(up)
    return o + d * ((hit[3] if hit[0] is not None else 0.07) + lift), np.cross(up, d), up, d


def belt(kit, body):
    """The belt his sidearm hangs from: stiff webbing with a metal buckle, a moulded holster on his right hip with the
    pistol in it, spare magazines and a tourniquet in front, and a rolled dump pouch behind."""
    soft, hard = kit("soft", "hips"), kit("hard", "hips", 1)
    fine_soft, fine_hard = kit("soft", "hips", 2), kit("hard", "hips", 2)
    spine = bone("Spine")
    z0, z1 = spine.z - 0.078, spine.z - 0.026
    mid = (z0 + z1) / 2
    P, N = body.grid(-math.pi + 0.03, math.pi - 0.03, z0, z1, 61, 4, lift=0.004)
    soft.slab(P, N, 0.006, paint_fabric, round_=0.0025, colour=WEBBING * 0.85, binding=0.004, rows=((0.009, 0.034),), wear=0.5)
    out_of = 0.004 + 0.006
    p, right, up, out = body_frame(body, 0.0, mid, out_of)
    hard.box(p, right, up, 0.058, 0.05, 0.011, paint_metal, round_=0.004, side=paint_metal, colour=STEEL * 0.8, finish=PLASTIC, rough=0.4, wear=0.8)
    fine_hard.box(p + out * 0.011, right, up, 0.03, 0.03, 0.003, paint_metal, round_=0.0012, colour=STEEL, finish=PLASTIC * 1.3, wear=1.0)

    # The holster, on his right hip a little forward of the side seam: `right` there points to his front.
    a = -1.3
    p, right, up, out = body_frame(body, a, mid, out_of)
    hard.box(p + up * 0.012, right, up, 0.06, 0.07, 0.008, paint_polymer, round_=0.003, colour=PLASTIC, rough=0.5, wear=0.6)
    stand = out_of + 0.008
    p = body_frame(body, a, mid, stand)[0]
    drop = p - up * 0.075 + out * 0.004
    hard.box(drop, right, up, 0.058, 0.165, 0.036, paint_polymer, round_=0.008, side=paint_polymer, colour=PLASTIC * 0.9, rough=0.44,
             lines=((0.01, 0.03, 0.038, 0.1), (0.014, 0.036, 0.03, 0.018)), wear=0.8)
    # The pistol in it: the back of the slide above the holster's mouth, and the grip raked back from under it.
    top = drop + up * 0.0825
    hard.box(top + up * 0.012 - right * 0.004 + out * 0.004, right, up, 0.05, 0.028, 0.027, paint_metal, round_=0.004, side=paint_metal,
             colour=STEEL * 0.5, finish=PLASTIC * 0.8, rough=0.36, wear=0.6)
    rake = 0.3
    grip_up = up * math.cos(rake) - right * math.sin(rake)
    grip_right = right * math.cos(rake) + up * math.sin(rake)
    hard.box(top + grip_up * 0.05 - right * 0.03 + out * 0.004, grip_right, grip_up, 0.034, 0.085, 0.028, paint_polymer, round_=0.007,
             side=paint_polymer, colour=PLASTIC * 1.2, rough=0.6, ribs=0.004, wear=0.6)
    fine_soft.box(top + up * 0.002 + out * 0.036 + right * 0.004, right, up, 0.02, 0.05, 0.002, paint_webbing, round_=0.0008, colour=WEBBING, tack=0)

    # Two pistol magazines on his left front.
    for a in (0.72, 0.98):
        P, N = body_patch(body, a, mid - 0.008, 0.034, 0.088, 3, 4, lift=out_of)
        kit("soft", "hips", 1).slab(P, N, 0.026, paint_fabric, round_=0.005, side=paint_fabric, colour=CORDURA, binding=0.004, wear=0.8)
        p, right, up, out = body_frame(body, a, mid + 0.042, out_of + 0.004)
        fine_hard.box(p, right, up, 0.027, 0.02, 0.018, paint_polymer, round_=0.003, side=paint_polymer, colour=PLASTIC * 1.5, rough=0.45, wear=0.9)

    # A tourniquet on the right front, rolled in its holder: black, with the red end of its strap and its windlass.
    a = -0.62
    P, N = body_patch(body, a, mid, 0.125, 0.04, 6, 3, lift=out_of)
    kit("soft", "hips", 1).slab(P, N, 0.03, paint_fabric, round_=0.012, side=paint_fabric, colour=PLASTIC * 1.4, binding=0, hem=0.003, wear=0.4,
                                rows=((0.008, 0.024),))
    p, right, up, out = body_frame(body, a, mid, out_of + 0.03)
    fine_soft.box(p + right * 0.045, right, up, 0.022, 0.03, 0.002, paint_webbing, round_=0.0008, colour=RED, tack=0)
    fine_hard.tube(np.array([p - right * 0.05 + out * 0.004 + up * 0.004, p + right * 0.03 + out * 0.004 + up * 0.004]), 0.0042, paint_polymer,
                   segs=8, colour=PLASTIC * 1.1, rough=0.4)

    # A dump pouch, rolled up, behind his left hip.
    a = 2.25
    P, N = body_patch(body, a, mid - 0.012, 0.115, 0.075, 6, 5, lift=out_of)
    kit("soft", "hips", 1).slab(P, N, 0.042, paint_fabric, round_=0.02, side=paint_fabric, colour=CORDURA, binding=0, hem=0.004, wear=0.7,
                                rows=((0.026, 0.02),), bulge=pillow(0.008))
    C.belt_mid, C.belt_out = mid, out_of


def clothing_extras(kit, body):
    """What is sewn onto the uniform and worn over it: pockets on the sleeves and thighs, and knee pads."""
    arms, legs = limbs()
    printed = bool(STYLE.get("camo"))
    cloth = dict(colour=NAVY * 1.05, binding=0, hem=0.004, wear=0.9, rough=0.9, print_=printed)
    leg_cloth = dict(cloth, colour=trousers_colour() * 1.05, print_=printed and np.allclose(trousers_colour(), NAVY, atol=0.03))

    for side, sx in (("Left", 1.0), ("Right", -1.0)):
        # A pocket on the upper arm with a field of loop tape and a patch on it.
        limb, group = arms[side], f"arm_{side[0]}"
        P, N = limb_patch(body, limb, 0.15 * sx, 0.115, 0.1, 0.125, 6, 7, lift=0.001)
        kit("soft", group, 1).slab(P, N, 0.006, paint_fabric, round_=0.003, velcro=((0.012, 0.03, 0.076, 0.085),), bulge=pillow(0.003), **cloth)
        P, N = limb_patch(body, limb, 0.15 * sx, 0.062, 0.104, 0.034, 6, 3, lift=0.007)
        kit("soft", group, 2).slab(P, N, 0.003, paint_fabric, round_=0.0015, **cloth)
        P, N = limb_patch(body, limb, 0.15 * sx, 0.128, 0.068, 0.045, 4, 3, lift=0.0105)
        text, ground, thread = ((STYLE["patches"][3], accent() * 0.8, PALE * 1.1) if side == "Left" else (STYLE["patches"][4], accent() * 0.8, PALE * 1.1))
        kit("soft", group, 2).slab(P, N, 0.0016, paint_patch, round_=0.0008, text=text, ground=ground, thread=thread)

        # A bellowed cargo pocket on the outside of the thigh, its flap sewn down across the top.
        limb, group = legs[side], f"thigh_{side[0]}"
        P, N = limb_patch(body, limb, 0.1 * sx, 0.235, 0.165, 0.2, 7, 8, lift=0.001)
        kit("soft", group, 1).slab(P, N, 0.014, paint_fabric, round_=0.008, side=paint_fabric, bulge=pillow(0.012), **leg_cloth)
        P, N = limb_patch(body, limb, 0.1 * sx, 0.155, 0.172, 0.062, 7, 4, lift=0.0155)
        kit("soft", group, 1).slab(P, N, 0.004, paint_fabric, round_=0.002, bulge=pillow(0.006), **leg_cloth)

        # The knee pad: a hard cap on a padded backing, held by two elastic straps behind the knee.
        group = f"shin_{side[0]}"
        front = math.pi / 2 * sx
        at = limb.upper + 0.022
        knees = STYLE.get("knees", True)
        padded = knees is True or knees == side.lower()
        armband(kit, body, arms[side], f"arm_{side[0]}")
        if C.rolled:
            sleeve_roll(kit, body, arms[side], f"fore_{side[0]}")
        if padded:
            P, N = limb_patch(body, limb, front, at, 0.15, 0.2, 7, 9, lift=0.002)
            kit("soft", group).slab(P, N, 0.009, paint_fabric, round_=0.006, colour=CORDURA, binding=0.006, wear=1.0)
            P, N = limb_patch(body, limb, front, at - 0.004, 0.112, 0.15, 7, 9, lift=0.011)
            kit("hard", group).slab(P, N, 0.011, paint_polymer, round_=0.009, bulge=pillow(0.013), colour=PLASTIC * 1.25, rough=0.55, wear=1.0,
                                    lines=((0.02, 0.05, 0.072, 0.05),))
        if side == "Left":
            # A watch on his left wrist, worn over the glove's cuff: a blacked steel case, a dark crystal, a nylon strap.
            # The wrist turns and bends under it, so all of it takes the wrist's own weights there.
            arm = arms[side]
            where = arm.length - 0.027
            ring = []
            for t in np.linspace(0, 2 * math.pi, 25):
                o, d = arm.ray(where, t)
                hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.3)
                ring.append(o + d * ((hit[3] if hit[0] is not None else 0.035) + 0.0018))
            WEIGHTS["watch"] = ("average", np.array(ring))
            kit("soft", "watch", 2).tube(np.array(ring), 0.011, paint_webbing, segs=8, caps=False, squash=0.16,
                                         start=arm.joints[2] - arm.joints[1], colour=WEBBING * 0.8, wear=0.3, tack=0)
            p, right, up, out = limb_frame(body, arm, 0.0, where, lift=0.002)
            case = kit("hard", "watch", 2)
            case.lathe(p, out, [(0.0, -0.005), (0.0185, -0.005), (0.0185, 0.0), (0.0215, 0.0015), (0.0215, 0.0075), (0.0195, 0.0102), (0.0172, 0.0106)],
                       paint_metal, segs=24, colour=STEEL * 0.7, finish=PLASTIC * 1.2, rough=0.4, wear=0.5)
            case.lathe(p + out * 0.0104, out, [(0.0174, 0.0), (0.012, 0.0006), (0.0, 0.0008)], paint_glass, segs=24, colour=np.array([0.012, 0.02, 0.03]))
            case.box(p + right * 0.0235 + out * 0.003, up, out, 0.005, 0.005, 0.003, paint_metal, round_=0.001, colour=STEEL * 0.7, finish=PLASTIC * 1.2)
        for ds in ((-0.055, 0.065) if padded else ()):
            ring = []
            for t in np.linspace(0, 2 * math.pi, 28):
                o, d = limb.ray(at + ds, front + t)
                hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.4)
                ring.append(o + d * ((hit[3] if hit[0] is not None else 0.07) + 0.003))
            axis = limb.joints[2] - limb.joints[1]
            kit("soft", group, 1).tube(np.array(ring), 0.011, paint_elastic, segs=8, caps=False, squash=0.22, start=axis, colour=PLASTIC * 1.5)


def armband(kit, body, arm, group):
    """A band of webbing in the team's colour round the upper arm, buckled at the back."""
    if "NO_ACCENT" in STYLE:
        return
    where = min(0.205, arm.upper - 0.062)
    ring = []
    for t in np.linspace(0, 2 * math.pi, 33):
        o, d = arm.ray(where, t)
        hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.4)
        ring.append(hit[3] if hit[0] is not None else 0.055)
    r = np.array(ring)
    for _ in range(4):
        r[1:-1] = np.maximum(r[1:-1], (r[:-2] + r[2:]) / 2)
        r[0] = r[-1] = max(r[0], (r[1] + r[-2]) / 2)
    points = np.array([arm.ray(where, t)[0] + arm.ray(where, t)[1] * (q + 0.0022) for t, q in zip(np.linspace(0, 2 * math.pi, 33), r)])
    axis = arm.joints[1] - arm.joints[0]
    kit("soft", group).tube(points, 0.021, paint_webbing, segs=8, caps=False, squash=0.11, start=axis, colour=accent(), wear=0.7, tack=0)
    p, right, up, out = limb_frame(body, arm, math.pi * 0.5, where, lift=0.004)
    kit("hard", group, 2).box(p, right, up, 0.022, 0.044, 0.005, paint_polymer, round_=0.002, colour=PLASTIC * 1.2, rough=0.45, wear=0.8)


def sleeve_roll(kit, body, arm, group):
    """The band of folded-back cloth at the end of a rolled sleeve: three turns of it, each a little proud of the last."""
    printed = bool(STYLE.get("camo"))
    axis = arm.joints[2] - arm.joints[1]
    rng = np.random.default_rng(len(group) * 31 + ord(group[-1]))
    for k, (back, off, fat) in enumerate(((0.006, 0.0035, 0.0125), (0.022, 0.0075, 0.0140), (0.040, 0.0045, 0.0120))):
        ring = []
        for t in np.linspace(0, 2 * math.pi, 41)[:-1]:
            o, d = arm.ray(C.sleeve_stop - back, t)
            hit = body.tree.ray_cast(o.tolist(), d.tolist(), 0.3)
            ring.append((hit[3] if hit[0] is not None else 0.045))
        r = np.array(ring)
        bumps = np.convolve(np.tile(rng.normal(0, 1, 40), 3), np.hanning(7) / np.hanning(7).sum(), "same")[40:80]
        r = np.convolve(np.tile(r, 3), np.ones(5) / 5, "same")[40:80] + off + bumps * 0.0022
        r = np.append(r, r[0])
        points = np.array([arm.ray(C.sleeve_stop - back + 0.002 * math.sin(3 * t + k), t)[0] + arm.ray(C.sleeve_stop - back, t)[1] * q
                           for t, q in zip(np.linspace(0, 2 * math.pi, 41), r)])
        kit("soft", group).tube(points, fat, paint_fabric, segs=10, caps=False, squash=0.42, start=axis, colour=NAVY * (1.0 - 0.06 * k), binding=0,
                                hem=0.004, wear=0.5, rough=0.92, print_=printed)


# MARK: the collar

def spline(points, count):
    """A smooth curve through the given points."""
    pts = np.asarray(points, np.float64)
    pad = np.concatenate([[2 * pts[0] - pts[1]], pts, [2 * pts[-1] - pts[-2]]])
    out = []
    for x in np.linspace(0, len(pts) - 1, count):
        i = min(int(x), len(pts) - 2)
        f = x - i
        a, b, c, d = pad[i], pad[i + 1], pad[i + 2], pad[i + 3]
        out.append(0.5 * ((2 * b) + (-a + c) * f + (2 * a - 5 * b + 4 * c - d) * f * f + (-a + 3 * b - 3 * c + d) * f ** 3))
    return np.array(out)


def collar(kit, head_ob, shirt):
    """The shirt's collar: a low band sewn to its neckline that stands close round the neck, with a short zip at the
    throat. It is weighted as the cloth and the skin under it are, so it turns and bends with the neck."""
    neck, crown = np.array(bone("Neck")), np.array(bone("Head"))
    axis = (crown - neck) / np.linalg.norm(crown - neck)
    front = np.array([0.0, -1.0, 0.0])
    front -= axis * (front @ axis)
    front /= np.linalg.norm(front)
    left = np.cross(axis, front)
    trees = {}
    for name, ob in (("skin", head_ob), ("cloth", shirt)):
        co = coords(ob.data)
        trees[name] = BVHTree.FromPolygons(list(map(tuple, co.tolist())), [tuple(q.vertices) for q in ob.data.polygons], epsilon=0.0)

    def reach(which, s, phi):
        """How far out from the middle of the neck the skin or the cloth is, a height up it and a direction round it."""
        way = front * math.cos(phi) + left * math.sin(phi)
        hit = trees[which].ray_cast((neck + axis * s).tolist(), way.tolist(), 0.25)
        return hit[3] if hit[0] is not None else None

    # The shirt's neckline: how far up the neck its edge is in each direction round it.
    bm = bmesh.new()
    bm.from_mesh(shirt.data)
    rim = np.array([w.co[:] for w in bm.verts if w.is_boundary and abs(w.co.x) < 0.16 and w.co.z > neck[2] - 0.12])
    bm.free()
    rel = rim - neck
    up_it, round_it = rel @ axis, np.arctan2(rel @ left, rel @ front)
    order = np.argsort(round_it)
    neckline = lambda phi: float(np.interp(phi, round_it[order], up_it[order], period=2 * math.pi))
    C.neck = (neck, axis, front, left, neckline)
    tall = 0.031
    if up_it.min() > 0.04:
        # The shirt has a high collar of its own: only a hem along its edge, a lining down inside it, and the zip.
        n = 73
        phis = np.linspace(0, 2 * math.pi, n)
        edges = np.array([neckline(f) for f in phis])
        round_ = np.cos(phis)[:, None] * front + np.sin(phis)[:, None] * left

        def off(below):
            r = np.array([reach("cloth", e - max(below, 0.002), f) or np.nan for e, f in zip(edges, phis)])
            r = np.where(np.isfinite(r), r, np.nanmedian(r))
            for _ in range(2):
                r = (np.roll(r[:-1], 1) + 2 * r[:-1] + np.roll(r[:-1], -1)) / 4
                r = np.append(r, r[0])
            return r

        def ring(depths, more):
            return np.array([neck + (edges - d)[:, None] * axis + (off(d) + more)[:, None] * round_ for d in depths])
        hem = kit("soft", "hem")
        P = ring((-0.0012, 0.0015, 0.0045, 0.0075), 0.0002)
        N = np.broadcast_to(round_, P.shape)
        hem.slab(P, N, 0.0018, paint_fabric, round_=0.0010, sink=0.004, colour=KNIT * 1.08, binding=0, hem=0.002, wear=0.3, rough=0.84)
        P = ring((-0.0010, 0.006, 0.014, 0.024, 0.036), -0.0028)
        hem.slab(P, -np.broadcast_to(round_, P.shape), 0.0008, paint_fabric, round_=0.0004, sink=0.0005, colour=KNIT * 0.8, binding=0, hem=0, wear=0.1,
                 rough=0.9)
        line = np.array([neck + axis * (edges[0] - d) + front * ((reach("cloth", edges[0] - max(d, 0.002), 0.0) or 0.055) + 0.0014) for d in np.linspace(0.0, 0.145, 24)])
        down = np.gradient(line, axis=0)
        way = np.cross(down, left)
        way /= np.linalg.norm(way, axis=1, keepdims=True)
        width = 0.012
        P = np.stack([line - left * width / 2, line, line + left * width / 2])
        hem.slab(P, np.broadcast_to(way, P.shape), 0.0012, paint_fabric, round_=0.0006, colour=KNIT * 0.8, binding=0, hem=0, wear=0.1, rough=0.8,
                 zips=((0.0, width / 2, 1.0),))
        log(f"collar: the shirt's own, {edges.min() * 1000:.0f} to {edges.max() * 1000:.0f} mm up the neck, hemmed and lined")
        if STYLE.get("scarf"):
            return          # (the zip's pull would come through it)
        kit("hard", "hem", 2).box(line[1] + way[1] * 0.001, left, axis, 0.0055, 0.0085, 0.003, paint_metal, round_=0.0012, colour=STEEL * 0.6, finish=PLASTIC, rough=0.4)
        kit("soft", "hem", 2).box(line[3] + way[3] * 0.003, left, axis, 0.0055, 0.019, 0.0022, paint_rubber, round_=0.001, colour=PLASTIC * 1.6, rough=0.8)
        return

    def height(phi):
        """How high the collar stands above the neckline in a direction: less where the jaw comes down to meet it."""
        edge, least = neckline(phi), None
        for s in np.arange(edge + 0.004, edge + tall + 0.014, 0.002):
            r = reach("skin", s, phi)
            if r is None:
                continue
            if least is not None and r > least + 0.005:
                return max(0.012, min(tall, s - 0.01 - edge))
            least = r if least is None else min(least, r)
        return tall

    def footing(step, phi, high=tall, before=0.06):
        """Where the collar lies, `step` of its height above the neckline (below it when negative): on the cloth below
        the shirt's edge; above it, as far off the skin as the shirt is at its edge, closing in toward the top."""
        edge = neckline(phi)
        s = edge + step * (high if step > 0 else tall)
        skin, cloth = reach("skin", s, phi), reach("cloth", s, phi)
        if step <= 0:
            return ((cloth + 0.001) if cloth else (skin + 0.008) if skin else before), s
        under, over = reach("skin", edge - 0.002, phi), reach("cloth", edge - 0.002, phi)
        base = min(max((over - under) if under and over else 0.007, 0.004), 0.011) + 0.001
        return (skin if skin else before) + 0.0024 + (base - 0.0024) * (1 - step) ** 1.6, s

    steps = [1.0, 0.8, 0.56, 0.32, 0.12, -0.1, -0.27]
    n = 61
    throat = reach("skin", neckline(0.0) + tall * 0.5, 0.0) or 0.055
    R, S, PHI = np.zeros((len(steps), n)), np.zeros((len(steps), n)), np.zeros((len(steps), n))
    high = np.array([height(2 * math.pi * j / (n - 1)) for j in range(n)])
    for _ in range(6):
        pad = np.pad(high, 1, mode="edge")
        high = np.minimum(high, (pad[:-2] + 2 * pad[1:-1] + pad[2:]) / 4)
    for _ in range(4):
        pad = np.pad(high, 1, mode="edge")
        high = (pad[:-2] + 2 * pad[1:-1] + pad[2:]) / 4
    for k, step in enumerate(steps):
        # Open in a narrow V at the throat, above where the zip's slider sits.
        gap = (0.0012 + 0.0058 * float(smooth(0.3, 1.0, step))) / throat
        for j in range(n):
            PHI[k, j] = gap + (2 * math.pi - 2 * gap) * j / (n - 1)
            R[k, j], S[k, j] = footing(step, PHI[k, j], high[j], R[k - 1, j] if k else 0.06)
    # The neck narrows upward from its base; where a ray found the jaw instead, the collar does not follow it out.
    for k in range(len(steps) - 2, -1, -1):
        if steps[k] > 0:
            R[k] = np.minimum(R[k], R[k + 1] + 0.0012)
    for _ in range(2):
        pad = np.pad(R, ((0, 0), (1, 1)), mode="edge")
        R = (pad[:, :-2] + 2 * pad[:, 1:-1] + pad[:, 2:]) / 4
    P = neck + S[..., None] * axis + R[..., None] * (np.cos(PHI)[..., None] * front + np.sin(PHI)[..., None] * left)
    N = np.cross(np.gradient(P, axis=1), -np.gradient(P, axis=0))
    N /= np.linalg.norm(N, axis=2, keepdims=True)
    band = kit("soft", "collar")
    band.slab(P, N, 0.003, paint_fabric, round_=0.0022, sink=0.004, colour=KNIT * 1.08, binding=0, hem=0.0035, wear=0.3, rough=0.84)
    log(f"collar: the neckline is {up_it.min() * 1000:.0f} to {up_it.max() * 1000:.0f} mm up the neck from its joint; "
        f"the collar stands {high.min() * 1000:.0f} to {high.max() * 1000:.0f} mm above it, {R[0].min() * 1000:.0f} to {R[0].max() * 1000:.0f} mm out at its top")

    # The zip: its tape and teeth down the throat, from inside the collar to under the carrier.
    line = []
    for step in np.linspace(0.9, -4.6, 24):
        r, s = footing(step, 0.0)
        line.append(neck + axis * s + front * (r - (0.0006 if step > 0 else 0.0004)))
    line = np.array(line)
    down = np.gradient(line, axis=0)
    down /= np.linalg.norm(down, axis=1, keepdims=True)
    way = np.cross(down, left)
    way /= np.linalg.norm(way, axis=1, keepdims=True)
    width = 0.012
    P = np.stack([line - left * width / 2, line, line + left * width / 2])
    band.slab(P, np.broadcast_to(way, P.shape), 0.0012, paint_fabric, round_=0.0006, colour=KNIT * 0.8, binding=0, hem=0, wear=0.1, rough=0.8,
              zips=((0.0, width / 2, 1.0),))
    # Its slider at the foot of the V, and the rubber tab that pulls it.
    r, s = footing(0.34, 0.0)
    at = neck + axis * s + front * (r + 0.0006)
    kit("hard", "collar", 2).box(at, left, axis, 0.0055, 0.0085, 0.003, paint_metal, round_=0.0012, colour=STEEL * 0.6, finish=PLASTIC, rough=0.4)
    r, s = footing(0.34 - 0.015 / tall, 0.0)
    kit("soft", "collar", 2).box(neck + axis * s + front * (r + 0.0026), left, axis, 0.0055, 0.019, 0.0022, paint_rubber, round_=0.001,
                                 colour=PLASTIC * 1.6, rough=0.8)


def hide_neck(head_ob):
    """Takes away the skin that the shirt covers: when the shoulders move, it would show through the cloth."""
    neck, axis, front, left, neckline = C.neck
    bm = bmesh.new()
    bm.from_mesh(head_ob.data)
    gone = []
    for w in bm.verts:
        rel = np.array(w.co[:]) - neck
        up_it = float(rel @ axis)
        depth = neckline(math.atan2(rel @ left, rel @ front)) + 0.002 - up_it
        if up_it < 0.06 and depth > 0.034:
            gone.append(w)
        elif up_it < 0.06 and depth > 0:
            # Down inside the collar it is drawn in, clear of the cloth: a thin neck in a wide collar shows its foot.
            across = rel - axis * up_it
            w.co = w.co - Vector((across / max(np.linalg.norm(across), 1e-6) * 0.0055 * min(depth / 0.012, 1.0)).tolist())
    bmesh.ops.delete(bm, geom=gone, context="VERTS")
    bm.to_mesh(head_ob.data)
    bm.free()
    log(f"neck: {len(gone)} vertices under the shirt removed")


# MARK: the helmet

HELMET = np.array([0.0150, 0.0175, 0.0240])


def paint_shell(t, colour, edge, wear=0.6):
    """A helmet's shell: matt paint with a slight orange peel, chipped back to the grey composite near its edge, which
    has a rubber trim folded round it. `edge` is how far down the picture the edge is; under it is the underside."""
    peel = t.noise(0.0012)
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.035 * peel + 0.05 * t.noise(0.04))[..., None]
    t.height[:] = peel * 0.000015
    t.rough[:] = 0.62 + 0.04 * peel
    t.metal[:] = 0
    t.ao[:] = 1
    below = t.Y - edge
    trim = smooth(-0.005, -0.004, below)
    chip = np.clip(smooth(-0.022, -0.004, below) * (0.1 + 0.5 * t.noise(0.003)) + np.clip(t.noise(0.004, stretch=3.0) - 2.3, 0, 1), 0, 1) * wear * (1 - trim)
    t.albedo[:] = t.albedo * (1 - chip[..., None]) + np.array([0.11, 0.11, 0.115], np.float32) * chip[..., None]
    t.height[:] -= chip * 0.00012
    t.albedo[:] = t.albedo * (1 - trim[..., None]) + (PLASTIC * 1.2).astype(np.float32) * trim[..., None]
    t.rough[:] = t.rough * (1 - trim) + 0.8 * trim
    t.height[:] += trim * 0.0006
    t.ao[:] *= 1 - 0.3 * np.exp(-((below + 0.0052) / 0.0008) ** 2)
    dusty = np.clip(t.noise(0.03) * 0.5, 0, 1)[..., None] * 0.05
    t.albedo[:] = t.albedo * (1 - dusty) + DUST.astype(np.float32) * dusty


class Helmet:
    """A high-cut helmet fitted to this head: a rounded shell (squarer than an ellipsoid, as a skull is) sized from the
    scalp, whose edge runs level over the brow, arches up over each ear and drops to the nape. A direction round it is
    `phi` (0 to the front, positive toward his left); `t` runs from its edge (0) up to its crown (1)."""
    POWER = 2.3
    LINER, SHELL = 0.014, 0.008

    def __init__(self, head_ob, eye_z):
        p = coords(head_ob.data)
        self.eye_z = eye_z
        skull = p[(p[:, 2] > eye_z + 0.045) & (np.abs(p[:, 0]) < 0.082)]
        self.c = np.array([0.0, (skull[:, 1].min() + skull[:, 1].max()) / 2, eye_z + 0.03])
        self.rx = np.abs(skull[:, 0]).max()
        self.rf, self.rb = self.c[1] - skull[:, 1].min(), skull[:, 1].max() - self.c[1]
        self.rz = p[:, 2].max() - self.c[2]
        # Out until the whole scalp above its edge is inside the liner.
        self.grow = 0.0
        scalp = p[(p[:, 2] > eye_z + 0.02) & (np.abs(p[:, 0]) < self.rx + 0.004)]
        phi = np.arctan2(scalp[:, 0], -(scalp[:, 1] - self.c[1]))
        covered = scalp[scalp[:, 2] > self.edge(phi) + 0.004]
        d = covered - self.c
        dist = np.linalg.norm(d, axis=1)
        for _ in range(60):
            clear = self.radius(d / dist[:, None]) - dist
            if clear.min() >= 0.003:
                break
            self.grow += 0.001
        log(f"helmet: {2 * (self.rx + self.grow + self.LINER + self.SHELL) * 100:.1f} cm wide, "
            f"{(self.rf + self.rb + 2 * (self.grow + self.LINER + self.SHELL)) * 100:.1f} long, the scalp at least {clear.min() * 1000:.1f} mm inside its liner")

    def edge(self, phi):
        """The height of the helmet's edge in a direction."""
        a = np.abs(np.arctan2(np.sin(phi), np.cos(phi)))
        return self.eye_z + 0.042 + 0.024 * np.exp(-((a - 1.75) / 0.42) ** 2) - 0.056 * smooth(2.25, 2.95, a)

    def radius(self, d, off=0.0):
        """How far the inside of the liner is from the centre along the unit direction `d`, plus `off`."""
        ry = np.where(d[..., 1] < 0, self.rf, self.rb) + self.grow
        q = (np.abs(d[..., 0]) / (self.rx + self.grow)) ** self.POWER + (np.abs(d[..., 1]) / ry) ** self.POWER + (np.abs(d[..., 2]) / (self.rz + self.grow)) ** self.POWER
        return q ** (-1 / self.POWER) + off

    def at(self, phi, t, lift=0.0, depth=0.0):
        """A point of the outside of the shell and the way out there. `lift` raises the point off the shell; `depth`
        sinks it toward the middle of the head instead: the shell is SHELL deep and the liner under it LINER."""
        phi, t = np.broadcast_arrays(np.asarray(phi, np.float64), np.asarray(t, np.float64))
        off = self.LINER + self.SHELL
        up = np.array([0.0, 0.0, 1.0])

        def aim(f, theta):
            return np.stack([np.sin(f), -np.cos(f), np.zeros_like(f)], axis=-1) * np.cos(theta)[..., None] + up * np.sin(theta)[..., None]
        # Where the edge is in this direction, as an angle up from level: found by halving.
        lo, hi = np.full(phi.shape, -0.6), np.full(phi.shape, 1.2)
        goal = self.edge(phi)
        for _ in range(30):
            mid = (lo + hi) / 2
            z = self.c[2] + self.radius(aim(phi, mid), off) * np.sin(mid)
            lo, hi = np.where(z < goal, mid, lo), np.where(z < goal, hi, mid)
        theta = lo + (math.pi / 2 - lo) * t
        d = aim(phi, theta)
        p = self.c + d * self.radius(d, off)[..., None]
        # The way out, from the surface either side.
        e = 1e-3
        d1, d2 = aim(phi, theta + e), aim(phi + e, theta)
        n = np.cross(self.c + d2 * self.radius(d2, off)[..., None] - p, self.c + d1 * self.radius(d1, off)[..., None] - p)
        n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-12
        if depth:
            p = self.c + d * self.radius(d, off - depth)[..., None]
        lift = np.asarray(lift, np.float64)
        return p + n * (lift[..., None] if lift.ndim else lift), n

    def patch(self, phi0, phi1, t0, t1, n_phi, n_t, lift=0.0):
        """A patch of the shell: rows from the top down, columns to the right as seen from outside."""
        phi, t = np.meshgrid(np.linspace(phi0, phi1, n_phi), np.linspace(t1, t0, n_t))
        return self.at(phi, t, lift)

    def frame(self, phi, t, lift=0.0):
        """A place on the shell: the point, and the directions right (as seen from outside), up and out there."""
        p, n = self.at(phi, t, lift)
        q = self.at(phi + 0.01, t, lift)[0]
        right = (q - p) / np.linalg.norm(q - p)
        return p, right, np.cross(n, right), n

    def build(self, hard, soft, segs=72, rows=16, paint=paint_shell, params=None):
        """The shell: its outside and its edge, turned under; and inside it the foam liner, far enough up that no one
        sees past it."""
        phis = np.linspace(-math.pi, math.pi, segs + 1)[:-1]
        ts = np.linspace(0, 1, rows + 1)[:-1]
        P = self.at(phis[None, :], ts[:, None])[0]
        Nr = self.at(phis, 0.0)[1]
        girth = 2 * math.pi * (self.rx + self.grow + self.LINER + self.SHELL)
        run = np.concatenate([[0.0], np.cumsum(np.linalg.norm(P[1:, 0] - P[:-1, 0], axis=1))])
        pole = self.at(0.0, 1.0)[0]
        length = run[-1] + np.linalg.norm(pole - P[-1, 0])
        chart = hard.painted(girth, length + 0.02, paint, dict(params or {"colour": HELMET}, edge=length))
        u = lambda j: girth * j / segs
        b = lambda i: length - run[i]

        def ring(gear, points):
            return [gear.bm.verts.new(q) for q in points]

        def band(gear, rings, chart, vs):
            for r in range(len(rings) - 1):
                for j in range(segs):
                    k = (j + 1) % segs
                    gear.face([rings[r][j], rings[r + 1][j], rings[r + 1][k], rings[r][k]], chart,
                              [(u(j), vs[r]), (u(j), vs[r + 1]), (u(j + 1), vs[r + 1]), (u(j + 1), vs[r])])
        V = [ring(hard, P[i]) for i in range(len(ts))]
        top = hard.bm.verts.new(pole)
        for i in range(len(ts) - 1):
            for j in range(segs):
                k = (j + 1) % segs
                hard.face([V[i][j], V[i][k], V[i + 1][k], V[i + 1][j]], chart, [(u(j), b(i)), (u(j + 1), b(i)), (u(j + 1), b(i + 1)), (u(j), b(i + 1))])
        last = len(ts) - 1
        for j in range(segs):
            k = (j + 1) % segs
            hard.face([V[last][j], V[last][k], top], chart, [(u(j), b(last)), (u(j + 1), b(last)), (u(j + 0.5), 0.0)])
        # The edge, turned under, and the inside of the shell up to where the liner starts.
        down = np.array([0.0, 0.0, -1.0])
        step = self.at(phis, 0.03, depth=self.SHELL)[0]
        band(hard, [V[0], ring(hard, P[0] + down * 0.003 - Nr * 0.002), ring(hard, P[0] + down * 0.003 - Nr * (self.SHELL - 0.002)),
                    ring(hard, P[0] - Nr * self.SHELL), ring(hard, step)], chart, [length, length + 0.004, length + 0.009, length + 0.012, length + 0.018])
        deep = self.SHELL + self.LINER
        inside = [step, self.at(phis, 0.03, depth=deep - 0.004)[0], self.at(phis, 0.075, depth=deep)[0], self.at(phis, 0.3, depth=deep)[0],
                  self.at(phis, 0.62, depth=deep)[0]]
        vs = np.concatenate([[0.0], np.cumsum([np.linalg.norm(q1 - q0, axis=1).max() for q0, q1 in zip(inside, inside[1:])])])
        foam = soft.painted(girth, float(vs[-1]), paint_rubber, {"colour": PLASTIC * 1.25, "rough": 0.96})
        band(soft, [ring(soft, q) for q in inside], foam, vs)


def headset(kit, head, helmet, L, on_face, band=False):
    """Ear defenders with a microphone on a boom: hung from the helmet's rails or, with `band`, from a sprung band over
    the head."""
    global GROUP
    before, GROUP = GROUP, "headset"
    eye_z = L["eye_z"]
    hs_hard, hs_soft = kit("hard", "head"), kit("soft", "head", 1)
    hs_fine_hard, hs_fine_soft = kit("hard", "head", 2), kit("soft", "head", 2)
    # The headset: a cup over each ear on an arm from the rail, and a microphone on a boom from the left one.
    ears = {}
    for side in (1.0, -1.0):
        ear = head[(head[:, 0] * side > helmet.rx + 0.004) & (np.abs(head[:, 2] - eye_z) < 0.045)]
        mid = np.array([side * (np.abs(ear[:, 0]).max() - 0.006), ear[:, 1].mean(), ear[:, 2].mean() - 0.002])
        ears[side] = mid
        right, up = np.array([0.0, side, 0.0]), np.array([0.0, 0.0, 1.0])
        out = np.array([side, 0.0, 0.0])
        hs_hard.box(mid, right, up, 0.064, 0.09, 0.034, paint_polymer, nu=7, nv=9, oval=0.55, round_=0.015, colour=PLASTIC * 1.1,
                 rough=0.52, lines=((0.016, 0.022, 0.032, 0.046),), wear=0.25, bulge=pillow(0.006))
        hs_soft.box(mid - out * 0.014, right, up, 0.072, 0.098, 0.014, paint_leather, nu=7, nv=9, oval=0.55, round_=0.007,
                 colour=PLASTIC * 0.9, rough=0.6, wear=0.2)
        if band:
            continue
        rail = helmet.at(1.6 * side, 0.1, 0.008)[0]
        hs_fine_hard.tube(spline([mid + up * 0.04 + out * 0.02, (mid + rail) / 2 + out * 0.016, rail], 8),
                       0.004, paint_metal, segs=8, colour=STEEL * 0.6, finish=PLASTIC, rough=0.4)
    mouth = L["mouth"]
    start = ears[1.0] + np.array([0.02, -0.03, -0.035])
    boom = spline([start, on_face(np.array([0.062, mouth[1] + 0.03, mouth[2] + 0.008]), 0.016)[0],
                   on_face(np.array([0.03, mouth[1] - 0.01, mouth[2] - 0.004]), 0.022)[0]], 14)
    hs_fine_hard.tube(boom, 0.0028, paint_rubber, segs=7, colour=PLASTIC, rough=0.6)
    aim = boom[-1] - boom[-2]
    hs_fine_soft.lathe(boom[-1] - aim / np.linalg.norm(aim) * 0.004, aim, [(0.0, 0.0), (0.0055, 0.0012), (0.0092, 0.0048), (0.0108, 0.011), (0.0095, 0.0172), (0.006, 0.0208), (0.0, 0.0222)],
                    paint_rubber, segs=20, colour=PLASTIC * 1.6, rough=0.98)
    C.headset = ears[1.0] + np.array([0.012, 0.0, -0.046])
    if band:
        a, b = ears[1.0] + np.array([0.004, 0.0, 0.03]), ears[-1.0] + np.array([-0.004, 0.0, 0.03])
        path = []
        for t in np.linspace(0, math.pi, 25):
            d = np.array([math.cos(t), 0.0, math.sin(t)])
            o = np.array([0.0, (a[1] + b[1]) / 2, eye_z + 0.02])
            path.append((o, d))
        reach = []
        for o, d in path:
            q = o + d * 0.3
            tree = C.head_tree
            hit = tree.ray_cast(q.tolist(), (-d).tolist(), 0.3)
            reach.append((0.3 - hit[3]) if hit[0] is not None else 0.08)
        reach = np.array(reach) + 0.010
        for _ in range(6):
            reach[1:-1] = np.maximum(reach[1:-1], (reach[:-2] + reach[2:]) / 2)
        line = np.array([o + d * r for (o, d), r in zip(path, reach)])
        line[0], line[-1] = a, b
        across = np.array([0.0, 1.0, 0.0])
        hs_soft.tube(line, 0.0135, paint_leather, segs=10, caps=True, squash=0.36, start=across, colour=PLASTIC * 1.2, rough=0.6, wear=0.4)
        for side in (1.0, -1.0):
            at = ears[side] + np.array([side * 0.006, 0.0, 0.05])
            hs_hard.box(at, np.array([0.0, side, 0.0]), np.array([0.0, 0.0, 1.0]), 0.018, 0.04, 0.007, paint_metal, round_=0.002,
                        colour=STEEL * 0.6, finish=PLASTIC, rough=0.4, wear=0.8)
    GROUP = before


def headgear(kit, head_ob, eyes_ob):
    """The helmet and what is on it: rails, a shroud, loop panels, goggles pushed up, a chin strap and a nape pad, and
    the headset with its microphone."""
    L = face_landmarks(head_ob, eyes_ob)
    global GROUP
    GROUP = "helmet"
    helmet = Helmet(head_ob, L["eye_z"])
    C.helmet = helmet
    hard, soft = kit("hard", "head"), kit("soft", "head", 1)
    fine_hard, fine_soft = kit("hard", "head", 2), kit("soft", "head", 2)
    helmet.build(hard, soft)
    head = coords(head_ob.data)
    tree = BVHTree.FromPolygons(list(map(tuple, head.tolist())), [tuple(q.vertices) for q in head_ob.data.polygons], epsilon=0.0)
    centre = np.array([0.0, helmet.c[1], L["eye_z"] - 0.01])
    eye_z = L["eye_z"]

    def on_face(point, lift=0.002):
        """The place on his skin in line with a point, as seen from the middle of his head, and the way out there. It
        is found from outside coming in: from inside, the mouth is in the way."""
        d = np.asarray(point, np.float64) - centre
        d /= np.linalg.norm(d)
        out = [0.35 - hit[3] for hit in (q.ray_cast((centre + d * 0.35).tolist(), (-d).tolist(), 0.35) for q in [tree] + C.covers) if hit[0] is not None]
        return centre + d * ((max(out) if out else 0.09) + lift), d

    def spot(phi, z, lift=0.003):
        """The same, for a direction round his head and a height."""
        return on_face(np.array([0.1 * math.sin(phi), helmet.c[1] - 0.1 * math.cos(phi), z]), lift)[0]

    def strap(gear, points, count, width=0.018):
        path = spline(points, count)
        N = np.array([on_face(q)[1] for q in path])
        for _ in range(2):
            N[1:-1] = (N[:-2] + 2 * N[1:-1] + N[2:]) / 4
        N /= np.linalg.norm(N, axis=1, keepdims=True)
        across = np.cross(np.gradient(path, axis=0), N)
        gear.strip(path, N, across / np.linalg.norm(across, axis=1, keepdims=True), width, 0.0014, C.web, 0.152)

    # Loop tape on the crown, the sides and the back; a rail along the edge each side; the shroud on the brow.
    for f0, f1, t0, t1 in ((-0.42, 0.42, 0.66, 0.92), (0.62, 1.25, 0.42, 0.72), (-1.25, -0.62, 0.42, 0.72), (2.5, 3.78, 0.3, 0.66)):
        P, N = helmet.patch(f0, f1, t0, t1, 9, 6)
        soft.slab(P, N, 0.0016, paint_fabric, round_=0.0008, colour=CORDURA * 0.9, binding=0, hem=0.003, velcro=((0.002, 0.002, 1.0, 1.0),), wear=0.4)
    for side in (1.0, -1.0):
        f = np.linspace(0.78, 2.35, 16) * side
        P, N = helmet.at(np.stack([f, f]), np.stack([np.full(16, 0.17), np.full(16, 0.065)]))
        if side < 0:
            P, N = P[:, ::-1], N[:, ::-1]
        hard.slab(P, N, 0.0085, paint_polymer, round_=0.003, colour=PLASTIC, rough=0.5, wear=0.6,
                  lines=tuple((0.012 + k * 0.024, 0.005, 0.016, 0.008) for k in range(6)))
    P, N = helmet.patch(-0.19, 0.19, 0.05, 0.36, 5, 5)
    hard.slab(P, N, 0.008, paint_metal, round_=0.003, colour=STEEL * 0.7, finish=PLASTIC, rough=0.42, wear=0.18)
    p, right, up, out = helmet.frame(0.0, 0.19, 0.008)
    fine_hard.box(p, right, up, 0.026, 0.026, 0.004, paint_polymer, round_=0.0015, colour=PLASTIC * 0.7, rough=0.5, lines=((0.004, 0.004, 0.018, 0.018),))
    # Shock cord from the shroud back to each rail, to hold a night-vision mount down.
    for side in (1.0, -1.0):
        path = np.array([helmet.at(f * side, t, 0.0025)[0] for f, t in zip(np.linspace(0.2, 0.8, 9), np.linspace(0.3, 0.2, 9))])
        fine_soft.tube(path, 0.002, paint_elastic, segs=6, caps=False, colour=PLASTIC * 1.6)

    # A band in the team's colour round the shell behind the goggles' strap, and a marker panel on the back.
    f = np.linspace(0.55, 2 * math.pi - 0.55, 60)
    P, N = helmet.at(f, np.full(len(f), 0.285), 0.0003)
    up = helmet.at(f, np.full(len(f), 0.30), 0.0)[0] - P
    band = soft.painted(0.152 + 0.02, 0.014, paint_webbing, {"colour": accent(), "tack": 0, "wear": 0.6}, "team band")
    soft.strip(P, N, up / np.linalg.norm(up, axis=1, keepdims=True), 0.014, 0.0010, band, 0.152)

    # Goggles pushed up on the front of the helmet: a frame shaped to a face, with a notch for the nose that sits over
    # the shroud; a dark lens set in it; and a wide strap round the back.
    def goggles(shrink, inset, n_t, lift):
        phi = np.linspace(-0.74, 0.74, 19) * shrink
        half = 0.165 * (1 - 0.5 * np.abs(phi / 0.74) ** 3)
        low = 0.475 - half + 0.065 * np.exp(-(phi / 0.12) ** 2) + inset
        high = 0.475 + half * 0.92 - inset
        t = high[None, :] + (low - high)[None, :] * np.linspace(0, 1, n_t)[:, None]
        return helmet.at(np.broadcast_to(phi, t.shape), t, lift)
    if STYLE.get("goggles", True):
        P, N = goggles(1.0, 0.0, 7, 0.002)
        hard.slab(P, N, 0.02, paint_polymer, round_=0.009, colour=PLASTIC * 0.9, rough=0.55, wear=0.4)
        P, N = goggles(0.87, 0.03, 6, 0.0195)
        hard.slab(P, N, 0.003, paint_glass, round_=0.0025, bulge=pillow(0.003), colour=np.array([0.010, 0.014, 0.020]))
        f = np.concatenate([np.linspace(0.74, math.pi, 22), np.linspace(-math.pi, -0.74, 22)[1:]])
        P, N = helmet.at(f, np.full(len(f), 0.47), 0.0)
        up = helmet.at(f, np.full(len(f), 0.49), 0.0)[0] - P
        soft.strip(P, N, up / np.linalg.norm(up, axis=1, keepdims=True), 0.03, 0.0015, C.web, 0.152)

    mouth = L["mouth"]
    if STYLE["headset"]:
        headset(kit, head, helmet, L, on_face)

    # The chin strap: from inside the shell in front of and behind each ear, joined under it by a buckle, then along
    # the jaw and under the chin, where it is padded.
    low = head[(np.abs(head[:, 0]) < 0.01) & (head[:, 2] < mouth[2] - 0.02) & (head[:, 2] > mouth[2] - 0.05)]
    chin = low[np.argmin(low[:, 1])]
    below = on_face(np.array([0.0, chin[1] + 0.03, chin[2] - 0.045]), 0.003)[0]
    joins = {}
    for side in (1.0, -1.0):
        joins[side] = under = spot(1.4 * side, eye_z - 0.085)
        inside = lambda f: helmet.at(f * side, 0.03, depth=Helmet.SHELL + Helmet.LINER * 0.5)[0]
        strap(soft, [inside(0.95), spot(1.05 * side, eye_z + 0.005), spot(1.2 * side, eye_z - 0.045), under], 12)
        strap(soft, [inside(2.2), spot(2.05 * side, eye_z + 0.0), spot(1.85 * side, eye_z - 0.05), under], 12)
        # Where they join: a buckle on his left, a slider on his right.
        p, d = on_face(under, 0.0045)
        along = below - under
        along -= d * (along @ d)
        along /= np.linalg.norm(along)
        w, h = (0.03, 0.022) if side > 0 else (0.012, 0.024)
        fine_hard.box(p, along, np.cross(d, along), w, h, 0.006, paint_polymer, round_=0.0025, colour=PLASTIC, rough=0.45,
                      lines=((0.004, 0.004, w - 0.008, h - 0.008),))
    way = [joins[1.0]] + [on_face(joins[1.0] + (below - joins[1.0]) * x, 0.003)[0] for x in (0.3, 0.6, 0.85)] + [below]
    way += [on_face(joins[-1.0] + (below - joins[-1.0]) * x, 0.003)[0] for x in (0.85, 0.6, 0.3)] + [joins[-1.0]]
    strap(soft, way, 25)
    rows = []
    for dy in np.linspace(-0.013, 0.013, 3):
        rows.append([on_face(below + np.array([x, dy, 0.0]), 0.0045) for x in np.linspace(-0.026, 0.026, 5)])
    soft.slab(np.array([[q for q, _ in r] for r in rows]), np.array([[n for _, n in r] for r in rows]), 0.004, paint_leather, round_=0.002,
              colour=PLASTIC * 1.1, rough=0.6)

    # The nape pad of the harness inside it, under the back edge, with the dial that tightens it.
    rear = float(helmet.edge(np.array(math.pi)))
    rows = []
    for dz in np.linspace(0.014, -0.022, 4):
        rows.append([on_face(np.array([0.1 * math.sin(f), helmet.c[1] - 0.1 * math.cos(f), rear - 0.002 + dz]), 0.002)
                     for f in np.linspace(math.pi - 0.66, math.pi + 0.66, 9)])
    soft.slab(np.array([[q for q, _ in r] for r in rows]), np.array([[n for _, n in r] for r in rows]), 0.008, paint_fabric, round_=0.004,
              colour=PLASTIC * 1.3, binding=0.004, wear=0.3)
    p, d = on_face(np.array([0.0, helmet.c[1] + 0.1, rear - 0.006]), 0.0095)
    fine_hard.lathe(p, d, [(0.013, 0.0), (0.0145, 0.002), (0.0145, 0.006), (0.012, 0.008), (0.0, 0.008)], paint_polymer, segs=18,
                    colour=PLASTIC, rough=0.5, ribs=0.004)
    for side in (1.0, -1.0):
        f = math.pi - 0.6 * side
        strap(soft, [spot(f, rear + 0.006), helmet.at(f, 0.05, depth=Helmet.SHELL + Helmet.LINER * 0.5)[0]], 5, width=0.015)
    GROUP = "base"
    return helmet


# MARK: what else is worn on the head and the neck

def paint_knit(t, colour, rib=0.0052, wear=0.4, hem=0.0):
    """Ribbed wool knit: ribs running down the picture, each a column of V stitches."""
    x = t.X / rib
    column = np.cos(2 * np.pi * x)
    v = np.sin(2 * np.pi * (t.Y / 0.0030 + np.abs((x % 1.0) - 0.5) * 1.2))
    t.albedo[:] = np.asarray(colour, np.float32) * (1 + 0.16 * column + 0.10 * v * (column > -0.4) + 0.05 * t.noise(0.0012) + 0.05 * t.noise(0.03))[..., None]
    t.height[:] = column * 0.00042 + v * 0.00012 * (column > -0.4)
    t.rough[:] = 0.95
    t.metal[:] = 0
    t.ao[:] = 1 - 0.30 * smooth(-0.2, -1.0, column)
    fuzz = np.clip(t.noise(0.0008) - 1.4, 0, 1)
    t.albedo[:] = t.albedo * (1 + 0.6 * fuzz)[..., None]
    if hem:
        edge = np.minimum(t.Y, t.h / t.d - t.Y)
        t.height[:] += 0.0003 * smooth(hem, hem * 0.6, edge)
    worn(t, wear)


def paint_scarf(t, colour, second, kind="check"):
    """A square of loose cotton: a woven lattice for a shemagh, or a printed border of dots for a bandana."""
    h, shade = weave(t)
    u, v = (t.X + t.Y) / math.sqrt(2), (t.X - t.Y) / math.sqrt(2)
    if kind == "check":
        p = 0.0105
        a, b = ((u / p) % 1.0), ((v / p) % 1.0)
        # Small hooked figures in a net, as the weave makes them.
        mark = ((np.abs(a - 0.5) < 0.24) & (np.abs(b - 0.5) < 0.24)) | ((np.abs(a - 0.5) < 0.09) ^ (np.abs(b - 0.5) < 0.09))
        broad = (np.abs(((t.Y / 0.085) % 1.0) - 0.5) < 0.09)
        cover = np.where(broad, ((t.X / 0.007) % 1.0) < 0.62, mark).astype(np.float32)
    else:
        p = 0.0155
        a, b = ((u / p) % 1.0) - 0.5, ((v / p) % 1.0) - 0.5
        r = np.sqrt(a * a + b * b)
        cover = ((r < 0.15) | ((r > 0.27) & (r < 0.33))).astype(np.float32)
    cover = cover[..., None] * 0.9
    base = np.asarray(colour, np.float32) * (1 - cover) + np.asarray(second, np.float32) * cover
    t.albedo[:] = base * (shade * (1 + 0.08 * t.noise(0.04)))[..., None]
    t.height[:] = h * 0.8 + 0.00025 * t.noise(0.006, stretch=4.0)
    t.rough[:] = 0.93
    t.metal[:] = 0
    t.ao[:] = 1
    worn(t, 0.7)


class SoftHat(Helmet):
    """A hat of cloth: thin, and close to the scalp."""
    LINER, SHELL = 0.0012, 0.0034
    FRONT, SIDE, REAR = 0.046, 0.034, 0.022

    def edge(self, phi):
        a = np.abs(np.arctan2(np.sin(phi), np.cos(phi)))
        return self.eye_z + self.FRONT + (self.SIDE - self.FRONT) * smooth(0.5, 1.5, a) + (self.REAR - self.SIDE) * smooth(1.7, 2.8, a)


class Beanie(SoftHat):
    POWER = 2.12
    LINER, SHELL = 0.0020, 0.0045
    FRONT, SIDE, REAR = 0.036, 0.024, -0.006


class FieldCap(SoftHat):
    POWER = 2.45


class Boonie(SoftHat):
    POWER = 2.9
    LINER, SHELL = 0.0045, 0.0034
    FRONT, SIDE, REAR = 0.047, 0.040, 0.034


def paint_crown(t, colour, edge, panels=6, rough=0.9, print_=False):
    """A hat's crown: cloth cut in gores, sewn twice down each side of every seam, an eyelet in each, a band round its foot."""
    paint_fabric(t, colour, binding=0, hem=0, wear=0.5, rough=rough, print_=print_)
    across = t.w / t.d / panels
    x = (((t.X / across) + 0.5) % 1.0 - 0.5) * across
    near = np.clip(1 - t.Y / max(edge, 1e-3), 0, 1)
    t.height[:] -= 0.0006 * np.exp(-(x / 0.0007) ** 2)
    t.ao[:] *= 1 - 0.35 * np.exp(-(x / 0.0010) ** 2)
    for at in (-0.0042, 0.0042):
        stitches(t, np.abs(x - at), t.Y, 0.0)
    half = (((t.X / across)) % 1.0 - 0.5) * across
    hole = np.sqrt(half ** 2 + (t.Y - edge * 0.52) ** 2)
    ring = np.exp(-((hole - 0.0032) / 0.0011) ** 2)
    t.height[:] += ring * 0.0004 - 0.001 * (hole < 0.0020)
    t.ao[:] *= np.where(hole < 0.0020, 0.25, 1.0)
    for y in (edge - 0.030, edge - 0.0045):
        stitches(t, np.abs(t.Y - y), t.X, 0.0)


class Skin:
    """Where the outside of the head is, from outside coming in: from inside, the mouth is in the way."""

    def __init__(self, head_ob, centre):
        p = coords(head_ob.data)
        self.tree = BVHTree.FromPolygons(list(map(tuple, p.tolist())), [tuple(q.vertices) for q in head_ob.data.polygons], epsilon=0.0)
        self.centre = centre

    def round_(self, phi, z, default=0.07):
        d = np.array([math.sin(phi), -math.cos(phi), 0.0])
        o = np.array([0.0, self.centre[1], z])
        hit = self.tree.ray_cast((o + d * 0.3).tolist(), (-d).tolist(), 0.3)
        return (0.3 - hit[3]) if hit[0] is not None else default


def cover_tree(P):
    """A grid of points as something rays can meet."""
    R, K = P.shape[:2]
    faces = [(r * K + c, r * K + c + 1, (r + 1) * K + c + 1, (r + 1) * K + c) for r in range(R - 1) for c in range(K - 1)]
    return BVHTree.FromPolygons(list(map(tuple, P.reshape(-1, 3).tolist())), faces, epsilon=0.0)


def normals_of(P):
    N = np.cross(np.gradient(P, axis=1), -np.gradient(P, axis=0))
    return N / (np.linalg.norm(N, axis=2, keepdims=True) + 1e-12)


def balaclava(kit, head_ob, L):
    """A knitted hood over all of his head but the eyes, tucked into the collar."""
    eye_z = L["eye_z"]
    p = coords(head_ob.data)
    skull = p[p[:, 2] > eye_z + 0.045]
    mid_y = (skull[:, 1].min() + skull[:, 1].max()) / 2
    skin = Skin(head_ob, np.array([0.0, mid_y, eye_z]))
    knit = kit("soft", "collar")
    n = 97
    phis = np.linspace(-math.pi, math.pi, n)
    a = np.abs(phis)
    top = eye_z - 0.017 - 0.006 * np.exp(-(phis / 0.5) ** 2) + 0.085 * smooth(0.66, 1.05, a)
    foot = C.neck[0][2] - 0.004 + 0.030 * smooth(0.9, 2.4, a)
    rows = 41
    q = np.linspace(0, 1, rows)[:, None]
    Z = top[None, :] * (1 - q) + foot * q if np.ndim(foot) == 0 else top[None, :] * (1 - q) + foot[None, :] * q
    R = np.array([[skin.round_(f, z) for f, z in zip(phis, row)] for row in Z])
    skinR = R.copy()
    for _ in range(14):
        # Pulled over the hollows: beside the nose, between the lips, under the chin, behind the ears.
        pad = np.pad(R, 1, mode="edge")
        pad[1:-1, 0], pad[1:-1, -1] = R[:, -2], R[:, 1]
        mean = (pad[:-2, 1:-1] + pad[2:, 1:-1] + pad[1:-1, :-2] + pad[1:-1, 2:]) / 4
        R = np.maximum(skinR, mean * 0.75 + R * 0.25)
    tuck = smooth(0.80, 0.97, q)
    R = R * (1 - tuck) + skinR * tuck + 0.0010
    # It creases round the neck and gathers at the mouth.
    rng = np.random.default_rng(5)
    crease = 0.0016 * np.sin(2 * math.pi * (Z / 0.017) + 1.7 * np.sin(phis * 2 + 0.6)[None, :]) * smooth(0.52, 0.7, q) * (1 - tuck)
    R += crease + 0.0006 * np.sin(phis * 9 + Z * 160) * smooth(0.2, 0.5, q) * (1 - tuck)
    D = np.stack([np.sin(phis), -np.cos(phis), np.zeros(n)], axis=1)
    P = R[..., None] * D[None] + np.stack([np.zeros_like(Z), np.full_like(Z, mid_y), Z], axis=2)
    colour = np.array([0.042, 0.038, 0.035])
    knit.slab(P, normals_of(P), 0.0018, paint_knit, round_=0.0014, sink=0.001, colour=colour, rib=0.0034, hem=0.006)
    C.covers.append(cover_tree(P + normals_of(P) * 0.0018))
    # Across the brow, under the helmet.
    phis = np.linspace(-1.12, 1.12, 41)
    low = eye_z + 0.0195 + 0.004 * np.cos(phis * 1.4)
    q = np.linspace(0, 1, 9)[:, None]
    Z = (eye_z + 0.062) * (1 - q) + low[None, :] * q
    R = np.array([[skin.round_(f, z) for f, z in zip(phis, row)] for row in Z]) + 0.0007
    D = np.stack([np.sin(phis), -np.cos(phis), np.zeros(len(phis))], axis=1)
    P = R[..., None] * D[None] + np.stack([np.zeros_like(Z), np.full_like(Z, mid_y), Z], axis=2)
    knit.slab(P, normals_of(P), 0.0018, paint_knit, round_=0.0014, sink=0.001, colour=colour, rib=0.0034, hem=0.006)


def hat_band(gear, hat, t0, t1, thick, paint, lift=0.0, n=65, **params):
    """A band right round a hat."""
    P, N = hat.patch(-math.pi, math.pi, t0, t1, n, 5, lift)
    gear.slab(P, N, thick, paint, round_=thick * 0.45, **params)


def hair_cards(head_ob, key, hat=None):
    """MakeHuman's hair for him: cards with strands painted on them, smoothed once, and cut off where a hat covers them."""
    ob = HumanService.add_mhclo_asset(os.path.join(USER_DATA, "hair", key, key + ".mhclo"), C.basemesh, asset_type="Hair", subdiv_levels=0,
                                      material_type="MAKESKIN")
    for m in list(ob.modifiers):
        if m.type != "ARMATURE":
            ob.modifiers.remove(m)
    fp.subdivide(ob, 1)
    if hat is not None:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        P = np.array([v.co[:] for v in bm.verts])
        rel = P - hat.c
        d = rel / np.linalg.norm(rel, axis=1, keepdims=True)
        inside = np.linalg.norm(rel, axis=1) < hat.radius(d, hat.LINER + hat.SHELL + 0.004)
        phi = np.arctan2(rel[:, 0], -rel[:, 1])
        gone = [v for v, k in zip(bm.verts, inside & (P[:, 2] > hat.edge(phi) + 0.004)) if k]
        bmesh.ops.delete(bm, geom=gone, context="VERTS")
        bm.to_mesh(ob.data)
        bm.free()
    source = bs.texture_nodes(ob.data.materials[0])["diffuse"]
    px = bs.pixels_of(source)
    solid = px[..., 3] > 0.5
    grey = float((px[..., :3] @ np.array([0.2126, 0.7152, 0.0722], np.float32))[solid].mean())
    # Its strands are painted from black to nearly white: brought together, or they read as streaks and a net.
    raw = np.empty(len(source.pixels), np.float32)
    source.pixels.foreach_get(raw)
    raw = raw.reshape(-1, 4)
    raw[:, :3] = np.clip(grey + (raw[:, :3] - grey) * 0.42, 0, 1)
    source.pixels.foreach_set(raw.ravel())
    want = srgb(HAIR.astype(np.float32) * 1.15)
    k = tuple(float(c) / max(grey, 1e-3) for c in want)
    fname = bs.write_texture(source, f"hd_{ID}_hair", 1024, colour=k, saturation=0.0, alpha=True)
    material("hair", albedo=fname, roughness=0.62, specular=0.6, alphaCut=0.45, twoSided=True)
    ob.name = "HD.hair"
    log(f"hair {key}: {len(ob.data.vertices)} vertices")
    return part(ob, "hair", 0, None)


def drape(kit, head_ob, shirt, kind):
    """A square of cotton wound round his neck: a shemagh in loose rolls with its corner down his chest, or a
    bandana tied close. Each fall of it starts under the jaw and goes down over whatever is there."""
    neck, axis, front, left, neckline = C.neck
    trees = []
    for ob in (shirt, head_ob):
        co = coords(ob.data)
        trees.append(BVHTree.FromPolygons(list(map(tuple, co.tolist())), [tuple(q.vertices) for q in ob.data.polygons], epsilon=0.0))
    for g in kit.gears.values():
        if g.weights == RIGID and g.detail < 2 and len(g.bm.faces):
            trees.append(BVHTree.FromBMesh(g.bm))

    def cling(p, lift):
        """The nearest place `lift` off everything there."""
        for _ in range(3):
            best = None
            for tree in trees:
                at, n, _, dist = tree.find_nearest(p.tolist(), 0.08)
                if at is None:
                    continue
                at, n = np.array(at), np.array(n)
                deep = float((p - at) @ n)
                if best is None or deep < best[0]:
                    best = (deep, n)
            if best is None:
                return p, None
            p = p + best[1] * (lift - best[0]) * (1.0 if best[0] < lift else 0.35)
        return p, best[1]
    wide = kind == "shemagh"
    n, m = 121, 34
    phis = np.linspace(-math.pi, math.pi, n)
    a = np.abs(phis)
    high = 0.040 if wide else 0.030
    length = (0.115 + 0.075 * np.exp(-(phis / 0.42) ** 2) + 0.02 * np.sin(phis * 3 + 1)) if wide else (0.062 + 0.085 * np.exp(-(phis / 0.45) ** 2))
    lift = 0.006 if wide else 0.004
    P = np.zeros((m, n, 3))
    down = np.array([0.0, 0.0, -1.0])
    for j, f in enumerate(phis):
        way = front * math.cos(f) + left * math.sin(f)
        s = neckline(f) + high - 0.016 * math.exp(-(f / 0.8) ** 2)
        o = neck + axis * s
        # (The throat from inside: from outside the chin is in the way.)
        hit = trees[1].ray_cast(o.tolist(), way.tolist(), 0.25)
        r = min(hit[3] if hit[0] is not None else 0.06, 0.078)
        p = o + way * (r + lift)
        P[0, j] = p
        step = length[j] / (m - 1)
        flat = way - np.array([0.0, 0.0, way[2]])
        for i in range(1, m):
            q, normal = cling(p, lift)
            heading = down * 0.8 + flat * (0.55 + 0.5 * math.exp(-(f / 0.9) ** 2) * (1 - i / m))
            if normal is not None:
                heading = heading - normal * float(heading @ normal)
            heading /= np.linalg.norm(heading) + 1e-9
            p = q + heading * step
            P[i, j] = cling(p, lift)[0]
    # In front it hangs from under the chin over whatever stands out furthest, and does not follow anything back in.
    for j, f in enumerate(phis):
        share = float(smooth(1.75, 1.25, abs(f)) if wide else smooth(1.25, 0.75, abs(f)))
        if share <= 0:
            continue
        x0, y0, z0 = P[0, j]
        last = y0
        for i in range(1, m):
            t = i / (m - 1)
            x, z = x0 * (1 + 0.75 * t), z0 - length[j] * 0.94 * t
            hits = [tree.ray_cast((x, y0 - 0.5, z), (0.0, 1.0, 0.0), 0.62) for k, tree in enumerate(trees) if k != 1 or z < z0 - 0.02]
            ys = [h[0][1] for h in hits if h[0] is not None]
            y = min(ys) - lift if ys else last
            y = max(min(y, last + 0.10 * length[j] / m), last - 0.0075)      # (eased out over an edge; barely back in again)
            last = y
            P[i, j] = P[i, j] * (1 - share) + np.array([x, y, z]) * share
    for _ in range(5):
        pad = np.concatenate([P[:, -2:-1], P, P[:, 1:2]], axis=1)
        P[1:-1] = P[1:-1] * 0.4 + 0.6 * (pad[1:-1, :-2] + pad[1:-1, 2:] + P[:-2] + P[2:]) / 4
    N = normals_of(P)
    # (Turned to face out: the game does not draw the back of anything.)
    from_middle = P - P.mean(axis=1, keepdims=True)
    from_middle[..., 2] = 0
    if float((from_middle * N).sum(axis=2).mean()) < 0:
        P, phis = P[:, ::-1].copy(), phis[::-1]
        N = normals_of(P)
    # Over the vest's straps, not through them: out wherever something still stands proud of it, eased in round about.
    proud = np.zeros((m, n))
    for i in range(1, m):
        for j in range(n):
            o = P[i, j] + N[i, j] * 0.05
            hits = [tree.ray_cast(o.tolist(), (-N[i, j]).tolist(), 0.05 + lift) for k, tree in enumerate(trees) if k != 1]
            near = [h[3] for h in hits if h[0] is not None]
            if near:
                proud[i, j] = 0.05 - min(near) + lift + (0.004 if wide else 0.0015)
    for _ in range(2):
        wrap = np.concatenate([proud[:, -2:-1], proud, proud[:, 1:2]], axis=1)
        proud = np.maximum(np.maximum(wrap[:, :-2], wrap[:, 2:]), proud)
        proud[1:-1] = np.maximum(np.maximum(proud[:-2], proud[2:]), proud[1:-1])
    for _ in range(6):
        wrap = np.concatenate([proud[:, -2:-1], proud, proud[:, 1:2]], axis=1)
        soft_ = (wrap[:, :-2] + 2 * proud + wrap[:, 2:]) / 4
        soft_[1:-1] = (soft_[:-2] + 2 * soft_[1:-1] + soft_[2:]) / 4
        proud = soft_
    P = P + N * proud[..., None]
    N = normals_of(P)
    q = np.linspace(0, 1, m)[:, None]
    # Its folds: rolls lying round the neck, wandering up and down, sharper on the upper side, dying out at the hem.
    w1 = 0.9 * np.sin(phis + 0.7) + 0.5 * np.sin(2 * phis + 2.1) + 0.35 * np.sin(5 * phis)
    turns = (4.2 if wide else 3.0)
    wave = np.sin(2 * math.pi * (q ** 0.8 * turns) + w1[None, :])
    second = np.sin(2 * math.pi * (q * turns * 2.3) - 1.6 * w1[None, :] + 1.0)
    size = (0.0085 if wide else 0.0042) * (1 - 0.65 * q)
    P = P + N * (size * (0.6 + 0.55 * wave + 0.22 * second * (0.5 + 0.5 * wave)) + (0.010 if wide else 0.002) * np.exp(-((q - 0.16) / 0.13) ** 2))[..., None]
    P[:, -1] = P[:, 0]
    colour, light = (accent() * 0.42 + 0.012, np.array([0.30, 0.31, 0.31])) if wide else (accent() * 0.85, np.array([0.50, 0.46, 0.40]))
    WEIGHTS["wrap"] = ("settle", float(neck[2]) + 0.045, float(neck[2]))
    gear = kit("wrap", "wrap")
    gear.slab(P, normals_of(P), 0.0022, paint_scarf, round_=0.0010, sink=0.003, colour=colour, second=light, kind="check" if wide else "dots")
    if not wide:
        # The knot, at the side of the neck, and its two ends.
        at = P[3, int(n * 0.72)] + N[3, int(n * 0.72)] * 0.008
        out = N[3, int(n * 0.72)]
        side = np.cross(out, down)
        gear.box(at, side, -down, 0.026, 0.020, 0.014, paint_scarf, oval=0.5, round_=0.006, nu=5, nv=5, colour=colour, second=light, kind="dots")
        for k in (-1, 1):
            tail = np.array([at + side * k * (0.008 + 0.018 * t) + down * (0.008 + 0.05 * t) + out * (0.006 + 0.006 * math.sin(3 * t + k)) for t in np.linspace(0, 1, 7)])
            way = np.gradient(tail, axis=0)
            across = np.cross(way, out)
            across /= np.linalg.norm(across, axis=1, keepdims=True)
            grid = np.stack([tail + across * x * (0.007 + 0.006 * np.linspace(0, 1, 7))[:, None] for x in (-1, 0, 1)], axis=1)
            if float((normals_of(grid) @ out).mean()) < 0:
                grid = grid[:, ::-1].copy()
            gear.slab(grid, normals_of(grid), 0.0018, paint_scarf, round_=0.0008, colour=colour, second=light, kind="dots")


def hat(kit, head_ob, L, kind):
    """A knitted cap with its cuff turned up, a field cap with a bill, or a boonie hat with a wide soft brim."""
    soft, fine = kit("soft", "head"), kit("soft", "head", 1)
    made = {"beanie": Beanie, "cap": FieldCap, "boonie": Boonie}[kind](head_ob, L["eye_z"])
    printed = bool(STYLE.get("camo"))
    if kind == "beanie":
        made.build(soft, soft, segs=64, rows=14, paint=lambda t, colour, edge: paint_knit(t, colour, 0.0052), params={"colour": HELMET})
        hat_band(soft, made, 0.012, 0.33, 0.0042, paint_knit, colour=HELMET * 1.12, rib=0.0052, hem=0.004)
        # A woven tab in his side's colour, sewn on the cuff.
        P, N = made.patch(-0.30, 0.30, 0.09, 0.22, 7, 3, 0.0042)
        fine.slab(P, N, 0.0014, paint_patch, round_=0.0006, text=STYLE["patches"][3].split("|")[0], ground=accent() * 0.8, thread=PALE * 1.1)
        return made
    made.build(soft, soft, segs=66, rows=14, paint=paint_crown, params={"colour": HELMET, "print_": printed})
    p, right, up, out = made.frame(0.0, 0.999, 0.0)
    fine.lathe(p, out, [(0.0, 0.0045), (0.0060, 0.0038), (0.0078, 0.0010), (0.0078, -0.001)][::-1], paint_fabric, segs=14, colour=HELMET, binding=0, hem=0, wear=0.4)
    brim = kit("brim", "head")
    if kind == "cap":
        # The bill: a stiff board curved across, stitched round in rows.
        phis = np.linspace(-0.80, 0.80, 25)
        root, N = made.at(phis, np.full(25, 0.035), 0.0006)
        edge = np.sqrt(np.clip(1 - (phis / 0.803) ** 2, 0, 1))
        rows = []
        for q in np.linspace(1, 0, 9):
            out = q * 0.070 * edge ** 0.75
            drop = -0.006 * q - 0.020 * (phis / 0.8) ** 2 * q - 0.006 * q * q
            rows.append(root + np.stack([np.sin(phis) * out * 0.35, -out, drop], axis=1))
        P = np.array(rows)
        N = normals_of(P)
        N = N if N[4, 12, 2] > 0 else -N
        brim.slab(P, N, 0.0030, paint_fabric, round_=0.0014, colour=HELMET * 0.92, binding=0.003, wear=0.8, print_=printed,
                  side=paint_fabric)
        brim.slab(P[:, ::-1] - np.array([0.0, 0.0, 0.0012]), -N[:, ::-1], 0.0012, paint_fabric, round_=0.0006, colour=HELMET * 0.8, binding=0, hem=0.004, wear=0.3)
        P, N = made.patch(-0.36, 0.36, 0.17, 0.42, 7, 5, 0.0003)
        fine.slab(P, N, 0.0018, paint_patch, round_=0.0008, text="+", ground=accent() * 0.8, thread=PALE * 1.2)
        return made
    # The boonie: a band with loops for foliage, and a brim that dips fore and aft and lifts at the sides.
    hat_band(fine, made, 0.03, 0.135, 0.0014, paint_webbing, colour=WEBBING * 1.2)
    hat_band(fine, made, 0.150, 0.185, 0.0016, paint_webbing, colour=accent(), tack=0)
    n = 97
    phis = np.linspace(-math.pi, math.pi, n)
    root, N = made.at(phis, np.full(n, 0.03), -0.0004)
    rows = []
    rng = np.random.default_rng(11)
    lump = 0.0030 * np.sin(5 * phis + 0.4) + 0.0022 * np.sin(8 * phis + 2.0)
    for q in np.linspace(1, 0, 11):
        out = 0.064 * q
        tilt = -0.012 + 0.020 * np.sin(phis) ** 2 - 0.014 * np.cos(phis) ** 2
        d = np.stack([np.sin(phis), -np.cos(phis), np.zeros(n)], axis=1)
        z = tilt * q ** 1.3 + lump * q * q
        rows.append(root + d * out + np.stack([np.zeros(n), np.zeros(n), z], axis=1))
    P = np.array(rows)
    N = normals_of(P)
    N = N if N[5, 48, 2] > 0 else -N
    P[:, -1] = P[:, 0]
    brim.slab(P, N, 0.0022, paint_fabric, round_=0.0010, colour=HELMET, binding=0.005, wear=0.9, print_=printed, rows=())
    brim.slab(P[:, ::-1] - np.array([0.0, 0.0, 0.0010]), -N[:, ::-1], 0.0010, paint_fabric, round_=0.0005, colour=HELMET * 0.8, binding=0, hem=0.005, wear=0.4)
    return made


def wear_head(kit, shirt, head_ob, eyes_ob):
    """Whatever he wears on his head and round his neck."""
    global GROUP
    L = face_landmarks(head_ob, eyes_ob)
    C.covers = []
    what = STYLE.get("head", "helmet")
    if what == "balaclava":
        balaclava(kit, head_ob, L)
    if what in ("helmet", "balaclava"):
        headgear(kit, head_ob, eyes_ob)
    else:
        GROUP = "helmet"
        worn_ = hat(kit, head_ob, L, what) if what != "none" else SoftHat(head_ob, L["eye_z"])
        hair = hair_cards(head_ob, STYLE.get("hair") or V["hair"], None if what == "none" else worn_) if STYLE.get("hair") or V.get("hair") else None
        if STYLE["headset"]:
            head = coords(head_ob.data)
            skin = Skin(head_ob, worn_.c)
            centre = np.array([0.0, worn_.c[1], L["eye_z"] - 0.01])

            def on_face(point, lift=0.002):
                d = np.asarray(point, np.float64) - centre
                d /= np.linalg.norm(d)
                hit = skin.tree.ray_cast((centre + d * 0.35).tolist(), (-d).tolist(), 0.35)
                return centre + d * (((0.35 - hit[3]) if hit[0] is not None else 0.09) + lift), d
            C.head_tree = skin.tree
            if what != "none":
                P, N = worn_.patch(-math.pi, math.pi, 0.0, 0.99, 49, 13, 0.001)
                C.head_tree = cover_tree(P)
            elif hair is not None:
                # The band presses the hair down to about half its height.
                co = coords(head_ob.data)
                up = co[:, 2] > L["eye_z"] + 0.03
                grown = co + np.where(up, 0.020, 0.0)[:, None] * (co - centre) / np.linalg.norm(co - centre, axis=1, keepdims=True)
                C.head_tree = BVHTree.FromPolygons(list(map(tuple, grown.tolist())), [tuple(q.vertices) for q in head_ob.data.polygons], epsilon=0.0)
            headset(kit, head, worn_, L, on_face, band=True)
        GROUP = "base"
    if STYLE.get("scarf"):
        drape(kit, head_ob, shirt, STYLE["scarf"])


def cables(kit):
    """The headset's lead down to the push-to-talk on his chest, and the push-to-talk's to the radio."""
    global GROUP
    neck = bone("Neck")
    if not STYLE["headset"]:
        return
    GROUP = "headset"
    # The lead hangs from the headset, which turns with his head, to his chest, which does not: each end goes with
    # its own, and the length between with some of both.
    WEIGHTS["lead"] = ("blend", {"Head": 1.0}, RIGID, float(C.headset[2]) - 0.015, float(C.ptt[2]) + 0.1)
    path = spline([C.headset, C.headset + np.array([0.0, 0.015, -0.05]), np.array([0.085, C.ptt[1] + 0.07, neck.z - 0.03]),
                   np.array([0.1, C.ptt[1] + 0.012, C.ptt[2] + 0.07]), C.ptt], 26)
    kit("hard", "lead", 2).tube(path, 0.0026, paint_rubber, segs=6, colour=PLASTIC, rough=0.55)
    path = spline([C.ptt, C.ptt + np.array([0.03, 0.03, -0.05]), C.radio + np.array([-0.03, -0.05, -0.05]), C.radio + np.array([0.0, 0.0, 0.004])], 22)
    kit("hard", "chest", 2).tube(path, 0.0026, paint_rubber, segs=6, colour=PLASTIC, rough=0.55)
    GROUP = "base"


# MARK: export

# What each kind of surface is drawn with, filled in as the pictures are painted.
MATERIALS = {}
ORDER = ["skin", "eyes", "uniform", "boots", "soft", "hard"]    # (and "arms", "hair", on those who show them)


def material(kind, **values):
    sub = {"albedo": None, "normal": None, "arm": None, "color": [1, 1, 1], "roughness": 0.8, "metallic": 0.0, "specular": 1.0,
           "subsurface": 0.0, "alphaCut": 0.0, "twoSided": False, "castsShadow": True}
    sub.update(values)
    MATERIALS[kind] = sub


def vertex_weights(ob, me, joint_index):
    """Each vertex's four strongest joints and their weights, adding up to one."""
    n = len(me.vertices)
    joints = np.zeros((n, 4), np.int32)
    weights = np.zeros((n, 4), np.float32)
    rigid = ob.get("hd_weights")
    if rigid:
        ws = sorted(((joint_index[PREFIX + b], w) for b, w in json.loads(rigid).items()), key=lambda t: -t[1])[:4]
        total = sum(w for _, w in ws)
        for k, (j, w) in enumerate(ws):
            joints[:, k] = j
            weights[:, k] = w / total
        return joints, weights
    names = {g.index: joint_index.get(g.name) for g in ob.vertex_groups}
    hips = joint_index[PREFIX + "Hips"]
    for vert in me.vertices:
        ws = sorted(((names[g.group], g.weight) for g in vert.groups if names.get(g.group) is not None and g.weight > 0), key=lambda t: -t[1])[:4]
        if not ws:
            ws = [(hips, 1.0)]
        total = sum(w for _, w in ws)
        for k, (j, w) in enumerate(ws):
            joints[vert.index, k] = j
            weights[vert.index, k] = w / total
    return joints, weights


def occlusion(pieces):
    """Ambient occlusion for every vertex of every piece, from rays a hand's width out over the hemisphere round its
    normal, cast against everything: under the vest, behind the pouches, inside the collar. `pieces` is a list of
    (points, normals, triangles); returns a list of arrays."""
    verts, polys, base = [], [], 0
    for p, _, t in pieces:
        verts.extend(map(tuple, p.tolist()))
        polys.extend(map(tuple, (t + base).tolist()))
        base += len(p)
    tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)
    rng = np.random.default_rng(5)
    count, reach = 14, 0.11
    k = (np.arange(count) + 0.5) / count
    r, a = np.sqrt(k), np.arange(count) * 2.399963
    out = []
    cast = tree.ray_cast
    for p, n, _ in pieces:
        n = n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)
        helper = np.where(np.abs(n[:, [2]]) < 0.9, np.array([[0.0, 0.0, 1.0]]), np.array([[1.0, 0.0, 0.0]]))
        t1 = np.cross(n, helper)
        t1 /= np.linalg.norm(t1, axis=1, keepdims=True)
        t2 = np.cross(n, t1)
        spin = rng.uniform(0, 2 * math.pi, len(p))
        ao = np.ones(len(p), np.float32)
        origins = (p + n * 0.003).tolist()
        for i in range(len(p)):
            ang = a + spin[i]
            d = np.outer(r * np.cos(ang), t1[i]) + np.outer(r * np.sin(ang), t2[i]) + np.outer(np.sqrt(1 - k), n[i])
            o = origins[i]
            hit = 0.0
            for direction in d.tolist():
                dist = cast(o, direction, reach)[3]
                if dist is not None:
                    hit += 1.0 - dist / reach * 0.5
            ao[i] = max(0.5, 1.0 - 0.62 * hit / count)
        out.append(ao)
    return out


def export(level, joint_index, offsets):
    """Writes one version of him: 0 is the full one, 1 and 2 lighter. Returns its entry for soldier.json."""
    keep = 1.0 if level == 0 else LIGHTER[level - 1][2]
    obs = [o for o in C.parts if o["hd_detail"] <= 2 - level]
    added = []
    for ob in obs:
        for m in ob.modifiers:
            if m.type == "ARMATURE":
                m.show_viewport = False
        # Even the full one spends no more on the smoothed skin and cloth than shows from an arm's length.
        full = {"skin": 0.42, "uniform": 0.45, "boots": 0.6}.get(ob["hd_material"], 1.0)
        if (level > 0 or full < 1) and len(ob.data.polygons) > 24:
            m = ob.modifiers.new("Lighter", "DECIMATE")
            m.ratio = max((keep if level > 0 else full) * ob.get("hd_keep", 1.0), 0.02)
            added.append((ob, m))
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    pieces = []
    for ob in obs:
        me = ob.evaluated_get(dg).to_mesh(preserve_all_data_layers=True, depsgraph=dg)
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        if nt == 0:
            continue
        tl = np.zeros(nt * 3, np.int32)
        me.loop_triangles.foreach_get("loops", tl)
        tv = np.zeros(nt * 3, np.int32)
        me.loop_triangles.foreach_get("vertices", tv)
        world = np.array(ob.matrix_world)
        p = coords(me) @ world[:3, :3].T + world[:3, 3]
        vn = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("normal", vn)
        vn = vn.reshape(-1, 3).astype(np.float64) @ world[:3, :3].T
        cn = np.zeros(len(me.loops) * 3, np.float32)
        me.corner_normals.foreach_get("vector", cn)
        cn = cn.reshape(-1, 3).astype(np.float64) @ world[:3, :3].T
        uv = loop_uvs(me) if me.uv_layers.active else np.zeros((len(me.loops), 2))
        joints, weights = vertex_weights(ob, me, joint_index)
        pieces.append({"ob": ob, "p": p, "vn": vn, "tv": tv, "tl": tl, "cn": cn, "uv": uv, "joints": joints, "weights": weights})
        ob.evaluated_get(dg).to_mesh_clear()
    for ob, m in added:
        ob.modifiers.remove(m)
    if FAST:
        aos = [np.ones(len(x["p"]), np.float32) for x in pieces]
    else:
        aos = occlusion([(x["p"], x["vn"], x["tv"].reshape(-1, 3)) for x in pieces])
        log(f"version {level}: occlusion baked, darkest {min(a.min() for a in aos):.2f}")
        for x, ao in zip(pieces, aos):
            # Eyes are wet and catch the light from under their lids; and a face boxed in by a helmet and a headset
            # would otherwise go dark all over in the shade.
            if x["ob"]["hd_material"] == "eyes":
                ao[:] = 1.0
            elif x["ob"]["hd_material"] in ("skin", "arms"):
                ao[:] = 1.0 - 0.6 * (1.0 - ao)

    verts, skins, indices, submeshes = [], [], [], []
    total = 0
    kinds = ORDER + sorted({x["ob"]["hd_material"] for x in pieces} - set(ORDER))
    for kind in kinds:
        start = sum(len(i) for i in indices)
        for x, ao in zip(pieces, aos):
            if x["ob"]["hd_material"] != kind:
                continue
            key = np.concatenate([x["tv"][:, None].astype(np.float64), np.round(x["cn"][x["tl"]], 3), np.round(x["uv"][x["tl"]], 5)], axis=1)
            uniq, inverse = np.unique(key, axis=0, return_inverse=True)
            vi = uniq[:, 0].astype(np.int64)
            p, n, uv = x["p"][vi], uniq[:, 1:4], uniq[:, 4:6]
            j, w = x["joints"][vi], x["weights"][vi]
            # Blender's axes into the game's, onto its floor and scale; then onto the shared skeleton, joint by joint.
            g = np.stack([-p[:, 1], p[:, 2] - C.floor, -p[:, 0]], axis=1) * C.scale
            g += np.einsum("nk,nkc->nc", w, offsets[j])
            gn = np.stack([-n[:, 1], n[:, 2], -n[:, 0]], axis=1)
            gn /= np.linalg.norm(gn, axis=1, keepdims=True) + 1e-12
            zero = np.zeros((len(vi), 3))
            verts.append(np.concatenate([g, gn, uv[:, [0]], 1 - uv[:, [1]], zero, ao[vi][:, None]], axis=1).astype(np.float32))
            skins.append(np.concatenate([j.astype(np.float32), w], axis=1).astype(np.float32))
            indices.append((inverse.reshape(-1) + total).astype(np.uint32))
            total += len(vi)
        count = sum(len(i) for i in indices) - start
        if count:
            sub = dict(MATERIALS.get(kind) or {"albedo": None, "normal": None, "arm": None, "color": [0.5, 0.5, 0.5], "roughness": 0.8, "metallic": 0.0,
                                                "specular": 1.0, "subsurface": 0.0, "alphaCut": 0.0, "twoSided": False, "castsShadow": True})
            sub.update({"start": start, "count": count, "object": kind})
            submeshes.append(sub)
    name = ID if level == 0 else f"{ID}@{level}"
    verts, skins, indices = np.concatenate(verts), np.concatenate(skins), np.concatenate(indices)
    if not DRY:
        with open(os.path.join(OUT, f".{name}.bin.new"), "wb") as f:
            f.write(human_bin.pack(verts, skins, indices))
    log(f"version {level}: {len(verts)} vertices, {len(indices) // 3} triangles in {len(submeshes)} draws, "
        f"{(verts.nbytes + skins.nbytes + indices.nbytes) / 1e6:.1f} MB")
    entry = {"id": name, "team": V["team"], "vertices": len(verts), "indices": len(indices), "submeshes": submeshes}
    if level > 0:
        entry.update({"lodOf": ID, "lodFrom": LIGHTER[level - 1][1]})
    return entry


# MARK: previews

def preview_materials():
    """Blender materials showing the painted pictures, for the preview renders."""
    folder = PREVIEW if DRY else TEX_OUT
    made = {}
    for kind, sub in MATERIALS.items():
        m = bpy.data.materials.new(f"HD.{kind}")
        m.use_nodes = True
        nodes, links = m.node_tree.nodes, m.node_tree.links
        p = nodes["Principled BSDF"]
        p.inputs["Base Color"].default_value = (*sub["color"], 1)
        p.inputs["Roughness"].default_value = sub["roughness"]
        if sub.get("albedo"):
            t = nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.load(os.path.join(folder, sub["albedo"]))
            links.new(t.outputs["Color"], p.inputs["Base Color"])
        if sub.get("normal"):
            t = nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.load(os.path.join(folder, sub["normal"]))
            t.image.colorspace_settings.name = "Non-Color"
            # The game's normal maps count y down the picture; Blender's count it up.
            sep, flip, comb = nodes.new("ShaderNodeSeparateColor"), nodes.new("ShaderNodeMath"), nodes.new("ShaderNodeCombineColor")
            flip.operation = "SUBTRACT"
            flip.inputs[0].default_value = 1.0
            links.new(t.outputs["Color"], sep.inputs[0])
            links.new(sep.outputs[1], flip.inputs[1])
            links.new(sep.outputs[0], comb.inputs[0])
            links.new(flip.outputs[0], comb.inputs[1])
            links.new(sep.outputs[2], comb.inputs[2])
            nm = nodes.new("ShaderNodeNormalMap")
            links.new(comb.outputs[0], nm.inputs["Color"])
            links.new(nm.outputs["Normal"], p.inputs["Normal"])
        if sub.get("arm"):
            t = nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.load(os.path.join(folder, sub["arm"]))
            t.image.colorspace_settings.name = "Non-Color"
            sep = nodes.new("ShaderNodeSeparateColor")
            links.new(t.outputs["Color"], sep.inputs[0])
            links.new(sep.outputs[1], p.inputs["Roughness"])
            links.new(sep.outputs[2], p.inputs["Metallic"])
        made[kind] = m
    for ob in C.parts:
        m = made.get(ob["hd_material"])
        if m is not None:
            ob.data.materials.clear()
            ob.data.materials.append(m)


VIEWS = [  # name, what to look at (a bone and how far above it), from how far round to his left, how far away, lens
    ("full_front", "Hips", -0.08, 0, 3.0, 50), ("full_quarter", "Hips", -0.08, 40, 3.0, 50), ("full_back", "Hips", -0.08, 180, 3.0, 50),
    ("full_side", "Hips", -0.08, 90, 3.0, 50),
    ("upper_front", "Spine2", 0.08, 0, 1.45, 60), ("upper_quarter", "Spine2", 0.08, 40, 1.45, 60), ("upper_back", "Spine2", 0.08, 180, 1.45, 60),
    ("legs_quarter", "LeftLeg", 0.0, 30, 1.5, 60), ("arm_left", "LeftForeArm", 0.0, 70, 0.9, 70),
    ("boots", "LeftFoot", 0.02, 35, 0.75, 60), ("hand_left", "LeftHand", -0.03, 60, 0.5, 70),
    ("belt_right", "Hips", 0.0, -65, 1.0, 60), ("belt_left", "Hips", 0.0, 60, 1.0, 60), ("chest_close", "Spine2", -0.03, 12, 0.85, 60),
    ("face_front", "Head", 0.08, 0, 0.72, 85), ("face_quarter", "Head", 0.08, 38, 0.72, 85), ("face_side", "Head", 0.08, 88, 0.76, 85),
    ("head_front", "Head", 0.1, 0, 1.0, 85), ("head_quarter", "Head", 0.1, 40, 1.0, 85), ("head_side", "Head", 0.1, 90, 1.0, 85),
    ("head_back", "Head", 0.1, 150, 1.0, 85),
    ("neck_front", "Neck", 0.0, 0, 0.62, 85), ("neck_quarter", "Neck", 0.0, 45, 0.62, 85), ("neck_side", "Neck", 0.0, 90, 0.62, 85),
    ("neck_back", "Neck", 0.0, 180, 0.62, 85), ("neck_above", "Neck", 0.0, 20, 0.62, 85),
]


def preview(only=None):
    preview_materials()
    scene = bpy.context.scene
    for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue
    scene.render.resolution_x, scene.render.resolution_y = 1200, 1500
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.32, 0.34, 0.38, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.55
    for ob in C.rig.children:
        ob.hide_render = not any(ob is p for p in C.parts)
    top = bone("Head").z + 0.2
    for name, energy, loc in (("Key", 330, (-2.4, -3.2, top * 1.15)), ("Fill", 90, (2.8, -2.4, top * 0.6)), ("Rim", 260, (0.8, 3.2, top * 1.2))):
        d = bpy.data.lights.new(name, "AREA")
        d.energy, d.size = energy, 2.2
        o = bpy.data.objects.new(name, d)
        o.location = loc
        bpy.context.collection.objects.link(o)
        o.rotation_euler = (Vector((0, 0, top * 0.62)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    os.makedirs(PREVIEW, exist_ok=True)
    for name, at, lift, turn, distance, lens in VIEWS:
        if only and not any(name.startswith(o) for o in only):
            continue
        data = bpy.data.cameras.new(name)
        data.lens = lens
        cam = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(cam)
        target = bone(at) + Vector((0, 0, lift))
        a = math.radians(turn)
        cam.location = target + Vector((math.sin(a) * distance, -math.cos(a) * distance, 0.02))
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.camera = cam
        scene.render.filepath = os.path.join(PREVIEW, f"{ID}_{name}.png")
        bpy.ops.render.render(write_still=True)
    log(f"previews in {PREVIEW}")


# MARK: all of it

def main():
    path = os.path.join(OUT, "soldier.json")
    with open(path) as f:
        doc = json.load(f)
    joint_names = [PREFIX + j["name"] for j in doc["joints"]]
    joint_index = {n: i for i, n in enumerate(joint_names)}
    rest = {PREFIX + j["name"]: bs.mat_from_rows(j["bind"]) for j in doc["joints"]}

    # This character's own colours, over the ones the kit is written in.
    for name, colour in STYLE.get("colours", {}).items():
        globals()[name] = np.array(colour, np.float32 if name == "TAN" else np.float64)
    C.basemesh = build_human()
    C.rig = C.basemesh.parent
    lo, hi = bs.measure(C.basemesh)
    C.scale, C.floor = bs.TARGET_HEIGHT / (hi - lo), lo
    own = {b.name: bs.bone_rest(C.rig, b.name, C.scale, lo) for b in bs.joint_order(C.rig)}
    offsets = np.zeros((len(joint_names), 3))
    for n in own:
        offsets[joint_index[n]] = rest[n].to_translation() - own[n].to_translation()
    log(f"stands {hi - lo:.3f} in Blender, scale {C.scale:.3f}; largest joint move onto the shared skeleton "
        f"{np.linalg.norm(offsets, axis=1).max() * 100:.1f} cm")

    cards = [o for o in C.rig.children if any(k in o.name.lower() for k in ("eyebrow", "eyelash"))]
    head_ob, base = head()
    eyes_ob = eyes()
    q = 4 if FAST else 1
    laid = [] if "head" in KEEP else lay_cards(head_ob, HEAD_SIZE[0] // q, HEAD_SIZE[1] // q, cards)
    names = lambda what: (f"hd_{ID}_{what}_albedo.jpg", f"hd_{ID}_{what}_normal.jpg", f"hd_{ID}_{what}_arm.jpg")
    a, n, r = names("head") if "head" in KEEP else paint_head(head_ob, eyes_ob, base, laid)
    material("skin", albedo=a, normal=n, arm=r, roughness=1.0, specular=0.7, subsurface=1.0)
    eye_image = bs.texture_nodes(eyes_ob.data.materials[0])["diffuse"]
    if DRY:
        bs.TEX_OUT = PREVIEW or bs.TEX_OUT
    material("eyes", albedo=bs.write_texture(eye_image, f"hd_eye_{V['eyes']}", 1024, colour=(0.9, 0.87, 0.84), saturation=0.55),
             roughness=0.07, castsShadow=False, color=[1.5, 1.5, 1.55])

    C.after_paint = []
    cloth_atlas = Atlas("uniform", 4096)
    shirt, trousers = uniform(cloth_atlas)
    skin_arms = None
    if V["id"] in fp.GLOVES or ID in fp.GLOVES:
        hands = gloves(cloth_atlas)
        if C.rolled:
            skin_arms = bare_arms([fp.Hand(C.rig, "Left"), fp.Hand(C.rig, "Right")])
    else:
        hands = skin_arms = bare_arms([fp.Hand(C.rig, "Left"), fp.Hand(C.rig, "Right")])
    boots(cloth_atlas)
    gear_atlas = Atlas("gear", 4096)
    body = Body([shirt, trousers, hands] + ([skin_arms] if skin_arms is not None and skin_arms is not hands else []))
    kit = Kit(gear_atlas)
    carrier(kit, body)
    belt(kit, body)
    clothing_extras(kit, body)
    collar(kit, head_ob, shirt)
    wear_head(kit, shirt, head_ob, eyes_ob)
    cables(kit)
    C.follow = [shirt, head_ob, hands]
    if skin_arms is not None:
        source = bs.texture_nodes(bs.skin_material(C.basemesh, C.basemesh.data))["diffuse"]
        material("arms", albedo=bs.write_texture(source, f"fp_skin_{ID}", 2048), roughness=0.6, specular=0.7, subsurface=1.0)
    kit.finish()
    hide_neck(head_ob)

    cloth_atlas.pack()
    for ob, _ in cloth_atlas.raster:
        cloth_atlas.lay(ob)
    if "uniform" in KEEP:
        a, n, r = names("uniform")
    else:
        cloth_atlas.paint_surfaces()
        finish_cloth(cloth_atlas)
        a, n, r = cloth_atlas.save()
    for step in C.after_paint:
        step()
    material("uniform", albedo=a, normal=n, arm=r, roughness=1.0, specular=0.38)
    material("boots", albedo=a, normal=n, arm=r, roughness=1.0, metallic=1.0, specular=0.6)

    gear_atlas.pack()
    for ob in gear_atlas.objects:
        gear_atlas.lay(ob)
    if "gear" in KEEP:
        a, n, r = names("gear")
    else:
        for chart, paint, params in gear_atlas.stamps:
            paint(gear_atlas.tile(chart), **params)
        a, n, r = gear_atlas.save()
    material("soft", albedo=a, normal=n, arm=r, roughness=1.0, metallic=1.0, specular=0.45)
    material("hard", albedo=a, normal=n, arm=r, roughness=1.0, metallic=1.0, specular=1.0)
    for same, as_ in (("pack", "soft"), ("wrap", "soft"), ("brim", "soft"), ("packhard", "hard")):
        MATERIALS[same] = dict(MATERIALS[as_])

    if PREVIEW:
        preview(ARGS[ARGS.index("--views") + 1].split(",") if "--views" in ARGS else None)
    entries = [export(level, joint_index, offsets) for level in (0, 1, 2)]
    if DRY:
        log("--dry: nothing written to Assets/human")
        return
    # (Read again, and one at a time: another character may have been finished meanwhile.)
    with open(os.path.join(tempfile.gettempdir(), "water_soldier_json.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with open(path) as f:
            doc = json.load(f)
        order = [v["id"] for v in bs.CHARACTERS]
        place = lambda o: (order.index(o.get("lodOf") or o["id"].split("@")[0]) if (o.get("lodOf") or o["id"].split("@")[0]) in order else 99, o["id"])
        doc["outfits"] = sorted([o for o in doc["outfits"] if o["id"] != ID and o.get("lodOf") != ID] + entries, key=place)
        with open(path + ".new", "w") as f:
            json.dump(doc, f, separators=(",", ":"))
        for e in entries:
            os.replace(os.path.join(OUT, f".{e['id']}.bin.new"), os.path.join(OUT, f"{e['id']}.bin"))
        os.replace(path + ".new", path)
    log(f"wrote {[e['id'] for e in entries]} and their entries in soldier.json")


if __name__ == "__main__":
    main()
