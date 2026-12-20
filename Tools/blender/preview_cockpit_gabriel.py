"""Renders GABRIEL's cab (Tools/build_mech_cleric.py): the helm, its visor on the chin hinge at a few angles with its
rams, the view from the seat, each mark's armour round it, and the right hand opening. For checking the parts without
building the game.

Usage: Blender -b -P Tools/blender/preview_cockpit_gabriel.py -- <models folder> <out folder> [view ...] [--size W H]
Views: shut, half, open, openfront, seat, hand, mk1..mk4 (shut), mk1open..mk4open (none named: shut half open
openfront seat hand).
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
size = (1200, 900)
if "--size" in argv:
    k = argv.index("--size")
    size = (int(argv[k + 1]), int(argv[k + 2]))
    argv = argv[:k] + argv[k + 3:]
models, out = argv[0], argv[1]
views = argv[2:] or ["shut", "half", "open", "openfront", "seat", "hand"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "cleric_parts.json")))["parts"]
marks = json.load(open(os.path.join(models, "cleric_marks.json")))["parts"]
for name, e in marks.items():
    manifest.setdefault("mk:" + name, {"model": e["model"], "pivot": e["pivot"], "points": {}})
P = lambda part, key: np.array(manifest[part]["points"][key], dtype=np.float64)
HINGE = P("torso", "hinge")


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    return v / max(np.linalg.norm(v), 1e-12)


def T(p):
    M = np.eye(4)
    M[:3, 3] = p
    return M


def rx(a):
    c, s = math.cos(a), math.sin(a)
    M = np.eye(4)
    M[1, 1], M[1, 2], M[2, 1], M[2, 2] = c, -s, s, c
    return M


def rz(a):
    c, s = math.cos(a), math.sin(a)
    M = np.eye(4)
    M[0, 0], M[0, 1], M[1, 0], M[1, 1] = c, -s, s, c
    return M


def aim_z(at, to):
    z = -unit(np.asarray(to) - at)
    x = unit(np.array([1.0, 0, 0]) - z * z[0])
    y = np.cross(z, x)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, at
    return M


# MARK: the scene

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
    try:
        scene.render.engine = eng
        break
    except TypeError:
        pass
scene.render.resolution_x, scene.render.resolution_y = size
try:
    scene.view_settings.view_transform = "AgX"
except TypeError:
    pass
ee = scene.eevee
for attr, val in (("taa_render_samples", 24), ("use_shadows", True), ("use_raytracing", True), ("use_gtao", True)):
    if hasattr(ee, attr):
        try:
            setattr(ee, attr, val)
        except (TypeError, AttributeError):
            pass
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
nt = world.node_tree
bg = nt.nodes["Background"]
sky = nt.nodes.new("ShaderNodeTexSky")
try:
    sky.sky_type = "NISHITA"
    sky.sun_elevation = math.radians(38)
    sky.sun_rotation = math.radians(210)
except (TypeError, AttributeError):
    pass
nt.links.new(sky.outputs[0], bg.inputs[0])
bg.inputs[1].default_value = 0.25
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 4.5
sun.data.angle = math.radians(1.5)
sun.rotation_euler = (math.radians(52), 0, math.radians(-35))
scene.collection.objects.link(sun)
fill = bpy.data.objects.new("fill", bpy.data.lights.new("fill", "SUN"))
fill.data.energy = 0.8
fill.rotation_euler = (math.radians(70), 0, math.radians(150))
scene.collection.objects.link(fill)
bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))
ground = bpy.context.active_object
gm = bpy.data.materials.new("ground")
gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.16, 0.15, 0.14, 1)
ground.data.materials.append(gm)

C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()
cache, placed = {}, []


def load(name):
    model = manifest[name]["model"]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


def place(name, M):
    if name not in cache:
        cache[name] = load(name)
        objs = cache[name]
    else:
        objs = []
        for o in cache[name]:
            c = o.copy()
            scene.collection.objects.link(c)
            objs.append(c)
    W = M.copy()
    W[:3, 3] *= K
    G = Matrix([list(r) for r in (W @ np.diag([K, K, K, 1.0]))])
    for o in objs:
        o.parent = None
        o.matrix_world = C @ G @ Ci
    placed.extend(objs)


def pilot(feet):
    """A pilot-sized post (1.8 m) standing at `feet` (parts' units)."""
    bpy.ops.mesh.primitive_cylinder_add(radius=0.22, depth=1.8, location=(feet[0] * K, -feet[2] * K, feet[1] * K + 0.9))
    o = bpy.context.active_object
    mat = bpy.data.materials.new("pilot")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.7, 0.25, 0.1, 1)
    o.data.materials.append(mat)
    placed.append(o)


def clear():
    for o in placed:
        bpy.data.objects.remove(o)
    placed.clear()
    cache.clear()


cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.sensor_fit = "VERTICAL"
cam.data.sensor_height = 24
cam.data.clip_start = 0.05
cam.data.clip_end = 2000
to_bl = lambda v: Vector((v[0], -v[2], v[1]))


def look_from(eye, target, lens):
    """From `eye` to `target`, both in the parts' units."""
    cam.location = to_bl(np.asarray(eye) * K)
    cam.rotation_euler = (to_bl(np.asarray(target) * K) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


def look(target, azimuth, elevation, dist, lens=40):
    a, e = math.radians(azimuth), math.radians(elevation)
    d = np.array([-math.sin(a) * math.cos(e), -math.sin(e), math.cos(a) * math.cos(e)])
    look_from(np.asarray(target) - d * dist / K, target, lens)




def put(name, M):
    """A part at its joint's frame (Blender reads the models as written, the joint at the origin: the game's loader
    centres them and keeps `pivot`)."""
    place(name, M)


TORSO = T((0, 4.09, 0))


def build(theta, glass=True, mark=0, torso=TORSO):
    clear()
    put("torso", torso)
    if "cockpit" in manifest:
        put("cockpit", torso)
    V = torso @ T(HINGE) @ rx(-theta)
    put("visor", V)
    if glass:
        put("visor_glass", V)
    for key in ("R", "L"):
        b = (torso @ np.append(P("torso", "ram" + key), 1))[:3]
        lug = (V @ np.append(P("visor", "lug" + key), 1))[:3]
        put("ram_body", aim_z(b, lug))
        put("ram_rod", aim_z(lug, b))
        print("ram %s: %.3f long (sleeve and rod %.2f each)" % (key, np.linalg.norm(lug - b), -P("ram_body", "end")[2]))
    if mark:
        put("mk:torso_armor_%d" % mark, torso)
    return V


def world(p, M=TORSO):
    return (M @ np.append(p, 1))[:3]


OPEN = math.radians(95)
for view in views:
    mark = int(view[2]) if view.startswith("mk") else 0
    if view in ("shut",) or (mark and not view.endswith("open")):
        build(0, mark=mark)
        look(world((0, 2.2, -0.3)), 30, 10, 9)
    elif view.startswith("side"):
        build(math.radians(float(view[4:] or 0)))
        look(world((0, 2.15, -0.4)), 90, 0, 7)
    elif view == "half":
        build(OPEN * 0.5)
        look(world((0, 2.15, -0.4)), 80, 8, 8)
    elif view in ("open",) or (mark and view.endswith("open")):
        build(OPEN, mark=mark)
        look(world((0, 2.15, -0.45)), 70, 12, 8)
    elif view == "openfront":
        build(OPEN)
        look(world((0, 2.2, -0.3)), 15, 22, 7)
    elif view.startswith("seat"):
        # From the eye, ahead ("seat"), or pitched up or down ("seatup", "seatdown"), at the game's seat view (80 degrees
        # high on a 16:9 picture).
        build(0, glass=False)
        eye = world(P("torso", "eye"))
        tilt = {"seat": 0.0, "seatup": 0.6, "seatdown": -0.6}.get(view, 0.0)
        look_from(eye, eye + np.array([0, math.sin(tilt), -math.cos(tilt)]), 12)
    elif view.startswith("hand"):
        # The right forearm hanging, its fist shut (left) and open (right), seen from its outside.
        clear()
        op_ = [0.0, 1.0] if view in ("hand", "handside") else [float(view[4:])]
        for k, op in enumerate(op_):
            Fk = T((0, 2.5, -0.9 * k))
            put("forearm_r", Fk)
            base = Fk @ T(P("forearm_r", "knuckle")) @ rz(1.2 * op)
            put("fingers_r", base)
            put("fingertips_r", base @ T(P("forearm_r", "tipJoint") - P("forearm_r", "knuckle")) @ rz(1.0 * op))
            put("thumb_r", Fk @ T(P("forearm_r", "thumb")) @ rz(-0.9 * op))
        look((0, 1.2, -0.45 * (len(op_) - 1)), 180 if "side" in view else 0, 10, 6)
    scene.render.filepath = os.path.join(out, view + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)
