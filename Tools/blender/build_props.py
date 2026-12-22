"""Turns the scanned prop models in Tools/raw/ into the game's props: furniture, kitchen, office and shop pieces, street
furniture, cover, industrial, rooftop, yard and waterfront props, and vehicles.

Run from the project root, after `python3 -I Tools/fetch_swap_assets.py` (and, for the CC BY models, the user's own
`Tools/fetch_sketchfab.py`):

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Tools/blender/build_props.py
    ... -- sofa_02 fire_hydrant      (only the named props)
    ... -- --sketchfab               (only what comes from Sketchfab)

For every prop it:
  * keeps the pieces of the source that make up the prop (a Poly Haven file often lays out parts and variants side by
    side), turns it so that its front faces +Z (the game's local v) with +Y up, scales it to real size in metres,
    stands it on y = 0 and centres it in x and z;
  * decimates it to three levels of detail kept in one glTF: mesh 0 (near, at most `lod0` triangles), mesh 1 (about a
    quarter) and mesh 2 (a few hundred, for far away). The scene shows mesh 0 only, so any glTF reader sees the prop;
    the game's prop renderer reads the other two by index;
  * bakes every material into three pictures at most `tex` pixels square, block compressed as KTX (BC1 colour, BC5
    normal, BC1 ambient occlusion / roughness / metalness), with any colour or roughness factors multiplied in;
  * writes Assets/models/<name>/<name>.gltf + .bin + textures/, and its entry in Assets/models/props.json (size,
    triangles per level, source, licence, author), which the city builder reads to fit props into the kits' spaces.

Sketchfab packs (vehicles, street packs, cover...) are taken apart automatically: each top-level object becomes a
prop, named by what it looks like (see `SKETCHFAB`). Whatever is missing is simply skipped: the game keeps its box
version of anything it has no model for.

Original work, dedicated to the public domain (CC0). The models it converts keep their own licences: see
Docs/credits/props.md.
"""
import json
import math
import os
import re
import shutil
import sys
import tempfile
import zipfile

import bpy
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "Tools"))
import bc_encode  # noqa: E402

RAW = os.environ.get("SLIPSTREAM_RAW") or os.path.join(ROOT, "Tools", "raw")
if not os.environ.get("SLIPSTREAM_RAW") and not os.path.isdir(os.path.join(RAW, "polyhaven")):
    # A worktree without the downloads uses the main checkout's.
    alt = os.path.join(os.path.dirname(ROOT), "..", "Slipstream", "Tools", "raw")
    for cand in [alt, os.path.expanduser("~/Xcode Projects/Slipstream/Tools/raw")]:
        if os.path.isdir(os.path.join(cand, "polyhaven")):
            RAW = os.path.abspath(cand)
            break
MODELS = os.path.join(ROOT, "Assets", "models")
MANIFEST = os.path.join(MODELS, "props.json")
# The props' pictures, shared: a source picture used by several props (a pole's three fittings, both hydrants) is
# stored once. Named by what went into them, so a rebuild rewrites the same files.
TEXTURES = os.path.join(MODELS, "prop_textures")


# ------------------------------------------------------------------------------------------------ the catalogue
def P(name, src=None, keep=None, drop=None, turn=0, scale=1.0, lod0=6000, tex=512, size=None, alpha=(), paint=(),
      cut=0.5, anchor=None, fit=(), note=""):
    """One prop. `keep`/`drop`: regexes on the source's object names. `turn`: quarter turns (counter-clockwise from
    above) to bring its front to +Z. `size`: scale it so its height is this (metres) instead of `scale`. `alpha`:
    material names (regex) drawn alpha-tested. `paint`: material names (regex) made grey so the game can paint them.
    `anchor`: the object (regex) whose middle is the model's origin in x and z, instead of the middle of its bounds
    (a pole's shaft, so the game can stand it where the box pole stood). `fit`: pieces of a kit laid out apart, put
    together before anything is kept (see `assemble`)."""
    return dict(name=name, src=src or name, keep=keep, drop=drop, turn=turn, scale=scale, lod0=lod0, tex=tex,
                size=size, alpha=alpha, paint=paint, cut=cut, anchor=anchor, fit=fit, note=note)


POLYHAVEN = [
    # Street
    P("street_lamp_02", tex=512, lod0=5000),
    P("fire_hydrant", keep=[r"^fire_hydrant$", r"^fire_hydrant_cap_0\d$", r"^fire_hydrant_chain$"], lod0=4000, tex=512),
    P("fire_hydrant_aged", src="fire_hydrant", keep=[r"_aged$"], lod0=4000, tex=512),
    # The kit is laid out exploded: legs 0.2 m out from the seat's ends, armrests 0.1 m above the legs, and the middle
    # support and crossbar 0.1 m below where they clamp. The seat, its back and back supports are already together.
    # One bench: a single leg at each end (the right one turned round, so its cradle holds the seat), an armrest on
    # each, and the support under the middle with the crossbar through the clamps of all three.
    P("street_bench", src="modular_street_seating",
      keep=[r"^legs_single$", r"^seat$", r"^seat_back$", r"^back_support_[lr]$", r"^arm_rest_01$",
            r"^suspended_support_01$", r"^crossbar$"],
      fit=[("legs_single", (-2.12, 0, 0)), ("legs_single", (-0.20, 0, 0), 1, True),
           ("arm_rest_01", (-2.12, 0.45, 0)), ("arm_rest_01", (-0.20, 0.45, 0), 0, True),
           ("suspended_support_01", (-1.16, 0.45, 0)), ("crossbar", (-1.16, 0.265, 0))],
      lod0=5000, tex=512, note="a bench assembled from the modular seating"),
    P("power_pole_a", src="modular_electricity_poles", keep=[r"^preset_01_"], lod0=6000, tex=1024, size=9.6,
      anchor=r"^preset_01_pole$"),
    P("power_pole_b", src="modular_electricity_poles", keep=[r"^preset_02_"], lod0=6000, tex=1024, size=9.6,
      anchor=r"^preset_02_pole$"),
    P("power_pole_c", src="modular_electricity_poles", keep=[r"^preset_03_"], lod0=6000, tex=1024, size=9.6,
      anchor=r"^preset_03_pole$"),
    P("manhole_cover", src="water_manhole_cover", lod0=800, tex=512),
    P("security_camera", src="security_camera_01", lod0=1500, tex=256),
    P("jersey_barrier", src="concrete_road_barrier_02", lod0=3000, tex=512),
    # Home
    P("sofa_02", lod0=3000, tex=1024),
    P("sofa_03", lod0=6000, tex=1024),
    P("ArmChair_01", lod0=4000, tex=1024),
    P("modern_arm_chair_01", lod0=5000, tex=1024),
    P("Ottoman_01", lod0=3000, tex=512),
    P("CoffeeTable_01", lod0=4000, tex=1024),
    P("modern_coffee_table_01", lod0=3000, tex=512),
    P("side_table_01", lod0=2000, tex=512),
    P("ClassicNightstand_01", lod0=2000, tex=512),
    P("wooden_bookshelf_worn", lod0=5000, tex=1024),
    P("drawer_cabinet", lod0=5000, tex=1024),
    P("modern_wooden_cabinet", lod0=5000, tex=1024),
    P("Television_01", lod0=1900, tex=512),
    P("television_02", lod0=2300, tex=512),
    P("modern_ceiling_lamp_01", lod0=3000, tex=256),
    P("desk_lamp_arm_01", lod0=3000, tex=256),
    P("vintage_day_bed", lod0=2700, tex=1024),
    # Kitchen, office, shop
    P("electric_stove", lod0=5000, tex=512),
    P("vintage_microwave", lod0=3000, tex=512, size=0.34),
    P("dining_table", lod0=1100, tex=1024),
    P("dining_chair_02", lod0=4000, tex=512),
    P("bar_chair_round_01", lod0=4000, tex=512),
    P("metal_stool_01", lod0=2500, tex=256),
    P("metal_office_desk", lod0=5000, tex=1024),
    P("classic_laptop", lod0=2500, tex=512),
    P("projector_screen", lod0=4000, tex=512),
    P("standing_chalkboard_01", lod0=2400, tex=512),
    P("CashRegister_01", lod0=3000, tex=512),
    P("steel_frame_shelves_01", lod0=4400, tex=1024, size=2.14),
    P("steel_frame_shelves_02", lod0=4400, tex=1024),
    P("steel_frame_shelves_03", lod0=6000, tex=1024),
    P("wooden_display_shelves_01", lod0=3200, tex=512, turn=3),
    P("boombox", lod0=2500, tex=256),
    # Industrial, yard, water
    P("metal_tool_chest", lod0=4000, tex=512),
    P("tool_cart", lod0=5000, tex=512),
    P("hand_truck", lod0=3000, tex=512),
    P("portable_generator", lod0=5000, tex=512),
    P("portable_welding_cart", lod0=5000, tex=512),
    P("old_drill_press", lod0=5000, tex=512),
    P("duct_rect_straight", src="modular_airduct_rectangular_01", keep=[r"_tripple_01$"], lod0=1500, tex=512),
    P("duct_rect_bend", src="modular_airduct_rectangular_01", keep=[r"_bend_01$"], lod0=1500, tex=512),
    P("duct_round_straight", src="modular_airduct_circular_01", keep=[r"^modular_airduct_circular_triple$"], lod0=600, tex=512),
    P("wooden_picnic_table", lod0=5000, tex=1024),
    P("outdoor_table_chair_set_01", lod0=5000, tex=512),
    P("planter_box_01", lod0=3000, tex=512),
    P("planter_box_02", lod0=3000, tex=512),
    P("planter_box_03", lod0=4000, tex=512),
    P("chainlink_panel", src="modular_chainlink_fence", keep=[r"^modular_chainlink_fence_double$"],
      lod0=4000, tex=1024, alpha=[r"wire"]),
    P("chainlink_post", src="modular_chainlink_fence", keep=[r"^modular_chainlink_fence_end_01$"], lod0=1200, tex=512),
    P("chainlink_gate", src="modular_chainlink_fence", keep=[r"^modular_chainlink_fence_door_"], lod0=5000, tex=1024, alpha=[r"wire"]),
    P("pier_section", src="modular_wooden_pier", keep=[r"_section_02$"], lod0=6000, tex=1024),
    P("pier_section_b", src="modular_wooden_pier", keep=[r"_section_03$"], lod0=6000, tex=1024),
    P("lifebuoy", lod0=2500, tex=512),
    P("life_jacket", lod0=2500, tex=512),
    P("ocean_buoy", lod0=4000, tex=512),
]

# Sketchfab packs: uid -> how to take them apart.
#   vehicles: a pack of vehicles laid out side by side (often round a turntable, each at its own angle). Each body is
#             one vehicle, with the loose wheels nearest it; it is turned so its length runs along +Z, nose first,
#             named veh_<kind>_<a, b...> by what its node is called, and its body paint (`paint`) made grey so the
#             game can paint it.
#   single:   one prop (`role`); `size` is its real length in metres, to find the pack's units.
#   pieces:   a pack of separate props; `take` maps prop names to the pack's node names (a regex: every node it
#             matches goes into that prop, e.g. a swing frame and its two seats), and `ref` is one node with its real
#             height in metres, which sets the scale for the whole pack. Nodes not taken are left out.
# Packs not listed (the kitchen, appliance and office interiors, and two street packs: a stylised diorama and an
# all-black low-poly set) are not converted.
SKETCHFAB = {
    "20f9af9b8a404d5cb022ac6fe87f21f5": dict(kind="vehicles", tex=1024, lod0=9000, paint=r"^body(_\d+)?$", letters="a"),
    "8ff2a13f30914932a70c7950cfa58465": dict(kind="vehicles", tex=1024, lod0=9000, paint=None, letters="p"),
    "772f4be391a245f699c54e6cf157c58d": dict(kind="single", role="shipping_container", size=6.06, tex=1024, lod0=3000,
                                             paint=r"^body$"),
    "989ea7f01b924859b3484ee27103e8d9": dict(kind="pieces", tex=1024, lod0=3000, ref=("6Y", 1.5),
                                             take={"dumpster_a": r"^4Y$", "dumpster_b": r"^6Y$"}),
    "ab21217481094e9a84f989e71fd56a59": dict(kind="single", role="hesco", size=1.1, tex=1024, lod0=2500),
    "e0b938c0c2e74eb794a49ebde2543977": dict(kind="single", role="pool_table", size=2.54, tex=1024, lod0=6000),
    "8ab650b3982243f8b661142de50f79c9": dict(kind="single", role="forklift", size=3.2, tex=1024, lod0=6000),
    "0bf1acaa6f1d4a9bb38cfc91fd115f9c": dict(kind="single", role="hvac_unit", size=1.6, tex=1024, lod0=4000),
    "f3eb47d02e2e4ab290e66752fa354b48": dict(kind="pieces", tex=512, lod0=3000, ref=("Hydrant", 0.9),
                                             take={"st_hydrant": r"^Hydrant$", "st_cone": r"^Cone$", "st_stop_sign": r"^stop$",
                                                   "st_yield_sign": r"^give_way$", "st_no_waiting_sign": r"^no_waiting$",
                                                   "st_warning_sign": r"^warning$", "st_concrete_barrier": r"^concrete_barrier$",
                                                   "st_plastic_barrier": r"^red_barrier$", "st_crowd_barrier": r"^metal_barrier1$",
                                                   "st_wheelie_bin": r"^Bin$", "st_traffic_barrel": r"^Barrel$"}),
    "53535fc3005741758c35a4b7227aaff5": dict(kind="pieces", tex=1024, lod0=4000, ref=("HVAC_UnitA", 1.76),
                                             take={"roof_hvac_a": r"^HVAC_UnitA$", "roof_cooling_tower": r"^HVAC_UnitB$",
                                                   "roof_exhaust_fan": r"^HVAC_Chimney$"}),
    "99f8e23e8d38459eb75a82d5092251af": dict(kind="pieces", tex=1024, lod0=4000, ref=("Charcoal_Grill", 1.0),
                                             take={"bbq_kettle": r"^Charcoal_Grill$", "bbq_cart": r"^Propane_Grill$"}),
    "fee40d7bf3e24de5b694d7aa3486066a": dict(kind="pieces", tex=1024, lod0=5000, ref=("Cylinder006", 2.26),
                                             take={"play_swings": r"^Cylinder00[678]$", "play_climber": r"^Circle002$",
                                                   "play_seesaw": r"^Group001$"}),
}

# Vehicle kinds from node names, in this order, with the game role each goes to (KitVehicles maps roles to kinds) and
# its usual length in metres (to find the pack's units).
VEHICLE_KINDS = [
    (r"police", "veh_police", 4.9), (r"taxi|cab\b", "veh_taxi", 4.7), (r"ambulan", "veh_ambulance", 6.5),
    (r"school", "veh_schoolbus", 10.5), (r"bus\b|citybus|coach", "veh_bus", 11.5), (r"garbage|refuse|trash", "veh_truck", 8.0),
    (r"fire", "veh_truck", 8.5), (r"tow", "veh_truck", 7.0), (r"post|mail", "veh_van", 5.3),
    (r"serv|utility", "veh_van", 5.3), (r"minivan|van\b", "veh_van", 5.0), (r"pick\s*up|pickup", "veh_pickup", 5.3),
    (r"suv|offroad|off-road|jeep", "veh_suv", 4.7), (r"hatch|compact", "veh_hatchback", 4.0),
    (r"sport", "veh_sports", 4.3), (r"coupe", "veh_sedan", 4.4), (r"wagon|estate", "veh_sedan", 4.7), (r"sedan|saloon|car\b", "veh_sedan", 4.6),
]

# Vehicles that come out facing backwards (the front is found from where the red tail lamps are, which is checked by
# eye in `--prop-shots`), by node name: True turns them round.
VEHICLE_FLIP = {"citybus": True, "postvan": True, "rdservtruck": True, "police_sedan": True}


def vehicle_kind(name):
    n = name.lower().replace("_", " ")
    for rx, role, length in VEHICLE_KINDS:
        if re.search(rx, n):
            return role, length
    return None, None


# ------------------------------------------------------------------------------------------------ helpers
def log(*a):
    print("[props]", *a, flush=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_gltf(path):
    bpy.ops.import_scene.gltf(filepath=path)


def base(name):
    return re.sub(r"\.\d{3}$", "", name)


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def assemble(fit):
    """Puts a kit's pieces where they belong. Each entry is (name, (x, y, z)[, half turns[, copy]]): the source object
    called `name` is moved to (x, y, z) in the source file's own axes (glTF, Y up, metres) and turned that many half
    turns about the up axis; with `copy`, a copy of it is placed there instead and the original stays."""
    originals = {base(o.name): o for o in mesh_objects()}
    for entry in fit:
        name, at = entry[0], entry[1]
        half = entry[2] if len(entry) > 2 else 0
        o = originals.get(name)
        if o is None:
            log(f"  fit: no object {name}")
            continue
        if len(entry) > 3 and entry[3]:
            o = o.copy()
            bpy.context.scene.collection.objects.link(o)
        o.location = (at[0], -at[2], at[1])
        o.rotation_mode = "XYZ"
        o.rotation_euler = (o.rotation_euler[0], o.rotation_euler[1], o.rotation_euler[2] + half * math.pi)
    bpy.context.view_layer.update()


def keep_objects(keep, drop):
    objs = []
    for o in mesh_objects():
        n = base(o.name)
        names = [n, base(o.data.name)] + ([base(o.parent.name)] if o.parent else [])
        if keep and not any(re.search(k, x) for k in keep for x in names):
            continue
        if drop and any(re.search(d, x) for d in drop for x in names):
            continue
        objs.append(o)
    return objs


def world_arrays(objs, src_materials):
    """Every triangle of `objs` in world space (Blender Z-up), split by source material index.
    Returns {mat_index: (positions (n,3), normals (n,3), uvs (n,2))} with n a multiple of 3."""
    deps = bpy.context.evaluated_depsgraph_get()
    out = {}
    for o in objs:
        ev = o.evaluated_get(deps)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        if nt == 0:
            ev.to_mesh_clear()
            continue
        M = np.array(o.matrix_world, dtype=np.float64)
        N = np.linalg.inv(M[:3, :3]).T
        co = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        tri_loops = np.zeros(nt * 3, np.int32)
        me.loop_triangles.foreach_get("loops", tri_loops)
        tri_mat = np.zeros(nt, np.int32)
        me.loop_triangles.foreach_get("material_index", tri_mat)
        loop_vert = np.zeros(len(me.loops), np.int32)
        me.loops.foreach_get("vertex_index", loop_vert)
        nrm = np.zeros(len(me.loops) * 3, np.float32)
        me.corner_normals.foreach_get("vector", nrm)
        nrm = nrm.reshape(-1, 3)
        uv = np.zeros((len(me.loops), 2), np.float32)
        if me.uv_layers.active:
            flat = np.zeros(len(me.loops) * 2, np.float32)
            me.uv_layers.active.data.foreach_get("uv", flat)
            uv = flat.reshape(-1, 2)
        p = co[loop_vert[tri_loops]]
        p = (np.c_[p, np.ones(len(p))] @ M.T)[:, :3]
        n = nrm[tri_loops] @ N.T
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        t = uv[tri_loops]
        mats = tri_mat.repeat(3)
        for mi in np.unique(tri_mat):
            slot = o.material_slots[mi].material if mi < len(o.material_slots) else None
            key = material_index(slot.name if slot else "", src_materials)
            sel = mats == mi
            prev = out.get(key)
            arr = (p[sel], n[sel], t[sel])
            out[key] = arr if prev is None else tuple(np.concatenate([a, b]) for a, b in zip(prev, arr))
        ev.to_mesh_clear()
    return out


def material_index(name, src_materials):
    b = base(name)
    for i, m in enumerate(src_materials):
        if m.get("name") == name:
            return i
    for i, m in enumerate(src_materials):
        if m.get("name") == b:
            return i
    return 0 if src_materials else -1


def texture_transform(info):
    t = (info or {}).get("extensions", {}).get("KHR_texture_transform")
    if not t:
        return None
    ox, oy = t.get("offset", [0, 0])
    r = t.get("rotation", 0)
    sx, sy = t.get("scale", [1, 1])
    T = np.array([[1, 0, ox], [0, 1, oy], [0, 0, 1]], np.float64)
    R = np.array([[math.cos(r), math.sin(r), 0], [-math.sin(r), math.cos(r), 0], [0, 0, 1]], np.float64)
    S = np.array([[sx, 0, 0], [0, sy, 0], [0, 0, 1]], np.float64)
    return T @ R @ S


# ------------------------------------------------------------------------------------------------ textures
def read_image(path):
    """(h, w, 4) float32 0..1, top row first, as stored (no colour conversion)."""
    try:
        import OpenImageIO as oiio
        buf = oiio.ImageBuf(path)
        px = buf.get_pixels(oiio.FLOAT)
        if px is not None and px.size:
            a = np.asarray(px, np.float32)
            if a.ndim == 2:
                a = a[:, :, None]
            if a.shape[2] == 1:
                a = np.repeat(a, 3, 2)
            if a.shape[2] == 2:
                a = np.concatenate([a, np.zeros_like(a[:, :, :1]), np.ones_like(a[:, :, :1])], 2)
            if a.shape[2] == 3:
                a = np.concatenate([a, np.ones_like(a[:, :, :1])], 2)
            return a[:, :, :4]
    except Exception as e:  # noqa: BLE001
        log("  oiio failed on", os.path.basename(path), e)
    img = bpy.data.images.load(path, check_existing=False)
    img.colorspace_settings.name = "Non-Color"
    w, h = img.size
    a = np.zeros(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(h, w, 4)[::-1]


def fit_size(a, size):
    """Resized to `size` square (a power of two), box filtered down, nearest up."""
    h, w = a.shape[:2]
    if h == size and w == size:
        return a
    ys = (np.arange(size) + 0.5) * h / size
    xs = (np.arange(size) + 0.5) * w / size
    if h >= size and w >= size and h % size == 0 and w % size == 0:
        fy, fx = h // size, w // size
        return a.reshape(size, fy, size, fx, a.shape[2]).mean((1, 3))
    # General case: bilinear on a box-prefiltered image.
    fy, fx = max(1, h // size), max(1, w // size)
    if fy > 1 or fx > 1:
        hh, ww = (h // fy) * fy, (w // fx) * fx
        a = a[:hh, :ww].reshape(hh // fy, fy, ww // fx, fx, a.shape[2]).mean((1, 3))
        h, w = a.shape[:2]
        ys = (np.arange(size) + 0.5) * h / size
        xs = (np.arange(size) + 0.5) * w / size
    y = np.clip(ys - 0.5, 0, h - 1)
    x = np.clip(xs - 0.5, 0, w - 1)
    y0, x0 = np.floor(y).astype(int), np.floor(x).astype(int)
    y1, x1 = np.minimum(y0 + 1, h - 1), np.minimum(x0 + 1, w - 1)
    wy, wx = (y - y0)[:, None, None], (x - x0)[None, :, None]
    return (a[y0][:, x0] * (1 - wy) * (1 - wx) + a[y0][:, x1] * (1 - wy) * wx + a[y1][:, x0] * wy * (1 - wx) + a[y1][:, x1] * wy * wx)


def pot(n, cap):
    p = 4
    while p < n and p < cap:
        p *= 2
    return p


def u8(a):
    return np.clip(np.rint(a * 255), 0, 255).astype(np.uint8)


class TextureBaker:
    """Bakes a source material into the game's three pictures. Colour at up to `cap` pixels, the normal and the
    occlusion/roughness/metalness pictures at half that (they matter less, and cost more per pixel)."""

    def __init__(self, src_dir, gltf, cap):
        self.src_dir, self.gltf, self.cap = src_dir, gltf, cap
        self.cache = {}

    def out(self, parts, kind, write):
        """`write(path)` makes the picture unless one made from the same inputs is already there."""
        import hashlib
        stem = re.sub(r"_(diff|nor_gl|nor|arm|rough|metal|ao|1k|2k|4k)\b", "", os.path.splitext(os.path.basename(parts[0] or "flat"))[0])
        stem = re.sub(r"[^A-Za-z0-9_]+", "_", stem)[:40]
        h = hashlib.sha1(repr(parts).encode()).hexdigest()[:8]
        name = f"{stem}_{kind}_{h}.ktx"
        os.makedirs(TEXTURES, exist_ok=True)
        path = os.path.join(TEXTURES, name)
        if path not in Baked:
            write(path)
            Baked.add(path)
        return "../prop_textures/" + name

    def image_path(self, tex_index):
        texs = self.gltf.get("textures", [])
        if tex_index is None or tex_index >= len(texs):
            return None
        src = texs[tex_index].get("source")
        if src is None:
            for ext in texs[tex_index].get("extensions", {}).values():
                src = ext.get("source", src)
        imgs = self.gltf.get("images", [])
        if src is None or src >= len(imgs) or "uri" not in imgs[src]:
            return None
        from urllib.parse import unquote
        p = os.path.join(self.src_dir, unquote(imgs[src]["uri"]))
        return p if os.path.exists(p) else None

    def load(self, path):
        if path not in self.cache:
            self.cache[path] = read_image(path)
        return self.cache[path]

    def bake(self, mi, alpha, paint):
        """Writes the three pictures of source material `mi`; returns their file names (relative)."""
        mats = self.gltf.get("materials", [])
        m = mats[mi] if 0 <= mi < len(mats) else {}
        pbr = m.get("pbrMetallicRoughness", {})
        factor = np.array(pbr.get("baseColorFactor", [1, 1, 1, 1]), np.float32)
        files = {}
        # Colour.
        p = self.image_path((pbr.get("baseColorTexture") or {}).get("index"))
        size = pot(max(self.load(p).shape[:2]), self.cap) if p else 4
        if p:
            c = fit_size(self.load(p), size) * factor
        else:
            c = np.ones((4, 4, 4), np.float32) * factor
        if paint:
            lum = (c[:, :, :3] * [0.3, 0.59, 0.11]).sum(-1, keepdims=True)
            c[:, :, :3] = np.clip(lum / max(float(lum.mean()), 1e-3) * 0.82, 0, 1)
        if not alpha:
            c[:, :, 3] = 1
        elif c[:, :, 3].min() > 0.99:
            # The opacity was folded into a JPEG's black: take it back from the brightness.
            lum = (c[:, :, :3] * [0.3, 0.59, 0.11]).sum(-1)
            c[:, :, 3] = np.clip((lum - 0.035) / 0.05, 0, 1)
        files["albedo"] = self.out((p, factor.tolist(), size, alpha, paint), "paint" if paint else "d",
                                   lambda path: bc_encode.write_ktx(path, u8(c), "bc3_srgb" if alpha else "bc1_srgb"))
        half = max(256, self.cap // 2)
        # Normal (BC5: x and y; the shader rebuilds z).
        p = self.image_path((m.get("normalTexture") or {}).get("index"))
        if p:
            nsize = pot(max(self.load(p).shape[:2]), half)
            files["normal"] = self.out((p, nsize), "n", lambda path: bc_encode.write_ktx(path, u8(fit_size(self.load(p), nsize)), "bc5"))
        # Occlusion, roughness, metalness.
        rough_f = float(pbr.get("roughnessFactor", 1.0))
        metal_f = float(pbr.get("metallicFactor", 1.0))
        mr_idx = (pbr.get("metallicRoughnessTexture") or {}).get("index")
        oc_idx = (m.get("occlusionTexture") or {}).get("index")
        mr_p = self.image_path(mr_idx)
        oc_p = self.image_path(oc_idx)
        if mr_p or oc_p:
            ref = self.load(mr_p or oc_p)
            size = pot(max(ref.shape[:2]), half)
            arm = np.ones((size, size, 4), np.float32)
            if mr_p:
                mr = fit_size(self.load(mr_p), size)
                arm[:, :, 1] = mr[:, :, 1] * rough_f
                arm[:, :, 2] = mr[:, :, 2] * metal_f
                # Poly Haven packs ambient occlusion in the red of its "arm" pictures.
                if oc_p == mr_p or "_arm" in os.path.basename(mr_p):
                    arm[:, :, 0] = mr[:, :, 0]
            else:
                arm[:, :, 1] = rough_f
                arm[:, :, 2] = metal_f
            if oc_p and oc_p != mr_p:
                arm[:, :, 0] = fit_size(self.load(oc_p), size)[:, :, 0]
        else:
            arm = np.ones((4, 4, 4), np.float32)
            arm[:, :, 1] = rough_f if "roughnessFactor" in pbr else 0.6
            arm[:, :, 2] = metal_f if "metallicFactor" in pbr else 0.0
        files["arm"] = self.out((mr_p, oc_p, rough_f, metal_f, arm.shape[0], "arm2"), "arm",
                                lambda path: bc_encode.write_ktx(path, u8(arm), "bc1"))
        return files


Baked = set()


# ------------------------------------------------------------------------------------------------ meshes
def gather(objs, src_materials):
    """The kept objects as one set of triangles per source material, in glTF axes (Y up)."""
    parts = world_arrays(objs, src_materials)
    out = {}
    for k, (p, n, t) in parts.items():
        out[k] = (np.c_[p[:, 0], p[:, 2], -p[:, 1]].astype(np.float64), np.c_[n[:, 0], n[:, 2], -n[:, 1]], t)
    return out


def decimated_parts(objs, src_materials, ratio, delimit):
    """Like `gather`, through a collapse decimation at `ratio`."""
    mods = []
    for o in objs:
        m = o.modifiers.new("lod", "DECIMATE")
        m.decimate_type = "COLLAPSE"
        m.ratio = max(0.002, min(1.0, ratio))
        m.use_collapse_triangulate = True
        m.delimit = delimit
        mods.append((o, m))
    bpy.context.view_layer.update()
    parts = gather(objs, src_materials)
    for o, m in mods:
        o.modifiers.remove(m)
    return parts


def tri_count(parts):
    return sum(len(p[0]) // 3 for p in parts.values())


def lod_parts(objs, src_materials, target):
    """Decimates toward `target` triangles; a few tries, keeping UV seams and materials while it can."""
    full = gather(objs, src_materials)
    n = tri_count(full)
    if n <= target:
        return full
    ratio = target / n
    best = None
    for attempt in range(4):
        delimit = {"MATERIAL", "UV"} if attempt < 2 else {"MATERIAL"}
        parts = decimated_parts(objs, src_materials, ratio, delimit)
        got = tri_count(parts)
        best = parts
        if got <= target * 1.15:
            break
        ratio *= target / max(got, 1) * 0.95
    return best


def transform_parts(parts, turn, scale, shift=None, yaw=0.0):
    """Turned `turn` quarter turns and `yaw` radians about the up axis (z toward x), scaled, and stood on y = 0
    centred in x and z (or moved by `shift`)."""
    c, s = math.cos(turn * math.pi / 2 + yaw), math.sin(turn * math.pi / 2 + yaw)
    R = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    out = {}
    for k, (p, n, t) in parts.items():
        out[k] = ((p @ R.T) * scale, n @ R.T, t)
    if shift is None:
        allp = np.concatenate([v[0] for v in out.values()])
        lo, hi = allp.min(0), allp.max(0)
        shift = np.array([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])
    for k in out:
        p, n, t = out[k]
        out[k] = (p + shift, n, t)
    return out, shift


def weld(p, n, t):
    """Shared vertices for identical (position, normal, uv) corners."""
    key = np.round(np.c_[p * 2000, n * 100, t * 4000]).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return p[first], n[first], t[first], inv.reshape(-1).astype(np.uint32)


# ------------------------------------------------------------------------------------------------ writing
class Writer:
    def __init__(self):
        self.bin = bytearray()
        self.views, self.accessors = [], []

    def add(self, arr, comp, typ, target, minmax=False):
        data = np.ascontiguousarray(arr).tobytes()
        while len(self.bin) % 4:
            self.bin.append(0)
        self.views.append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": len(data), "target": target})
        self.bin.extend(data)
        acc = {"bufferView": len(self.views) - 1, "componentType": comp, "count": len(arr), "type": typ}
        if minmax:
            acc["min"] = [float(x) for x in arr.min(0)]
            acc["max"] = [float(x) for x in arr.max(0)]
        self.accessors.append(acc)
        return len(self.accessors) - 1


def write_prop(name, lods, mat_files, alpha_mats, meta):
    """lods: [parts...] (each {mat: (p, n, t)}); mat_files: {mat: {albedo, normal?, arm}}."""
    d = os.path.join(MODELS, name)
    w = Writer()
    meshes = []
    mat_order = sorted({k for parts in lods for k in parts})
    mat_slot = {k: i for i, k in enumerate(mat_order)}
    for parts in lods:
        prims = []
        for k in mat_order:
            if k not in parts:
                continue
            p, n, t = parts[k]
            if len(p) == 0:
                continue
            vp, vn, vt, idx = weld(p.astype(np.float32), n.astype(np.float32), t.astype(np.float32))
            prims.append({
                "attributes": {
                    "POSITION": w.add(vp.astype(np.float32), 5126, "VEC3", 34962, True),
                    "NORMAL": w.add(vn.astype(np.float32), 5126, "VEC3", 34962),
                    "TEXCOORD_0": w.add(vt.astype(np.float32), 5126, "VEC2", 34962),
                },
                "indices": w.add(idx, 5125, "SCALAR", 34963),
                "material": mat_slot[k],
            })
        meshes.append({"name": f"{name}_lod{len(meshes)}", "primitives": prims})
    images, textures, materials = [], [], []

    def tex(file):
        images.append({"uri": file})
        textures.append({"source": len(images) - 1})
        return len(textures) - 1

    for k in mat_order:
        f = mat_files[k]
        m = {"name": f"{name}_{mat_slot[k]}", "pbrMetallicRoughness": {
            "baseColorTexture": {"index": tex(f["albedo"])}, "metallicRoughnessTexture": {"index": tex(f["arm"])},
            "metallicFactor": 1.0, "roughnessFactor": 1.0}}
        if "normal" in f:
            m["normalTexture"] = {"index": tex(f["normal"])}
        if k in alpha_mats:
            m["alphaMode"] = "MASK"
            m["alphaCutoff"] = 0.5
            m["doubleSided"] = True
        materials.append(m)
    gltf = {
        "asset": {"version": "2.0", "generator": "Slipstream build_props.py"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": name, "mesh": 0}],
        "meshes": meshes, "materials": materials, "images": images, "textures": textures,
        "buffers": [{"uri": name + ".bin", "byteLength": len(w.bin)}],
        "bufferViews": w.views, "accessors": w.accessors,
        "extras": meta,
    }
    with open(os.path.join(d, name + ".gltf"), "w") as f:
        json.dump(gltf, f, indent=1)
    with open(os.path.join(d, name + ".bin"), "wb") as f:
        f.write(w.bin)


def vehicle_yaw(name, spec, full, src_materials, gj, src_dir, fix_uv):
    """The turn that puts a vehicle's length along +Z, nose first. The length is the long axis of its footprint; the
    nose is the end without red lamps: the lamps' pictures are sampled where each lamp face sits."""
    allp = np.concatenate([v[0] for v in full.values()])
    xz = allp[:, [0, 2]]
    c = (xz.min(0) + xz.max(0)) / 2
    d = xz - c
    w, v = np.linalg.eigh(d.T @ d)
    axis = v[:, np.argmax(w)]
    proj = d @ axis
    half = max(abs(proj).max(), 1e-6)
    tb = TextureBaker(src_dir, gj, 512)
    red = {+1: [], -1: []}
    for k, (p, n, t) in fix_uv(full).items():
        m = src_materials[k] if 0 <= k < len(src_materials) else {}
        mname = m.get("name", "").lower()
        if not re.search(r"optic|light|lamp|tex", mname):
            continue
        path = tb.image_path(((m.get("pbrMetallicRoughness") or {}).get("baseColorTexture") or {}).get("index"))
        if not path:
            continue
        img = tb.load(path)
        h, wd = img.shape[:2]
        px = img[np.clip((t[:, 1] % 1.0) * h, 0, h - 1).astype(int), np.clip((t[:, 0] % 1.0) * wd, 0, wd - 1).astype(int)]
        r = px[:, 0] - np.maximum(px[:, 1], px[:, 2])
        # Lamp-coloured: clearly red (tail lamps) faces at either end, low down (not a roof light bar).
        pj = (p[:, [0, 2]] - c) @ axis
        low = p[:, 1] < allp[:, 1].min() + (allp[:, 1].max() - allp[:, 1].min()) * 0.7
        for sgn in (+1, -1):
            sel = (pj * sgn > half * 0.7) & low
            if sel.any():
                red[sgn].append(np.clip(r[sel], 0, 1))
    score = {sgn: (np.concatenate(red[sgn]).mean() if red[sgn] else 0.0) for sgn in red}
    if abs(score[+1] - score[-1]) > 0.02:
        front = +1 if score[+1] < score[-1] else -1
        how = f"tail lamps at the {'-' if front > 0 else '+'} end ({score[+1]:.2f} / {score[-1]:.2f})"
    else:
        front, how = +1, f"no red lamps told ({score[+1]:.2f} / {score[-1]:.2f}): as it came"
    if VEHICLE_FLIP.get(spec.get("piece", ""), False):
        front, how = -front, how + ", turned round by hand"
    dx, dz = axis * front
    log(f"  {name}: front by {how}")
    return math.atan2(-dx, dz)


def build(spec, src_gltf, credit, objs=None):
    """Builds one prop from the current Blender scene (already imported from `src_gltf`)."""
    name = spec["name"]
    with open(src_gltf) as f:
        gj = json.load(f)
    src_materials = gj.get("materials", [])
    if objs is None:
        objs = keep_objects(spec.get("keep"), spec.get("drop"))
    if not objs:
        log(f"  {name}: nothing kept, skipped")
        return None
    # Scale: given, or to a height.
    full = gather(objs, src_materials)
    if not full:
        log(f"  {name}: no triangles, skipped")
        return None
    allp = np.concatenate([v[0] for v in full.values()])
    height = float(allp[:, 1].max() - allp[:, 1].min())
    scale = spec["scale"]
    if spec.get("size"):
        scale = spec["size"] / max(height, 1e-6)
    # Texture transforms baked into the coordinates (glTF's v runs down from the top).
    def fix_uv(parts):
        out = {}
        for k, (p, n, t) in parts.items():
            t = np.c_[t[:, 0], 1 - t[:, 1]]
            m = src_materials[k] if 0 <= k < len(src_materials) else {}
            T = texture_transform((m.get("pbrMetallicRoughness") or {}).get("baseColorTexture"))
            if T is not None:
                t = (np.c_[t, np.ones(len(t))] @ T.T)[:, :2]
            out[k] = (p, n, t.astype(np.float32))
        return out

    if spec.get("vehicle"):
        spec = dict(spec, yaw=vehicle_yaw(name, spec, full, src_materials, gj, os.path.dirname(src_gltf), fix_uv))
    shift = None
    if spec.get("anchor"):
        a_objs = [o for o in objs if re.search(spec["anchor"], base(o.name))]
        if a_objs:
            ap, _ = transform_parts(gather(a_objs, src_materials), spec["turn"], scale, np.zeros(3), spec.get("yaw", 0.0))
            allp_t, _ = transform_parts(full, spec["turn"], scale, np.zeros(3), spec.get("yaw", 0.0))
            pa = np.concatenate([v[0] for v in ap.values()])
            pt = np.concatenate([v[0] for v in allp_t.values()])
            lo, hi = pa.min(0), pa.max(0)
            shift = np.array([-(lo[0] + hi[0]) / 2, -pt[:, 1].min(), -(lo[2] + hi[2]) / 2])
    n0 = tri_count(full)
    targets = [spec["lod0"], max(240, spec["lod0"] // 4), max(90, min(400, spec["lod0"] // 14))]
    lods = []
    for i, tgt in enumerate(targets):
        tgt = min(tgt, n0 if i == 0 else tri_count(lods[-1]) - 1)
        parts = full if (i == 0 and n0 <= tgt) else lod_parts(objs, src_materials, max(tgt, 12))
        parts, shift = transform_parts(fix_uv(parts), spec["turn"], scale, shift, spec.get("yaw", 0.0))
        lods.append(parts)
    # Pictures.
    out_dir = os.path.join(MODELS, name)
    if os.path.isdir(out_dir):
        shutil.rmtree(out_dir)
    os.makedirs(out_dir)
    baker = TextureBaker(os.path.dirname(src_gltf), gj, spec["tex"])
    mat_files, alpha_mats = {}, set()
    for k in sorted(lods[0]):
        mname = src_materials[k].get("name", "") if 0 <= k < len(src_materials) else ""
        alpha = any(re.search(a, mname) for a in spec.get("alpha", ()))
        paint = any(re.search(a, mname, re.I) for a in spec.get("paint", ()))
        if alpha:
            alpha_mats.add(k)
        mat_files[k] = baker.bake(k, alpha, paint)
    allp = np.concatenate([v[0] for v in lods[0].values()])
    size = (allp.max(0) - allp.min(0)).tolist()
    lo0 = allp.min(0)
    meta = {"size": [round(x, 4) for x in size], "offset": [round(float(lo0[0] + size[0] / 2), 4), round(float(lo0[2] + size[2] / 2), 4)],
            "lods": [tri_count(l) for l in lods], "source": credit,
            "paint": any(any(re.search(a, (src_materials[k].get("name", "") if 0 <= k < len(src_materials) else ""), re.I)
                             for a in spec.get("paint", ())) for k in lods[0])}
    write_prop(name, lods, mat_files, alpha_mats, meta)
    log(f"  {name}: {n0} -> {meta['lods']} triangles, {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
    return meta


# ------------------------------------------------------------------------------------------------ Sketchfab
def extract_zip(uid):
    z = os.path.join(RAW, "sketchfab", uid + ".zip")
    if not os.path.exists(z):
        return None
    d = os.path.join(tempfile.gettempdir(), "slipstream_props_" + uid)
    if os.path.isdir(d) and os.path.getmtime(d) < os.path.getmtime(z):
        shutil.rmtree(d)  # a newer download: unpack it again
    if not os.path.isdir(d):
        os.makedirs(d)
        with zipfile.ZipFile(z) as zf:
            for info in zf.infolist():
                target = os.path.realpath(os.path.join(d, info.filename))
                if not target.startswith(os.path.realpath(d) + os.sep):
                    continue  # nothing outside the folder
                zf.extract(info, d)
    for root, _, files in os.walk(d):
        for f in files:
            if f.endswith(".gltf") or f.endswith(".glb"):
                return os.path.join(root, f)
    return None


def meshes_under(o):
    out = [o] if o.type == "MESH" else []
    for c in o.children:
        out += meshes_under(c)
    return out


def pack_groups():
    """The pieces of a pack: the children of the node where the pack branches out (under the importer's chain of
    single wrappers), each with the meshes beneath it. A flat disc or plane under everything (a turntable, a ground
    plate) and anything outside the pack's own tree (an environment sphere) are left out."""
    roots = [o for o in bpy.context.scene.objects if o.parent is None and meshes_under(o)]
    node = max(roots, key=lambda o: len(meshes_under(o)))
    while True:
        kids = [c for c in node.children if meshes_under(c)]
        if len(kids) == 1 and node.type != "MESH":
            node = kids[0]
            continue
        break
    groups = [(base(c.name), meshes_under(c)) for c in sorted(kids, key=lambda c: c.name)] or [(base(node.name), meshes_under(node))]
    out = []
    for gname, objs in groups:
        lo, hi = bounds_of(objs)
        size = hi - lo
        if size[2] < 0.03 * max(size[0], size[1]) and max(size[0], size[1]) > 1.0:
            log(f"  leaving out {gname}: flat ({size[0]:.1f} x {size[1]:.1f} x {size[2]:.2f})")
            continue
        out.append((gname, objs))
    return out


def bounds_of(objs):
    deps = bpy.context.evaluated_depsgraph_get()
    lo, hi = np.full(3, 1e18), np.full(3, -1e18)
    for o in objs:
        for c in o.evaluated_get(deps).bound_box:
            w = np.array(o.matrix_world @ __import__("mathutils").Vector(c))
            lo, hi = np.minimum(lo, w), np.maximum(hi, w)
    return lo, hi


def sketchfab_credit(uid):
    p = os.path.join(RAW, "sketchfab", uid + ".json")
    if os.path.exists(p):
        with open(p) as f:
            j = json.load(f)
        lic = j.get("license") or "CC BY 4.0"
        if re.fullmatch(r"(?i)\s*(cc\s*)?(attribution|by)(\s*4\.0)?\s*", lic):
            lic = "CC BY 4.0"
        elif re.search(r"(?i)cc0|public domain", lic):
            lic = "CC0"
        return {"site": "Sketchfab", "uid": uid, "title": j.get("name"), "author": j.get("author"),
                "url": j.get("url"), "license": lic}
    return {"site": "Sketchfab", "uid": uid, "license": "CC BY 4.0"}


def footprint_length(objs):
    """Length of the objects along the long axis of their footprint (they may stand at any angle)."""
    deps = bpy.context.evaluated_depsgraph_get()
    pts = []
    for o in objs:
        if o.type != "MESH":
            continue
        me = o.evaluated_get(deps).to_mesh()
        co = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", co)
        M = np.array(o.matrix_world)
        pts.append((np.c_[co.reshape(-1, 3), np.ones(len(co) // 3)] @ M.T)[:, :2])
        o.evaluated_get(deps).to_mesh_clear()
    if not pts:
        return 0.0
    xy = np.concatenate(pts)
    d = xy - xy.mean(0)
    w, v = np.linalg.eigh(d.T @ d)
    pj = d @ v[:, np.argmax(w)]
    return float(pj.max() - pj.min())


def snap_units(natural, expected):
    """The scale that brings a pack to metres: a power of ten (centimetres, millimetres, inches-ish exports land on
    one) when that comes within a third of what the thing should measure, else the exact ratio."""
    if natural <= 0:
        return 1.0
    want = expected / natural
    p = 10.0 ** round(math.log10(want))
    return p if max(p / want, want / p) < 1.34 else want


def build_sketchfab(uid, cfg, manifest):
    path = extract_zip(uid)
    if not path:
        log(f"sketchfab {uid}: not downloaded, skipped")
        return
    reset()
    import_gltf(path)
    credit = sketchfab_credit(uid)
    groups = pack_groups()
    log(f"sketchfab {uid} ({credit.get('title')}): {len(groups)} pieces")
    # Whatever an earlier run made from this pack goes: names may differ now.
    for n in [n for n, m in manifest.items() if (m.get("source") or {}).get("uid") == uid]:
        manifest.pop(n)
        shutil.rmtree(os.path.join(MODELS, n), ignore_errors=True)

    def make(name, objs, scale, **extra):
        spec = P(name, lod0=cfg["lod0"], tex=cfg["tex"], scale=scale)
        spec.update(extra)
        meta = build(spec, path, credit, objs)
        if meta:
            meta["piece"] = extra.get("piece", name)
            manifest[name] = meta

    if cfg["kind"] == "single":
        objs = [o for g in groups for o in g[1]]
        lo, hi = bounds_of(objs)
        make(cfg["role"], objs, snap_units(float(max(hi[0] - lo[0], hi[1] - lo[1])), cfg["size"]),
             paint=[cfg["paint"]] if cfg.get("paint") else [])
        return

    if cfg["kind"] == "pieces":
        by = dict(groups)
        ref_name, ref_h = cfg["ref"]
        ref = by.get(ref_name)
        if not ref:
            log(f"  no {ref_name} to measure the pack by: skipped")
            return
        lo, hi = bounds_of(ref)
        scale = snap_units(float(hi[2] - lo[2]), ref_h)
        taken = {name: [o for g, os_ in groups if re.search(rx, g) for o in os_ if o.type == "MESH"] for name, rx in cfg["take"].items()}
        taken = {k: v for k, v in taken.items() if v}
        if len(taken) > 1:
            # A part filed under the wrong node (one grill's wheels under the other) goes to the prop it stands in:
            # the nearest middle of each prop's parts.
            def mid(o):
                lo, hi = bounds_of([o])
                return (lo + hi) / 2
            core = {k: np.median(np.array([mid(o) for o in v]), axis=0) for k, v in taken.items()}
            fixed = {k: [] for k in taken}
            for v in taken.values():
                for o in v:
                    c = mid(o)
                    fixed[min(core, key=lambda k: float(np.linalg.norm((core[k] - c)[:2])))].append(o)
            taken = fixed
        for name, objs in taken.items():
            if objs:
                make(name, objs, scale, piece=cfg["take"][name])
        return

    # Vehicles: bodies and the loose wheels beside them.
    wheels = [(g, o) for g, o in groups if re.match(r"(?i)wheel", g)]
    bodies = [(g, list(o)) for g, o in groups if not re.match(r"(?i)wheel", g)]
    if not bodies:
        return
    boxes = [bounds_of(o) for _, o in bodies]
    for g, objs in wheels:
        lo, hi = bounds_of(objs)
        c = (lo + hi) / 2

        def gap(b):
            blo, bhi = b
            return float(np.linalg.norm(np.maximum(np.maximum(blo[:2] - c[:2], c[:2] - bhi[:2]), 0)) +
                         0.001 * np.linalg.norm(c[:2] - (blo[:2] + bhi[:2]) / 2))
        i = min(range(len(bodies)), key=lambda j: gap(boxes[j]))
        bodies[i][1].extend(objs)
    # Units, from how long the vehicles are against how long their kinds usually are.
    ratios = []
    named = []
    for (g, objs), (lo, hi) in zip(bodies, boxes):
        role, length = vehicle_kind(g)
        if not role:
            log(f"  {g}: not a vehicle kind the game knows, left out")
            continue
        named.append((g, objs, role))
        natural = footprint_length(objs)  # the length, at whatever angle it stands
        ratios.append(length / max(natural, 1e-6))
    if not named:
        return
    scale = snap_units(1.0, float(np.median(ratios)))
    counts = {}
    for g, objs, role in sorted(named, key=lambda x: (x[2], x[0].lower())):
        # Each pack has its own run of letters (a... for one, p... for the next), so packs never take each other's names.
        counts[role] = counts.get(role, 0) + 1
        name = f"{role}_{chr(ord(cfg.get('letters', 'a')) + counts[role] - 1)}"
        paint = [cfg["paint"]] if cfg.get("paint") else []
        make(name, objs, scale, vehicle=True, paint=paint, piece=g)


# ------------------------------------------------------------------------------------------------ main
def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only_sf = "--sketchfab" in argv
    names = [a for a in argv if not a.startswith("--")]
    manifest = {}
    if os.path.exists(MANIFEST):
        with open(MANIFEST) as f:
            manifest = json.load(f)
    if not only_sf:
        by_src = {}
        for spec in POLYHAVEN:
            if names and spec["name"] not in names:
                continue
            by_src.setdefault(spec["src"], []).append(spec)
        for src, specs in by_src.items():
            path = os.path.join(RAW, "polyhaven", src, src + ".gltf")
            if not os.path.exists(path):
                log(f"{src}: not downloaded, skipped")
                continue
            for spec in specs:
                reset()
                import_gltf(path)
                assemble(spec.get("fit", ()))
                credit = {"site": "Poly Haven", "id": src, "url": f"https://polyhaven.com/a/{src}", "license": "CC0"}
                meta = build(spec, path, credit)
                if meta:
                    manifest[spec["name"]] = meta
    if not names or only_sf:
        # `--sketchfab [uid prefixes]`: only those packs. Props from packs no longer listed are dropped.
        for n in [n for n, m in manifest.items() if (m.get("source") or {}).get("site") == "Sketchfab"
                  and (m.get("source") or {}).get("uid") not in SKETCHFAB]:
            manifest.pop(n)
            shutil.rmtree(os.path.join(MODELS, n), ignore_errors=True)
        for uid, cfg in SKETCHFAB.items():
            if only_sf and names and not any(uid.startswith(x) for x in names):
                continue
            build_sketchfab(uid, cfg, manifest)
    with open(MANIFEST, "w") as f:
        json.dump(dict(sorted(manifest.items())), f, indent=1)
    if not names and not only_sf:
        # A full build: drop pictures no prop uses any more.
        used = set()
        for n in manifest:
            g = os.path.join(MODELS, n, n + ".gltf")
            if os.path.exists(g):
                with open(g) as f:
                    used |= {os.path.basename(i["uri"]) for i in json.load(f).get("images", [])}
        for f in os.listdir(TEXTURES) if os.path.isdir(TEXTURES) else []:
            if f not in used:
                os.remove(os.path.join(TEXTURES, f))
    log(f"{len(manifest)} props in {os.path.relpath(MANIFEST, ROOT)}")
    write_credits(manifest)


def write_credits(manifest):
    """Docs/credits/props.md: every source the props come from, with its licence, and for CC BY its author, title and
    link, as the licence asks."""
    by_source = {}
    for name, meta in sorted(manifest.items()):
        src = meta.get("source") or {}
        key = (src.get("site"), src.get("id") or src.get("uid"))
        by_source.setdefault(key, (src, []))[1].append(name)
    lines = [
        "# Prop models: sources and licences",
        "",
        "The scanned props in `Assets/models/` (listed in `Assets/models/props.json`) are built from these sources by",
        "`Tools/blender/build_props.py`, which also writes this page. Every model was changed: parts kept or dropped,",
        "turned and scaled to real size, decimated into three levels of detail, and its textures resized and block",
        "compressed.",
        "",
        "## CC0 (public domain)",
        "",
        "| Source | Models in the game | Licence |",
        "| --- | --- | --- |",
    ]
    cc_by = []
    for (site, sid), (src, names) in sorted(by_source.items(), key=lambda kv: (str(kv[0][0]), str(kv[0][1]))):
        if src.get("license", "").upper().startswith("CC0"):
            lines.append(f"| [{site}: {sid}]({src.get('url')}) | {', '.join('`' + n + '`' for n in names)} | CC0 |")
        else:
            cc_by.append((src, names))
    lines += ["", "## CC BY 4.0 (attribution required)", ""]
    if cc_by:
        lines += ["| Work | Author | Link | Models in the game | Licence |", "| --- | --- | --- | --- | --- |"]
        for src, names in cc_by:
            lines.append(f"| \"{src.get('title') or src.get('uid')}\" | {src.get('author') or 'unknown'} | {src.get('url') or ''} | "
                         f"{', '.join('`' + n + '`' for n in names)} | {src.get('license') or 'CC BY 4.0'}, modified |")
    else:
        lines.append("None yet: the Sketchfab packs (vehicles, street packs, cover, interiors, industrial and yard) are")
        lines.append("converted when `Tools/fetch_sketchfab.py` has downloaded them; this section then lists each one's")
        lines.append("title, author, link and licence from the `.json` saved beside it.")
    lines.append("")
    d = os.path.join(ROOT, "Docs", "credits")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "props.md"), "w") as f:
        f.write("\n".join(lines))


main()
