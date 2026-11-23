#!/usr/bin/env python3
"""Makes the anti-mech suit and what goes with it.

    uzi                 a compact machine pistol for the left hand: boxy stamped receiver with a top cover and cocking
                        knob, the magazine in a pistol grip under its middle, a short barrel in a knurled nut, the
                        stock folded under the receiver with its butt plate below the muzzle. Dark worn gunmetal.
    rocket_pistol       a pistol-shaped rocket launcher for the right hand: a fat octagonal barrel shroud round a 60 mm
                        bore, an open frame for a four-round drum, a raked grip with a trigger guard, a finned heat
                        sink behind, cyan light lines. The drum is a model of its own so it can be turned a quarter
                        round each shot:
    rocket_pistol_drum  the drum: four lobes, a chamber in each with a round's nose in it, light lines in the flutes.
    suit_rocket         the rocket it fires: 56 mm across, black nose, a light band, four swept fins.
    mech_sword          a forearm blade for the mech's left arm (mech_arm_rockets), at the mech parts' own scale: a
                        hinge knuckle, a heavy root block, a cleaver blade with a thick spine and saw teeth, a ground
                        bevel and a glowing hot edge, an angular clipped tip.
    mech_sword_mount    the bracket the blade's hinge is pinned to, bolted to the outside of the rocket pod.
    suit                the suit, fitted to each character as the game draws them (Assets/human/<id>.bin): a full-face
                        helmet with a light slit for a visor over each one's head, hair and hat, and a ribbed neck seal;
                        and rigid plates carried by the body's joints: chest and back shell, belly bands and the small of
                        the back, two shoulder plates, two upper-arm plates, two forearm gauntlets, two thigh plates, two
                        shin guards with knee caps, and a thruster pack on the back with two nozzles (Tools/
                        build_suit_fit.py). Writes Assets/human/suit.json.

Usage: python3 -I Tools/build_suit_kit.py <project root> [part ...]   (parts: uzi rocket_pistol suit_rocket mech_sword suit;
                                                                       none named: all)

Guns: metres, the bore along +X (muzzle forward), +Y up, the gun's left side -Z, as Tools/build_launchers.py. The game's
loader moves every model so that its XZ middle is at the origin and its lowest point at y = 0, so the script prints the
points the game needs measured from the vertices as written and then moved that way. The suit pieces are built in the
body's own space (bind pose: x forward, y up, z right) and carried by a joint the way Tools/build_bandana.py's bandana is:
see the note at the top of Assets/human/suit.json.

Every gun and the sword get a texture atlas of their own; the suit's fitted pieces all share one (Assets/textures/
suit_*.jpg) because every character's copy of a piece has the same layout, only fitted to a different body. Each atlas
has an emissive map beside the albedo and occlusion/roughness/metalness ones, named in the glTF the standard way.
Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from suitlib import (Mesh, apply, box, hexa, holed_face, lathe, obox, planar, polygon, prism, rot_x, strip, taper,  # noqa: E402
                     translate, unit, write_model)

ROOT = os.path.abspath(sys.argv[1])


def fmt(v):
    return "[%s]" % ", ".join("%.4f" % (x + 0.0) for x in v)


def r4(v):
    return [round(float(x), 4) + 0.0 for x in v]


def role_charts(mesh, role):
    return [k for k, ch in enumerate(mesh.charts) if ch.tags.get("role") == role]


def verts_of(out, ks):
    return np.concatenate([out["p"][out["offsets"][k]:out["offsets"][k + 1]] for k in ks]).astype(np.float64)


def measure_gun(mesh, out):
    """The points the game needs, from the vertices as written, moved as the loader moves them."""
    shift = out["shift"].astype(np.float64)
    res = {}
    # The grip: from its bottom face's middle up to its top face's middle; the hand closes round the middle.
    ks = role_charts(mesh, "grip")
    faces = [k for k in ks if mesh.charts[k].kind == "face"]
    bottom = [k for k in faces if mesh.charts[k].nrm[0][1] < -0.9]
    top = [k for k in faces if mesh.charts[k].nrm[0][1] > 0.9]
    b, t = verts_of(out, bottom).mean(0), verts_of(out, top).mean(0)
    res["grip"] = (b + t) / 2 + shift
    res["gripAxis"] = unit(t - b)
    res["gripLength"] = float(np.linalg.norm(t - b))
    # The muzzle: the bore's front ring.
    v = verts_of(out, role_charts(mesh, "bore"))
    front = v[v[:, 0] > v[:, 0].max() - 1e-5]
    c = (front.min(0) + front.max(0)) / 2
    res["muzzle"] = c + shift
    res["boreRadius"] = float(np.linalg.norm(front[:, 1:] - c[1:], axis=1).mean())
    for role, key in (("sight_rear", "sight"), ("sight_front", "sightFront"), ("trigger", "trigger")):
        ks = role_charts(mesh, role)
        if ks:
            v = verts_of(out, ks)
            res[key] = np.array([(v[:, 0].min() + v[:, 0].max()) / 2, v[:, 1].max(), (v[:, 2].min() + v[:, 2].max()) / 2]) + shift
    res["bounds"] = (out["lo"] + shift, out["hi"] + shift)
    return res


def report_gun(name, r):
    lo, hi = r["bounds"]
    print("    grip       %s   (grip %.3f m long; the hand closes round it)" % (fmt(r["grip"]), r["gripLength"]))
    print("    gripAxis   %s   (bottom to top of the grip)" % fmt(r["gripAxis"]))
    print("    muzzle     %s   boreRadius %.4f" % (fmt(r["muzzle"]), r["boreRadius"]))
    print("    muzzle - grip %s   (WeaponDef.muzzle, with gripOffset = grip)" % fmt(r["muzzle"] - r["grip"]))
    for key in ("sight", "sightFront", "trigger"):
        if key in r:
            print("    %-10s %s" % (key, fmt(r[key])))
    print("    bounds     %s .. %s" % (fmt(lo), fmt(hi)))


# MARK: the uzi

def uzi():
    m = Mesh()
    marks = {"-z": {"stencil": [{"text": "UZ-9", "at": (-0.065, 0.0225, -0.0205), "h": 0.0065}], "screws": False}}
    # The receiver: a stamped box, two pressed ribs down each side, a top cover with a cocking knob in its slot.
    box(m, -0.125, 0.118, -0.024, 0.030, -0.0205, 0.0205, "gunmetal", bevel=0.003, face_tags=marks)
    for s in (-1, 1):
        for y0, y1 in ((-0.011, -0.005), (0.009, 0.015)):
            box(m, -0.108, 0.088, y0, y1, min(s * 0.0205, s * 0.0222), max(s * 0.0205, s * 0.0222), "gunmetal", bevel=0.0008)
    box(m, -0.122, 0.113, 0.030, 0.0385, -0.0182, 0.0182, "gunmetal", bevel=0.002)
    box(m, -0.02, 0.086, 0.0384, 0.0392, -0.0028, 0.0028, "dark", bevel=0.0)
    box(m, 0.040, 0.057, 0.0385, 0.0505, -0.0068, 0.0068, "gunmetal", bevel=0.0018,
        face_tags={"+z": {"lines3d": [((0.044 + 0.003 * k, 0.040, 0.0068), (0.044 + 0.003 * k, 0.049, 0.0068), 0.0011, "seam") for k in range(4)]},
                   "-z": {"lines3d": [((0.044 + 0.003 * k, 0.040, -0.0068), (0.044 + 0.003 * k, 0.049, -0.0068), 0.0011, "seam") for k in range(4)]}})
    # Ejection port on the right side.
    box(m, 0.012, 0.058, 0.017, 0.0275, 0.0204, 0.0211, "dark", bevel=0.0)
    # Sights: a hooded post in front, an aperture between ears behind.
    box(m, 0.094, 0.112, 0.0385, 0.0445, -0.0122, 0.0122, "gunmetal", bevel=0.0015)
    for s in (-1, 1):
        box(m, 0.097, 0.11, 0.0445, 0.0615, min(s * 0.0085, s * 0.0118), max(s * 0.0085, s * 0.0118), "gunmetal", bevel=0.001)
        box(m, -0.117, -0.104, 0.0445, 0.0595, min(s * 0.0085, s * 0.0118), max(s * 0.0085, s * 0.0118), "gunmetal", bevel=0.001)
    box(m, 0.1, 0.106, 0.0445, 0.0575, -0.0016, 0.0016, "gunmetal", bevel=0.0006, tags={"role": "sight_front"})
    box(m, -0.119, -0.1, 0.0385, 0.0445, -0.0122, 0.0122, "gunmetal", bevel=0.0015)
    box(m, -0.1125, -0.1085, 0.0445, 0.0555, -0.0062, 0.0062, "gunmetal", bevel=0.0006, tags={"role": "sight_rear"})
    # Barrel nut, barrel and bore.
    seam = math.pi / 2
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.118, 0.0186), (0.133, 0.0186), (0.137, 0.0158), (0.137, 0.0108), (0.165, 0.0108),
                                    (0.168, 0.0097), (0.168, 0.0048), (0.128, 0.0048), (0.128, 0.0)],
          ["gunmetal", "gunmetal", "gunmetal", "gunmetal", "gunmetal", "bore", "dark", "dark"], 24, caps=False, phase=seam,
          seg_tags={0: {"vents": (0.004, 0.0012, 0.013)}, 5: {"role": "bore"}})
    # The grip under the receiver's middle, leaning back a little, polymer panels on its sides; the grip safety behind.
    taper(m, "y", -0.128, -0.024, (-0.044, 0.006, -0.0145, 0.0145), (-0.032, 0.018, -0.0145, 0.0145), "gunmetal", bevel=0.003,
          tags={"role": "grip"})
    for s in (-1, 1):
        z0, z1 = sorted((s * 0.0144, s * 0.0186))
        z0b, z1b = sorted((s * 0.0144, s * 0.0192))
        taper(m, "y", -0.121, -0.031, (-0.039, 0.0015, z0b, z1b), (-0.028, 0.0125, z0, z1), "polymer", bevel=0.0022,
              tags={"stipple": True})
    taper(m, "y", -0.086, -0.036, (-0.0455, -0.0385, -0.008, 0.008), (-0.0395, -0.0325, -0.008, 0.008), "gunmetal", bevel=0.0015)
    # The magazine's lower end and base plate below the grip.
    taper(m, "y", -0.166, -0.128, (-0.0405, -0.0045, -0.0115, 0.0115), (-0.036, 0.0, -0.0115, 0.0115), "gunmetal", bevel=0.0015)
    box(m, -0.0445, -0.0005, -0.1735, -0.1655, -0.0136, 0.0136, "gunmetal", bevel=0.002)
    # Selector on the left, a lug on the right.
    lathe(m, (-0.012, -0.013, -0.0205), (0, 0, -1), [(0, 0.0062), (0.0022, 0.0062)], "gunmetal", 16)
    box(m, -0.012, 0.004, -0.0155, -0.0105, -0.0232, -0.0222, "gunmetal", bevel=0.0005)
    # Trigger guard and trigger.
    box(m, 0.008, 0.072, -0.0705, -0.0645, -0.0062, 0.0062, "gunmetal", bevel=0.0018)
    box(m, 0.0655, 0.072, -0.0705, -0.024, -0.0062, 0.0062, "gunmetal", bevel=0.0018)
    box(m, 0.033, 0.0395, -0.043, -0.024, -0.0035, 0.0035, "gunmetal", bevel=0.001, tags={"role": "trigger"})
    taper(m, "y", -0.056, -0.043, (0.029, 0.0355, -0.0035, 0.0035), (0.033, 0.0395, -0.0035, 0.0035), "gunmetal", bevel=0.001)
    # A polymer handguard under the front of the receiver.
    box(m, 0.074, 0.111, -0.0345, -0.0235, -0.019, 0.019, "polymer", bevel=0.003, tags={"stipple": True})
    # The folded stock: a hinge block behind, a strut down each side, the butt plate below the barrel nut.
    box(m, -0.134, -0.115, -0.035, -0.006, -0.0195, 0.0195, "gunmetal", bevel=0.003)
    lathe(m, (-0.1245, -0.026, -0.0245), (0, 0, 1), [(0, 0.0065), (0.049, 0.0065)], "gunmetal", 16)
    for s in (-1, 1):
        z0, z1 = sorted((s * 0.0208, s * 0.0244))
        box(m, -0.128, 0.114, -0.0305, -0.0225, z0, z1, "gunmetal", bevel=0.0012)
    box(m, 0.111, 0.124, -0.051, -0.0215, -0.0262, 0.0262, "gunmetal", bevel=0.003)
    box(m, 0.1225, 0.1285, -0.0495, -0.023, -0.024, 0.024, "polymer", bevel=0.0025, tags={"stipple": True})
    return m


# MARK: the rocket pistol

BORE_R = 0.030           # 60 mm bore
DRUM_Y = -0.047          # the drum's axis; its top chamber is on the bore's axis
PITCH = 0.047            # how far the chambers are from the drum's axis
DRUM_X = (-0.056, 0.074)


def drum_radius(phi):
    """The drum's lobed outline: a lobe over each of the four chambers (at 90 degrees round from the top)."""
    return 0.08 + 0.0065 * np.cos(4 * (phi - np.pi / 2))


def rocket_profile(x0, nose_only=False):
    """The rocket's outline (t along the axis, radius) from its tail, with the materials of each step; tail at x0."""
    prof = [(-0.11, 0.0), (-0.11, 0.0125), (-0.105, 0.0185), (-0.105, 0.0215), (-0.099, 0.0268), (-0.092, 0.028), (-0.004, 0.028),
            (-0.004, 0.0284), (0.012, 0.0284), (0.012, 0.028), (0.032, 0.028), (0.05, 0.0272), (0.068, 0.0248), (0.083, 0.0207),
            (0.095, 0.0156), (0.103, 0.0104), (0.108, 0.0055), (0.11, 0.0)]
    mats = ["dark", "steel", "steel", "steel", "motor", "motor", "glow", "glow", "glow", "motor", "warhead", "warhead", "warhead",
            "warhead", "warhead", "warhead", "warhead"]
    prof = [(t + x0 + 0.11, r) for t, r in prof]
    if nose_only:
        return prof[9:], mats[9:]
    return prof, mats


def rocket_pistol():
    m = Mesh()
    gm = "gunmetal"
    # The barrel: an octagonal shroud round the bore, a light line down four of its faces, then the muzzle collar.
    oct_ = [(0.0515 * math.cos(math.radians(22.5 + 45 * k)), 0.0515 * math.sin(math.radians(22.5 + 45 * k))) for k in range(8)]
    side_lines = {}
    for k in range(8):
        a = math.radians(22.5 + 45 * k)
        b = math.radians(22.5 + 45 * (k + 1))
        mid = np.array([0.0515 * (math.cos(a) + math.cos(b)) / 2, 0.0515 * (math.sin(a) + math.sin(b)) / 2])
        if k in (0, 3, 4, 7):      # the four faces that look out to the sides
            side_lines[k] = {"lines3d": [((0.105, mid[0], mid[1]), (0.25, mid[0], mid[1]), 0.0042, "glow")]}
    prism(m, oct_, 0.093, 0.262, gm, bevel=0.003, axis=0, side_tags=side_lines,
          face_mats={"cap0": gm, "cap1": gm})
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.262, 0.0472), (0.262, 0.0545), (0.29, 0.0545), (0.302, 0.0478), (0.302, BORE_R), (0.15, BORE_R),
                                    (0.15, 0.0)],
          [gm, gm, gm, gm, "bore", "dark"], 32, caps=False, phase=math.pi / 2, seg_tags={4: {"role": "bore"}})
    lathe(m, (0, 0, 0), (1, 0, 0), [(0.268, 0.0545), (0.268, 0.0551), (0.276, 0.0551), (0.276, 0.0545)], "glow", 32, caps=False)
    # Front sight blade on the shroud, a light dot at its tip.
    box(m, 0.236, 0.252, 0.047, 0.0625, -0.0032, 0.0032, gm, bevel=0.0012, tags={"role": "sight_front"})
    box(m, 0.2405, 0.2475, 0.0625, 0.0648, -0.0022, 0.0022, "glow", bevel=0.0005)
    # The frame: a plate in front carrying the barrel and the drum's axle, a strap over the drum, the breech behind it,
    # a bar under it.
    box(m, 0.075, 0.095, -0.142, 0.064, -0.036, 0.036, gm, bevel=0.005, face_tags={"+z": {"screws": True}, "-z": {"screws": True}})
    lathe(m, (0.095, DRUM_Y, 0), (1, 0, 0), [(0, 0.016), (0.006, 0.016), (0.009, 0.011)], gm, 20)
    box(m, -0.072, 0.09, 0.0445, 0.066, -0.029, 0.029, gm, bevel=0.004,
        face_tags={"+y": {"lines3d": [((-0.06, 0.066, 0.0), (0.075, 0.066, 0.0), 0.004, "glow")]}})
    box(m, -0.106, -0.056, -0.128, 0.066, -0.037, 0.037, gm, bevel=0.006,
        face_tags={"+z": {"lines3d": [((-0.1, -0.02, 0.037), (-0.062, 0.03, 0.037), 0.0035, "glow")],
                          "stencil": [{"text": "RX-4", "at": (-0.081, -0.07, 0.037), "h": 0.009}]},
                   "-z": {"lines3d": [((-0.1, -0.02, -0.037), (-0.062, 0.03, -0.037), 0.0035, "glow")],
                          "stencil": [{"text": "4", "at": (-0.081, -0.07, -0.037), "h": 0.012, "colour": "cyan"}]}})
    box(m, -0.062, 0.08, -0.149, -0.134, -0.022, 0.022, gm, bevel=0.004)
    # Behind the breech: a heat sink tapering back, glowing vents in its sides, the rear sight on top.
    taper(m, "x", -0.106, -0.168, (-0.052, 0.064, -0.034, 0.034), (-0.032, 0.05, -0.026, 0.026), gm, bevel=0.005,
          face_tags={"+z": {"vents": (0.011, 0.004, 0.05), "vent_glow": True}, "-z": {"vents": (0.011, 0.004, 0.05), "vent_glow": True}})
    for k in range(4):
        x = -0.118 - 0.012 * k
        box(m, x - 0.003, x + 0.003, 0.048 - 0.004 * k, 0.064 - 0.003 * k, -0.02, 0.02, gm, bevel=0.0012)
    box(m, -0.104, -0.064, 0.066, 0.075, -0.013, 0.013, gm, bevel=0.002)
    for s in (-1, 1):
        box(m, -0.1, -0.09, 0.075, 0.087, min(s * 0.0075, s * 0.012), max(s * 0.0075, s * 0.012), gm, bevel=0.0012)
    box(m, -0.098, -0.092, 0.075, 0.0815, -0.0035, 0.0035, "glow", bevel=0.0006, tags={"role": "sight_rear"})
    # The grip frame under the breech and heat sink, the grip raked back from it, a pommel.
    box(m, -0.147, -0.056, -0.136, -0.05, -0.031, 0.031, gm, bevel=0.005)
    taper(m, "y", -0.252, -0.136, (-0.171, -0.107, -0.02, 0.02), (-0.143, -0.079, -0.019, 0.019), "polymer", bevel=0.007,
          tags={"role": "grip", "stipple": True})
    for s in (-1, 1):
        z0, z1 = sorted((s * 0.0186, s * 0.0215))
        taper(m, "y", -0.24, -0.15, (-0.163, -0.123, z0, z1), (-0.142, -0.102, z0, z1), "carbon", bevel=0.002, tags={"weave": 0.003})
    box(m, -0.176, -0.1, -0.265, -0.252, -0.0225, 0.0225, gm, bevel=0.004,
        face_tags={"-x": {"lines3d": [((-0.176, -0.2585, -0.015), (-0.176, -0.2585, 0.015), 0.003, "glow")]}})
    # Trigger guard and trigger.
    box(m, -0.088, 0.004, -0.193, -0.184, -0.0072, 0.0072, gm, bevel=0.0025)
    box(m, -0.005, 0.004, -0.193, -0.147, -0.0072, 0.0072, gm, bevel=0.0025)
    box(m, -0.056, -0.047, -0.158, -0.136, -0.0042, 0.0042, gm, bevel=0.0012, tags={"role": "trigger"})
    taper(m, "y", -0.172, -0.158, (-0.061, -0.052, -0.0042, 0.0042), (-0.056, -0.047, -0.0042, 0.0042), gm, bevel=0.0012)
    return m


def rocket_pistol_drum():
    """The drum by itself, built round its own axis (along +X through the origin), the top chamber straight up."""
    m = Mesh()
    x0, x1 = DRUM_X
    N = 96
    phis = 2 * np.pi * np.arange(N + 1) / N
    rad = drum_radius(phis)
    yz = np.stack([rad * np.sin(phis), rad * np.cos(phis)], 1)
    d_y, d_z = np.gradient(yz[:, 0]), np.gradient(yz[:, 1])
    nrm2 = np.stack([d_z, -d_y], 1)
    nrm2 /= np.linalg.norm(nrm2, axis=1, keepdims=True)
    nrm2 *= np.sign(np.sum(nrm2 * yz, 1))[:, None]
    nrm2[-1] = nrm2[0]
    seglen = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(yz, axis=0), axis=1))])
    pos = np.concatenate([np.stack([np.full(N + 1, x), yz[:, 0], yz[:, 1]], 1) for x in (x0, x1)])
    nrms = np.concatenate([np.stack([np.zeros(N + 1), nrm2[:, 0], nrm2[:, 1]], 1)] * 2)
    loc = np.concatenate([np.stack([seglen, np.full(N + 1, v)], 1) for v in (0.0, x1 - x0)])
    s1 = N + 1
    tris = [t for j in range(N) for t in ((j, j + 1, s1 + j + 1), (j, s1 + j + 1, s1 + j))]
    # Light lines down each flute, between the lobes.
    flutes = [seglen[int(round((np.pi / 4 + k * np.pi / 2) / (2 * np.pi) * N))] for k in range(4)]
    lines = [((f, 0.012), (f, x1 - x0 - 0.012), 0.0042, "glow") for f in flutes]
    # A groove round each end.
    lines += [((0.0, v), (seglen[-1], v), 0.0018, "seam") for v in (0.007, x1 - x0 - 0.007)]
    m.add("chrome", pos, nrms, loc, tris, [((0, 0), (seglen[-1], 0)), ((0, x1 - x0), (seglen[-1], x1 - x0))], "band", {"lines": lines})
    rear = [np.array([x0, y, z]) for y, z in yz[:-1]]
    planar(m, [np.array([x0, 0.0, 0.0])] + rear, [(0, j + 1, (j + 1) % N + 1) for j in range(N)], "gunmetal", (-1, 0, 0), "face",
           None, [list(range(1, N + 1)) + [1]])
    # Its front: a sector round each chamber's mouth; in each chamber a rocket, its nose a little way in.
    for k in range(4):
        fk = np.pi / 2 + k * np.pi / 2
        arc = [fk - np.pi / 4 + j * np.pi / 48 for j in range(25)]
        outline = [np.array([0.0, 0.0])] + [np.array([drum_radius(f) * math.cos(f), drum_radius(f) * math.sin(f)]) for f in arc]
        hole = np.array([PITCH * math.cos(fk), PITCH * math.sin(fk)])
        rt = BORE_R + 0.0006
        holed_face(m, (x1, 0, 0), (0, 0, 1), (0, 1, 0), (1, 0, 0), outline, hole, rt / math.cos(math.pi / 24), "gunmetal", sides=24)
        c = np.array([x1, PITCH * math.sin(fk), PITCH * math.cos(fk)])
        lathe(m, c, (-1, 0, 0), [(0, rt), (0.03, rt)], "dark", 24, inside=True, caps=False)
        lathe(m, c, (-1, 0, 0), [(0.03, 0.0285), (0.03, 0.0)], "dark", 24, caps=False)
        prof, mats = rocket_profile(0.0, nose_only=True)
        tip = prof[-1][0]
        prof = [(t - tip + x1 - 0.008, r) for t, r in prof]
        lathe(m, (0, c[1], c[2]), (1, 0, 0), [(prof[0][0], 0.0)] + prof, ["warhead"] + mats, 24, caps=False)
    # The axle's hub in the rear face.
    lathe(m, (x0, 0, 0), (-1, 0, 0), [(0, 0.017), (0.004, 0.017), (0.006, 0.012)], "gunmetal", 20)
    return m


def suit_rocket():
    m = Mesh()
    prof, mats = rocket_profile(-0.11)
    lathe(m, (0, 0, 0), (1, 0, 0), prof, mats, 32, caps=False, phase=math.pi / 2)
    # Four fins, swept back, flipped out in flight, set at 45 degrees so none hangs straight down.
    for k in range(4):
        rm = rot_x(np.pi / 4 + k * np.pi / 2)
        cs = []
        for i in range(8):
            ix, iy, iz = i & 1, (i >> 1) & 1, (i >> 2) & 1
            r = 0.026 if iy == 0 else 0.046
            xs = (-0.098, -0.052) if iy == 0 else (-0.108, -0.084)
            cs.append((xs[ix], r, -0.0012 if iz == 0 else 0.0012))
        hexa(m, apply(rm, cs), "gunmetal", bevel=0.0006)
    return m


# MARK: the mech's sword
#
# Built at the mech parts' own scale (Tools/build_mech.py: drawn at size 1, the game scales them up 3 times), straight
# out as it is when it strikes: the hinge pin along X through the origin, the blade forward along -Z (the way the mech
# faces), its edge down (-Y) and its spine up, its flats facing +X and -X.

BLADE_LEN = 3.2
KNUCKLE_R = 0.15
KNUCKLE_HALF = 0.1
# Where the hinge sits on mech_arm_rockets, in that part's own frame (pivot at the origin, as the `points` in
# Assets/models/mech_parts.json): outside the rocket pod's outer face (x = -0.93), level with the pod's middle, near its
# front; the bracket (mech_sword_mount) fills the gap between the pod and the knuckle.
MOUNT = np.array([-1.07, -0.62, -0.78])


def blade_section(d):
    """The blade's cross-section d along it from the hinge: spine top, grind line, hot band start and edge heights, and
    half-thicknesses at the spine, the grind line and the edge."""
    L = BLADE_LEN
    tipd = L
    # Spine: straight back, then the clip down to the tip.
    if d <= 2.55:
        ys = 0.19
    else:
        ys = 0.19 + (d - 2.55) / (tipd - 2.55) * (-0.03 - 0.19)
    # Edge: a slight belly, then up at an angle to the tip.
    if d <= 1.7:
        ye = -0.27 - 0.04 * (d - 0.3) / 1.4
    elif d <= 2.72:
        ye = -0.31 + 0.02 * (d - 1.7) / 1.02
    else:
        ye = -0.29 + (d - 2.72) / (tipd - 2.72) * (-0.03 + 0.29)
    taper_ = np.clip((tipd - d) / 0.75, 0.04, 1.0)
    ts = 0.055 * (0.5 + 0.5 * taper_)
    tg = 0.048 * (0.45 + 0.55 * taper_)
    te = 0.006 * max(taper_, 0.3)
    yg = ye + 0.42 * (ys - ye)
    yh = ye + min(0.032, 0.5 * (yg - ye))
    if d >= tipd - 1e-6:
        ys = ye = yg = yh = -0.03
        ts = tg = te = 0.002
    th = te + (tg - te) * (yh - ye) / max(yg - ye, 1e-6)
    return ys, yg, yh, ye, ts, tg, th, te


def mech_sword():
    m = Mesh()
    d_start = 0.3
    ds = sorted(set(list(np.linspace(d_start, 2.5, 23)) + [2.55, 2.63, 2.72, 2.8, 2.9, 3.0, 3.1, BLADE_LEN - 0.002, BLADE_LEN]))
    secs = [blade_section(d) for d in ds]

    def P(x, y, d):
        return np.array([x, y, -d])

    tagsm = {"scratch_scale": 8.0}
    for side in (1, -1):
        out = lambda p, s=side: np.array([s, 0.0, 0.0])
        # The flat, from the spine's corner down to the grind line, a fuller down it with a hot line in it.
        rows = [[P(side * s[4], s[0], d), P(side * s[5], s[1], d)] for d, s in zip(ds, secs)]
        fuller = [((-0.13, 0.12), (-0.13, 2.0), 0.055, "seam"), ((-0.13, 0.16), (-0.13, 1.85), 0.012, "hot")]
        strip(m, rows, "blade", tags=dict(tagsm, brushed=0.0, lines=fuller), outward=out, edges_at=("first", "last", "sides"))
        # The ground bevel, bright, down to the hot band.
        rows = [[P(side * s[5], s[1], d), P(side * s[6], s[2], d)] for d, s in zip(ds, secs)]
        strip(m, rows, "steel", tags=dict(tagsm, brushed=0.0), outward=lambda p, s=side: np.array([s, -0.6, 0.0]),
              edges_at=("first", "last", "sides"))
        # The hot band along the edge.
        rows = [[P(side * s[6], s[2], d), P(side * s[7], s[3], d)] for d, s in zip(ds, secs)]
        strip(m, rows, "hot", tags={}, outward=lambda p, s=side: np.array([s, -1.0, 0.0]))
    # The edge itself and the spine's flat top, which bends down at the clip.
    rows = [[P(s[7], s[3], d), P(-s[7], s[3], d)] for d, s in zip(ds, secs)]
    strip(m, rows, "hot", outward=(0, -1, 0))
    k_clip = ds.index(2.55)
    rows = [[P(-s[4], s[0], d), P(s[4], s[0], d)] for d, s in zip(ds, secs)]
    strip(m, rows[:k_clip + 1], "blade", kind="face", outward=(0, 1, 0), tags=dict(tagsm, brushed=math.pi / 2), edges_at=("first", "last", "sides"))
    strip(m, rows[k_clip:], "blade", kind="face", outward=lambda p: np.array([0.0, 1.0, -0.6]), tags=dict(tagsm, brushed=math.pi / 2),
          edges_at=("first", "last", "sides"))
    # A cap where the blade meets the root block (inside it).
    s0 = secs[0]
    cap = [P(s0[4], s0[0], d_start), P(s0[5], s0[1], d_start), P(s0[7], s0[3], d_start), P(-s0[7], s0[3], d_start),
           P(-s0[5], s0[1], d_start), P(-s0[4], s0[0], d_start)]
    polygon(m, cap, "blade", (0, 0, 1))
    # The root block: heavy, bolted, the hot edge running into it under a guard lip.
    box(m, -0.078, 0.078, -0.33, 0.235, -0.42, -0.02, "blade", bevel=0.02,
        face_tags={"+x": {"screws": True, "screw_inset": 0.05, "screw_r": 0.018}, "-x": {"screws": True, "screw_inset": 0.05, "screw_r": 0.018}})
    taper(m, "z", -0.42, -0.5, (-0.085, 0.085, -0.345, 0.25), (-0.07, 0.07, -0.33, 0.22), "mechframe", bevel=0.015)
    # The spine's armoured ridge and its saw teeth, raked back toward the hinge.
    box(m, -0.032, 0.032, 0.19, 0.225, -2.35, -0.45, "mechframe", bevel=0.01)
    for k in range(5):
        z0 = -0.55 - k * 0.15
        # (y, z) pairs, counter-clockwise seen from +X.
        prism(m, [(0.224, z0), (0.224, z0 - 0.11), (0.31, z0 - 0.02)], -0.02, 0.02, "steel", bevel=0.006, axis=0)
    # The hinge knuckle round the pin, and the pin's caps.
    lathe(m, (-KNUCKLE_HALF, 0, 0), (1, 0, 0), [(0, KNUCKLE_R - 0.02), (0.02, KNUCKLE_R), (2 * KNUCKLE_HALF - 0.02, KNUCKLE_R),
                                                (2 * KNUCKLE_HALF, KNUCKLE_R - 0.02)], "mechframe", 28, tags={"role": "knuckle"})
    for s in (-1, 1):
        lathe(m, (s * KNUCKLE_HALF, 0, 0), (s, 0, 0), [(0, 0.075), (0.025, 0.065), (0.03, 0.04)], "steel", 20)
    return m


def mech_sword_mount():
    """The bracket, in mech_arm_rockets' own frame less MOUNT: the hinge pin's middle at the origin, its back against the
    pod's outer face (x = -0.93 in the arm's frame, +0.14 here); the knuckle turns just outside it."""
    m = Mesh()
    pod = -0.93 - MOUNT[0]
    # A plate bolted to the pod, a ring round the pin, and an actuator housing below the knuckle, clear of the blade's
    # root as it swings.
    box(m, KNUCKLE_HALF + 0.002, pod + 0.006, -0.34, 0.26, -0.26, 0.29, "mechframe", bevel=0.015,
        face_tags={"-x": {"screws": True, "screw_inset": 0.04, "screw_r": 0.016}})
    lathe(m, (KNUCKLE_HALF + 0.002, 0, 0), (-1, 0, 0), [(0, 0.19), (0.006, 0.19), (0.006, 0.165)], "steel", 28)
    box(m, KNUCKLE_HALF - 0.012, pod + 0.004, -0.4, -0.17, -0.2, 0.22, "mechpaint", bevel=0.02,
        face_tags={"-x": {"vents": (0.06, 0.02, 0.1)}})
    return m


def sword_report(mesh, out):
    shift = out["shift"].astype(np.float64)
    p = out["p"].astype(np.float64)
    tip = p[p[:, 2] < p[:, 2].min() + 1e-4].mean(0)
    hinge = np.zeros(3)
    return {"hinge": hinge + shift, "tip": tip + shift}


# MARK: main

def build_weapons(only):
    guns = []
    if not only or "uzi" in only:
        mesh = uzi()
        out = write_model(ROOT, "uzi", mesh, 1024, 41, wear_amount=0.55)
        r = measure_gun(mesh, out)
        report_gun("uzi", r)
        guns.append(("uzi", r))
    if not only or "rocket_pistol" in only:
        mesh = rocket_pistol()
        out = write_model(ROOT, "rocket_pistol", mesh, 1024, 42, wear_amount=0.8)
        r = measure_gun(mesh, out)
        report_gun("rocket_pistol", r)
        dm = rocket_pistol_drum()
        dout = write_model(ROOT, "rocket_pistol_drum", dm, 1024, 43, wear_amount=0.6)
        dshift = dout["shift"].astype(np.float64)
        # The drum's axis in its own loaded frame, and where that goes in the pistol's.
        axis_in_pistol = np.array([(DRUM_X[0] + DRUM_X[1]) / 2, DRUM_Y, 0.0]) + out["shift"].astype(np.float64)
        axis_in_drum = np.array([(DRUM_X[0] + DRUM_X[1]) / 2, 0, 0]) + dshift
        print("    drum: axis along +X through %s of rocket_pistol_drum as loaded; put that on %s of rocket_pistol as loaded;"
              " a quarter turn about +X per shot (four-fold symmetric)" % (fmt(axis_in_drum), fmt(axis_in_pistol)))
        r["drumAxisInDrum"] = axis_in_drum
        r["drumAxisInPistol"] = axis_in_pistol
        guns.append(("rocket_pistol", r))
    if not only or "suit_rocket" in only:
        out = write_model(ROOT, "suit_rocket", suit_rocket(), 512, 44, wear_amount=0.35)
        shift = out["shift"].astype(np.float64)
        print("    nose along +X; axisHeight %.4f (its axis this high once loaded); nose tip x %.4f, tail x %.4f; bounds %s .. %s" % (
            shift[1], 0.11 + shift[0], -0.11 + shift[0], fmt(out["lo"] + shift), fmt(out["hi"] + shift)))
    if not only or "mech_sword" in only:
        mesh = mech_sword()
        out = write_model(ROOT, "mech_sword", mesh, 2048, 45, wear_amount=1.0)
        r = sword_report(mesh, out)
        mm = mech_sword_mount()
        mout = write_model(ROOT, "mech_sword_mount", mm, 512, 46, wear_amount=1.0)
        mshift = mout["shift"].astype(np.float64)
        print("    hinge (pin axis +X) at %s of mech_sword as loaded; tip %s as loaded" % (fmt(r["hinge"]), fmt(r["tip"])))
        print("    on mech_arm_rockets' own frame (pivot at origin): hinge at %s" % fmt(MOUNT))
        print("    mech_sword_mount: its hinge point %s as loaded goes on the same spot, not turned" % fmt(mshift))
        manifest = {
            "note": "Mech-part scale (drawn at size 1, scaled 3 times with the mech). The sword is modelled straight out: blade "
                    "along -Z from the hinge, edge down (-Y), the hinge pin along X. On the left arm (mech_arm_rockets): "
                    "sword = arm * translate(mountOnArm) * rotateX(angle) * translate(-hinge). angle 0 = extended, "
                    "pointing forward; pi = folded back along the outside of the forearm, edge up. Swinging out it goes "
                    "from pi down through pi/2 (pointing straight up) to 0, a chop; it can carry on a little past 0 "
                    "(about -0.35) at the end of the stroke. mech_sword_mount: arm * translate(mountOnArm) * "
                    "translate(-mountHinge), not turned.",
            "model": "mech_sword", "hinge": r4(r["hinge"]), "tip": r4(r["tip"]), "hingeAxis": [1, 0, 0],
            "length": round(float(np.linalg.norm(r["tip"] - r["hinge"])), 3),
            "mountOnArm": r4(MOUNT), "arm": "arm_rockets",
            "foldedAngle": round(math.pi, 4), "extendedAngle": 0.0,
            "mountModel": "mech_sword_mount", "mountHinge": r4(mshift),
        }
        with open(os.path.join(ROOT, "Assets", "models", "mech_sword.json"), "w") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
    return guns


def main():
    only = set(sys.argv[2:])
    build_weapons(only)
    if not only or "suit" in only:
        import build_suit_fit
        build_suit_fit.build(ROOT)


if __name__ == "__main__":
    main()
