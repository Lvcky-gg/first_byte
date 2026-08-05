package main

import "app"
import "assets"
import "states"
import "ui"
import rl "vendor:raylib"

WINDOW_W :: 1280
WINDOW_H :: 720
WINDOW_TITLE :: "BARE METAL"

main :: proc() {
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(WINDOW_W, WINDOW_H, WINDOW_TITLE)
	defer rl.CloseWindow()

	rl.SetExitKey(.KEY_NULL) // we own escape; quitting goes through the machine
	rl.SetTargetFPS(60)

	rl.InitAudioDevice() // cutscene VO and, shortly, everything else
	defer rl.CloseAudioDevice()

	assets.load_all()
	defer assets.unload_all()
	ui.set_font(assets.fonts.body) // ui is a leaf; the font is handed down, not imported

	// main is the only place that knows about both halves: app owns the machine,
	// states owns the content, and this wiring is what keeps them acyclic.
	g: app.Game
	app.init(&g, states.register, .Main_Menu)

	for g.running && !rl.WindowShouldClose() {
		// Text wrapping, name entry and the save screens all build short-lived
		// strings each frame. Reclaiming them here is what keeps that free.
		defer free_all(context.temp_allocator)

		app.update(&g, rl.GetFrameTime())

		rl.BeginDrawing()
		rl.ClearBackground(app_background)
		app.draw(&g)
		rl.EndDrawing()
	}
}

@(private)
app_background := rl.Color{10, 9, 11, 255}
