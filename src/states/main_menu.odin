package states

import "../app"
import "../assets"
import "../ui"
import rl "vendor:raylib"

// An action enum, not a proc pointer. Menu items live in the store, which
// survives a hot reload -- and a proc pointer that survives a reload addresses
// code that has been unloaded. An enum cannot dangle.
Menu_Action :: enum u8 {
	None,
	New_Descent,
	Continue,
	Descents,
	Options,
	Quit,
}

Menu_Item :: struct {
	label:   cstring,
	// A disabled item still draws -- the player should see that Continue exists
	// before they have a save to load.
	enabled: bool,
	action:  Menu_Action,
}

// State-local data. States are singletons, so this lives with the state that
// owns it rather than bloating app.Game.
@(private)
Menu_State :: struct {
	cursor: int,
	items:  [5]Menu_Item,
	count:  int,
	embers: ui.Embers,
	seal:   f32, // seconds since enter; the seal fades up on it
}

@(private = "file")
TITLE :: "BARE METAL"
@(private = "file")
MENU_SIZE :: 24.0
@(private = "file")
MENU_STEP :: 42.0
@(private = "file")
SEAL_FADE :: 1.6

menu_enter :: proc(g: ^app.Game) {
	menu.cursor = 0
	menu.seal = 0
	menu.embers.ready = false

	// Re-read the slots on every return to the title: a descent may have been
	// created, advanced or unmade since the last time this screen was drawn.
	app.refresh_slots(g)
	have_saves := app.any_save_exists(g)

	menu.items[0] = {"NEW DESCENT", true, .New_Descent}
	menu.items[1] = {"CONTINUE", have_saves, .Continue}
	menu.items[2] = {"DESCENTS", true, .Descents}
	menu.items[3] = {"OPTIONS", true, .Options}
	menu.items[4] = {"ABANDON", true, .Quit}
	menu.count = 5

	// start the cursor on Continue when there is something to continue -- the
	// player who has a run in progress almost always wants it
	if have_saves do menu.cursor = 1
}

// Loads the most recently written slot and drops the player back where they
// stopped. A save whose location is not a level (an old file, or one written
// mid-flow) falls back to the Bridge rather than refusing to load.
@(private = "file")
continue_newest :: proc(g: ^app.Game) {
	slot := app.newest_slot(g)
	if slot < 0 do return
	if !app.load_from_slot(g, slot) do return
	// A save from before the inventory existed loads with an empty pack.
	ensure_starting_kit(g)

	dest := g.world.location
	if !app.is_level(dest) do dest = .Bridge
	app.goto_state(g, dest)
}

menu_update :: proc(g: ^app.Game, dt: f32) {
	menu.seal += dt
	ui.embers_update(&menu.embers, dt, g.time)

	if !app.accepts_input(g) do return

	if ui.nav_down() do menu_step(+1)
	if ui.nav_up() do menu_step(-1)

	// mouse hover drives the same cursor the keyboard does
	mp := rl.GetMousePosition()
	for i in 0 ..< menu.count {
		if menu.items[i].enabled && rl.CheckCollisionPointRec(mp, menu_item_rect(i)) {
			menu.cursor = i
			if rl.IsMouseButtonPressed(.LEFT) do menu_activate(g)
		}
	}

	if ui.nav_confirm() do menu_activate(g)
}

@(private = "file")
menu_step :: proc(dir: int) {
	// skip past disabled entries so the cursor can never rest on one
	for _ in 0 ..< menu.count {
		menu.cursor = (menu.cursor + dir + menu.count) % menu.count
		if menu.items[menu.cursor].enabled do return
	}
}

@(private = "file")
menu_activate :: proc(g: ^app.Game) {
	it := menu.items[menu.cursor]
	if !it.enabled do return
	switch it.action {
	case .None:
	case .New_Descent:
		app.goto_state(g, .Class_Select)
	case .Continue:
		continue_newest(g)
	case .Descents:
		app.goto_state(g, .Save_Slots)
	case .Options:
		app.push_state(g, .Options)
	case .Quit:
		app.quit_game(g)
	}
}

// The title screen has two layouts: seal beside the text on a wide frame, seal
// above it on a narrow/portrait one. Both are computed here so hit-testing and
// drawing can never disagree.
@(private = "file")
Layout :: struct {
	seal_center: rl.Vector2,
	seal_size:   f32,
	text_x:      f32, // left edge of the text column
	text_w:      f32,
	title_y:     f32,
	menu_y:      f32,
	centered:    bool,
}

@(private = "file")
menu_layout :: proc() -> Layout {
	ss := ui.screen_size()
	l: Layout
	menu_h := f32(menu.count) * MENU_STEP

	if ui.is_wide() {
		// seal owns the left half, text column the right
		l.seal_size = min(ss.x * 0.42, ss.y * 0.82)
		l.seal_center = {ss.x * 0.28, ss.y * 0.5}
		l.text_x = ss.x * 0.54
		l.text_w = ss.x - l.text_x - 48
		l.title_y = ss.y * 0.5 - menu_h * 0.5 - 130
		l.menu_y = ss.y * 0.5 - menu_h * 0.5 + 30
	} else {
		l.centered = true
		l.seal_size = min(ss.x * 0.78, ss.y * 0.44)
		l.seal_center = {ss.x * 0.5, ss.y * 0.30}
		l.text_w = ss.x * 0.84
		l.text_x = ss.x * 0.5 - l.text_w * 0.5
		l.title_y = ss.y * 0.30 + l.seal_size * 0.5 + 24
		l.menu_y = l.title_y + 132
	}
	return l
}

@(private = "file")
menu_item_rect :: proc(i: int) -> rl.Rectangle {
	l := menu_layout()
	y := l.menu_y + f32(i) * MENU_STEP
	if l.centered {
		w: f32 = 300
		return {ui.screen_size().x * 0.5 - w * 0.5, y - 4, w, MENU_SIZE + 8}
	}
	return {l.text_x - 8, y - 4, min(320, l.text_w), MENU_SIZE + 8}
}

menu_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	l := menu_layout()

	rl.ClearBackground(ui.COL_INK)

	// faint forge-glow bleeding up from the bottom of the frame
	glow := 0.55 + 0.45 * ui.pulse(g.time, 0.6)
	rl.DrawRectangleGradientV(
		0,
		i32(ss.y * 0.55),
		i32(ss.x),
		i32(ss.y * 0.45),
		{0, 0, 0, 0},
		ui.fade_col(ui.COL_EMBER, 0.16 * glow),
	)

	// --- the seal ---
	// breathes very slightly so the title screen is never fully static
	reveal := clamp(menu.seal / SEAL_FADE, 0, 1)
	breathe := 0.90 + 0.10 * ui.pulse(g.time, 0.5)
	if assets.has(assets.store.tex.church) {
		assets.draw_centered(
			assets.store.tex.church,
			l.seal_center,
			l.seal_size,
			ui.fade_col(rl.WHITE, reveal * breathe),
		)
	}

	ui.embers_draw(&menu.embers)
	ui.draw_vignette(0.95)

	// --- title ---
	// The seal already carries "THE CHURCH OF THE FIRST BYTE" and the doctrine,
	// so the text block states only what the seal does not: the game's name.
	tsize := ui.text_fit_size(TITLE, 72, l.text_w, 6)
	tspace := 6 * (tsize / 72)
	ty := l.title_y

	if l.centered {
		ui.text_centered(TITLE, ss.x * 0.5, ty, tsize, ui.COL_BONE, tspace)
		ty += tsize * 1.25
		ui.draw_rule(ss.x * 0.5 - l.text_w * 0.35, ty, l.text_w * 0.7, ui.fade_col(ui.COL_EMBER, 0.7))
	} else {
		ui.text_at(TITLE, {l.text_x, ty}, tsize, ui.COL_BONE, tspace)
		ty += tsize * 1.25
		ui.draw_rule(l.text_x, ty, min(l.text_w, 520), ui.fade_col(ui.COL_EMBER, 0.7))
	}

	// --- items ---
	for i in 0 ..< menu.count {
		it := menu.items[i]
		r := menu_item_rect(i)
		selected := i == menu.cursor

		col := ui.COL_BONE_DIM
		if !it.enabled {
			col = {70, 66, 64, 255}
		} else if selected {
			col = ui.COL_HOT
		}

		if selected {
			a := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
			if l.centered {
				w := ui.text_width(it.label, MENU_SIZE, 3)
				ui.draw_rule(ss.x * 0.5 - w * 0.5, r.y + MENU_SIZE + 8, w, ui.fade_col(ui.COL_EMBER, a))
			} else {
				rl.DrawRectangleRec({r.x, r.y, 4, r.height}, ui.fade_col(ui.COL_EMBER, a))
			}
		}

		if l.centered {
			ui.text_centered(it.label, ss.x * 0.5, r.y + 4, MENU_SIZE, col, 3)
		} else {
			ui.text_at(it.label, {l.text_x + 18, r.y + 4}, MENU_SIZE, col, 3)
		}
	}

	// --- footer ---
	ui.text_at("[W/S] move   [ENTER] confirm", {24, ss.y - 32}, 16, {70, 66, 64, 255}, 1)
	ver: cstring = "v0.0.1 pre-alpha"
	ui.text_at(ver, {ss.x - ui.text_width(ver, 16, 1) - 24, ss.y - 32}, 16, {60, 57, 55, 255}, 1)
}
