package states

import "../input"
import "../phys"
import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

// Milestone A: the character controller and the camera that follows it.
// No animation yet -- the model is drawn in bind pose, and the state readout on
// the debug overlay is how movement is judged until clips are wired in B2.

Vec3 :: rl.Vector3

// Souls movement: deliberate, with weight. Numbers here are the first honest
// guess and are meant to be tuned against the debug overlay, not defended.
WALK_SPEED :: f32(2.6)
RUN_SPEED :: f32(5.4)
ACCEL :: f32(38)
AIR_ACCEL :: f32(8)
FRICTION :: f32(14)
GRAVITY :: f32(-22)
JUMP_SPEED :: f32(6.4)
TURN_RATE :: f32(14) // how fast the body swings to face the move direction

// The roll. B2 only owns the *state*; the i-frames that make it a dodge are
// B3. It moves the character because the clip does not -- see the in-place
// decision in player_anim.odin.
ROLL_TIME :: f32(0.62) // must be <= the roll clip length, or it cuts
ROLL_SPEED :: f32(7.2)
ROLL_END_SPEED :: f32(1.4) // what you are left with on recovery

// How much of your movement survives a swing. Souls attacks are not a full
// freeze; you keep a shuffle so the character never looks stuck.
ATTACK_MOVE_DAMP :: f32(0.22)

// The flask. Slow on purpose: drinking has to be a decision with a cost, and
// the cost is the window it leaves open. An enemy's recovery is 0.70s, so a
// 1.15s drink does not fit inside one -- you have to make room for it.
DRINK_TIME :: f32(1.15)
// When the heal actually lands. Rolling before this cancels the heal and the
// charge is still gone, which is the souls bargain: you committed.
DRINK_HEAL_AT :: f32(0.55)
DRINK_MOVE_DAMP :: f32(0.30)

// B4 -- the stamina economy. Souls rules: stamina gates *actions*, never
// walking, so an empty bar leaves you shuffling and defenceless rather than
// frozen. Regen pauses briefly after a spend so that spamming is punished by
// the pause, not by a smaller number.
ROLL_COST :: f32(28)
SPRINT_DRAIN :: f32(16) // per second while actually running
STAMINA_REGEN :: f32(38) // per second
REGEN_DELAY :: f32(0.55) // after the last spend
// Hitting zero locks actions out until this fraction has come back. Without it
// a player at 1 stamina rolls, lands at 0, and rolls again the next frame.
EXHAUST_RELEASE :: f32(0.25)

// Equip load's tax on the controller. All 1.0 means "carrying nothing that
// matters", which is what a harness or a debug jump gets -- and note these are
// multipliers, so a zeroed struct is not "no penalty", it is no stamina regen
// and a roll that goes nowhere. `player_init` sets KIT_NONE for that reason.
Kit :: struct {
	roll_cost:   f32,
	regen:       f32,
	roll_speed:  f32,
	// Absolute, not a multiplier: it is the equipped weapon's own cost from the
	// item table. A bare-handed default still has to be payable.
	attack_cost: f32,
}

KIT_NONE :: Kit{1, 1, 1, 14}

// Set whenever the equipped kit changes -- on entering a zone, and again the
// moment something is equipped from the inventory screen, or the tax would only
// apply after a reload.
player_apply_kit :: proc(p: ^Player, m: Kit) {
	p.kit = m
}

Player :: struct {
	pos:           Vec3,
	vel:           Vec3,
	yaw:           f32, // facing, radians
	capsule:       phys.Capsule,
	grounded:      bool,
	ground_normal: Vec3,
	stepped:       bool,
	on_wall:       bool,
	speed:         f32, // horizontal, drives the animation state machine
	rolling:       bool,
	roll_t:        f32, // seconds into the current roll
	roll_dir:      Vec3, // locked at the moment the roll starts
	// B3: set from the roll clip's i-frame window, not from a wall clock
	invulnerable:  bool,
	// B4
	stamina:       f32,
	stamina_max:   f32,
	// What the equipped kit costs. Handed in rather than looked up, the same way
	// stamina_max is: the controller stays a pure simulation and never learns
	// what an item is.
	kit:           Kit,
	// C1: the swing. Owned by the clip -- player_anim clears it when the
	// animation finishes, so retiming the attack retimes the commitment and the
	// two cannot drift apart.
	attacking:     bool,
	attack_t:      f32,
	// Bumped on every fresh press. The animation compares it against the swing
	// it is already playing, so pressing again on the very frame the last swing
	// ended starts a new one instead of resuming a finished clip.
	attack_seq:    u32,
	// C3: set by the arena each frame while a target is held. The controller
	// takes the facing from here instead of from the direction of travel, which
	// is the whole difference between circling something and running past it.
	locked:        bool,
	lock_at:       Vec3,
	// D3: the flask. Set by the arena, which owns the charges and the HP; the
	// controller only knows that drinking plants you and that rolling ends it.
	drinking:      bool,
	drink_t:       f32,
	drink_seq:     u32,
	exhausted:     bool, // hit zero; locked out until EXHAUST_RELEASE
	regen_hold:    f32, // seconds left before regen resumes
	sprinting:     bool,
}

// Whether the player can pay for an action right now.
can_act :: proc(p: ^Player, cost: f32) -> bool {
	return !p.exhausted && p.stamina >= cost
}

@(private = "file")
spend :: proc(p: ^Player, cost: f32) {
	p.stamina = max(p.stamina - cost, 0)
	p.regen_hold = REGEN_DELAY
	if p.stamina <= 0 do p.exhausted = true
}

// Angle of the surface underfoot, in degrees. 0 is flat.
player_slope :: proc(p: Player) -> f32 {
	if !p.grounded do return 0
	return math.acos(clamp(p.ground_normal.y, -1, 1)) * math.DEG_PER_RAD
}

// `stamina_max` comes from the character's Temper stat, so levelling is felt in
// the bar rather than only in a menu.
player_init :: proc(p: ^Player, at: Vec3, stamina_max: f32 = 100) {
	p^ = {}
	p.pos = at
	p.capsule = phys.DEFAULT_CAPSULE
	p.stamina_max = max(stamina_max, 1)
	p.stamina = p.stamina_max
	p.kit = KIT_NONE // multipliers: zeroed means no regen at all
}

// Regen, exhaustion release, and the post-spend pause. Separate from movement
// because it keeps running while the roll owns the controller.
@(private = "file")
tick_stamina :: proc(p: ^Player, dt: f32) {
	// Spend the hold first, then regen with whatever time is left over. Doing
	// it as an if/else instead throws away the remainder of any frame the hold
	// expires in, which makes recovery quietly frame-rate dependent.
	left := dt
	if p.regen_hold > 0 {
		used := min(p.regen_hold, left)
		p.regen_hold -= used
		left -= used
	}
	if left > 0 && p.stamina < p.stamina_max {
		p.stamina = min(p.stamina + STAMINA_REGEN * p.kit.regen * left, p.stamina_max)
	}
	if p.exhausted && p.stamina >= p.stamina_max * EXHAUST_RELEASE {
		p.exhausted = false
	}
}

// --- camera ------------------------------------------------------------------

MOUSE_SENS :: f32(0.0026)
CAM_DIST :: f32(4.6)
CAM_HEIGHT :: f32(1.45) // pivot, roughly the character's chest
CAM_MIN_PITCH :: f32(-1.15)
CAM_MAX_PITCH :: f32(0.85)
CAM_PULL_IN :: f32(28) // snap in fast when something occludes
CAM_PUSH_OUT :: f32(4) // ease back out slowly, or the view jitters on corners
CAM_MARGIN :: f32(0.22) // keep the eye off the surface it hit

Cam :: struct {
	yaw:    f32,
	pitch:  f32,
	dist:   f32,
	rl_cam: rl.Camera3D,
}

cam_init :: proc(c: ^Cam, behind_yaw: f32) {
	c.yaw = behind_yaw
	c.pitch = -0.18
	c.dist = CAM_DIST
	c.rl_cam = {
		up         = {0, 1, 0},
		fovy       = 55,
		projection = .PERSPECTIVE,
	}
}

cam_look :: proc(c: ^Cam, delta: rl.Vector2) {
	c.yaw -= delta.x * MOUSE_SENS
	c.pitch = clamp(c.pitch - delta.y * MOUSE_SENS, CAM_MIN_PITCH, CAM_MAX_PITCH)
}

// Unit vector the camera is looking along, and the flattened forward/right the
// player moves by. Movement is camera-relative, which is what makes a
// third-person controller feel like one.
cam_basis :: proc(c: Cam) -> (forward: Vec3, right: Vec3) {
	forward = {math.sin(c.yaw), 0, math.cos(c.yaw)}
	// right = forward x up, in raylib's right-handed Y-up space. Written the
	// other way round originally, which put strafe exactly 180 degrees out:
	// pressing D moved the character screen-left, on keyboard and stick alike.
	right = {-forward.z, 0, forward.x}
	return
}

// Spring arm. Fires one ray from the pivot to where the eye wants to be and
// pulls the eye in to the first thing it meets. A ray rather than a sphere cast
// means the near plane can still clip a wall it passes exactly edge-on; the
// margin is what buys that back cheaply.
cam_update :: proc(c: ^Cam, w: ^phys.World, target: Vec3, dt: f32) {
	pivot := target + Vec3{0, CAM_HEIGHT, 0}

	dir := Vec3 {
		-math.sin(c.yaw) * math.cos(c.pitch),
		-math.sin(c.pitch),
		-math.cos(c.yaw) * math.cos(c.pitch),
	}
	dir = linalg.normalize0(dir)

	want := CAM_DIST
	if hit := phys.raycast(w, pivot, dir, CAM_DIST + CAM_MARGIN); hit.hit {
		want = max(hit.distance - CAM_MARGIN, 0.6)
	}

	rate := want < c.dist ? CAM_PULL_IN : CAM_PUSH_OUT
	c.dist += (want - c.dist) * clamp(rate * dt, 0, 1)

	c.rl_cam.position = pivot + dir * c.dist
	c.rl_cam.target = pivot
}

// --- controller --------------------------------------------------------------

player_update :: proc(
	p: ^Player,
	c: ^Cam,
	w: ^phys.World,
	dt: f32,
	accept_input: bool,
	scratch: ^[dynamic]i32,
) {
	forward, right := cam_basis(c^)
	tick_stamina(p, dt)

	wish: Vec3
	running := false
	// How hard the player is asking to move, 0..1. A keyboard can only ever say
	// 0 or 1; a stick says everything in between, and the controller is the
	// reason `throttle` exists at all.
	throttle: f32 = 0
	if accept_input {
		mv := input.move_axis()
		wish = right * mv.x + forward * mv.y
		throttle = min(math.sqrt(mv.x * mv.x + mv.y * mv.y), 1)
		// sprinting costs stamina, so an exhausted player drops to a walk
		running = input.down(.Sprint) && !p.exhausted

		if input.pressed(.Jump) && p.grounded && !p.rolling {
			p.vel.y = JUMP_SPEED
			p.grounded = false
		}
		// Roll commits: it locks its direction on the frame it starts, which is
		// what makes a dodge readable instead of steerable.
		roll_cost := ROLL_COST * p.kit.roll_cost
		if input.pressed(.Roll) && p.grounded && !p.rolling && can_act(p, roll_cost) {
			spend(p, roll_cost)
			// Rolling out of a drink is allowed and costs you the charge. That
			// is the point: committing to a heal in front of something that can
			// still reach you is a real mistake to make.
			p.drinking = false
			p.rolling = true
			p.roll_t = 0
			dir := wish
			if linalg.length2(dir) < 1e-6 do dir = {math.sin(p.yaw), 0, math.cos(p.yaw)}
			p.roll_dir = linalg.normalize(dir)
			p.yaw = math.atan2(p.roll_dir.x, p.roll_dir.z)
		}

		// The swing. Also a commitment: no cancelling it into a roll yet, which
		// is a C4 question (attack cancel windows) and not one to guess at now.
		if input.pressed(.Attack_Light) &&
		   p.grounded &&
		   !p.rolling &&
		   !p.attacking &&
		   can_act(p, p.kit.attack_cost) {
			spend(p, p.kit.attack_cost)
			p.attacking = true
			p.attack_t = 0
			p.attack_seq += 1
		}
	}

	if p.attacking do p.attack_t += dt
	if p.drinking {
		p.drink_t += dt
		if p.drink_t >= DRINK_TIME do p.drinking = false
	}

	// --- roll owns movement while it runs ---
	if p.rolling {
		p.roll_t += dt
		if p.roll_t >= ROLL_TIME {
			p.rolling = false
		} else {
			// ease out, so the roll lands rather than stopping dead
			k := 1 - (p.roll_t / ROLL_TIME)
			peak := ROLL_SPEED * p.kit.roll_speed
			speed := ROLL_END_SPEED + (peak - ROLL_END_SPEED) * k * k
			p.vel.x = p.roll_dir.x * speed
			p.vel.z = p.roll_dir.z * speed
			p.vel.y += GRAVITY * dt

			r := phys.move(w, p.pos, p.vel, p.capsule, dt, scratch)
			p.pos = r.position
			p.vel = r.velocity
			p.grounded = r.grounded
			p.ground_normal = r.grounded ? r.ground_normal : phys.UP
			p.stepped = r.stepped
			p.on_wall = r.hit_wall
			p.speed = linalg.length(Vec3{p.vel.x, 0, p.vel.z})
			return
		}
	}

	if p.locked && !p.rolling {
		// Face the target. Faster than the free-look turn rate: a locked
		// character that lags behind what it is looking at feels broken.
		to := p.lock_at - p.pos
		to.y = 0
		if linalg.length2(to) > 1e-6 {
			p.yaw = approach_angle(p.yaw, math.atan2(to.x, to.z), TURN_RATE * 2 * dt)
		}
		if linalg.length2(wish) > 1e-6 do wish = linalg.normalize(wish)
	} else if linalg.length2(wish) > 1e-6 {
		wish = linalg.normalize(wish)
		// face where you are going. Instant snapping reads as a bug at these
		// speeds, so the body swings round at a fixed rate.
		want_yaw := math.atan2(wish.x, wish.z)
		p.yaw = approach_angle(p.yaw, want_yaw, TURN_RATE * dt)
	}

	// Sprinting only costs while it is actually moving you -- holding shift on
	// the spot is not exertion.
	p.sprinting = running && linalg.length2(wish) > 1e-6 && p.grounded
	if p.sprinting {
		p.stamina = max(p.stamina - SPRINT_DRAIN * dt, 0)
		p.regen_hold = REGEN_DELAY
		if p.stamina <= 0 do p.exhausted = true
	}

	// A half-pressed stick walks. Full deflection without sprint still tops out
	// at WALK_SPEED, so sprint remains a deliberate act rather than a stick angle.
	top := running ? RUN_SPEED : WALK_SPEED
	if p.attacking do top *= ATTACK_MOVE_DAMP
	if p.drinking do top *= DRINK_MOVE_DAMP
	target := wish * (top * throttle)
	// Swinging plants you. Not frozen -- a souls attack still drifts a little,
	// and being unable to adjust at all reads as a lockup rather than as weight.
	accel := p.grounded ? ACCEL : AIR_ACCEL
	if p.attacking do accel *= ATTACK_MOVE_DAMP
	if p.drinking do accel *= DRINK_MOVE_DAMP

	hv := Vec3{p.vel.x, 0, p.vel.z}
	if linalg.length2(wish) > 1e-6 {
		hv = move_towards(hv, target, accel * dt)
	} else if p.grounded {
		hv = move_towards(hv, {}, FRICTION * dt)
	}
	p.vel.x, p.vel.z = hv.x, hv.z

	p.vel.y += GRAVITY * dt
	// terminal velocity, mostly so a long fall cannot outrun the substepping
	p.vel.y = max(p.vel.y, -55)

	r := phys.move(w, p.pos, p.vel, p.capsule, dt, scratch)
	p.pos = r.position
	p.vel = r.velocity
	p.grounded = r.grounded
	p.ground_normal = r.grounded ? r.ground_normal : phys.UP
	p.stepped = r.stepped
	p.on_wall = r.hit_wall
	p.speed = linalg.length(Vec3{p.vel.x, 0, p.vel.z})
}

@(private = "file")
move_towards :: proc(from, to: Vec3, max_delta: f32) -> Vec3 {
	d := to - from
	dist := linalg.length(d)
	if dist <= max_delta || dist < 1e-6 do return to
	return from + d / dist * max_delta
}

// Shortest-way-round angle interpolation, so turning from +179 to -179 is two
// degrees and not three hundred and fifty eight. Shared with the enemies, which
// turn to face the player by the same rule.
approach_angle :: proc(from, to, max_delta: f32) -> f32 {
	diff := to - from
	for diff > math.PI do diff -= 2 * math.PI
	for diff < -math.PI do diff += 2 * math.PI
	if math.abs(diff) <= max_delta do return to
	return from + math.sign(diff) * max_delta
}
