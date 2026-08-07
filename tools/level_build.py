#!/usr/bin/env python3
"""level_build.py — a zone's .blend into the data the game places things from.

Run through Blender, never directly:

    blender -b art_src/models/environment/env_cathedral_arena.blend \
            -P tools/level_build.py -- --out assets/levels/bridge.json

The geometry half of a zone already works: export_gltf.py turns the .blend into
a .glb, and phys.world_add_model derives collision from the mesh that is drawn.
What was missing was everything that is not geometry -- where the player starts,
what is lying around, what is waiting for them -- which lived as hand-typed
coordinates in three Odin tables.

This is the other half. Markers are **Empties** carrying custom properties:

    kind        player_start | beacon | pickup | spawn | prop | light
    id          the Odin enum value, e.g. Csm_Kindling, Prp_Anvil
    count       pickups only, defaults to 1

Empties rather than a naming convention, because names get renamed and Blender
appends .001 the moment anything is duplicated. A `light` empty parented to a
`prop` empty becomes that prop's light, positioned relative to it -- which is
how you place a candle flame: drag it onto the candle.

COORDINATES. Blender is Z-up, the game is Y-up, and the conversion is
(x, z, -y). This is the single thing most likely to be wrong, and wrong here
looks entirely plausible -- a marker lands somewhere reasonable, just not where
it was put. tools/level_check.py asserts the round trip rather than trusting it.
"""
import argparse
import json
import math
import os
import re
import sys

import bpy

ROOT = "/home/lvcky/first_byte"

KINDS = ("player_start", "beacon", "pickup", "spawn", "prop", "light")


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def to_game(v):
    """Blender (x, y, z) -> game (x, z, -y). Y-up, and -y because glTF's forward
    is the opposite of Blender's."""
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


def to_game_yaw(obj):
    """Blender's rotation about Z becomes the game's yaw about Y.

    Negated for the same handedness reason the position is: turning an object
    left in Blender has to turn it left in the game.
    """
    return round(-math.degrees(obj.rotation_euler.z), 2)


def enum_values(path, enum_name):
    """The values of an Odin enum, so a typo in Blender fails here and not by
    quietly dropping a pickup a player was supposed to find."""
    src = open(os.path.join(ROOT, path), encoding="utf-8").read()
    m = re.search(rf"{enum_name} :: enum \w* ?\{{(.*?)\n\}}", src, re.S)
    if not m:
        sys.exit(f"level_build: could not find {enum_name} in {path}")
    out = []
    for line in m.group(1).splitlines():
        line = line.split("//")[0].strip().rstrip(",")
        if not line or line.startswith("//"):
            continue
        out.append(line.split("=")[0].strip())
    return [v for v in out if v]


def marker_kind(obj):
    k = obj.get("kind")
    return str(k).strip().lower() if k is not None else None


def collect(scene):
    empties = [o for o in scene.objects if o.type == "EMPTY" and marker_kind(o)]
    for o in empties:
        if marker_kind(o) not in KINDS:
            sys.exit(f"level_build: '{o.name}' has kind='{o.get('kind')}', "
                     f"which is not one of {', '.join(KINDS)}")
    return empties


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--zone", help="zone slug; defaults to the scene's `zone` property")
    args = ap.parse_args(argv_after_ddash())

    scene = bpy.context.scene
    zone = args.zone or scene.get("zone")
    if not zone:
        sys.exit("level_build: no zone. Set a `zone` custom property on the Scene, "
                 "or pass --zone")

    items = enum_values("src/app/items.odin", "Item_Id")
    models = enum_values("src/assets/catalog.odin", "Model_Id")

    empties = collect(scene)
    data = {"zone": str(zone), "beacons": [], "pickups": [], "spawns": [], "props": []}

    # Lights are placed relative to the prop they hang on, so they are resolved
    # while walking the props rather than as markers in their own right.
    lights = {}
    for o in empties:
        if marker_kind(o) == "light" and o.parent is not None:
            lights.setdefault(o.parent.name, o)

    for o in empties:
        kind = marker_kind(o)
        world = o.matrix_world.translation

        if kind == "player_start":
            data["player_start"] = {"pos": to_game(world), "yaw": to_game_yaw(o)}

        elif kind == "pickup":
            ident = str(o.get("id", "")).strip()
            if ident not in items:
                sys.exit(f"level_build: '{o.name}' has id='{ident}', which is not "
                         f"an Item_Id. Check src/app/items.odin.")
            data["pickups"].append({
                "id": ident,
                "count": int(o.get("count", 1)),
                "pos": to_game(world),
            })

        elif kind == "beacon":
            # A Forge. Resting at one is the checkpoint, so its facing matters:
            # the player stands up looking that way.
            data["beacons"].append({"pos": to_game(world), "yaw": to_game_yaw(o)})

        elif kind == "spawn":
            data["spawns"].append({"pos": to_game(world), "yaw": to_game_yaw(o)})

        elif kind == "prop":
            ident = str(o.get("id", "")).strip()
            if ident not in models:
                sys.exit(f"level_build: '{o.name}' has id='{ident}', which is not "
                         f"a Model_Id. Check src/assets/catalog.odin.")
            entry = {"id": ident, "pos": to_game(world), "yaw": to_game_yaw(o)}
            if lamp := lights.get(o.name):
                # In the PROP's own space, not a world-space delta: props_draw
                # rotates this by the prop's yaw, so handing it an already-
                # rotated offset applies the rotation twice. Going through the
                # parent's inverse is right whatever the parenting looks like.
                local = (o.matrix_world.inverted() @ lamp.matrix_world).translation
                entry["light"] = {
                    "at": to_game(local),
                    "colour": [int(c) for c in lamp.get("colour", [255, 176, 92])],
                    "size": round(float(lamp.get("size", 0.3)), 3),
                }
            data["props"].append(entry)

    if "player_start" not in data:
        print("  note: no player_start marker; the zone will use the default spawn")

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(data, f, indent="\t")
        f.write("\n")

    print(f"  {zone}: {len(data['beacons'])} beacon(s), {len(data['pickups'])} pickup(s), "
          f"{len(data['spawns'])} spawn(s), {len(data['props'])} prop(s) "
          f"-> {os.path.relpath(args.out, ROOT)}")


if __name__ == "__main__":
    main()
