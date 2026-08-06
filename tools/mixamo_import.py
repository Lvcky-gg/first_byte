#!/usr/bin/env python3
"""mixamo_import.py — a Mixamo auto-rig plus its clips into one BARE METAL character.

Run through Blender, never directly:

    blender -b -P tools/mixamo_import.py -- \
            --rig    ~/Downloads/mixamo/chr_runereader_rigged.fbx \
            --clips  ~/Downloads/mixamo/clips \
            --out    art_src/models/characters/chr_runereader.blend

`--rig` is the "with skin" download: the mesh plus the auto-rigged skeleton.
`--clips` is a directory of animation FBXs **named after the clip they become**,
because the filename is the identifier everywhere else in this pipeline too:

    idle.fbx  run.fbx  roll.fbx  attack_light_1.fbx  stagger.fbx  death.fbx

Those names are the ones src/anim/rig.odin looks up (`clip_name`), so a file
named anything else is reported and skipped rather than silently exported as a
clip nothing will ever play.

Three things this fixes that Mixamo gets wrong for this project:

  * 65 bones. The stock skeleton is one over the 64-bone character budget in
    tools/export_gltf.py. The `_End` leaves are pure markers carrying no
    weights, so dropping them costs nothing and lands at ~52.
  * Root motion. ADR-005 decided in-place: the controller owns every metre the
    character travels, and a clip that also moves it means two authorities
    fighting over position. Horizontal hip travel is stripped, vertical kept --
    a tumble still has to leave the floor.
  * 30 fps. Clips are authored in frames; a scene left on another rate exports
    the same keys at the wrong duration. tools/greybox.py sets 30 and the
    existing bodies are tuned against it.
"""
import argparse
import glob
import math
import os
import re
import sys

import bpy
from mathutils import Vector

# Must match clip_name in src/anim/rig.odin. A clip not in this set has no
# Clip_Id to be looked up by, so importing it would be dead weight in the glb.
CLIPS = ("idle", "run", "roll", "attack_light_1", "stagger", "death")

FPS = 30  # tools/greybox.py uses this; see ADR-005 on the 1000/17 resample

# Sockets gameplay attaches by name. Mixamo has no equivalent, so they are
# rebuilt on the matching Mixamo bone. Names match tools/greybox.py exactly.
SOCKETS = [
    ("sk_weapon_r", "RightHand", (0, -0.10, 0)),
    ("sk_fx_chest", "Spine2", (0, -0.08, 0)),
]


# Leaf markers the auto-rigger emits that carry no weights: the `_End` tips and
# the fourth joint of every finger. Dropping only `_End` leaves 62 bones, which
# plus two sockets is exactly the 64-bone budget and no headroom at all.
LEAF_RE = re.compile(r"(_End|Hand(Thumb|Index|Middle|Ring|Pinky)4)$")


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def action_fcurves(action):
    """Blender 4.4+ moved an action's curves into slotted layers/channelbags."""
    if hasattr(action, "fcurves"):
        return list(action.fcurves)
    out = []
    for layer in action.layers:
        for strip in layer.strips:
            for cb in getattr(strip, "channelbags", []):
                out.extend(cb.fcurves)
    return out


def bone(arm, suffix):
    """Mixamo prefixes every bone `mixamorig:`; match on the part that matters."""
    for b in arm.data.bones:
        if b.name == suffix or b.name.endswith(":" + suffix):
            return b.name
    return None


def import_fbx(path):
    """Import, returning what it added: (objects, actions)."""
    before_o = set(bpy.data.objects)
    before_a = set(bpy.data.actions)
    bpy.ops.import_scene.fbx(filepath=path, automatic_bone_orientation=True)
    return (list(set(bpy.data.objects) - before_o),
            list(set(bpy.data.actions) - before_a))


def strip_leaf_bones(arm):
    """Drop tip markers -- no weights, no children, purely Mixamo bookkeeping."""
    weighted = set()
    for child in bpy.data.objects:
        if child.type == "MESH" and child.find_armature() == arm:
            weighted |= {g.name for g in child.vertex_groups}

    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    dropped = []
    for eb in list(arm.data.edit_bones):
        if LEAF_RE.search(eb.name) and not eb.children and eb.name not in weighted:
            dropped.append(eb.name)
            arm.data.edit_bones.remove(eb)
    bpy.ops.object.mode_set(mode="OBJECT")
    return dropped


def add_sockets(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    made, missing = [], []
    for name, parent_suffix, offset in SOCKETS:
        if name in eb:
            continue
        parent = bone(arm, parent_suffix)
        if not parent or parent not in eb:
            missing.append(f"{name} (no {parent_suffix})")
            continue
        p = eb[parent]
        b = eb.new(name)
        b.head = p.head
        b.tail = p.head + Vector(offset)
        b.parent = p
        b.use_deform = False   # positions things, never deforms them
        made.append(name)
    bpy.ops.object.mode_set(mode="OBJECT")
    return made, missing


def strip_root_motion(arm, action, root_name):
    """Zero horizontal travel on the root bone, keep vertical.

    Pose location is in bone-local space, and Mixamo's hips bone points up, so
    "horizontal" is not simply channels x and z. Convert each key through the
    bone's rest matrix into armature space, flatten it there, convert back --
    which is correct whatever orientation the rig happens to use.
    """
    path = f'pose.bones["{root_name}"].location'
    curves = [fc for fc in action_fcurves(action) if fc.data_path == path]
    curves.sort(key=lambda fc: fc.array_index)
    if len(curves) != 3:
        return 0.0

    m3 = arm.data.bones[root_name].matrix_local.to_3x3()
    inv = m3.inverted()

    frames = sorted({round(kp.co.x, 5) for fc in curves for kp in fc.keyframe_points})
    moved = 0.0
    for f in frames:
        local = Vector((curves[0].evaluate(f), curves[1].evaluate(f), curves[2].evaluate(f)))
        world = m3 @ local
        moved = max(moved, math.hypot(world.x, world.y))
        world.x = world.y = 0.0           # ADR-005: horizontal belongs to the controller
        flat = inv @ world
        for i, fc in enumerate(curves):
            for kp in fc.keyframe_points:
                if round(kp.co.x, 5) == f:
                    kp.co.y = flat[i]
                    kp.handle_left.y = kp.handle_right.y = flat[i]
    for fc in curves:
        fc.update()
    return moved


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rig", required=True, help='the "with skin" Mixamo FBX')
    ap.add_argument("--clips", required=True, help="directory of <clip>.fbx files")
    ap.add_argument("--out", required=True)
    ap.add_argument("--height", type=float, default=1.8)
    ap.add_argument("--keep-root-motion", action="store_true",
                    help="leave horizontal hip travel in (against ADR-005)")
    args = ap.parse_args(argv_after_ddash())

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.context.scene.render.fps_base = 1.0

    # --- the rigged character -------------------------------------------------
    objs, _ = import_fbx(args.rig)
    arms = [o for o in objs if o.type == "ARMATURE"]
    meshes = [o for o in objs if o.type == "MESH"]
    if len(arms) != 1 or not meshes:
        sys.exit(f"--rig must contain one armature and at least one mesh "
                 f"(got {len(arms)} armatures, {len(meshes)} meshes)")
    arm = arms[0]
    arm.name = "rig"
    for a in bpy.data.actions:
        a.use_fake_user = True

    name = os.path.splitext(os.path.basename(args.out))[0]
    for m in meshes:
        m.name = name if len(meshes) == 1 else f"{name}_{m.name}"

    dropped = strip_leaf_bones(arm)
    print(f"  dropped {len(dropped)} leaf bone(s); {len(arm.data.bones)} remain")

    made, missing = add_sockets(arm)
    if made:
        print(f"  sockets: {', '.join(made)}")
    for m in missing:
        print(f"  WARNING: socket not created -- {m}")

    # --- scale ----------------------------------------------------------------
    # Mixamo returns FBX in centimetres; the importer's unit guess is not always
    # right, so normalise off the mesh the game will actually draw.
    tall = max(m.dimensions.z for m in meshes)
    if tall <= 0:
        sys.exit("imported mesh has no height")
    k = args.height / tall
    if abs(k - 1.0) > 0.001:
        bpy.ops.object.select_all(action="DESELECT")
        arm.select_set(True)
        bpy.context.view_layer.objects.active = arm
        arm.scale = (k, k, k)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        print(f"  scaled x{k:.4f} -> {args.height} m")

    root = bone(arm, "Hips")
    if not root:
        print("  WARNING: no Hips bone; root motion left alone")

    # --- the clips ------------------------------------------------------------
    kept = 0
    for path in sorted(glob.glob(os.path.join(args.clips, "*.fbx"))):
        clip = os.path.splitext(os.path.basename(path))[0].lower()
        if clip not in CLIPS:
            print(f"  skip {os.path.basename(path)}: '{clip}' is not a clip in "
                  f"rig.odin ({', '.join(CLIPS)})")
            continue

        new_objs, new_acts = import_fbx(path)
        if not new_acts:
            print(f"  skip {clip}: no animation in that FBX")
            for o in new_objs:
                bpy.data.objects.remove(o, do_unlink=True)
            continue

        act = new_acts[0]
        act.name = clip
        act.use_fake_user = True          # nothing references it until playback
        # Rebind to the rig we are keeping. The action arrived bound to the
        # animation FBX's own armature, which is about to be deleted -- and the
        # glTF exporter only exports actions it can attribute to a live object,
        # so skipping this exports a character with six actions and no clips.
        arm.animation_data_create()
        arm.animation_data.action = act
        if hasattr(arm.animation_data, "action_slot"):
            slot = act.slots[0] if act.slots else act.slots.new(id_type="OBJECT", name="rig")
            arm.animation_data.action_slot = slot
        if root and not args.keep_root_motion:
            moved = strip_root_motion(arm, act, root)
            if moved > 0.05:
                print(f"  {clip}: stripped {moved:.2f} m of root travel "
                      f"(download the In Place variant to avoid this)")
        # The animation FBX carries its own copy of the skeleton; the action is
        # all that was wanted, and a second armature would export as dead bones.
        for o in new_objs:
            bpy.data.objects.remove(o, do_unlink=True)
        for a in new_acts[1:]:
            bpy.data.actions.remove(a)
        print(f"  clip {clip}: {int(act.frame_range[1] - act.frame_range[0])} frames")
        kept += 1

    # Leave the rig on no action, so the .blend opens in its rest pose.
    if arm.animation_data:
        arm.animation_data.action = None

    have = {a.name for a in bpy.data.actions}
    for c in CLIPS:
        if c not in have:
            print(f"  MISSING clip '{c}' -- rig.odin will fall back for that state")

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=args.out, compress=True)
    print(f"  saved {args.out}")
    print(f"  {len(arm.data.bones)} bones, {kept} clip(s) -- budget is 64 bones")


if __name__ == "__main__":
    main()
