package phys

import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

Vec3 :: rl.Vector3

// Closest-point primitives, from Ericson, *Real-Time Collision Detection*.
// These are the whole basis of the character controller: every capsule-vs-world
// query reduces to "what is the nearest point on this triangle to the capsule's
// axis, and how far is it".

// Closest point on segment ab to point p, as the parameter t in [0,1].
closest_t_on_segment :: proc(p, a, b: Vec3) -> f32 {
	ab := b - a
	denom := linalg.dot(ab, ab)
	if denom < 1e-12 do return 0
	return clamp(linalg.dot(p - a, ab) / denom, 0, 1)
}

closest_point_on_segment :: proc(p, a, b: Vec3) -> Vec3 {
	return a + (b - a) * closest_t_on_segment(p, a, b)
}

// Closest point on triangle abc to point p. Handles all seven Voronoi regions
// (three vertices, three edges, the face) rather than only projecting onto the
// plane, which is what makes it correct near edges and corners.
closest_point_on_triangle :: proc(p, a, b, c: Vec3) -> Vec3 {
	ab := b - a
	ac := c - a
	ap := p - a
	d1 := linalg.dot(ab, ap)
	d2 := linalg.dot(ac, ap)
	if d1 <= 0 && d2 <= 0 do return a

	bp := p - b
	d3 := linalg.dot(ab, bp)
	d4 := linalg.dot(ac, bp)
	if d3 >= 0 && d4 <= d3 do return b

	vc := d1 * d4 - d3 * d2
	if vc <= 0 && d1 >= 0 && d3 <= 0 {
		denom := d1 - d3
		return a + ab * (denom != 0 ? d1 / denom : 0)
	}

	cp := p - c
	d5 := linalg.dot(ab, cp)
	d6 := linalg.dot(ac, cp)
	if d6 >= 0 && d5 <= d6 do return c

	vb := d5 * d2 - d1 * d6
	if vb <= 0 && d2 >= 0 && d6 <= 0 {
		denom := d2 - d6
		return a + ac * (denom != 0 ? d2 / denom : 0)
	}

	va := d3 * d6 - d5 * d4
	if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 {
		denom := (d4 - d3) + (d5 - d6)
		return b + (c - b) * (denom != 0 ? (d4 - d3) / denom : 0)
	}

	denom := va + vb + vc
	if denom == 0 do return a
	return a + ab * (vb / denom) + ac * (vc / denom)
}

// Closest points between segments p1q1 and p2q2.
closest_segment_segment :: proc(p1, q1, p2, q2: Vec3) -> (c1: Vec3, c2: Vec3) {
	EPS :: 1e-8
	d1 := q1 - p1
	d2 := q2 - p2
	r := p1 - p2
	a := linalg.dot(d1, d1)
	e := linalg.dot(d2, d2)
	f := linalg.dot(d2, r)

	s, t: f32

	if a <= EPS && e <= EPS do return p1, p2
	if a <= EPS {
		s = 0
		t = clamp(f / e, 0, 1)
	} else {
		c := linalg.dot(d1, r)
		if e <= EPS {
			t = 0
			s = clamp(-c / a, 0, 1)
		} else {
			b := linalg.dot(d1, d2)
			denom := a * e - b * b
			s = denom != 0 ? clamp((b * f - c * e) / denom, 0, 1) : 0
			t = (b * s + f) / e
			if t < 0 {
				t = 0
				s = clamp(-c / a, 0, 1)
			} else if t > 1 {
				t = 1
				s = clamp((b - c) / a, 0, 1)
			}
		}
	}
	return p1 + d1 * s, p2 + d2 * t
}

// Closest pair of points between segment pq and triangle abc.
//
// The segment may pass clean through the triangle, in which case the true
// distance is zero and no edge or endpoint test would find it -- so the
// crossing case is tested first and returns the crossing point for both.
closest_segment_triangle :: proc(p, q, a, b, c: Vec3) -> (on_seg: Vec3, on_tri: Vec3) {
	if hit, at := segment_crosses_triangle(p, q, a, b, c); hit {
		return at, at
	}

	best := max(f32)
	// segment against each of the three edges
	edges := [3][2]Vec3{{a, b}, {b, c}, {c, a}}
	for e in edges {
		s, t := closest_segment_segment(p, q, e[0], e[1])
		d := linalg.length2(s - t)
		if d < best {
			best = d
			on_seg, on_tri = s, t
		}
	}
	// and each endpoint against the face, which is what catches a capsule
	// standing on the middle of a floor
	ends := [2]Vec3{p, q}
	for pt in ends {
		t := closest_point_on_triangle(pt, a, b, c)
		d := linalg.length2(pt - t)
		if d < best {
			best = d
			on_seg, on_tri = pt, t
		}
	}
	return
}

@(private)
segment_crosses_triangle :: proc(p, q, a, b, c: Vec3) -> (bool, Vec3) {
	dir := q - p
	len := linalg.length(dir)
	if len < 1e-9 do return false, {}
	t, ok := ray_triangle(p, dir / len, a, b, c)
	if !ok || t > len do return false, {}
	return true, p + (dir / len) * t
}

// Moller-Trumbore. Returns the distance along `dir` (which must be unit).
// Two-sided: the camera arm must be stopped by a wall whichever way it faces.
ray_triangle :: proc(origin, dir, a, b, c: Vec3) -> (f32, bool) {
	EPS :: 1e-7
	e1 := b - a
	e2 := c - a
	pv := linalg.cross(dir, e2)
	det := linalg.dot(e1, pv)
	if math.abs(det) < EPS do return 0, false

	inv := 1 / det
	tv := origin - a
	u := linalg.dot(tv, pv) * inv
	if u < 0 || u > 1 do return 0, false

	qv := linalg.cross(tv, e1)
	v := linalg.dot(dir, qv) * inv
	if v < 0 || u + v > 1 do return 0, false

	t := linalg.dot(e2, qv) * inv
	if t < EPS do return 0, false
	return t, true
}

triangle_normal :: proc(a, b, c: Vec3) -> Vec3 {
	n := linalg.cross(b - a, c - a)
	l := linalg.length(n)
	return l > 1e-9 ? n / l : Vec3{0, 1, 0}
}
