"""Renders PHASM's cab (Tools/build_mech_phasm.py: the thorax, its hatch and glass, the hatch's rams) standing, with a
stand-in for its pilot kneeling in it: shut, half open and open from outside, from the pilot's eye, and with every
mark's fittings on. For checking the parts without building the game.

Usage: Blender -b -P Tools/blender/preview_cockpit_phasm.py -- <models folder> <out folder> [view ...] [--mark N] [--size W H]
Views: closed, half, open, top, eye, eyedown, eyeleft, eyedesk, eyeright, eyeup, back, side (none named: all).
The eye views are at the game's view from the seat (80 degrees up and down at 16:9: give --size 1280 720).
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
views = argv[2:] or ["closed", "half", "open", "top", "eye", "eyedown", "eyeleft", "back", "side"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "phasm_parts.json")))["parts"]
marks = json.load(open(os.path.join(models, "phasm_marks.json")))["parts"]
P = lambda part, key: np.array(manifest[part]["points"][key], dtype=np.float64)
HINGE = P("torso", "hatchHinge")
EYE = P("torso", "eye")
OPEN = math.radians(96)
HORNS = [P("hatch", "hornR"), P("hatch", "hornL")]
BASES = [P("torso", "ramR"), P("torso", "ramL")]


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


def aim_z(at, to, up=(0, 1, 0)):
    z = -unit(np.asarray(to) - at)
    x = unit(np.cross(up, z))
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
fill.data.energy = 1.2
fill.rotation_euler = (math.radians(70), 0, math.radians(150))
scene.collection.objects.link(fill)
bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))

C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()
placed = []


def load_model(model):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


def place_model(model, M):
    W = M.copy()
    W[:3, 3] *= K
    G = Matrix([list(r) for r in (W @ np.diag([K, K, K, 1.0]))])
    for o in load_model(model):
        o.matrix_world = C @ G @ Ci
        placed.append(o)


def place(name, M):
    place_model(manifest[name]["model"], M)
    for k, v in marks.items():
        if v.get("on") == name and v["from"] <= mark <= v.get("to", 9) and mark > 0:
            place_model(v["model"], M)


def capsule(a, b, r, color=(0.75, 0.3, 0.1, 1)):
    """A capsule from a to b (parts' units), r thick: the rider's limbs."""
    a, b = np.asarray(a) * K, np.asarray(b) * K
    d = b - a
    L = np.linalg.norm(d)
    bpy.ops.mesh.primitive_cylinder_add(radius=r * K, depth=L, location=tuple(Vector(((a + b) / 2).tolist()) @ Matrix.Identity(3)))
    o = bpy.context.active_object
    o.location = Vector((a[0] + d[0] / 2, -(a[2] + d[2] / 2), a[1] + d[1] / 2))
    o.rotation_euler = Vector((d[0], -d[2], d[1])).to_track_quat("Z", "Y").to_euler()
    mat = bpy.data.materials.new("rider")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = color
    o.data.materials.append(mat)
    placed.append(o)
    for p in (a, b):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r * K, location=(p[0], -p[2], p[1]))
        s = bpy.context.active_object
        s.data.materials.append(mat)
        placed.append(s)


def clear():
    for o in placed:
        bpy.data.objects.remove(o)
    placed.clear()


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


TORSO = T((0, 1.6 + 0.14, 0))
HEAD = TORSO @ T((0, 0.8, 0))


def wp(M, p):
    return (M @ np.append(p, 1))[:3]


def build(theta, glass=True, rider=True):
    clear()
    place("pelvis", T((0, 1.6, 0)))
    place("torso", TORSO)
    place("head", HEAD)
    hatch = TORSO @ T(HINGE) @ rx(-theta)
    place("hatch", hatch)
    for extra, M in (("cab", TORSO), ("hatch_dash", hatch)):
        if extra in manifest:
            place(extra, M)
    if glass:
        place("hatch_glass", hatch)
    for b, h in zip(BASES, HORNS):
        a = wp(TORSO, b)
        c = wp(hatch, h)
        place("hatch_ram_body", aim_z(a, c, (0, 0, 1)))
        place("hatch_ram_rod", aim_z(c, a, (0, 0, 1)))
    if rider:
        H = lambda p: wp(TORSO, p)
        eye = H(EYE)
        capsule(eye + np.array([0, 0.008, 0.02]), eye + np.array([0, 0.008, 0.03]), 0.04)
        capsule(H((0, 0.585, 0.0)), H((0, 0.45, 0.03)), 0.045)
        for s in (-1, 1):
            capsule(H((s * 0.07, 0.585, 0.0)), H((s * 0.085, 0.53, -0.05)), 0.016)
            capsule(H((s * 0.085, 0.53, -0.05)), H((s * 0.1, 0.51, -0.085)), 0.014)
            capsule(H((s * 0.04, 0.43, 0.035)), H((s * 0.045, 0.375, -0.08)), 0.025)
            capsule(H((s * 0.045, 0.375, -0.08)), H((s * 0.045, 0.372, 0.055)), 0.02)


for view in views:
    head_c = wp(TORSO, (0, 0.55, -0.1))
    if view == "closed":
        build(0)
        look(head_c, 35, 12, 7)
    elif view == "half":
        build(OPEN * 0.5)
        look(head_c, -40, 20, 7)
    elif view == "open":
        build(OPEN)
        look(head_c, 40, 25, 7)
    elif view == "top":
        build(OPEN)
        look(head_c, 10, 75, 7)
    elif view == "side":
        build(OPEN)
        look(wp(TORSO, (0, 0.55, 0)), 90, 5, 8)
    elif view == "back":
        build(OPEN)
        look(head_c, 160, 20, 8)
    elif view in ("eye", "eyedown", "eyeleft", "eyedesk", "eyeright", "eyeup"):
        build(0, glass=False, rider=False)
        eye = wp(TORSO, EYE)
        d = {"eye": (0, 0, -1), "eyedown": (0, -0.5, -1), "eyeleft": (-1, -0.2, -0.6), "eyedesk": (0, -2.2, -0.9),
             "eyeright": (1, -1.1, -0.25), "eyeup": (0, 1, 0.3)}[view]
        look_from(eye, eye + np.array(d), 12)
    scene.render.filepath = os.path.join(out, "%s_mk%d.png" % (view, mark))
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)
