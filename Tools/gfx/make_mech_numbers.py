#!/usr/bin/env python3
"""Takes the blocky numbers and names out of the mechs' own pictures, and says where the sharp ones go instead.

    /opt/homebrew/bin/python3.14 -I Tools/gfx/make_mech_numbers.py <project root>

The part builders (Tools/build_mech*.py) letter the hulls in a five by seven font, a texel or three to a dot. This looks at
each such face square on, finds the lettering, paints it out of the part's colour picture from what is round it, and writes
`Shaders/Gfx/MechNumbers.msl`: where each stood, its slope and its size, for `mechNumbers` (Mech.msl) to stencil in from
`mech_decals.png` (its green, `MARKS` in make_mech_textures.py). Run it again after a part with a number on it is rebuilt; on
one that is already clean it changes nothing, and keeps the place it is told here. Needs numpy and Pillow. Original work.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(sys.argv[1])
MODELS = os.path.join(ROOT, "Assets", "models")
# The text, where its middle is in the part as built, which way its face looks, and how high its letters are (the part's own
# metres: a third of the mech's).
X, Z = (1, 0, 0), (0, 0, -1)
def m(v): return (-v[0], v[1], v[2])
MARKS = {
    "mech_torso": [("27", (1.12, 0.98, 0.6), X, 0.26), ("27", (-1.12, 0.98, 0.6), m(X), 0.26), ("27", (-0.5, 0.97, -0.96), Z, 0.20)],
    "mech_mk_torso_1": [("27", (-0.461, 0.975, None), Z, 0.20)],
    "mech_mk_torso_3": [("27", (-0.431, 0.803, None), Z, 0.20)],
    "mech_mk_torso_4": [("27", (-0.435, 0.807, None), Z, 0.20)],
    "mech_mk_pauldron_r_1": [("27", (None, -0.045, -0.03), (0.97, 0.24, 0), 0.20)],
    "anvil_hull": [("ANVIL", (0.95, 0.62, 0.5), X, 0.13), ("ANVIL", (-0.95, 0.62, 0.5), m(X), 0.13),
                   ("09", (0.95, 0.47, 0.5), X, 0.09), ("09", (-0.95, 0.47, 0.5), m(X), 0.09)],
    "anvil_pod": [("09", (None, 0.45, 0.08), X, 0.16), ("09", (None, 0.45, 0.08), m(X), 0.16),
                  ("DANGER", (None, 0.74, 0.08), X, 0.06), ("DANGER", (None, 0.74, 0.08), m(X), 0.06)],
    "anvil_thigh": [("A1", (0, -0.27, -0.31), Z, 0.10)],
    "anvil_mk_pod_2l": [("09", (None, 0.5, 0.0), m(X), 0.20)],
    "anvil_mk_pod_2r": [("09", (None, 0.5, 0.0), X, 0.20)],
}
# In the sheet: the middle of each, of the whole picture; and what share of its row's height counts as the height asked for (so
# that each is as big on its plate as the old lettering was: the sheet's strokes are heavier and its names set wider).
SHEET = {"27": (0.25, 0.125), "09": (0.75, 0.125), "A1": (0.25, 0.375), "ANVIL": (0.5, 0.625), "DANGER": (0.5, 0.875)}
CAP = {"27": 0.92, "09": 0.92, "A1": 0.92, "ANVIL": 1.14, "DANGER": 0.96}
WIDE = {"27": 1.7, "09": 1.7, "A1": 1.7, "ANVIL": 3.6, "DANGER": 4.4}      # of its height, about, as it was


def load(name):
    g = json.load(open(f"{MODELS}/{name}/{name}.gltf"))
    b = open(f"{MODELS}/{name}/{name}.bin", "rb").read()

    def acc(i):
        a = g["accessors"][i]
        v = g["bufferViews"][a["bufferView"]]
        t = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
        c = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[a["type"]]
        return np.frombuffer(b, t, a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, c)
    p = g["meshes"][0]["primitives"][0]
    tex = g["materials"][p.get("material", 0)]["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    return (acc(p["attributes"]["POSITION"]).astype(float), acc(p["attributes"]["TEXCOORD_0"]).astype(float),
            acc(p["indices"]).reshape(-1, 3).astype(int), f"{MODELS}/{name}/{g['images'][g['textures'][tex]['source']]['uri']}")


def unit(v):
    return v / np.linalg.norm(v)


def square_on(P, U, I, out, mid, half, s):
    """The window `half` either side of `mid` seen along `out`: depth and texture place at each pixel, `s` of them a metre."""
    up = unit(np.array([0, 1.0, 0]) - out * out[1])
    right = np.cross(up, out)
    a, b, z = P @ right, P @ up, P @ out
    ca = mid[0] * right[0] + mid[1] * right[1] + mid[2] * right[2]
    cb = mid @ up
    W, H = int(half[0] * 2 * s), int(half[1] * 2 * s)
    D, T = np.full((H, W), -1e9), np.zeros((H, W, 2))
    for t in I:
        x, y = (a[t] - ca) * s + W / 2 - 0.5, (cb - b[t]) * s + H / 2 - 0.5
        x0, x1 = int(max(np.floor(x.min()), 0)), int(min(np.ceil(x.max()), W - 1))
        y0, y1 = int(max(np.floor(y.min()), 0)), int(min(np.ceil(y.max()), H - 1))
        d = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
        if abs(d) < 1e-9 or x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        w1 = ((gx - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (gy - y[0])) / d
        w2 = ((x[1] - x[0]) * (gy - y[0]) - (gx - x[0]) * (y[1] - y[0])) / d
        w0 = 1 - w1 - w2
        zz = w0 * z[t[0]] + w1 * z[t[1]] + w2 * z[t[2]]
        k = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6) & (zz > D[y0:y1 + 1, x0:x1 + 1])
        D[y0:y1 + 1, x0:x1 + 1][k] = zz[k]
        T[y0:y1 + 1, x0:x1 + 1][k] = (w0[..., None] * U[t[0]] + w1[..., None] * U[t[1]] + w2[..., None] * U[t[2]])[k]
    return D, T, right, up, ca, cb


def grow(k, n):
    for _ in range(n):
        g = k.copy()
        g[1:] |= k[:-1]; g[:-1] |= k[1:]; g[:, 1:] |= k[:, :-1]; g[:, :-1] |= k[:, 1:]
        k = g
    return k


rows, index = [], {}
for name, marks in MARKS.items():
    P, U, I, file = load(name)
    lo, hi = P.min(0), P.max(0)
    base = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])     # (the loader's own: Assets.swift)
    im = Image.open(file).convert("RGB")
    px = np.asarray(im).astype(float).copy()
    hT, wT = px.shape[:2]
    index[name] = (len(rows), len(marks))
    changed = 0
    for text, at, out, high in marks:
        out = unit(np.array(out, float))
        mid = np.array([0.0 if v is None else v for v in at])
        half = np.array([high * WIDE[text] * 0.5 + high * 0.30, high * 0.80])
        s = (900 if high > 0.12 else 1800) * (2 if wT > 1024 and high > 0.09 else 1)       # (two or more to a texel: none missed)
        D, T, right, up, ca, cb = square_on(P, U, I, out, mid, half, s)
        H, W = D.shape
        gy, gx = np.mgrid[0:H, 0:W]
        A, B = ca + (gx + 0.5 - W / 2) / s, cb - (gy + 0.5 - H / 2) / s
        # The plate it is on: the slope most of the window's middle has, and the plane most of that lies in.
        near = (abs(gx - W / 2) < W * 0.35) & (abs(gy - H / 2) < H * 0.35) & (D > -1e8)
        flat = near[:-1, :-1] & (abs(np.diff(D, axis=1)[:-1]) < 2.0 / s) & (abs(np.diff(D, axis=0)[:, :-1]) < 2.0 / s)
        c0 = float(np.median(np.diff(D, axis=1)[:-1][flat])) * s
        c1 = -float(np.median(np.diff(D, axis=0)[:, :-1][flat])) * s
        c = (c0, c1, float(np.median((D - A * c0 - B * c1)[:-1, :-1][flat])))
        plate = abs(D - (A * c[0] + B * c[1] + c[2])) < 0.006
        tx, ty = (np.mod(T[..., 0], 1) * wT).astype(int).clip(0, wT - 1), (np.mod(T[..., 1], 1) * hT).astype(int).clip(0, hT - 1)
        C = px[ty, tx]
        # The lettering: much lighter than the plate (or, in yellow on black, much yellower).
        ground = np.median(C[plate], 0)
        light = (C - ground)[..., :2].min(-1) if text != "DANGER" else C[..., 0] - C[..., 2]
        core = plate & (light > (46 if text != "DANGER" else 60))
        inside = (abs(gx - W / 2) < (high * WIDE[text] * 0.5 + high * 0.12) * s) & (abs(gy - H / 2) < high * 0.62 * s)
        core &= inside
        found = core.mean() / max(inside.mean(), 1e-9)
        if found > 0.06:
            texel = max(1, int(round(s / (np.hypot(*(np.ptp(T[plate], 0) * [wT, hT])) / max(np.hypot(np.ptp(A[plate]), np.ptp(B[plate])), 1e-6)))))
            # Its strokes, and what is left of them round about: worn dots and the picture's own blur.
            faint = (light > 9) | (abs(C - ground).max(-1) > 16)
            bad = grow(core, texel) | (grow(core, texel * 5 + int(high * 0.10 * s)) & faint)
            bad = grow(bad, texel * 2) & plate
            good = plate & ~bad & (abs(C - ground).max(-1) < 30)      # (only what is truly the plate's own paint)
            fit = good | bad
            # Filled from round about: a rough copy of the plate from beside it, smoothed in from the edges.
            F = np.where(bad[..., None], ground, C)
            for step in (16, 8, 4, 2, 1):
                for _ in range(40):
                    acc = np.zeros_like(F); n = np.zeros((H, W, 1))
                    for dy, dx in ((step, 0), (-step, 0), (0, step), (0, -step)):
                        q = np.roll(F, (dy, dx), (0, 1)); g = np.roll(fit, (dy, dx), (0, 1))[..., None]
                        acc += q * g; n += g
                    F = np.where(bad[..., None], acc / np.maximum(n, 1), F)
            shift = int(high * 0.75 * s) * (1 if text != "DANGER" else 0)
            noise = np.roll(np.where(good[..., None], C - ground, 0), shift, 0) if shift else 0
            F = np.where(bad[..., None], F + np.clip(noise, -14, 14) * 0.7, F)
            px[ty[bad], tx[bad]] = F[bad]
            changed += int(bad.sum())
        n = unit(out - right * c[0] - up * c[1])
        yes = unit(up - n * (up @ n))
        across = np.cross(yes, n)
        P0 = right * ca + up * cb + out * (ca * c[0] + cb * c[1] + c[2])
        # (On the bow plate, up off the seam across it.)
        lift = yes * (0.03 if name == "mech_mk_torso_1" else 0.0)
        rows.append((name, text, P0 + lift - base, across, yes, high / 2 / CAP[text]))
        print(f"{name:22s} {text:7s} lettering {found * 100:4.0f}% of its window, slope {np.degrees(np.arccos(np.clip(n @ out, -1, 1))):.1f} deg")
    if changed:
        Image.fromarray(np.clip(px + 0.5, 0, 255).astype(np.uint8)).save(file, quality=92, subsampling=0)

with open(os.path.join(ROOT, "Shaders", "Gfx", "MechNumbers.msl"), "w") as f:
    f.write("""// The mechs' hull numbers and names: written by Tools/gfx/make_mech_numbers.py. For each, its middle in its part (the part's
// own metres) and half its row's height; which way it runs, and the middle of it in the green of `mech_decals.png`; up, and half
// its row's share of that picture's width.
struct MechNumber { float4 at, across, up; };
constant MechNumber MECH_NUMBERS[%d] = {
""" % len(rows))
    for name, text, at, across, up, half in rows:
        u, v = SHEET[text]
        f.write("    {{%.4f, %.4f, %.4f, %.4f}, {%.4f, %.4f, %.4f, %.3f}, {%.4f, %.4f, %.4f, %.3f}},   // %s: %s\n"
                % (*at, half, *across, u, *up, v, name, text))
    f.write("};\n")
print("for Presenter.mechNumbers:", ", ".join(f'"{k}": ({a}, {n})' for k, (a, n) in index.items()))
