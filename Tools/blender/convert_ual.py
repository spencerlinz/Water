"""Converts Quaternius's Universal Animation Library (CC0, the free Standard tier) into the clip format that
build_soldiers.py retargets from: the same as Tools/raw/quaternius_human.json, in game space (+X forward, +Y up, +Z
right), with a T-pose rest and each joint's transform relative to its parent for every frame.

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Tools/blender/convert_ual.py -- \
        "Tools/raw/universal_animation_library/Universal Animation Library[Standard]/Unreal-Godot/UAL1_Standard.glb" \
        Tools/raw/ual_clips.json

The library's skeleton uses Unreal-style names; they are renamed to the game's. Its fingers are left out: the game's
hands keep their grip. The in-place file is used, so the clips have no root motion.
"""
import json
import sys

import bpy
from mathutils import Matrix

args = sys.argv[sys.argv.index("--") + 1:]
SOURCE, OUT = args[0], args[1]
GAME = Matrix(((0, -1, 0), (0, 0, 1), (-1, 0, 0))).to_4x4()   # Blender axes into game axes, as in build_soldiers.py

NAMES = {"pelvis": "Hips", "spine_01": "Spine", "spine_02": "Spine1", "spine_03": "Spine2", "neck_01": "Neck", "Head": "Head"}
for ue, side in (("l", "Left"), ("r", "Right")):
    NAMES.update({f"clavicle_{ue}": f"{side}Shoulder", f"upperarm_{ue}": f"{side}Arm", f"lowerarm_{ue}": f"{side}ForeArm",
                  f"hand_{ue}": f"{side}Hand", f"thigh_{ue}": f"{side}UpLeg", f"calf_{ue}": f"{side}Leg",
                  f"foot_{ue}": f"{side}Foot", f"ball_{ue}": f"{side}ToeBase"})

# The clips the game uses, under the names it knows them by, and whether each loops.
CLIPS = {
    "Idle_Loop": ("UAL_Idle", True), "Walk_Loop": ("UAL_Walk", True), "Jog_Fwd_Loop": ("UAL_Jog", True),
    "Sprint_Loop": ("UAL_Sprint", True), "Crouch_Fwd_Loop": ("UAL_CrouchWalk", True), "Crouch_Idle_Loop": ("UAL_CrouchIdle", True),
    "Jump_Start": ("UAL_JumpStart", False), "Jump_Loop": ("UAL_JumpLoop", True), "Jump_Land": ("UAL_JumpLand", False),
    "Death01": ("UAL_Death", False), "Hit_Chest": ("UAL_HitChest", False), "Hit_Head": ("UAL_HitHead", False),
}


def rows(m):
    return [x for r in m for x in r]


def main():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    bpy.ops.import_scene.gltf(filepath=SOURCE)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    bones = [b for b in arm.data.bones if b.name in NAMES]
    # Parents are the nearest renamed ancestor; bones are listed parents first, as the game expects.
    def parent_of(b):
        p = b.parent
        while p is not None and p.name not in NAMES:
            p = p.parent
        return p
    order = []
    def visit(b):
        if b.name in NAMES:
            order.append(b)
        for c in b.children:
            visit(c)
    for b in arm.data.bones:
        if b.parent is None:
            visit(b)
    index = {b.name: i for i, b in enumerate(order)}
    missing = sorted(set(NAMES) - set(index))
    if missing:
        raise SystemExit(f"bones missing from the library: {missing}")

    def game(m):
        g = GAME @ m
        loc, rot, _ = g.decompose()
        return Matrix.Translation(loc) @ rot.to_matrix().to_4x4()

    rest = {b.name: game(arm.matrix_world @ b.matrix_local) for b in order}
    joints = [{"name": NAMES[b.name], "parent": index[parent_of(b).name] if parent_of(b) else -1,
               "invBind": rows(rest[b.name].inverted())} for b in order]

    scene = bpy.context.scene
    fps = scene.render.fps / scene.render.fps_base
    if arm.animation_data is None:
        arm.animation_data_create()
    clips = []
    for act in sorted(bpy.data.actions, key=lambda a: a.name):
        if act.name not in CLIPS:
            continue
        name, looped = CLIPS[act.name]
        arm.animation_data.action = act
        # Blender 4.4+ actions carry slots; pick the one meant for this armature.
        if hasattr(arm.animation_data, "action_slot") and getattr(act, "slots", None):
            arm.animation_data.action_slot = act.slots[0]
        start, end = int(act.frame_range[0]), int(act.frame_range[1])
        frames = []
        for f in range(start, end + 1):
            scene.frame_set(f)
            world = {b.name: game(arm.matrix_world @ arm.pose.bones[b.name].matrix) for b in order}
            row = []
            for b in order:
                p = parent_of(b)
                local = world[b.name] if p is None else world[p.name].inverted() @ world[b.name]
                t, q = local.to_translation(), local.to_quaternion()
                row += [round(t.x, 5), round(t.y, 5), round(t.z, 5), round(q.x, 5), round(q.y, 5), round(q.z, 5), round(q.w, 5)]
            frames.append(row)
        clips.append({"name": name, "fps": fps, "looped": looped, "frames": frames})
        print(f"[ual] {act.name} -> {name}: {len(frames)} frames at {fps:g} fps")
    with open(OUT, "w") as f:
        json.dump({"source": "Quaternius, Universal Animation Library (Standard), CC0", "joints": joints, "clips": clips}, f,
                  separators=(",", ":"))
    print(f"[ual] wrote {OUT}: {len(joints)} joints, {len(clips)} clips")


main()
