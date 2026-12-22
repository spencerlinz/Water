"""Simulates and renders the picture books the game's effects are drawn from (`Shaders/Gfx/Effects.msl`): a fireball that
boils up and burns out into smoke, a puff of smoke or dust that rolls outward and thins, a burning flame.

    blender -b -P Tools/gfx/fx_sim.py -- <fireball|puff|flame> <work folder> [bake|render|all] [frames, e.g. 1-64 or 8,20]

Each is a fluid simulation (Mantaflow), then every frame rendered three times by Cycles against nothing:
 a: lit by a red light from the right, a green one from above, a blue one from behind;
 b: the same from the left, below, and the camera's side;
 c: black smoke before a blue wall, its own fire in red: how much of the wall is left is how thin it is.
Added up in the game with the sun's, sky's and fire's light from each of the six ways, that lights it from anywhere.
`Tools/gfx/fx_pack.py` puts the frames together into the atlases."""
import bpy, sys, os, math, time

args = sys.argv[sys.argv.index("--") + 1:]
kind, work = args[0], args[1]
what = args[2] if len(args) > 2 else "all"
frames_arg = args[3] if len(args) > 3 else None
FRAMES = 64
out = os.path.join(work, kind)
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30
SPEC = {
    # size (x, y, z) of the box, where its floor is, what the camera sees (height, and the middle's height)
    "fireball": dict(box=(5.6, 5.6, 5.6), res=124, view=5.3, mid=2.6, aspect=1.0, last=FRAMES),
    "puff": dict(box=(4.4, 4.4, 4.4), res=116, view=4.2, mid=2.2, aspect=1.0, last=FRAMES),
    "flame": dict(box=(1.5, 1.5, 3.0), res=160, view=2.9, mid=1.45, aspect=0.5, last=FRAMES + 46),
}[kind]
scene.frame_start, scene.frame_end = 1, SPEC["last"]

bx, by, bz = SPEC["box"]
def key(obj, path, values):
    for frame, v in values:
        setattr(obj, path, v)
        obj.keyframe_insert(path, frame=frame)


def emitter(loc, size, scale=(1, 1, 1), **kw):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=size, location=loc)
    o = bpy.context.object
    o.scale = scale
    # A lumpy ball: the heaps it starts with grow into the billows.
    t = bpy.data.textures.new("lumps", "CLOUDS")
    t.noise_scale = size * kw.pop("lump", 0.7)
    d = o.modifiers.new("lumps", "DISPLACE")
    d.texture = t
    d.texture_coords = "GLOBAL"
    d.strength = size * kw.pop("rough", 0.9)
    m = o.modifiers.new("Fluid", "FLUID")
    m.fluid_type = "FLOW"
    f = m.flow_settings
    f.flow_behavior = "INFLOW"
    f.surface_distance = 0.6
    f.subframes = 2
    for k, v in kw.items():
        setattr(f, k, v)
    o.hide_render = True
    return o, f


# (Only when it is to be simulated: setting any of this empties the cache.)
if what in ("bake", "all"):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, bz / 2))
    domain = bpy.context.object
    domain.name = "domain"
    domain.scale = (bx, by, bz)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = domain.modifiers.new("Fluid", "FLUID")
    mod.fluid_type = "DOMAIN"
    ds = mod.domain_settings
    ds.domain_type = "GAS"
    ds.resolution_max = int(os.environ.get("FX_RES", SPEC["res"]))
    ds.use_adaptive_domain = False
    ds.cache_directory = os.path.join(out, "cache")
    ds.cache_type = "ALL"
    ds.cache_data_format = "OPENVDB"
    ds.cache_frame_start, ds.cache_frame_end = 1, SPEC["last"]
    ds.use_noise = True
    ds.noise_scale = 2
    ds.noise_strength = 1.2
    for side in ("front", "back", "left", "right", "top", "bottom"):
        setattr(ds, "use_collision_border_" + side, False)


    if kind == "fireball":
        ds.gravity = (0, 0, -9.81)
        ds.alpha, ds.beta = 0.1, 2.8           # it rises by its heat
        ds.vorticity = 0.35
        ds.burning_rate, ds.flame_smoke, ds.flame_vorticity = 0.36, 1.7, 0.9
        ds.flame_ignition, ds.flame_max_temp = 1.3, 2.9
        ds.use_dissolve_smoke, ds.dissolve_speed = True, 80
        ds.time_scale = 1.0
        ds.cfl_condition = 3
        # A burst out of a low middle, and four lesser ones beside it a moment later, thrown out and up.
        _, f = emitter((0, 0, 1.15), 0.34, flow_type="BOTH", fuel_amount=2.4, density=0.8, temperature=2.0,
                       use_initial_velocity=True, velocity_normal=9.0, velocity_random=5.0, velocity_coord=(0, 0, 4.0))
        key(f, "use_inflow", [(1, True), (5, True), (6, False)])
        for k, (x, y, z, s) in enumerate([(0.45, 0.2, 1.3, 0.22), (-0.42, -0.25, 1.25, 0.24), (0.05, -0.45, 1.65, 0.2), (-0.12, 0.4, 1.7, 0.2)]):
            _, f = emitter((x, y, z), s, flow_type="BOTH", fuel_amount=2.0, density=0.8, temperature=2.0,
                           use_initial_velocity=True, velocity_normal=7.0, velocity_random=4.0, velocity_coord=(x * 9, y * 9, 3.0))
            key(f, "use_inflow", [(1, False), (2 + k % 2, True), (6 + k % 3, True), (7 + k % 3, False)])
    elif kind == "puff":
        ds.gravity = (0, 0, -9.81)
        ds.alpha, ds.beta = 0.0, 0.06          # nothing to tell which way up it is
        ds.vorticity = 0.55
        ds.use_dissolve_smoke, ds.dissolve_speed = True, 95
        ds.time_scale = 1.25
        ds.cfl_condition = 3
        # A clump of lumps of every size, each thrown out its own way.
        import random
        rnd = random.Random(12)
        for k in range(18):
            # (Evenly over a ball, each a little out of its place; the first in the middle.)
            z = 0 if k == 0 else 1 - 2 * (k - 0.5) / 17
            w, a = 0 if k == 0 else math.sqrt(1 - z * z), k * 2.4 + rnd.uniform(-0.3, 0.3)
            far = 0 if k == 0 else rnd.uniform(0.35, 0.62)
            x, y, z = w * math.cos(a) * far, w * math.sin(a) * far, z * far
            s = rnd.uniform(0.15, 0.32) * (1.4 if k == 0 else 1)
            v = 3.0 + 3.4 * rnd.random()
            _, f = emitter((x, y, 2.2 + z), s, flow_type="SMOKE", density=1.3, temperature=0.3, use_initial_velocity=True,
                           velocity_normal=1.6, velocity_random=3.2, velocity_coord=(x * v, y * v, z * v))
            on = 1 + k % 4
            key(f, "use_inflow", [(1, on == 1), (on, True), (on + 2 + k % 3, True), (on + 3 + k % 3, False)])
    else:
        ds.gravity = (0, 0, -9.81)
        ds.alpha, ds.beta = 0.1, 2.4
        ds.vorticity = 0.12
        ds.burning_rate, ds.flame_smoke, ds.flame_vorticity = 1.05, 0.35, 0.65
        ds.flame_ignition, ds.flame_max_temp = 1.4, 2.8
        ds.use_dissolve_smoke, ds.dissolve_speed = True, 14
        ds.time_scale = 0.85
        ds.cfl_condition = 3
        for x, y, s in [(0.0, 0.0, 0.17), (0.24, 0.1, 0.12), (-0.25, -0.08, 0.13), (0.06, -0.2, 0.1), (-0.08, 0.22, 0.1)]:
            o, f = emitter((x, y, 0.16), s, scale=(1, 1, 0.45), flow_type="FIRE", fuel_amount=1.25, temperature=1.6,
                           use_initial_velocity=True, velocity_normal=0.5, velocity_random=0.8, velocity_coord=(0, 0, 0.8))
            # Wandering about, so that it licks.
            for frame in range(1, SPEC["last"] + 12, 11):
                a = frame * 0.37 + x * 9
                o.location = (x + 0.09 * math.sin(a), y + 0.09 * math.cos(a * 1.3), 0.16)
                o.keyframe_insert("location", frame=frame)

    t0 = time.time()
    bpy.context.view_layer.objects.active = domain
    domain.select_set(True)
    with bpy.context.temp_override(scene=scene, active_object=domain, object=domain, selected_objects=[domain]):
        print("bake", bpy.ops.fluid.bake_all(), "%.0f s" % (time.time() - t0))
    if what == "bake":
        sys.exit(0)
    domain.hide_render = True
    domain.modifiers["Fluid"].show_render = False

# ---------------------------------------------------------------- the pictures
data = os.path.join(out, "cache", "data")
noise = os.path.join(out, "cache", "noise")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
cam.data.type = "ORTHO"
cam.data.ortho_scale = SPEC["view"]
cam.location = (0, -20, SPEC["mid"])
cam.rotation_euler = (math.pi / 2, 0, 0)
scene.camera = cam
r = scene.render
r.engine = "CYCLES"
H = int(os.environ.get("FX_SIZE", "256"))
r.resolution_y, r.resolution_x, r.resolution_percentage = H, int(H * SPEC["aspect"]), 100
r.film_transparent = False
r.image_settings.file_format = "PNG"
r.image_settings.color_mode = "RGB"
r.image_settings.color_depth = "8"
r.dither_intensity = 0
scene.view_settings.view_transform = "Standard"
c = scene.cycles
c.samples = int(os.environ.get("FX_SAMPLES", "48"))
c.use_denoising = True
c.volume_bounces = 3
c.max_bounces = 6
c.sampling_pattern = c.sampling_pattern
prefs = bpy.context.preferences.addons["cycles"].preferences
try:
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == "METAL"
    c.device = "GPU"
except Exception as e:
    print("on the processor:", e)
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
backdrop = world.node_tree.nodes["Background"].inputs
backdrop[0].default_value = (0, 0, 1, 1)
backdrop[1].default_value = 0


def vdb(folder, prefix, frame):
    for name in sorted(os.listdir(folder)):
        if name.startswith(prefix) and name.endswith("%04d.vdb" % frame):
            return os.path.join(folder, name)
    return None


SUN = 3.0
lights = []
#              name      colour     the way it shines
for name, ch, d in [("right", 0, (-1, 0, 0)), ("top", 1, (0, 0, -1)), ("back", 2, (0, -1, 0)),
                    ("left", 0, (1, 0, 0)), ("bottom", 1, (0, 0, 1)), ("front", 2, (0, 1, 0))]:
    l = bpy.data.lights.new(name, "SUN")
    l.energy = SUN * (0.62 if name == "back" else 1.0)
    l.color = [1.0 if k == ch else 0.0 for k in range(3)]
    l.angle = 0.25
    o = bpy.data.objects.new(name, l)
    import mathutils
    o.rotation_euler = mathutils.Vector(d).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)
    lights.append(o)

DENSITY = {"fireball": 7.0, "puff": 7.5, "flame": 1.5}[kind]


def material(fire):
    m = bpy.data.materials.new("fire" if fire else "smoke")
    m.use_nodes = True
    n, k = m.node_tree.nodes, m.node_tree.links
    n.clear()
    o = n.new("ShaderNodeOutputMaterial")
    v = n.new("ShaderNodeVolumePrincipled")
    k.new(v.outputs[0], o.inputs["Volume"])
    v.inputs["Color"].default_value = (0, 0, 0, 1) if fire else (0.93, 0.93, 0.93, 1)
    v.inputs["Anisotropy"].default_value = 0.15
    a = n.new("ShaderNodeAttribute")
    a.attribute_name = "density_noise"
    s = n.new("ShaderNodeMath")
    s.operation = "MULTIPLY"
    s.inputs[1].default_value = DENSITY
    k.new(a.outputs["Fac"], s.inputs[0])
    k.new(s.outputs[0], v.inputs["Density"])
    v.inputs["Density Attribute"].default_value = ""
    v.inputs["Temperature Attribute"].default_value = ""
    if fire:
        f = n.new("ShaderNodeAttribute")
        f.attribute_name = "flame_noise"
        p = n.new("ShaderNodeMath")
        p.operation = "POWER"
        p.inputs[1].default_value = {"fireball": 2.6}.get(kind, 1.6)
        g = n.new("ShaderNodeMath")
        g.operation = "MULTIPLY"
        g.inputs[1].default_value = {"fireball": 6.0, "puff": 0.0, "flame": 3.2}[kind]
        k.new(f.outputs["Fac"], p.inputs[0])
        k.new(p.outputs[0], g.inputs[0])
        k.new(g.outputs[0], v.inputs["Emission Strength"])
        v.inputs["Emission Color"].default_value = (1, 0, 0, 1)
    return m


mats = {"s": material(False), "f": material(True)}
if frames_arg and "-" in frames_arg:
    a, b = frames_arg.split("-")
    todo = list(range(int(a), int(b) + 1))
elif frames_arg:
    todo = [int(x) for x in frames_arg.split(",")]
else:
    todo = list(range(1, SPEC["last"] + 1))
passes = [("a", 0b000111, "s"), ("b", 0b111000, "s"), ("c", 0, "f")]
if kind == "flame":
    passes = passes[2:]
for frame in todo:
    path = vdb(noise, "fluid_noise", frame) or vdb(data, "fluid_data", frame)
    if path is None:
        print("no volume for", frame)
        continue
    # (Carries on where it was stopped.)
    if what == "render" and not frames_arg and all(os.path.exists(os.path.join(out, "%s_%03d.png" % (p[0], frame))) for p in passes):
        continue
    vol = bpy.data.volumes.new("v")
    vol.filepath = path
    vo = bpy.data.objects.new("v", vol)
    scene.collection.objects.link(vo)
    # (The cache's grids are in metres from the box's corner.)
    vo.location = (-bx / 2, -by / 2, 0)
    for tag, mask, mat in passes:
        for i, l in enumerate(lights):
            l.hide_render = not (mask >> i) & 1
        backdrop[1].default_value = 1 if tag == "c" else 0
        vol.materials.clear()
        vol.materials.append(mats[mat])
        r.filepath = os.path.join(out, "%s_%03d.png" % (tag, frame))
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(vo)
    bpy.data.volumes.remove(vol)
print("rendered", kind, len(todo))
