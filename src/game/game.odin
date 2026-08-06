package game

import "../app"
import "../assets"
import "../input"
import "../states"
import "../ui"
import rl "vendor:raylib"

// The game, as a hot-reloadable shared library.
//
// ADR-001 called hot-reload near-essential and said to adopt it before combat
// work starts, because combat feel only emerges through fast iteration. This is
// that: the host owns the window and the game memory, this library owns all the
// behaviour, and rebuilding it re-enters a running game without losing the
// zone, the character or the camera.
//
// The contract with the host is deliberately tiny -- six procs and an opaque
// pointer. Everything mutable lives behind that pointer, in memory the host
// keeps across a reload.

WINDOW_W :: 1280
WINDOW_H :: 720
WINDOW_TITLE :: "BARE METAL"

// Every piece of state that has to outlive a rebuild. Allocated once, by this
// library, with the heap allocator -- libc's heap is shared with the host and
// survives dlclose, so the pointer stays valid across a reload.
Memory :: struct {
	game:   app.Game,
	states: states.Store,
	assets: assets.Store,
}

@(private)
mem: ^Memory

@(private)
background := rl.Color{10, 9, 11, 255}

// --- window ------------------------------------------------------------------

// The window is created here rather than in the host so that every raylib
// setting the game depends on lives with the game. Host and library link the
// same libraylib.so, so there is exactly one copy of raylib's state.
@(export)
game_init_window :: proc() {
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(WINDOW_W, WINDOW_H, WINDOW_TITLE)
	rl.SetExitKey(.KEY_NULL) // we own escape; quitting goes through the machine
	rl.SetTargetFPS(60)
	rl.InitAudioDevice()
	// Before any pad is queried: an unmapped controller reports nothing at all.
	input.load_mappings()
}

@(export)
game_shutdown_window :: proc() {
	rl.CloseAudioDevice()
	rl.CloseWindow()
}

// --- lifecycle ----------------------------------------------------------------

@(export)
game_init :: proc() {
	mem = new(Memory)
	bind()

	assets.load_all()
	ui.set_font(mem.assets.fonts.body)

	// Bindings before the machine starts: the main menu reads them on its first
	// frame, and a missing settings file is a first run, not an error.
	app.settings_load(&mem.game)
	app.init(&mem.game, states.register, .Main_Menu)
}

@(export)
game_shutdown :: proc() {
	if mem == nil do return
	assets.unload_all()
	free(mem)
	mem = nil
}

// Returns false when the game wants to close, which is the host's cue to stop.
@(export)
game_update :: proc() -> bool {
	defer free_all(context.temp_allocator)

	app.update(&mem.game, rl.GetFrameTime())

	rl.BeginDrawing()
	rl.ClearBackground(background)
	app.draw(&mem.game)
	rl.EndDrawing()

	return mem.game.running && !rl.WindowShouldClose()
}

// --- hot reload ----------------------------------------------------------------

@(export)
game_memory :: proc() -> rawptr {
	return mem
}

@(export)
game_memory_size :: proc() -> int {
	return size_of(Memory)
}

// Called on the freshly loaded library, with the pointer the previous one
// returned. Two things must happen and both are easy to forget:
//
//  1. every package-level pointer has to be re-aimed at the surviving memory,
//     because this library's globals were just zeroed;
//  2. every proc pointer stored *inside* that memory has to be re-registered,
//     because it currently addresses the unloaded library.
@(export)
game_hot_reloaded :: proc(m: rawptr) {
	mem = (^Memory)(m)
	bind()
	states.rebind_procs(&mem.game)
}

// Lets the host offer a manual reload key even when the file has not changed.
@(export)
game_force_reload :: proc() -> bool {
	return rl.IsKeyPressed(.F5)
}

@(private)
bind :: proc() {
	states.bind_all(&mem.states, &mem.assets)
	input.bind(&mem.game.settings.input)
	ui.set_font(mem.assets.fonts.body)
}
