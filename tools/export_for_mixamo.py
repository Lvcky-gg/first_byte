"""Export just the mesh from a character .blend, for uploading to Mixamo.

    blender -b -P export_for_mixamo.py -- --blend <in.blend> --out <upload.fbx>

Geometry only: no armature, no materials, no textures. The auto-rigger needs
nothing but the shape, embedded media is the most common reason its uploader
rejects a Blender FBX, and the material is better re-linked from our own .blend
afterwards than round-tripped through Mixamo's re-encoding.

Writes an .obj beside the .fbx as a fallback -- Mixamo accepts both, and the
one it likes is not always predictable.
"""
import argparse
import os
import sys

import bpy


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--textured", action="store_true",
                    help="embed the textures, for a readable preview on Mixamo")
    args = ap.parse_args(argv_after_ddash())

    bpy.ops.wm.open_mainfile(filepath=args.blend)

    # Drop the armature and its modifier: the auto-rigger wants a bare mesh in
    # its rest pose, and a rig it did not make only confuses it.
    for o in list(bpy.context.scene.objects):
        if o.type == "ARMATURE":
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for m in meshes:
        for mod in list(m.modifiers):
            if mod.type == "ARMATURE":
                m.modifiers.remove(mod)
        m.parent = None

    if not args.textured:
        # Materials only carry the textures into the file; the auto-rigger reads
        # geometry alone, and the material is relinked from the .blend later.
        for m in meshes:
            m.data.materials.clear()

    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    bpy.ops.export_scene.fbx(
        filepath=args.out,
        use_selection=True,
        object_types={"MESH"},
        path_mode="COPY" if args.textured else "STRIP",
        embed_textures=args.textured,
        mesh_smooth_type="FACE",
        add_leaf_bones=False,
    )
    if not args.textured:
        obj_out = os.path.splitext(args.out)[0] + ".obj"
        bpy.ops.wm.obj_export(
            filepath=obj_out,
            export_selected_objects=True,
            export_materials=False,
            apply_modifiers=True,
        )
        print(f"  fallback  {obj_out}  {os.path.getsize(obj_out) / 1e6:.1f} MB")
    tris = sum(len(m.data.loop_triangles) or
               sum(max(len(p.vertices) - 2, 0) for p in m.data.polygons) for m in meshes)
    print(f"  exported {len(meshes)} mesh(es), ~{tris} tris -> {args.out}")
    print(f"  size {os.path.getsize(args.out) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
