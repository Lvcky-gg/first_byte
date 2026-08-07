package ui

import "../input"
import rl "vendor:raylib"

// Menu navigation, resolved through the rebindable action map. These stay as
// named helpers because every menu in the game reads better for them, but the
// keys behind them are now the player's to choose -- including on a pad.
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

nav_down :: proc() -> bool {return input.pressed(.Nav_Down)}
nav_up :: proc() -> bool {return input.pressed(.Nav_Up)}
nav_left :: proc() -> bool {return input.pressed(.Nav_Left)}
nav_right :: proc() -> bool {return input.pressed(.Nav_Right)}
nav_confirm :: proc() -> bool {return input.pressed(.Confirm)}
nav_back :: proc() -> bool {return input.pressed(.Back)}
nav_inventory :: proc() -> bool {return input.pressed(.Inventory)}
