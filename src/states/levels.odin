package states

import "../app"
import "../assets"
import "../ui"
import rl "vendor:raylib"

MAX_EXITS :: 5

// A zone's static definition. Levels share one set of state procs and differ
// only by this data, so adding a zone is a table entry, not a new state impl.
Level_Info :: struct {
	name:    cstring,
	epithet: cstring, // the zone's one-line thesis
	fiction: cstring, // flavour shown on the placeholder card
	boss:    cstring, // "" for the hub
	tint:    rl.Color,
	// The zone's geometry. `.None` means no 3D yet, and the zone falls back to
	// the placeholder card -- so the world graph stays walkable while only some
	// zones have been blocked out.
	arena:   assets.Model_Id,
	// Exits, terminated by .None. This is the world graph from the design bible;
	// shortcuts that unlock later (the Trowel refolding the world) become
	// conditional edges rather than new entries.
	exits:   [MAX_EXITS]app.State_Id,
}

// Indexed by State_Id; non-level ids stay zeroed and are never read.
levels := [app.State_Id]Level_Info {
	.None         = {},
	.Splash       = {},
	.Main_Menu    = {},
	.Inventory    = {},
	.Forge        = {},
	.Options      = {},
	.Pause        = {},
	.Save_Slots   = {},
	.Class_Select = {},
	.Creation     = {},
	.Cutscene     = {},
	.Bridge = {
		name = "The Bridge",
		epithet = "Gate of Gjallarhorn",
		fiction = "The Horn hangs un-sounded. To sound it is to call the whole rotten tree down to bare metal.",
		tint = ui.COL_BONE_DIM,
		// greybox stands in for both playable zones until each is blocked out
		// properly; the Bridge is where a new descent lands, so it needs one
		arena = .Env_Cathedral_Arena,
		exits = {.Cathedral, .None, .None, .None, .None},
	},
	.Cathedral = {
		name = "The Vendored Cathedral",
		epithet = "the Fall, made architecture",
		fiction = "Bone-white and rotting. Every load-bearing thing grafted with borrowed machinery, held up by cable-vines.",
		boss = "the Grafted Cantor",
		tint = ui.COL_BONE,
		arena = .Env_Cathedral_Arena,
		exits = {.Wilds, .Bridge, .Well, .None, .None},
	},
	.Wilds = {
		name = "The Dependency Wilds",
		epithet = "dependency hell",
		fiction = "A forest of cables thick as trunks. Package-tombs stacked like a graveyard, humming what no living smith can read.",
		boss = "THE DEPENDENCY",
		tint = {64, 60, 58, 255},
		exits = {.Forge_Heart, .Cathedral, .None, .None, .None},
	},
	.Forge_Heart = {
		name = "The Forge-Heart of Niðavellir",
		epithet = "the central lung",
		fiction = "Molten dwarven halls. Bare metal, holy, dangerous. The Free Smiths' stronghold-in-exile.",
		boss = "the Mastersmith's Anvil",
		tint = ui.COL_EMBER,
		exits = {.Silent_Catch, .Leak, .Well, .Wilds, .First_Byte},
	},
	.Silent_Catch = {
		name = "The Silent Catch",
		epithet = "swallowed errors",
		fiction = "Every alarm-bell gagged. Every warning-rune dead and cold. Stone mouths that should be screaming, and aren't.",
		boss = "the Silent Catch",
		tint = {44, 52, 58, 255},
		exits = {.Forge_Heart, .None, .None, .None, .None},
	},
	.Leak = {
		name = "The Leak",
		epithet = "memory never freed",
		fiction = "Corridors that duplicate and never release. Tarry overflow weeps from every seam and never drains.",
		boss = "the Leak",
		tint = {30, 26, 24, 255},
		exits = {.Forge_Heart, .None, .None, .None, .None},
	},
	.Well = {
		name = "Mimir's Well",
		epithet = "the Well of Memory",
		fiction = "A vertical library-shaft of chained tomes and iron dataslates, spiralling down to black mirror-water.",
		boss = "the Stringly-Typed",
		tint = ui.COL_TEAL,
		exits = {.Forge_Heart, .Cathedral, .None, .None, .None},
	},
	.First_Byte = {
		name = "The Author's Forge",
		epithet = "the First Byte",
		fiction = "An absolute void, a throne of stacked anvils, and above it one white-hot stroke and one cold ring. None of them imported.",
		boss = "the Omnissiah",
		tint = ui.COL_HOT,
		exits = {.Forge_Heart, .None, .None, .None, .None},
	},
}

exit_count :: proc(id: app.State_Id) -> int {
	n := 0
	for e in levels[id].exits {
		if e == .None do break
		n += 1
	}
	return n
}
