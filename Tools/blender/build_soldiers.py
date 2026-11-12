"""Builds Strike's characters in Blender from MakeHuman's CC0 parts (the MPFB extension).

    /Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_soldiers.py -- [--preview DIR]

Six characters, three per team. Each has their own phenotype, face, skin, headgear and gear layout, but all are
bound to one skeleton and one set of animation clips (from PHENOTYPE): on export, each vertex moves by the
weighted difference between their own fitted joints and the shared ones. The clips are the CC0 Quaternius ones,
retargeted onto the shared skeleton. `--only a,b` previews those characters and writes nothing. Writes to
Assets/human/:

    soldier.json       joints, rest pose, clips and the list of outfits with their materials
    <outfit>.bin       Vertex[n], SkinVertex[n], UInt32[m], laid out as in Strike/Engine/ShaderTypes.h
    textures/          recoloured, downscaled copies of the textures the outfits use

Game space: metres, +X forward, +Y up, +Z the soldier's right. Blender space: +Z up, the body faces -Y.
"""
import json
import math
import os
import struct
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from bl_ext.blender_org.mpfb.services.humanservice import HumanService

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "Assets", "human")
TEX_OUT = os.path.join(OUT, "textures")
CLIP_SOURCE = os.path.join(ROOT, "Tools", "raw", "quaternius_human.json")
# Quaternius's Universal Animation Library (CC0), converted by Tools/blender/convert_ual.py: walk, jog, sprint, crouch,
# the three parts of a jump, a death and two hit flinches, all named UAL_*.
UAL_SOURCE = os.path.join(ROOT, "Tools", "raw", "ual_clips.json")
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = args[args.index("--preview") + 1] if "--preview" in args else None
os.makedirs(TEX_OUT, exist_ok=True)

TARGET_HEIGHT = 1.80
PREFIX = "mixamorig:"

# The shared body: an athletic adult man. The one skeleton and every clip come from this; no character is
# built on it directly. Each character has its own phenotype and own fitted rig, and export() moves their
# vertices onto this skeleton by weighted joint offsets, so joints line up while faces, chests, shoulders and
# hips stay their own. See conform in export_outfit.
PHENOTYPE = {
    "gender": 1.0, "age": 0.52, "height": 0.56, "proportions": 0.75, "muscle": 0.62, "weight": 0.5,
    "cupsize": 0.5, "firmness": 0.5, "race": {"african": 0.34, "asian": 0.33, "caucasian": 0.33},
}


def both(name, value):
    return [{"target": f"l-{name}", "value": value}, {"target": f"r-{name}", "value": value}]


def t(name, value):
    return {"target": name, "value": value}


FACE_REFERENCE = [t("chin-prominent-incr", 0.35), t("nose-hump-incr", 0.25)] + both("cheek-bones-incr", 0.3)
REFERENCE = {"id": "reference", "skin": "young_caucasian_male", "targets": FACE_REFERENCE, "brows": "eyebrow010"}

# Trousers, in linear colour (scaled up in the export).
RUST_CLOTH = (0.30, 0.20, 0.13)
UMBER_CLOTH = (0.17, 0.11, 0.075)
SAND_CLOTH = (0.36, 0.26, 0.17)
NAVY_CLOTH = (0.075, 0.10, 0.17)
STEEL_CLOTH = (0.11, 0.15, 0.24)
INK_CLOTH = (0.045, 0.06, 0.11)
# Shirt camouflage layers, sRGB 0-255, darkest pattern last. Warm rust and brown against the sand walls for
# attackers, cold navy for defenders: teams must read at a glance, whoever is wearing the colours.
RUST_CAMO = ("camo_rust", [(150, 92, 58), (112, 62, 40), (84, 66, 46), (46, 38, 30)])
EMBER_CAMO = ("camo_ember", [(164, 80, 42), (146, 70, 38), (124, 60, 34), (98, 48, 28)])
TAN_CAMO = ("camo_tan", [(160, 118, 78), (128, 90, 58), (100, 72, 48), (60, 46, 34)])
NAVY_CAMO = ("camo_navy", [(44, 66, 112), (32, 50, 90), (24, 34, 62), (16, 22, 40)])
STEEL_CAMO = ("camo_steel", [(74, 98, 142), (56, 78, 118), (42, 60, 96), (28, 40, 70)])
INK_CAMO = ("camo_ink", [(28, 40, 74), (20, 30, 58), (32, 48, 88), (12, 18, 36)])
# All but plain: a dark navy uniform cloth with only its dye uneven.
DUSK_CAMO = ("camo_dusk", [(36, 46, 70), (32, 42, 65), (40, 50, 75), (28, 37, 58)])
UMBER_CAMO = ("camo_umber", [(92, 68, 46), (86, 62, 42), (98, 72, 50), (78, 56, 38)])
BROWN_GEAR = (0.040, 0.026, 0.016)
OLIVE_GEAR = (0.075, 0.052, 0.024)
NAVY_GEAR = (0.010, 0.014, 0.026)
SLATE_GEAR = (0.030, 0.042, 0.066)

# Sleeve: where the shirt stops, in metres past the wrist along the forearm (negative is toward the elbow).
FULL_SLEEVE, ROLLED_SLEEVE = -0.05, -0.17

CHARACTERS = [
    # Attackers ----------------------------------------------------------------------------------------------
    {"id": "rook", "team": 0, "skin": "young_caucasian_male", "eyes": "grey", "brows": "",
     "phenotype": {"muscle": 0.82, "weight": 0.66, "age": 0.5, "race": {"african": 0.0, "asian": 0.0, "caucasian": 1.0}},
     "targets": both("cheek-bones-incr", 0.2),
     "cloth": UMBER_CLOTH, "camo": RUST_CAMO, "vest": BROWN_GEAR, "gloves": (0.012, 0.011, 0.010), "sleeve": FULL_SLEEVE,
     "head": "balaclava", "head_colour": (0.012, 0.010, 0.009), "gear": "breacher"},
    {"id": "sable", "team": 0, "skin": "young_african_female", "eyes": "brown", "brows": "eyebrow006", "hair": "afro01", "hair_colour": (0.55, 0.42, 0.34),
     "phenotype": {"gender": 0.0, "height": 0.6, "muscle": 0.52, "weight": 0.42, "age": 0.46, "cupsize": 0.4, "race": {"african": 1.0, "asian": 0.0, "caucasian": 0.0}},
     "targets": [t("nose-point-width-decr", 0.25), t("chin-width-decr", 0.3)],
     "cloth": RUST_CLOTH, "camo": EMBER_CAMO, "vest": OLIVE_GEAR, "gloves": None, "sleeve": ROLLED_SLEEVE,
     "head": "none", "gear": "scout"},
    {"id": "kade", "team": 0, "skin": "middleage_asian_male", "eyes": "brown", "brows": "eyebrow010",
     "phenotype": {"height": 0.6, "muscle": 0.42, "weight": 0.64, "age": 0.62, "race": {"african": 0.0, "asian": 1.0, "caucasian": 0.0}},
     "targets": [t("chin-width-incr", 0.45), t("head-square", 0.4)] + both("cheek-volume-decr", 0.1),
     "cloth": SAND_CLOTH, "camo": TAN_CAMO, "vest": BROWN_GEAR, "gloves": (0.10, 0.065, 0.035), "sleeve": ROLLED_SLEEVE,
     "head": "beanie", "head_colour": (0.13, 0.035, 0.016), "gear": "demolitions"},
    # Defenders ----------------------------------------------------------------------------------------------
    {"id": "hale", "team": 1, "skin": "middleage_caucasian_male", "eyes": "lightblue", "brows": "eyebrow010",
     "phenotype": {"muscle": 0.72, "weight": 0.56, "age": 0.66, "race": {"african": 0.0, "asian": 0.0, "caucasian": 1.0}},
     "targets": [t("chin-prominent-incr", 0.5), t("nose-hump-incr", 0.45), t("head-rectangular", 0.35)] + both("cheek-bones-incr", 0.35),
     "cloth": NAVY_CLOTH, "camo": NAVY_CAMO, "vest": NAVY_GEAR, "gloves": (0.012, 0.012, 0.014), "sleeve": FULL_SLEEVE,
     "head": "helmet", "head_colour": (0.012, 0.018, 0.032), "gear": "anchor"},
    {"id": "mina", "team": 1, "skin": "young_asian_female", "eyes": "brown", "brows": "eyebrow006", "hair": "ponytail01", "hair_colour": (0.34, 0.30, 0.28),
     "phenotype": {"gender": 0.0, "height": 0.7, "muscle": 0.48, "weight": 0.44, "age": 0.48, "cupsize": 0.42, "race": {"african": 0.0, "asian": 1.0, "caucasian": 0.0}},
     "targets": [t("chin-width-decr", 0.2), t("nose-scale-horiz-decr", 0.2)],
     "cloth": STEEL_CLOTH, "camo": STEEL_CAMO, "vest": SLATE_GEAR, "gloves": (0.10, 0.135, 0.20), "sleeve": FULL_SLEEVE,
     "head": "cap", "head_colour": (0.022, 0.036, 0.075), "gear": "medic"},
    {"id": "osei", "team": 1, "skin": "old_african_male", "eyes": "brown", "brows": "eyebrow010",
     "phenotype": {"height": 0.5, "muscle": 0.56, "weight": 0.36, "age": 0.72, "race": {"african": 1.0, "asian": 0.0, "caucasian": 0.0}},
     "targets": [t("head-oval", 0.45), t("chin-height-incr", 0.3)] + both("cheek-volume-decr", 0.4),
     "cloth": INK_CLOTH, "camo": INK_CAMO, "vest": SLATE_GEAR, "gloves": None, "sleeve": ROLLED_SLEEVE,
     "head": "boonie", "head_colour": (0.035, 0.05, 0.085), "gear": "marksman"},
    # Reyes is built by Tools/blender/build_operator.py, at many times the detail of the others ("hd"): this script
    # leaves him out and keeps what that one wrote. His first-person arms are built with everyone's, from this entry.
    {"id": "reyes", "team": 1, "hd": True, "skin": "young_caucasian_male2", "eyes": "brown", "brows": "eyebrow010",
     "phenotype": {"muscle": 0.74, "weight": 0.5, "age": 0.5, "race": {"african": 0.2, "asian": 0.2, "caucasian": 0.6}},
     "targets": [t("chin-width-incr", 0.3), t("head-square", 0.25), t("nose-hump-incr", 0.2)] + both("cheek-bones-incr", 0.3),
     "cloth": NAVY_CLOTH, "camo": DUSK_CAMO, "vest": NAVY_GEAR, "gloves": (0.014, 0.015, 0.018), "sleeve": FULL_SLEEVE,
     "head": "helmet", "head_colour": (0.012, 0.016, 0.026), "gear": "anchor"},
    # Varga, the attackers' own: the same kit in umber and coyote, a full beard, no headset.
    {"id": "varga", "team": 0, "hd": True, "skin": "middleage_caucasian_male", "eyes": "brown", "brows": "eyebrow010",
     "phenotype": {"muscle": 0.7, "weight": 0.62, "age": 0.62, "race": {"african": 0.1, "asian": 0.3, "caucasian": 0.6}},
     "targets": [t("head-rectangular", 0.3), t("nose-hump-incr", 0.35), t("chin-width-incr", 0.2)] + both("cheek-bones-incr", 0.2),
     "cloth": RUST_CLOTH, "camo": UMBER_CAMO, "vest": OLIVE_GEAR, "gloves": (0.085, 0.06, 0.036), "sleeve": FULL_SLEEVE,
     "head": "helmet", "head_colour": (0.075, 0.066, 0.040), "gear": "anchor"},
]


# MARK: building a soldier

def build(v):
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for block in (bpy.data.meshes, bpy.data.armatures, bpy.data.materials, bpy.data.images):
        for item in list(block):
            if item.users == 0:
                block.remove(item)
    phenotype = dict(PHENOTYPE)
    phenotype.update(v.get("phenotype", {}))
    eye_colour = v.get("eyes", "brown")
    human = {
        "name": "Soldier", "phenotype": phenotype, "targets": list(v["targets"]), "rig": "mixamo",
        "eyes": "high-poly/high-poly.mhclo", "eyebrows": f"{v['brows']}/{v['brows']}.mhclo" if v.get("brows") else "",
        "eyelashes": "eyelashes01/eyelashes01.mhclo", "hair": f"{v['hair']}/{v['hair']}.mhclo" if v.get("hair") else "",
        "teeth": "", "tongue": "",
        "skin_mhmat": f"{v['skin']}/{v['skin']}.mhmat", "skin_material_type": "MAKESKIN", "eyes_material_type": "MAKESKIN",
        "clothes": ["male_worksuit01/male_worksuit01.mhclo", "shoes02/shoes02.mhclo"],
        "proxy": "", "makeup": [], "expressions": [],
        "skin_material_settings": {}, "eyes_material_settings": {}, "color_adjustments": {},
        "alternative_materials": {"2c12f43b-1303-432c-b7ce-d78346baf2e6": f"materials/{eye_colour}.mhmat"},
    }
    settings = HumanService.get_default_deserialization_settings()
    settings["subdiv_levels"] = 0
    settings["material_instances"] = "NEVER"
    return HumanService.deserialize_from_dict(human, settings)


def flat_material(name, colour, roughness=0.8, metallic=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*colour, 1)
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = metallic
    m["strike_kind"] = name
    return m


def weigh(ob, rig, group_weights):
    """Rigidly binds a whole object: group_weights is {bone: weight}."""
    n = len(ob.data.vertices)
    for bone, w in group_weights.items():
        ob.vertex_groups.new(name=PREFIX + bone).add(list(range(n)), w, "REPLACE")
    ob.modifiers.new("Armature", "ARMATURE").object = rig
    ob.parent = rig


def shaped_coords(ob):
    shown = [(m, m.show_viewport) for m in ob.modifiers]
    for m, _ in shown:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = ob.evaluated_get(dg).to_mesh()
    coords = [ob.matrix_world @ v.co for v in me.vertices]
    ob.evaluated_get(dg).to_mesh_clear()
    for m, was in shown:
        m.show_viewport = was
    return coords


BODY_VERTS = 13380   # the first vertices are the body proper; the rest are hidden fitting helpers


def extract(basemesh, group, name, keep):
    """The base mesh's `group` helper (None for the body's own skin) with the body's shape fixed in, still
    weighted to the rig."""
    ob = basemesh.copy()
    ob.data = basemesh.data.copy()
    ob.name = ob.data.name = name
    bpy.context.collection.objects.link(ob)
    for m in list(ob.modifiers):
        if m.type != "ARMATURE":
            ob.modifiers.remove(m)
    if ob.data.shape_keys:
        ob.shape_key_add(name="as_is", from_mix=True)
        keys = ob.data.shape_keys.key_blocks
        shaped = [keys["as_is"].data[i].co.copy() for i in range(len(ob.data.vertices))]
        ob.shape_key_clear()
        for vert, co in zip(ob.data.vertices, shaped):
            vert.co = co
    gi = ob.vertex_groups[group].index if group else None
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    deform = bm.verts.layers.deform.active
    def inside(w):
        if gi is None:
            return w.index < BODY_VERTS
        return deform is not None and w[deform].get(gi, 0) >= 0.5
    bmesh.ops.delete(bm, geom=[w for w in bm.verts if not inside(w) or not keep(w.co)], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    for g in list(ob.vertex_groups):
        if not g.name.startswith("mixamorig"):
            ob.vertex_groups.remove(g)
    ob.data.materials.clear()
    for p in ob.data.polygons:
        p.material_index = 0
    return ob


def bevel_box(bm, cx, cy, cz, hx, hy, hz):
    verts = [bm.verts.new((cx + sx * hx, cy + sy * hy, cz + sz * hz)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    for a, b, c, d in [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]:
        bm.faces.new((verts[a], verts[b], verts[c], verts[d]))
    return verts


def snap_edges(ob, snap):
    """Straightens a cut garment's stair-stepped edges: `snap(co)` returns the corrected boundary position."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for w in bm.verts:
        if w.is_boundary:
            w.co = snap(w.co.copy())
    bm.to_mesh(ob.data)
    bm.free()


def keep_largest_island(ob):
    """Cutting a garment can strand tiny fragments; they would float off the body."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    seen, islands = set(), []
    for start in bm.verts:
        if start.index in seen:
            continue
        stack, island = [start], []
        seen.add(start.index)
        while stack:
            w = stack.pop()
            island.append(w)
            for e in w.link_edges:
                o = e.other_vert(w)
                if o.index not in seen:
                    seen.add(o.index)
                    stack.append(o)
        islands.append(island)
    biggest = max(islands, key=len)
    bmesh.ops.delete(bm, geom=[w for i in islands if i is not biggest for w in i], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


def bake_subdivision(ob, levels=1):
    """Catmull-Clark smoothing applied into the mesh itself, the vertex weights carried along."""
    m = ob.modifiers.new("Subdivision", "SUBSURF")
    m.levels = m.render_levels = levels
    armature = [x for x in ob.modifiers if x.type == "ARMATURE"]
    for x in armature:
        x.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    ob.modifiers.remove(m)
    old = ob.data
    ob.data = me
    if old.users == 0:
        bpy.data.meshes.remove(old)
    for x in armature:
        x.show_viewport = True
    me.shade_smooth()


def displace_along_normals(ob, height):
    """Moves each vertex out along its normal by `height(points, normals)` metres (numpy arrays in Blender space)."""
    me = ob.data
    n = len(me.vertices)
    co = np.zeros(n * 3, np.float32)
    me.vertices.foreach_get("co", co)
    nor = np.zeros(n * 3, np.float32)
    me.vertices.foreach_get("normal", nor)
    co, nor = co.reshape(n, 3), nor.reshape(n, 3)
    h = height(co.astype(np.float64), nor.astype(np.float64))
    me.vertices.foreach_set("co", (co + nor * h[:, None].astype(np.float32)).ravel())
    me.update()


def limb_folds(p, top, mid, end, wavelength, rng_phase=0.0):
    """For points around a limb of two bones (top-mid, mid-end): how far along it each lies from `top`, in metres,
    and a pattern of zig-zag fold ridges round it, 0 between folds and 1 on a crest."""
    top, mid, end = (np.array(x, dtype=np.float64) for x in (top, mid, end))
    a_len, b_len = np.linalg.norm(mid - top), np.linalg.norm(end - mid)
    best_d = np.full(len(p), np.inf)
    s = np.zeros(len(p))
    theta = np.zeros(len(p))
    for a, b, base in ((top, mid, 0.0), (mid, end, a_len)):
        axis = (b - a) / np.linalg.norm(b - a)
        t = np.clip((p - a) @ axis, 0, np.linalg.norm(b - a))
        centre = a + np.outer(t, axis)
        radial = p - centre
        d = np.linalg.norm(radial, axis=1)
        ref = np.cross(axis, [0.0, 0.0, 1.0])
        if np.linalg.norm(ref) < 1e-3:
            ref = np.cross(axis, [0.0, 1.0, 0.0])
        ref /= np.linalg.norm(ref)
        ref2 = np.cross(axis, ref)
        ang = np.arctan2(radial @ ref2, radial @ ref)
        nearer = d < best_d
        best_d = np.where(nearer, d, best_d)
        s = np.where(nearer, base + t, s)
        theta = np.where(nearer, ang, theta)
    phase = 1.7 * np.sin(theta + 0.6 + rng_phase) + 0.8 * np.sin(2 * theta + 2.1 + rng_phase)
    ridge = np.maximum(0, np.sin(2 * np.pi * s / wavelength + phase)) ** 1.6
    return s, ridge, a_len, a_len + b_len


def smooth01(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mesh_islands(bm):
    """A bmesh's vertex indices, grouped into the pieces they are joined in."""
    parent = list(range(len(bm.verts)))
    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for e in bm.edges:
        a, b = root(e.verts[0].index), root(e.verts[1].index)
        if a != b:
            parent[a] = b
    pieces = {}
    for i in range(len(bm.verts)):
        pieces.setdefault(root(i), []).append(i)
    return list(pieces.values())


def push_out(ob, amount):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    for w in bm.verts:
        w.co += w.normal * amount
    bm.to_mesh(ob.data)
    bm.free()


def add_mesh(name, bm, rig, weights, material, smooth=True):
    """Turns a bmesh into a part rigidly bound to the given bones."""
    me = bpy.data.meshes.new(f"Soldier.{name}")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(me.name, me)
    bpy.context.collection.objects.link(ob)
    weigh(ob, rig, weights)
    ob.data.materials.append(material)
    ob["strike_smooth"] = smooth
    for p in ob.data.polygons:
        p.use_smooth = smooth
    return ob


def add_boxes(name, boxes, rig, weights, material, bevel=0.006):
    """Hard-edged pouches and plates, with a small bevel to catch the light."""
    bm = bmesh.new()
    for b in boxes:
        bevel_box(bm, *b)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = add_mesh(name, bm, rig, weights, material, smooth=False)
    m = ob.modifiers.new("Bevel", "BEVEL")
    m.width = bevel
    m.segments = 1
    m.limit_method = "NONE"
    return ob


def add_tube(name, loops, rig, weights, material, segs=16):
    """A smooth tube through `loops`, each (centre, across, up, radius across, radius up). Open at both ends."""
    bm = bmesh.new()
    rings = []
    for centre, across, up, ra, ru in loops:
        rings.append([bm.verts.new(centre + across * (math.cos(2 * math.pi * k / segs) * ra) + up * (math.sin(2 * math.pi * k / segs) * ru)) for k in range(segs)])
    for a, b in zip(rings, rings[1:]):
        for k in range(segs):
            bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return add_mesh(name, bm, rig, weights, material)


def wearable(basemesh, name, keep, push, thickness, material, snap=None, largest=False):
    """A garment cut from the body's own fitted, weighted surface: pushed out, optionally trued up, with thickness."""
    ob = extract(basemesh, "helper-tights", f"Soldier.{name}", keep)
    if largest:
        keep_largest_island(ob)
    push_out(ob, push)
    if snap:
        snap_edges(ob, snap)
    ob.parent = basemesh.parent
    ob.data.materials.append(material)
    if thickness:
        ob.modifiers.new("Solidify", "SOLIDIFY").thickness = thickness
    return ob


def gear(v, basemesh):
    rig = basemesh.parent
    bone = lambda n: rig.matrix_world @ rig.data.bones[PREFIX + n].head_local
    spine = bone("Spine")
    chest = bone("Spine2")
    neck = bone("Neck")
    waist = spine.z - 0.04
    lhand, rhand = bone("LeftHand"), bone("RightHand")
    vest_mat = flat_material("vest", v["vest"], 0.85)
    body_coords = shaped_coords(basemesh)
    body = body_coords[:BODY_VERTS]
    sleeve = v["sleeve"]
    layout = v["gear"]
    head_kind = v["head"]

    def surface_y(x, z, front=True, reach=0.035):
        """How far the body's surface comes out at (x, z): chests and stomachs differ between characters."""
        near = [c.y for c in body if abs(c.x - x) < reach and abs(c.z - z) < reach and (c.y < chest.y + 0.02 if front else c.y > chest.y - 0.02)]
        if not near:
            return chest.y + (-0.12 if front else 0.12)
        return min(near) if front else max(near)

    # The eye proxy has an outer cornea shell that needs real transparency to look right; drawn opaque it hides
    # the iris behind a blank white ball. Its UVs are all in the texture's corner disc, so it goes.
    eyes = next(o for o in rig.children if "high-poly" in o.name.lower())
    bm = bmesh.new()
    bm.from_mesh(eyes.data)
    uvs = bm.loops.layers.uv.active
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if all(l[uvs].uv.x > 0.85 and l[uvs].uv.y < 0.15 for l in f.loops)], context="FACES")
    bm.to_mesh(eyes.data)
    bm.free()

    # Trousers: only the lower half of MakeHuman's work suit (it is a bib-and-tee above the waist).
    suit = next(o for o in rig.children if "worksuit" in o.name)
    bm = bmesh.new()
    bm.from_mesh(suit.data)
    bmesh.ops.delete(bm, geom=[w for w in bm.verts if w.co.z > spine.z - 0.005], context="VERTS")
    bm.to_mesh(suit.data)
    bm.free()

    # Distance past the wrist, measured along the forearm: the bind-pose forearm slopes, so a cut at a fixed
    # x would slice diagonally through the heel of the hand. Negative is toward the elbow.
    larm_axis = (lhand - bone("LeftForeArm")).normalized()
    rarm_axis = (rhand - bone("RightForeArm")).normalized()

    def past_wrist(co):
        if abs(co.x) < 0.2:
            return -1.0
        return (co - lhand).dot(larm_axis) if co.x > 0 else (co - rhand).dot(rarm_axis)

    # Long-sleeved combat shirt from the body's own surface, ending short of the wrists (bands cover the join)
    # or rolled up the forearm, and tucked in at the waist.
    def shirt_keeps(co):
        return co.z > waist - 0.03 and co.z < neck.z + 0.025 and past_wrist(co) < sleeve

    shirt = extract(basemesh, "helper-tights", "Soldier.shirt", shirt_keeps)
    keep_largest_island(shirt)

    def shirt_snap(co):
        if abs(co.x) < 0.12 and co.z > neck.z - 0.03:
            co.z = neck.z + 0.025                             # a straight collar
        past = past_wrist(co)
        if abs(past - sleeve) < 0.05:                         # a straight cuff
            co += (larm_axis if co.x > 0 else rarm_axis) * (sleeve - past)
        return co

    snap_edges(shirt, shirt_snap)
    push_out(shirt, 0.007)
    shirt.parent = rig

    # The shirt hangs like cloth rather than paint: the sleeves loose, with folds at the elbow and gathered toward
    # the cuff, which closes snug; above the belt it bunches where it tucks in. The chest stays close, under the vest
    # and straps.
    bake_subdivision(shirt, 1)
    rolled_sleeve = sleeve < FULL_SLEEVE

    def shirt_cloth(p, n):
        out = np.zeros(len(p))
        for side, sx in (("Left", 1.0), ("Right", -1.0)):
            mine = p[:, 0] * sx > 0.165
            if not mine.any():
                continue
            s, ridge, upper_len, arm_len = limb_folds(p[mine], bone(f"{side}Arm"), bone(f"{side}ForeArm"), bone(f"{side}Hand"),
                                                      0.045, 0.0 if side == "Left" else 1.3)
            cuff_at = arm_len + sleeve
            loose = 0.0095 * smooth01(0.02, 0.12, s)
            if not rolled_sleeve:
                loose *= 1 - 0.65 * smooth01(cuff_at - 0.09, cuff_at - 0.01, s)
            crook = np.exp(-((s - upper_len) / 0.05) ** 2)
            gather = np.exp(-((s - (cuff_at - 0.05)) / 0.06) ** 2)
            out[mine] = loose + (0.0015 + 0.0045 * crook + 0.003 * gather) * ridge
        band = (p[:, 2] < waist + 0.02) & (np.abs(p[:, 0]) < 0.19)
        if band.any():
            ang = np.arctan2(p[band, 1], p[band, 0])
            bunch = np.maximum(0, np.sin(2 * np.pi * p[band, 2] / 0.022 + 2.2 * np.sin(3 * ang))) ** 1.5
            out[band] += 0.0028 * bunch * smooth01(waist - 0.035, waist - 0.01, p[band, 2])
        return out
    displace_along_normals(shirt, shirt_cloth)
    camo = bpy.data.materials.new("shirt")
    shirt.data.materials.append(camo)

    # Looser trousers: folds where the knees bend and the cloth bunching where it tucks into the boots.
    def trouser_cloth(p, n):
        out = np.zeros(len(p))
        for side, sx in (("Left", 1.0), ("Right", -1.0)):
            mine = p[:, 0] * sx > 0.0
            s, ridge, thigh_len, leg_len = limb_folds(p[mine], bone(f"{side}UpLeg"), bone(f"{side}Leg"), bone(f"{side}Foot"),
                                                      0.055, 0.4 if side == "Left" else 2.0)
            knee = np.exp(-((s - thigh_len) / 0.07) ** 2)
            boot = smooth01(leg_len - 0.26, leg_len - 0.19, s)
            # Nothing at the waistband, where the shirt tucks in and the belts sit.
            hang = smooth01(0.04, 0.15, s)
            out[mine] = (0.0045 + (0.0012 + 0.004 * knee + 0.0045 * boot) * ridge) * hang
        return out
    displace_along_normals(suit, trouser_cloth)

    # Boots: a laced shaft from the shoe up the shin, over the bottom of the trousers.
    boot_mat = flat_material("boot", tuple(c * 0.7 for c in BROWN_GEAR) if v["team"] == 0 else (0.022, 0.022, 0.024), 0.62)
    shoes_ob = next(o for o in rig.children if "shoes" in o.name)
    legwear = [suit.matrix_world @ w.co for w in suit.data.vertices] + [shoes_ob.matrix_world @ w.co for w in shoes_ob.data.vertices]
    legwear = np.array([c[:] for c in legwear])
    for side, sx in (("Left", 1.0), ("Right", -1.0)):
        knee, ankle = bone(f"{side}Leg"), bone(f"{side}Foot")
        axis = (knee - ankle).normalized()
        across = axis.cross(Vector((0, 1, 0))).normalized()
        up = axis.cross(across).normalized()
        pts = legwear[legwear[:, 0] * sx > 0]
        rel = pts - np.array(ankle[:])
        along = rel @ np.array(axis[:])
        loops = []
        for d, extra in ((0.035, 0.0035), (0.05, 0.005), (0.15, 0.0045), (0.165, 0.007), (0.175, 0.002)):
            near = rel[np.abs(along - d) < 0.012]
            radial = near - np.outer(near @ np.array(axis[:]), np.array(axis[:]))
            ra = np.abs(radial @ np.array(across[:])).max() + extra if len(near) else 0.06
            ru = np.abs(radial @ np.array(up[:])).max() + extra if len(near) else 0.06
            loops.append((ankle + axis * d, across, up, ra, ru))
        add_tube(f"boot_{side}", loops, rig, {f"{side}Leg": 1.0}, boot_mat, segs=20)

    # A balaclava is the head's own skin, pushed out a little, with a slit for the eyes.
    slit = None
    if head_kind == "balaclava":
        eye_points = [eyes.matrix_world @ w.co for w in eyes.data.vertices]
        ex = max(abs(p.x) for p in eye_points) + 0.006
        ez = sum(p.z for p in eye_points) / len(eye_points)
        ey = sum(p.y for p in eye_points) / len(eye_points)
        slit = (ex, ez - 0.017, ez + 0.019, ey + 0.03)
        def in_slit(co, margin=0.0):
            return abs(co.x) < slit[0] + margin and slit[1] - margin < co.z < slit[2] + margin and co.y < slit[3]
        head_cloth = flat_material("headgear", v["head_colour"], 0.95)
        mask_ob = extract(basemesh, None, "Soldier.balaclava", lambda co: co.z > neck.z - 0.005 and abs(co.x) < 0.14 and not in_slit(co))
        keep_largest_island(mask_ob)
        def slit_snap(co):
            if abs(co.x) < slit[0] + 0.012 and co.y < slit[3] and slit[1] - 0.012 < co.z < slit[2] + 0.012:
                if abs(co.x) > slit[0] - 0.004:
                    co.x = math.copysign(slit[0], co.x)
                else:
                    co.z = slit[1] if co.z < (slit[1] + slit[2]) * 0.5 else slit[2]
            return co
        snap_edges(mask_ob, slit_snap)
        push_out(mask_ob, 0.005)
        mask_ob.parent = rig
        mask_ob.data.materials.append(head_cloth)

    # With the shirt on, the skin under it can only ever poke through, so it is hidden: only the head, neck
    # and whatever the sleeves leave bare remain.
    # A full sleeve meets a wrist band, which covers the join; a rolled one has skin running up under it.
    skin_ends = sleeve + 0.02 if sleeve >= FULL_SLEEVE else sleeve - 0.015
    hide = basemesh.vertex_groups.new(name="under_shirt")
    for i, co in enumerate(body):
        under_shirt = co.z > waist and co.z < neck.z - 0.02 and past_wrist(co) < skin_ends and (abs(co.x) > 0.12 or co.z < neck.z - 0.045)
        under_mask = slit is not None and co.z > neck.z + 0.01 and abs(co.x) < 0.14 and not in_slit(co, 0.007)
        if under_shirt or under_mask:
            hide.add([i], 1.0, "REPLACE")
    mask = basemesh.modifiers.new("Under the shirt", "MASK")
    mask.vertex_group = "under_shirt"
    mask.invert_vertex_group = True

    # Rolled sleeves end in a cuff ring.
    def forearm_ring(side, hand, along, width, extra, material):
        axis = (hand - bone(f"{side}ForeArm")).normalized()
        across = axis.cross(Vector((0, 1, 0))).normalized()
        up = axis.cross(across).normalized()
        radial = sorted((c - hand - axis * (c - hand).dot(axis)).length for c in body
                        if along - 0.03 < (c - hand).dot(axis) < along + 0.03 and (c - hand).length < 0.3 and (c.x > 0) == (hand.x > 0))
        radius = (radial[int(len(radial) * 0.9)] if radial else 0.045) + extra
        centre = lambda d: hand + axis * d
        loops = [(centre(along - width), across, up, radius - 0.003, radius - 0.003), (centre(along - width * 0.8), across, up, radius, radius),
                 (centre(along + width * 0.8), across, up, radius, radius), (centre(along + width), across, up, radius - 0.003, radius - 0.003)]
        add_tube(f"cuff_{side}", loops, rig, {f"{side}ForeArm": 1.0}, material)

    if sleeve < FULL_SLEEVE:
        cuff = flat_material("cuff", tuple(c * 0.45 for c in v["cloth"]), 0.9)
        for side, hand in (("Left", lhand), ("Right", rhand)):
            forearm_ring(side, hand, sleeve, 0.018, 0.019, cuff)

    # Tactical gloves: everything past the cuff line, chosen by position because palm weights are shared
    # with the forearm. Wrist bands, weighted to the forearm, cover the join with the sleeve.
    if v.get("gloves"):
        gloves = flat_material("gloves", v["gloves"], 0.7)
        basemesh.data.materials.append(gloves)
        glove_slot = len(basemesh.data.materials) - 1

        for poly in basemesh.data.polygons:
            if all(i < BODY_VERTS and past_wrist(body_coords[i]) > -0.05 for i in poly.vertices):
                poly.material_index = glove_slot

        for side, hand in (("Left", lhand), ("Right", rhand)):
            elbow = bone(f"{side}ForeArm")
            axis = (hand - elbow).normalized()
            across = axis.cross(Vector((0, 1, 0))).normalized()
            up = axis.cross(across).normalized()
            # A real wrist's radius, measured from the skin nearest the wrist along the forearm itself.
            radial = sorted((c - hand - axis * (c - hand).dot(axis)).length for c in body
                            if -0.07 < (c - hand).dot(axis) < -0.02 and (c - hand).length < 0.11)
            radius = min(radial[int(len(radial) * 0.9)] if radial else 0.04, 0.05) + 0.006
            print(f"[wrist] {side} radius {radius:.3f} from {len(radial)} points")
            loops = [(hand + axis * along, across, up, r, r) for along, r in ((-0.075, radius), (-0.07, radius + 0.005), (-0.012, radius + 0.003), (-0.004, radius - 0.004))]
            add_tube(f"band_{side}", loops, rig, {f"{side}ForeArm": 1.0}, gloves)

    # Torso gear ------------------------------------------------------------------------------------------
    plate_half = 0.155
    plate_top = neck.z - 0.06
    plate_bottom = spine.z - 0.015

    def plate_carrier(half=plate_half, top=plate_top, bottom=plate_bottom, front_only=False):
        """The torso surface pushed out, with straight-cut edges and real thickness."""
        def keeps(co):
            return bottom < co.z < top and abs(co.x) < half and (not front_only or co.y < chest.y + 0.02)
        def snap(co):
            if co.z < bottom + 0.05:
                co.z = bottom
            elif co.z > top - 0.05:
                co.z = top
            if abs(co.x) > half - 0.045:
                co.x = math.copysign(half, co.x)
            return co
        return wearable(basemesh, "vest", keeps, 0.026, 0.014, vest_mat, snap)

    def mag_pouches(xs, z, weight="Spine1", size=(0.032, 0.022, 0.07), stand=0.044):
        boxes = [(x, surface_y(x, z) - stand, z, *size) for x in xs]
        add_boxes(f"pouches_{weight}", boxes, rig, {weight: 1.0}, vest_mat)

    def shoulder_pads():
        """Armour capping each upper arm, measured from the arm itself."""
        for side in ("Left", "Right"):
            arm, fore = bone(f"{side}Arm"), bone(f"{side}ForeArm")
            axis = (fore - arm).normalized()
            across = axis.cross(Vector((0, 1, 0))).normalized()
            up = axis.cross(across).normalized()
            radial = sorted((c - arm - axis * (c - arm).dot(axis)).length for c in body
                            if 0.05 < (c - arm).dot(axis) < 0.12 and (c - arm - axis * (c - arm).dot(axis)).length < 0.075 and (c.x > 0) == (arm.x > 0))
            r = radial[int(len(radial) * 0.9)] + 0.012
            loops = [(arm + axis * d, across, up, r * k, r * k) for d, k in ((-0.07, 0.15), (-0.06, 0.6), (-0.035, 0.92), (0.0, 1.08), (0.05, 1.14), (0.1, 1.14), (0.108, 1.04))]
            add_tube(f"pad_{side}", loops, rig, {f"{side}Arm": 1.0}, vest_mat, segs=20)

    def surface_strip(name, points, width, weights, material, stand=0.013, thickness=0.006):
        """A flat band lying on the body along `points`: (x, z, 'f' front, 'b' back or 't' over the top)."""
        centres = []
        for x, z, where in points:
            if where == "t":
                top = max(c.z for c in body if abs(c.x - x) < 0.025 and abs(c.y - chest.y) < 0.07 and c.z < neck.z + 0.03)
                centres.append(Vector((x, chest.y + z, top + stand)))
            elif where == "f":
                centres.append(Vector((x, surface_y(x, z) - stand, z)))
            else:
                centres.append(Vector((x, surface_y(x, z, front=False) + stand, z)))
        for _ in range(3):
            centres = [centres[0]] + [(a + b * 2 + c) / 4 for a, b, c in zip(centres, centres[1:], centres[2:])] + [centres[-1]]
        bm = bmesh.new()
        rows = []
        axis = Vector((0, chest.y, chest.z - 0.15))
        for i, c in enumerate(centres):
            tangent = (centres[min(i + 1, len(centres) - 1)] - centres[max(i - 1, 0)]).normalized()
            across = tangent.cross((c - axis).normalized()).normalized()
            rows.append((bm.verts.new(c - across * width * 0.5), bm.verts.new(c + across * width * 0.5)))
        for a, b in zip(rows, rows[1:]):
            bm.faces.new((a[0], a[1], b[1], b[0]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        ob = add_mesh(name, bm, rig, weights, material)
        ob.modifiers.new("Solidify", "SOLIDIFY").thickness = thickness
        return ob

    def over_shoulder(x, z_front, z_back):
        lift = max(c.z for c in body if abs(c.x - x) < 0.025 and abs(c.y - chest.y) < 0.07 and c.z < neck.z + 0.03)
        n = 7
        front = [(x, z_front + (lift - 0.02 - z_front) * i / n, "f") for i in range(n)]
        back = [(x, lift - 0.02 + (z_back - lift + 0.02) * i / n, "b") for i in range(1, n + 1)]
        return front + [(x, -0.05, "t"), (x, 0.0, "t"), (x, 0.05, "t")] + back

    def straps(xoff=0.092, width=0.042):
        """Shoulder straps running up over the shoulders from the chest panel and down the back."""
        for side in (-1, 1):
            surface_strip(f"strap_{'L' if side > 0 else 'R'}", over_shoulder(side * xoff, chest.z - 0.02, chest.z - 0.09), width, {"Spine2": 1.0}, vest_mat)

    def hip_near():
        near = [suit.matrix_world @ w.co for w in suit.data.vertices if abs(w.co.z - (spine.z - 0.08)) < 0.03]
        return max(abs(p.x) for p in near), sum(p.y for p in near) / len(near)

    def thigh_pouch(side):
        name = "LeftUpLeg" if side > 0 else "RightUpLeg"
        knee = bone("LeftLeg" if side > 0 else "RightLeg")
        hip = bone(name)
        mid = hip.lerp(knee, 0.42)
        ring = [suit.matrix_world @ w.co for w in suit.data.vertices if abs(w.co.z - mid.z) < 0.02 and (w.co.x > 0) == (side > 0)]
        outer = max(abs(p.x) for p in ring)
        add_boxes(f"thigh_{name}", [(side * (outer + 0.018), mid.y, mid.z, 0.024, 0.06, 0.085)], rig, {name: 1.0}, vest_mat)
        strap = flat_material("strap", tuple(c * 0.6 for c in v["vest"]), 0.9)
        cy = sum(p.y for p in ring) / len(ring)
        cx = (max(p.x for p in ring) + min(p.x for p in ring)) * 0.5
        rx = (max(p.x for p in ring) - min(p.x for p in ring)) * 0.5 + 0.008
        ry = (max(p.y for p in ring) - min(p.y for p in ring)) * 0.5 + 0.008
        X, Y = Vector((1, 0, 0)), Vector((0, 1, 0))
        add_tube(f"thigh_strap_{name}", [(Vector((cx, cy, mid.z + dz)), X, Y, rx, ry) for dz in (-0.018, 0.018)], rig, {name: 1.0}, strap, segs=20)

    if layout == "breacher":
        # Heavy plates, shoulder armour and a charge pack on the back: the widest silhouette on the team.
        plate_carrier(half=0.165)
        shoulder_pads()
        mag_pouches([-0.074, 0, 0.074], spine.z + 0.1)
        by = surface_y(0, chest.z - 0.04, front=False)
        add_boxes("pack", [(0, by + 0.095, chest.z - 0.05, 0.135, 0.06, 0.175), (0, by + 0.095, chest.z + 0.135, 0.09, 0.05, 0.02)], rig, {"Spine2": 1.0}, vest_mat, 0.012)
        hx, hy = hip_near()
        add_boxes("hip_pouches", [(s * (hx + 0.012), hy, spine.z - 0.09, 0.026, 0.055, 0.06) for s in (-1, 1)], rig, {"Hips": 1.0}, vest_mat)
    elif layout == "scout":
        # Light chest rig only: a front panel, straps and a pouch on one thigh.
        plate_carrier(half=0.125, top=chest.z + 0.02, bottom=spine.z + 0.07, front_only=True)
        straps()
        mag_pouches([-0.05, 0.05], spine.z + 0.135, weight="Spine2", size=(0.03, 0.02, 0.06))
        thigh_pouch(-1)
    elif layout == "demolitions":
        # A bandolier of charges across a bare shirt, and a satchel on the left hip.
        mid_z = chest.z - 0.02
        # Up the front from the right hip, over the left shoulder, and back down.
        run = [-0.17 + 0.3 * i / 12 for i in range(13)]
        points = [(x, mid_z + x * 0.92, "f") for x in run] + [(0.135, -0.05, "t"), (0.135, 0.0, "t"), (0.135, 0.05, "t")] + [(x, mid_z + x * 0.92, "b") for x in reversed(run)]
        surface_strip("bandolier", points, 0.058, {"Spine1": 0.3, "Spine2": 0.7}, vest_mat, 0.016, 0.008)
        charges = []
        for i in range(-2, 3):
            x = i * 0.058
            z = mid_z + x * 0.92
            charges.append((x, surface_y(x, z) - 0.04, z, 0.02, 0.016, 0.03))
        charge_mat = flat_material("charges", (0.22, 0.10, 0.04), 0.7)
        add_boxes("charges", charges, rig, {"Spine2": 1.0}, charge_mat, 0.004)
        hx, hy = hip_near()
        add_boxes("satchel", [(hx + 0.026, hy, spine.z - 0.115, 0.038, 0.095, 0.085)], rig, {"Hips": 1.0}, vest_mat, 0.01)
        belt_ring = [suit.matrix_world @ w.co for w in suit.data.vertices if abs(w.co.z - (spine.z - 0.03)) < 0.015]
        bx, by = max(abs(p.x) for p in belt_ring) + 0.006, sum(p.y for p in belt_ring) / len(belt_ring)
        byr = max(abs(p.y - by) for p in belt_ring) + 0.006
        X, Y = Vector((1, 0, 0)), Vector((0, 1, 0))
        add_tube("belt", [(Vector((0, by, spine.z - 0.03 + dz)), X, Y, bx, byr) for dz in (-0.02, 0.02)], rig, {"Hips": 1.0}, vest_mat, segs=32)
    elif layout == "anchor":
        # Full plates, shoulder armour and a radio with an antenna: heavy, and square at the top.
        plate_carrier(half=0.165)
        shoulder_pads()
        mag_pouches([-0.074, 0, 0.074], spine.z + 0.1)
        by = surface_y(0.08, chest.z, front=False)
        add_boxes("radio", [(0.085, by + 0.056, chest.z + 0.0, 0.04, 0.026, 0.075)], rig, {"Spine2": 1.0}, vest_mat)
        antenna = flat_material("antenna", (0.01, 0.01, 0.012), 0.5)
        add_boxes("antenna", [(0.105, by + 0.056, chest.z + 0.2, 0.0045, 0.0045, 0.13)], rig, {"Spine2": 1.0}, antenna, 0.001)
        hx, hy = hip_near()
        add_boxes("hip_pouches", [(s * (hx + 0.012), hy, spine.z - 0.09, 0.026, 0.055, 0.06) for s in (-1, 1)], rig, {"Hips": 1.0}, vest_mat)
    elif layout == "medic":
        # Plates cut short, a pale cross on the chest and a trauma kit on the back.
        plate_carrier(half=0.14, top=plate_top - 0.01)
        straps(0.085, 0.036)
        y = surface_y(0.0, chest.z - 0.02) - 0.044
        pale = flat_material("patch", (0.72, 0.78, 0.86), 0.8)
        add_boxes("patch", [(0, y, chest.z - 0.02, 0.012, 0.004, 0.036), (0, y, chest.z - 0.02, 0.036, 0.004, 0.012)], rig, {"Spine2": 1.0}, pale, 0.001)
        mag_pouches([-0.095, 0.095], spine.z + 0.105, size=(0.03, 0.022, 0.058))
        by = surface_y(0, spine.z + 0.08, front=False)
        add_boxes("kit", [(0, by + 0.066, spine.z + 0.08, 0.1, 0.034, 0.07)], rig, {"Spine1": 1.0}, vest_mat, 0.01)
    elif layout == "marksman":
        # A slim front panel and a thigh rig, with a scarf wrapped at the neck: narrow and quiet.
        plate_carrier(half=0.115, top=chest.z + 0.0, bottom=spine.z + 0.045, front_only=True)
        straps(0.1, 0.03)
        mag_pouches([-0.042, 0.042], spine.z + 0.115, weight="Spine2", size=(0.03, 0.018, 0.075))
        thigh_pouch(1)
        ring = [c for c in body if abs(c.z - (neck.z + 0.01)) < 0.02 and abs(c.x) < 0.1]
        cx = sum(c.x for c in ring) / len(ring)
        cy = sum(c.y for c in ring) / len(ring)
        rx = max(abs(c.x - cx) for c in ring)
        ry = max(abs(c.y - cy) for c in ring)
        X, Y = Vector((1, 0, 0)), Vector((0, 1, 0))
        scarf = flat_material("scarf", (0.10, 0.14, 0.22), 0.95)
        add_tube("scarf", [(Vector((cx, cy - dy, neck.z + dz)), X, Y, rx + r, ry + r) for dz, dy, r in
                           ((-0.05, 0.006, 0.016), (-0.03, 0.008, 0.026), (0.0, 0.004, 0.024), (0.024, 0.0, 0.016), (0.038, 0.0, 0.006))],
                 rig, {"Neck": 0.7, "Spine2": 0.3}, scarf, segs=24)

    # Headgear ------------------------------------------------------------------------------------------
    # A shell fitted to this character's own scalp, not an ellipse: an ellipse narrows faster than a skull does,
    # so the crown came through it. Hair under it is pressed flat and the skin well up inside it is hidden (below).
    head = basemesh.vertex_groups.get(PREFIX + "Head")
    verts = basemesh.data.vertices
    skull = [body_coords[i] for i in range(BODY_VERTS)
             if any(g.group == head.index and g.weight > 0.6 for g in verts[i].groups)]
    z_hi = max(p.z for p in skull)
    eye_z = sum((eyes.matrix_world @ w.co).z for w in eyes.data.vertices) / len(eyes.data.vertices)

    style = {  # off the scalp, extra over the crown, rim over the eyes at the front, drop at the back, covers ear tops
        "helmet": (0.030, 0.014, 0.044, 0.075, True),
        "beanie": (0.015, 0.024, 0.030, 0.060, True),
        "cap": (0.013, 0.012, 0.036, 0.035, False),
        "boonie": (0.016, 0.028, 0.044, 0.030, False),
    }.get(head_kind)
    if style is None:
        return

    margin, crown_extra, front_up, back_drop, covers_ears = style
    upper = [p for p in skull if p.z > eye_z + 0.05]
    cx = (min(p.x for p in upper) + max(p.x for p in upper)) * 0.5
    cy = (min(p.y for p in upper) + max(p.y for p in upper)) * 0.5
    half_x = max(abs(p.x - cx) for p in upper)
    # Ears stick out past the skull; they are not part of the shape to fit.
    scalp = np.array([tuple(p) for p in skull if abs(p.x - cx) < half_x + 0.006], dtype=np.float64)
    ear_top = max((p.z for p in skull if abs(p.x - cx) > half_x + 0.012), default=eye_z)
    rim_front = eye_z + front_up
    rim_side = ear_top - 0.008 if covers_ears else max(ear_top + 0.004, rim_front - 0.012)
    z_top = z_hi + margin + crown_extra

    def rim_z(a):
        # The body faces -Y, so sin(a) > 0 is the back of the head.
        return rim_front + (rim_side - rim_front) * math.cos(a) ** 2 - back_drop * max(0.0, math.sin(a)) ** 1.5

    rel = scalp[:, :2] - (cx, cy)

    def needed(a, z):
        """How far out the scalp reaches in this direction, at or above this height."""
        dx, dy = math.cos(a), math.sin(a)
        along = rel @ (dx, dy)
        across = np.abs(rel[:, 0] * dy - rel[:, 1] * dx)
        hit = (scalp[:, 2] >= z - 0.008) & (along > 0) & (across < along * 0.35 + 0.01)
        return float(along[hit].max()) if hit.any() else 0.0

    rings, segs = 16, 48
    angle = [2 * math.pi * s / segs for s in range(segs)]
    level = lambda s, i: rim_z(angle[s]) + (z_top - rim_z(angle[s])) * math.sin(i / rings * math.pi * 0.5)
    base = [needed(a, rim_z(a)) + margin for a in angle]
    for _ in range(3):
        base = [(base[s - 1] + base[s] * 2 + base[(s + 1) % segs]) / 4 for s in range(segs)]
    floor_r = [[0.0 if i == rings else (needed(angle[s], level(s, i)) + margin if needed(angle[s], level(s, i)) > 0 else 0.0)
                for s in range(segs)] for i in range(rings + 1)]
    shell = [[max(floor_r[i][s], base[s] * math.cos(i / rings * math.pi * 0.5) ** 0.85) for s in range(segs)] for i in range(rings + 1)]
    for _ in range(4):
        smooth = [row[:] for row in shell]
        for i in range(1, rings):
            for s in range(segs):
                smooth[i][s] = (shell[i][s] * 4 + shell[i][s - 1] + shell[i][(s + 1) % segs] + shell[i - 1][s] + shell[i + 1][s]) / 8
                smooth[i][s] = max(smooth[i][s], floor_r[i][s])
        shell = smooth

    def shell_r(a, z):
        """The shell's horizontal radius in direction `a` at height `z`."""
        f = (a % (2 * math.pi)) / (2 * math.pi) * segs
        s0 = int(f) % segs
        s1 = (s0 + 1) % segs
        w = f - int(f)
        def at(s):
            rim = rim_z(angle[s])
            t = math.asin(max(0.0, min(1.0, (z - rim) / (z_top - rim)))) * 2 / math.pi * rings
            i = min(int(t), rings - 1)
            return shell[i][s] + (shell[i + 1][s] - shell[i][s]) * (t - i)
        return at(s0) * (1 - w) + at(s1) * w

    azimuth = lambda p: math.atan2(p[1] - cy, p[0] - cx)
    around = lambda p: math.hypot(p[0] - cx, p[1] - cy)

    # The check: every scalp vertex above the rim must be inside the shell, and every other one is masked anyway.
    covered = [p for p in scalp if p[2] > rim_z(azimuth(p))]
    outside = [p for p in covered if around(p) >= shell_r(azimuth(p), p[2]) or p[2] >= z_top]
    clearance = min(shell_r(azimuth(p), p[2]) - around(p) for p in covered)
    print(f"[headgear] {v['id']} {head_kind}: {len(outside)} of {len(covered)} scalp vertices outside, closest {clearance * 1000:.1f} mm inside, "
          f"{max(shell[0]) * 2:.3f} m wide, crown {z_top - z_hi:.3f} m over the scalp")
    assert not outside, f"{v['id']}: scalp pokes through the {head_kind}"

    from mathutils.bvhtree import BVHTree
    def under_hat(c, clear=0.0):
        """Whether a point is above the rim and inside the shell, with `clear` to spare."""
        return rim_z(azimuth(c)) < c[2] < z_top - clear and around(c) < shell_r(azimuth(c), c[2]) - clear
    head_faces = [tuple(p.vertices) for p in basemesh.data.polygons
                  if all(i < BODY_VERTS and body[i].z > neck.z and around(body[i]) < 0.16 for i in p.vertices)]

    # Hair under a hat is pressed against the head, as a hat does, not cut away: a cut runs through the hair cards
    # and left blocky edges and holes under the rim. Above the rim, hair is squeezed to at most PRESSED off the
    # scalp, softly, so hair that is already close keeps its shape; the squeeze fades out over PRESS_BAND below the
    # rim, where the hair comes out from under the hat. Hair hanging well clear of the head (a ponytail) is left
    # whole: the hat hides its root, and it comes out through the back.
    PRESSED, PRESS_BAND, TAIL = 0.007, 0.03, 0.045
    scalp_tree = BVHTree.FromPolygons(body, head_faces, epsilon=0.0)
    for hair_ob in [o for o in rig.children if v.get("hair") and v["hair"] in o.name.lower()]:
        bm = bmesh.new()
        bm.from_mesh(hair_ob.data)
        bm.verts.ensure_lookup_table()
        to_local = hair_ob.matrix_world.inverted()
        world = [hair_ob.matrix_world @ w.co for w in bm.verts]
        nearest = [scalp_tree.find_nearest(c) for c in world]
        pressed, tails, flat = 0, 0, []
        for island in mesh_islands(bm):
            if max(nearest[i][3] for i in island) > TAIL:
                tails += 1
                continue
            for i in island:
                c = world[i]
                q, d = nearest[i][0], nearest[i][3]
                cover = smooth01(-PRESS_BAND, 0.0, c.z - rim_z(azimuth(c)))
                if cover > 0 and d > 1e-6:
                    world[i] = q + (c - q) * (1 + (PRESSED * math.tanh(d / PRESSED) / d - 1) * cover)
                    bm.verts[i].co = to_local @ world[i]
                    pressed += 1
            flat += island
        bm.to_mesh(hair_ob.data)
        bm.free()
        # The check: none of the pressed hair comes out through the hat.
        poking = [i for i in flat if world[i].z > rim_z(azimuth(world[i])) + 0.002 and not under_hat(world[i], 0.002)]
        print(f"[headgear] {v['id']} hair: {pressed} of {len(world)} vertices pressed under the {head_kind}, "
              f"{tails} hanging pieces left whole, {len(poking)} poking through")
        assert not poking, f"{v['id']}: hair pokes through the {head_kind}"

    # Skin under the hat. Hiding a vertex hides every face it is in, and the faces near the rim are up to 3 cm
    # across, so hiding everything from the rim up left a sawtooth edge, seen side on as gaps under the hat. The
    # scalp above the rim is inside the shell (checked above), so only skin well up inside it goes, and the ear tops
    # where the hat comes down over them, as they stick out through it.
    hidden = set()
    for i, c in enumerate(body):
        over = c.z - rim_z(azimuth(c))
        if c.z > neck.z and around(c) < 0.16 and over > 0.004 and (over > 0.04 or not under_hat(c, 0.002)):
            hidden.add(i)
    hide.add(sorted(hidden), 1.0, "REPLACE")
    # The check: there is skin all the way round just above the rim, so nothing shows through under it.
    kept = BVHTree.FromPolygons(body, [f for f in head_faces if not any(i in hidden for i in f)], epsilon=0.0)
    holes = []
    for k in range(360):
        a = math.radians(k)
        for dz in (0.001, 0.005):
            z = rim_z(a) + dz
            if kept.ray_cast(Vector((cx, cy, z)), Vector((math.cos(a), math.sin(a), 0.0)), shell_r(a, z))[0] is None:
                holes.append(k)
    print(f"[headgear] {v['id']} skin: {len(hidden)} vertices hidden under the {head_kind}, "
          f"{len(set(holes))} of 360 degrees open just above the rim")
    assert not holes, f"{v['id']}: a gap between the head and the {head_kind} at {sorted(set(holes))[:12]} degrees"

    bm = bmesh.new()
    layers = []
    for i in range(rings + 1):
        layers.append([bm.verts.new((cx + shell[i][s] * math.cos(angle[s]), cy + shell[i][s] * math.sin(angle[s]), level(s, i))) for s in range(segs)])
    for a, b in zip(layers, layers[1:]):
        for s in range(segs):
            bm.faces.new((a[s], a[(s + 1) % segs], b[(s + 1) % segs], b[s]))
    # Closes the gap between the rim and the head, so you can't see in underneath.
    lip = [bm.verts.new((cx + (base[s] - margin - 0.03) * math.cos(angle[s]), cy + (base[s] - margin - 0.03) * math.sin(angle[s]), rim_z(angle[s]) + 0.006)) for s in range(segs)]
    for s in range(segs):
        bm.faces.new((lip[s], lip[(s + 1) % segs], layers[0][(s + 1) % segs], layers[0][s]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    hat_mat = flat_material("headgear", v["head_colour"], 0.62 if head_kind == "helmet" else 0.95)
    add_mesh("headgear", bm, rig, {"Head": 1.0}, hat_mat)

    def shell_band(name, rows, material):
        """A band following the shell and the rim; each row is (height over the rim, distance off the shell)."""
        bm = bmesh.new()
        loops = []
        for dz, off in rows:
            ring = []
            for a in angle:
                z = rim_z(a) + dz
                r = shell_r(a, z) + off
                ring.append(bm.verts.new((cx + r * math.cos(a), cy + r * math.sin(a), z)))
            loops.append(ring)
        for a, b in zip(loops, loops[1:]):
            for s in range(segs):
                bm.faces.new((a[s], a[(s + 1) % segs], b[(s + 1) % segs], b[s]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        add_mesh(name, bm, rig, {"Head": 1.0}, material)

    if head_kind == "helmet":
        # A flared rim, rails on the sides and a mount above the brow.
        shell_band("helmet_rim", [(0.0, 0.0), (-0.006, 0.006), (-0.012, 0.007), (-0.014, 0.0)], hat_mat)
        rail_z = rim_side + 0.04
        boxes = [(s * (shell_r(0 if s > 0 else math.pi, rail_z) + 0.002), cy, rail_z, 0.008, 0.05, 0.012) for s in (-1, 1)]
        mount_z = rim_front + 0.038
        boxes.append((cx, cy - shell_r(-math.pi / 2, mount_z) - 0.002, mount_z, 0.02, 0.01, 0.016))
        add_boxes("helmet_rails", boxes, rig, {"Head": 1.0}, vest_mat, 0.003)
    elif head_kind == "beanie":
        # The fold at the bottom of a knitted hat.
        fold = flat_material("hat_fold", tuple(c * 0.72 for c in v["head_colour"]), 0.95)
        shell_band("hat_fold", [(-0.004, 0.0), (0.0, 0.006), (0.032, 0.006), (0.042, -0.002)], fold)
    elif head_kind == "cap":
        # A stiff curved brim out over the eyes.
        bm = bmesh.new()
        grid = []
        for i in range(8):
            f = i / 7
            row = []
            for s in range(17):
                a = math.radians(-90 + (s / 16 - 0.5) * 165)   # around the front of the head (-Y)
                edge = 1 - abs(s / 16 - 0.5) * 2
                reach = 0.085 * math.sqrt(max(edge, 0.0)) * f
                r = shell_r(a, rim_z(a) + 0.002) - 0.002 + reach
                row.append(bm.verts.new((cx + r * math.cos(a), cy + r * math.sin(a), rim_z(a) + 0.002 - reach * 0.2 - (abs(math.cos(a)) ** 2) * 0.012 * f)))
            grid.append(row)
        for a, b in zip(grid, grid[1:]):
            for s in range(16):
                bm.faces.new((a[s], a[s + 1], b[s + 1], b[s]))
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        brim = add_mesh("brim", bm, rig, {"Head": 1.0}, hat_mat)
        brim.modifiers.new("Solidify", "SOLIDIFY").thickness = 0.005
    elif head_kind == "boonie":
        # A soft wide brim all the way round, with a slight droop and a band.
        bm = bmesh.new()
        rows = []
        for i in range(5):
            f = i / 4
            ring = []
            for a in angle:
                r = shell_r(a, rim_z(a) + 0.002) - 0.002 + 0.066 * f
                ring.append(bm.verts.new((cx + r * math.cos(a), cy + r * math.sin(a), rim_z(a) + 0.002 - 0.026 * f * f + math.sin(a * 3 + 1.0) * 0.006 * f)))
            rows.append(ring)
        for a, b in zip(rows, rows[1:]):
            for s in range(segs):
                bm.faces.new((a[s], a[(s + 1) % segs], b[(s + 1) % segs], b[s]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        brim = add_mesh("brim", bm, rig, {"Head": 1.0}, hat_mat)
        brim.modifiers.new("Solidify", "SOLIDIFY").thickness = 0.004
        band_mat = flat_material("hat_band", tuple(c * 0.5 for c in v["head_colour"]), 0.9)
        shell_band("hat_band", [(0.003, 0.0025), (0.022, 0.0025)], band_mat)


def make_camo(name, layers, size=512):
    """A tileable camouflage texture: filtered noise (periodic through the FFT) thresholded into colour layers."""
    fname = f"{name}.jpg"
    if fname in written_textures:
        return fname
    rng = np.random.default_rng(abs(hash(name)) % (2 ** 31) if False else sum(map(ord, name)))
    fx = np.fft.fftfreq(size)[:, None]
    fy = np.fft.fftfreq(size)[None, :]
    falloff = np.exp(-(fx ** 2 + fy ** 2) * (size / 7.0) ** 2)
    def blob():
        n = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * falloff))
        return (n - n.mean()) / n.std()
    img = np.zeros((size, size, 3), dtype=np.float32)
    img[:] = np.array(layers[0], dtype=np.float32) / 255
    for layer, threshold in zip(layers[1:], (0.25, 0.55, 0.95)):
        m = blob() > threshold
        img[m] = np.array(layer, dtype=np.float32) / 255
    weave = 1 + 0.07 * rng.standard_normal((size, size, 1)).astype(np.float32)
    weave *= (1 + 0.045 * np.sin(np.arange(size)[:, None, None] * np.pi / 2)) * (1 + 0.045 * np.sin(np.arange(size)[None, :, None] * np.pi / 2))
    img = np.clip(img * weave, 0, 1)
    out = bpy.data.images.new(name + "_out", size, size, alpha=True)
    out.pixels = np.concatenate([img[::-1], np.ones((size, size, 1), dtype=np.float32)], axis=2).ravel()
    out.filepath_raw = os.path.join(TEX_OUT, fname)
    out.file_format = "JPEG"
    out.save()
    bpy.data.images.remove(out)
    written_textures[fname] = True
    return fname


# MARK: cloth, webbing and paint

# Gear has no UVs of its own: it is mapped by box projection, this many metres to a repeat of its texture.
BOX_UV_METRES = 0.1
TEXTURED_KINDS = {"vest": "webbing", "strap": "fabric", "cuff": "fabric", "charges": "fabric", "scarf": "fabric", "boot": "fabric",
                  "hat_fold": "fabric", "hat_band": "fabric", "headgear": "fabric", "helmet": "paint"}
# How strongly each kind of surface reflects (1 for most things): cloth scatters most of what a smooth surface would
# mirror, and reads as plastic if it doesn't.
SPECULAR = {"shirt": 0.35, "worksuit": 0.4, "shoes": 0.6, "skin": 0.7, "hair": 0.6, "eye": 1.0, "brow": 0.4,
            "vest": 0.45, "strap": 0.4, "cuff": 0.35, "charges": 0.5, "antenna": 1.0, "patch": 0.5, "scarf": 0.3,
            "hat_fold": 0.35, "hat_band": 0.35, "headgear": 0.35, "helmet": 0.9, "gloves": 0.55, "boot": 0.55}


def tileable_noise(size, scale, rng, stretch=1.0):
    """Smooth noise that repeats seamlessly, unit variance, with features about `scale` pixels across (`stretch`
    makes them longer across than down)."""
    f = np.fft.fftfreq(size)
    k2 = (f[None, :] / stretch) ** 2 + f[:, None] ** 2
    n = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * np.exp(-k2 * (scale ** 2) * 2.0)))
    return ((n - n.mean()) / n.std()).astype(np.float32)


def save_map(img, fname, fmt="PNG"):
    """`img` is (H, W, 3) in [0, 1], first row at the top, already encoded as it should be stored."""
    if fname in written_textures:
        return fname
    H, W = img.shape[:2]
    out = bpy.data.images.new(fname, W, H, alpha=False)
    out.colorspace_settings.name = "Non-Color"
    rgba = np.concatenate([np.clip(img[::-1], 0, 1), np.ones((H, W, 1), np.float32)], axis=2).astype(np.float32)
    out.pixels.foreach_set(rgba.ravel())
    out.filepath_raw = os.path.join(TEX_OUT, fname)
    out.file_format = fmt
    bpy.context.scene.render.image_settings.quality = 92
    out.save()
    bpy.data.images.remove(out)
    written_textures[fname] = True
    return fname


def normal_from_height(h, strength):
    """Tangent-space normals, as the game's shader reads them: x along a row, y down the picture."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, -dy, np.ones_like(h)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return n * 0.5 + 0.5


def gear_textures(kind):
    """A tileable albedo (around 0.85, tinted by the part's colour in the game) and normal map for one kind of gear
    surface, each covering BOX_UV_METRES: nylon fabric, the same with rows of webbing, or a hard painted shell."""
    names = (f"gear_{kind}_albedo.jpg", f"gear_{kind}_normal.png")
    if all(n in written_textures for n in names):
        return names
    size = 512
    rng = np.random.default_rng({"fabric": 11, "webbing": 12, "paint": 13}[kind])
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    mottle = tileable_noise(size, 40, rng) * 0.05 + tileable_noise(size, 120, rng) * 0.05
    if kind == "paint":
        peel = tileable_noise(size, 3, rng) * 0.25
        scratches = np.clip(tileable_noise(size, 2, rng, stretch=30) - 2.3, 0, 1)
        albedo = 0.86 + mottle * 0.8 + scratches * 0.25
        h = peel - scratches * 1.5
        normal = normal_from_height(h, 0.35)
    else:
        # A plain weave of heavy nylon thread, then creases from wear: ridges where the noise crosses zero. Clipped,
        # because 1 - |noise| goes below zero where the noise passes 1, and the even powers below turned its peaks
        # into black blobs in the albedo and steep pits in the normals, which read as moth holes.
        weave = np.sin(2 * np.pi * x / 8) * np.sin(2 * np.pi * y / 8)
        slubs = tileable_noise(size, 2, rng, stretch=6) * 0.3
        crease = np.clip(1 - np.abs(tileable_noise(size, 55, rng, stretch=2.5)), 0, 1)
        h = weave * 0.5 + slubs + crease ** 4 * 3.0
        albedo = 0.85 + mottle - weave * 0.03 - (crease ** 6) * 0.025
        if kind == "webbing":
            # Rows of inch-wide webbing an inch apart, sewn down in bar tacks, standing out from the fabric under them.
            row = ((y / size) * 4) % 2.0
            band = np.clip(np.minimum(row, 1.0 - row) * 40, 0, 1) * (row < 1.0)
            tack = (np.abs(((x / size) * 2.6) % 1.0 - 0.5) < 0.015) & (row < 1.0)
            h = h + band * 6.0 - tack * 2.0
            albedo = albedo * (1 - 0.1 * band) * (1 - 0.25 * tack)
            edge = (np.abs(row - 1.0) < 0.06) | (row < 0.03) | (row > 1.97)
            albedo = albedo * (1 - 0.18 * edge)
        normal = normal_from_height(h, 0.6)
    albedo = np.repeat(np.clip(albedo, 0, 1)[..., None], 3, axis=2)
    # Stored as sRGB: the game decodes it, and the part's own colour then tints it.
    return (save_map(np.power(albedo, 1 / 2.2), names[0], "JPEG"), save_map(normal, names[1]))


def cloth_wrinkle_normal():
    """Soft creases for the shirt, at the repeat of its camouflage."""
    fname = "cloth_wrinkle_normal.png"
    if fname in written_textures:
        return fname
    rng = np.random.default_rng(21)
    size = 512
    crease = np.clip(1 - np.abs(tileable_noise(size, 30, rng, stretch=2.0)), 0, 1)   # see gear_textures
    h = crease ** 3 * 4.0 + tileable_noise(size, 6, rng) * 0.2
    return save_map(normal_from_height(h, 0.5), fname)


def box_uv(p, n):
    """Box projection: the two world axes across a face's strongest one, in repeats of the gear textures."""
    a = max(range(3), key=lambda i: abs(n[i]))
    u_axis, v_axis = {0: (1, 2), 1: (0, 2), 2: (0, 1)}[a]
    return Vector((p[u_axis] / BOX_UV_METRES, p[v_axis] / BOX_UV_METRES))


def occlusion(meshes):
    """Ambient occlusion for every vertex of every part, from rays a hand's width out over the hemisphere around its
    normal: under the vest, in the armpits, where straps and pouches sit on the body. Returns {(name, index): ao}."""
    from mathutils.bvhtree import BVHTree
    verts, polys = [], []
    for name, me, world in meshes:
        base = len(verts)
        verts.extend(world @ v.co for v in me.vertices)
        polys.extend([base + i for i in p.vertices] for p in me.polygons)
    tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)
    rng = np.random.default_rng(5)
    rays = []
    for k in range(18):
        # Cosine-weighted directions on a Fibonacci spiral, turned per vertex below.
        t = (k + 0.5) / 18
        r, a = math.sqrt(t), k * 2.399963
        rays.append((r * math.cos(a), r * math.sin(a), math.sqrt(max(0.0, 1 - t))))
    out = {}
    for name, me, world in meshes:
        rot = world.to_3x3()
        for vert in me.vertices:
            p = world @ vert.co
            n = (rot @ vert.normal).normalized()
            t1 = n.orthogonal().normalized()
            t2 = n.cross(t1)
            spin = rng.uniform(0, 2 * math.pi)
            cs, sn = math.cos(spin), math.sin(spin)
            hit = 0.0
            for x, y, z in rays:
                xr, yr = x * cs - y * sn, x * sn + y * cs
                d = (t1 * xr + t2 * yr + n * z).normalized()
                loc, _, _, dist = tree.ray_cast(p + n * 0.003, d, 0.11)
                if loc is not None:
                    hit += 1.0 - dist / 0.11 * 0.5
            out[(name, vert.index)] = max(0.5, 1.0 - 0.62 * hit / len(rays))
    return out


# MARK: the face

# Each character's face is painted into their own copy of their skin, at its full 2048 pixels: the brows and lashes
# (as cards cut out of a texture they break into dashes and spikes at any distance) and, on the men who'd have it, a
# day or two of stubble. Stubble: how much, 0 to 1, and what the skin is multiplied by under the thickest of it, a
# little cool, as dark hair under light skin looks.
SKIN_SIZE = 2048
STUBBLE = {"hale": (0.55, (0.5, 0.5, 0.56)), "kade": (0.45, (0.48, 0.48, 0.52))}
HAIR_FINISH = {"afro01": {"roughness": 0.92, "specular": 0.18}, "ponytail01": {"roughness": 0.7, "specular": 0.42}}
painted_skins = {}


def pixels_of(image, size=None):
    """An image's pixels as (rows, columns, 4) floats, the bottom row first as Blender stores them, at `size`."""
    if size and (image.size[0] != size or image.size[1] != size):
        image = image.copy()
        image.scale(size, size)
    w, h = image.size
    ch = image.channels or 4
    px = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, ch)
    if ch == 3:
        px = np.concatenate([px, np.ones((h, w, 1), np.float32)], axis=2)
    elif ch == 2:
        px = np.stack([px[..., 0], px[..., 0], px[..., 0], px[..., 1]], axis=2)
    elif ch == 1:
        px = np.repeat(px, 4, axis=2)
    return px


def raster_triangle(uv, W, H, grow=0.0):
    """The texels whose centres lie inside a triangle given in UV space, as (rows, columns, barycentric weights), rows
    counted from the bottom as Blender stores them. `grow` takes in texels just outside, so neighbours leave no gap."""
    p = np.array(uv, dtype=np.float64) * np.array([W, H])
    lo = np.maximum(np.floor(p.min(axis=0) - 1).astype(int), 0)
    hi = np.minimum(np.ceil(p.max(axis=0) + 1).astype(int), [W - 1, H - 1])
    if (hi < lo).any():
        return None
    xs, ys = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
    cx, cy = xs + 0.5, ys + 0.5
    (x0, y0), (x1, y1), (x2, y2) = p
    det = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
    if abs(det) < 1e-12:
        return None
    b0 = ((y1 - y2) * (cx - x2) + (x2 - x1) * (cy - y2)) / det
    b1 = ((y2 - y0) * (cx - x2) + (x0 - x2) * (cy - y2)) / det
    b2 = 1 - b0 - b1
    inside = (b0 >= -grow) & (b1 >= -grow) & (b2 >= -grow)
    if not inside.any():
        return None
    return ys[inside], xs[inside], np.stack([b0[inside], b1[inside], b2[inside]], axis=1)


def skin_material(ob, me):
    """The body's own skin: the material most of its triangles use that has a picture."""
    counts = {}
    for t in me.loop_triangles:
        counts[t.material_index] = counts.get(t.material_index, 0) + 1
    for mi, _ in sorted(counts.items(), key=lambda kv: -kv[1]):
        mat = me.materials[mi] if mi < len(me.materials) else None
        if mat is not None and not mat.get("strike_kind") and "diffuse" in texture_nodes(mat):
            return mat
    return None


def paint_face(v, body, body_me, cards):
    """Paints the brow and lash cards, and stubble, into the character's own skin texture, and returns its file name.
    A card is laid onto the skin under it: each of its corners goes to the nearest point of the body, and its picture
    is drawn across the triangle that makes in the skin's own UV space."""
    from mathutils.bvhtree import BVHTree
    from mathutils.geometry import barycentric_transform
    mat = skin_material(body, body_me)
    if mat is None:
        return None
    W = H = SKIN_SIZE
    out = pixels_of(texture_nodes(mat)["diffuse"], SKIN_SIZE)
    world = body.matrix_world
    verts = [world @ vt.co for vt in body_me.vertices]
    tris = list(body_me.loop_triangles)
    uvs = body_me.uv_layers.active.uv
    tri_uv = [[uvs[l].vector.copy() for l in t.loops] for t in tris]
    tree = BVHTree.FromPolygons(verts, [tuple(t.vertices) for t in tris], epsilon=0.0)

    def skin_uv(p):
        loc, _, i, dist = tree.find_nearest(p)
        if i is None or dist > 0.02:
            return None
        a, b, c = (verts[k] for k in tris[i].vertices)
        ua, ub, uc = (Vector((u.x, u.y, 0.0)) for u in tri_uv[i])
        q = barycentric_transform(loc, a, b, c, ua, ub, uc)
        return (q.x, q.y)

    for card, card_me in cards:
        card_mat = card_me.materials[0] if len(card_me.materials) else None
        tex = texture_nodes(card_mat).get("diffuse") if card_mat else None
        if tex is None:
            continue
        lash = "eyelash" in card.name.lower()
        src = pixels_of(tex)
        sh, sw = src.shape[:2]
        # Brows a little lighter than their cards, which are drawn for a dark head of hair; lashes only as a soft line
        # along the lid, which is what they are from a few metres.
        tint, strength = (np.array([0.62, 0.55, 0.5], np.float32), 0.55) if lash else (np.array([0.9, 0.85, 0.8], np.float32), 0.8)
        cworld = card.matrix_world
        cuvs = card_me.uv_layers.active.uv
        laid = {}
        for t in card_me.loop_triangles:
            dst = []
            for vi in t.vertices:
                if vi not in laid:
                    laid[vi] = skin_uv(cworld @ card_me.vertices[vi].co)
                dst.append(laid[vi])
            if any(d is None for d in dst):
                continue
            r = raster_triangle(dst, W, H)
            if r is None:
                continue
            ys, xs, b = r
            suv = sum(b[:, [k]] * np.array(cuvs[t.loops[k]].vector[:], np.float64) for k in range(3))
            sx = np.clip((suv[:, 0] * sw).astype(int), 0, sw - 1)
            sy = np.clip((suv[:, 1] * sh).astype(int), 0, sh - 1)
            texel = src[sy, sx]
            a = (texel[:, 3:4] * strength).astype(np.float32)
            out[ys, xs, :3] = out[ys, xs, :3] * (1 - a) + texel[:, :3] * tint * a

    if v["id"] in STUBBLE:
        amount, darken = STUBBLE[v["id"]]
        darken = np.array(darken, np.float32)
        rig = body.parent
        head_z = (rig.matrix_world @ rig.data.bones[PREFIX + "Head"].head_local).z
        mid_x = (rig.matrix_world @ rig.data.bones[PREFIX + "Head"].head_local).x
        # The nose tip: the most forward point down the middle of the face (the face looks down -Y).
        nose = min((p for p in verts if head_z + 0.02 < p.z < head_z + 0.17 and abs(p.x - mid_x) < 0.008), key=lambda p: p.y)
        mouth = Vector((mid_x, nose.y + 0.012, nose.z - 0.034))
        rng = np.random.default_rng(31)
        speck = rng.random((H, W)).astype(np.float32)

        def ramp(a, b, x):
            t = np.clip((x - a) / (b - a), 0, 1)
            return t * t * (3 - 2 * t)

        # Where it grows, gathered first: neighbouring triangles share the texels along their edge, and painting each
        # would darken those twice.
        mask = np.zeros((H, W), np.float32)
        for i, t in enumerate(tris):
            P = np.array([verts[k][:] for k in t.vertices])
            if (P[:, 2] > nose.z + 0.045).all() or (P[:, 2] < nose.z - 0.15).all() or (P[:, 1] > nose.y + 0.11).all():
                continue
            r = raster_triangle([(u.x, u.y) for u in tri_uv[i]], W, H, grow=0.02)
            if r is None:
                continue
            ys, xs, b = r
            pos = b @ P
            below = nose.z - pos[:, 2]           # how far under the nose tip
            back = pos[:, 1] - nose.y            # how far back toward the ears
            # Up to just under the nose at the front, rising to the sideburns by the ears; down under the jaw onto the
            # top of the throat; not on the lips.
            top = 0.013 - 0.016 * ramp(0.04, 0.09, back)
            m = ramp(top, top + 0.016, below) * (1 - ramp(0.09, 0.118, below)) * (1 - ramp(0.075, 0.098, back)) * ramp(-0.025, -0.01, back)
            lips = np.sqrt(((pos[:, 0] - mouth.x) / 0.026) ** 2 + ((pos[:, 2] - mouth.z) / 0.0115) ** 2)
            m *= np.clip(ramp(0.75, 1.15, lips) + ramp(0.03, 0.045, back), 0, 1)
            mask[ys, xs] = np.maximum(mask[ys, xs], m.astype(np.float32))
        # Single dark hairs, about a third of the texels, over a faint shadow of them.
        k = amount * mask * (0.4 + 0.6 * (speck > 0.66))
        out[..., :3] *= 1 - k[..., None] * (1 - darken)

    fname = f"skin_{v['id']}.jpg"
    img = bpy.data.images.new(fname + "_out", W, H, alpha=True)
    img.pixels.foreach_set(np.clip(out, 0, 1).ravel())
    img.filepath_raw = os.path.join(TEX_OUT, fname)
    img.file_format = "JPEG"
    bpy.context.scene.render.image_settings.quality = 90
    img.save()
    bpy.data.images.remove(img)
    written_textures[fname] = True
    painted_skins[body.name] = fname
    print(f"[face] {v['id']}: painted {len(cards)} cards{' and stubble' if v['id'] in STUBBLE else ''} into {fname}")
    return fname


# MARK: export

GAME = Matrix(((0, -1, 0), (0, 0, 1), (-1, 0, 0)))   # Blender axes into game axes


def texture_nodes(material):
    out = {}
    if not material or not material.use_nodes:
        return out
    for n in material.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            key = n.name.lower()
            if "normal" in key:
                out["normal"] = n.image
            elif "diffuse" in key:
                out["diffuse"] = n.image
            elif "diffuse" not in out and "bump" not in key and "ao" not in key and "rough" not in key:
                out["diffuse"] = n.image
    return out


written_textures = {}


def write_texture(image, name, size, colour=None, saturation=1.0, alpha=False):
    """Recolours and downsizes a texture into Assets/human/textures. Returns its file name."""
    ext = "png" if alpha else "jpg"
    fname = f"{name}.{ext}"
    if fname in written_textures:
        return fname
    w, h = image.size
    px = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, image.channels if image.channels else 4)
    if px.shape[2] == 1:
        px = np.repeat(px, 4, axis=2)
    elif px.shape[2] == 2:
        px = np.stack([px[..., 0], px[..., 0], px[..., 0], px[..., 1]], axis=2)
    elif px.shape[2] == 3:
        px = np.concatenate([px, np.ones((h, w, 1), dtype=np.float32)], axis=2)
    if colour is not None:
        rgb = px[..., :3]
        grey = (rgb @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32))[..., None]
        px[..., :3] = np.clip((grey + (rgb - grey) * saturation) * np.array(colour, dtype=np.float32), 0, 1)
    if alpha:
        # Bleed the mean colour into transparent texels: filtering and mipmaps would otherwise pull the blank
        # background in along every alpha-cut edge, as bright lines through the hair.
        solid = px[..., 3] > 0.5
        if solid.any():
            mean = px[solid, :3].mean(axis=0)
            px[~solid, :3] = mean
            # Stray pale texels at card edges read as a net over dark hair.
            px[..., :3] = np.minimum(px[..., :3], mean * 1.25)
    img = bpy.data.images.new(name + "_out", w, h, alpha=True)
    img.pixels = px.ravel()
    if w > size or h > size:
        img.scale(size, size)
    img.filepath_raw = os.path.join(TEX_OUT, fname)
    img.file_format = "PNG" if alpha else "JPEG"
    bpy.context.scene.render.image_settings.quality = 90
    img.save()
    bpy.data.images.remove(img)
    written_textures[fname] = True
    return fname


def bone_rest(rig, name, scale, floor):
    """A bone's rest transform in game space, as a rigid matrix."""
    m = rig.matrix_world @ rig.data.bones[name].matrix_local
    rot = GAME @ m.to_3x3().normalized()
    pos = GAME @ m.to_translation()
    out = rot.to_4x4()
    out.translation = Vector((pos.x * scale, (pos.y - floor) * scale, pos.z * scale))
    return out


def measure(basemesh):
    zs = [c.z for c in shaped_coords(basemesh)[:BODY_VERTS]]
    return min(zs), max(zs)


def export_outfit(v, basemesh, joint_index, scale, floor, offsets):
    rig = basemesh.parent
    meshes = [o for o in rig.children if o.type == "MESH"]
    verts, skins, indices, submeshes = [], [], [], []
    for ob in meshes:
        for m in ob.modifiers:
            if m.type in ("ARMATURE", "SUBSURF"):
                m.show_viewport = False
        if ob.get("strike_smooth", True):
            ob.data.shade_smooth()
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    evaluated = []
    for ob in meshes:
        me = ob.evaluated_get(dg).to_mesh(preserve_all_data_layers=True, depsgraph=dg)
        me.calc_loop_triangles()
        evaluated.append((ob, me))
    # Every part shades every other: rays cast against the whole dressed body. Brow and lash cards would only speckle it.
    aos = occlusion([(ob.name, me, ob.matrix_world) for ob, me in evaluated
                     if not any(k in ob.name.lower() for k in ("eyebrow", "eyelash"))])
    print(f"[soldier] {v['id']}: occlusion baked, darkest vertex {min(aos.values()):.2f}, mean {sum(aos.values()) / len(aos):.2f}")
    # The brows and lashes go into the skin itself; their cards aren't exported.
    cards = [(ob, me) for ob, me in evaluated if any(k in ob.name.lower() for k in ("eyebrow", "eyelash"))]
    body = next(((ob, me) for ob, me in evaluated if ob == basemesh), None)
    if body is not None:
        paint_face(v, body[0], body[1], cards)
    for ob, me in evaluated:
        if any(ob is c for c, _ in cards):
            continue
        uv_layer = me.uv_layers.active
        normals = me.corner_normals
        group_names = {g.index: g.name for g in ob.vertex_groups}
        world = ob.matrix_world
        rot = GAME @ world.to_3x3()
        part = ob.name.split(".")[-1]
        uv_scale = 7.0 if part == "shirt" else 1.0

        by_material = {}
        for tri in me.loop_triangles:
            by_material.setdefault(tri.material_index, []).append(tri)
        for mi, tris in by_material.items():
            material = me.materials[mi] if mi < len(me.materials) else None
            kind = material.get("strike_kind") if material is not None else None
            boxed = gear_kind(v, kind) is not None
            remap, start = {}, len(indices)
            for tri in tris:
                face_n = world.to_3x3() @ tri.normal
                for corner, vi in zip(tri.loops, tri.vertices):
                    n = normals[corner].vector
                    if boxed:
                        uv = box_uv(world @ me.vertices[vi].co, face_n)
                    else:
                        uv = uv_layer.uv[corner].vector if uv_layer else Vector((0, 0))
                    key = (vi, round(n.x, 3), round(n.y, 3), round(n.z, 3), round(uv.x, 4), round(uv.y, 4))
                    idx = remap.get(key)
                    if idx is None:
                        idx = len(verts)
                        remap[key] = idx
                        p = GAME @ (world @ me.vertices[vi].co)
                        nn = (rot @ n).normalized()
                        weights = []
                        for g in me.vertices[vi].groups:
                            jn = group_names.get(g.group)
                            if jn in joint_index and g.weight > 0:
                                weights.append((joint_index[jn], g.weight))
                        weights = sorted(weights, key=lambda t: -t[1])[:4]
                        total = sum(w for _, w in weights)
                        if total <= 0:
                            weights, total = [(joint_index[PREFIX + "Hips"], 1.0)], 1.0
                        weights = [(j, w / total) for j, w in weights] + [(0, 0.0)] * (4 - len(weights))
                        # glTF-style V: textures are stored top row first.
                        # Conform: the character's own joints land exactly on the shared skeleton's.
                        conform = sum((offsets[j] * w for j, w in weights if w > 0), Vector((0, 0, 0)))
                        ao = aos.get((ob.name, vi), 1.0)
                        verts.append((p.x * scale + conform.x, (p.y - floor) * scale + conform.y, p.z * scale + conform.z, nn.x, nn.y, nn.z, uv.x * uv_scale, (1 - uv.y) * uv_scale, 0, 0, 0, ao))
                        skins.append(tuple(float(j) for j, _ in weights) + tuple(w for _, w in weights))
                    indices.append(idx)
            sub = describe_material(v, ob, material)
            sub.update({"start": start, "count": len(indices) - start, "object": ob.name})
            submeshes.append(sub)
    for ob, _ in evaluated:
        ob.evaluated_get(dg).to_mesh_clear()

    # Written aside and swapped in with the JSON at the end, so a build taken during a run never sees a mix.
    path = os.path.join(OUT, f".{v['id']}.bin.new")
    with open(path, "wb") as f:
        f.write(np.array(verts, dtype=np.float32).tobytes())
        f.write(np.array(skins, dtype=np.float32).tobytes())
        f.write(np.array(indices, dtype=np.uint32).tobytes())
    print(f"[soldier] {v['id']}: {len(verts)} vertices, {len(indices) // 3} triangles, {len(submeshes)} parts, {os.path.getsize(path) / 1e6:.1f} MB")
    return {"id": v["id"], "team": v["team"], "vertices": len(verts), "indices": len(indices), "submeshes": submeshes}


def gear_kind(v, kind):
    """Which tileable texture a flat-coloured part gets, or None. A helmet is the hard "headgear"."""
    if kind == "headgear" and v.get("head") == "helmet":
        return TEXTURED_KINDS["helmet"]
    return TEXTURED_KINDS.get(kind)


def describe_material(v, ob, material):
    part = ob.name.split(".")[-1]
    if part == "shirt":
        return {"albedo": make_camo(*v["camo"]), "normal": cloth_wrinkle_normal(), "color": [1, 1, 1], "roughness": 0.95, "metallic": 0.0,
                "alphaCut": 0.0, "twoSided": False, "castsShadow": True, "specular": SPECULAR["shirt"]}
    sub = {"albedo": None, "normal": None, "color": [1, 1, 1], "roughness": 0.8, "metallic": 0.0, "alphaCut": 0.0, "twoSided": False, "castsShadow": True}
    if material is not None and material.get("strike_kind"):
        kind = material["strike_kind"]
        p = material.node_tree.nodes["Principled BSDF"]
        c = p.inputs["Base Color"].default_value
        sub["color"] = [c[0], c[1], c[2]]
        sub["roughness"] = p.inputs["Roughness"].default_value
        sub["albedo"] = None
        texture = gear_kind(v, kind)
        if texture:
            # The texture averages about 0.85: brighten the colour to keep the part as light as it was.
            sub["albedo"], sub["normal"] = gear_textures(texture)
            sub["color"] = [x / 0.86 for x in sub["color"]]
        sub["specular"] = SPECULAR["helmet" if texture == "paint" else kind] if (texture == "paint" or kind in SPECULAR) else 1.0
        return sub
    tex = texture_nodes(material)
    lname = ob.name.lower()
    worksuit = "worksuit" in lname
    shoes = "shoes" in lname
    is_hair = bool(v.get("hair")) and v["hair"] in lname
    alpha = is_hair or any(k in lname for k in ("eyebrow", "eyelash"))
    if "diffuse" in tex:
        if worksuit:
            sub["albedo"] = write_texture(tex["diffuse"], f"suit_{v['id']}", 1024, colour=[c * 2.4 for c in v["cloth"]], saturation=0.0)
        elif shoes:
            sub["albedo"] = write_texture(tex["diffuse"], "boots", 512, colour=(0.42, 0.36, 0.3), saturation=0.25)
        elif is_hair:
            sub["albedo"] = write_texture(tex["diffuse"], f"hair_{v['id']}", 1024, colour=v.get("hair_colour", (1, 1, 1)), alpha=True)
        elif alpha:
            stem = bpy.path.clean_name(tex["diffuse"].name.rsplit(".", 1)[0])
            sub["albedo"] = write_texture(tex["diffuse"], stem, 512, alpha=True)
        elif "high-poly" in lname:
            # The whites of real eyes are never paper white: a little grey and warm.
            sub["albedo"] = write_texture(tex["diffuse"], f"eye_{v.get('eyes', 'brown')}", 512, colour=(0.9, 0.87, 0.84), saturation=0.55)
        elif ob.name in painted_skins:
            sub["albedo"] = painted_skins[ob.name]
        else:
            stem = bpy.path.clean_name(tex["diffuse"].name.rsplit(".", 1)[0])
            sub["albedo"] = write_texture(tex["diffuse"], stem, 1024)
    if "normal" in tex:
        stem = "boots_nor" if shoes else "suit_nor" if worksuit else bpy.path.clean_name(tex["normal"].name.rsplit(".", 1)[0])
        sub["normal"] = write_texture(tex["normal"], stem, 1024)
    if alpha:
        sub.update({"alphaCut": 0.5, "twoSided": True, "roughness": 0.75, "specular": SPECULAR["hair" if is_hair else "brow"]})
        if is_hair:
            # Tight curls scatter light every way and hardly shine; straight hair has a soft sheen.
            sub.update(HAIR_FINISH.get(v["hair"], {}))
        sub["castsShadow"] = not any(k in lname for k in ("eyebrow", "eyelash"))
    elif "eye" in lname:
        # Wet: the sky and the sun show in them as small sharp highlights.
        sub.update({"roughness": 0.07, "castsShadow": False, "specular": SPECULAR["eye"]})
    elif worksuit:
        sub.update({"roughness": 0.92, "specular": SPECULAR["worksuit"]})
    elif shoes:
        sub.update({"roughness": 0.6, "specular": SPECULAR["shoes"]})
    else:
        # The skin: light shines a little way into it.
        sub.update({"roughness": 0.6, "specular": SPECULAR["skin"], "subsurface": 1.0})
    print(f"[material] {ob.name}: nodes {[n.name for n in material.node_tree.nodes if n.type == 'TEX_IMAGE'] if material and material.use_nodes else None} -> {sub['albedo']}, {sub['normal']}")
    return sub


# MARK: skeleton and clips

def joint_order(rig):
    order = []
    def visit(b):
        order.append(b)
        for c in b.children:
            visit(c)
    for b in rig.data.bones:
        if b.parent is None:
            visit(b)
    return order


def mat_from_rows(values):
    return Matrix([values[0:4], values[4:8], values[8:12], values[12:16]])


FINGERS = ("Index", "Middle", "Ring", "Pinky")


def t_pose_rotations(order, rest):
    """Each joint's world rotation with the arms lifted straight out to the sides. The source clips are
    measured from a T-pose while this skeleton is bound in an A-pose; lifting the arms makes them comparable."""
    rots = {}
    by_name = {b.name: b for b in order}
    for b in order:
        name = b.name[len(PREFIX):]
        r = rest[b.name].to_quaternion()
        side = "Left" if name.startswith("Left") else "Right" if name.startswith("Right") else None
        rots[b.name] = r
        if side is None or not any(k in name for k in ("Arm", "ForeArm", "Hand")):
            continue
    for side, z in (("Left", -1.0), ("Right", 1.0)):
        target = Vector((0, 0, z))
        delta = Quaternion()
        for seg, child in (("Arm", "ForeArm"), ("ForeArm", "Hand")):
            a = rest[f"{PREFIX}{side}{seg}"].to_translation()
            c = rest[f"{PREFIX}{side}{child}"].to_translation()
            d = (c - a).normalized()
            delta = d.rotation_difference(target)
            rots[f"{PREFIX}{side}{seg}"] = delta @ rest[f"{PREFIX}{side}{seg}"].to_quaternion()
        # Hand and fingers follow the forearm.
        def follow(b):
            rots[b.name] = delta @ rest[b.name].to_quaternion()
            for c in b.children:
                follow(c)
        follow(by_name[f"{PREFIX}{side}Hand"])
    return rots


def grip_locals(order, rest, parents):
    """Local rest rotations with the fingers curled around a grip."""
    world = {b.name: rest[b.name].to_quaternion() for b in order}
    pos = {b.name: rest[b.name].to_translation() for b in order}
    for side in ("Left", "Right"):
        hand = f"{PREFIX}{side}Hand"
        index = pos[f"{PREFIX}{side}HandIndex1"] - pos[hand]
        pinky = pos[f"{PREFIX}{side}HandPinky1"] - pos[hand]
        palm_side = index.cross(pinky).normalized()     # one of the two palm normals
        fwd = (pos[f"{PREFIX}{side}HandMiddle1"] - pos[hand]).normalized()
        across = fwd.cross(palm_side).normalized()
        # Bound with the arms out and down, palms face the ground: game space +Y is up.
        palm = palm_side if palm_side.y < 0 else -palm_side
        axis = fwd.cross(palm).normalized()   # rotating about this takes the fingers toward the palm
        _ = across
        for f in FINGERS:
            accumulated = Quaternion()
            for seg, angle in ((1, 48), (2, 62), (3, 34)):
                n = f"{PREFIX}{side}Hand{f}{seg}"
                if n not in world:
                    continue
                accumulated = Quaternion(axis, math.radians(angle)) @ accumulated
                world[n] = accumulated @ rest[n].to_quaternion()
            n4 = f"{PREFIX}{side}Hand{f}4"
            if n4 in world:
                world[n4] = accumulated @ rest[n4].to_quaternion()
        accumulated = Quaternion()
        for seg, angle in ((1, 30), (2, 40), (3, 30)):
            n = f"{PREFIX}{side}HandThumb{seg}"
            if n in world:
                accumulated = Quaternion(axis, math.radians(angle)) @ accumulated
                world[n] = accumulated @ rest[n].to_quaternion()
    local_q = {}
    for b in order:
        p = parents.get(b.name)
        local_q[b.name] = world[b.name] if p is None else (world[p].inverted() @ world[b.name])
    return local_q


def retarget(order, rest, src):
    joints = src["joints"]
    src_names = [j["name"] for j in joints]
    src_parent = [j["parent"] for j in joints]
    src_rest_rot, src_rest_pos = [], []
    for j in joints:
        m = mat_from_rows(j["invBind"]).inverted()
        src_rest_rot.append(m.to_quaternion())
        src_rest_pos.append(m.to_translation())

    parents = {b.name: (b.parent.name if b.parent else None) for b in order}
    t_rot = t_pose_rotations(order, rest)
    gripped = grip_locals(order, rest, parents)
    rest_local_t = {}
    for b in order:
        p = parents[b.name]
        rel = rest[b.name] if p is None else rest[p].inverted() @ rest[b.name]
        rest_local_t[b.name] = rel.to_translation()

    src_of = {}
    for b in order:
        short = b.name[len(PREFIX):]
        # Source fingers are a two-joint afterthought; these hands keep the grip pose instead.
        if short in src_names and "Hand" not in short.replace("LeftHand", "").replace("RightHand", "") and not any(f in short for f in FINGERS + ("Thumb",)):
            src_of[b.name] = src_names.index(short)

    hips_name = PREFIX + "Hips"
    src_hips = src_names.index("Hips")
    k = rest[hips_name].to_translation().y / src_rest_pos[src_hips].y
    print(f"[retarget] mapped {len(src_of)} of {len(order)} joints, hip scale {k:.3f}")

    clips = []
    for clip in src["clips"]:
        frames = []
        for frame in clip["frames"]:
            # Source global transforms by forward kinematics
            grot, gpos = [None] * len(joints), [None] * len(joints)
            for j in range(len(joints)):
                i = j * 7
                t = Vector(frame[i:i + 3])
                q = Quaternion((frame[i + 6], frame[i + 3], frame[i + 4], frame[i + 5]))
                p = src_parent[j]
                if p < 0:
                    grot[j], gpos[j] = q, t
                else:
                    grot[j] = grot[p] @ q
                    gpos[j] = gpos[p] + grot[p] @ t
            world = {}
            row = []
            for b in order:
                p = parents[b.name]
                if b.name in src_of:
                    s = src_of[b.name]
                    moved = grot[s] @ src_rest_rot[s].inverted()
                    world[b.name] = moved @ t_rot[b.name]
                    q = world[b.name] if p is None else world[p].inverted() @ world[b.name]
                else:
                    q = gripped[b.name]
                    world[b.name] = q if p is None else world[p] @ q
                t = rest_local_t[b.name]
                if b.name == hips_name:
                    d = gpos[src_hips] - src_rest_pos[src_hips]
                    base = rest[hips_name].to_translation()
                    t = Vector((base.x + d.x * k, base.y + d.y * k, base.z + d.z * k))
                row += [round(t.x, 5), round(t.y, 5), round(t.z, 5), round(q.x, 5), round(q.y, 5), round(q.z, 5), round(q.w, 5)]
            frames.append(row)
        clips.append({"name": clip["name"], "fps": clip["fps"], "looped": clip["looped"], "frames": frames})
    return clips, gripped, rest_local_t


# MARK: previews (always dressed)

def preview(v, basemesh):
    scene = bpy.context.scene
    # The preview shows the shirt's main colour and flat trousers; the real textures only exist in the export.
    def set_colour(ob, colour):
        for m in ob.data.materials:
            m.use_nodes = True
            nodes = m.node_tree.nodes
            p = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
            if p is None:
                p = nodes.new("ShaderNodeBsdfPrincipled")
                out = next(n for n in nodes if n.type == "OUTPUT_MATERIAL")
                m.node_tree.links.new(p.outputs[0], out.inputs[0])
            for link in list(p.inputs["Base Color"].links):
                m.node_tree.links.remove(link)
            p.inputs["Base Color"].default_value = (*colour, 1)
    for ob in basemesh.parent.children:
        if ob.name.endswith("shirt"):
            set_colour(ob, tuple((x / 255) ** 2.2 for x in v["camo"][1][1]))
        elif "worksuit" in ob.name:
            set_colour(ob, v["cloth"])
    for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue
    scene.render.resolution_x, scene.render.resolution_y = 640, 880
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.2, 0.2, 0.22, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
    lo, hi = measure(basemesh)
    top = hi
    def light(name, energy, loc):
        d = bpy.data.lights.new(name, "AREA")
        d.energy, d.size = energy, 3
        o = bpy.data.objects.new(name, d)
        o.location = loc
        bpy.context.collection.objects.link(o)
        o.rotation_euler = (Vector((0, 0, top * 0.6)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    light("Key", 420, (-2.2, -3, top * 1.1))
    light("Fill", 150, (2.6, -2.4, top * 0.7))
    light("Rim", 300, (0.5, 3, top * 1.2))
    for name, yaw, frac, dist, lens in (("front", -25, 0.5, 4.2, 50), ("back", 160, 0.55, 4.2, 50), ("face", -20, 0.93, 1.0, 85)):
        cam_data = bpy.data.cameras.new(name)
        cam_data.lens = lens
        cam = bpy.data.objects.new(name, cam_data)
        bpy.context.collection.objects.link(cam)
        a = math.radians(yaw)
        target = Vector((0, 0, top * frac))
        cam.location = target + Vector((math.sin(a) * dist, -math.cos(a) * dist, 0.05))
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.camera = cam
        scene.render.filepath = os.path.join(PREVIEW, f"{v['id']}_{name}.png")
        bpy.ops.render.render(write_still=True)


def main():
    with open(CLIP_SOURCE) as f:
        src = json.load(f)
    only = args[args.index("--only") + 1].split(",") if "--only" in args else None
    # The shared skeleton, from the reference body. It is never exported or shown.
    basemesh = build(REFERENCE)
    rig = basemesh.parent
    lo, hi = measure(basemesh)
    scale = TARGET_HEIGHT / (hi - lo)
    order = joint_order(rig)
    joint_index = {b.name: i for i, b in enumerate(order)}
    joint_names = [b.name for b in order]
    rest = {b.name: bone_rest(rig, b.name, scale, lo) for b in order}
    skeleton = None
    if not only:
        clips, gripped, rest_t = retarget(order, rest, src)
        if os.path.exists(UAL_SOURCE):
            with open(UAL_SOURCE) as f:
                more, _, _ = retarget(order, rest, json.load(f))
            clips += more
        skeleton = {
            "joints": [{
                "name": b.name[len(PREFIX):],
                "parent": joint_index[b.parent.name] if b.parent else -1,
                "invBind": [x for r in rest[b.name].inverted() for x in r],
                "bind": [x for r in rest[b.name] for x in r],
                "t": list(rest_t[b.name]),
                "q": [gripped[b.name].x, gripped[b.name].y, gripped[b.name].z, gripped[b.name].w],
            } for b in order],
            "clips": clips,
        }
    outfits = []
    for v in CHARACTERS:
        if v.get("hd") or (only and v["id"] not in only):
            continue
        basemesh = build(v)
        rig = basemesh.parent
        gear(v, basemesh)
        lo, hi = measure(basemesh)
        scale = TARGET_HEIGHT / (hi - lo)
        print(f"[soldier] {v['id']}: stands {hi - lo:.3f} m in Blender, scale {scale:.3f}, parts {sorted(o.name for o in rig.children)}")
        # Where this character's own joints sit against the shared skeleton's.
        own = {b.name: bone_rest(rig, b.name, scale, lo) for b in joint_order(rig)}
        offsets = {joint_index[n]: rest[n].to_translation() - own[n].to_translation() for n in own}
        worst = max(offsets.items(), key=lambda kv: kv[1].length)
        print(f"[conform] {v['id']}: largest joint move {worst[1].length * 100:.1f} cm at {joint_names[worst[0]]}")
        if not only:
            outfits.append(export_outfit(v, basemesh, joint_index, scale, lo, offsets))
        if PREVIEW:
            os.makedirs(PREVIEW, exist_ok=True)
            for ob in rig.children:
                for m in ob.modifiers:
                    if m.type == "ARMATURE":
                        m.show_viewport = True
            preview(v, basemesh)
    if only:
        print("[soldier] --only: previews only, nothing written to Assets/human")
        return
    path = os.path.join(OUT, "soldier.json")
    # What build_operator.py wrote stays: its outfits and their lighter versions.
    kept = []
    if os.path.exists(path):
        hd = {v["id"] for v in CHARACTERS if v.get("hd")}
        with open(path) as f:
            kept = [o for o in json.load(f).get("outfits", []) if o["id"] in hd or o.get("lodOf") in hd]
    skeleton["outfits"] = outfits + kept
    with open(path + ".new", "w") as f:
        json.dump(skeleton, f, separators=(",", ":"))
    for o in outfits:
        os.replace(os.path.join(OUT, f".{o['id']}.bin.new"), os.path.join(OUT, f"{o['id']}.bin"))
    os.replace(path + ".new", path)
    print(f"[soldier] wrote soldier.json {os.path.getsize(path) / 1e6:.1f} MB, {len(skeleton['joints'])} joints, {len(skeleton['clips'])} clips")


# Tools/blender/build_fp_arms.py imports this file for its building blocks without running it.
if __name__ == "__main__":
    main()
