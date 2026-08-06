#!/usr/bin/env python3
"""stage_generated.py — a raw generated mesh into a BARE METAL character source.

Run through Blender, never directly:

    blender -b -P tools/stage_generated.py -- \
            --in  .asset_cache/hunyuan/<hash>.glb \
            --out art_src/models/characters/chr_hammerhand.blend \
            [--tris 34000] [--height 1.8] [--zrot 0] [--previews DIR]

Hunyuan (and anything like it) emits half a million to a million and a half
triangles with 4K maps and no rig -- correct as sculpture, unusable as an asset.
This does the mechanical half of the trip: import, weld, decimate to budget,
resample the maps, rebuild the material as a plain Principled setup, and stand
the mesh at 1.8 m with its feet on the floor and its origin between them.

What it deliberately does NOT do is rig. That is `tools/mixamo_import.py`, which
takes the .fbx this stages for upload and hands back a skinned character.

`--previews` renders four orthographic views, because the first thing anyone
needs to know about a generation is which way it faces and whether the back of
it is real geometry or mush.
"""
import argparse
import math
import os
import sys

import bpy
from mathutils import Vector


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def wipe():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # Match tools/greybox.py. Clips are authored in frames, so a scene left on
    # Blender's factory 24 exports the same keys 25% longer than the greybox
    # bodies and the whole moveset runs slow against tuning done on those.
    bpy.context.scene.render.fps = 30
    bpy.context.scene.render.fps_base = 1.0


def tri_count(obj):
    return sum(max(len(p.vertices) - 2, 0) for p in obj.data.polygons)


def import_glb(path):
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        sys.exit("no mesh in the glb")
    # The glTF importer parents meshes to an empty carrying the Y-up fix.
    # Clearing the parent drops that contribution, so re-apply the saved world
    # matrix afterwards -- otherwise the character imports lying on its back.
    world = {o: o.matrix_world.copy() for o in meshes}
    for o in meshes:
        o.parent = None
        o.matrix_world = world[o]
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    # Bake the transform into the mesh data before joining, so the node
    # rotation cannot come back as an object-level surprise later.
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    print(f"  imported: {tuple(round(d, 3) for d in obj.dimensions)} m")
    return obj


def clean(obj):
    """Weld doubles and make the normals consistent -- generated meshes rarely are."""
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0001)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def decimate(obj, target):
    before = tri_count(obj)
    if before <= target:
        return before, before
    m = obj.modifiers.new("decimate", "DECIMATE")
    m.decimate_type = "COLLAPSE"
    m.use_collapse_triangulate = True
    m.ratio = target / before
    # Apply rather than leave it stacked: export_gltf.py measures the evaluated
    # mesh either way, and an unapplied modifier keeps 500k verts in the .blend.
    bpy.ops.object.modifier_apply(modifier=m.name)
    return before, tri_count(obj)


def resize_textures(px):
    for img in bpy.data.images:
        if not img.size[0]:
            continue
        w, h = img.size
        if max(w, h) <= px:
            continue
        img.scale(px, px)
        img.file_format = "PNG"
        img.pack()
        print(f"  texture {img.name}: {w}x{h} -> {px}x{px}")


def clean_material(obj, name):
    """Strip what raylib/cgltf cannot use: the specular extension and two-sidedness."""
    for slot in obj.material_slots:
        mat = slot.material
        if not mat:
            continue
        mat.name = name
        # doubleSided in the glb is a symptom of unreliable generated normals,
        # not an art choice. Backface culling exports doubleSided: false.
        mat.use_backface_culling = True
        for node in mat.node_tree.nodes:
            if node.type != "BSDF_PRINCIPLED":
                continue
            # Blender re-emits KHR_materials_specular whenever this leaves 0.5,
            # and the importer set it from the generator's specularColorFactor.
            for key in ("Specular IOR Level", "Specular Tint"):
                if key in node.inputs:
                    inp = node.inputs[key]
                    if key == "Specular IOR Level":
                        inp.default_value = 0.5
                    elif not inp.is_linked:
                        inp.default_value = (1.0, 1.0, 1.0, 1.0)


def stand(obj, height, zrot):
    """Scale to `height`, face -Y, feet on Z=0, origin between them."""
    if zrot:
        obj.rotation_euler[2] += math.radians(zrot)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)

    cur = obj.dimensions.z
    if cur <= 0:
        sys.exit("mesh has no height")
    obj.scale = [s * (height / cur) for s in obj.scale]
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    lo = Vector((min(v.co.x for v in obj.data.vertices),
                 min(v.co.y for v in obj.data.vertices),
                 min(v.co.z for v in obj.data.vertices)))
    hi = Vector((max(v.co.x for v in obj.data.vertices),
                 max(v.co.y for v in obj.data.vertices),
                 max(v.co.z for v in obj.data.vertices)))
    offset = Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
    for v in obj.data.vertices:
        v.co += offset
    obj.location = (0, 0, 0)
    obj.data.update()


def previews(obj, outdir):
    """Four orthographic views, so somebody can actually look at the thing."""
    os.makedirs(outdir, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12
    scene.cycles.use_denoising = False
    scene.render.resolution_x = scene.render.resolution_y = 384
    scene.render.film_transparent = False

    world = bpy.data.worlds.new("preview")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 1.6
    scene.world = world

    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = max(obj.dimensions) * 1.15
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam

    mid = Vector((0, 0, obj.dimensions.z / 2))
    d = 6.0
    views = {
        "front_-Y": (Vector((0, -d, 0)), (math.pi / 2, 0, 0)),
        "right_+X": (Vector((d, 0, 0)), (math.pi / 2, 0, math.pi / 2)),
        "back_+Y": (Vector((0, d, 0)), (math.pi / 2, 0, math.pi)),
        "left_-X": (Vector((-d, 0, 0)), (math.pi / 2, 0, -math.pi / 2)),
    }
    for name, (pos, rot) in views.items():
        cam.location = mid + pos
        cam.rotation_euler = rot
        scene.render.filepath = os.path.join(outdir, f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"  preview {name}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--in", dest="src", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--tris", type=int, default=34_000)
    ap.add_argument("--tex", type=int, default=2048)
    ap.add_argument("--height", type=float, default=1.8)
    ap.add_argument("--zrot", type=float, default=0.0,
                    help="degrees about Z applied before scaling, to face -Y")
    ap.add_argument("--previews")
    args = ap.parse_args(argv_after_ddash())

    name = os.path.splitext(os.path.basename(args.out))[0]
    wipe()
    obj = import_glb(args.src)
    obj.name = name
    obj.data.name = name

    clean(obj)
    before, after = decimate(obj, args.tris)
    print(f"  tris: {before} -> {after}")
    resize_textures(args.tex)
    clean_material(obj, name)
    stand(obj, args.height, args.zrot)
    print(f"  dimensions: {tuple(round(d, 3) for d in obj.dimensions)}")

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=args.out, compress=True)
    print(f"  saved {args.out}")

    if args.previews:
        previews(obj, args.previews)


if __name__ == "__main__":
    main()
