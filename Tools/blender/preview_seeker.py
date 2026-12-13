"""Renders a quick look at the SEEKER: its parts (Assets/models/seeker_*) put together in a pose the way the game puts
them together, each part at its joint's frame times the mechs' scale, lit by a sun over a ground. For checking
Tools/build_mech_seeker.py's output without building the game.

Usage: Blender -b -P Tools/blender/preview_seeker.py -- <models folder> <out folder> [view ...] [--size W H]
Views: front, back, side, head, open, grip, closed, extras, coil, rocks (none named: all). Each is written as
<out>/<view>.png. open/grip/closed are close-ups of the right forearm and its three claws at those angles (grip with
the boulder in them); extras is the tendril and the trail, coil the coil (on a trail patch), rocks the two boulders.

The parts are built round their joints in the parts' units, +Y up, facing -Z; the glTF importer turns them Y-up to
Z-up as it reads them, so each object's matrix is that turn times the joint's frame times the scale, times the turn
undone. The claws go where the game puts them: forearm_r x T(wrist) x rotY(k 120 deg) x T(0, 0, ring) x rotX(angle).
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
views = argv[2:] or ["front", "back", "side", "head", "open", "grip", "closed", "extras", "coil", "rocks"]
os.makedirs(out, exist_ok=True)
K = 3.0
manifest = json.load(open(os.path.join(models, "seeker_parts.json")))["parts"]

# MARK: the pose, in the parts' units (Y up, facing -Z)


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    return v / max(np.linalg.norm(v), 1e-12)


def T(p):
    M = np.eye(4)
    M[:3, 3] = p
    return M


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0, 0], [0, c, -s, 0], [0, s, c, 0], [0, 0, 0, 1.0]])


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s, 0], [0, 1, 0, 0], [-s, 0, c, 0], [0, 0, 0, 1.0]])


def bone(a, b, xhint=(1, 0, 0)):
    """A bone's frame at joint a, hanging down its -Y to joint b: y from b to a, x as near `xhint` as it can be."""
    y = unit(np.asarray(a) - np.asarray(b))
    x = unit(np.asarray(xhint) - y * np.dot(xhint, y))
    z = np.cross(x, y)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, a
    return M


def ik(a, c, l1, l2, pole):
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


ANGLES = manifest["forearm_r"]["points"]["angles"]
STATE = {"open": ANGLES[0], "grip": ANGLES[1], "closed": ANGLES[2]}


def pose(claws="closed", reach=False):
    """Each part's frame (4x4, parts' units) standing, a little crouched, arms hanging; `reach` raises the right
    forearm forward."""
    F = {}
    thigh, shin, sole = -pt("thigh", "knee")[1], -pt("shin", "ankle")[1], -pt("foot", "sole")[1]
    hip_y = thigh + shin + sole - 0.12
    F["pelvis"] = T((0, hip_y, 0))
    F["torso"] = F["pelvis"] @ T(pt("pelvis", "waist")) @ rot_x(-0.08)
    F["vines_front"] = F["torso"] @ T(pt("torso", "vineFront"))
    F["vines_back"] = F["torso"] @ T(pt("torso", "vineBack"))
    for s, side in ((1, "R"), (-1, "L")):
        hip = (F["pelvis"] @ np.append(pt("pelvis", "hip" + side), 1))[:3]
        ankle = np.array([s * 0.82, sole, 0.05])
        knee = ik(hip, ankle, thigh, shin, (0, 0, -1))
        F["thigh_" + side] = bone(hip, knee)
        F["shin_" + side] = bone(knee, ankle)
        F["foot_" + side] = T(ankle)
    upper = -pt("upper_arm_r", "elbow")[1]
    fore_l = -pt("forearm_l", "grip")[1]
    sR = (F["torso"] @ np.append(pt("torso", "shoulderR"), 1))[:3]
    sL = (F["torso"] @ np.append(pt("torso", "shoulderL"), 1))[:3]
    eR = sR + unit((0.18, -1, -0.12)) * upper
    eL = sL + unit((-0.18, -1, -0.05)) * upper
    F["upper_arm_r"] = bone(sR, eR)
    F["upper_arm_l"] = bone(sL, eL)
    gL = eL + unit((-0.06, -1, -0.3)) * fore_l
    F["forearm_l"] = bone(eL, gL)
    wR = eR + unit((0.05, -0.55, -1.0) if reach else (0.06, -1, -0.45)) * 1.25
    F["forearm_r"] = bone(eR, wR)
    ring = pt("forearm_r", "ring")
    theta = STATE[claws]
    for k in range(3):
        F["claw%d" % k] = F["forearm_r"] @ T(pt("forearm_r", "wrist")) @ rot_y(k * 2 * math.pi / 3) @ T(ring) @ rot_x(theta)
    F["rock"] = F["forearm_r"] @ T(pt("forearm_r", "hold"))
    return F


BODY = [("pelvis", "pelvis"), ("torso", "torso"), ("vines_front", "vines_front"), ("vines_back", "vines_back"),
        ("thigh", "thigh_R"), ("thigh", "thigh_L"), ("shin", "shin_R"), ("shin", "shin_L"), ("foot", "foot_R"),
        ("foot", "foot_L"), ("upper_arm_r", "upper_arm_r"), ("upper_arm_l", "upper_arm_l"), ("forearm_r", "forearm_r"),
        ("forearm_l", "forearm_l"), ("claw", "claw0"), ("claw", "claw1"), ("claw", "claw2")]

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
bsdf.inputs["Base Color"].default_value = (0.2, 0.19, 0.17, 1)
bsdf.inputs["Roughness"].default_value = 0.9
ground.data.materials.append(gm)

C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()


VARIANT = [0]   # which of a part's variant models to show (0: its own model)


def model_of(name):
    v = VARIANT[0]
    variants = manifest[name].get("variants", [])
    return variants[v - 1] if 0 < v <= len(variants) else manifest[name]["model"]


def load(name):
    """Imports a part's glTF; returns its mesh objects (their matrices identity, the data Z-up)."""
    model = model_of(name)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in objs:
        for slot in o.material_slots:
            mat = slot.material
            if mat and mat.use_nodes:
                for node in mat.node_tree.nodes:
                    if "Emission Strength" in node.inputs:
                        node.inputs["Emission Strength"].default_value *= 0.5
                # The game culls back faces; so does this.
                mat.use_backface_culling = True
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    return objs


cache = {}
placed = []


def place(name, M):
    key = (name, model_of(name))
    if key not in cache:
        cache[key] = load(name)
        objs = cache[key]
    else:
        objs = []
        for o in cache[key]:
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


def build(claws="closed", reach=False, rock=None, only=None, keep=False, at_x=0.0):
    if not keep:
        clear()
    F = pose(claws, reach)
    for name, key in BODY:
        if only and name not in only and key not in only:
            continue
        place(name, T((at_x, 0, 0)) @ F[key])
    if rock:
        place(rock, F["rock"])
    return F


def at(F, key, p=(0, 0, 0)):
    return (F[key] @ np.append(np.asarray(p, dtype=np.float64), 1))[:3] * K


for shot in views:
    # "vines_front" and the like: the same view, written under that name.
    view = shot[len("vines_"):] if shot.startswith("vines_") else shot
    shoot_ = shoot
    shoot = lambda v, _s=shot, _f=shoot_: _f(_s)
    if view == "close":
        # A close look at the right leg and the right arm: what they are made of.
        F = build("closed")
        look(at(F, "thigh_R", (0, -1.4, 0)), -35, 8, 20)
        shoot(view)
    elif view == "variants":
        # The four variants side by side.
        clear()
        for v in range(4):
            VARIANT[0] = v
            build("closed", keep=True, at_x=(v - 1.5) * 4.6)
        VARIANT[0] = 0
        look((0, 3.3 * K, 0), -12, 5, 115, lens=50)
        shoot(view)
    elif view in ("front", "back", "side"):
        build("closed")
        az = {"front": -30, "back": 150, "side": 90}[view]
        look((0, 3.3 * K, 0), az, 6, 66)
        shoot(view)
    elif view == "head":
        F = build("closed")
        look(at(F, "torso", (0, 2.1, -0.5)), 22, 6, 16)
        shoot(view)
    elif view in ("open", "grip", "closed"):
        only = {"forearm_r", "claw0", "claw1", "claw2"}
        F = build(view, reach=True, rock="rock" if view == "grip" else None, only=only)
        look(at(F, "forearm_r", (0, -1.5, 0)), 70, 10, 24)
        shoot(view)
    elif view == "extras":
        # The tendril reaching out to the right, as the game would aim it; two trail patches overlapping beside it.
        clear()
        lean = np.eye(4)
        c, sn = math.cos(-1.15), math.sin(-1.15)
        lean[:2, :2] = [[c, -sn], [sn, c]]
        place("tendril", T((-0.5, 0, 0)) @ lean)
        place("trail", T((-1.2, 0, -1.4)))
        place("trail", T((0.6, 0, -1.9)) @ rot_y(1.3))
        look((11, 7, 0), -15, 12, 88, lens=35)
        shoot(view)
    elif view == "coil":
        # The coil (round a held person's middle) and a trail patch, close.
        clear()
        place("coil", T((0, 0, 0)))
        place("trail", T((0, 0, 0)))
        look((0, 0.9, 0), 20, 32, 9)
        shoot(view)
    elif view == "rocks":
        clear()
        place("rock", T((-0.85, 0.62, 0)) @ rot_y(0.44))
        place("rock_b", T((0.85, 0.62, 0)) @ rot_y(-0.5))
        look((0, 1.9, 0), -25, 14, 24)
        shoot(view)
    shoot = shoot_
