package states

import "../app"
import "../assets"
import "../ui"
import rl "vendor:raylib"

// Every item in the game, as content. Same shape as `levels`, `classes` and
// `gifts`: the table is the content, the screens are shared procs, so adding or
// retuning an item is a row edit.
//
// `fiction` is load-bearing, not decoration. This is a FromSoft-shaped game and
// a large part of the lore lives in item descriptions rather than in dialogue --
// the doctrine, the Debt and what the Church actually did are all meant to be
// readable off the things you pick up. Write them as if they are the only place
// a player will ever learn it, because for most players they are.

Item_Info :: struct {
	name:      cstring,
	fiction:   cstring, // what the player reads. Carries the lore.
	effect:    cstring, // stated plainly, except where the doctrine says otherwise
	kind:      app.Item_Kind,
	tint:      rl.Color,
	// Held weight. Feeds equip load, which taxes the roll -- see player.odin.
	// Only equipped items are ever weighed; a pack is not a burden in this game,
	// because a pack you are punished for opening is a pack you never open.
	weight:    f32,
	stack_max: int,
	// What the hand actually holds, drawn at the rig's sk_weapon_r socket.
	model:     assets.Model_Id,
	// How the model sits in the fist, in degrees about the socket's own axes.
	// -90 about X is the greybox weapon convention: those models run along +Y
	// from a grip at the origin, and the socket points down out of the fist, so
	// this is what makes a weapon hang at the side instead of jutting forward.
	// Per-item because a weapon authored to another convention will differ.
	grip_rot:  rl.Vector3,
	grip_off:  rl.Vector3,
	// Weapons only: what the moveset asks of the character.
	damage:    int,
	stamina:   f32, // per light swing
}

items := [app.Item_Id]Item_Info {
	.None = {},

	// --- weapons ------------------------------------------------------------
	.Wpn_Smiths_Blade = {
		name = "Smith's Blade",
		fiction = "Forged from scratch, by someone who had never been taught how. The edge is uneven and holds anyway. Every line of it is yours to read.",
		effect = "a longsword, unlovely and yours",
		kind = .Weapon,
		tint = ui.COL_EMBER,
		weight = 6.5,
		stack_max = 1,
		model = .Wpn_Smiths_Blade,
		grip_rot = {-90, 0, 0},
		damage = 42,
		stamina = 18,
	},
	// Both of these carry greybox blockouts, not art. Two of the three classes
	// were starting with empty hands, which reads as a bug rather than as
	// missing art -- a blockout in the fist is honest and testable.
	.Wpn_Cabled_Whip = {
		name = "Cabled Whip",
		fiction = "A live line, coiled and still warm. You spliced it yourself, which is why you know exactly how far you can trust it.",
		effect = "reaches further than it has any right to",
		kind = .Weapon,
		tint = ui.COL_HOT,
		weight = 3.5,
		stack_max = 1,
		model = .Wpn_Cabled_Whip,
		grip_rot = {-90, 0, 0},
		damage = 31,
		stamina = 14,
	},
	.Wpn_Rune_Blade = {
		name = "Rune Blade",
		fiction = "A short blade cut with three runes. You can read all three. The first is a name, the second is a date, and the third is an apology.",
		effect = "light, and it answers Reading",
		kind = .Weapon,
		tint = ui.COL_TEAL,
		weight = 2.5,
		stack_max = 1,
		model = .Wpn_Rune_Blade,
		grip_rot = {-90, 0, 0},
		damage = 27,
		stamina = 12,
	},
	.Wpn_Forge_Hammer = {
		name = "Forge Hammer",
		fiction = "Not a weapon. A tool that has been swung at something other than metal often enough that the difference stopped mattering.",
		effect = "slow, heavy, and honest about it",
		kind = .Weapon,
		tint = ui.COL_EMBER,
		weight = 11.0,
		stack_max = 1,
		model = .Wpn_Forge_Hammer,
		grip_rot = {-90, 0, 0},
		damage = 68,
		stamina = 31,
	},

	// --- trinkets -----------------------------------------------------------
	.Trk_Borrowed_Charm = {
		name = "Borrowed Charm",
		// The Debt is real and deliberately not listed, exactly as in `gifts`.
		// "A debt you cannot see."
		fiction = "Vendored work. It was pressed into your hand with a kindness that did not stay to explain itself. It works immediately. You cannot read a line of it.",
		effect = "the Quench comes back fuller",
		kind = .Trinket,
		tint = ui.COL_BLOOD,
		weight = 0.5,
		stack_max = 1,
	},

	// --- consumables --------------------------------------------------------
	.Csm_Kindling = {
		name = "Kindling",
		fiction = "Dry splint-wood, cut short. A cold forge will take it and give back one more swallow than it should.",
		effect = "restores 1 Quench charge",
		kind = .Consumable,
		tint = ui.COL_HOT,
		weight = 0.2,
		stack_max = 10,
	},
	.Csm_Solder_Draught = {
		name = "Solder Draught",
		fiction = "Drink it and the seams close. The Church calls this grace. The Smiths who make it call it solder, and charge accordingly.",
		effect = "restores 180 HP",
		kind = .Consumable,
		tint = ui.COL_BONE,
		weight = 0.3,
		stack_max = 10,
	},

	// --- materials ----------------------------------------------------------
	.Mat_Scrap_Iron = {
		name = "Scrap Iron",
		fiction = "Torn from something that was load-bearing until recently. The Church builds on borrowed ground; this is what the ground was.",
		effect = "spent at a Forge",
		kind = .Material,
		tint = ui.COL_ASH_TEXT,
		weight = 0.4,
		stack_max = 99,
	},
	.Mat_Cold_Solder = {
		name = "Cold Solder",
		fiction = "A grey bead that never fully set. Grafts made with it hold for years and fail all at once.",
		effect = "spent at a Forge",
		kind = .Material,
		tint = ui.COL_ASH_TEXT,
		weight = 0.1,
		stack_max = 99,
	},

	// --- key items ----------------------------------------------------------
	.Key_Fogged_Sigil = {
		name = "Fogged Sigil",
		fiction = "A gate-mark, half readable. Whoever cut it meant it to be understood by someone. That someone is not you, and it opens anyway.",
		effect = "opens what the fog holds shut",
		kind = .Key,
		tint = ui.COL_TEAL,
		weight = 0,
		stack_max = 1,
	},
}

// --- helpers the screens and the world share ----------------------------------

item_kind :: proc(id: app.Item_Id) -> app.Item_Kind {
	return items[id].kind
}

// Key items are the one thing a player may never lose: a gate that cannot be
// reopened is a softlock, and this game has one-way shortcuts in it.
item_droppable :: proc(id: app.Item_Id) -> bool {
	return id != .None && items[id].kind != .Key
}

// Which slot an item wants, or false if it is not equipment at all.
item_slot :: proc(id: app.Item_Id) -> (app.Equip_Slot, bool) {
	#partial switch items[id].kind {
	case .Weapon:
		return .Weapon, true
	case .Trinket:
		return .Trinket, true
	}
	return .Weapon, false
}

// Adds through the table's stack limit, so callers never have to know it.
give_item :: proc(g: ^app.Game, id: app.Item_Id, count := 1) -> int {
	return app.inv_add(&g.world.inv, id, count, items[id].stack_max)
}

// Everything a descent must be holding to be playable, applied idempotently.
//
// One path covers three cases that would otherwise drift: a character just
// created, a save written before the inventory existed (v2 and earlier, which
// load with an empty pack), and any future path that restarts a descent. A
// character who loads holding nothing cannot attack, and that reads as a broken
// save rather than an old one.
ensure_starting_kit :: proc(g: ^app.Game) {
	inv := &g.world.inv
	start := classes[g.world.character.class].start

	if start != .None && !app.inv_has(inv, start) && app.equipped(inv, .Weapon) == .None {
		give_item(g, start)
	}
	if gi := gifts[g.world.character.gift]; gi.item != .None && !app.inv_has(inv, gi.item) {
		// Only for a fresh descent: a player who sold or dropped their charm
		// should not find it back in the pack on the next load.
		if g.world.playtime == 0 do give_item(g, gi.item)
	}

	// Equip whatever is carried if the hands are empty -- including after a v2
	// file granted its weapon above.
	for slot in app.Equip_Slot {
		if app.equipped(inv, slot) != .None do continue
		for i in 0 ..< inv.count {
			id := inv.stacks[i].id
			if want, ok := item_slot(id); ok && want == slot {
				app.inv_equip(inv, slot, id)
				break
			}
		}
	}
}

// How the equipped weapon sits in the hand.
equipped_grip :: proc(g: ^app.Game) -> (rot: rl.Vector3, off: rl.Vector3) {
	it := items[app.equipped(&g.world.inv, .Weapon)]
	return it.grip_rot, it.grip_off
}

// The model for whatever is in the main hand, or .None when the hand is empty
// or that weapon has no art yet.
equipped_model :: proc(g: ^app.Game) -> assets.Model_Id {
	return items[app.equipped(&g.world.inv, .Weapon)].model
}

// --- using things -------------------------------------------------------------

// Spending a consumable. Returns false when it would do nothing at all, so the
// screen can say so rather than silently eating the item -- drinking a full
// flask is the classic way to lose a charge to a mis-press.
use_consumable :: proc(g: ^app.Game, id: app.Item_Id) -> bool {
	c := &g.world.character
	// Partial on purpose: most items are not drinkable, and the `case:` below
	// answers for all of them. A full switch here would mean adding a no-op arm
	// for every weapon and material ever added.
	#partial switch id {
	case .Csm_Kindling:
		// Kindling refills the flask itself rather than healing. The cap is the
		// class's charge count; a Forge is what raises it.
		if c.quench >= starting_quench(g) do return false
		c.quench += 1

	case .Csm_Solder_Draught:
		if g.world.hp >= app.max_hp(c^) do return false
		g.world.hp = min(g.world.hp + 180, app.max_hp(c^))

	case:
		return false
	}

	app.inv_remove(&g.world.inv, id, 1)
	return true
}

// What this character's Quench holds when full: the class's charges plus
// whatever the gift added. Derived rather than stored, like every other cap.
starting_quench :: proc(g: ^app.Game) -> int {
	c := g.world.character
	return classes[c.class].quench + gifts[c.gift].quench
}

// Called the moment anything is equipped or unequipped. The load tax has to
// land immediately: applying it only on the next zone load means a player can
// swap to a heavy weapon mid-fight and roll as if they had not.
equipment_changed :: proc(g: ^app.Game) {
	if level_is_3d() {
		player_apply_kit(&level.arena.p, kit_for(g))
		rot, off := equipped_grip(g)
		arena_set_weapon(&level.arena, equipped_model(g), rot, off)
	}
}

// Total held weight. Only equipped things are weighed -- see Item_Info.weight.
equip_load :: proc(g: ^app.Game) -> f32 {
	total: f32 = 0
	for slot in app.Equip_Slot {
		total += items[app.equipped(&g.world.inv, slot)].weight
	}
	return total
}

// The controller's view of the equipped kit: what the load costs, and what the
// weapon in hand costs to swing. One call so a caller cannot apply half of it.
kit_for :: proc(g: ^app.Game) -> Kit {
	band := load_band(g)
	held := items[app.equipped(&g.world.inv, .Weapon)]
	return Kit {
		roll_cost = load_roll_cost(band),
		regen = load_regen(band),
		roll_speed = load_roll_speed(band),
		// Bare-handed still swings, and still costs something.
		attack_cost = held.stamina > 0 ? held.stamina : KIT_NONE.attack_cost,
	}
}

// Load as a fraction of what the character can carry. 0 is empty-handed, 1 is
// exactly at the limit; it is allowed to exceed 1, because being overloaded has
// to be possible or the threshold means nothing.
load_ratio :: proc(g: ^app.Game) -> f32 {
	cap := app.max_load(g.world.character)
	return cap <= 0 ? 0 : equip_load(g) / cap
}

// Souls thresholds, and the reason they are thresholds rather than a smooth
// curve: a player has to be able to feel which side of a line they are on while
// standing at a Forge deciding what to carry. A gradient is untunable by feel.
Load_Band :: enum u8 {
	Light,      // under 30% -- nothing is taken from you
	Medium,     // under 70% -- the ordinary case
	Heavy,      // under 100% -- rolls cost more and recover slower
	Overloaded, // at or above -- you should not be walking around like this
}

load_band :: proc(g: ^app.Game) -> Load_Band {
	switch r := load_ratio(g); {
	case r < 0.30:
		return .Light
	case r < 0.70:
		return .Medium
	case r < 1.00:
		return .Heavy
	}
	return .Overloaded
}

// Multipliers the controller applies. Kept here beside the bands so the whole
// cost of carrying something is readable in one place.
load_roll_cost :: proc(band: Load_Band) -> f32 {
	switch band {
	case .Light:
		return 0.85
	case .Medium:
		return 1.0
	case .Heavy:
		return 1.35
	case .Overloaded:
		return 1.9
	}
	return 1.0
}

load_regen :: proc(band: Load_Band) -> f32 {
	switch band {
	case .Light:
		return 1.1
	case .Medium:
		return 1.0
	case .Heavy:
		return 0.82
	case .Overloaded:
		return 0.6
	}
	return 1.0
}

// Roll distance. The overloaded roll is the "fat roll" -- it still exists, it
// just stops being a dodge, which is the point.
load_roll_speed :: proc(band: Load_Band) -> f32 {
	switch band {
	case .Light:
		return 1.08
	case .Medium:
		return 1.0
	case .Heavy:
		return 0.88
	case .Overloaded:
		return 0.7
	}
	return 1.0
}
