package input

import "core:math"
import "core:strings"
import rl "vendor:raylib"

// Actions, not keys.
//
// Everything the game asks about input goes through an Action, so a rebind is a
// table edit and nothing in gameplay code names a physical key. This is also
// what makes a controller possible at all: the same action resolves to a key, a
// mouse button or a pad button depending on what is plugged in.
//
// Analogue input (movement, look) is deliberately NOT an action -- a stick is
// not a button, and flattening it to one would throw away the thing that makes
// a controller feel different.

MAX_PADS :: 8

// Menu navigation comes first and is deliberately NOT rebindable. Confirm,
// back and the four directions are how you operate the options screen itself;
// letting the player reassign them is how you get a player who cannot reach the
// options screen to undo it. Only the gameplay half below is offered for
// rebinding -- see FIRST_REBINDABLE.
Action :: enum u8 {
	// menus -- fixed
	Nav_Up,
	Nav_Down,
	Nav_Left,
	Nav_Right,
	Confirm,
	Back,
	// gameplay -- rebindable from here down
	Move_Forward,
	Move_Back,
	Move_Left,
	Move_Right,
	Sprint,
	Jump,
	Roll,
	Attack_Light,
	Flask,
	Lock_On,
	Inventory,
	Pause,
}

FIRST_REBINDABLE :: Action.Move_Forward

rebindable :: proc "contextless" (a: Action) -> bool {
	return a >= FIRST_REBINDABLE
}

// raylib's MouseButton has no "unbound" value, so bindings use their own enum
// with a None at zero and convert on the way out.
Mouse_Bind :: enum u8 {
	None = 0,
	Left,
	Right,
	Middle,
	Side,
	Extra,
}

// Two keys per action because WASD and the arrows should both work without
// costing the player a binding slot.
Binding :: struct {
	keys:  [2]rl.KeyboardKey,
	mouse: Mouse_Bind,
	pad:   rl.GamepadButton,
}

Config :: struct {
	bindings:   [Action]Binding,
	mouse_sens: f32,
	pad_look:   f32, // radians/sec at full stick deflection
	invert_y:   bool,
	deadzone:   f32, // stick centre slop, as a fraction
}

Device :: enum u8 {
	Keyboard,
	Gamepad,
}

// Live config. Standalone builds and harnesses never bind, so this starts at a
// static default and works with no host -- same pattern as `states` and
// `assets`, and the same reason: a hot reload zeroes this library's globals.
@(private)
fallback: Config
cfg: ^Config

// Which device last produced input, for showing the right prompts. Not part of
// Config -- it is observed, not configured.
@(private)
last_device: Device

// Which gamepad slot we are actually reading.
//
// NOT slot 0. Linux hands GLFW every HID endpoint that looks vaguely like a
// joystick, so a wireless keyboard/mouse receiver takes the low slots and the
// real controller sits behind them -- on this machine the Xbox pad is slot 2,
// behind two Logitech receiver endpoints. Every one of them reports six axes,
// so the count cannot tell them apart either. Hence: guess by name, then let
// actual movement correct the guess.
@(private)
active_pad: i32 = -1

// Menu navigation from the left stick, with key-repeat. Without a repeat a
// held stick either fires once or scrolls a list at 60 rows a second; neither
// is usable. Values are the usual OS-ish feel.
NAV_REPEAT_FIRST :: f32(0.42)
NAV_REPEAT_NEXT :: f32(0.13)
NAV_STICK_ON :: f32(0.55) // deflection that counts as a direction
NAV_STICK_OFF :: f32(0.35) // and where it lets go again, so it cannot chatter

@(private)
nav_held: [4]bool // up, down, left, right
@(private)
nav_timer: [4]f32
@(private)
nav_pulse: [4]bool // fired this frame

bind :: proc "contextless" (c: ^Config) {
	cfg = c
}

@(init)
_init :: proc "contextless" () {
	fallback = defaults()
	cfg = &fallback
}

// Souls-ish defaults. B/circle is dodge in the fiction of the genre and cancel
// in menus, which is the same gesture, so it is deliberately both.
defaults :: proc "contextless" () -> Config {
	c := Config {
		mouse_sens = 1.0,
		pad_look   = 3.2,
		invert_y   = false,
		deadzone   = 0.18,
	}
	b := &c.bindings

	b[.Nav_Up] = {keys = {.UP, .W}, pad = .LEFT_FACE_UP}
	b[.Nav_Down] = {keys = {.DOWN, .S}, pad = .LEFT_FACE_DOWN}
	b[.Nav_Left] = {keys = {.LEFT, .A}, pad = .LEFT_FACE_LEFT}
	b[.Nav_Right] = {keys = {.RIGHT, .D}, pad = .LEFT_FACE_RIGHT}
	b[.Confirm] = {keys = {.ENTER, .SPACE}, pad = .RIGHT_FACE_DOWN}
	b[.Back] = {keys = {.ESCAPE, .BACKSPACE}, pad = .RIGHT_FACE_RIGHT}

	b[.Move_Forward] = {keys = {.W, .UP}}
	b[.Move_Back] = {keys = {.S, .DOWN}}
	b[.Move_Left] = {keys = {.A, .LEFT}}
	b[.Move_Right] = {keys = {.D, .RIGHT}}
	b[.Sprint] = {keys = {.LEFT_SHIFT, .RIGHT_SHIFT}, pad = .LEFT_THUMB}
	b[.Jump] = {keys = {.SPACE, .KEY_NULL}, pad = .RIGHT_FACE_UP}
	b[.Roll] = {keys = {.LEFT_CONTROL, .KEY_NULL}, pad = .RIGHT_FACE_RIGHT}
	// Mouse 1 on keyboard, R1 on a pad -- the souls placement on both.
	b[.Attack_Light] = {mouse = .Left, pad = .RIGHT_TRIGGER_1}
	// The flask. R on keyboard, d-pad up on a pad -- where the estus lives.
	b[.Flask] = {keys = {.R, .KEY_NULL}, pad = .LEFT_FACE_UP}
	// Middle mouse and R3, which is where every souls game puts it.
	b[.Lock_On] = {keys = {.Q, .KEY_NULL}, mouse = .Middle, pad = .RIGHT_THUMB}
	b[.Inventory] = {keys = {.I, .TAB}, pad = .MIDDLE_LEFT}
	b[.Pause] = {keys = {.ESCAPE, .KEY_NULL}, pad = .MIDDLE_RIGHT}

	return c
}

// --- polling -------------------------------------------------------------------

// Higher is more likely to be a thing with thumbsticks on it.
@(private)
pad_score :: proc(name: string) -> int {
	n := strings.to_lower(name, context.temp_allocator)
	score := 0
	for good in ([]string {
		"controller", "gamepad", "xbox", "playstation", "dualshock",
		"dualsense", "nintendo", "switch", "8bitdo", "steam", "joystick",
	}) {
		if strings.contains(n, good) do score += 10
	}
	// the endpoints that are not a controller, however they are enumerated
	for bad in ([]string{"receiver", "consumer control", "system control", "keyboard", "mouse"}) {
		if strings.contains(n, bad) do score -= 25
	}
	return score
}

// Picks the most controller-looking available slot. Called at startup and
// whenever the chosen pad disappears.
pad_rescan :: proc() {
	best := i32(-1)
	best_score := min(int)
	for i in i32(0) ..< MAX_PADS {
		if !rl.IsGamepadAvailable(i) do continue
		sc := pad_score(string(rl.GetGamepadName(i)))
		if sc > best_score {
			best_score = sc
			best = i
		}
	}
	active_pad = best
}

pad_index :: proc() -> i32 {
	return active_pad
}

pad_present :: proc() -> bool {
	return active_pad >= 0 && rl.IsGamepadAvailable(active_pad)
}

pad_name :: proc() -> cstring {
	return pad_present() ? rl.GetGamepadName(active_pad) : "none"
}

// Manual override, for when the heuristic guesses wrong. Cycles through the
// slots that are actually present.
pad_cycle :: proc(dir: int) {
	present: [dynamic]i32
	defer delete(present)
	for i in i32(0) ..< MAX_PADS {
		if rl.IsGamepadAvailable(i) do append(&present, i)
	}
	if len(present) == 0 {
		active_pad = -1
		return
	}
	at := 0
	for p, i in present {
		if p == active_pad do at = i
	}
	active_pad = present[(at + dir + len(present)) % len(present)]
}

// Any slot showing real movement wins, whatever the name said. This is what
// makes "just wiggle the stick on the pad you are holding" work.
@(private)
adopt_active_pad :: proc() {
	for i in i32(0) ..< MAX_PADS {
		if i == active_pad || !rl.IsGamepadAvailable(i) do continue
		// Axes only. Buttons are too noisy to adopt on: a keyboard's media keys
		// arrive as gamepad buttons on a HID endpoint that is not a gamepad,
		// and adopting it steals the pad away from the real controller.
		moved := false
		for ax in ([]rl.GamepadAxis{.LEFT_X, .LEFT_Y, .RIGHT_X, .RIGHT_Y}) {
			if math.abs(rl.GetGamepadAxisMovement(i, ax)) > 0.5 do moved = true
		}
		if moved {
			active_pad = i
			return
		}
	}
}

device :: proc() -> Device {
	return last_device
}

// Called once a frame. Tracks which device the player last touched, so prompts
// can follow the controller they picked up without a setting for it.
poll :: proc(dt: f32 = 0) {
	if active_pad < 0 || !rl.IsGamepadAvailable(active_pad) do pad_rescan()
	adopt_active_pad()
	poll_nav_stick(dt)

	if pad_present() {
		if rl.GetGamepadButtonPressed() != .UNKNOWN {
			last_device = .Gamepad
			return
		}
		for ax in ([]rl.GamepadAxis{.LEFT_X, .LEFT_Y, .RIGHT_X, .RIGHT_Y}) {
			if math.abs(rl.GetGamepadAxisMovement(active_pad, ax)) > 0.5 {
				last_device = .Gamepad
				return
			}
		}
	}

	// Deliberately NOT rl.GetKeyPressed(): that pops raylib's key queue, and the
	// options screen reads the same queue to capture a rebind. Polling here ate
	// the keypress before the rebind could see it, so rebinding silently did
	// nothing. Detect the keyboard from state instead of from the queue.
	if rl.GetMouseDelta() != {0, 0} {
		last_device = .Keyboard
		return
	}
	for a in Action {
		b := cfg.bindings[a]
		for k in b.keys {
			if k != .KEY_NULL && rl.IsKeyDown(k) {
				last_device = .Keyboard
				return
			}
		}
		if mb, ok := mouse_of(b.mouse); ok && rl.IsMouseButtonDown(mb) {
			last_device = .Keyboard
			return
		}
	}
}

// The left stick as four repeating directions, so menus are usable on a pad
// without binding the d-pad to anything.
@(private)
poll_nav_stick :: proc(dt: f32) {
	nav_pulse = {}
	if !pad_present() do return

	x := rl.GetGamepadAxisMovement(active_pad, .LEFT_X)
	y := rl.GetGamepadAxisMovement(active_pad, .LEFT_Y)
	// index order: up, down, left, right
	raw := [4]f32{-y, y, -x, x}

	for i in 0 ..< 4 {
		on := raw[i] > (nav_held[i] ? NAV_STICK_OFF : NAV_STICK_ON)
		if !on {
			nav_held[i] = false
			nav_timer[i] = 0
			continue
		}
		if !nav_held[i] {
			nav_held[i] = true
			nav_timer[i] = NAV_REPEAT_FIRST
			nav_pulse[i] = true
			continue
		}
		nav_timer[i] -= dt
		if nav_timer[i] <= 0 {
			nav_timer[i] = NAV_REPEAT_NEXT
			nav_pulse[i] = true
		}
	}
}

@(private)
nav_stick_pulse :: proc(a: Action) -> bool {
	#partial switch a {
	case .Nav_Up:
		return nav_pulse[0]
	case .Nav_Down:
		return nav_pulse[1]
	case .Nav_Left:
		return nav_pulse[2]
	case .Nav_Right:
		return nav_pulse[3]
	}
	return false
}

// --- queries -------------------------------------------------------------------

@(private)
mouse_of :: proc(m: Mouse_Bind) -> (rl.MouseButton, bool) {
	switch m {
	case .None:
		return {}, false
	case .Left:
		return .LEFT, true
	case .Right:
		return .RIGHT, true
	case .Middle:
		return .MIDDLE, true
	case .Side:
		return .SIDE, true
	case .Extra:
		return .EXTRA, true
	}
	return {}, false
}

down :: proc(a: Action) -> bool {
	b := cfg.bindings[a]
	for k in b.keys {
		if k != .KEY_NULL && rl.IsKeyDown(k) do return true
	}
	if mb, ok := mouse_of(b.mouse); ok && rl.IsMouseButtonDown(mb) do return true
	if b.pad != .UNKNOWN && pad_present() && rl.IsGamepadButtonDown(active_pad, b.pad) do return true
	return false
}

pressed :: proc(a: Action) -> bool {
	if nav_stick_pulse(a) do return true
	b := cfg.bindings[a]
	for k in b.keys {
		if k != .KEY_NULL && rl.IsKeyPressed(k) do return true
	}
	if mb, ok := mouse_of(b.mouse); ok && rl.IsMouseButtonPressed(mb) do return true
	if b.pad != .UNKNOWN && pad_present() && rl.IsGamepadButtonPressed(active_pad, b.pad) do return true
	return false
}

@(private)
deadzoned :: proc(v: f32) -> f32 {
	dz := cfg.deadzone
	if math.abs(v) < dz do return 0
	// rescale so the axis still reaches 1 after the dead zone is removed --
	// otherwise a large dead zone quietly caps the player's top speed
	return (v - math.sign(v) * dz) / (1 - dz)
}

// Movement intent. x is right, y is forward. Digital keys give a unit vector;
// the stick gives whatever the player is actually asking for, which is the
// whole reason to support a pad.
move_axis :: proc() -> (out: rl.Vector2) {
	if down(.Move_Right) do out.x += 1
	if down(.Move_Left) do out.x -= 1
	if down(.Move_Forward) do out.y += 1
	if down(.Move_Back) do out.y -= 1

	if pad_present() {
		sx := deadzoned(rl.GetGamepadAxisMovement(active_pad, .LEFT_X))
		sy := deadzoned(rl.GetGamepadAxisMovement(active_pad, .LEFT_Y))
		if sx != 0 || sy != 0 {
			out.x += sx
			out.y -= sy // raylib's stick Y is negative-up
		}
	}

	if l := math.sqrt(out.x * out.x + out.y * out.y); l > 1 {
		out.x /= l
		out.y /= l
	}
	return
}

// Camera look for this frame, in the same units the camera already used for
// mouse delta. The stick is scaled by dt because it is a rate, not a delta --
// mixing the two up is why stick look so often feels wrong.
look_delta :: proc(dt: f32) -> (out: rl.Vector2) {
	m := rl.GetMouseDelta()
	out = {m.x * cfg.mouse_sens, m.y * cfg.mouse_sens}

	if pad_present() {
		rx := deadzoned(rl.GetGamepadAxisMovement(active_pad, .RIGHT_X))
		ry := deadzoned(rl.GetGamepadAxisMovement(active_pad, .RIGHT_Y))
		// squared response: fine aim near centre, fast flicks at the edge
		out.x += rx * math.abs(rx) * cfg.pad_look * dt * 100
		out.y += ry * math.abs(ry) * cfg.pad_look * dt * 100
	}

	if cfg.invert_y do out.y = -out.y
	return
}

// Unfiltered stick values, for diagnostics. Deliberately skips the dead zone:
// the point is to see what the hardware is actually sending.
raw_sticks :: proc() -> (lx, ly, rx, ry: f32) {
	if !pad_present() do return
	return rl.GetGamepadAxisMovement(active_pad, .LEFT_X),
		rl.GetGamepadAxisMovement(active_pad, .LEFT_Y),
		rl.GetGamepadAxisMovement(active_pad, .RIGHT_X),
		rl.GetGamepadAxisMovement(active_pad, .RIGHT_Y)
}

// --- rebinding -------------------------------------------------------------------

// Empties raylib's key queue. Called when a capture begins so the very
// keypress that opened the capture cannot immediately be bound to itself.
// raylib clears the queue each frame anyway, which makes this belt and braces
// -- but the failure it guards against is binding ENTER to everything.
flush_keys :: proc() {
	for rl.GetKeyPressed() != .KEY_NULL {}
}

// The next key/button the player presses, for the options screen. Returns
// false when nothing was pressed this frame.
capture_key :: proc() -> (rl.KeyboardKey, bool) {
	k := rl.GetKeyPressed()
	return k, k != .KEY_NULL
}

capture_mouse :: proc() -> (Mouse_Bind, bool) {
	if rl.IsMouseButtonPressed(.LEFT) do return .Left, true
	if rl.IsMouseButtonPressed(.RIGHT) do return .Right, true
	if rl.IsMouseButtonPressed(.MIDDLE) do return .Middle, true
	return .None, false
}

capture_pad :: proc() -> (rl.GamepadButton, bool) {
	if !pad_present() do return .UNKNOWN, false
	b := rl.GetGamepadButtonPressed()
	return b, b != .UNKNOWN
}

// Binding a key that another action already owns clears it there. Silently
// leaving a duplicate is worse: the player rebinds Jump to E, and Interact
// still fires too, and nothing on screen explains why.
set_key :: proc(a: Action, slot: int, k: rl.KeyboardKey) {
	if k != .KEY_NULL {
		for other in Action {
			if other == a do continue
			for i in 0 ..< 2 {
				if cfg.bindings[other].keys[i] == k do cfg.bindings[other].keys[i] = .KEY_NULL
			}
		}
	}
	cfg.bindings[a].keys[clamp(slot, 0, 1)] = k
}

set_pad :: proc(a: Action, b: rl.GamepadButton) {
	if b != .UNKNOWN {
		for other in Action {
			if other != a && cfg.bindings[other].pad == b do cfg.bindings[other].pad = .UNKNOWN
		}
	}
	cfg.bindings[a].pad = b
}

set_mouse :: proc(a: Action, m: Mouse_Bind) {
	if m != .None {
		for other in Action {
			if other != a && cfg.bindings[other].mouse == m do cfg.bindings[other].mouse = .None
		}
	}
	cfg.bindings[a].mouse = m
}

reset_defaults :: proc() {
	cfg^ = defaults()
}
