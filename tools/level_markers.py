"""level_markers.py — placing level markers without typing custom properties.

    In Blender: Scripting workspace -> Open -> this file -> Run Script.
    A "Level" tab appears in the 3D viewport sidebar (press N).

Markers are Empties carrying custom properties, which tools/level_build.py
exports to assets/levels/<zone>.json. Adding them by hand means four clicks per
field and remembering the exact spelling of an enum value; this is the same
thing with buttons and a dropdown.

The dropdowns are built from the REAL Odin enums, read out of src/ at register
time. So the list can only ever offer ids that exist, which is the same
guarantee level_build.py enforces at build time -- except you find out while
placing rather than while building.

Re-run the script any time to pick up new items or models.
"""
import os
import re

import bpy

ROOT = "/home/lvcky/first_byte"


def enum_values(path, enum_name):
    src = open(os.path.join(ROOT, path), encoding="utf-8").read()
    m = re.search(rf"{enum_name} :: enum \w* ?\{{(.*?)\n\}}", src, re.S)
    if not m:
        return []
    out = []
    for line in m.group(1).splitlines():
        line = line.split("//")[0].strip().rstrip(",")
        if not line:
            continue
        name = line.split("=")[0].strip()
        if name and name != "None":
            out.append(name)
    return out


def items_enum(_self, _ctx):
    return [(v, v.replace("_", " "), "") for v in enum_values("src/app/items.odin", "Item_Id")]


def models_enum(_self, _ctx):
    vals = enum_values("src/assets/catalog.odin", "Model_Id")
    # Only props are placeable as scenery; the rest are characters and weapons.
    props = [v for v in vals if v.startswith(("Prp_", "Env_"))] or vals
    return [(v, v.replace("_", " "), "") for v in props]


def spawn_empty(context, name, kind, **props):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "PLAIN_AXES"
    e.empty_display_size = 0.4
    e.location = context.scene.cursor.location
    context.scene.collection.objects.link(e)
    e["kind"] = kind
    for k, v in props.items():
        e[k] = v
    for o in context.selected_objects:
        o.select_set(False)
    e.select_set(True)
    context.view_layer.objects.active = e
    return e


class LEVEL_OT_add_player_start(bpy.types.Operator):
    bl_idname = "level.add_player_start"
    bl_label = "Player Start"
    bl_description = "Where the player appears. Rotate it to set which way they face"

    def execute(self, context):
        # Only one makes sense; replace any existing rather than quietly adding
        # a second that the exporter would pick between arbitrarily.
        for o in list(context.scene.objects):
            if o.type == "EMPTY" and o.get("kind") == "player_start":
                bpy.data.objects.remove(o, do_unlink=True)
        spawn_empty(context, "player_start", "player_start")
        return {"FINISHED"}


class LEVEL_OT_add_beacon(bpy.types.Operator):
    bl_idname = "level.add_beacon"
    bl_label = "Beacon (Forge)"
    bl_description = "A Forge: rest here to heal, refill, respawn enemies and level up"

    def execute(self, context):
        spawn_empty(context, "beacon_forge", "beacon")
        return {"FINISHED"}


class LEVEL_OT_add_pickup(bpy.types.Operator):
    bl_idname = "level.add_pickup"
    bl_label = "Pickup"
    bl_description = "Something lying on the ground to be picked up"

    def execute(self, context):
        s = context.scene
        spawn_empty(context, f"pickup_{s.level_item.lower()}", "pickup",
                    id=s.level_item, count=s.level_count)
        return {"FINISHED"}


class LEVEL_OT_add_spawn(bpy.types.Operator):
    bl_idname = "level.add_spawn"
    bl_label = "Enemy"
    bl_description = "Where a trash enemy stands and waits"

    def execute(self, context):
        spawn_empty(context, "spawn_thrall", "spawn")
        return {"FINISHED"}


class LEVEL_OT_add_prop(bpy.types.Operator):
    bl_idname = "level.add_prop"
    bl_label = "Prop"
    bl_description = "A piece of set dressing. Rotate it to set its facing"

    def execute(self, context):
        s = context.scene
        spawn_empty(context, f"prop_{s.level_model.lower()}", "prop", id=s.level_model)
        return {"FINISHED"}


class LEVEL_OT_add_light(bpy.types.Operator):
    bl_idname = "level.add_light"
    bl_label = "Light on Prop"
    bl_description = "A flame on the selected prop. Select the prop first, then drag this onto it"

    def execute(self, context):
        parent = context.active_object
        if parent is None or parent.get("kind") != "prop":
            self.report({"ERROR"}, "Select a prop marker first")
            return {"CANCELLED"}
        s = context.scene
        e = spawn_empty(context, "light_flame", "light",
                        colour=[int(c * 255) for c in s.level_light_colour],
                        size=s.level_light_size)
        # Parent with an identity inverse and a local offset. Reading the
        # parent's matrix_world here would be stale if it was only just added,
        # which is how a light ends up nowhere near the thing it belongs to.
        local = e.location - parent.matrix_world.translation
        e.parent = parent
        e.matrix_parent_inverse.identity()
        e.location = local
        return {"FINISHED"}


class LEVEL_PT_panel(bpy.types.Panel):
    bl_label = "Level Markers"
    bl_idname = "LEVEL_PT_panel"
    bl_space_type = "VIEW_3D"
    bl_region_type = "UI"
    bl_category = "Level"

    def draw(self, context):
        lay = self.layout
        s = context.scene

        zone = s.get("zone")
        box = lay.box()
        box.label(text=f"zone: {zone}" if zone else "zone: NOT SET", icon="WORLD")
        if not zone:
            box.label(text="Set a `zone` Scene property", icon="ERROR")

        lay.label(text="Markers appear at the 3D cursor")
        lay.operator("level.add_player_start", icon="OUTLINER_OB_ARMATURE")
        lay.operator("level.add_beacon", icon="LIGHT_AREA")

        col = lay.column(align=True)
        col.prop(s, "level_item", text="")
        col.prop(s, "level_count")
        col.operator("level.add_pickup", icon="PACKAGE")

        lay.operator("level.add_spawn", icon="GHOST_ENABLED")

        col = lay.column(align=True)
        col.prop(s, "level_model", text="")
        col.operator("level.add_prop", icon="MESH_CUBE")

        col = lay.column(align=True)
        col.prop(s, "level_light_colour", text="")
        col.prop(s, "level_light_size")
        col.operator("level.add_light", icon="LIGHT_POINT")


CLASSES = (
    LEVEL_OT_add_player_start,
    LEVEL_OT_add_beacon,
    LEVEL_OT_add_pickup,
    LEVEL_OT_add_spawn,
    LEVEL_OT_add_prop,
    LEVEL_OT_add_light,
    LEVEL_PT_panel,
)


def register():
    for c in CLASSES:
        bpy.utils.register_class(c)
    S = bpy.types.Scene
    S.level_item = bpy.props.EnumProperty(name="Item", items=items_enum)
    S.level_count = bpy.props.IntProperty(name="Count", default=1, min=1, max=99)
    S.level_model = bpy.props.EnumProperty(name="Model", items=models_enum)
    S.level_light_colour = bpy.props.FloatVectorProperty(
        name="Colour", subtype="COLOR", size=3, min=0, max=1, default=(1.0, 0.69, 0.36))
    S.level_light_size = bpy.props.FloatProperty(name="Size", default=0.34, min=0.01, max=5)


def unregister():
    for c in reversed(CLASSES):
        bpy.utils.unregister_class(c)


if __name__ == "__main__":
    # Re-runnable: running it twice from the Text Editor is the normal way to
    # pick up a newly added item, and a duplicate registration is an error.
    try:
        unregister()
    except Exception:
        pass
    register()
    print("  Level Markers registered -- 3D viewport sidebar (N) -> Level")
