"""Imports the facade pieces the city's buildings are dressed with, from Poly Haven's modular kits (all CC0): window
units, door surrounds, cornices, the plinth course, fire escapes, roller shutters and gutters.

Run headless with Blender (it has numpy):

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 \
        -P Tools/build_facade_models.py -- <project root> <folder of Poly Haven downloads>

The downloads folder holds the kits as Poly Haven ships them at 2K (glTF): modular_urban_apartments_facade,
modular_factory_facade, modular_fire_escape, rollershutter_door, rollershutter_window_01 and modular_metal_gutter
(Tools/fetch_swap_assets.py fetches them into Tools/raw/polyhaven).

Each piece is cut out of its kit, moved so its anchor is at the origin, stripped of what must not be drawn (a door's
leaf: the city's doors are open doorways), decimated twice (a near and a far version) and written into one file,
Assets/models/facade_kit/facade_kit.gltf, with its textures made smaller beside it. The frame every piece is written
in: x along the wall (to the right, seen from outside), y up, z out of the wall; the wall's outer face is z = 0.

Anchors, by role:
  window, door  the bottom middle of the opening the piece fills; extras.open is the opening's width and height
                (the city scales a piece to its own openings), extras.glassZ how far in its glass is
  strip         the left end of a run, at the bottom of the piece: the city repeats it along a wall, scaled to fit
  part          a piece placed as it is (fire escape, shutter, gutter and pipe parts): see each one's note
Glass is written as its own primitive (material "glass") and drawn by the city's glass pass, not as part of the frame.
"""
import json
import math
import os
import struct
import sys

import bmesh
import bpy
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
ROOT = os.path.abspath(argv[0])
RAW = os.path.abspath(argv[1])
OUT = os.path.join(ROOT, "Assets", "models", "facade_kit")
TEX_OUT = os.path.join(OUT, "textures")

KITS = {
    "apt": "modular_urban_apartments_facade",
    "fac": "modular_factory_facade",
    "fe": "modular_fire_escape",
    "rsd": "rollershutter_door",
    "rsw": "rollershutter_window_01",
    "gut": "modular_metal_gutter",
}

# The kits' materials the game draws with, in the order of its texture array, and the files they come from. A
# material missing here (the kits' own walls: the city has its own) is never used by a piece.
LAYERS = [
    ("apt_objects", "apt", "modular_urban_apartments_facade_objects"),
    ("apt_trim1", "apt", "modular_urban_apartments_facade_trim_01"),
    ("apt_trim2", "apt", "modular_urban_apartments_facade_trim_02"),
    ("fac_windows", "fac", "modular_factory_facade_windows"),
    ("fac_trim1", "fac", "modular_factory_facade_trim_01"),
    ("fac_garage", "fac", "modular_factory_facade_garage"),
    ("fac_doors", "fac", "modular_factory_facade_doors"),
    ("fe_01", "fe", "modular_fire_escape_01"),
    ("fe_02", "fe", "modular_fire_escape_02"),
    ("rs_door", "rsd", "rollershutter_door"),
    ("rs_door_graffiti", "rsd", "rollershutter_door_graffiti"),
    ("rs_window", "rsw", "rollershutter_window_01"),
    ("rs_window_graffiti", "rsw", "rollershutter_window_01_graffiti"),
    ("gutter", "gut", "modular_metal_gutter"),
]
# Material names in the kits, to the layer they are drawn with (the factory's door frames use its "brick_doors").
MATERIAL_LAYER = {src: name for name, _, src in LAYERS}
MATERIAL_LAYER["modular_factory_facade_brick_doors"] = "fac_doors"
GLASS = {"modular_urban_apartments_facade_glass", "modular_factory_facade_windows_glass"}


def P(**kw):
    return kw


# name: kit, source node, role, triangle budgets (near, far), and what else the role needs.
MODULES = {
    # Sash windows with a moulded head and a sill: apartments, Sixth Street, the stone buildings.
    "win_sash": P(kit="apt", node="window_centered_small_02", role="window", tris=(420, 70)),
    "win_sash_pair": P(kit="apt", node="window_centered_large_02", role="window", tris=(560, 90)),
    # The same in a plain frame: houses.
    "win_plain": P(kit="apt", node="window_centered_small_03", role="window", tris=(300, 60)),
    "win_plain_pair": P(kit="apt", node="window_centered_large_03", role="window", tris=(420, 70)),
    # Steel factory windows with a concrete lintel and sill: offices and warehouses.
    "win_steel": P(kit="fac", node="window_centered_medium_01", role="window", tris=(520, 80)),
    "win_steel_wide": P(kit="fac", node="window_centered_large_01", role="window", tris=(640, 90)),
    # Door surrounds, their leaves taken out: a classical one with a transom, and a factory one in a concrete reveal.
    "door_classic": P(kit="apt", node="door_centered_large_01", role="door", tris=(700, 110),
                      open=(-2.30, -0.70, 0.0, 2.52), leaf=dict(x=(-2.28, -0.72), y=(-1, 2.135))),
    "door_steel": P(kit="fac", node="door_recessed_large_01", role="door", tris=(500, 90),
                    open=(-2.30, -0.70, 0.0, 2.20), dropMaterials=["modular_factory_facade_brick_doors"]),
    # Runs along walls: the dentil cornice under a parapet's top, a thin string course, the plinth course at the foot.
    "crown": P(kit="apt", node="crown_standard_standard_01", role="strip", tris=(420, 60)),
    "cornice": P(kit="apt", node="cornice_standard_standard_01", role="strip", tris=(18, 18)),
    "plinth": P(kit="apt", node="base_standard_01", role="strip", tris=(8, 8)),
    "coping": P(kit="fac", node="crown_standard_standard_01", role="strip", tris=(32, 32)),
    "gutter": P(kit="gut", node="modular_metal_gutter", role="strip", tris=(260, 40), wall="zmin", top=True),
    # Fire escape: platforms (the lowest has no hatch), railings, the stair between two floors and a drop ladder.
    # Their wall is the platforms' back edge (z = -0.77 in the kit); y = 0 is the deck's top for platforms and the
    # bottom for railings and stairs.
    "fe_platform": P(kit="fe", node="modular_fire_escape_platform_middle", role="part", tris=(700, 120), anchor=(0.0, 4.124, -0.77)),
    "fe_platform_low": P(kit="fe", node="modular_fire_escape_platform_bottom", role="part", tris=(600, 110), anchor=(0.0, -2.876, -0.77)),
    "fe_railing": P(kit="fe", node="modular_fire_escape_railing_middle", role="part", tris=(560, 140), anchor=(0.0, 5.12, -0.77)),
    "fe_railing_low": P(kit="fe", node="modular_fire_escape_railing_bottom", role="part", tris=(600, 150), anchor=(0.0, -1.88, -0.77)),
    "fe_hatch_rail": P(kit="fe", node="modular_fire_escape_platform_railing", role="part", tris=(400, 100), anchor=(0.0, 5.12, -0.77)),
    "fe_stairs": P(kit="fe", node="modular_fire_escape_stairs", role="part", tris=(1600, 260), anchor=(0.0, -0.9, -0.77)),
    # The ladder's top 2.4 m, its top at y = 0.
    "fe_ladder": P(kit="fe", node="modular_fire_escape_ladder_bottom", role="part", tris=(200, 40), anchor=(3.87, 4.33, 0.57),
                   keepY=(1.93, 4.40)),
    # Roller shutters: the housing over an opening (anchor: its bottom middle, on the wall) and the curtain under it,
    # drawn down as far as the city wants (y = 0 at the housing's bottom; the curtain hangs into negative y).
    "rs_window_box": P(kit="rsw", node="rollershutter_window_01", role="part", tris=(60, 24), split="box"),
    "rs_window_curtain": P(kit="rsw", node="rollershutter_window_01", role="part", tris=(120, 12), split="curtain"),
    "rs_door_box": P(kit="rsd", node="rollershutter_door", role="part", tris=(60, 24), split="box"),
    "rs_door_curtain": P(kit="rsd", node="rollershutter_door", role="part", tris=(120, 12), split="curtain"),
    # Down pipes: a metre of pipe (anchor: its bottom middle, its axis at z = 0), the swan neck from the gutter back to
    # the wall (top at y = 0, the gutter end at z = 0), the shoe at the bottom, and a clamp.
    "pipe": P(kit="gut", node="modular_metal_gutter_section", role="part", tris=(64, 16), anchor="axis"),
    "pipe_bend": P(kit="gut", node="modular_metal_gutter_bend", role="part", tris=(200, 40), anchor="bendtop"),
    "pipe_shoe": P(kit="gut", node="modular_metal_gutter_outlet", role="part", tris=(160, 32), anchor="axis"),
    "pipe_clamp": P(kit="gut", node="modular_metal_gutter_bracing", role="part", tris=(160, 24), anchor="clamp"),
    "gutter_end": P(kit="gut", node="modular_metal_gutter_gutter_plug", role="part", tris=(40, 12), anchor="plug"),
}


def log(*a):
    print("[facades]", *a, flush=True)


def gl(v):
    """Blender coordinates to glTF's."""
    return (v[0], v[2], -v[1])


def bl(v):
    return (v[0], -v[2], v[1])


# ---------------------------------------------------------------------------------------------------- loading

bpy.ops.wm.read_factory_settings(use_empty=True)
sources = {}
for key, folder in KITS.items():
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(RAW, folder, folder + ".gltf"))
    # Blender renames a name the kit before already used ("window_centered_large_01.001"): go by the node's own.
    sources[key] = {o.name.split(".")[0]: o for o in set(bpy.data.objects) - before}
    log("imported", folder, len(sources[key]), "objects")


def mesh_arrays(obj):
    """Triangles of an object in glTF coordinates, in its own space (its node's transform left out)."""
    deps = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(deps)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    uv = me.uv_layers.active.data if me.uv_layers.active else None
    normals = me.corner_normals
    out = {}
    for tri in me.loop_triangles:
        mat = obj.material_slots[tri.material_index].material.name if obj.material_slots else ""
        mat = mat.split(".")[0]
        rec = out.setdefault(mat, [])
        corners = []
        for k in range(3):
            li = tri.loops[k]
            vi = tri.vertices[k]
            p = gl(me.vertices[vi].co)
            n = gl(normals[li].vector)
            t = (uv[li].uv[0], 1.0 - uv[li].uv[1]) if uv else (0.0, 0.0)
            corners.append((p, n, t))
        rec.append(corners)
    ev.to_mesh_clear()
    return out


def copy_object(src):
    o = src.copy()
    o.data = src.data.copy()
    o.parent = None
    o.matrix_world = src.matrix_world.copy()
    bpy.context.scene.collection.objects.link(o)
    # Work in the piece's own space: drop the node's placement in the kit.
    o.location = (0, 0, 0)
    o.rotation_euler = (0, 0, 0)
    o.rotation_mode = "XYZ"
    o.scale = (1, 1, 1)
    return o


def delete_faces(o, test):
    """Deletes the faces of `o` for which test(face centre in glTF coordinates, material name, part bounds) holds,
    looking at whole loose parts (a door leaf is a part)."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.faces.ensure_lookup_table()
    seen = set()
    doomed = []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, comp = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            comp.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        pts = np.array([gl(v.co) for g in comp for v in g.verts])
        lo, hi = pts.min(0), pts.max(0)
        mats = {o.material_slots[g.material_index].material.name.split(".")[0] for g in comp}
        if test(lo, hi, mats):
            doomed.extend(comp)
    bmesh.ops.delete(bm, geom=list(set(doomed)), context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()


def clip_y(o, y0, y1):
    """Cuts a piece to the band y0..y1 (glTF y), keeping what is inside."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for y, keep_above in ((y0, True), (y1, False)):
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        # glTF y is Blender z.
        res = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, y), plane_no=(0, 0, 1), clear_inner=keep_above, clear_outer=not keep_above)
        del res
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()


def split_faces_by_material(o, keep):
    """Removes every face whose material isn't in `keep` (names)."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    names = [s.material.name.split(".")[0] if s.material else "" for s in o.material_slots]
    doomed = [f for f in bm.faces if names[f.material_index] not in keep]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()


def tri_count(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)


def decimated(o, target):
    """A copy of `o` brought down to about `target` triangles: flat runs merged first, then edges collapsed."""
    c = o.copy()
    c.data = o.data.copy()
    bpy.context.scene.collection.objects.link(c)
    n = tri_count(c)
    if n > target:
        m = c.modifiers.new("planar", "DECIMATE")
        m.decimate_type = "DISSOLVE"
        m.angle_limit = math.radians(2.0)
        m.delimit = {"UV", "MATERIAL", "SEAM", "SHARP"}
        bpy.context.view_layer.objects.active = c
        bpy.ops.object.modifier_apply(modifier=m.name)
        m = c.modifiers.new("tri", "TRIANGULATE")
        bpy.ops.object.modifier_apply(modifier=m.name)
        n = tri_count(c)
    if n > target:
        m = c.modifiers.new("collapse", "DECIMATE")
        m.decimate_type = "COLLAPSE"
        m.ratio = max(0.01, target / n)
        m.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = c
        bpy.ops.object.modifier_apply(modifier=m.name)
    return c


# ---------------------------------------------------------------------------------------------------- pieces

pieces = {}   # name -> {"lods": [ {layer: tris} , ...], "glass": tris, "extras": {...}}


def bounds(tris_by_mat, mats=None):
    pts = [c[0] for m, ts in tris_by_mat.items() if mats is None or m in mats for t in ts for c in t]
    a = np.array(pts)
    return a.min(0), a.max(0)


def transformed(tris_by_mat, shift):
    out = {}
    for m, ts in tris_by_mat.items():
        out[m] = [[(tuple(np.array(p) + shift), n, t) for (p, n, t) in tri] for tri in ts]
    return out


for name, spec in MODULES.items():
    src = sources[spec["kit"]].get(spec["node"])
    if src is None:
        raise SystemExit(f"missing node {spec['node']} in {spec['kit']}")
    o = copy_object(src)
    role = spec["role"]
    extras = {"role": role}
    raw = mesh_arrays(o)
    lo, hi = bounds(raw)

    if role == "door" and "leaf" in spec:
        lx, ly = spec["leaf"]["x"], spec["leaf"]["y"]
        delete_faces(o, lambda a, b, mats: a[0] >= lx[0] and b[0] <= lx[1] and b[1] <= ly[1] and a[2] < -0.05)
    if "dropMaterials" in spec:
        drop = set(spec["dropMaterials"])
        delete_faces(o, lambda a, b, mats: bool(mats & drop))
    if "keepY" in spec:
        ty = gl(src.matrix_world.translation)[1]
        clip_y(o, spec["keepY"][0] - ty, spec["keepY"][1] - ty)
    if "split" in spec:
        # A roller shutter is a housing box over a curtain: the housing is its top 0.3 m.
        top = hi[1]
        if spec["split"] == "box":
            clip_y(o, top - 0.30, top + 1)
        else:
            clip_y(o, lo[1] - 1, top - 0.30)

    # The anchor, in the piece's own (kit) coordinates.
    if role == "window":
        behind = np.array([c[0] for m, ts in raw.items() if m not in GLASS for t in ts for c in t if c[0][2] < -0.03])
        ox0, oy0 = behind[:, 0].min(), behind[:, 1].min()
        ox1, oy1 = behind[:, 0].max(), behind[:, 1].max()
        anchor = np.array([(ox0 + ox1) / 2, oy0, 0.0])
        extras["open"] = [round(float(ox1 - ox0), 4), round(float(oy1 - oy0), 4)]
    elif role == "door":
        x0, x1, y0, y1 = spec["open"]
        anchor = np.array([(x0 + x1) / 2, y0, 0.0])
        extras["open"] = [round(float(x1 - x0), 4), round(float(y1 - y0), 4)]
    elif role == "strip":
        z = lo[2] if spec.get("wall") == "zmin" else 0.0
        y = hi[1] if spec.get("top") else lo[1]
        anchor = np.array([lo[0], y, z])
        extras["length"] = round(float(hi[0] - lo[0]), 4)
        extras["height"] = round(float(hi[1] - lo[1]), 4)
    else:
        a = spec.get("anchor")
        if a == "axis":
            anchor = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
        elif a == "bendtop":
            # The swan neck: its top end (toward the gutter) at the origin, its lower end back at the wall.
            anchor = np.array([(lo[0] + hi[0]) / 2, hi[1], lo[2] + 0.08])
        elif a == "clamp":
            anchor = np.array([(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]])
        elif a == "plug":
            anchor = np.array([lo[0], hi[1], lo[2]])
        elif "split" in spec:
            anchor = np.array([(lo[0] + hi[0]) / 2, hi[1] - 0.30, lo[2]])
        else:
            # Kit coordinates of the anchor are given in the scene's frame: take the node's placement off.
            t = np.array(gl(src.matrix_world.translation))
            anchor = np.array(a) - t
    extras["kitNode"] = spec["node"]

    lods = []
    glass = None
    for target in spec["tris"]:
        frame = decimated(o, target)
        tris = mesh_arrays(frame)
        bpy.data.objects.remove(frame, do_unlink=True)
        tris = {m: ts for m, ts in tris.items() if m not in GLASS}
        lods.append(transformed(tris, -anchor))
    # Glass is kept as it comes (its panes are flat): from the undecimated piece.
    full = mesh_arrays(o)
    gl_tris = [t for m, ts in full.items() if m in GLASS for t in ts]
    if gl_tris:
        glass = transformed({"glass": gl_tris}, -anchor)["glass"]
        zs = [c[0][2] for t in glass for c in t]
        extras["glassZ"] = round(float(np.mean(zs)), 4)
        gpts = np.array([c[0] for t in glass for c in t])
        extras["glassRect"] = [round(float(v), 4) for v in (gpts[:, 0].min(), gpts[:, 0].max(), gpts[:, 1].min(), gpts[:, 1].max())]
    lo2, hi2 = bounds(lods[0])
    extras["bounds"] = [round(float(v), 4) for v in list(lo2) + list(hi2)]
    pieces[name] = {"lods": lods, "glass": glass, "extras": extras}
    counts = [sum(len(ts) for ts in l.values()) for l in lods]
    log(f"{name:20s} {spec['node']:40s} tris {tri_count(o)} -> {counts}, glass {len(glass) if glass else 0}, {extras}")
    bpy.data.objects.remove(o, do_unlink=True)


# ---------------------------------------------------------------------------------------------------- writing

os.makedirs(TEX_OUT, exist_ok=True)
buf = bytearray()
views, accessors, meshes, nodes = [], [], [], []
layer_names = [l[0] for l in LAYERS]
materials = [{"name": n, "pbrMetallicRoughness": {"baseColorTexture": {"index": 3 * i}, "metallicRoughnessTexture": {"index": 3 * i + 2}},
              "normalTexture": {"index": 3 * i + 1}} for i, n in enumerate(layer_names)]
materials.append({"name": "glass", "pbrMetallicRoughness": {"baseColorFactor": [0.3, 0.35, 0.4, 0.3], "metallicFactor": 0, "roughnessFactor": 0.05},
                  "alphaMode": "BLEND"})
images = []
textures = []
for n in layer_names:
    for s in ("diff", "nor", "arm"):
        images.append({"uri": f"textures/{n}_{s}.jpg"})
        textures.append({"source": len(images) - 1})


def add_view(data, target=None):
    while len(buf) % 4:
        buf.append(0)
    off = len(buf)
    buf.extend(data)
    v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
    if target:
        v["target"] = target
    views.append(v)
    return len(views) - 1


def add_primitive(tris, material):
    # Weld identical corners.
    index = {}
    pos, nor, uv, idx = [], [], [], []
    for tri in tris:
        for (p, n, t) in tri:
            key = (round(p[0], 5), round(p[1], 5), round(p[2], 5), round(n[0], 3), round(n[1], 3), round(n[2], 3), round(t[0], 5), round(t[1], 5))
            k = index.get(key)
            if k is None:
                k = len(pos)
                index[key] = k
                pos.append(p)
                ln = math.sqrt(sum(c * c for c in n)) or 1.0
                nor.append(tuple(c / ln for c in n))
                uv.append(t)
            idx.append(k)
    P = np.array(pos, dtype=np.float32)
    acc = []
    for arr, typ in ((P, "VEC3"), (np.array(nor, dtype=np.float32), "VEC3"), (np.array(uv, dtype=np.float32), "VEC2")):
        v = add_view(arr.tobytes(), 34962)
        a = {"bufferView": v, "componentType": 5126, "count": len(arr), "type": typ}
        if arr is P:
            a["min"] = [float(x) for x in P.min(0)]
            a["max"] = [float(x) for x in P.max(0)]
        accessors.append(a)
        acc.append(len(accessors) - 1)
    v = add_view(np.array(idx, dtype=np.uint32).tobytes(), 34963)
    accessors.append({"bufferView": v, "componentType": 5125, "count": len(idx), "type": "SCALAR"})
    return {"attributes": {"POSITION": acc[0], "NORMAL": acc[1], "TEXCOORD_0": acc[2]}, "indices": len(accessors) - 1, "material": material}


used_layers = set()
for name, piece in pieces.items():
    for li, lod in enumerate(piece["lods"]):
        prims = []
        for mat, tris in sorted(lod.items()):
            layer = MATERIAL_LAYER.get(mat)
            if layer is None:
                log(f"  {name}: {len(tris)} triangles of {mat} left out (no layer)")
                continue
            used_layers.add(layer)
            prims.append(add_primitive(tris, layer_names.index(layer)))
        if li == 0 and piece["glass"]:
            prims.append(add_primitive(piece["glass"], len(layer_names)))
        meshes.append({"name": f"{name}.lod{li}", "primitives": prims})
        node = {"name": name if li == 0 else f"{name}.lod{li}", "mesh": len(meshes) - 1}
        # Laid out in a row for looking at in Blender; the game ignores the placement.
        node["translation"] = [float(list(pieces).index(name) * 3.5), float(li * 6), 0.0]
        if li == 0:
            node["extras"] = piece["extras"]
        nodes.append(node)

gltf = {
    "asset": {"version": "2.0", "generator": "Slipstream Tools/build_facade_models.py"},
    "extras": {"layers": layer_names, "note": "Facade pieces from Poly Haven's modular kits (CC0). See Docs/credits/facades.md."},
    "scene": 0,
    "scenes": [{"nodes": list(range(len(nodes)))}],
    "nodes": nodes,
    "meshes": meshes,
    "materials": materials,
    "textures": textures,
    "images": images,
    "samplers": [],
    "buffers": [{"uri": "facade_kit.bin", "byteLength": len(buf)}],
    "bufferViews": views,
    "accessors": accessors,
}
with open(os.path.join(OUT, "facade_kit.bin"), "wb") as f:
    f.write(buf)
with open(os.path.join(OUT, "facade_kit.gltf"), "w") as f:
    json.dump(gltf, f, indent=1)
log("wrote", len(nodes), "nodes,", len(buf) // 1024, "KB of geometry")

# ---------------------------------------------------------------------------------------------------- textures

SIZES = {"diff": 1024, "nor": 512, "arm": 512}
for name, kit, src in LAYERS:
    folder = os.path.join(RAW, KITS[kit], "textures")
    for s in ("diff", "nor", "arm"):
        suffix = {"diff": "diff", "nor": "nor_gl", "arm": "arm"}[s]
        path = os.path.join(folder, f"{src}_{suffix}_2k.jpg")
        if not os.path.exists(path):
            # The graffiti variants share their shutter's normals and shine.
            path = os.path.join(folder, f"{src.replace('_graffiti', '')}_{suffix}_2k.jpg")
        img = bpy.data.images.load(path)
        img.colorspace_settings.name = "sRGB" if s == "diff" else "Non-Color"
        img.scale(SIZES[s], SIZES[s])
        img.file_format = "JPEG"
        img.save(filepath=os.path.join(TEX_OUT, f"{name}_{s}.jpg"), quality=90)
        bpy.data.images.remove(img)
log("textures written to", TEX_OUT)
