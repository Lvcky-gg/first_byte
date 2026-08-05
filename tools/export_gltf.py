#!/usr/bin/env python3
"""export_gltf.py — Blender background exporter for BARE METAL.

Run through Blender, never directly:

    blender -b art_src/models/characters/chr_grafted_cantor.blend \
            -P tools/export_gltf.py -- --out assets/models/chr_grafted_cantor.glb

Exports one .blend to one .glb with settings fixed for raylib + cgltf, then
checks the asset against the budgets in art_src/README.md. Exit code 1 on a
budget violation so asset_build.sh fails loudly rather than shipping a
40k-triangle "prop".

The Blender glTF operator renames arguments between releases, so every setting
is filtered against the operator's actual properties before the call. An unknown
name is reported, not fatal — the export still runs with the rest.
"""
import argparse
import os
import sys

import bpy

# tris, texture px, bones. Keyed by filename prefix; the tightest matching
# override in BUDGET_OVERRIDES wins. Mirrors art_src/README.md — change both.
BUDGETS = {
    "chr_": (40_000, 2048, 64),
    "wpn_": (6_000, 1024, 0),
    "prp_": (5_000, 1024, 0),
    "env_": (3_000, 1024, 0),
}
DEFAULT_BUDGET = (10_000, 1024, 64)

# Bosses and the player get the top of the character budget; ordinary enemies
# are held to a third of it, because you fight twenty of them and one of it.
BUDGET_OVERRIDES = {
    "chr_player": (35_000, 2048, 64),
}
TRASH_ENEMY_TRIS = 15_000


def budget_for(name):
    for prefix, b in BUDGET_OVERRIDES.items():
        if name.startswith(prefix):
            return b
    for prefix, b in BUDGETS.items():
        if name.startswith(prefix):
            return b
    return DEFAULT_BUDGET


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def export(path):
    op = bpy.ops.export_scene.gltf
    wanted = {
        "filepath": path,
        "export_format": "GLB",
        "export_yup": True,          # Blender is Z-up, raylib/glTF are Y-up
        "export_apply": True,        # bake modifiers; the game has no modifier stack
        "export_animations": True,
        "export_skins": True,
        "export_morph": False,       # no blend shapes in the slice
        "export_cameras": False,     # cameras and lights are engine-side, not art
        "export_lights": False,
        "export_extras": False,
        "export_materials": "EXPORT",
        "export_image_format": "AUTO",
        "use_visible": True,         # hidden = work-in-progress, not shipped
        "export_force_sampling": True,   # sampled anim survives constraints/IK rigs
        "export_optimize_animation_size": True,
    }
    supported = set(op.get_rna_type().properties.keys())
    kwargs = {k: v for k, v in wanted.items() if k in supported}
    for k in wanted.keys() - supported:
        print(f"  note: this Blender ignores glTF option '{k}'")
    op(**kwargs)


def measure():
    """Triangles, max texture dimension, and max bone count in the scene."""
    tris = 0
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or not obj.visible_get():
            continue
        # Evaluate so modifiers count -- export_apply bakes them, so ignoring
        # them here would let a subdivision surface sail past the budget.
        mesh = obj.evaluated_get(depsgraph).to_mesh()
        tris += sum(max(len(p.vertices) - 2, 0) for p in mesh.polygons)
        obj.evaluated_get(depsgraph).to_mesh_clear()

    tex = max((max(img.size) for img in bpy.data.images if img.size[0]), default=0)
    bones = max((len(a.bones) for a in bpy.data.armatures), default=0)
    return tris, tex, bones


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--enemy", action="store_true",
                    help="hold this character to the trash-enemy triangle budget")
    args = ap.parse_args(argv_after_ddash())

    name = os.path.splitext(os.path.basename(args.out))[0]
    max_tris, max_tex, max_bones = budget_for(name)
    if args.enemy:
        max_tris = TRASH_ENEMY_TRIS

    # Measure before exporting: an over-budget asset must not leave a .glb on
    # disk, or the next build sees a fresh output and skips the failing source.
    tris, tex, bones = measure()
    anims = len(bpy.data.actions)
    print(f"  {name}: {tris} tris, {tex}px max texture, {bones} bones, {anims} actions")

    errs = []
    if tris > max_tris:
        errs.append(f"{tris} tris over budget {max_tris}")
    if tex > max_tex:
        errs.append(f"{tex}px texture over budget {max_tex}px")
    if max_bones and bones > max_bones:
        errs.append(f"{bones} bones over budget {max_bones}")
    if not max_bones and bones:
        errs.append(f"{bones} bones on a static asset -- wrong category prefix?")

    if errs:
        for e in errs:
            print(f"  BUDGET: {e}", file=sys.stderr)
        sys.exit(1)

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    export(args.out)


if __name__ == "__main__":
    main()
