"""Builds the arms the player sees in first person, one pair per character, far more detailed than the bodies
everyone else sees from across the map.

    /Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_fp_arms.py -- [--only rook,sable]

Each pair is cut from the character's own body (build_soldiers.build) and moved onto the shared skeleton the same way
the bodies are, so the game poses it with the same joints. Everything is subdivided once, so fingers are round.

Gloves are the hand pushed out, with padded knuckles and finger backs shaped into the mesh, and a knit back, a leather
palm and fingertips, side seams with stitching and a gauntlet painted into their own textures, which give each hand
far more pixels than the body's layout does. A strap with a tab closes each one at the wrist. Bare hands get the skin
at its full resolution. Sleeves hang looser than the body's shirt, with folds pushed into them, in a finer camouflage
with a ripstop weave, and end in a hemmed cuff or a rolled band.

Writes Assets/human/fp_arms.json, <id>_fp.bin and Assets/human/textures/fp_*. The JSON lists the joint names it was
built against; the game only uses these arms if they match soldier.json's.
"""
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_soldiers as bs  # noqa: E402  (its main() only runs when it is the script Blender was given)

PREFIX = bs.PREFIX
OUT, TEX_OUT = bs.OUT, bs.TEX_OUT
ONLY = bs.args[bs.args.index("--only") + 1].split(",") if "--only" in bs.args else None

# Glove colours, linear: the stretch fabric on the back, the synthetic leather of the palm and fingertips, the moulded
# rubber over the knuckles, and the stitching. The bodies' flat glove colours are darker: at a distance a glove only
# needs to read as a glove.
GLOVES = {
    "rook": ((0.034, 0.034, 0.034), (0.062, 0.058, 0.052), (0.016, 0.016, 0.016), (0.12, 0.12, 0.12)),
    "kade": ((0.20, 0.135, 0.078), (0.31, 0.225, 0.145), (0.075, 0.058, 0.040), (0.45, 0.37, 0.26)),
    "hale": ((0.030, 0.032, 0.039), (0.066, 0.067, 0.074), (0.014, 0.015, 0.018), (0.13, 0.13, 0.14)),
    "mina": ((0.072, 0.098, 0.150), (0.150, 0.150, 0.160), (0.030, 0.040, 0.060), (0.27, 0.28, 0.30)),
    "varga": ((0.085, 0.060, 0.036), (0.130, 0.100, 0.070), (0.030, 0.025, 0.020), (0.30, 0.26, 0.20)),
    "reyes": ((0.026, 0.030, 0.040), (0.058, 0.060, 0.068), (0.012, 0.013, 0.016), (0.16, 0.17, 0.19)),
}
GLOVE_START = -0.072        # where the gauntlet ends, in metres past the wrist along the forearm
STRAP = (-0.040, -0.014)    # the wrist strap's span, the same way
GLOVE_SIZE = (2048, 1536)   # each hand gets a 1024-pixel square, and its wrist a strip below it
FINGERS = ("Index", "Middle", "Ring", "Pinky")
# The thumb as the body gives it reads too big from behind the gun, as long and as thick as a finger. It is drawn in
# toward its root by this much, length and girth together: the joints stay where they are, so it bends as before.
THUMB = 0.84


# MARK: cutting and shaping

def dominant_bones(ob):
    """For each vertex, the bone that moves it most (without the prefix), or "" if none does."""
    bones = {g.index: g.name[len(PREFIX):] for g in ob.vertex_groups if g.name.startswith(PREFIX)}
    out = []
    for vert in ob.data.vertices:
        best = max((x for x in vert.groups if x.group in bones), key=lambda x: x.weight, default=None)
        out.append(bones[best.group] if best else "")
    return out


def cut(basemesh, group, name, keep):
    """bs.extract, but `keep(co, bone)` also sees the bone that moves the vertex most."""
    ob = basemesh.copy()
    ob.data = basemesh.data.copy()
    ob.name = ob.data.name = name
    bpy.context.collection.objects.link(ob)
    for m in list(ob.modifiers):
        if m.type != "ARMATURE":
            ob.modifiers.remove(m)
    if ob.data.shape_keys:
        ob.shape_key_add(name="as_is", from_mix=True)
        keys = ob.data.shape_keys.key_blocks
        shaped = [keys["as_is"].data[i].co.copy() for i in range(len(ob.data.vertices))]
        ob.shape_key_clear()
        for vert, co in zip(ob.data.vertices, shaped):
            vert.co = co
    bone = dominant_bones(ob)
    gi = ob.vertex_groups[group].index if group else None
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    deform = bm.verts.layers.deform.active

    def inside(w):
        if gi is None:
            return w.index < bs.BODY_VERTS
        return deform is not None and w[deform].get(gi, 0) >= 0.5
    bmesh.ops.delete(bm, geom=[w for w in bm.verts if not inside(w) or not keep(w.co, bone[w.index])], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    for g in list(ob.vertex_groups):
        if not g.name.startswith("mixamorig"):
            ob.vertex_groups.remove(g)
    ob.data.materials.clear()
    ob.parent = basemesh.parent
    return ob


def thicken(ob, hands, rig, amount=0.16):
    """Fills out the forearm and upper arm around their bones, nothing at the wrist and all of `amount` from a hand's
    width up the forearm. Seen from behind the gun a real forearm, foreshortened, looks thin as a broom handle."""
    me = ob.data
    n = len(me.vertices)
    co = np.zeros(n * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(n, 3).astype(np.float64)
    for h in hands:
        b = lambda name: np.array(rig.matrix_world @ rig.data.bones[PREFIX + name].head_local, dtype=np.float64)
        top, elbow, wrist = b(f"{h.side}Arm"), b(f"{h.side}ForeArm"), h.wrist
        mine = (co[:, 0] > 0) == (h.side == "Left")
        p = co[mine]
        # Each point swells away from the nearer of its two bones.
        best_d = np.full(len(p), np.inf)
        best_c = np.zeros_like(p)
        for a, c in ((top, elbow), (elbow, wrist)):
            axis = c - a
            t = np.clip(((p - a) @ axis) / (axis @ axis), 0, 1)
            closest = a + t[:, None] * axis
            d = np.linalg.norm(p - closest, axis=1)
            nearer = d < best_d
            best_d = np.where(nearer, d, best_d)
            best_c = np.where(nearer[:, None], closest, best_c)
        past = (p - wrist) @ h.forearm
        k = 1 + amount * smoothstep(-0.02, -0.11, past)
        co[mine] = best_c + (p - best_c) * k[:, None]
    me.vertices.foreach_set("co", co.astype(np.float32).ravel())
    me.update()


def drop_fragments(ob, smallest=60):
    """Cutting strands little islands of faces; they would float off the arm."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    seen, islands = set(), []
    for start in bm.verts:
        if start.index in seen:
            continue
        stack, island = [start], []
        seen.add(start.index)
        while stack:
            w = stack.pop()
            island.append(w)
            for e in w.link_edges:
                o = e.other_vert(w)
                if o.index not in seen:
                    seen.add(o.index)
                    stack.append(o)
        islands.append(island)
    bmesh.ops.delete(bm, geom=[w for i in islands if len(i) < smallest for w in i], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


def subdivide(ob, levels=1):
    """Catmull-Clark smoothing, applied into the mesh itself with the vertex weights carried along."""
    m = ob.modifiers.new("Subdivision", "SUBSURF")
    m.levels = m.render_levels = levels
    armature = [x for x in ob.modifiers if x.type == "ARMATURE"]
    for x in armature:
        x.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    ob.modifiers.remove(m)
    old = ob.data
    ob.data = me
    bpy.data.meshes.remove(old)
    for x in armature:
        x.show_viewport = True
    me.shade_smooth()


def displace(ob, height):
    """Moves each vertex out along its normal by `height(points, normals)` metres, then recomputes the normals."""
    me = ob.data
    n = len(me.vertices)
    co = np.zeros(n * 3, np.float32)
    me.vertices.foreach_get("co", co)
    nor = np.zeros(n * 3, np.float32)
    me.vertices.foreach_get("normal", nor)
    co, nor = co.reshape(n, 3), nor.reshape(n, 3)
    h = height(co, nor)
    me.vertices.foreach_set("co", (co + nor * h[:, None]).ravel())
    me.update()


def tube(name, rings, rig, weights, material_name, uv_tiles=(2.0, 1.0)):
    """A smooth tube through `rings`, each a list of points around it, with UVs: u around, v along."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new()
    verts = [[bm.verts.new(p) for p in ring] for ring in rings]
    segs = len(rings[0])
    for j, (a, b) in enumerate(zip(verts, verts[1:])):
        for k in range(segs):
            f = bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k]))
            for loop, (du, dv) in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
                loop[uv].uv = ((k + du) / segs * uv_tiles[0], (j + dv) / (len(rings) - 1) * uv_tiles[1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    bs.weigh(ob, rig, weights)
    me.shade_smooth()
    ob["fp_material"] = material_name
    return ob


def tab(name, centre, along, across, out, size, rig, weights, material_name):
    """A small flat tab with rounded edges lying on a surface: `out` is the surface normal."""
    bm = bmesh.new()
    hx, hy, hz = size
    bs.bevel_box(bm, 0, 0, 0, hx, hy, hz)
    for w in bm.verts:
        w.co = centre + along * w.co.x + across * w.co.y + out * (w.co.z + hz)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(hx, hy, hz) * 0.8, segments=3, affect="EDGES", profile=0.5)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    bs.weigh(ob, rig, weights)
    me.shade_smooth()
    ob["fp_material"] = material_name
    return ob


# MARK: noise

def value_noise(p):
    """Smooth value noise in [0, 1] at points (K, 3), one unit per lattice cell."""
    i = np.floor(p).astype(np.int64)
    f = p - i
    f = f * f * (3 - 2 * f)

    def h(dx, dy, dz):
        x = (i[:, 0] + dx) * 73856093 ^ (i[:, 1] + dy) * 19349663 ^ (i[:, 2] + dz) * 83492791
        x = (x ^ (x >> 13)) * 1274126177
        return ((x ^ (x >> 16)) & 0xFFFF).astype(np.float32) / 65535.0
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[:, 0] if dx else 1 - f[:, 0]) * (f[:, 1] if dy else 1 - f[:, 1]) * (f[:, 2] if dz else 1 - f[:, 2])
                out = out + w * h(dx, dy, dz)
    return out


def fbm(p, octaves=3):
    total, amp, norm = 0, 1.0, 0
    for k in range(octaves):
        total = total + value_noise(p * (2.03 ** k) + k * 17.3) * amp
        norm += amp
        amp *= 0.5
    return total / norm


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# MARK: the hand, as numbers

def slim_thumbs(ob, hands):
    """Draws each thumb in toward its root by `THUMB`: every point by as much as the thumb's bones move it, so the
    ball of the thumb eases into the palm with no step."""
    me = ob.data
    groups = {g.index: g.name[len(PREFIX):] for g in ob.vertex_groups if g.name.startswith(PREFIX)}
    for vert in me.vertices:
        for h in hands:
            w = sum(x.weight for x in vert.groups if groups.get(x.group, "").startswith(f"{h.side}HandThumb"))
            if w <= 0:
                continue
            k = 1 - (1 - THUMB) * min(w, 1.0)
            root = Vector(h.thumb_root)
            vert.co = root + (vert.co - root) * k
    me.update()


class Hand:
    """One hand's landmarks in Blender space: the wrist, its axes, and each finger's joints out to the tip."""

    def __init__(self, rig, side):
        bone = lambda n: np.array(rig.matrix_world @ rig.data.bones[PREFIX + n].head_local, dtype=np.float64)
        self.side = side
        self.wrist = bone(f"{side}Hand")
        self.elbow = bone(f"{side}ForeArm")
        self.forearm = self.wrist - self.elbow
        self.forearm /= np.linalg.norm(self.forearm)
        self.chains = []
        for f in FINGERS + ("Thumb",):
            joints = [bone(f"{side}Hand{f}{k}") for k in (1, 2, 3)]
            tip = joints[2] + (joints[2] - joints[1]) * (1.05 if f != "Thumb" else 1.15)
            chain = np.array(joints + [tip])
            # The thumb's landmarks follow the thumb as it is drawn (`slim_thumbs`), for the padding and the paint.
            if f == "Thumb":
                self.thumb_root = joints[0].copy()
                chain = chain[0] + (chain - chain[0]) * THUMB
            self.chains.append(chain)
        along = self.chains[1][0] - self.wrist
        self.along = along / np.linalg.norm(along)
        across = self.chains[0][0] - self.chains[3][0]
        palm = np.cross(self.along, across)
        palm /= np.linalg.norm(palm)
        # Worked out from the bind pose: this way round the left palm faces the body. The right is the mirror image.
        self.palm = palm if side == "Left" else -palm
        across = np.cross(self.palm, self.along)
        self.across = across / np.linalg.norm(across)   # toward the index finger on both hands
        if np.dot(self.across, self.chains[0][0] - self.chains[3][0]) < 0:
            self.across = -self.across
        self.knuckles = np.array([c[0] for c in self.chains[:4]])

    def chain_distances(self, p):
        """Distance from each point to each finger's bones, and how far along them it lies (0 at the knuckle, one per
        bone after that): two (K, 5) arrays."""
        dist = np.full((len(p), 5), 1e9)
        along = np.zeros((len(p), 5))
        for c, joints in enumerate(self.chains):
            for s in range(3):
                a, b = joints[s], joints[s + 1]
                ab = b - a
                t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
                d = np.linalg.norm(p - (a + t[:, None] * ab), axis=1)
                better = d < dist[:, c]
                dist[better, c] = d[better]
                along[better, c] = s + t[better]
        return dist, along


# MARK: the glove's surface

def glove_coarse(hand, p, n, guard_only=False):
    """Height in metres of what is shaped into the glove itself: the moulded knuckle guard, padding over the backs of
    the fingers, and a thicker gauntlet. With `guard_only`, just the knuckle guard."""
    rel = p - hand.wrist
    a = rel @ hand.along
    c = rel @ hand.across
    back = smoothstep(0.1, 0.45, -(n @ hand.palm))
    ka = (hand.knuckles - hand.wrist) @ hand.along
    kc = (hand.knuckles - hand.wrist) @ hand.across
    line = ka.mean()
    # The guard: a band across the four knuckles, a little more of it over the hand than the fingers, in four lobes.
    band = smoothstep(line - 0.024, line - 0.012, a) * (1 - smoothstep(line + 0.004, line + 0.012, a))
    span = smoothstep(kc.min() - 0.010, kc.min() - 0.003, c) * (1 - smoothstep(kc.max() + 0.003, kc.max() + 0.010, c))
    lobes = 0.8 + 0.2 * sum(np.exp(-((c - k) / 0.0075) ** 2) for k in kc)
    grooves = 1 - 0.3 * sum(np.exp(-((c - (kc[i] + kc[i + 1]) / 2) / 0.0016) ** 2) for i in range(3))
    guard = 0.0034 * band * span * lobes * grooves * back
    if guard_only:
        return guard
    # Pads over the first and second bones of each finger.
    dist, along = hand.chain_distances(p)
    pads = np.zeros(len(p))
    for f in range(4):
        near = dist[:, f] < 0.014
        first = np.exp(-((along[:, f] - 0.52) / 0.22) ** 2) * 0.0009
        second = np.exp(-((along[:, f] - 1.5) / 0.18) ** 2) * 0.0005
        pads = np.maximum(pads, np.where(near, (first + second) * back, 0))
    gauntlet = 0.0012 * (1 - smoothstep(-0.016, -0.008, a))
    return guard + pads + gauntlet


def glove_surface(hand, colours, p, n):
    """What each texel of the glove looks like: albedo (K, 3) linear, roughness, ambient occlusion and the fine
    height in metres that becomes the normal map."""
    back_col, palm_col, guard_col, stitch_col = (np.array(c) for c in colours)
    rel = p - hand.wrist
    a = rel @ hand.along
    c = rel @ hand.across
    facing = n @ hand.palm                   # 1 in the middle of the palm, -1 on the back
    dist, along = hand.chain_distances(p)
    finger = np.argmin(dist, axis=1)
    fdist = dist[np.arange(len(p)), finger]
    fpos = along[np.arange(len(p)), finger]
    on_finger = (fdist < 0.0135) & (fpos > 0.18)

    palm_side = smoothstep(-0.06, 0.06, facing)
    in_guard = smoothstep(0.0004, 0.0014, glove_coarse(hand, p, n, guard_only=True)) * (facing < 0)
    tip = on_finger & (fpos > 2.25)
    gauntlet = 1 - smoothstep(-0.016, -0.008, a)

    albedo = back_col * (1 - palm_side)[:, None] + palm_col * palm_side[:, None]
    albedo = np.where(tip[:, None], palm_col * 0.92, albedo)
    albedo = albedo * (1 - in_guard)[:, None] + guard_col * in_guard[:, None]
    albedo = albedo * (1 - gauntlet)[:, None] + back_col * 0.82 * gauntlet[:, None]
    rough = (0.86 * (1 - palm_side) + 0.6 * palm_side)
    rough = np.where(tip, 0.6, rough)
    rough = rough * (1 - in_guard) + 0.48 * in_guard
    rough = rough * (1 - gauntlet) + 0.78 * gauntlet

    # Fine surface: knit ribs on the back, grain in the leather, ribs moulded into the guard, ribbed neoprene.
    knit = 0.000012 * np.sin(2 * np.pi * c / 0.0014) + 0.000025 * (fbm(p / 0.0009, 2) - 0.5)
    grain = 0.00005 * (fbm(p / 0.00045, 3) - 0.5)
    moulded = 0.00018 * np.sin(2 * np.pi * (a - c * 0.25) / 0.0045)
    rib = 0.00006 * np.sin(2 * np.pi * a / 0.0018)
    h = knit * (1 - palm_side) + grain * palm_side
    h = np.where(tip, grain, h)
    h = h * (1 - in_guard) + moulded * in_guard
    h = h * (1 - gauntlet) + rib * gauntlet

    # Seams: down both sides of the hand and every finger where the palm meets the back, across each fingertip patch,
    # where the gauntlet starts, and round the knuckle guard. Each is a groove with a row of stitches beside it.
    seam = np.zeros(len(p))
    stitch_coord = np.zeros(len(p))
    side_seam = np.exp(-(facing / 0.09) ** 2) * (a > -0.006)
    seam = np.maximum(seam, side_seam)
    stitch_coord = np.where(side_seam > 0.2, np.where(on_finger, fpos * 0.024, a), stitch_coord)
    tip_seam = np.where(on_finger, np.exp(-((fpos - 2.25) / 0.07) ** 2), 0)
    seam = np.maximum(seam, tip_seam)
    stitch_coord = np.where(tip_seam > 0.2, c + facing * 0.01, stitch_coord)
    cuff_seam = np.exp(-((a + 0.012) / 0.0022) ** 2)
    seam = np.maximum(seam, cuff_seam)
    stitch_coord = np.where(cuff_seam > 0.2, c + facing * 0.02, stitch_coord)
    edge = in_guard * (1 - in_guard) * 4
    seam = np.maximum(seam, edge * 0.8)
    # A groove down the middle of each seam, and a row of stitches either side of it.
    line = smoothstep(0.6, 0.9, seam)
    stitches = (0.5 + 0.5 * np.cos(2 * np.pi * stitch_coord / 0.0024)) ** 4 * smoothstep(0.12, 0.3, seam) * (1 - smoothstep(0.4, 0.6, seam))
    h = h - 0.00022 * line + 0.00012 * stitches
    albedo = albedo * (1 - 0.3 * line)[:, None]
    albedo = albedo * (1 - stitches * 0.85)[:, None] + stitch_col * (stitches * 0.85)[:, None]
    rough = rough * (1 - 0.3 * stitches) + 0.75 * 0.3 * stitches

    # Wear: the leather lightens where it rubs, and the whole glove varies a little.
    wear = smoothstep(0.55, 0.8, fbm(p / 0.008, 3)) * (palm_side * 0.6 + tip * 0.8 + in_guard * 0.5)
    albedo = albedo * (1 + 0.35 * wear)[:, None]
    albedo = albedo * (0.9 + 0.2 * fbm(p / 0.02, 2))[:, None]

    # Shadowed creases: between fingers, and in the seams.
    others = np.sort(dist, axis=1)[:, 1]
    between = np.exp(-np.maximum(others - 0.010, 0) / 0.0045) * on_finger
    knuckle_line = ((hand.knuckles - hand.wrist) @ hand.along).mean()
    root = np.exp(-((a - knuckle_line - 0.004) ** 2) / 0.00006) * (fdist < 0.016) * palm_side
    ao = np.clip(1 - 0.45 * between - 0.25 * root - 0.2 * line, 0.35, 1)
    return np.clip(albedo, 0, 1), np.clip(rough, 0.05, 1), ao, h


# MARK: painting textures

def rasterize(uv, pos, nor, size):
    """Finds the point of the surface each texel shows. `uv` is (T, 3, 2) in texels, `pos` and `nor` (T, 3, 3).
    Returns the covered texels' rows and columns, positions, normals, and unit tangents along u and v."""
    W, H = size
    rows, cols, P, N, TU, TV = [], [], [], [], [], []
    for t in range(len(uv)):
        (x0, y0), (x1, y1), (x2, y2) = uv[t]
        area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(area) < 1e-8:
            continue
        xa, xb = max(0, int(math.floor(min(x0, x1, x2)))), min(W - 1, int(math.ceil(max(x0, x1, x2))))
        ya, yb = max(0, int(math.floor(min(y0, y1, y2)))), min(H - 1, int(math.ceil(max(y0, y1, y2))))
        if xb < xa or yb < ya:
            continue
        xs, ys = np.meshgrid(np.arange(xa, xb + 1) + 0.5, np.arange(ya, yb + 1) + 0.5)
        w0 = ((x1 - xs) * (y2 - ys) - (x2 - xs) * (y1 - ys)) / area
        w1 = ((x2 - xs) * (y0 - ys) - (x0 - xs) * (y2 - ys)) / area
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-3) & (w1 >= -1e-3) & (w2 >= -1e-3)
        if not inside.any():
            continue
        b = np.stack([w0[inside], w1[inside], w2[inside]], axis=1)
        rows.append((ys[inside] - 0.5).astype(np.int32))
        cols.append((xs[inside] - 0.5).astype(np.int32))
        P.append(b @ pos[t])
        N.append(b @ nor[t])
        d1, d2 = pos[t][1] - pos[t][0], pos[t][2] - pos[t][0]
        e1, e2 = uv[t][1] - uv[t][0], uv[t][2] - uv[t][0]
        r = 1.0 / (e1[0] * e2[1] - e2[0] * e1[1])
        tu = (d1 * e2[1] - d2 * e1[1]) * r
        tv = (d2 * e1[0] - d1 * e2[0]) * r
        TU.append(np.repeat(tu[None], len(b), axis=0))
        TV.append(np.repeat(tv[None], len(b), axis=0))
    cat = lambda xs: np.concatenate(xs)
    N = cat(N)
    N /= np.linalg.norm(N, axis=1, keepdims=True)
    TU, TV = cat(TU), cat(TV)
    # Unit tangents in the surface, as the game's shader builds them from the screen-space derivatives.
    TU -= N * np.sum(TU * N, axis=1, keepdims=True)
    TV -= N * np.sum(TV * N, axis=1, keepdims=True)
    TU /= np.linalg.norm(TU, axis=1, keepdims=True) + 1e-12
    TV /= np.linalg.norm(TV, axis=1, keepdims=True) + 1e-12
    return cat(rows), cat(cols), cat(P), N, TU, TV


def dilate(img, mask, passes=12):
    """Spreads the painted texels' colours into the empty ones around them, so filtering never pulls in the blank."""
    img, mask = img.copy(), mask.copy()
    for _ in range(passes):
        acc = np.zeros_like(img)
        cnt = np.zeros(mask.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            m = np.roll(np.roll(mask, dy, 0), dx, 1)
            acc += np.roll(np.roll(img, dy, 0), dx, 1) * m[..., None]
            cnt += m
        grow = (~mask) & (cnt > 0)
        img[grow] = acc[grow] / cnt[grow][:, None]
        mask = mask | grow
    return img


def save(img, fname, fmt="PNG"):
    """`img` is (H, W, 3) in [0, 1], first row at the top, already encoded as it should be stored."""
    H, W = img.shape[:2]
    out = bpy.data.images.new(fname, W, H, alpha=False)
    rgba = np.concatenate([img[::-1], np.ones((H, W, 1), np.float32)], axis=2).astype(np.float32)
    out.pixels.foreach_set(rgba.ravel())
    out.filepath_raw = os.path.join(TEX_OUT, fname)
    out.file_format = fmt
    bpy.context.scene.render.image_settings.quality = 92
    out.save()
    bpy.data.images.remove(out)
    return fname


def srgb(x):
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(np.clip(x, 0, 1), 1 / 2.4) - 0.055)


def uv_islands(me, uvs):
    """The mesh's pieces in UV space: lists of loop indices, joined where faces share an edge with the same UVs."""
    parent = list(range(len(me.polygons)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    edge_faces = {}
    for poly in me.polygons:
        loops = list(poly.loop_indices)
        for j, li in enumerate(loops):
            lj = loops[(j + 1) % len(loops)]
            a, b = me.loops[li].vertex_index, me.loops[lj].vertex_index
            key = (min(a, b), max(a, b))
            ua, ub = tuple(np.round(uvs[li], 5)), tuple(np.round(uvs[lj], 5))
            uv_key = (ua, ub) if a < b else (ub, ua)
            edge_faces.setdefault(key, []).append((poly.index, uv_key))
    for faces in edge_faces.values():
        for (f1, k1), (f2, k2) in zip(faces, faces[1:]):
            if k1 == k2:
                parent[find(f1)] = find(f2)
    groups = {}
    for poly in me.polygons:
        groups.setdefault(find(poly.index), []).extend(poly.loop_indices)
    return [np.array(g) for g in groups.values() if len(g) >= 3]


def paint_glove(ob, hands, colours, stem):
    """Gives the glove its own UVs, a 1024-pixel square per hand, and paints its albedo, normal and AO / roughness /
    metal maps. Returns the three file names."""
    me = ob.data
    W, H = GLOVE_SIZE
    uv_layer = me.uv_layers.active.data
    nloops = len(me.loops)
    uvs = np.zeros(nloops * 2, np.float32)
    uv_layer.foreach_get("uv", uvs)
    uvs = uvs.reshape(nloops, 2)
    loop_vert = np.zeros(nloops, np.int64)
    me.loops.foreach_get("vertex_index", loop_vert)
    co = np.zeros(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    # The body's layout keeps each hand in one piece, with the wrist end of the forearm in another. Each piece is
    # scaled up into its own part of the texture: the hands get a square each, the wrists a strip below them.
    islands = uv_islands(me, uvs)
    for k, side in enumerate(("Left", "Right")):
        mine = [i for i in islands if (co[loop_vert[i], 0].mean() > 0) == (side == "Left")]
        mine.sort(key=len, reverse=True)
        regions = [(0.5 * k, 0.0, 0.5, 2 / 3)] + [(0.5 * k + 0.5 * j / max(1, len(mine) - 1), 2 / 3, 0.5 / max(1, len(mine) - 1), 1 / 3)
                                                  for j in range(len(mine) - 1)]
        for loops, (rx, ry, rw, rh) in zip(mine, regions):
            lo, hi = uvs[loops].min(axis=0), uvs[loops].max(axis=0)
            span = np.maximum(hi - lo, 1e-6)
            # Region sizes in texels, so the scale keeps the piece's proportions.
            s = min(rw * GLOVE_SIZE[0] / span[0], rh * GLOVE_SIZE[1] / span[1]) * 0.97
            mid = (lo + hi) / 2
            u = (uvs[loops, 0] - mid[0]) * s / GLOVE_SIZE[0] + rx + rw / 2
            w = (uvs[loops, 1] - mid[1]) * s / GLOVE_SIZE[1]
            # Blender's v runs up the picture; regions are measured from the top.
            uvs[loops, 0] = u
            uvs[loops, 1] = 1 - (ry + rh / 2) + w
            print(f"[glove] {stem} {side.lower()} piece of {len(loops)} corners, {span.round(3)} of the body's layout, "
                  f"scaled {s / 2048:.2f} times the body's texture")
    uv_layer.foreach_set("uv", uvs.ravel())
    me.update()

    me.calc_loop_triangles()
    tl = np.zeros(len(me.loop_triangles) * 3, np.int64)
    me.loop_triangles.foreach_get("loops", tl)
    tl = tl.reshape(-1, 3)
    me_normals = np.zeros(nloops * 3, np.float32)
    me.corner_normals.foreach_get("vector", me_normals)
    me_normals = me_normals.reshape(-1, 3)
    tri_uv = np.stack([uvs[tl][..., 0] * W, (1 - uvs[tl][..., 1]) * H], axis=-1)   # texels, first row at the top
    tri_pos = co[loop_vert[tl]].astype(np.float64)
    tri_nor = me_normals[tl].astype(np.float64)

    albedo = np.zeros((H, W, 3), np.float32)
    normal = np.zeros((H, W, 3), np.float32)
    arm = np.zeros((H, W, 3), np.float32)
    mask = np.zeros((H, W), bool)
    for k, hand in enumerate(hands):
        mine = (tri_pos[:, :, 0].mean(axis=1) > 0) == (hand.side == "Left")
        rows, cols, P, N, TU, TV = rasterize(tri_uv[mine], tri_pos[mine], tri_nor[mine], (W, H))
        for start in range(0, len(P), 400_000):
            sl = slice(start, start + 400_000)
            p, n, tu, tv = P[sl], N[sl], TU[sl], TV[sl]
            a, r, ao, h = glove_surface(hand, colours, p, n)
            e = 0.00012
            hu = (glove_surface(hand, colours, p + tu * e, n)[3] - glove_surface(hand, colours, p - tu * e, n)[3]) / (2 * e)
            hv = (glove_surface(hand, colours, p + tv * e, n)[3] - glove_surface(hand, colours, p - tv * e, n)[3]) / (2 * e)
            ts = np.stack([-hu, -hv, np.ones_like(hu)], axis=1)
            ts /= np.linalg.norm(ts, axis=1, keepdims=True)
            rr, cc = rows[sl], cols[sl]
            albedo[rr, cc] = srgb(a)
            normal[rr, cc] = ts * 0.5 + 0.5
            arm[rr, cc] = np.stack([ao, r, np.zeros_like(r)], axis=1)
            mask[rr, cc] = True
        print(f"[glove] {stem} {hand.side.lower()}: painted {len(P)} texels")
    names = (save(dilate(albedo, mask), f"fp_glove_{stem}_albedo.jpg", "JPEG"),
             save(dilate(normal, mask), f"fp_glove_{stem}_normal.png"),
             save(dilate(arm, mask), f"fp_glove_{stem}_arm.png"))
    return names


def ripstop_normal(size=1024, period=21.33):
    """A tileable normal map of ripstop cloth: a fine plain weave with a heavier thread every few millimetres."""
    fname = "fp_ripstop_normal.png"
    if os.path.exists(os.path.join(TEX_OUT, fname)) and fname in written:
        return fname
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    grid = lambda q: np.exp(-((((q / period) + 0.5) % 1.0 - 0.5) * period / 1.1) ** 2)
    weave = 0.35 * np.sin(x * np.pi * 0.5) * np.sin(y * np.pi * 0.5)
    noise = rng.standard_normal((size, size)).astype(np.float32)
    k = np.fft.fftfreq(size)
    smooth = np.real(np.fft.ifft2(np.fft.fft2(noise) * np.exp(-(k[:, None] ** 2 + k[None, :] ** 2) * 900)))
    h = grid(x) + grid(y) + weave + 0.8 * smooth / smooth.std()
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    ts = np.stack([-dx * 0.35, -dy * 0.35, np.ones_like(h)], axis=2)
    ts /= np.linalg.norm(ts, axis=2, keepdims=True)
    written.add(fname)
    return save(ts * 0.5 + 0.5, fname)


written = set()


# MARK: one character's arms

def arms(v, basemesh):
    rig = basemesh.parent
    hands = [Hand(rig, "Left"), Hand(rig, "Right")]
    by_side = {h.side: h for h in hands}
    side_of = lambda co: "Left" if co.x > 0 else "Right"

    def past_wrist(co):
        h = by_side[side_of(co)]
        return float(np.dot(np.array(co) - h.wrist, h.forearm))

    def shoulder_down(co):
        side = side_of(co)
        b = lambda n: rig.matrix_world @ rig.data.bones[PREFIX + n].head_local
        top, elbow = b(f"{side}Arm"), b(f"{side}ForeArm")
        return (co - top).dot((elbow - top).normalized())

    def on_arm(co, bone):
        side = side_of(co)
        if not bone.startswith(side):
            return False
        rest = bone[len(side):]
        return rest.startswith("Hand") or rest == "ForeArm" or (rest == "Arm" and shoulder_down(co) > 0.07)

    gloves = v["id"] in GLOVES
    sleeve = v["sleeve"]
    rolled = sleeve < bs.FULL_SLEEVE
    # A full sleeve comes down over the gauntlet, the way a shirt does over a glove.
    sleeve_end = -0.046 if not rolled else sleeve
    parts = []

    skin_mat = basemesh.data.materials[0]
    skin_image = bs.texture_nodes(skin_mat).get("diffuse")

    # The sleeve, from the body's fitted tights: looser, with folds, cut straight.
    sl = cut(basemesh, "helper-tights", f"FP.sleeve", lambda co, b: on_arm(co, b) and past_wrist(co) < sleeve_end)
    drop_fragments(sl)
    thicken(sl, hands, rig)

    def straight(co):
        past = past_wrist(co)
        if abs(past - sleeve_end) < 0.05:
            co += Vector(by_side[side_of(co)].forearm) * (sleeve_end - past)
        return co
    bs.snap_edges(sl, straight)
    bs.push_out(sl, 0.010)
    subdivide(sl, 2)

    def folds(p, n):
        out = np.zeros(len(p))
        for h in hands:
            mine = (p[:, 0] > 0) == (h.side == "Left")
            q = p[mine]
            a = (q - h.wrist) @ h.forearm
            radial = q - h.wrist - np.outer(a, h.forearm)
            theta = np.arctan2(radial @ h.across, radial @ h.palm)
            ph = 1.7 * np.sin(theta + 0.6) + 0.8 * np.sin(2 * theta + 2.1)
            ridge = np.maximum(0, np.sin(2 * np.pi * a / 0.034 + ph)) ** 1.6
            near_end = np.exp(-((a - sleeve_end) / 0.06) ** 2)
            elbow_d = a + np.linalg.norm(h.wrist - h.elbow)
            crook = np.exp(-(elbow_d / 0.05) ** 2) * np.clip(np.cos(theta), 0, 1)
            seam = np.exp(-(((theta - 2.6 + np.pi) % (2 * np.pi) - np.pi) / 0.05) ** 2) * 0.0008
            # A full sleeve's cuff is fastened snug round the glove, so the loose cloth gathers in toward the end.
            snug = -0.0085 * smoothstep(sleeve_end - 0.06, sleeve_end - 0.008, a) * (0 if rolled else 1)
            out[mine] = (0.0018 + 0.003 * near_end + 0.004 * crook) * ridge + seam + snug
        return out
    displace(sl, folds)
    sl["fp_material"] = "sleeve"
    sl["fp_uv_scale"] = 7.0
    parts.append(sl)

    # The end of the sleeve: a hem with a fastening tab, or a rolled band, sized from the sleeve's own end.
    sleeve_co = np.array([vv.co[:] for vv in sl.data.vertices])
    for h in hands:
        side = h.side
        ring_at = lambda d, h=h: h.wrist + h.forearm * d
        pts = sleeve_co[(sleeve_co[:, 0] > 0) == (side == "Left")]
        a = (pts - h.wrist) @ h.forearm
        near = pts[np.abs(a - (sleeve_end - 0.006)) < 0.008]
        radial = near - h.wrist - np.outer((near - h.wrist) @ h.forearm, h.forearm)
        ra = np.abs(radial @ h.across).max()
        rp = np.abs(radial @ h.palm).max()
        print(f"[fp] {v['id']} {side.lower()} sleeve end is {ra * 200:.1f} by {rp * 200:.1f} cm across")
        segs = 32
        rings = []
        if rolled:
            # Lumpy, thick, about four centimetres of folded-back cloth.
            rng = np.random.default_rng(len(v["id"]) * 7 + (side == "Left"))
            bumps = rng.normal(0, 1, segs)
            bumps = np.convolve(np.concatenate([bumps, bumps, bumps]), np.ones(5) / 5, "same")[segs:2 * segs]
            for d, swell in ((-0.024, 0.003), (-0.02, 0.009), (-0.008, 0.013), (0.006, 0.013), (0.017, 0.008), (0.021, 0.002)):
                c = ring_at(sleeve_end + d)
                rings.append([Vector(c + h.across * math.cos(t) * (ra + swell + 0.002 * bumps[k]) + h.palm * math.sin(t) * (rp + swell + 0.002 * bumps[k]))
                              for k, t in enumerate(np.linspace(0, 2 * math.pi, segs, endpoint=False))])
            parts.append(tube(f"FP.roll_{side}", rings, rig, {f"{side}ForeArm": 1.0}, "roll", uv_tiles=(1.6, 0.25)))
        else:
            for d, swell in ((-0.016, -0.001), (-0.012, 0.0018), (0.0, 0.0024), (0.004, 0.0012), (0.005, -0.003)):
                c = ring_at(sleeve_end + d)
                rings.append([Vector(c + h.across * math.cos(t) * (ra + 0.0035 + swell) + h.palm * math.sin(t) * (rp + 0.0035 + swell))
                              for t in np.linspace(0, 2 * math.pi, segs, endpoint=False)])
            parts.append(tube(f"FP.hem_{side}", rings, rig, {f"{side}ForeArm": 1.0}, "hem", uv_tiles=(1.6, 0.12)))
            out = Vector(-h.palm)
            parts.append(tab(f"FP.cuff_tab_{side}", Vector(ring_at(sleeve_end - 0.008)) + out * (rp + 0.009), Vector(h.forearm),
                             Vector(h.across), out, (0.011, 0.009, 0.0016), rig, {f"{side}ForeArm": 1.0}, "hem"))

    # Bare skin: the forearm below a rolled sleeve, and the hands themselves when there are no gloves.
    skin_from = sleeve_end - 0.03
    skin_to = GLOVE_START + 0.02 if gloves else 1.0
    if rolled or not gloves:
        sk = cut(basemesh, None, "FP.skin", lambda co, b: on_arm(co, b) and skin_from < past_wrist(co) < skin_to)
        drop_fragments(sk)
        slim_thumbs(sk, hands)
        thicken(sk, hands, rig)
        subdivide(sk, 1)
        sk["fp_material"] = "skin"
        parts.append(sk)

    if gloves:
        colours = GLOVES[v["id"]]
        gl = cut(basemesh, None, "FP.glove", lambda co, b: on_arm(co, b) and past_wrist(co) > GLOVE_START)
        drop_fragments(gl)
        slim_thumbs(gl, hands)
        thicken(gl, hands, rig)

        def straight_end(co):
            past = past_wrist(co)
            if abs(past - GLOVE_START) < 0.03:
                co += Vector(by_side[side_of(co)].forearm) * (GLOVE_START - past)
            return co
        bs.snap_edges(gl, straight_end)
        bs.push_out(gl, 0.0024)
        subdivide(gl, 1)
        stem = v["id"]
        textures = paint_glove(gl, hands, colours, stem)

        def coarse(p, n):
            out = np.zeros(len(p))
            for h in hands:
                mine = (p[:, 0] > 0) == (h.side == "Left")
                out[mine] = glove_coarse(h, p[mine].astype(np.float64), n[mine].astype(np.float64))
            return out
        displace(gl, coarse)
        gl["fp_material"] = "glove"
        gl["fp_textures"] = json.dumps(textures)
        parts.append(gl)

        # The wrist strap, over the gauntlet, with its pull tab on the back of the wrist.
        for h in hands:
            side = h.side
            me = gl.data
            co = np.array([vv.co[:] for vv in me.vertices])
            co = co[(co[:, 0] > 0) == (side == "Left")]
            a = (co - h.wrist) @ h.forearm
            segs = 32
            rings = []
            for d, swell in ((STRAP[0] - 0.002, 0.0), (STRAP[0], 0.0022), (STRAP[1], 0.0022), (STRAP[1] + 0.002, 0.0)):
                near = co[np.abs(a - d) < 0.006]
                radial = near - h.wrist - np.outer((near - h.wrist) @ h.forearm, h.forearm)
                ra = np.abs(radial @ h.across).max() + 0.0008
                rp = np.abs(radial @ h.palm).max() + 0.0008
                c = h.wrist + h.forearm * d
                rings.append([Vector(c + h.across * math.cos(t) * (ra + swell) + h.palm * math.sin(t) * (rp + swell))
                              for t in np.linspace(0, 2 * math.pi, segs, endpoint=False)])
            parts.append(tube(f"FP.strap_{side}", rings, rig, {f"{side}ForeArm": 1.0}, "strap"))
            mid = (STRAP[0] + STRAP[1]) / 2
            near = co[np.abs(a - mid) < 0.006]
            back = (near - h.wrist) @ -h.palm
            out = Vector(-h.palm)
            centre = Vector(h.wrist + h.forearm * mid) + out * (back.max() + 0.0024) - Vector(h.across) * 0.004
            parts.append(tab(f"FP.strap_tab_{side}", centre, Vector(h.forearm), Vector(h.across), out,
                             (0.011, 0.012, 0.0018), rig, {f"{side}ForeArm": 1.0}, "strap_tab"))
    for ob in parts:
        ob.parent = rig
    return parts, skin_image


# MARK: export

def describe(v, ob, skin_image):
    kind = ob["fp_material"]
    sub = {"albedo": None, "normal": None, "arm": None, "specular": 1.0, "subsurface": 0.0, "color": [1, 1, 1], "roughness": 0.8, "metallic": 0.0,
           "alphaCut": 0.0, "twoSided": False, "castsShadow": False}
    camo_name, layers = v["camo"]
    if kind == "sleeve":
        sub.update(albedo=bs.make_camo("fp_" + camo_name, layers, size=1024), normal=ripstop_normal(), roughness=0.93, specular=0.35)
    elif kind == "roll":
        sub.update(albedo=bs.make_camo("fp_" + camo_name, layers, size=1024), normal=ripstop_normal(), roughness=0.95,
                   color=[1.12, 1.1, 1.06], specular=0.35)
    elif kind == "hem":
        c = np.array(layers[1], dtype=np.float64) / 255
        sub.update(color=list(np.power(c, 2.2) * 0.8), roughness=0.9, specular=0.4)
    elif kind == "skin":
        if skin_image is not None:
            sub["albedo"] = bs.write_texture(skin_image, f"fp_skin_{v['id']}", 2048)
        sub.update(roughness=0.55, specular=0.7, subsurface=1.0)
    elif kind == "glove":
        a, nm, ar = json.loads(ob["fp_textures"])
        sub.update(albedo=a, normal=nm, arm=ar, roughness=1.0, specular=0.55)
    elif kind in ("strap", "strap_tab"):
        back, palm, guard, stitch = GLOVES[v["id"]]
        col = guard if kind == "strap" else tuple(x * 0.9 for x in back)
        sub.update(color=list(col), roughness=0.72 if kind == "strap" else 0.6, specular=0.5)
    return sub


def export(v, parts, skin_image, joint_index, scale, floor, offsets):
    verts, skins, indices, submeshes = [], [], [], []
    for ob in parts:
        for m in ob.modifiers:
            if m.type == "ARMATURE":
                m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    for ob in parts:
        ev = ob.evaluated_get(dg)
        me = ev.to_mesh(preserve_all_data_layers=True, depsgraph=dg)
        me.calc_loop_triangles()
        uv_layer = me.uv_layers.active
        normals = me.corner_normals
        group_names = {g.index: g.name for g in ob.vertex_groups}
        world = ob.matrix_world
        rot = bs.GAME @ world.to_3x3()
        uv_scale = ob.get("fp_uv_scale", 1.0)
        # One part per arm, so the game can leave the off arm out when a pistol is held in one hand.
        by_side = {"Left": [], "Right": []}
        for tri in me.loop_triangles:
            x = sum(me.vertices[vi].co.x for vi in tri.vertices)
            by_side["Left" if x > 0 else "Right"].append(tri)
        for side, tris in by_side.items():
            if not tris:
                continue
            remap, start = {}, len(indices)
            emit(v, ob, me, tris, side, remap, start, uv_layer, normals, group_names, world, rot, uv_scale,
                 joint_index, scale, floor, offsets, verts, skins, indices, submeshes, skin_image)
        ev.to_mesh_clear()
    out_id = f"{v['id']}_fp"
    path = os.path.join(OUT, f".{out_id}.bin.new")
    with open(path, "wb") as f:
        f.write(np.array(verts, dtype=np.float32).tobytes())
        f.write(np.array(skins, dtype=np.float32).tobytes())
        f.write(np.array(indices, dtype=np.uint32).tobytes())
    print(f"[fp] {out_id}: {len(verts)} vertices, {len(indices) // 3} triangles, {os.path.getsize(path) / 1e6:.1f} MB")
    return {"id": out_id, "team": v["team"], "vertices": len(verts), "indices": len(indices), "submeshes": submeshes}


def emit(v, ob, me, tris, side, remap, start, uv_layer, normals, group_names, world, rot, uv_scale,
         joint_index, scale, floor, offsets, verts, skins, indices, submeshes, skin_image):
    """Writes one arm's triangles of one part, and its entry in the material list."""
    for tri in tris:
        for corner, vi in zip(tri.loops, tri.vertices):
            n = normals[corner].vector
            uv = uv_layer.uv[corner].vector if uv_layer else Vector((0, 0))
            key = (vi, round(n.x, 3), round(n.y, 3), round(n.z, 3), round(uv.x, 5), round(uv.y, 5))
            idx = remap.get(key)
            if idx is None:
                idx = len(verts)
                remap[key] = idx
                p = bs.GAME @ (world @ me.vertices[vi].co)
                nn = (rot @ n).normalized()
                weights = []
                for g in me.vertices[vi].groups:
                    jn = group_names.get(g.group)
                    if jn in joint_index and g.weight > 0:
                        weights.append((joint_index[jn], g.weight))
                weights = sorted(weights, key=lambda t: -t[1])[:4]
                total = sum(w for _, w in weights)
                if total <= 0:
                    raise RuntimeError(f"{ob.name}: vertex {vi} has no weights")
                weights = [(j, w / total) for j, w in weights] + [(0, 0.0)] * (4 - len(weights))
                conform = sum((offsets[j] * w for j, w in weights if w > 0), Vector((0, 0, 0)))
                verts.append((p.x * scale + conform.x, (p.y - floor) * scale + conform.y, p.z * scale + conform.z,
                              nn.x, nn.y, nn.z, uv.x * uv_scale, (1 - uv.y) * uv_scale, 0, 0, 0, 1))
                skins.append(tuple(float(j) for j, _ in weights) + tuple(w for _, w in weights))
            indices.append(idx)
    sub = describe(v, ob, skin_image)
    sub.update({"start": start, "count": len(indices) - start, "object": ob.name, "side": side})
    submeshes.append(sub)
    print(f"[fp] {v['id']} {ob.name} {side.lower()}: {(len(indices) - start) // 3} triangles, {sub['albedo']}, {sub['normal']}, {sub['arm']}")


def main():
    reference = bs.build(bs.REFERENCE)
    rig = reference.parent
    lo, hi = bs.measure(reference)
    scale = bs.TARGET_HEIGHT / (hi - lo)
    order = bs.joint_order(rig)
    joint_index = {b.name: i for i, b in enumerate(order)}
    rest = {b.name: bs.bone_rest(rig, b.name, scale, lo) for b in order}
    # The reference body is gone once the first character is built; keep just the names.
    joint_names = [b.name[len(PREFIX):] for b in order]
    del order
    path = os.path.join(OUT, "fp_arms.json")
    previous = {}
    if ONLY and os.path.exists(path):
        with open(path) as f:
            previous = {o["id"]: o for o in json.load(f)["outfits"]}
    outfits = []
    for v in bs.CHARACTERS:
        if ONLY and v["id"] not in ONLY:
            if f"{v['id']}_fp" in previous:
                outfits.append(previous[f"{v['id']}_fp"])
            continue
        basemesh = bs.build(v)
        rig = basemesh.parent
        lo, hi = bs.measure(basemesh)
        scale = bs.TARGET_HEIGHT / (hi - lo)
        own = {b.name: bs.bone_rest(rig, b.name, scale, lo) for b in bs.joint_order(rig)}
        offsets = {joint_index[n]: rest[n].to_translation() - own[n].to_translation() for n in own}
        parts, skin_image = arms(v, basemesh)
        outfits.append(export(v, parts, skin_image, joint_index, scale, lo, offsets))
    doc = {"joints": joint_names, "outfits": outfits}
    with open(path + ".new", "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    for o in outfits:
        tmp = os.path.join(OUT, f".{o['id']}.bin.new")
        if os.path.exists(tmp):
            os.replace(tmp, os.path.join(OUT, f"{o['id']}.bin"))
    os.replace(path + ".new", path)
    print(f"[fp] wrote fp_arms.json with {len(outfits)} pairs of arms")


# Tools/blender/build_operator.py imports this file for its building blocks without running it.
if __name__ == "__main__":
    main()
