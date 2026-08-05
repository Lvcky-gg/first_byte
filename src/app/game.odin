package app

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
}

// World is everything that survives leaving a level. Currently a stub; this is
// where Bytes, Debt, degree, covenant and world flags will live.
World :: struct {
	bytes:  int,
	debt:   int, // hidden from the player by design -- see the doctrine
	degree: Degree,
	// which Forges the player has lit; doubles as the "visited" set for now
	lit:    [State_Id]bool,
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
	register(g)
	sm_init(&g.sm, initial)
	if enter := g.states[initial].enter; enter != nil {
		enter(g)
	}
}

update :: proc(g: ^Game, dt: f32) {
	g.time += dt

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
