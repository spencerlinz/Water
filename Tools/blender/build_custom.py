"""Builds the character players make for themselves: one soldier in the full kit, at the detail of Reyes and Varga, that
the game reshapes and recolours to each player's choices.

    /Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_custom.py -- --palette attackers
    /Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_custom.py -- --palette defenders

The first run builds everything; the second only paints the kit again in the defenders' colours (the same pieces laid
out the same way, so one set of UVs serves both). Both read Assets/human/soldier.json for the skeleton.

What the game can change, and how it is stored:

  - Face and body shape: every slider is one or two morph targets, each a list of vertices that move and by how much
    (and how their normals turn, for the face). The face's come from MakeHuman's own targets; the body's (feminine,
    build, weight, age, heritage) from MakeHuman's macro settings, put onto the shared skeleton as every character is.
    On the head they are exact: the head is MakeHuman's own, smoothed twice, so each target is smoothed the same way.
    Everything else (the uniform, the vest, the helmet, the hair) moves as the skin nearest it moves; the eyes move
    whole, with the skin round them.
  - Skin: the head painted from several of MakeHuman's skins, without hair; one normal and one roughness map for all.
  - Hair, beard and brows: masks of where the hairs are, one per style, which the game colours over the skin.
  - Long hair: MakeHuman's hair meshes, drawn only without a helmet.
  - The helmet and the headset: their own parts, so they can be left off.
  - Eyes: one picture per colour.
  - The kit's colours: the attackers' and the defenders', each with the pattern and patches every soldier on a side wears.

Writes Assets/human/custom.json, custom.bin (and @1, @2), custom_morphs.bin and Assets/human/textures/hd_custom_*.
"""
import json
import math
import os
import sys
import time

import bmesh
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_soldiers as bs  # noqa: E402
import build_fp_arms as fp  # noqa: E402
import build_operator as op  # noqa: E402

from bl_ext.blender_org.mpfb.services.humanservice import HumanService  # noqa: E402
from bl_ext.blender_org.mpfb.services.targetservice import TargetService  # noqa: E402
from bl_ext.blender_org.mpfb.services.locationservice import LocationService  # noqa: E402

ARGS = bs.args
PALETTE = ARGS[ARGS.index("--palette") + 1] if "--palette" in ARGS else "attackers"
PAINT_ONLY = PALETTE != "attackers"
OUT = bs.OUT
T0 = time.time()
TARGETS_DIR = LocationService.get_mpfb_data("targets")
USER_DATA = os.path.join(bpy.utils.user_resource("EXTENSIONS"), ".user", "blender_org", "mpfb", "data")


def log(text):
    print(f"[custom {time.time() - T0:6.1f}s] {text}", flush=True)


# The body every choice starts from: an athletic man of no one heritage. Every change is made from here.
CUSTOM = {"id": "custom", "team": 0, "hd": True, "skin": "young_caucasian_male", "eyes": "brown", "brows": "eyebrow010",
          "phenotype": {"gender": 1.0, "muscle": 0.62, "weight": 0.5, "age": 0.5, "race": {"african": 0.34, "asian": 0.33, "caucasian": 0.33}},
          "targets": [], "sleeve": bs.FULL_SLEEVE, "head": "helmet", "gear": "anchor"}
bs.CHARACTERS.append(CUSTOM)
TEAM = "a" if PALETTE == "attackers" else "d"
op.ID = f"custom_{TEAM}"
op.V = CUSTOM
# Every soldier on a side wears the same patches; the names on them are the side's, not the player's.
PATCHES = ("SLIPSTREAM", "O POS", "SLIPSTREAM PMC", "SL|21", "OPERATOR")
if PALETTE == "attackers":
    op.STYLE = dict(op.STYLES["varga"], patches=PATCHES, headset=True, beard=0.0)
    fp.GLOVES[op.ID] = fp.GLOVES["varga"]
else:
    op.STYLE = dict(op.STYLES["reyes"], patches=PATCHES, headset=True, beard=0.0)
    fp.GLOVES[op.ID] = fp.GLOVES["reyes"]
for name, colour in op.STYLE.get("colours", {}).items():
    # The kit's colours only: skin and hair are the player's.
    if name not in ("TAN", "HAIR"):
        setattr(op, name, np.array(colour, np.float64))

# MARK: what can be chosen

# Skins, palest first: MakeHuman's, with how each is called in the game.
SKINS = [("young_caucasian_female", "Porcelain"), ("young_caucasian_male", "Fair"), ("middleage_caucasian_male", "Light"),
         ("young_asian_male", "Golden"), ("middleage_asian_male", "Olive"), ("middleage_african_male", "Brown"),
         ("young_african_male", "Dark"), ("old_african_male", "Deep")]
EYES = [("brown", "Brown"), ("brownlight", "Hazel"), ("green", "Green"), ("bluegreen", "Blue-green"), ("blue", "Blue"),
        ("lightblue", "Light blue"), ("grey", "Grey"), ("ice", "Pale")]
HAIR_MASKS = [("bald", "Bald"), ("shaved", "Shaved"), ("buzz", "Buzz cut"), ("crew", "Crew cut"), ("receding", "Receding")]
BEARD_MASKS = [("none", "Clean"), ("stubble", "Stubble"), ("short", "Short beard"), ("full", "Full beard"),
               ("goatee", "Goatee"), ("moustache", "Moustache")]
# MakeHuman's hair meshes, drawn only bareheaded.
HAIR_CARDS = [("short02", "Short"), ("bob02", "Bob"), ("ponytail01", "Ponytail"), ("long01", "Long"), ("afro01", "Afro")]


def both(name):
    return [f"l-{name}", f"r-{name}"]


# Face sliders: (id, name, section, targets one way, targets the other way). MakeHuman's own targets.
FACE = [
    ("brow_height", "Brow height", "Brows", ["eyebrows-trans-down"], ["eyebrows-trans-up"]),
    ("brow_ridge", "Brow ridge", "Brows", ["eyebrows-trans-backward"], ["eyebrows-trans-forward"]),
    ("eye_height", "Eye height", "Eyes", both("eye-trans-down"), both("eye-trans-up")),
    ("eye_spacing", "Eye spacing", "Eyes", both("eye-trans-in"), both("eye-trans-out")),
    ("eye_tilt", "Eye tilt", "Eyes", both("eye-eyefold-angle-down"), both("eye-eyefold-angle-up")),
    ("eye_bags", "Eye bags", "Eyes", both("eye-bag-decr"), both("eye-bag-incr")),
    ("lids", "Eyelids", "Eyes", both("eye-eyefold-down"), both("eye-eyefold-up")),
    ("nose_length", "Nose length", "Nose", ["nose-scale-vert-decr"], ["nose-scale-vert-incr"]),
    ("nose_width", "Nose width", "Nose", ["nose-scale-horiz-decr"], ["nose-scale-horiz-incr"]),
    ("nose_depth", "Nose depth", "Nose", ["nose-scale-depth-decr"], ["nose-scale-depth-incr"]),
    ("nose_bridge", "Bridge", "Nose", ["nose-hump-decr"], ["nose-hump-incr"]),
    ("nose_tip", "Tip", "Nose", ["nose-point-down"], ["nose-point-up"]),
    ("nostrils", "Nostrils", "Nose", ["nose-flaring-decr"], ["nose-flaring-incr"]),
    ("cheekbones", "Cheekbones", "Cheeks", both("cheek-bones-decr"), both("cheek-bones-incr")),
    ("cheeks", "Fullness", "Cheeks", both("cheek-volume-decr"), both("cheek-volume-incr")),
    ("cheek_height", "Height", "Cheeks", both("cheek-trans-down"), both("cheek-trans-up")),
    ("mouth_width", "Width", "Mouth", ["mouth-scale-horiz-decr"], ["mouth-scale-horiz-incr"]),
    ("mouth_height", "Height", "Mouth", ["mouth-trans-down"], ["mouth-trans-up"]),
    ("lips", "Lips", "Mouth", ["mouth-upperlip-volume-decr", "mouth-lowerlip-volume-decr"], ["mouth-upperlip-volume-incr", "mouth-lowerlip-volume-incr"]),
    ("mouth_corners", "Corners", "Mouth", ["mouth-angles-down"], ["mouth-angles-up"]),
    ("jaw", "Jaw width", "Jaw", ["chin-bones-decr"], ["chin-bones-incr"]),
    ("chin_width", "Chin width", "Jaw", ["chin-width-decr"], ["chin-width-incr"]),
    ("chin_length", "Chin length", "Jaw", ["chin-height-decr"], ["chin-height-incr"]),
    ("chin_jut", "Chin jut", "Jaw", ["chin-prominent-decr"], ["chin-prominent-incr"]),
    ("chin_cleft", "Cleft", "Jaw", [], ["chin-cleft-incr"]),
    ("head_shape", "Shape", "Head", ["head-oval"], ["head-square"]),
    ("forehead", "Forehead", "Head", ["forehead-trans-backward"], ["forehead-trans-forward"]),
    ("temples", "Temples", "Head", ["forehead-temple-decr"], ["forehead-temple-incr"]),
    ("ears", "Ears", "Head", both("ear-scale-decr"), both("ear-scale-incr")),
    ("ears_out", "Ears out", "Head", both("ear-wing-decr"), both("ear-wing-incr")),
]
# Body sliders: (id, name, section, phenotype one way, phenotype the other way); the base is CUSTOM's.
BODY = [
    ("feminine", "Feminine", "Body", None, {"gender": 0.0, "cupsize": 0.4}),
    ("build", "Build", "Body", {"muscle": 0.3}, {"muscle": 0.95}),
    ("weight", "Weight", "Body", {"weight": 0.3}, {"weight": 0.8}),
    ("age", "Age", "Body", {"age": 0.375}, {"age": 0.875}),
    ("african", "African", "Heritage", None, {"race": {"african": 1.0, "asian": 0.0, "caucasian": 0.0}}),
    ("asian", "Asian", "Heritage", None, {"race": {"african": 0.0, "asian": 1.0, "caucasian": 0.0}}),
    ("european", "European", "Heritage", None, {"race": {"african": 0.0, "asian": 0.0, "caucasian": 1.0}}),
]


# MARK: state

class S:
    head_pre = None       # the head before it was smoothed, still numbered as the base mesh is
    scale = 1.0
    floor = 0.0
    offsets = None        # each joint's move onto the shared skeleton, for the base body
    targets = []          # [{"name", "basemesh": (BODY_VERTS, 3) Blender world delta, "conform": (J, 3) or None}]
    head_sub = None       # (coords, normals, triangles) of the smoothed head, unchanged
    head_delta = None     # (T, n, 3) and normals (T, n, 3)


_subdivide = fp.subdivide


def stash_subdivide(ob, levels=1):
    """The head is smoothed in place; keep it as it was, to smooth each target the same way."""
    if ob.name == "HD.head" and S.head_pre is None:
        c = ob.copy()
        c.data = ob.data.copy()
        c.name = c.data.name = "CC.head_pre"
        bpy.context.collection.objects.link(c)
        S.head_pre = c
    return _subdivide(ob, levels)


fp.subdivide = stash_subdivide


def world_coords(ob, me=None):
    me = me or ob.data
    p = np.zeros(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", p)
    m = np.array(ob.matrix_world)
    return p.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]


def mix_coords(basemesh):
    """The base mesh's vertices as its shape keys have them, in world space."""
    return np.array([tuple(c) for c in bs.shaped_coords(basemesh)], np.float64)


def game(d):
    """A Blender-space direction in game space, unscaled."""
    return np.stack([-d[..., 1], d[..., 2], -d[..., 0]], axis=-1)


# MARK: the human, and how each target moves it

def human_dict(phenotype):
    v = CUSTOM
    return {
        "name": "Soldier", "phenotype": phenotype, "targets": [], "rig": "mixamo",
        "eyes": "high-poly/high-poly.mhclo", "eyebrows": f"{v['brows']}/{v['brows']}.mhclo",
        "eyelashes": "eyelashes01/eyelashes01.mhclo", "hair": "", "teeth": "", "tongue": "",
        "skin_mhmat": f"{v['skin']}/{v['skin']}.mhmat", "skin_material_type": "MAKESKIN", "eyes_material_type": "MAKESKIN",
        "clothes": [], "proxy": "", "makeup": [], "expressions": [],
        "skin_material_settings": {}, "eyes_material_settings": {}, "color_adjustments": {}, "alternative_materials": {},
    }


def base_phenotype():
    p = dict(bs.PHENOTYPE)
    p.update(CUSTOM["phenotype"])
    return p


def face_targets(basemesh):
    """Loads each face slider's targets onto the base mesh (at nothing) and reads how far each moves each vertex."""
    me = basemesh.data
    m3 = np.array(basemesh.matrix_world)[:3, :3]
    loaded = {}
    out = []
    for sid, name, section, neg, pos in FACE:
        for side, names in (("neg", neg), ("pos", pos)):
            if not names:
                continue
            total = np.zeros((bs.BODY_VERTS, 3))
            for t in names:
                if t not in loaded:
                    sub = t.split("-")[1] if t[:2] in ("l-", "r-") else t.split("-")[0]
                    folder = {"eyebrows": "eyebrows", "eye": "eyes", "cheek": "cheek", "ear": "ears", "forehead": "forehead",
                              "chin": "chin", "head": "head", "nose": "nose", "mouth": "mouth"}[sub]
                    path = os.path.join(TARGETS_DIR, folder, t + ".target.gz")
                    key = TargetService.load_target(basemesh, path, weight=0.0, name=f"cc.{t}")
                    basis = me.shape_keys.reference_key
                    a = np.zeros(len(me.vertices) * 3)
                    b = np.zeros(len(me.vertices) * 3)
                    key.data.foreach_get("co", a)
                    basis.data.foreach_get("co", b)
                    loaded[t] = ((a - b).reshape(-1, 3) @ m3.T)[:bs.BODY_VERTS]
                total += loaded[t]
            out.append({"name": f"{sid}.{side}", "basemesh": total, "conform": None})
            log(f"target {sid}.{side}: moves up to {np.linalg.norm(total, axis=1).max() * S.scale * 1000:.1f} mm")
    return out


def body_targets(joint_names, joint_index, rest, base_coords):
    """Builds the body again with each macro setting changed, fitted to its own skeleton, and reads how far each vertex
    moves once both are put onto the shared skeleton."""
    out = []
    settings = HumanService.get_default_deserialization_settings()
    settings["subdiv_levels"] = 0
    settings["material_instances"] = "NEVER"
    for sid, name, section, neg, pos in BODY:
        for side, change in (("neg", neg), ("pos", pos)):
            if change is None:
                continue
            ph = base_phenotype()
            for k, v in change.items():
                ph[k] = dict(v) if isinstance(v, dict) else v
            before = set(bpy.data.objects)
            bm = HumanService.deserialize_from_dict(human_dict(ph), settings)
            rig = bm.parent
            coords = mix_coords(bm)[:bs.BODY_VERTS]
            own = {b.name: bs.bone_rest(rig, b.name, S.scale, S.floor) for b in bs.joint_order(rig)}
            offsets = np.zeros((len(joint_names), 3))
            for n in own:
                offsets[joint_index[n]] = rest[n].to_translation() - own[n].to_translation()
            d = coords - base_coords
            out.append({"name": f"{sid}.{side}", "basemesh": d, "conform": offsets - S.offsets})
            log(f"target {sid}.{side}: body moves up to {np.linalg.norm(d, axis=1).max() * S.scale * 100:.1f} cm before "
                f"it is put on the skeleton, joints up to {np.linalg.norm(offsets - S.offsets, axis=1).max() * 100:.1f} cm")
            for o in list(set(bpy.data.objects) - before):
                bpy.data.objects.remove(o)
    return out


def smooth_head(delta_world):
    """The head smoothed twice, with the base mesh moved by `delta_world` first: (coords, normals) in world space."""
    pre = S.head_pre
    c = pre.copy()
    c.data = pre.data.copy()
    bpy.context.collection.objects.link(c)
    src = np.zeros(len(c.data.vertices), np.int32)
    c.data.attributes["cc_src"].data.foreach_get("value", src)
    m = np.array(c.matrix_world)
    inv = np.linalg.inv(m[:3, :3])
    co = np.zeros(len(c.data.vertices) * 3)
    c.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3) + delta_world[src] @ inv.T
    c.data.vertices.foreach_set("co", co.ravel())
    c.data.update()
    _subdivide(c, 2)
    me = c.data
    p = world_coords(c)
    n = np.zeros(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", n)
    n = n.reshape(-1, 3) @ m[:3, :3].T
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    tris = None
    if S.head_sub is None:
        me.calc_loop_triangles()
        tris = np.zeros(len(me.loop_triangles) * 3, np.int32)
        me.loop_triangles.foreach_get("vertices", tris)
        tris = tris.reshape(-1, 3)
    bpy.data.objects.remove(c)
    bpy.data.meshes.remove(me)
    return p, n, tris


def head_deltas():
    p0, n0, tris = smooth_head(np.zeros((bs.BODY_VERTS, 3)))
    S.head_sub = (p0, n0, tris)
    dp = np.zeros((len(S.targets), len(p0), 3), np.float32)
    dn = np.zeros_like(dp)
    for k, t in enumerate(S.targets):
        p, n, _ = smooth_head(t["basemesh"])
        dp[k], dn[k] = p - p0, n - n0
    S.head_delta = (dp, dn)
    log(f"head: {len(p0)} vertices smoothed again for each of {len(S.targets)} targets")


# MARK: the head's skin, and hair as masks

def custom_head(sources):
    """op.head(), with the head laid out from several skins at once: returns the head and one base picture per skin."""
    neck = op.bone("Neck")
    me_b = op.C.basemesh.data
    a = me_b.attributes.new("cc_src", "INT", "POINT")
    a.data.foreach_set("value", np.arange(len(me_b.vertices), dtype=np.int32))
    ob = bs.extract(op.C.basemesh, None, "HD.head", lambda co: co.z > neck.z - op.mm(52) and abs(co.x) < 0.2)
    bs.keep_largest_island(ob)
    me = ob.data
    W, H = op.HEAD_SIZE
    pics = []
    first = None
    for path in sources:
        img = bpy.data.images.load(path)
        if first is None:
            first = img.size[:]
        elif tuple(img.size) != tuple(first):
            img.scale(first[0], first[1])
        pics.append(bs.pixels_of(img)[::-1, :, :3])
        bpy.data.images.remove(img)
    SH, SW = pics[0].shape[:2]
    uv = op.loop_uvs(me)
    bases = [np.zeros((H, W, 3), np.float32) for _ in pics]
    for b, src in zip(bases, pics):
        b[:] = src.reshape(-1, 3).mean(axis=0)
    islands = sorted(fp.uv_islands(me, uv.astype(np.float32)), key=len, reverse=True)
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
        for b, src in zip(bases, pics):
            b[ty:ty + th, tx:tx + tw] = np.clip(op.upscale(src[y0:y1, x0:x1], th, tw), 0, 1)
        uv[loops, 0] = (tx + (uv[loops, 0] * SW - x0) * s) / W
        uv[loops, 1] = 1 - (ty + ((1 - uv[loops, 1]) * SH - y0) * s) / H
    op.set_loop_uvs(me, uv)
    fp.subdivide(ob, 2)
    return op.part(ob, "skin"), bases


def save_mask(img, fname):
    """A mask (H, W) in [0, 1], stored grey."""
    return op.save_picture(np.repeat(np.clip(img, 0, 1)[..., None], 3, axis=2).astype(np.float32), fname, "JPEG")


def paint_custom_head(head_ob, eyes_ob, bases, cards):
    """op.paint_head without the hair: one skin per base, one normal and roughness map, and the hair, beard and brows as
    masks. Returns (skin names, normal, arm, {hair style: mask}, {beard style: mask})."""
    W, H = op.HEAD_SIZE
    q = 4 if op.FAST else 1
    smooth, mm, noise, streaks = op.smooth, op.mm, op.noise, op.streaks
    if q > 1:
        W, H = W // q, H // q
        bases = [b[::q, ::q] for b in bases]
    rng = np.random.default_rng(41)
    pos, nor, uv = op.triangles(head_ob.data)
    tri_uv = np.stack([uv[..., 0] * W, (1 - uv[..., 1]) * H], axis=-1)
    rows, cols, P, N, TU, TV = fp.rasterize(tri_uv, pos, nor, (W, H))
    covered = np.zeros((H, W), bool)
    covered[rows, cols] = True
    area = 0.5 * np.linalg.norm(np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0]), axis=1).sum()
    texel = math.sqrt(area / covered.sum())
    per_mm = mm(1) / texel
    L = op.face_landmarks(head_ob, eyes_ob)
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    nose, mouth, eye_z = L["nose"], L["mouth"], L["eye_z"]
    below, back, up = nose[2] - z, y - nose[1], z - eye_z

    def at(values):
        img = np.zeros((H, W), np.float32)
        img[rows, cols] = values
        return img

    # The same blood, blotches, moles and lips as op.paint_head, as one multiplier over every skin.
    tone = np.ones((H, W, 3), np.float32) * op.TAN
    cheek = np.exp(-(((np.abs(x) - 0.038) / 0.022) ** 2 + ((below - 0.0) / 0.024) ** 2)) * (back < 0.07)
    nose_red = np.exp(-((x / 0.014) ** 2 + ((below - 0.004) / 0.016) ** 2))
    ear = smooth(0.074, 0.084, np.abs(x)) * (np.abs(up) < 0.045)
    flush = at(np.clip(0.5 * cheek + 0.55 * nose_red + 0.6 * ear, 0, 1))
    tone *= 1 - flush[..., None] * np.array([0.0, 0.085, 0.10], np.float32)
    under_eye = np.exp(-(((np.abs(x) - 0.031) / 0.017) ** 2 + ((up + 0.013) / 0.007) ** 2)) * (back < 0.05)
    tone *= 1 - at(under_eye)[..., None] * np.array([0.10, 0.13, 0.11], np.float32)
    blotch = noise(H, W, 9 * per_mm, rng) * 0.035 + noise(H, W, 2.2 * per_mm, rng) * 0.022
    tone *= 1 + blotch[..., None] * np.array([0.7, 1.0, 1.15], np.float32)
    moles = np.clip(noise(H, W, 1.1 * per_mm, rng) - 3.3, 0, 1) * 2.2
    tone *= 1 - np.clip(moles, 0, 0.55)[..., None] * np.array([0.5, 0.62, 0.68], np.float32)
    lips = 1 - smooth(0.72, 1.08, np.sqrt(((x - mouth[0]) / 0.027) ** 2 + ((z - mouth[2]) / 0.0118) ** 2))
    lips *= back < 0.03
    lip_img = at(lips)
    tone *= 1 - lip_img[..., None] * np.array([0.02, 0.22, 0.20], np.float32)

    pore_size = at(0.45 + 0.75 * np.clip(nose_red + 0.6 * cheek, 0, 1))
    fine = noise(H, W, 0.14 * per_mm, rng)
    pits = np.clip(noise(H, W, 0.22 * per_mm, rng) - 0.7, 0, None)
    height = (fine * 0.35 - pits * (0.6 + pore_size)) * mm(0.035)
    height += noise(H, W, 0.6 * per_mm, rng, stretch=3.0) * mm(0.018)
    crow = np.zeros(len(P), np.float32)
    for sx in (1.0, -1.0):
        corner = np.array([sx * 0.047, L["eye_l"][1] + 0.012, eye_z])
        d = P - corner
        r = np.linalg.norm(d, axis=1)
        ang = np.arctan2(d[:, 2], d[:, 0] * sx)
        crow += (np.maximum(0, np.cos(ang * 9.0)) ** 6 * np.exp(-((r - 0.012) / 0.009) ** 2) * (d[:, 0] * sx > 0) * (np.abs(ang) < 0.9)).astype(np.float32)
    height -= at(crow) * mm(0.05)
    brow_lines = np.maximum(0, np.sin((up - 0.03) / 0.0075 * 2 * np.pi)) ** 8 * smooth(0.028, 0.036, up) * (1 - smooth(0.058, 0.066, up)) * (np.abs(x) < 0.05) * (back < 0.05)
    height -= at(brow_lines) * mm(0.03) * (0.6 + 0.4 * noise(H, W, 6 * per_mm, rng))
    height += lip_img * noise(H, W, 0.35 * per_mm, rng, stretch=0.12) * mm(0.05)
    rough = np.full((H, W), 0.56, np.float32)
    t_zone = np.clip(nose_red + np.exp(-((x / 0.03) ** 2 + ((up - 0.045) / 0.02) ** 2)) * (back < 0.06), 0, 1)
    rough -= at(t_zone) * 0.12
    rough = rough * (1 - lip_img) + 0.34 * lip_img
    rough += blotch * 0.6

    # Which way hair lies: down and back over the scalp, down on the face.
    hairline = 0.064 - 0.046 * smooth(0.045, 0.09, back) - 0.11 * smooth(0.115, 0.17, back)
    scalp_v = smooth(hairline - 0.003, hairline + 0.007, up) * (1 - ear)
    lie = np.stack([np.zeros(len(P)), np.where(scalp_v > 0.05, 0.75, 0.15), np.full(len(P), -1.0)], axis=1)
    lie -= N * np.sum(lie * N, axis=1, keepdims=True)
    lie /= np.linalg.norm(lie, axis=1, keepdims=True) + 1e-9
    du, dv = np.sum(lie * TU, axis=1), np.sum(lie * TV, axis=1)
    norm = np.sqrt(du * du + dv * dv) + 1e-9
    du, dv = du / norm, dv / norm
    grain = streaks(rng.random((H, W)).astype(np.float32), rows, cols, du, dv, max(1, int(round(0.9 * per_mm))))
    grain = np.clip((grain - 0.5) * 7.0, -1, 1)
    specks = (rng.random((H, W)) > 0.88).astype(np.float32)
    strands = np.clip(streaks(specks, rows, cols, du, dv, max(1, int(round(0.6 * per_mm)))) * 4.5, 0, 1)
    long_grain = op.grain_of(H, W, rows, cols, du, dv, per_mm, rng)
    tiny = 0.99 + 0.01 * noise(H, W, 4 * per_mm, rng)
    patchy = 0.86 + 0.14 * noise(H, W, 5 * per_mm, rng)

    def sideburn(low):
        return smooth(0.078, 0.088, back) * (1 - smooth(0.098, 0.108, back)) * smooth(low[0], low[1], up)

    def scalp_mask(raise_temples=0.0, sides=None, thick=0.95):
        line = hairline + raise_temples * np.exp(-((np.abs(x) - 0.036) / 0.02) ** 2) * (back < 0.06)
        s = smooth(line - 0.003, line + 0.007, up) * (1 - ear)
        s = np.clip(s + sideburn((-0.03, -0.01)) * (up < line + 0.01), 0, 1)
        if sides is not None:
            # Short at the sides and back, below where the head turns to its top.
            low = smooth(0.046, 0.06, np.abs(x)) * (1 - smooth(0.075, 0.1, up))
            low = np.clip(low + smooth(0.12, 0.15, back) * (1 - smooth(0.035, 0.07, up)), 0, 1)
            s = s * (1 - low * (1 - sides))
        return at(s * np.clip(thick + (1 - thick) * grain, 0, 1)) * tiny

    hair = {
        "bald": None,
        "shaved": at(np.clip(scalp_v + sideburn((-0.03, -0.01)), 0, 1) * np.clip(0.3 + 0.7 * strands, 0, 1)) * 0.55,
        "buzz": scalp_mask(thick=0.78),
        "crew": scalp_mask(sides=0.42, thick=0.84),
        "receding": scalp_mask(raise_temples=0.024, thick=0.8),
    }

    top = 0.013 - 0.016 * smooth(0.04, 0.09, back)
    beard_v = smooth(top, top + 0.016, below) * (1 - smooth(0.08, 0.104, below)) * (1 - smooth(0.075, 0.098, back)) * smooth(-0.025, -0.01, back)
    beard_v *= np.clip(smooth(0.75, 1.15, np.sqrt(((x - mouth[0]) / 0.026) ** 2 + ((z - mouth[2]) / 0.0115) ** 2)) + smooth(0.03, 0.045, back), 0, 1)
    lip_hair = np.exp(-((x / 0.03) ** 2 + ((below - 0.024) / 0.0075) ** 2)) * (back < 0.03)
    chin = (1 - smooth(0.024, 0.036, np.abs(x))) * (back < 0.04)

    def grown(region, density):
        """A beard grown in thick over `region`, then single hairs at its edges."""
        full = at(np.clip(region * 1.8, 0, 1) * (0.58 + 0.42 * (0.5 + 0.5 * long_grain)))
        edge = at(region * np.clip(density + (1 - density) * strands, 0, 1)) * patchy
        return np.clip(np.maximum(full * density, edge), 0, 1)

    beards = {
        "none": np.zeros((H, W), np.float32),
        "stubble": at(beard_v * np.clip(0.24 + 0.76 * strands, 0, 1)) * patchy,
        "short": grown(np.clip(beard_v + lip_hair * 0.9, 0, 1) * (1 - lips), 0.6),
        "full": grown(np.clip(beard_v * 1.1 + lip_hair * 1.3 + sideburn((-0.115, -0.09)) * (1 - smooth(0.0, 0.02, up)), 0, 1) * (1 - lips), 0.9),
        "goatee": grown(np.clip(beard_v * chin + lip_hair * 1.3, 0, 1) * (1 - lips), 0.85),
        "moustache": grown(np.clip(lip_hair * 1.4, 0, 1) * (1 - lips), 0.85),
    }
    # Brows, in every beard mask: the cards' shade, then single hairs drawn out along them.
    brows = np.zeros((H, W), np.float32)
    lashes = np.zeros((H, W), np.float32)
    for name, r, c, colour, cover in cards:
        if "eyelash" in name:
            lashes[r, c] = np.maximum(lashes[r, c], np.clip(cover * 1.5, 0, 0.9))
            continue
        a = np.clip(cover * 0.7, 0, 0.9).astype(np.float32)
        brows[r, c] = np.maximum(brows[r, c], a)
        brow = np.zeros((H, W), np.float32)
        brow[r, c] = cover
        idx = np.flatnonzero(brow[rows, cols] > 0.08)
        flow = np.stack([np.sign(P[idx, 0]) * 0.94, np.zeros(len(idx)), np.full(len(idx), 0.34)], axis=1)
        flow -= N[idx] * np.sum(flow * N[idx], axis=1, keepdims=True)
        bu, bv = np.sum(flow * TU[idx], axis=1), np.sum(flow * TV[idx], axis=1)
        bn = np.sqrt(bu * bu + bv * bv) + 1e-9
        hairs = streaks((rng.random((H, W)) > 0.72).astype(np.float32), rows[idx], cols[idx], bu / bn, bv / bn, max(1, int(round(1.8 * per_mm))))
        k = np.clip(hairs * 3.2, 0, 1) * np.clip(brow[rows[idx], cols[idx]] * 2.2, 0, 1) * 0.95
        brows[rows[idx], cols[idx]] = np.maximum(brows[rows[idx], cols[idx]], k)
        height[rows[idx], cols[idx]] += k * mm(0.04)
    for k in beards:
        beards[k] = np.maximum(beards[k], brows)

    normal = op.normal_map(height, texel)
    arm = np.stack([np.ones_like(rough), np.clip(rough, 0.2, 1), np.zeros_like(rough)], axis=2)
    nfile = op.save_picture(fp.dilate(normal, covered, 8), "hd_custom_head_normal.png")
    afile = op.save_picture(fp.dilate(arm, covered, 8), "hd_custom_head_arm.png")
    skins = []
    lash_tint = op.HAIR.astype(np.float32) * 0.45
    # MakeHuman's skins have hair painted on: stubble on the jaw and the scalp, and on some a whole head of it. Where
    # hair grows, each skin is painted over with its own bare skin (from the middle of the forehead), mottled as skin
    # is, so the hair the game draws is the only hair there is.
    wide_scalp = smooth(hairline - 0.016, hairline + 0.004, up) * (1 - ear * 0.6)
    wide_beard = smooth(top - 0.012, top + 0.006, below) * (1 - smooth(0.095, 0.12, below)) * (1 - smooth(0.085, 0.105, back)) * smooth(-0.04, -0.02, back)
    wide_side = smooth(0.07, 0.082, back) * (1 - smooth(0.104, 0.116, back)) * smooth(-0.12, -0.09, up) * (up < hairline + 0.02)
    region = at(np.clip(np.maximum(np.maximum(wide_scalp, wide_beard * (1 - lips)), np.maximum(wide_side, lip_hair * 1.2 * (1 - lips))), 0, 1))
    forehead = (up > 0.012) & (up < 0.036) & (np.abs(x) < 0.026) & (back < 0.025)
    mottle = 1 + (noise(H, W, 6 * per_mm, rng) * 0.03 + noise(H, W, 1.5 * per_mm, rng) * 0.02)[..., None]
    for (key, label), b in zip(SKINS, bases):
        albedo = op.linear(b.astype(np.float64)).astype(np.float32)
        bare = np.median(albedo[rows[forehead], cols[forehead]], axis=0)
        albedo = albedo * (1 - region[..., None]) + (bare * mottle * np.array([1.0, 0.985, 0.98], np.float32)) * region[..., None]
        albedo *= tone
        albedo = albedo * (1 - lashes[..., None]) + lash_tint * lashes[..., None]
        mean = albedo[covered].mean(axis=0)
        fname = op.save_picture(fp.dilate(op.srgb(np.clip(albedo, 0, 1)).astype(np.float32), covered, 8), f"hd_custom_skin_{key}.jpg", "JPEG")
        skins.append({"id": key, "name": label, "albedo": fname, "mean": [float(v) for v in mean]})
        log(f"skin {key}: mean {mean.round(3).tolist()}")
    hair_files = {k: (save_mask(fp.dilate(np.repeat(v[..., None], 3, axis=2), covered, 8)[..., 0], f"hd_custom_hair_{k}.jpg") if v is not None else None)
                  for k, v in hair.items()}
    beard_files = {k: save_mask(fp.dilate(np.repeat(v[..., None], 3, axis=2), covered, 8)[..., 0], f"hd_custom_beard_{k}.jpg") for k, v in beards.items()}
    log("head: painted skins, hair and beards")
    return skins, nfile, afile, hair_files, beard_files


# MARK: hair meshes

def hair_cards(basemesh):
    out = []
    for key, label in HAIR_CARDS:
        path = os.path.join(USER_DATA, "hair", key, key + ".mhclo")
        ob = HumanService.add_mhclo_asset(path, basemesh, asset_type="Hair", subdiv_levels=0, material_type="MAKESKIN")
        for m in list(ob.modifiers):
            if m.type != "ARMATURE":
                ob.modifiers.remove(m)
        # MakeHuman's hair is a few hundred cards; smoothed once, their edges and the way they fall are no longer blocky.
        _subdivide(ob, 1)
        tex = bs.texture_nodes(ob.data.materials[0])["diffuse"]
        px = bs.pixels_of(tex)
        solid = px[..., 3] > 0.5
        grey = (px[..., :3] @ np.array([0.2126, 0.7152, 0.0722], np.float32))[solid].mean()
        # Grey, a little lighter than middle, so the game's colour is what shows.
        k = 0.55 / max(grey, 1e-3)
        fname = bs.write_texture(tex, f"hd_custom_hair_card_{key}", 1024, colour=(k, k, k), saturation=0.0, alpha=True)
        mean_lin = float(op.linear(np.array([min(0.55, 1.0)]))[0])
        op.material(f"hair_{key}", albedo=fname, roughness=0.75, specular=0.6, alphaCut=0.5, twoSided=True)
        ob["cc_group"] = f"hair_{key}"
        op.part(ob, f"hair_{key}")
        out.append({"id": key, "name": label, "group": f"hair_{key}", "mean": mean_lin})
        log(f"hair {key}: {len(ob.data.vertices)} vertices")
    return out


# MARK: export

def custom_export(level, joint_index):
    """op.export, with every part drawn on its own (the helmet, the headset, each hair) and what is needed to move each
    vertex for the morph targets."""
    keep = 1.0 if level == 0 else op.LIGHTER[level - 1][2]
    C = op.C
    obs = [o for o in C.parts if o["hd_detail"] <= 2 - level]
    added = []
    for ob in obs:
        for m in ob.modifiers:
            if m.type == "ARMATURE":
                m.show_viewport = False
        if level > 0 and len(ob.data.polygons) > 24:
            m = ob.modifiers.new("Lighter", "DECIMATE")
            m.ratio = max(keep * ob.get("hd_keep", 1.0), 0.02)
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
        p = op.coords(me) @ world[:3, :3].T + world[:3, 3]
        vn = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("normal", vn)
        vn = vn.reshape(-1, 3).astype(np.float64) @ world[:3, :3].T
        cn = np.zeros(len(me.loops) * 3, np.float32)
        me.corner_normals.foreach_get("vector", cn)
        cn = cn.reshape(-1, 3).astype(np.float64) @ world[:3, :3].T
        uv = op.loop_uvs(me) if me.uv_layers.active else np.zeros((len(me.loops), 2))
        joints, weights = op.vertex_weights(ob, me, joint_index)
        pieces.append({"ob": ob, "p": p, "vn": vn, "tv": tv, "tl": tl, "cn": cn, "uv": uv, "joints": joints, "weights": weights,
                       "group": ob.get("cc_group", "base"), "kind": ob["hd_material"]})
        ob.evaluated_get(dg).to_mesh_clear()
    for ob, m in added:
        ob.modifiers.remove(m)
    # What shades what: only what every soldier wears, so leaving the helmet off leaves no shadow of it.
    occluders = [x for x in pieces if x["group"] == "base"]
    if op.FAST:
        aos = [np.ones(len(x["p"]), np.float32) for x in pieces]
    else:
        base_aos = op.occlusion([(x["p"], x["vn"], x["tv"].reshape(-1, 3)) for x in occluders])
        it = iter(base_aos)
        aos = []
        others = [x for x in pieces if x["group"] != "base"]
        other_aos = op.occlusion([(x["p"], x["vn"], x["tv"].reshape(-1, 3)) for x in occluders + others])[len(occluders):] if others else []
        it2 = iter(other_aos)
        for x in pieces:
            aos.append(next(it) if x["group"] == "base" else next(it2))
        for x, ao in zip(pieces, aos):
            if x["kind"] == "eyes":
                ao[:] = 1.0
            elif x["kind"] == "skin":
                ao[:] = 1.0 - 0.6 * (1.0 - ao)

    verts, skins, indices, submeshes = [], [], [], []
    meta = {"p": [], "kind": [], "joints": [], "weights": []}
    total = 0
    groups = ["base"] + sorted({x["group"] for x in pieces} - {"base"})
    kinds = op.ORDER + sorted({x["kind"] for x in pieces} - set(op.ORDER))
    for group in groups:
        for kind in kinds:
            start = sum(len(i) for i in indices)
            for x, ao in zip(pieces, aos):
                if x["kind"] != kind or x["group"] != group:
                    continue
                key = np.concatenate([x["tv"][:, None].astype(np.float64), np.round(x["cn"][x["tl"]], 3), np.round(x["uv"][x["tl"]], 5)], axis=1)
                uniq, inverse = np.unique(key, axis=0, return_inverse=True)
                vi = uniq[:, 0].astype(np.int64)
                p, n, uvs = x["p"][vi], uniq[:, 1:4], uniq[:, 4:6]
                j, w = x["joints"][vi], x["weights"][vi]
                g = np.stack([-p[:, 1], p[:, 2] - C.floor, -p[:, 0]], axis=1) * C.scale
                g += np.einsum("nk,nkc->nc", w, S.offsets[j])
                gn = game(n)
                gn /= np.linalg.norm(gn, axis=1, keepdims=True) + 1e-12
                zero = np.zeros((len(vi), 3))
                verts.append(np.concatenate([g, gn, uvs[:, [0]], 1 - uvs[:, [1]], zero, ao[vi][:, None]], axis=1).astype(np.float32))
                skins.append(np.concatenate([j.astype(np.float32), w], axis=1).astype(np.float32))
                indices.append((inverse.reshape(-1) + total).astype(np.uint32))
                meta["p"].append(p)
                meta["kind"].append(np.full(len(vi), kinds.index(kind)))
                meta["joints"].append(j)
                meta["weights"].append(w)
                total += len(vi)
            count = sum(len(i) for i in indices) - start
            if count:
                submeshes.append({"group": group, "kind": kind, "start": start, "count": count})
    name = "custom" if level == 0 else f"custom@{level}"
    verts, skins, indices = np.concatenate(verts), np.concatenate(skins), np.concatenate(indices)
    for k in meta:
        meta[k] = np.concatenate(meta[k])
    meta["kinds"] = kinds
    with open(os.path.join(OUT, f".{name}.bin.new"), "wb") as f:
        f.write(verts.tobytes())
        f.write(skins.tobytes())
        f.write(indices.tobytes())
    log(f"version {level}: {len(verts)} vertices, {len(indices) // 3} triangles in {len(submeshes)} draws")
    entry = {"file": f"{name}.bin", "vertices": len(verts), "indices": len(indices), "submeshes": submeshes,
             "lodFrom": 0.0 if level == 0 else op.LIGHTER[level - 1][1]}
    return entry, meta


def nearest(tree, points):
    """For each point: the nearest triangle's index and the point's place on it."""
    idx = np.zeros(len(points), np.int64)
    loc = np.zeros((len(points), 3))
    find = tree.find_nearest
    for i, q in enumerate(points.tolist()):
        hit = find(q)
        loc[i] = hit[0]
        idx[i] = hit[2]
    return idx, loc


def barycentric(tri_p, loc):
    a, b, c = tri_p[:, 0], tri_p[:, 1], tri_p[:, 2]
    v0, v1, v2 = b - a, c - a, loc - a
    d00, d01, d11 = (v0 * v0).sum(1), (v0 * v1).sum(1), (v1 * v1).sum(1)
    d20, d21 = (v2 * v0).sum(1), (v2 * v1).sum(1)
    den = d00 * d11 - d01 * d01
    den[np.abs(den) < 1e-20] = 1e-20
    v = (d11 * d20 - d01 * d21) / den
    w = (d00 * d21 - d01 * d20) / den
    bc = np.stack([1 - v - w, v, w], axis=1)
    return np.clip(bc, 0, 1) / np.clip(bc, 0, 1).sum(1, keepdims=True)


def morph_level(meta, body):
    """Every target's move of every vertex of one version, in game space: (positions (T, n, 3), normals (T, n, 3))."""
    p = meta["p"]
    kinds = np.array(meta["kinds"])[meta["kind"]]
    T = len(S.targets)
    dp = np.zeros((T, len(p), 3), np.float32)
    dn = np.zeros_like(dp)
    # The body's skin, for everything worn on it.
    tree, tri_v, base = body
    idx, loc = nearest(tree, p)
    tv = tri_v[idx]
    bc = barycentric(base[tv], loc)
    D = np.stack([t["basemesh"] for t in S.targets]).astype(np.float32)
    for k in range(T):
        dp[k] = np.einsum("nk,nkc->nc", bc, D[k][tv])
    # The eyes move whole, as the skin round each moves.
    eyes = kinds == "eyes"
    for side in (1.0, -1.0):
        m = eyes & (p[:, 0] * side > 0)
        if m.any():
            dp[:, m] = dp[:, m].mean(axis=1, keepdims=True)
    # The head itself: exact where it is the smoothed head, from the nearest place on it where it was made lighter.
    skin = np.flatnonzero(kinds == "skin")
    hp, hn, htris = S.head_sub
    hdp, hdn = S.head_delta
    kd = KDTree(len(hp))
    for i, q in enumerate(hp.tolist()):
        kd.insert(q, i)
    kd.balance()
    exact = np.zeros(len(skin), np.int64) - 1
    for k, i in enumerate(skin):
        co, j, dist = kd.find(p[i].tolist())
        if dist < 1e-6:
            exact[k] = j
    hit = exact >= 0
    dp[:, skin[hit]] = hdp[:, exact[hit]]
    dn[:, skin[hit]] = hdn[:, exact[hit]]
    if (~hit).any():
        htree = BVHTree.FromPolygons(hp.tolist(), htris.tolist(), epsilon=0.0)
        rest = skin[~hit]
        hidx, hloc = nearest(htree, p[rest])
        htv = htris[hidx]
        hbc = barycentric(hp[htv], hloc)
        for k in range(T):
            dp[k, rest] = np.einsum("nk,nkc->nc", hbc, hdp[k][htv])
            dn[k, rest] = np.einsum("nk,nkc->nc", hbc, hdn[k][htv])
    log(f"morphs: {hit.sum()} of {len(skin)} head vertices exact")
    # Into game space, and onto the shared skeleton.
    gp = game(dp) * S.scale
    gn = game(dn)
    j, w = meta["joints"], meta["weights"]
    for k, t in enumerate(S.targets):
        if t["conform"] is not None:
            gp[k] += np.einsum("nk,nkc->nc", w, t["conform"][j]).astype(np.float32)
    return gp.astype(np.float32), gn.astype(np.float32)


def uv_hash():
    h = 0.0
    for ob in sorted(op.C.parts, key=lambda o: o.name):
        if ob["hd_material"] in ("uniform", "boots", "soft", "hard") and ob.data.uv_layers.active:
            uv = op.loop_uvs(ob.data)
            h += float(np.round(uv, 4).sum()) + len(uv) * 0.001
    return round(h, 2)


# MARK: main

def main():
    path = os.path.join(OUT, "soldier.json")
    with open(path) as f:
        doc = json.load(f)
    joint_names = [bs.PREFIX + j["name"] for j in doc["joints"]]
    joint_index = {n: i for i, n in enumerate(joint_names)}
    rest = {bs.PREFIX + j["name"]: bs.mat_from_rows(j["bind"]) for j in doc["joints"]}
    C = op.C
    C.basemesh = op.build_human()
    C.rig = C.basemesh.parent
    lo, hi = bs.measure(C.basemesh)
    C.scale, C.floor = bs.TARGET_HEIGHT / (hi - lo), lo
    S.scale, S.floor = C.scale, C.floor
    own = {b.name: bs.bone_rest(C.rig, b.name, C.scale, lo) for b in bs.joint_order(C.rig)}
    S.offsets = np.zeros((len(joint_names), 3))
    for n in own:
        S.offsets[joint_index[n]] = rest[n].to_translation() - own[n].to_translation()
    base_coords = mix_coords(C.basemesh)[:bs.BODY_VERTS]

    cards = [o for o in C.rig.children if any(k in o.name.lower() for k in ("eyebrow", "eyelash"))]
    skin_paths = []
    for key, _ in SKINS:
        folder = os.path.join(USER_DATA, "skins", key)
        png = [f for f in os.listdir(folder) if f.endswith(".png") and "diffuse" in f.lower()]
        skin_paths.append(os.path.join(folder, png[0]))
    head_ob, bases = custom_head(skin_paths)
    eyes_ob = op.eyes()
    q = 4 if op.FAST else 1
    if not PAINT_ONLY:
        laid = op.lay_cards(head_ob, op.HEAD_SIZE[0] // q, op.HEAD_SIZE[1] // q, cards)
        skins, nfile, afile, hair_files, beard_files = paint_custom_head(head_ob, eyes_ob, bases, laid)
        op.material("skin", albedo=skins[1]["albedo"], normal=nfile, arm=afile, roughness=1.0, specular=0.7, subsurface=1.0)
        eyes = []
        for key, label in EYES:
            img = bpy.data.images.load(os.path.join(USER_DATA, "eyes", "materials", f"{key}_eye.png"))
            eyes.append({"id": key, "name": label,
                         "albedo": bs.write_texture(img, f"hd_eye_{key}", 1024, colour=(0.9, 0.87, 0.84), saturation=0.55)})
        op.material("eyes", albedo=eyes[0]["albedo"], roughness=0.07, castsShadow=False, color=[1.5, 1.5, 1.55])

    C.after_paint = []
    cloth_atlas = op.Atlas("uniform", 4096)
    shirt, trousers = op.uniform(cloth_atlas)
    hands = op.gloves(cloth_atlas)
    op.boots(cloth_atlas)
    gear_atlas = op.Atlas("gear", 4096)
    body = op.Body([shirt, trousers, hands])
    kit = op.Kit(gear_atlas)
    op.carrier(kit, body)
    op.belt(kit, body)
    op.clothing_extras(kit, body)
    op.collar(kit, head_ob, shirt)
    op.headgear(kit, head_ob, eyes_ob)
    op.cables(kit)
    C.follow = [shirt, head_ob, hands]
    kit.finish()
    op.hide_neck(head_ob)

    cloth_atlas.pack()
    for ob, _ in cloth_atlas.raster:
        cloth_atlas.lay(ob)
    cloth_atlas.paint_surfaces()
    op.finish_cloth(cloth_atlas)
    ua, un, ur = cloth_atlas.save()
    for step in C.after_paint:
        step()
    gear_atlas.pack()
    for ob in gear_atlas.objects:
        gear_atlas.lay(ob)
    for chart, paint, params in gear_atlas.stamps:
        paint(gear_atlas.tile(chart), **params)
    ga, gn, gr = gear_atlas.save()
    uvh = uv_hash()
    log(f"kit painted in the {PALETTE}' colours; layout {uvh}")

    json_path = os.path.join(OUT, "custom.json")
    if PAINT_ONLY:
        with open(json_path) as f:
            cj = json.load(f)
        if abs(cj["kitLayout"] - uvh) > 0.01:
            raise SystemExit(f"the kit is laid out differently from the attackers' ({cj['kitLayout']} against {uvh}): build both again")
        cj["teams"][PALETTE] = {"uniform": ua, "gear": ga}
        for extra in (un, ur, gn, gr):
            p = os.path.join(bs.TEX_OUT, extra)
            if os.path.exists(p):
                os.remove(p)
        with open(json_path + ".new", "w") as f:
            json.dump(cj, f, indent=1)
        os.replace(json_path + ".new", json_path)
        log(f"wrote the {PALETTE}' kit into custom.json")
        return

    op.material("uniform", albedo=ua, normal=un, arm=ur, roughness=1.0, specular=0.38)
    op.material("boots", albedo=ua, normal=un, arm=ur, roughness=1.0, metallic=1.0, specular=0.6)
    op.material("soft", albedo=ga, normal=gn, arm=gr, roughness=1.0, metallic=1.0, specular=0.45)
    op.material("hard", albedo=ga, normal=gn, arm=gr, roughness=1.0, metallic=1.0, specular=1.0)
    cards_out = hair_cards(C.basemesh)

    # The targets, last: loading them leaves the body as it is.
    S.targets = face_targets(C.basemesh) + body_targets(joint_names, joint_index, rest, base_coords)
    head_deltas()
    me = C.basemesh.data
    me.calc_loop_triangles()
    tri_v = np.zeros(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", tri_v)
    tri_v = tri_v.reshape(-1, 3)
    tri_v = tri_v[(tri_v < bs.BODY_VERTS).all(axis=1)]
    tree = BVHTree.FromPolygons(base_coords.tolist(), tri_v.tolist(), epsilon=0.0)
    body = (tree, tri_v, base_coords)

    levels = []
    blobs = []
    offset = 0
    target_levels = [[] for _ in S.targets]
    for level in (0, 1, 2):
        entry, meta = custom_export(level, joint_index)
        gp, gnorm = morph_level(meta, body)
        moved = 0
        for k in range(len(S.targets)):
            size = np.maximum(np.linalg.norm(gp[k], axis=1), np.linalg.norm(gnorm[k], axis=1) * 0.01)
            idx = np.flatnonzero(size > 2e-5).astype(np.uint32)
            data = idx.tobytes() + gp[k][idx].astype(np.float16).tobytes() + gnorm[k][idx].astype(np.float16).tobytes()
            target_levels[k].append({"offset": offset, "count": int(len(idx))})
            blobs.append(data)
            offset += len(data)
            moved += len(idx)
        log(f"version {level}: {moved} moves over {len(S.targets)} targets")
        levels.append(entry)
    sliders = []
    names = [t["name"] for t in S.targets]
    for sid, name, section, neg, pos in FACE:
        sliders.append({"id": sid, "name": name, "section": section,
                        "neg": names.index(f"{sid}.neg") if neg else -1, "pos": names.index(f"{sid}.pos") if pos else -1})
    for sid, name, section, neg, pos in BODY:
        sliders.append({"id": sid, "name": name, "section": section,
                        "neg": names.index(f"{sid}.neg") if neg is not None else -1, "pos": names.index(f"{sid}.pos") if pos is not None else -1})
    cj = {
        "levels": levels, "materials": op.MATERIALS, "kitLayout": uvh,
        "teams": {"attackers": {"uniform": ua, "gear": ga}},
        "skins": skins, "eyes": eyes,
        "hair": [{"id": k, "name": n, "mask": hair_files[k]} for k, n in HAIR_MASKS],
        "beards": [{"id": k, "name": n, "mask": beard_files[k]} for k, n in BEARD_MASKS],
        "hairCards": cards_out,
        "sliders": sliders,
        "targets": [{"name": t["name"], "levels": target_levels[k]} for k, t in enumerate(S.targets)],
        "morphs": "custom_morphs.bin",
    }
    with open(os.path.join(OUT, ".custom_morphs.bin.new"), "wb") as f:
        for b in blobs:
            f.write(b)
    for lv in levels:
        os.replace(os.path.join(OUT, "." + lv["file"] + ".new"), os.path.join(OUT, lv["file"]))
    os.replace(os.path.join(OUT, ".custom_morphs.bin.new"), os.path.join(OUT, "custom_morphs.bin"))
    old = {}
    if os.path.exists(json_path):
        with open(json_path) as f:
            old = json.load(f)
    if "defenders" in old.get("teams", {}) and abs(old.get("kitLayout", -1) - uvh) < 0.01:
        cj["teams"]["defenders"] = old["teams"]["defenders"]
    with open(json_path + ".new", "w") as f:
        json.dump(cj, f, indent=1)
    os.replace(json_path + ".new", json_path)
    log(f"wrote custom.json, {len(levels)} versions, {offset / 1e6:.1f} MB of morphs")


if __name__ == "__main__":
    main()
