"""Renders a quick look at the cleric: its parts (Assets/models/cleric_*) put together in a pose the way the game puts
them together, each part at its joint's frame times the mechs' scale, lit by a sun over a ground. For checking
Tools/build_mech_cleric.py's output without building the game.

Usage: Blender -b -P Tools/blender/preview_cleric.py -- <models folder> <out folder> [view ...] [--size W H]
Views: front, back, side, raised, spear, shield, shieldback (none named: all); also head and body, close-ups for
checking (body is the front without the shield). Each is written as <out>/<view>.png.

The parts are built round their joints in the parts' units, +Y up, facing -Z; the glTF importer turns them Y-up to
Z-up as it reads them, so each object's matrix is that turn times the joint's frame times the scale, times the turn
undone.
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
size = (900, 1200)
if "--size" in argv:
    k = argv.index("--size")
    size = (int(argv[k + 1]), int(argv[k + 2]))
    argv = argv[:k] + argv[k + 3:]
models, out = argv[0], argv[1]
views = argv[2:] or ["front", "back", "side", "raised", "spear", "shield", "shieldback"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "cleric_parts.json")))["parts"]

# MARK: the pose, in the parts' units (Y up, facing -Z)


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    return v / max(np.linalg.norm(v), 1e-12)


def T(p):
    M = np.eye(4)
    M[:3, 3] = p
    return M


def rot_y(deg):
    a = math.radians(deg)
    M = np.eye(4)
    M[0, 0], M[0, 2], M[2, 0], M[2, 2] = math.cos(a), math.sin(a), -math.sin(a), math.cos(a)
    return M


def bone(a, b, xhint=(1, 0, 0), zhint=None):
    """A bone's frame at joint a, hanging down its -Y to joint b: y from b to a, x as near `xhint` as it can be (or,
    given `zhint`, z as near that), z = x cross y."""
    y = unit(np.asarray(a) - np.asarray(b))
    if zhint is not None:
        z = unit(np.asarray(zhint) - y * np.dot(zhint, y))
        x = np.cross(y, z)
    else:
        x = unit(np.asarray(xhint) - y * np.dot(xhint, y))
        z = np.cross(x, y)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, a
    return M


def ik(a, c, l1, l2, pole):
    """Where the middle joint goes for a two-bone limb from a to c, bending toward `pole`."""
    a, c = np.asarray(a, dtype=np.float64), np.asarray(c, dtype=np.float64)
    d = np.linalg.norm(c - a)
    d = min(d, l1 + l2 - 1e-4)
    e = unit(c - a)
    x = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
    h = math.sqrt(max(l1 * l1 - x * x, 0.0))
    p = unit(np.asarray(pole) - e * np.dot(pole, e))
    return a + e * x + p * h


def pt(name, key):
    return np.array(manifest[name]["points"][key], dtype=np.float64)


def pose(kind):
    """Each part's frame (4x4, parts' units) for a pose: `stand` (spear up in the right hand, shield at the left side
    turned out) or `raised` (crouched behind the shield held up in front)."""
    F = {}
    crouch = 0.5 if kind == "raised" else 0.0
    hip_y = 3.62 - crouch
    F["pelvis"] = T((0, hip_y, 0))
    F["torso"] = F["pelvis"] @ T(pt("pelvis", "waist"))
    F["tabard"] = F["pelvis"] @ T(pt("pelvis", "tabard"))
    F["cape"] = F["torso"] @ T(pt("torso", "cape"))
    thigh, shin = -pt("thigh", "knee")[1], -pt("shin", "ankle")[1]
    for s, side in ((1, "R"), (-1, "L")):
        hip = (F["pelvis"] @ np.append(pt("pelvis", "hip" + side), 1))[:3]
        fz = (0.5 * s - 0.1 if kind == "raised" else 0.0)
        ankle = np.array([s * 0.72, -pt("foot", "sole")[1], fz])
        knee = ik(hip, ankle, thigh, shin, (0, 0, -1))
        F["thigh_" + side] = bone(hip, knee)
        F["shin_" + side] = bone(knee, ankle)
        F["foot_" + side] = T(ankle)
    upper, fore = -pt("upper_arm_r", "elbow")[1], -pt("forearm_r", "grip")[1]
    sR = (F["torso"] @ np.append(pt("torso", "shoulderR"), 1))[:3]
    sL = (F["torso"] @ np.append(pt("torso", "shoulderL"), 1))[:3]
    # The right arm: the upper arm hanging a little out, the forearm forward and a little down, the spear upright in
    # the fist, its point forward of it.
    d1 = unit((0.14 if kind == "stand" else 0.4, -1, 0.05))
    eR = sR + d1 * upper
    d2 = unit((0.04, -0.34, -0.94))
    gR = eR + d2 * fore
    F["upper_arm_r"] = bone(sR, eR)
    F["forearm_r"] = bone(eR, gR)
    F["spear"] = F["forearm_r"] @ T(pt("forearm_r", "grip"))
    # The left arm: the forearm level along the back of the shield, the fist round its upright handle; the shield's X
    # runs from the elbow to the hand, its Y up the fist's Z.
    if kind == "stand":
        turn = 90.0
        d1 = unit((-0.26, -1, 0.12))
        eL = sL + d1 * upper
    else:
        turn = 0.0
        zE = -1.25
        eL = np.array([sL[0], sL[1] - math.sqrt(upper * upper - zE * zE), zE])
    R = rot_y(turn)
    xs = R[:3, 0]
    gL = eL + xs * fore
    F["upper_arm_l"] = bone(sL, eL)
    F["forearm_l"] = bone(eL, gL, zhint=(0, 1, 0))
    F["shield"] = T(gL) @ R
    return F


PLACE = [("pelvis", "pelvis"), ("torso", "torso"), ("tabard", "tabard"), ("cape", "cape"),
         ("thigh", "thigh_R"), ("thigh", "thigh_L"), ("shin", "shin_R"), ("shin", "shin_L"), ("foot", "foot_R"),
         ("foot", "foot_L"), ("upper_arm_r", "upper_arm_r"), ("upper_arm_l", "upper_arm_l"), ("forearm_r", "forearm_r"),
         ("forearm_l", "forearm_l"), ("spear", "spear")] + [("shard%02d" % i, "shield") for i in range(12)]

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
scene.render.film_transparent = False
try:
    scene.view_settings.view_transform = "AgX"
except TypeError:
    pass
ee = scene.eevee
for attr, val in (("taa_render_samples", 32), ("use_shadows", True), ("use_raytracing", True), ("use_gtao", True)):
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
except TypeError:
    pass
try:
    sky.sun_elevation = math.radians(38)
    sky.sun_rotation = math.radians(210)
except AttributeError:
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
bsdf = gm.node_tree.nodes["Principled BSDF"]
bsdf.inputs["Base Color"].default_value = (0.16, 0.15, 0.14, 1)
bsdf.inputs["Roughness"].default_value = 0.9
ground.data.materials.append(gm)

C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()


def load(name):
    """Imports a part's glTF; returns its mesh objects (their matrices identity, the data Z-up)."""
    model = manifest[name]["model"]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    # Blender's AgX whitens a strong blue emitter that the game's ACES keeps blue; a weaker one reads closer.
    for o in objs:
        for slot in o.material_slots:
            if slot.material and slot.material.use_nodes:
                for node in slot.material.node_tree.nodes:
                    if "Emission Strength" in node.inputs:
                        node.inputs["Emission Strength"].default_value *= 0.4
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


cache = {}
placed = []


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
    S = np.diag([K, K, K, 1.0])
    W = M.copy()
    W[:3, 3] *= K
    G = Matrix([list(r) for r in (W @ S)])
    for o in objs:
        o.parent = None
        o.matrix_world = C @ G @ Ci
    placed.extend(objs)
    return objs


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
cam.data.clip_end = 2000


def look(target, azimuth, elevation, dist, lens=50):
    """The camera `dist` metres from a target (game metres, Y up), round from the front by `azimuth` degrees (toward
    the mech's right) and up by `elevation`."""
    a, e = math.radians(azimuth), math.radians(elevation)
    t = Vector(target)
    d = Vector((-math.sin(a) * math.cos(e), -math.sin(e), math.cos(a) * math.cos(e)))
    pos_game = t - d * dist
    to_bl = lambda v: Vector((v[0], -v[2], v[1]))
    cam.location = to_bl(pos_game)
    direction = to_bl(t) - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


def shoot(view):
    scene.render.filepath = os.path.join(out, view + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)


def build(kind, only=None):
    clear()
    F = pose(kind)
    for name, key in PLACE:
        if only and name not in only:
            continue
        place(name, F[key])
    return F


for view in views:
    if view in ("front", "back", "side"):
        build("stand")
        az = {"front": -32, "back": 150, "side": 90}[view]
        look((0, 3.6 * K, 0), az, 8, 64 if view != "side" else 60)
        shoot(view)
    elif view in ("head", "body"):
        F = build("stand", only=None if view == "head" else {n for n, _ in PLACE if not n.startswith("shard")})
        if view == "head":
            look((0, 6.1 * K, 0), 30, 4, 18, lens=50)
        else:
            look((0, 3.6 * K, 0), 25, 8, 64)
        shoot(view)
    elif view == "raised":
        build("raised")
        look((0, 3.4 * K, 0), -20, 6, 62)
        shoot(view)
    elif view == "spear":
        F = build("stand", only={"spear", "forearm_r"})
        head = (F["spear"] @ np.array([0, 0, -3.6, 1]))[:3] * K
        look(head, 20, 2, 16, lens=50)
        shoot(view)
    elif view in ("shield", "shieldback"):
        clear()
        for i in range(12):
            place("shard%02d" % i, T((0, 4.4, 0)))
        look((0, 3.7 * K, 0), 12 if view == "shield" else 160, 4, 54)
        shoot(view)
