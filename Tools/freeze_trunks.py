"""Keeps what the big maps' trees are to bump into and to shoot, apart from how they look.

`Slipstream/Game/TreeTrunks.swift` reads each tree's trunk from the triangles of a model. So that the pictures can be made
better without moving a trunk by a finger's width, this writes the low part (what stands below LIMIT metres) of every tree model
as it was, triangle for triangle and in the same order, to Assets/vegetation/collision/, and names it in the manifests as the
variant's "collision". Run once, before the models were grown anew (December 2026); a variant that has its file already keeps it.

Usage: python3 -I Tools/freeze_trunks.py <project root>     Original work, CC0.
"""
import json
import os
import sys

import numpy as np

ROOT = os.path.abspath(sys.argv[1])
VEG = os.path.join(ROOT, "Assets", "vegetation")
OUT = os.path.join(VEG, "collision")
LIMIT = 8.0


def accessor(j, blob, i, fmt, n):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    off = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(blob, fmt, a["count"] * n, off).reshape(a["count"], n)


def freeze(rel, name):
    src = os.path.join(VEG, rel)
    j = json.load(open(src))
    blob = open(os.path.join(os.path.dirname(src), j["buffers"][0]["uri"]), "rb").read()
    out = bytearray()
    views, accs, prims, mats = [], [], [], []

    def push(arr, target, comp, typ):
        views.append({"buffer": 0, "byteOffset": len(out), "byteLength": arr.nbytes, "target": target})
        out.extend(arr.tobytes())
        accs.append({"bufferView": len(views) - 1, "componentType": comp, "count": len(arr), "type": typ})
        return len(accs) - 1

    has_wood = any(m.get("extras", {}).get("kind", "bark") != "leaf" for m in j["materials"])
    for p in j["meshes"][0]["primitives"]:
        m = j["materials"][p["material"]]
        kind = m.get("extras", {}).get("kind", "bark")
        if has_wood and kind == "leaf":
            continue
        P = accessor(j, blob, p["attributes"]["POSITION"], "<f4", 3)
        I = accessor(j, blob, p["indices"], "<u4", 1).reshape(-1, 3)
        I = I[P[I][..., 1].min(1) < LIMIT]
        if not len(I):
            continue
        used, inv = np.unique(I, return_inverse=True)
        mats.append({"name": m["name"], "extras": {"kind": kind}})
        prims.append({"attributes": {"POSITION": push(P[used].astype("<f4"), 34962, 5126, "VEC3")},
                      "indices": push(inv.reshape(-1, 1).astype("<u4"), 34963, 5125, "SCALAR"), "material": len(mats) - 1})
    os.makedirs(OUT, exist_ok=True)
    doc = {"asset": {"version": "2.0", "generator": "Slipstream vegetation tools"}, "scene": 0, "scenes": [{"nodes": [0]}],
           "nodes": [{"mesh": 0, "name": name}], "meshes": [{"primitives": prims}], "materials": mats,
           "buffers": [{"byteLength": len(out), "uri": name + ".bin"}], "bufferViews": views, "accessors": accs}
    open(os.path.join(OUT, name + ".bin"), "wb").write(out)
    json.dump(doc, open(os.path.join(OUT, name + ".gltf"), "w"), indent=1)
    print(f"  {name}: {sum(accs[p['indices']]['count'] for p in prims) // 3} triangles, {len(out) // 1024} KB")
    return f"collision/{name}.gltf"


for manifest in ("trees.json", "scans.json"):
    path = os.path.join(VEG, manifest)
    doc = json.load(open(path))
    for species, e in doc["species"].items():
        for v in e["variants"]:
            if "collision" not in v:
                v["collision"] = freeze(v["lod0"], v["name"])
    json.dump(doc, open(path, "w"), indent=1)
