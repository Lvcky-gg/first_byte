package states

import "../app"
import "../assets"
import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import rl "vendor:raylib"

// Where everything in a zone stands, authored in Blender.
//
// This used to be three hand-typed tables of world coordinates in `pickups`,
// `spawns` and `props`, plus a hardcoded SPAWN constant -- numbers guessed at
// and then nudged by rebuilding. Now the zone's .blend carries Empties with
// custom properties, tools/level_build.py exports them, and this reads the
// result. Moving a pickup is dragging a pickup.
//
// Runtime JSON rather than generated Odin, unlike the asset catalog. The
// catalog is a fixed set that a typo should break the build over; a level is
// re-placed constantly and wants hot-reload, which is the same call cutscenes
// made. The ids inside are still validated at build time -- level_build.py
// checks every one against the real Odin enums and refuses to write a file
// naming an item that does not exist.

Level_Pickup :: struct {
	id:    string,
	count: int,
	pos:   [3]f32,
}

Level_Spawn :: struct {
	pos: [3]f32,
	yaw: f32, // degrees
}

Level_Light :: struct {
	at:     [3]f32, // in the prop's own space; drawing rotates it by the prop's yaw
	colour: [3]int,
	size:   f32,
}

Level_Prop :: struct {
	id:    string,
	pos:   [3]f32,
	yaw:   f32, // degrees
	light: Level_Light,
}

Level_Start :: struct {
	pos: [3]f32,
	yaw: f32, // degrees
}

Level_Data :: struct {
	zone:         string,
	player_start: Level_Start,
	// Forges. One per zone in the slice, but a list because a longer zone gets
	// more than one and nothing here has to change when it does.
	beacons:      []Level_Spawn,
	pickups:      []Level_Pickup,
	spawns:       []Level_Spawn,
	props:        []Level_Prop,
	loaded:       bool,
}

// Slugs must match the zone names the pipeline uses -- see the asset-pipeline
// notes. A zone with no file simply has nothing placed in it, which is the
// right answer for every zone that has not been blocked out yet.
@(private = "file")
zone_slug := [app.State_Id]string {
	.Bridge       = "bridge",
	.Cathedral    = "cathedral",
	.Wilds        = "wilds",
	.Forge_Heart  = "forge_heart",
	.Silent_Catch = "silent_catch",
	.Leak         = "leak",
	.Well         = "well",
	.First_Byte   = "first_byte",
	.None         = "",
	.Splash       = "",
	.Main_Menu    = "",
	.Inventory    = "",
	.Forge        = "",
	.Options      = "",
	.Pause        = "",
	.Save_Slots   = "",
	.Class_Select = "",
	.Creation     = "",
	.Cutscene     = "",
}

level_data_load :: proc(ld: ^Level_Data, zone: app.State_Id) {
	ld^ = {}
	slug := zone_slug[zone]
	if slug == "" do return

	rel := fmt.ctprintf("levels/%s.json", slug)
	path, ok := assets.resolve(rel)
	if !ok do return

	// Read into temp; unmarshal into the permanent allocator, because the slices
	// and their id strings have to outlive this call.
	raw, rerr := os.read_entire_file(string(path), context.temp_allocator)
	if rerr != nil do return

	if json.unmarshal(raw, ld, json.DEFAULT_SPECIFICATION, context.allocator) != nil {
		rl.TraceLog(.WARNING, rl.TextFormat("LEVEL: %s did not parse", rel))
		return
	}
	ld.loaded = true
}

level_data_unload :: proc(ld: ^Level_Data) {
	// The unmarshal allocated the slices and their strings; the arena owns them
	// for exactly as long as it owns the zone.
	delete(ld.beacons)
	delete(ld.pickups)
	delete(ld.spawns)
	delete(ld.props)
	ld^ = {}
}

// --- the string ids, resolved once on load ------------------------------------
//
// The file names things the way the Odin enums do, so the lookup is a walk over
// the enum rather than a table that would have to be kept in step by hand.

item_by_name :: proc(name: string) -> (app.Item_Id, bool) {
	for id in app.Item_Id {
		if id == .None do continue
		if fmt.tprintf("%v", id) == name do return id, true
	}
	return .None, false
}

model_by_name :: proc(name: string) -> (assets.Model_Id, bool) {
	for id in assets.Model_Id {
		if id == .None do continue
		if fmt.tprintf("%v", id) == name do return id, true
	}
	return .None, false
}

vec :: proc(v: [3]f32) -> Vec3 {
	return {v[0], v[1], v[2]}
}

// Where the player starts. Falls back to the old constant so a zone without a
// marker still spawns somebody somewhere rather than at the origin.
level_start :: proc(ld: ^Level_Data) -> (Vec3, f32) {
	if !ld.loaded do return SPAWN, SPAWN_YAW
	return vec(ld.player_start.pos), ld.player_start.yaw * math.RAD_PER_DEG
}
