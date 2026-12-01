"""Builds Mech Royale's bombers: a twin-engine delta-wing fighter-bomber with canards, two canted tails and four bombs
under its wings, and one bomb on its own for the fall. Original work made for this game, dedicated to the public
domain (CC0). It is painted with the dropship's textures (`build_dropship.py`, whose helpers it borrows).

  Assets/models/bomber/        the jet
  Assets/models/bomber_bomb/   a bomb

Game axes: +X starboard, +Y up, nose toward -Z, metres. The bounds are centred on the origin (two zero-area
triangles pad them), so the game places the jet by its middle; the bomb's axis is the origin too, nose toward -Z.

Run from the project root:
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Tools/blender/build_bomber.py
"""
import importlib.util
import math
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("build_dropship", os.path.join(HERE, "build_dropship.py"))
ds = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ds)
Builder, pchip, spow, unit, arc_uv, naca, pod = ds.Builder, ds.pchip, ds.spow, ds.unit, ds.arc_uv, ds.naca, ds.pod

# ------------------------------------------------------------------------------------------------ the fuselage
ZS = [-9.0, -8.3, -7.2, -5.2, -2.6, 0.5, 3.5, 6.0, 7.3]
W = pchip(ZS, [0.04, 0.30, 0.52, 0.80, 1.05, 1.28, 1.30, 1.22, 1.08])
UP = pchip(ZS, [0.04, 0.24, 0.40, 0.56, 0.70, 0.66, 0.58, 0.52, 0.46])
DN = pchip(ZS, [0.04, 0.24, 0.40, 0.55, 0.66, 0.72, 0.68, 0.58, 0.50])
Y0 = pchip(ZS, [-0.16, -0.13, -0.09, -0.03, 0.0, 0.0, 0.0, 0.02, 0.05])


def fuselage(b):
    zs = np.concatenate([np.linspace(-9.0, -7.0, 14), np.linspace(-6.85, 7.3, 64)])
    M = 48
    ang = np.arange(M) * 2 * math.pi / M
    c, s = np.cos(ang), np.sin(ang)
    X = W(zs)[:, None] * spow(c[None, :], 0.75)
    Y = Y0(zs)[:, None] + np.where(s[None, :] > 0, UP(zs)[:, None], DN(zs)[:, None]) * spow(s[None, :], 0.75)
    Z = np.repeat(zs[:, None], M, axis=1)
    P = np.stack([X, Y, Z], axis=-1)
    T = arc_uv(np.concatenate([P, P[:, :1]], axis=1), zs)
    axis = np.stack([np.zeros_like(zs), Y0(zs), zs], axis=-1)[:, None, :]

    def mat(i, j, ctr, n):
        if ctr[2] < -7.7:
            return "radome"
        return "hull" if n[1] > -0.25 else "belly"

    b.grid(P, T, mat, wrap=True, outward=lambda Q: Q - axis)
    b.fan("soot", list(P[-1]), axis[-1, 0], (0, 0, 1))
    # The canopy: a long glass bubble over the cockpit, sunk into the spine.
    top = lambda z: Y0(z) + UP(z)
    pod(b, np.linspace(-6.6, -2.6, 24), lambda t: 0.0, lambda t: top(-6.6 + 4.0 * t) - 0.12,
        lambda t: 0.5 * ds.ends(t, 0.45), lambda t: 0.52 * ds.ends(t, 0.4), 28, 0.9, lambda c, n: "glass")
    # Intakes either side under the wing roots, open at the front.
    for side in (-1, 1):
        x = side * 1.2
        pod(b, np.linspace(-2.8, 2.0, 12), lambda t, x=x: x, lambda t: -0.34, lambda t: 0.32 + 0.04 * t, lambda t: 0.42,
            16, 0.5, lambda c, n: "hull" if n[1] > -0.3 else "belly", cap_front="soot")
    # A dorsal spine from the canopy back to the tails.
    pod(b, np.linspace(-2.8, 6.4, 16), lambda t: 0.0, lambda t: top(-2.8 + 9.2 * t) - 0.08,
        lambda t: 0.36 * ds.ends(t, 0.3), lambda t: 0.16 * ds.ends(t, 0.3), 16, 0.8, lambda c, n: "hull")


# ------------------------------------------------------------------------------------------------ flying surfaces
def surface(b, root, span, thick_dir, chord_root, chord_tip, length, th_root, th_tip, mat_top, mat_bottom, rows=10):
    """A lifting surface: sections along `span` from `root` (a point at the root's leading edge height), each a NACA
    strip in the plane of z and `thick_dir`. chord_* are (leading z, trailing z)."""
    root, span, thick_dir = np.asarray(root, float), unit(np.asarray(span, float)), unit(np.asarray(thick_dir, float))
    sec = naca(17, 1.0)
    rows_t = np.linspace(0, 1, rows)
    P = []
    for t in rows_t:
        le = chord_root[0] + (chord_tip[0] - chord_root[0]) * t
        te = chord_root[1] + (chord_tip[1] - chord_root[1]) * t
        chord = te - le
        th = th_root + (th_tip - th_root) * t
        base = root + span * length * t
        row = []
        for (u, h) in sec:
            p = base.copy()
            p[2] = le + u * chord
            p += thick_dir * h * th
            row.append(p)
        P.append(row)
    P = np.array(P)
    T = np.stack([P[..., 0] / 4 + P[..., 1] / 4, P[..., 2] / 4], axis=-1)
    mid = np.array([[root + span * length * t] for t in rows_t])
    half = P.shape[1] // 2

    def mat(i, j, c, n):
        return mat_top if j < half else mat_bottom

    b.grid(P, T, mat, outward=lambda Q: np.sign((Q - mid) @ thick_dir)[..., None] * thick_dir)
    # Close the tip.
    tip = P[-1]
    b.fan(mat_top, list(tip), tip.mean(axis=0), span)
    return P


def wings(b):
    for side in (-1, 1):
        # The main delta.
        surface(b, (side * 1.05, -0.12, 0), (side, -0.04, 0), (0, 1, 0), (-2.6, 6.3), (4.5, 6.5), 5.1, 0.32, 0.07, "hull", "belly", rows=12)
        # Canards.
        surface(b, (side * 0.9, 0.22, 0), (side, 0.06, 0), (0, 1, 0), (-5.3, -3.6), (-4.0, -3.35), 1.7, 0.14, 0.04, "hull", "belly", rows=6)
        # Twin tails, canted out 20 degrees.
        cant = math.radians(20)
        span = (side * math.sin(cant), math.cos(cant), 0)
        thick = (side * math.cos(cant), -math.sin(cant), 0)
        surface(b, (side * 0.95, 0.48, 0), span, thick, (3.1, 7.2), (5.9, 7.5), 3.1, 0.22, 0.06, "hull", "hull", rows=8)


# ------------------------------------------------------------------------------------------------ engines and bombs
def engines(b):
    for side in (-1, 1):
        x = side * 0.62
        pod(b, np.linspace(6.6, 8.3, 10), lambda t, x=x: x, lambda t: 0.02, lambda t: 0.56 - 0.07 * t, lambda t: 0.56 - 0.07 * t,
            24, 1.0, lambda c, n: "metal")
        # The burner can inside, dark.
        pod(b, np.linspace(7.4, 8.25, 4), lambda t, x=x: x, lambda t: 0.02, lambda t: 0.43, lambda t: 0.43, 24, 1.0,
            lambda c, n: "soot", cap_front="soot")


def bomb(b, at, length=2.9, radius=0.23):
    """A bomb along z from at[2] (nose) back: an ogive nose, a straight body, a tapered tail with four fins."""
    x0, y0, z0 = at
    zs = z0 + np.linspace(0, length, 18)
    prof = lambda t: radius * np.where(t < 0.28, np.sqrt(np.clip(1 - ((0.28 - t) / 0.28) ** 2, 0.02, 1)),
                                       np.where(t > 0.72, 1 - 0.55 * (t - 0.72) / 0.28, 1.0))
    pod(b, zs, lambda t: x0, lambda t: y0, prof, prof, 18, 1.0, lambda c, n: "soot" if c[2] < z0 + length * 0.12 else "metal",
        cap_back="metal")
    zf0, zf1 = z0 + length * 0.78, z0 + length * 1.02
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        d = np.array([math.cos(a), math.sin(a), 0])
        inner = np.array([x0, y0, 0]) + d * radius * 0.6
        outer = np.array([x0, y0, 0]) + d * radius * 2.1
        q = [inner + [0, 0, zf0], outer + [0, 0, zf0 + 0.25], outer + [0, 0, zf1], inner + [0, 0, zf1]]
        b.quad("metal", q)
        b.quad("metal", q[::-1])


def stores(b):
    for side in (-1, 1):
        # Each under the wing's chord there, on a pylon.
        for x, z in ((2.4, 0.1), (3.9, 2.0)):
            xx = side * x
            b.box(xx - 0.05, xx + 0.05, -0.55, -0.12, z + 0.5, z + 2.3, "metal", "metal")
            bomb(b, (xx, -0.82, z))


# ------------------------------------------------------------------------------------------------ main
def main():
    for name in ("bomber", "bomber_bomb"):
        folder = os.path.join(ds.MODELS, name)
        if os.path.isdir(folder):
            for f in os.listdir(folder):
                os.remove(os.path.join(folder, f))
    b = Builder()
    fuselage(b)
    wings(b)
    engines(b)
    stores(b)
    parts = b.arrays()
    ds.sky_visibility(parts, rays=24, reach=6.0)
    allp = np.concatenate([d["P"] for d in parts.values()])
    tris = sum(len(d["I"]) for d in parts.values()) // 3
    ds.pad_about_origin(parts, "hull")
    ds.write_gltf("bomber", parts, "../dropship/textures/")
    print(f"[bomber] {tris} triangles, bounds {allp.min(axis=0).round(2)} .. {allp.max(axis=0).round(2)}")

    bb = Builder()
    bomb(bb, (0, 0, -1.45))
    bparts = bb.arrays()
    for d in bparts.values():
        d["AO"] = np.ones(len(d["P"]), np.float32)
    ds.pad_about_origin(bparts, "metal")
    ds.write_gltf("bomber_bomb", bparts, "../dropship/textures/")
    print(f"[bomber_bomb] {sum(len(d['I']) for d in bparts.values()) // 3} triangles")


main()
