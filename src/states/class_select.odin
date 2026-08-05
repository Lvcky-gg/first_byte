package states

import "../app"
import "../ui"
import rl "vendor:raylib"

// First screen of a new descent. Picks the trade you had before you came down;
// the name and the gift come next, on Creation.

@(private)
Pick_State :: struct {
	cursor:  app.Class_Id,
	elapsed: f32,
	embers:  ui.Embers,
}

@(private = "file")
CLASS_COUNT :: int(app.LAST_CLASS) - int(app.FIRST_CLASS) + 1

// The class chosen here is carried to Creation in the draft below rather than
// written into the world, because a descent does not exist until the player
// confirms a name. Creation reads it, so it is package-private, not file.
@(private)
Draft :: struct {
	class: app.Class_Id,
	gift:  app.Gift_Id,
}

class_select_enter :: proc(g: ^app.Game) {
	pick.cursor = app.FIRST_CLASS
	pick.elapsed = 0
	pick.embers.ready = false
	draft.class = app.FIRST_CLASS
	draft.gift = .Nothing
}

@(private = "file")
class_step :: proc(dir: int) {
	i := int(pick.cursor) - int(app.FIRST_CLASS)
	i = (i + dir + CLASS_COUNT) % CLASS_COUNT
	pick.cursor = app.Class_Id(i + int(app.FIRST_CLASS))
}

class_select_update :: proc(g: ^app.Game, dt: f32) {
	pick.elapsed += dt
	ui.embers_update(&pick.embers, dt, g.time)

	if !app.accepts_input(g) do return

	if ui.nav_down() do class_step(+1)
	if ui.nav_up() do class_step(-1)

	if ui.nav_back() {
		app.goto_state(g, .Main_Menu)
		return
	}
	if ui.nav_confirm() {
		draft.class = pick.cursor
		app.goto_state(g, .Creation)
	}
}

class_select_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	info := classes[pick.cursor]

	rl.ClearBackground(ui.COL_INK)
	rl.DrawRectangleV({0, 0}, ss, ui.fade_col(info.tint, 0.06))
	ui.embers_draw(&pick.embers)
	ui.draw_vignette(0.92)

	x: f32 = 96
	y: f32 = ss.y * 0.16
	avail := ss.x - x * 2

	ui.text_at("WHAT YOU WERE", {x, y}, 18, ui.COL_ASH_TEXT, 3)
	y += 34
	ui.draw_rule(x, y, min(420, avail), ui.fade_col(ui.COL_EMBER, 0.6))
	y += 40

	// --- the list ---
	list_y := y
	for c in app.FIRST_CLASS ..= app.LAST_CLASS {
		selected := c == pick.cursor
		if selected {
			glow := 0.55 + 0.45 * ui.pulse(g.time, 3.2)
			rl.DrawRectangleRec({x - 18, list_y - 6, 4, 38}, ui.fade_col(ui.COL_EMBER, glow))
		}
		ui.text_at(
			classes[c].name,
			{x, list_y},
			30,
			selected ? ui.COL_HOT : ui.COL_BONE_DIM,
		)
		list_y += 52
	}

	// --- the detail panel for whatever the cursor is on ---
	// On a narrow frame it sits under the list; on a wide one, beside it.
	px, pw: f32
	py := y
	if ui.is_wide() {
		px = ss.x * 0.46
		pw = ss.x - px - 96
	} else {
		px = x
		pw = avail
		py = list_y + 28
	}

	ui.text_at(info.epithet, {px, py}, ui.text_fit_size(info.epithet, 18, pw), ui.COL_ASH_TEXT)
	py += 34
	nsize := ui.text_fit_size(info.name, 40, pw)
	ui.text_at(info.name, {px, py}, nsize, ui.COL_BONE)
	py += nsize * 1.3
	ui.draw_rule(px, py, min(320, pw), ui.fade_col(info.tint, 0.55))
	py += 24

	ui.text_wrapped(info.fiction, {px, py}, pw, 18, 26, ui.COL_BONE_DIM)
	py += 26 * f32(ui.wrapped_lines(info.fiction, pw, 18)) + 16

	ui.text_at(info.weapon, {px, py}, 17, ui.fade_col(info.tint, 0.9))
	py += 40

	draw_stat_block(info.stats, {px, py}, pw)

	ui.text_at(
		"[W/S] choose    [ENTER] accept    [ESC] back",
		{x, ss.y - 56},
		16,
		ui.COL_ASH_TEXT,
		1,
	)
}

// Shared by Class Select and Creation so the two screens can never disagree
// about what a stat is called or how it reads.
@(private)
draw_stat_block :: proc(s: app.Stats, pos: rl.Vector2, w: f32) {
	rows := [][2]cstring {
		{"IRON", "how long before you hollow"},
		{"TEMPER", "stamina"},
		{"EDGE", "forged weapons"},
		{"CHARGE", "cabled weapons, speed"},
		{"READING", "runes, and what is hidden"},
	}
	vals := [5]int{s.iron, s.temper, s.edge, s.charge, s.reading}

	y := pos.y
	for r, i in rows {
		ui.text_at(r[0], {pos.x, y}, 16, ui.COL_ASH_TEXT, 2)
		ui.text_at(rl.TextFormat("%d", vals[i]), {pos.x + 96, y}, 18, ui.COL_BONE)
		// a bar, so the shape of a build reads before the numbers do
		bw := clamp(f32(vals[i]) / 20, 0, 1) * min(160, max(w - 150, 40))
		rl.DrawRectangleV({pos.x + 132, y + 7}, {bw, 3}, ui.fade_col(ui.COL_EMBER, 0.75))
		if w > 420 {
			ui.text_at(r[1], {pos.x + 310, y + 1}, 15, {84, 80, 76, 255}, 1)
		}
		y += 26
	}
}
