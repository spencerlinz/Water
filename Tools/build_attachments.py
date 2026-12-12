#!/usr/bin/env python3
"""Makes the attachments that clamp to a gun's rails.

    ugl_launcher         an underbarrel 40 mm grenade launcher: a clamp onto a bottom rail, the saddle under it, a
                         28 cm barrel hanging below, the breech housing behind it with its own trigger, guard and a short
                         finger-grooved grip, and a quadrant sight with its folded ladder leaf on the left.
    weapon_light         a one-inch tube weapon light for a side rail: a clamp with its thumb screw, a knurled body, the
                         flared knurled bezel with the lens (`weapon_light_lens`) and a rubber tailcap switch.
    weapon_light_pistol  a compact light that clamps under a handgun's dust-cover rail: a rounded body hanging from the
                         clamp, its bezel and lens (`weapon_light_pistol_lens`) forward, paddle switches at the back.
    laser_module         a small boxy laser aiming module for a side rail with a rounded nose, the laser's emitter window
                         (`laser_module_emitter`) and an illuminator window under it, two buttons and its adjusters.

Usage: python3 -I Tools/build_attachments.py <project root> [model ...]     (no models named: all four)

Built with the framework of `Tools/build_launchers.py` as `Tools/build_shotguns.py` is (and with its helpers). Metres,
+X forward, +Y up, the left -Z. Each is built round the middle of where its foot meets the rail, as the optics are: the
launcher and the pistol light hang DOWN from it (the clamp's top at y = 0, the rest below), the side-rail light and the
laser stand UP from it (the foot's underside at y = 0), for the game to roll onto whichever side rail. The game's loader
moves every model so that its XZ middle is at the origin and its lowest point at y = 0, so the script prints each point
both from the foot and in the loaded model (the foot's place there is the loader's move).

Original work, dedicated to the public domain (CC0). Needs numpy and Pillow.
"""
import importlib.util
import math
import os
import sys

import numpy as np

ROOT = os.path.abspath(sys.argv[1])
_spec = importlib.util.spec_from_file_location("shotguns", os.path.join(ROOT, "Tools", "build_shotguns.py"))
S = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(S)
L, F = S.L, S.F

box, taper, lathe, ring, polygon = L.box, L.taper, L.lathe, L.ring, L.polygon
loft, rrect_ring, rod, disc = F.loft, F.rrect_ring, F.rod, F.disc
strap = S.strap
prism, section_loft, tag_part = S.prism, S.section_loft, S.tag_part
fmt = F.fmt


def hexhead(m, c, axis, r, h, mat="steel", washer=True):
    """A hex bolt head (and its washer) standing on a face at c, looking along `axis`."""
    ax = L.unit(axis)
    c = np.asarray(c, dtype=np.float64)
    if washer:
        lathe(m, c, ax, [(0, 0.0), (0, r * 1.25), (0.0005, r * 1.25), (0.0005, 0.0)], mat, 18)
        c = c + ax * 0.0005
    lathe(m, c, ax, [(0, 0.0), (0, r), (h - 0.0004, r), (h, r * 0.85), (h, 0.0)], mat, 6, phase=math.pi / 6)


def tooth_ring(m, c, axis, r0, r1, depth, count, width, mat):
    """Crenellations round a bezel's face: `count` blocks from radius r0 to r1, `depth` proud along `axis`."""
    ax = L.unit(axis)
    a = L.unit(np.cross(ax, (0, 1, 0) if abs(ax[1]) < 0.9 else (1, 0, 0)))
    b = np.cross(ax, a)
    for k in range(count):
        t = 2 * np.pi * k / count
        e1 = math.cos(t) * a + math.sin(t) * b
        e2 = np.cross(ax, e1)
        prism(m, [(r0, -width), (r1, -width), (r1, width), (r0, width)], 0.0, depth, mat, frame=(c, e1, e2, ax), tags={}, bevel=0.0003)


def disc_face(m, c, axis, r, mat, sides=24, tags=None):
    """A flat round face at c looking along `axis`."""
    ax = L.unit(axis)
    a = L.unit(np.cross(ax, (0, 1, 0) if abs(ax[1]) < 0.9 else (1, 0, 0)))
    b = np.cross(ax, a)
    pts = [np.asarray(c) + r * (math.cos(t) * a + math.sin(t) * b) for t in np.linspace(0, 2 * np.pi, sides + 1)[:-1]]
    polygon(m, pts, mat, ax, "cap", tags)


# MARK: the underbarrel launcher

UGL_AY = -0.0465      # the barrel's axis under the clamp's top
UGL_R = 0.0245
UGL_X = (-0.040, 0.240)
UGL_TRIGGER = (-0.0815, -0.0835)


def ugl_launcher():
    m = L.Mesh()
    seam = -math.pi / 2
    # --- the clamp on the rail: a block, its jaws standing either side of the rail, two cross bolts and a throw lever.
    box(m, -0.056, 0.056, -0.0150, 0.0, -0.0145, 0.0145, "anodized", bevel=0.0018)
    for s in (-1, 1):
        zs = sorted((s * 0.0108, s * 0.0165))
        box(m, -0.056, 0.056, -0.0120, -0.0005, zs[0], zs[1], "anodized", bevel=0.0012)
        for x in (-0.034, 0.034):
            if s > 0:
                hexhead(m, (x, -0.0062, 0.0165), (0, 0, 1), 0.0030, 0.0030)
            else:
                lathe(m, (x, -0.0062, -0.0165), (0, 0, -1), [(0, 0.0), (0, 0.0036), (0.0010, 0.0036), (0.0014, 0.0030), (0.0014, 0.0)],
                      "steel", 16, cap_tags={"hexsocket": True})
    # The throw lever on the right: its cam boss and a tapered, serrated handle lying forward.
    lathe(m, (0.000, -0.0068, 0.0165), (0, 0, 1), [(0, 0.0), (0, 0.0052), (0.0030, 0.0052), (0.0038, 0.0044), (0.0038, 0.0)], "steel", 20,
          cap_tags={"screwslot": True})
    lever = [(0.0, -0.0040), (0.010, -0.0034), (0.024, -0.0028), (0.028, -0.0016), (0.028, 0.0014), (0.024, 0.0024), (0.010, 0.0030),
             (0.0, 0.0040)]
    prism(m, lever, 0.0192, 0.0216, "steel", frame=((0.000, -0.0068, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)), tags={"serrate": True}, bevel=0.0005)
    # The saddle between the clamp and the barrel.
    box(m, -0.050, 0.050, -0.0255, -0.0140, -0.0125, 0.0125, "anodized", bevel=0.0018)
    # --- the barrel: an aluminium tube, grooved rings round its front, the bore dark, the round seated deep in it.
    x0, x1 = UGL_X
    bore = 0.0203
    lathe(m, (0, UGL_AY, 0), (1, 0, 0), [(x0, 0.0), (x0, UGL_R), (x1 - 0.003, UGL_R), (x1, UGL_R - 0.0025), (x1, bore), (x1 - 0.06, bore)],
          ["anodized", "anodized", "anodized", "anodized", "dark"], 32, phase=seam)
    for xr in (0.180, 0.190, 0.200):
        ring(m, xr, xr + 0.004, UGL_R, UGL_R + 0.0012, "anodized", sides=32, p0=(0, UGL_AY, 0), phase=seam)
    # The barrel's hand grip: raised lands down its underside half, where the off hand pulls it forward to load.
    for k in range(9):
        a = math.radians(200 + 17.5 * k)
        e1 = np.array([0.0, math.sin(a), math.cos(a)])
        e2 = np.array([0.0, math.cos(a), -math.sin(a)])
        prism(m, [(0.040, UGL_R - 0.0003), (0.140, UGL_R - 0.0003), (0.139, UGL_R + 0.0013), (0.041, UGL_R + 0.0013)], -0.0018, 0.0018,
              "anodized", frame=((0, UGL_AY, 0), (1, 0, 0), e1, e2), tags={}, bevel=0.0004)
    # The barrel latch on the left of the breech housing: a serrated lever on its pin, pressed to free the barrel.
    latch = [(0.0, -0.0030), (0.020, -0.0026), (0.026, -0.0010), (0.026, 0.0016), (0.020, 0.0030), (0.0, 0.0030)]
    prism(m, latch, -0.0232, -0.0214, "steel", frame=((-0.060, -0.0380, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)), tags={"serrate": True}, bevel=0.0005)
    lathe(m, (-0.060, -0.0380, -0.0232), (0, 0, -1), [(0, 0.0), (0, 0.0030), (0.0006, 0.0030), (0.0010, 0.0024), (0.0010, 0.0)], "steel", 14)
    # --- the breech housing behind the barrel, its release button on the left and the safety under it.
    section_loft(m, [(-0.112, -0.078, -0.0150, 0.0215, 0.006, 0.008), (-0.030, -0.078, -0.0150, 0.0215, 0.006, 0.008)], "anodized")
    for x in (-0.104, -0.036):
        for s in (-1, 1):
            disc(m, (x, -0.0660, s * 0.0215), (0, 0, s), 0.0021, 0.0004, "steel", 12, bevel=0.0002)
    box(m, -0.072, -0.060, -0.0790, -0.0760, -0.0085, 0.0085, "steel", bevel=0.0008)
    # --- the trigger, its guard, and a short grip with finger grooves behind them.
    strap(m, [(-0.058, -0.0775), (-0.059, -0.088), (-0.065, -0.097), (-0.076, -0.1010), (-0.094, -0.1010), (-0.104, -0.0960),
              (-0.108, -0.0880)], 0.0065, 0.0020, "anodized", r=0.0016)
    box(m, -0.062, -0.054, -0.0800, -0.0760, -0.0055, 0.0055, "anodized", bevel=0.0010)
    rod(m, (-0.058, -0.0785, -0.0062), (-0.058, -0.0785, 0.0062), 0.0011, "steel", 10)
    tx = UGL_TRIGGER[0] + 0.004
    tr = [(tx, -0.0778), (tx + 0.0018, -0.0845), (tx + 0.0008, -0.0905), (tx - 0.0028, -0.0945), (tx - 0.0058, -0.0952),
          (tx - 0.0046, -0.0915), (tx - 0.0030, -0.0865), (tx - 0.0034, -0.0815), (tx - 0.0046, -0.0778)]
    prism(m, tr, -0.0026, 0.0026, "steel", tags={"serrate": True}, bevel=0.0005)
    lean = math.radians(14)
    gax = np.array([-math.sin(lean), -math.cos(lean), 0.0])
    gfw = np.array([math.cos(lean), -math.sin(lean), 0.0])
    top_c = np.array([-0.121, -0.074, 0.0])
    grings = []
    for k in range(7):
        t = k / 6
        c = top_c + gax * (0.052 * t)
        front = 0.0105 + 0.0018 * math.sin(math.pi * t * 3.0)
        back = 0.0125 + 0.002 * math.sin(math.pi * t)
        grings.append(rrect_ring(c, gfw, (0, 0, 1), -back, front, 0.0125, 0.007, 0.008, n=5))
    loft(m, grings, "polymer", tags={"stipple": True}, edge_axes=(gfw, (0, 0, 1)))
    # --- the quadrant sight on the left: its round body on the housing, the ladder leaf folded forward along the barrel.
    qc = (-0.076, -0.030)
    lathe(m, (qc[0], qc[1], -0.0215), (0, 0, -1), [(0, 0.0), (0, 0.0160), (0.0040, 0.0160), (0.0050, 0.0145), (0.0050, 0.0)],
          ["anodized", "anodized", "anodized", "anodized"], 28,
          cap_tags={"stencil": [{"text": "40", "at": (qc[0] - 0.006, qc[1] + 0.005, -0.0265), "h": 0.0045, "colour": "light"}]})
    # The ladder leaf, folded forward: two side bars, rungs at each 50 m step (their range marks beside them), the
    # aperture post at its tip, its hinge block and pin on the quadrant.
    zl = (-0.0282, -0.0268)
    for ya, yb in ((-0.0336, -0.0322), (-0.0275, -0.0261)):
        box(m, -0.070, 0.006, ya, yb, zl[0], zl[1], "steel", bevel=0.0003)
    for k in range(7):
        xk = -0.058 + 0.0095 * k
        box(m, xk, xk + 0.0016, -0.0322, -0.0275, zl[0] + 0.0002, zl[1] - 0.0002, "steel", bevel=0.0002)
        box(m, xk + 0.0024, xk + 0.0046, -0.0270, -0.0266, zl[0] - 0.00005, zl[0], "dark", bevel=0.0)
    lathe(m, (0.010, -0.0298, zl[0]), (0, 0, 1), [(0, 0.0012), (0, 0.0045), (0.0014, 0.0045), (0.0014, 0.0012), (0, 0.0012)], "steel", 18,
          caps=False)
    box(m, 0.004, 0.006, -0.0336, -0.0261, zl[0], zl[1], "steel", bevel=0.0003)
    box(m, -0.078, -0.068, -0.0345, -0.0250, -0.0290, -0.0262, "steel", bevel=0.0006)
    rod(m, (-0.073, -0.0298, -0.0294), (-0.073, -0.0298, -0.0258), 0.0012, "steel", 10)
    disc(m, (qc[0], qc[1], -0.0265), (0, 0, -1), 0.0035, 0.0018, "steel", 14, bevel=0.0005)
    return m


# MARK: the lights and the laser

WL_AY = 0.0285          # the side light's axis over its foot
WL_LENS_X = 0.0478
WLP_AY = -0.0195        # the pistol light's axis under its clamp
WLP_LENS_X = 0.0352
LZ_EMIT = (0.0302, 0.0205)


def weapon_light():
    m = L.Mesh()
    seam = -math.pi / 2
    # The clamp's foot on the rail, its jaw and thumb screw, the riser to the body.
    box(m, -0.022, 0.022, 0.0, 0.0090, -0.0130, 0.0130, "anodized", bevel=0.0015)
    box(m, -0.022, 0.022, 0.0, 0.0090, 0.0130, 0.0170, "anodized", bevel=0.0012)
    lathe(m, (0.0, 0.0052, 0.0170), (0, 0, 1), [(0, 0.0), (0, 0.0048), (0.0035, 0.0048), (0.0045, 0.0040), (0.0045, 0.0)], "anodized", 16,
          seg_tags={1: {"ribs_v": True}})
    # The cross bolt through foot and jaw: its slotted head on the jaw, the nut on the far side; the jaw's pins.
    for x in (-0.014, 0.014):
        lathe(m, (x, 0.0045, 0.0170), (0, 0, 1), [(0, 0.0), (0, 0.0026), (0.0007, 0.0026), (0.0011, 0.0020), (0.0011, 0.0)], "steel", 14,
              cap_tags={"screwslot": True})
        hexhead(m, (x, 0.0045, -0.0130), (0, 0, -1), 0.0024, 0.0018, washer=False)
    box(m, -0.018, 0.018, 0.0085, WL_AY - 0.008, -0.0085, 0.0085, "anodized", bevel=0.002)
    # The reflector behind the lens: a polished cone round the emitter.
    lathe(m, (0, WL_AY, 0), (1, 0, 0), [(WL_LENS_X - 0.0006, 0.0140), (0.0400, 0.0060), (0.0380, 0.0026), (0.0380, 0.0)],
          ["steel", "steel", "brass"], 32, caps=False, phase=seam, seg_tags={0: {"polish": True}})
    # Crenellations round the bezel's face, and the rubber switch cap's grip ring at the tail.
    tooth_ring(m, (0.0490, WL_AY, 0), (1, 0, 0), 0.0144, 0.0160, 0.0014, 8, 0.0028, "anodized")
    # The body: the tailcap with its rubber switch, the knurled tube, the head flaring to the bezel; the lens set in it.
    prof = [(-0.0640, 0.0), (-0.0640, 0.0080), (-0.0615, 0.0098), (-0.0600, 0.0098), (-0.0600, 0.0124), (-0.0470, 0.0124),
            (-0.0460, 0.0127), (0.0150, 0.0127), (0.0250, 0.0158), (0.0300, 0.0162), (0.0480, 0.0162), (0.0490, 0.0155),
            (0.0490, 0.0141), (WL_LENS_X, 0.0141)]
    mats = ["rubber", "rubber", "rubber", "anodized", "anodized", "anodized", "anodized", "anodized", "anodized", "anodized",
            "anodized", "anodized", "dark"]
    lathe(m, (0, WL_AY, 0), (1, 0, 0), prof, mats, 32, caps=False, phase=seam,
          seg_tags={4: {"knurl": True}, 6: {"knurl": True}, 9: {"knurl": True}})
    # The tail switch: a domed rubber cap in a steel retaining ring.
    lathe(m, (-0.0640, WL_AY, 0), (-1, 0, 0), [(0, 0.0), (0, 0.0080), (0.0008, 0.0076), (0.0014, 0.0060), (0.0018, 0.0034), (0.0019, 0.0)],
          "rubber", 24, phase=seam)
    ring(m, -0.0615, -0.0600, 0.0098, 0.0104, "steel", sides=32, p0=(0, WL_AY, 0), phase=seam)
    first = len(m.charts)
    disc_face(m, (WL_LENS_X, WL_AY, 0), (1, 0, 0), 0.0141, "lightlens", 32)
    tag_part(m, first, "lens")
    return m


def weapon_light_pistol():
    m = L.Mesh()
    seam = -math.pi / 2
    # The clamp's crossbar under the rail, and its two jaws.
    box(m, -0.016, 0.016, -0.0060, 0.0, -0.0120, 0.0120, "anodized", bevel=0.0012)
    for s in (-1, 1):
        zs = sorted((s * 0.0105, s * 0.0150))
        box(m, -0.016, 0.016, -0.0080, 0.0, zs[0], zs[1], "anodized", bevel=0.001)
    # The body: rounded underneath, tapering back to the switches.
    st = [(-0.0360, -0.0300, -0.0050, 0.0120, 0.004, 0.009), (-0.0280, -0.0335, -0.0045, 0.0150, 0.004, 0.011),
          (0.0240, -0.0340, -0.0045, 0.0155, 0.004, 0.012), (0.0290, -0.0340, -0.0045, 0.0155, 0.004, 0.012)]
    section_loft(m, st, "polymer")
    # The bezel and the lens set in it.
    seam_ = seam
    lathe(m, (0, WLP_AY, 0), (1, 0, 0), [(0.0270, 0.0), (0.0270, 0.0148), (0.0360, 0.0148), (0.0368, 0.0140), (0.0368, 0.0118),
                                        (WLP_LENS_X, 0.0118)], ["anodized", "anodized", "anodized", "anodized", "dark"], 32,
          caps=False, phase=seam_, seg_tags={1: {"knurl": True}})
    first = len(m.charts)
    disc_face(m, (WLP_LENS_X, WLP_AY, 0), (1, 0, 0), 0.0118, "lightlens", 32)
    tag_part(m, first, "lens")
    # The paddle switches either side at the back, ribbed, on their pivot bosses.
    for s in (-1, 1):
        zs = sorted((s * 0.0115, s * 0.0168))
        pad = [(-0.0410, -0.0230), (-0.0300, -0.0235), (-0.0285, -0.0190), (-0.0290, -0.0120), (-0.0320, -0.0100), (-0.0405, -0.0110)]
        prism(m, pad, zs[0], zs[1], "polymer", tags={"serrate": True}, bevel=0.0012)
        lathe(m, (-0.0335, -0.0170, s * 0.0120), (0, 0, s), [(0, 0.0), (0, 0.0040), (0.0058, 0.0040), (0.0060, 0.0034), (0.0060, 0.0)], "polymer", 14)
    # The clamp's cross bolt: a hex socket head on the right jaw, its nut on the left; a parting line round the body.
    lathe(m, (0.0, -0.0040, 0.0150), (0, 0, 1), [(0, 0.0), (0, 0.0032), (0.0010, 0.0032), (0.0014, 0.0026), (0.0014, 0.0)], "steel", 16,
          cap_tags={"hexsocket": True})
    hexhead(m, (0.0, -0.0040, -0.0150), (0, 0, -1), 0.0026, 0.0018, washer=False)
    for s in (-1, 1):
        zs = sorted((s * 0.0152, s * 0.0158))
        box(m, -0.026, 0.024, -0.0200, -0.0194, zs[0], zs[1], "dark", bevel=0.0)
    # The reflector behind the lens.
    lathe(m, (0, WLP_AY, 0), (1, 0, 0), [(WLP_LENS_X - 0.0005, 0.0117), (0.0300, 0.0050), (0.0285, 0.0022), (0.0285, 0.0)],
          ["steel", "steel", "brass"], 32, caps=False, phase=seam, seg_tags={0: {"polish": True}})
    return m


def laser_module():
    m = L.Mesh()
    # The clamp's foot on the rail and its screw.
    box(m, -0.020, 0.020, 0.0, 0.0070, -0.0125, 0.0125, "anodized", bevel=0.0012)
    disc(m, (0.0, 0.0035, 0.0125), (0, 0, 1), 0.0035, 0.0018, "steel", 14, bevel=0.0005)
    # The body, its nose rounding off at the front.
    st = [(-0.0300, 0.0050, 0.0300, 0.0125, 0.0045, 0.003), (0.0200, 0.0050, 0.0300, 0.0125, 0.0045, 0.003),
          (0.0255, 0.0062, 0.0293, 0.0118, 0.0060, 0.004), (0.0285, 0.0080, 0.0282, 0.0105, 0.0065, 0.005),
          (0.0300, 0.0100, 0.0268, 0.0088, 0.0060, 0.005)]
    section_loft(m, st, "anodized")
    # The windows in the nose: the laser's emitter (its own material) in a dark ring, the illuminator under it.
    ex, ey = LZ_EMIT
    lathe(m, (0, ey, 0), (1, 0, 0), [(ex - 0.002, 0.0040), (ex + 0.0006, 0.0040), (ex + 0.0006, 0.0026)], "dark", 20, caps=False)
    first = len(m.charts)
    disc_face(m, (ex + 0.0006, ey, 0), (1, 0, 0), 0.0026, "emitter", 20)
    tag_part(m, first, "emitter")
    lathe(m, (0, 0.0135, 0), (1, 0, 0), [(ex - 0.002, 0.0028), (ex + 0.0004, 0.0028), (ex + 0.0004, 0.0)], ["dark", "lens"], 18, caps=False)
    # Two buttons on top, the adjusters on the top and the right.
    for x in (-0.020, -0.008):
        box(m, x, x + 0.008, 0.0295, 0.0320, -0.0060, 0.0060, "rubber", bevel=0.0012)
    # The adjusters: elevation on top, windage on the right, each a hex socket screw sunk in a raised boss with its
    # graduations round it and a small lock screw beside it.
    for c, ax in (((0.010, 0.0300, 0.0), (0, 1, 0)), ((0.010, 0.0180, 0.0125), (0, 0, 1))):
        lathe(m, c, ax, [(0, 0.0), (0, 0.0046), (0.0008, 0.0046), (0.0012, 0.0040), (0.0012, 0.0030), (0.0004, 0.0030), (0.0004, 0.0)],
              ["anodized", "anodized", "anodized", "anodized", "steel", "steel"], 20, cap_tags={"hexsocket": True})
        ax_ = np.asarray(ax, dtype=np.float64)
        for k in range(8):
            t = 2 * np.pi * k / 8
            off = np.array([math.cos(t), 0, math.sin(t)]) if ax_[1] else np.array([math.cos(t), math.sin(t), 0])
            q = np.asarray(c) + off * 0.0053
            box(m, q[0] - 0.00025, q[0] + 0.00025, q[1] - 0.00025 if not ax_[1] else q[1] - 0.00005, q[1] + 0.00025 if not ax_[1] else q[1] + 0.00002,
                q[2] - 0.00025 if ax_[1] else q[2] - 0.00005, q[2] + 0.00025 if ax_[1] else q[2] + 0.00002, "dark", bevel=0.0)
        lathe(m, np.asarray(c) + np.array([0.0080, 0, 0]), ax, [(0, 0.0), (0, 0.0014), (0.0003, 0.0014), (0.0003, 0.0)], "steel", 10,
              cap_tags={"hexsocket": True})
    # The mode switch at the back: a rocker on a pivot, ribbed, standing over the body's tail.
    lathe(m, (-0.0300, 0.0175, 0.0), (-1, 0, 0), [(0, 0.0), (0, 0.0050), (0.0010, 0.0050), (0.0014, 0.0044), (0.0014, 0.0)], "anodized", 18)
    rocker = [(-0.0060, -0.0020), (0.0060, -0.0020), (0.0068, 0.0010), (0.0040, 0.0028), (-0.0040, 0.0028), (-0.0068, 0.0010)]
    prism(m, rocker, 0.0300, 0.0316, "rubber", frame=((0, 0.0175, 0.0), (0, 0, 1), (0, 1, 0), (-1, 0, 0)), tags={"serrate": True}, bevel=0.0005)
    # The clamp screw's slot and the foot's recoil cross-bar line.
    box(m, -0.0012, 0.0012, 0.0005, 0.0065, -0.01255, -0.0125, "dark", bevel=0.0)
    box(m, -0.026, -0.012, 0.0110, 0.0240, -0.0127, -0.0124, "dark", bevel=0.0)
    return m


# MARK: writing and measuring

def report(out, points):
    s = out["shift"]
    print("    foot (origin) in the loaded model %s; bounds %s .. %s from the foot" % (fmt(s), fmt(out["lo"]), fmt(out["hi"])))
    for name, q in points:
        q = np.asarray(q, dtype=np.float64)
        print("    %-12s %s from the foot, %s in the loaded model" % (name, fmt(q), fmt(q + s)))


def main():
    only = set(sys.argv[2:])
    w = lambda name, mesh, size, seed, parts=(): S.write(name, mesh, size, seed, parts=parts, wear_amount=0.5, generator="build_attachments.py")
    if not only or "ugl_launcher" in only:
        out = w("ugl_launcher", ugl_launcher(), 1024, 91)
        report(out, [("muzzle", (UGL_X[1], UGL_AY, 0)), ("bore axis", (0, UGL_AY, 0)), ("trigger", (UGL_TRIGGER[0], UGL_TRIGGER[1], 0)),
                     ("off hand", (0.080, UGL_AY - UGL_R, 0)), ("breech", (UGL_X[0], UGL_AY, 0))])
        print("    bore 40 mm along +X; off hand: the middle of the tube's underside, a little back of its centre")
    if not only or "weapon_light" in only:
        out = w("weapon_light", weapon_light(), 1024, 93, parts=("lens",))
        report(out, [("lens centre", (WL_LENS_X, WL_AY, 0))])
        print("    lens faces (1, 0, 0); body axis %.4f out from the rail along +Y (built standing up: roll it onto a side rail)" % WL_AY)
    if not only or "weapon_light_pistol" in only:
        out = w("weapon_light_pistol", weapon_light_pistol(), 1024, 95, parts=("lens",))
        report(out, [("lens centre", (WLP_LENS_X, WLP_AY, 0))])
        print("    lens faces (1, 0, 0); hangs down: its axis %.4f under the clamp's top" % -WLP_AY)
    if not only or "laser_module" in only:
        out = w("laser_module", laser_module(), 1024, 97, parts=("emitter",))
        report(out, [("emitter", (LZ_EMIT[0] + 0.0006, LZ_EMIT[1], 0))])
        print("    beam along (1, 0, 0); built standing up: roll it onto a side rail")


if __name__ == "__main__":
    main()
