package app

// The player, as the save file sees them. Content -- what a class is called,
// what it starts with -- lives in the `states` package next to the level table;
// this package owns only the ids the save file has to be able to write down.
//
// The stat names are the doctrine's, not the genre's: see the design bible
// §3. Iron is how long before you hollow, Temper is stamina, Edge drives forged
// weapons, Charge drives cabled ones, Reading casts Runes and reveals Debt.
// Grace is the corrupt one -- it is spent into, never levelled honestly.

MAX_NAME :: 20

Class_Id :: enum u8 {
	None = 0,
	Hammerhand, // the from-scratch longsword
	Wireweaver, // the cabled whip
	Runereader, // the rune-caster
}

FIRST_CLASS :: Class_Id.Hammerhand
LAST_CLASS :: Class_Id.Runereader

// The souls "starting gift": one small irreversible choice made before the
// world has taught you anything. Borrowed_Trinket is the Faustian button in
// miniature -- it is strictly the strongest opener and it starts you in Debt.
Gift_Id :: enum u8 {
	Nothing = 0, // the bare file. The clean start the bible argues for.
	Kindling,
	Byte_Purse,
	Borrowed_Trinket,
}

FIRST_GIFT :: Gift_Id.Nothing
LAST_GIFT :: Gift_Id.Borrowed_Trinket

Stats :: struct {
	iron:    int, // HP pool
	temper:  int, // stamina pool
	edge:    int, // forged-weapon strength
	charge:  int, // finesse / cabled weapons, speed
	reading: int, // Runes, lore, reveals Debt
	grace:   int, // corrupt: bought from the Vendored, never earned
}

Character :: struct {
	name:    string,
	class:   Class_Id,
	gift:    Gift_Id,
	level:   int,
	stats:   Stats,
	quench:  int, // Quench (flask) charges
}

// Derived stats. Kept as procs rather than stored fields so a save written
// before a tuning change still loads and simply reads differently.
max_hp :: proc(c: Character) -> int {
	return 300 + c.stats.iron * 22
}

max_stamina :: proc(c: Character) -> int {
	return 80 + c.stats.temper * 9
}

// What the character can carry before the weight starts costing them. Iron, not
// Temper: Temper is how long you can keep swinging, Iron is what your frame will
// take. The number the equipment is weighed against lives here; the weighing
// itself is in the states package, next to the items that have the weights.
max_load :: proc(c: Character) -> f32 {
	return 34 + f32(c.stats.iron) * 2.4
}

soul_level :: proc(c: Character) -> int {
	s := c.stats
	return s.iron + s.temper + s.edge + s.charge + s.reading + s.grace
}
