#!/usr/bin/env python3
"""Lifts the faces in a model that lie exactly on another piece's, which flicker as the view moves (z-fighting).

A piece is a run of triangles joined by shared corners. Where a face of one piece lies in the same plane as a face of
another, facing the same way and overlapping it (the MP5's end cap and the piece under it share their back face to the
last digit), neither is in front: the depth test picks between them pixel by pixel, differently each frame. The
smaller of the two pieces is moved out along that face's normal by `LIFT` (a third of a millimetre: nothing to see,
and far more than the first-person view's depth can tell apart), so it is plainly in front.

    Tools/separate_coplanar.py mp5_smg [more models...]       fix them in place (positions in the .bin rewritten)
    Tools/separate_coplanar.py --check mp5_smg ak_rifle ...    only report what would move

Runs on the models' own files under Assets/models/<name>/; their finishes (skins) are only pictures, so they follow.
"""
import json, os, struct, sys
from collections import defaultdict

import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Assets", "models")
LIFT = 0.0003          # metres a piece is moved out
SAME_PLANE = 0.0002    # faces this close are one plane
SAME_WAY = 0.9995      # normals this alike face the same way
MIN_PAIRS = 2          # this many overlapping faces before a piece is moved (a single sliver is noise)


def load(name):
    d = os.path.join(ROOT, name)
    path = os.path.join(d, name + ".gltf")
    g = json.load(open(path))
    binpath = os.path.join(d, g["buffers"][0]["uri"])
    blob = bytearray(open(binpath, "rb").read())
    return g, path, binpath, blob


def accessor(g, blob, i):
    a = g["accessors"][i]
    bv = g["bufferViews"][a["bufferView"]]
    n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    fmt, size = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2), 5121: ("B", 1)}[a["componentType"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", size * n)
    return off, stride, n, fmt, size, a["count"]


def read_positions(g, blob, i):
    off, stride, n, fmt, size, count = accessor(g, blob, i)
    return np.array([struct.unpack_from("<" + fmt * n, blob, off + k * stride) for k in range(count)], dtype=np.float64)


def write_positions(g, blob, i, pos):
    off, stride, n, fmt, size, count = accessor(g, blob, i)
    for k in range(count):
        struct.pack_into("<fff", blob, off + k * stride, *pos[k])


def read_indices(g, blob, i):
    off, stride, n, fmt, size, count = accessor(g, blob, i)
    return np.array([struct.unpack_from("<" + fmt, blob, off + k * stride)[0] for k in range(count)], dtype=np.int64)


def primitives(g):
    """Each primitive of each mesh a node draws (positions accessor, indices accessor), once each."""
    seen = set()
    for n in g.get("nodes", []):
        if "mesh" not in n:
            continue
        for p in g["meshes"][n["mesh"]]["primitives"]:
            key = (p["attributes"]["POSITION"], p.get("indices"))
            if key in seen:
                continue
            seen.add(key)
            yield key


def fix(name, check):
    g, path, binpath, blob = load(name)
    report = []
    moved_total = 0
    for pos_i, idx_i in primitives(g):
        P = read_positions(g, blob, pos_i)
        I = read_indices(g, blob, idx_i).reshape(-1, 3) if idx_i is not None else np.arange(len(P)).reshape(-1, 3)
        # Pieces: corners at one place are one corner.
        weld = {}
        corner = np.empty(len(P), dtype=np.int64)
        for k, p in enumerate(P):
            q = tuple(np.round(p * 1e5).astype(np.int64))
            corner[k] = weld.setdefault(q, len(weld))
        parent = list(range(len(weld)))

        def find(a):
            while parent[a] != a:
                parent[a] = parent[parent[a]]
                a = parent[a]
            return a
        for t in I:
            a = find(corner[t[0]])
            for v in t[1:]:
                b = find(corner[v])
                if a != b:
                    parent[b] = a
        piece = np.array([find(corner[t[0]]) for t in I])
        A = P[I[:, 0]]; B = P[I[:, 1]]; C = P[I[:, 2]]
        N = np.cross(B - A, C - A)
        area = np.linalg.norm(N, axis=1)
        good = area > 1e-10
        N[good] /= area[good, None]
        D = np.einsum("ij,ij->i", N, A)
        lo = np.minimum(np.minimum(A, B), C); hi = np.maximum(np.maximum(A, B), C)
        cells = defaultdict(list)
        cell = 0.02
        for t in np.where(good)[0]:
            for x in range(int(lo[t][0] // cell), int(hi[t][0] // cell) + 1):
                for y in range(int(lo[t][1] // cell), int(hi[t][1] // cell) + 1):
                    for z in range(int(lo[t][2] // cell), int(hi[t][2] // cell) + 1):
                        cells[(x, y, z)].append(t)
        pairs = defaultdict(lambda: defaultdict(int))   # (small, big) -> normal key -> count
        normals = {}
        checked = set()
        for ts in cells.values():
            for ii, s in enumerate(ts):
                for t in ts[ii + 1:]:
                    if piece[s] == piece[t] or (s, t) in checked:
                        continue
                    checked.add((s, t))
                    if np.dot(N[s], N[t]) < SAME_WAY or abs(D[s] - D[t]) > SAME_PLANE:
                        continue
                    if np.any(hi[s] < lo[t] - 1e-5) or np.any(hi[t] < lo[s] - 1e-5):
                        continue
                    ps, pt = piece[s], piece[t]
                    ns, nt = (piece == ps).sum(), (piece == pt).sum()
                    small, big, face = (ps, pt, s) if ns < nt or (ns == nt and ps < pt) else (pt, ps, t)
                    key = tuple(np.round(N[face], 2))
                    pairs[(small, big)][key] += 1
                    normals[key] = N[face]
        # Each small piece's ways out: a face it shares on one side only, it is moved out that way; faces shared on both
        # sides of it (a piece as wide as the one it sits in), it is puffed out both ways along that axis.
        ways_of = defaultdict(set)
        for (small, big), ways in pairs.items():
            for key, count in ways.items():
                if count < MIN_PAIRS:
                    continue
                ways_of[small].add(key)
                cpos = P[I[piece == small].ravel()].mean(0)
                report.append(f"  piece of {(piece == small).sum()} faces at {np.round(cpos, 3)} on one of {(piece == big).sum()}: "
                              f"{count} faces shared, facing {tuple(float(x) for x in key)}")
        if ways_of and not check:
            for small, keys in ways_of.items():
                verts = np.unique(I[piece == small].ravel())
                middle = P[verts].mean(0)
                shift = np.zeros((len(verts), 3))
                done = set()
                for key in keys:
                    n = normals[key]
                    back = tuple(np.round(-n, 2))
                    if key in done:
                        continue
                    if back in keys:
                        # Both sides: each corner out from the middle along this axis.
                        side = np.sign((P[verts] - middle) @ n)
                        shift += side[:, None] * n[None, :] * LIFT
                        done.update([key, back])
                    else:
                        shift += n[None, :] * LIFT
                        done.add(key)
                P[verts] += shift
                moved_total += len(verts)
            write_positions(g, blob, pos_i, P)
    print(f"{name}: {len(report)} shared faces to part" + (" (checked only)" if check else f", {moved_total} corners moved"))
    for line in report:
        print(line)
    if not check and moved_total:
        open(binpath, "wb").write(blob)


if __name__ == "__main__":
    args = sys.argv[1:]
    check = "--check" in args
    for name in [a for a in args if not a.startswith("--")]:
        fix(name, check)
