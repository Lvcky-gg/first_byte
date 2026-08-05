package ui

import rl "vendor:raylib"

// Menus accept both arrows and WASD; this keeps the call sites from repeating
// the pair everywhere. A real rebindable action map replaces this once there is
// actual movement to bind.
key_pressed_any :: proc(keys: ..rl.KeyboardKey) -> bool {
	for k in keys {
		if rl.IsKeyPressed(k) do return true
	}
	return false
}

key_down_any :: proc(keys: ..rl.KeyboardKey) -> bool {
	for k in keys {
		if rl.IsKeyDown(k) do return true
	}
	return false
}

nav_down :: proc() -> bool {return key_pressed_any(.DOWN, .S)}
nav_up :: proc() -> bool {return key_pressed_any(.UP, .W)}
nav_confirm :: proc() -> bool {return key_pressed_any(.ENTER, .SPACE)}
nav_back :: proc() -> bool {return key_pressed_any(.ESCAPE, .BACKSPACE)}
