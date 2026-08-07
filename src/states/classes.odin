package states

import "../app"
import "../assets"
import "../ui"
import rl "vendor:raylib"

// The three starting classes are the three forged archetypes the design bible
// names as open threads in §12 -- the from-scratch longsword, the cabled whip,
// the rune-caster. They are *former trades*, not degrees: every character
// begins at Cinder regardless, because the bible is explicit that you start
// with a bare file and no name the world will read.
//
// Same shape as `levels`: content is a table, the screens are shared procs, so
// adding or retuning a class is a row edit.

Class_Info :: struct {
	name:    cstring,
	epithet: cstring,
	fiction: cstring,
	weapon:  cstring, // what they come down holding
	tint:    rl.Color,
	stats:   app.Stats,
	quench:  int,
	model:   assets.Model_Id, // the body worn in a zone
	// What they come down actually holding. `weapon` above is the fiction of it;
	// this is the item that ends up in the pack and in the hand.
	start:   app.Item_Id,
}

classes := [app.Class_Id]Class_Info {
	.None = {},
	.Hammerhand = {
		name = "Hammerhand",
		epithet = "you have struck metal before",
		fiction = "A smith's arms and a smith's patience. You have made a thing that held, once, and you remember the weight of it.",
		weapon = "a from-scratch longsword, unlovely and yours",
		tint = ui.COL_EMBER,
		stats = {iron = 12, temper = 11, edge = 13, charge = 8, reading = 6, grace = 0},
		quench = 4,
		model = .Chr_Player, // still the greybox blockout
		start = .Wpn_Smiths_Blade,
	},
	.Wireweaver = {
		name = "Wireweaver",
		epithet = "you have spliced a live line",
		fiction = "You worked the cable-runs where the Cathedral grafts still hum. Quick hands, and the sense to let go before the surge.",
		weapon = "a cabled whip, coiled and still warm",
		tint = ui.COL_HOT,
		stats = {iron = 9, temper = 13, edge = 8, charge = 14, reading = 7, grace = 0},
		quench = 4,
		model = .Chr_Wireweaver,
		start = .Wpn_Cabled_Whip,
	},
	.Runereader = {
		name = "Runereader",
		epithet = "you have read what others recite",
		fiction = "You learned the shapes on the blade before you could lift one. It has made you frail and it has made you dangerous.",
		weapon = "a short blade cut with three runes you can actually read",
		tint = ui.COL_TEAL,
		stats = {iron = 7, temper = 9, edge = 7, charge = 9, reading = 15, grace = 0},
		quench = 3,
		model = .Chr_Runereader,
		start = .Wpn_Rune_Blade,
	},
}

// A harness, a debug jump, or a save written before classes had bodies has no
// class model; it still needs something to draw.
class_body :: proc(c: app.Class_Id) -> assets.Model_Id {
	if m := classes[c].model; m != .None do return m
	return .Chr_Player
}

// The starting gift. One irreversible choice made before the world has taught
// the player anything -- which is exactly why the Borrowed Trinket belongs
// here. It is the strongest opener on the list and the only one that starts a
// Debt, and the player has no way yet to know that the second half matters.
Gift_Info :: struct {
	name:    cstring,
	fiction: cstring,
	effect:  cstring, // stated plainly, except where the doctrine says otherwise
	bytes:   int,
	quench:  int,
	debt:    int,
	// A gift that is a physical object goes into the pack, so the player can
	// look at it and read what it says. That is where the Debt is legible.
	item:    app.Item_Id,
}

gifts := [app.Gift_Id]Gift_Info {
	.Nothing = {
		name = "Nothing",
		fiction = "You come down with a bare file and empty hands. It is the only clean place to start.",
		effect = "no gift",
	},
	.Kindling = {
		name = "Kindling",
		fiction = "Dry splint-wood for a cold forge. Enough to coax one more charge out of the Quench.",
		effect = "+1 Quench charge",
		quench = 1,
	},
	.Byte_Purse = {
		name = "Purse of Bytes",
		fiction = "Someone's unspent allocation, never reclaimed. It spends the same.",
		effect = "+500 Bytes",
		bytes = 500,
	},
	.Borrowed_Trinket = {
		name = "Borrowed Trinket",
		fiction = "A Vendored charm, offered kindly, by someone who did not stay to explain it. It works immediately. You cannot read a line of it.",
		// The Debt is real and deliberately not listed. "A debt you cannot see."
		effect = "+1200 Bytes, +1 Quench charge",
		bytes = 1200,
		quench = 1,
		debt = 900,
		item = .Trk_Borrowed_Charm,
	},
}

// Everything a new descent needs, applied in one place so the creation screen
// and any future "restart" path cannot drift apart.
begin_descent :: proc(g: ^app.Game, name: string, class: app.Class_Id, gift: app.Gift_Id) {
	ci := classes[class]
	gi := gifts[gift]

	g.world = {}
	g.world.character = app.Character {
		name   = name,
		class  = class,
		gift   = gift,
		level  = 1,
		stats  = ci.stats,
		quench = ci.quench + gi.quench,
	}
	g.world.hp = app.max_hp(g.world.character)
	g.world.bytes = gi.bytes
	g.world.debt = gi.debt // hidden from the player; only Reading or a Keeper shows it
	g.world.degree = .Cinder
	g.world.location = .Bridge
	ensure_starting_kit(g)
}
