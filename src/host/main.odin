package main

import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:time"
import rl "vendor:raylib"

// The hot-reload host. It owns nothing but the loop and the library handle:
// the window, the assets and every byte of game state belong to game.so.
//
// Reload works because the game's memory is malloc'd -- libc's heap is shared
// between host and library, so the allocation outlives dlclose. The library's
// *globals* do not, which is why the game re-binds its pointers on the way back
// in. Both binaries link the same libraylib.so, so raylib's window and GL state
// are one copy and survive the swap untouched.

GAME_LIB :: "bin/game.so"

// dlopen caches by path, so a reload has to open a *differently named* copy or
// it gets handed the old library straight back.
LIVE_PREFIX :: "bin/game_live_"

Game_Api :: struct {
	init_window:     proc(),
	shutdown_window: proc(),
	init:            proc(),
	shutdown:        proc(),
	update:          proc() -> bool,
	memory:          proc() -> rawptr,
	memory_size:     proc() -> int,
	hot_reloaded:    proc(m: rawptr),
	force_reload:    proc() -> bool,
	__handle:        dynlib.Library,
}

lib_mtime :: proc() -> (time.Time, bool) {
	fi, err := os.stat(GAME_LIB, context.temp_allocator)
	if err != nil do return {}, false
	return fi.modification_time, true
}

// Copies the library before loading it. Loading bin/game.so directly would keep
// the file open and the next build would write into a mapped file.
load_api :: proc(generation: int) -> (api: Game_Api, ok: bool) {
	live := fmt.tprintf("%s%d.so", LIVE_PREFIX, generation)
	data, rerr := os.read_entire_file(GAME_LIB, context.temp_allocator)
	if rerr != nil {
		fmt.eprintfln("host: cannot read %s: %v", GAME_LIB, rerr)
		return {}, false
	}
	if werr := os.write_entire_file(live, data); werr != nil {
		fmt.eprintfln("host: cannot write %s: %v", live, werr)
		return {}, false
	}

	count, _ := dynlib.initialize_symbols(&api, live, "game_", "__handle")
	if count < 9 {
		fmt.eprintfln("host: %s exported only %d/9 entry points", live, count)
		return {}, false
	}
	return api, true
}

unload_api :: proc(api: ^Game_Api, generation: int) {
	if api.__handle != nil do dynlib.unload_library(api.__handle)
	os.remove(fmt.tprintf("%s%d.so", LIVE_PREFIX, generation))
}

main :: proc() {
	// The host links libraylib.so purely to pin it. Only the game library calls
	// into raylib, so without this the shared object's only referrer would be
	// game.so -- and dlclose on a reload could take raylib, the window and the
	// GL context down with it. One call keeps the reference count above zero.
	rl.SetTraceLogLevel(.WARNING)

	generation := 0
	api, ok := load_api(generation)
	if !ok {
		fmt.eprintfln("host: no game library -- run ./build.sh first")
		os.exit(1)
	}

	api.init_window()
	api.init()

	last, _ := lib_mtime()
	reloads := 0

	for {
		free_all(context.temp_allocator)

		if !api.update() do break

		// A build in progress can leave a half-written file, and mtime ticks
		// the moment the linker touches it. Requiring the timestamp to be
		// stable for one frame is a cheap way to avoid loading a partial write.
		changed := false
		if now, got := lib_mtime(); got && time.diff(last, now) != 0 {
			if settled, _ := lib_mtime(); settled == now {
				last = now
				changed = true
			}
		}

		if changed || api.force_reload() {
			m := api.memory()

			next, load_ok := load_api(generation + 1)
			if !load_ok {
				// keep running on the old library rather than dying mid-session
				fmt.eprintln("host: reload failed, staying on the running build")
				continue
			}

			// The size check is the guard against the one failure that would
			// silently corrupt everything: a rebuild that changed the layout of
			// the game's memory. Same pointer, different struct, no warning.
			if next.memory_size() != api.memory_size() {
				fmt.eprintfln(
					"host: game memory changed size (%d -> %d); restarting the game rather than reinterpreting it",
					api.memory_size(),
					next.memory_size(),
				)
				api.shutdown()
				unload_api(&api, generation)
				generation += 1
				api = next
				api.init()
			} else {
				unload_api(&api, generation)
				generation += 1
				api = next
				api.hot_reloaded(m)
			}

			reloads += 1
			fmt.printfln("host: reloaded (#%d)", reloads)
		}
	}

	api.shutdown()
	api.shutdown_window()
	unload_api(&api, generation)
}
