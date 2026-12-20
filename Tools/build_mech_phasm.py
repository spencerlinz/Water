#!/usr/bin/env python3
"""Makes PHASM: the fourth piloted mech, a stealth infiltrator nine metres tall, very thin and long in the limb, with a
small narrow head and six limbs (two legs, four arms). Its skin is dark blue-black solar panels laid over it in flat,
angular facets, each panel a field of photovoltaic cells behind glass with a fine silver grid, in a thin dark frame.
It climbs anything (the upper pair of arms grips), turns invisible standing still, and carries a big six-shot revolver
(the lower right hand) and cluster grenades (the lower left). Built, like the other mechs (Tools/build_mech.py), as
separate rigid parts that the game puts together and turns about their joints.

    pelvis       a narrow faceted hip block, the hip knuckles and the waist bearing
    torso        a thin segmented spine for a waist, a faceted thorax swept to a keel in front with a hunched carapace of
                 plates behind, four shoulder sockets (an upper pair for climbing, a lower pair for the gun and
                 grenades), small angular pauldrons and the neck collar; inside the thorax its pilot's cab (lined walls and
                 floor), the hatch's fixed hinge knuckles, its rams' lugs and the latches' keepers (Docs/COCKPIT-ENTRY.md,
                 under PHASM)
    hatch        the thorax's front, hinged along its bottom edge: an armour band with two V plates, the window's frame,
                 its hinge knuckles, two horns for the rams under the hinge, two latch tongues at the top
    hatch_glass  the hatch's glass brow, by itself (its pilot looks out through it)
    hatch_ram_body, hatch_ram_rod   a hatch ram's sleeve and rod, each from its own eye
    hatch_dash   the instrument desk under the sill, on the hatch: warning lamps, three glowing displays
    cab          what stays in the cab: the knee mat and saddle, the back pad, the consoles with their displays, the
                 stick and the drive lever, the overhead breakers and the hatch's manual release
    head         a short segmented neck and a small, narrow, elongated faceted helm swept back to a crest, a dark visor
                 slit with two faint eye glints
    thigh        the hip knuckle, a long thin faceted shell with a plate down its front and a ram behind, the knee knuckle
    shin         a pointed knee guard, a long thin faceted shell with a spur behind the calf, the ankle knuckle
    foot         ankle lugs and a long pointed claw of a foot, two shorter toes splayed either side, a heel spur
    upper_arm    the shoulder knuckle, a long thin faceted shell, the elbow knuckle
    forearm      a pointed elbow guard, a long thin faceted shell, the wrist and a long open three-talon claw
    forearm_bare the same without its talons, and each talon by itself round its knuckle (talon, talon_left,
                 talon_thumb): the upper right claw, whose talons close round its pilot as it lifts them in
    forearm_gun  the same forearm, its hand closed into a fist round the revolver's grip
    forearm_support  the same forearm ending in an open cupped hand, palm up, that cradles the gun fist from below
    pistol       a huge single-action six-shooter in worn blued steel: frame with top strap, rear-sight notch, cocked
                 hammer, trigger and guard, a plow-handle walnut grip with brass escutcheons, a long round barrel with a
                 full-length ejector-rod housing, a ramped front blade with a brass bead (the cylinder is drawn apart)
    cylinder     the revolver's big fluted cylinder, six loaded chambers, turned 60 degrees a shot by the game
    cylinder_7   the same of seven chambers and of eight (cylinder_8), as the gun gets bigger
    cluster      the cluster grenade: a canister of bomblets packed round a core, between two end caps
    bomblet      one bomblet

Usage: python3 -I Tools/build_mech_phasm.py <project root> [part ...]   (none named: all)
PHASM_DRAFT=1 writes quarter-size atlases, for a quick look.

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/phasm_parts.json records where that joint ends up when the
loader re-centres the model (`pivot`) and the part's child joints and named points (`points`). The thigh, shin, foot,
upper arm and forearm are symmetric enough to serve both sides (and all four arms).

The solar panels are painted per texel from where each texel lies on its facet: every flat facet is one panel, its
cells fitted to it whole, with chamfered corners, a gap of white backsheet between them and two silver busbars down each,
glassy and dark; round it a thin anodised frame and a dark seam. Everything else is build_mech.py's own painting, and
the glow build_mech_anvil.py's. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402
import build_mech_sylvara as sv  # noqa: E402  (its shapes; its livery is replaced below)

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit
Mesh = bm.Mesh
box, lathe, polygon, taper = bm.box, bm.lathe, bm.polygon, bm.taper

# MARK: livery

# The solar skin: near-black navy cells behind glass (`solar`), a darker field for the smaller plates laid over it
# (`solar2`). The joints are a dark gunmetal, the visor black glass; the only light is the two eye glints.
bm.MATS["solar"] = (lin(14, 20, 44), 0.14, 0.0)
bm.MATS["solar2"] = (lin(10, 14, 31), 0.17, 0.0)
bm.MATS["frame"] = (lin(88, 91, 100), 0.36, 0.85)
bm.MATS["gunmetal"] = (lin(100, 103, 110), 0.28, 0.92)
bm.MATS["chrome"] = (lin(176, 180, 188), 0.14, 1.0)
bm.MATS["rubber"] = (lin(22, 22, 24), 0.85, 0.0)
bm.MATS["glass"] = (lin(5, 7, 11), 0.05, 0.0)
bm.MATS["dark"] = (lin(8, 8, 9), 0.9, 0.0)
bm.MATS["eye"] = (lin(170, 214, 255), 0.08, 0.0)
# The revolver: blued steel worn silver at its edges, a walnut grip, a brass escutcheon, lead in the chambers.
bm.MATS["blued"] = (lin(70, 76, 92), 0.28, 1.0)
bm.MATS["walnut"] = (lin(86, 48, 24), 0.42, 0.0)
bm.MATS["brass"] = (lin(200, 160, 82), 0.3, 1.0)
bm.MATS["lead"] = (lin(104, 104, 106), 0.55, 0.7)
bm.MAT_NAMES[:] = list(bm.MATS)
bm.GRIME = lin(18, 20, 26)
bm.DUST = lin(110, 110, 108)
bm.WEAR = 0.45
ba.GLOW.clear()
ba.GLOW["eye"] = np.array([0.05, 0.13, 0.22])
ba.EMISSIVE_STRENGTH = 4.0

SOLAR_MATS = ("solar", "solar2")

# The cells, in metres at the parts' scale (a third of the world's): the size a cell is fitted to (15 cm in the world,
# a real cell's), the frame round a panel, the seam at its edge, the gap of backsheet between cells, the chamfer at
# their corners, and the busbars.
CELL = 0.05
FRAME_W = 0.0055
SEAM_W = 0.0022
GAP_HW = 0.0013
CHAMFER = 0.006
BUS_HW = 0.00035
CELL_COL = {"solar": lin(14, 20, 45), "solar2": lin(10, 14, 32)}
BACK_COL = lin(84, 92, 110)
BUS_COL = lin(52, 58, 72)
FRAME_COL = lin(70, 74, 84)
LIP_COL = lin(138, 144, 158)
SEAM_COL = lin(4, 4, 6)


# MARK: shapes

def pair(v):
    return (float(v), float(v)) if np.isscalar(v) else (float(v[0]), float(v[1]))


def ring(c, ax, ay, rx, ry, e1=2.0, e2=2.0, n=8, phase=0.0):
    """A closed superellipse of `n` points round `c` in the plane of `ax` and `ay` (as `sv.sring`), its first point
    `phase` round from +ax. `rx`, `ry` one number or (toward +, toward -); `e1` the exponents of the +ay half, `e2` the
    -ay half: 2 an ellipse, more squarer, less drawn to a point."""
    c = np.asarray(c, dtype=np.float64)
    ax, ay = unit(ax), unit(ay)
    rxp, rxn = pair(rx)
    ryp, ryn = pair(ry)
    (fx, fy), (bx, by) = pair(e1), pair(e2)
    th = phase + 2 * np.pi * np.arange(n) / n
    co, si = np.cos(th), np.sin(th)
    co = np.where(np.abs(co) < 1e-12, 0.0, co)
    si = np.where(np.abs(si) < 1e-12, 0.0, si)
    ex = np.where(si >= 0, fx, bx)
    ey = np.where(si >= 0, fy, by)
    x = np.sign(co) * np.abs(co) ** (2 / ex) * np.where(co >= 0, rxp, rxn)
    y = np.sign(si) * np.abs(si) ** (2 / ey) * np.where(si >= 0, ryp, ryn)
    return c + x[:, None] * ax + y[:, None] * ay


def facets(m, rings, mat, tags=None, caps=(True, True), jitter=0.0, seed=0, info=None):
    """A shell through closed rings, each quad between two rings a flat panel of its own (a chart, so a panel of
    cells with a frame round it). Rings may shrink to a point at either end. `mat` a material, or a function of the
    band and the quad round it giving one. `jitter` nudges every inner point a little, so the facets aren't all
    regular. `info`, a list, gets (band, quad, centre, normal) of every panel."""
    R = np.asarray(rings, dtype=np.float64).copy()
    nr, n, _ = R.shape
    cen = R.mean(1)
    pick = mat if callable(mat) else (lambda i, j: mat)
    if jitter > 0:
        rng = np.random.default_rng(seed)
        for i in range(1, nr - 1):
            R[i] += rng.uniform(-jitter, jitter, (n, 3))
    for i in range(nr - 1):
        mid = (cen[i] + cen[i + 1]) / 2
        for j in range(n):
            k = (j + 1) % n
            q = [R[i, j], R[i, k], R[i + 1, k], R[i + 1, j]]
            pts = []
            for p in q:
                if not pts or np.linalg.norm(p - pts[-1]) > 1e-7:
                    pts.append(p)
            if len(pts) > 1 and np.linalg.norm(pts[0] - pts[-1]) < 1e-7:
                pts.pop()
            if len(pts) < 3:
                continue
            c = np.mean(pts, 0)
            out = c - mid
            mt = pick(i, j)
            nrm = bm.newell(np.asarray(pts))
            if np.linalg.norm(nrm) < 1e-12:
                continue
            if np.dot(nrm, out) < 0:
                nrm = -nrm
            if info is not None:
                info.append((i, j, c, unit(nrm)))
            if len(pts) == 4:
                # A quad that isn't flat is two panels.
                off = abs(np.dot(pts[1] - pts[0], unit(nrm)))
                if off > 0.004:
                    polygon(m, [pts[0], pts[1], pts[2]], mt, out, "face", tags)
                    polygon(m, [pts[0], pts[2], pts[3]], mt, out, "face", tags)
                    continue
            polygon(m, pts, mt, out, "face", tags)
    for end, row, nxt in ((0, 0, 1), (1, -1, -2)):
        span = np.linalg.norm(R[row] - R[row].mean(0), axis=1).max()
        if caps[end] and span > 1e-6:
            polygon(m, R[row], pick(-1, end), R[row].mean(0) - R[nxt].mean(0), "face", tags)


def shell(spec, n=8, e1=(1.6, 1.6), e2=(2.2, 2.2), phase=0.0, ax=(1, 0, 0), ay=(0, 0, -1)):
    """Rings along Y from (y, half width, front depth, back depth[, z of its middle[, x of its middle]])."""
    out = []
    for r in spec:
        zc = r[4] if len(r) > 4 else 0.0
        xc = r[5] if len(r) > 5 else 0.0
        out.append(ring((xc, r[0], zc), ax, ay, r[1], (r[2], r[3]), e1, e2, n, phase))
    return out


def along(a, b, spec, n=8, e1=(1.6, 1.6), e2=(2.2, 2.2), phase=0.0, front=(0, 0, -1)):
    """Rings along the line from a to b, from (fraction along, half width, front depth, back depth): the width across
    (square to `front`), the depths toward `front` and away from it."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    d = unit(b - a)
    f = np.asarray(front, dtype=np.float64)
    f = unit(f - d * np.dot(f, d))
    side = np.cross(f, d)
    return [ring(a + (b - a) * t, side, f, w, (fd, bd), e1, e2, n, phase) for t, w, fd, bd in spec]


def joint(m, c, axis, r, w, mat="frame", sides=14, bolts=True):
    """A knuckle: a drum about `axis` at `c`, `w` wide, its rims chamfered, a hub proud of each face."""
    ax = unit(axis)
    c = np.asarray(c, dtype=np.float64)
    ch = min(0.006, r * 0.15)
    lathe(m, c - ax * w / 2, ax, [(0, r - ch), (ch, r), (w - ch, r), (w, r - ch)], mat, sides,
          cap_tags={"boltcircle": (r * 0.62, 5)} if bolts and r > 0.04 else None)
    for s in (-1, 1):
        lathe(m, c + ax * s * w / 2, ax * s, [(0, r * 0.42), (0.007, r * 0.38), (0.007, 0.0)], "gunmetal", 10, caps=False)


def plate(m, centre, normal, updir, outline, thick, mat, bevel=0.005):
    """A flat panel over a convex outline (x across, y toward `updir`) lying on a surface facing `normal`, `thick`
    deep, its edges chamfered (a frame round the panel)."""
    n = unit(normal)
    u = np.asarray(updir, dtype=np.float64)
    u = unit(u - n * np.dot(u, n))
    x = np.cross(u, n)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, u, n, np.asarray(centre, dtype=np.float64)
    sv.fin(m, outline, M, thick, mat, bevel=bevel)


def spike(m, root, tip, w, thick, normal, mat="solar2", back=0.5):
    sv.spike(m, root, tip, w, thick, normal, mat, bevel=0.004, back=back)


def ram(m, top, bottom, r):
    """A slim hydraulic ram: a dark sleeve, then a chrome rod."""
    bm.piston(m, top, bottom, r, r * 0.55, 0.55, 10)


def fork(m, y0, y1, x0, x1, d):
    """The two cheeks of a clevis either side of a joint, from y0 down to the axle at y1, `d` deep."""
    for s in (-1, 1):
        box(m, *ba.span(s * x0, s * x1), y1 - d * 0.6, y0, -d, d, "frame", bevel=0.004)


# MARK: the body's numbers (the game's `Mech.Spec.phasm` holds the same, times three)

HIP_HALF = 0.15
WAIST = 0.14
THIGH = 0.80
SHIN = 0.82
ANKLE = 0.10
TOE = 0.34
SHOULDER_U = (0.24, 0.66, 0.04)
SHOULDER_L = (0.20, 0.48, -0.02)
NECK = 0.80
EYE = (0.0, 0.20, -0.08)
UPPER_ARM = 0.66
FOREARM = 0.62
CLAW_TIP = 0.80
# The pistol's grip in the gun hand, where `phasmGun` puts it: 0.05 on from the wrist along the aim, 0.06 below it
# (the forearm's +Z is down when it aims ahead, its x the torso's right).
GRIP = (0.0, -FOREARM - 0.05, 0.06)
# The revolver, in its own frame: the middle of the grip where the gun hand holds it at the origin, the barrel along -Z,
# +Y up, the grip hanging below. The gun hand's wrist is then at WRIST_G. The cylinder turns about its own Z, a chamber
# in line with the bore every 60 degrees.
WRIST_G = (0.0, 0.06, 0.05)
CYL_C = (0.0, 0.28, -0.25)
CYL_R = 0.15
CYL_HALF = 0.15
CHAMBER_PITCH = 0.095
CHAMBER_R = 0.04
BORE_Y = CYL_C[1] + CHAMBER_PITCH
BARREL_R = 0.058
FRAME_FRONT = -0.47
MUZZLE_Z = -1.30
STRAP_TOP = 0.46
# The sights: the rear a notch in a block on the back of the top strap, the front a tall ramped blade with a brass bead,
# both points on the top of the sight line, which runs parallel to the bore.
SIGHT_Y = 0.49
SIGHT_REAR = (0.0, SIGHT_Y, -0.085)
SIGHT_FRONT = (0.0, SIGHT_Y, -1.24)
GROOVE_Y = 0.444
GRIP_TOP, GRIP_BUTT = 0.10, -0.165
# The support hand: its forearm comes in from below, left and behind (elbow to wrist, in the pistol's frame), its palm
# under the gun fist and the grip's butt.
SUPPORT_DIR = (0.4, 0.35, -0.85)
PALM = (0.0, -FOREARM - 0.065, -0.012)
PALM_AT = (-0.025, -0.183, 0.04)


# MARK: parts

PELVIS = [(-0.15, 0.012, 0.02, 0.02), (-0.11, 0.045, 0.07, 0.04), (-0.04, 0.09, 0.09, 0.065), (0.03, 0.105, 0.09, 0.075),
          (0.085, 0.09, 0.075, 0.065), (0.115, 0.06, 0.055, 0.05)]


def pelvis():
    m = Mesh()
    # The waist bearing the torso turns on, and the hip axle through the block to the thighs' knuckles.
    lathe(m, (0, 0.08, 0), (0, 1, 0), [(0, 0.05), (0.045, 0.05), (0.045, 0.056), (0.06, 0.056)], ["frame", "frame", "gunmetal"], 16)
    lathe(m, (-0.12, 0, 0), (1, 0, 0), [(0, 0.03), (0.24, 0.03)], "gunmetal", 12)
    # The shell: narrow, drawn to a keel in front and to a point below.
    facets(m, shell(PELVIS, n=8, e1=(1.3, 1.5), e2=(2.2, 2.2)), "solar")
    # Angular guards over each hip, sloping out and down.
    for s in (-1, 1):
        plate(m, (s * 0.115, 0.075, -0.01), (s * 0.75, 0.6, -0.1), (0, 0.3, -1),
              sv.mirror([(-0.045, 0.05), (0.05, 0.06), (0.06, -0.04), (0.0, -0.075), (-0.05, -0.035)], s), 0.014, "solar2")
    # A pointed plate behind, over the top of the spine.
    plate(m, (0, 0.04, 0.075), (0, 0.25, 1), (0, 1, 0), [(-0.065, 0.065), (0.065, 0.065), (0.045, -0.05), (0, -0.11), (-0.045, -0.05)],
          0.014, "solar2")
    return m, {"hipL": [-HIP_HALF, 0, 0], "hipR": [HIP_HALF, 0, 0], "waist": [0, WAIST, 0]}


# MARK: the cab (Docs/COCKPIT-ENTRY.md, under PHASM)

# The thorax, bottom to top: (y, half width, front depth, back depth, z of its middle). It is its cab: its pilot kneels
# inside it, on a saddle between their heels, their eyes at CAB_EYE behind a glass brow, and gets in through its front,
# which is a hatch hinged along its bottom edge (on the ring at HATCH_FROM, flat across its front for the hinge) that
# drops forward and down like an airstair. The hatch is the two front facets either side of the keel on every band from
# HATCH_FROM up to the top: armour below, glass from GLASS_FROM up, with no bar down the keel's crease to look past.
CHEST = [(0.25, 0.085, 0.07, 0.07, 0.0), (0.31, 0.13, 0.11, 0.1, -0.01), (0.42, 0.163, 0.128, 0.12, -0.015),
         (0.54, 0.178, 0.13, 0.14, -0.005), (0.64, 0.172, 0.13, 0.15, 0.01), (0.72, 0.142, 0.105, 0.13, 0.02),
         (0.785, 0.085, 0.072, 0.07, 0.02)]
CHEST_E1, CHEST_E2 = (2.3, 2.3), (2.4, 2.4)
HATCH_FROM = 2
GLASS_FROM = 3
HATCH_Z = -0.122
# The hatch's hinge (along X), and how far it opens (the game's `Mech.phasmHatchHinge`, `Mech.phasmHatchOpen`).
HINGE = np.array([0.0, CHEST[HATCH_FROM][0], HATCH_Z])
HATCH_OPEN = math.radians(96)
# Where its pilot's eyes are, kneeling (the game's `spec.cockpit`), and the rest of them, for fitting the cab round them:
# knees on a pad, shins back along the floor, sat back on a saddle, leaning a little forward, hands on two grips.
CAB_EYE = (0.0, 0.665, -0.05)
FLOOR_Y = 0.35
RIDER_KNEE = (0.045, 0.365, -0.08)
RIDER_ANKLE = (0.045, 0.365, 0.055)
RIDER_HIP = (0.0, 0.43, 0.035)
RIDER_SHOULDER = (0.0, 0.59, 0.0)
GRIP_AT = (0.1, 0.5, -0.085)
# Its drive: two rams low inside the side walls, from lugs on the walls to horns under the hinge at either end of the
# hatch (turning with it, so the rams push it open); its two latches at the top, tongues on the hatch's top edge going
# up into keepers under the lid.
RAM_X = 0.105
HORN = (-0.045, 0.03)      # (y, z) from the hinge, shut
RAM_BASE = (0.29, -0.02)   # (y, z)
LATCH_X = 0.03
LINING = 0.012


def chest_rings(inset=0.0):
    """The thorax's rings (with the same small irregularities every time), `inset` in; the hinge's ring flat in front."""
    spec = [(y, w - inset, f - inset, b - inset, zc) for y, w, f, b, zc in CHEST]
    R = np.asarray(shell(spec, n=8, e1=CHEST_E1, e2=CHEST_E2))
    rng = np.random.default_rng(3)
    jit = rng.uniform(-0.003, 0.003, (len(R) - 2, 8, 3))
    for i in range(1, len(R) - 1):
        for j in range(8):
            if not (HATCH_FROM <= i and j in (1, 2, 3)):
                R[i, j] += jit[i - 1, j]
    for j in (1, 2, 3):
        R[HATCH_FROM, j, 2] = HATCH_Z + inset
    return R


def on_hatch(i, j):
    return i >= HATCH_FROM and j in (1, 2)


def glass_at(i, j):
    return i >= GLASS_FROM and j in (1, 2)


def panels(m, R, keep, mat, inward=False):
    """The rings' facets for which keep(band, facet), facing out (as `facets` makes them) or in (a lining)."""
    cen = R.mean(1)
    for i in range(len(R) - 1):
        mid = (cen[i] + cen[i + 1]) / 2
        for j in range(R.shape[1]):
            if not keep(i, j):
                continue
            k = (j + 1) % R.shape[1]
            pts = []
            for q in (R[i, j], R[i, k], R[i + 1, k], R[i + 1, j]):
                if not pts or np.linalg.norm(q - pts[-1]) > 1e-7:
                    pts.append(q)
            if len(pts) > 1 and np.linalg.norm(pts[0] - pts[-1]) < 1e-7:
                pts.pop()
            if len(pts) < 3:
                continue
            c = np.mean(pts, 0)
            out = (mid - c) if inward else (c - mid)
            mt = mat(i, j) if callable(mat) else mat
            nrm = bm.newell(np.asarray(pts))
            if np.linalg.norm(nrm) < 1e-12:
                continue
            if len(pts) == 4 and abs(np.dot(pts[1] - pts[0], unit(nrm))) > 0.003:
                polygon(m, [pts[0], pts[1], pts[2]], mt, out, "face")
                polygon(m, [pts[0], pts[2], pts[3]], mt, out, "face")
            else:
                polygon(m, pts, mt, out, "face")


def ring_at(R, y):
    """The rings' outline at height y, between the two either side."""
    ys = R[:, 0, 1]
    i = int(np.clip(np.searchsorted(ys, y) - 1, 0, len(ys) - 2))
    f = (y - ys[i]) / (ys[i + 1] - ys[i])
    return R[i] + (R[i + 1] - R[i]) * f


def jambs(m, R, Rin, mat):
    """The opening's edges, the wall's thickness round it: up either side, the sill along the bottom, the lid's edge."""
    top = len(R) - 1
    for side in (1, 3):
        for i in range(HATCH_FROM, top):
            q = [R[i, side], R[i + 1, side], Rin[i + 1, side], Rin[i, side]]
            polygon(m, q, mat, np.array([0, 0, -0.5]) - (R[i, side] - R[i, 2]), "face")
    for i, face in ((HATCH_FROM, (0, 1, 0)), (top, (0, -1, 0))):
        for a, b in ((1, 2), (2, 3)):
            polygon(m, [R[i, a], R[i, b], Rin[i, b], Rin[i, a]], mat, face, "face")


def horn_at(angle):
    """A horn's eye (y, z) with the hatch open `angle`."""
    dy, dz = HORN
    c, s = math.cos(angle), math.sin(angle)
    return HINGE[1] + dy * c + dz * s, HINGE[2] - dy * s + dz * c


def cab_inside(m):
    """The cab's shell from inside: the walls lined, a floor; the hinge's fixed knuckles, the rams' lugs and the keepers
    the latches go up into. (What the pilot handles and reads is `cab` and `hatch_dash`, at a finer texture.)"""
    R = chest_rings()
    Rin = chest_rings(LINING)
    panels(m, Rin, lambda i, j: 1 <= i and not on_hatch(i, j), "frame", inward=True)
    polygon(m, Rin[-1], "frame", (0, -1, 0), "face")
    jambs(m, R, Rin, "gunmetal")
    floor = ring_at(Rin, FLOOR_Y)
    polygon(m, floor, "gunmetal", (0, 1, 0), "face")
    # The hinge's fixed knuckles, between and outside the hatch's.
    for x0, x1 in ((-0.112, -0.09), (-0.03, 0.03), (0.09, 0.112)):
        joint(m, (0.5 * (x0 + x1), HINGE[1], HINGE[2]), (1, 0, 0), 0.011, x1 - x0, mat="frame", sides=12, bolts=False)
    # A lug on each wall for a ram's base.
    for s in (-1, 1):
        by, bz = RAM_BASE
        box(m, *ba.span(s * (RAM_X + 0.01), s * (RAM_X + 0.03)), by - 0.015, by + 0.015, bz - 0.015, bz + 0.015, "frame", bevel=0.003)
        bm.cylinder(m, (s * (RAM_X + 0.01), by, bz), (s * (RAM_X - 0.008), by, bz), 0.007, "gunmetal", 8)
    # The keepers under the lid's front edge.
    for s in (-1, 1):
        top = R[-1]
        z = top[2, 2] * 0.35 + top[3, 2] * 0.65 + 0.016
        box(m, *ba.span(s * (LATCH_X - 0.011), s * (LATCH_X + 0.011)), CHEST[-1][0] - 0.03, CHEST[-1][0] - LINING, z - 0.012, z + 0.012,
            "gunmetal", bevel=0.003)


def hatch_panels(m, glass):
    """The hatch where it sits shut, in the torso's frame: its armour (lined inside) or its glass."""
    R = chest_rings()
    if glass:
        panels(m, R, glass_at, "glass")
        return
    panels(m, R, lambda i, j: on_hatch(i, j) and not glass_at(i, j), "solar")
    panels(m, chest_rings(LINING), lambda i, j: on_hatch(i, j) and not glass_at(i, j), "frame", inward=True)
    # The window's frame: up either side, across under the glass, along the top; a bar inside on the sill of the glass.
    top = len(R) - 1
    for side in (1, 3):
        for i in range(HATCH_FROM, top):
            a, b = R[i, side], R[i + 1, side]
            out = unit(np.array([np.sign(a[0]) * 0.6, 0, -1.0]))
            sv.beam(m, a + out * 0.002, b + out * 0.002, 0.016, 0.012, "frame", up=out, bevel=0.003)
    for i in (GLASS_FROM, top):
        for a, b in ((1, 2), (2, 3)):
            pa, pb = R[i, a], R[i, b]
            sv.beam(m, pa, pb, 0.014 if i == top else 0.012, 0.012, "frame", up=(0, 0.3, -1), bevel=0.003)
    # Its knuckles on the hinge, and its two horns reaching back under it to the rams' rods.
    for x0, x1 in ((-0.09, -0.03), (0.03, 0.09)):
        joint(m, (0.5 * (x0 + x1), HINGE[1], HINGE[2]), (1, 0, 0), 0.012, x1 - x0 - 0.002, mat="gunmetal", sides=12, bolts=False)
    hy, hz = horn_at(0)
    for s in (-1, 1):
        x = s * RAM_X
        sv.beam(m, (x, HINGE[1] + 0.008, HINGE[2] + 0.004), (x, hy, hz), 0.012, 0.022, "frame", up=(0, -0.6, -1), bevel=0.003)
        bm.cylinder(m, (x - 0.009, hy, hz), (x + 0.009, hy, hz), 0.011, "gunmetal", 10)
        sv.beam(m, (x, HINGE[1] + 0.008, HINGE[2] + 0.004), (s * 0.07, HINGE[1] + 0.008, HINGE[2] + 0.004), 0.014, 0.014, "frame",
                up=(0, 0, -1), bevel=0.003)
    # The latches' tongues on its top edge, inside.
    for s in (-1, 1):
        top_r = R[-1]
        z = top_r[2, 2] * 0.35 + top_r[3, 2] * 0.65 + 0.016
        box(m, *ba.span(s * (LATCH_X - 0.007), s * (LATCH_X + 0.007)), CHEST[-1][0] - 0.06, CHEST[-1][0] - 0.03, z - 0.007, z + 0.007,
            "chrome", bevel=0.002)
    # The plates making a V over its front, below the glass (the hatch's armour).
    at, normal = sv.surface(CHEST, CHEST_E1, CHEST_E2)
    for s in (-1, 1):
        M, sx = sv.on(at, normal, s * 0.06, 0.48, 0.012, (s, 0, 0))
        sv.fin(m, sv.mirror([(-0.04, 0.045), (0.045, 0.05), (0.055, -0.01), (0.005, -0.055), (-0.035, -0.03)], sx), M, 0.016, "solar2",
               bevel=0.004)


def hatch():
    """The hatch, built where it sits shut and moved to turn about its hinge."""
    m = Mesh()
    hatch_panels(m, False)
    hy, hz = horn_at(0)
    return bm.shift(m, HINGE), {"hornR": [RAM_X, hy - HINGE[1], hz - HINGE[2]], "hornL": [-RAM_X, hy - HINGE[1], hz - HINGE[2]]}


def hatch_glass():
    """The hatch's glass, by itself: its pilot looks out through it."""
    m = Mesh()
    hatch_panels(m, True)
    return bm.shift(m, HINGE), {}


def hatch_ram_body():
    """A hatch ram's sleeve, from the eye it turns on at its lug (the origin) out along -Z."""
    m = Mesh()
    bm.cylinder(m, (-0.008, 0, 0), (0.008, 0, 0), 0.009, "frame", 10)
    lathe(m, (0, 0, -0.006), (0, 0, -1), [(0, 0.007), (0.006, 0.0105), (0.077, 0.0105), (0.077, 0.0125), (0.085, 0.0125), (0.085, 0.006)],
          "gunmetal", 10)
    return m, {"end": [0, 0, -0.085]}


def hatch_ram_rod():
    """A hatch ram's rod, from its eye on the hatch's horn (the origin) out along -Z, into the sleeve."""
    m = Mesh()
    bm.cylinder(m, (-0.007, 0, 0), (0.007, 0, 0), 0.008, "frame", 10)
    lathe(m, (0, 0, -0.005), (0, 0, -1), [(0, 0.0055), (0.105, 0.0055)], "chrome", 10)
    return m, {"end": [0, 0, -0.105]}


# MARK: the cab's controls and instruments
#
# At human scale (1 unit = 3 m: a hand's grip is about 0.04). The glass runs down past the pilot's knees in front, so
# nothing stands in the view ahead: the instruments are where a pilot glances, down and to the sides. The desk under the
# sill rides on the hatch (`hatch_dash`): its cables go through the hinge's hollow pin, so it swings down and out with
# the hatch and the way in is clear. The consoles with the two grips, the saddle and the overhead stay put (`cab`).

COLLAR_Y = 0.735                                 # the underside of the neck's collar: the ceiling over the pilot
DESK_TOP = np.array([0.0, 0.522, -0.119])        # its forward edge, just under the sill, against the hatch's lining
DESK_UP = unit(np.array([0.0, 0.35, -0.94]))      # "up" on its displays: forward, as the pilot looks down at it
DESK_HALF = (0.072, 0.024)                       # half its width and depth
# PHASM's screens: the cold blue of its cloak's lamp, not the first mech's green (its panel in the game is in the same
# ink: `MechHUDStyle.phasm`). Amber for what wants watching, red for alarm, as ever.
INK = bm.CYAN


def _bezel_display(m, F, x, v, hw, hh, kind, ink, seed, keys=3):
    """A small display in a thin bezel, with a few soft keys under it (the cab is too tight for `bm._mfd`'s)."""
    c, R, U, N = F
    ax = (R, U, N)
    bm.obox(m, bm._on(F, x, v, 0.003), ax, (hw + 0.006, hh + 0.006, 0.003), "panel", bevel=0.0015)
    bm.obox(m, bm._on(F, x, v, 0.0062), ax, (hw + 0.001, hh + 0.001, 0.0004), "dark", bevel=0.0002)
    bm._glow_quad(m, F, x, v, hw, hh, 0.0068, {"kind": kind, "ink": ink, "seed": seed})
    for k in range(keys):
        kx = x + (k - (keys - 1) / 2) * hw * 0.62
        bm.obox(m, bm._on(F, kx, v - hh - 0.0035, 0.0066), ax, (0.0045, 0.0018, 0.0012), "rubber", bevel=0.0008)


def _small_toggle(m, F, x, v, up=1, guard=False):
    """A toggle at hand size: a 2 cm bat on a nut."""
    c, R, U, N = F
    at = bm._on(F, x, v)
    bm.lathe(m, at, N, [(0, 0.0035), (0.002, 0.0035), (0.002, 0.0022), (0.0035, 0.0022)], "chrome", 6, ref=U)
    bm.cylinder(m, at + N * 0.003, at + N * 0.0075 + U * (0.0025 * up), 0.0009, "chrome", 6)
    if guard:
        for sx in (-1, 1):
            bm.obox(m, bm._on(F, x + sx * 0.0055, v, 0.004), F[1:], (0.0007, 0.0055, 0.004), "frame", bevel=0.0004, tags={"hazard": True})


def _small_knob(m, F, x, v, r=0.0045):
    at = bm._on(F, x, v)
    bm.lathe(m, at, F[3], [(0, r + 0.001), (0.0015, r + 0.001), (0.0015, r), (0.006, r * 0.85)], "rubber", 12, ref=F[2])
    bm.obox(m, bm._on(F, x, v + r * 0.5, 0.0062), F[1:], (0.0006, r * 0.45, 0.0003), "chrome", bevel=0.0002)


def desk_frame():
    """The desk's face (centre, across, up, out) with the hatch shut, in the torso's frame."""
    R = np.array([1.0, 0.0, 0.0])
    N = np.cross(R, DESK_UP)
    return (DESK_TOP - DESK_UP * DESK_HALF[1], R, DESK_UP, N)


def hatch_dash():
    """The instrument desk under the sill, on the hatch: built where it sits shut, then moved to turn about the hinge."""
    m = Mesh()
    F = desk_frame()
    C, R, U, N = F
    hw, hh = DESK_HALF
    # Its body, and two brackets down to the hatch's lining; a cable loom from under it into the hinge's hollow pin.
    bm.obox(m, C - N * 0.006, (R, U, N), (hw, hh, 0.006), "panel", bevel=0.003)
    bm.obox(m, C - N * 0.018 + U * 0.004, (R, U, N), (hw - 0.008, hh - 0.004, 0.008), "frame", bevel=0.003)
    for sx in (-1, 1):
        a = C + R * (sx * (hw - 0.012)) - N * 0.02 - U * 0.006
        b = np.array([sx * (hw - 0.012), 0.462, HATCH_Z + LINING + 0.004])
        sv.beam(m, a, b, 0.006, 0.004, "frame", up=(0, 0, 1), bevel=0.0015)
        bm.cylinder(m, b + np.array([-0.006, 0, 0]), b + np.array([0.006, 0, 0]), 0.004, "gunmetal", 8)
    loom = [C - N * 0.022 - U * 0.01, np.array([0.0, 0.47, HATCH_Z + LINING + 0.01]), np.array([0.0, HINGE[1] + 0.014, HINGE[2] + 0.006])]
    for a, b in zip(loom[:-1], loom[1:]):
        bm.cylinder(m, a, b, 0.0055, "rubber", 8)
    # A lip along its forward edge, under the sill's bar: it keeps the glass's glare off the displays.
    lip = DESK_TOP + N * 0.004
    bm.cylinder(m, lip - R * hw, lip + R * hw, 0.0035, "rubber", 8)
    # Along the forward edge, a row of warning lamps; the master caution at either end.
    inks = [INK, INK, bm.AMBER, INK, bm.PHOSPHOR, INK, INK, bm.ALARM]
    levels = [1, 1, 0.15, 1, 1, 0.15, 1, 0.1]
    for k, (ink, lv) in enumerate(zip(inks, levels)):
        bm._glow_quad(m, F, -0.035 + 0.01 * k, hh - 0.0055, 0.0038, 0.0022, 0.0012, {"kind": "lamp", "ink": ink, "level": lv})
    for sx, ink in ((-1, bm.AMBER), (1, bm.ALARM)):
        bm._glow_quad(m, F, sx * 0.057, hh - 0.0055, 0.008, 0.0028, 0.0012, {"kind": "lamp", "ink": ink, "level": 0.2})
    # Three displays: attitude, radar in the middle, map.
    _bezel_display(m, F, 0.0, -0.004, 0.026, 0.0125, "radar", INK, 31)
    _bezel_display(m, F, -0.053, -0.004, 0.0135, 0.0105, "attitude", INK, 32, keys=2)
    _bezel_display(m, F, 0.053, -0.004, 0.0135, 0.0105, "map", INK, 33, keys=2)
    bm._label(m, F, 0.0, -hh + 0.0035, "HATCH SEALED", 0.0034)
    return bm.shift(m, HINGE), {}


def cab():
    """What stays in the cab: the knee mat and the saddle, the back pad, the consoles with the grips, the overhead."""
    m = Mesh()
    e = np.asarray(CAB_EYE)
    # The mat under the knees and shins, ribbed; the saddle on its post.
    box(m, -0.085, 0.085, FLOOR_Y, FLOOR_Y + 0.006, -0.105, 0.075, "rubber", bevel=0.002)
    for z in np.linspace(-0.095, 0.065, 9):
        box(m, -0.08, 0.08, FLOOR_Y + 0.006, FLOOR_Y + 0.009, z - 0.004, z + 0.004, "rubber", bevel=0.0012)
    hx, hy, hz = RIDER_HIP
    bm.cylinder(m, (0, FLOOR_Y, hz + 0.01), (0, hy - 0.03, hz + 0.01), 0.012, "gunmetal", 10)
    bm.cylinder(m, (0, hy - 0.06, hz + 0.01), (0, hy - 0.045, hz + 0.01), 0.0145, "chrome", 10)
    box(m, -0.04, 0.04, hy - 0.035, hy - 0.016, hz - 0.03, hz + 0.04, "rubber", bevel=0.006)
    # A pad behind the shoulders to lean back on, on two struts from the back wall; a harness's straps over it.
    sx_, sy, sz = RIDER_SHOULDER
    box(m, -0.06, 0.06, sy - 0.07, sy + 0.01, sz + 0.05, sz + 0.065, "rubber", bevel=0.005)
    for s in (-1, 1):
        bm.cylinder(m, (s * 0.04, sy - 0.03, sz + 0.064), (s * 0.04, sy - 0.03, sz + 0.12), 0.006, "gunmetal", 8)
        box(m, s * 0.022 - 0.008, s * 0.022 + 0.008, sy - 0.06, sy + 0.012, sz + 0.046, sz + 0.05, "rubber", bevel=0.001)
    # The consoles along the walls.
    gx, gy, gz = GRIP_AT
    for s in (-1, 1):
        box(m, *ba.span(s * 0.09, s * 0.128), 0.465, 0.492, -0.095, 0.02, "panel", bevel=0.004)
        box(m, *ba.span(s * 0.088, s * 0.13), 0.462, 0.468, -0.097, 0.022, "frame", bevel=0.002)
        top = (np.array([s * 0.109, 0.492, -0.04]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]))
        # At the back of each, a display raised on a pod, turned to the eye: the drive on the left, the weapons on
        # the right.
        pod = np.array([s * 0.11, 0.507, 0.002])
        R_, U_, N_ = bm._axes_facing(e - pod)
        P = (pod, R_, U_, N_)
        bm.obox(m, pod - N_ * 0.008, (R_, U_, N_), (0.021, 0.016, 0.008), "panel", bevel=0.003)
        bm.cylinder(m, pod - N_ * 0.012 - U_ * 0.01, np.array([s * 0.11, 0.492, 0.0]), 0.004, "frame", 8)
        _bezel_display(m, P, 0.0, 0.002, 0.0145, 0.0095, "status" if s > 0 else "engine", bm.AMBER if s > 0 else INK,
                       34 + s, keys=3)
        # Between the pod and the grip: two switches, a knob, a label.
        for k in range(2):
            _small_toggle(m, top, s * (0.008 - 0.012 * k), 0.0, 1 if k else -1)
        _small_knob(m, top, s * 0.0, 0.022)
        bm._label(m, top, 0.0, -0.015, "WEAPONS" if s > 0 else "DRIVE", 0.005)
    # The right grip, the stick: a rubber boot, a short shaft and a hand-sized grip, a hat switch on top, a button
    # under the thumb and a red trigger.
    base = np.array([gx, 0.492, gz])
    bm.lathe(m, base, (0, 1, 0), [(0, 0.012), (0.003, 0.0115), (0.006, 0.009), (0.009, 0.006), (0.011, 0.004)], "rubber", 12)
    gax = unit(np.array([0.0, 1.0, -0.15]))
    fwd = np.cross((1, 0, 0), gax)
    bm.cylinder(m, base + (0, 0.006, 0), base + gax * 0.016, 0.0028, "chrome", 8)
    grip = base + gax * 0.033
    bm.obox(m, grip, ((1, 0, 0), gax, fwd), (0.0068, 0.0175, 0.008), "rubber", bevel=0.005)
    hat = grip + gax * 0.0175 + fwd * -0.002
    bm.lathe(m, hat, gax, [(0, 0.003), (0.003, 0.003), (0.0045, 0.0018)], "frame", 8)
    bm.obox(m, grip - fwd * 0.009 + gax * 0.005, ((1, 0, 0), gax, fwd), (0.0032, 0.005, 0.002), "frame", bevel=0.001)
    bm.cylinder(m, grip + gax * 0.009 + np.array([-0.0068, 0, 0]) + fwd * 0.003, grip + gax * 0.009 + np.array([-0.0092, 0, 0]) + fwd * 0.003,
                0.002, "red", 8)
    # The left grip, the drive lever, in a slotted quadrant: forward to walk, back to stop. Under the thumb, the cloak
    # (cyan) and blink buttons.
    for dx in (-0.007, 0.007):
        box(m, -gx + dx - 0.003, -gx + dx + 0.003, 0.492, 0.497, gz - 0.025, gz + 0.03, "frame", bevel=0.0012)
    piv = np.array([-gx, 0.494, gz + 0.012])
    hand = np.array([-gx, gy + 0.018, gz - 0.006])
    bm.cylinder(m, piv, hand, 0.0026, "chrome", 8)
    lax = unit(hand - piv)
    lfwd = np.cross((1, 0, 0), lax)
    bm.obox(m, hand + lax * 0.012, ((1, 0, 0), lax, lfwd), (0.0068, 0.016, 0.008), "rubber", bevel=0.005)
    top_l = hand + lax * 0.028
    bm.lathe(m, top_l, lax, [(0, 0.0028), (0.0025, 0.0028), (0.004, 0.002)], "frame", 8)
    bm._glow_quad(m, (hand + lax * 0.018 + np.array([0.0072, 0, 0]), np.array([0.0, 0.0, -1.0]), lax, np.array([1.0, 0.0, 0.0])),
                  0.0, 0.0, 0.0028, 0.0028, 0.0006, {"kind": "lamp", "ink": bm.CYAN, "level": 0.7})
    bm.obox(m, hand + lax * 0.006 + np.array([0.0072, 0, 0]), (np.array([0.0, 0.0, -1.0]), lax, np.array([1.0, 0.0, 0.0])),
            (0.0026, 0.0026, 0.001), "frame", bevel=0.0006)
    # Overhead, on the underside of the neck's collar (the cab's ceiling over the pilot's head): two rows of breakers,
    # a dome lamp, and the hatch's manual release, a striped T-handle on two rods up into the collar, where the latches'
    # keepers are: pull it and they let go.
    y = COLLAR_Y - 0.002
    over = (np.array([0.0, y, 0.03]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, 1.0]), np.array([0.0, -1.0, 0.0]))
    bm.obox(m, bm._on(over, 0.0, 0.0, -0.001), over[1:], (0.04, 0.026, 0.003), "panel", bevel=0.0015)
    for j in range(2):
        for i in range(6):
            at = bm._on(over, -0.03 + i * 0.012, -0.004 + j * 0.016, 0.002)
            bm.cylinder(m, at, at + over[3] * 0.004, 0.0028, "dark", 8)
            bm.cylinder(m, at + over[3] * 0.004, at + over[3] * 0.0058, 0.0036, "rubber", 8)
    bm._glow_quad(m, over, 0.0, -0.02, 0.009, 0.0035, 0.0032, {"kind": "lamp", "ink": bm.WHITE, "level": 0.35})
    bm._label(m, over, 0.0, 0.021, "BREAKERS", 0.0034)
    pull = np.array([0.0, COLLAR_Y - 0.012, -0.036])
    for sx in (-1, 1):
        bm.cylinder(m, pull + (sx * 0.012, 0.0, 0.0), (sx * 0.012, COLLAR_Y + 0.004, -0.036), 0.0016, "chrome", 6)
    bm.obox(m, pull, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.018, 0.003, 0.004), "red", bevel=0.0015, tags={"hazard": True})
    return m, {}


def torso():
    m = Mesh()
    # The waist: a dark spine, two hexagonal segments round it, the spine showing between them.
    lathe(m, (0, 0.0, 0), (0, 1, 0), [(0, 0.028), (0.28, 0.028)], "gunmetal", 12)
    for rows in (((0.025, 0.045, 0.04, 0.04), (0.04, 0.058, 0.052, 0.05), (0.1, 0.066, 0.058, 0.054), (0.118, 0.054, 0.048, 0.046)),
                 ((0.135, 0.056, 0.05, 0.048), (0.152, 0.07, 0.062, 0.058), (0.225, 0.082, 0.068, 0.064), (0.245, 0.07, 0.058, 0.056))):
        facets(m, shell(rows, n=6, e1=(2.0, 2.0), e2=(2.0, 2.0), phase=np.pi / 6), "solar2")
    # A slim ram either side of the waist, holding the thorax on the spine.
    for s in (-1, 1):
        ram(m, (s * 0.062, 0.275, 0.03), (s * 0.05, 0.02, 0.025), 0.01)
    # The thorax: narrow at the bottom, broad and hunched at the shoulders, a keel down the front and a ridge behind.
    # (Its front from the hinge up is the hatch, `hatch`; inside it is the cab, `cab_inside`, with `cab` and `hatch_dash`.)
    R = chest_rings()
    panels(m, R, lambda i, j: not on_hatch(i, j), "solar")
    polygon(m, R[0], "solar", (0, -1, 0), "face")
    polygon(m, R[-1], "solar", (0, 1, 0), "face")
    cab_inside(m)
    at, normal = sv.surface(CHEST, CHEST_E1, CHEST_E2)
    # The carapace behind: a long angular plate either side of the spine and a ridge down it; over the shoulder blades
    # plates rising toward the upper shoulders.
    for s in (-1, 1):
        plate(m, (s * 0.07, 0.53, 0.15), (s * 0.5, 0.12, 1), (0, 1, 0.08),
              sv.mirror([(-0.045, 0.17), (0.06, 0.18), (0.08, -0.05), (0.02, -0.18), (-0.045, -0.11)], s), 0.02, "solar")
        plate(m, (s * 0.15, 0.68, 0.1), (s * 0.45, 0.8, 0.45), (s * 0.4, 0.2, 1),
              sv.mirror([(-0.065, 0.045), (0.07, 0.06), (0.09, -0.03), (0.01, -0.08), (-0.075, -0.035)], s), 0.018, "solar2")
    for y0, y1, h in ((0.36, 0.5, 0.03), (0.52, 0.66, 0.035), (0.68, 0.75, 0.028)):
        sv.beam(m, (0, y0, 0.145 + h * 0.2), (0, y1, 0.14 + h * 0.2), 0.016, h * 1.4, "frame", up=(0, 0.1, 1), bevel=0.004)
    # In front, under the hatch (whose own plates carry the V up over it): a smaller plate either side of the keel.
    for s in (-1, 1):
        M, sx = sv.on(at, normal, s * 0.1, 0.355, 0.01, (s, 0, 0))
        sv.fin(m, sv.mirror([(-0.045, 0.05), (0.055, 0.06), (0.045, -0.055), (-0.04, -0.04)], sx), M, 0.014, "solar2", bevel=0.005)
    # The shoulders: a yoke out to each upper socket (the climbing arms), a boss for each lower one under it (the gun
    # and the grenades), a small angular pauldron sloping over each yoke.
    for s in (-1, 1):
        ux, uy, uz = SHOULDER_U
        facets(m, along((s * 0.1, uy - 0.005, uz - 0.01), (s * (ux - 0.03), uy, uz),
                        [(0, 0.06, 0.055, 0.06), (0.7, 0.05, 0.05, 0.05), (1.0, 0.04, 0.04, 0.04)], n=6, e1=(2, 2), e2=(2, 2),
                        phase=np.pi / 6, front=(0, 0, -1)), "solar2", caps=(False, True))
        lathe(m, (s * (ux - 0.032), uy, uz), (s, 0, 0), [(0, 0.032), (0.004, 0.032)], "gunmetal", 12)
        lx, ly, lz = SHOULDER_L
        lathe(m, (s * (lx - 0.06), ly, lz), (s, 0, 0), [(0, 0.04), (0.022, 0.04), (0.028, 0.034)], "frame", 12)
        lathe(m, (s * (lx - 0.032), ly, lz), (s, 0, 0), [(0, 0.026), (0.004, 0.026)], "gunmetal", 10)
        plate(m, (s * 0.17, uy + 0.055, uz - 0.005), (s * 0.4, 1, -0.05), (0, 0, -1),
              sv.mirror([(-0.05, 0.065), (0.06, 0.055), (0.075, -0.035), (0.0, -0.07), (-0.055, -0.03)], s), 0.016, "solar")
    # The collar the neck rises from, and a cowl of plates hunched up behind it.
    lathe(m, (0, COLLAR_Y, 0.015), (0, 1, 0), [(0, 0.068), (0.035, 0.054), (0.06, 0.04)], "frame", 12)
    plate(m, (0, 0.8, 0.105), (0, 0.3, 1), (0, 1, -0.15), [(-0.06, 0.08), (0.06, 0.08), (0.075, -0.02), (0.03, -0.09), (-0.03, -0.09),
                                                           (-0.075, -0.02)], 0.018, "solar")
    for s in (-1, 1):
        plate(m, (s * 0.085, 0.79, 0.075), (s * 0.75, 0.25, 0.6), (s * 0.1, 1, -0.2),
              sv.mirror([(-0.04, 0.075), (0.035, 0.065), (0.05, -0.04), (-0.01, -0.085), (-0.05, -0.03)], s), 0.016, "solar2")
    pts = {"shoulderUL": [-SHOULDER_U[0], SHOULDER_U[1], SHOULDER_U[2]], "shoulderUR": list(SHOULDER_U),
           "shoulderLL": [-SHOULDER_L[0], SHOULDER_L[1], SHOULDER_L[2]], "shoulderLR": list(SHOULDER_L), "neck": [0, NECK, 0],
           "eye": list(CAB_EYE), "hatchHinge": list(HINGE), "ramR": [RAM_X, RAM_BASE[0], RAM_BASE[1]],
           "ramL": [-RAM_X, RAM_BASE[0], RAM_BASE[1]]}
    return m, pts


# The helm, back to front: (z, its top, its bottom, half width). Flat over the crown, then sloping to a snout.
HELM = [(0.105, 0.345, 0.2, 0.03), (0.08, 0.37, 0.13, 0.055), (0.02, 0.38, 0.115, 0.065), (-0.05, 0.375, 0.12, 0.064),
        (-0.11, 0.33, 0.15, 0.052), (-0.15, 0.29, 0.18, 0.034), (-0.175, 0.245, 0.228, 0.006)]


def visor(i, j):
    # The lower front of the helm is the visor: its sides and its underside in front.
    if (i >= 3 and j in (3, 7)) or (i >= 4 and j in (4, 6)):
        return "glass"
    return "solar"


def head():
    m = Mesh()
    # The neck: a dark segmented column.
    lathe(m, (0, -0.01, 0), (0, 1, 0), [(0, 0.026), (0.17, 0.026)], "gunmetal", 10)
    lathe(m, (0, 0.006, 0.0), (0, 1, 0), [(0, 0.034), (0.005, 0.037), (0.017, 0.037), (0.022, 0.033)], "frame", 10)
    # A faceted gorget round the neck, rising into the helm.
    facets(m, shell([(0.035, 0.038, 0.036, 0.04, 0.004), (0.06, 0.046, 0.045, 0.048, 0.0), (0.12, 0.05, 0.055, 0.055, -0.004),
                     (0.15, 0.045, 0.05, 0.05, -0.004)], n=6, e1=(2, 2), e2=(2, 2), phase=np.pi / 6), "solar2", caps=(True, False))
    # The helm: small, narrow, long front to back, a ridge over it and a keel under it, drawn to a point in front.
    rings = [ring((0, (top + bot) / 2, z), (1, 0, 0), (0, 1, 0), hw, (top - bot) / 2, (1.9, 1.9), (1.7, 1.7), 8, np.pi / 8)
             for z, top, bot, hw in HELM]
    info = []
    facets(m, rings, visor, jitter=0.001, seed=7, info=info)
    # A glint in each side of the visor.
    for i, j, c, n in info:
        if i == 4 and j in (3, 7):
            h = unit(np.cross((0, 1, 0), n))
            p = c + n * 0.0022 + np.array([0, 0.004, 0])
            sv.beam(m, p - h * 0.009, p + h * 0.009, 0.005, 0.0025, "eye", up=n, bevel=0.0)
    # A plate down the crown to a point over the visor, and a low crest swept back.
    plate(m, (0, 0.372, 0.005), (0, 1, 0), (0, 0, -1), [(-0.022, -0.065), (0.022, -0.065), (0.028, 0.03), (0.0, 0.07), (-0.028, 0.03)],
          0.01, "solar2", bevel=0.003)
    spike(m, (0, 0.374, 0.05), (0, 0.366, 0.16), 0.05, 0.012, (1, 0, 0), back=0.7)
    return m, {"eye": list(EYE)}


THIGH_SHELL = [(-0.05, 0.05, 0.05, 0.05), (-0.1, 0.075, 0.085, 0.075), (-0.25, 0.083, 0.09, 0.08), (-0.48, 0.072, 0.077, 0.07),
               (-0.66, 0.056, 0.06, 0.054), (-0.72, 0.042, 0.044, 0.044)]


def thigh():
    m = Mesh()
    joint(m, (0, 0, 0), (1, 0, 0), 0.046, 0.07)
    for s in (-1, 1):
        th = np.arange(7) * 2 * np.pi / 7 + 0.3
        plate(m, (s * 0.044, 0.0, 0.0), (s, 0, 0), (0, 1, 0), sv.mirror(list(zip(np.cos(th) * 0.05, np.sin(th) * 0.05)), s), 0.008, "solar2",
              bevel=0.003)
    facets(m, shell(THIGH_SHELL, n=8, e1=(1.3, 1.4), e2=(2.0, 2.0)), "solar", jitter=0.002, seed=11)
    # A long plate down its front, and a ram behind from the hip to the knee.
    plate(m, (0, -0.33, -0.088), (0, 0.06, -1), (0, 1, 0), [(-0.035, 0.17), (0.035, 0.17), (0.045, -0.12), (0.0, -0.2), (-0.045, -0.12)],
          0.014, "solar2")
    ram(m, (0, -0.1, 0.08), (0, -0.7, 0.05), 0.014)
    # The knee: a clevis down from the shell to the axle, the knuckle in it.
    fork(m, -0.7, -THIGH, 0.03, 0.04, 0.028)
    joint(m, (0, -THIGH, 0), (1, 0, 0), 0.036, 0.058)
    return m, {"knee": [0, -THIGH, 0]}


SHIN_SHELL = [(-0.06, 0.04, 0.05, 0.05), (-0.14, 0.06, 0.068, 0.078), (-0.3, 0.062, 0.066, 0.082), (-0.55, 0.048, 0.054, 0.058),
              (-0.72, 0.034, 0.04, 0.04), (-0.76, 0.028, 0.032, 0.032)]


def shin():
    m = Mesh()
    lathe(m, (0, 0.0, 0), (0, -1, 0), [(0, 0.022), (0.08, 0.026)], "gunmetal", 10)
    facets(m, shell(SHIN_SHELL, n=8, e1=(1.25, 1.4), e2=(1.8, 1.6)), "solar", jitter=0.002, seed=13)
    # The knee guard: a pointed plate rising in front of the knee.
    spike(m, (0, -0.13, -0.068), (0, 0.05, -0.07), 0.08, 0.014, (1, 0, 0), back=0.55)
    # A spur back off the calf, and a plate down the shin's front.
    spike(m, (0, -0.2, 0.07), (0, -0.05, 0.18), 0.065, 0.011, (1, 0, 0), back=0.6)
    plate(m, (0, -0.42, -0.062), (0, 0.04, -1), (0, 1, 0), [(-0.027, 0.15), (0.027, 0.15), (0.033, -0.12), (0.0, -0.17), (-0.033, -0.12)],
          0.012, "solar2")
    fork(m, -0.74, -SHIN, 0.024, 0.033, 0.022)
    joint(m, (0, -SHIN, 0), (1, 0, 0), 0.03, 0.046)
    return m, {"ankle": [0, -SHIN, 0]}


FOOT = [(0.095, 0.012, 0.018), (0.07, 0.036, 0.055), (0.02, 0.046, 0.08), (-0.06, 0.044, 0.064), (-0.16, 0.035, 0.044),
        (-0.26, 0.021, 0.026), (-0.315, 0.009, 0.011), (-TOE, 0.0015, 0.002)]


def foot():
    m = Mesh()
    # The ankle: lugs either side of the shin's knuckle, on a turned block.
    for s in (-1, 1):
        box(m, *ba.span(s * 0.025, s * 0.036), -0.06, 0.028, -0.026, 0.026, "frame", bevel=0.005)
    lathe(m, (0, -0.075, 0), (0, 1, 0), [(0, 0.044), (0.018, 0.042), (0.03, 0.03)], "frame", 10)
    sole = -ANKLE
    # One long foot drawn to a point, a ridge along its top, its sole flat and dark; a heel spur; a short claw either side.
    rings = [ring((0, sole, z), (1, 0, 0), (0, 1, 0), w, (h, 0.0), (1.4, 1.4), (6.0, 6.0), 8, 0.0) for z, w, h in FOOT]
    facets(m, rings, lambda i, j: "rubber" if j >= 4 or i < 0 and j == 2 else "solar", jitter=0.0012, seed=5)
    spike(m, (0, sole + 0.03, 0.06), (0, sole + 0.008, 0.15), 0.035, 0.012, (1, 0, 0), back=0.5)
    for s in (-1, 1):
        spike(m, (s * 0.038, sole + 0.012, -0.04), (s * 0.065, sole + 0.004, -0.12), 0.026, 0.009, (0, 1, 0), mat="frame", back=0.4)
    return m, {"sole": [0, sole, 0], "toe": [0, sole, -TOE]}


ARM_SHELL = [(-0.045, 0.042, 0.042, 0.042), (-0.1, 0.058, 0.06, 0.056), (-0.3, 0.06, 0.058, 0.058), (-0.52, 0.048, 0.048, 0.048),
             (-0.59, 0.038, 0.038, 0.038)]


def upper_arm():
    m = Mesh()
    joint(m, (0, 0, 0), (1, 0, 0), 0.044, 0.06)
    facets(m, shell(ARM_SHELL, n=8, e1=(1.4, 1.5), e2=(1.8, 1.8), phase=np.pi / 8), "solar", jitter=0.0015, seed=17)
    plate(m, (0.0, -0.26, 0.06), (0, 0.0, 1), (0, 1, 0), [(-0.03, 0.14), (0.03, 0.14), (0.035, -0.1), (0, -0.15), (-0.035, -0.1)],
          0.012, "solar2")
    fork(m, -0.58, -UPPER_ARM, 0.025, 0.034, 0.022)
    joint(m, (0, -UPPER_ARM, 0), (1, 0, 0), 0.032, 0.05)
    return m, {"elbow": [0, -UPPER_ARM, 0]}


FORE_SHELL = [(-0.05, 0.034, 0.034, 0.038), (-0.1, 0.05, 0.048, 0.054), (-0.32, 0.048, 0.045, 0.048), (-0.52, 0.039, 0.037, 0.039),
              (-0.575, 0.03, 0.03, 0.03)]


def forearm_shell(m):
    lathe(m, (0, 0.0, 0), (0, -1, 0), [(0, 0.02), (0.07, 0.024)], "gunmetal", 10)
    facets(m, shell(FORE_SHELL, n=8, e1=(1.3, 1.4), e2=(1.8, 1.8), phase=np.pi / 8), "solar", jitter=0.0015, seed=19)
    # The elbow guard: a blade back and up past the elbow.
    spike(m, (0, -0.15, 0.044), (0, 0.05, 0.075), 0.055, 0.011, (1, 0, 0), back=0.55)
    plate(m, (0.0, -0.3, -0.046), (0, 0.0, -1), (0, 1, 0), [(-0.025, 0.13), (0.025, 0.13), (0.03, -0.09), (0, -0.13), (-0.03, -0.09)],
          0.01, "solar2")
    # The wrist.
    lathe(m, (0, -0.57, 0), (0, -1, 0), [(0, 0.024), (0.05, 0.022)], "gunmetal", 10)
    joint(m, (0, -FOREARM, 0), (1, 0, 0), 0.026, 0.042, bolts=False)


def talon(m, base, d1, d2, l1, l2, w):
    """A finger of a claw: two faceted segments, the second curling, to a point."""
    base = np.asarray(base, dtype=np.float64)
    a = base
    b = a + unit(d1) * l1
    c = b + unit(d2) * l2
    facets(m, along(a, b, [(0, w, w, w), (0.5, w * 1.1, w, w), (1.0, w * 0.85, w * 0.8, w * 0.8)], n=6, e1=(1.5, 1.5), e2=(1.5, 1.5),
                    front=(0, 0, -1)), "solar2", caps=(True, True))
    lathe(m, b - np.array([w, 0, 0]), (1, 0, 0), [(0, w * 0.8), (2 * w, w * 0.8)], "frame", 8)
    facets(m, along(b, c, [(0, w * 0.8, w * 0.75, w * 0.75), (0.6, w * 0.6, w * 0.5, w * 0.5), (1.0, 0.0015, 0.0015, 0.0015)], n=6,
                    e1=(1.5, 1.5), e2=(1.5, 1.5), front=(0, 0, -1)), "frame", caps=(True, False))


# The claw's three talons: where each turns on the palm (in the forearm's frame), the way its two segments go, and how
# long they are. The two in front, and the thumb behind. Upper right, it is the hand that lifts the pilot in
# (`forearm_bare`, `talon`, `talon_left`, `talon_thumb`): the talons close round their chest, the front two curling
# back toward the thumb and the thumb forward.
TALONS = [((0.022, -FOREARM - 0.07, -0.012), (0.08, -1, -0.32), (0.04, -0.75, -0.75), 0.08, 0.075),
          ((-0.022, -FOREARM - 0.07, -0.012), (-0.08, -1, -0.32), (-0.04, -0.75, -0.75), 0.08, 0.075),
          ((0.0, -FOREARM - 0.06, 0.022), (0, -0.9, 0.55), (0, -0.85, -0.2), 0.065, 0.06)]


def palm(m):
    w0 = -FOREARM
    facets(m, along((0, w0 - 0.01, 0), (0, w0 - 0.075, -0.005),
                    [(0, 0.028, 0.026, 0.026), (0.5, 0.04, 0.032, 0.03), (1.0, 0.034, 0.026, 0.024)], n=8, e1=(1.6, 1.6), e2=(1.6, 1.6)),
           "solar")


def forearm():
    m = Mesh()
    forearm_shell(m)
    # The hand: a small faceted palm and three long talons, two in front and a thumb behind, open to grip.
    palm(m)
    for base, d1, d2, l1, l2 in TALONS:
        talon(m, base, d1, d2, l1, l2, 0.011)
    return m, {"wrist": [0, -FOREARM, 0], "tip": [0, -CLAW_TIP, 0]}


def forearm_bare():
    """The forearm with its palm but not its talons, which are drawn turning on it as it grips."""
    m = Mesh()
    forearm_shell(m)
    palm(m)
    return m, {"wrist": [0, -FOREARM, 0], "talonR": list(TALONS[0][0]), "talonL": list(TALONS[1][0]), "thumb": list(TALONS[2][0])}


def one_talon(k):
    """A talon by itself, round where it turns on the palm, with the knuckle it turns on."""
    m = Mesh()
    base, d1, d2, l1, l2 = TALONS[k]
    talon(m, (0, 0, 0), d1, d2, l1, l2, 0.011)
    lathe(m, (-0.014, 0, 0), (1, 0, 0), [(0, 0.009), (0.028, 0.009)], "gunmetal", 8)
    return m, {}


def grip_z(y):
    """How far back the middle of the grip is at height y: a plow handle, raked back and curving further at the butt."""
    t = GRIP_TOP - y
    return -0.06 + 0.3 * t + 0.6 * t * t


def grip_at(y):
    return np.array([0.0, y, grip_z(y)])


def grip_front(y):
    """The way the grip's front strap faces at height y: ahead, square to the rake."""
    return unit((0.0, -(0.3 + 1.2 * (GRIP_TOP - y)), -1.0))


def grip_along(y):
    """Up the grip at height y."""
    return unit((0.0, 1.0, -(0.3 + 1.2 * (GRIP_TOP - y))))


GRIP_ROWS = [(GRIP_TOP + 0.01, 0.04, 0.055, 0.06), (0.04, 0.043, 0.058, 0.062), (-0.04, 0.045, 0.058, 0.064), (-0.11, 0.045, 0.058, 0.068),
             (-0.15, 0.043, 0.055, 0.07), (GRIP_BUTT, 0.036, 0.046, 0.06)]


def fist():
    """The gun hand closed round the pistol's grip, in the pistol's frame: the back of the hand behind the grip from the
    wrist down, three fingers round its front from the right, the first through the guard on the trigger, the thumb
    along the left of the frame."""
    m = Mesh()
    rings = []
    for y in (0.05, -0.02, -0.08, -0.142):
        c, f = grip_at(y), grip_front(y)
        rings.append(ring(c - f * 0.086 + np.array([0.012, 0, 0]), (1, 0, 0), f, 0.06, (0.018, 0.024), (2, 2), (2, 2), 6, np.pi / 6))
    facets(m, rings, "solar")
    for y in (-0.028, -0.075, -0.122):
        c, f, t = grip_at(y), grip_front(y), grip_along(y)
        pts = [c + np.array([0.065, 0, 0]) - f * 0.045, c + np.array([0.067, 0, 0]) + f * 0.03, c + np.array([0.04, 0, 0]) + f * 0.079,
               c + np.array([-0.035, 0, 0]) + f * 0.079, c + np.array([-0.065, 0, 0]) + f * 0.035]
        for a, b, mt in zip(pts[:-1], pts[1:], ("frame", "solar2", "frame", "solar2")):
            sv.beam(m, a, b, 0.034, 0.042, mt, up=t, bevel=0.006)
        for q in pts[1:-1]:
            lathe(m, q - t * 0.023, t, [(0, 0.018), (0.046, 0.018)], "gunmetal", 8)
    trig = np.array([0.008, 0.034, -0.133])
    pts = [np.array([0.062, 0.055, 0.005]), np.array([0.058, 0.048, -0.085]), trig]
    sv.beam(m, pts[0], pts[1], 0.03, 0.036, "frame", up=(0, 1, 0), bevel=0.006)
    sv.beam(m, pts[1], pts[2], 0.028, 0.03, "solar2", up=(0, 1, 0), bevel=0.005)
    lathe(m, pts[1] - np.array([0, 0.02, 0]), (0, 1, 0), [(0, 0.017), (0.04, 0.017)], "gunmetal", 8)
    pts = [np.array([-0.055, 0.066, 0.035]), np.array([-0.071, 0.098, -0.03]), np.array([-0.068, 0.106, -0.095])]
    sv.beam(m, pts[0], pts[1], 0.034, 0.03, "frame", up=(-1, 0, 0), bevel=0.006)
    sv.beam(m, pts[1], pts[2], 0.03, 0.026, "solar2", up=(-1, 0, 0), bevel=0.005)
    return m


def forearm_gun():
    m = Mesh()
    forearm_shell(m)
    # The fist, built round the grip as the pistol's frame has it, turned into the forearm's: the pistol's up is the
    # forearm's -Z, its back (+Z) the forearm's +Y.
    G = np.eye(4)
    G[:3, 0], G[:3, 1], G[:3, 2], G[:3, 3] = (1, 0, 0), (0, 0, -1), (0, 1, 0), GRIP
    sv.put(m, fist(), G)
    return m, {"wrist": [0, -FOREARM, 0], "grip": [round(v, 4) for v in GRIP]}


def support_frame():
    """The support forearm's axes in the pistol's frame, as `Mech.bone` makes them: +Y back up the bone, x the right
    (the pistol's x, which is the torso's right as `phasmGun` turns it), z = x cross y (down, the arm held ahead)."""
    y = -unit(SUPPORT_DIR)
    x = unit(np.array([1.0, 0, 0]) - y * y[0])
    return x, y, np.cross(x, y)


def support_point():
    """Where the support hand's wrist goes in the pistol's frame, to put its palm at PALM_AT."""
    x, y, z = support_frame()
    off = np.array(PALM) - np.array([0.0, -FOREARM, 0.0])
    return np.array(PALM_AT) - (x * off[0] + y * off[1] + z * off[2])


def finger(m, base, dirs, lens, w, mats):
    """A finger of jointed faceted segments, a knuckle at each bend, drawn to a blunt point."""
    p = np.asarray(base, dtype=np.float64)
    for k, (d, L) in enumerate(zip(dirs, lens)):
        q = p + unit(d) * L
        last = k == len(dirs) - 1
        rows = [(0, w, w, w), (0.5, w * 1.05, w, w), (1.0, w * 0.5, w * 0.45, w * 0.45) if last else (1.0, w * 0.92, w * 0.9, w * 0.9)]
        facets(m, along(p, q, rows, n=6, e1=(1.6, 1.6), e2=(1.6, 1.6), front=(0, 0, -1)), mats[k], caps=(True, True))
        if not last:
            lathe(m, q - np.array([w * 1.05, 0, 0]), (1, 0, 0), [(0, w * 0.85), (2.1 * w, w * 0.85)], "gunmetal", 8)
        p = q


def forearm_support():
    m = Mesh()
    forearm_shell(m)
    w0 = -FOREARM
    # An open hand cupped to cradle the gun fist: the palm up (-Z), pads raised along its sides, three fingers on past
    # the wrist curling up, the thumb rising on the left.
    facets(m, along((0, w0 - 0.008, 0.004), (0, w0 - 0.105, 0.004), [(0, 0.032, 0.012, 0.02), (0.25, 0.05, 0.016, 0.026),
                                                                     (1.0, 0.048, 0.012, 0.022)], n=8, e1=(2, 2), e2=(2, 2),
                    phase=np.pi / 8, front=(0, 0, -1)), "solar")
    for sx in (-1, 1):
        facets(m, along((sx * 0.033, w0 - 0.02, -0.008), (sx * 0.036, w0 - 0.095, -0.008),
                        [(0, 0.011, 0.01, 0.004), (0.5, 0.015, 0.015, 0.006), (1, 0.01, 0.008, 0.004)], n=6, e1=(2, 2), e2=(2, 2),
                        front=(0, 0, -1)), "solar2")
    for x0, sp in ((-0.03, -0.12), (0.0, 0.0), (0.03, 0.12)):
        finger(m, (x0, w0 - 0.1, -0.002), [(sp, -1, -0.12), (sp * 0.5, -0.5, -0.87), (0, -0.2, -1)], [0.07, 0.05, 0.035], 0.013,
               ("solar2", "solar2", "frame"))
    finger(m, (-0.046, w0 - 0.035, -0.004), [(-0.45, -0.55, -0.7), (-0.05, -0.45, -0.9)], [0.05, 0.045], 0.014, ("solar2", "frame"))
    return m, {"wrist": [0, -FOREARM, 0], "palm": list(PALM)}


def tube(m, pts, hw, d, mat, n=24, caps=(True, True)):
    """A smooth bar swept through points in the pistol's middle plane (x = 0): `hw` half wide across it, `d` half deep in
    the plane, rounded."""
    P = np.asarray(pts, dtype=np.float64)
    Q = np.concatenate([P[:1] * 2 - P[1:2], P, P[-1:] * 2 - P[-2:-1]])
    out = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = Q[i:i + 4]
        for t in np.linspace(0, 1, n // (len(P) - 1), endpoint=False):
            out.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    out.append(P[-1])
    C = np.array(out)
    rings = []
    for i, c in enumerate(C):
        tg = unit(C[min(i + 1, len(C) - 1)] - C[max(i - 1, 0)])
        f = unit(np.cross((1.0, 0, 0), tg))
        rings.append(ring(c, (1, 0, 0), f, hw, (d, d), (2.4, 2.4), (2.4, 2.4), 12))
    sv.loft(m, rings, mat, caps=caps)


def pistol():
    m = Mesh()
    cy, cz = CYL_C[1], CYL_C[2]
    zr, zf = cz + CYL_HALF, cz - CYL_HALF
    # The grip: walnut over a plow-handle frame, blued straps down its back and front, a brass escutcheon each side.
    rings = [ring(grip_at(y), (1, 0, 0), grip_front(y), hw, (fd, bd), (2.6, 2.6), (2.6, 2.6), 20) for y, hw, fd, bd in GRIP_ROWS]
    sv.loft(m, rings, "walnut", caps=(False, True))
    for sgn, depth, y0 in ((-1, "bd", GRIP_TOP + 0.04), (1, "fd", GRIP_TOP - 0.01)):
        strap = []
        for y, hw, fd, bd in [(y0, 0.04, 0.055, 0.06)] + GRIP_ROWS[1:-1] + [(GRIP_BUTT + 0.006, 0.036, 0.046, 0.06)]:
            off = bd if depth == "bd" else fd
            strap.append(ring(grip_at(y) + grip_front(y) * sgn * (off - 0.002), (1, 0, 0), grip_front(y), 0.027, (0.007, 0.007), (2, 2),
                              (2, 2), 8, np.pi / 8))
        sv.loft(m, strap, "blued", caps=(True, True))
    t = grip_along(GRIP_BUTT)
    plate(m, grip_at(GRIP_BUTT) - t * 0.004 + grip_front(GRIP_BUTT) * -0.007, -t, grip_front(GRIP_BUTT),
          [(-0.034, -0.062), (0.034, -0.062), (0.04, 0.0), (0.03, 0.045), (-0.03, 0.045), (-0.04, 0.0)], 0.01, "blued", bevel=0.003)
    for sx in (-1, 1):
        y = -0.04
        lathe(m, grip_at(y) + np.array([sx * 0.043, 0, 0]), (sx, 0, 0), [(0, 0.014), (0.004, 0.012), (0.006, 0.0)], "brass", 14,
              caps=False)
    # The frame: the recoil shield behind the cylinder, the body behind it the hammer rides in, the top strap over the
    # cylinder (a groove along it, a notch at its back for the rear sight), the bottom strap under it, the front of the
    # frame the barrel screws into, the base pin's head under the barrel.
    lathe(m, (0, cy, zr + 0.003), (0, 0, 1), [(0, CYL_R - 0.006), (0.008, CYL_R + 0.002), (0.038, CYL_R + 0.002), (0.05, CYL_R - 0.03)],
          "blued", 32)
    taper(m, "z", zr + 0.04, 0.035, (-0.07, 0.07, GRIP_TOP, 0.415), (-0.05, 0.05, 0.13, 0.39), "blued", bevel=0.026)
    for sx in (-1, 1):
        box(m, *ba.span(sx * 0.012, sx * 0.05), cy + CYL_R + 0.004, STRAP_TOP, zf - 0.004, zr + 0.04, "blued", bevel=0.006)
        box(m, *ba.span(sx * 0.011, sx * 0.044), STRAP_TOP - 0.006, SIGHT_Y, SIGHT_REAR[2] - 0.03, SIGHT_REAR[2] + 0.027, "blued", bevel=0.004)
    box(m, -0.012, 0.012, cy + CYL_R + 0.004, GROOVE_Y, zf - 0.004, zr + 0.04, "blued", bevel=0.002)
    box(m, -0.011, 0.011, STRAP_TOP - 0.01, SIGHT_Y - 0.022, SIGHT_REAR[2] - 0.03, SIGHT_REAR[2] + 0.027, "blued", bevel=0.002)
    box(m, -0.055, 0.055, 0.095, cy - CYL_R - 0.004, zf - 0.004, zr + 0.04, "blued", bevel=0.008)
    taper(m, "z", FRAME_FRONT, zf - 0.004, (-0.058, 0.058, 0.2, STRAP_TOP - 0.012), (-0.072, 0.072, 0.095, STRAP_TOP), "blued", bevel=0.012)
    lathe(m, (0, cy, FRAME_FRONT + 0.002), (0, 0, -1), [(0, 0.022), (0.03, 0.022), (0.036, 0.016), (0.036, 0.0)], "blued", 14, caps=False)
    # The hammer, cocked: its body in the frame, its spur back over the web of the hand.
    plate(m, (0, 0.375, -0.025), (1, 0, 0), (0, 1, 0), [(0.04, -0.045), (0.035, 0.03), (-0.025, 0.05), (-0.06, 0.01), (-0.03, -0.05)],
          0.04, "blued", bevel=0.007)
    plate(m, (0, 0.395, 0.01), (1, 0, 0), (0, 1, 0), [(0.01, 0.02), (-0.085, 0.04), (-0.11, 0.025), (-0.09, -0.002), (0.0, -0.02)],
          0.036, "blued", bevel=0.006)
    sv.beam(m, (0, 0.428, 0.055), (0, 0.435, 0.1), 0.046, 0.012, "blued", up=(0, 1, 0.3), bevel=0.003)
    # The trigger guard, a loop under the frame down to the grip's front strap, and the trigger in it.
    loop = [(0.105, -0.208), (0.045, -0.218), (-0.005, -0.192), (-0.03, -0.145), (-0.03, -0.1), (-0.01, -0.07), (0.02, -0.064)]
    tube(m, [(0.0, y, z) for y, z in loop], 0.016, 0.011, "blued", n=36)
    tube(m, [(0.0, 0.1, -0.152), (0.0, 0.06, -0.152), (0.0, 0.03, -0.142), (0.0, 0.014, -0.124)], 0.009, 0.008, "blued", n=12)
    # The barrel: long and round, a collar where it leaves the frame, the crown at the muzzle and the bore.
    length = FRAME_FRONT + 0.004 - MUZZLE_Z
    lathe(m, (0, BORE_Y, FRAME_FRONT + 0.004), (0, 0, -1), [(0, 0.074), (0.07, 0.074), (0.082, BARREL_R), (length - 0.006, BARREL_R),
                                                           (length, BARREL_R - 0.006)], "blued", 28)
    lathe(m, (0, BORE_Y, MUZZLE_Z + 0.002), (0, 0, -1), [(0, 0.026), (0.0025, 0.026), (0.0025, 0.0)], "dark", 16, caps=False)
    # The ejector rod's housing all along under the barrel on the right, its button at the front, the screw that holds it.
    ex, ey = 0.045, 0.31
    lathe(m, (ex, ey, FRAME_FRONT + 0.004), (0, 0, -1), [(0, 0.03), (0.73, 0.03), (0.75, 0.024), (0.75, 0.0)], "blued", 16, caps=False)
    lathe(m, (ex, ey, FRAME_FRONT - 0.746), (0, 0, -1), [(0, 0.008), (0.012, 0.008), (0.014, 0.02), (0.03, 0.02), (0.034, 0.014),
                                                        (0.034, 0.0)], "blued", 12, caps=False)
    lathe(m, (ex + 0.026, ey, -0.56), (1, 0, 0), [(0, 0.013), (0.006, 0.012), (0.008, 0.0)], "blued", 10, caps=False)
    # The front sight: a tall blade on the barrel's end, ramped toward the muzzle, square behind, a brass bead in its back.
    h = (SIGHT_Y - (BORE_Y + BARREL_R - 0.008)) / 2
    plate(m, (0, SIGHT_Y - h, SIGHT_FRONT[2] - 0.005), (1, 0, 0), (0, 1, 0), [(-0.012, -h), (0.05, -h), (0.002, h), (-0.012, h)],
          0.016, "blued", bevel=0.002)
    lathe(m, (0, SIGHT_Y - 0.009, SIGHT_FRONT[2] + 0.0065), (0, 0, 1), [(0, 0.0065), (0.002, 0.006), (0.0032, 0.0)], "brass", 12, caps=False)
    pts = {"muzzle": [0, round(BORE_Y, 4), MUZZLE_Z], "cylinder": list(CYL_C), "sight_front": list(SIGHT_FRONT),
           "sight_rear": list(SIGHT_REAR), "support": [round(float(v), 4) for v in support_point()]}
    return m, pts


def cylinder(holds=6):
    m = Mesh()
    # More chambers, smaller ones, each still in line with the bore.
    cr = {6: 1.0, 7: 0.9, 8: 0.78}[holds]
    # A big fluted drum of six chambers (or more) about its own Z, chamfered front and back; a flute between every two chambers.
    n = 8 * holds
    th = np.pi / 2 + np.arange(n) * 2 * np.pi / n if holds != 6 else np.arange(n) * 2 * np.pi / n
    flutes = np.pi / 2 + np.pi / holds + np.arange(holds) * 2 * np.pi / holds
    d = np.min(np.abs((th[:, None] - flutes[None] + np.pi) % (2 * np.pi) - np.pi), axis=1)
    groove = np.where(d < np.pi / 2 / holds, np.cos(d * holds), 0.0)
    rows = [(-CYL_HALF, CYL_R - 0.008, 0), (-CYL_HALF + 0.008, CYL_R, 0), (-0.1, CYL_R, 0), (-0.08, CYL_R, 1), (0.08, CYL_R, 1),
            (0.1, CYL_R, 0), (CYL_HALF - 0.008, CYL_R, 0), (CYL_HALF, CYL_R - 0.008, 0)]
    rings = []
    for z, r, f in rows:
        rr = r - 0.024 * f * groove
        rings.append(np.stack([np.cos(th) * rr, np.sin(th) * rr, np.full(n, z)], 1))
    sv.loft(m, rings, "blued", caps=(True, True))
    # The chambers, loaded: the top one in line with the bore. Their mouths in front, the bullets' noses in them; the
    # cartridges' brass rims behind.
    for k in range(holds):
        a = math.pi / 2 + k * 2 * math.pi / holds
        c = np.array([math.cos(a) * CHAMBER_PITCH, math.sin(a) * CHAMBER_PITCH, 0.0])
        lathe(m, c + np.array([0, 0, -CYL_HALF + 0.002]), (0, 0, -1),
              [(0, CHAMBER_R * cr + 0.005 * cr), (0.004, CHAMBER_R * cr), (0.004, 0.031 * cr), (0.006, 0.026 * cr), (0.009, 0.016 * cr), (0.0105, 0.0)],
              ["blued", "dark", "lead", "lead", "lead"], 16, caps=False)
        lathe(m, c + np.array([0, 0, CYL_HALF - 0.002]), (0, 0, 1), [(0, 0.047 * cr), (0.005, 0.047 * cr), (0.005, 0.014), (0.006, 0.014), (0.006, 0.0)],
              ["brass", "brass", "brass", "lead"], 16, caps=False)
    lathe(m, (0, 0, -CYL_HALF + 0.002), (0, 0, -1), [(0, 0.024), (0.0025, 0.024), (0.0025, 0.0)], "dark", 12, caps=False)
    return m, {}


def cluster():
    m = Mesh()
    # The core and its end caps, the fuse on top; twelve bomblets packed round the core in two rows.
    lathe(m, (0, -0.15, 0), (0, 1, 0), [(0, 0.04), (0.3, 0.04)], "gunmetal", 12)
    for y, s in ((-0.16, 1), (0.16, -1)):
        lathe(m, (0, y, 0), (0, s, 0), [(0, 0.0), (0, 0.07), (0.006, 0.088), (0.026, 0.088), (0.034, 0.06), (0.034, 0.04)], "frame", 16,
              caps=False)
    lathe(m, (0, 0.16, 0), (0, 1, 0), [(0, 0.022), (0.03, 0.02), (0.034, 0.0)], "gunmetal", 10, caps=False)
    for row, y in enumerate((-0.065, 0.065)):
        for k in range(6):
            a = (k + 0.5 * row) * math.pi / 3
            c = np.array([math.cos(a) * 0.07, y, math.sin(a) * 0.07])
            bomb(m, c, 0.05, np.array([math.cos(a), 0, math.sin(a)]))
    return m, {}


def bomb(m, c, r, out):
    """A bomblet: a faceted spheroid, a dark band round it."""
    c = np.asarray(c, dtype=np.float64)
    up = np.array([0.0, 1.0, 0.0])
    side = unit(np.cross(up, out))
    rows = [(-1.0, 0.0), (-0.7, 0.62), (-0.25, 0.97), (0.25, 0.97), (0.7, 0.62), (1.0, 0.0)]
    rings = [ring(c + up * (t * r * 0.95), out, side, rr * r, rr * r, 2.0, 2.0, 8, np.pi / 8) for t, rr in rows]
    facets(m, rings, "solar2")
    lathe(m, c - up * 0.008, up, [(0, r * 1.0), (0.016, r * 1.0)], "frame", 12)


def bomblet():
    m = Mesh()
    bomb(m, (0, 0, 0), 0.05, np.array([1.0, 0, 0]))
    return m, {}


# MARK: painting

def solar_overlay(mesh, size, dens, maps, col, rough, metal, seed):
    """Paints the solar panels over what build_mech.py painted: each flat facet of `solar` a panel of cells fitted to
    it, in its frame; the chamfers of a panel's edge its frame. What the painting laid over them (occlusion, grime,
    dust) is kept, as a share of the material's own colour."""
    cid, _, _, loc = maps
    texel = 1.0 / dens
    ids = [k for k, ch in enumerate(mesh.charts) if ch.mat in SOLAR_MATS]
    if not ids:
        return
    ys, xs = np.nonzero(np.isin(cid, ids))
    C = cid[ys, xs]
    uvall = loc[ys, xs].astype(np.float64)
    order = np.argsort(C, kind="stable")
    counts = np.bincount(C, minlength=len(mesh.charts))
    starts = np.concatenate([[0], np.cumsum(counts)])
    rng = np.random.default_rng(seed + 77)

    def cover(d, hw):
        return np.clip((hw - d) / texel + 0.5, 0, 1)

    def lum(c):
        return c @ np.array([0.2126, 0.7152, 0.0722])

    for k in ids:
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        ch = mesh.charts[k]
        y, x = ys[idx], xs[idx]
        base, base_r, _ = bm.MATS[ch.mat]
        had = col[y, x].astype(np.float64)
        shade = np.clip(lum(had) / max(lum(np.asarray(base)), 1e-6), 0, 1.4)[:, None]
        dr = np.clip(rough[y, x] - base_r, -0.1, 0.4) * 0.6
        if ch.kind in ("edge", "corner"):
            c = np.repeat(FRAME_COL[None], len(idx), 0)
            col[y, x] = c * shade
            rough[y, x] = 0.3 + dr
            metal[y, x] = 0.88
            continue
        uv = uvall[idx]
        # How far each texel is from the panel's edge.
        d = np.full(len(idx), 9.0)
        for a, b in ch.edges:
            a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
            e = b - a
            t = np.clip(((uv - a) @ e) / max(e @ e, 1e-12), 0, 1)
            d = np.minimum(d, np.linalg.norm(uv - (a + t[:, None] * e), axis=1))
        # The cells, fitted whole between the frame each way.
        lo, hi = ch.lo + FRAME_W, ch.hi - FRAME_W
        ext = np.maximum(hi - lo, 1e-4)
        cnt = np.maximum(1, np.round(ext / CELL))
        cs = ext / cnt
        g = (uv - lo) / cs
        f = g - np.floor(g)
        du, dv = np.minimum(f[:, 0], 1 - f[:, 0]) * cs[0], np.minimum(f[:, 1], 1 - f[:, 1]) * cs[1]
        gap = np.maximum(cover(np.minimum(du, dv), GAP_HW), cover(du + dv, CHAMFER * 0.7071))
        # Two busbars down each cell, the long way of the panel.
        along_u = cs[0] <= cs[1]
        fb = f[:, 0] if along_u else f[:, 1]
        cw = cs[0] if along_u else cs[1]
        bus = np.maximum(cover(np.abs(fb - 1 / 3) * cw, BUS_HW), cover(np.abs(fb - 2 / 3) * cw, BUS_HW)) * (1 - gap)
        # A little difference from panel to panel and cell to cell.
        cell_id = np.floor(g).astype(np.int64)
        jit = bm._hash(cell_id[:, 0], cell_id[:, 1], np.full(len(idx), k), seed + 5)
        tone = rng.uniform(0.82, 1.18) * (0.94 + 0.12 * jit)
        hue = np.array([1.0, 1.0, 1.0]) + rng.uniform(-0.08, 0.08) * np.array([-0.6, -0.2, 1.0])
        c = np.asarray(CELL_COL[ch.mat]) * hue * tone[:, None]
        r = np.full(len(idx), 0.12 + rng.uniform(-0.02, 0.04))
        mt = np.zeros(len(idx))
        for cov, cc, rr, mm in ((gap, BACK_COL, 0.5, 0.15), (bus, BUS_COL, 0.32, 0.95)):
            c = c * (1 - cov[:, None]) + np.asarray(cc) * cov[:, None]
            r = r * (1 - cov) + rr * cov
            mt = mt * (1 - cov) + mm * cov
        # The frame round the panel, its inner lip catching the light, and the seam at the edge.
        fr = cover(d, FRAME_W)
        lip = cover(np.abs(d - FRAME_W + texel * 0.6), texel * 0.7) * fr
        seam = cover(d, SEAM_W)
        fc = np.asarray(FRAME_COL) * (1 - lip[:, None]) + np.asarray(LIP_COL) * lip[:, None]
        c = c * (1 - fr[:, None]) + fc * fr[:, None]
        r = r * (1 - fr) + 0.3 * fr
        mt = mt * (1 - fr) + 0.88 * fr
        c = c * (1 - seam[:, None]) + np.asarray(SEAM_COL) * seam[:, None]
        r = r * (1 - seam) + 0.85 * seam
        mt = mt * (1 - seam)
        col[y, x] = c * shade
        rough[y, x] = np.clip(r + dr, 0.04, 1)
        metal[y, x] = mt


BARE_STEEL = lin(168, 168, 172)
PATINA = lin(84, 74, 78)
WALNUT_DARK, WALNUT_LIGHT = lin(46, 24, 12), lin(118, 70, 36)


def steel_overlay(mesh, size, dens, maps, col, rough, metal, seed):
    """Paints the revolver over what build_mech.py painted: the bluing thinned to a plum patina in patches and worn to
    bright steel along every edge and rim, the walnut grained along the grip. What the painting laid over them
    (occlusion, grime) is kept, as a share of the material's own colour."""
    cid, pos, _, loc = maps
    texel = 1.0 / dens
    ids = [k for k, ch in enumerate(mesh.charts) if ch.mat in ("blued", "walnut")]
    if not ids:
        return
    ys, xs = np.nonzero(np.isin(cid, ids))
    C = cid[ys, xs]
    P = pos[ys, xs].astype(np.float64)
    uvall = loc[ys, xs].astype(np.float64)
    order = np.argsort(C, kind="stable")
    counts = np.bincount(C, minlength=len(mesh.charts))
    starts = np.concatenate([[0], np.cumsum(counts)])
    lum = np.array([0.2126, 0.7152, 0.0722])
    for k in ids:
        idx = order[starts[k]:starts[k + 1]]
        if len(idx) == 0:
            continue
        ch = mesh.charts[k]
        y, x = ys[idx], xs[idx]
        p = P[idx]
        base, base_r, _ = bm.MATS[ch.mat]
        shade = np.clip((col[y, x] @ lum) / max(np.dot(base, lum), 1e-6), 0, 1.4)[:, None]
        if ch.mat == "walnut":
            g = (p @ unit((0.3, 0.0, 1.0))) * 130 + 0.9 * bm.fbm(p, (5, 2, 5), 3, seed + 61) + 0.15 * bm.fbm(p, 40, 2, seed + 62)
            band = (0.5 + 0.5 * np.sin(2 * np.pi * g)) ** 1.5
            fine = 0.5 + 0.5 * bm.fbm(p, (220, 14, 220), 2, seed + 63)
            figure = np.clip(0.5 + bm.fbm(p, 9, 3, seed + 69), 0, 1)
            t = np.clip(0.3 + 0.3 * band + 0.25 * fine + 0.25 * figure - 0.15, 0, 1)[:, None]
            c = np.asarray(WALNUT_DARK) * (1 - t) + np.asarray(WALNUT_LIGHT) * t
            col[y, x] = c * shade
            rough[y, x] = np.clip(0.36 + 0.12 * fine - 0.08 * band, 0.2, 0.6)
            metal[y, x] = 0.0
            continue
        # How near each texel is to its chart's edge (a chamfer, a rim, a cap's outline): the bluing wears there.
        uv = uvall[idx]
        dist = np.full(len(idx), 9.0)
        for a, b in ch.edges:
            a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
            e = b - a
            tt = np.clip(((uv - a) @ e) / max(e @ e, 1e-12), 0, 1)
            dist = np.minimum(dist, np.linalg.norm(uv - (a + tt[:, None] * e), axis=1))
        if ch.kind in ("edge", "corner"):
            # A bevel: bright along its ridge, the middle of the strip.
            ridge = dist / max(float(dist.max()), texel)
            near = np.clip(ridge * 1.3 - 0.15, 0, 1) ** 1.5
        else:
            reach = 0.006 * (0.7 + 0.6 * np.clip(0.5 + bm.fbm(p, 30, 2, seed + 64), 0, 1))
            near = np.clip(1 - dist / reach, 0, 1)
        chip = np.clip(0.45 + 0.8 * bm.fbm(p, 55, 3, seed + 65), 0, 1)
        wear = np.clip(near * (0.25 + 0.85 * chip), 0, 0.9)
        # Holster wear: broad patches where the bluing has thinned.
        thin = np.clip(0.3 + 0.9 * bm.fbm(p, 7, 3, seed + 66), 0, 1) * 0.55
        c = np.asarray(base) * (1 - thin[:, None]) + np.asarray(PATINA) * thin[:, None]
        c = c * (1 + 0.08 * bm.fbm(p, 90, 2, seed + 67))[:, None]
        w = wear[:, None]
        c = c * (1 - w) + np.asarray(BARE_STEEL) * w
        col[y, x] = c * shade
        rough[y, x] = np.clip(base_r + 0.06 * thin - 0.05 * wear + 0.05 * bm.fbm(p, 120, 2, seed + 68), 0.12, 0.6)
        metal[y, x] = 1.0


def write(name, mesh, size, ground, seed):
    """As build_mech_anvil.py's `write`, with the solar panels painted over before the glow is."""
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = bm.layout(mesh, size)
    maps = bm.raster_uv(mesh, size)
    col, rough, metal, ao, covered = bm.paint(mesh, size, dens, maps, ground, seed)
    solar_overlay(mesh, size, dens, maps, col, rough, metal, seed)
    steel_overlay(mesh, size, dens, maps, col, rough, metal, seed)
    glow, lit = ba.glow_maps(mesh, size, maps)
    # The cab's displays and lamps (build_mech.py's "glow" tag), at build_mech.py's strength under this one's.
    screens = bm.glow_map(mesh, maps)
    if screens is not None:
        glow = np.maximum(glow, (screens * (bm.GLOW_STRENGTH / ba.EMISSIVE_STRENGTH)).astype(np.float32))
    if lit.any():
        base = np.array([bm.MATS[k][0] for k in bm.MAT_NAMES])
        ids = np.array([bm.MAT_NAMES.index(ch.mat) for ch in mesh.charts])
        col[lit] = base[ids[maps[0][lit]]]
    col, rough, metal, ao, glow = bm.dilate([col, rough, metal, ao, glow], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), np.clip(rough, 0, 1), np.clip(metal, 0, 1)], -1)
    Image.fromarray((orm * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)
    glows = bool(lit.any()) or screens is not None
    emissive_path = os.path.join(folder, name + "_emissive.jpg")
    if glows:
        Image.fromarray((np.clip(glow, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(emissive_path, quality=92)
    elif os.path.exists(emissive_path):
        os.remove(emissive_path)

    p = np.concatenate([ch.pos for ch in mesh.charts]).astype(np.float32)
    n = np.concatenate([ch.nrm for ch in mesh.charts]).astype(np.float32)
    uv = (np.concatenate([ch.px for ch in mesh.charts]) / size).astype(np.float32)
    offsets = np.cumsum([0] + [len(ch.pos) for ch in mesh.charts])
    idx = np.concatenate([ch.tris + offsets[k] for k, ch in enumerate(mesh.charts)]).astype(np.uint32).reshape(-1)
    blob = p.tobytes() + n.tobytes() + uv.tobytes() + idx.tobytes()
    open(os.path.join(folder, name + ".bin"), "wb").write(blob)
    sizes = [p.nbytes, n.nbytes, uv.nbytes, idx.nbytes]
    mat = {"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1},
                                                  "metallicFactor": 1.0, "roughnessFactor": 1.0}}
    textures = [{"source": 0}, {"source": 1}]
    images = [{"uri": name + "_albedo.jpg"}, {"uri": name + "_orm.jpg"}]
    g = {"asset": {"version": "2.0", "generator": "Slipstream build_mech_phasm.py", "copyright": "CC0"}}
    if glows:
        mat["emissiveTexture"] = {"index": 2}
        mat["emissiveFactor"] = [1.0, 1.0, 1.0]
        mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": ba.EMISSIVE_STRENGTH}}
        textures.append({"source": 2})
        images.append({"uri": name + "_emissive.jpg"})
        g["extensionsUsed"] = ["KHR_materials_emissive_strength"]
    g.update({
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [mat], "textures": textures, "images": images,
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(p), "type": "VEC3", "min": p.min(0).tolist(), "max": p.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(n), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uv), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": [{"buffer": 0, "byteOffset": sum(sizes[:k]), "byteLength": sizes[k]} for k in range(4)],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
    })
    json.dump(g, open(os.path.join(folder, name + ".gltf"), "w"), separators=(",", ":"))
    # Where the loader will put the pivot: it moves the model's XZ middle to the origin and its lowest point to y = 0,
    # working in 32-bit floats from the vertices as written.
    lo, hi = p.min(0), p.max(0)
    half = np.float32(0.5)
    pivot = [float(-(lo[0] + hi[0]) * half), float(-lo[1]), float(-(lo[2] + hi[2]) * half)]
    print("%-18s %5d triangles, %3.0f x %3.0f x %3.0f cm, %d px atlas at %.0f texels/m%s" %
          (name, len(idx) // 3, *((hi - lo) * 100), size, dens, ", glows" if glows else ""), flush=True)
    return pivot, len(idx) // 3


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 1.64, 71),
    ("torso", torso, 2048, 1.78, 72),
    ("hatch", hatch, 1024, 1.9, 92),
    ("hatch_glass", hatch_glass, 512, 1.9, 93),
    ("hatch_ram_body", hatch_ram_body, 256, 1.6, 94),
    ("hatch_ram_rod", hatch_ram_rod, 256, 1.6, 95),
    ("hatch_dash", hatch_dash, 1024, 1.9, 96),
    ("cab", cab, 1024, 1.6, 97),
    ("head", head, 1024, 2.58, 73),
    ("thigh", thigh, 1024, 1.64, 74),
    ("shin", shin, 1024, 0.86, 75),
    ("foot", foot, 1024, 0.1, 76),
    ("upper_arm", upper_arm, 1024, 2.44, 77),
    ("forearm", forearm, 1024, 1.78, 78),
    ("forearm_bare", forearm_bare, 1024, 1.78, 87),
    ("talon", lambda: one_talon(0), 256, 1.78, 88),
    ("talon_left", lambda: one_talon(1), 256, 1.78, 89),
    ("talon_thumb", lambda: one_talon(2), 256, 1.78, 90),
    ("forearm_gun", forearm_gun, 1024, 1.78, 79),
    ("forearm_support", forearm_support, 1024, 1.78, 84),
    ("pistol", pistol, 2048, 1.6, 80),
    ("cylinder", cylinder, 1024, 1.9, 81),
    ("cylinder_7", lambda: cylinder(7), 1024, 1.9, 85),
    ("cylinder_8", lambda: cylinder(8), 1024, 1.9, 86),
    ("cluster", cluster, 512, 1.0, 82),
    ("bomblet", bomblet, 256, 0.5, 83),
]


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "phasm_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        if os.environ.get("PHASM_DRAFT"):
            size = min(size, max(size // 4, 256))
        pivot, tris = write("phasm_" + name, mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": "phasm_" + name, "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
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
