package states

import "../app"
import "../ui"
import "core:strings"
import rl "vendor:raylib"

// B4's other half: the bars. Souls layout -- everything that can kill you in
// the top-left corner, everything you spend in the bottom-right, and nothing in
// the middle of the screen where the fight is.

@(private = "file")
BAR_X :: f32(28)
@(private = "file")
BAR_Y :: f32(26)
@(private = "file")
BAR_W :: f32(300)
@(private = "file")
HP_H :: f32(16)
@(private = "file")
ST_H :: f32(10)

// Bars drain instantly and refill visibly; the lag bar behind HP is the souls
// trick that makes a hit read as a hit rather than as a number changing.
@(private)
Hud_State :: struct {
	hp_lag: f32,
	// Set when a charge is spent, so the readout acknowledges it. Without this
	// the only sign the flask went off is the bar moving, and a heal you cannot
	// see costing a charge you cannot see is how a player stops trusting it.
	quench_flash: f32,
	ready:  bool,
}

QUENCH_FLASH_TIME :: f32(0.6)

hud_flash_quench :: proc() {
	hud.quench_flash = QUENCH_FLASH_TIME
}

hud_reset :: proc() {
	// `hud^`, not `hud`. These are pointers into the hot-reload store now, and
	// assigning `{}` to the pointer itself nils it -- which is a segfault the
	// next time anything draws, not a compile error.
	hud^ = {}
}

@(private = "file")
draw_bar :: proc(x, y, w, h, frac: f32, fill, back: rl.Color) {
	rl.DrawRectangleV({x - 1, y - 1}, {w + 2, h + 2}, {0, 0, 0, 190})
	rl.DrawRectangleV({x, y}, {w, h}, back)
	if frac > 0 do rl.DrawRectangleV({x, y}, {w * clamp(frac, 0, 1), h}, fill)
	// a hairline top edge, so a full bar still reads as a bar
	rl.DrawRectangleV({x, y}, {w, 1}, ui.fade_col(rl.WHITE, 0.10))
}

hud_draw :: proc(g: ^app.Game, p: ^Player, dt: f32) {
	c := g.world.character
	max_hp := f32(app.max_hp(c))
	hp := f32(g.world.hp)

	if !hud.ready {
		hud.hp_lag = hp
		hud.ready = true
	}
	// the lag bar catches up only downward, and slowly
	if hud.hp_lag > hp {
		hud.hp_lag = max(hud.hp_lag - max_hp * 0.55 * dt, hp)
	} else {
		hud.hp_lag = hp
	}

	x := BAR_X
	y := BAR_Y

	// --- health ---
	// Iron widens the bar as well as filling it, so levelling reads at a glance.
	w := BAR_W + f32(c.stats.iron) * 3
	draw_bar(x, y, w, HP_H, hud.hp_lag / max_hp, ui.COL_BLOOD, {24, 12, 12, 220})
	draw_bar(x, y, w, HP_H, hp / max_hp, {150, 40, 42, 255}, {0, 0, 0, 0})
	y += HP_H + 7

	// --- stamina ---
	// Exhaustion is the state the player must be able to read instantly, so it
	// gets its own colour rather than just an empty bar.
	sfrac := p.stamina_max > 0 ? p.stamina / p.stamina_max : 0
	fill := p.exhausted ? rl.Color{120, 92, 40, 255} : rl.Color{108, 132, 84, 255}
	draw_bar(x, y, w * 0.86, ST_H, sfrac, fill, {18, 20, 16, 220})
	if p.exhausted {
		// the release threshold, drawn as a notch you are trying to reach
		nx := x + w * 0.86 * EXHAUST_RELEASE
		rl.DrawRectangleV({nx, y - 2}, {1, ST_H + 4}, ui.fade_col(ui.COL_HOT, 0.8))
	}
	y += ST_H + 10

	// --- name and degree, small ---
	if c.name != "" {
		ui.text_at(
			rl.TextFormat(
				"%s  ·  %s",
				strings.clone_to_cstring(c.name, context.temp_allocator),
				degree_name(g.world.degree),
			),
			{x, y},
			15,
			{96, 92, 88, 255},
			1,
		)
	}

	// --- Quench charges, bottom left ---
	ss := ui.screen_size()
	qy := ss.y - 62
	q_col := ui.COL_BONE_DIM
	if hud.quench_flash > 0 {
		hud.quench_flash = max(hud.quench_flash - dt, 0)
		q_col = rl.ColorLerp(ui.COL_BONE_DIM, ui.COL_HOT, hud.quench_flash / QUENCH_FLASH_TIME)
	}
	ui.text_at(rl.TextFormat("QUENCH  %d", c.quench), {x, qy}, 17, q_col, 1.5)

	// --- Bytes, bottom right. Debt is never shown: "a debt you cannot see". ---
	label := rl.TextFormat("%d", g.world.bytes)
	lw := ui.text_width(label, 26, 2)
	ui.text_at(label, {ss.x - lw - 34, ss.y - 66}, 26, ui.COL_BONE, 2)
	ui.text_at("BYTES", {ss.x - ui.text_width("BYTES", 14, 3) - 34, ss.y - 36}, 14, ui.COL_ASH_TEXT, 3)

	// --- i-frames, debug only ---
	// Invulnerability is invisible by design; while there is nothing to be hit
	// by, this is the only way to see that the window is firing at all.
	when ODIN_DEBUG {
		if p.invulnerable {
			ui.text_at("INVULNERABLE", {x, BAR_Y + HP_H + ST_H + 34}, 15, ui.COL_TEAL, 3)
		}
	}
}

@(private = "file")
degree_name :: proc(d: app.Degree) -> cstring {
	switch d {
	case .Cinder:
		return "Cinder"
	case .Journeywright:
		return "Journeywright"
	case .Mastersmith:
		return "Mastersmith"
	}
	return "?"
}
