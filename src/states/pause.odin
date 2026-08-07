package states

import "../app"
import "../input"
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
	ui.text_centered(
		rl.TextFormat("[%s] resume", input.prompt_label(.Back)),
		cx, y, 18, ui.COL_ASH_TEXT,
	)
	y += 26
	ui.text_centered(
		rl.TextFormat("[%s] the pack", input.prompt_label(.Inventory)),
		cx, y, 18, ui.COL_ASH_TEXT,
	)
	y += 26
	ui.text_centered("[Q] abandon the descent", cx, y, 18, ui.COL_ASH_TEXT)
}
