package states

import "../app"
import "../input"
import "../ui"
import rl "vendor:raylib"

// The controls screen. Two columns -- keyboard/mouse and gamepad -- because the
// player has both hands on one of them and needs to see which one they are
// editing. Rebinding is: select a row, confirm, press the thing you want.
//
// Saves on the way out rather than on every keystroke: a rebind session is one
// decision, not twelve, and writing the file mid-capture would persist a
// half-finished state if the game died.

@(private)
Options_State :: struct {
	cursor:    int, // over the flattened list: bindings first, then sliders
	capturing: bool,
	cap_action: input.Action,
	cap_pad:   bool, // capturing a pad button rather than a key
	dirty:     bool,
	embers:    ui.Embers,
	notice:    cstring,
	notice_t:  f32,
}

// Only the gameplay actions are listed. Menu navigation is fixed on purpose --
// rebinding Confirm is how a player locks themselves out of this screen.
@(private = "file")
ACTION_COUNT :: len(input.Action) - int(input.FIRST_REBINDABLE)

@(private = "file")
nth_action :: proc(i: int) -> input.Action {
	return input.Action(i + int(input.FIRST_REBINDABLE))
}
// bindings, then the pad selector, the four tunables, and reset
@(private = "file")
EXTRA_ROWS :: 6 // pad selector, four tunables, reset
@(private = "file")
ROW_COUNT :: ACTION_COUNT + EXTRA_ROWS

@(private = "file")
row_action :: proc(row: int) -> (input.Action, bool) {
	if row < 0 || row >= ACTION_COUNT do return {}, false
	return nth_action(row), true
}

options_enter :: proc(g: ^app.Game) {
	opts.cursor = 0
	opts.capturing = false
	opts.dirty = false
	opts.embers.ready = false
	opts.notice = ""
	opts.notice_t = 0
}

// Persist on leaving. Nothing else in the game writes settings, so this is the
// single point where the file changes.
options_exit :: proc(g: ^app.Game) {
	if opts.dirty do app.settings_save(g)
	opts.dirty = false
}

@(private = "file")
say :: proc(msg: cstring) {
	opts.notice = msg
	opts.notice_t = 2.4
}

options_update :: proc(g: ^app.Game, dt: f32) {
	ui.embers_update(&opts.embers, dt, g.time)
	if opts.notice_t > 0 do opts.notice_t = max(opts.notice_t - dt, 0)
	if !app.accepts_input(g) do return

	// --- capture mode owns every input while it is on ---
	if opts.capturing {
		// Escape always cancels, and is never itself captured -- otherwise the
		// player can bind Escape to something and lose their way out.
		if rl.IsKeyPressed(.ESCAPE) {
			opts.capturing = false
			say("cancelled")
			return
		}
		if opts.cap_pad {
			if b, got := input.capture_pad(); got {
				input.set_pad(opts.cap_action, b)
				opts.capturing = false
				opts.dirty = true
				say(rl.TextFormat("bound to %s", input.pad_label(b)))
			}
			return
		}
		if k, got := input.capture_key(); got {
			input.set_key(opts.cap_action, 0, k)
			opts.capturing = false
			opts.dirty = true
			say(rl.TextFormat("bound to %s", input.key_label(k)))
			return
		}
		if m, got := input.capture_mouse(); got {
			input.set_mouse(opts.cap_action, m)
			opts.capturing = false
			opts.dirty = true
			say(rl.TextFormat("bound to %s", input.mouse_label(m)))
		}
		return
	}

	// --- navigation ---
	if ui.nav_down() do opts.cursor = (opts.cursor + 1) % ROW_COUNT
	if ui.nav_up() do opts.cursor = (opts.cursor - 1 + ROW_COUNT) % ROW_COUNT

	if ui.nav_back() {
		app.pop_state(g)
		return
	}

	// left/right adjust the tunables in place; no submenu for a number
	adj: f32 = 0
	if ui.nav_right() do adj = 1
	if ui.nav_left() do adj = -1

	c := input.cfg
	switch opts.cursor - ACTION_COUNT {
	case 0:
		// Which physical pad to read. The heuristic is a guess, and on a desk
		// with a wireless receiver it is a guess that can be wrong, so the
		// player gets the final say.
		if adj != 0 do input.pad_cycle(int(adj))
	case 1:
		if adj != 0 {
			c.mouse_sens = clamp(c.mouse_sens + adj * 0.05, 0.1, 5)
			opts.dirty = true
		}
	case 2:
		if adj != 0 {
			c.pad_look = clamp(c.pad_look + adj * 0.2, 0.5, 12)
			opts.dirty = true
		}
	case 3:
		if adj != 0 || ui.nav_confirm() {
			c.invert_y = !c.invert_y
			opts.dirty = true
		}
	case 4:
		if adj != 0 {
			c.deadzone = clamp(c.deadzone + adj * 0.02, 0, 0.6)
			opts.dirty = true
		}
	case 5:
		if ui.nav_confirm() {
			input.reset_defaults()
			opts.dirty = true
			say("controls restored to defaults")
		}
	case:
		// a binding row
		if a, ok := row_action(opts.cursor); ok && ui.nav_confirm() {
			// Which column gets rebound follows the device the player is using,
			// so a pad user editing with a pad never has to reach for the mouse.
			opts.capturing = true
			opts.cap_action = a
			opts.cap_pad = input.device() == .Gamepad
			input.flush_keys() // do not bind the key that opened the capture
		}
	}
}

options_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	// Near-opaque. At 215 the title screen behind this bled straight through the
	// binding columns and the whole screen was hard to read; a controls list is
	// dense text and needs a plate under it, not a wash.
	rl.DrawRectangleV({0, 0}, ss, {5, 4, 6, 255})
	ui.draw_vignette(0.40)

	x: f32 = 88
	y := ss.y * 0.07
	col_key := x + 300
	col_pad := x + 520
	wide := ss.x > 900

	// The list is nineteen rows and the window is resizable, so the row height
	// is derived from what is actually available rather than assumed. At 720p
	// a fixed 26px step runs "Restore defaults" straight into the hint line.
	HEADER :: f32(114)
	FOOTER :: f32(74)
	step := clamp((ss.y * 0.93 - y - HEADER - FOOTER) / f32(ROW_COUNT), 16, 26)

	ui.text_at("CONTROLS", {x, y}, 40, ui.COL_BONE, 5)
	y += 52
	ui.draw_rule(x, y, min(620, ss.x - x * 2), ui.fade_col(ui.COL_EMBER, 0.6))
	y += 14

	// which device is live, and what it is
	dev: cstring = input.device() == .Gamepad ? "gamepad" : "keyboard + mouse"
	ui.text_at(
		rl.TextFormat("active device: %s", dev),
		{x, y},
		16,
		{140, 134, 128, 255},
		1,
	)
	y += 26

	if wide {
		ui.text_at("KEYBOARD / MOUSE", {col_key, y}, 15, ui.COL_ASH_TEXT, 2)
		ui.text_at("GAMEPAD", {col_pad, y}, 15, ui.COL_ASH_TEXT, 2)
	}
	y += 22

	// --- binding rows ---
	for row in 0 ..< ACTION_COUNT {
		a := nth_action(row)
		sel := row == opts.cursor
		colr := sel ? ui.COL_HOT : ui.COL_BONE_DIM
		if sel {
			glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
			rl.DrawRectangleRec({x - 14, y - 3, 3, 22}, ui.fade_col(ui.COL_EMBER, glow))
		}
		ui.text_at(input.action_label(a), {x, y}, 18, colr)

		if wide {
			capturing_here := opts.capturing && opts.cap_action == a
			kb: cstring = capturing_here && !opts.cap_pad ? "press a key..." : input.keyboard_label(a)
			pd: cstring =
				capturing_here && opts.cap_pad ? "press a button..." : input.pad_label(input.cfg.bindings[a].pad)
			ui.text_at(
				kb,
				{col_key, y + 1},
				16,
				capturing_here && !opts.cap_pad ? ui.COL_HOT : {176, 168, 158, 255},
				1,
			)
			ui.text_at(
				pd,
				{col_pad, y + 1},
				16,
				capturing_here && opts.cap_pad ? ui.COL_HOT : {176, 168, 158, 255},
				1,
			)
		}
		y += step
	}

	y += step * 0.5

	// --- tunables ---
	c := input.cfg
	pad_row := opts.cursor - ACTION_COUNT == 0
	if pad_row {
		glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
		rl.DrawRectangleRec({x - 14, y - 3, 3, 22}, ui.fade_col(ui.COL_EMBER, glow))
	}
	ui.text_at("Gamepad", {x, y}, 18, pad_row ? ui.COL_HOT : ui.COL_BONE_DIM)
	if wide {
		label :=
			input.pad_present() \
			? rl.TextFormat("[%d]  %s", input.pad_index(), input.pad_name()) \
			: cstring("none detected")
		ui.text_at(label, {col_key, y + 1}, 16, {176, 168, 158, 255}, 1)
	}
	// A pad that is plugged in but has no mapping reads as silent, and there is
	// no way for the player to guess that -- so say where the fix lives.
	if wide && !input.pad_present() {
		ui.text_at(
			rl.TextFormat("add a mapping to ~/.config/bare_metal/%s", input.USER_MAPPINGS_FILE),
			{col_key, y + step * 0.75},
			14,
			{104, 99, 94, 255},
			1,
		)
	}
	y += step

	// Live stick values. A controller that is detected but silent looks exactly
	// like a controller that is not there, until you can see the numbers move.
	if wide && input.pad_present() {
		lx, ly, rx, ry := input.raw_sticks()
		live := lx != 0 || ly != 0 || rx != 0 || ry != 0
		ui.text_at("  sticks", {x, y}, 15, {110, 105, 100, 255}, 1)
		ui.text_at(
			rl.TextFormat("L %+.2f %+.2f    R %+.2f %+.2f", lx, ly, rx, ry),
			{col_key, y + 1},
			15,
			live ? ui.COL_TEAL : rl.Color{110, 105, 100, 255},
			1,
		)
		y += step
	}

	draw_slider(g, "Mouse sensitivity", rl.TextFormat("%.2f", c.mouse_sens), (c.mouse_sens - 0.1) / 4.9, x, &y, step, opts.cursor - ACTION_COUNT == 1, col_key, wide)
	draw_slider(g, "Stick look speed", rl.TextFormat("%.1f", c.pad_look), (c.pad_look - 0.5) / 11.5, x, &y, step, opts.cursor - ACTION_COUNT == 2, col_key, wide)
	draw_slider(g, "Invert look Y", c.invert_y ? "yes" : "no", c.invert_y ? 1 : 0, x, &y, step, opts.cursor - ACTION_COUNT == 3, col_key, wide)
	draw_slider(g, "Stick dead zone", rl.TextFormat("%.0f%%", c.deadzone * 100), c.deadzone / 0.6, x, &y, step, opts.cursor - ACTION_COUNT == 4, col_key, wide)

	y += step * 0.3
	rsel := opts.cursor - ACTION_COUNT == 5
	if rsel {
		glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
		rl.DrawRectangleRec({x - 14, y - 3, 3, 22}, ui.fade_col(ui.COL_EMBER, glow))
	}
	ui.text_at("Restore defaults", {x, y}, 18, rsel ? ui.COL_BLOOD : ui.COL_BONE_DIM)

	// The notice rides above the hint rather than after the list, so it cannot
	// be pushed off the bottom by a taller row count later.
	if opts.notice_t > 0 && opts.notice != "" {
		ui.text_at(
			opts.notice,
			{x, ss.y - 72},
			16,
			ui.fade_col(ui.COL_TEAL, min(opts.notice_t, 1)),
			1,
		)
	}

	hint: cstring =
		opts.capturing \
		? "press any key or button to bind    [ESC] cancel" \
		: "[W/S] choose   [A/D] adjust   [ENTER] rebind   [ESC] back (saves)"
	ui.text_at(hint, {x, ss.y - 48}, 16, ui.COL_ASH_TEXT, 1)
}

@(private = "file")
draw_slider :: proc(
	g: ^app.Game,
	label: cstring,
	value: cstring,
	frac: f32,
	x: f32,
	y: ^f32,
	step: f32,
	sel: bool,
	col_val: f32,
	wide: bool,
) {
	if sel {
		glow := 0.5 + 0.5 * ui.pulse(g.time, 3.0)
		rl.DrawRectangleRec({x - 14, y^ - 3, 3, 22}, ui.fade_col(ui.COL_EMBER, glow))
	}
	ui.text_at(label, {x, y^}, 18, sel ? ui.COL_HOT : ui.COL_BONE_DIM)
	if wide {
		bw: f32 = 150
		by := y^ + 9
		rl.DrawRectangleV({col_val, by}, {bw, 2}, {48, 45, 43, 255})
		rl.DrawRectangleV({col_val, by}, {bw * clamp(frac, 0, 1), 2}, ui.fade_col(ui.COL_EMBER, sel ? 1 : 0.6))
		ui.text_at(value, {col_val + bw + 18, y^ + 1}, 17, {176, 168, 158, 255}, 1)
	}
	y^ += step
}
