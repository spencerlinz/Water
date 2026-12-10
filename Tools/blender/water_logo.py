"""Renders SYLVARA for Water's logo and app icon: side on, facing right, on black; from its feet and back it is water,
which turns into the solid mech toward the front, the rifle solid. What the war is over, and what it is fought with.

Usage: Blender -b -P Tools/blender/water_logo.py -- <models folder> <pose.json> <out folder> [view ...]
       [--size W H] [--samples N] [--split S] [--cpu]
Views: logo (wide, the whole mech), icon (square, the whole mech), close (square, the hull and rifle, for small
icons). Each is written as <out>/<view>.png. --split moves where water turns to mech (metres along the way it turns;
more is more water).

The pose is the game's own (`Slipstream --logo-pose <file>`): each part's frame in game metres, Y up, facing -Z. The
parts (Assets/models/sylvara_*) are built round their joints in the parts' units; the glTF importer turns them Y-up to
Z-up as it reads them, so each object's matrix is that turn times the frame times the parts' scale, times the turn
undone. In Blender the mech faces +Y with Z up; the camera stands off its right (+X), so it faces right in the picture.

Water and mech meet along a ragged line that runs up and forward: below and behind it every surface is clear water
(rippled, a little blue, lit through), across it the armour is wet and dark, above and ahead of it as the game draws it.
Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]


def option(name, count, default):
    global argv
    if name not in argv:
        return default
    k = argv.index(name)
    vals = argv[k + 1:k + 1 + count]
    argv = argv[:k] + argv[k + 1 + count:]
    return vals


def flag(name):
    global argv
    if name in argv:
        argv.remove(name)
        return True
    return False


size_opt = option("--size", 2, None)
samples = int(option("--samples", 1, ["256"])[0])
split = float(option("--split", 1, ["0"])[0])
aim = float(option("--aim", 1, ["3"])[0])
cpu = flag("--cpu")
models, pose_path, out = argv[0], argv[1], argv[2]
views = argv[3:] or ["logo", "icon", "close"]
os.makedirs(out, exist_ok=True)
manifest = json.load(open(os.path.join(models, "sylvara_parts.json")))["parts"]
pose = json.load(open(pose_path))
K = float(pose["size"])
ground_z = float(pose.get("ground", 0.0))

PLACE = [("pelvis", "pelvis"), ("torso", "torso"), ("thigh", "thigh_L"), ("thigh", "thigh_R"), ("shin", "shin_L"),
         ("shin", "shin_R"), ("foot", "foot_L"), ("foot", "foot_R"), ("arm_rifle", "arm_rifle"),
         ("arm_left", "arm_left"), ("wing_r", "wing_r"), ("wing_l", "wing_l")]

# MARK: the scene

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
cy = scene.cycles
cy.samples = samples
cy.use_denoising = True
cy.max_bounces = 16
cy.transmission_bounces = 16
cy.glossy_bounces = 8
cy.transparent_max_bounces = 16
cy.caustics_reflective = True
cy.caustics_refractive = True
cy.blur_glossy = 0.5
if not cpu:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    try:
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        cy.device = "GPU"
    except (TypeError, AttributeError):
        pass
scene.render.film_transparent = False
try:
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
except TypeError:
    pass

# The world: black where the camera looks straight at it; to everything else (what the water and the armour reflect
# and show through them) a dim studio, lighter overhead, a cool band on the horizon.
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
wn = world.node_tree.nodes
wl = world.node_tree.links
bg = wn["Background"]
path = wn.new("ShaderNodeLightPath")
grad_coord = wn.new("ShaderNodeTexCoord")
sep = wn.new("ShaderNodeSeparateXYZ")
wl.new(grad_coord.outputs["Generated"], sep.inputs[0])
ramp = wn.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].position = 0.45
ramp.color_ramp.elements[0].color = (0.004, 0.006, 0.009, 1)
ramp.color_ramp.elements[1].position = 1.0
ramp.color_ramp.elements[1].color = (0.11, 0.14, 0.18, 1)
band = ramp.color_ramp.elements.new(0.52)
band.color = (0.05, 0.09, 0.13, 1)
wl.new(sep.outputs["Z"], ramp.inputs[0])
mix_w = wn.new("ShaderNodeMix")
mix_w.data_type = "RGBA"
wl.new(path.outputs["Is Camera Ray"], mix_w.inputs["Factor"])
wl.new(ramp.outputs[0], mix_w.inputs[6])
mix_w.inputs[7].default_value = (0, 0, 0, 1)
wl.new(mix_w.outputs[2], bg.inputs[0])
bg.inputs[1].default_value = 1.0


def area(name, loc, target, size, energy, color=(1, 1, 1), shape="RECTANGLE", size_y=None):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = energy
    light.color = color
    light.shape = shape
    light.size = size
    if size_y is not None:
        light.size_y = size_y
    obj = bpy.data.objects.new(name, light)
    obj.location = Vector(loc)
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    return obj


# Lights, about a mech some 8 m tall standing at the origin (Blender: facing +Y, Z up; the camera off +X). They light
# only the mech, so the black water under it holds its reflection and none of theirs.
mid = (0, 1, 4.5)
lights = [
    area("key", (18, 9, 12), mid, 8, 6000, (1.0, 0.96, 0.9)),
    area("rim_back", (-8, -16, 8), (0, 0, 5), 3, 9000, (0.75, 0.88, 1.0), size_y=12),
    area("rim_front", (-8, 16, 8), (0, 3, 5), 3, 7000, (0.85, 0.93, 1.0), size_y=12),
    area("top", (2, 0, 18), (0, 0, 4), 8, 3500, (0.9, 0.95, 1.0)),
    # Behind the mech, straight at the camera: never seen itself, only through the water, which it fills with light.
    area("through", (-18, -1, 3.5), (0, 0, 3.5), 12, 7000, (0.55, 0.8, 1.0), size_y=9),
]

# The floor: black water, rippled, holding the mech's reflection and gone into the dark a little way off.
bpy.ops.mesh.primitive_plane_add(size=300, location=(0, 0, ground_z))
floor = bpy.context.active_object
fm = bpy.data.materials.new("floor")
fm.use_nodes = True
fnodes, flinks = fm.node_tree.nodes, fm.node_tree.links
fb = fnodes["Principled BSDF"]
fb.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1)
fb.inputs["Roughness"].default_value = 0.035
fb.inputs["IOR"].default_value = 1.333
fcoord = fnodes.new("ShaderNodeTexCoord")
fnoise = fnodes.new("ShaderNodeTexWave")
fnoise.wave_type = "RINGS"
fnoise.inputs["Scale"].default_value = 0.06
fnoise.inputs["Distortion"].default_value = 6
fnoise.inputs["Detail"].default_value = 3
flinks.new(fcoord.outputs["Object"], fnoise.inputs["Vector"])
fbump = fnodes.new("ShaderNodeBump")
fbump.inputs["Strength"].default_value = 0.05
fbump.inputs["Distance"].default_value = 0.02
flinks.new(fnoise.outputs["Fac"], fbump.inputs["Height"])
flinks.new(fbump.outputs["Normal"], fb.inputs["Normal"])
# Out past the mech the floor goes to plain black, so there is no edge to it.
fdist = fnodes.new("ShaderNodeVectorMath")
fdist.operation = "LENGTH"
flinks.new(fcoord.outputs["Object"], fdist.inputs[0])
fmap = fnodes.new("ShaderNodeMapRange")
fmap.inputs["From Min"].default_value = 9
fmap.inputs["From Max"].default_value = 26
flinks.new(fdist.outputs["Value"], fmap.inputs["Value"])
fblack = fnodes.new("ShaderNodeEmission")
fblack.inputs["Color"].default_value = (0, 0, 0, 1)
fmix = fnodes.new("ShaderNodeMixShader")
flinks.new(fmap.outputs["Result"], fmix.inputs["Fac"])
flinks.new(fb.outputs["BSDF"], fmix.inputs[1])
flinks.new(fblack.outputs["Emission"], fmix.inputs[2])
flinks.new(fmix.outputs["Shader"], fnodes["Material Output"].inputs["Surface"])
floor.data.materials.append(fm)

# MARK: water and mech

# The way it turns: up and forward (Blender +Z, +Y). `depth` along it, ragged by noise over `RAG` metres either way:
# below `EDGE` water, above it mech. The water's body reaches a little past the edge, over the armour, and the armour a
# little into the water, seen through it.
TURN = Vector((0, 0.8, 0.6)).normalized()
EDGE = 3.9 + split
RAG = 0.9
WATER_REACH = 0.45   # the water's body goes this far past the edge, onto the armour
SOLID_REACH = 1.1    # the armour goes this far into the water
# The arms and the rifle stay as they are, all of them: what the war is fought with. The legs are all water.
SOLID = {"arm_rifle", "arm_left"}
LIQUID = {"thigh", "shin", "foot"}


def depth_socket(nodes, links, pos):
    """How far along the way it turns a point is, ragged: below EDGE it is water."""
    along = nodes.new("ShaderNodeVectorMath")
    along.operation = "DOT_PRODUCT"
    along.inputs[1].default_value = TURN
    links.new(pos, along.inputs[0])
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 0.42
    noise.inputs["Detail"].default_value = 5
    noise.inputs["Roughness"].default_value = 0.62
    links.new(pos, noise.inputs["Vector"])
    centred = nodes.new("ShaderNodeMath")
    centred.operation = "MULTIPLY_ADD"
    centred.inputs[1].default_value = RAG * 2
    centred.inputs[2].default_value = -RAG
    links.new(noise.outputs["Fac"], centred.inputs[0])
    total = nodes.new("ShaderNodeMath")
    total.operation = "ADD"
    links.new(along.outputs["Value"], total.inputs[0])
    links.new(centred.outputs["Value"], total.inputs[1])
    return total.outputs["Value"]


def ramp(nodes, links, value, a, b):
    """0 at a, 1 at b, smoothly."""
    r = nodes.new("ShaderNodeMapRange")
    r.interpolation_type = "SMOOTHSTEP"
    r.inputs["From Min"].default_value = a
    r.inputs["From Max"].default_value = b
    links.new(value, r.inputs["Value"])
    return r.outputs["Result"]


def make_wet(mat):
    """The armour near the water wet: darker and glossy; its blue lamps out where the water has it."""
    if not mat.use_nodes:
        return
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    principled = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
    if principled is None:
        return
    geo = nodes.new("ShaderNodeNewGeometry")
    d = depth_socket(nodes, links, geo.outputs["Position"])
    wet = ramp(nodes, links, d, EDGE + 2.0, EDGE + 0.2)
    base = principled.inputs["Base Color"]
    darker = nodes.new("ShaderNodeMix")
    darker.data_type = "RGBA"
    darker.blend_type = "MULTIPLY"
    darker.inputs[7].default_value = (0.42, 0.48, 0.55, 1)
    links.new(wet, darker.inputs["Factor"])
    if base.links:
        links.new(base.links[0].from_socket, darker.inputs[6])
    else:
        darker.inputs[6].default_value = base.default_value
    links.new(darker.outputs[2], base)
    rough = principled.inputs["Roughness"]
    glossy = nodes.new("ShaderNodeMix")
    glossy.data_type = "FLOAT"
    glossy.inputs[3].default_value = 0.06
    links.new(wet, glossy.inputs["Factor"])
    if rough.links:
        links.new(rough.links[0].from_socket, glossy.inputs[2])
    else:
        glossy.inputs[2].default_value = rough.default_value
    links.new(glossy.outputs[0], rough)
    if "Emission Strength" in principled.inputs:
        es = principled.inputs["Emission Strength"]
        dry = ramp(nodes, links, d, EDGE + 0.3, EDGE + 1.2)
        fade = nodes.new("ShaderNodeMath")
        fade.operation = "MULTIPLY"
        fade.inputs[0].default_value = es.default_value * 0.5
        links.new(dry, fade.inputs[1])
        links.new(fade.outputs["Value"], es)


def water_material():
    m = bpy.data.materials.new("water")
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    w = nodes["Principled BSDF"]
    w.inputs["Base Color"].default_value = (0.86, 0.96, 1.0, 1)
    w.inputs["Roughness"].default_value = 0.01
    w.inputs["IOR"].default_value = 1.333
    w.inputs["Transmission Weight"].default_value = 1.0
    geo = nodes.new("ShaderNodeNewGeometry")
    ripples = nodes.new("ShaderNodeTexNoise")
    ripples.inputs["Scale"].default_value = 3.0
    ripples.inputs["Detail"].default_value = 6
    links.new(geo.outputs["Position"], ripples.inputs["Vector"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.18
    bump.inputs["Distance"].default_value = 0.03
    links.new(ripples.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], w.inputs["Normal"])
    absorb = nodes.new("ShaderNodeVolumeAbsorption")
    absorb.inputs["Color"].default_value = (0.5, 0.8, 0.95, 1)
    absorb.inputs["Density"].default_value = 0.18
    links.new(absorb.outputs["Volume"], nodes["Material Output"].inputs["Volume"])
    return m


C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
Ci = C.inverted()
done_mats = set()


def load(name):
    model = manifest[name]["model"]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, model, model + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before and o.type != "MESH":
            bpy.data.objects.remove(o)
    for o in objs:
        for slot in o.material_slots:
            if slot.material and slot.material.name not in done_mats:
                done_mats.add(slot.material.name)
                make_wet(slot.material)
    return objs


# The rifle raised from where the game holds it at rest (pointing at the ground ahead) to `aim` degrees, both arms
# turned together about the line through the shoulders, as the game raises them, so the left hand stays under it.
arm = pose["frames"]["arm_rifle"]
shoulder = Vector(arm[12:15])
axis = Vector(arm[0:3]).normalized()
muzzle = Vector(manifest["arm_rifle"]["points"]["muzzle"]) * K
to_muzzle = Matrix([[arm[c * 4 + r] for c in range(3)] for r in range(3)]) @ muzzle
pitch = math.degrees(math.atan2(to_muzzle.y, -to_muzzle.z))
RAISE = Matrix.Translation(shoulder) @ Matrix.Rotation(math.radians(aim - pitch), 4, axis) @ Matrix.Translation(-shoulder)
print("rifle raised from %.1f to %.1f degrees" % (pitch, aim))

mech = []
solid = []
liquid = []
cache = {}
for name, key in PLACE:
    if name not in cache:
        cache[name] = load(name)
        objs = cache[name]
    else:
        objs = []
        for o in cache[name]:
            c = o.copy()
            scene.collection.objects.link(c)
            objs.append(c)
    F = pose["frames"][key]
    frame = Matrix([[F[c * 4 + r] for c in range(4)] for r in range(4)])
    if name in SOLID:
        frame = RAISE @ frame
    G = frame @ Matrix.Diagonal((K, K, K, 1.0))
    for o in objs:
        o.parent = None
        o.matrix_world = C @ G @ Ci
    (solid if name in SOLID else mech).extend(objs)
    if name in LIQUID:
        liquid.extend(objs)

# Every part in world space, its own mesh, so the water can be made of them all at once and each cut where it goes.
for o in mech + solid:
    o.data = o.data.copy()
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)

body = bmesh.new()
for o in mech:
    body.from_mesh(o.data)
water_mesh = bpy.data.meshes.new("water")
body.to_mesh(water_mesh)
body.free()
water_obj = bpy.data.objects.new("water", water_mesh)
scene.collection.objects.link(water_obj)
# The legs were only needed for the water's shape.
for o in liquid:
    mech.remove(o)
    bpy.data.objects.remove(o)


def gn_tree(name):
    tree = bpy.data.node_groups.new(name, "GeometryNodeTree")
    tree.interface.new_socket("Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    tree.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    gin = tree.nodes.new("NodeGroupInput")
    gout = tree.nodes.new("NodeGroupOutput")
    return tree, gin, gout


# The armour: gone where the water is deep.
cut, cin, cout = gn_tree("cut")
pos = cut.nodes.new("GeometryNodeInputPosition")
d = depth_socket(cut.nodes, cut.links, pos.outputs["Position"])
deep = cut.nodes.new("ShaderNodeMath")
deep.operation = "LESS_THAN"
deep.inputs[1].default_value = EDGE - SOLID_REACH
cut.links.new(d, deep.inputs[0])
delete = cut.nodes.new("GeometryNodeDeleteGeometry")
delete.domain = "FACE"
cut.links.new(cin.outputs[0], delete.inputs["Geometry"])
cut.links.new(deep.outputs["Value"], delete.inputs["Selection"])
cut.links.new(delete.outputs[0], cout.inputs[0])
for o in mech:
    o.modifiers.new("cut", "NODES").node_group = cut

# The water: the whole mech's shape in voxels, melted the deeper it is in the water and rippled, kept below the edge.
wt, win, wout = gn_tree("water")
n, l = wt.nodes, wt.links
to_vol = n.new("GeometryNodeMeshToVolume")
to_vol.inputs["Resolution Mode"].default_value = "Size"
to_vol.inputs["Voxel Size"].default_value = 0.05
to_vol.inputs["Interior Band Width"].default_value = 0.25
l.new(win.outputs[0], to_vol.inputs["Mesh"])
to_mesh = n.new("GeometryNodeVolumeToMesh")
to_mesh.inputs["Threshold"].default_value = 0.1
l.new(to_vol.outputs[0], to_mesh.inputs["Volume"])
wpos = n.new("GeometryNodeInputPosition")
wd = depth_socket(n, l, wpos.outputs["Position"])
melt = ramp(n, l, wd, EDGE + WATER_REACH, EDGE - 2.2)
blur = n.new("GeometryNodeBlurAttribute")
blur.data_type = "FLOAT_VECTOR"
blur.inputs["Iterations"].default_value = 45
l.new(wpos.outputs["Position"], blur.inputs["Value"])
mixp = n.new("ShaderNodeMix")
mixp.data_type = "VECTOR"
l.new(melt, mixp.inputs["Factor"])
l.new(wpos.outputs["Position"], mixp.inputs[4])
l.new(blur.outputs["Value"], mixp.inputs[5])
setp = n.new("GeometryNodeSetPosition")
l.new(to_mesh.outputs[0], setp.inputs["Geometry"])
l.new(mixp.outputs[1], setp.inputs["Position"])
# Ripples and swells over it, stronger the deeper it is.
npos = n.new("GeometryNodeInputPosition")
normal = n.new("GeometryNodeInputNormal")
swell = n.new("ShaderNodeTexNoise")
swell.inputs["Scale"].default_value = 0.9
swell.inputs["Detail"].default_value = 3
l.new(npos.outputs["Position"], swell.inputs["Vector"])
amt = n.new("ShaderNodeMath")
amt.operation = "MULTIPLY_ADD"
amt.inputs[1].default_value = 0.34
amt.inputs[2].default_value = -0.17
# Rivulets: thin bands running down, wavering.
runs = n.new("ShaderNodeTexWave")
runs.wave_type = "BANDS"
runs.bands_direction = "X"
runs.inputs["Scale"].default_value = 2.2
runs.inputs["Distortion"].default_value = 7
runs.inputs["Detail"].default_value = 2
stretch = n.new("ShaderNodeVectorMath")
stretch.operation = "MULTIPLY"
stretch.inputs[1].default_value = (1.0, 1.0, 0.18)
l.new(npos.outputs["Position"], stretch.inputs[0])
l.new(stretch.outputs["Vector"], runs.inputs["Vector"])
both = n.new("ShaderNodeMath")
both.operation = "MULTIPLY_ADD"
both.inputs[1].default_value = 0.35
l.new(runs.outputs["Fac"], both.inputs[0])
l.new(swell.outputs["Fac"], both.inputs[2])
l.new(both.outputs["Value"], amt.inputs[0])
amt2 = n.new("ShaderNodeMath")
amt2.operation = "MULTIPLY_ADD"
l.new(amt.outputs["Value"], amt2.inputs[0])
l.new(melt, amt2.inputs[1])
# A film's thickness off the armour everywhere, so where the water runs over it the two never meet.
amt2.inputs[2].default_value = 0.05
off = n.new("ShaderNodeVectorMath")
off.operation = "SCALE"
l.new(normal.outputs["Normal"], off.inputs[0])
l.new(amt2.outputs["Value"], off.inputs["Scale"])
setp2 = n.new("GeometryNodeSetPosition")
l.new(setp.outputs[0], setp2.inputs["Geometry"])
l.new(off.outputs["Vector"], setp2.inputs["Offset"])
# Only below the edge (and a little over the armour past it).
dry = n.new("ShaderNodeMath")
dry.operation = "GREATER_THAN"
dry.inputs[1].default_value = EDGE + WATER_REACH
l.new(wd, dry.inputs[0])
wdel = n.new("GeometryNodeDeleteGeometry")
wdel.domain = "FACE"
l.new(setp2.outputs[0], wdel.inputs["Geometry"])
l.new(dry.outputs["Value"], wdel.inputs["Selection"])
smooth = n.new("GeometryNodeSetShadeSmooth")
l.new(wdel.outputs[0], smooth.inputs["Mesh"])
setm = n.new("GeometryNodeSetMaterial")
setm.inputs["Material"].default_value = water_material()
l.new(smooth.outputs[0], setm.inputs["Geometry"])
drops = n.new("GeometryNodeDistributePointsOnFaces")
drops.inputs["Density"].default_value = 3.0
down = n.new("ShaderNodeSeparateXYZ")
l.new(normal.outputs["Normal"], down.inputs[0])
under = n.new("ShaderNodeMath")
under.operation = "LESS_THAN"
under.inputs[1].default_value = -0.35
l.new(down.outputs["Z"], under.inputs[0])
l.new(wdel.outputs[0], drops.inputs["Mesh"])
l.new(under.outputs["Value"], drops.inputs["Selection"])
sphere = n.new("GeometryNodeMeshUVSphere")
sphere.inputs["Segments"].default_value = 16
sphere.inputs["Rings"].default_value = 10
sphere.inputs["Radius"].default_value = 1.0
size = n.new("FunctionNodeRandomValue")
size.data_type = "FLOAT"
size.inputs["Min"].default_value = 0.035
size.inputs["Max"].default_value = 0.1
fall = n.new("FunctionNodeRandomValue")
fall.data_type = "FLOAT"
fall.inputs["Min"].default_value = -0.4
fall.inputs["Max"].default_value = 1.6
fall.inputs["Seed"].default_value = 7
# Some hang where they are; the rest have let go and fall, below the water, stretched by it.
drop_at = n.new("ShaderNodeCombineXYZ")
clamp = n.new("ShaderNodeMath")
clamp.operation = "MAXIMUM"
clamp.inputs[1].default_value = 0.0
l.new(fall.outputs[0], clamp.inputs[0])
neg = n.new("ShaderNodeMath")
neg.operation = "MULTIPLY"
neg.inputs[1].default_value = -1.0
l.new(clamp.outputs["Value"], neg.inputs[0])
l.new(neg.outputs["Value"], drop_at.inputs["Z"])
moved = n.new("GeometryNodeSetPosition")
l.new(drops.outputs["Points"], moved.inputs["Geometry"])
l.new(drop_at.outputs["Vector"], moved.inputs["Offset"])
stretch_z = n.new("ShaderNodeCombineXYZ")
stretch_z.inputs["X"].default_value = 1.0
stretch_z.inputs["Y"].default_value = 1.0
long = n.new("ShaderNodeMath")
long.operation = "MULTIPLY_ADD"
long.inputs[1].default_value = 0.6
long.inputs[2].default_value = 1.0
l.new(clamp.outputs["Value"], long.inputs[0])
l.new(long.outputs["Value"], stretch_z.inputs["Z"])
scale = n.new("ShaderNodeVectorMath")
scale.operation = "SCALE"
l.new(stretch_z.outputs["Vector"], scale.inputs[0])
l.new(size.outputs[0], scale.inputs["Scale"])
inst = n.new("GeometryNodeInstanceOnPoints")
l.new(moved.outputs[0], inst.inputs["Points"])
l.new(sphere.outputs["Mesh"], inst.inputs["Instance"])
l.new(scale.outputs["Vector"], inst.inputs["Scale"])
real = n.new("GeometryNodeRealizeInstances")
l.new(inst.outputs["Instances"], real.inputs["Geometry"])
dsm = n.new("GeometryNodeSetShadeSmooth")
l.new(real.outputs[0], dsm.inputs["Mesh"])
dmat = n.new("GeometryNodeSetMaterial")
dmat.inputs["Material"].default_value = setm.inputs["Material"].default_value
l.new(dsm.outputs[0], dmat.inputs["Geometry"])
join = n.new("GeometryNodeJoinGeometry")
l.new(setm.outputs[0], join.inputs["Geometry"])
l.new(dmat.outputs[0], join.inputs["Geometry"])
l.new(join.outputs[0], wout.inputs[0])
water_obj.modifiers.new("water", "NODES").node_group = wt

mech_set = bpy.data.collections.new("lit")
scene.collection.children.link(mech_set)
for o in mech + solid + [water_obj]:
    mech_set.objects.link(o)
for light in lights:
    try:
        light.light_linking.receiver_collection = mech_set
    except AttributeError:
        pass

# MARK: the camera

cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.sensor_fit = "VERTICAL"
cam.data.sensor_height = 24
cam.data.clip_end = 2000


def look(target, dist, elevation, lens, swing=0.0):
    """From off the mech's right (+X), `dist` metres from `target`, up by `elevation` degrees, turned `swing`
    degrees toward its front."""
    e, s = math.radians(elevation), math.radians(swing)
    d = Vector((math.cos(e) * math.cos(s), math.cos(e) * math.sin(s), math.sin(e)))
    cam.location = Vector(target) + d * dist
    cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


# Each view: its size, what the camera looks at, from how far, how far up, and the lens.
FRAMES = {
    "logo": ((2000, 1500), (0, 2.6, 3.9), 27, 2, 50),
    "icon": ((2048, 2048), (0, 2.3, 4.0), 25.5, 2, 50),
    "close": ((2048, 2048), (0, 2.2, 5.6), 14, 2, 50),
}
for view in views:
    (w, h), target, dist, elev, lens = FRAMES[view]
    if size_opt:
        w, h = int(size_opt[0]), int(size_opt[1])
    scene.render.resolution_x, scene.render.resolution_y = w, h
    look(target, dist, elev, lens)
    scene.render.filepath = os.path.join(out, view + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", scene.render.filepath)
