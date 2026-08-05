package app

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

// Saves are JSON, one file per slot, written to the platform data directory --
// never next to the binary, which may sit somewhere read-only.
//
// JSON rather than a packed struct on purpose: a save that can be read in a
// text editor is worth a great deal while the game is still being built, and
// the format survives fields being added. `version` is what lets an old file be
// migrated instead of silently misread; a file from the future is refused
// rather than half-parsed.
//
// Souls convention, deliberately kept: there is no manual save. The game writes
// the slot at the points the fiction already has a pause in it -- resting at a
// Forge, taking a passage, dying -- via `autosave`.

SAVE_SLOTS :: 3

// 1 -> 2: added `hp`. A v1 file has no current-HP field at all, and a missing
// JSON number unmarshals to 0, which would read as a dead character -- so the
// migration below fills it from the character's Iron instead of trusting it.
SAVE_VERSION :: 2

// What the menus need to draw a slot without loading the whole descent.
Slot_Info :: struct {
	used:     bool,
	name:     string,
	class:    Class_Id,
	level:    int,
	location: State_Id,
	playtime: f64,
	updated:  i64,
}

// The on-disk shape. Deliberately separate from World: the runtime struct is
// free to be reorganised, and this one changes only with a version bump.
@(private = "file")
Save_File :: struct {
	version:   int,
	updated:   i64,
	name:      string,
	class:     Class_Id,
	gift:      Gift_Id,
	level:     int,
	stats:     Stats,
	quench:    int,
	hp:        int, // since v2
	bytes:     int,
	debt:      int,
	degree:    Degree,
	location:  State_Id,
	playtime:  f64,
	lit:       []State_Id, // which Forges are lit, by id -- resilient to the enum growing
}

// $XDG_DATA_HOME/bare_metal, falling back to ~/.local/share/bare_metal.
@(private = "file")
save_dir :: proc(allocator := context.allocator) -> string {
	if x := os.get_env("XDG_DATA_HOME", context.temp_allocator); x != "" {
		return strings.concatenate({x, "/bare_metal"}, allocator)
	}
	home := os.get_env("HOME", context.temp_allocator)
	if home == "" do home = "."
	return strings.concatenate({home, "/.local/share/bare_metal"}, allocator)
}

@(private = "file")
slot_path :: proc(slot: int, allocator := context.allocator) -> string {
	dir := save_dir(context.temp_allocator)
	return fmt.aprintf("%s/slot_%d.json", dir, slot, allocator = allocator)
}

// mkdir -p, without a dependency: walk the path making each component in turn
// and ignore "already exists", which is the only failure that is not a failure.
@(private = "file")
ensure_dir :: proc(path: string) {
	for i in 1 ..< len(path) {
		if path[i] == '/' {
			os.make_directory(path[:i])
		}
	}
	os.make_directory(path)
}

slot_valid :: proc(slot: int) -> bool {
	return slot >= 0 && slot < SAVE_SLOTS
}

// --- writing ----------------------------------------------------------------

save_to_slot :: proc(g: ^Game, slot: int) -> bool {
	if !slot_valid(slot) do return false

	lit := make([dynamic]State_Id, context.temp_allocator)
	for id in State_Id {
		if g.world.lit[id] do append(&lit, id)
	}

	c := g.world.character
	sf := Save_File {
		version  = SAVE_VERSION,
		updated  = time.to_unix_seconds(time.now()),
		name     = c.name,
		class    = c.class,
		gift     = c.gift,
		level    = c.level,
		stats    = c.stats,
		quench   = c.quench,
		hp       = g.world.hp,
		bytes    = g.world.bytes,
		debt     = g.world.debt,
		degree   = g.world.degree,
		location = g.world.location,
		playtime = g.world.playtime,
		lit      = lit[:],
	}

	data, err := json.marshal(sf, {pretty = true}, context.temp_allocator)
	if err != nil {
		fmt.eprintfln("save: could not encode slot %d: %v", slot, err)
		return false
	}

	dir := save_dir(context.temp_allocator)
	ensure_dir(dir)
	path := slot_path(slot, context.temp_allocator)
	if werr := os.write_entire_file(path, data); werr != nil {
		fmt.eprintfln("save: could not write %s: %v", path, werr)
		return false
	}
	g.slot = slot
	return true
}

// Called at the points the fiction already pauses. A no-op before a character
// exists, so states can call it unconditionally.
autosave :: proc(g: ^Game) {
	if !slot_valid(g.slot) do return
	g.world.location = sm_top(&g.sm)
	save_to_slot(g, g.slot)
}

// --- reading ----------------------------------------------------------------

@(private = "file")
read_slot :: proc(slot: int, allocator := context.allocator) -> (sf: Save_File, ok: bool) {
	path := slot_path(slot, context.temp_allocator)
	data, rerr := os.read_entire_file(path, context.temp_allocator)
	if rerr != nil do return {}, false
	if json.unmarshal(data, &sf, json.DEFAULT_SPECIFICATION, allocator) != nil do return {}, false
	// A file from a newer build may mean anything at all; refuse it rather than
	// load a character whose stats have silently changed meaning.
	if sf.version <= 0 || sf.version > SAVE_VERSION do return {}, false
	return sf, true
}

// Cheap enough to call whenever a menu opens; three small files.
refresh_slots :: proc(g: ^Game) {
	for i in 0 ..< SAVE_SLOTS {
		g.slots[i] = {}
		sf, ok := read_slot(i, context.temp_allocator)
		if !ok do continue
		g.slots[i] = Slot_Info {
			used     = true,
			name     = strings.clone(sf.name),
			class    = sf.class,
			level    = sf.level,
			location = sf.location,
			playtime = sf.playtime,
			updated  = sf.updated,
		}
	}
}

load_from_slot :: proc(g: ^Game, slot: int) -> bool {
	if !slot_valid(slot) do return false
	sf, ok := read_slot(slot)
	if !ok do return false

	g.world = {}
	g.world.character = Character {
		name   = sf.name,
		class  = sf.class,
		gift   = sf.gift,
		level  = sf.level,
		stats  = sf.stats,
		quench = sf.quench,
	}
	// v1 files carry no hp; anything non-positive means "not recorded", which
	// for a save that was written while the character was alive means full.
	g.world.hp = sf.version >= 2 && sf.hp > 0 ? sf.hp : max_hp(g.world.character)
	g.world.bytes = sf.bytes
	g.world.debt = sf.debt
	g.world.degree = sf.degree
	g.world.location = sf.location
	g.world.playtime = sf.playtime
	for id in sf.lit {
		// an id this build no longer has must not corrupt the array
		if id >= State_Id(0) && id <= max(State_Id) do g.world.lit[id] = true
	}
	g.slot = slot
	return true
}

delete_slot :: proc(g: ^Game, slot: int) -> bool {
	if !slot_valid(slot) do return false
	path := slot_path(slot, context.temp_allocator)
	os.remove(path)
	if g.slot == slot do g.slot = -1
	refresh_slots(g)
	return true
}

// The slot a bare "CONTINUE" should pick: most recently written.
newest_slot :: proc(g: ^Game) -> int {
	best := -1
	for i in 0 ..< SAVE_SLOTS {
		if !g.slots[i].used do continue
		if best < 0 || g.slots[i].updated > g.slots[best].updated do best = i
	}
	return best
}

// Least-recently-written used slot. Creation falls back to this when every
// slot is taken, so a new descent is never simply refused.
oldest_slot :: proc(g: ^Game) -> int {
	worst := -1
	for i in 0 ..< SAVE_SLOTS {
		if !g.slots[i].used do continue
		if worst < 0 || g.slots[i].updated < g.slots[worst].updated do worst = i
	}
	return worst < 0 ? 0 : worst
}

first_free_slot :: proc(g: ^Game) -> int {
	for i in 0 ..< SAVE_SLOTS {
		if !g.slots[i].used do return i
	}
	return -1
}

any_save_exists :: proc(g: ^Game) -> bool {
	return newest_slot(g) >= 0
}
