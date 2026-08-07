package states

import "../app"
import "../input"
import "../ui"
import rl "vendor:raylib"

// D2/D4: the Forge. Resting is the checkpoint and levelling is what you do
// while you are sat there.
//
// Souls shape, deliberately: the rest itself already happened before this
// screen opened -- you are healed, the flask is full, and everything in the
// zone is back on its feet. The screen is only what you do *next*, and the cost
// of opening it has already been paid.
//
// It is an overlay, so the zone stays behind it. Standing up should not feel
// like arriving from somewhere else.

@(private)
Forge_State :: struct {
	cursor: int,
	notice: cstring,
	notice_t: f32,
}

@(private = "file")
NOTICE_HOLD :: f32(1.6)

forge_enter :: proc(g: ^app.Game) {
	forge.cursor = 0
	forge.notice = ""
	forge.notice_t = 0
}

// Everything resting does to the world. Called by the arena the moment the
// player rests, before this screen opens, so the effects land whether or not
// they bother with the menu.
forge_rest :: proc(g: ^app.Game) {
	g.world.hp = app.max_hp(g.world.character)
	g.world.character.quench = starting_quench(g)
	g.world.rest_zone = current_level()
	g.world.lit[current_level()] = true
	// Resting is one of the points the fiction pauses at, so the slot is
	// written -- and it is written AFTER the refill, or a crash between the two
	// would hand back a save that had spent the rest without getting it.
	app.autosave(g)
}

forge_update :: proc(g: ^app.Game, dt: f32) {
	if forge.notice_t > 0 do forge.notice_t = max(forge.notice_t - dt, 0)
	if !app.accepts_input(g) do return

	if ui.nav_back() {
		app.pop_state(g)
		return
	}

	list := app.LEVELLABLE
	n := len(list)
	if ui.nav_down() do forge.cursor = (forge.cursor + 1) % n
	if ui.nav_up() do forge.cursor = (forge.cursor - 1 + n) % n
	if ui.nav_confirm() do spend(g)
}

@(private = "file")
spend :: proc(g: ^app.Game) {
	cost := app.level_cost(g.world.character)
	if g.world.bytes < cost {
		forge.notice = "not enough Bytes"
		forge.notice_t = NOTICE_HOLD
		return
	}
	list := app.LEVELLABLE
	stat := list[forge.cursor]
	g.world.bytes -= cost
	app.stat_raise(&g.world.character.stats, stat)
	g.world.character.level += 1

	// Raising Iron raises the cap; the difference is a gift, not a full heal,
	// so levelling at a Forge is not a way to out-heal the flask.
	g.world.hp = min(g.world.hp + 22, app.max_hp(g.world.character))

	forge.notice = rl.TextFormat("%s raised", app.stat_name[stat])
	forge.notice_t = NOTICE_HOLD
	app.autosave(g)
}

forge_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	rl.DrawRectangleV({0, 0}, ss, {6, 5, 7, 226})

	c := g.world.character
	cost := app.level_cost(c)
	x: f32 = 96
	y: f32 = 84

	ui.text_at("THE FORGE", {x, y}, 32, ui.COL_BONE, 4)
	y += 30
	ui.text_at("rested. the Quench is full and the dead are standing.", {x, y}, 16, ui.COL_ASH_TEXT, 1.5)
	y += 40
	ui.draw_rule(x, y, 420, ui.fade_col(ui.COL_EMBER, 0.5))
	y += 30

	// What a point costs, and what you have. Both, always: the decision is the
	// difference between them.
	ui.text_at(rl.TextFormat("DEGREE  %v", g.world.degree), {x, y}, 17, ui.COL_BONE_DIM, 1.5)
	ui.text_at(
		rl.TextFormat("BYTES  %d", g.world.bytes),
		{x + 280, y},
		17,
		g.world.bytes >= cost ? ui.COL_HOT : ui.COL_ASH_TEXT,
		1.5,
	)
	ui.text_at(rl.TextFormat("NEXT  %d", cost), {x + 470, y}, 17, ui.COL_BONE_DIM, 1.5)
	y += 44

	list := app.LEVELLABLE
	for stat, i in list {
		on := i == forge.cursor
		if on {
			glow := 0.55 + 0.45 * ui.pulse(g.time, 3.2)
			ui.text_at("<", {x - 24, y}, 20, ui.fade_col(ui.COL_EMBER, glow))
		}
		ui.text_at(app.stat_name[stat], {x, y}, 21, on ? ui.COL_BONE : ui.COL_BONE_DIM, 2)
		ui.text_at(
			rl.TextFormat("%d", app.stat_value(c.stats, stat)),
			{x + 170, y},
			21,
			on ? ui.COL_HOT : ui.COL_BONE_DIM,
		)
		ui.text_at(app.stat_effect[stat], {x + 240, y + 3}, 15, ui.COL_ASH_TEXT, 1)
		y += 34
	}

	y += 20
	// The two numbers a souls player actually levels for.
	ui.text_at(
		rl.TextFormat("HP  %d        STAMINA  %d        LOAD  %.0f",
			app.max_hp(c), app.max_stamina(c), app.max_load(c)),
		{x, y}, 16, ui.COL_ASH_TEXT, 1.5,
	)

	hint :=
		forge.notice_t > 0 \
		? forge.notice \
		: rl.TextFormat("[%s] raise    [%s] stand up",
			input.prompt_label(.Confirm), input.prompt_label(.Back))
	ui.text_at(hint, {x, ss.y - 64}, 16,
		forge.notice_t > 0 ? ui.COL_HOT : ui.COL_ASH_TEXT, 1)
}
