"""Renders the first mech's cab, visor, rams and boarding crane (Tools/build_mech.py) put together the way the game
puts them together (`Game/MechBoarding.swift`), kneeling, at a few moments of climbing in, and from the seat. For
checking the parts without building the game.

Usage: Blender -b -P Tools/blender/preview_cockpit.py -- <models folder> <out folder> [view ...] [--size W H]
Views: closed, ground, lift, sill, seat, seatopen (none named: all).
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
views = argv[2:] or ["closed", "ground", "lift", "sill", "seat", "seatopen"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "mech_parts.json")))["parts"]
P = lambda part, key: np.array(manifest[part]["points"][key], dtype=np.float64)
HINGE, ROOT = P("torso", "hinge"), P("torso", "boom")
L1, L2, OFF, EXT, DROP = 0.8, 0.8, 0.11, 0.75, 0.12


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
    """A frame at `at` whose -Z points to `to`, X as near the hull's across as it can be."""
    z = -unit(np.asarray(to) - at)
    x = unit(np.array([1.0, 0, 0]) - z * z[0])
    y = np.cross(z, x)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, at
    return M


def ik(target):
    """The crane's angles reaching its tip (in the torso's frame) to `target`: the first boom's, the second's, and how
    far its last section is out. The elbow forward of the line from root to tip."""
    d = target[1:] - ROOT[1:]
    D = np.linalg.norm(d)
    ext = float(np.clip(D + 0.25 - L1 - L2, 0, EXT))
    l2 = L2 + ext
    L2e = math.hypot(l2, OFF)
    delta = math.atan2(OFF, l2)
    D = min(D, L1 + L2e - 1e-3)
    base = math.atan2(d[1], d[0])
    A = math.acos(np.clip((L1 * L1 + D * D - L2e * L2e) / (2 * L1 * D), -1, 1))
    best = None
    for a1 in (base + A, base - A):
        e = ROOT[1:] + L1 * np.array([math.cos(a1), math.sin(a1)])
        if best is None or e[1] < best[1][1]:
            best = (a1, e)
    a1, e = best
    tgt = ROOT[1:] + d / np.linalg.norm(d) * D
    v2 = math.atan2(tgt[1] - e[1], tgt[0] - e[0])
    return a1, v2 + delta, ext


STOW = (math.atan2(0.38, -0.69), math.atan2(0.38, -0.69) - math.pi, 0.0)


def frames(torso, theta, crane, deck_level=True):
    F = {"torso": torso}
    F["canopy"] = torso @ T(HINGE) @ rx(theta)
    F["canopy_glass"] = F["canopy"]
    for side, key in ((1, "R"), (-1, "L")):
        b = P("torso", "ram" + key)
        r = (F["canopy"] @ np.append(P("canopy", "lug" + key), 1))[:3]
        tb = (torso @ np.append(b, 1))[:3]
        F["ram_body" + key] = aim_z(tb, r)
        F["ram_rod" + key] = aim_z(r, tb)
    a1, a2, ext = crane
    F["boom1"] = torso @ T(ROOT) @ rx(a1)
    F["boom2"] = F["boom1"] @ T((0, L1, 0)) @ rx(a2 - a1)
    tipF = F["boom2"] @ T((0, L2 + ext, -OFF))
    F["boom2_ext"] = tipF
    if deck_level:
        # Kept level, facing the way the hull does.
        fwd = torso[:3, 2].copy()
        fwd[1] = 0
        z = unit(fwd)
        M = np.eye(4)
        M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = np.cross((0, 1, 0), z), (0, 1, 0), z, tipF[:3, 3]
        F["deck"] = M
    else:
        S = np.eye(4)
        S[:3, 0], S[:3, 1], S[:3, 2] = (1, 0, 0), (0, 0, -1), (0, 1, 0)
        F["deck"] = tipF @ S
    return F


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


# Kneeling: the hull down and tipped forward over its knees (roughly as `Game.kneel` leaves it).
KNEEL = T((0, 1.75, -0.35)) @ rx(-0.42)
STAND = T((0, 3.07, 0))
PARTS = ["torso", "canopy", "canopy_glass", "boom1", "boom2", "boom2_ext", "deck"]


def build(torso, theta, crane, level=True, glass=True, who=None):
    clear()
    F = frames(torso, theta, crane, level)
    for name in PARTS:
        if name == "canopy_glass" and not glass:
            continue
        place(name, F[name])
    for key in ("R", "L"):
        place("ram_body", F["ram_body" + key])
        place("ram_rod", F["ram_rod" + key])
    if who is not None:
        pilot(who)
    return F


def world_of(torso, p):
    return (torso @ np.append(p, 1))[:3]


def local_of(torso, p):
    return (np.linalg.inv(torso) @ np.append(p, 1))[:3]


sill = np.array([0, 1.22, -0.9])
for view in views:
    if view == "closed":
        build(KNEEL, 0, STOW, level=False)
        look(world_of(KNEEL, (0, 0.9, -0.6)), 35, 8, 16)
    elif view in ("ground", "lift", "sill"):
        fwd = unit(KNEEL[:3, 2] * (1, 0, 1))
        root = world_of(KNEEL, ROOT)
        stand_ground = np.array([root[0], 0, root[2]]) - fwd * 1.5
        stand_sill = world_of(KNEEL, sill) - fwd * 0.15 + (0, 0.02, 0)
        t = {"ground": 0.0, "lift": 0.5, "sill": 1.0}[view]
        # Up from the ground, then in over the sill.
        a = stand_ground + (stand_sill - stand_ground) * (0, t, 0)
        stand = a + (stand_sill - a) * (np.array([1, 0, 1]) * (t * t))
        pin = stand + (0, DROP, 0) - fwd * 0.2 * -1
        pin = stand + (0, DROP, 0) + fwd * 0.2
        theta = math.radians({"ground": 15, "lift": 60, "sill": 80}[view])
        build(KNEEL, theta, ik(local_of(KNEEL, pin)), who=stand)
        look((world_of(KNEEL, (0, 0.9, -0.8)) + stand) / 2, 60, 8, 22)
    elif view in ("seat", "seatopen"):
        build(STAND, math.radians(80) if view == "seatopen" else 0, STOW, level=False, glass=False)
        eye = world_of(STAND, P("torso", "eye"))
        look_from(eye, eye + np.array([0, -0.08, -1.0]), 16)
    scene.render.filepath = os.path.join(out, view + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)
