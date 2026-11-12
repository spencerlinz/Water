"""Builds the five modern guns and the hand grenade the game loads:

  m4_carbine    CC0 M4A1 (OpenGameArt), re-expressed in weapon axes
  ak_rifle      CC0 AKM by LonesomeDucky (OpenGameArt), scaled to real size
  desert_eagle  CC0 Desert Eagle by SirDraco65 (OpenGameArt), scaled to real size
  mp5_smg       MP5A3 modelled here from real dimensions, because no openly licensed model of it
                can be fetched without an account. Textures are baked with Cycles.
  m249_lmg      M249 SAW modelled here from real dimensions and baked the same way. The openly licensed
                machine guns that exist are untextured or too crude to sit beside the others.
  frag_grenade  M67 fragmentation grenade, modelled and baked the same way.

Every gun ends up in Assets/models/<name>/<name>.gltf with +X muzzle, +Y up, +Z to the shooter's right
and real-world size, so WeaponDef only needs modelScale 1 and an identity rotation.

Run from the project root, after `python3 -I Tools/fetch_assets.py`:

  /Applications/Blender.app/Contents/MacOS/Blender -b --disable-autoexec -P Tools/blender/build_weapons.py
  ... -- mp5_smg            (build only the named guns)

It prints the gripOffset / muzzle / support values to paste into Strike/Game/Soldier.swift.
"""
import json
import math
import os
import struct
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RAW = os.path.join(ROOT, "Tools", "raw")
MODELS = os.path.join(ROOT, "Assets", "models")


# ------------------------------------------------------------------------------------- images
def image_to_array(img):
    """Raw stored channel values, top row first, shape (h, w, 4)."""
    # Assigning this flushes the image's buffers even when unchanged, which would wipe a fresh bake.
    if img.colorspace_settings.name != "Non-Color":
        img.colorspace_settings.name = "Non-Color"
    w, h = img.size
    a = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(h, w, 4)[::-1]


def load_array(path):
    img = bpy.data.images.load(path, check_existing=False)
    a = image_to_array(img)
    bpy.data.images.remove(img)
    return a


def resize(a, size):
    """Box filter down to `size`, the sources are all powers of two."""
    while a.shape[0] > size:
        h, w = a.shape[:2]
        a = a[: h // 2 * 2, : w // 2 * 2]
        a = (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]) * 0.25
    return a


def save_jpeg(a, path, quality=93):
    """Writes rows top first. Values are stored as they are, with no colour conversion."""
    h, w = a.shape[:2]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(a[..., :3], 0, 1)
    img = bpy.data.images.new(os.path.basename(path), w, h, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(rgba[::-1].ravel())
    img.filepath_raw = path
    img.file_format = "JPEG"
    img.save(filepath=path, quality=quality)
    bpy.data.images.remove(img)


def fix_normal(n):
    """The game's derivative-based tangent frame runs +B down the image, the way glTF's UVs do, so a
    Blender (+Y up) normal map needs its green channel flipped to light correctly in that shader."""
    n = n.copy()
    n[..., 1] = 1.0 - n[..., 1]
    return n


def blend_height(normal, height, strength):
    """Adds a height map's slope to a tangent-space normal map (both top row first, Blender +Y up)."""
    gy, gx = np.gradient(height)
    out = normal.copy()
    out[..., 0] = np.clip(out[..., 0] - gx * strength, 0, 1)
    out[..., 1] = np.clip(out[..., 1] + gy * strength, 0, 1)
    return out


def orm(ao, rough, metal):
    return np.stack([ao, rough, metal], axis=-1)


class TextureSet:
    """Arrays (top row first): albedo sRGB, normal (+Y up), ORM."""

    def __init__(self, name, albedo, normal, ao_rough_metal, size, metal=1.0, rough=1.0):
        self.name, self.size = name, size
        # glTF factors: the sources are glossy for a studio turntable and the game's reflections are
        # only ever the sky. Paint, anodising and parkerizing are not bare metal either.
        self.metal, self.rough = metal, rough
        self.albedo, self.normal, self.orm = albedo, normal, ao_rough_metal

    def write(self, directory):
        files = {}
        for key, data in (("albedo", self.albedo), ("normal", fix_normal(self.normal)), ("orm", self.orm)):
            fname = f"{self.name}_{key}.jpg"
            save_jpeg(resize(data, self.size), os.path.join(directory, fname))
            files[key] = fname
        return files


# --------------------------------------------------------------------------- mesh + glTF output
def collect(objects, axes, scale, material_of):
    """Evaluated meshes in weapon space: {material: (positions, normals, uvs, indices)}."""
    linear = axes.to_3x3() * scale
    normal_m = axes.to_3x3()
    dg = bpy.context.evaluated_depsgraph_get()
    out = {}
    for ob in objects:
        ev = ob.evaluated_get(dg)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        world = ev.matrix_world
        world_n = world.to_3x3().inverted_safe().transposed()
        uv = me.uv_layers.active.uv
        corner_n = me.corner_normals
        for tri in me.loop_triangles:
            mat = material_of(ob, me, tri)
            if mat is None:
                continue
            bucket = out.setdefault(mat, ([], [], [], [], {}))
            face = []
            for loop, vi in zip(tri.loops, tri.vertices):
                u, v = uv[loop].vector
                n = corner_n[loop].vector
                key = (ob.name, vi, round(u, 5), round(v, 5), round(n.x, 3), round(n.y, 3), round(n.z, 3))
                idx = bucket[4].get(key)
                if idx is None:
                    idx = len(bucket[0])
                    bucket[4][key] = idx
                    bucket[0].append(tuple(linear @ (world @ me.vertices[vi].co)))
                    bucket[1].append(tuple((normal_m @ (world_n @ n)).normalized()))
                    bucket[2].append((u, 1.0 - v))
                face.append(idx)
            bucket[3].extend(face)
        ev.to_mesh_clear()
    return {k: (np.array(v[0], np.float32), np.array(v[1], np.float32), np.array(v[2], np.float32), np.array(v[3], np.uint32))
            for k, v in out.items()}


def write_gltf(name, parts, texture_sets):
    directory = os.path.join(MODELS, name)
    os.makedirs(directory, exist_ok=True)
    for f in os.listdir(directory):
        os.remove(os.path.join(directory, f))
    binary = bytearray()
    views, accessors, primitives, materials, textures, images = [], [], [], [], [], []

    def add(data, ctype, type_name, minmax=False):
        raw = data.tobytes()
        while len(binary) % 4:
            binary.append(0)
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": len(raw)})
        binary.extend(raw)
        acc = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(data), "type": type_name}
        if minmax:
            acc["min"] = [float(x) for x in data.min(axis=0)]
            acc["max"] = [float(x) for x in data.max(axis=0)]
        accessors.append(acc)
        return len(accessors) - 1

    def add_texture(fname):
        images.append({"uri": fname})
        textures.append({"source": len(images) - 1})
        return len(textures) - 1

    for i, (mat, (pos, nor, uv, idx)) in enumerate(parts.items()):
        ts = texture_sets[mat]
        files = ts.write(directory)
        materials.append({
            "name": mat,
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": add_texture(files["albedo"])},
                "metallicRoughnessTexture": {"index": add_texture(files["orm"])},
                "metallicFactor": ts.metal,
                "roughnessFactor": ts.rough,
            },
            "normalTexture": {"index": add_texture(files["normal"])},
        })
        primitives.append({
            "attributes": {"POSITION": add(pos, 5126, "VEC3", True), "NORMAL": add(nor, 5126, "VEC3"), "TEXCOORD_0": add(uv, 5126, "VEC2")},
            "indices": add(idx, 5125, "SCALAR"),
            "material": i,
        })
    with open(os.path.join(directory, name + ".bin"), "wb") as f:
        f.write(binary)
    gltf = {
        "asset": {"version": "2.0", "generator": "Strike Tools/blender/build_weapons.py"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"name": name, "primitives": primitives}],
        "materials": materials,
        "textures": textures,
        "images": images,
        "buffers": [{"uri": name + ".bin", "byteLength": len(binary)}],
        "bufferViews": views,
        "accessors": accessors,
    }
    with open(os.path.join(directory, name + ".gltf"), "w") as f:
        json.dump(gltf, f, indent=1)


def report(name, parts, grip, muzzle, support):
    """Prints the fit values. GLTFLoader re-bases each model: XZ centred, lowest point at y = 0."""
    allp = np.concatenate([p[0] for p in parts.values()])
    mn, mx = allp.min(axis=0), allp.max(axis=0)
    shift = np.array([-(mn[0] + mx[0]) / 2, -mn[1], -(mn[2] + mx[2]) / 2])
    grip, muzzle, support = (np.array(v) for v in (grip, muzzle, support))
    tris = sum(len(p[3]) for p in parts.values()) // 3
    fmt = lambda v: "float3(%.3f, %.3f, %.3f)" % tuple(v)
    print(f"\n[{name}] {tris} tris, size {np.round(mx - mn, 3)} m, bounds {np.round(mn, 3)} .. {np.round(mx, 3)}")
    print(f"  gripOffset: {fmt(grip + shift)},")
    print(f"  muzzle: {fmt(muzzle - grip)},")
    print(f"  support: {fmt(support - grip)},")


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def only(_ob, _me, _tri, key="main"):
    return key


# ------------------------------------------------------------------- the three downloaded guns
def build_m4():
    d = os.path.join(RAW, "m4a1", "M4A1")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=os.path.join(d, "M4A1.fbx"))
    # Source: +Y muzzle, +Z up, already 0.86 m long.
    axes = Matrix(((0, 1, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 0, 0, 1)))
    parts = collect(mesh_objects(), axes, 1.0, only)
    a = load_array(os.path.join(d, "M4A1_Base_Color.png"))
    r = load_array(os.path.join(d, "M4A1_Roughness.png"))[..., 0]
    m = load_array(os.path.join(d, "M4A1_Metallic.png"))[..., 0]
    n = load_array(os.path.join(d, "M4A1_Normal.png"))
    ts = TextureSet("m4", a, n, orm(np.ones_like(r), r, m), 2048, metal=0.5, rough=1.35)
    write_gltf("m4_carbine", parts, {"main": ts})
    report("m4_carbine", parts, M4_POINTS["grip"], M4_POINTS["muzzle"], M4_POINTS["support"])


def build_ak():
    bpy.ops.wm.open_mainfile(filepath=os.path.join(RAW, "akm54.blend"))
    ob = bpy.data.objects["AKM"]
    # Source: +Y muzzle, +Z up, 0.973 m long; a real AKM is 0.88 m.
    k = 0.88 / 0.973
    axes = Matrix(((0, 1, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 0, 0, 1)))
    parts = collect([ob], axes, k, only)
    get = lambda s: image_to_array(bpy.data.images["Material_%s.png" % s])
    a = resize(get("BaseColor"), 2048)
    n = resize(get("Normal"), 2048)
    ao = resize(get("AmbientOcclusion"), 2048)[..., 0]
    r = resize(get("Roughness"), 2048)[..., 0]
    m = resize(get("Metallic"), 2048)[..., 0]
    ts = TextureSet("ak", a, n, orm(ao, r, m), 2048, metal=0.5, rough=1.7)
    write_gltf("ak_rifle", parts, {"main": ts})
    report("ak_rifle", parts, AK_POINTS["grip"], AK_POINTS["muzzle"], AK_POINTS["support"])


def build_deagle():
    d = os.path.join(RAW, "desert_eagle", "Export")
    bpy.ops.wm.open_mainfile(filepath=os.path.join(d, "Desert Eagle Export.blend"))
    # Source: -Y muzzle, +Z up, 4.6 units long; a real Mark XIX with a 6 inch barrel is 0.273 m.
    k = 0.273 / 4.602
    axes = Matrix(((0, -1, 0, 0), (0, 0, 1, 0), (-1, 0, 0, 0), (0, 0, 0, 1)))
    skip = {"Bullets"}  # loose rounds inside the magazine that nobody can see
    objs = [o for o in mesh_objects() if o.name not in skip and "stash" not in o.name]
    parts = collect(objs, axes, k, lambda ob, me, tri: me.materials[tri.material_index].name)
    tx = os.path.join(d, "Textures")
    bevel = {"Accessories": "Accessories Bevel Bake", "Barrel": "BarrelBevelBake", "Frame": "Frame",
             "Grip": "Grip Bevel Bake", "Magazine": "Magazine Bevel Bake", "Slide": "Slide Bevel Bake"}
    sets = {}
    for mat in parts:
        p = os.path.join(tx, "Desert Eagle 6_%s_" % mat)
        a = load_array(p + "BaseColor.png")
        n = load_array(os.path.join(tx, bevel[mat] + ".png"))
        r = load_array(p + "Roughness.png")[..., 0]
        m = load_array(p + "Metallic.png")[..., 0]
        h = load_array(p + "Height.png")[..., 0]
        if mat == "Grip":  # the checkering lives in the height map
            n = blend_height(n, h, 6.0)
        else:  # warm the stainless a little, or open shade under the game's blue sky turns it blue
            a = a.copy()
            a[..., :3] *= (0.86, 0.80, 0.71)
        sets[mat] = TextureSet("de_" + mat.lower(), a, n, orm(np.ones_like(r), r, m), 1024, metal=0.6, rough=1.5)
    write_gltf("desert_eagle", parts, sets)
    report("desert_eagle", parts, DE_POINTS["grip"], DE_POINTS["muzzle"], DE_POINTS["support"])


# Fit points in weapon-axis model space (metres), measured on each model.
M4_POINTS = {"grip": (-0.095, -0.075, 0.0), "muzzle": (0.536, 0.020, 0.0), "support": (0.215, -0.012, 0.0)}
AK_POINTS = {"grip": (-0.175, -0.095, 0.0), "muzzle": (0.443, 0.001, 0.0), "support": (0.140, -0.025, 0.0)}
DE_POINTS = {"grip": (-0.085, -0.075, 0.0), "muzzle": (0.127, 0.009, 0.0), "support": (-0.095, -0.085, 0.0)}
MP5_POINTS = {"grip": (0.035, -0.085, 0.0), "muzzle": (0.530, 0.0, 0.0), "support": (0.310, -0.027, 0.0)}
FRAG_POINTS = {"grip": (0.0, 0.0, 0.0), "muzzle": (0.06, 0.0, 0.0), "support": (0.0, 0.0, 0.0)}
M249_POINTS = {"grip": (0.085, -0.085, 0.0), "muzzle": (0.748, 0.0, 0.0), "support": (0.455, -0.045, 0.0)}


# ------------------------------------------------------------------- MP5A3 geometry helpers
def chaikin(points, iterations=2, closed=True, keep=()):
    """Rounds a polygon by corner cutting. Indices in `keep` stay sharp."""
    pts = [(tuple(p), i in keep) for i, p in enumerate(points)]
    for _ in range(iterations):
        out = []
        n = len(pts)
        for i in range(n):
            (p, sharp) = pts[i]
            prev, nxt = pts[i - 1][0], pts[(i + 1) % n][0]
            if sharp:
                out.append((p, True))
            else:
                out.append(((p[0] * 0.75 + prev[0] * 0.25, p[1] * 0.75 + prev[1] * 0.25), False))
                out.append(((p[0] * 0.75 + nxt[0] * 0.25, p[1] * 0.75 + nxt[1] * 0.25), False))
        pts = out
    return [p for p, _ in pts]


class Builder:
    """Collects closed meshes. Coordinates are weapon space in metres."""

    def __init__(self):
        self.objects = []

    def _finish(self, name, bm, material, crease=38):
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            if e.is_manifold and e.calc_face_angle(0.0) > math.radians(crease):
                e.smooth = False
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        me.materials.append(MATERIALS[material])
        self.objects.append(ob)
        return ob

    def prism(self, name, outline, z0, z1, material, chamfer=0.0, segments=1, crease=38):
        """Extrudes an (x, y) outline between two Z planes, optionally rounding the cap edges."""
        bm = bmesh.new()
        a = [bm.verts.new((x, y, z0)) for x, y in outline]
        b = [bm.verts.new((x, y, z1)) for x, y in outline]
        cap0 = bm.faces.new(a)
        cap1 = bm.faces.new(b)
        n = len(outline)
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
        bm.edges.ensure_lookup_table()
        if chamfer > 0:
            edges = list({e for f in (cap0, cap1) for e in f.edges})
            bmesh.ops.bevel(bm, geom=edges, offset=chamfer, segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
            if segments > 1:  # a thin ring around each flat cap stops its n-gon dragging the rim's shading
                caps = [f for f in bm.faces if abs(f.normal.z) > 0.999 and f.calc_area() > 1e-5]
                bmesh.ops.inset_individual(bm, faces=caps, thickness=chamfer * 0.45, use_even_offset=True)
        return self._finish(name, bm, material, crease)

    def box(self, name, mn, mx, material, chamfer=0.0):
        return self.prism(name, [(mn[0], mn[1]), (mx[0], mn[1]), (mx[0], mx[1]), (mn[0], mx[1])], mn[2], mx[2], material, chamfer)

    def loft(self, name, sections, material, crease=38, cap=True):
        """sections: [(x, [(y, z), ...])], all with the same point count, joined along +X."""
        bm = bmesh.new()
        rings = [[bm.verts.new((x, y, z)) for y, z in loop] for x, loop in sections]
        m = len(rings[0])
        for r0, r1 in zip(rings, rings[1:]):
            for i in range(m):
                bm.faces.new((r0[i], r0[(i + 1) % m], r1[(i + 1) % m], r1[i]))
        if cap:
            bm.faces.new(rings[0])
            bm.faces.new(rings[-1])
        return self._finish(name, bm, material, crease)

    def lathe(self, name, profile, material, centre=(0.0, 0.0), segments=32, crease=38, closed=False):
        """profile: [(x, r)] turned about the X axis through (y, z) = centre."""
        ring = [(math.cos(2 * math.pi * i / segments), math.sin(2 * math.pi * i / segments)) for i in range(segments)]
        sections = [(x, [(centre[0] + c * r, centre[1] + s * r) for c, s in ring]) for x, r in profile]
        if not closed:
            return self.loft(name, sections, material, crease)
        bm = bmesh.new()
        rings = [[bm.verts.new((x, y, z)) for y, z in loop] for x, loop in sections]
        n = len(rings)
        for j in range(n):
            r0, r1 = rings[j], rings[(j + 1) % n]
            for i in range(segments):
                bm.faces.new((r0[i], r0[(i + 1) % segments], r1[(i + 1) % segments], r1[i]))
        return self._finish(name, bm, material, crease)

    def cylinder(self, name, a, b, r, material, segments=14, r2=None):
        """A capped cylinder between two points."""
        a, b = Vector(a), Vector(b)
        d = (b - a).normalized()
        u = d.orthogonal().normalized()
        v = d.cross(u)
        bm = bmesh.new()
        rings = []
        for p, rad in ((a, r), (b, r if r2 is None else r2)):
            rings.append([bm.verts.new(p + (u * math.cos(2 * math.pi * i / segments) + v * math.sin(2 * math.pi * i / segments)) * rad)
                          for i in range(segments)])
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((rings[0][i], rings[0][j], rings[1][j], rings[1][i]))
        bm.faces.new(rings[0])
        bm.faces.new(rings[1])
        return self._finish(name, bm, material)

    def strip(self, name, path, thickness, z0, z1, material, chamfer=0.0):
        """A flat band following an open (x, y) path, for the trigger guard and the rails."""
        left, right = [], []
        n = len(path)
        for i, p in enumerate(path):
            a = path[max(i - 1, 0)]
            b = path[min(i + 1, n - 1)]
            dx, dy = b[0] - a[0], b[1] - a[1]
            l = math.hypot(dx, dy) or 1.0
            nx, ny = -dy / l, dx / l
            left.append((p[0] + nx * thickness / 2, p[1] + ny * thickness / 2))
            right.append((p[0] - nx * thickness / 2, p[1] - ny * thickness / 2))
        return self.prism(name, left + right[::-1], z0, z1, material, chamfer)

    def cut(self, target, cutter, inner_material=None):
        """Boolean difference. The cavity takes the cutter's material."""
        mod = target.modifiers.new("cut", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = "EXACT"
        mod.material_mode = "TRANSFER"
        mod.object = cutter
        cutter.hide_render = True
        cutter.hide_viewport = True
        self.objects.remove(cutter)
        bpy.context.view_layer.objects.active = target
        target.select_set(True)
        bpy.ops.object.modifier_apply(modifier=mod.name)
        target.select_set(False)
        bpy.data.objects.remove(cutter)


def restore_normals(ob, original):
    """Booleans scatter new vertices over smooth panels, and their recomputed normals streak. Faces
    still lying on the uncut surface take their normals back from `original`; cut walls keep their own."""
    from mathutils.bvhtree import BVHTree
    from mathutils.interpolate import poly_3d_calc
    original.calc_loop_triangles()
    tris = original.loop_triangles
    source_n = original.corner_normals
    bvh = BVHTree.FromPolygons([v.co for v in original.vertices], [t.vertices for t in tris])
    me = ob.data
    normals = [n.vector.copy() for n in me.corner_normals]
    for poly in me.polygons:
        if bvh.find_nearest(poly.center)[3] > 1e-5:
            continue
        for li in poly.loop_indices:
            p = me.vertices[me.loops[li].vertex_index].co
            loc, _, idx, _ = bvh.find_nearest(p + (poly.center - p) * 0.02)
            t = tris[idx]
            w = poly_3d_calc([original.vertices[i].co for i in t.vertices], loc)
            normals[li] = sum((source_n[t.loops[k]].vector * w[k] for k in range(3)), Vector()).normalized()
    me.normals_split_custom_set(normals)


def mirrored(half):
    """Closes a half cross-section (top to bottom on the +Z side) by mirroring it onto -Z."""
    left = [(y, -z) for y, z in reversed(half) if abs(z) > 1e-6]
    return list(half) + left


MATERIALS = {}


def make_material(name, base, worn, rough, worn_rough, metal, worn_metal, wear, bump, bump_scale, bevel=0.0012):
    """A Principled material with edge wear driven by the Bevel node, plus output sockets for baking."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    L = nt.links.new

    tc = N("ShaderNodeTexCoord")
    geo = N("ShaderNodeNewGeometry")
    bev = N("ShaderNodeBevel")
    bev.samples = 6
    bev.inputs["Radius"].default_value = bevel

    dot = N("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    L(bev.outputs[0], dot.inputs[0])
    L(geo.outputs["Normal"], dot.inputs[1])  # the smooth normal, so curved panels do not read as edges
    inv = N("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    L(dot.outputs["Value"], inv.inputs[1])

    # Edge mask broken up by noise, plus a few scattered scuffs on flat areas.
    edge_noise = N("ShaderNodeTexNoise")
    edge_noise.inputs["Scale"].default_value = 220.0
    edge_noise.inputs["Detail"].default_value = 6.0
    L(tc.outputs["Object"], edge_noise.inputs["Vector"])
    scuff_noise = N("ShaderNodeTexNoise")
    scuff_noise.inputs["Scale"].default_value = 70.0
    scuff_noise.inputs["Detail"].default_value = 8.0
    scuff_noise.inputs["Roughness"].default_value = 0.65
    L(tc.outputs["Object"], scuff_noise.inputs["Vector"])

    mul = N("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    mul.inputs[1].default_value = 16.0 * wear
    L(inv.outputs[0], mul.inputs[0])
    mul2 = N("ShaderNodeMath")
    mul2.operation = "MULTIPLY"
    L(mul.outputs[0], mul2.inputs[0])
    L(edge_noise.outputs[0], mul2.inputs[1])
    scuff = N("ShaderNodeMapRange")
    scuff.inputs["From Min"].default_value = 0.68
    scuff.inputs["From Max"].default_value = 0.76
    scuff.inputs["To Max"].default_value = 0.22 * wear
    L(scuff_noise.outputs[0], scuff.inputs["Value"])
    add = N("ShaderNodeMath")
    add.operation = "ADD"
    add.use_clamp = True
    L(mul2.outputs[0], add.inputs[0])
    L(scuff.outputs[0], add.inputs[1])

    # Colour variation so large flat panels are not one value.
    blotch = N("ShaderNodeTexNoise")
    blotch.inputs["Scale"].default_value = 28.0
    blotch.inputs["Detail"].default_value = 7.0
    L(tc.outputs["Object"], blotch.inputs["Vector"])
    tone = N("ShaderNodeMapRange")
    tone.inputs["From Min"].default_value = 0.3
    tone.inputs["From Max"].default_value = 0.7
    tone.inputs["To Min"].default_value = 0.8
    tone.inputs["To Max"].default_value = 1.25
    L(blotch.outputs[0], tone.inputs["Value"])

    base_mix = N("ShaderNodeVectorMath")
    base_mix.operation = "SCALE"
    base_mix.inputs[0].default_value = base[:3]
    L(tone.outputs[0], base_mix.inputs["Scale"])
    col = N("ShaderNodeMix")
    col.data_type = "RGBA"
    socket = lambda sockets, identifier: next(x for x in sockets if x.identifier == identifier)
    socket(col.inputs, "B_Color").default_value = (*worn, 1)
    L(add.outputs[0], socket(col.inputs, "Factor_Float"))
    L(base_mix.outputs[0], socket(col.inputs, "A_Color"))

    r_noise = N("ShaderNodeMapRange")
    r_noise.inputs["From Min"].default_value = 0.3
    r_noise.inputs["From Max"].default_value = 0.7
    r_noise.inputs["To Min"].default_value = rough - 0.07
    r_noise.inputs["To Max"].default_value = rough + 0.07
    L(blotch.outputs[0], r_noise.inputs["Value"])
    r_mix = N("ShaderNodeMix")
    socket(r_mix.inputs, "B_Float").default_value = worn_rough
    L(add.outputs[0], socket(r_mix.inputs, "Factor_Float"))
    L(r_noise.outputs[0], socket(r_mix.inputs, "A_Float"))

    me_mix = N("ShaderNodeMix")
    socket(me_mix.inputs, "A_Float").default_value = metal
    socket(me_mix.inputs, "B_Float").default_value = worn_metal
    L(add.outputs[0], socket(me_mix.inputs, "Factor_Float"))

    micro = N("ShaderNodeTexNoise")
    micro.inputs["Scale"].default_value = bump_scale
    micro.inputs["Detail"].default_value = 4.0
    L(tc.outputs["Object"], micro.inputs["Vector"])
    bmp = N("ShaderNodeBump")
    bmp.inputs["Strength"].default_value = bump
    bmp.inputs["Distance"].default_value = 0.0015
    L(micro.outputs[0], bmp.inputs["Height"])
    L(bev.outputs[0], bmp.inputs["Normal"])

    ao = N("ShaderNodeAmbientOcclusion")
    ao.samples = 12
    ao.inputs["Distance"].default_value = 0.025

    bsdf = N("ShaderNodeBsdfPrincipled")
    L(socket(col.outputs, "Result_Color"), bsdf.inputs["Base Color"])
    L(r_mix.outputs[0], bsdf.inputs["Roughness"])
    L(me_mix.outputs[0], bsdf.inputs["Metallic"])
    L(bmp.outputs[0], bsdf.inputs["Normal"])

    emit = N("ShaderNodeEmission")
    out = N("ShaderNodeOutputMaterial")
    L(bsdf.outputs[0], out.inputs[0])
    tex = N("ShaderNodeTexImage")
    nt.nodes.active = tex
    m["bake"] = {"color": col.name, "rough": r_mix.name, "metal": me_mix.name, "ao": ao.name, "bsdf": bsdf.name, "emit": emit.name, "out": out.name, "tex": tex.name}
    return m


def set_bake(m, channel, image):
    nt = m.node_tree
    names = m["bake"]
    out = nt.nodes[names["out"]]
    emit = nt.nodes[names["emit"]]
    nt.nodes[names["tex"]].image = image
    nt.nodes.active = nt.nodes[names["tex"]]
    if channel == "normal":
        nt.links.new(nt.nodes[names["bsdf"]].outputs[0], out.inputs[0])
        return
    socket = {
        "albedo": lambda: next(x for x in nt.nodes[names["color"]].outputs if x.identifier == "Result_Color"),
        "rough": lambda: nt.nodes[names["rough"]].outputs[0],
        "metal": lambda: nt.nodes[names["metal"]].outputs[0],
        "ao": lambda: nt.nodes[names["ao"]].outputs["AO"],
    }[channel]()
    nt.links.new(socket, emit.inputs["Color"])
    nt.links.new(emit.outputs[0], out.inputs[0])


def model_mp5(b):
    """An MP5A3 with its retractable stock collapsed. Real figures: 550 mm long collapsed, 225 mm
    barrel, 50 mm wide. Origin: x = 0 at the back of the receiver, y = 0 on the bore."""
    # ---- receiver: a stamped tube with a squared lower half and a rib along each side
    half = [(0.0465, 0.0), (0.0450, 0.0085), (0.0395, 0.0160), (0.0310, 0.0205), (0.0190, 0.0215), (0.0170, 0.0232), (0.0125, 0.0232),
            (0.0105, 0.0215), (-0.0100, 0.0215), (-0.0255, 0.0215), (-0.0310, 0.0185), (-0.0330, 0.0)]
    section = mirrored(half)
    # Nose of the receiver: closes down onto the cocking tube, the lower half ends at the trunnion.
    nose = [(y * 0.92, z * 0.92) for y, z in section]
    rec = b.loft("receiver", [(0.0, section), (0.208, section), (0.216, nose)], "steel", crease=30)
    uncut = rec.data.copy()

    port = b.box("port_cut", (0.086, 0.0015, 0.0115), (0.152, 0.0235, 0.04), "cavity")
    b.cut(rec, port)
    # Claw-mount dimples pressed into the shoulders, in the classic HK spacing
    for x in (0.072, 0.118, 0.172):
        for sign in (-1, 1):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=0.0042, location=(x, 0.0445, sign * 0.0118))
            s = bpy.context.active_object
            s.data.materials.append(MATERIALS["steel"])
            b.objects.append(s)
            b.cut(rec, s)
    restore_normals(rec, uncut)

    b.box("bolt", (0.086, 0.0015, 0.0035), (0.152, 0.0235, 0.0120), "bare")
    b.prism("deflector", [(0.152, 0.002), (0.163, 0.002), (0.163, 0.024), (0.152, 0.024)], 0.0205, 0.0262, "steel", chamfer=0.0012)
    b.cylinder("back_plate", (-0.012, 0.012, 0), (0.0, 0.012, 0), 0.0265, "steel", segments=28)
    b.box("back_lower", (-0.012, -0.033, -0.019), (0.002, 0.008, 0.019), "steel", chamfer=0.0015)

    # ---- barrel, cocking tube, handguard
    b.lathe("cocking_tube", [(0.205, 0.0138), (0.214, 0.0138), (0.2145, 0.0125), (0.441, 0.0125), (0.441, 0.0138), (0.452, 0.0138), (0.4535, 0.0122), (0.4535, 0.0)],
            "steel", centre=(0.0300, 0.0), segments=32)
    slot = b.box("slot_cut", (0.235, 0.0255, -0.04), (0.392, 0.0318, 0.0), "cavity")
    # (the slot is cut through the tube on the left side, where the handle runs)
    tube = next(o for o in b.objects if o.name == "cocking_tube")
    uncut = tube.data.copy()
    b.cut(tube, slot)
    restore_normals(tube, uncut)

    b.lathe("barrel", [(0.380, 0.0095), (0.470, 0.0095), (0.4705, 0.0088), (0.5005, 0.0088), (0.501, 0.0105), (0.5235, 0.0105), (0.5255, 0.0095),
                       (0.5300, 0.0088), (0.5300, 0.0052), (0.5250, 0.0048), (0.5250, 0.0)], "gunmetal", segments=32)
    for i in range(3):  # three-lug muzzle attachment
        a = math.radians(90 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        b.loft("lug%d" % i, [(x, [(c * 0.0098 - s * 0.0034, s * 0.0098 + c * 0.0034), (c * 0.0132 - s * 0.0034, s * 0.0132 + c * 0.0034),
                                  (c * 0.0132 + s * 0.0034, s * 0.0132 - c * 0.0034), (c * 0.0098 + s * 0.0034, s * 0.0098 - c * 0.0034)])
                             for x in (0.5065, 0.5165)], "gunmetal", crease=20)

    # Ribbed polymer handguard: a U below the tube, tapering toward the front
    guard_half = [(0.0205, 0.0), (0.0205, 0.0100), (0.0170, 0.0165), (0.0140, 0.0210), (0.0098, 0.0222), (0.0062, 0.0200), (0.0030, 0.0222), (-0.0008, 0.0200), (-0.0042, 0.0222),
                  (-0.0080, 0.0200), (-0.0115, 0.0222), (-0.0165, 0.0200), (-0.0235, 0.0145), (-0.0265, 0.0075), (-0.0275, 0.0)]
    guard = mirrored(guard_half)
    scale_at = lambda k_y, k_z: [(0.0205 + (y - 0.0205) * k_y, z * k_z) for y, z in guard]
    b.loft("handguard", [(0.2165, scale_at(0.93, 0.93)), (0.222, guard), (0.325, scale_at(0.965, 0.97)), (0.398, scale_at(0.90, 0.92)), (0.404, scale_at(0.83, 0.84))],
           "polymer", crease=38)
    # Forward sling-loop clip of the handguard
    b.lathe("handguard_cap", [(0.404, 0.0110), (0.412, 0.0130), (0.419, 0.0130), (0.420, 0.0098)], "steel", segments=32)

    # ---- front sight block and hooded post
    block = [(0.432, -0.0135), (0.462, -0.0135), (0.462, 0.0145), (0.455, 0.0465), (0.439, 0.0465), (0.432, 0.0200)]
    b.prism("sight_block", block, -0.0110, 0.0110, "steel", chamfer=0.0016)
    b.lathe("sight_hood", [(0.4400, 0.0150), (0.4400, 0.0172), (0.4570, 0.0172), (0.4570, 0.0150)], "steel", centre=(0.0590, 0.0), segments=32, closed=True)
    b.box("sight_web", (0.4410, 0.0440, -0.0060), (0.4555, 0.0475, 0.0060), "steel")
    b.box("sight_post", (0.4480, 0.0440, -0.0011), (0.4502, 0.0605, 0.0011), "steel")

    # ---- cocking handle, folded up and out on the left
    b.cylinder("handle_arm", (0.312, 0.031, -0.008), (0.306, 0.046, -0.034), 0.0034, "steel")
    b.cylinder("handle_knob", (0.298, 0.0445, -0.033), (0.316, 0.0475, -0.035), 0.0058, "polymer", segments=16)
    b.prism("handle_slider", [(0.296, 0.0265), (0.322, 0.0265), (0.322, 0.0315), (0.296, 0.0315)], -0.0145, -0.008, "steel")

    # ---- rear drum sight
    b.box("sight_base", (0.022, 0.0455, -0.0125), (0.060, 0.0505, 0.0125), "steel", chamfer=0.0012)
    drum = b.cylinder("drum", (0.040, 0.0505, 0), (0.040, 0.0690, 0), 0.0150, "steel", segments=28)
    peep = b.cylinder("peep_cut", (0.010, 0.0618, 0), (0.070, 0.0618, 0), 0.0024, "cavity", segments=12)
    b.cut(drum, peep)
    for sign in (-1, 1):
        wing = [(0.024, 0.0500), (0.056, 0.0500), (0.052, 0.0660), (0.030, 0.0660)]
        b.prism("sight_wing", wing, sign * 0.0160 - 0.0013, sign * 0.0160 + 0.0013, "steel", chamfer=0.0005)
    b.cylinder("drum_cap", (0.040, 0.0690, 0), (0.040, 0.0705, 0), 0.0105, "steel", segments=20)

    # ---- trigger group: polymer housing, grip, guard
    housing = [(-0.0040, -0.0300), (0.1200, -0.0300), (0.1200, -0.0440), (0.1120, -0.0500), (0.0700, -0.0520), (0.0130, -0.0580), (-0.0010, -0.0440)]
    b.prism("trigger_housing", housing, -0.0200, 0.0200, "polymer", chamfer=0.0018)
    grip = [(0.0720, -0.0470), (0.0690, -0.0660), (0.0640, -0.0760), (0.0640, -0.0850), (0.0570, -0.0960), (0.0570, -0.1050), (0.0500, -0.1170),
            (0.0480, -0.1310), (0.0440, -0.1390), (0.0090, -0.1370), (0.0030, -0.1300), (0.0040, -0.1050), (0.0110, -0.0780), (0.0130, -0.0580), (0.0040, -0.0440), (0.0100, -0.0370), (0.0640, -0.0370)]
    b.prism("grip", chaikin(grip, 3), -0.0165, 0.0165, "polymer_grip", chamfer=0.0052, segments=4, crease=50)
    guard_path = [(0.0690, -0.0530), (0.0690, -0.0680), (0.0740, -0.0775), (0.0860, -0.0815), (0.1080, -0.0790), (0.1175, -0.0680), (0.1180, -0.0460)]
    b.strip("trigger_guard", guard_path, 0.0048, -0.0072, 0.0072, "polymer", chamfer=0.0014)
    trigger = [(0.0890, -0.0480), (0.0975, -0.0480), (0.0960, -0.0570), (0.0975, -0.0680), (0.0935, -0.0715), (0.0908, -0.0700), (0.0908, -0.0580)]
    b.prism("trigger", chaikin(trigger, 1), -0.0038, 0.0038, "bare", chamfer=0.0008)

    # Selector on the left, push pins through the housing
    b.prism("selector", [(0.0300, -0.0340), (0.0340, -0.0340), (0.0290, -0.0150), (0.0250, -0.0150)], -0.0232, -0.0212, "steel", chamfer=0.0004)
    b.cylinder("selector_hub", (0.0320, -0.0360, -0.0202), (0.0320, -0.0360, -0.0232), 0.0050, "steel")
    for x, y in ((0.0120, -0.0240), (0.1080, -0.0240)):
        b.cylinder("pin", (x, y, -0.0228), (x, y, 0.0228), 0.0034, "bare", segments=12)
    for x, y in ((0.0170, -0.0420), (0.1085, -0.0390), (0.0640, -0.0440)):
        b.cylinder("pin", (x, y, -0.0212), (x, y, 0.0212), 0.0024, "bare", segments=10)

    # ---- magazine well, release paddle, curved 30-round magazine
    well = [(0.1190, -0.0300), (0.1800, -0.0300), (0.1770, -0.0640), (0.1240, -0.0680)]
    b.prism("mag_well", well, -0.0178, 0.0178, "steel", chamfer=0.0014)
    b.prism("mag_paddle", [(0.1150, -0.0480), (0.1210, -0.0480), (0.1225, -0.0660), (0.1175, -0.0690)], -0.0085, 0.0085, "bare", chamfer=0.0008)
    b.cylinder("mag_button", (0.1130, -0.0380, 0.0190), (0.1130, -0.0380, 0.0222), 0.0048, "bare")

    r_rear, r_front = 0.335, 0.298
    cx, cy = 0.1285 + r_rear, -0.0500
    span = 0.172 / r_rear
    arc = lambda r, t: (cx - r * math.cos(t * span), cy - r * math.sin(t * span))
    steps = 8
    rear = [arc(r_rear, i / steps) for i in range(steps + 1)]
    front = [arc(r_front, i / steps) for i in range(steps + 1)]
    b.prism("magazine", rear + front[::-1], -0.0118, 0.0118, "mag", chamfer=0.0016, crease=45)
    r_mid = (r_rear + r_front) / 2
    for sign in (-1, 1):
        rib = [arc(r_mid + 0.0065, 0.03 + 0.92 * i / steps) for i in range(steps + 1)]
        rib2 = [arc(r_mid - 0.0065, 0.03 + 0.92 * i / steps) for i in range(steps + 1)]
        z0, z1 = (0.0100, 0.0132) if sign > 0 else (-0.0132, -0.0100)
        b.prism("mag_rib", rib + rib2[::-1], z0, z1, "mag", chamfer=0.0009, crease=45)
    p0, p1 = arc(r_rear + 0.002, 1.0), arc(r_front - 0.002, 1.0)
    p2, p3 = arc(r_front - 0.002, 1.035), arc(r_rear + 0.002, 1.035)
    b.prism("mag_floor", [p0, p1, p2, p3], -0.0140, 0.0140, "steel", chamfer=0.0012)

    # ---- A3 retractable stock: two pressed rails, a yoke and a rubber butt
    for sign in (-1, 1):
        z = sign * 0.0262
        b.cylinder("stock_sleeve", (-0.003, 0.0120, z), (0.0550, 0.0120, z), 0.0058, "steel", segments=14)
        b.cylinder("stock_rail", (-0.0310, 0.0120, z), (-0.003, 0.0120, z), 0.0046, "gunmetal", segments=14)
        b.box("sleeve_web", (0.002, 0.0085, min(sign * 0.0215, z)), (0.050, 0.0155, max(sign * 0.0215, z)), "steel")
    b.box("yoke", (-0.0350, 0.0040, -0.0300), (-0.0220, 0.0200, 0.0300), "steel", chamfer=0.0014)
    butt = [(-0.1610, 0.0440), (-0.1700, 0.0500), (-0.1840, 0.0460), (-0.1885, 0.0200), (-0.1860, -0.0350), (-0.1885, -0.0780), (-0.1820, -0.0890), (-0.1680, -0.0860), (-0.1625, -0.0700), (-0.1590, -0.0200), (-0.1590, 0.0200)]
    butt = [(x + 0.135, y) for x, y in butt]
    b.prism("butt_plate", chaikin(butt, 3), -0.0175, 0.0175, "rubber", chamfer=0.0050, segments=4, crease=50)


def start_modelled_gun(samples):
    """An empty scene set up for baking, with the shared materials."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.bake_type = "EMIT"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = "GPU"
    except Exception as e:
        print("baking on the CPU:", e)

    MATERIALS.clear()
    black = (0.018, 0.018, 0.020, 1)
    steel_worn = (0.42, 0.42, 0.41)
    MATERIALS["steel"] = make_material("steel", black, steel_worn, 0.44, 0.32, 0.65, 1.0, wear=1.0, bump=0.06, bump_scale=2600)
    MATERIALS["gunmetal"] = make_material("gunmetal", (0.045, 0.045, 0.048, 1), (0.5, 0.5, 0.49), 0.36, 0.27, 1.0, 1.0, wear=0.7, bump=0.03, bump_scale=3000)
    MATERIALS["bare"] = make_material("bare", (0.20, 0.20, 0.205, 1), (0.55, 0.55, 0.54), 0.33, 0.25, 1.0, 1.0, wear=0.5, bump=0.03, bump_scale=3000)
    MATERIALS["mag"] = make_material("mag", (0.012, 0.012, 0.014, 1), steel_worn, 0.50, 0.35, 0.8, 1.0, wear=0.7, bump=0.05, bump_scale=2200)
    MATERIALS["polymer"] = make_material("polymer", (0.014, 0.014, 0.015, 1), (0.08, 0.08, 0.08), 0.56, 0.42, 0.0, 0.0, wear=0.5, bump=0.14, bump_scale=2400, bevel=0.0014)
    MATERIALS["polymer_grip"] = make_material("polymer_grip", (0.014, 0.014, 0.015, 1), (0.07, 0.07, 0.07), 0.66, 0.5, 0.0, 0.0, wear=0.4, bump=0.7, bump_scale=1300, bevel=0.0014)
    MATERIALS["rubber"] = make_material("rubber", (0.012, 0.012, 0.012, 1), (0.05, 0.05, 0.05), 0.82, 0.7, 0.0, 0.0, wear=0.3, bump=0.5, bump_scale=1100, bevel=0.0018)
    MATERIALS["cavity"] = make_material("cavity", (0.006, 0.006, 0.006, 1), (0.03, 0.03, 0.03), 0.7, 0.6, 0.6, 0.6, wear=0.0, bump=0.0, bump_scale=800)
    MATERIALS["brass"] = make_material("brass", (0.62, 0.40, 0.13, 1), (0.8, 0.62, 0.3), 0.30, 0.22, 1.0, 1.0, wear=0.3, bump=0.02, bump_scale=3000)
    MATERIALS["cloth"] = make_material("cloth", (0.050, 0.058, 0.027, 1), (0.13, 0.14, 0.085), 0.88, 0.8, 0.0, 0.0, wear=0.45, bump=0.9, bump_scale=2600, bevel=0.002)
    MATERIALS["olive_paint"] = make_material("olive_paint", (0.042, 0.052, 0.022, 1), (0.34, 0.34, 0.31), 0.62, 0.36, 0.0, 1.0, wear=0.8, bump=0.1, bump_scale=2800, bevel=0.0009)
    MATERIALS["marking"] = make_material("marking", (0.62, 0.46, 0.04, 1), (0.34, 0.34, 0.31), 0.6, 0.36, 0.0, 1.0, wear=0.6, bump=0.08, bump_scale=2800, bevel=0.0007)
    MATERIALS["webbing"] = make_material("webbing", (0.032, 0.037, 0.018, 1), (0.10, 0.11, 0.07), 0.82, 0.75, 0.0, 0.0, wear=0.35, bump=0.8, bump_scale=3400, bevel=0.0012)
    return scene


def finish_modelled_gun(b, scene, name, texture, points, bake_size, samples, metal=0.5, rough=1.25):
    """Merges what the Builder made, unwraps and bakes it, and writes the glTF."""
    objs = b.objects
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = texture
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.dissolve_degenerate(threshold=1e-6)
    bpy.ops.uv.smart_project(angle_limit=math.radians(42), island_margin=0.0, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(rotate=True, margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")

    world = bpy.data.worlds.new("bake")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
    world.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    scene.world = world

    results = {}
    for channel in ("albedo", "rough", "metal", "ao", "normal"):
        img = bpy.data.images.new("bake_" + channel, bake_size, bake_size, alpha=False, float_buffer=True)
        img.colorspace_settings.name = "Non-Color"
        for m in ob.data.materials:
            set_bake(m, channel, img)
        scene.cycles.samples = 16 if channel == "normal" else samples
        scene.render.bake.margin = 10
        scene.render.bake.use_clear = True
        if channel == "normal":
            scene.render.bake.normal_space = "TANGENT"
            bpy.ops.object.bake(type="NORMAL", margin=10, use_clear=True)
        else:
            bpy.ops.object.bake(type="EMIT", margin=10, use_clear=True)
        results[channel] = image_to_array(img)
        print("baked", channel, flush=True)

    linear = np.clip(results["albedo"][..., :3], 0, 1)
    albedo = np.where(linear <= 0.0031308, linear * 12.92, 1.055 * np.power(linear, 1 / 2.4) - 0.055)
    ao = np.clip(results["ao"][..., 0], 0, 1) * 0.65 + 0.35
    ts = TextureSet(texture, albedo, results["normal"], orm(ao, np.clip(results["rough"][..., 0], 0, 1), np.clip(results["metal"][..., 0], 0, 1)), bake_size, metal=metal, rough=rough)

    # Weapon space already: identity axes.
    parts = collect([ob], Matrix.Identity(4), 1.0, only)
    write_gltf(name, parts, {"main": ts})
    report(name, parts, points["grip"], points["muzzle"], points["support"])


def build_mp5(bake_size=2048, samples=48):
    scene = start_modelled_gun(samples)
    b = Builder()
    model_mp5(b)
    finish_modelled_gun(b, scene, "mp5_smg", "mp5", MP5_POINTS, bake_size, samples)


def model_m249(b):
    """An M249 SAW with a 100-round soft pouch. Real figures: 1041 mm long, 465 mm barrel. Origin: x = 0 at
    the back of the receiver, y = 0 on the bore, +Z the gunner's right. The belt feeds in from the left."""
    # ---- receiver: a long stamped box, deeper than it is wide
    outline = [(0.0, -0.040), (0.012, -0.048), (0.395, -0.048), (0.402, -0.040), (0.402, 0.014), (0.395, 0.018), (0.008, 0.018), (0.0, 0.010)]
    b.prism("receiver", outline, -0.030, 0.030, "steel", chamfer=0.0022)
    for sign in (-1, 1):
        # Pressed rib along each side, and the rivets holding the trunnion and trigger housing
        z0, z1 = (0.0295, 0.0325) if sign > 0 else (-0.0325, -0.0295)
        b.box("side_rib", (0.010, -0.0185, z0), (0.385, -0.0115, z1), "steel", chamfer=0.0008)
        for x, y in ((0.030, -0.034), (0.070, -0.034), (0.110, -0.034), (0.320, -0.034), (0.350, -0.034), (0.380, -0.034),
                     (0.320, 0.004), (0.350, 0.004), (0.380, 0.004), (0.030, 0.004)):
            b.cylinder("rivet", (x, y, sign * 0.0295), (x, y, sign * 0.0322), 0.0036, "bare", segments=10)
    b.box("back_plate", (-0.010, -0.044, -0.026), (0.003, 0.016, 0.026), "steel", chamfer=0.0018)
    b.cylinder("takedown_pin", (0.014, -0.026, -0.0335), (0.014, -0.026, 0.0335), 0.0042, "bare", segments=12)

    # Cocking handle in its slot on the right
    b.box("cocking_slot", (0.170, -0.0090, 0.0296), (0.360, -0.0030, 0.0306), "cavity")
    b.box("cocking_block", (0.250, -0.0105, 0.030), (0.272, -0.0015, 0.039), "steel", chamfer=0.0012)
    b.cylinder("cocking_handle", (0.261, -0.006, 0.038), (0.261, -0.006, 0.060), 0.0052, "gunmetal", segments=14)

    # ---- feed cover: hinged at the front, the highest part of the gun, with a rail along it
    cover = [(0.055, 0.018), (0.300, 0.018), (0.300, 0.038), (0.288, 0.049), (0.100, 0.049), (0.066, 0.036)]
    b.prism("feed_cover", cover, -0.035, 0.035, "steel", chamfer=0.0035, segments=2)
    for z in (-0.024, 0.024):  # stiffening swages pressed into the lid
        b.box("cover_swage", (0.110, 0.0485, z - 0.003), (0.280, 0.0505, z + 0.003), "steel", chamfer=0.0007)
    b.cylinder("cover_hinge", (0.293, 0.024, -0.038), (0.293, 0.024, 0.038), 0.0052, "gunmetal", segments=14)
    b.box("rail_base", (0.112, 0.049, -0.0105), (0.276, 0.0535, 0.0105), "gunmetal", chamfer=0.0007)
    x = 0.116
    while x < 0.272:  # 1913 rail: a tooth every 10 mm
        b.prism("rail_tooth", [(x, 0.0535), (x + 0.0052, 0.0535), (x + 0.0052, 0.0572), (x, 0.0572)], -0.0105, 0.0105, "gunmetal", chamfer=0.0006)
        x += 0.010
    b.box("cover_latch", (0.070, 0.028, -0.039), (0.086, 0.036, 0.039), "bare", chamfer=0.0011)

    # Feed tray lip showing under the cover on the left, where the belt comes in
    b.box("feed_tray", (0.172, 0.0030, -0.044), (0.268, 0.0090, -0.029), "bare", chamfer=0.0008)
    b.box("feed_guide", (0.172, 0.0090, -0.041), (0.178, 0.0240, -0.029), "steel")
    b.box("feed_guide", (0.262, 0.0090, -0.041), (0.268, 0.0240, -0.029), "steel")

    # Magazine well for rifle magazines, closed by its dust cover, jutting out under the tray
    b.box("mag_well", (0.190, -0.047, -0.060), (0.252, -0.006, -0.029), "steel", chamfer=0.0018)
    b.box("well_cover", (0.194, -0.0505, -0.058), (0.248, -0.047, -0.032), "bare", chamfer=0.0007)

    # Rear sight: base and folded ladder
    b.box("sight_base", (0.012, 0.018, -0.0125), (0.050, 0.023, 0.0125), "steel", chamfer=0.001)
    for sign in (-1, 1):
        b.box("sight_cheek", (0.016, 0.023, sign * 0.0100 - 0.0014), (0.046, 0.033, sign * 0.0100 + 0.0014), "steel")
    b.prism("sight_leaf", [(0.024, 0.023), (0.029, 0.023), (0.040, 0.047), (0.035, 0.047)], -0.0072, 0.0072, "gunmetal", chamfer=0.0005)
    leaf = b.objects[-1]
    hole = b.box("leaf_cut", (0.020, 0.0355, -0.0030), (0.050, 0.0425, 0.0030), "cavity")
    b.cut(leaf, hole)

    # ---- barrel, flash hider, gas tube
    b.lathe("barrel", [(0.395, 0.0150), (0.580, 0.0135), (0.590, 0.0118), (0.690, 0.0112), (0.690, 0.0)], "gunmetal", segments=28)
    hider = b.lathe("flash_hider", [(0.680, 0.0118), (0.684, 0.0135), (0.690, 0.0135), (0.692, 0.0118), (0.702, 0.0118), (0.706, 0.0130), (0.744, 0.0130),
                                    (0.748, 0.0118), (0.748, 0.0078), (0.738, 0.0060), (0.738, 0.0)], "gunmetal", segments=32)
    uncut = hider.data.copy()
    for i in range(3):  # six long slots: three through-cuts rotated around the bore
        a = i * math.pi / 3 + math.pi / 6
        slot = b.box("slot_cut", (0.710, -0.0022, -0.02), (0.738, 0.0022, 0.02), "cavity")
        slot.rotation_euler = (a, 0, 0)
        bpy.context.view_layer.update()
        b.cut(hider, slot)
    restore_normals(hider, uncut)

    b.lathe("gas_tube", [(0.395, 0.0125), (0.600, 0.0125)], "steel", centre=(-0.0310, 0.0), segments=20)

    # ---- heat shield: a stamped half shell over the barrel, with slots along each shoulder
    angles = [math.radians(-104 + 208 * i / 20) for i in range(21)]
    outer = [(0.024 * math.cos(a), 0.024 * math.sin(a)) for a in angles]
    inner = [(y * 0.90, z * 0.90) for y, z in outer]
    shell = outer + inner[::-1]
    shield = b.loft("heat_shield", [(0.398, shell), (0.575, [(y * 0.94, z * 0.94) for y, z in shell])], "steel", crease=50)
    uncut = shield.data.copy()
    for i in range(6):
        x = 0.414 + i * 0.026
        for sign in (-1, 1):
            vent = b.box("vent_cut", (x, 0.006, -0.0065), (x + 0.015, 0.040, 0.0065), "cavity")
            vent.rotation_euler = (sign * math.radians(42), 0, 0)
            bpy.context.view_layer.update()
            b.cut(shield, vent)
    restore_normals(shield, uncut)
    b.lathe("shield_band", [(0.393, 0.0165), (0.400, 0.0165)], "steel", segments=24)

    # ---- carrying handle: a collar on the barrel and a polymer grip swung up over the left shoulder
    b.lathe("handle_collar", [(0.378, 0.0165), (0.380, 0.0190), (0.392, 0.0190), (0.394, 0.0165)], "steel", segments=24)
    b.cylinder("handle_arm", (0.386, 0.012, -0.012), (0.392, 0.040, -0.044), 0.0048, "steel", segments=12)
    b.cylinder("handle_grip", (0.388, 0.0385, -0.0425), (0.500, 0.0435, -0.0475), 0.0115, "polymer_grip", segments=16)
    for x, y, z in ((0.3875, 0.0385, -0.0425), (0.5005, 0.0435, -0.0475)):
        b.cylinder("handle_cap", (x - 0.0015, y, z), (x + 0.0015, y, z), 0.0125, "steel", segments=16)

    # ---- lower handguard: ribbed polymer around the gas tube, the off hand's home
    half = [(-0.0115, 0.0), (-0.0115, 0.0270), (-0.0170, 0.0310), (-0.0225, 0.0290), (-0.0265, 0.0310), (-0.0310, 0.0290), (-0.0350, 0.0310), (-0.0395, 0.0290),
            (-0.0440, 0.0310), (-0.0490, 0.0285), (-0.0535, 0.0205), (-0.0560, 0.0090), (-0.0565, 0.0)]
    guard = mirrored(half)
    taper = lambda k: [(-0.0115 + (y + 0.0115) * k, z * k) for y, z in guard]
    b.loft("handguard", [(0.402, taper(0.97)), (0.408, guard), (0.520, taper(0.98)), (0.568, taper(0.91)), (0.575, taper(0.82))], "polymer", crease=38)

    # ---- gas block, regulator and front sight
    block = [(0.588, -0.0480), (0.640, -0.0480), (0.640, 0.0155), (0.632, 0.0185), (0.598, 0.0185), (0.588, 0.0135)]
    b.prism("gas_block", block, -0.0170, 0.0170, "steel", chamfer=0.0024)
    b.lathe("regulator", [(0.640, 0.0150), (0.650, 0.0150), (0.652, 0.0120), (0.668, 0.0120), (0.671, 0.0090), (0.671, 0.0)], "gunmetal", centre=(-0.0310, 0.0), segments=24)
    b.prism("sight_tower", [(0.600, 0.0185), (0.630, 0.0185), (0.624, 0.0480), (0.610, 0.0480)], -0.0085, 0.0085, "steel", chamfer=0.0012)
    for sign in (-1, 1):
        b.prism("sight_ear", [(0.605, 0.0185), (0.625, 0.0185), (0.622, 0.0640), (0.612, 0.0640)], sign * 0.0105 - 0.0016, sign * 0.0105 + 0.0016, "steel", chamfer=0.0005)
    b.box("sight_post", (0.6155, 0.0480, -0.0014), (0.6185, 0.0620, 0.0014), "bare")

    # ---- bipod: folded back under the handguard
    b.box("bipod_yoke", (0.576, -0.0665, -0.0200), (0.600, -0.0475, 0.0200), "steel", chamfer=0.0022)
    b.cylinder("bipod_hinge", (0.590, -0.0600, -0.0235), (0.590, -0.0600, 0.0235), 0.0052, "gunmetal", segments=14)
    for sign in (-1, 1):
        z = sign * 0.0150
        b.cylinder("bipod_upper", (0.588, -0.0640, z), (0.455, -0.0675, z), 0.0074, "steel", segments=14)
        b.cylinder("bipod_lower", (0.465, -0.0675, z), (0.345, -0.0700, z), 0.0052, "gunmetal", segments=14)
        b.lathe("bipod_clamp", [(0.450, 0.0084), (0.455, 0.0092), (0.468, 0.0092), (0.472, 0.0084)], "bare", centre=(-0.0676, z), segments=14)
        b.prism("bipod_foot", [(0.325, -0.0790), (0.350, -0.0770), (0.350, -0.0640), (0.325, -0.0650)], z - 0.0090, z + 0.0090, "gunmetal", chamfer=0.0014)

    # ---- trigger housing, pistol grip, guard and trigger (the same pattern as the MP5's)
    housing = [(0.052, -0.046), (0.178, -0.046), (0.178, -0.056), (0.170, -0.060), (0.122, -0.062), (0.062, -0.066), (0.050, -0.056)]
    b.prism("trigger_housing", housing, -0.0200, 0.0200, "polymer", chamfer=0.0018)
    grip = [(0.1220, -0.0560), (0.1190, -0.0660), (0.1140, -0.0760), (0.1140, -0.0850), (0.1070, -0.0960), (0.1070, -0.1050), (0.1000, -0.1170),
            (0.0980, -0.1310), (0.0940, -0.1390), (0.0590, -0.1370), (0.0530, -0.1300), (0.0540, -0.1050), (0.0610, -0.0780), (0.0630, -0.0620), (0.0540, -0.0520), (0.0640, -0.0480), (0.1140, -0.0480)]
    b.prism("grip", chaikin(grip, 3), -0.0165, 0.0165, "polymer_grip", chamfer=0.0052, segments=4, crease=50)
    guard_path = [(0.1190, -0.0590), (0.1190, -0.0700), (0.1240, -0.0790), (0.1360, -0.0830), (0.1580, -0.0805), (0.1675, -0.0700), (0.1680, -0.0570)]
    b.strip("trigger_guard", guard_path, 0.0052, -0.0085, 0.0085, "steel", chamfer=0.0014)
    trigger = [(0.1390, -0.0570), (0.1475, -0.0570), (0.1460, -0.0620), (0.1475, -0.0720), (0.1435, -0.0755), (0.1408, -0.0740), (0.1408, -0.0640)]
    b.prism("trigger", chaikin(trigger, 1), -0.0038, 0.0038, "bare", chamfer=0.0008)
    b.cylinder("safety", (0.1030, -0.0520, -0.0225), (0.1030, -0.0520, 0.0225), 0.0042, "bare", segments=12)

    # ---- fixed polymer stock with a rubber butt pad
    stock = [(0.0, 0.012), (-0.010, 0.014), (-0.120, 0.008), (-0.262, 0.018), (-0.282, 0.022), (-0.282, -0.126), (-0.262, -0.128), (-0.225, -0.118), (-0.110, -0.062), (-0.020, -0.044), (0.0, -0.042)]
    b.prism("stock", chaikin(stock, 2), -0.0205, 0.0205, "polymer", chamfer=0.0065, segments=3, crease=48)
    pad = [(-0.282, 0.022), (-0.292, 0.019), (-0.298, 0.006), (-0.300, -0.052), (-0.298, -0.112), (-0.292, -0.126), (-0.282, -0.128)]
    b.prism("butt_pad", chaikin(pad, 2), -0.0215, 0.0215, "rubber", chamfer=0.0045, segments=3, crease=50)
    for x in (-0.240, -0.222, -0.204):  # finger grooves under the cheek line, moulded into each side
        for sign in (-1, 1):
            z0, z1 = (0.0200, 0.0212) if sign > 0 else (-0.0212, -0.0200)
            b.box("stock_groove", (x, -0.060, z0), (x + 0.010, -0.014, z1), "rubber", chamfer=0.0004)

    # ---- 100-round nylon pouch hung under the feed, belt rising out of its top
    pouch = [(0.178, -0.054), (0.316, -0.054), (0.324, -0.070), (0.324, -0.182), (0.312, -0.196), (0.186, -0.196), (0.174, -0.182), (0.174, -0.070)]
    b.prism("pouch", chaikin(pouch, 2), -0.092, 0.026, "cloth", chamfer=0.012, segments=4, crease=60)
    flap = [(0.172, -0.050), (0.326, -0.050), (0.328, -0.066), (0.320, -0.100), (0.180, -0.100), (0.170, -0.066)]
    b.prism("pouch_flap", chaikin(flap, 1), 0.0265, 0.0300, "cloth", chamfer=0.0012, crease=60)
    for x in (0.208, 0.290):  # webbing straps with buckles, down the outer face and round the bottom
        b.box("strap", (x - 0.011, -0.158, 0.0295), (x + 0.011, -0.058, 0.0322), "webbing", chamfer=0.0008)
        b.box("buckle", (x - 0.014, -0.124, 0.0315), (x + 0.014, -0.106, 0.0352), "bare", chamfer=0.0009)
        b.box("strap_left", (x - 0.011, -0.158, -0.0955), (x + 0.011, -0.056, -0.0925), "webbing", chamfer=0.0008)
    # The belt's mouth, and the strap tying the pouch to the receiver
    b.box("pouch_mouth", (0.180, -0.0585, -0.094), (0.262, -0.0495, -0.060), "webbing", chamfer=0.0012)
    b.box("pouch_hanger", (0.170, -0.0545, -0.033), (0.176, -0.044, 0.024), "steel", chamfer=0.0012)
    b.box("pouch_hanger", (0.316, -0.0545, -0.033), (0.322, -0.044, 0.024), "steel", chamfer=0.0012)

    # ---- the belt: rounds lie along the bore, linked side by side, curving out over the magazine well
    path = [(0.0185, -0.0345), (0.0170, -0.0465), (0.0135, -0.0580), (0.0065, -0.0685), (-0.0035, -0.0770), (-0.0155, -0.0820),
            (-0.0280, -0.0825), (-0.0395, -0.0785), (-0.0490, -0.0720)]
    for i, (y, z) in enumerate(path):
        tip = 0.2450
        b.lathe("case", [(tip - 0.0570, 0.0048), (tip - 0.0200, 0.0046), (tip - 0.0150, 0.0034), (tip - 0.0118, 0.0031)], "brass", centre=(y, z), segments=12)
        b.lathe("bullet", [(tip - 0.0120, 0.0029), (tip - 0.0060, 0.0026), (tip - 0.0015, 0.0012), (tip, 0.0003)], "bare", centre=(y, z), segments=10)
        for x in (tip - 0.0450, tip - 0.0250):  # the two link loops around each round
            b.lathe("link", [(x, 0.0052), (x + 0.0065, 0.0052)], "steel", centre=(y, z), segments=12)
        if i + 1 < len(path):
            ny, nz = path[i + 1]
            x = tip - 0.0350
            b.cylinder("link_tie", (x, y, z), (x, ny, nz), 0.0018, "steel", segments=6)


def build_m249(bake_size=2048, samples=48):
    scene = start_modelled_gun(samples)
    b = Builder()
    model_m249(b)
    finish_modelled_gun(b, scene, "m249_lmg", "m249", M249_POINTS, bake_size, samples)


def model_frag(b):
    """An M67: a 64 mm steel ball, 90 mm tall with its fuze. The fuze points along +X, and the ball is
    centred on the origin. The game stands it upright through WeaponDef.modelRotation."""
    b.lathe("body", [(-0.0322, 0.0006), (-0.0310, 0.0092), (-0.0272, 0.0176), (-0.0200, 0.0254), (-0.0100, 0.0306), (0.0, 0.0320), (0.0100, 0.0306),
                     (0.0200, 0.0254), (0.0272, 0.0176), (0.0305, 0.0112), (0.0312, 0.0100)], "olive_paint", segments=32)
    # The yellow band and lettering stripe that mark it as high explosive
    b.lathe("band", [(0.0120, 0.0302), (0.0126, 0.0306), (0.0170, 0.0284), (0.0176, 0.0278)], "marking", segments=32)
    # Fuze: threaded neck, steel head, striker housing
    b.lathe("fuze", [(0.0300, 0.0108), (0.0345, 0.0108), (0.0350, 0.0126), (0.0470, 0.0120), (0.0500, 0.0096), (0.0560, 0.0082), (0.0580, 0.0004)], "gunmetal", segments=20)
    b.lathe("fuze_collar", [(0.0345, 0.0130), (0.0385, 0.0130)], "bare", segments=20)
    # Safety lever: a pressed strap from the fuze head, down the outside of the ball
    path = [(0.0500, 0.0125), (0.0530, 0.0190), (0.0470, 0.0240)]
    for i in range(9):
        a = math.radians(38 - i * 15)
        path.append((0.0345 * math.sin(a) + 0.0060, 0.0345 * math.cos(a) + 0.0020))
    b.strip("spoon", path, 0.0014, -0.0072, 0.0072, "olive_paint", chamfer=0.0004)
    b.box("spoon_hinge", (0.0430, 0.0100, -0.0082), (0.0480, 0.0150, 0.0082), "gunmetal", chamfer=0.0005)
    # Pin and pull ring, on the far side of the fuze
    b.cylinder("pin", (0.0440, 0.0030, 0.0250), (0.0440, 0.0030, -0.0165), 0.0011, "bare", segments=8)
    centre, radius = (0.0440, -0.0100, -0.0300), 0.0130
    for i in range(16):
        t0, t1 = 2 * math.pi * i / 16, 2 * math.pi * (i + 1) / 16
        p = lambda t: (centre[0], centre[1] + radius * math.cos(t), centre[2] + radius * math.sin(t))
        b.cylinder("ring", p(t0), p(t1), 0.0011, "bare", segments=6)


def build_frag(bake_size=1024, samples=48):
    scene = start_modelled_gun(samples)
    b = Builder()
    model_frag(b)
    finish_modelled_gun(b, scene, "frag_grenade", "frag", FRAG_POINTS, bake_size, samples)


BUILDERS = {"m4_carbine": build_m4, "ak_rifle": build_ak, "desert_eagle": build_deagle, "mp5_smg": build_mp5, "m249_lmg": build_m249, "frag_grenade": build_frag}


if __name__ == "__main__":
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(BUILDERS)
    for name in wanted:
        BUILDERS[name]()
