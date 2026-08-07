package app

// Items, as the save file sees them. The same split as Character: this package
// owns only the ids and the carrying, and the `states` package owns what an
// item is called, what it weighs and what it does -- content is a table there,
// next to `levels`, `classes` and `gifts`.
//
// That split is what lets an item be retuned, renamed or re-described without
// touching a byte of the save format.

// A descent carries stacks, not items: 30 scraps is one entry, not thirty.
MAX_STACKS :: 64

Item_Id :: enum u16 {
	None = 0,

	// --- weapons: what the hand holds. One equipped at a time.
	Wpn_Smiths_Blade,
	Wpn_Cabled_Whip,
	Wpn_Rune_Blade,
	Wpn_Forge_Hammer,

	// --- trinkets: worn, not held. The Vendored deal in these.
	Trk_Borrowed_Charm,

	// --- consumables: spent on use
	Csm_Kindling,
	Csm_Solder_Draught,

	// --- materials: spent at a Forge, never used directly
	Mat_Scrap_Iron,
	Mat_Cold_Solder,

	// --- key items: never dropped, never stacked, never sold
	Key_Fogged_Sigil,
}

Item_Kind :: enum u8 {
	Weapon,
	Trinket,
	Consumable,
	Material,
	Key,
}

// What can be worn or held at once. Deliberately small: the brief's slice is
// one weapon, and a second slot exists because the Borrowed Trinket in the
// gift list has to live somewhere the player can see it.
Equip_Slot :: enum u8 {
	Weapon,
	Trinket,
}

Stack :: struct {
	id:    Item_Id,
	count: int,
}

Inventory :: struct {
	stacks:   [MAX_STACKS]Stack,
	count:    int,
	equipped: [Equip_Slot]Item_Id,
}

// --- what the world has already given up ---------------------------------------
//
// A pickup that respawns on reload is an infinite supply of whatever it holds,
// so which ones have been taken is world state and belongs in the save.
//
// Identified by (zone, index) packed into one number rather than by position:
// moving a pickup while blocking out a zone must not hand it back to every
// existing save, and an index survives the geometry being nudged around.

MAX_TAKEN :: 256

pickup_key :: proc(zone: State_Id, index: int) -> u32 {
	return u32(zone) << 16 | u32(u16(index))
}

Taken :: struct {
	keys:  [MAX_TAKEN]u32,
	count: int,
}

was_taken :: proc(t: ^Taken, key: u32) -> bool {
	for i in 0 ..< t.count {
		if t.keys[i] == key do return true
	}
	return false
}

mark_taken :: proc(t: ^Taken, key: u32) {
	if was_taken(t, key) || t.count >= MAX_TAKEN do return
	t.keys[t.count] = key
	t.count += 1
}

// What was dropped at a death site. `zone` of .None means there is nothing out
// there -- either it has been recovered, or the character has never died.
Stain :: struct {
	zone:  State_Id,
	pos:   [3]f32,
	bytes: int,
}

stain_pending :: proc(s: ^Stain) -> bool {
	return s.zone != .None && s.bytes > 0
}

// A save may name an item this build has dropped. Refusing it is better than
// carrying a garbage enum into a table lookup.
valid_item :: proc(id: Item_Id) -> bool {
	return id > .None && id <= max(Item_Id)
}

// --- carrying -----------------------------------------------------------------
//
// `stack_max` is passed in rather than looked up: the limit is content, and
// content lives in the states package. This package must not learn what an
// item is, or the dependency runs the wrong way.

inv_find :: proc(inv: ^Inventory, id: Item_Id) -> int {
	if id == .None do return -1
	for i in 0 ..< inv.count {
		if inv.stacks[i].id == id do return i
	}
	return -1
}

// Sums every stack, not just the first. An item past its stack limit occupies
// several entries -- 250 scrap is 99/99/52 -- and answering with one of them is
// how "you have 130" becomes "you have 99" the moment a stack fills.
inv_count :: proc(inv: ^Inventory, id: Item_Id) -> int {
	if id == .None do return 0
	total := 0
	for i in 0 ..< inv.count {
		if inv.stacks[i].id == id do total += inv.stacks[i].count
	}
	return total
}

inv_has :: proc(inv: ^Inventory, id: Item_Id) -> bool {
	return inv_count(inv, id) > 0
}

// Returns how many were actually taken. A full pack is a real answer, not an
// error: the world keeps what would not fit, so nothing is destroyed silently.
inv_add :: proc(inv: ^Inventory, id: Item_Id, count: int, stack_max: int) -> int {
	if id == .None || count <= 0 do return 0
	limit := max(stack_max, 1)
	left := count

	if i := inv_find(inv, id); i >= 0 {
		room := limit - inv.stacks[i].count
		take := min(room, left)
		inv.stacks[i].count += take
		left -= take
	}

	for left > 0 && inv.count < MAX_STACKS {
		take := min(limit, left)
		inv.stacks[inv.count] = {id = id, count = take}
		inv.count += 1
		left -= take
	}
	return count - left
}

// Returns how many were actually removed. Removing the last of a stack closes
// the gap by moving the final entry down, so `stacks[:count]` stays dense.
inv_remove :: proc(inv: ^Inventory, id: Item_Id, count: int) -> int {
	left := count
	for i := inv.count - 1; i >= 0 && left > 0; i -= 1 {
		if inv.stacks[i].id != id do continue
		take := min(inv.stacks[i].count, left)
		inv.stacks[i].count -= take
		left -= take
		if inv.stacks[i].count == 0 {
			inv.stacks[i] = inv.stacks[inv.count - 1]
			inv.stacks[inv.count - 1] = {}
			inv.count -= 1
		}
	}
	return count - left
}

// --- equipment ----------------------------------------------------------------

equipped :: proc(inv: ^Inventory, slot: Equip_Slot) -> Item_Id {
	return inv.equipped[slot]
}

is_equipped :: proc(inv: ^Inventory, id: Item_Id) -> bool {
	if id == .None do return false
	for slot in Equip_Slot {
		if inv.equipped[slot] == id do return true
	}
	return false
}

// The item stays in the pack while equipped -- equipping is a flag, not a move.
// Anything else means an equipped weapon has no stack to return to when a
// second one is equipped over it, and a slot can silently eat an item.
inv_equip :: proc(inv: ^Inventory, slot: Equip_Slot, id: Item_Id) {
	inv.equipped[slot] = id
}

inv_unequip :: proc(inv: ^Inventory, slot: Equip_Slot) {
	inv.equipped[slot] = .None
}
