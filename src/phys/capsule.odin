package phys

import "core:math"
import "core:math/linalg"

// Hand-rolled capsule collide-and-slide, per the physics DR. The whole
// controller is depenetration plus velocity projection, substepped so a fast
// move cannot tunnel, with an explicit step-up pass because stairs are the
// thing a naive slide controller gets wrong.

UP :: Vec3{0, 1, 0}

// A capsule standing on its feet: `position` is the point between the feet, so
// spawning is "put them on the floor" rather than "offset by half a height".
Capsule :: struct {
	radius: f32,
	height: f32, // total, cap to cap
}

DEFAULT_CAPSULE :: Capsule {
	radius = 0.34,
	height = 1.8,
}

// Tunables. Souls movement is deliberate rather than floaty, so the slope limit
// is generous and the step is high enough to walk the kit's 0.25 m stairs
// without a hitch.
MAX_SLOPE_DEG :: f32(52)
STEP_HEIGHT :: f32(0.42)
SKIN :: f32(0.002) // keeps the capsule a hair off the surface, so contacts are stable
MAX_RESOLVE_PASSES :: 6
MAX_SUBSTEP :: f32(0.12) // metres per substep

Move_Result :: struct {
	position:      Vec3,
	velocity:      Vec3,
	grounded:      bool,
	ground_normal: Vec3,
	hit_wall:      bool,
	hit_ceiling:   bool,
	stepped:       bool,
	contacts:      int,
}

// Segment endpoints of the capsule's core, given feet at `pos`.
capsule_segment :: proc(pos: Vec3, c: Capsule) -> (Vec3, Vec3) {
	return pos + UP * c.radius, pos + UP * (c.height - c.radius)
}

@(private)
walkable :: proc(n: Vec3) -> bool {
	return n.y >= math.cos(MAX_SLOPE_DEG * math.RAD_PER_DEG)
}

@(private)
Resolve :: struct {
	position: Vec3,
	normals:  [16]Vec3,
	count:    int,
	best_up:  Vec3, // flattest contact found, i.e. the floor if there is one
}

// Pushes the capsule out of anything it overlaps, and reports what it touched.
// Iterated because resolving one contact can create another -- a corner is two
// planes that only both hold after a second pass.
@(private)
resolve :: proc(w: ^World, pos: Vec3, c: Capsule, scratch: ^[dynamic]i32) -> Resolve {
	out := Resolve {
		position = pos,
	}

	for _ in 0 ..< MAX_RESOLVE_PASSES {
		a, b := capsule_segment(out.position, c)
		lo := linalg.min(a, b) - Vec3{c.radius, c.radius, c.radius}
		hi := linalg.max(a, b) + Vec3{c.radius, c.radius, c.radius}
		query_box(w, lo, hi, scratch)

		moved := false
		for idx in scratch {
			t := w.tris[idx]
			on_seg, on_tri := closest_segment_triangle(a, b, t.a, t.b, t.c)
			d := on_seg - on_tri
			dist := linalg.length(d)
			if dist >= c.radius do continue

			// Dead centre on the face gives no usable direction; the triangle's
			// own normal is the only sane answer there.
			n := dist > 1e-5 ? d / dist : t.normal
			depth := c.radius - dist + SKIN
			out.position += n * depth

			if out.count < len(out.normals) {
				out.normals[out.count] = n
				out.count += 1
			}
			if n.y > out.best_up.y do out.best_up = n
			moved = true

			a, b = capsule_segment(out.position, c)
		}
		if !moved do break
	}
	return out
}

// Removes the components of `v` that point into each contact plane. Done as a
// pass over the collected normals rather than during resolution so that a
// corner cancels both directions instead of the last one winning.
@(private)
project_velocity :: proc(v: Vec3, r: Resolve) -> Vec3 {
	out := v
	for i in 0 ..< r.count {
		n := r.normals[i]
		into := linalg.dot(out, n)
		if into < 0 do out -= n * into
	}
	return out
}

@(private)
horizontal :: proc(v: Vec3) -> Vec3 {
	return {v.x, 0, v.z}
}

// Moves a capsule through the world, sliding along whatever it meets.
//
// `velocity` is metres/second and is returned adjusted -- a controller that
// walks into a wall should not keep accumulating speed into it.
move :: proc(
	w: ^World,
	position: Vec3,
	velocity: Vec3,
	c: Capsule,
	dt: f32,
	scratch: ^[dynamic]i32,
) -> Move_Result {
	res := Move_Result {
		position = position,
		velocity = velocity,
	}
	if dt <= 0 do return res

	delta := velocity * dt
	dist := linalg.length(delta)
	steps := max(1, int(dist / MAX_SUBSTEP) + 1)
	step := delta / f32(steps)

	for _ in 0 ..< steps {
		before := res.position
		want := horizontal(step)

		res.position += step
		r := resolve(w, res.position, c, scratch)
		res.position = r.position
		res.contacts += r.count

		for i in 0 ..< r.count {
			n := r.normals[i]
			if walkable(n) {
				res.grounded = true
				if n.y > res.ground_normal.y do res.ground_normal = n
			} else if n.y < -0.5 {
				res.hit_ceiling = true
			} else {
				res.hit_wall = true
			}
		}

		res.velocity = project_velocity(res.velocity, r)

		// --- stairs ---
		// If a wall stopped most of the horizontal movement while we were on
		// the ground, try the same move from a step higher and drop back down.
		// This is what turns a staircase from a wall into stairs.
		if res.hit_wall && res.grounded && linalg.length2(want) > 1e-8 {
			got := horizontal(res.position - before)
			if linalg.length(got) < linalg.length(want) * 0.7 {
				if up_pos, ok := try_step(w, before, want, c, scratch); ok {
					res.position = up_pos
					res.stepped = true
					// the step consumed the block, so the wall no longer applies
					res.velocity.x = velocity.x
					res.velocity.z = velocity.z
				}
			}
		}
	}

	// A final ground probe. Contact-derived grounding misses the frame where
	// gravity has not yet pressed the capsule into the floor, which would read
	// as a one-frame airborne state and break any is-grounded animation.
	if !res.grounded {
		if hit := probe_ground(w, res.position, c, STEP_HEIGHT * 0.5, scratch); hit.hit {
			res.grounded = true
			res.ground_normal = hit.normal
		}
	}
	if res.grounded && res.velocity.y < 0 do res.velocity.y = 0

	return res
}

// Lift, move, drop. Returns the landed position when all three succeed.
@(private)
try_step :: proc(
	w: ^World,
	from: Vec3,
	want: Vec3,
	c: Capsule,
	scratch: ^[dynamic]i32,
) -> (Vec3, bool) {
	lifted := from + UP * STEP_HEIGHT
	if r := resolve(w, lifted, c, scratch); r.count > 0 {
		// no headroom to stand a step higher
		if linalg.length2(r.position - lifted) > 1e-6 do return {}, false
	}

	moved := lifted + want
	r := resolve(w, moved, c, scratch)
	moved = r.position
	// still blocked up there: it is a wall, not a stair
	if linalg.length(horizontal(moved - lifted)) < linalg.length(want) * 0.7 do return {}, false

	drop := probe_ground(w, moved, c, STEP_HEIGHT + SKIN * 4, scratch)
	if !drop.hit do return {}, false
	return {moved.x, drop.point.y, moved.z}, true
}

// Casts down from just inside the capsule's feet. Returns the standing surface.
@(private)
probe_ground :: proc(
	w: ^World,
	pos: Vec3,
	c: Capsule,
	dist: f32,
	scratch: ^[dynamic]i32,
) -> Ray_Hit {
	origin := pos + UP * (c.radius * 0.5)
	hit := raycast(w, origin, -UP, dist + c.radius * 0.5)
	if !hit.hit || !walkable(hit.normal) do return {}
	return hit
}
