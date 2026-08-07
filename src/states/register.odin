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

	g.states[.Splash] = {
		id     = .Splash,
		name   = "studio",
		enter  = splash_enter,
		update = splash_update,
		draw   = splash_draw,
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
		enter   = options_enter,
		// settings are written on the way out, not on every keystroke
		exit    = options_exit,
		update  = options_update,
		draw    = options_draw,
	}

	g.states[.Inventory] = {
		id      = .Inventory,
		name    = "the pack",
		overlay = true, // the zone keeps drawing behind it
		enter   = inventory_enter,
		update  = inventory_update,
		draw    = inventory_draw,
	}

	g.states[.Forge] = {
		id      = .Forge,
		name    = "the forge",
		overlay = true, // you are still sat in the zone
		enter   = forge_enter,
		update  = forge_update,
		draw    = forge_draw,
	}

	g.states[.Pause] = {
		id      = .Pause,
		name    = "pause",
		overlay = true,
		update  = pause_update,
		draw    = pause_draw,
	}

	// --- the new-descent flow, in the order it is walked ---
	g.states[.Save_Slots] = {
		id     = .Save_Slots,
		name   = "descents",
		enter  = save_slots_enter,
		update = save_slots_update,
		draw   = save_slots_draw,
	}

	g.states[.Class_Select] = {
		id     = .Class_Select,
		name   = "class select",
		enter  = class_select_enter,
		update = class_select_update,
		draw   = class_select_draw,
	}

	g.states[.Creation] = {
		id     = .Creation,
		name   = "creation",
		enter  = creation_enter,
		update = creation_update,
		draw   = creation_draw,
	}

	g.states[.Cutscene] = {
		id     = .Cutscene,
		name   = "cutscene",
		enter  = cutscene_enter,
		exit   = cutscene_exit,
		update = cutscene_update,
		draw   = cutscene_draw,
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
