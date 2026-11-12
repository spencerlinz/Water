#!/usr/bin/env python3
"""Converts raw CC0 packs into the formats the game loads at runtime.

* Quaternius "Animated Human" binary FBX -> Tools/raw/quaternius_human.json
  (skeleton in metres, baked clips: Idle/Walk/Run/Jump/Death, consumed by Tools/blender/build_soldiers.py)

Run after fetch_assets.py:  python3 -I Tools/convert_assets.py
"""
import json
import math
import os
import struct
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RAW = os.path.join(ROOT, "Tools", "raw")
ASSETS = os.path.join(ROOT, "Assets")
TARGET_HEIGHT = 1.80
FPS = 30
KTIME = 46186158000.0
FACE_FORWARD = [[0.0, 0.0, 1.0, 0.0], [0.0, 1.0, 0.0, 0.0], [-1.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 1.0]]
CLIPS = {"Idle": True, "Walk": True, "Run": True, "Jump": False, "Death": False}


# ---------------------------------------------------------------- FBX parsing
class Node:
    __slots__ = ("name", "props", "children")

    def __init__(self, name, props, children):
        self.name, self.props, self.children = name, props, children

    def find(self, name):
        for c in self.children:
            if c.name == name:
                return c
        return None

    def findall(self, name):
        return [c for c in self.children if c.name == name]


def read_prop(b, o):
    t = chr(b[o])
    o += 1
    scalars = {"Y": "<h", "C": "<B", "I": "<i", "F": "<f", "D": "<d", "L": "<q"}
    if t in scalars:
        v = struct.unpack_from(scalars[t], b, o)[0]
        return v, o + struct.calcsize(scalars[t])
    if t in "fdlib":
        n, enc, clen = struct.unpack_from("<III", b, o)
        o += 12
        raw = b[o : o + clen]
        o += clen
        if enc == 1:
            raw = zlib.decompress(raw)
        code = {"f": "f", "d": "d", "l": "q", "i": "i", "b": "B"}[t]
        return list(struct.unpack("<%d%s" % (n, code), raw[: n * struct.calcsize(code)])), o
    if t in "SR":
        n = struct.unpack_from("<I", b, o)[0]
        o += 4
        raw = b[o : o + n]
        return (raw.decode("utf8", "replace") if t == "S" else raw), o + n
    raise ValueError("bad property type %r" % t)


def read_node(b, o):
    end, nprops, _plen, nlen = struct.unpack_from("<IIIB", b, o)
    o += 13
    if end == 0:
        return None, o
    name = b[o : o + nlen].decode()
    o += nlen
    props = []
    for _ in range(nprops):
        v, o = read_prop(b, o)
        props.append(v)
    kids = []
    while o < end:
        k, o = read_node(b, o)
        if k is None:
            break
        kids.append(k)
    return Node(name, props, kids), end


def parse_fbx(path):
    b = open(path, "rb").read()
    assert b[:20] == b"Kaydara FBX Binary  "
    o = 27
    top = []
    while o < len(b) - 13:
        n, o = read_node(b, o)
        if n is None:
            break
        top.append(n)
    return Node("root", [], top)


# ---------------------------------------------------------------- small maths
def identity():
    return [[float(i == j) for j in range(4)] for i in range(4)]


def mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def translate(t):
    m = identity()
    m[0][3], m[1][3], m[2][3] = t
    return m


def scale(s):
    m = identity()
    m[0][0], m[1][1], m[2][2] = s
    return m


def euler_xyz(r):
    """FBX eEulerXYZ: X is applied first, so M = Rz * Ry * Rx."""
    x, y, z = [math.radians(v) for v in r]
    cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    rx = [[1, 0, 0, 0], [0, cx, -sx, 0], [0, sx, cx, 0], [0, 0, 0, 1]]
    ry = [[cy, 0, sy, 0], [0, 1, 0, 0], [-sy, 0, cy, 0], [0, 0, 0, 1]]
    rz = [[cz, -sz, 0, 0], [sz, cz, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]
    return mul(rz, mul(ry, rx))


def from_fbx(a):
    """FBX stores matrices column-major."""
    return [[a[c * 4 + r] for c in range(4)] for r in range(4)]


def transform(m, v, w=1.0):
    return [sum(m[i][j] * (v[j] if j < 3 else w) for j in range(4)) for i in range(3)]


def inverse_rt(m):
    """Inverse of a rotation + translation matrix."""
    r = [[m[j][i] for j in range(3)] for i in range(3)]
    t = [-sum(r[i][j] * m[j][3] for j in range(3)) for i in range(3)]
    return [r[0] + [t[0]], r[1] + [t[1]], r[2] + [t[2]], [0, 0, 0, 1]]


def inverse_general(m):
    n = 4
    a = [list(m[i]) + [float(i == j) for j in range(n)] for i in range(n)]
    for c in range(n):
        p = max(range(c, n), key=lambda r: abs(a[r][c]))
        a[c], a[p] = a[p], a[c]
        d = a[c][c]
        a[c] = [v / d for v in a[c]]
        for r in range(n):
            if r != c and a[r][c] != 0:
                f = a[r][c]
                a[r] = [x - f * y for x, y in zip(a[r], a[c])]
    return [row[n:] for row in a]


def normalize3(v):
    l = math.sqrt(sum(x * x for x in v)) or 1.0
    return [x / l for x in v]


def strip_scale(m, uniform):
    """Returns the rigid part of `m` (rotation with unit axes, translation scaled by `uniform`)."""
    cols = [normalize3([m[r][c] for r in range(3)]) for c in range(3)]
    return [
        [cols[0][0], cols[1][0], cols[2][0], m[0][3] * uniform],
        [cols[0][1], cols[1][1], cols[2][1], m[1][3] * uniform],
        [cols[0][2], cols[1][2], cols[2][2], m[2][3] * uniform],
        [0.0, 0.0, 0.0, 1.0],
    ]


def quat_from(m):
    t = m[0][0] + m[1][1] + m[2][2]
    if t > 0:
        s = math.sqrt(t + 1) * 2
        q = [(m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s, s / 4]
    elif m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        s = math.sqrt(1 + m[0][0] - m[1][1] - m[2][2]) * 2
        q = [s / 4, (m[0][1] + m[1][0]) / s, (m[0][2] + m[2][0]) / s, (m[2][1] - m[1][2]) / s]
    elif m[1][1] > m[2][2]:
        s = math.sqrt(1 + m[1][1] - m[0][0] - m[2][2]) * 2
        q = [(m[0][1] + m[1][0]) / s, s / 4, (m[1][2] + m[2][1]) / s, (m[0][2] - m[2][0]) / s]
    else:
        s = math.sqrt(1 + m[2][2] - m[0][0] - m[1][1]) * 2
        q = [(m[0][2] + m[2][0]) / s, (m[1][2] + m[2][1]) / s, s / 4, (m[1][0] - m[0][1]) / s]
    l = math.sqrt(sum(x * x for x in q))
    return [x / l for x in q]


# ------------------------------------------------------------------ the human
def clean_name(s):
    return s.split("\x00")[0]


def lcl_props(node):
    d = {}
    p70 = node.find("Properties70")
    if p70:
        for p in p70.findall("P"):
            if len(p.props) >= 7 and p.props[0] in (
                "Lcl Translation", "Lcl Rotation", "Lcl Scaling", "PreRotation", "PostRotation",
            ):
                d[p.props[0]] = [float(p.props[4]), float(p.props[5]), float(p.props[6])]
    return d


def local_matrix(trs, pre, post):
    return mul(
        translate(trs[0]),
        mul(euler_xyz(pre), mul(euler_xyz(trs[1]), mul(inverse_rt(euler_xyz(post)), scale(trs[2])))),
    )


def convert_human():
    path = os.path.join(RAW, "human", "Animated Human by @Quaternius", "FBX", "Animated Human.fbx")
    fbx = parse_fbx(path)
    objects = fbx.find("Objects")
    conns = fbx.find("Connections").findall("C")

    models, geom, clusters, stacks, layers, cnodes, curves = {}, None, {}, {}, {}, {}, {}
    for n in objects.children:
        oid = n.props[0]
        name = clean_name(n.props[1]) if len(n.props) > 1 else ""
        if n.name == "Model":
            models[oid] = {"name": name, "type": n.props[2], "props": lcl_props(n)}
        elif n.name == "Geometry":
            geom = n
        elif n.name == "Deformer" and n.props[2] == "Cluster":
            clusters[oid] = n
        elif n.name == "AnimationStack":
            stacks[oid] = name.split("|")[-1]
        elif n.name == "AnimationLayer":
            layers[oid] = name
        elif n.name == "AnimationCurveNode":
            cnodes[oid] = name
        elif n.name == "AnimationCurve":
            curves[oid] = ([v / KTIME for v in n.find("KeyTime").props[0]], n.find("KeyValueFloat").props[0])

    parent, cluster_bone, layer_stack, node_layer, node_model, curve_node = {}, {}, {}, {}, {}, {}
    for c in conns:
        kind, a, b = c.props[0], c.props[1], c.props[2]
        prop = c.props[3] if len(c.props) > 3 else ""
        if kind == "OO":
            if a in models and b in models:
                parent[a] = b
            elif a in models and b in clusters:
                cluster_bone[b] = a
            elif a in layers and b in stacks:
                layer_stack[a] = b
            elif a in cnodes and b in layers:
                node_layer[a] = b
        elif kind == "OP":
            if a in cnodes and b in models:
                node_model[a] = (b, prop)
            elif a in curves and b in cnodes:
                curve_node[a] = (b, prop)

    bones = [i for i, m in models.items() if m["type"] == "LimbNode"]
    index = {}
    order = []

    def visit(i):
        if i in index:
            return
        p = parent.get(i)
        if p in bones:
            visit(p)
        index[i] = len(order)
        order.append(i)

    for i in bones:
        visit(i)

    # Anything above the skeleton (the armature object) is folded into a fixed root matrix.
    def rest_global(i):
        m = models[i]["props"]
        t = m.get("Lcl Translation", [0, 0, 0])
        r = m.get("Lcl Rotation", [0, 0, 0])
        s = m.get("Lcl Scaling", [1, 1, 1])
        l = local_matrix((t, r, s), m.get("PreRotation", [0, 0, 0]), m.get("PostRotation", [0, 0, 0]))
        p = parent.get(i)
        return mul(rest_global(p), l) if p is not None and p != 0 else l

    root_id = next(i for i in order if parent.get(i) not in bones)
    above = parent.get(root_id)
    root_matrix = rest_global(above) if above in models else identity()

    # Mesh in world space -------------------------------------------------------------
    verts_raw = geom.find("Vertices").props[0]
    poly = geom.find("PolygonVertexIndex").props[0]
    ln = geom.find("LayerElementNormal")
    normals_raw = ln.find("Normals").props[0]
    nmap = ln.find("MappingInformationType").props[0]
    nref = ln.find("ReferenceInformationType").props[0]
    nidx = ln.find("NormalsIndex").props[0] if ln.find("NormalsIndex") else None
    lu = geom.find("LayerElementUV")
    uv_raw = lu.find("UV").props[0]
    uv_idx = lu.find("UVIndex").props[0]
    assert nmap == "ByPolygonVertex"

    weights = {}
    bind_globals = {}
    mesh_to_world = None
    for cid, n in clusters.items():
        bone = cluster_bone[cid]
        bind_globals[bone] = from_fbx(n.find("TransformLink").props[0])
        # Blender writes Transform = inverse(link) * mesh, so link * Transform is mesh-to-world.
        mesh_to_world = mul(bind_globals[bone], from_fbx(n.find("Transform").props[0]))
        ids = n.find("Indexes")
        if ids is None:
            continue
        for vi, w in zip(ids.props[0], n.find("Weights").props[0]):
            weights.setdefault(vi, []).append((index[bone], w))

    world = lambda v: transform(mesh_to_world, v)
    n_v = len(verts_raw) // 3
    world_pos = [world(verts_raw[i * 3 : i * 3 + 3]) for i in range(n_v)]
    ys = [p[1] for p in world_pos]
    zs = [p[2] for p in world_pos]
    xs = [p[0] for p in world_pos]
    print("raw bbox", min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))
    height = max(ys) - min(ys)
    uniform = TARGET_HEIGHT / height
    foot = min(ys)

    # Build triangles, one unique vertex per (position, normal, uv)
    out_v, out_i, seen = [], [], {}
    corner = 0
    face = []
    for pi in poly:
        end = pi < 0
        vi = pi if not end else ~pi
        ni = nidx[corner] if nidx else corner
        n = transform(mesh_to_world, normals_raw[ni * 3 : ni * 3 + 3], 0.0)
        n = normalize3(n)
        ui = uv_idx[corner]
        uv = (uv_raw[ui * 2], 1.0 - uv_raw[ui * 2 + 1])
        key = (vi, round(n[0], 3), round(n[1], 3), round(n[2], 3), round(uv[0], 4), round(uv[1], 4))
        if key not in seen:
            seen[key] = len(out_v)
            ws = sorted(weights.get(vi, []), key=lambda t: -t[1])[:4]
            tot = sum(w for _, w in ws) or 1.0
            ws = [(j, w / tot) for j, w in ws] + [(0, 0.0)] * (4 - len(ws))
            p = world_pos[vi]
            out_v.append({"p": [p[0] * uniform, (p[1] - foot) * uniform, p[2] * uniform], "n": n, "uv": uv, "w": ws})
        face.append(seen[key])
        corner += 1
        if end:
            for k in range(1, len(face) - 1):
                out_i += [face[0], face[k], face[k + 1]]
            face = []

    shift = translate([0.0, -foot * uniform, 0.0])

    def to_game_rt(m):
        return mul(shift, strip_scale(m, uniform))

    # Curves --------------------------------------------------------------------------
    per_stack = {}
    for cn, layer in node_layer.items():
        st = stacks.get(layer_stack.get(layer))
        if st is None or cn not in node_model:
            continue
        model, prop = node_model[cn]
        slot = per_stack.setdefault(st, {}).setdefault(model, {})
        slot[prop] = {}
    for cv, (cn, comp) in curve_node.items():
        if cn not in node_layer or cn not in node_model:
            continue
        st = stacks.get(layer_stack.get(node_layer[cn]))
        if st is None:
            continue
        model, prop = node_model[cn]
        per_stack[st][model][prop][comp[-1]] = curves[cv]

    def sample(curve, t, default):
        if curve is None:
            return default
        times, values = curve
        if t <= times[0]:
            return values[0]
        if t >= times[-1]:
            return values[-1]
        lo, hi = 0, len(times) - 1
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if times[mid] <= t:
                lo = mid
            else:
                hi = mid
        f = (t - times[lo]) / (times[hi] - times[lo])
        return values[lo] + (values[hi] - values[lo]) * f

    def clip_pose(stack, t):
        """Global rigid matrices for every joint at time t."""
        out = [None] * len(order)
        for j, bone in enumerate(order):
            m = models[bone]["props"]
            ch = stack.get(bone, {})
            comps = []
            for prop, dflt in (("Lcl Translation", [0, 0, 0]), ("Lcl Rotation", [0, 0, 0]), ("Lcl Scaling", [1, 1, 1])):
                base = m.get(prop, dflt)
                c = ch.get(prop, {})
                comps.append([sample(c.get(a), t, base[i]) for i, a in enumerate("XYZ")])
            l = local_matrix(comps, m.get("PreRotation", [0, 0, 0]), m.get("PostRotation", [0, 0, 0]))
            p = parent.get(bone)
            out[j] = mul(out[index[p]], l) if p in index else mul(root_matrix, l)
        return out

    # Rest pose / skeleton ------------------------------------------------------------
    rest_world = clip_pose({}, 0.0)
    rest_game = [to_game_rt(m) for m in rest_world]
    joints = []
    for j, bone in enumerate(order):
        p = parent.get(bone)
        pj = index[p] if p in index else -1
        bind = bind_globals.get(bone)
        bind_rt = to_game_rt(bind) if bind is not None else rest_game[j]
        loc = mul(inverse_rt(rest_game[pj]), rest_game[j]) if pj >= 0 else rest_game[j]
        joints.append(
            {
                "name": models[bone]["name"],
                "parent": pj,
                "invBind": [v for r in inverse_rt(bind_rt) for v in r],
                "t": [loc[0][3], loc[1][3], loc[2][3]],
                "q": quat_from(loc),
            }
        )

    hips = next(j for j, b in enumerate(joints) if b["name"] == "Hips")
    clips_out = []
    for name, looped in CLIPS.items():
        stack = per_stack.get(name)
        if not stack:
            print("MISSING CLIP", name, list(per_stack))
            continue
        tmax = 0.0
        for chans in stack.values():
            for prop in chans.values():
                for times, _ in prop.values():
                    tmax = max(tmax, times[-1])
        nframes = max(2, int(round(tmax * FPS)) + 1)
        frames = []
        for f in range(nframes):
            # The source clips face +Z while the bind pose faces +X; the game uses +X forward.
            g = [mul(FACE_FORWARD, to_game_rt(m)) for m in clip_pose(stack, f / FPS)]
            frame = []
            for j in range(len(order)):
                pj = joints[j]["parent"]
                l = mul(inverse_rt(g[pj]), g[j]) if pj >= 0 else g[j]
                t = [l[0][3], l[1][3], l[2][3]]
                if j == hips and name in ("Idle", "Walk", "Run", "Jump"):
                    # no root motion; the game moves the soldier
                    t[0], t[2] = joints[hips]["t"][0], joints[hips]["t"][2]
                q = quat_from(l)
                frame += [round(v, 5) for v in t + q]
            frames.append(frame)
        # keep quaternions on one hemisphere so simple nlerp blends stay short
        for f in range(1, nframes):
            for j in range(len(order)):
                a, b = frames[f - 1], frames[f]
                k = j * 7 + 3
                if sum(a[k + i] * b[k + i] for i in range(4)) < 0:
                    for i in range(4):
                        b[k + i] = -b[k + i]
        clips_out.append({"name": name, "fps": FPS, "looped": looped, "frames": frames})
        print("clip", name, "duration %.2f" % tmax, "frames", nframes)

    names = [j["name"] for j in joints]
    idx = lambda n: names.index(n)
    g = rest_game
    print("joints", names)
    print("head", [round(v, 3) for v in (g[idx("Head")][0][3], g[idx("Head")][1][3], g[idx("Head")][2][3])])
    print("toe R", [round(g[idx("RightToeBase")][r][3], 3) for r in range(3)], "foot R", [round(g[idx("RightFoot")][r][3], 3) for r in range(3)])
    print("hand L", [round(g[idx("LeftHand")][r][3], 3) for r in range(3)], "hand R", [round(g[idx("RightHand")][r][3], 3) for r in range(3)])
    print("verts", len(out_v), "tris", len(out_i) // 3, "uniform", uniform)

    out = {
        "joints": joints,
        "positions": [round(v, 5) for w in out_v for v in w["p"]],
        "normals": [round(v, 4) for w in out_v for v in w["n"]],
        "uvs": [round(v, 5) for w in out_v for v in w["uv"]],
        "jointIndices": [j for w in out_v for j, _ in w["w"]],
        "jointWeights": [round(x, 4) for w in out_v for _, x in w["w"]],
        "indices": out_i,
        "clips": clips_out,
    }
    # The clips are retargeted onto the MakeHuman soldiers by Tools/blender/build_soldiers.py.
    path = os.path.join(RAW, "quaternius_human.json")
    with open(path, "w") as f:
        json.dump(out, f, separators=(",", ":"))
    print("quaternius_human.json %.1f MB" % (os.path.getsize(path) / 1e6))


if __name__ == "__main__":
    convert_human()
