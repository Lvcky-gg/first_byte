package states

import "../app"
import "../assets"

// All mutable screen state, in one struct the hot-reload host can hold.
//
// A reloaded shared library gets its globals zeroed. Most of what is in here is
// cheap to lose (a menu cursor), but `level` owns an Arena -- GPU models, a
// collision world and a dynamic array -- so dropping it on every rebuild would
// leak video memory and blank the live zone. Keeping it in host memory is what
// makes a reload mid-level survivable.
//
// The globals below are POINTERS into a Store, so every call site still reads
// `menu.cursor` and knows nothing about any of this. `bind` re-points them.
Store :: struct {
	splash: Splash_State,
	inv:    Inv_State,
	forge:  Forge_State,
	menu:  Menu_State,
	level: Level_State,
	pick:  Pick_State,
	draft: Draft,
	sheet: Sheet_State,
	slots: Slots_State,
	cut:   Cut_State,
	hud:   Hud_State,
	opts:  Options_State,
}

// Standalone builds and the test harnesses never call `bind`; @(init) points
// everything at this so there is no such thing as an unbound state.
@(private)
fallback: Store

store: ^Store
splash: ^Splash_State
inv: ^Inv_State
forge: ^Forge_State
menu: ^Menu_State
level: ^Level_State
pick: ^Pick_State
draft: ^Draft
sheet: ^Sheet_State
slots: ^Slots_State
cut: ^Cut_State
hud: ^Hud_State
opts: ^Options_State

bind :: proc "contextless" (s: ^Store) {
	store = s
	splash = &s.splash
	inv = &s.inv
	forge = &s.forge
	menu = &s.menu
	level = &s.level
	pick = &s.pick
	draft = &s.draft
	sheet = &s.sheet
	slots = &s.slots
	cut = &s.cut
	hud = &s.hud
	opts = &s.opts
}

@(init)
_bind_fallback :: proc "contextless" () {
	bind(&fallback)
}

// Re-points every proc pointer that persists across a reload. `app.State` holds
// enter/update/draw pointers straight into this library, and after a rebuild
// they address code that no longer exists -- so registration has to run again.
// Anything else that stores a proc pointer must be refreshed here too, which is
// why the main menu uses an action enum instead.
rebind_procs :: proc(g: ^app.Game) {
	register(g)
}

// Kept so `assets` and `states` are re-pointed together at the same moment.
bind_all :: proc(s: ^Store, a: ^assets.Store) {
	bind(s)
	assets.bind(a)
}
