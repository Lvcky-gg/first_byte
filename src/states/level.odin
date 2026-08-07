package states

import "../app"
import "../input"
import "../ui"
import rl "vendor:raylib"

// Every zone runs through these procs. There is no gameplay yet -- this is a
// standing placeholder that proves the machine: it names the zone, lists the
// real exits from the world graph, and lets you walk the descent.

@(private)
Level_State :: struct {
	id:      app.State_Id,
	elapsed: f32,
	cursor:  int, // highlighted exit, for the traversal stub
	embers:  ui.Embers,
	arena:   Arena, // only loaded for zones that have geometry
	in_3d:   bool,
}

// The zone the player is currently in; Pause reads this to title itself.
current_level :: proc() -> app.State_Id {
	return level.id
}

// Seconds since arriving in this zone. The arena's title banner rides on it.
level_elapsed :: proc() -> f32 {
	return level.elapsed
}

// Whether the live zone is a 3D one. Pause uses it to decide whether resuming
// should take the pointer back for mouse-look.
level_is_3d :: proc() -> bool {
	return level.in_3d
}

level_enter :: proc(g: ^app.Game) {
	id := app.sm_top(&g.sm)
	level.id = id
	level.elapsed = 0
	level.cursor = 0
	level.embers.ready = false
	g.world.lit[id] = true // stands in for lighting the zone's Forge

	// Taking a passage is one of the points the fiction already pauses at, so
	// it is one of the points the slot is written. There is no manual save.
	g.world.location = id
	app.autosave(g)

	grip_rot, grip_off := equipped_grip(g)
	level.in_3d = arena_load(
		&level.arena,
		levels[id].arena,
		f32(app.max_stamina(g.world.character)),
		class_body(g.world.character.class),
		equipped_model(g),
		grip_rot,
		grip_off,
	)
	if level.in_3d {
		// What the character is carrying taxes the roll and the regen. Applied
		// after the arena builds its player, and again whenever the inventory
		// screen changes what is equipped.
		player_apply_load(&level.arena.p, load_mods(g))
		// mouse-look owns the pointer while a zone is live
		rl.DisableCursor()
	}
}

level_exit :: proc(g: ^app.Game) {
	if level.in_3d {
		arena_unload(&level.arena)
		rl.EnableCursor()
	}
	level.in_3d = false
	level.id = .None
}

@(private = "file")
is_hot :: proc(id: app.State_Id) -> bool {
	// warm zones get the ember field; cold ones stay still
	return levels[id].tint.r > 120
}

level_update :: proc(g: ^app.Game, dt: f32) {
	level.elapsed += dt

	if level.in_3d {
		arena_update(&level.arena, g, dt)
		if app.accepts_input(g) && input.pressed(.Pause) {
			rl.EnableCursor() // hand the pointer back to the pause menu
			app.push_state(g, .Pause)
		}
		if app.accepts_input(g) && input.pressed(.Inventory) {
			rl.EnableCursor()
			app.push_state(g, .Inventory)
		}
		return
	}

	if is_hot(level.id) {
		ui.embers_update(&level.embers, dt, g.time)
	}

	if !app.accepts_input(g) do return

	if input.pressed(.Pause) {
		app.push_state(g, .Pause)
		return
	}

	n := exit_count(level.id)
	if n == 0 do return

	if ui.nav_down() do level.cursor = (level.cursor + 1) % n
	if ui.nav_up() do level.cursor = (level.cursor - 1 + n) % n
	if ui.nav_confirm() {
		app.goto_state(g, levels[level.id].exits[level.cursor])
	}
}

level_draw :: proc(g: ^app.Game) {
	info := levels[level.id]
	ss := ui.screen_size()

	if level.in_3d {
		arena_draw(&level.arena, g, info)
		return
	}

	// zone tint as a low wash over the void, so each zone reads distinctly
	// before any real art exists
	rl.ClearBackground(ui.COL_INK)
	rl.DrawRectangleV({0, 0}, ss, ui.fade_col(info.tint, 0.07))
	if is_hot(level.id) {
		ui.embers_draw(&level.embers)
	}
	ui.draw_vignette(0.9)

	x: f32 = 96
	y: f32 = ss.y * 0.22
	avail := ss.x - x * 2

	ui.text_at(info.epithet, {x, y}, ui.text_fit_size(info.epithet, 18, avail), ui.COL_ASH_TEXT)
	y += 30
	nsize := ui.text_fit_size(info.name, 46, avail)
	ui.text_at(info.name, {x, y}, nsize, ui.COL_BONE)
	y += nsize * 1.35
	ui.draw_rule(x, y, min(380, avail), ui.fade_col(info.tint, 0.5))
	y += 26

	// fiction is a full sentence; shrink hard rather than run off the frame
	ui.text_at(info.fiction, {x, y}, ui.text_fit_size(info.fiction, 18, avail, 1.5), ui.COL_BONE_DIM, 1.5)
	y += 34
	if info.boss != "" {
		ui.text_at(rl.TextFormat("fog gate: %s", info.boss), {x, y}, 18, ui.COL_BLOOD)
	}

	// --- traversal stub: the state machine, made visible ---
	y = ss.y * 0.60
	ui.text_at("PASSAGES", {x, y}, 16, ui.COL_ASH_TEXT)
	y += 28

	for i in 0 ..< exit_count(level.id) {
		dest := levels[level.id].exits[i]
		selected := i == level.cursor

		if selected {
			glow := 0.55 + 0.45 * ui.pulse(g.time, 3.2)
			ui.text_at("<", {x - 26, y}, 22, ui.fade_col(ui.COL_EMBER, glow))
		}
		label :=
			g.world.lit[dest] \
			? levels[dest].name \
			: rl.TextFormat("%s  (unlit)", levels[dest].name)
		ui.text_at(label, {x, y}, 22, selected ? ui.COL_HOT : ui.COL_BONE_DIM)
		y += 32
	}

	ui.text_at(
		"[W/S] choose passage    [ENTER] descend    [ESC] pause",
		{x, ss.y - 56},
		16,
		ui.COL_ASH_TEXT,
		1,
	)
}
