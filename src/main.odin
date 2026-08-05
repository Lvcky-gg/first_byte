package main

import "game"

// The release entry point: one static binary, no shared library, no reloading.
//
// It deliberately has no logic of its own. The game's lifecycle is defined once,
// in `game`, and this is simply the other way to run it -- so a release build
// cannot drift from what the hot-reload host has been exercising all week.
main :: proc() {
	game.game_init_window()
	defer game.game_shutdown_window()

	game.game_init()
	defer game.game_shutdown()

	for game.game_update() {}
}
