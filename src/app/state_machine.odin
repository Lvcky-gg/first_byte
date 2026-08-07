package app

import rl "vendor:raylib"

MAX_STACK :: 8

// Every screen and every level is a State. Levels are not a special case of the
// machine -- they are states that happen to share their update/draw procs and
// pull their content from the level table in `states`.
State_Id :: enum u8 {
	None,
	Splash, // the studio screen, first thing on screen and shown once
	Main_Menu,
	Inventory,
	Forge,
	Options,
	Pause,

	// The new-descent flow, in the order the player walks it. These sit before
	// the levels because `is_level` is a range check on the ordering below.
	Save_Slots,
	Class_Select,
	Creation,
	Cutscene,

	// --- levels: keep contiguous, `is_level` depends on the ordering ---
	Bridge,
	Cathedral,
	Wilds,
	Forge_Heart,
	Silent_Catch,
	Leak,
	Well,
	First_Byte,
}

FIRST_LEVEL :: State_Id.Bridge
LAST_LEVEL :: State_Id.First_Byte

is_level :: proc(id: State_Id) -> bool {
	return id >= FIRST_LEVEL && id <= LAST_LEVEL
}

State :: struct {
	id:      State_Id,
	name:    cstring,
	// An overlay draws on top of the state beneath it instead of replacing it,
	// so Pause can dim a live level rather than blanking it.
	overlay: bool,
	enter:   proc(g: ^Game),
	exit:    proc(g: ^Game),
	update:  proc(g: ^Game, dt: f32),
	draw:    proc(g: ^Game),
}

Transition_Kind :: enum u8 {
	None,
	Push, // keep the current state, run a new one on top (pause, menus)
	Pop, // return to the state beneath
	Replace, // swap the top state (level -> level)
	Quit,
}

Transition :: struct {
	kind:   Transition_Kind,
	target: State_Id,
	fade:   bool,
}

Fade_Phase :: enum u8 {
	Idle,
	Out, // screen going to black, transition applies at the far end
	In, // black lifting off the new state
}

FADE_OUT_TIME :: 0.28
FADE_IN_TIME :: 0.40

State_Machine :: struct {
	stack:         [MAX_STACK]State_Id,
	count:         int,
	pending:       Transition,
	phase:         Fade_Phase,
	fade:          f32, // 0 = fully visible, 1 = fully black
	debug_overlay: bool,
}

sm_init :: proc(sm: ^State_Machine, initial: State_Id) {
	sm.stack[0] = initial
	sm.count = 1
	sm.phase = .In
	sm.fade = 1
}

sm_top :: proc(sm: ^State_Machine) -> State_Id {
	if sm.count == 0 do return .None
	return sm.stack[sm.count - 1]
}

// States must not mutate the stack while they are updating, so transitions are
// requested and applied at a safe point (the far end of the fade-out).
sm_request :: proc(g: ^Game, t: Transition) {
	if g.sm.pending.kind != .None || g.sm.phase != .Idle do return
	g.sm.pending = t
	g.sm.phase = t.fade ? .Out : .Idle
	if !t.fade {
		sm_apply(g)
	}
}

goto_state :: proc(g: ^Game, target: State_Id, fade := true) {
	sm_request(g, Transition{kind = .Replace, target = target, fade = fade})
}

push_state :: proc(g: ^Game, target: State_Id, fade := false) {
	sm_request(g, Transition{kind = .Push, target = target, fade = fade})
}

pop_state :: proc(g: ^Game, fade := false) {
	sm_request(g, Transition{kind = .Pop, fade = fade})
}

quit_game :: proc(g: ^Game) {
	sm_request(g, Transition{kind = .Quit, fade = true})
}

// Input is locked while a fade is running so a held key can't drive the state
// underneath a transition that is already committed.
accepts_input :: proc(g: ^Game) -> bool {
	return g.sm.phase == .Idle && g.sm.pending.kind == .None
}

@(private = "file")
sm_apply :: proc(g: ^Game) {
	t := g.sm.pending
	g.sm.pending = {}

	switch t.kind {
	case .None:
	case .Quit:
		// unwind the whole stack so every exit proc still runs
		for g.sm.count > 0 {
			sm_pop_raw(g)
		}
		g.running = false
	case .Replace:
		if g.sm.count > 0 {
			sm_pop_raw(g)
		}
		sm_push_raw(g, t.target)
	case .Push:
		sm_push_raw(g, t.target)
	case .Pop:
		if g.sm.count > 1 {
			sm_pop_raw(g)
		}
	}
}

@(private = "file")
sm_push_raw :: proc(g: ^Game, id: State_Id) {
	assert(g.sm.count < MAX_STACK, "state stack overflow")
	g.sm.stack[g.sm.count] = id
	g.sm.count += 1
	if enter := g.states[id].enter; enter != nil {
		enter(g)
	}
}

@(private = "file")
sm_pop_raw :: proc(g: ^Game) {
	id := g.sm.stack[g.sm.count - 1]
	if exit := g.states[id].exit; exit != nil {
		exit(g)
	}
	g.sm.count -= 1
}

sm_update :: proc(g: ^Game, dt: f32) {
	switch g.sm.phase {
	case .Out:
		g.sm.fade += dt / FADE_OUT_TIME
		if g.sm.fade >= 1 {
			g.sm.fade = 1
			sm_apply(g)
			g.sm.phase = .In
		}
	case .In:
		g.sm.fade -= dt / FADE_IN_TIME
		if g.sm.fade <= 0 {
			g.sm.fade = 0
			g.sm.phase = .Idle
		}
	case .Idle:
	}

	if g.sm.count == 0 do return
	if update := g.states[sm_top(&g.sm)].update; update != nil {
		update(g, dt)
	}
}

sm_draw :: proc(g: ^Game) {
	if g.sm.count == 0 do return

	// walk down to the deepest state that actually paints the screen, then
	// draw back up through the overlays sitting on it
	base := g.sm.count - 1
	for base > 0 && g.states[g.sm.stack[base]].overlay {
		base -= 1
	}
	for i in base ..< g.sm.count {
		if draw := g.states[g.sm.stack[i]].draw; draw != nil {
			draw(g)
		}
	}
}

sm_draw_fade :: proc(g: ^Game) {
	if g.sm.fade <= 0 do return
	rl.DrawRectangle(
		0,
		0,
		rl.GetScreenWidth(),
		rl.GetScreenHeight(),
		{0, 0, 0, u8(clamp(g.sm.fade, 0, 1) * 255)},
	)
}
