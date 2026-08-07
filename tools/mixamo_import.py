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
from mathutils import Matrix, Quaternion, Vector

# Must match clip_name in src/anim/rig.odin. A clip not in this set has no
# Clip_Id to be looked up by, so importing it would be dead weight in the glb.
CLIPS = ("idle", "walk", "run", "jump", "roll", "drink", "attack_light_1", "stagger", "death")

FPS = 30  # tools/greybox.py uses this; see ADR-005 on the 1000/17 resample

# Sockets gameplay attaches by name. Mixamo has no equivalent, so they are
# rebuilt on the matching Mixamo bone. Names match tools/greybox.py exactly.
SOCKETS = [
    # Offsets are in Blender world axes, and the direction matters as much as the
    # position: a bone's own Y axis runs along the bone, and anything attached to
    # a socket is aligned to that axis. Pointing the weapon socket DOWN from the
    # hand is what makes a held weapon hang; pointing it forward -- which it did
    # first -- can only ever make the weapon stick straight out of the fist.
    ("sk_weapon_r", "RightHand", (0, 0, -0.12)),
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


def relink_material(meshes, blend_path):
    """Take the material from an existing character .blend, not from Mixamo.

    This runs even when the upload was textured and something came back, because
    what comes back is generally the base-colour map alone -- Mixamo drops the
    normal and metallic/roughness maps and re-encodes what it keeps. The .blend
    still holds all three at the 2048 the budget was set to. Mixamo does not
    touch UVs, so the original material maps unchanged.
    """
    if not os.path.exists(blend_path):
        return None
    # Drop whatever came back first. A textured upload returns a material with
    # the same name, and appending alongside it lands ours as "<name>.001".
    for m in meshes:
        m.data.materials.clear()
    # do_unlink, not a user-count check: the count is not refreshed straight
    # after clearing the slots, so a plain purge leaves the incoming material
    # behind and ours appends alongside it as "<name>.001".
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)
    with bpy.data.libraries.load(blend_path) as (src, dst):
        names = list(src.materials)
        dst.materials = names[:1]
    if not dst.materials or dst.materials[0] is None:
        return None
    mat = dst.materials[0]
    for m in meshes:
        m.data.materials.clear()
        m.data.materials.append(mat)
    return mat.name


def load_mesh_from_blend(path):
    """Pull the character mesh out of an existing .blend.

    For when there is no "with skin" download to hand. Every animation FBX
    carries a skeleton already fitted to the uploaded character, so the mesh and
    the rig can be brought together locally -- what is missing is Mixamo's skin
    weights, and `skin_auto` stands in for those.
    """
    with bpy.data.libraries.load(path) as (src, dst):
        dst.objects = list(src.objects)
    out = []
    for o in dst.objects:
        if o is None or o.type != "MESH":
            continue
        bpy.context.scene.collection.objects.link(o)
        o.parent = None
        for mod in list(o.modifiers):
            if mod.type == "ARMATURE":
                o.modifiers.remove(mod)
        out.append(o)
    return out


def skin_auto(meshes, arm):
    """Bone-heat automatic weights, falling back to envelopes.

    Not as good as Mixamo's own skinning -- this is the deformation that put a
    crease in the Runereader's neck and sent us to Mixamo in the first place.
    It exists so a character is playable without waiting on a download, and a
    later `--rig` that does carry skin replaces it with no other change.
    """
    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
        if hasattr(bpy.ops.object, "shade_smooth_by_angle"):
            bpy.context.view_layer.objects.active = m
            bpy.ops.object.shade_smooth_by_angle(angle=0.7)
    for m in meshes:
        m.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    try:
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
        how = "bone heat"
    except RuntimeError as e:
        print(f"  bone heat failed ({e}); falling back to envelopes")
        bpy.ops.object.parent_set(type="ARMATURE_ENVELOPE")
        how = "envelope"

    # Spread the hard seam the solve leaves where two limbs meet inside one
    # closed volume -- a robe with both legs in it is the usual offender.
    for m in meshes:
        bpy.ops.object.select_all(action="DESELECT")
        m.select_set(True)
        bpy.context.view_layer.objects.active = m
        bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
        bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.5, repeat=3)
        bpy.ops.object.mode_set(mode="OBJECT")
    return how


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


def trim_action(action, start, end):
    """Keep frames [start, end] and slide them back to 1.

    Mixamo's clips are whole performances: "Stand To Roll" spends its first 12
    frames standing and its last 17 standing back up, so the dodge is a third of
    a 2.4 s clip. Every frame is keyed, so trimming is a delete and a shift.
    """
    for fc in action_fcurves(action):
        pts = fc.keyframe_points
        for i in range(len(pts) - 1, -1, -1):
            if pts[i].co.x < start - 0.001 or pts[i].co.x > end + 0.001:
                pts.remove(pts[i])
        for kp in pts:
            for h in (kp.co, kp.handle_left, kp.handle_right):
                h.x -= start - 1
        fc.update()
    action.frame_end = end - start + 1


def retime_action(action, factor):
    """Compress the clip in time. factor > 1 plays it faster."""
    if abs(factor - 1.0) < 1e-9:
        return
    for fc in action_fcurves(action):
        for kp in fc.keyframe_points:
            for h in (kp.co, kp.handle_left, kp.handle_right):
                h.x = 1.0 + (h.x - 1.0) / factor
        fc.update()
    action.frame_end = 1.0 + (action.frame_end - 1.0) / factor


def parse_per_clip(values, cast):
    """--opt clip=value, repeatable."""
    out = {}
    for v in values or []:
        if "=" not in v:
            sys.exit(f"expected clip=value, got '{v}'")
        k, _, raw = v.partition("=")
        out[k.strip().lower()] = cast(raw.strip())
    return out


def read_recipe(out_path):
    """`<character>.clips.tsv` beside the .blend: trim / speed / pin per clip.

    The retimes are a property of the character, not of whoever last typed the
    command. Keeping them on the command line meant a plain re-import silently
    restored a 2.4 s roll and a jump that leaps above its own collision capsule.
    """
    path = os.path.splitext(out_path)[0] + ".clips.tsv"
    trims, speeds, pinned, settings = {}, {}, set(), {}
    if not os.path.exists(path):
        return trims, speeds, pinned, settings, None

    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            cols = [c.strip() for c in line.split("\t")]
            clip = cols[0].lower()
            if clip == "clip":            # header
                continue
            # `@name value` rows are whole-character settings rather than clips.
            if clip.startswith("@"):
                settings[clip[1:]] = cols[1] if len(cols) > 1 else ""
                continue
            if clip not in CLIPS:
                sys.exit(f"{path}: '{clip}' is not a clip ({', '.join(CLIPS)})")
            cols += [""] * (4 - len(cols))
            if cols[1] and cols[1] != "-":
                a, _, b = cols[1].partition("-")
                trims[clip] = (int(a), int(b))
            if cols[2] and cols[2] != "-":
                speeds[clip] = float(cols[2])
            if cols[3].lower() in ("yes", "true", "1"):
                pinned.add(clip)
    return trims, speeds, pinned, settings, path


def scale_action_locations(action, factor):
    """Rescale every location channel in an action.

    Applying scale to an armature bakes into the rest pose but leaves pose
    location values alone, so a clip imported afterwards is read at the wrong
    unit. Mixamo exports centimetres: without this, 189 native units of walk
    became 189 metres of travel.
    """
    if abs(factor - 1.0) < 1e-9:
        return
    for fc in action_fcurves(action):
        if fc.data_path == "location" or fc.data_path.endswith("].location"):
            for kp in fc.keyframe_points:
                kp.co.y *= factor
                kp.handle_left.y *= factor
                kp.handle_right.y *= factor
            fc.update()


def _curves(action, path):
    cs = sorted((fc for fc in action_fcurves(action) if fc.data_path == path),
                key=lambda fc: fc.array_index)
    return cs if len(cs) == 3 else None


def _flatten(curves, to_world, to_local):
    """Zero the horizontal part of a 3-channel location track, keep vertical."""
    frames = sorted({round(kp.co.x, 5) for fc in curves for kp in fc.keyframe_points})
    moved = 0.0
    for f in frames:
        local = Vector((curves[0].evaluate(f), curves[1].evaluate(f), curves[2].evaluate(f)))
        world = to_world(local)
        moved = max(moved, math.hypot(world.x, world.y))
        world.x = world.y = 0.0           # ADR-005: horizontal belongs to the controller
        flat = to_local(world)
        for i, fc in enumerate(curves):
            for kp in fc.keyframe_points:
                if round(kp.co.x, 5) == f:
                    kp.co.y = flat[i]
                    kp.handle_left.y = kp.handle_right.y = flat[i]
    for fc in curves:
        fc.update()
    return moved


def probe_swing_axis(arm, bone_name, outward):
    """Which local rotation axis swings this arm away from the body, and which way.

    Same reason the root motion probe exists: deriving it from the bone's rest
    matrix looks right and is not, because the importer reorients bone axes.
    Rotate a little about each axis and see which one moves the hand outward.
    `outward` is +1 for the character's left, -1 for the right.
    """
    pb = arm.pose.bones[bone_name]
    ad = arm.animation_data
    held = ad.action if ad else None
    if ad:
        ad.action = None
    saved_mode = pb.rotation_mode
    pb.rotation_mode = "XYZ"
    saved = pb.rotation_euler.copy()

    pb.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    # The elbow, not the shoulder: the shoulder barely moves when the arm swings.
    base = (arm.matrix_world @ pb.tail).x

    best, best_gain = 0, 0.0
    for i in range(3):
        for sign in (1.0, -1.0):
            e = [0.0, 0.0, 0.0]
            e[i] = math.radians(15.0) * sign
            pb.rotation_euler = e
            bpy.context.view_layer.update()
            tip = (arm.matrix_world @ pb.tail).x
            gain = (tip - base) * outward       # positive = moved outward
            if gain > best_gain:
                best, best_gain = (i, sign), gain
    pb.rotation_euler = saved
    pb.rotation_mode = saved_mode
    bpy.context.view_layer.update()
    if ad:
        ad.action = held
    return best if best_gain > 0 else None


def spread_arms(arm, action, degrees, axes):
    """Add a constant outward rotation to both upper arms, on every key.

    Mixamo's clips are authored on a slim humanoid. On a hooded, caped figure
    the arms hang inside the robe and the silhouette becomes one solid mass with
    no gap -- which reads as awkward long before anyone can say why. A few
    degrees of spread puts daylight back between arm and body.
    """
    for bone_name, (axis, sign) in axes.items():
        path = f'pose.bones["{bone_name}"].rotation_quaternion'
        curves = sorted((fc for fc in action_fcurves(action) if fc.data_path == path),
                        key=lambda fc: fc.array_index)
        if len(curves) != 4:
            continue
        vec = [0.0, 0.0, 0.0]
        vec[axis] = 1.0
        delta = Quaternion(Vector(vec), math.radians(degrees) * sign)

        frames = sorted({round(kp.co.x, 5) for fc in curves for kp in fc.keyframe_points})
        for f in frames:
            q = Quaternion((curves[0].evaluate(f), curves[1].evaluate(f),
                            curves[2].evaluate(f), curves[3].evaluate(f)))
            # Post-multiply: the delta is in the bone's own space, so it adds to
            # the pose rather than replacing the animation's orientation.
            out = q @ delta
            for i, fc in enumerate(curves):
                for kp in fc.keyframe_points:
                    if round(kp.co.x, 5) == f:
                        kp.co.y = out[i]
                        kp.handle_left.y = kp.handle_right.y = out[i]
        for fc in curves:
            fc.update()


def probe_location_axes(arm, root_name):
    """Where each of the root bone's local location axes actually points.

    Deriving this from the bone's rest matrix looks right and is not: with the
    importer's automatic bone orientation, Mixamo's hips came out with its local
    Z along world *forward*, so the matrix reasoning kept the travel and threw
    away the bob -- 190 m of slide that the report called 9.57 m of nothing.
    Posing the bone one axis at a time and measuring is unambiguous.
    """
    # The action has to come off first. With it assigned, every view_layer
    # update re-evaluates it and overwrites the pose being probed, so the
    # measurements describe the animation rather than the axes.
    ad = arm.animation_data
    held_action = ad.action if ad else None
    held_slot = getattr(ad, "action_slot", None) if ad else None
    if ad:
        ad.action = None

    # Measure in WORLD space, not armature space. The FBX importer leaves the
    # armature carrying a -90 deg X rotation, so armature-Z is world-Y: probing
    # `pb.matrix` alone calls the forward axis "up", keeps the travel and throws
    # the bob away. `up` in ADR-005 means up in the level.
    pb = arm.pose.bones[root_name]
    saved = pb.location.copy()
    pb.location = (0, 0, 0)
    bpy.context.view_layer.update()
    base = (arm.matrix_world @ pb.matrix).translation.copy()

    dirs = []
    for i in range(3):
        v = [0.0, 0.0, 0.0]
        v[i] = 1.0
        pb.location = v
        bpy.context.view_layer.update()
        dirs.append((arm.matrix_world @ pb.matrix).translation - base)

    pb.location = saved
    bpy.context.view_layer.update()

    if ad:
        ad.action = held_action
        if held_action is not None and held_slot is not None and hasattr(ad, "action_slot"):
            ad.action_slot = held_slot
    return dirs


def pin_root(action, root_name):
    """Zero the root's translation outright, vertical included.

    ADR-005 lets a clip lift the root because a tumble has to leave the floor.
    A jump is the opposite case: the controller applies JUMP_SPEED and gravity,
    so the character is already rising. Keeping the clip's own leap on top would
    draw it well above the capsule that actually collides with the level.
    """
    moved = 0.0
    for path in ("location", f'pose.bones["{root_name}"].location'):
        curves = _curves(action, path)
        if not curves:
            continue
        for fc in curves:
            for kp in fc.keyframe_points:
                moved = max(moved, abs(kp.co.y))
                kp.co.y = 0.0
                kp.handle_left.y = kp.handle_right.y = 0.0
            fc.update()
    return moved


def strip_root_motion(arm, action, root_name):
    """Zero the root's horizontal travel, keep its vertical.

    ADR-005: the controller owns every metre the character travels, but a clip
    may still lift the root -- a tumble has to leave the floor. So the axis that
    moves the bone vertically is left completely alone and the other two are
    flattened.

    Mixamo can put travel on the armature object's own location track as well as
    the bone's, and an action may carry both.
    """
    moved = 0.0

    obj = _curves(action, "location")
    if obj:
        moved = max(moved, _flatten(obj, lambda v: v, lambda v: v))

    curves = _curves(action, f'pose.bones["{root_name}"].location')
    if not curves:
        return moved

    # Columns are where each local axis actually pushes the bone in world space.
    # Keeping the "most vertical" axis wholesale is not enough -- no local axis
    # is purely vertical, so that leaves its horizontal share behind (4.2 m of
    # sideways slide, measured). Solve for the local values that produce exactly
    # the original vertical and no horizontal at all.
    dirs = probe_location_axes(arm, root_name)
    basis = Matrix(((dirs[0].x, dirs[1].x, dirs[2].x),
                    (dirs[0].y, dirs[1].y, dirs[2].y),
                    (dirs[0].z, dirs[1].z, dirs[2].z)))
    if abs(basis.determinant()) < 1e-9:
        print(f"  WARNING: root '{root_name}' has a degenerate location basis; "
              f"leaving {action.name} alone")
        return moved
    inv = basis.inverted()

    frames = sorted({round(kp.co.x, 5) for fc in curves for kp in fc.keyframe_points})
    offsets = {}
    for f in frames:
        o = Vector((0.0, 0.0, 0.0))
        for i in range(3):
            o += dirs[i] * curves[i].evaluate(f)
        offsets[f] = o
        moved = max(moved, math.hypot(o.x, o.y))

    # Vertical gets its *drift* removed, not its motion. A root bone is rarely
    # perfectly upright -- Mixamo's hips is tilted a couple of degrees -- so a
    # long forward travel leaks a few percent into world Z, and keeping that
    # verbatim turned 190 m of walk into a 9 m pogo. Removing the first-to-last
    # ramp deletes exactly that leak while leaving an arc that starts and ends
    # on the floor untouched, which is what the roll's lift is.
    span = frames[-1] - frames[0]
    rise = offsets[frames[-1]].z - offsets[frames[0]].z

    for f in frames:
        t = (f - frames[0]) / span if span else 0.0
        keep_z = offsets[f].z - rise * t
        flat = inv @ Vector((0.0, 0.0, keep_z))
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
    ap.add_argument("--rig", required=True,
                    help='the "with skin" Mixamo FBX; may be skinless if '
                         "--mesh-from supplies the mesh")
    ap.add_argument("--mesh-from", dest="mesh_from", metavar="BLEND",
                    help="take the mesh from this .blend and skin it with "
                         "automatic weights, for when no with-skin download "
                         "exists yet")
    ap.add_argument("--clips", required=True, help="directory of <clip>.fbx files")
    ap.add_argument("--out", required=True)
    ap.add_argument("--height", type=float, default=1.8)
    ap.add_argument("--keep-root-motion", action="store_true",
                    help="leave horizontal hip travel in (against ADR-005)")
    ap.add_argument("--material-from", dest="material_from",
                    help="take the material from this .blend "
                         "(default: the --out file, if it already exists)")
    ap.add_argument("--keep-mixamo-material", action="store_true",
                    help="use whatever Mixamo returned instead of the .blend's")
    ap.add_argument("--trim", action="append", metavar="CLIP=START-END",
                    help="keep only these frames, e.g. --trim roll=13-55")
    ap.add_argument("--speed", action="append", metavar="CLIP=FACTOR",
                    help="play a clip faster, e.g. --speed roll=1.7")
    ap.add_argument("--arm-spread", dest="arm_spread", type=float, default=None,
                    metavar="DEG",
                    help="rotate both upper arms outward by this much on every "
                         "clip, so a bulky silhouette keeps a gap between arm "
                         "and body")
    ap.add_argument("--pin-root", action="append", metavar="CLIP", default=[],
                    help="zero the root's translation entirely, vertical too -- "
                         "for clips whose motion the controller already applies, "
                         "e.g. --pin-root jump")
    args = ap.parse_args(argv_after_ddash())

    # Read the material source before anything overwrites it: re-importing on
    # top of an existing character is the normal case, and that file is where
    # the material lives.
    mat_src = args.material_from or args.out

    def frame_range(raw):
        a, _, b = raw.partition("-")
        return int(a), int(b)

    # The recipe file is the default; explicit flags win, so a one-off
    # experiment does not mean editing the character's table first.
    trims, speeds, pinned, settings, recipe = read_recipe(args.out)
    if recipe:
        print(f"  recipe {os.path.basename(recipe)}: "
              f"{len(trims)} trim(s), {len(speeds)} retime(s), {len(pinned)} pinned")
    trims.update(parse_per_clip(args.trim, frame_range))
    speeds.update(parse_per_clip(args.speed, float))
    pinned |= {c.strip().lower() for c in args.pin_root}

    arm_spread = args.arm_spread
    if arm_spread is None and settings.get("arm_spread"):
        arm_spread = float(settings["arm_spread"])
    arm_spread = arm_spread or 0.0
    for k in list(trims) + list(speeds) + list(pinned):
        if k not in CLIPS:
            sys.exit(f"--trim/--speed names '{k}', which is not a clip "
                     f"({', '.join(CLIPS)})")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.context.scene.render.fps_base = 1.0

    # --- the rigged character -------------------------------------------------
    objs, rig_acts = import_fbx(args.rig)
    arms = [o for o in objs if o.type == "ARMATURE"]
    meshes = [o for o in objs if o.type == "MESH"]
    if len(arms) != 1:
        sys.exit(f"--rig must contain exactly one armature (got {len(arms)})")
    arm = arms[0]
    arm.name = "rig"

    # A skinless --rig is fine as long as the mesh comes from somewhere. Weights
    # are generated after the transform is flattened, further down.
    skin_locally = False
    if not meshes:
        src = args.mesh_from or args.out
        if not os.path.exists(src):
            sys.exit(f"--rig has no mesh and no mesh source to fall back on "
                     f"(looked for {src}); pass --mesh-from, or download the "
                     f"character With Skin")
        meshes = load_mesh_from_blend(src)
        if not meshes:
            sys.exit(f"no mesh in {src}")
        skin_locally = True
        print(f"  mesh from {os.path.basename(src)} ({len(meshes)}); "
              f"weights will be generated locally")

    # Clips come from --clips and nowhere else. A "with skin" download of an
    # animation works fine as --rig, but it carries that animation too, and
    # keeping it exports an extra unnamed clip nothing can look up.
    for a in rig_acts:
        bpy.data.actions.remove(a)

    name = os.path.splitext(os.path.basename(args.out))[0]
    for m in meshes:
        m.name = name if len(meshes) == 1 else f"{name}_{m.name}"

    bare = all(len(m.data.materials) == 0 or m.data.materials[0] is None for m in meshes)
    if args.keep_mixamo_material:
        print("  keeping the material Mixamo returned (normal/ORM maps may be gone)")
    else:
        got = relink_material(meshes, mat_src)
        if got:
            print(f"  material '{got}' relinked from {mat_src}")
        elif bare:
            print(f"  WARNING: mesh has no material and none found in {mat_src}")
        else:
            print(f"  note: no material in {mat_src}; keeping Mixamo's")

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

    # The scale has to be *applied*: raylib does not honour a scaled armature
    # node the way Blender's own evaluation does, and leaving it on the object
    # exports a character that renders a hundred times too big -- correct in
    # Blender, a black wall filling the screen in game.
    #
    # Multiply, never assign: the FBX importer routinely lands the armature on a
    # non-unit scale (Mixamo exports in centimetres), and overwriting that with
    # the correction factor resizes by whatever the importer already applied.
    #
    # `unit_scale` is what one unit of pose location is worth once the rest pose
    # has been baked, and every clip imported later is multiplied by it.
    unit_scale = arm.scale.x * k
    arm.scale = tuple(s * k for s in arm.scale)

    # Flatten the object transform to identity, mesh included. The FBX importer
    # leaves the armature rotated -90 deg about X, and greybox characters -- the
    # ones that work -- have an identity armature. Exporting with that rotation
    # still on the object produces a glb that Blender reads correctly and the
    # game does not: raylib's own skinning drew the character flat on the floor,
    # and ours drew it standing with one arm stretched across the level.
    #
    # Clearing the parent drops the armature's contribution, so world matrices
    # are restored afterwards -- the same trap as the glTF import.
    world = {o: o.matrix_world.copy() for o in [arm] + meshes}
    for m in meshes:
        m.parent = None
        m.matrix_world = world[m]

    bpy.ops.object.select_all(action="DESELECT")
    for o in [arm] + meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    for m in meshes:
        m.parent = arm
        m.matrix_parent_inverse = arm.matrix_world.inverted()
    print(f"  scaled x{k:.4f} -> {args.height} m (clip unit = {unit_scale:.5f} m)")

    # After the flatten, so the solve runs with mesh and rig in the same space.
    if skin_locally:
        how = skin_auto(meshes, arm)
        groups = {g.name for m in meshes for g in m.vertex_groups}
        missing = [b.name for b in arm.data.bones if b.use_deform and b.name not in groups]
        print(f"  skinned by {how}: {len(groups)} deform group(s)")
        if missing:
            print(f"  note: no weights landed on {', '.join(missing[:6])}")

    # Probed once on the finished rig, then reused for every clip.
    spread_axes = {}
    if arm_spread:
        for side, outward in (("LeftArm", 1.0), ("RightArm", -1.0)):
            bname = bone(arm, side)
            if not bname:
                print(f"  WARNING: no {side} bone; arm spread skipped for it")
                continue
            found = probe_swing_axis(arm, bname, outward)
            if found:
                spread_axes[bname] = found
            else:
                print(f"  WARNING: could not find an outward axis for {side}")
        if spread_axes:
            print(f"  arm spread: {arm_spread:g} deg on {len(spread_axes)} arm(s)")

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
        # Into the same units the baked rest pose is now in, before anything
        # measures or edits the motion.
        scale_action_locations(act, unit_scale)

        # Trim before stripping root motion: the travel being removed should be
        # the travel inside the kept frames, not the whole performance's.
        if clip in trims:
            a, b = trims[clip]
            trim_action(act, a, b)
            print(f"  {clip}: trimmed to frames {a}-{b}")
        if clip in speeds:
            retime_action(act, speeds[clip])
            print(f"  {clip}: retimed x{speeds[clip]}")
        if spread_axes:
            spread_arms(arm, act, arm_spread, spread_axes)
        # Rebind to the rig we are keeping. The action arrived bound to the
        # animation FBX's own armature, which is about to be deleted -- and the
        # glTF exporter only exports actions it can attribute to a live object,
        # so skipping this exports a character with six actions and no clips.
        arm.animation_data_create()
        arm.animation_data.action = act
        if hasattr(arm.animation_data, "action_slot"):
            slot = act.slots[0] if act.slots else act.slots.new(id_type="OBJECT", name="rig")
            arm.animation_data.action_slot = slot
        if root and clip in pinned:
            moved = pin_root(act, root)
            print(f"  {clip}: root pinned (removed {moved:.2f} of translation, "
                  f"vertical included)")
        elif root and not args.keep_root_motion:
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
