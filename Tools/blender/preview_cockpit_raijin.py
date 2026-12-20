"""Renders RAIJIN's head and cab (Tools/build_mech_raijin.py) put together the way the game puts them (`Game/
MechBoardingRaijin.swift`): the bowl shut and open on its hinge, its rams, the face, the cab inside, and the view from the
seat with what its pilot sees through left out. For checking the parts without building the game.

Usage: Blender -b -P Tools/blender/preview_cockpit_raijin.py -- <models folder> <out folder> [view ...] [--mark N] [--size W H]
Views: shut, open, back, side, top, seat, seatleft, seatdown (none named: all).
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
mark = 0
if "--size" in argv:
    k = argv.index("--size")
    size = (int(argv[k + 1]), int(argv[k + 2]))
    argv = argv[:k] + argv[k + 3:]
if "--mark" in argv:
    k = argv.index("--mark")
    mark = int(argv[k + 1])
    argv = argv[:k] + argv[k + 2:]
models, out = argv[0], argv[1]
views = argv[2:] or ["front", "shut", "open", "back", "side", "top", "seat", "seatleft", "seatdown"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "raijin_parts.json")))["parts"]
marks = json.load(open(os.path.join(models, "raijin_marks.json")))["parts"]
P = lambda part, key: np.array(manifest[part]["points"][key], dtype=np.float64)
HINGE = P("torso", "lidHinge")
FHINGE = P("torso", "faceHinge")
OPEN = math.radians(50)
FOPEN = math.radians(105)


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


def aim_z(at, to):
    z = -unit(np.asarray(to) - at)
    x = unit(np.array([1.0, 0, 0]) - z * z[0])
    y = np.cross(z, x)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, at
    return M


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
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
nt = world.node_tree
bg = nt.nodes["Background"]
bg.inputs[0].default_value = (0.55, 0.62, 0.72, 1)
bg.inputs[1].default_value = 0.6
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 4.0
sun.rotation_euler = (math.radians(50), 0, math.radians(-35))
scene.collection.objects.link(sun)
fill = bpy.data.objects.new("fill", bpy.data.lights.new("fill", "SUN"))
fill.data.energy = 1.0
fill.rotation_euler = (math.radians(70), 0, math.radians(150))
scene.collection.objects.link(fill)

C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()
cache, placed = {}, []


def load(model):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


def place(model, M):
    if model not in cache:
        cache[model] = load(model)
        objs = cache[model]
    else:
        objs = []
        for o in cache[model]:
            c = o.copy()
            scene.collection.objects.link(c)
            objs.append(c)
    W = M.copy()
    W[:3, 3] *= K
    G = Matrix([list(r) for r in (W @ np.diag([K, K, K, 1.0]))])
    for o in objs:
        o.parent = None
        o.matrix_world = C @ G @ Ci
        o.hide_render = False
    placed.append((model, objs))


def clear():
    for _, objs in placed:
        for o in objs:
            o.hide_render = True
    placed.clear()


def build(theta, inside=False):
    clear()
    torso = np.eye(4)
    lid = T(HINGE) @ rx(theta)
    face = T(FHINGE) @ rx(-FOPEN * theta / OPEN)
    parts = [("torso", torso), ("cockpit", torso), ("lid_in", lid)]
    if not inside:
        parts += [("face", face), ("lid", lid)]
    for name, M in parts:
        place(manifest[name]["model"], M)
    for key in ("R", "L"):
        b = P("cockpit", "ram" + key)
        r = (lid @ np.append(P("lid", "lug" + key), 1))[:3]
        place(manifest["lid_ram_body"]["model"], aim_z(b, r))
        place(manifest["lid_ram_rod"]["model"], aim_z(r, b))
    frames = {"torso": torso, "lid": lid, "face": face}
    for name, e in marks.items():
        if e.get("from", 0) <= mark <= e.get("to", 9) and e["on"] in frames:
            if inside and e["on"] in ("lid", "face"):
                continue
            place(e["model"], frames[e["on"]])


cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.sensor_fit = "VERTICAL"
cam.data.sensor_height = 24
cam.data.clip_start = 0.02
cam.data.clip_end = 2000
to_bl = lambda v: Vector((v[0], -v[2], v[1]))


def look_from(eye, target, lens):
    cam.location = to_bl(np.asarray(eye) * K)
    cam.rotation_euler = (to_bl(np.asarray(target) * K) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


def look(target, azimuth, elevation, dist, lens=40):
    a, e = math.radians(azimuth), math.radians(elevation)
    d = np.array([-math.sin(a) * math.cos(e), -math.sin(e), math.cos(a) * math.cos(e)])
    look_from(np.asarray(target) - d * dist / K, target, lens)


head = np.array([0, 1.5, -0.1])
eye = P("cockpit", "eye")
# The game's view from the seat: 64 + 16 degrees up and down.
seat_lens = 12 / math.tan(math.radians(40))
for view in views:
    if view == "shut":
        build(0)
        look(head, 30, 10, 6)
    elif view == "front":
        build(0)
        look(head, 0, 3, 6)
    elif view == "open":
        build(OPEN)
        look(head + np.array([0, 0.1, 0]), 35, 22, 7)
    elif view == "back":
        build(OPEN)
        look(head, 150, 25, 7)
    elif view == "side":
        build(OPEN)
        look(head + np.array([0, 0.1, 0]), 90, 5, 7)
    elif view == "top":
        build(OPEN)
        look(head, 10, 70, 6)
    elif view == "seat":
        build(0, inside=True)
        look_from(eye, eye + np.array([0, -0.05, -1.0]), seat_lens)
    elif view == "seatleft":
        build(0, inside=True)
        look_from(eye, eye + np.array([-1.0, -0.2, -0.6]), seat_lens)
    elif view == "seatdown":
        build(0, inside=True)
        look_from(eye, eye + np.array([0, -0.7, -0.6]), seat_lens)
    scene.render.filepath = os.path.join(out, "mk%d_%s.png" % (mark, view))
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)
