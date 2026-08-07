package app

import "../input"
import "../ui"
import rl "vendor:raylib"

// Game is the single root of all mutable state. It deliberately knows nothing
// about any individual state's data -- each state owns its own scratch data in
// the `states` package, which is what keeps this package free of cycles.
Game :: struct {
	running: bool,
	time:    f32, // seconds since boot, drives ambient animation
	sm:      State_Machine,
	states:  [State_Id]State,
	world:   World,
	// Config, not save data -- see settings.odin. Lives here so a hot reload
	// keeps the player's bindings along with everything else.
	settings: Settings,
	// which save file the current descent belongs to; -1 until a character is
	// created or loaded, which is what makes autosave know where to write.
	slot:    int,
	slots:   [SAVE_SLOTS]Slot_Info, // refreshed whenever the menus need it
}

// World is everything that survives leaving a level, and everything the save
// file has to preserve. This is where covenant standing and the rest of the
// world flags will land.
World :: struct {
	character: Character,
	hp:        int, // current; the cap is derived from Iron via max_hp
	inv:       Inventory,
	taken:     Taken, // pickups already lifted, so they stay lifted
	// D3: what you dropped where you died. One only -- dying again while it is
	// still out there loses the old one, which is the whole tension of the
	// mechanic and the reason it is not simply a refund.
	stain:     Stain,
	// D2: the Forge you last rested at. Death sends you back here rather than to
	// the zone's entrance, which is the difference between a checkpoint and a
	// spawn point.
	rest_zone: State_Id,
	bytes:     int,
	debt:      int, // hidden from the player by design -- see the doctrine
	degree:    Degree,
	// which Forges the player has lit; doubles as the "visited" set for now
	lit:       [State_Id]bool,
	// where a reload puts the player back. Written on every save.
	location:  State_Id,
	playtime:  f64, // seconds, accumulated in-level only
}

Degree :: enum u8 {
	Cinder,
	Journeywright,
	Mastersmith,
}

// `register` is supplied by the states package so that app never has to import
// it back. main wires the two together.
init :: proc(g: ^Game, register: proc(g: ^Game), initial: State_Id) {
	g.running = true
	g.slot = -1 // no descent belongs to a file until one is created or loaded
	register(g)
	refresh_slots(g)
	sm_init(&g.sm, initial)
	if enter := g.states[initial].enter; enter != nil {
		enter(g)
	}
}

update :: proc(g: ^Game, dt: f32) {
	g.time += dt
	input.poll(dt) // device tracking and stick-driven menu repeat
	// playtime is time spent in the world, not time spent in menus
	if is_level(sm_top(&g.sm)) do g.world.playtime += f64(dt)

	when ODIN_DEBUG {
		if rl.IsKeyPressed(.F1) {
			g.sm.debug_overlay = !g.sm.debug_overlay
		}
	}

	sm_update(g, dt)
}

draw :: proc(g: ^Game) {
	sm_draw(g)
	sm_draw_fade(g)

	when ODIN_DEBUG {
		draw_debug_overlay(g)
	}
}

@(private = "file")
draw_debug_overlay :: proc(g: ^Game) {
	if !g.sm.debug_overlay do return

	y: f32 = 8
	ui.text_small(rl.TextFormat("fps %d", rl.GetFPS()), {8, y}, ui.COL_ASH_TEXT)
	y += 16
	for i in 0 ..< g.sm.count {
		id := g.sm.stack[i]
		ui.text_small(rl.TextFormat("  %d %s", i, g.states[id].name), {8, y}, ui.COL_ASH_TEXT)
		y += 16
	}
}
