package states

import "../app"
import "../anim"
import "../assets"
import "../input"
import "../phys"
import "../ui"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import rl "vendor:raylib"

// The 3D scene a zone runs in. A zone with no arena model in its Level_Info
// still draws the old placeholder card, so the world graph stays walkable while
// only some zones have geometry.

// Just inside the fog gate, beside the beacon, facing into the arena -- which
// is where a souls player expects to be standing. Blender's (0,-12) beacon
// lands at world z=+12 after the Y-up bake, so this is in front of it.
SPAWN :: Vec3{0, 0.2, 10}
SPAWN_YAW :: f32(math.PI) // look down -z, into the room

Arena :: struct {
	world:    phys.World,
	model:    rl.Model,
	player:   rl.Model,
	loaded:   bool,
	has_body: bool,
	// The equipped weapon, and where in the rig it hangs. `weapon_bone` is
	// resolved once at load: bone indices are stable for a given glb, names are
	// stable across re-exports, so the lookup is by name and the use is by index.
	weapon:     rl.Model,
	has_weapon: bool,
	weapon_bone: int,
	grip:        rl.Matrix, // how the weapon sits in the fist
	// D1. One shared model, one rig per enemy: two of them mid-swing are at
	// different points in the same clip, so they are posed and drawn one at a
	// time rather than all sharing one pose.
	enemies:     [MAX_ENEMIES]Enemy,
	enemy_model: rl.Model,
	enemy_path:  cstring, // kept so a respawn can rebuild each enemy's rig
	has_enemies: bool,
	swing_done:  bool, // this swing has already connected; one hit per press
	hit_flash:   f32,
	// Feel, not simulation. Hitstop briefly slows the whole zone on a connect --
	// it is the cheapest thing in games that makes a hit land, and without it a
	// blade passing through a body reads as passing *by* it.
	hitstop:     f32,
	shake:       f32,
	hurt_flash:  f32, // red at the edges when the player is the one hit
	heal_flash:  f32,
	drink_healed: bool, // this drink has already landed its heal
	// D3: dying. The character stays on the floor for a beat before the world
	// takes them back to the beacon, because a respawn that is instant reads as
	// a teleport bug rather than as a death.
	dead:        bool,
	dead_t:      f32,
	stain_msg:   f32, // "bytes recovered", briefly
	gain:        int, // Bytes just earned, shown briefly beside the readout
	gain_t:      f32,
	// C3: lock-on. An index into `enemies`, or -1. Held as an index rather than
	// a pointer because the array is stable and a pointer would outlive a
	// respawn that rebuilds the slot.
	lock:        int,
	lock_t:      f32,

	level:       Level_Data, // markers authored in Blender
	props:       Prop_Models,
	near_beacon: int, // index into this zone's beacon list, or -1
	near_pickup: int, // index into this zone's pickup list, or -1
	took:        cstring,
	took_t:      f32,
	p:        Player,
	pa:       Player_Anim,
	cam:      Cam,
	scratch:  [dynamic]i32, // triangle-query buffer, reused every frame
	// debug (A4)
	show_col: bool,
	free_fly: bool,
	fly:      rl.Camera3D,
}

// `stamina_max` and `body` come from the character; a zone loaded without one
// (the harnesses, or a debug jump) falls back to the default pool and the
// greybox body.
arena_load :: proc(
	a: ^Arena,
	id: assets.Model_Id,
	stamina_max: f32 = 100,
	body: assets.Model_Id = .Chr_Player,
	weapon: assets.Model_Id = .None,
	grip_rot: Vec3 = {},
	grip_off: Vec3 = {},
) -> bool {
	arena_unload(a)
	if id == .None do return false

	path, ok := assets.resolve(assets.Model_Path[id])
	if !ok do return false

	a.model = rl.LoadModel(path)
	if a.model.meshCount == 0 do return false

	// One source of truth: collision comes out of the mesh that is drawn, so
	// they cannot drift apart the way a hand-authored collision hull does.
	phys.world_add_model(&a.world, a.model, rl.Matrix(1))
	phys.world_build(&a.world)

	if ppath, pok := assets.resolve(assets.Model_Path[body]); pok {
		a.player = rl.LoadModel(ppath)
		a.has_body = a.player.meshCount > 0
		if a.has_body {
			// A rig that fails to load leaves the model drawing in bind pose --
			// wrong, but visible, and the warning says why.
			player_anim_load(&a.pa, a.player, ppath)
		}
	}

	arena_set_weapon(a, weapon, grip_rot, grip_off)

	level_data_load(&a.level, current_level())
	arena_spawn_enemies(a, id)
	props_load(&a.props, &a.level)

	a.near_pickup = -1
	a.near_beacon = -1
	a.lock = -1
	start, start_yaw := level_start(&a.level)
	player_init(&a.p, start, stamina_max)
	a.p.yaw = start_yaw
	hud_reset()
	cam_init(&a.cam, start_yaw)
	a.fly = a.cam.rl_cam
	a.loaded = true
	return true
}

// The zone's trash mobs, from the spawn table.
@(private = "file")
arena_spawn_enemies :: proc(a: ^Arena, zone_model: assets.Model_Id) {
	zone := current_level()
	if len(a.level.spawns) == 0 do return

	path, ok := assets.resolve(assets.Model_Path[.Chr_Candle_Thrall])
	if !ok do return
	a.enemy_model = rl.LoadModel(path)
	a.enemy_path = path
	a.has_enemies = a.enemy_model.meshCount > 0
	if !a.has_enemies do return

	for i in 0 ..< min(len(a.level.spawns), MAX_ENEMIES) {
		enemy_spawn(&a.enemies[i], vec(a.level.spawns[i].pos), a.enemy_model, path)
	}
}

// Puts a different weapon in the hand, or empties it. Called on load and again
// whenever the inventory screen changes what is equipped -- swapping weapons
// has to be visible immediately, not after the next zone.
arena_set_weapon :: proc(a: ^Arena, weapon: assets.Model_Id, grip_rot, grip_off: Vec3) {
	if a.has_weapon {
		rl.UnloadModel(a.weapon)
		a.weapon = {}
		a.has_weapon = false
	}
	a.weapon_bone = -1
	a.grip =
		rl.MatrixTranslate(grip_off.x, grip_off.y, grip_off.z) *
		rl.MatrixRotateXYZ(
			{grip_rot.x * rl.DEG2RAD, grip_rot.y * rl.DEG2RAD, grip_rot.z * rl.DEG2RAD},
		)

	if !a.has_body || weapon == .None do return
	wpath, wok := assets.resolve(assets.Model_Path[weapon])
	if !wok do return

	a.weapon = rl.LoadModel(wpath)
	a.has_weapon = a.weapon.meshCount > 0
	// anim.SOCKET_WEAPON_R is built by both tools/greybox.py and
	// tools/mixamo_import.py; a rig without it just holds nothing.
	a.weapon_bone = anim.bone_index(a.player, anim.SOCKET_WEAPON_R)
	if a.has_weapon && a.weapon_bone < 0 {
		rl.TraceLog(.WARNING, "ARENA: rig has no " + anim.SOCKET_WEAPON_R + " socket")
	}
}

arena_unload :: proc(a: ^Arena) {
	if a.loaded {
		player_anim_unload(&a.pa)
		rl.UnloadModel(a.model)
		if a.has_body do rl.UnloadModel(a.player)
		if a.has_weapon do rl.UnloadModel(a.weapon)
		for i in 0 ..< MAX_ENEMIES do enemy_unload(&a.enemies[i])
		if a.has_enemies do rl.UnloadModel(a.enemy_model)
		props_unload(&a.props)
		level_data_unload(&a.level)
	}
	phys.world_destroy(&a.world)
	delete(a.scratch)
	a^ = {}
}

// Lock-on. Acquire inside RANGE, drop past BREAK -- a hysteresis gap, or the
// lock flickers on and off while you fight at the edge of it.
LOCK_RANGE :: f32(16)
LOCK_BREAK :: f32(22)
LOCK_CAM_EASE :: f32(9) // how fast the camera swings round to the target
LOCK_PITCH :: f32(-0.10) // looking very slightly down, so both bodies frame

// A fraction of the pool rather than a flat number, so the flask keeps pace
// with Iron instead of becoming irrelevant by the second level-up.
QUENCH_HEAL_FRACTION :: f32(0.45)
HEAL_FLASH_TIME :: f32(0.45)

GAIN_HOLD :: f32(1.8) // how long "+N" lingers by the Bytes readout

DEATH_HOLD :: f32(3.0) // on the floor before the world resets you
STAIN_REACH :: f32(2.0)

// How long the world holds still on a connect, and how far down. Short enough
// that it never reads as a stutter, long enough to feel like contact.
HITSTOP_HIT :: f32(0.085) // the player connecting
HITSTOP_HURT :: f32(0.055) // the player being hit
HITSTOP_SCALE :: f32(0.06)

SHAKE_ON_HURT :: f32(0.22)
SHAKE_AMOUNT :: f32(0.07)

arena_update :: proc(a: ^Arena, g: ^app.Game, dt: f32) {
	if !a.loaded do return
	live := app.accepts_input(g)

	// Timers that must keep running at real speed, or hitstop would extend
	// itself forever.
	if a.hitstop > 0 do a.hitstop = max(a.hitstop - dt, 0)
	if a.shake > 0 do a.shake = max(a.shake - dt, 0)
	if a.hurt_flash > 0 do a.hurt_flash = max(a.hurt_flash - dt, 0)

	if a.stain_msg > 0 do a.stain_msg = max(a.stain_msg - dt, 0)
	if a.gain_t > 0 do a.gain_t = max(a.gain_t - dt, 0)
	if a.heal_flash > 0 do a.heal_flash = max(a.heal_flash - dt, 0)

	// Everything below this line runs on scaled time.
	dt := a.hitstop > 0 ? dt * HITSTOP_SCALE : dt

	// --- dying ---
	if a.dead {
		a.dead_t += dt
		player_anim_update(&a.pa, &a.p, a.player, dt)
		if a.dead_t >= DEATH_HOLD do arena_respawn(a, g)
		return
	}
	if g.world.hp <= 0 {
		arena_die(a, g)
		return
	}

	// Walking back over what you dropped takes it back.
	if app.stain_pending(&g.world.stain) && g.world.stain.zone == current_level() {
		at := Vec3{g.world.stain.pos[0], g.world.stain.pos[1], g.world.stain.pos[2]}
		if linalg.length(a.p.pos - at) < STAIN_REACH {
			g.world.bytes += g.world.stain.bytes
			g.world.stain = {}
			a.stain_msg = 2.4
			app.autosave(g)
		}
	}

	when ODIN_DEBUG {
		if live && rl.IsKeyPressed(.F2) do a.show_col = !a.show_col
		if live && rl.IsKeyPressed(.F3) {
			a.free_fly = !a.free_fly
			if a.free_fly do a.fly = a.cam.rl_cam
		}
		if a.free_fly {
			if live do rl.UpdateCamera(&a.fly, .FREE)
			return
		}
	}

	// Pickups and Forges both answer to Confirm. A pickup wins when both are in
	// reach: it is the smaller, more frequent action, and resting is two steps
	// away rather than one.
	a.near_pickup = pickup_in_reach(&a.level, g, current_level(), a.p.pos)
	a.near_beacon = a.near_pickup >= 0 ? -1 : beacon_in_reach(&a.level, a.p.pos)
	if a.took_t > 0 do a.took_t = max(a.took_t - dt, 0)
	if live && a.near_beacon >= 0 && pickup_pressed() {
		forge_rest(g)
		arena_reset_zone(a, g)
		app.push_state(g, .Forge)
		rl.EnableCursor()
		return
	}
	if live && a.near_pickup >= 0 && pickup_pressed() {
		if msg, ok := take_pickup(&a.level, g, current_level(), a.near_pickup); ok {
			a.took, a.took_t = msg, 2.2
		} else if msg != "" {
			a.took, a.took_t = msg, 2.2
		}
	}

	if live && input.pressed(.Lock_On) {
		a.lock = a.lock >= 0 ? -1 : arena_acquire_lock(a)
		a.lock_t = 0
	}
	arena_tick_lock(a, live, dt)

	// --- the flask ---
	// Owned here rather than in the controller: the charges and the HP live in
	// the world, and player.odin is not allowed to know what a world is.
	// Refused at full health, so a mis-press cannot burn a charge for nothing.
	if live &&
	   input.pressed(.Flask) &&
	   !a.p.drinking &&
	   !a.p.rolling &&
	   !a.p.attacking &&
	   a.p.grounded &&
	   g.world.character.quench > 0 &&
	   g.world.hp < app.max_hp(g.world.character) {
		g.world.character.quench -= 1
		a.p.drinking = true
		a.p.drink_t = 0
		a.p.drink_seq += 1
		a.drink_healed = false
	}
	// The heal lands part-way through, not on the press. Roll out before this
	// and the charge is gone with nothing to show for it.
	if a.p.drinking && !a.drink_healed && a.p.drink_t >= DRINK_HEAL_AT {
		a.drink_healed = true
		full := app.max_hp(g.world.character)
		g.world.hp = min(g.world.hp + int(f32(full) * QUENCH_HEAL_FRACTION), full)
		a.heal_flash = HEAL_FLASH_TIME
		hud_flash_quench()
	}

	// Mouse-look is ignored while locked: the camera belongs to the target.
	if live && a.lock < 0 do cam_look(&a.cam, input.look_delta(dt))
	player_update(&a.p, &a.cam, &a.world, dt, live, &a.scratch)
	cam_update(&a.cam, &a.world, a.p.pos, dt)
	player_anim_update(&a.pa, &a.p, a.player, dt)

	// A fresh swing re-arms the hitbox. Read off the controller rather than
	// tracked separately, so it cannot get out of step with the animation.
	if !a.p.attacking do a.swing_done = false
	if a.hit_flash > 0 do a.hit_flash = max(a.hit_flash - dt, 0)

	if a.has_enemies {
		for i in 0 ..< MAX_ENEMIES {
			e := &a.enemies[i]
			enemy_update(e, g, &a.p, &a.world, a.enemy_model, &a.scratch, dt)
			_ = e
			if e.landed {
				e.landed = false
				a.hitstop = HITSTOP_HURT
				a.shake = SHAKE_ON_HURT
				a.hurt_flash = SHAKE_ON_HURT
			}
		}
		resolve_player_swing(a, g)
		separate_bodies(a)
	}

	// The arena is a box; falling out of it should not be a soft-lock while
	// there is no death loop yet.
	if a.p.pos.y < -20 {
		player_init(&a.p, SPAWN)
	}
}

// The nearest living enemy in front of the camera. In front matters: a souls
// lock grabs what you are looking at, not what happens to be closest, and
// picking something behind you is the fastest way to lose a fight.
arena_acquire_lock :: proc(a: ^Arena) -> int {
	if !a.has_enemies do return -1
	fwd, _ := cam_basis(a.cam)
	best, best_score := -1, f32(1e30)

	for i in 0 ..< MAX_ENEMIES {
		e := &a.enemies[i]
		if !enemy_alive(e) do continue
		to := enemy_center(e) - a.p.pos
		to.y = 0
		d := linalg.length(to)
		if d > LOCK_RANGE do continue
		if linalg.dot(linalg.normalize0(to), fwd) < 0.1 do continue // behind you
		if d < best_score do best, best_score = i, d
	}
	return best
}

// Keeps the lock honest, and swings the camera while it holds.
@(private = "file")
arena_tick_lock :: proc(a: ^Arena, live: bool, dt: f32) {
	a.p.locked = false
	if a.lock < 0 do return

	e := &a.enemies[a.lock]
	to := enemy_center(e) - a.p.pos
	to.y = 0
	// Dead or gone: drop it rather than leave the camera staring at a corpse.
	if !enemy_alive(e) || linalg.length(to) > LOCK_BREAK {
		a.lock = -1
		return
	}

	a.lock_t += dt
	if live do arena_switch_lock(a)

	// The body faces the target, not the direction of travel. This is what
	// makes locked movement read as circling rather than as running about.
	a.p.locked = true
	a.p.lock_at = enemy_center(e)

	// Camera sits behind the player on the line through the target, eased
	// rather than snapped -- a snap on acquire is disorienting.
	away := linalg.normalize0(a.p.pos - enemy_center(e))
	want_yaw := math.atan2(-away.x, -away.z)
	k := clamp(LOCK_CAM_EASE * dt, 0, 1)
	a.cam.yaw = approach_angle(a.cam.yaw, want_yaw, k * math.PI)
	a.cam.pitch += (LOCK_PITCH - a.cam.pitch) * k
}

// Flick left or right to take the next target that way. Ordered by the angle
// off the current one, so it walks the row rather than jumping about.
@(private = "file")
arena_switch_lock :: proc(a: ^Arena) {
	dir := 0
	if ui.nav_left() do dir = -1
	if ui.nav_right() do dir = +1
	if dir == 0 do return

	_, right := cam_basis(a.cam)
	cur := linalg.dot(linalg.normalize0(enemy_center(&a.enemies[a.lock]) - a.p.pos), right)

	best, best_gap := -1, f32(1e30)
	for i in 0 ..< MAX_ENEMIES {
		if i == a.lock do continue
		e := &a.enemies[i]
		if !enemy_alive(e) do continue
		to := enemy_center(e) - a.p.pos
		if linalg.length(to) > LOCK_BREAK do continue
		side := linalg.dot(linalg.normalize0(to), right)
		gap := (side - cur) * f32(dir)
		if gap <= 0.01 do continue // that one is the wrong way round
		if gap < best_gap do best, best_gap = i, gap
	}
	if best >= 0 {
		a.lock = best
		a.lock_t = 0
	}
}

// Dying drops every Byte you were carrying where you fell, and loses whatever
// was already lying out there. That second half is the whole mechanic: a stain
// you can always go back for is a refund, not a risk.
@(private = "file")
arena_die :: proc(a: ^Arena, g: ^app.Game) {
	a.dead = true
	a.dead_t = 0
	a.lock = -1
	a.p.attacking = false
	a.p.rolling = false
	a.p.vel = {}

	if g.world.bytes > 0 {
		g.world.stain = app.Stain {
			zone  = current_level(),
			pos   = {a.p.pos.x, a.p.pos.y, a.p.pos.z},
			bytes = g.world.bytes,
		}
		g.world.bytes = 0
	}
	// Death is one of the points the fiction pauses at, so it is one of the
	// points the slot is written -- you cannot reload to undo it.
	app.autosave(g)
}

// Everything the zone holds, back on its feet. Shared by dying and by resting,
// because they are the same promise: a Forge is a checkpoint, and a checkpoint
// that leaves the road behind you cleared is a checkpoint you can skip past.
arena_reset_zone :: proc(a: ^Arena, g: ^app.Game) {
	for i in 0 ..< MAX_ENEMIES {
		if i < len(a.level.spawns) {
			enemy_spawn(&a.enemies[i], vec(a.level.spawns[i].pos), a.enemy_model, a.enemy_path)
		} else {
			a.enemies[i].alive = false
		}
	}
	a.lock = -1 // whatever was locked has just been replaced
}

// Where the player stands up after dying: the Forge they last rested at, or the
// zone's entrance if they have never rested. That difference is the whole point
// of a beacon.
@(private = "file")
respawn_point :: proc(a: ^Arena, g: ^app.Game) -> (Vec3, f32) {
	if g.world.rest_zone == current_level() && len(a.level.beacons) > 0 {
		b := a.level.beacons[0]
		return vec(b.pos), b.yaw * math.RAD_PER_DEG
	}
	return level_start(&a.level)
}

arena_respawn :: proc(a: ^Arena, g: ^app.Game) {
	a.dead = false
	a.dead_t = 0
	g.world.hp = app.max_hp(g.world.character)
	// Death refills the flask too. Souls does this, and the reason is that a
	// player who dies with an empty flask and respawns with an empty flask is
	// simply going to die again.
	g.world.character.quench = starting_quench(g)

	start, start_yaw := respawn_point(a, g)
	player_init(&a.p, start, f32(app.max_stamina(g.world.character)))
	a.p.yaw = start_yaw
	player_apply_kit(&a.p, kit_for(g))
	cam_init(&a.cam, start_yaw)

	arena_reset_zone(a, g)
	app.autosave(g)
}

@(private = "file")
active_camera :: proc(a: ^Arena) -> rl.Camera3D {
	when ODIN_DEBUG {
		if a.free_fly do return a.fly
	}
	cam := a.cam.rl_cam
	if a.shake > 0 {
		// Offset the eye, not the target: shaking the target swings the whole
		// view and reads as the world moving rather than the head being hit.
		k := a.shake / SHAKE_ON_HURT
		amp := SHAKE_AMOUNT * k * k
		cam.position += Vec3 {
			rand.float32_range(-amp, amp),
			rand.float32_range(-amp, amp),
			rand.float32_range(-amp, amp),
		}
	}
	return cam
}

arena_draw :: proc(a: ^Arena, g: ^app.Game, info: Level_Info) {
	if !a.loaded do return
	ss := ui.screen_size()

	rl.ClearBackground(ui.COL_INK)
	cam := active_camera(a)

	rl.BeginMode3D(cam)

	// Zone tint on the geometry does the work a lighting pass will do later:
	// each zone reads as itself even in flat-shaded greybox.
	rl.DrawModel(a.model, {}, 1, tint_for(info))
	// There is no lighting yet (that is F1), so a flat-shaded blockout has no
	// depth at all -- every surface is one colour and edges vanish. Edges drawn
	// over the top are what make the space readable enough to judge movement.
	rl.DrawModelWires(a.model, {}, 1, edge_for(info))

	if a.has_body {
		rl.DrawModelEx(
			a.player,
			a.p.pos,
			{0, 1, 0},
			a.p.yaw * math.DEG_PER_RAD,
			{1, 1, 1},
			ui.COL_BONE,
		)
		draw_held_weapon(a)
	}
	props_draw(&a.props, &a.level, g.time)
	draw_enemies(a)
	draw_beacons(&a.level, g.time, a.near_beacon)
	draw_stain(g, g.time)
	draw_pickups(&a.level, g, current_level(), g.time, a.near_pickup)

	when ODIN_DEBUG {
		if a.show_col do draw_collision(a)
		if a.show_col || a.free_fly do draw_capsule(a.p, ui.COL_HOT)
	}

	rl.EndMode3D()

	draw_lock_reticle(a, cam, ss)

	ui.draw_vignette(0.85)
	if a.hurt_flash > 0 {
		k := a.hurt_flash / SHAKE_ON_HURT
		rl.DrawRectangleV({0, 0}, ss, ui.fade_col(ui.COL_BLOOD, 0.35 * k))
	}
	if a.heal_flash > 0 {
		// Warm rather than green: the Quench is a forge thing, not a potion.
		k := a.heal_flash / HEAL_FLASH_TIME
		rl.DrawRectangleV({0, 0}, ss, ui.fade_col(ui.COL_HOT, 0.16 * k))
	}
	hud_draw(g, &a.p, rl.GetFrameTime())
	draw_pickup_prompt(&a.level, a.near_pickup, ss)
	draw_beacon_prompt(a.near_beacon, ss)
	if a.took_t > 0 {
		w := ui.text_width(a.took, 18, 1.5)
		ui.text_at(a.took, {ss.x * 0.5 - w * 0.5, ss.y * 0.72}, 18, ui.fade_col(ui.COL_BONE, min(a.took_t, 1)), 1.5)
	}
	draw_zone_banner(g, info, ss)
	draw_zone_controls(ss)
	if a.gain_t > 0 {
		// Beside the readout it is changing, not in the middle of the screen:
		// the number going up is the message, this just points at it.
		line := rl.TextFormat("+%d", a.gain)
		w := ui.text_width(line, 22, 2)
		ui.text_at(
			line,
			{ss.x - w - 34, ss.y - 96},
			22,
			ui.fade_col(ui.COL_HOT, min(a.gain_t / 0.4, 1)),
			2,
		)
	}
	if a.stain_msg > 0 {
		line: cstring = "BYTES RECOVERED"
		w := ui.text_width(line, 20, 3)
		ui.text_at(line, {ss.x * 0.5 - w * 0.5, ss.y * 0.30}, 20, ui.COL_HOT, 3)
	}
	if a.dead do draw_death(a, ss)

	when ODIN_DEBUG {
		if a.show_col || a.free_fly do draw_phys_readout(a, ss)
	}
}

// A live zone had no control legend at all, which was fine when there were only
// two verbs and is not once the pack exists. Dim and out of the way, bottom
// left, naming whatever the actions are actually bound to.
@(private = "file")
draw_zone_controls :: proc(ss: rl.Vector2) {
	line := rl.TextFormat(
		"[%s] attack    [%s] lock on    [%s] dodge    [%s] quench    [%s] pack    [%s] pause",
		input.prompt_label(.Attack_Light),
		input.prompt_label(.Lock_On),
		input.prompt_label(.Roll),
		input.prompt_label(.Flask),
		input.prompt_label(.Inventory),
		input.prompt_label(.Pause),
	)
	// The HUD owns the corners: QUENCH sits at y-62 on the left and BYTES at
	// y-36 on the right. The legend goes under both rather than through them.
	ui.text_at(line, {24, ss.y - 18}, 14, ui.fade_col(ui.COL_ASH_TEXT, 0.6), 1)
}

// Nothing in the collision world is dynamic, so two capsules will happily stand
// in the same square metre -- the player could walk straight through a thrall
// and end up inside it. That is not only ugly: point blank is where the swing
// used to miss, so it hid a real bug.
//
// The enemy takes the whole push rather than sharing it. Moving the player by
// hand here would bypass phys.move and could shove them into a wall; an enemy
// pushed somewhere awkward resolves it on its next chase step.
@(private = "file")
separate_bodies :: proc(a: ^Arena) {
	want := a.p.capsule.radius * 2
	for i in 0 ..< MAX_ENEMIES {
		e := &a.enemies[i]
		if !enemy_alive(e) do continue
		d := e.pos - a.p.pos
		d.y = 0
		dist := linalg.length(d)
		if dist >= want do continue
		if dist < 1e-4 {
			// Exactly co-located: pick a direction rather than divide by zero.
			e.pos += Vec3{want, 0, 0}
			continue
		}
		e.pos += (d / dist) * (want - dist)
	}
}

// C1: when the player's swing actually connects.
//
// The damage window is a FRACTION of the attack clip, exactly like the roll's
// i-frames -- retiming or replacing the attack animation moves the window with
// it. Frame numbers would not survive a re-export.
ATTACK_ACTIVE :: anim.Window {
	from = 0.30,
	to   = 0.55,
}

// How far the blade reaches from the body, and how fat the test is.
//
// The test is a CAPSULE from the chest to the tip, not a sphere at the tip.
// A sphere out at arm's length leaves a dead zone from the body to 0.75 m --
// and since nothing stops the player walking into an enemy, point blank is
// exactly where the fight happens. Measured before the fix: every swing from
// 0.0 to 0.6 m missed, which reads as "enemies don't take damage".
ATTACK_REACH :: f32(1.5)
ATTACK_RADIUS :: f32(0.75)

// Distance from a point to a segment. The whole difference between a swing that
// connects along its length and one that only connects at its end.
@(private = "file")
point_to_segment :: proc(p, a, b: Vec3) -> f32 {
	ab := b - a
	den := linalg.dot(ab, ab)
	t := den > 1e-6 ? clamp(linalg.dot(p - a, ab) / den, 0, 1) : 0
	return linalg.length(p - (a + ab * t))
}

@(private = "file")
resolve_player_swing :: proc(a: ^Arena, g: ^app.Game) {
	if !a.p.attacking || a.swing_done do return
	if !anim.window_active(player_anim_progress(&a.pa), ATTACK_ACTIVE) do return

	// Out from the character along its facing, at chest height: where the arc
	// of a one-handed swing actually passes.
	facing := Vec3{math.sin(a.p.yaw), 0, math.cos(a.p.yaw)}
	chest := a.p.pos + Vec3{0, 1.0, 0}
	tip := chest + facing * ATTACK_REACH

	damage := items[app.equipped(&g.world.inv, .Weapon)].damage
	if damage <= 0 do damage = 10 // bare hands still count for something

	for i in 0 ..< MAX_ENEMIES {
		e := &a.enemies[i]
		if !enemy_alive(e) do continue
		if point_to_segment(enemy_center(e), chest, tip) > ATTACK_RADIUS do continue
		killed := enemy_hurt(e, damage)
		if killed {
			// Killing something is the only way to earn. Without this the Forge
			// can be spent at exactly once, from the starting gift, and every
			// level after that is unreachable.
			g.world.bytes += ENEMY_BYTES
			a.gain = ENEMY_BYTES
			a.gain_t = GAIN_HOLD
		}
		// One hit per swing. Without this the window connects every frame it is
		// open and a single press kills anything.
		a.swing_done = true
		a.hit_flash = HIT_FLASH_TIME
		// A kill holds a beat longer. It is the only feedback that the thing is
		// actually dead before the death clip has played.
		a.hitstop = killed ? HITSTOP_HIT * 1.6 : HITSTOP_HIT
		break
	}
}

@(private = "file")
HIT_FLASH_TIME :: f32(0.12)

// Enemies are posed one at a time because they share a Model: pose, draw, next.
@(private = "file")
draw_enemies :: proc(a: ^Arena) {
	if !a.has_enemies do return
	for i in 0 ..< MAX_ENEMIES {
		e := &a.enemies[i]
		if !e.alive do continue

		// Re-pose this enemy's own rig into the shared model immediately before
		// drawing it, or every enemy draws in the last one's pose.
		loop := e.clip == .Idle || e.clip == .Run
		anim.pose_single(&e.rig, a.enemy_model, e.clip, e.clip_t, loop)

		tint := ui.COL_BONE_DIM
		if col, telling := enemy_telegraph(e); telling do tint = col
		if e.state == .Dead do tint = ui.fade_col(ui.COL_ASH_TEXT, 0.7)
		// Whited out for the instant after a connect: the hit register, which
		// the hitstop then holds long enough to see.
		if e.state == .Hurt && e.t < HIT_FLASH_TIME do tint = rl.WHITE

		rl.DrawModelEx(
			a.enemy_model,
			e.pos,
			{0, 1, 0},
			e.yaw * math.DEG_PER_RAD,
			{1, 1, 1},
			tint,
		)
	}
}

// The reticle. Drawn in 2D over the scene rather than as a billboard, so it
// stays the same size at any range and never clips into the thing it marks.
@(private = "file")
draw_lock_reticle :: proc(a: ^Arena, cam: rl.Camera3D, ss: rl.Vector2) {
	if a.lock < 0 do return
	e := &a.enemies[a.lock]
	if !enemy_alive(e) do return

	at := rl.GetWorldToScreen(enemy_center(e), cam)
	// Behind the camera projects to a point that is still "on screen"; drawing
	// it would put a reticle on empty air behind the player.
	if at.x < 0 || at.y < 0 || at.x > ss.x || at.y > ss.y do return

	// Snaps in over the first fraction of a second, so acquiring reads as an act.
	k := clamp(a.lock_t / 0.14, 0, 1)
	r := 26 - 12 * k
	col := ui.fade_col(ui.COL_HOT, 0.55 + 0.45 * k)

	// Four corner brackets: reads as a target without hiding the thing.
	seg := f32(7)
	for sx in ([]f32{-1, 1}) {
		for sy in ([]f32{-1, 1}) {
			cx, cy := at.x + sx * r, at.y + sy * r
			rl.DrawLineV({cx, cy}, {cx - sx * seg, cy}, col)
			rl.DrawLineV({cx, cy}, {cx, cy - sy * seg}, col)
		}
	}
	rl.DrawCircleV(at, 2, col)
}

// What you dropped, where you dropped it. Same ember-mote language as a pickup
// because it is one -- it just happens to be yours.
@(private = "file")
draw_stain :: proc(g: ^app.Game, time: f32) {
	if !app.stain_pending(&g.world.stain) do return
	if g.world.stain.zone != current_level() do return
	at := Vec3{g.world.stain.pos[0], g.world.stain.pos[1] + 0.25, g.world.stain.pos[2]}
	pulse := 0.55 + 0.45 * ui.pulse(time, 0.9)
	rl.DrawSphere(at, 0.20, ui.fade_col(ui.COL_BLOOD, pulse))
	rl.DrawSphereWires(at, 0.42, 8, 8, ui.fade_col(ui.COL_EMBER, 0.30 * pulse))
}

@(private = "file")
draw_death :: proc(a: ^Arena, ss: rl.Vector2) {
	// Fades up rather than cutting: the beat is the point of it.
	k := clamp(a.dead_t / 1.2, 0, 1)
	rl.DrawRectangleV({0, 0}, ss, {0, 0, 0, u8(180 * k)})
	line: cstring = "YOU HAVE GONE COLD"
	w := ui.text_width(line, 42, 6)
	ui.text_at(line, {ss.x * 0.5 - w * 0.5, ss.y * 0.42}, 42, ui.fade_col(ui.COL_BLOOD, k), 6)
}

// The equipped weapon, drawn into the rig's hand socket.
//
// Its transform is the character's world placement times where `sk_weapon_r`
// ended up for the pose that has just been applied -- so the weapon follows the
// hand through every clip without knowing any of them exist. A weapon whose art
// does not exist yet (the whip, the rune blade) simply has no model and is
// skipped; the class is still playable and still swings.
@(private = "file")
draw_held_weapon :: proc(a: ^Arena) {
	if !a.has_weapon || a.weapon_bone < 0 do return

	// Column-vector convention, so this reads right-to-left: put the weapon
	// where the hand is, turn it to face the way the body faces, then move it
	// out to where the body is standing.
	world :=
		rl.MatrixTranslate(a.p.pos.x, a.p.pos.y, a.p.pos.z) *
		rl.MatrixRotateY(a.p.yaw) *
		anim.socket_matrix(&a.pa.rig, a.weapon_bone) *
		a.grip

	// DrawModel* cannot take a matrix, so the transform goes on the model
	// itself. Restored afterwards: `transform` is a field on a shared Model.
	saved := a.weapon.transform
	a.weapon.transform = world
	rl.DrawModel(a.weapon, {}, 1, ui.COL_BONE)
	a.weapon.transform = saved
}

@(private = "file")
tint_for :: proc(info: Level_Info) -> rl.Color {
	t := info.tint
	// pulled well down: full-strength zone tint on untextured greybox reads as
	// a colour-correction bug rather than as light
	return {u8(int(t.r) / 2 + 40), u8(int(t.g) / 2 + 38), u8(int(t.b) / 2 + 40), 255}
}

@(private = "file")
edge_for :: proc(info: Level_Info) -> rl.Color {
	t := tint_for(info)
	return {u8(int(t.r) * 6 / 10), u8(int(t.g) * 6 / 10), u8(int(t.b) * 6 / 10), 255}
}

// The zone's name, briefly, on arrival -- the souls area-title beat.
@(private = "file")
BANNER_HOLD :: f32(3.2)

@(private = "file")
draw_zone_banner :: proc(g: ^app.Game, info: Level_Info, ss: rl.Vector2) {
	t := level_elapsed()
	if t > BANNER_HOLD do return
	a := clamp(t / 0.6, 0, 1) * clamp((BANNER_HOLD - t) / 0.8, 0, 1)

	cx := ss.x * 0.5
	y := ss.y * 0.16
	ui.text_centered(info.name, cx, y, 40, ui.fade_col(ui.COL_BONE, a), 4)
	if info.epithet != "" {
		ui.text_centered(info.epithet, cx, y + 54, 17, ui.fade_col(ui.COL_ASH_TEXT, a), 2)
	}
}

// --- debug (A4) --------------------------------------------------------------

@(private = "file")
draw_collision :: proc(a: ^Arena) {
	// Only what is near the player: the whole arena in wireframe is unreadable,
	// and the point of this view is to see what the capsule is resolving against.
	//
	// Tested against the triangle's bounds, not one of its vertices -- the floor
	// is two 30 m triangles whose corners are nowhere near the player, so a
	// vertex test hides the single most important contact in the scene.
	near := Vec3{9, 9, 9}
	lo := a.p.pos - near
	hi := a.p.pos + near
	for t in a.world.tris {
		if t.max.x < lo.x || t.min.x > hi.x do continue
		if t.max.y < lo.y || t.min.y > hi.y do continue
		if t.max.z < lo.z || t.min.z > hi.z do continue
		col := phys_walkable_colour(t.normal)
		rl.DrawLine3D(t.a, t.b, col)
		rl.DrawLine3D(t.b, t.c, col)
		rl.DrawLine3D(t.c, t.a, col)
		mid := (t.a + t.b + t.c) / 3
		rl.DrawLine3D(mid, mid + t.normal * 0.25, ui.fade_col(ui.COL_TEAL, 0.6))
	}
}

@(private = "file")
phys_walkable_colour :: proc(n: Vec3) -> rl.Color {
	// same threshold the controller uses, so the view cannot lie about it
	return n.y >= math.cos(phys.MAX_SLOPE_DEG * math.RAD_PER_DEG) \
		? rl.Color{70, 110, 70, 190} \
		: rl.Color{120, 60, 60, 190}
}

@(private = "file")
draw_capsule :: proc(p: Player, col: rl.Color) {
	a, b := phys.capsule_segment(p.pos, p.capsule)
	rl.DrawCapsuleWires(a, b, p.capsule.radius, 12, 6, col)
	rl.DrawLine3D(p.pos, p.pos + Vec3{math.sin(p.yaw), 0, math.cos(p.yaw)}, ui.COL_EMBER)
}

@(private = "file")
draw_phys_readout :: proc(a: ^Arena, ss: rl.Vector2) {
	x := ss.x - 274
	y: f32 = 60
	line :: proc(s: cstring, x: f32, y: ^f32, col: rl.Color) {
		ui.text_at(s, {x, y^}, 16, col, 1)
		y^ += 19
	}
	line("-- physics --", x, &y, ui.COL_ASH_TEXT)
	line(rl.TextFormat("pos   %.2f %.2f %.2f", a.p.pos.x, a.p.pos.y, a.p.pos.z), x, &y, ui.COL_BONE_DIM)
	line(rl.TextFormat("speed %.2f m/s", a.p.speed), x, &y, ui.COL_BONE_DIM)
	line(rl.TextFormat("vel.y %.2f", a.p.vel.y), x, &y, ui.COL_BONE_DIM)
	line(
		rl.TextFormat("grounded %s", a.p.grounded ? "yes" : "no"),
		x,
		&y,
		a.p.grounded ? ui.COL_HOT : ui.COL_BLOOD,
	)
	line(
		rl.TextFormat("slope %.0f / %.0f deg", player_slope(a.p), phys.MAX_SLOPE_DEG),
		x,
		&y,
		ui.COL_BONE_DIM,
	)
	if a.p.on_wall do line("wall", x, &y, ui.COL_EMBER)
	if a.p.stepped do line("stepped", x, &y, ui.COL_TEAL)
	line(rl.TextFormat("tris  %d", len(a.world.tris)), x, &y, ui.COL_ASH_TEXT)
	y += 8
	line("-- anim --", x, &y, ui.COL_ASH_TEXT)
	line(
		rl.TextFormat("clip  %s %.0f%%", player_anim_state_name(&a.pa), player_anim_progress(&a.pa) * 100),
		x,
		&y,
		ui.COL_BONE_DIM,
	)
	line(
		rl.TextFormat("blend %.2f", a.pa.blend),
		x,
		&y,
		a.pa.blend < 1 ? ui.COL_TEAL : ui.COL_BONE_DIM,
	)
	// the i-frame window in the units it gets tuned in, not as a fraction
	istart, idur := anim.window_seconds(&a.pa.rig, .Roll, ROLL_IFRAMES)
	line(
		rl.TextFormat(
			"iframe %.0f-%.0fms%s",
			istart * 1000,
			(istart + idur) * 1000,
			a.p.invulnerable ? "  ON" : "",
		),
		x,
		&y,
		a.p.invulnerable ? ui.COL_TEAL : ui.COL_ASH_TEXT,
	)
	y += 8
	line("-- stamina --", x, &y, ui.COL_ASH_TEXT)
	line(
		rl.TextFormat("stam  %.0f / %.0f", a.p.stamina, a.p.stamina_max),
		x,
		&y,
		a.p.exhausted ? ui.COL_BLOOD : ui.COL_BONE_DIM,
	)
	if a.p.exhausted do line("EXHAUSTED", x, &y, ui.COL_BLOOD)
	if a.p.sprinting do line("sprinting", x, &y, ui.COL_EMBER)
	y += 8
	line("[F2] colliders  [F3] free-fly", x, &y, {84, 80, 76, 255})
}
