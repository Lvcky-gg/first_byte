package states

import "../app"

// The one place the machine learns what states exist. Levels are registered in
// a loop because they all share the same procs -- adding a zone means adding an
// enum value in app and a row in `levels`, nothing here.
register :: proc(g: ^app.Game) {
	g.states[.None] = {
		id   = .None,
		name = "none",
	}

	g.states[.Main_Menu] = {
		id     = .Main_Menu,
		name   = "main menu",
		enter  = menu_enter,
		update = menu_update,
		draw   = menu_draw,
	}

	g.states[.Options] = {
		id      = .Options,
		name    = "options",
		overlay = true,
		update  = options_update,
		draw    = options_draw,
	}

	g.states[.Pause] = {
		id      = .Pause,
		name    = "pause",
		overlay = true,
		update  = pause_update,
		draw    = pause_draw,
	}

	for id in app.FIRST_LEVEL ..= app.LAST_LEVEL {
		g.states[id] = {
			id     = id,
			name   = levels[id].name,
			enter  = level_enter,
			exit   = level_exit,
			update = level_update,
			draw   = level_draw,
		}
	}
}
