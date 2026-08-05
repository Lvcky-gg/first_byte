package states

import "../app"
import "../ui"
import rl "vendor:raylib"

// Pause and Options are overlays: they draw over the live state beneath them
// rather than replacing it, which is why they push instead of goto.

pause_update :: proc(g: ^app.Game, dt: f32) {
	if !app.accepts_input(g) do return

	if ui.nav_back() {
		if level_is_3d() do rl.DisableCursor() // mouse-look takes the pointer back
		app.pop_state(g)
	}
	if rl.IsKeyPressed(.Q) {
		// leaving a level unwinds to the menu -- pop the overlay first so the
		// level underneath is the thing being replaced, and exits run in order
		app.pop_state(g)
		app.goto_state(g, .Main_Menu)
	}
}

pause_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	rl.DrawRectangleV({0, 0}, ss, {0, 0, 0, 190})

	cx := ss.x * 0.5
	y := ss.y * 0.38
	ui.text_centered("PAUSED", cx, y, 44, ui.COL_BONE, 5)
	y += 66
	ui.draw_rule(cx - 130, y, 260, ui.fade_col(ui.COL_EMBER, 0.6))
	y += 30

	ui.text_centered(levels[current_level()].name, cx, y, 20, ui.COL_BONE_DIM)
	y += 52
	ui.text_centered("[ESC] resume", cx, y, 18, ui.COL_ASH_TEXT)
	y += 26
	ui.text_centered("[Q] abandon the descent", cx, y, 18, ui.COL_ASH_TEXT)
}

options_update :: proc(g: ^app.Game, dt: f32) {
	if !app.accepts_input(g) do return
	if ui.nav_back() {
		app.pop_state(g)
	}
}

options_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	rl.DrawRectangleV({0, 0}, ss, {0, 0, 0, 200})

	x: f32 = 96
	y := ss.y * 0.24
	ui.text_at("OPTIONS", {x, y}, 44, ui.COL_BONE, 5)
	y += 64
	ui.draw_rule(x, y, 380, ui.fade_col(ui.COL_EMBER, 0.6))
	y += 34

	// Nothing is wired up yet; listed so the shape of the screen is settled.
	stubs := []cstring {
		"display        windowed",
		"resolution     1280 x 720",
		"master volume  --",
		"invert look    no",
	}
	for s in stubs {
		ui.text_at(s, {x, y}, 20, {88, 84, 80, 255}, 1.5)
		y += 32
	}

	ui.text_at("[ESC] back", {x, ss.y - 56}, 16, ui.COL_ASH_TEXT, 1)
}
