"""Blender side of `Tools/build_veg_scans.py`: imports a scanned plant, rock or tree (glTF), and writes simplified
copies of its pieces as plain arrays for the Python side to finish.

Usage: Blender -b -P Tools/blender/veg_decimate.py -- <job.json>
The job lists outputs, each:
  {"src": "<model.gltf>", "nodes": ["<object name prefix>", ...] (all if empty), "out": "<file.npz>",
   "tris": [lod0, lod1], "solidify": metres (0: none), "cut": [x0, x1] (fraction of the width to keep), "planar": deg}
Each output npz has, per level of detail k: P{k} (n,3), N{k} (n,3), UV{k} (n,2), I{k} (m,), in glTF's axes (y up),
and the image the source material used for colour.
"""
import json
import math
import os
import sys

import bpy
import bmesh
from mathutils import Vector
import numpy as np

job = json.load(open(sys.argv[sys.argv.index("--") + 1:][0]))
cache = {}


def load(src):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    return [o for o in bpy.data.objects if o.type == "MESH"]


def slot_info(m):
    """A material's colour picture and whether it is cut out."""
    img = ""
    if m and m.use_nodes:
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image is not None:
                for l in n.outputs[0].links:
                    if l.to_socket.name == "Base Color" or l.to_node.type == "MIX":
                        img = bpy.path.abspath(n.image.filepath) or img
                if not img:
                    img = bpy.path.abspath(n.image.filepath)
    cut = bool(m) and (getattr(m, "blend_method", "OPAQUE") != "OPAQUE" or "leaf" in m.name.lower() or "frond" in m.name.lower()
                       or "foliage" in m.name.lower())
    return img, cut, (m.name if m else "")


materials = []


def arrays(o):
    """Triangles of an evaluated mesh as per-corner arrays, in glTF axes (Blender z up -> y up)."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = o.evaluated_get(dg)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    mw = o.matrix_world
    nm = mw.to_3x3().inverted().transposed()
    uv = me.uv_layers.active.data if me.uv_layers.active else None
    P, N, T, M = [], [], [], []
    slot_names = [s.material.name if s.material else "" for s in o.material_slots]
    try:
        cn = me.corner_normals
        def corner_n(li):
            return cn[li].vector
    except AttributeError:
        me.calc_normals_split()
        def corner_n(li):
            return me.loops[li].normal
    for tri in me.loop_triangles:
        for li in tri.loops:
            v = me.vertices[me.loops[li].vertex_index].co
            w = mw @ v
            n = (nm @ corner_n(li)).normalized()
            P.append((w.x, w.z, -w.y))
            N.append((n.x, n.z, -n.y))
            T.append((uv[li].uv.x, 1 - uv[li].uv.y) if uv else (0, 0))
            M.append(materials.index(slot_names[tri.material_index]) if slot_names and slot_names[tri.material_index] in materials else 0)
    ev.to_mesh_clear()
    P = np.array(P, np.float32).reshape(-1, 3)
    return (P, np.array(N, np.float32).reshape(-1, 3), np.array(T, np.float32).reshape(-1, 2), np.arange(len(P), dtype=np.uint32),
            np.array(M, np.int32))


for out in job["outputs"]:
    objs = load(out["src"])
    pre = out.get("nodes") or []
    if pre:
        objs = [o for o in objs if any(o.name.startswith(p) or (o.parent and o.parent.name.startswith(p)) for p in pre)]
    if not objs:
        print("nothing matched", out)
        continue
    materials, infos = [], []
    for ob in objs:
        for sl in ob.material_slots:
            if sl.material and sl.material.name not in materials:
                materials.append(sl.material.name)
                infos.append(slot_info(sl.material))
    # One object of everything wanted, its own transform applied.
    for o in bpy.data.objects:
        o.select_set(o in objs)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bb = np.array([v.co[:] for v in o.data.vertices])
    lo, hi = bb.min(0), bb.max(0)
    if out.get("cut"):
        # Keep a slice across the width (Blender x), closed off later by solidify's rim.
        f0, f1 = out["cut"]
        w = hi[0] - lo[0]
        x0, x1 = lo[0] + f0 * w, lo[0] + f1 * w
        bm = bmesh.new()
        bm.from_mesh(o.data)
        for plane_co, plane_no in (((x0, 0, 0), (-1, 0, 0)), ((x1, 0, 0), (1, 0, 0))):
            geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=plane_co, plane_no=plane_no, clear_outer=True)
        bm.to_mesh(o.data)
        bm.free()
    hull_front = None
    if out.get("hull"):
        # A closed rock: the convex hull of the piece (no cut face or open back can show), rounded and roughened (and,
        # with "wrap", its front pulled onto the scanned surface; that leaves overhangs once it is laid down, so the
        # rocks don't), wearing the scan's texture from the nearest point of it.
        src = o
        # The way the scanned face looks, from its own normals.
        front = Vector((0.0, 0.0, 0.0))
        for poly in src.data.polygons:
            front += poly.normal * poly.area
        front = front.normalized() if front.length > 1e-6 else Vector((0.0, -1.0, 0.0))
        bm = bmesh.new()
        bm.from_mesh(src.data)
        hull = bmesh.ops.convex_hull(bm, input=bm.verts[:])
        bm2 = bmesh.new()
        vmap = {}
        for f in [g for g in hull["geom"] if isinstance(g, bmesh.types.BMFace)]:
            vs = []
            for v in f.verts:
                if v not in vmap:
                    vmap[v] = bm2.verts.new(v.co)
                vs.append(vmap[v])
            try:
                bm2.faces.new(vs)
            except ValueError:
                pass
        bmesh.ops.triangulate(bm2, faces=bm2.faces[:])
        bmesh.ops.subdivide_edges(bm2, edges=bm2.edges[:], cuts=4, use_grid_fill=True)
        me = bpy.data.meshes.new("hull")
        bm2.to_mesh(me)
        bm.free()
        bm2.free()
        h = bpy.data.objects.new("hull", me)
        bpy.context.collection.objects.link(h)
        for m in src.data.materials:
            h.data.materials.append(m)
        h.data.uv_layers.new(name="UVMap")
        size = max(h.dimensions)
        # Round off the hull's flat facets, then roughen it at two scales.
        sm = h.modifiers.new("smooth", "SMOOTH")
        sm.factor = 0.8
        sm.iterations = 6
        cast = h.modifiers.new("cast", "CAST")
        cast.factor = 0.25
        for k, (scale, strength) in enumerate(((0.45, 0.07), (0.12, 0.025))):
            tex = bpy.data.textures.new(f"rough{k}", "CLOUDS")
            tex.noise_scale = scale * size
            tex.noise_depth = 2
            disp = h.modifiers.new(f"disp{k}", "DISPLACE")
            disp.texture = tex
            disp.strength = strength * size
            disp.mid_level = 0.5
        bpy.context.view_layer.objects.active = h
        for mname in ["smooth", "cast", "disp0", "disp1"]:
            bpy.ops.object.modifier_apply(modifier=mname)
        # The front onto the scan: weighted by how squarely each vertex faces the way the scan does.
        grp = h.vertex_groups.new(name="front")
        h.data.update()
        for v in h.data.vertices:
            w = max(0.0, min(1.0, (v.normal.dot(front) - 0.15) / 0.45))
            if w > 0:
                grp.add([v.index], w, "REPLACE")
        if out.get("wrap", False):
            sw = h.modifiers.new("wrap", "SHRINKWRAP")
            sw.target = src
            sw.wrap_method = "NEAREST_SURFACEPOINT"
            sw.vertex_group = "front"
        dt = h.modifiers.new("uv", "DATA_TRANSFER")
        dt.object = src
        dt.use_loop_data = True
        dt.data_types_loops = {"UV"}
        dt.loop_mapping = "POLYINTERP_NEAREST"
        for mname in [m.name for m in h.modifiers]:
            bpy.ops.object.modifier_apply(modifier=mname)
        bpy.data.objects.remove(src)
        o = h
        hull_front = (front.x, front.z, -front.y)
    if out.get("solidify"):
        mod = o.modifiers.new("solid", "SOLIDIFY")
        mod.thickness = out["solidify"]
        mod.offset = -1
        mod.use_rim = True
        mod.use_even_offset = False
        mod.use_quality_normals = True
        bpy.ops.object.modifier_apply(modifier="solid")
    base_tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    res = {"images": np.array([i[0] for i in infos] or [""]), "cut": np.array([i[1] for i in infos] or [False]),
           "names": np.array([i[2] for i in infos] or [""])}
    if hull_front is not None:
        res["front"] = np.array(hull_front, np.float32)
    for k, target in enumerate(out["tris"]):
        dup = o.copy()
        dup.data = o.data.copy()
        bpy.context.collection.objects.link(dup)
        ratio = min(1.0, target / max(base_tris, 1))
        if ratio < 0.999:
            if out.get("planar"):
                d = dup.modifiers.new("plan", "DECIMATE")
                d.decimate_type = "DISSOLVE"
                d.angle_limit = math.radians(out["planar"])
            d = dup.modifiers.new("dec", "DECIMATE")
            d.decimate_type = "COLLAPSE"
            d.ratio = ratio
            d.use_collapse_triangulate = True
        t = dup.modifiers.new("tri", "TRIANGULATE")
        P, N, T, I, M = arrays(dup)
        res[f"P{k}"], res[f"N{k}"], res[f"UV{k}"], res[f"I{k}"], res[f"M{k}"] = P, N, T, I, M
        print(f"{os.path.basename(out['out'])} lod{k}: {len(I) // 3} triangles (from {base_tris})")
        bpy.data.objects.remove(dup)
    np.savez(out["out"], **res)
