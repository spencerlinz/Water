#!/usr/bin/env python3
"""Makes the ANVIL: the second piloted mech, a squat, heavily armoured brawler drawn from the players' sketch (a boxy hull
with a ribbed dome canopy and two round eyes, rocket boxes up on its shoulders, segmented arms ending in hexagonal fists
with a plasma cannon in each, a segmented waist, and short legs on round knees and splayed claw feet). Built, like the
first mech (Tools/build_mech.py), as separate rigid parts that the game puts together and turns about their joints.

    pelvis     the hip block: the two hip axles in flanged housings, armour skirts front and back, and the segmented
               waist on top (armoured rings on a rubber core) with the turntable the hull turns on
    hull       the cockpit hull: a heavy box with a chin below; a face plate with two round sensor eyes; the dome's
               fixed parts (a glazed coaming band each side, the roll bar and the armoured back behind it, the latch
               keeper at the front and a latch block each side, the canopy hinge's fixed half on the roll bar with its
               two rotary actuators and their hoses) and the cab inside it (seat, side consoles with sticks, a dash of
               three screens, the floor); shoulder sockets, brackets for the rocket boxes, an engine housing with
               louvres and two thruster nozzles on the back, and steam vents on the upper deck
    canopy     the dome's opening front, a frameless bubble: its two bottom rails meeting at a hub in front (the hub's
               latch tongue, and one under each rail), the rear bow, and the knuckle on the hinge pin with two arms down
               to the bow; built at its hinge, which it swings up and back over the roll bar on (`canopy_glass`, its
               glass, apart, so its pilot isn't shown it)
    grab_*     the small hand that lifts the pilot in, on the right fist's lower outer face (the fists hold cannons):
               the swivel's mount, the link it hangs from, the hand (wrist, a padded palm, a striped back) and a
               finger (two fingers and a thumb)
    thigh      hip knuckle, three stacked armour segments on a frame, side rams, hoses down its back, and the round
               knee: a ball with caps
    shin       a yoke round the knee, the tapered shin armour and greave, twin rams behind, the ankle knuckle
    foot       ankle lugs and axle, a centre block, two big claws splayed forward and a spur behind, each in segments
               ending in a steel point, on rubber pads
    upper_arm  shoulder ball, three rounded armour segments on a frame, rams either side and behind with their hoses,
               the elbow
    fist       a yoke round the elbow, two forearm segments with rams above and below and hoses along its flanks, and
               the hexagonal fist: armour plates, cooling fins on top, a knuckle block hanging under it, and the plasma
               cannon's emitter in its face
    pod        a rocket box on a turret ring: a 3 x 3 grid of tubes with a rocket's nose in each behind a striped bezel,
               side armour, a hatch on top and a louvred back

Usage: python3 -I Tools/build_mech_anvil.py <project root> [part ...]   (none named: all)

Metres, +Y up, the mech faces -Z, +X is its right, at the same scale as build_mech.py's parts (the game draws both three
times as big). Each part is built round its own joint (the pivot it turns about) at the origin; the game's loader then
moves every model so that its XZ middle is at the origin and its lowest point at y = 0. Assets/models/anvil_parts.json
records, for each part, where its pivot ends up after that move (`pivot`) and its child joints and named points
(`points`, pivot at the origin). Every part is symmetric about X = 0 and serves both sides; the upper arm is built
hanging straight down (the game splays it outward) and the fist pointing straight ahead.

The geometry, atlas layout and painting are build_mech.py's own (imported, not copied): every flat face, bevel and turned
band has its own patch of one atlas, painted per texel with panel seams and bolts, chipped edges down to primer and bare
steel, hazard stripes, stencils, grime from occlusion baked against the part, streaks and dust. On top of that this
script gives the ANVIL its own livery (oxide red over charcoal) and a third map for what glows: the amber eyes and the
plasma cannons' electric-blue emitters, written as the standard glTF emissive texture. Needs numpy and Pillow. Original
work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit

# MARK: livery and glow

# The ANVIL's paint: a worn oxide red over charcoal plates. The structure, rams and the rest are the first mech's.
bm.MATS["paint"] = (lin(112, 52, 40), 0.6, 0.0)
bm.MATS["paint2"] = (lin(52, 52, 54), 0.62, 0.0)
# What glows: the eyes' lenses, the emitters' rims and bores, and the white-hot core at the back of each bore.
bm.MATS["eye"] = (lin(255, 176, 84), 0.08, 0.0)
bm.MATS["plasma"] = (lin(128, 182, 255), 0.12, 0.0)
bm.MATS["core"] = (lin(226, 240, 255), 0.1, 0.0)
bm.MAT_NAMES[:] = list(bm.MATS)
# Saturated, so that after the game's tone mapping (ACES) the emitters still read electric blue and the eyes amber
# rather than white.
GLOW = {
    "eye": np.array([0.75, 0.17, 0.02]),
    "plasma": np.array([0.06, 0.2, 0.75]),
    "core": np.array([0.55, 0.78, 1.0]),
}
EMISSIVE_STRENGTH = 4.0
# The stencils need two letters build_mech.py doesn't draw.
bm.GLYPHS.update({
    "V": "10001 10001 10001 10001 10001 01010 00100",
    "L": "10000 10000 10000 10000 10000 10000 11111",
})

hexa, taper, hull, box, obox, slab = bm.hexa, bm.taper, bm.hull, bm.box, bm.obox, bm.slab
lathe, cylinder, piston, vent, ring_face, polygon = bm.lathe, bm.cylinder, bm.piston, bm.vent, bm.ring_face, bm.polygon
Mesh = bm.Mesh


# MARK: more geometry

def span(a, b):
    """Two coordinates in order, for a block mirrored to the other side."""
    return (min(a, b), max(a, b))


def place(m, sub, mat4):
    """Moves every chart of `sub` by a 4x4 matrix (a rotation and translation) into `m`."""
    r = mat4[:3, :3]
    for ch in sub.charts:
        ch.pos = bm.apply(mat4, ch.pos)
        ch.nrm = ch.nrm @ r.T
        if ch.frame is not None:
            c, u, v = ch.frame
            ch.frame = (bm.apply(mat4, np.asarray(c)[None])[0], r @ np.asarray(u), r @ np.asarray(v))
        m.charts.append(ch)


def sphere_dir(th, ph):
    """A direction about the -Z axis: `th` from straight ahead, `ph` round from the right (+X) through up."""
    return np.stack([np.sin(th) * np.cos(ph), np.sin(th) * np.sin(ph), -np.cos(th)], -1)


def sphere_patch(m, c, r, th0, th1, ph0, ph1, mat, nth, nph, tags=None, inside=False):
    """A smooth patch of a sphere's surface between two angles each way (see `sphere_dir`), every side a real edge;
    `inside`, facing in (a lining, seen from within)."""
    th = np.linspace(th0, th1, nth + 1)
    ph = np.linspace(ph0, ph1, nph + 1)
    T, P = np.meshgrid(th, ph, indexing="ij")
    d = sphere_dir(T, P).reshape(-1, 3)
    pos = np.asarray(c, dtype=np.float64) + r * d
    mid = (ph0 + ph1) / 2
    loc = np.stack([r * np.sin(T) * (P - mid), r * T], -1).reshape(-1, 2)
    w = nph + 1
    tris = []
    for i in range(nth):
        for j in range(nph):
            a = i * w + j
            tris += [(a, a + w, a + w + 1), (a, a + w + 1, a + 1)]
    grid = loc.reshape(nth + 1, nph + 1, 2)
    edges = []
    for line in (grid[0, :], grid[-1, :], grid[:, 0], grid[:, -1]):
        edges += [(line[k], line[k + 1]) for k in range(len(line) - 1)]
    m.add(mat, pos, -d if inside else d, loc, tris, edges, "band", tags)


def rib(m, c, r, pts_angles, width, height, mat="frame", bevel=0.0):
    """A raised rib lying on a sphere's surface through a run of (th, ph) points: a block from each to the next."""
    c = np.asarray(c, dtype=np.float64)
    pts = [c + (r + height / 2) * sphere_dir(np.float64(t), np.float64(p)) for t, p in pts_angles]
    for k in range(len(pts) - 1):
        a, b = pts[k], pts[k + 1]
        tan = unit(b - a)
        out = unit((a + b) / 2 - c)
        out = unit(out - tan * np.dot(out, tan))
        side = np.cross(tan, out)
        obox(m, (a + b) / 2, (tan, out, side), (np.linalg.norm(b - a) / 2 + 0.006, height / 2, width / 2), mat,
             bevel=bevel, tags={"bolts": False})


def prism_z(m, outline, z_back, z_front, mat, bevel=0.02, tags=None, cap_tags=None):
    """A straight prism along Z from `z_back` to `z_front` (the front the more negative) over a convex outline in XY,
    the edges round both its ends chamfered `bevel` wide."""
    pts = np.asarray(outline, dtype=np.float64)
    c = pts.mean(0)
    def gap(i):
        e, q = pts[(i + 1) % len(pts)] - pts[i], c - pts[i]
        return abs(e[0] * q[1] - e[1] * q[0]) / np.linalg.norm(e)

    apothem = min(gap(i) for i in range(len(pts)))
    inner = c + (pts - c) * (apothem - bevel) / apothem
    n = len(pts)
    zb, zf = z_back, z_front
    for i in range(n):
        j = (i + 1) % n
        e = pts[j] - pts[i]
        out2 = np.array([e[1], -e[0]])
        if np.dot(out2, (pts[i] + pts[j]) / 2 - c) < 0:
            out2 = -out2
        out = np.array([out2[0], out2[1], 0.0])
        p = lambda q, z: np.array([q[0], q[1], z])
        polygon(m, [p(pts[i], zb - bevel), p(pts[j], zb - bevel), p(pts[j], zf + bevel), p(pts[i], zf + bevel)], mat, out, "face", tags)
        polygon(m, [p(inner[i], zb), p(inner[j], zb), p(pts[j], zb - bevel), p(pts[i], zb - bevel)], mat, out + np.array([0, 0, 1.0]), "edge")
        polygon(m, [p(inner[i], zf), p(inner[j], zf), p(pts[j], zf + bevel), p(pts[i], zf + bevel)], mat, out + np.array([0, 0, -1.0]), "edge")
    ct = dict(tags or {})
    ct.update(cap_tags or {})
    polygon(m, [np.array([q[0], q[1], zb]) for q in inner], mat, (0, 0, 1), "face", ct)
    polygon(m, [np.array([q[0], q[1], zf]) for q in inner], mat, (0, 0, -1), "face", ct)


def hose(m, a, b, c, d, r, pieces=8, mat="rubber"):
    """A flexible hose along the cubic curve a-b-c-d: short turned lengths end to end, a collar at each end."""
    a, b, c, d = (np.asarray(v, dtype=np.float64) for v in (a, b, c, d))
    pts = [(1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t ** 2 * c + t ** 3 * d for t in np.linspace(0, 1, pieces + 1)]
    for k in range(pieces):
        e = pts[k + 1] - pts[k]
        lathe(m, pts[k] - unit(e) * r * 0.3, e, [(0, r), (np.linalg.norm(e) + r * 0.6, r)], mat, 8, caps=False)
    for p, q in ((pts[0], pts[1]), (pts[-1], pts[-2])):
        e = unit(q - p)
        lathe(m, p, e, [(0, r * 1.45), (r * 1.6, r * 1.45)], "frame", 10)


def ball(m, c, axis, r, mat, steps=8, sides=20, cap_tags=None):
    """A ball turned about `axis`: bands from pole to pole."""
    prof = [(-r * math.cos(math.pi * k / steps), r * math.sin(math.pi * k / steps)) for k in range(steps + 1)]
    prof[0] = (prof[0][0], 0.0)
    prof[-1] = (prof[-1][0], 0.0)
    lathe(m, c, axis, prof, mat, sides, caps=False)


# MARK: the parts

def pelvis():
    m = Mesh()
    # The hip block: wider at the top, under the waist.
    taper(m, "y", -0.32, 0.15, (-0.46, 0.46, -0.32, 0.34), (-0.6, 0.6, -0.42, 0.44), "paint2", bevel=0.04)
    taper(m, "y", -0.42, -0.31, (-0.3, 0.3, -0.22, 0.24), (-0.38, 0.38, -0.28, 0.3), "frame", bevel=0.025)
    # Hip axles out to the thighs' knuckles, each in a flanged housing.
    for s in (-1, 1):
        lathe(m, (s * 0.5, 0, 0), (s, 0, 0), [(0, 0.24), (0.08, 0.24), (0.08, 0.27), (0.13, 0.27), (0.13, 0.19), (0.18, 0.19)],
              "frame", 24, cap_tags={"boltcircle": (0.13, 8)})
        # A gusset over each housing, back into the block.
        taper(m, "x", s * 0.42, s * 0.64, (0.12, 0.2, -0.2, 0.22), (0.12, 0.16, -0.14, 0.16), "paint2", bevel=0.015)
    # The segmented waist: armoured rings on a ribbed rubber core, and the turntable the hull turns on.
    lathe(m, (0, 0.1, 0), (0, 1, 0), [(0, 0.31), (0.34, 0.31)], "rubber", 20, caps=False, tags={"bolts": False})
    for y0, y1, r in ((0.13, 0.21, 0.43), (0.235, 0.31, 0.415), (0.335, 0.4, 0.4)):
        lathe(m, (0, y0, 0), (0, 1, 0), [(0, r - 0.05), (0.02, r), (y1 - y0 - 0.02, r), (y1 - y0, r - 0.05)],
              ["paint", "paint", "paint"], 24)
    lathe(m, (0, 0.415, 0), (0, 1, 0), [(0, 0.34), (0.02, 0.44), (0.05, 0.44), (0.05, 0.43), (0.065, 0.43), (0.065, 0.44),
                                        (0.085, 0.44)], ["frame", "frame", "chrome", "chrome", "frame", "frame"], 28,
          cap_tags={"boltcircle": (0.36, 12)})
    # Armour skirts hanging in front and behind, a hazard band along the front one's lower edge.
    for s, tag in ((-1, {"hazard": True}), (1, {})):
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            x = (0.36 if iy else 0.31) * (1 if ix else -1)
            y = 0.08 if iy else -0.4
            z = s * ((0.44 if iy else 0.49) + (0.16 if (iz == (s > 0)) else 0))
            cs.append((x, y, z))
        hexa(m, cs, "paint", bevel=0.035, face_tags={"-y": tag})
        box(m, -0.28, 0.28, 0.0, 0.16, s * 0.36, s * 0.48, "frame", bevel=0.02)
        cylinder(m, (-0.33, 0.1, s * 0.51), (0.33, 0.1, s * 0.51), 0.045, "frame", 12)
    return m, {"hipL": [-0.88, 0, 0], "hipR": [0.88, 0, 0], "waist": [0, 0.5, 0]}


DOME_C = np.array([0.0, 1.12, -0.15])
DOME_R = 0.66
GLASS_END = 1.75

# The cab (Docs/COCKPIT-ENTRY.md, "ANVIL"). The dome's glazed front is a canopy that swings up and back over the top
# about a hinge on the roll bar, turned by two rotary actuators in the hinge's outer blocks; a band of fixed glass low
# down each side (the coaming, up to `COAMING` round from level) and the armoured back stay on the hull. Angles are
# `sphere_dir`'s: `th` from straight ahead, `ph` round from the right through up.
COAMING = math.radians(24)
SEAM = 0.04                     # each side of the seam, the coaming's top rail and the canopy's bottom rail
CANOPY_PH = (COAMING + SEAM, math.pi - COAMING - SEAM)
CANOPY_END = 1.70               # the canopy's glass reaches back to here, its rear bow just in front of the roll bar
BOW_TH = 1.67
ROLL_TH = 1.80
# The hinge's axis, along X over the seam between the canopy's rear bow and the roll bar; the canopy turns about it.
HINGE = np.array([0.0, 1.885, -0.04])
CANOPY_OPEN = math.radians(150)
# Where the pilot's eyes are, sitting in the seat; the cab's floor.
SEAT_EYE = np.array([0.0, 1.44, -0.3])
FLOOR = 1.05
# The latches: a tongue under the canopy's hub into a keeper on the hull's front lip, and one on each of its bottom
# rails into a block on the coaming's top rail.
LATCH_TH = 1.1


def canopy_ribs():
    """The meridians the canopy's frame is made of: only its two bottom rails, over the coaming either side. Between them
    it is one blown bubble (thick laminated polycarbonate needs no ribs at this size), so nothing crosses its pilot's
    view; the rails meet at the hub in front and the rear bow ties them behind."""
    return [CANOPY_PH[0], CANOPY_PH[1]]


def on_dome(r, th, ph):
    """A point `r` out from the dome's middle at (th, ph), and a frame there: along the meridian (th growing), round
    it (ph growing), and out."""
    th, ph = np.float64(th), np.float64(ph)
    out = sphere_dir(th, ph)
    along = unit(np.array([math.cos(th) * math.cos(ph), math.cos(th) * math.sin(ph), math.sin(th)]))
    return DOME_C + r * out, (along, unit(np.cross(out, along)), out)


def hull_part():
    m = Mesh()
    flank = lambda s: {"stencil": [{"text": "ANVIL", "at": (s * 0.95, 0.62, 0.5), "h": 0.13, "aspect": 0.7},
                                   {"text": "09", "at": (s * 0.95, 0.47, 0.5), "h": 0.09, "aspect": 0.62}]}
    # The chin, narrowing down to the turntable, and the bearing's housing under it.
    hull(m, 0.0, 0.4, (0.62, 0.64, -0.6, 0.52), (0.88, 0.9, -0.76, 0.7), "paint2", bevel=0.035)
    lathe(m, (0, -0.02, 0), (0, 1, 0), [(0, 0.46), (0.04, 0.46), (0.04, 0.4), (0.06, 0.4)], "frame", 28)
    # The main box: a heavy block with big chamfers, its name on its flanks.
    hull(m, 0.38, 1.04, (0.95, 0.95, -0.8, 0.75), (0.95, 0.95, -0.8, 0.75), "paint", bevel=0.06,
         face_tags={"+x": flank(1), "-x": flank(-1)})
    box(m, -0.9, 0.9, 0.38, 0.44, -0.83, -0.77, "paint", bevel=0.008, tags={"hazard": True})
    # The face plate, a brow over it and a grille under the eyes.
    taper(m, "z", -0.8, -0.87, (-0.56, 0.56, 0.46, 0.96), (-0.53, 0.53, 0.49, 0.93), "paint2", bevel=0.02)
    taper(m, "z", -0.86, -0.95, (-0.6, 0.6, 0.9, 1.0), (-0.56, 0.56, 0.92, 0.98), "paint", bevel=0.015)
    vent(m, (0, 0.57, -0.87), (1, 0, 0), (0, 1, 0), (0, 0, -1), 0.34, 0.13, 3)
    # The two round eyes: an armoured rim round each, the lens bulging a little in it.
    for s in (-1, 1):
        c = np.array([s * 0.27, 0.73, -0.87])
        lathe(m, c, (0, 0, -1), [(0, 0.17), (0.055, 0.17), (0.055, 0.15), (0.07, 0.135), (0.07, 0.115), (0.02, 0.115)],
              ["frame", "frame", "frame", "frame", "dark"], 24, caps=False)
        lathe(m, c + np.array([0, 0, -0.02]), (0, 0, -1), [(0, 0.115), (0.015, 0.105), (0.028, 0.08), (0.036, 0.045), (0.04, 0.0)],
              "eye", 24)
    # Lamps low on the chin's front corners.
    for s in (-1, 1):
        c = np.array([s * 0.7, 0.24, -0.73])
        obox(m, c, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.07, 0.055, 0.05), "frame", bevel=0.01)
        lathe(m, c + np.array([0, 0, -0.05]), (0, 0, -1), [(0, 0.04), (0.01, 0.04)], "lens", 14)
    # Above the box: a cheek either side and a deck behind, round the canopy.
    for s in (-1, 1):
        taper(m, "y", 1.02, 1.5, (*span(s * 0.66, s * 0.96), -0.8, 0.75), (*span(s * 0.68, s * 0.93), -0.58, 0.75), "paint", bevel=0.04)
    box(m, -0.67, 0.67, 1.02, 1.46, 0.22, 0.75, "paint2", bevel=0.03,
        face_tags={"+y": {"stencil": [{"text": "NO STEP", "at": (0, 1.46, 0.6), "h": 0.05, "aspect": 0.7, "colour": "yellow"}]}})
    # The canopy's sill, a ring round its foot.
    lathe(m, (0, 1.02, -0.15), (0, 1, 0), [(0, 0.62), (0, 0.72), (0.1, 0.72), (0.1, 0.62)], "frame", 32, caps=False)
    # What stays of the dome when the canopy (`canopy`) is up: the coaming either side, glass low down between the sill
    # and a top rail the canopy's bottom rails close onto; the armoured shell at the back, and the roll bar over it.
    for a, b in ((0.0, COAMING - SEAM), (math.pi - COAMING + SEAM, math.pi)):
        sphere_patch(m, DOME_C, DOME_R, 0.07, GLASS_END, a, b, "glass", 9, 2)
    for ph in (COAMING - SEAM / 2, math.pi - COAMING + SEAM / 2):
        rib(m, DOME_C, DOME_R, [(t, ph) for t in np.linspace(0.1, GLASS_END, 9)], 0.04, 0.03)
    sphere_patch(m, DOME_C, DOME_R, GLASS_END, math.pi - 0.05, 0, math.pi, "paint2", 5, 14)
    rib(m, DOME_C, DOME_R, [(ROLL_TH, p) for p in np.linspace(0, math.pi, 13)], 0.09, 0.06, "paint2", 0.012)
    # The latches' fixed halves: a keeper on the hull's front lip under the canopy's hub, and a block on each top rail.
    box(m, -0.065, 0.065, 1.0, 1.075, -0.87, -0.76, "frame", bevel=0.01)
    cylinder(m, (-0.075, 1.045, -0.84), (0.075, 1.045, -0.84), 0.014, "chrome", 10)
    for ph in (COAMING - 0.05, math.pi - COAMING + 0.05):
        c, axes = on_dome(DOME_R + 0.035, LATCH_TH, ph)
        obox(m, c, axes, (0.05, 0.03, 0.03), "frame", bevel=0.008)
    # The hinge's fixed half, on top of the roll bar: a block out each side carrying a rotary actuator (a hydraulic
    # helix that turns its output flange, which is keyed to the canopy's knuckle), and the pin through it all; their
    # hoses back along the roll bar and down into the deck.
    for s in (-1, 1):
        a, b = HINGE + (s * 0.29, 0, 0), HINGE + (s * 0.43, 0, 0)
        lathe(m, a, b - a, [(0, 0.045), (0.012, 0.062), (0.128, 0.062), (0.14, 0.05)], ["frame", "gunmetal", "frame"], 18)
        foot = DOME_C + (DOME_R + 0.05) * sphere_dir(np.float64(ROLL_TH), np.float64(math.acos(s * 0.36 / ((DOME_R + 0.05) * math.sin(ROLL_TH)))))
        mid = HINGE + (s * 0.36, 0, 0)
        up = unit(mid - foot)
        obox(m, (foot + mid) / 2, ((1, 0, 0), up, unit(np.cross((1, 0, 0), up))), (0.06, np.linalg.norm(mid - foot) / 2, 0.045), "frame", bevel=0.01)
        hose(m, HINGE + (s * 0.4, -0.02, 0.05), HINGE + (s * 0.42, 0.0, 0.25), (s * 0.45, 1.6, 0.32), (s * 0.42, 1.47, 0.32), 0.014, 6)
    cylinder(m, HINGE + (-0.45, 0, 0), HINGE + (0.45, 0, 0), 0.018, "chrome", 10)

    # Inside the cab: the sill ring's inner wall, a tread plate floor, the seat, a console each side with its stick,
    # a low dash ahead with three screens, and the armoured shell's lining behind (the canopy's glass is not drawn for
    # its own pilot, so the cab must be whole inside).
    lathe(m, (0, 1.02, -0.15), (0, 1, 0), [(0.0, 0.62), (0.1, 0.62)], "frame", 32, caps=False, inside=True)
    lathe(m, (0, FLOOR - 0.012, -0.15), (0, 1, 0), [(0, 0.615), (0.012, 0.615)], "frame", 32)
    e = SEAT_EYE
    box(m, -0.13, 0.13, FLOOR, 1.15, e[2] - 0.08, e[2] + 0.12, "frame", bevel=0.012)
    box(m, -0.14, 0.14, 1.15, 1.185, e[2] - 0.2, e[2] + 0.1, "rubber", bevel=0.014)
    lean = unit((0, 1, 0.16))
    behind = unit((0, -0.16, 1))
    obox(m, (0, 1.34, e[2] + 0.12), ((1, 0, 0), lean, behind), (0.145, 0.15, 0.022), "rubber", bevel=0.012)
    obox(m, (0, 1.34, e[2] + 0.16), ((1, 0, 0), lean, behind), (0.155, 0.16, 0.02), "frame", bevel=0.01)
    obox(m, (0, 1.52, e[2] + 0.15), ((1, 0, 0), lean, behind), (0.08, 0.05, 0.03), "rubber", bevel=0.015)
    for sx in (-1, 1):
        box(m, sx * 0.19, sx * 0.32, FLOOR, 1.2, e[2] - 0.24, e[2] + 0.08, "frame", bevel=0.012)
        base = np.array([sx * 0.255, 1.2, e[2] - 0.12])
        lathe(m, base, (0, 1, 0), [(0, 0.035), (0.015, 0.035), (0.015, 0.012)], "rubber", 12)
        cylinder(m, base, base + (0, 0.08, -0.025), 0.011, "chrome", 8)
        cylinder(m, base + (0, 0.07, -0.022), base + (0, 0.13, -0.04), 0.019, "rubber", 10)
    taper(m, "z", -0.6, -0.47, (-0.38, 0.38, FLOOR, 1.18), (-0.34, 0.34, FLOOR, 1.22), "frame", bevel=0.014)
    toward = unit(SEAT_EYE - np.array([0, 1.22, -0.53]))
    for x in (-0.22, 0.0, 0.22):
        c = np.array([x, 1.235, -0.53]) + toward * 0.005
        c[2] += abs(x) * 0.25
        side = unit(np.cross((0, 1, 0), toward))
        upv = unit(np.cross(toward, side))
        obox(m, c, (side, upv, toward), (0.095, 0.055, 0.008), "frame", bevel=0.004)
        obox(m, c + toward * 0.008, (side, upv, toward), (0.082, 0.045, 0.003), "lens", bevel=0.001)
    sphere_patch(m, DOME_C, DOME_R - 0.012, GLASS_END - 0.02, math.pi - 0.05, 0, math.pi, "frame", 5, 14, inside=True)
    # Shoulder sockets: the arms' bearings in the flanks.
    for s in (-1, 1):
        lathe(m, (s * 0.93, 1.0, 0), (s, 0, 0), [(0, 0.38), (0.1, 0.38), (0.1, 0.32), (0.19, 0.32)], ["paint2", "frame", "frame"], 28,
              cap_tags={"boltcircle": (0.27, 10)})
    # Brackets on the top outer corners for the rocket boxes, braced down the cheeks.
    for s in (-1, 1):
        box(m, *span(s * 0.78, s * 1.36), 1.4, 1.52, -0.18, 0.38, "frame", bevel=0.02)
        taper(m, "y", 1.18, 1.4, (*span(s * 0.9, s * 0.96), -0.08, 0.28), (*span(s * 0.9, s * 1.12), -0.12, 0.32), "frame", bevel=0.015)
        lathe(m, (s * 1.18, 1.5, 0.1), (0, 1, 0), [(0, 0.24), (0.02, 0.24)], "chrome", 24)
    # The engine housing on the back: louvres, and two thruster nozzles angled down and back.
    taper(m, "z", 0.75, 1.0, (-0.72, 0.72, 0.32, 1.05), (-0.64, 0.64, 0.38, 0.98), "paint", bevel=0.035)
    for s in (-1, 1):
        vent(m, (s * 0.32, 0.55, 1.0), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.44, 0.26, 4)
    nozzle = unit((0, -0.35, 1))
    for s in (-1, 1):
        p0 = np.array([s * 0.36, 0.86, 0.95])
        lathe(m, p0, nozzle, [(0, 0.11), (0.05, 0.12), (0.05, 0.14), (0.22, 0.16), (0.22, 0.14), (0.08, 0.1), (0.08, 0.0)],
              ["frame", "frame", "gunmetal", "gunmetal", "dark", "dark"], 18, caps=False)
        lathe(m, p0 - nozzle * 0.06, nozzle, [(0, 0.15), (0.08, 0.15)], "frame", 18)
    # Steam vents on the deck's back, where the plasma cannons blow off their heat.
    for s in (-1, 1):
        vent(m, (s * 0.6, 1.25, 0.75), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.36, 0.3, 5)
    # Grab handles on the deck.
    for x in (-0.3, 0.3):
        box(m, x - 0.14, x + 0.14, 1.49, 1.51, 0.4, 0.42, "chrome", bevel=0.004)
        for xx in (x - 0.13, x + 0.13):
            box(m, xx - 0.01, xx + 0.01, 1.46, 1.5, 0.4, 0.42, "chrome", bevel=0.003)
    points = {"shoulderL": [-1.12, 1.0, 0], "shoulderR": [1.12, 1.0, 0], "podL": [-1.18, 1.52, 0.1], "podR": [1.18, 1.52, 0.1],
              "eye": bm.r3(SEAT_EYE), "back": [0, 0.9, 0.85], "ventL": [-0.6, 1.25, 0.78], "ventR": [0.6, 1.25, 0.78],
              "hinge": bm.r3(HINGE)}
    return m, points


def canopy():
    """The canopy: the dome's glazed front, built where it sits shut, then moved to turn about the hinge. Its frame: a
    bottom rail each side (closing onto the coaming's top rail) meeting at the hub in front, a ring round the hub, the rear bow that seals against the roll bar, and the knuckle on the hinge's axis with
    the two arms down from it to the bow; the hub's latch tongue, and one under each bottom rail."""
    m = Mesh()
    ribs = canopy_ribs()
    ths = np.linspace(0.1, BOW_TH, 10)
    for k, ph in enumerate(ribs):
        rib(m, DOME_C, DOME_R, [(t, ph) for t in ths], 0.05 if k in (0, len(ribs) - 1) else 0.045, 0.035)
    rib(m, DOME_C, DOME_R, [(BOW_TH, p) for p in np.linspace(*CANOPY_PH, 11)], 0.06, 0.05, "frame", 0.01)
    rib(m, DOME_C, DOME_R, [(0.25, p) for p in np.linspace(*CANOPY_PH, 7)], 0.04, 0.03)
    hub = DOME_C + DOME_R * sphere_dir(np.float64(0), np.float64(0))
    lathe(m, hub + (0, 0, 0.03), (0, 0, -1), [(0, 0.06), (0.04, 0.06), (0.06, 0.042), (0.07, 0.0)], ["frame", "frame", "chrome"], 18)
    box(m, -0.028, 0.028, 1.03, 1.08, -0.86, -0.8, "chrome", bevel=0.006)
    for ph in CANOPY_PH:
        c, (along, round_, out) = on_dome(DOME_R + 0.02, LATCH_TH, ph)
        down = -round_ if ph < math.pi / 2 else round_
        obox(m, c + down * 0.035, (along, round_, out), (0.025, 0.035, 0.012), "chrome", bevel=0.005)
    # The knuckle on the hinge's pin, between the actuators' blocks, and its arms down to the rear bow.
    lathe(m, HINGE + (-0.27, 0, 0), (1, 0, 0), [(0, 0.04), (0.01, 0.05), (0.53, 0.05), (0.54, 0.04)], "frame", 18)
    for x in (-0.18, 0.18):
        r = (DOME_R + 0.03) * math.sin(BOW_TH)
        foot = np.array([x, DOME_C[1] + math.sqrt(r * r - x * x), DOME_C[2] - (DOME_R + 0.03) * math.cos(BOW_TH)])
        up = unit(HINGE + (x, 0, 0) - foot)
        obox(m, (foot + HINGE + (x, 0, 0)) / 2, ((1, 0, 0), up, unit(np.cross((1, 0, 0), up))),
             (0.03, np.linalg.norm(HINGE + (x, 0, 0) - foot) / 2 + 0.02, 0.035), "frame", bevel=0.008)
    return bm.shift(m, HINGE), {}


def canopy_glass():
    """The canopy's panes, by themselves: its pilot looks out through them, so for them they are not drawn."""
    m = Mesh()
    ribs = canopy_ribs()
    for a, b in zip(ribs[:-1], ribs[1:]):
        sphere_patch(m, DOME_C, DOME_R, 0.07, CANOPY_END, a, b, "glass", 9, max(2, int((b - a) / 0.2)))
    return bm.shift(m, HINGE), {}


# The grab that lifts the pilot in (`grab_mount`, `grab_link`, `grab`, `grab_finger`), on the right fist only: it folds
# flat on the fist's lower outer face (its outward normal `GRAB_N`, across it `GRAB_W`, from the lower edge up to the
# outer corner), and hangs plumb from a swivel near the face's front end on a short link. In the fist's frame.
GRAB_N = np.array([math.cos(math.pi / 6), -0.5, 0.0])
GRAB_W = np.array([0.5, math.sqrt(3) / 2, 0.0])
GRAB_FACE = np.array([0.4, 0.0, 0.0]) * 0.65 + np.array([0.2, -0.2 * math.sqrt(3), 0.0]) * 0.35
GRAB_PIN = GRAB_FACE + GRAB_N * 0.045 + np.array([0.0, 0.0, -1.05])
LINK = 0.15
# In the hand's frame (the wrist pin at the origin, the palm hanging down -Y, its pad facing -Z): where a held pilot's
# chest is, and its fingers' and thumb's hinges.
HAND_CHEST = np.array([0.0, -0.125, -0.055])
GRAB_FINGERS = [np.array([0.095, -0.085, -0.006]), np.array([0.095, -0.165, -0.006])]
GRAB_THUMB = np.array([-0.095, -0.125, -0.006])


def grab_mount():
    """Bolted to the right fist's lower outer face: a base plate, the swivel turning on it, and the clevis and pin the
    link hangs from. In the fist's frame (its joint, the elbow, at the origin)."""
    m = Mesh()
    z = np.array([0.0, 0.0, 1.0])
    base = GRAB_FACE + np.array([0, 0, -1.05])
    obox(m, base + GRAB_N * 0.012, (GRAB_W, GRAB_N, z), (0.075, 0.012, 0.05), "frame", bevel=0.006)
    lathe(m, base + GRAB_N * 0.024, GRAB_N, [(0, 0.042), (0.012, 0.042), (0.012, 0.034)], ["gunmetal", "frame"], 16)
    for s in (-1, 1):
        obox(m, GRAB_PIN + GRAB_W * (s * 0.03) - GRAB_N * 0.004, (GRAB_W, GRAB_N, z), (0.008, 0.02, 0.026), "frame", bevel=0.004)
    cylinder(m, GRAB_PIN - GRAB_W * 0.042, GRAB_PIN + GRAB_W * 0.042, 0.01, "chrome", 8)
    return m, {"pin": bm.r3(GRAB_PIN)}


def grab_link():
    """The link the grab hangs from: from its eye on the swivel's pin (the origin) down -Y to the wrist's pin, a small
    ram along its back that sets the wrist."""
    m = Mesh()
    box(m, -0.014, 0.014, -LINK + 0.015, -0.015, -0.018, 0.018, "paint2", bevel=0.006)
    for y in (0.0, -LINK):
        cylinder(m, (-0.02, y, 0), (0.02, y, 0), 0.022, "frame", 12)
    piston(m, (0, -0.03, 0.03), (0, -LINK + 0.02, 0.03), 0.011, 0.006)
    return m, {"wrist": [0.0, -LINK, 0.0]}


def grab():
    """The grab's hand, from the wrist pin (the origin): a wrist block, a palm hanging below it with a rubber pad on
    its front (-Z, against the pilot's back), and the hinges of two fingers on its right edge and a thumb on its left."""
    m = Mesh()
    cylinder(m, (-0.045, 0, 0), (0.045, 0, 0), 0.02, "frame", 12)
    box(m, -0.035, 0.035, -0.05, -0.012, 0.004, 0.034, "frame", bevel=0.008)
    taper(m, "z", 0.0, 0.036, (-0.09, 0.09, -0.215, -0.04), (-0.082, 0.082, -0.207, -0.048), "paint", bevel=0.01,
          face_tags={"+z": {"hazard": True}})
    box(m, -0.075, 0.075, -0.2, -0.055, -0.012, 0.0, "rubber", bevel=0.005)
    for c in GRAB_FINGERS + [GRAB_THUMB]:
        cylinder(m, c + (0, -0.03, 0), c + (0, 0.03, 0), 0.017, "frame", 10)
    pts = {"chest": bm.r3(HAND_CHEST), "finger0": bm.r3(GRAB_FINGERS[0]), "finger1": bm.r3(GRAB_FINGERS[1]), "thumb": bm.r3(GRAB_THUMB)}
    return m, pts


def grab_finger():
    """One of the grab's fingers, from its hinge (the origin; it turns about Y): out along -Z and curling round toward
    -X, three jointed links with rubber pads on their insides. Closed (as built) it wraps the front of a pilot's chest."""
    m = Mesh()
    pts = [np.array(v) for v in ((0, 0, 0), (0, 0, -0.055), (-0.022, 0, -0.095), (-0.058, 0, -0.11), (-0.085, 0, -0.098))]
    for k in range(len(pts) - 1):
        a, b = pts[k], pts[k + 1]
        along = unit(b - a)
        inner = np.cross((0, 1, 0), along)
        obox(m, (a + b) / 2, (inner, (0, 1, 0), along), (0.014, 0.02 - 0.002 * k, np.linalg.norm(b - a) / 2 + 0.008), "frame", bevel=0.005)
        obox(m, (a + b) / 2 + inner * 0.014, (inner, (0, 1, 0), along), (0.004, 0.015, np.linalg.norm(b - a) / 2 - 0.004), "rubber",
             bevel=0.002)
        cylinder(m, b + (0, -0.02, 0), b + (0, 0.02, 0), 0.013, "frame", 10)
    return m, {}


def thigh():
    m = Mesh()
    # The hip knuckle round the hip axle.
    lathe(m, (-0.2, 0, 0), (1, 0, 0), [(0, 0.2), (0.03, 0.24), (0.37, 0.24), (0.4, 0.2)], "frame", 24,
          cap_tags={"boltcircle": (0.14, 8)})
    # The frame inside, and three armour segments stacked down it with the frame showing between.
    box(m, -0.15, 0.15, -0.95, -0.12, -0.15, 0.15, "frame", bevel=0.02)
    taper(m, "y", -0.4, -0.14, (-0.28, 0.28, -0.31, 0.28), (-0.26, 0.26, -0.29, 0.27), "paint", bevel=0.035,
          face_tags={"-z": {"stencil": [{"text": "A1", "at": (0, -0.27, -0.31), "h": 0.1, "aspect": 0.62}]}})
    taper(m, "y", -0.62, -0.43, (-0.28, 0.28, -0.31, 0.29), (-0.28, 0.28, -0.32, 0.3), "paint", bevel=0.035)
    taper(m, "y", -0.76, -0.65, (-0.25, 0.25, -0.28, 0.26), (-0.27, 0.27, -0.3, 0.28), "paint2", bevel=0.025)
    taper(m, "y", -0.58, -0.47, (-0.08, 0.08, -0.36, -0.31), (-0.09, 0.09, -0.37, -0.32), "paint2", bevel=0.01)
    # Side rams on lugs.
    for s in (-1, 1):
        box(m, *span(s * 0.26, s * 0.4), -0.2, -0.1, -0.06, 0.1, "frame", bevel=0.015)
        box(m, *span(s * 0.26, s * 0.4), -0.86, -0.76, -0.06, 0.1, "frame", bevel=0.015)
        piston(m, (s * 0.34, -0.15, 0.02), (s * 0.34, -0.81, 0.02), 0.05, 0.028)
    # Hoses down its back, from the hip to the knee.
    for s in (-1, 1):
        hose(m, (s * 0.1, -0.12, 0.2), (s * 0.12, -0.35, 0.42), (s * 0.12, -0.62, 0.42), (s * 0.1, -0.8, 0.27), 0.026)
    # The round knee: a ball on the knee's axis, capped either side, on fork plates down from the last segment.
    for s in (-1, 1):
        box(m, *span(s * 0.21, s * 0.3), -1.0, -0.72, -0.17, 0.17, "frame", bevel=0.02)
        lathe(m, (s * 0.26, -1.0, 0), (s, 0, 0), [(0, 0.2), (0.05, 0.2), (0.07, 0.15)], "paint", 24,
              cap_tags={"boltcircle": (0.1, 6)})
    ball(m, (0, -1.0, 0), (1, 0, 0), 0.27, "frame", 10, 24)
    return m, {"knee": [0, -1.0, 0]}


def shin():
    m = Mesh()
    # A yoke round the knee, outside the thigh's caps, with bosses on the axis.
    for s in (-1, 1):
        box(m, *span(s * 0.34, s * 0.41), -0.42, 0.06, -0.17, 0.19, "paint2", bevel=0.02)
        lathe(m, (s * 0.33, 0, 0), (s, 0, 0), [(0, 0.2), (0.09, 0.2), (0.11, 0.16)], "frame", 24,
              cap_tags={"boltcircle": (0.11, 6)})
    # The shin: its frame, the armour tapering down, a greave on its front.
    box(m, -0.16, 0.16, -0.86, -0.26, -0.16, 0.18, "frame", bevel=0.02)
    taper(m, "y", -0.84, -0.3, (-0.23, 0.23, -0.25, 0.2), (-0.34, 0.34, -0.32, 0.26), "paint", bevel=0.04)
    taper(m, "y", -0.76, -0.36, (-0.12, 0.12, -0.29, -0.23), (-0.17, 0.17, -0.37, -0.3), "paint2", bevel=0.015,
          face_tags={"-z": {"hazard": True}})
    # Twin rams behind, from below the knee down to the ankle.
    for s in (-1, 1):
        box(m, *span(s * 0.05, s * 0.17), -0.36, -0.26, 0.2, 0.36, "frame", bevel=0.015)
        box(m, *span(s * 0.05, s * 0.17), -0.86, -0.78, 0.15, 0.36, "frame", bevel=0.015)
        piston(m, (s * 0.11, -0.31, 0.3), (s * 0.11, -0.82, 0.28), 0.05, 0.028)
    # The ankle: a neck and the knuckle that sits between the foot's lugs.
    box(m, -0.12, 0.12, -0.95, -0.82, -0.13, 0.15, "frame", bevel=0.02)
    lathe(m, (-0.13, -0.95, 0), (1, 0, 0), [(0, 0.13), (0.02, 0.15), (0.24, 0.15), (0.26, 0.13)], "frame", 20)
    return m, {"ankle": [0, -0.95, 0]}


def claw(length=1.0):
    """One claw of the foot, pointing along -Z from the ankle's line, its sole on y = -0.32."""
    m = Mesh()
    k = length
    taper(m, "z", -0.16, -0.46 * k, (-0.14, 0.14, -0.29, -0.09), (-0.125, 0.125, -0.29, -0.14), "paint", bevel=0.02,
          face_tags={"+y": {"hazard": True}} if k > 0.9 else None)
    cylinder(m, (-0.13, -0.215, -0.47 * k), (0.13, -0.215, -0.47 * k), 0.06, "frame", 14)
    taper(m, "z", -0.48 * k, -0.66 * k, (-0.115, 0.115, -0.3, -0.15), (-0.095, 0.095, -0.3, -0.19), "paint2", bevel=0.018)
    # The point: a steel wedge digging in at the ground.
    cs = []
    for i in range(8):
        ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
        if iz:
            x, y0, y1, z = 0.09, -0.3, -0.19, -0.66 * k
        else:
            x, y0, y1, z = 0.025, -0.32, -0.29, -0.82 * k
        cs.append(((1 if ix else -1) * x, y1 if iy else y0, z))
    hexa(m, cs, "frame", bevel=0.012)
    box(m, -0.12, 0.12, -0.32, -0.29, -0.2, -0.46 * k, "rubber", bevel=0.008)
    box(m, -0.1, 0.1, -0.32, -0.3, -0.49 * k, -0.64 * k, "rubber", bevel=0.006)
    return m


def foot():
    m = Mesh()
    # The ankle: two lugs with round bosses, the axle through them, and the block under them.
    for s in (-1, 1):
        box(m, *span(s * 0.155, s * 0.255), -0.18, 0.0, -0.17, 0.17, "frame", bevel=0.015)
        lathe(m, (s * 0.155, 0, 0), (s, 0, 0), [(0, 0.17), (0.1, 0.17)], "frame", 20, cap_tags={"boltcircle": (0.11, 6)})
    cylinder(m, (-0.29, 0, 0), (0.29, 0, 0), 0.06, "chrome", 14)
    taper(m, "y", -0.22, -0.14, (-0.3, 0.3, -0.3, 0.3), (-0.26, 0.26, -0.25, 0.25), "frame", bevel=0.02)
    # The centre block the claws hinge from, armoured on top, on a pad.
    taper(m, "y", -0.3, -0.18, (-0.32, 0.32, -0.32, 0.32), (-0.27, 0.27, -0.27, 0.27), "paint2", bevel=0.03)
    box(m, -0.3, 0.3, -0.32, -0.29, -0.3, 0.3, "rubber", bevel=0.01)
    # Two big claws splayed forward and a shorter spur behind.
    for yaw, k in ((-0.7, 1.0), (0.7, 1.0), (math.pi, 0.78)):
        place(m, claw(k), bm.rot_y(yaw))
    return m, {"sole": [0, -0.32, 0]}


def upper_arm():
    m = Mesh()
    # The shoulder ball, and a collar under it.
    ball(m, (0, 0, 0), (1, 0, 0), 0.28, "frame", 10, 24)
    lathe(m, (0, -0.31, 0), (0, 1, 0), [(0, 0.17), (0.08, 0.2), (0.1, 0.2)], "frame", 20, caps=False)
    # The frame down to the elbow, and three rounded armour segments on it.
    box(m, -0.12, 0.12, -0.85, -0.25, -0.12, 0.12, "frame", bevel=0.02)
    for y0, y1, hx, hz, mat in ((-0.47, -0.27, 0.21, 0.22, "paint"), (-0.64, -0.5, 0.22, 0.23, "paint"), (-0.75, -0.67, 0.19, 0.2, "paint2")):
        taper(m, "y", y0, y1, (-hx, hx, -hz, hz), (-hx + 0.015, hx - 0.015, -hz + 0.015, hz - 0.015), mat, bevel=0.055)
    # Rams either side and behind, on lugs.
    for s in (-1, 1):
        box(m, *span(s * 0.2, s * 0.32), -0.33, -0.24, -0.06, 0.06, "frame", bevel=0.012)
        box(m, *span(s * 0.2, s * 0.32), -0.74, -0.66, -0.06, 0.06, "frame", bevel=0.012)
        piston(m, (s * 0.27, -0.28, 0), (s * 0.27, -0.7, 0), 0.045, 0.024)
    box(m, -0.06, 0.06, -0.34, -0.25, 0.2, 0.33, "frame", bevel=0.012)
    piston(m, (0, -0.29, 0.28), (0, -0.74, 0.26), 0.045, 0.024)
    # A hose either side of the ram behind.
    for s in (-1, 1):
        hose(m, (s * 0.1, -0.27, 0.22), (s * 0.16, -0.42, 0.36), (s * 0.16, -0.6, 0.36), (s * 0.1, -0.72, 0.21), 0.024)
    # The elbow.
    cylinder(m, (-0.21, -0.85, 0), (0.21, -0.85, 0), 0.19, "frame", 22, cap_tags={"boltcircle": (0.12, 6)})
    return m, {"elbow": [0, -0.85, 0]}


HEX_R = 0.4


def fist():
    m = Mesh()
    # A yoke round the elbow, outside the upper arm's knuckle.
    for s in (-1, 1):
        box(m, *span(s * 0.22, s * 0.3), -0.19, 0.19, -0.24, 0.1, "paint2", bevel=0.02)
        lathe(m, (s * 0.22, 0, 0), (s, 0, 0), [(0, 0.2), (0.08, 0.2), (0.1, 0.16)], "frame", 22, cap_tags={"boltcircle": (0.11, 6)})
    # The forearm: a frame, two armour segments, rams above and below on lugs.
    box(m, -0.13, 0.13, -0.13, 0.13, -0.6, -0.1, "frame", bevel=0.02)
    taper(m, "z", -0.1, -0.3, (-0.2, 0.2, -0.19, 0.18), (-0.21, 0.21, -0.2, 0.19), "paint2", bevel=0.03)
    taper(m, "z", -0.33, -0.56, (-0.23, 0.23, -0.21, 0.2), (-0.25, 0.25, -0.23, 0.22), "paint", bevel=0.035)
    for s in (-1, 1):
        box(m, -0.05, 0.05, *span(s * 0.17, s * 0.27), -0.14, -0.06, "frame", bevel=0.012)
        piston(m, (0, s * 0.235, -0.1), (0, s * 0.235, -0.58), 0.04, 0.022)
    # Hoses along its flanks, feeding the cannon.
    for s in (-1, 1):
        hose(m, (s * 0.2, 0.1, -0.16), (s * 0.34, 0.12, -0.28), (s * 0.34, 0.12, -0.44), (s * 0.27, 0.12, -0.54), 0.03)
    # The fist: a heavy hexagonal block, flats top and bottom, a frame band round its back.
    hexagon = [(HEX_R * math.cos(k * math.pi / 3), HEX_R * math.sin(k * math.pi / 3)) for k in range(6)]
    prism_z(m, [(x * 1.06, y * 1.06) for x, y in hexagon], -0.53, -0.62, "frame", bevel=0.015)
    prism_z(m, hexagon, -0.6, -1.22, "paint", bevel=0.035)
    # Armour plates on its slanted upper faces, cooling fins along the top.
    for s in (-1, 1):
        a0, a1 = np.array([HEX_R, 0.0]), np.array([HEX_R * 0.5, HEX_R * math.sqrt(3) / 2])
        a0[0] *= s
        a1[0] *= s
        mid0, mid1 = a0 * 0.92 + a1 * 0.08, a0 * 0.08 + a1 * 0.92
        out2 = unit(np.array([s * math.sqrt(3) / 2, 0.5]))
        quad = [np.array([mid0[0], mid0[1], -0.68]), np.array([mid1[0], mid1[1], -0.68]),
                np.array([mid1[0], mid1[1], -1.14]), np.array([mid0[0], mid0[1], -1.14])]
        slab(m, quad, 0.025, "paint2", np.array([out2[0], out2[1], 0.0]), bevel=0.01)
    top = HEX_R * math.sqrt(3) / 2
    for x in np.linspace(-0.14, 0.14, 5):
        box(m, x - 0.012, x + 0.012, top - 0.01, top + 0.07, -1.1, -0.68, "frame", bevel=0.004, tags={"bolts": False})
    # The knuckle block hanging under it, ridged across its front.
    taper(m, "z", -0.64, -1.16, (-0.25, 0.25, -0.58, -top + 0.02), (-0.23, 0.23, -0.53, -top + 0.02), "paint2", bevel=0.035)
    for k in range(3):
        z = -0.86 - k * 0.1
        box(m, -0.24, 0.24, -0.6, -0.55, z - 0.03, z + 0.03, "frame", bevel=0.01)
    # The plasma cannon's emitter in the fist's face: a collar, a glowing rim and bore, the white-hot core at its back,
    # and a glowing ring round it in the face.
    lathe(m, (0, 0, -1.22), (0, 0, -1), [(0, 0.24), (0.03, 0.24), (0.03, 0.21), (0.06, 0.2), (0.08, 0.15), (0.08, 0.125)],
          ["frame", "frame", "frame", "gunmetal", "plasma"], 28, caps=False)
    lathe(m, (0, 0, -1.3), (0, 0, 1), [(0, 0.125), (0.065, 0.125)], "plasma", 28, inside=True, caps=False)
    polygon(m, [np.array([math.cos(t) * 0.125, math.sin(t) * 0.125, -1.235]) for t in np.linspace(0, 2 * np.pi, 29)[:-1]],
            "core", (0, 0, -1), "cap", {"glow_core": True})
    lathe(m, (0, 0, -1.22), (0, 0, -1), [(0, 0.31), (0.012, 0.31), (0.012, 0.28), (0, 0.28)], ["frame", "plasma", "frame"], 32,
          caps=False)
    return m, {"muzzle": [0, 0, -1.3]}


POD_HALF, POD_BAR = 0.4, 0.07


def pod():
    m = Mesh()
    cy = 0.5
    # The turret ring it turns on, and a block under the box.
    lathe(m, (0, 0, 0), (0, 1, 0), [(0, 0.3), (0.06, 0.3), (0.06, 0.26), (0.1, 0.26)], "frame", 28, cap_tags={"boltcircle": (0.22, 10)})
    lathe(m, (0, 0.02, 0), (0, 1, 0), [(0, 0.302), (0.03, 0.302)], "chrome", 28, caps=False)
    # The box: armour sides, a hatch on top, a louvred back.
    box(m, -POD_HALF, POD_HALF, cy - POD_HALF, cy + POD_HALF, -0.3, 0.47, "paint", bevel=0.035)
    for s in (-1, 1):
        taper(m, "x", s * POD_HALF, s * (POD_HALF + 0.035), (0.16, 0.84, -0.26, 0.43), (0.19, 0.81, -0.23, 0.4), "paint2", bevel=0.012,
              face_tags={("+x" if s > 0 else "-x"): {"stencil": [
                  {"text": "DANGER", "at": (s * (POD_HALF + 0.035), 0.74, 0.08), "h": 0.06, "aspect": 0.7, "colour": "yellow"},
                  {"text": "09", "at": (s * (POD_HALF + 0.035), 0.45, 0.08), "h": 0.16, "aspect": 0.62}]}})
    taper(m, "y", cy + POD_HALF, cy + POD_HALF + 0.045, (-0.32, 0.32, -0.2, 0.36), (-0.29, 0.29, -0.17, 0.33), "paint2", bevel=0.012)
    for x in (-0.18, 0.18):
        box(m, x - 0.08, x + 0.08, cy + POD_HALF + 0.04, cy + POD_HALF + 0.065, 0.24, 0.27, "frame", bevel=0.006)
    vent(m, (0, cy, 0.47), (-1, 0, 0), (0, 1, 0), (0, 0, 1), 0.56, 0.56, 6)
    # The launcher face: a striped bezel round a 3 x 3 grid of tubes, a rocket's nose in each.
    z0, z1 = -0.3, -0.53
    h, bar = POD_HALF, POD_BAR
    for (x0, x1, y0, y1) in ((-h, h, cy + h - bar, cy + h), (-h, h, cy - h, cy - h + bar),
                             (-h, -h + bar, cy - h + bar, cy + h - bar), (h - bar, h, cy - h + bar, cy + h - bar)):
        box(m, x0, x1, y0, y1, z1, z0, "paint", bevel=0.012, tags={"hazard": True, "bolts": False})
    cell = (2 * h - 2 * bar) / 3
    tube_r = cell * 0.37
    zf = -0.5
    tubes = []
    for row in range(3):
        for col in range(3):
            c = np.array([-h + bar + cell * (col + 0.5), cy + h - bar - cell * (row + 0.5), zf])
            tubes.append(c)
            ring_face(m, c, cell / 2, tube_r, 16, "frame", (0, 0, -1))
            lathe(m, c, (0, 0, 1), [(0, tube_r), (0.16, tube_r)], "dark", 16, inside=True, caps=False)
            polygon(m, [c + np.array([math.cos(t) * tube_r, math.sin(t) * tube_r, 0.16]) for t in np.linspace(0, 2 * np.pi, 17)[:-1]],
                    "dark", (0, 0, -1), "cap")
            lathe(m, c + np.array([0, 0, 0.16]), (0, 0, -1), [(0, tube_r * 0.8), (0.04, tube_r * 0.78), (0.1, tube_r * 0.3), (0.12, 0.0)],
                  "warhead", 12, caps=False)
    points = {"muzzle": [0, cy, zf]}
    for k, t in enumerate(tubes):
        points["t%d" % k] = [round(float(t[0]), 4) + 0.0, round(float(t[1]), 4) + 0.0, zf]
    return m, points


# MARK: writing

def glow_maps(mesh, size, maps):
    """What glows, per texel: each glowing chart its material's light, a core brightest at its middle."""
    cid, _, _, loc = maps
    glow = np.zeros((size, size, 3), np.float32)
    table = np.zeros((len(mesh.charts) + 1, 3))
    core = np.zeros(len(mesh.charts) + 1, bool)
    reach = np.ones(len(mesh.charts) + 1)
    for k, ch in enumerate(mesh.charts):
        if ch.mat in GLOW:
            table[k] = GLOW[ch.mat]
            if ch.tags.get("glow_core"):
                core[k] = True
                reach[k] = max(np.linalg.norm(ch.loc, axis=1).max(), 1e-4)
    lit = np.isin(cid, [k for k, ch in enumerate(mesh.charts) if ch.mat in GLOW])
    if not lit.any():
        return glow, lit
    ids = cid[lit]
    g = table[ids]
    r = np.linalg.norm(loc[lit], axis=1) / reach[ids]
    k = np.where(core[ids], 0.7 + 0.3 * np.clip(1 - r, 0, 1), 1.0)
    glow[lit] = g * k[:, None]
    return glow, lit


def write(name, mesh, size, ground, seed):
    folder = os.path.join(ROOT, "Assets", "models", name)
    os.makedirs(folder, exist_ok=True)
    dens = bm.layout(mesh, size)
    maps = bm.raster_uv(mesh, size)
    col, rough, metal, ao, covered = bm.paint(mesh, size, dens, maps, ground, seed)
    glow, lit = glow_maps(mesh, size, maps)
    # What glows keeps its own bright colour under the grime.
    if lit.any():
        base = np.array([bm.MATS[k][0] for k in bm.MAT_NAMES])
        ids = np.array([bm.MAT_NAMES.index(ch.mat) for ch in mesh.charts])
        col[lit] = base[ids[maps[0][lit]]]
    col, rough, metal, ao, glow = bm.dilate([col, rough, metal, ao, glow], covered)
    Image.fromarray((np.clip(col, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_albedo.jpg"), quality=92)
    orm = np.stack([np.clip(0.25 + 0.75 * ao, 0, 1), rough, metal], -1)
    Image.fromarray((np.clip(orm, 0, 1) * 255 + 0.5).astype(np.uint8)).save(os.path.join(folder, name + "_orm.jpg"), quality=92)
    glows = bool(lit.any())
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
    g = {"asset": {"version": "2.0", "generator": "Slipstream build_mech_anvil.py", "copyright": "CC0"}}
    if glows:
        mat["emissiveTexture"] = {"index": 2}
        mat["emissiveFactor"] = [1.0, 1.0, 1.0]
        mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": EMISSIVE_STRENGTH}}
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
    print("%-16s %5d triangles, %3.0f x %3.0f x %3.0f cm, %d px atlas at %.0f texels/m%s" %
          (name, len(idx) // 3, *((hi - lo) * 100), size, dens, ", glows" if glows else ""), flush=True)
    return pivot, len(idx) // 3


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 2.12, 31),
    ("hull", hull_part, 2048, 2.62, 32),
    ("thigh", thigh, 1024, 2.12, 33),
    ("shin", shin, 1024, 1.27, 34),
    ("foot", foot, 1024, 0.32, 35),
    ("upper_arm", upper_arm, 1024, 3.62, 36),
    ("fist", fist, 1024, 2.8, 37),
    ("pod", pod, 1024, 4.14, 38),
    ("canopy", canopy, 1024, 4.5, 39),
    ("canopy_glass", canopy_glass, 256, 4.5, 40),
    ("grab_mount", grab_mount, 256, 2.8, 41),
    ("grab_link", grab_link, 256, 2.0, 42),
    ("grab", grab, 512, 1.8, 43),
    ("grab_finger", grab_finger, 256, 1.6, 44),
]


def main():
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "anvil_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        mesh, points = maker()
        pivot, tris = write("anvil_" + name, mesh, size, ground, seed)
        total += tris
        parts[name] = {"model": "anvil_" + name, "pivot": bm.r3(pivot, 5), "points": {k: bm.r3(v) for k, v in points.items()}}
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
