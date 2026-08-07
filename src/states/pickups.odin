package states

import "../app"
import "../input"
import "../ui"
import "core:math/linalg"
import rl "vendor:raylib"

// Things lying in the world, and the prompt that lifts them.
//
// Placement is content, so it is a table like everything else. Each entry is
// identified by its zone and its index in that zone's list, never by position:
// nudging a pickup while blocking out a zone must not hand it back to every
// save that already took it. See `app.pickup_key`.

Pickup :: struct {
	item:  app.Item_Id,
	count: int,
	pos:   Vec3,
}

MAX_ZONE_PICKUPS :: 16

Zone_Pickups :: struct {
	list:  [MAX_ZONE_PICKUPS]Pickup,
	count: int,
}

// Reach of the prompt, in metres. Generous: a souls player should not have to
// hunt for the exact tile, and there is nothing else to press here.
PICKUP_REACH :: f32(1.9)

pickups := [app.State_Id]Zone_Pickups {
	.Bridge = {
		count = 4,
		list = {
			0 = {.Csm_Solder_Draught, 2, {-4.0, 0.3, 4.0}},
			1 = {.Mat_Scrap_Iron, 12, {5.5, 0.3, 2.0}},
			2 = {.Wpn_Forge_Hammer, 1, {0.0, 0.3, -6.0}},
			3 = {.Csm_Kindling, 1, {-6.5, 0.3, -2.5}},
			4 ..< MAX_ZONE_PICKUPS = {},
		},
	},
	// Zones with no geometry yet have nothing to lie on.
	.None = {},
	.Splash = {},
	.Main_Menu = {},
	.Inventory = {},
	.Options = {},
	.Pause = {},
	.Save_Slots = {},
	.Class_Select = {},
	.Creation = {},
	.Cutscene = {},
	.Cathedral = {},
	.Wilds = {},
	.Forge_Heart = {},
	.Silent_Catch = {},
	.Leak = {},
	.Well = {},
	.First_Byte = {},
}

// Which pickup the player is standing close enough to take, or -1.
pickup_in_reach :: proc(g: ^app.Game, zone: app.State_Id, at: Vec3) -> int {
	z := &pickups[zone]
	best, best_d := -1, PICKUP_REACH * PICKUP_REACH
	for i in 0 ..< z.count {
		if app.was_taken(&g.world.taken, app.pickup_key(zone, i)) do continue
		d := linalg.length2(z.list[i].pos - at)
		if d <= best_d {
			best, best_d = i, d
		}
	}
	return best
}

// Lifting one. Refuses rather than destroys when the pack is full -- the item
// stays on the ground, which is the only answer that cannot lose anything.
take_pickup :: proc(g: ^app.Game, zone: app.State_Id, index: int) -> (cstring, bool) {
	z := &pickups[zone]
	if index < 0 || index >= z.count do return "", false
	p := z.list[index]

	got := give_item(g, p.item, p.count)
	if got <= 0 do return "the pack will hold no more", false

	app.mark_taken(&g.world.taken, app.pickup_key(zone, index))
	// Picking something up is a change worth surviving a crash, and the souls
	// convention is that the world writes itself rather than the player saving.
	app.autosave(g)

	name := items[p.item].name
	if got > 1 do return rl.TextFormat("%s  x%d", name, got), true
	return name, true
}

// --- in the world -------------------------------------------------------------

// No art yet, so a pickup is a low ember-lit mote that bobs. It reads as
// "something is here" without pretending to be the object itself.
draw_pickups :: proc(g: ^app.Game, zone: app.State_Id, time: f32, near: int) {
	z := &pickups[zone]
	for i in 0 ..< z.count {
		if app.was_taken(&g.world.taken, app.pickup_key(zone, i)) do continue
		p := z.list[i]
		bob := 0.10 * ui.pulse(time + f32(i) * 0.7, 1.1)
		at := p.pos + Vec3{0, bob, 0}
		col := i == near ? ui.COL_HOT : ui.COL_EMBER
		rl.DrawSphere(at, 0.11, ui.fade_col(col, 0.85))
		rl.DrawSphereWires(at, 0.22, 6, 6, ui.fade_col(col, 0.25))
	}
}

// The "press to take" line, drawn with the HUD rather than in 3D so it is
// always legible regardless of what is behind it.
draw_pickup_prompt :: proc(g: ^app.Game, zone: app.State_Id, near: int, ss: rl.Vector2) {
	if near < 0 do return
	p := pickups[zone].list[near]
	label := items[p.item].name
	key := input.prompt_label(.Confirm)
	line :=
		p.count > 1 \
		? rl.TextFormat("[%s]  take %s  x%d", key, label, p.count) \
		: rl.TextFormat("[%s]  take %s", key, label)
	w := ui.text_width(line, 19, 1.5)
	ui.text_at(line, {ss.x * 0.5 - w * 0.5, ss.y * 0.66}, 19, ui.COL_HOT, 1.5)
}

// Confirm is what takes it. Deliberately the same button as menu-confirm: there
// is no separate "interact" verb in this game yet, and adding one before there
// is anything else to interact with would be inventing a control.
pickup_pressed :: proc() -> bool {
	return input.pressed(.Confirm)
}
