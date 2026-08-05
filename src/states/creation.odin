package states

import "../app"
import "../ui"
import "core:strings"
import rl "vendor:raylib"

// Second screen of a new descent: the name and the gift.
//
// Naming carries weight here that it does not in most games -- the bible says
// the Cinder arrives with "no name the world will read", so the name the player
// types is the first thing in the world that is theirs and not borrowed.

@(private = "file")
Field :: enum {
	Name,
	Gift,
	Confirm,
}

@(private = "file")
sheet: struct {
	field:   Field,
	gift:    app.Gift_Id,
	name:    [app.MAX_NAME]u8,
	len:     int,
	caret:   f32,
	embers:  ui.Embers,
}

@(private = "file")
GIFT_COUNT :: int(app.LAST_GIFT) - int(app.FIRST_GIFT) + 1

creation_enter :: proc(g: ^app.Game) {
	sheet.field = .Name
	sheet.gift = .Nothing
	sheet.len = 0
	sheet.caret = 0
	sheet.embers.ready = false
}

@(private = "file")
name_str :: proc() -> string {
	return string(sheet.name[:sheet.len])
}

@(private = "file")
name_cstr :: proc() -> cstring {
	return strings.clone_to_cstring(name_str(), context.temp_allocator)
}

@(private = "file")
named :: proc() -> bool {
	return len(strings.trim_space(name_str())) > 0
}

creation_update :: proc(g: ^app.Game, dt: f32) {
	sheet.caret += dt
	ui.embers_update(&sheet.embers, dt, g.time)

	if !app.accepts_input(g) do return

	if ui.nav_back() {
		app.goto_state(g, .Class_Select)
		return
	}

	// Typing owns the keyboard while the name field has focus, so navigation
	// there is TAB/ENTER only -- W and S have to be able to be letters.
	if sheet.field == .Name {
		for r := rl.GetCharPressed(); r != 0; r = rl.GetCharPressed() {
			// ASCII only: the name goes in a fixed byte buffer and into a save
			// file, and nothing in the game reads it back out as runes yet.
			if r >= 32 && r < 127 && sheet.len < app.MAX_NAME {
				sheet.name[sheet.len] = u8(r)
				sheet.len += 1
			}
		}
		if rl.IsKeyPressed(.BACKSPACE) && sheet.len > 0 do sheet.len -= 1
		if rl.IsKeyPressed(.TAB) || rl.IsKeyPressed(.ENTER) {
			if named() do sheet.field = .Gift
		}
		return
	}

	if rl.IsKeyPressed(.TAB) {
		sheet.field = sheet.field == .Gift ? .Confirm : .Name
	}

	switch sheet.field {
	case .Name: // handled above
	case .Gift:
		if ui.nav_down() do gift_step(+1)
		if ui.nav_up() do gift_step(-1)
		if ui.nav_confirm() do sheet.field = .Confirm
	case .Confirm:
		if ui.nav_up() do sheet.field = .Gift
		if ui.nav_confirm() do commit(g)
	}
}

@(private = "file")
gift_step :: proc(dir: int) {
	i := int(sheet.gift) - int(app.FIRST_GIFT)
	i = (i + dir + GIFT_COUNT) % GIFT_COUNT
	sheet.gift = app.Gift_Id(i + int(app.FIRST_GIFT))
}

// Creates the descent, writes it to a slot immediately, and hands off to the
// prologue. Writing at once is deliberate: a character that exists on screen
// but not on disk is the one state a save system must never have.
@(private = "file")
commit :: proc(g: ^app.Game) {
	if !named() do return

	name := strings.clone(strings.trim_space(name_str()))
	begin_descent(g, name, draft.class, sheet.gift)

	app.refresh_slots(g)
	slot := app.first_free_slot(g)
	if slot < 0 {
		// every slot full: overwrite the oldest rather than refuse to start.
		// The slot screen is where deliberate deletion belongs.
		slot = app.oldest_slot(g)
	}
	app.save_to_slot(g, slot)
	app.refresh_slots(g)

	cutscene_queue(.Cut_Prologue, .Bridge)
	app.goto_state(g, .Cutscene)
}

creation_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	ci := classes[draft.class]

	rl.ClearBackground(ui.COL_INK)
	rl.DrawRectangleV({0, 0}, ss, ui.fade_col(ci.tint, 0.06))
	ui.embers_draw(&sheet.embers)
	ui.draw_vignette(0.92)

	x: f32 = 96
	y: f32 = ss.y * 0.14
	avail := min(ss.x - x * 2, 620)

	ui.text_at("THE BARE FILE", {x, y}, 18, ui.COL_ASH_TEXT, 3)
	y += 34
	ui.draw_rule(x, y, min(420, avail), ui.fade_col(ui.COL_EMBER, 0.6))
	y += 20
	ui.text_at(ci.name, {x, y}, 20, ui.fade_col(ci.tint, 0.95))
	y += 52

	// --- name ---
	focus := sheet.field == .Name
	ui.text_at("NAME", {x, y}, 16, focus ? ui.COL_HOT : ui.COL_ASH_TEXT, 2)
	y += 26
	rl.DrawRectangleRec({x, y, avail, 44}, {0, 0, 0, 120})
	rl.DrawRectangleLinesEx(
		{x, y, avail, 44},
		1,
		focus ? ui.fade_col(ui.COL_EMBER, 0.9) : rl.Color{50, 47, 45, 255},
	)
	shown := name_cstr()
	ui.text_at(shown, {x + 14, y + 11}, 24, ui.COL_BONE)
	if focus && int(sheet.caret * 2) % 2 == 0 {
		cx := x + 14 + ui.text_width(shown, 24)
		rl.DrawRectangleV({cx + 2, y + 11}, {2, 24}, ui.COL_HOT)
	}
	if sheet.len == 0 {
		ui.text_at("no name the world will read", {x + 14, y + 13}, 18, {70, 66, 64, 255}, 1)
	}
	y += 68

	// --- gift ---
	gfocus := sheet.field == .Gift
	ui.text_at("A GIFT, IF YOU TAKE ONE", {x, y}, 16, gfocus ? ui.COL_HOT : ui.COL_ASH_TEXT, 2)
	y += 30

	for gid in app.FIRST_GIFT ..= app.LAST_GIFT {
		selected := gid == sheet.gift
		col := ui.COL_BONE_DIM
		if selected do col = gfocus ? ui.COL_HOT : ui.COL_BONE
		if selected {
			glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
			rl.DrawRectangleRec({x - 16, y - 3, 3, 26}, ui.fade_col(ui.COL_EMBER, gfocus ? glow : 0.3))
		}
		ui.text_at(gifts[gid].name, {x, y}, 21, col)
		ui.text_at(gifts[gid].effect, {x + 240, y + 3}, 16, {96, 92, 88, 255}, 1)
		y += 30
	}
	y += 12

	// the chosen gift's fiction, which is the only place the Trinket is
	// described honestly -- and even there, not by its Debt
	n := ui.text_wrapped(gifts[sheet.gift].fiction, {x, y}, avail, 17, 24, {120, 114, 108, 255})
	y += f32(n) * 24 + 26

	// --- confirm ---
	cfocus := sheet.field == .Confirm
	label: cstring = named() ? "BEGIN THE DESCENT" : "A NAME FIRST"
	col := ui.COL_BONE_DIM
	if cfocus do col = named() ? ui.COL_HOT : ui.COL_BLOOD
	if cfocus && named() {
		glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
		ui.draw_rule(x, y + 30, ui.text_width(label, 24), ui.fade_col(ui.COL_EMBER, glow))
	}
	ui.text_at(label, {x, y}, 24, col, 3)

	// --- stats, on the wide layout only ---
	if ui.is_wide() && ss.x > 1000 {
		sx := x + avail + 72
		sy := ss.y * 0.30
		ui.text_at("YOU BEGIN AS", {sx, sy}, 16, ui.COL_ASH_TEXT, 2)
		sy += 26
		ui.text_at("a Cinder", {sx, sy}, 26, ui.COL_BONE)
		sy += 48
		// gifts move what you carry, never your stats
		draw_stat_block(ci.stats, {sx, sy}, ss.x - sx - 48)
		sy += 5 * 26 + 24
		ui.text_at(
			rl.TextFormat("Quench   %d charges", ci.quench + gifts[sheet.gift].quench),
			{sx, sy},
			17,
			ui.COL_BONE_DIM,
			1.5,
		)
		sy += 26
		ui.text_at(
			rl.TextFormat("Bytes    %d", gifts[sheet.gift].bytes),
			{sx, sy},
			17,
			ui.COL_BONE_DIM,
			1.5,
		)
	}

	hint: cstring =
		sheet.field == .Name \
		? "[TYPE] name    [TAB] next    [ESC] back" \
		: "[W/S] choose    [ENTER] accept    [TAB] next    [ESC] back"
	ui.text_at(hint, {x, ss.y - 56}, 16, ui.COL_ASH_TEXT, 1)
}
