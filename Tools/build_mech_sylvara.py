#!/usr/bin/env python3
"""Makes SYLVARA: the third piloted mech, a slender winged sniper about ten metres tall, in pearl-white armour over
grey, lit in small blue lights. It flies (for a while, then drops) and fires a long rifle that charges for two seconds
behind a targeting laser. Built, like the first mech (Tools/build_mech.py), as separate rigid parts that the game puts
together and turns about their joints, on the first mech's skeleton (pelvis, torso, two arms, thigh, shin, foot) plus
a wing either side.

Its armour is drawn to be fast through the air: smooth shells lofted from cross-sections over a dark frame, with flat
angular plates laid over them, pointed and swept back.

    pelvis      the hip block and axles, a pointed plate front and back, and a long blade of a skirt down each flank
    torso       a narrow segmented waist, a chest swept to a keel in front with a plate over each side of it and a
                blue core, a high collar, a tall pointed helmet with a crest, two blue eyes and two long swept-back fins
                each side (the elf's ears), a thruster pack on its back with two nozzles, and the wing mounts
    thigh       hip knuckle, a teardrop shell over the frame, a plate down its front with a light, the knee knuckle
    shin        knee knuckle and its pointed guard, a shell to the ankle with a keel down the front and the calf jet's
                housing behind, flared guards over the ankle
    foot        ankle lugs, a long pointed shell, a spur at the heel, the sole
    arm_rifle   the right arm: a round pauldron, the arm bent to the grip of a long sniper rifle held at the shoulder: a
                stock, a receiver and magazine, a big scope, a long handguard, the barrel and a two-chambered muzzle
                brake, and the targeting laser's emitter under the handguard
    arm_left    the left arm: pauldron, the arm reaching across to steady the rifle under its receiver
    wing_r      the right wing, spread: a hub, a strut, and four long angular blades fanning up, out and back from it, a
                blue light on each, and a thruster pod under the hub
    wing_l      the left, its mirror

Usage: python3 -I Tools/build_mech_sylvara.py <project root> [part ...]   (none named: all)

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/sylvara_parts.json records where that joint ends up when
the loader re-centres the model (`pivot`) and the part's child joints and named points (`points`). The two arms rotate
about one line through both shoulders (the game raises them together to aim), so the left hand stays under the rifle
at every angle.

The painting is build_mech.py's own, the glow map and writing build_mech_anvil.py's (both imported, not copied).
Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit

# MARK: livery and glow

# Pearl white over light grey, on a dark gunmetal frame; worn edges show a pale grey undercoat, not red primer.
bm.MATS["paint"] = (lin(208, 211, 216), 0.45, 0.0)
bm.MATS["paint2"] = (lin(118, 122, 130), 0.5, 0.0)
bm.MATS["frame"] = (lin(56, 59, 64), 0.4, 0.7)
bm.MATS["glow"] = (lin(150, 214, 255), 0.1, 0.0)
bm.MATS["visor"] = (lin(110, 190, 255), 0.06, 0.0)
bm.MATS["laser"] = (lin(255, 90, 80), 0.06, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
bm.PRIMER = lin(198, 201, 206)
bm.BARE = lin(180, 183, 188)
# Kept clean: a cool grey in the crevices and the streaks, pale dust, not the first mech's brown grime.
bm.GRIME = lin(104, 108, 116)
bm.DUST = lin(182, 180, 174)
# Kept nearly new: only the sharpest edges are chipped.
bm.WEAR = 0.72
# Saturated blue, so that after tone mapping the lights read blue, not white.
ba.GLOW.clear()
ba.GLOW.update({
    "glow": np.array([0.05, 0.3, 0.95]),
    "visor": np.array([0.12, 0.45, 1.0]),
    "laser": np.array([0.9, 0.06, 0.03]),
})
ba.EMISSIVE_STRENGTH = 4.0
bm.GLYPHS.update({
    "Y": "10001 10001 01010 00100 00100 00100 00100",
    "V": "10001 10001 10001 10001 10001 01010 00100",
    "L": "10000 10000 10000 10000 10000 10000 11111",
})

taper, box, lathe, cylinder, polygon, obox = bm.taper, bm.box, bm.lathe, bm.cylinder, bm.polygon, bm.obox
Mesh = bm.Mesh

# MARK: the body's numbers (the game's `Mech.Spec.sylvara` and `MechSylvara.swift` hold the same, times three)

HIP_HALF = 0.28
WAIST = 0.2
THIGH = 0.84
SHIN = 0.96
ANKLE = 0.22
SHOULDER = (0.46, 0.7, 0.02)
EYE = (0.0, 1.06, -0.1)
WING_ROOT = (0.3, 0.84, 0.24)
# The rifle's axis, in the right arm's frame (the right shoulder at the origin), and where the hands hold it.
RIFLE_X, RIFLE_Y = -0.2, -0.1
GRIP_Z = -0.56
SUPPORT_Z = -0.92
MUZZLE_Z = -2.76
LASER_Z = -1.775
LASER_DY = -0.128
# The thrusters: on the back, the right of two nozzles (the left its mirror); on the shin, the calf jet.
NOZZLE = (0.11, 0.4, 0.33)
CALF_JET = (0.0, -0.62, 0.24)

# Big smooth panels: no rows of bolts, no random seams; their panel lines are drawn where they're wanted (`cuts`).
CLEAN = {"bolts": False, "seams": False}


def tg(tags=None, **kw):
    t = dict(CLEAN)
    t.update(tags or {})
    t.update(kw)
    return t


# MARK: shapes

def pair(v):
    return (float(v), float(v)) if np.isscalar(v) else (float(v[0]), float(v[1]))


def sring(c, ax, ay, rx, ry, e1=2.0, e2=2.0, n=24):
    """A closed superellipse round `c` in the plane of `ax` and `ay`: `rx` its half size toward +ax and -ax (or one
    number for both), `ry` toward +ay and -ay. `e1` the exponents (along ax, along ay) of its +ay half, `e2` of its -ay
    half: 2 an ellipse, more squarer, less (down to 1) drawn to a point; so a ring can come to a keel on one side only."""
    c = np.asarray(c, dtype=np.float64)
    ax, ay = unit(ax), unit(ay)
    rxp, rxn = pair(rx)
    ryp, ryn = pair(ry)
    (fx, fy), (bx, by) = pair(e1), pair(e2)
    th = 2 * np.pi * np.arange(n) / n
    co, si = np.cos(th), np.sin(th)
    ex = np.where(si >= 0, fx, bx)
    ey = np.where(si >= 0, fy, by)
    x = np.sign(co) * np.abs(co) ** (2 / ex) * np.where(co >= 0, rxp, rxn)
    y = np.sign(si) * np.abs(si) ** (2 / ey) * np.where(si >= 0, ryp, ryn)
    return c + x[:, None] * ax + y[:, None] * ay


def grid_loc(G):
    """A grid of points laid flat: across each row by its length, centred; down the rows by their mean spacing."""
    seg = np.linalg.norm(G[:, 1:] - G[:, :-1], axis=2)
    cum = np.concatenate([np.zeros((G.shape[0], 1)), np.cumsum(seg, 1)], 1)
    u = cum - cum[:, -1:] / 2
    d = np.linalg.norm(G[1:] - G[:-1], axis=2).mean(1)
    v = np.concatenate([[0.0], np.cumsum(d)])
    return np.stack([u, np.repeat(v[:, None], G.shape[1], 1)], -1)


def grid_tris(na, nb):
    tris = []
    for i in range(na - 1):
        for j in range(nb - 1):
            a = i * nb + j
            tris += [(a, a + 1, a + nb + 1), (a, a + nb + 1, a + nb)]
    return tris


def fill_normals(N, G):
    """Unit normals; where a row has shrunk to a point (a tip or a pole), its neighbour's, leaning out along the axis."""
    N = N.copy()
    na = N.shape[0]
    span = np.linalg.norm(G[:, 1:] - G[:, :-1], axis=2).sum(1)
    for i in range(na):
        if span[i] < 1e-7:
            j = i + 1 if i + 1 < na else i - 1
            axis = unit(G[i].mean(0) - G[j].mean(0))
            nb = N[j] / np.maximum(np.linalg.norm(N[j], axis=1, keepdims=True), 1e-12)
            N[i] = nb * 0.55 + axis * 0.84
    L = np.linalg.norm(N, axis=2)
    for i, j in zip(*np.nonzero(L < 1e-12)):
        N[i, j] = N[min(i + 1, na - 1) if i + 1 < na else i - 1, j]
    return N / np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-12)


def faceted(m, P, N, loc, mat, tags, edges):
    """A grid of quads, each flat with its own normal (turned the way the smooth ones face)."""
    na, nb, _ = P.shape
    pos, nrm, lc, tris = [], [], [], []
    for i in range(na - 1):
        for j in range(nb - 1):
            q = [P[i, j], P[i, j + 1], P[i + 1, j + 1], P[i + 1, j]]
            fn = np.cross(q[2] - q[0], q[3] - q[1])
            if np.linalg.norm(fn) < 1e-12:
                continue
            fn = unit(fn)
            if np.dot(fn, N[i, j] + N[i, j + 1] + N[i + 1, j + 1] + N[i + 1, j]) < 0:
                fn = -fn
            k = len(pos)
            pos += q
            nrm += [fn] * 4
            lc += [loc[i, j], loc[i, j + 1], loc[i + 1, j + 1], loc[i + 1, j]]
            tris += [(k, k + 1, k + 2), (k, k + 2, k + 3)]
    m.add(mat, pos, nrm, lc, tris, edges, "band", tags)


def loft(m, rings, mat, tags=None, caps=(True, True), facet=False, rims=(True, True)):
    """A shell through closed rings (each the same number of points, in the same order): smooth all over, or `facet`ed,
    each quad flat. Rings may shrink to a point at either end, for a tip. Open ends are capped flat."""
    R = np.asarray(rings, dtype=np.float64)
    nr, n, _ = R.shape
    P = np.concatenate([R, R[:, :1]], 1)
    du = np.roll(R, -1, 1) - np.roll(R, 1, 1)
    dv = np.gradient(R, axis=0)
    N = np.cross(du, dv)
    if np.einsum("ijk,ijk->", N, R - R.mean(1, keepdims=True)) < 0:
        N = -N
    N = np.concatenate([N, N[:, :1]], 1)
    N = fill_normals(N, P)
    loc = grid_loc(P)
    t = tg(tags)
    perim = np.linalg.norm(np.roll(R, -1, 1) - R, axis=2).sum(1)
    edges = []
    for end, row in ((0, 0), (1, -1)):
        if rims[end] and perim[row] > 1e-6:
            edges += [(loc[row, j], loc[row, j + 1]) for j in range(n)]
    if facet:
        faceted(m, P, N, loc, mat, t, edges)
    else:
        m.add(mat, P.reshape(-1, 3), N.reshape(-1, 3), loc.reshape(-1, 2), grid_tris(nr, n + 1), edges, "band", t)
    for end, row, nxt in ((0, 0, 1), (1, -1, -2)):
        if caps[end] and perim[row] > 1e-6:
            polygon(m, R[row], mat, R[row].mean(0) - R[nxt].mean(0), "cap", t)


def plate(m, G, thick, mat, inside, tags=None):
    """A curved plate: the grid of points `G` its outer face, `thick` deep away from it toward `inside` (a point the
    plate curves round), with a rim all round."""
    G = np.asarray(G, dtype=np.float64)
    na, nb, _ = G.shape
    N = np.cross(np.gradient(G, axis=0), np.gradient(G, axis=1))
    if np.einsum("ijk,ijk->", N, G - np.asarray(inside, dtype=np.float64)) < 0:
        N = -N
    N = fill_normals(N, G)
    inner = G - N * thick
    loc = grid_loc(G)
    t = tg(tags)
    borders = [loc[0, :], loc[-1, :], loc[:, 0], loc[:, -1]]
    edges = [(b[k], b[k + 1]) for b in borders for k in range(len(b) - 1)]
    tris = grid_tris(na, nb)
    m.add(mat, G.reshape(-1, 3), N.reshape(-1, 3), loc.reshape(-1, 2), tris, edges, "band", t)
    m.add(mat, inner.reshape(-1, 3), (-N).reshape(-1, 3), (loc * np.array([-1.0, 1.0])).reshape(-1, 2), tris, [], "band", t)
    centre = G.reshape(-1, 3).mean(0)
    for lo, li, ln in ((G[0], inner[0], N[0]), (G[-1], inner[-1], N[-1]), (G[:, 0], inner[:, 0], N[:, 0]), (G[:, -1], inner[:, -1], N[:, -1])):
        seg = np.linalg.norm(lo[1:] - lo[:-1], axis=1)
        if seg.sum() < 1e-6:
            continue
        out = np.cross(np.gradient(lo, axis=0), ln)
        if np.einsum("ij,ij->", out, lo - centre) < 0:
            out = -out
        out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-12)
        k = len(lo)
        cum = np.concatenate([[0.0], np.cumsum(seg)])
        lc = np.concatenate([np.stack([cum, np.zeros(k)], 1), np.stack([cum, np.full(k, thick)], 1)])
        rt = [(j, j + 1, k + j + 1) for j in range(k - 1)] + [(j, k + j + 1, k + j) for j in range(k - 1)]
        m.add(mat, np.concatenate([lo, li]), np.concatenate([out, out]), lc, rt, [], "edge", t)


def ellipsoid(c, axes, radii, T, Pp):
    """Points on an ellipsoid: `T` from its pole (the first axis), `Pp` round from the second axis toward the third."""
    a, b, cc = (unit(v) for v in axes)
    ra, rb, rc = radii
    return (np.asarray(c, dtype=np.float64) + (np.cos(T) * ra)[..., None] * a + (np.sin(T) * np.cos(Pp) * rb)[..., None] * b
            + (np.sin(T) * np.sin(Pp) * rc)[..., None] * cc)


def frame(origin, x, yhint):
    """A frame at `origin`: x along `x`, y as near `yhint` as it can be, z out of their plane (right-handed)."""
    x = unit(x)
    z = unit(np.cross(x, np.asarray(yhint, dtype=np.float64)))
    y = np.cross(z, x)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, y, z, origin
    return M


def put(m, sub, M):
    """Moves every chart of `sub`, its panel lines too, by the 4x4 `M` into `m`."""
    r = M[:3, :3]
    for ch in sub.charts:
        ch.pos = bm.apply(M, ch.pos)
        ch.nrm = ch.nrm @ r.T
        if ch.frame is not None:
            c, u, v = ch.frame
            ch.frame = (bm.apply(M, np.asarray(c)[None])[0], r @ np.asarray(u), r @ np.asarray(v))
        if "cuts" in ch.tags:
            ch.tags["cuts"] = [(bm.apply(M, np.asarray(q, dtype=np.float64)[None])[0], r @ np.asarray(nv, dtype=np.float64))
                               for q, nv in ch.tags["cuts"]]
        m.charts.append(ch)


def fin(m, outline, M, thick, mat, bevel=0.01, tags=None):
    """A flat plate over a convex outline in the frame `M`'s x and y, `thick` through along its z, every edge chamfered."""
    sub = Mesh()
    ba.prism_z(sub, outline, thick / 2, -thick / 2, mat, bevel=bevel, tags=tg(tags))
    put(m, sub, M)


def beam(m, a, b, w, h, mat, up=(0, 1, 0), bevel=0.02, tags=None):
    """A block from point a to point b, `w` wide and `h` deep across it, its depth as near `up` as it can be."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    tan = unit(b - a)
    upv = np.asarray(up, dtype=np.float64)
    upv = unit(upv - tan * np.dot(upv, tan))
    side = np.cross(tan, upv)
    bm.obox(m, (a + b) / 2, (tan, upv, side), (np.linalg.norm(b - a) / 2, h / 2, w / 2), mat, bevel=bevel, tags=tg(tags))


def light(m, a, b, w, out, mat="glow"):
    """A thin strip of light from a to b, lying on a surface that faces `out`."""
    out = unit(out)
    beam(m, np.asarray(a) + out * 0.004, np.asarray(b) + out * 0.004, w, 0.008, mat, up=out, bevel=0.0)


def spike(m, root, tip, w, thick, normal, mat, bevel=0.008, back=0.5, tags=None):
    """A pointed blade from `root` (`w` across) to `tip`, lying flat across `normal`; its edge on the far side of
    `back` runs straight, the near one swept in to the point."""
    root, tip = np.asarray(root, dtype=np.float64), np.asarray(tip, dtype=np.float64)
    L = np.linalg.norm(tip - root)
    yh = np.cross(np.asarray(normal, dtype=np.float64), tip - root)
    M = frame(root, tip - root, yh)
    fin(m, [(0, -w / 2), (L * back, -w * 0.42), (L, 0), (L * 0.35, w / 2), (0, w / 2)], M, thick, mat, bevel=bevel, tags=tags)


def ik(a, b, la, lb, pole):
    """The middle joint of a two-bone limb from `a` to `b`, bent toward `pole`."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    d = b - a
    L = min(max(np.linalg.norm(d), abs(la - lb) + 1e-3), la + lb - 1e-3)
    dn = unit(d)
    out = np.asarray(pole, dtype=np.float64)
    out = unit(out - dn * np.dot(out, dn))
    ca = (la * la + L * L - lb * lb) / (2 * la * L)
    return a + dn * la * ca + out * la * math.sqrt(max(1 - ca * ca, 0))


def surface(rings_spec, e1, e2):
    """For a shell lofted along Y from rings (y, half width, front depth, back depth[, z of its middle]): the point on
    its front at (x, y), by the same superellipse, and the outward normal there."""
    rings_spec = sorted(rings_spec, key=lambda r: r[0])
    ys = np.array([r[0] for r in rings_spec])

    def at(x, y):
        k = np.clip(np.searchsorted(ys, y) - 1, 0, len(ys) - 2)
        f = (y - ys[k]) / (ys[k + 1] - ys[k])
        r = [a + (b - a) * f for a, b in zip(rings_spec[k], rings_spec[k + 1])]
        w, df = r[1], r[2]
        zc = r[4] if len(r) > 4 else 0.0
        ex, ey = pair(e1)
        q = min(abs(x) / w, 0.999) ** ex
        return np.array([x, y, zc - df * (1 - q) ** (1 / ey)])

    def normal(x, y):
        e = 1e-3
        tx = at(x + e, y) - at(x - e, y)
        ty = at(x, y + e) - at(x, y - e)
        n = unit(np.cross(ty, tx))
        return n if n[2] < 0 else -n

    return at, normal


def on(at, normal, x, y, lift, xdir, yhint=(0, 1, 0)):
    """A frame lying on a shell at (x, y), `lift` off its face: z out of the face, y as near `yhint` as it can be. With
    the sign that turns an outline's x toward `xdir` (a frame facing out can't have both x and y where one wants)."""
    n = normal(x, y)
    p = at(x, y) + n * lift
    yv = unit(np.asarray(yhint, dtype=np.float64) - n * np.dot(yhint, n))
    xv = np.cross(yv, n)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = xv, yv, n, p
    return M, (1.0 if np.dot(xv, xdir) >= 0 else -1.0)


def mirror(outline, sx):
    return [(x * sx, y) for x, y in outline]


def shell_y(spec, ax=(1, 0, 0), ay=(0, 0, -1), e1=(2.0, 2.0), e2=(2.4, 2.4), n=24, x0=0.0):
    """Rings for a shell along Y from (y, half width, front depth, back depth[, z of its middle])."""
    return [sring((x0, r[0], r[4] if len(r) > 4 else 0.0), ax, ay, r[1], (r[2], r[3]), e1, e2, n) for r in spec]


# MARK: parts

PELVIS = [(-0.15, 0.1, 0.09, 0.09), (-0.05, 0.19, 0.15, 0.14), (0.07, 0.235, 0.17, 0.16), (0.17, 0.2, 0.15, 0.14)]


def pelvis():
    m = Mesh()
    # The hip block, the waist bearing and the hip axles, dark.
    taper(m, "y", -0.12, 0.12, (-0.12, 0.12, -0.1, 0.1), (-0.16, 0.16, -0.12, 0.12), "frame", bevel=0.025, tags=tg())
    lathe(m, (0, 0.12, 0), (0, 1, 0), [(0, 0.13), (0.04, 0.13), (0.04, 0.11), (0.1, 0.11)], ["frame", "chrome", "frame"], 24)
    for s in (-1, 1):
        lathe(m, (s * 0.14, 0, 0), (s, 0, 0), [(0, 0.1), (0.08, 0.1), (0.08, 0.075), (0.14, 0.075)], "frame", 20,
              cap_tags={"boltcircle": (0.05, 6)})
    # The shell over the hips.
    loft(m, shell_y(PELVIS, e1=(1.6, 2.2), e2=(2.6, 2.4)), "paint2", tags={"cuts": [((0, 0.02, 0), (0, 1, 0))]})
    # The plates front and back: pointed, the front one down between the legs, with a grey panel and a light.
    for z, top, tip, lean in ((-0.17, 0.16, -0.27, 0.3), (0.16, 0.14, -0.2, -0.3)):
        M = frame((0, -0.02, z), (1, 0, 0), (0, 1, lean))
        w = 0.19 if z < 0 else 0.17
        fin(m, [(-w, top), (w, top), (w * 0.74, -0.06), (0, tip), (-w * 0.74, -0.06)], M, 0.05, "paint", bevel=0.014,
            tags={"cuts": [((0, 0.02, 0), (0, 1, 0))]})
        out = M[:3, 2] * np.sign(z)
        M2 = M.copy()
        M2[:3, 3] = M[:3, 3] + out * 0.026
        fin(m, [(-0.08, 0.1), (0.08, 0.1), (0.06, -0.06), (0, tip * 0.72), (-0.06, -0.06)], M2, 0.012, "paint2", bevel=0.004)
        if z < 0:
            c = M2[:3, 3] + M[:3, 1] * 0.13
            light(m, c - M[:3, 0] * 0.12, c + M[:3, 0] * 0.12, 0.011, out)
    # The skirts: a long blade down each flank, outside the thigh, flaring out toward its point; a grey layer under it.
    for s in (-1, 1):
        M = frame((s * 0.5, -0.15, 0.0), (0, 0, -1), (-s * 0.16, 1, 0))
        outline = [(-0.14, 0.21), (0.13, 0.21), (0.12, -0.27), (0.03, -0.5), (-0.11, -0.23)]
        fin(m, outline, M, 0.04, "paint", bevel=0.013, tags={"cuts": [((0, -0.08, 0), (0, 1, 0.3)), ((0, -0.3, 0), (0, 1, -0.4))]})
        Mi = M.copy()
        Mi[:3, 3] = M[:3, 3] - M[:3, 2] * s * 0.03
        fin(m, [(-0.12, 0.19), (0.14, 0.19), (0.14, -0.2), (0.07, -0.34), (-0.09, -0.14)], Mi, 0.025, "paint2", bevel=0.008)
        out = M[:3, 2] * (1 if M[0, 2] * s > 0 else -1)
        c = M[:3, 3] + M[:3, 1] * 0.12 + out * 0.02
        light(m, c - M[:3, 0] * 0.08, c + M[:3, 0] * 0.07, 0.011, out)
        light(m, c - M[:3, 1] * 0.36 + M[:3, 0] * 0.0, c - M[:3, 1] * 0.42 + M[:3, 0] * 0.02, 0.011, out)
        # The bracket that holds it to the hip.
        box(m, *ba.span(s * 0.22, s * 0.49), 0.06, 0.14, -0.05, 0.05, "paint2", bevel=0.015, tags=tg())
    return m, {"hipL": [-HIP_HALF, 0, 0], "hipR": [HIP_HALF, 0, 0], "waist": [0, WAIST, 0]}


ABDOMEN = [(-0.05, 0.12, 0.1, 0.1), (0.05, 0.145, 0.12, 0.11), (0.17, 0.16, 0.13, 0.12)]
CHEST = [(0.12, 0.155, 0.125, 0.12), (0.24, 0.205, 0.165, 0.14), (0.38, 0.285, 0.215, 0.18), (0.54, 0.35, 0.26, 0.21),
         (0.66, 0.375, 0.27, 0.22), (0.77, 0.35, 0.245, 0.21), (0.85, 0.25, 0.175, 0.175), (0.9, 0.14, 0.1, 0.12)]
CHEST_E1, CHEST_E2 = (1.45, 2.2), (2.6, 2.4)
HEAD = [(0.92, 0.065, 0.085, 0.06, -0.01), (0.97, 0.1, 0.13, 0.1, 0.0), (1.04, 0.12, 0.15, 0.135, 0.0),
        (1.12, 0.12, 0.15, 0.155, 0.01), (1.19, 0.105, 0.125, 0.16, 0.025), (1.25, 0.075, 0.085, 0.14, 0.04),
        (1.29, 0.04, 0.045, 0.09, 0.05), (1.31, 0.0, 0.0, 0.0, 0.06)]
HEAD_E1, HEAD_E2 = (1.7, 2.2), (2.4, 2.2)


# MARK: the cab (`Docs/COCKPIT-ENTRY.md`, `Slipstream/Game/MechBoardingSylvara.swift`)
#
# The pilot rides in the chest, leaning forward as on a racing motorbike, their eyes right behind the glass. The front of
# the chest opens like a beak: the upper leaf (`canopy`, glass in a frame) turns up about a hinge across the throat, and
# the lower (`deck`) drops forward about a hinge across the bottom of the ribs, to lie flat, a step to stand on. A pair of
# short rams drives each leaf. The leaves meet across the chest at `CAB_SEAM`, and latch to each other there.

CAB_N = 32
CAB_J0, CAB_J1 = 4, 12
CAB_ROWS = [0.12, 0.24, 0.38, 0.46, 0.54, 0.6, 0.66, 0.72, 0.77, 0.81, 0.85, 0.9]
CAB_Y0, CAB_SEAM, CAB_Y1 = 0.38, 0.6, 0.9
CANOPY_HINGE = np.array([0.0, 0.908, -0.118])
DECK_HINGE = np.array([0.0, 0.372, -0.234])
SEAT_EYE = np.array([0.0, 0.76, -0.1])
CAB_FLOOR = 0.33
# The rams: each one's base on the hull and its rod's lug on the leaf (the right's; the left's their mirror). The canopy's
# bases are pinned to the wing mounts' frames above the pilot's shoulders; the deck's in the jambs of the opening.
CANOPY_RAM = (np.array([0.1, 0.8, 0.105]), np.array([0.1, 0.848, -0.122]))
DECK_RAM = (np.array([0.18, 0.6, -0.12]), np.array([0.18, 0.432, -0.192]))
# The latch tongues on the canopy's lower bar, and their keepers on the deck's top edge.
CAB_LATCH_X = 0.12


def chest_spec(y):
    """The chest's section at `y` (half width, front, back), straight between its rings, as the loft is."""
    ys = [r[0] for r in CHEST]
    k = int(np.clip(np.searchsorted(ys, y) - 1, 0, len(ys) - 2))
    f = (y - ys[k]) / (ys[k + 1] - ys[k])
    return [a + (b - a) * f for a, b in zip(CHEST[k][1:4], CHEST[k + 1][1:4])]


def chest_pt(th, y, lift=0.0):
    """The point of the chest's shell at angle `th` round it (pi/2 the keel in front) and height `y`, `lift` out."""
    w, fr, bk = chest_spec(y)
    (fx, fy), (bx, by) = pair(CHEST_E1), pair(CHEST_E2)
    co, si = math.cos(th), math.sin(th)
    ex, ey = (fx, fy) if si >= 0 else (bx, by)
    x = math.copysign(abs(co) ** (2 / ex), co) * w
    z = -math.copysign(abs(si) ** (2 / ey), si) * (fr if si >= 0 else bk)
    p = np.array([x, y, z])
    if lift:
        e = 1e-3
        a = chest_pt(th + e, y) - chest_pt(th - e, y)
        b = chest_pt(th, y + e) - chest_pt(th, y - e)
        n = unit(np.cross(a, b))
        if np.dot(n, p - np.array([0, y, 0])) < 0:
            n = -n
        p = p + n * lift
    return p


def chest_rings():
    return [sring((0, y, 0), (1, 0, 0), (0, 0, -1), sp[0], (sp[1], sp[2]), CHEST_E1, CHEST_E2, CAB_N)
            for y, sp in ((y, chest_spec(y)) for y in CAB_ROWS)]


TH0, TH1 = 2 * math.pi * CAB_J0 / CAB_N, 2 * math.pi * CAB_J1 / CAB_N


def leaf_grid(th0, th1, y0, y1, nt=12, ny=8, lift=0.0):
    return np.array([[chest_pt(t, y, lift) for t in np.linspace(th1, th0, nt)] for y in np.linspace(y0, y1, ny)])


def cab_hardware(m):
    """What is fixed to the hull for the cab: the hinges' knuckles, the rams' mountings, the floor, the saddle and the
    pads, the grips, the side consoles."""
    # The canopy's hinge across the throat: three fixed knuckles (between the canopy's two), on blocks off the chest's top.
    h = CANOPY_HINGE
    for x0, x1 in ((-0.1, -0.072), (-0.022, 0.022), (0.072, 0.1)):
        cylinder(m, h + (x0, 0, 0), h + (x1, 0, 0), 0.016, "frame", 12)
        box(m, x0, x1, h[1] - 0.006, CAB_Y1 + 0.004, h[2] + 0.0, h[2] + 0.05, "frame", bevel=0.005, tags=tg())
    cylinder(m, h + (-0.104, 0, 0), h + (0.104, 0, 0), 0.006, "chrome", 8)
    # The deck's hinge across the bottom of the ribs: fixed knuckles in the middle and at each end, on blocks.
    d = DECK_HINGE
    for x0, x1 in ((-0.165, -0.13), (-0.025, 0.025), (0.13, 0.165)):
        cylinder(m, d + (x0, 0, 0), d + (x1, 0, 0), 0.017, "frame", 12)
        box(m, x0, x1, d[1] - 0.05, d[1] + 0.004, d[2] + 0.006, d[2] + 0.06, "frame", bevel=0.006, tags=tg())
    cylinder(m, d + (-0.17, 0, 0), d + (0.17, 0, 0), 0.006, "chrome", 8)
    # The latches' keepers' strike plates on the jambs, and the seal round the opening.
    for s in (-1, 1):
        for th, y in ((TH0 if s > 0 else TH1, CAB_SEAM),):
            c = chest_pt(th, y, -0.012)
            box(m, c[0] - 0.012, c[0] + 0.012, y - 0.03, y + 0.03, c[2] - 0.006, c[2] + 0.03, "frame", bevel=0.004, tags=tg())
    # The rams' mountings: a clevis on each wing mount for the canopy's, one in each jamb for the deck's.
    for s in (-1, 1):
        for base, out in ((CANOPY_RAM[0], (0, 0, 1)), (DECK_RAM[0], (s, 0, 0))):
            b = base * (s, 1, 1)
            for dx in (-0.024, 0.024):
                box(m, b[0] + dx - 0.006, b[0] + dx + 0.006, b[1] - 0.025, b[1] + 0.025, b[2] - 0.025, b[2] + 0.025, "frame", bevel=0.003,
                    tags=tg())
            cylinder(m, b + (-0.032, 0, 0), b + (0.032, 0, 0), 0.008, "chrome", 8)
            beam(m, b, b + np.array(out, dtype=np.float64) * 0.06, 0.06, 0.05, "frame", up=(0, 1, 0), bevel=0.006)
    # The floor, a plate across the chest at the cab's foot.
    w, fr, bk = chest_spec(CAB_FLOOR)
    ring = sring((0, CAB_FLOOR, 0), (1, 0, 0), (0, 0, -1), w - 0.025, (fr - 0.025, bk - 0.025), CHEST_E1, CHEST_E2, 24)
    polygon(m, ring, "frame", (0, 1, 0), "face", tg())
    for z in np.linspace(-0.12, 0.1, 5):
        box(m, -0.12, 0.12, CAB_FLOOR, CAB_FLOOR + 0.004, z - 0.006, z + 0.006, "rubber", bevel=0.001, tags=tg())
    # The saddle, a pad the pilot's chest rests on as they lean forward over it, and the pads for their knees.
    box(m, -0.035, 0.035, CAB_FLOOR, 0.45, 0.05, 0.17, "frame", bevel=0.01, tags=tg())
    obox(m, (0, 0.47, 0.11), ((1, 0, 0), (0, 1, 0.1), (0, -0.1, 1)), (0.06, 0.022, 0.07), "rubber", bevel=0.012)
    lean = unit((0, 0.55, -0.83))
    obox(m, (0, 0.6, -0.02), ((1, 0, 0), unit(np.cross(lean, (1, 0, 0))), lean), (0.05, 0.018, 0.06), "rubber", bevel=0.012)
    beam(m, (0, 0.45, 0.04), (0, 0.585, -0.005), 0.03, 0.03, "frame", up=(0, 0, -1), bevel=0.006)
    for s in (-1, 1):
        obox(m, (s * 0.07, 0.4, -0.06), ((1, 0, 0), (0, 0.5, -0.86), (0, 0.86, 0.5)), (0.03, 0.05, 0.015), "rubber", bevel=0.008)
        # Footrests behind.
        box(m, s * 0.05, s * 0.11, CAB_FLOOR + 0.02, CAB_FLOOR + 0.035, 0.12, 0.2, "frame", bevel=0.004, tags=tg())
    # A console each side, its top raked toward the pilot (the grips on their stalks out of its front, its switches and
    # screens, are `cockpit`'s).
    for s in (-1, 1):
        x0, x1 = s * 0.14, s * 0.21
        taper(m, "y", CAB_FLOOR, 0.52, (*ba.span(x0, x1), -0.12, 0.1), (*ba.span(x0, x1), -0.1, 0.06), "frame", bevel=0.01, tags=tg())


def canopy():
    """The canopy: the upper leaf, in its frame, built where it sits shut and moved to turn about its hinge. The glass
    is `canopy_glass`."""
    m = Mesh()
    inset = 0.11
    tg0, tg1 = TH0 + inset, TH1 - inset
    gy0, gy1 = CAB_SEAM + 0.03, CAB_Y1 - 0.045
    inside = (0, 0.75, 0.05)
    # The frame round the glass: down each side, along the bottom (the bar that closes on the deck), across the top.
    plate(m, leaf_grid(tg0 - 0.002, TH0, CAB_SEAM, CAB_Y1, 3, 10, 0.004), 0.02, "paint", inside, tags={"cuts": []})
    plate(m, leaf_grid(TH1, tg1 + 0.002, CAB_SEAM, CAB_Y1, 3, 10, 0.004), 0.02, "paint", inside)
    plate(m, leaf_grid(tg0, tg1, CAB_SEAM, gy0, 10, 2, 0.004), 0.024, "paint2", inside)
    plate(m, leaf_grid(tg0, tg1, gy1, CAB_Y1, 10, 3, 0.004), 0.02, "paint", inside)
    # A raised rim round the glass, dark.
    for a, b in ((leaf_grid(tg0, tg1, gy0, gy0, 10, 1, 0.012)[0], None), (leaf_grid(tg0, tg1, gy1, gy1, 10, 1, 0.012)[0], None)):
        for p, q in zip(a[:-1], a[1:]):
            beam(m, p, q, 0.012, 0.01, "frame", up=unit(p - np.array([0, p[1], 0.05])), bevel=0.002)
    for th in (tg0, tg1):
        col = [chest_pt(th, y, 0.012) for y in np.linspace(gy0, gy1, 6)]
        for p, q in zip(col[:-1], col[1:]):
            beam(m, p, q, 0.012, 0.01, "frame", up=unit(p - np.array([0, p[1], 0.05])), bevel=0.002)
    # A light down each side of the frame.
    for th in (TH0 + 0.05, TH1 - 0.05):
        a, b = chest_pt(th, 0.66, 0.026), chest_pt(th, 0.8, 0.026)
        light(m, a, b, 0.01, unit(a - np.array([0, a[1], 0.05])))
    # The latch tongues behind the lower bar, hooking down into their keepers on the deck.
    for s in (-1, 1):
        c = chest_pt(math.pi / 2 - s * 0.32, CAB_SEAM + 0.012, -0.03)
        box(m, c[0] - 0.02, c[0] + 0.02, CAB_SEAM - 0.012, CAB_SEAM + 0.03, c[2] - 0.008, c[2] + 0.012, "chrome", bevel=0.004, tags=tg())
    # Its two knuckles on the hinge, each on an arm down into the frame.
    h = CANOPY_HINGE
    for s in (-1, 1):
        x0, x1 = s * 0.026, s * 0.068
        cylinder(m, h + (min(x0, x1), 0, 0), h + (max(x0, x1), 0, 0), 0.016, "frame", 12)
        top = chest_pt(math.pi / 2 - s * 0.35, CAB_Y1 - 0.02, 0.0)
        beam(m, h + np.array([s * 0.047, 0, 0]), np.array([s * 0.047, top[1] - 0.02, top[2] + 0.005]), 0.036, 0.02, "frame", up=(0, 0, -1),
             bevel=0.005)
    # The rams' lugs on its inside, braced to the frame.
    for s in (-1, 1):
        lug = CANOPY_RAM[1] * (s, 1, 1)
        cylinder(m, lug + (-0.02, 0, 0), lug + (0.02, 0, 0), 0.012, "frame", 10)
        rim = chest_pt(TH0 if s > 0 else TH1, lug[1], -0.01)
        beam(m, lug, rim, 0.02, 0.016, "frame", up=(0, 1, 0), bevel=0.004)
    lugs = {"lugR": bm.r3(CANOPY_RAM[1] - h), "lugL": bm.r3(CANOPY_RAM[1] * (-1, 1, 1) - h)}
    return bm.shift(m, h), lugs


def canopy_glass():
    """The canopy's glass, by itself: its pilot looks through it, so for them it is not drawn."""
    m = Mesh()
    inset = 0.11
    plate(m, leaf_grid(TH0 + inset - 0.01, TH1 - inset + 0.01, CAB_SEAM + 0.025, CAB_Y1 - 0.04, 12, 8, -0.002), 0.012, "glass", (0, 0.75, 0.05))
    return bm.shift(m, CANOPY_HINGE), {}


def deck():
    """The deck: the lower leaf, built where it sits shut and moved to turn about its hinge. Shut, its outside is the
    chest's keel; let down, it lies flat on its two rams, and its inside, a flat tread, is the step the pilot stands on."""
    m = Mesh()
    inside = (0, 0.5, 0.05)
    plate(m, leaf_grid(TH0, TH1, CAB_Y0, CAB_SEAM, 12, 6), 0.02, "paint", inside,
          tags={"cuts": [((0, 0.5, 0), (0, 1, 0.3))]})
    # A grey panel down its keel, a light either side of it making a V.
    for s in (-1, 1):
        a, b = chest_pt(math.pi / 2 - s * 0.12, 0.44, 0.024), chest_pt(math.pi / 2 - s * 0.42, 0.56, 0.024)
        light(m, a, b, 0.011, unit(a - np.array([0, a[1], 0.05])))
    plate(m, leaf_grid(math.pi / 2 - 0.08, math.pi / 2 + 0.08, 0.41, 0.58, 4, 5, 0.012), 0.012, "paint2", inside)
    # The tread across its inside: chequered steel, a striped lip along its top edge (the front edge, let down).
    zt = -0.132
    xs = [chest_pt(TH0, y)[0] - 0.02 for y in (CAB_Y0 + 0.01, CAB_SEAM - 0.01)]
    taper(m, "y", CAB_Y0 + 0.008, CAB_SEAM - 0.008, (-xs[0], xs[0], zt - 0.012, zt), (-xs[1], xs[1], zt - 0.012, zt), "frame", bevel=0.004,
          tags=tg())
    for y in np.linspace(CAB_Y0 + 0.04, CAB_SEAM - 0.05, 6):
        box(m, -0.12, 0.12, y - 0.007, y + 0.007, zt, zt + 0.004, "rubber", bevel=0.001, tags=tg())
    box(m, -xs[1], xs[1], CAB_SEAM - 0.03, CAB_SEAM - 0.008, zt - 0.008, zt + 0.006, "paint2", bevel=0.003, tags=tg(hazard=True))
    # Its sides, closing the space between the shell and the tread.
    for s in (-1, 1):
        th = TH0 if s > 0 else TH1
        pts = [chest_pt(th, y, -0.02) for y in np.linspace(CAB_Y0 + 0.008, CAB_SEAM - 0.008, 4)]
        quad = [pts[0], pts[-1], np.array([s * xs[1], CAB_SEAM - 0.008, zt]), np.array([s * xs[0], CAB_Y0 + 0.008, zt])]
        polygon(m, quad, "frame", (s, 0, 0), "face", tg())
    # The latches' keepers along its top edge, the seal the canopy closes onto.
    for s in (-1, 1):
        c = chest_pt(math.pi / 2 - s * 0.32, CAB_SEAM - 0.01, -0.03)
        box(m, c[0] - 0.026, c[0] + 0.026, CAB_SEAM - 0.04, CAB_SEAM - 0.004, c[2] - 0.01, c[2] + 0.02, "frame", bevel=0.004, tags=tg())
        cylinder(m, c + (-0.022, -0.016, 0.004), c + (0.022, -0.016, 0.004), 0.006, "chrome", 8)
    # Its two knuckles on the hinge, between the hull's three, on arms up into the shell.
    d = DECK_HINGE
    for s in (-1, 1):
        x0, x1 = s * 0.03, s * 0.125
        cylinder(m, d + (min(x0, x1), 0, 0), d + (max(x0, x1), 0, 0), 0.017, "frame", 12)
        bot = chest_pt(math.pi / 2 - s * 0.3, CAB_Y0 + 0.02, -0.005)
        beam(m, d + np.array([s * 0.077, 0, 0]), np.array([s * 0.077, bot[1] + 0.02, bot[2] + 0.01]), 0.08, 0.022, "frame", up=(0, 0, -1),
             bevel=0.005)
    # The rams' lugs on its sides, by the hinge.
    for s in (-1, 1):
        lug = DECK_RAM[1] * (s, 1, 1)
        cylinder(m, lug + (-0.018, 0, 0), lug + (0.018, 0, 0), 0.013, "frame", 10)
        beam(m, lug, np.array([s * (xs[0] - 0.01), lug[1], zt - 0.006]), 0.024, 0.02, "frame", up=(0, 1, 0), bevel=0.004)
    lugs = {"lugR": bm.r3(DECK_RAM[1] - d), "lugL": bm.r3(DECK_RAM[1] * (-1, 1, 1) - d),
            "tread": bm.r3(np.array([0, (CAB_Y0 + CAB_SEAM) / 2, zt]) - d)}
    return bm.shift(m, d), lugs


def ram(sleeve, rod, r):
    """A ram's sleeve (from the eye it turns on at its base, the origin, out along -Z) and its rod (from its eye on the
    lug, out along -Z into the sleeve)."""
    b = Mesh()
    cylinder(b, (-0.02, 0, 0), (0.02, 0, 0), r * 0.9, "frame", 10)
    lathe(b, (0, 0, -0.012), (0, 0, -1), [(0, r * 0.7), (0.014, r), (sleeve - 0.02, r), (sleeve - 0.02, r * 1.18), (sleeve, r * 1.18),
                                         (sleeve, r * 0.62)], "frame", 12)
    cylinder(b, (0, r, -0.03), (0, r, -sleeve + 0.03), 0.004, "rubber", 6)
    d = Mesh()
    cylinder(d, (-0.016, 0, 0), (0.016, 0, 0), r * 0.75, "frame", 10)
    lathe(d, (0, 0, -0.01), (0, 0, -1), [(0, r * 0.5), (rod, r * 0.5)], "chrome", 10)
    return (b, {"end": [0, 0, -sleeve]}), (d, {"end": [0, 0, -rod]})


# MARK: the cab's inside (`Docs/COCKPIT-ENTRY.md`, "Inside SYLVARA's cab")
#
# What the pilot sees, leaning forward over the saddle: the glass, and under its lower edge the instrument binnacle, as
# on a racing motorbike. The binnacle, a display on each of the canopy's side pillars and the canopy's release handle
# ride on the canopy (`dash`), so they swing up and out of the way in with it; the two grips (the right the stick, its
# trigger under the forefinger; the left the throttle, a twist grip) and the switches on the side consoles stay put
# (`cockpit`). Human sized: 1 unit is 3 m, so a grip is 0.04 long and 0.013 across.

# Screens and lamps (build_mech.py's "glow" charts) are lit too: their pictures go into the map of what glows that
# build_mech_anvil.py's `write` makes, at the first mech's strength.
_glow_by_material = ba.glow_maps


def _glow_with_screens(mesh, size, maps):
    glow, lit = _glow_by_material(mesh, size, maps)
    screens = bm.glow_map(mesh, maps)
    if screens is not None:
        on = np.isin(maps[0], [k for k, ch in enumerate(mesh.charts) if "glow" in ch.tags])
        glow[on] = screens[on] * (bm.GLOW_STRENGTH / ba.EMISSIVE_STRENGTH)
        lit = lit | on
    return glow, lit


ba.glow_maps = _glow_with_screens

# The binnacle's face, with the canopy shut: under the glass's lower edge as the pilot sees it, between the grips,
# turned to face their eye. Low enough that, looking ahead, its top is in the bottom fifth of the view (about 82% of
# the way down); forward enough to leave about 6 cm over the pilot's hands on the grips.
BINNACLE = np.array([0.0, 0.640, -0.222])
BINNACLE_HALF = (0.105, 0.05)
GRIPS = 0.085, 0.6, -0.15


def _facing(at, toward, half=None):
    """A face at `at` turned to look at `toward`: (centre, across, up, out), as build_mech.py's helpers take it."""
    R, U, N = bm._axes_facing(np.asarray(toward, dtype=np.float64) - at)
    return (np.asarray(at, dtype=np.float64), R, U, N)


def _dial(m, F, x, v, r, ink, seed):
    """A round gauge: a bezel ring (open in the middle: build_mech.py's `_dial_model` caps it over its face) round a
    face that glows."""
    c, R, U, N = F
    at = bm._on(F, x, v)
    lathe(m, at, N, [(0, r + 0.005), (0.006, r + 0.005), (0.006, r + 0.001)], "frame", 20, caps=False, ref=U)
    ring = [at + N * 0.003 + R * (r * math.cos(a)) + U * (r * math.sin(a)) for a in np.linspace(0, 2 * np.pi, 20, endpoint=False)]
    polygon(m, ring, "screen", N, tags={"glow": {"kind": "dial", "c": at + N * 0.003, "r": R, "u": U, "w": r, "h": r, "ink": ink, "seed": seed},
                                        "bolts": False})


def dash():
    """What rides on the canopy, inside: the instrument binnacle, a display on each side pillar, the release handle.
    Built where it sits shut, then moved to turn about the canopy's hinge."""
    m = Mesh()
    F = _facing(BINNACLE, SEAT_EYE)
    c, R, U, N = F
    hw, hh = BINNACLE_HALF
    # Its body and the two brackets it hangs by from the canopy's lower bar. (No cowl over the top: it stood up into the
    # pilot's view.)
    # Its top no higher than the gauges need (`TOP_IN` off the full height), so it stays low in the pilot's view.
    TOP_IN = 0.012
    obox(m, c - N * 0.02 - U * (TOP_IN / 2), (R, U, N), (hw, hh - TOP_IN / 2, 0.02), "panel", bevel=0.008)
    obox(m, c - N * 0.045 - U * (0.006 + TOP_IN / 2), (R, U, N), (hw - 0.012, hh - 0.01 - TOP_IN / 2, 0.016), "frame", bevel=0.008)
    for sx in (-1, 1):
        a = c + R * (sx * 0.07) - N * 0.05
        bar = chest_pt(math.pi / 2 - sx * 0.27, CAB_SEAM + 0.02, -0.03)
        bm._strut(m, a, bar, 0.014, 0.008, "frame", side=(1, 0, 0))
        cylinder(m, bar + (-0.012, 0, 0), bar + (0.012, 0, 0), 0.007, "chrome", 8)
    # Along the bottom, under the radar: the warning lamps, a master caution lamp at each end. (Along the top, they and
    # their glow stood up into the pilot's view ahead.)
    inks = [bm.AMBER, bm.PHOSPHOR, bm.CYAN, bm.PHOSPHOR, bm.AMBER, bm.PHOSPHOR, bm.CYAN, bm.PHOSPHOR, bm.ALARM]
    levels = [0.2, 1, 1, 0.15, 1, 1, 0.12, 1, 0.15]
    for k, (ink, lv) in enumerate(zip(inks, levels)):
        bm._lamp(m, F, -0.064 + 0.016 * k, -hh + 0.007, 0.0062, 0.0034, ink, lv)
    # The main display (the ground ahead, as radar), a dial each side of it, a keypad and knob under them.
    bm._mfd(m, F, 0.0, -0.006, 0.042, 0.024, "radar", bm.CYAN, 31)
    for sx in (-1, 1):
        _dial(m, F, sx * 0.083, 0.013, 0.0115, bm.WHITE, 33 + sx)
        _dial(m, F, sx * 0.083, -0.021, 0.0115, bm.AMBER if sx > 0 else bm.CYAN, 36 + sx)
    # A display either side of the binnacle, on struts from the canopy's lower bar, turned to the pilot: the drive on
    # the left, the rifle on the right, three lamps under each.
    for sx in (-1, 1):
        P = _facing(np.array([sx * 0.142, 0.662, -0.198]), SEAT_EYE)
        obox(m, P[0] - P[3] * 0.012, P[1:], (0.022, 0.04, 0.012), "panel", bevel=0.005)
        bm._glow_quad(m, P, 0.0, 0.008, 0.015, 0.024, 0.0015, {"kind": "status", "ink": bm.PHOSPHOR if sx < 0 else bm.AMBER, "seed": 40 + sx})
        for k in range(3):
            bm._lamp(m, P, -0.011 + 0.011 * k, -0.027, 0.004, 0.0032, [bm.PHOSPHOR, bm.AMBER, bm.CYAN][k], 1 if k != 1 else 0.15)
        bar = chest_pt(math.pi / 2 - sx * 0.55, CAB_SEAM + 0.02, -0.03)
        bm._strut(m, P[0] - P[3] * 0.022 - P[2] * 0.02, bar, 0.01, 0.006, "frame", side=(1, 0, 0))
    # The release handle under the canopy's top, by its hinge: pulled, it unlatches the canopy by hand.
    hnd = chest_pt(math.pi / 2, CAB_Y1 - 0.035, -0.045)
    for sx in (-1, 1):
        cylinder(m, hnd + (sx * 0.02, 0.015, 0), hnd + (sx * 0.02, 0, 0), 0.003, "chrome", 8)
    obox(m, hnd, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.028, 0.005, 0.006), "frame", bevel=0.002, tags={"hazard": True})
    return bm.shift(m, CANOPY_HINGE), {}


def _grip(m, g, s):
    """A handlebar grip on its stalk out of the console's front: ribbed rubber, a bar-end weight."""
    beam(m, np.array([s * 0.175, 0.5, -0.1]), g + np.array([s * 0.028, -0.004, 0.006]), 0.016, 0.014, "frame", up=(0, 1, 0), bevel=0.004)
    inner, outer = g - np.array([s * 0.022, 0, 0]), g + np.array([s * 0.022, 0, 0])
    cylinder(m, outer, outer + (s * 0.008, 0, 0), 0.0075, "frame", 10)
    cylinder(m, inner, outer, 0.0062, "rubber", 12)
    for k in range(5):
        x = inner + (outer - inner) * (0.1 + 0.2 * k)
        cylinder(m, x - (s * 0.002, 0, 0), x + (s * 0.002, 0, 0), 0.0068, "rubber", 12)
    lathe(m, inner, (-s, 0, 0), [(0, 0.0068), (0.006, 0.0068), (0.006, 0.0)], "chrome", 10)
    return inner, outer


def cockpit():
    """What stays in the cab: the grips (the stick on the right, the throttle on the left) and the side consoles'
    switches and screens."""
    m = Mesh()
    gx, gy, gz = GRIPS
    # The stick: its grip pivots on a gimbal in a rubber boot at the stalk's end; a hat switch under the thumb, a button
    # by it, the trigger a lever under the forefinger, red.
    g = np.array([gx, gy, gz])
    inner, outer = _grip(m, g, 1)
    lathe(m, outer + (0.008, -0.003, 0.004), (1, 0, 0), [(0, 0.012), (0.006, 0.011), (0.012, 0.0075)], "rubber", 12)
    hat = inner + np.array([0.006, 0.0075, 0.0])
    lathe(m, hat, (0, 1, 0), [(0, 0.0035), (0.003, 0.0035), (0.005, 0.002)], "frame", 8)
    obox(m, hat + (0.012, 0.0, 0.0), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.003, 0.002, 0.003), "frame", bevel=0.001)
    trig = inner + np.array([0.012, -0.004, -0.011])
    bm._strut(m, trig, trig + np.array([0.022, -0.002, -0.006]), 0.0035, 0.0018, "red", side=(0, 1, 0))
    # The throttle: a twist grip, its collar with two thumb buttons (boost, jump), and a lever in front for the jets.
    g = np.array([-gx, gy, gz])
    inner, outer = _grip(m, g, -1)
    collar = inner + np.array([-0.002, 0, 0])
    cylinder(m, collar, collar + (0.014, 0, 0), 0.0085, "panel", 12)
    for k, dz in enumerate((0.004, -0.004)):
        cylinder(m, collar + (0.007, 0.0075, dz), collar + (0.007, 0.0105, dz), 0.0028, "rubber" if k else "red", 8)
    piv = collar + np.array([0.008, 0.0, -0.012])
    cylinder(m, piv + (0, -0.003, 0), piv + (0, 0.003, 0), 0.004, "panel", 8)
    bm._strut(m, piv, piv + np.array([-0.045, -0.002, -0.008]), 0.0032, 0.0016, "panel", side=(0, 1, 0))
    # On each console's top: a screen on a pod at its front, raked up toward the pilot, then switches, knobs and a label.
    for s in (-1, 1):
        top = (np.array([s * 0.175, 0.52, 0.0]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]))
        pod = np.array([s * 0.175, 0.54, -0.055])
        P = _facing(pod, SEAT_EYE)
        obox(m, pod - P[3] * 0.012, P[1:], (0.03, 0.022, 0.012), "panel", bevel=0.004)
        bm._glow_quad(m, P, 0.0, 0.0, 0.022, 0.015, 0.0015, {"kind": "engine" if s < 0 else "status", "ink": bm.PHOSPHOR if s < 0 else bm.AMBER,
                                                           "seed": 50 + s})
        for k in range(3):
            bm._toggle(m, top, -0.016 + 0.016 * k, -0.005, 1, guard=s > 0)
        bm._knob(m, top, -0.012, -0.03, 0.007)
        bm._knob(m, top, 0.012, -0.03, 0.007)
        bm._label(m, top, 0.0, -0.05, "ARM" if s > 0 else "JETS", 0.0065)
    return m, {}


# MARK: the left arm and its hand (`Slipstream/Game/MechBoardingSylvara.swift`)
#
# The left arm bends at the elbow and the wrist, so that it can steady the rifle and also reach down for its pilot. The
# hand's palm is broad enough to stand on; its three fingers turn about the palm's outer edge, curled up the rifle's side
# as it steadies it, flat to take its pilot on, half up as a rail to hold them.

ARM_L_UPPER, ARM_L_FORE = 0.64, 0.72
HAND_X = RIFLE_X + 2 * SHOULDER[0]
PALM = (HAND_X - 0.17, HAND_X + 0.11, RIFLE_Y - 0.175, RIFLE_Y - 0.125, SUPPORT_Z - 0.235, SUPPORT_Z + 0.015)
PALM_MID = (PALM[4] + PALM[5]) / 2
WRIST = np.array([PALM[0] - 0.02, RIFLE_Y - 0.15, PALM_MID])
FINGER_Z = [PALM_MID + 0.08, PALM_MID, PALM_MID - 0.08]
FINGER_LEN = 0.19
STAND = np.array([(PALM[0] + PALM[1]) / 2, PALM[3], (PALM[4] + PALM[5]) / 2])


def left_elbow():
    return ik(np.array([0.0, -0.05, 0.0]), WRIST, ARM_L_UPPER, ARM_L_FORE, (-1, -0.7, 0.25))


def torso():
    m = Mesh()
    # The waist: grey, in bands.
    loft(m, shell_y(ABDOMEN, e1=(2.2, 2.2), e2=(2.4, 2.4), n=20), "paint2",
         tags={"cuts": [((0, 0.02, 0), (0, 1, 0)), ((0, 0.1, 0), (0, 1, 0))]})
    # The chest: swept to a keel in front, narrow at the bottom, a panel line across it. Its front is open from the
    # bottom of the ribs to the throat for the cab's two leaves (`canopy`, `deck`): what stays is the shell round them,
    # its edge thick where they close on it.
    at, normal = surface(CHEST, CHEST_E1, CHEST_E2)
    R = chest_rings()
    lo = [i for i, y in enumerate(CAB_ROWS) if y <= CAB_Y0 + 1e-6]
    loft(m, [R[i] for i in lo], "paint2", caps=(True, False), rims=(True, False))
    band = [i for i, y in enumerate(CAB_ROWS) if y >= CAB_Y0 - 1e-6]
    cols = list(range(CAB_J1, CAB_N)) + list(range(0, CAB_J0 + 1))
    G = np.array([[R[i][j] for j in cols] for i in band])
    plate(m, G, 0.018, "paint2", (0, 0.6, 0.02), tags={"cuts": [((0, 0.47, 0), (0, 1, 0.5))]})
    top = R[-1]
    polygon(m, top, "paint2", (0, 1, 0), "cap", tg())
    polygon(m, top * (0.97, 1, 0.97) + np.array([0, -0.006, 0.0]), "frame", (0, -1, 0), "cap", tg())
    # A plate either side of the opening, sweeping down to a point under it, a light along each: the two making the V
    # the chest's plates always made, now framing the cab.
    for s in (-1, 1):
        M, sx = on(at, normal, s * 0.3, 0.62, 0.012, (s, 0, 0), yhint=(-s * 0.25, 1, 0))
        fin(m, mirror([(-0.055, 0.2), (0.07, 0.22), (0.08, 0.0), (0.0, -0.2), (-0.06, -0.12)], sx), M, 0.034, "paint",
            bevel=0.012, tags={"cuts": [((0, 0.07, 0), (0, 1, 0))]})
        # The plate over the side of the ribs, under the arm.
        M2, sx2 = on(at, normal, s * 0.3, 0.4, 0.012, (s, 0, 0))
        fin(m, mirror([(-0.06, 0.1), (0.07, 0.12), (0.06, -0.1), (-0.04, -0.08)], sx2), M2, 0.03, "paint", bevel=0.01)
        n = normal(s * 0.3, 0.62)
        light(m, at(s * 0.27, 0.48) + n * 0.03, at(s * 0.31, 0.74) + n * 0.03, 0.012, n)
    # The core, in a pointed plate under the cab, down over the waist.
    M, _ = on(at, normal, 0.0, 0.27, 0.02, (1, 0, 0))
    fin(m, [(-0.1, 0.09), (0.1, 0.09), (0.085, -0.04), (0, -0.19), (-0.085, -0.04)], M, 0.036, "paint2", bevel=0.01)
    core = M[:3, 3] + M[:3, 2] * 0.02 + M[:3, 1] * 0.02
    lathe(m, core, M[:3, 2], [(0, 0.035), (0.006, 0.035), (0.016, 0.0)], "glow", 4, caps=False, tags={"glow_core": True})
    cab_hardware(m)
    # The collar: the neck, dark (from the top of the cab), and a guard rising each side of it.
    lathe(m, (0, CAB_ROWS[-1] - 0.004, 0.01), (0, 1, 0), [(0, 0.1), (0.03, 0.09), (0.09, 0.075), (0.11, 0.07)], "frame", 18)
    for s in (-1, 1):
        M = frame((s * 0.15, 0.9, 0.0), (0, 0, -1), (s * 0.3, 1, 0))
        fin(m, [(-0.11, -0.06), (0.1, -0.06), (0.08, 0.05), (-0.07, 0.1)], M, 0.03, "paint2", bevel=0.008)
    # The head: a tall helmet, pointed in front and swept up behind to its crest.
    loft(m, shell_y(HEAD, e1=HEAD_E1, e2=HEAD_E2, n=24), "paint",
         tags={"cuts": [((0, 1.18, 0), (0, 1, 0.6)), ((0.075, 0, 0), (1, 0, 0.2)), ((-0.075, 0, 0), (1, 0, -0.2))]})
    hat, hnormal = surface(HEAD, HEAD_E1, HEAD_E2)
    # The face: dark and narrow, coming to a point at the chin, framed by white cheek guards; two blue eyes slanting up
    # and out; a brow over them pointed down between them.
    M, _ = on(hat, hnormal, 0.0, 1.035, 0.006, (1, 0, 0))
    fin(m, [(-0.078, 0.04), (0.078, 0.04), (0.052, -0.04), (0, -0.078), (-0.052, -0.04)], M, 0.014, "glass", bevel=0.004)
    for s in (-1, 1):
        n = hnormal(s * 0.04, 1.06)
        light(m, hat(s * 0.014, 1.052) + n * 0.012, hat(s * 0.07, 1.072) + n * 0.012, 0.018, n, "visor")
        M, sx = on(hat, hnormal, s * 0.088, 1.0, 0.012, (s, 0, 0))
        fin(m, mirror([(-0.028, 0.065), (0.04, 0.05), (0.035, -0.05), (-0.022, -0.075)], sx), M, 0.022, "paint", bevel=0.006)
    M, _ = on(hat, hnormal, 0.0, 1.1, 0.016, (1, 0, 0))
    fin(m, [(-0.13, 0.035), (0.13, 0.035), (0.1, -0.01), (0, -0.048), (-0.1, -0.01)], M, 0.03, "paint", bevel=0.009)
    # The crest, from the brow up and back to a point.
    M = frame((0, 0, 0), (0, 0, -1), (0, 1, 0))
    fin(m, [(0.16, 1.15), (0.07, 1.32), (-0.13, 1.43), (-0.08, 1.28), (0.07, 1.13)], M, 0.032, "paint", bevel=0.009)
    M2 = M.copy()
    fin(m, [(0.12, 1.19), (0.06, 1.3), (-0.08, 1.38), (-0.05, 1.29), (0.06, 1.18)], M2, 0.04, "paint2", bevel=0.006)
    # The ears: two long fins each side, swept up and back.
    for s in (-1, 1):
        spike(m, (s * 0.12, 1.1, 0.03), (s * 0.27, 1.41, 0.35), 0.09, 0.022, (s, -0.1, 0.1), "paint", back=0.55)
        spike(m, (s * 0.125, 1.04, 0.06), (s * 0.23, 1.18, 0.33), 0.065, 0.018, (s, -0.1, 0.1), "paint2", back=0.55)
        light(m, (s * 0.14, 1.12, 0.06), (s * 0.18, 1.22, 0.17), 0.009, (s, -0.2, 0))
    # Shoulder sockets.
    for s in (-1, 1):
        lathe(m, (s * 0.3, SHOULDER[1], SHOULDER[2]), (s, 0, 0), [(0, 0.13), (0.06, 0.13), (0.06, 0.1), (0.16, 0.1)], "frame", 24,
              cap_tags={"boltcircle": (0.07, 6)})
    # The thruster pack on the back, its two nozzles pointing down and back, blue inside.
    pack = [(0.36, 0.11, 0.06, 0.05, 0.2), (0.44, 0.17, 0.06, 0.1, 0.2), (0.6, 0.2, 0.06, 0.13, 0.2), (0.76, 0.19, 0.06, 0.12, 0.2),
            (0.86, 0.13, 0.06, 0.07, 0.19)]
    loft(m, [sring((0, y, zc), (1, 0, 0), (0, 0, 1), w, (b, f), (2.6, 2.2), (2.6, 2.2), 20) for y, w, f, b, zc in pack], "paint2",
         tags={"cuts": [((0, 0.66, 0), (0, 1, 0))]})
    nd = unit((0, -0.75, 0.66))
    for s in (-1, 1):
        p0 = np.array(NOZZLE) * (s, 1, 1) - nd * 0.13
        lathe(m, p0, nd, [(0, 0.07), (0.03, 0.075), (0.03, 0.065), (0.13, 0.075), (0.13, 0.062), (0.06, 0.045), (0.06, 0.0)],
              ["frame", "frame", "gunmetal", "gunmetal", "glow", "glow"], 16, caps=False)
    # The wing mounts.
    for s in (-1, 1):
        r = np.array(WING_ROOT) * (s, 1, 1)
        lathe(m, r - np.array([0, 0, 0.1]), (0, 0, 1), [(0, 0.08), (0.06, 0.08)], "frame", 16)
        box(m, *ba.span(s * 0.1, s * 0.3), 0.77, 0.91, 0.12, 0.2, "frame", bevel=0.015, tags=tg())
    points = {"shoulderL": [-SHOULDER[0], SHOULDER[1], SHOULDER[2]], "shoulderR": list(SHOULDER), "eye": list(EYE),
              "back": [0, NOZZLE[1], NOZZLE[2]], "nozzleR": list(NOZZLE), "wingL": [-WING_ROOT[0], WING_ROOT[1], WING_ROOT[2]],
              "wingR": list(WING_ROOT), "seat": list(SEAT_EYE), "canopyHinge": list(CANOPY_HINGE), "deckHinge": list(DECK_HINGE)}
    return m, points


THIGH_SHELL = [(-0.06, 0.16, 0.16, 0.14), (-0.2, 0.195, 0.23, 0.17), (-0.4, 0.185, 0.22, 0.16), (-0.58, 0.155, 0.18, 0.13),
               (-0.7, 0.12, 0.13, 0.1), (-0.76, 0.085, 0.085, 0.075)]
SHIN_SHELL = [(-0.1, 0.115, 0.12, 0.13), (-0.24, 0.14, 0.145, 0.2), (-0.42, 0.145, 0.15, 0.195), (-0.62, 0.13, 0.14, 0.14),
              (-0.8, 0.125, 0.14, 0.1), (-0.9, 0.105, 0.115, 0.085)]


def thigh():
    m = Mesh()
    lathe(m, (-0.1, 0, 0), (1, 0, 0), [(0, 0.1), (0.02, 0.115), (0.18, 0.115), (0.2, 0.1)], "frame", 20,
          cap_tags={"boltcircle": (0.065, 6)})
    beam(m, (0, -0.04, 0), (0, -THIGH + 0.06, 0), 0.13, 0.13, "frame", up=(0, 0, -1))
    e1, e2 = (1.8, 2.2), (2.4, 2.4)
    loft(m, shell_y(THIGH_SHELL, e1=e1, e2=e2), "paint", tags={"cuts": [((0, -0.44, 0), (0, 1, 0.2)), ((0, -0.2, 0), (0, 1, -0.35)),
                                                                    ((0, -0.64, 0), (0, 1, 0.3)), ((0.1, 0, 0), (1, 0, 0)), ((-0.1, 0, 0), (1, 0, 0))]})
    at, normal = surface(THIGH_SHELL, e1, e2)
    # A plate down the front, grey, a light in it.
    M, _ = on(at, normal, 0.0, -0.3, 0.014, (1, 0, 0))
    fin(m, [(-0.09, 0.15), (0.09, 0.15), (0.095, -0.06), (0, -0.18), (-0.095, -0.06)], M, 0.026, "paint2", bevel=0.008)
    a = M[:3, 3] + M[:3, 2] * 0.013
    light(m, a + M[:3, 1] * 0.08 - M[:3, 0] * 0.04, a + M[:3, 1] * 0.08 + M[:3, 0] * 0.04, 0.011, M[:3, 2])
    # Grey plates down both flanks, a light in each.
    for sd in (-1, 1):
        M = frame((sd * 0.19, -0.36, -0.01), (0, 0, -1), (-sd * 0.12, 1, 0))
        fin(m, [(-0.1, 0.16), (0.12, 0.13), (0.1, -0.17), (-0.07, -0.22)], M, 0.03, "paint2", bevel=0.009)
        out = np.array([sd, 0.0, 0.0])
        light(m, (sd * 0.208, -0.3, -0.05), (sd * 0.208, -0.38, -0.05), 0.011, out)
    # The knee knuckle.
    lathe(m, (-0.095, -THIGH, 0), (1, 0, 0), [(0, 0.08), (0.015, 0.095), (0.175, 0.095), (0.19, 0.08)], "frame", 20,
          cap_tags={"boltcircle": (0.055, 6)})
    return m, {"knee": [0, -THIGH, 0]}


def shin():
    m = Mesh()
    lathe(m, (-0.085, 0, 0), (1, 0, 0), [(0, 0.075), (0.17, 0.075)], "frame", 18)
    beam(m, (0, -0.05, 0), (0, -SHIN + 0.05, 0), 0.11, 0.11, "frame", up=(0, 0, -1))
    e1, e2 = (1.5, 2.2), (2.3, 2.2)
    loft(m, shell_y(SHIN_SHELL, e1=e1, e2=e2), "paint", tags={"cuts": [((0, -0.54, 0), (0, 1, -0.25)), ((0, -0.28, 0), (0, 1, 0.3)),
                                                                   ((0, -0.76, 0), (0, 1, -0.2)), ((0.085, 0, 0), (1, 0, 0.3)), ((-0.085, 0, 0), (1, 0, -0.3))]})
    # The knee guard: pointed above the knee, a light in it.
    M = frame((0, 0.0, -0.135), (1, 0, 0), (0, 1, 0))
    fin(m, [(0, 0.24), (0.115, 0.1), (0.1, -0.16), (-0.1, -0.16), (-0.115, 0.1)], M, 0.045, "paint", bevel=0.013)
    out = -M[:3, 2] if M[2, 2] > 0 else M[:3, 2]
    a = M[:3, 3] + out * 0.023
    light(m, a + M[:3, 1] * 0.03 - M[:3, 0] * 0.035, a + M[:3, 1] * 0.03 + M[:3, 0] * 0.035, 0.011, out)
    # A grey plate down the shin, with a light low down.
    at, normal = surface(SHIN_SHELL, e1, e2)
    M, _ = on(at, normal, 0.0, -0.5, 0.012, (1, 0, 0))
    fin(m, [(-0.06, 0.2), (0.06, 0.2), (0.07, -0.16), (0, -0.24), (-0.07, -0.16)], M, 0.022, "paint2", bevel=0.007)
    a = M[:3, 3] + M[:3, 2] * 0.012
    light(m, a - M[:3, 1] * 0.1, a - M[:3, 1] * 0.17, 0.011, M[:3, 2])
    # Grey plates over the calf's flanks, and a white fin down its back.
    for sd in (-1, 1):
        M = frame((sd * 0.142, -0.36, 0.05), (0, 0, -1), (sd * 0.1, 1, 0))
        fin(m, [(-0.08, 0.14), (0.12, 0.12), (0.1, -0.12), (-0.1, -0.16)], M, 0.026, "paint2", bevel=0.008)
    M = frame((0, -0.36, 0.2), (0, 1, 0.05), (0, 0, 1))
    fin(m, [(-0.18, -0.02), (0.18, -0.02), (0.14, 0.04), (-0.12, 0.05)], M, 0.05, "paint", bevel=0.012)
    # The calf jet's nozzle, under the swell of the calf.
    jd = unit((0, -0.82, 0.57))
    p0 = np.array(CALF_JET) - jd * 0.1
    lathe(m, p0, jd, [(0, 0.065), (0.02, 0.07), (0.02, 0.06), (0.1, 0.07), (0.1, 0.056), (0.05, 0.038), (0.05, 0.0)],
          ["frame", "frame", "gunmetal", "gunmetal", "glow", "glow"], 14, caps=False)
    # Guards flaring out over the ankle.
    for s in (-1, 1):
        M = frame((s * 0.125, -0.82, 0.0), (0, 0, -1), (-s * 0.35, 1, 0))
        fin(m, [(-0.1, 0.09), (0.11, 0.07), (0.15, -0.11), (-0.07, -0.13)], M, 0.028, "paint2", bevel=0.008)
    lathe(m, (-0.08, -SHIN, 0), (1, 0, 0), [(0, 0.07), (0.16, 0.07)], "frame", 18, cap_tags={"boltcircle": (0.045, 5)})
    return m, {"ankle": [0, -SHIN, 0], "jet": list(CALF_JET)}


def foot():
    m = Mesh()
    for s in (-1, 1):
        box(m, *ba.span(s * 0.08, s * 0.12), -0.13, 0.0, -0.08, 0.08, "frame", bevel=0.012, tags=tg())
    cylinder(m, (-0.13, 0, 0), (0.13, 0, 0), 0.045, "chrome", 12)
    # The foot: a high heel, and long and pointed, its top sweeping down to the toe.
    spec = [(0.12, 0.07, -0.1, 0.06, 0.1), (0.04, 0.11, -0.1, 0.09, 0.11), (-0.08, 0.125, -0.13, 0.08, 0.085),
            (-0.24, 0.115, -0.165, 0.05, 0.05), (-0.38, 0.08, -0.185, 0.03, 0.03), (-0.48, 0.035, -0.195, 0.013, 0.02),
            (-0.52, 0.0, -0.2, 0.0, 0.0)]
    loft(m, [sring((0, yc, z), (1, 0, 0), (0, 1, 0), w, (top, bot), (2.2, 1.8), (2.6, 2.6), 20) for z, w, yc, top, bot in spec], "paint",
         tags={"cuts": [((0, 0, -0.2), (0, 0.3, 1))]})
    # A grey plate over the instep with a light, the spur at the heel, and the sole.
    M = frame((0, -0.05, -0.15), (1, 0, 0), (0, 0.4, -1))
    fin(m, [(-0.07, 0.09), (0.07, 0.09), (0.06, -0.07), (0, -0.12), (-0.06, -0.07)], M, 0.02, "paint2", bevel=0.006)
    light(m, (0, -0.03, -0.1), (0, -0.07, -0.2), 0.011, (0, 1, -0.4))
    M = frame((0, -0.08, 0.12), (0, 0, -1), (0, 1, 0))
    fin(m, [(0.03, 0.06), (-0.04, -0.09), (-0.22, 0.02), (-0.13, 0.07)], M, 0.032, "paint2", bevel=0.008)
    M = frame((0, -ANKLE + 0.012, 0), (1, 0, 0), (0, 0, -1))
    fin(m, [(-0.11, -0.14), (0.11, -0.14), (0.12, 0.22), (0.07, 0.42), (0, 0.49), (-0.07, 0.42), (-0.12, 0.22)], M, 0.024, "rubber",
        bevel=0.006)
    return m, {"sole": [0, -ANKLE, 0]}


def pauldron(m, s):
    """The shoulder bearing and a round pauldron over it, a plate under that; s = +1 for the right arm, -1 the left."""
    lathe(m, (s * -0.04, 0, 0), (s, 0, 0), [(0, 0.12), (0.13, 0.12)], "frame", 20)
    th = np.linspace(0, 1.72, 9)
    ph = np.linspace(-1.95, 1.95, 15)
    T, P = np.meshgrid(th, ph, indexing="ij")
    axes = ((s * 0.3, 1, 0), (s, -0.3, 0), (0, 0, -1))
    c = np.array([s * 0.07, 0.01, 0.0])
    radii = (0.19, 0.23, 0.23)
    plate(m, ellipsoid(c, axes, radii, T, P), 0.03, "paint", c,
          tags={"cuts": [(c, (0, 0.35, -1)), (c + np.array([0, 0.09, 0]), (0, 1, 0)), (c + np.array([s * 0.12, 0, 0]), (1, -0.3, 0))]})
    M = frame((s * 0.27, -0.17, 0.0), (0, 0, -1), (s * -0.3, 1, 0))
    fin(m, [(-0.15, 0.07), (0.17, 0.07), (0.14, -0.1), (-0.12, -0.12)], M, 0.03, "paint2", bevel=0.009)
    # A light on its front.
    a = ellipsoid(c, axes, radii, np.array(1.15), np.array(1.05))
    b = ellipsoid(c, axes, radii, np.array(1.35), np.array(1.25))
    light(m, a, b, 0.012, unit((a + b) / 2 - c))


def arm(m, s, hand, la, lb, pole):
    """The arm from the shoulder to the hand: frame and shell to the elbow, the elbow knuckle, the forearm's shell with
    a guard swept back past the elbow. Returns the elbow."""
    sh = np.array([0.0, -0.05, 0.0])
    elbow = ik(sh, hand, la, lb, pole)
    beam(m, sh, elbow, 0.11, 0.11, "frame", up=(0, 0, -1))
    d1 = unit(elbow - sh)
    side = unit(np.cross(d1, (0, 0, -1)))
    up = np.cross(side, d1)
    rings = [sring(sh + d1 * f * la, side, up, r, r, 2.2, 2.2, 10) for f, r in ((0.14, 0.08), (0.32, 0.098), (0.7, 0.092), (0.9, 0.075))]
    loft(m, rings, "paint", facet=True)
    d2 = unit(hand - elbow)
    axis = unit(np.cross(d1, d2)) if np.linalg.norm(np.cross(d1, d2)) > 1e-3 else side
    lathe(m, elbow - axis * 0.075, axis, [(0, 0.075), (0.15, 0.075)], "frame", 16)
    L2 = np.linalg.norm(hand - elbow)
    side2 = unit(np.cross(d2, (0, 1, 0)))
    up2 = np.cross(side2, d2)
    rings = [sring(elbow + d2 * f * L2, side2, up2, w, (h, h * 0.9), (1.6, 1.6), (2.0, 2.0), 10)
             for f, w, h in ((0.1, 0.075, 0.075), (0.32, 0.11, 0.105), (0.65, 0.1, 0.092), (0.88, 0.072, 0.07))]
    loft(m, rings, "paint", facet=True, tags={"cuts": [(elbow + d2 * 0.5 * L2, d2), (elbow + d2 * 0.78 * L2, d2), (elbow, side2)]})
    spike(m, elbow + d2 * 0.3 * L2 + side2 * 0.09, elbow - d2 * 0.16 + side2 * 0.05, 0.1, 0.024, side2, "paint2", back=0.6)
    light(m, elbow + d2 * 0.42 * L2 + up2 * 0.097, elbow + d2 * 0.6 * L2 + up2 * 0.093, 0.011, up2)
    return elbow


def arm_rifle():
    m = Mesh()
    s = 1
    pauldron(m, s)
    ax, ay = RIFLE_X, RIFLE_Y
    hand = np.array([ax + 0.01, ay - 0.2, GRIP_Z + 0.04])
    arm(m, s, hand + np.array([0.0, 0.05, 0.06]), 0.5, 0.5, (1, -0.2, 0.8))
    # The hand round the grip.
    box(m, ax - 0.06, ax + 0.07, ay - 0.27, ay - 0.12, GRIP_Z - 0.06, GRIP_Z + 0.08, "frame", bevel=0.02, tags=tg())
    rifle(m, ax, ay)
    points = {"muzzle": [ax, ay, MUZZLE_Z], "laser": [ax, ay + LASER_DY, LASER_Z], "scope": [ax, ay + 0.26, -0.8]}
    return m, points


def rifle(m, ax, ay):
    """The sniper rifle along -Z through (ax, ay)."""
    # The stock: a butt pad at the shoulder, a body tapering into the receiver, a cheek rest on top.
    box(m, ax - 0.05, ax + 0.05, ay - 0.22, ay + 0.08, -0.25, -0.22, "rubber", bevel=0.01, tags=tg())
    taper(m, "z", -0.25, -0.5, (ax - 0.045, ax + 0.045, ay - 0.21, ay + 0.07), (ax - 0.065, ax + 0.065, ay - 0.12, ay + 0.1), "frame",
          bevel=0.015, tags=tg())
    taper(m, "z", -0.28, -0.46, (ax - 0.048, ax + 0.048, ay + 0.07, ay + 0.11), (ax - 0.058, ax + 0.058, ay + 0.09, ay + 0.125), "paint",
          bevel=0.012, tags=tg())
    # The receiver, white over grey, lights down its flanks and the name on the right.
    box(m, ax - 0.085, ax + 0.085, ay - 0.02, ay + 0.12, -1.16, -0.48, "paint", bevel=0.018,
        face_tags={"+x": {"stencil": [{"text": "SV-01", "at": (ax + 0.085, ay + 0.055, -0.95), "h": 0.04, "aspect": 0.7,
                                       "colour": "dark"}]}}, tags=tg(cuts=[((0, 0, -0.9), (0, 0, 1))]))
    box(m, ax - 0.08, ax + 0.08, ay - 0.12, ay - 0.02, -1.13, -0.5, "paint2", bevel=0.014, tags=tg())
    for s in (-1, 1):
        box(m, *ba.span(ax + s * 0.085, ax + s * 0.093), ay + 0.06, ay + 0.076, -0.84, -0.6, "glow", bevel=0.0, tags=tg())
        box(m, *ba.span(ax + s * 0.08, ax + s * 0.088), ay - 0.08, ay - 0.06, -1.09, -1.0, "glow", bevel=0.0, tags=tg())
    box(m, ax - 0.035, ax + 0.035, ay + 0.12, ay + 0.15, -1.13, -0.5, "frame", bevel=0.006, tags=tg())
    # The grip and the magazine.
    beam(m, (ax, ay - 0.1, GRIP_Z + 0.02), (ax, ay - 0.32, GRIP_Z + 0.08), 0.065, 0.085, "rubber", up=(0, 0, -1), bevel=0.012)
    taper(m, "y", ay - 0.44, ay - 0.1, (ax - 0.06, ax + 0.06, -0.88, -0.66), (ax - 0.065, ax + 0.065, -0.86, -0.62), "frame",
          bevel=0.014, tags=tg())
    box(m, ax - 0.066, ax + 0.066, ay - 0.46, ay - 0.42, -0.89, -0.65, "paint2", bevel=0.01, tags=tg())
    # The scope: its mounts, the tube, the bells, and blue lenses.
    sy = ay + 0.26
    for z in (-0.66, -0.98):
        box(m, ax - 0.04, ax + 0.04, ay + 0.14, sy - 0.04, z - 0.035, z + 0.035, "frame", bevel=0.008, tags=tg())
    lathe(m, (ax, sy, -0.4), (0, 0, -1), [(0, 0.055), (0.02, 0.082), (0.13, 0.082), (0.18, 0.06), (0.52, 0.06), (0.6, 0.104),
                                         (0.74, 0.106), (0.76, 0.098)], ["paint2", "paint2", "frame", "paint", "frame", "paint2", "frame"], 20)
    lathe(m, (ax, sy, -1.155), (0, 0, -1), [(0, 0.088), (0.004, 0.088), (0.01, 0.0)], "visor", 20, caps=False, tags={"glow_core": True})
    lathe(m, (ax, sy, -0.404), (0, 0, 1), [(0, 0.05), (0.004, 0.05), (0.008, 0.0)], "glass", 16, caps=False)
    box(m, ax + 0.055, ax + 0.1, sy - 0.03, sy + 0.03, -0.82, -0.74, "frame", bevel=0.006, tags=tg())
    light(m, (ax - 0.061, sy - 0.005, -0.97), (ax - 0.061, sy - 0.005, -1.07), 0.011, (-1, 0, 0))
    # The handguard: long and faceted, lights down its flanks, a rail under it.
    rings = [sring((ax, ay + 0.01, z), (1, 0, 0), (0, 1, 0), w, (h, h), (6, 6), (6, 6), 8) for z, w, h in
             ((-1.15, 0.08, 0.098), (-1.5, 0.074, 0.09), (-1.78, 0.066, 0.08))]
    loft(m, rings, "paint", facet=True, tags={"cuts": [((0, 0, -1.48), (0, 0, 1)), ((0, 0, -1.3), (0, 0, 1)), ((0, 0, -1.64), (0, 0, 1))]})
    for s in (-1, 1):
        box(m, *ba.span(ax + s * 0.073, ax + s * 0.081), ay + 0.0, ay + 0.022, -1.72, -1.24, "glow", bevel=0.0, tags=tg())
    box(m, ax - 0.035, ax + 0.035, ay - 0.108, ay - 0.07, -1.74, -1.18, "frame", bevel=0.006, tags=tg())
    # The laser's emitter under the front of the handguard.
    box(m, ax - 0.032, ax + 0.032, ay - 0.155, ay - 0.1, -1.775, -1.66, "frame", bevel=0.007, tags=tg())
    lathe(m, (ax, ay + LASER_DY, LASER_Z - 0.001), (0, 0, -1), [(0, 0.018), (0.003, 0.018), (0.006, 0.0)], "laser", 12, caps=False,
          tags={"glow_core": True})
    # The barrel, a collar at its root and rings down it, and the muzzle brake: two chambers with their ports.
    lathe(m, (ax, ay, -1.76), (0, 0, -1), [(0, 0.068), (0.08, 0.068), (0.08, 0.052), (0.76, 0.047)], ["frame", "frame", "gunmetal"], 18)
    for z in (-2.05, -2.3):
        lathe(m, (ax, ay, z), (0, 0, -1), [(0, 0.056), (0.025, 0.056)], "frame", 18)
    box(m, ax - 0.07, ax + 0.07, ay - 0.065, ay + 0.065, MUZZLE_Z, -2.5, "frame", bevel=0.013, tags=tg())
    for z in (-2.56, -2.68):
        for s in (-1, 1):
            box(m, *ba.span(ax + s * 0.069, ax + s * 0.074), ay - 0.04, ay + 0.04, z - 0.035, z + 0.035, "dark", bevel=0.0, tags=tg())
    lathe(m, (ax, ay, MUZZLE_Z + 0.004), (0, 0, -1), [(0, 0.032), (0.004, 0.032), (0.008, 0.0)], "dark", 12, caps=False)


def arm_left():
    """The left upper arm: pauldron, the arm to the elbow and its knuckle. (The forearm, `fore_left`, turns at the elbow;
    the hand, `hand_left`, at the wrist.)"""
    m = Mesh()
    s = -1
    pauldron(m, s)
    sh = np.array([0.0, -0.05, 0.0])
    elbow = left_elbow()
    d1 = unit(elbow - sh)
    beam(m, sh, elbow, 0.11, 0.11, "frame", up=(0, 0, -1))
    side = unit(np.cross(d1, (0, 0, -1)))
    up = np.cross(side, d1)
    la = np.linalg.norm(elbow - sh)
    rings = [sring(sh + d1 * f * la, side, up, r, r, 2.2, 2.2, 10) for f, r in ((0.14, 0.08), (0.32, 0.098), (0.7, 0.092), (0.9, 0.075))]
    loft(m, rings, "paint", facet=True)
    d2 = unit(WRIST - elbow)
    axis = unit(np.cross(d1, d2))
    lathe(m, elbow - axis * 0.08, axis, [(0, 0.074), (0.16, 0.074)], "frame", 16, cap_tags={"boltcircle": (0.045, 6)})
    return m, {"elbow": bm.r3(elbow), "wrist": bm.r3(WRIST), "hand": bm.r3(STAND)}


def fore_left():
    """The left forearm, from the elbow (the origin) to the wrist, as it sits steadying the rifle: its shell, a guard
    swept back past the elbow, a light, and the wrist's ball."""
    m = Mesh()
    elbow = left_elbow()
    d1 = unit(elbow - np.array([0.0, -0.05, 0.0]))
    d2 = unit(WRIST - elbow)
    L2 = np.linalg.norm(WRIST - elbow)
    side2 = unit(np.cross(d2, (0, 1, 0)))
    up2 = np.cross(side2, d2)
    rings = [sring(elbow + d2 * f * L2, side2, up2, w, (h, h * 0.9), (1.6, 1.6), (2.0, 2.0), 10)
             for f, w, h in ((0.08, 0.07, 0.07), (0.3, 0.105, 0.1), (0.66, 0.098, 0.09), (0.9, 0.075, 0.07))]
    loft(m, rings, "paint", facet=True, tags={"cuts": [(elbow + d2 * 0.5 * L2, d2), (elbow + d2 * 0.78 * L2, d2), (elbow, side2)]})
    beam(m, elbow, WRIST, 0.09, 0.09, "frame", up=up2)
    spike(m, elbow + d2 * 0.3 * L2 + side2 * 0.09, elbow - d2 * 0.16 + side2 * 0.05, 0.1, 0.024, side2, "paint2", back=0.6)
    light(m, elbow + d2 * 0.42 * L2 + up2 * 0.097, elbow + d2 * 0.6 * L2 + up2 * 0.093, 0.011, up2)
    lathe(m, WRIST - d2 * 0.04, d2, [(0, 0.06), (0.03, 0.066), (0.05, 0.05), (0.075, 0.0)], "frame", 14, caps=False)
    return bm.shift(m, elbow), {"wrist": bm.r3(WRIST - elbow)}


def hand_left():
    """The left hand, from the wrist (the origin): a broad palm, palm up under the rifle's receiver as it steadies it,
    its top a rubber tread to stand on, and the knuckles its fingers turn on along its outer edge."""
    m = Mesh()
    x0, x1, y0, y1, z0, z1 = PALM
    w = WRIST
    # The wrist's cup round the forearm's ball, and the palm's back block.
    box(m, w[0] - 0.02, x0 + 0.05, y0 - 0.005, y1 - 0.005, z0 + 0.03, z1 - 0.03, "frame", bevel=0.014, tags=tg())
    taper(m, "y", y0 - 0.012, y1 - 0.012, (x0, x1, z0, z1), (x0 + 0.006, x1 - 0.006, z0 + 0.006, z1 - 0.006), "paint", bevel=0.012, tags=tg())
    box(m, x0 + 0.02, x1 - 0.02, y1 - 0.012, y1, z0 + 0.02, z1 - 0.02, "rubber", bevel=0.004, tags=tg())
    box(m, x0 + 0.03, x1 - 0.03, y0 - 0.02, y0 - 0.008, z0 + 0.04, z1 - 0.04, "paint2", bevel=0.005, tags=tg())
    light(m, (x0 + 0.04, y0 + 0.01, z0 - 0.002), (x1 - 0.05, y0 + 0.01, z0 - 0.002), 0.01, (0, 0, -1))
    for z in FINGER_Z:
        cylinder(m, (x1, y1 - 0.02, z - 0.024), (x1, y1 - 0.02, z + 0.024), 0.02, "frame", 12)
    pts = {"stand": bm.r3(STAND - w)}
    for k, z in enumerate(FINGER_Z):
        pts["finger%d" % k] = bm.r3(np.array([x1, y1 - 0.02, z]) - w)
    return bm.shift(m, w), pts


def finger_left():
    """One finger, from its knuckle (the origin; it turns about Z): out along +X, laid flat (as built), in two links
    with a pad along the top of each."""
    m = Mesh()
    for a, b, h in ((0.0, 0.085, 0.036), (0.09, FINGER_LEN, 0.03)):
        box(m, a + 0.01, b, -0.022, -0.022 + h, -0.021, 0.021, "frame", bevel=0.008, tags=tg())
        box(m, a + 0.018, b - 0.008, -0.022 + h, -0.016 + h, -0.016, 0.016, "rubber", bevel=0.003, tags=tg())
    cylinder(m, (0.088, -0.004, -0.019), (0.088, -0.004, 0.019), 0.016, "frame", 10)
    box(m, FINGER_LEN - 0.03, FINGER_LEN - 0.004, -0.01, 0.0, -0.022, 0.022, "paint", bevel=0.004, tags=tg())
    return m, {}


# The blades of a wing, spread: (direction out from where it's fixed, for the right wing; length; width; where along the
# strut it's fixed, from the hub (0) to the strut's end (1)).
BLADES = [((0.12, 1.0, 0.5), 0.62, 0.12, 0.05), ((1.0, 0.72, 0.9), 1.02, 0.21, 1.0), ((1.0, 0.22, 1.0), 0.88, 0.18, 0.78),
          ((0.9, -0.56, 0.75), 0.72, 0.16, 0.35)]
STRUT = (0.3, 0.1, 0.06)


def wing(s):
    """A wing, spread, its hinge at the origin; s = +1 for the right, -1 the left."""
    m = Mesh()
    # The hub, the strut out from it and the joint at its end.
    lathe(m, (0, 0, -0.07), (0, 0, 1), [(0, 0.085), (0.03, 0.1), (0.13, 0.1), (0.15, 0.075)], "frame", 18)
    end = np.array(STRUT) * (s, 1, 1)
    d = unit(end)
    side = unit(np.cross(d, (0, 0, 1)))
    up = np.cross(side, d)
    loft(m, [sring(d * t, side, up, w, w * 0.8, 2.4, 2.4, 12) for t, w in ((0.0, 0.08), (0.12, 0.085), (np.linalg.norm(end), 0.065))],
         "paint", facet=True, tags={"cuts": [(end * 0.55, d)]})
    lathe(m, end - np.array([0, 0, 0.075]), (0, 0, 1), [(0, 0.065), (0.15, 0.065)], "frame", 14)
    fan_n = unit((s * 0.62, -0.12, -0.78))
    tip_main = None
    for k, (dr, L, w, at) in enumerate(BLADES):
        dr = unit(np.array(dr) * (s, 1, 1))
        yh = np.array([0, 1.0, 0]) - dr * dr[1] if abs(dr[1]) < 0.9 else np.array([-s, 0.0, 0])
        root = end * at + dr * 0.03 + fan_n * (0.035 - 0.036 * k)
        M = frame(root, dr, yh)
        # Its root in a dark clamp.
        beam(m, root - dr * 0.05, root + dr * 0.12, w * 0.75, 0.06, "frame", up=M[:3, 2], bevel=0.01)
        tc = 1.7 * w
        outline = [(0, -w / 2), (L - tc, -w / 2), (L, w * 0.36), (L - 0.15 * w, w / 2), (0, w / 2)]
        fin(m, outline, M, 0.04, "paint", bevel=0.013, tags={"cuts": [((L * 0.72, 0, 0), (1, 0.25, 0)), ((L * 0.42, 0, 0), (1, -0.2, 0)),
                                                                       ((0, w * 0.1, 0), (0, 1, 0))]})
        # A raised grey panel down each face, a light at its root and a small one near the tip.
        for face in (-1, 1):
            Mf = M.copy()
            Mf[:3, 3] = M[:3, 3] + M[:3, 2] * face * 0.022
            fin(m, [(0.14, -w * 0.24), (L * 0.66, -w * 0.24), (L * 0.66 + w * 0.25, w * 0.1), (L * 0.6, w * 0.26), (0.14, w * 0.26)],
                Mf, 0.008, "paint2", bevel=0.003)
            n = M[:3, 2] * face
            a = M[:3, 3] + n * 0.026
            light(m, a + M[:3, 0] * 0.17 + M[:3, 1] * w * 0.36, a + M[:3, 0] * 0.28 + M[:3, 1] * w * 0.36, 0.011, n)
            b = M[:3, 3] + n * 0.022 + M[:3, 0] * (L - tc * 0.9) + M[:3, 1] * w * 0.05
            light(m, b, b + M[:3, 0] * 0.06, 0.012, n)
            Mf2 = M.copy()
            Mf2[:3, 3] = M[:3, 3] + M[:3, 2] * face * 0.021
            fin(m, [(0.1, -w * 0.48), (L - tc - 0.04, -w * 0.48), (L - tc - 0.04, -w * 0.36), (0.1, -w * 0.36)], Mf2, 0.008, "frame",
                bevel=0.002)
        if k == 1:
            tip_main = M[:3, 3] + M[:3, 0] * L + M[:3, 1] * w * 0.36
    # The thruster pod under the hub, its nozzle down and back.
    jd = unit((s * 0.15, -0.8, 0.58))
    p0 = np.array([s * 0.05, -0.07, 0.04])
    lathe(m, p0, jd, [(0, 0.06), (0.12, 0.07), (0.12, 0.062), (0.2, 0.065), (0.2, 0.054), (0.13, 0.038), (0.13, 0.0)],
          ["paint2", "frame", "gunmetal", "gunmetal", "glow", "glow"], 14, caps=True)
    return m, {"tip": bm.r3(tip_main), "jet": bm.r3(p0 + jd * 0.2)}


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 1.98, 51),
    ("torso", torso, 2048, 2.18, 52),
    ("thigh", thigh, 1024, 1.98, 53),
    ("shin", shin, 1024, 1.18, 54),
    ("foot", foot, 1024, 0.22, 55),
    ("arm_rifle", arm_rifle, 2048, 2.88, 56),
    ("arm_left", arm_left, 1024, 2.88, 57),
    ("fore_left", fore_left, 512, 2.6, 60),
    ("hand_left", hand_left, 512, 2.5, 61),
    ("finger_left", finger_left, 256, 2.5, 62),
    ("canopy", canopy, 1024, 2.9, 63),
    ("canopy_glass", canopy_glass, 256, 2.9, 64),
    ("deck", deck, 512, 2.7, 65),
    ("ram_body", lambda: ram(0.2, 0.17, 0.018)[0], 256, 2.8, 66),
    ("ram_rod", lambda: ram(0.2, 0.17, 0.018)[1], 256, 2.8, 67),
    ("ram_body_s", lambda: ram(0.16, 0.15, 0.016)[0], 256, 2.6, 68),
    ("ram_rod_s", lambda: ram(0.16, 0.15, 0.016)[1], 256, 2.6, 69),
    ("cockpit", cockpit, 1024, 2.3, 70),
    ("dash", dash, 2048, 2.95, 71),
    ("wing_r", lambda: wing(1), 1024, 3.02, 58),
    ("wing_l", lambda: wing(-1), 1024, 3.02, 59),
]


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "sylvara_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        # SYLVARA_DRAFT=1: quarter-size textures, for a quick look.
        if os.environ.get("SYLVARA_DRAFT"):
            size = max(size // 4, 512)
            for ch in mesh.charts:
                ch.tags.pop("stencil", None)
        pivot, tris = ba.write("sylvara_" + name, mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": "sylvara_" + name, "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, "," if k < len(ordered) - 1 else ""))
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all" % total)


if __name__ == "__main__":
    main()
