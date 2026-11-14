"""Renders a quick look at vegetation glTFs: each model from the side, from 35 degrees up, and from above, in a row,
lit by a sun. For checking the generators' output without building the game.

Usage: Blender -b -P Tools/blender/veg_preview.py -- <out.png> <model.gltf> [<model.gltf> ...]
"""
import math
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
out, files = argv[0], argv[1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        scene.render.engine = eng
        break
    except TypeError:
        pass
scene.render.resolution_x = 360 * 3
scene.render.resolution_y = 360 * len(files)
scene.render.film_transparent = False
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.65, 0.8, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 4.0
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
scene.collection.objects.link(sun)

tiles = []
for row, f in enumerate(files):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=f)
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    lo = Vector((1e9, 1e9, 1e9)); hi = -lo
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
    for m in bpy.data.materials:
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "DITHERED"
        if hasattr(m, "blend_method") and m.blend_method != "OPAQUE":
            m.blend_method = "CLIP"
    tiles.append((objs, lo, hi))

# Lay the models out in a column, far apart; render each view with its own camera, then stitch with the compositor-free
# approach: one render per view per model, saved and joined in Python.
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.type = "ORTHO"
scene.render.resolution_x = 360
scene.render.resolution_y = 360
import os, tempfile
tmp = tempfile.mkdtemp()
shots = []
for i, (objs, lo, hi) in enumerate(tiles):
    for o in bpy.data.objects:
        if o.type == "MESH":
            o.hide_render = o not in objs
    c = (lo + hi) * 0.5
    size = max(hi - lo) * 1.15
    cam.data.ortho_scale = size
    for j, (el, az) in enumerate(((2, 0), (35, 40), (89, 0))):
        e, a = math.radians(el), math.radians(az)
        d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = c + d * size * 3
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        cam.data.clip_end = size * 10
        p = os.path.join(tmp, f"{i}_{j}.png")
        scene.render.filepath = p
        bpy.ops.render.render(write_still=True)
        shots.append((i, j, p))
# Join.
W, H = 360 * 3, 360 * len(tiles)
img = bpy.data.images.new("sheet", W, H)
px = [0.0] * (W * H * 4)
for i, j, p in shots:
    im = bpy.data.images.load(p)
    src = list(im.pixels)
    for y in range(360):
        row = (H - 1 - (i * 360 + (359 - y)))
        o = (row * W + j * 360) * 4
        px[o:o + 360 * 4] = src[y * 360 * 4:(y + 1) * 360 * 4]
img.pixels = px
img.filepath_raw = out
img.file_format = "PNG"
img.save()
print("wrote", out)
