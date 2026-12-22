"""Scatters modelled stones, clods, leaves and twigs over a square of ground that repeats, and takes its colour, height,
normal and sky light from straight above: the pictures `Tools/build_ground.py` makes the game's ground materials from.

blender -b -P build_ground_scatter.py -- <layer> <out dir> <leaf set dir> <limestone tile jpg> [pixels]
Layers: gravel, scree, caliche, soil, litter. Writes <out dir>/<layer>.npy: height x width x 8 (linear rgb, height in
metres, normal x, y, z, sky light), the first row at the top.
"""
import bpy, sys, os, math
import numpy as np
from mathutils import noise as mn, Vector

args = sys.argv[sys.argv.index("--") + 1:]
LAYER, OUT, LEAVES, LIME = args[:4]
PX = int(args[4]) if len(args) > 4 else 2048
L = {"gravel": 3.0, "scree": 4.0, "caliche": 4.0, "soil": 2.5, "litter": 2.5}[LAYER]
rng = np.random.default_rng({"gravel": 11, "scree": 12, "caliche": 13, "soil": 14, "litter": 15}[LAYER])

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
col = scene.collection


def srgb(r, g, b):
    c = np.array([r, g, b], float) / 255
    return tuple(np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4))


# ------------------------------------------------------------------ the ground under it: noise that repeats
def tile_noise(n, lo, hi, slope, seed):
    """Noise that repeats, n x n: frequencies lo to hi (waves a tile), falling off as 1/f^slope; mean 0, deviation 1."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(n) * n
    fx, fy = np.meshgrid(f, f)
    k = np.hypot(fx, fy)
    a = np.where((k >= lo) & (k <= hi), 1 / np.maximum(k, 1) ** slope, 0)
    s = np.fft.ifft2(np.fft.fft2(r.standard_normal((n, n))) * a).real
    return s / s.std()


G = 768
base_amp = {"gravel": 0.02, "scree": 0.05, "caliche": 0.012, "soil": 0.014, "litter": 0.016}[LAYER]
ground = tile_noise(G, 1, 6, 1.0, 1) * base_amp
ground += tile_noise(G, 8, 160, 1.3, 2) * base_amp * {"soil": 0.5, "litter": 0.4, "caliche": 0.22}.get(LAYER, 0.3)
heap = ground.copy()        # the ground with what has been put on it so far: things are set down on it

# ------------------------------------------------------------------ materials: one node tree, four things to show
mats = []


def material(name, build, alpha=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    colour = build(nt)
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    enc = nt.nodes.new("ShaderNodeVectorMath")
    enc.operation = "MULTIPLY_ADD"
    enc.inputs[1].default_value = (0.5, 0.5, 0.5)
    enc.inputs[2].default_value = (0.5, 0.5, 0.5)
    nt.links.new(geo.outputs["Normal"], enc.inputs[0])
    zup = nt.nodes.new("ShaderNodeMath")
    zup.operation = "ADD"
    zup.inputs[1].default_value = 1.0
    nt.links.new(sep.outputs["Z"], zup.inputs[0])
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 12
    ao.inputs["Distance"].default_value = {"gravel": 0.12, "scree": 0.3, "caliche": 0.08, "soil": 0.06, "litter": 0.08}[LAYER]
    em = nt.nodes.new("ShaderNodeEmission")
    last = em.outputs[0]
    if alpha:
        tr = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(alpha(nt), mix.inputs[0])
        nt.links.new(tr.outputs[0], mix.inputs[1])
        nt.links.new(last, mix.inputs[2])
        last = mix.outputs[0]
    nt.links.new(last, out.inputs["Surface"])
    mats.append((nt, em, {"colour": colour, "normal": enc.outputs[0], "height": zup.outputs[0], "ao": ao.outputs["AO"]}))
    return m


def ramp(nt, fac, stops):
    r = nt.nodes.new("ShaderNodeValToRGB")
    e = r.color_ramp.elements
    while len(e) < len(stops):
        e.new(0.5)
    for x, (p, c) in zip(e, stops):
        x.position = p
        x.color = (*c, 1)
    nt.links.new(fac, r.inputs[0])
    return r.outputs["Color"]


def noise(nt, scale, detail=6, rough=0.6, coord="Object", offset=None):
    t = nt.nodes.new("ShaderNodeTexCoord")
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    v = t.outputs[coord]
    info = nt.nodes.new("ShaderNodeObjectInfo")
    add = nt.nodes.new("ShaderNodeVectorMath")
    add.operation = "ADD"
    scl = nt.nodes.new("ShaderNodeVectorMath")
    scl.operation = "SCALE"
    scl.inputs[0].default_value = (17.0, 31.0, 11.0)
    nt.links.new(info.outputs["Random"], scl.inputs["Scale"])
    nt.links.new(v, add.inputs[0])
    nt.links.new(scl.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], n.inputs["Vector"])
    return n.outputs[0]


def mult(nt, a, b, fac=1.0, mode="MULTIPLY"):
    m = nt.nodes.new("ShaderNodeMix")
    m.data_type = "RGBA"
    m.blend_type = mode
    m.inputs[0].default_value = fac
    nt.links.new(a, m.inputs[6])
    nt.links.new(b, m.inputs[7])
    return m.outputs[2]


def stone_colour(stops, mottle=0.35):
    """A stone: one of several colours, mottled, its photographed grain laid on from three sides."""
    def build(nt):
        info = nt.nodes.new("ShaderNodeObjectInfo")
        c = ramp(nt, info.outputs["Random"], stops)
        n = ramp(nt, noise(nt, 2.2, 8, 0.65), [(0.3, (1 - mottle,) * 3), (0.7, (1 + 0.0,) * 3)])
        c = mult(nt, c, n)
        spots = ramp(nt, noise(nt, 9, 4, 0.7), [(0.34, (0.45, 0.42, 0.38)), (0.46, (1, 1, 1))])
        c = mult(nt, c, spots, 0.6)
        img = nt.nodes.new("ShaderNodeTexImage")
        img.image = bpy.data.images.load(LIME, check_existing=True)
        img.projection = "BOX"
        img.projection_blend = 0.3
        t = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (0.35, 0.35, 0.35)
        nt.links.new(t.outputs["Object"], mp.inputs[0])
        nt.links.new(mp.outputs[0], img.inputs[0])
        bw = nt.nodes.new("ShaderNodeRGBToBW")
        nt.links.new(img.outputs["Color"], bw.inputs[0])
        g = ramp(nt, bw.outputs[0], [(0.1, (0.55, 0.55, 0.55)), (0.75, (1.25, 1.25, 1.25))])
        return mult(nt, c, g)
    return build


def flat_colour(stops, scale=6, speck=0.4):
    """Bare ground: a few colours by noise that repeats (its own vertex colours), and a fine speckle."""
    def build(nt):
        a = nt.nodes.new("ShaderNodeVertexColor")
        a.layer_name = "tone"
        s = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(a.outputs["Color"], s.inputs[0])
        c = ramp(nt, s.outputs[0], stops)
        g = ramp(nt, s.outputs[1], [(0.2, (1 - speck,) * 3), (0.8, (1 + speck * 0.6,) * 3)])
        return mult(nt, c, g)
    return build


# ------------------------------------------------------------------ things to scatter
def ico(sub):
    import bmesh
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1)
    v = np.array([p.co[:] for p in bm.verts])
    f = [[q.index for q in p.verts] for p in bm.faces]
    bm.free()
    return v / np.linalg.norm(v, axis=1)[:, None], f


def fractal(p, scale, seed, octaves=5):
    off = Vector((seed * 7.3, seed * 3.1, seed * 5.7))
    return np.array([mn.fractal(Vector(q) * scale + off, 1.0, 2.0, octaves) for q in p])


def stone_mesh(name, seed, angular, sub):
    """A stone from planes that cut a ball (many and hard for broken rock, few and soft for a river cobble)."""
    r = np.random.default_rng(seed)
    d, f = ico(sub)
    n = r.standard_normal((22 if angular else 9, 3))
    n /= np.linalg.norm(n, axis=1)[:, None]
    dist = r.uniform(0.62, 1.0, len(n)) if angular else r.uniform(0.8, 1.1, len(n))
    dots = d @ n.T
    reach = np.where(dots > 0.05, dist / np.maximum(dots, 0.05), 9)
    k = 26 if angular else 7
    s = -np.log(np.exp(-k * np.minimum(reach, 3)).sum(1)) / k
    if not angular:
        s = np.minimum(s, 1.0) * 0.6 + 0.4
    p = d * s[:, None]
    p += d * (fractal(d, 1.7, seed) * (0.07 if angular else 0.035) + fractal(d, 6, seed + 50, 4) * (0.022 if angular else 0.008))[:, None]
    p *= np.array([1.0, r.uniform(0.62, 0.92), r.uniform(0.4, 0.62) if angular else r.uniform(0.45, 0.7)])
    p /= np.abs(p[:, :2]).max()
    me = bpy.data.meshes.new(name)
    me.from_pydata(p.tolist(), [], f)
    for q in me.polygons:
        q.use_smooth = True
    me.update()
    return me


def put(me, x, y, z, rx, ry, rz, sx, sy, sz, reach):
    """One, and its copies over the edges it crosses."""
    for ox in (-L, 0, L):
        for oy in (-L, 0, L):
            if x + ox < -reach or x + ox > L + reach or y + oy < -reach or y + oy > L + reach:
                continue
            o = bpy.data.objects.new("o", me)
            o.location = (x + ox, y + oy, z)
            o.rotation_euler = (rx, ry, rz)
            o.scale = (sx, sy, sz)
            col.objects.link(o)
            objs.append(o)


objs = []


def patch(x, y, r):
    """The squares of the heap under a round thing, and how far each is from its middle (0 to 1)."""
    c = L / G
    k = max(1, int(math.ceil(r / c)))
    i0, j0 = int(round(x / c)), int(round(y / c))
    a = np.arange(-k, k + 1)
    ii, jj = np.meshgrid((i0 + a) % G, (j0 + a) % G)
    dx, dy = np.meshgrid(a * c, a * c)
    return jj, ii, np.hypot(dx, dy) / max(r, c)


def scatter_stones(meshes, n, lo, hi, power, sink, tilt=0.25, tries=1, keep=None):
    """n stones from the largest down, sizes lo to hi (radius, m), each set down on what is already there."""
    u = np.sort(rng.random(n))
    size = (lo ** -power + u * (hi ** -power - lo ** -power)) ** (-1 / power)
    size = np.sort(size)[::-1]
    for s in size:
        best = None
        for _ in range(tries):
            x, y = rng.random(2) * L
            jj, ii, q = patch(x, y, s * 0.75)
            h = heap[jj, ii]
            m = q <= 1
            z = np.mean(h[m]) * 0.5 + np.percentile(h[m], 70) * 0.5
            if best is None or z < best[2]:
                best = (x, y, z)
        x, y, z = best
        if keep is not None and not keep(x, y, s):
            continue
        me = meshes[rng.integers(len(meshes))]
        flat = rng.uniform(0.75, 1.15)
        half = s * 0.5 * flat
        zc = z + half * (1 - 2 * sink * rng.uniform(0.7, 1.2))
        put(me, x, y, zc, rng.normal(0, tilt), rng.normal(0, tilt), rng.uniform(0, 6.283), s, s, s * flat, s * 1.2)
        jj, ii, q = patch(x, y, s * 0.9)
        top = zc + half * np.sqrt(np.maximum(1 - q ** 2, 0))
        heap[jj, ii] = np.where(q < 1, np.maximum(heap[jj, ii], top), heap[jj, ii])


def leaf_mesh(name, box, length, width, curl, seed):
    """A leaf: a strip of the picture, curled along and across. Lies along x, `length` long."""
    r = np.random.default_rng(seed)
    nu, nv = 12, 6
    vs, fs, uvs = [], [], []
    a, b = r.uniform(0.3, 1.0) * curl, r.uniform(-1.0, 1.0) * curl
    tw = r.uniform(-0.8, 0.8) * curl
    for j in range(nv + 1):
        for i in range(nu + 1):
            u, v = i / nu, j / nv
            x, y = (u - 0.5) * length, (v - 0.5) * width
            z = a * length * 0.35 * (2 * v - 1) ** 2 + b * length * 0.3 * (2 * u - 1) ** 2 + tw * length * 0.2 * (2 * u - 1) * (2 * v - 1)
            vs.append((x, y, z))
            uvs.append((box[0] + u * (box[2] - box[0]), box[1] + v * (box[3] - box[1])))
    for j in range(nv):
        for i in range(nu):
            k = j * (nu + 1) + i
            fs.append((k, k + 1, k + nu + 2, k + nu + 1))
    me = bpy.data.meshes.new(name)
    me.from_pydata(vs, [], fs)
    uv = me.uv_layers.new(name="uv")
    for p in me.polygons:
        p.use_smooth = True
        for li in p.loop_indices:
            uv.data[li].uv = uvs[me.loops[li].vertex_index]
    me.update()
    return me


def leaf_material(name, folder, stops, keep_colour):
    """`keep_colour` of the picture's own colour; the rest its light and dark in one of the dry colours in `stops`."""
    img = bpy.data.images.load(os.path.join(LEAVES, folder, f"{folder}_2K-JPG_Color.jpg"), check_existing=True)
    alp = bpy.data.images.load(os.path.join(LEAVES, folder, f"{folder}_2K-JPG_Opacity.jpg"), check_existing=True)
    alp.colorspace_settings.name = "Non-Color"

    def build(nt):
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = img
        bw = nt.nodes.new("ShaderNodeRGBToBW")
        nt.links.new(t.outputs["Color"], bw.inputs[0])
        info = nt.nodes.new("ShaderNodeObjectInfo")
        dry = ramp(nt, info.outputs["Random"], stops)
        lum = ramp(nt, bw.outputs[0], [(0.02, (0.35, 0.35, 0.35)), (0.35, (1.35, 1.35, 1.35))])
        blot = ramp(nt, noise(nt, 40, 4, 0.6), [(0.35, (0.55, 0.5, 0.45)), (0.55, (1, 1, 1))])
        return mult(nt, mult(nt, mult(nt, dry, lum), t.outputs["Color"], keep_colour, "MIX"), blot, 0.7)

    def alpha(nt):
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = alp
        g = nt.nodes.new("ShaderNodeMath")
        g.operation = "GREATER_THAN"
        g.inputs[1].default_value = 0.5
        nt.links.new(t.outputs["Color"], g.inputs[0])
        return g.outputs[0]
    return material(name, build, alpha)


def leaf_boxes(folder, nx, ny):
    """Where each leaf is in its picture (u, v from the bottom left)."""
    im = bpy.data.images.load(os.path.join(LEAVES, folder, f"{folder}_2K-JPG_Opacity.jpg"), check_existing=True)
    w, h = im.size
    a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)[:, :, 0] > 0.5
    out = []
    for j in range(ny):
        for i in range(nx):
            y0, x0 = j * h // ny, i * w // nx
            c = a[y0:(j + 1) * h // ny, x0:(i + 1) * w // nx]
            ys, xs = np.where(c)
            if len(xs) < 500:
                continue
            out.append(((x0 + xs.min()) / w, (y0 + ys.min()) / h, (x0 + xs.max()) / w, (y0 + ys.max()) / h))
    return out


def scatter_flat(meshes, n, reach, lift=0.004, tilt=0.18, scale=(0.75, 1.25), keep=None):
    """Leaves, straws and twigs: laid over the heap to its slope."""
    c = L / G
    for _ in range(n):
        x, y = rng.random(2) * L
        if keep is not None and not keep(x, y, 0):
            continue
        s = rng.uniform(*scale)
        r = reach * s * 0.5
        k = max(1, int(r / c))
        i, j = int(x / c) % G, int(y / c) % G
        hx0, hx1 = heap[j, (i - k) % G], heap[j, (i + k) % G]
        hy0, hy1 = heap[(j - k) % G, i], heap[(j + k) % G, i]
        sx, sy = (hx1 - hx0) / (2 * k * c), (hy1 - hy0) / (2 * k * c)
        z = max(heap[j, i], (hx0 + hx1) / 2, (hy0 + hy1) / 2) + lift * rng.uniform(0.3, 1.6)
        rz = rng.uniform(0, 6.283)
        from mathutils import Matrix, Euler
        nrm = Vector((-sx + rng.normal(0, tilt), -sy + rng.normal(0, tilt), 1)).normalized()
        q = Vector((0, 0, 1)).rotation_difference(nrm).to_matrix() @ Euler((0, 0, rz)).to_matrix()
        e = q.to_euler()
        put(meshes[rng.integers(len(meshes))], x, y, z, e.x, e.y, e.z, s, s, s, reach)
        jj, ii, d = patch(x, y, r * 0.5)
        heap[jj, ii] = np.where(d < 1, heap[jj, ii] + lift * 0.35, heap[jj, ii])


def stick_mesh(name, length, radius, seed, bend=0.15, sides=6):
    r = np.random.default_rng(seed)
    n = 9
    p = np.zeros((n, 3))
    p[:, 0] = np.linspace(-0.5, 0.5, n) * length
    p[:, 1] = np.cumsum(r.normal(0, bend, n)) * length / n
    p[:, 2] = np.abs(np.cumsum(r.normal(0, bend * 0.5, n))) * length / n
    p[:, 1] -= p[:, 1].mean()
    vs, fs = [], []
    for i in range(n):
        rr = radius * (1 - 0.55 * i / n) * (1 + r.normal(0, 0.1))
        for k in range(sides):
            a = k / sides * 2 * math.pi
            vs.append((p[i, 0], p[i, 1] + math.cos(a) * rr, p[i, 2] + math.sin(a) * rr))
    for i in range(n - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            fs.append((a, b, b + sides, a + sides))
    me = bpy.data.meshes.new(name)
    me.from_pydata(vs, [], fs)
    for q in me.polygons:
        q.use_smooth = True
    me.update()
    return me


def with_material(meshes, m):
    for me in meshes:
        me.materials.append(m)
    return meshes


# ------------------------------------------------------------------ the bare ground, as a mesh
def ground_mesh(tone, speck, mat):
    n = G
    c = L / n
    pad = 24
    idx = np.arange(-pad, n + pad + 1)
    X, Y = np.meshgrid(idx * c, idx * c)
    Z = ground[np.ix_(idx % n, idx % n)]
    m = len(idx)
    me = bpy.data.meshes.new("ground")
    co = np.stack([X, Y, Z], -1).reshape(-1, 3)
    q = np.arange(m * m).reshape(m, m)
    f = np.stack([q[:-1, :-1], q[:-1, 1:], q[1:, 1:], q[1:, :-1]], -1).reshape(-1, 4)
    me.from_pydata(co.tolist(), [], f.tolist())
    me.polygons.foreach_set("use_smooth", np.ones(len(f), bool))
    a = me.color_attributes.new("tone", "FLOAT_COLOR", "POINT")
    t = np.ones((m * m, 4), np.float32)
    t[:, 0] = tone[np.ix_(idx % n, idx % n)].reshape(-1)
    t[:, 1] = speck[np.ix_(idx % n, idx % n)].reshape(-1)
    a.data.foreach_set("color", t.reshape(-1))
    me.materials.append(mat)
    me.update()
    o = bpy.data.objects.new("ground", me)
    col.objects.link(o)


def unit(a):
    return np.clip(a * 0.22 + 0.5, 0, 1)


tone = unit(tile_noise(G, 1, 120, 0.75, 5))
speck = unit(tile_noise(G, 40, 380, 0.4, 6))

LIMES = [(0.0, srgb(182, 172, 150)), (0.25, srgb(226, 214, 188)), (0.5, srgb(204, 194, 172)), (0.72, srgb(236, 226, 202)),
         (0.88, srgb(206, 180, 140)), (1.0, srgb(158, 152, 140))]

if LAYER == "gravel":
    ground_mesh(tone, speck, material("sand", flat_colour([(0.2, srgb(128, 116, 94)), (0.8, srgb(172, 158, 130))], speck=0.5)))
    cob = with_material([stone_mesh(f"c{i}", 100 + i, False, 4) for i in range(12)], material("cobble", stone_colour(LIMES, 0.3)))
    grit = with_material([stone_mesh(f"g{i}", 200 + i, i % 2 == 0, 2) for i in range(8)], material("grit", stone_colour(LIMES, 0.2)))
    scatter_stones(cob, 34, 0.10, 0.17, 1.6, 0.42)
    scatter_stones(cob, 500, 0.035, 0.10, 1.9, 0.35, tries=3)
    scatter_stones(cob, 2400, 0.014, 0.036, 1.8, 0.3, tries=3)
    scatter_stones(grit, 6500, 0.005, 0.014, 1.6, 0.3)
elif LAYER == "scree":
    ground_mesh(tone, speck, material("dust", flat_colour([(0.2, srgb(122, 108, 84)), (0.8, srgb(164, 150, 122))], speck=0.5)))
    big = with_material([stone_mesh(f"b{i}", 300 + i, True, 5) for i in range(14)], material("rubble", stone_colour(LIMES, 0.35)))
    small = with_material([stone_mesh(f"s{i}", 340 + i, True, 3) for i in range(10)], material("chips", stone_colour(LIMES, 0.25)))
    scatter_stones(big, 26, 0.20, 0.36, 1.5, 0.35, 0.3)
    scatter_stones(big, 260, 0.08, 0.2, 1.8, 0.28, 0.35, tries=4)
    scatter_stones(small, 1500, 0.03, 0.08, 1.8, 0.25, 0.4, tries=3)
    scatter_stones(small, 6000, 0.008, 0.03, 1.6, 0.25, 0.4)
elif LAYER == "caliche":
    ground_mesh(tone, speck, material("caliche", flat_colour([(0.1, srgb(162, 138, 102)), (0.5, srgb(182, 160, 122)), (0.9, srgb(200, 182, 148))], speck=0.45)))
    st = with_material([stone_mesh(f"s{i}", 400 + i, True, 4) for i in range(12)], material("stone", stone_colour(LIMES, 0.25)))
    small = with_material([stone_mesh(f"p{i}", 440 + i, i % 2 == 0, 2) for i in range(8)], material("pebble", stone_colour(LIMES, 0.2)))
    patchy = tile_noise(G, 1, 7, 0.6, 9)

    def in_patch(x, y, s):
        return patchy[int(y / L * G) % G, int(x / L * G) % G] > rng.uniform(-1.4, 1.2)
    scatter_stones(st, 80, 0.05, 0.12, 1.6, 0.8, 0.15, keep=in_patch)
    scatter_stones(st, 1700, 0.016, 0.05, 1.8, 0.62, 0.2, keep=in_patch)
    scatter_stones(small, 14000, 0.0045, 0.018, 1.7, 0.42, 0.3, keep=in_patch)
elif LAYER == "soil":
    ground_mesh(tone, speck, material("soil", flat_colour([(0.15, srgb(92, 72, 51)), (0.55, srgb(120, 97, 70)), (0.9, srgb(146, 122, 92))], speck=0.5)))
    clod = with_material([stone_mesh(f"k{i}", 500 + i, i % 3 == 0, 3) for i in range(12)],
                         material("clod", stone_colour([(0, srgb(98, 78, 56)), (0.5, srgb(126, 102, 74)), (1, srgb(148, 124, 94))], 0.35)))
    st = with_material([stone_mesh(f"s{i}", 540 + i, True, 4) for i in range(10)], material("stone", stone_colour(LIMES, 0.3)))
    scatter_stones(st, 40, 0.02, 0.06, 1.7, 0.6)
    scatter_stones(clod, 1500, 0.01, 0.035, 1.8, 0.45, 0.4)
    scatter_stones(clod, 11000, 0.003, 0.010, 1.5, 0.3, 0.5)
    scatter_stones(st, 500, 0.004, 0.02, 1.7, 0.35)
if LAYER in ("litter", "soil"):
    wood = material("twig", stone_colour([(0, srgb(70, 54, 40)), (0.5, srgb(112, 94, 74)), (1, srgb(150, 136, 116))], 0.3))
    straw = material("straw", stone_colour([(0, srgb(150, 126, 82)), (0.5, srgb(186, 162, 112)), (1, srgb(204, 184, 140))], 0.2))
    twigs = with_material([stick_mesh(f"t{i}", 0.06 + 0.02 * i, 0.0022 + 0.00025 * i, 600 + i) for i in range(10)], wood)
    straws = with_material([stick_mesh(f"w{i}", 0.05 + 0.012 * i, 0.0011, 640 + i, 0.1, 4) for i in range(8)], straw)
    red = with_material([leaf_mesh(f"r{i}", b, 0.12, 0.12 * (b[3] - b[1]) / (b[2] - b[0]), 0.5, 660 + i) for i, b in enumerate(leaf_boxes("LeafSet030", 4, 4))],
                        leaf_material("redoak", "LeafSet030", [(0, srgb(104, 76, 54)), (0.5, srgb(142, 110, 80)), (1, srgb(172, 146, 112))], 0.12))
    lb = leaf_boxes("LeafSet009", 3, 2)

    # A live oak's leaves are small and narrow: this set's leaves stand upright in the picture, so turned to lie along x.
    def upright(name, box, length, width, curl, seed):
        me = leaf_mesh(name, (0, 0, 1, 1), length, width, curl, seed)
        for d in me.uv_layers[0].data:
            u, v = d.uv
            d.uv = (box[0] + v * (box[2] - box[0]), box[1] + u * (box[3] - box[1]))
        return me
    live = with_material([upright(f"l{i}", lb[i % len(lb)], 0.055, 0.022, 0.6, 700 + i) for i in range(12)],
                         leaf_material("liveoak", "LeafSet009", [(0, srgb(86, 66, 48)), (0.35, srgb(128, 104, 78)), (0.7, srgb(162, 140, 108)), (0.92, srgb(140, 122, 92)), (1, srgb(112, 110, 72))], 0.0))
if LAYER == "litter":
    ground_mesh(tone, speck, material("humus", flat_colour([(0.15, srgb(58, 44, 31)), (0.55, srgb(84, 65, 46)), (0.9, srgb(112, 90, 66))], speck=0.5)))
    clod = with_material([stone_mesh(f"k{i}", 500 + i, i % 3 == 0, 2) for i in range(8)],
                         material("clod", stone_colour([(0, srgb(62, 47, 33)), (1, srgb(108, 86, 62))], 0.35)))
    st = with_material([stone_mesh(f"s{i}", 540 + i, True, 4) for i in range(10)], material("stone", stone_colour(LIMES, 0.3)))
    scatter_stones(st, 26, 0.03, 0.09, 1.7, 0.6)
    scatter_stones(clod, 4000, 0.004, 0.014, 1.5, 0.3, 0.5)
    bare = tile_noise(G, 1, 6, 0.8, 21)

    def covered(x, y, s):
        return bare[int(y / L * G) % G, int(x / L * G) % G] > rng.uniform(-2.2, 0.4)
    scatter_flat(straws, 900, 0.1, 0.003)
    scatter_flat(live, 5200, 0.055, 0.004, 0.22, keep=covered)
    scatter_flat(twigs, 170, 0.15, 0.006, 0.1)
    scatter_flat(red, 230, 0.12, 0.006, 0.2, keep=covered)
    scatter_flat(live, 3400, 0.055, 0.004, 0.3, keep=covered)
    scatter_flat(straws, 300, 0.1, 0.005)
    scatter_flat(red, 60, 0.12, 0.008, 0.25, keep=covered)
elif LAYER == "soil":
    scatter_flat(straws, 420, 0.1, 0.003)
    scatter_flat(twigs, 45, 0.15, 0.006, 0.1)
    scatter_flat(live, 260, 0.055, 0.004, 0.25)
print(LAYER, len(objs), "things")

# ------------------------------------------------------------------ taken from above
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.ortho_scale = L
cam.data.clip_end = 100
cam.location = (L / 2, L / 2, 20)
col.objects.link(cam)
scene.camera = cam
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.use_denoising = False
scene.cycles.transparent_max_bounces = 64
scene.cycles.max_bounces = 0
scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
scene.cycles.filter_width = 1.2
scene.render.resolution_x = scene.render.resolution_y = PX
scene.render.image_settings.file_format = "OPEN_EXR"
scene.render.image_settings.color_mode = "RGB"
scene.render.image_settings.color_depth = "32"
scene.view_settings.view_transform = "Raw"
scene.world = bpy.data.worlds.new("w")

got = {}
for what in ("colour", "height", "normal", "ao"):
    for nt, em, outs in mats:
        nt.links.new(outs[what], em.inputs["Color"])
    scene.cycles.samples = {"colour": 24, "height": 12, "normal": 16, "ao": 16}[what]
    path = os.path.join(OUT, f"{LAYER}_{what}.exr")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path)
    im.colorspace_settings.name = "Non-Color"
    a = np.array(im.pixels[:], dtype=np.float32).reshape(PX, PX, 4)[::-1, :, :3]
    got[what] = a
    os.remove(path)
n = got["normal"] * 2 - 1
n *= np.where(n[:, :, 2:3] < 0, -1, 1)
out = np.concatenate([got["colour"], got["height"][:, :, :1] - 1, n, got["ao"][:, :, :1]], -1)
np.save(os.path.join(OUT, f"{LAYER}.npy"), out)
print("saved", LAYER, out.shape, "height", out[:, :, 3].min(), out[:, :, 3].max())
