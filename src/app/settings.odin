package app

import "../input"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

// Settings are *config*, not save data, so they go in the config directory and
// not beside the character slots: they belong to the machine and the player's
// hands, not to a descent. Deleting every save must not cost you your bindings.
//
// Written with enum names rather than numbers -- the whole file is meant to be
// legible and hand-editable, and a raw raylib keycode is neither.

SETTINGS_VERSION :: 1

Settings :: struct {
	version: int,
	input:   input.Config,
}

@(private = "file")
settings_dir :: proc(allocator := context.allocator) -> string {
	if x := os.get_env("XDG_CONFIG_HOME", context.temp_allocator); x != "" {
		return strings.concatenate({x, "/bare_metal"}, allocator)
	}
	home := os.get_env("HOME", context.temp_allocator)
	if home == "" do home = "."
	return strings.concatenate({home, "/.config/bare_metal"}, allocator)
}

@(private = "file")
settings_path :: proc(allocator := context.allocator) -> string {
	return strings.concatenate({settings_dir(context.temp_allocator), "/settings.json"}, allocator)
}

@(private = "file")
ensure_dir :: proc(path: string) {
	for i in 1 ..< len(path) {
		if path[i] == '/' do os.make_directory(path[:i])
	}
	os.make_directory(path)
}

settings_defaults :: proc() -> Settings {
	return Settings{version = SETTINGS_VERSION, input = input.defaults()}
}

// Missing or unreadable settings are not an error -- a first run has none, and
// a corrupt file should cost the player their bindings, not their game.
settings_load :: proc(g: ^Game) {
	g.settings = settings_defaults()

	path := settings_path(context.temp_allocator)
	data, rerr := os.read_entire_file(path, context.temp_allocator)
	if rerr != nil {
		input.bind(&g.settings.input)
		return
	}

	loaded: Settings
	if json.unmarshal(data, &loaded) != nil {
		fmt.eprintfln("settings: %s did not parse; using defaults", path)
		input.bind(&g.settings.input)
		return
	}
	if loaded.version <= 0 || loaded.version > SETTINGS_VERSION {
		fmt.eprintfln("settings: version %d is not readable by this build; using defaults", loaded.version)
		input.bind(&g.settings.input)
		return
	}

	g.settings = loaded
	sanitise(&g.settings)
	input.bind(&g.settings.input)
}

settings_save :: proc(g: ^Game) -> bool {
	g.settings.version = SETTINGS_VERSION

	data, err := json.marshal(
		g.settings,
		{pretty = true, use_enum_names = true},
		context.temp_allocator,
	)
	if err != nil {
		fmt.eprintfln("settings: could not encode: %v", err)
		return false
	}

	ensure_dir(settings_dir(context.temp_allocator))
	path := settings_path(context.temp_allocator)
	if werr := os.write_entire_file(path, data); werr != nil {
		fmt.eprintfln("settings: could not write %s: %v", path, werr)
		return false
	}
	return true
}

// A hand-edited or older file can contain values that would make the game
// unplayable. Clamp the numbers, and refuse to load a file that has left the
// player with no way to confirm or cancel.
@(private = "file")
sanitise :: proc(s: ^Settings) {
	c := &s.input
	c.mouse_sens = clamp(c.mouse_sens == 0 ? 1 : c.mouse_sens, 0.1, 5)
	c.pad_look = clamp(c.pad_look == 0 ? 3.2 : c.pad_look, 0.5, 12)
	c.deadzone = clamp(c.deadzone, 0, 0.6)

	d := input.defaults()
	for a in input.Action {
		if !input.essential(a) do continue
		b := c.bindings[a]
		bound :=
			b.keys[0] != .KEY_NULL || b.keys[1] != .KEY_NULL || b.mouse != .None || b.pad != .UNKNOWN
		if !bound {
			fmt.eprintfln("settings: %v was unbound; restoring the default", a)
			c.bindings[a] = d.bindings[a]
		}
	}
}
