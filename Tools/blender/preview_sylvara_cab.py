"""Renders SYLVARA's cab (Tools/build_mech_sylvara.py: `canopy`, `deck`, the rams, the left arm's elbow, wrist and
fingers) put together the way the game puts them together (`Game/MechBoardingSylvara.swift`), standing, shut and open,
from the seat, and with each mark's armour. For checking the parts without building the game.

Usage: Blender -b -P Tools/blender/preview_sylvara_cab.py -- <models folder> <out folder> [view ...] [--size W H]
       [--marks <marks models folder>]
Views: shut, open, side, half, seat, seatopen, seatdown, seatleft, seatright, seatup, dials, mk2, mk3, mk4, mk2open, mk3open, mk4open, hand (none named: all).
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
marks_dir = None
if "--marks" in argv:
    k = argv.index("--marks")
    marks_dir = argv[k + 1]
    argv = argv[:k] + argv[k + 2:]
models, out = argv[0], argv[1]
views = argv[2:] or ["shut", "open", "side", "half", "seat", "seatopen", "hand"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "sylvara_parts.json")))["parts"]
marks = json.load(open(os.path.join(marks_dir or models, "sylvara_marks.json")))["parts"] if (marks_dir or os.path.exists(
    os.path.join(models, "sylvara_marks.json"))) else {}
P = lambda part, key: np.array(manifest[part]["points"][key], dtype=np.float64)
CANOPY_OPEN, DECK_OPEN = math.radians(100), math.radians(90)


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


def ry(a):
    c, s = math.cos(a), math.sin(a)
    M = np.eye(4)
    M[0, 0], M[0, 2], M[2, 0], M[2, 2] = c, s, -s, c
    return M


def rz(a):
    c, s = math.cos(a), math.sin(a)
    M = np.eye(4)
    M[0, 0], M[0, 1], M[1, 0], M[1, 1] = c, -s, s, c
    return M


def aim_z(at, to, up=(0, 1, 0)):
    """A frame at `at` whose -Z points to `to`, its up as near `up` as it can be."""
    back = unit(np.asarray(at) - np.asarray(to))
    x = unit(np.cross(up, back))
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, np.cross(back, x), back, at
    return M


def pt(M, p):
    return (M @ np.append(p, 1))[:3]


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
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
nt = world.node_tree
bg = nt.nodes["Background"]
bg.inputs[0].default_value = (0.55, 0.65, 0.8, 1)
bg.inputs[1].default_value = 0.6
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 4.0
sun.rotation_euler = (math.radians(50), 0, math.radians(-30))
scene.collection.objects.link(sun)
fill = bpy.data.objects.new("fill", bpy.data.lights.new("fill", "SUN"))
fill.data.energy = 1.2
fill.rotation_euler = (math.radians(65), 0, math.radians(160))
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


def load(folder, model):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(folder, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


def place(name, M, mark=False):
    entry = (marks if mark else manifest)[name]
    folder = (marks_dir or models) if mark else models
    key = (mark, name)
    if key not in cache:
        cache[key] = load(folder, entry["model"])
        objs = cache[key]
    else:
        objs = []
        for o in cache[key]:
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


def pilot(feet, height=1.8):
    bpy.ops.mesh.primitive_cylinder_add(radius=0.2, depth=height, location=(feet[0] * K, -feet[2] * K, feet[1] * K + height / 2))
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
cam.data.clip_start = 0.03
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


# MARK: SYLVARA standing, its cab open by `canopy` and `deck` (radians)

TORSO = T((0, 2.18, 0))


def build(canopy=0.0, deck=0.0, glass=True, mark=0, curl=1.6, arms=True):
    clear()
    F = {"torso": TORSO, "pelvis": T((0, 1.98, 0))}
    for name in ("pelvis", "torso"):
        place(name, F[name])
    for s, i in ((1, 0), (-1, 1)):
        hip = np.array([s * 0.28, 1.98, 0])
        place("thigh", T(hip))
        place("shin", T(hip - (0, 0.84, 0)))
        place("foot", T(hip - (0, 1.76, 0)))
        wing = TORSO @ T(P("torso", "wingR" if s > 0 else "wingL")) @ ry(-s * 0.35) @ rz(-s * 0.25)
        place("wing_r" if s > 0 else "wing_l", wing)
    armR = TORSO @ T(P("torso", "shoulderR"))
    armL = TORSO @ T(P("torso", "shoulderL"))
    if arms:
        place("arm_rifle", armR)
        place("arm_left", armL)
        place("fore_left", armL @ T(P("arm_left", "elbow")))
        hand = armL @ T(P("arm_left", "wrist"))
        place("hand_left", hand)
        for k in range(3):
            place("finger_left", hand @ T(P("hand_left", "finger%d" % k)) @ rz(curl))
    can = TORSO @ T(P("torso", "canopyHinge")) @ rx(canopy)
    dk = TORSO @ T(P("torso", "deckHinge")) @ rx(-deck)
    place("canopy", can)
    for part, frame in (("dash", can), ("cockpit", TORSO)):
        if part in manifest:
            place(part, frame)
    if glass:
        place("canopy_glass", can)
    place("deck", dk)
    # The rams: the canopy's from the wing mounts, the deck's from the jambs.
    from_torso = {"canopy": (np.array([0.1, 0.8, 0.105]), can, "canopy", "ram_body", "ram_rod"),
                  "deck": (np.array([0.18, 0.6, -0.12]), dk, "deck", "ram_body_s", "ram_rod_s")}
    for key, (base, leaf, part, body, rod) in from_torso.items():
        for s, lk in ((1, "lugR"), (-1, "lugL")):
            a = pt(TORSO, base * (s, 1, 1))
            b = pt(leaf, P(part, lk))
            place(body, aim_z(a, b))
            place(rod, aim_z(b, a))
    if mark >= 2:
        frames = {"torso": TORSO, "arm_rifle": armR, "arm_left": armL, "pelvis": F["pelvis"], "canopy": can, "deck": dk}
        for name, e in marks.items():
            if e.get("feature") != "armor" or not (e["from"] <= mark <= e["to"]) or e.get("on") not in frames:
                continue
            place(name, frames[e["on"]], mark=True)
    return armR, armL


def render(name):
    scene.render.filepath = os.path.join(out, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)


chest = pt(TORSO, (0, 0.6, -0.2))
for view in views:
    mk = int(view[2]) if view.startswith("mk") else 0
    if view == "shut":
        build(mark=mk)
        look(chest, 28, 10, 11)
    elif mk and not view.endswith("open"):
        build(mark=mk, arms=False)
        look(chest, 15, 6, 7)
    elif view in ("open", "side", "front", "bare") or (mk and view.endswith("open")):
        build(CANOPY_OPEN, DECK_OPEN, mark=mk, arms=False)
        if view == "side":
            look(chest, -90, 5, 9)
        elif view == "front":
            look(chest, 0, 0, 9)
        elif view == "bare":
            build(mark=mk, arms=False)
            look(chest, 25, 8, 9)
        elif mk:
            look(chest, 60, 10, 7)
        else:
            look(chest, 35, 12, 9)
            pilot(pt(TORSO, np.array([0, 0.47, -0.36])))
    elif view == "half":
        build(CANOPY_OPEN * 0.5, DECK_OPEN * 0.5)
        look(chest, -35, 10, 11)
    elif view in ("seat", "seatopen", "seatdown", "seatleft", "seatright", "seatup", "dials", "grips"):
        build(CANOPY_OPEN if view == "seatopen" else 0, DECK_OPEN if view == "seatopen" else 0, glass=False)
        eye = pt(TORSO, P("torso", "seat"))
        # The game's view from the seat: 64 + 16 degrees up and down (`Presenter.cockpitWiden`).
        lens = 12 / math.tan(math.radians(40))
        yaw, pitch = {"seatdown": (0, -25), "seatleft": (40, -8), "seatright": (-40, -8), "seatup": (0, 40), "dials": (0, -45), "grips": (0, -62)}.get(view, (0, -1))
        a, e = math.radians(yaw), math.radians(pitch)
        look_from(eye, eye + np.array([-math.sin(a) * math.cos(e), math.sin(e), -math.cos(a) * math.cos(e)]), 30 if view == "dials" else 20 if view == "grips" else lens)
    elif view == "hand":
        build()
        look(pt(TORSO, (0.1, 0.5, -0.9)), 60, 25, 6)
    render(view)
