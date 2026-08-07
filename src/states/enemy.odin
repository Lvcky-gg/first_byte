package states

import "../anim"
import "../app"
import "../phys"
import "../ui"
import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

// D1: a trash enemy that notices you, walks over, and swings once.
//
// Deliberately readable rather than clever. A souls trash mob's whole job is to
// telegraph, commit, and be punishable -- an enemy that reacts instantly is not
// hard, it is unfair, and there is nothing to learn from it. So every attack
// spends WIND_UP visibly winding up before the damage window opens, and the
// recovery afterwards is long enough to be the player's turn.

MAX_ENEMIES :: 8

Enemy_State :: enum u8 {
	Idle, // has not seen you
	Chase, // has, and is closing
	Wind_Up, // committed to a swing, damage not live yet -- the tell
	Strike, // damage window is open
	Recover, // whiffed or connected; punishable
	Hurt, // staggered by a hit
	Dead,
}

// Tuning. First honest guesses, meant to be argued with while playing.
ENEMY_SIGHT :: f32(13) // notices you inside this
ENEMY_LEASH :: f32(22) // gives up past this from where it started
ENEMY_SPEED :: f32(3.1) // slower than the player's run, faster than their walk
ENEMY_REACH :: f32(2.1) // starts a swing inside this
// A swing is a swing, not a sphere. Range alone let a thrall hit a player
// standing behind it, beside it, or four metres above it on a ledge -- all of
// which it did, because the only test was horizontal distance.
ENEMY_ARC :: f32(0.35) // cos of the half-angle: about 70 degrees either side
ENEMY_HIGH :: f32(1.5) // vertical reach; a ledge is out of its league
ENEMY_TURN :: f32(6) // radians/sec; slow enough to be circled

ENEMY_WIND_UP :: f32(0.45) // the tell
ENEMY_STRIKE :: f32(0.14) // damage is live only here
ENEMY_RECOVER :: f32(0.70) // your window
ENEMY_HURT :: f32(0.35)
ENEMY_DEATH_HOLD :: f32(2.5) // lies there this long, then stops being drawn

ENEMY_DAMAGE :: 42
ENEMY_HP :: 60 // two hits from a Smith's Blade. "Killed easily", as asked.

// What a thrall is worth. A constant while there is one kind of enemy; it moves
// into an enemy table the moment there are two, the same way item stats live in
// `items` rather than in the code that swings them.
//
// Priced against the Forge: a level at starting stats costs 496, so this is
// four kills. Two thralls per rest cycle means a level is roughly two trips out
// and back -- close enough to souls pacing to start tuning from.
ENEMY_BYTES :: 124

Enemy :: struct {
	alive:    bool,
	pos:      Vec3,
	home:     Vec3, // where it started; it walks back here when it loses you
	yaw:      f32,
	hp:       int,
	state:    Enemy_State,
	t:        f32, // seconds in the current state
	hit_done: bool, // this swing has already landed; one hit per swing
	landed:   bool, // set the frame it connects; the arena consumes it
	rig:      anim.Rig,
	clip:     anim.Clip_Id,
	clip_t:   f32,
}


// Roughly chest height on a 1.8 m body: where a swing connects and where the
// enemy aims. A single point rather than a capsule is enough while there is one
// attack and no positional damage.
ENEMY_CENTER :: Vec3{0, 1.0, 0}

@(private = "file")
enemy_go :: proc(e: ^Enemy, to: Enemy_State, clip: anim.Clip_Id) {
	e.state = to
	e.t = 0
	if e.clip != clip {
		e.clip = clip
		e.clip_t = 0
	}
}

enemy_spawn :: proc(e: ^Enemy, at: Vec3, model: rl.Model, path: cstring) {
	e^ = {}
	e.alive = true
	e.pos = at
	e.home = at
	e.hp = ENEMY_HP
	e.state = .Idle
	e.clip = .Idle
	// Its own rig: two enemies mid-swing are at different points in the same
	// clip, and a shared rig would pose them identically.
	anim.rig_load(&e.rig, model, path)
}

enemy_unload :: proc(e: ^Enemy) {
	anim.rig_unload(&e.rig)
	e^ = {}
}

// --- the fight ----------------------------------------------------------------

// Hurting one. Returns true if this killed it, so the caller can react.
enemy_hurt :: proc(e: ^Enemy, amount: int) -> bool {
	if !e.alive || e.state == .Dead do return false
	e.hp -= amount
	if e.hp <= 0 {
		e.hp = 0
		enemy_go(e, .Dead, .Death)
		return true
	}
	// Being hit interrupts a swing. Without this an enemy that has committed
	// cannot be stopped, and trading blows becomes the only tactic there is.
	enemy_go(e, .Hurt, .Stagger)
	return false
}

enemy_update :: proc(
	e: ^Enemy,
	g: ^app.Game,
	p: ^Player,
	w: ^phys.World,
	model: rl.Model,
	scratch: ^[dynamic]i32,
	dt: f32,
) {
	if !e.alive do return
	e.t += dt
	e.clip_t += dt

	if e.state == .Dead {
		if e.t > ENEMY_DEATH_HOLD do e.alive = false
		return
	}

	to_player := p.pos - e.pos
	to_player.y = 0
	dist := linalg.length(to_player)

	// Face the player only while it is free to. Once it commits to a swing it
	// stops tracking -- an enemy that keeps turning through its own wind-up
	// cannot be dodged by moving, which makes the telegraph decorative and
	// circling pointless. Committing is what makes the tell mean something.
	tracking := e.state == .Idle || e.state == .Chase
	if tracking && dist > 0.01 {
		want := math.atan2(to_player.x, to_player.z)
		e.yaw = approach_angle(e.yaw, want, ENEMY_TURN * dt)
	}

	switch e.state {
	case .Idle:
		if dist < ENEMY_SIGHT do enemy_go(e, .Chase, .Run)

	case .Chase:
		if linalg.length(e.pos - e.home) > ENEMY_LEASH {
			enemy_go(e, .Idle, .Idle)
			break
		}
		if dist <= ENEMY_REACH {
			enemy_go(e, .Wind_Up, .Attack_Light_1)
			break
		}
		step := linalg.normalize0(to_player) * ENEMY_SPEED
		// Through the physics world, not straight through walls: it has to get
		// stuck on geometry the same way the player does, or it can cheat.
		// Shares the arena's query buffer rather than allocating one per frame.
		r := phys.move(w, e.pos, {step.x, GRAVITY * dt, step.z}, p.capsule, dt, scratch)
		e.pos = r.position

	case .Wind_Up:
		if e.t >= ENEMY_WIND_UP {
			e.hit_done = false
			enemy_go(e, .Strike, .Attack_Light_1)
		}

	case .Strike:
		if !e.hit_done && enemy_can_reach(e, p) {
			e.hit_done = true
			// i-frames are the point of the roll; this is the first thing that
			// ever reads them.
			if !p.invulnerable {
				g.world.hp = max(g.world.hp - ENEMY_DAMAGE, 0)
				e.landed = true // the arena turns this into hitstop and shake
			}
		}
		if e.t >= ENEMY_STRIKE do enemy_go(e, .Recover, .Attack_Light_1)

	case .Recover:
		if e.t >= ENEMY_RECOVER do enemy_go(e, .Chase, .Run)

	case .Hurt:
		if e.t >= ENEMY_HURT do enemy_go(e, .Chase, .Run)

	case .Dead:
	}

	// Pose from whatever clip the state chose. Looping only for the states that
	// are a standing condition rather than a one-shot action.
	loop := e.clip == .Idle || e.clip == .Run
	anim.pose_single(&e.rig, model, e.clip, e.clip_t, loop)
}

// Whether this enemy's swing actually reaches the player: in front, in range,
// and at roughly the same height.
enemy_can_reach :: proc(e: ^Enemy, p: ^Player) -> bool {
	to := p.pos - e.pos
	if abs(to.y) > ENEMY_HIGH do return false

	flat := Vec3{to.x, 0, to.z}
	d := linalg.length(flat)
	if d > ENEMY_REACH + 0.4 do return false
	if d < 0.01 do return true // standing inside it; call that a hit

	facing := Vec3{math.sin(e.yaw), 0, math.cos(e.yaw)}
	return linalg.dot(flat / d, facing) >= ENEMY_ARC
}

// Where a swing has to reach to connect with this enemy.
enemy_center :: proc(e: ^Enemy) -> Vec3 {
	return e.pos + ENEMY_CENTER
}

enemy_alive :: proc(e: ^Enemy) -> bool {
	return e.alive && e.state != .Dead
}

// The tell, drawn rather than animated: greybox clips have no readable wind-up
// of their own, and an attack a player cannot see coming is not a fight. Comes
// out the moment real animation lands.
enemy_telegraph :: proc(e: ^Enemy) -> (rl.Color, bool) {
	#partial switch e.state {
	case .Wind_Up:
		// Brightens through the wind-up, so the tell has a rising edge rather
		// than just being "on".
		k := clamp(e.t / ENEMY_WIND_UP, 0, 1)
		return rl.ColorLerp(ui.COL_BLOOD, ui.COL_HOT, k), true
	case .Strike:
		return rl.Color{255, 120, 80, 255}, true
	}
	return {}, false
}
