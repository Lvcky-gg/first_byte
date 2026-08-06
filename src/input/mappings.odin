package input

import "core:os"
import "core:strings"
import rl "vendor:raylib"

// Gamepad mappings, because a controller with no mapping reports nothing.
//
// raylib reads pad state through GLFW's gamepad layer, which only works for
// devices present in its mapping database. `glfwGetGamepadState` returns false
// for anything else and raylib leaves **every axis at zero** -- a controller
// that is detected, named correctly, and completely silent.
//
// The database is keyed by a GUID built from bus, vendor, product **and
// firmware version**. That last field is the trap: an Xbox Series pad with
// newer firmware has a GUID the bundled database has never seen, even though
// the identical controller one revision earlier is in there. Observed here:
//
//   030000005e040000120b000001050000  in the database   (version 0501)
//   030000005e040000120b000005050000  in the database   (version 0505)
//   030000005e040000120b000009050000  NOT in it         (version 0509)  <- mine
//
// So: ship the gaps. Every entry below is an existing mapping re-keyed to a
// GUID the bundled database misses. Adding one is harmless if the database
// already has it -- a later mapping simply replaces the earlier.

@(private)
EXTRA_MAPPINGS :: `030000005e040000120b000009050000,Xbox Series Controller,a:b0,b:b1,back:b6,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b8,leftshoulder:b4,leftstick:b9,lefttrigger:a2,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b10,righttrigger:a5,rightx:a3,righty:a4,start:b7,x:b2,y:b3,platform:Linux,
030000005e040000120b000007050000,Xbox Series Controller,a:b0,b:b1,back:b6,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b8,leftshoulder:b4,leftstick:b9,lefttrigger:a2,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b10,righttrigger:a5,rightx:a3,righty:a4,start:b7,x:b2,y:b3,platform:Linux,
030000005e040000120b00000b050000,Xbox Series Controller,a:b0,b:b1,back:b6,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b8,leftshoulder:b4,leftstick:b9,lefttrigger:a2,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b10,righttrigger:a5,rightx:a3,righty:a4,start:b7,x:b2,y:b3,platform:Linux,
`

// Where a player can add their own, in SDL_GameControllerDB format, without
// waiting for a build. Anyone whose pad is silent can drop a line here and it
// takes effect next launch -- which is the only fix available to them
// otherwise, and it is a fix they cannot discover on their own, so it is
// mentioned in the options screen when no pad is detected.
USER_MAPPINGS_FILE :: "gamepad_mappings.txt"

@(private)
user_mappings_path :: proc(allocator := context.temp_allocator) -> string {
	base := os.get_env("XDG_CONFIG_HOME", context.temp_allocator)
	if base == "" {
		home := os.get_env("HOME", context.temp_allocator)
		if home == "" do home = "."
		base = strings.concatenate({home, "/.config"}, context.temp_allocator)
	}
	return strings.concatenate({base, "/bare_metal/", USER_MAPPINGS_FILE}, allocator)
}

// Call once, before the first pad query.
load_mappings :: proc() {
	rl.SetGamepadMappings(EXTRA_MAPPINGS)

	path := user_mappings_path()
	if data, err := os.read_entire_file(path, context.temp_allocator); err == nil {
		text := strings.clone_to_cstring(string(data), context.temp_allocator)
		rl.SetGamepadMappings(text)
		rl.TraceLog(.INFO, "INPUT: loaded user gamepad mappings")
	}
}
