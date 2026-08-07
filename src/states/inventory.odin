package states

import "../app"
import "../input"
import "../ui"
import rl "vendor:raylib"

// The pack. An overlay, pushed from a live zone or from the pause menu, so the
// world stays on screen behind it -- souls games do not cut away to a separate
// inventory scene, and the weight of what you are carrying reads better when
// the character is still standing there.
//
// Two columns: what you have on the left, what it says on the right. The right
// column is the point of the screen. This game keeps its lore in item
// descriptions, so the reading panel gets the room and the list gets what is
// left, not the other way round.

@(private)
Inv_State :: struct {
	cursor: int,
	tab:    app.Item_Kind,
	// Rebuilt every frame from the inventory: a filtered view, so equipping or
	// using something cannot leave the list pointing at a stack that moved.
	view:   [app.MAX_STACKS]int, // indices into world.inv.stacks
	count:  int,
	notice: cstring, // one-line feedback: "equipped", "pack is full"
	notice_t: f32,
}

@(private = "file")
NOTICE_HOLD :: f32(1.8)

@(private = "file")
TAB_ORDER := [?]app.Item_Kind{.Weapon, .Trinket, .Consumable, .Material, .Key}

@(private = "file")
tab_label :: proc(k: app.Item_Kind) -> cstring {
	switch k {
	case .Weapon:
		return "ARMS"
	case .Trinket:
		return "CHARMS"
	case .Consumable:
		return "SPENT"
	case .Material:
		return "STOCK"
	case .Key:
		return "KEPT"
	}
	return "?"
}

inventory_enter :: proc(g: ^app.Game) {
	inv.cursor = 0
	inv.notice = ""
	inv.notice_t = 0
	rebuild_view(g)
	// Land on a tab that has something in it, so opening the pack never shows an
	// empty column when the player is plainly carrying things.
	if inv.count == 0 {
		for k in TAB_ORDER {
			inv.tab = k
			rebuild_view(g)
			if inv.count > 0 do break
		}
	}
}

// One row per distinct item, not one per stack. 140 scrap is stored as 99 + 41
// because of the stack limit, and showing that as two rows would be leaking a
// storage detail into the player's face -- the count beside the row comes from
// `inv_count`, which sums them.
@(private = "file")
rebuild_view :: proc(g: ^app.Game) {
	inv.count = 0
	src := &g.world.inv
	outer: for i in 0 ..< src.count {
		id := src.stacks[i].id
		if items[id].kind != inv.tab do continue
		for j in 0 ..< inv.count {
			if src.stacks[inv.view[j]].id == id do continue outer
		}
		inv.view[inv.count] = i
		inv.count += 1
	}
	if inv.cursor >= inv.count do inv.cursor = max(inv.count - 1, 0)
}

@(private = "file")
selected_item :: proc(g: ^app.Game) -> app.Item_Id {
	if inv.count == 0 do return .None
	return g.world.inv.stacks[inv.view[inv.cursor]].id
}

@(private = "file")
say :: proc(msg: cstring) {
	inv.notice = msg
	inv.notice_t = NOTICE_HOLD
}

inventory_update :: proc(g: ^app.Game, dt: f32) {
	if inv.notice_t > 0 do inv.notice_t = max(inv.notice_t - dt, 0)
	rebuild_view(g)

	if !app.accepts_input(g) do return

	if input_back() {
		app.pop_state(g)
		return
	}

	// Tabs on left/right, the list on up/down: a stick can walk the whole screen
	// without a modifier.
	if ui.nav_left() do step_tab(g, -1)
	if ui.nav_right() do step_tab(g, +1)
	if inv.count > 0 {
		if ui.nav_down() do inv.cursor = (inv.cursor + 1) % inv.count
		if ui.nav_up() do inv.cursor = (inv.cursor - 1 + inv.count) % inv.count
	}
	if ui.nav_confirm() do activate(g)
}

@(private = "file")
input_back :: proc() -> bool {
	return ui.nav_back() || ui.nav_inventory()
}

@(private = "file")
step_tab :: proc(g: ^app.Game, dir: int) {
	n := len(TAB_ORDER)
	at := 0
	for k, i in TAB_ORDER {
		if k == inv.tab do at = i
	}
	inv.tab = TAB_ORDER[(at + dir + n) % n]
	inv.cursor = 0
	rebuild_view(g)
}

// Confirm does the obvious thing for the kind: wear it, drink it, or nothing.
@(private = "file")
activate :: proc(g: ^app.Game) {
	id := selected_item(g)
	if id == .None do return

	if slot, is_equipment := item_slot(id); is_equipment {
		if app.equipped(&g.world.inv, slot) == id {
			app.inv_unequip(&g.world.inv, slot)
			say("put away")
		} else {
			app.inv_equip(&g.world.inv, slot, id)
			say("equipped")
		}
		equipment_changed(g)
		return
	}

	if items[id].kind == .Consumable {
		if use_consumable(g, id) do return
		say("nothing to mend")
		return
	}

	say("nothing to do with it here")
}

inventory_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()

	// The zone keeps drawing underneath; this is the scrim over it.
	rl.DrawRectangleV({0, 0}, ss, {6, 5, 7, 232})

	x: f32 = 88
	y: f32 = 64
	right := ss.x * 0.52 // where the reading panel starts

	ui.text_at("THE PACK", {x, y}, 30, ui.COL_BONE)
	draw_load(g, right, y + 6)
	y += 48

	// --- tabs ---
	tx := x
	for k in TAB_ORDER {
		on := k == inv.tab
		ui.text_at(tab_label(k), {tx, y}, 17, on ? ui.COL_HOT : ui.COL_ASH_TEXT, 2)
		if on do ui.draw_rule(tx, y + 24, ui.text_width(tab_label(k), 17, 2), ui.fade_col(ui.COL_EMBER, 0.7))
		tx += ui.text_width(tab_label(k), 17, 2) + 26
	}
	y += 46

	// --- list ---
	if inv.count == 0 {
		ui.text_at("nothing of this kind", {x, y}, 18, ui.COL_ASH_TEXT, 1.5)
	}
	for i in 0 ..< inv.count {
		id := g.world.inv.stacks[inv.view[i]].id
		it := items[id]
		held := app.inv_count(&g.world.inv, id) // summed across split stacks
		on := i == inv.cursor

		if on {
			glow := 0.55 + 0.45 * ui.pulse(g.time, 3.2)
			ui.text_at("<", {x - 24, y}, 20, ui.fade_col(ui.COL_EMBER, glow))
		}
		label := held > 1 ? rl.TextFormat("%s  x%d", it.name, held) : it.name
		ui.text_at(label, {x, y}, 20, on ? ui.COL_BONE : ui.COL_BONE_DIM)

		// Worn things are marked in the list, not only in the panel: the player
		// should be able to see what is on them without reading every entry.
		if app.is_equipped(&g.world.inv, id) {
			ui.text_at("worn", {right - 96, y + 3}, 15, ui.COL_EMBER, 1.5)
		}
		y += 30
	}

	draw_reading_panel(g, right, 112, ss)

	hint :=
		inv.notice_t > 0 \
		? inv.notice \
		: rl.TextFormat(
			"[%s/%s] choose   [%s/%s] category   [%s] use or wear   [%s] close",
			input.prompt_label(.Nav_Up),
			input.prompt_label(.Nav_Down),
			input.prompt_label(.Nav_Left),
			input.prompt_label(.Nav_Right),
			input.prompt_label(.Confirm),
			input.prompt_label(.Inventory),
		)
	ui.text_at(hint, {x, ss.y - 52}, 16, inv.notice_t > 0 ? ui.COL_HOT : ui.COL_ASH_TEXT, 1)
}

// Weight, as a band rather than a number the player has to interpret. The
// number is there too, because someone deciding between two weapons wants it.
@(private = "file")
draw_load :: proc(g: ^app.Game, x, y: f32) {
	band := load_band(g)
	col: rl.Color
	word: cstring
	switch band {
	case .Light:
		col, word = ui.COL_TEAL, "LIGHT"
	case .Medium:
		col, word = ui.COL_BONE_DIM, "STEADY"
	case .Heavy:
		col, word = ui.COL_EMBER, "HEAVY"
	case .Overloaded:
		col, word = ui.COL_BLOOD, "OVERLOADED"
	}
	ui.text_at(
		rl.TextFormat("%s   %.1f / %.0f", word, equip_load(g), app.max_load(g.world.character)),
		{x, y},
		17,
		col,
		1.5,
	)
}

@(private = "file")
draw_reading_panel :: proc(g: ^app.Game, x, y: f32, ss: rl.Vector2) {
	id := selected_item(g)
	if id == .None do return
	it := items[id]
	avail := ss.x - x - 88

	yy := y
	ui.text_at(it.name, {x, yy}, 26, it.tint == {} ? ui.COL_BONE : it.tint)
	yy += 38
	ui.draw_rule(x, yy, min(320, avail), ui.fade_col(ui.COL_EMBER, 0.4))
	yy += 22

	// The description is the reason this screen exists; it gets the space.
	n := ui.text_wrapped(it.fiction, {x, yy}, avail, 18, 26, ui.COL_BONE_DIM)
	yy += f32(n) * 26 + 24

	ui.text_at(it.effect, {x, yy}, 17, ui.COL_ASH_TEXT, 1.5)
	yy += 34

	if it.kind == .Weapon {
		ui.text_at(
			rl.TextFormat("damage %d      stamina %.0f      weight %.1f", it.damage, it.stamina, it.weight),
			{x, yy},
			16,
			ui.COL_ASH_TEXT,
			1.5,
		)
	} else if it.weight > 0 {
		ui.text_at(rl.TextFormat("weight %.1f", it.weight), {x, yy}, 16, ui.COL_ASH_TEXT, 1.5)
	}
}
