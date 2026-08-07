package states

import "../app"
import "../ui"
import "core:strings"
import rl "vendor:raylib"

// The slot screen. Souls convention kept: a slot is a character, not a
// snapshot, and there is no manual save -- so this screen loads and deletes,
// it never writes.

@(private)
Slots_State :: struct {
	cursor:  int,
	confirm: bool, // deletion is two-step; a slot is hours of someone's life
	embers:  ui.Embers,
}

save_slots_enter :: proc(g: ^app.Game) {
	app.refresh_slots(g)
	slots.cursor = max(app.newest_slot(g), 0)
	slots.confirm = false
	slots.embers.ready = false
}

save_slots_update :: proc(g: ^app.Game, dt: f32) {
	ui.embers_update(&slots.embers, dt, g.time)
	if !app.accepts_input(g) do return

	if slots.confirm {
		if rl.IsKeyPressed(.Y) {
			app.delete_slot(g, slots.cursor)
			slots.confirm = false
		}
		if rl.IsKeyPressed(.N) || ui.nav_back() do slots.confirm = false
		return
	}

	if ui.nav_down() do slots.cursor = (slots.cursor + 1) % app.SAVE_SLOTS
	if ui.nav_up() do slots.cursor = (slots.cursor - 1 + app.SAVE_SLOTS) % app.SAVE_SLOTS

	if ui.nav_back() {
		app.goto_state(g, .Main_Menu)
		return
	}
	if rl.IsKeyPressed(.X) && g.slots[slots.cursor].used {
		slots.confirm = true
		return
	}
	if ui.nav_confirm() {
		info := g.slots[slots.cursor]
		if info.used {
			if app.load_from_slot(g, slots.cursor) {
				ensure_starting_kit(g)
				dest := info.location
				if !app.is_level(dest) do dest = .Bridge
				app.goto_state(g, dest)
			}
		} else {
			// an empty slot is the other way into a new descent
			app.goto_state(g, .Class_Select)
		}
	}
}

// "3h 12m", or "--" for an empty slot.
@(private = "file")
playtime_str :: proc(seconds: f64) -> cstring {
	total := int(seconds)
	return rl.TextFormat("%dh %02dm", total / 3600, (total / 60) % 60)
}

save_slots_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()

	rl.ClearBackground(ui.COL_INK)
	ui.embers_draw(&slots.embers)
	ui.draw_vignette(0.94)

	x: f32 = 96
	y: f32 = ss.y * 0.16
	avail := min(ss.x - x * 2, 720)

	ui.text_at("DESCENTS", {x, y}, 18, ui.COL_ASH_TEXT, 3)
	y += 34
	ui.draw_rule(x, y, min(420, avail), ui.fade_col(ui.COL_EMBER, 0.6))
	y += 34

	for i in 0 ..< app.SAVE_SLOTS {
		info := g.slots[i]
		selected := i == slots.cursor
		h: f32 = 78

		rl.DrawRectangleRec({x, y, avail, h}, {0, 0, 0, selected ? 130 : 70})
		if selected {
			glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
			rl.DrawRectangleRec({x, y, 3, h}, ui.fade_col(ui.COL_EMBER, glow))
		}

		if info.used {
			name := strings.clone_to_cstring(info.name, context.temp_allocator)
			ui.text_at(name, {x + 22, y + 12}, 26, selected ? ui.COL_HOT : ui.COL_BONE)

			ci := classes[info.class]
			ui.text_at(
				rl.TextFormat("%s    lvl %d", ci.name, info.level),
				{x + 22, y + 46},
				17,
				ui.COL_BONE_DIM,
				1.5,
			)
			// where they stopped, and how long it took
			loc := app.is_level(info.location) ? levels[info.location].name : "the Bridge"
			ui.text_at(loc, {x + avail - 260, y + 46}, 17, ui.COL_ASH_TEXT, 1.5)
			ui.text_at(playtime_str(info.playtime), {x + avail - 96, y + 46}, 17, ui.COL_ASH_TEXT, 1.5)
		} else {
			ui.text_at("empty", {x + 22, y + 12}, 24, {70, 66, 64, 255}, 2)
			ui.text_at(
				"a bare file, waiting",
				{x + 22, y + 46},
				16,
				{60, 57, 55, 255},
				1.5,
			)
		}
		y += h + 14
	}

	if slots.confirm {
		rl.DrawRectangleV({0, 0}, ss, {0, 0, 0, 200})
		cx := ss.x * 0.5
		cy := ss.y * 0.42
		ui.text_centered("UNMAKE THIS DESCENT?", cx, cy, 32, ui.COL_BLOOD, 4)
		cy += 48
		ui.text_centered(
			strings.clone_to_cstring(g.slots[slots.cursor].name, context.temp_allocator),
			cx,
			cy,
			22,
			ui.COL_BONE,
		)
		cy += 44
		ui.text_centered("this cannot be undone", cx, cy, 17, ui.COL_ASH_TEXT)
		cy += 40
		ui.text_centered("[Y] unmake     [N] keep", cx, cy, 18, ui.COL_BONE_DIM)
		return
	}

	hint: cstring =
		g.slots[slots.cursor].used \
		? "[W/S] choose    [ENTER] descend    [X] unmake    [ESC] back" \
		: "[W/S] choose    [ENTER] new descent    [ESC] back"
	ui.text_at(hint, {x, ss.y - 56}, 16, ui.COL_ASH_TEXT, 1)
}
