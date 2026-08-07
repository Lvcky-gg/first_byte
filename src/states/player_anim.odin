package states

import "../anim"
import rl "vendor:raylib"

// B2: the clip state machine. Decides which clip the player should be in from
// what the controller is actually doing, and cross-fades rather than cutting.
//
// **In-place, not root motion** (the decision the slice brief defers to B2).
// The greybox clips carry no root translation at all -- `roll` spins the root
// bone 360 degrees on the spot -- so there is nothing to extract, and the
// controller already owns every metre the player travels. Attacks may want root
// motion once real animation is authored; the rule from the pipeline notes is
// that it must be consistent *per character*, so that would be a whole-rig
// change, not a per-clip one.

Anim_State :: enum u8 {
	Idle,
	Walk,
	Run,
	Jump,
	Roll,
	Drink,
	Attack,
}

// Cross-fade lengths, per transition into a state. A roll has to commit
// instantly or it stops reading as an i-frame window; idle can afford to ease.
BLEND_TO_IDLE :: f32(0.18)
BLEND_TO_WALK :: f32(0.15)
BLEND_TO_RUN :: f32(0.12)
// A jump leaves the ground on one frame; easing into it reads as floating.
BLEND_TO_JUMP :: f32(0.08)
BLEND_TO_ROLL :: f32(0.06)
// A swing has to start on the frame it is pressed or the weapon feels like it
// belongs to someone else. Shortest blend in the game, deliberately.
BLEND_TO_ATTACK :: f32(0.05)
// Raising a flask is a slower, softer motion than a swing.
BLEND_TO_DRINK :: f32(0.14)

// Below this the character is standing still as far as animation is concerned.
WALK_ANIM_SPEED :: f32(0.35)

// Walk above / run below. The controller tops out at WALK_SPEED (2.6) without
// sprint and RUN_SPEED (5.4) with it, so the boundary sits between the two --
// far enough from both that neither steady state sits on the edge and flickers.
RUN_ANIM_SPEED :: f32(4.0)

// B3: the roll's invulnerability window, as a fraction of the roll clip.
//
// Deliberately NOT the whole roll. A dodge that is invulnerable from the first
// frame to the last teaches nothing -- the skill in the genre is the timing,
// which only exists because the startup and the recovery can both be punished.
// Souls-ish: a beat of startup, a generous middle, a real recovery tail.
ROLL_IFRAMES :: anim.Window {
	from = 0.15,
	to   = 0.62,
}

Player_Anim :: struct {
	rig:       anim.Rig,
	shader:    rl.Shader,
	state:     Anim_State,
	clip:      anim.Clip_Id,
	time:      f32,
	// the clip being faded out of
	prev:      anim.Clip_Id,
	prev_time: f32,
	prev_loop: bool,
	blend:     f32, // 0 = fully previous, 1 = fully current
	blend_dur: f32,
	// Which swing is currently playing; see Player.attack_seq.
	attack_seq: u32,
	drink_seq:  u32,
	ready:     bool,
}

player_anim_load :: proc(pa: ^Player_Anim, model: rl.Model, path: cstring) -> bool {
	player_anim_unload(pa)
	if !anim.rig_load(&pa.rig, model, path) do return false

	pa.shader = anim.load_skinning_shader()
	if !rl.IsShaderValid(pa.shader) {
		// Without the shader the mesh still draws, just frozen in bind pose --
		// visibly wrong rather than invisible, which is the right failure.
		rl.TraceLog(.WARNING, "ANIM: skinning shader failed; character will not deform")
		anim.rig_unload(&pa.rig)
		return false
	}
	anim.use_skinning(model, pa.shader)

	pa.state = .Idle
	pa.clip = .Idle
	pa.prev = .Idle
	pa.blend = 1
	pa.ready = true
	return true
}

player_anim_unload :: proc(pa: ^Player_Anim) {
	if pa.ready {
		anim.rig_unload(&pa.rig)
		if rl.IsShaderValid(pa.shader) do rl.UnloadShader(pa.shader)
	}
	pa^ = {}
}

@(private = "file")
clip_for :: proc(s: Anim_State) -> anim.Clip_Id {
	switch s {
	case .Idle:
		return .Idle
	case .Walk:
		return .Walk
	case .Run:
		return .Run
	case .Jump:
		return .Jump
	case .Roll:
		return .Roll
	case .Drink:
		return .Drink
	case .Attack:
		return .Attack_Light_1
	}
	return .Idle
}

// The clip a state actually plays on *this* body, in order of preference.
//
// Bodies are animated incrementally -- the greybox blockout has no walk, and a
// character part-way through a Mixamo set may have little else. Every state
// still has to play something, because `anim.sample` returns early on a clip
// the rig does not have and leaves the pose frozen mid-stride rather than
// falling back to anything.
@(private = "file")
first_of :: proc(r: ^anim.Rig, ids: ..anim.Clip_Id) -> anim.Clip_Id {
	for id in ids {
		if anim.has_clip(r, id) do return id
	}
	// Last resort: anything at all beats a frozen pose.
	for id in anim.Clip_Id {
		if id != .None && anim.has_clip(r, id) do return id
	}
	return .Idle
}

@(private = "file")
resolve_clip :: proc(r: ^anim.Rig, s: Anim_State) -> anim.Clip_Id {
	switch s {
	case .Idle:
		return first_of(r, .Idle, .Walk, .Run)
	case .Walk:
		return first_of(r, .Walk, .Run, .Idle)
	case .Run:
		return first_of(r, .Run, .Walk, .Idle)
	case .Jump:
		return first_of(r, .Jump, .Idle)
	case .Roll:
		return first_of(r, .Roll, .Idle, .Walk)
	case .Drink:
		// No body has a drink clip yet. Falling back to idle means the character
		// stands still for the duration rather than freezing mid-stride, and the
		// moment one is imported it plays with no other change.
		return first_of(r, .Drink, .Idle)
	case .Attack:
		return first_of(r, .Attack_Light_1, .Idle)
	}
	return .Idle
}

@(private = "file")
blend_for :: proc(s: Anim_State) -> f32 {
	switch s {
	case .Idle:
		return BLEND_TO_IDLE
	case .Walk:
		return BLEND_TO_WALK
	case .Run:
		return BLEND_TO_RUN
	case .Jump:
		return BLEND_TO_JUMP
	case .Roll:
		return BLEND_TO_ROLL
	case .Drink:
		return BLEND_TO_DRINK
	case .Attack:
		return BLEND_TO_ATTACK
	}
	return BLEND_TO_IDLE
}

// A jump holds on its last frame like a roll does: the clip is a takeoff and a
// fall, and how long you are in the air is the controller's business, not the
// clip's. Looping it would restart the takeoff mid-flight.
@(private = "file")
loops :: proc(s: Anim_State) -> bool {
	return s != .Roll && s != .Jump && s != .Attack && s != .Drink
}

// Starts a cross-fade into `to`, keeping the outgoing clip frozen in time so
// the fade reads as a blend between two poses rather than two moving clips.
@(private = "file")
transition :: proc(pa: ^Player_Anim, to: Anim_State) {
	if pa.state == to do return
	pa.prev = pa.clip
	pa.prev_time = pa.time
	pa.prev_loop = loops(pa.state)
	pa.state = to
	pa.clip = resolve_clip(&pa.rig, to)
	pa.time = 0
	pa.blend = 0
	pa.blend_dur = max(blend_for(to), 0.001)
}

player_anim_update :: proc(pa: ^Player_Anim, p: ^Player, model: rl.Model, dt: f32) {
	if !pa.ready do return

	pa.time += dt
	if pa.blend < 1 {
		pa.blend = min(pa.blend + dt / pa.blend_dur, 1)
	}

	// --- pick the state ---
	// The roll owns the character until its clip finishes; everything else is
	// read straight off the controller each frame.
	if p.rolling {
		// A roll off a ledge stays a roll; it owns the character until it ends.
		transition(pa, .Roll)
	} else if p.drinking {
		if p.drink_seq != pa.drink_seq {
			pa.drink_seq = p.drink_seq
			pa.state = .Idle // same re-entry trap as the swing; see attack_seq
		}
		transition(pa, .Drink)
	} else if p.attacking {
		if p.attack_seq != pa.attack_seq {
			pa.attack_seq = p.attack_seq
			// Defeat transition()'s same-state early-out. Without this a press on
			// the frame the previous swing ended finds the machine still in
			// Attack, resumes a clip that has already finished, and the swing is
			// swallowed on its first frame.
			pa.state = .Idle
		}
		transition(pa, .Attack)
	} else if !p.grounded && anim.has_clip(&pa.rig, .Jump) {
		// Gated on the clip existing so a body without one keeps doing what it
		// did before jump was a state -- the greybox blockout reads its
		// airborne pose off speed, and falling back to idle would be a
		// regression rather than a fallback.
		transition(pa, .Jump)
	} else if p.speed > RUN_ANIM_SPEED {
		transition(pa, .Run)
	} else if p.speed > WALK_ANIM_SPEED {
		transition(pa, .Walk)
	} else {
		transition(pa, .Idle)
	}

	// --- i-frames, off clip time ---
	// Read from the clip's own progress, so retiming or replacing the roll
	// animation moves the window with it instead of desyncing from it.
	p.invulnerable =
		pa.state == .Roll && anim.window_active(player_anim_progress(pa), ROLL_IFRAMES)

	// The clip ends the swing, not a timer. ADR-005's rule: a duration written
	// down beside an animation is a duration that will drift from it. A body
	// with no attack clip has zero length, so progress reads 1 immediately and
	// the attack ends the same frame rather than locking the character.
	if pa.state == .Attack && player_anim_progress(pa) >= 1 {
		p.attacking = false
	}

	// --- sample, blend, pose ---
	r := &pa.rig
	anim.sample(r, pa.clip, pa.time, loops(pa.state), r.la)
	if pa.blend >= 1 {
		anim.apply(r, model, r.la)
		return
	}
	anim.sample(r, pa.prev, pa.prev_time, pa.prev_loop, r.lb)
	anim.blend_into(r, r.lb, r.la, pa.blend, r.lo)
	anim.apply(r, model, r.lo)
}

// How far through a non-looping clip we are, 0..1. The roll's length is what
// drives the controller's lunge, so the two cannot drift apart.
player_anim_progress :: proc(pa: ^Player_Anim) -> f32 {
	if !pa.ready do return 1
	len := anim.clip_length(&pa.rig, pa.clip)
	if len <= 0 do return 1
	return clamp(pa.time / len, 0, 1)
}

player_anim_state_name :: proc(pa: ^Player_Anim) -> cstring {
	switch pa.state {
	case .Idle:
		return "idle"
	case .Walk:
		return "walk"
	case .Run:
		return "run"
	case .Jump:
		return "jump"
	case .Roll:
		return "roll"
	case .Drink:
		return "drink"
	case .Attack:
		return "attack"
	}
	return "?"
}
