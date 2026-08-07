package input

import "core:fmt"
import "core:strings"
import rl "vendor:raylib"

// Human-readable names for the options screen. raylib names keys and pad
// buttons for the hardware, not for a player -- "RIGHT_FACE_DOWN" is correct
// and means nothing to anyone holding the thing.

action_label :: proc(a: Action) -> cstring {
	switch a {
	case .Nav_Up:
		return "Menu up"
	case .Nav_Down:
		return "Menu down"
	case .Nav_Left:
		return "Menu left"
	case .Nav_Right:
		return "Menu right"
	case .Confirm:
		return "Confirm"
	case .Back:
		return "Back"
	case .Move_Forward:
		return "Forward"
	case .Move_Back:
		return "Backward"
	case .Move_Left:
		return "Strafe left"
	case .Move_Right:
		return "Strafe right"
	case .Sprint:
		return "Sprint"
	case .Jump:
		return "Jump"
	case .Roll:
		return "Dodge"
	case .Attack_Light:
		return "Light attack"
	case .Flask:
		return "Quench"
	case .Lock_On:
		return "Lock on"
	case .Inventory:
		return "Pack"
	case .Pause:
		return "Pause"
	}
	return "?"
}

// Actions the player should not be able to strand themselves by unbinding.
// Losing Confirm and Back on both devices would leave the options screen with
// no way out, which is a support ticket, not a preference.
essential :: proc(a: Action) -> bool {
	return a == .Confirm || a == .Back
}

// What an on-screen prompt should call an action, as the player has it bound
// right now. Prompts that hardcode a key ("[E] take") start lying the moment
// anything is rebound -- and lie immediately if the key was never the binding,
// which is exactly how the pickup prompt shipped wrong the first time.
prompt_label :: proc(a: Action, allocator := context.temp_allocator) -> cstring {
	b := cfg.bindings[a]
	for k in b.keys {
		if k != .KEY_NULL do return key_label(k, allocator)
	}
	if b.mouse != .None do return mouse_label(b.mouse)
	if b.pad != .UNKNOWN do return pad_label(b.pad)
	return "--" // genuinely unbound; say so rather than name a key that does nothing
}

key_label :: proc(k: rl.KeyboardKey, allocator := context.temp_allocator) -> cstring {
	if k == .KEY_NULL do return "--"
	s := fmt.tprintf("%v", k)
	s = strings.to_lower(s, context.temp_allocator)
	s, _ = strings.replace_all(s, "_", " ", context.temp_allocator)
	return strings.clone_to_cstring(s, allocator)
}

mouse_label :: proc(m: Mouse_Bind) -> cstring {
	switch m {
	case .None:
		return ""
	case .Left:
		return "mouse 1"
	case .Right:
		return "mouse 2"
	case .Middle:
		return "mouse 3"
	case .Side:
		return "mouse 4"
	case .Extra:
		return "mouse 5"
	}
	return ""
}

// Face buttons get both namings, because a player knows their own pad and the
// abstract position is meaningless on its own.
pad_label :: proc(b: rl.GamepadButton) -> cstring {
	switch b {
	case .UNKNOWN:
		return "--"
	case .LEFT_FACE_UP:
		return "d-pad up"
	case .LEFT_FACE_RIGHT:
		return "d-pad right"
	case .LEFT_FACE_DOWN:
		return "d-pad down"
	case .LEFT_FACE_LEFT:
		return "d-pad left"
	case .RIGHT_FACE_UP:
		return "Y / triangle"
	case .RIGHT_FACE_RIGHT:
		return "B / circle"
	case .RIGHT_FACE_DOWN:
		return "A / cross"
	case .RIGHT_FACE_LEFT:
		return "X / square"
	case .LEFT_TRIGGER_1:
		return "LB / L1"
	case .LEFT_TRIGGER_2:
		return "LT / L2"
	case .RIGHT_TRIGGER_1:
		return "RB / R1"
	case .RIGHT_TRIGGER_2:
		return "RT / R2"
	case .MIDDLE_LEFT:
		return "select"
	case .MIDDLE:
		return "guide"
	case .MIDDLE_RIGHT:
		return "start"
	case .LEFT_THUMB:
		return "L3"
	case .RIGHT_THUMB:
		return "R3"
	}
	return "--"
}

// The keyboard column: both key slots, plus a mouse button if one is bound.
keyboard_label :: proc(a: Action) -> cstring {
	b := cfg.bindings[a]
	primary := key_label(b.keys[0])
	if b.keys[1] != .KEY_NULL {
		return rl.TextFormat("%s  /  %s", primary, key_label(b.keys[1]))
	}
	if b.mouse != .None {
		if b.keys[0] == .KEY_NULL do return mouse_label(b.mouse)
		return rl.TextFormat("%s  /  %s", primary, mouse_label(b.mouse))
	}
	return primary
}
