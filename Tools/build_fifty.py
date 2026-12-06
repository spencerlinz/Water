#!/usr/bin/env python3
"""Makes the .50 calibre anti-materiel rifle and its round.

    fifty_cal      a heavy bolt-action .50 BMG rifle: a long fluted barrel ending in a double-chamber muzzle brake with
                   two ports each side; a flat-sided receiver in flat dark earth with a rail along its top, the loading
                   port on its left and the bolt in it (its handle and big knob out to the left, its shroud behind), so
                   the off hand works the bolt and loads the rounds while the firing hand stays on the grip:
                   the bolt is a material of its own so the game can lift it and draw it back for each round; a fixed
                   box under the action, the trigger, its guard and a stippled pistol grip; a free-floated tube
                   handguard with slots down its sides and a rail on top, a bipod folded forward under the barrel; a
                   polymer stock with a raised cheek piece and a thick ribbed recoil pad; and a 5-25x56 scope on two
                   rings, with its turrets and a sunshade.
    fifty_round    the .50 BMG cartridge itself: a bottlenecked brass case, a copper bullet with a black tip.

Usage: python3 -I Tools/build_fifty.py <project root> [model ...]     (no models named: both)

Built with the framework of `Tools/build_launchers.py` and the helpers of `Tools/build_fal.py`. Metres. The bore runs
along +X (muzzle forward) at y = z = 0, +Y is up, the gun's left is -Z. The game's loader moves every model so that its
XZ middle is at the origin and its lowest point at y = 0, so the script ends by printing what the game needs in its
weapon space (the loader's move, less the grip): the grip, the muzzle, where the off hand goes, the scope's eyepiece,
the bolt's axis and its handle, and the loading port.

Original work, dedicated to the public domain (CC0). Needs numpy and Pillow.
"""
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
_spec = importlib.util.spec_from_file_location("fal", os.path.join(ROOT, "Tools", "build_fal.py"))
F = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(F)
L = F.L

lin, unit, box, taper, lathe, ring, polygon = L.lin, L.unit, L.box, L.taper, L.lathe, L.ring, L.polygon
loft, rrect_ring, strap, rod, disc = F.loft, F.rrect_ring, F.strap, F.rod, F.disc

L.MATS.update({
    #              albedo (sRGB)          rough  metal
    "cerakote":   (lin(124, 106, 80), 0.56, 0.0),   # flat dark earth over the steel: receiver, handguard, box
    "fde_poly":   (lin(116, 100, 76), 0.72, 0.0),   # the stock's polymer, the same earth
})
for k in ("cerakote", "fde_poly"):
    if k not in L.MAT_NAMES:
        L.MAT_NAMES.append(k)
L.PAINTED = L.PAINTED + ("cerakote",)
L.SCUFFS = L.SCUFFS + ("fde_poly",)

BOLT = {"part": "bolt"}
SY = 0.082            # the scope's axis over the bore
SIDE = -1.0           # the side the bolt handle and the loading port are on: the left (-Z), for the off hand
BOLT_Y, BOLT_Z = 0.009, SIDE * 0.0205   # the bolt body's axis, standing in the loading port
KNOB = (-0.072, -0.006, SIDE * 0.062)   # the middle of the bolt handle's knob
PORT = (-0.105, 0.045)  # the loading port, front to back along x: a round (138 mm) goes through it


def fifty_cal():
    m = L.Mesh()
    seam = -math.pi / 2

    # --- the barrel: a heavy shank at the receiver, fluted down its length, to the brake.
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.075, 0.0), (0.075, 0.021), (0.112, 0.021), (0.128, 0.018), (0.3, 0.0166), (0.792, 0.0146),
                                    (0.792, 0.0)],
          "barrel", 32, caps=False, phase=seam, seg_tags={4: {"flutes": True}})
    ring(m, 0.782, 0.796, 0.0146, 0.0178, "barrel", phase=seam)
    # --- the muzzle brake: a block with two big ports each side, the bore dark in its face.
    box(m, 0.796, 0.928, -0.021, 0.021, -0.028, 0.028, "parkerized", bevel=0.0065)
    for x0, x1 in ((0.814, 0.85), (0.866, 0.904)):
        for zs in (-1, 1):
            box(m, x0, x1, -0.0145, 0.0145, min(zs * 0.0279, zs * 0.0285), max(zs * 0.0279, zs * 0.0285), "dark", bevel=0.0)
        box(m, x0 + 0.004, x1 - 0.004, 0.0209, 0.0214, -0.006, 0.006, "dark", bevel=0.0)
    polygon(m, [np.array([0.9282, math.sin(t) * 0.0085, math.cos(t) * 0.0085]) for t in np.linspace(0, 2 * np.pi, 21)[:-1]],
            "dark", (1, 0, 0), "cap")

    # --- the receiver: a flat-sided block, a rail along the top, the loading port on the left; the markings below it.
    box(m, -0.215, 0.09, -0.03, 0.028, -0.026, 0.026, "cerakote", bevel=0.0042,
        face_tags={"-z": {"stencil": [{"text": ".50 BMG", "at": (-0.13, -0.017, -0.026), "h": 0.0062, "colour": "dark"},
                                      {"text": "AM-50", "at": (0.02, -0.017, -0.026), "h": 0.0062, "colour": "dark"}]},
                   "+z": {"screws": True}})
    box(m, -0.228, 0.205, 0.028, 0.0365, -0.0105, 0.0105, "anodized", bevel=0.0012, tags={"railslots": True})
    # The port: a dark opening, the bolt showing in it, and its rim.
    zs = sorted((SIDE * 0.0258, SIDE * 0.0263))
    box(m, PORT[0], PORT[1], -0.0035, 0.0235, zs[0], zs[1], "dark", bevel=0.0)
    zs = sorted((SIDE * 0.024, SIDE * 0.0265))
    box(m, PORT[0] - 0.003, PORT[1] + 0.003, 0.0235, 0.0262, zs[0], zs[1], "cerakote", bevel=0.0006)
    # The safety behind the port, and the bolt stop on the other side.
    zs = sorted((SIDE * 0.0292, SIDE * 0.026))
    box(m, -0.19, -0.172, -0.012, -0.002, zs[0], zs[1], "steel", bevel=0.0009)
    disc(m, (-0.05, 0.012, -SIDE * 0.026), (0, 0, -SIDE), 0.0055, 0.0025, "steel", 16, bevel=0.0008)
    # The fixed box under the action, and its latch.
    box(m, -0.085, 0.055, -0.062, -0.0295, -0.0215, 0.0215, "cerakote", bevel=0.003)
    box(m, 0.055, 0.063, -0.054, -0.036, -0.007, 0.007, "steel", bevel=0.0012)

    # --- the bolt: its body in the port, the shroud behind the receiver, the handle out to the side with its knob.
    first = len(m.charts)
    lathe(m, (PORT[0] + 0.004, BOLT_Y, BOLT_Z), (1, 0, 0), [(0, 0.0), (0, 0.0085), (PORT[1] - PORT[0] - 0.008, 0.0085),
                                                          (PORT[1] - PORT[0] - 0.008, 0.0)], "steel", 20)
    lathe(m, (-0.248, 0.004, 0), (1, 0, 0), [(0, 0.0), (0, 0.012), (0.004, 0.0155), (0.034, 0.0155), (0.034, 0.0)], "steel", 24)
    h0 = np.array([-0.06, BOLT_Y, SIDE * 0.024])
    h1 = np.array(KNOB)
    rod(m, h0, h1, 0.0048, "steel", 14)
    lathe(m, h1, unit(h1 - h0), [(-0.004, 0.0), (-0.004, 0.006), (0.0, 0.0105), (0.012, 0.0122), (0.022, 0.0098), (0.026, 0.0)],
          "polymer", 20, tags={"stipple": True})
    for ch in m.charts[first:]:
        ch.tags["part"] = "bolt"

    # --- the trigger, its guard, and the pistol grip.
    strap(m, [(-0.098, -0.0295), (-0.098, -0.046), (-0.1005, -0.054), (-0.107, -0.0595), (-0.116, -0.061), (-0.146, -0.061),
              (-0.157, -0.0595), (-0.165, -0.054), (-0.171, -0.046)], 0.0062, 0.0019, "anodized")
    taper(m, "y", -0.049, -0.0295, (-0.126, -0.121, -0.0034, 0.0034), (-0.119, -0.112, -0.0034, 0.0034), "steel", bevel=0.0012)
    lean = math.radians(18)
    gax = np.array([-math.sin(lean), -math.cos(lean), 0.0])
    gfw = np.array([math.cos(lean), -math.sin(lean), 0.0])
    top_c = np.array([-0.186, -0.0295, 0.0])
    glen = 0.104
    grings = []
    for k in range(10):
        t = k / 9
        c = top_c + gax * (glen * t)
        front = 0.021 - 0.001 * t
        back = 0.025 + 0.006 * math.sin(math.pi * min(t * 1.15, 1.0)) - 0.0015 * t
        half = 0.0155 + 0.0018 * math.sin(math.pi * t)
        grings.append(rrect_ring(c, gfw, (0, 0, 1), -back, front, half, 0.011, 0.013, n=6))
    loft(m, grings, "polymer", tags={"role": "grip", "stipple": True}, edge_axes=(gfw, (0, 0, 1)))

    # --- the stock: polymer from the receiver's back, the comb straight on with the bore, dropping under to the toe.
    sx0, sx1 = -0.212, -0.598
    st = []
    for k in range(16):
        t = k / 15
        x = sx0 + (sx1 - sx0) * t
        top = 0.026 - 0.004 * t
        bot = -0.03 - 0.094 * (t ** 1.3)
        hw = 0.0215 + 0.003 * t
        st.append(rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), bot, top, hw, 0.009 + 0.004 * t, 0.007 + 0.006 * t, n=6))
    loft(m, st, "fde_poly", tags={}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(True, False))
    # The raised cheek piece and its two knobs, on the left.
    box(m, -0.482, -0.302, 0.022, 0.05, -0.0175, 0.0175, "fde_poly", bevel=0.0065)
    for x in (-0.44, -0.344):
        disc(m, (x, 0.012, -0.0215), (0, 0, -1), 0.0058, 0.004, "steel", 16, bevel=0.001)
    # The recoil pad: thick ribbed rubber.
    end = st[-1]
    pad = [rrect_ring((sx1 + d, 0, 0), (0, 1, 0), (0, 0, 1), -0.128, 0.0245, 0.026, 0.013, 0.013, n=6) for d in (0.0, -0.03)]
    loft(m, [end] + pad, "rubber", tags={"ribs": True}, edge_axes=((0, 1, 0), (0, 0, 1)), caps=(False, True))

    # --- the handguard: a free-floated tube, slots down its sides and under it, a rail on top; the barrel through it.
    hg = [rrect_ring((x, 0, 0), (0, 1, 0), (0, 0, 1), -0.032, 0.026, 0.0275, 0.012, 0.012, n=6) for x in np.linspace(0.088, 0.445, 8)]
    loft(m, hg, "cerakote", tags={"hg_slots": True}, edge_axes=((0, 1, 0), (0, 0, 1)))
    box(m, 0.205, 0.43, 0.026, 0.0345, -0.0105, 0.0105, "anodized", bevel=0.0012, tags={"railslots": True})
    # The bipod, folded forward: its hinge under the handguard's front, the legs along under the barrel, rubber feet.
    box(m, 0.405, 0.445, -0.046, -0.031, -0.019, 0.019, "anodized", bevel=0.003)
    for zs in (-1, 1):
        a = np.array([0.43, -0.041, zs * 0.0125])
        b = np.array([0.70, -0.028, zs * 0.0125])
        rod(m, a, b, 0.0056, "anodized", 12)
        lathe(m, b, unit(b - a), [(0, 0.0), (0, 0.0072), (0.022, 0.0072), (0.028, 0.0045), (0.028, 0.0)], "rubber", 14)

    # --- the scope: two rings on the rail, the tube from the eyepiece to the objective bell under its sunshade.
    tube_r = 0.017
    for x0 in (-0.115, 0.03):
        box(m, x0, x0 + 0.024, 0.0365, SY - tube_r * 0.5, -0.0115, 0.0115, "anodized", bevel=0.0018)
        ring(m, x0, x0 + 0.024, tube_r, tube_r + 0.0042, "anodized", sides=32, p0=(0, SY, 0), phase=seam)
        box(m, x0 + 0.005, x0 + 0.019, SY - 0.003, SY + 0.003, tube_r + 0.003, tube_r + 0.0075, "steel", bevel=0.0009)
    prof = [(-0.272, 0.0195), (-0.27, 0.0222), (-0.264, 0.0232), (-0.222, 0.0226), (-0.214, 0.0196), (-0.19, 0.0186), (-0.178, tube_r),
            (0.062, tube_r), (0.104, 0.0288), (0.118, 0.0296), (0.2, 0.0296), (0.204, 0.0278), (0.204, 0.0252), (0.17, 0.0252), (0.17, 0.0)]
    mats = ["anodblack"] * 12 + ["dark", "lens"]
    lathe(m, (0, SY, 0), (1, 0, 0), prof, mats, 40, caps=False, phase=seam,
          seg_tags={2: {"ribs": True}, 5: {"ribs": True},
                    7: {"stencil": [{"text": "5-25X56", "theta": math.pi, "t": -0.12, "h": 0.0062, "colour": "light"}]}})
    lathe(m, (-0.272, SY, 0), (1, 0, 0), [(0, 0.0195), (0.026, 0.0195)], "dark", 24, inside=True, caps=False)
    polygon(m, [np.array([-0.246, SY + math.sin(t) * 0.0195, math.cos(t) * 0.0195]) for t in np.linspace(0, 2 * np.pi, 25)[:-1]],
            "lens", (-1, 0, 0), "cap", {"role": "eyepiece"})
    # The turret housing: elevation on top, windage on the right, parallax on the left.
    box(m, -0.068, -0.012, SY - 0.0165, SY + 0.0175, -0.0185, 0.0185, "anodblack", bevel=0.0055)
    lathe(m, (-0.04, SY + 0.0175, 0), (0, 1, 0), [(0, 0.012), (0.003, 0.012), (0.003, 0.0145), (0.02, 0.0145), (0.023, 0.0125), (0.023, 0.0)],
          ["anodblack"] * 5, 30, seg_tags={2: {"ribs_v": True}})
    lathe(m, (-0.04, SY, 0.0185), (0, 0, 1), [(0, 0.0105), (0.003, 0.0105), (0.003, 0.0125), (0.016, 0.0125), (0.018, 0.011), (0.018, 0.0)],
          ["anodblack"] * 5, 28, seg_tags={2: {"ribs_v": True}})
    lathe(m, (-0.04, SY, -0.0185), (0, 0, -1), [(0, 0.0115), (0.003, 0.0115), (0.003, 0.0132), (0.013, 0.0132), (0.015, 0.0118), (0.015, 0.0)],
          ["anodblack"] * 5, 28, seg_tags={2: {"ribs_v": True}})
    return m


def fifty_round():
    m = L.Mesh()
    seam = -math.pi / 2
    # Along +X from the base: the rim, the extractor groove, the body tapering to the shoulder, the neck, the bullet.
    prof = [(0.0, 0.0), (0.0, 0.0102), (0.0026, 0.0102), (0.0032, 0.0086), (0.0058, 0.0086), (0.0064, 0.0101), (0.0742, 0.0093),
            (0.0832, 0.0074), (0.0995, 0.0074), (0.104, 0.0071), (0.121, 0.0058), (0.131, 0.0038), (0.1355, 0.0022), (0.138, 0.0)]
    mats = ["brass"] * 8 + ["copper"] * 2 + ["dark", "dark", "dark"]
    lathe(m, (0, 0, 0), (1, 0, 0), prof, mats, 24, caps=False, phase=seam)
    # The primer, in the base.
    polygon(m, [np.array([-0.0002, math.sin(t) * 0.0037, math.cos(t) * 0.0037]) for t in np.linspace(0, 2 * np.pi, 17)[:-1]],
            "copper", (-1, 0, 0), "cap")
    return m


def finish(mesh, maps, col, rough, metal, seed):
    """The barrel's flutes; the rest is the framework's and the FAL's paint (the turrets' knurling, `ribs_v`, is the FAL's)."""
    cid, pos, nrm, loc = maps
    covered = cid >= 0
    rows, cols_ = np.nonzero(covered)
    C = cid[covered]
    P = pos[covered].astype(np.float64)
    c3 = col[rows, cols_].astype(np.float64)
    r1 = rough[rows, cols_].astype(np.float64)
    order = np.argsort(C, kind="stable")
    starts = np.concatenate([[0], np.cumsum(np.bincount(C, minlength=len(mesh.charts)))])
    for k, ch in enumerate(mesh.charts):
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        p = P[idx]
        if ch.tags.get("hg_slots"):
            # Long rounded slots down each side of the handguard, two rows, and one row under it.
            n = nrm[covered][idx]
            side = np.abs(n[:, 2]) > 0.7
            under = n[:, 1] < -0.7
            xc = np.clip(np.round((p[:, 0] - 0.13) / 0.045), 0, 6) * 0.045 + 0.13
            dx = np.abs(p[:, 0] - xc) - 0.012
            hole = np.zeros(len(idx), bool)
            for yc in (-0.014, 0.008):
                hole |= side & (np.hypot(np.maximum(dx, 0), p[:, 1] - yc) < 0.0042)
            hole |= under & (np.hypot(np.maximum(dx, 0), p[:, 2]) < 0.0042)
            c3[idx[hole]] = lin(8, 8, 8)
            r1[idx[hole]] = 0.95
        if ch.tags.get("flutes") and ch.band is not None:
            # Six flutes cut along the barrel, stopping short of each end: a shallow channel, darker and smoother.
            rel = p - ch.band["p0"]
            t = rel @ ch.band["ax"]
            ang = np.arctan2(rel @ ch.band["b"], rel @ ch.band["a"])
            k6 = np.round(ang / (np.pi / 3)) * (np.pi / 3)
            d = np.abs(ang - k6) * np.hypot(rel @ ch.band["a"], rel @ ch.band["b"])
            inside = (t > 0.34) & (t < 0.74)
            flute = inside & (d < 0.0042)
            c3[idx[flute]] *= 0.62
            r1[idx[flute]] = np.clip(r1[idx[flute]] - 0.1, 0.05, 1)
            lip = inside & (d >= 0.0042) & (d < 0.0052)
            c3[idx[lip]] *= 1.25
    col = col.copy()
    rough = rough.copy()
    col[rows, cols_] = c3
    rough[rows, cols_] = np.clip(r1, 0.03, 1)
    return col, rough, metal


def write(name, mesh, size, seed, part=None, wear_amount=1.0):
    """As `build_fal.write`, the charts tagged `part` (the bolt) its own second material."""
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = L.layout(mesh, size)
    maps = L.raster_uv(mesh, size)
    col, rough, metal, ao, covered = L.paint(mesh, size, dens, maps, seed, wear_amount)
    col, rough, metal, ao = F.finish(mesh, size, dens, maps, col, rough, metal, ao, seed)
    col, rough, metal = finish(mesh, maps, col, rough, metal, seed)
    col, rough, metal, ao = L.dilate([col, rough, metal, ao], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)

    parts = [[k for k, ch in enumerate(mesh.charts) if part is None or ch.tags.get("part") != part],
             [k for k, ch in enumerate(mesh.charts) if part is not None and ch.tags.get("part") == part]]
    parts = [p for p in parts if p]
    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idxs = [np.concatenate([mesh.charts[k].tris + offsets[k] for k in pt]).astype(np.uint32).reshape(-1) for pt in parts]
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + b"".join(i.tobytes() for i in idxs)
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes] + [i.nbytes for i in idxs]
    mat_names = [name] + ([name + "_" + part] if part else [])
    g = {
        "asset": {"version": "2.0", "generator": "Slipstream build_fifty.py", "copyright": "CC0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3 + k, "material": k}
                                   for k in range(len(parts))]}],
        "materials": [{"name": mn, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                            "metallicFactor": 1.0, "roughnessFactor": 1.0}} for mn in mat_names[:len(parts)]],
        "textures": [{"source": 0}, {"source": 1}],
        "images": [{"uri": name + "_albedo.jpg"}, {"uri": name + "_orm.jpg"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
        ] + [{"bufferView": 3 + k, "componentType": 5125, "count": len(i), "type": "SCALAR"} for k, i in enumerate(idxs)],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(len(sizes))],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    }
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    shift = np.array([-(lo[0] + hi[0]) * half, -lo[1], -(lo[2] + hi[2]) * half], np.float32)
    print("%-14s %6d triangles, %4.0f x %4.0f x %4.0f mm, %d px atlas at %.0f texels/m" %
          (name, sum(len(i) for i in idxs) // 3, *((hi - lo) * 1000), size, dens), flush=True)
    return {"shift": shift.astype(np.float64), "lo": lo, "hi": hi}


def fmt(v):
    return "float3(%s)" % ", ".join("%.4f" % (x + 0.0) for x in v)


def main():
    only = set(sys.argv[2:])
    if not only or "fifty_cal" in only:
        mesh = fifty_cal()
        out = write("fifty_cal", mesh, 2048, 53, part="bolt")
        s = out["shift"]
        g = F.chart_points(mesh, lambda ch: ch.tags.get("role") == "grip")
        grip = (g.min(0) + g.max(0)) / 2
        grip[2] = 0.0
        grip_ms = grip + s
        ws = lambda q: np.asarray(q, dtype=np.float64) + s - grip_ms
        print("    gripOffset  %s   (model space; the grip leans back 18 degrees)" % fmt(grip_ms))
        print("    muzzle      %s" % fmt(ws((0.928, 0, 0))))
        print("    bore        y %.4f in weapon space" % ws((0, 0, 0))[1])
        for x in (0.24, 0.28, 0.32):
            print("    handguard at x %.3f: ws x %.4f, bottom y %.4f, top y %.4f" % (x, ws((x, 0, 0))[0], ws((0, -0.032, 0))[1], ws((0, 0.026, 0))[1]))
        print("    eyepiece    %s (the scope's rear lens)" % fmt(ws((-0.272, SY, 0))))
        print("    scope axis  y %.4f" % ws((0, SY, 0))[1])
        print("    bolt axis   %s; handle knob %s" % (fmt(ws((0, BOLT_Y, BOLT_Z))), fmt(ws(KNOB))))
        print("    port        %s .. %s (middle %s)" % (fmt(ws((PORT[0], -0.0035, SIDE * 0.026))), fmt(ws((PORT[1], 0.0235, SIDE * 0.026))),
                                                     fmt(ws(((PORT[0] + PORT[1]) / 2, 0.01, SIDE * 0.026)))))
        print("    butt end    x %.4f" % ws((-0.628, 0, 0))[0])
        print("    bounds      %s .. %s (model space)" % (fmt(out["lo"] + s), fmt(out["hi"] + s)))
    if not only or "fifty_round" in only:
        mesh = fifty_round()
        out = write("fifty_round", mesh, 512, 59)
        s = out["shift"]
        print("    round       model origin shift %s; length 0.138, base at model x %.4f" % (fmt(s), s[0]))


if __name__ == "__main__":
    main()
