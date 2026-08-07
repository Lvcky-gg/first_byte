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

// Reach of the prompt, in metres. Generous: a souls player should not have to
// hunt for the exact tile, and there is nothing else to press here.
PICKUP_REACH :: f32(1.9)


// Which pickup the player is standing close enough to take, or -1.
pickup_in_reach :: proc(ld: ^Level_Data, g: ^app.Game, zone: app.State_Id, at: Vec3) -> int {
	best, best_d := -1, PICKUP_REACH * PICKUP_REACH
	for p, i in ld.pickups {
		if app.was_taken(&g.world.taken, app.pickup_key(zone, i)) do continue
		d := linalg.length2(vec(p.pos) - at)
		if d <= best_d {
			best, best_d = i, d
		}
	}
	return best
}

// The Forge in reach, or -1. Generous like a pickup: a rest point you have to
// stand exactly on is a rest point players walk past.
BEACON_REACH :: f32(2.6)

beacon_in_reach :: proc(ld: ^Level_Data, at: Vec3) -> int {
	best, best_d := -1, BEACON_REACH * BEACON_REACH
	for b, i in ld.beacons {
		d := linalg.length2(vec(b.pos) - at)
		if d <= best_d do best, best_d = i, d
	}
	return best
}

// The Forge itself, drawn as a standing ember. The anvil is the art; this is
// the "you can rest here" that reads from across the room.
draw_beacons :: proc(ld: ^Level_Data, time: f32, near: int) {
	for b, i in ld.beacons {
		at := vec(b.pos) + Vec3{0, 0.35, 0}
		pulse := 0.5 + 0.5 * ui.pulse(time, 0.7)
		col := i == near ? ui.COL_HOT : ui.COL_EMBER
		rl.BeginBlendMode(.ADDITIVE)
		rl.DrawSphere(at, 0.10 + 0.02 * pulse, ui.fade_col(col, 0.9))
		rl.DrawSphere(at, 0.34 * (0.9 + 0.1 * pulse), ui.fade_col(col, 0.13))
		rl.DrawCylinderEx({at.x, 0.012, at.z}, {at.x, 0.02, at.z}, 0.9, 0.9, 16,
			ui.fade_col(col, 0.06))
		rl.EndBlendMode()
	}
}

draw_beacon_prompt :: proc(near: int, ss: rl.Vector2) {
	if near < 0 do return
	line := rl.TextFormat("[%s]  rest at the Forge", input.prompt_label(.Confirm))
	w := ui.text_width(line, 19, 1.5)
	ui.text_at(line, {ss.x * 0.5 - w * 0.5, ss.y * 0.66}, 19, ui.COL_HOT, 1.5)
}

// Lifting one. Refuses rather than destroys when the pack is full -- the item
// stays on the ground, which is the only answer that cannot lose anything.
take_pickup :: proc(ld: ^Level_Data, g: ^app.Game, zone: app.State_Id, index: int) -> (cstring, bool) {
	if index < 0 || index >= len(ld.pickups) do return "", false
	p := ld.pickups[index]
	item, known := item_by_name(p.id)
	if !known do return "", false

	got := give_item(g, item, p.count)
	if got <= 0 do return "the pack will hold no more", false

	app.mark_taken(&g.world.taken, app.pickup_key(zone, index))
	// Picking something up is a change worth surviving a crash, and the souls
	// convention is that the world writes itself rather than the player saving.
	app.autosave(g)

	name := items[item].name
	if got > 1 do return rl.TextFormat("%s  x%d", name, got), true
	return name, true
}

// --- in the world -------------------------------------------------------------

// No art yet, so a pickup is a low ember-lit mote that bobs. It reads as
// "something is here" without pretending to be the object itself.
draw_pickups :: proc(ld: ^Level_Data, g: ^app.Game, zone: app.State_Id, time: f32, near: int) {
	for p, i in ld.pickups {
		if app.was_taken(&g.world.taken, app.pickup_key(zone, i)) do continue
		bob := 0.10 * ui.pulse(time + f32(i) * 0.7, 1.1)
		at := vec(p.pos) + Vec3{0, bob, 0}
		col := i == near ? ui.COL_HOT : ui.COL_EMBER
		rl.DrawSphere(at, 0.11, ui.fade_col(col, 0.85))
		rl.DrawSphereWires(at, 0.22, 6, 6, ui.fade_col(col, 0.25))
	}
}

// The "press to take" line, drawn with the HUD rather than in 3D so it is
// always legible regardless of what is behind it.
draw_pickup_prompt :: proc(ld: ^Level_Data, near: int, ss: rl.Vector2) {
	if near < 0 || near >= len(ld.pickups) do return
	p := ld.pickups[near]
	item, known := item_by_name(p.id)
	if !known do return
	label := items[item].name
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
