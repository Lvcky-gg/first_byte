package ui

import "core:math/rand"
import rl "vendor:raylib"

EMBER_COUNT :: 80

Ember :: struct {
	pos:  rl.Vector2,
	vel:  rl.Vector2,
	life: f32, // counts down; drives alpha
	span: f32, // life it started with
	size: f32,
}

Embers :: struct {
	items: [EMBER_COUNT]Ember,
	ready: bool,
}

embers_reset :: proc(e: ^Embers) {
	ss := screen_size()
	for &em in e.items {
		ember_respawn(&em, ss)
		// stagger the initial heights so the field starts already populated
		em.pos.y = rand.float32_range(0, ss.y)
		em.life = rand.float32_range(0, em.span)
	}
	e.ready = true
}

@(private = "file")
ember_respawn :: proc(em: ^Ember, ss: rl.Vector2) {
	em.span = rand.float32_range(2.5, 6.0)
	em.life = em.span
	em.size = rand.float32_range(1, 2.6)
	em.pos = {rand.float32_range(0, ss.x), ss.y + rand.float32_range(0, 40)}
	em.vel = {rand.float32_range(-9, 9), rand.float32_range(-34, -12)}
}

embers_update :: proc(e: ^Embers, dt, t: f32) {
	if !e.ready {
		embers_reset(e)
	}
	ss := screen_size()
	for &em, i in e.items {
		em.life -= dt
		if em.life <= 0 || em.pos.y < -10 {
			ember_respawn(&em, ss)
			continue
		}
		// lateral drift so the column wavers instead of rising dead straight
		sway := pulse(t * 0.8 + f32(i), 1) - 0.5
		em.pos.x += (em.vel.x + sway * 16) * dt
		em.pos.y += em.vel.y * dt
	}
}

embers_draw :: proc(e: ^Embers) {
	for em in e.items {
		if em.span <= 0 do continue
		k := em.life / em.span // 1 fresh -> 0 spent
		// fade in at birth as well as out at death
		a := k < 0.85 ? k : (1 - k) / 0.15
		rl.DrawCircleV(em.pos, em.size, fade_col(rl.ColorLerp(COL_EMBER, COL_HOT, k), a * 0.7))
	}
}
