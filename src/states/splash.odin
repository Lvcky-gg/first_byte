package states

import "../app"
import "../assets"
import "../ui"
import rl "vendor:raylib"

// The studio screen. First thing on screen, shown once per launch, then the
// title. It is deliberately the dumbest state in the machine: no input beyond
// "skip", no music, nothing to configure.
//
// Skippable from the first frame. A logo the player cannot dismiss is a tax on
// every launch, and they will launch this hundreds of times.

@(private)
Splash_State :: struct {
	t: f32, // seconds since enter
}

@(private = "file")
FADE_IN :: f32(0.55)
@(private = "file")
HOLD :: f32(1.10)
@(private = "file")
FADE_OUT :: f32(0.55)
@(private = "file")
TOTAL :: FADE_IN + HOLD + FADE_OUT

// Roughly a third of the shorter screen edge: big enough to read, small enough
// that it does not become the whole screen on a narrow window.
@(private = "file")
LOGO_FRACTION :: f32(0.34)

@(private = "file")
STUDIO :: "IRISH RED ALES"
@(private = "file")
NAME_SIZE :: f32(26)
@(private = "file")
NAME_GAP :: f32(26) // below the logo's bottom edge
// Wider than body text. A wordmark is read as a shape, not as prose.
@(private = "file")
NAME_SPACING :: f32(6)

splash_enter :: proc(g: ^app.Game) {
	splash.t = 0
}

splash_update :: proc(g: ^app.Game, dt: f32) {
	splash.t += dt

	// Any of the menu keys gets you out, not just Confirm -- someone reaching
	// for Escape to skip a logo should not have to learn which key that is.
	skipped := ui.nav_confirm() || ui.nav_back() || rl.GetKeyPressed() != .KEY_NULL
	if skipped || splash.t >= TOTAL {
		app.goto_state(g, .Main_Menu)
	}
}

// 0 at both ends, 1 across the hold.
@(private = "file")
splash_alpha :: proc(t: f32) -> f32 {
	switch {
	case t < FADE_IN:
		return clamp(t / FADE_IN, 0, 1)
	case t < FADE_IN + HOLD:
		return 1
	case:
		return clamp(1 - (t - FADE_IN - HOLD) / FADE_OUT, 0, 1)
	}
}

splash_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	rl.ClearBackground(ui.COL_INK)

	a := splash_alpha(splash.t)
	logo := min(ss.x, ss.y) * LOGO_FRACTION
	cy := ss.y * 0.45

	// Not additive: unlike the Church seal, this is colour art on alpha, and
	// additive blending would wash the white of the flag out to nothing.
	// A missing texture draws nothing and leaves the name, rather than blanking
	// the screen for two seconds.
	assets.draw_centered(
		assets.store.tex.studio,
		{ss.x * 0.5, cy},
		logo,
		ui.fade_col(rl.WHITE, a),
		false,
	)

	ui.text_centered(
		STUDIO,
		ss.x * 0.5,
		cy + logo * 0.5 + NAME_GAP,
		NAME_SIZE,
		ui.fade_col(ui.COL_BONE, a),
		NAME_SPACING,
	)
}
