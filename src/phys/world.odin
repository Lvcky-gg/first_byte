package phys

import "core:math/linalg"
import rl "vendor:raylib"

// The static collision world: a bag of triangles pulled straight out of the
// rendered mesh, so what you see and what you hit can never disagree.
//
// Broadphase is a uniform grid of triangle indices. An arena is a few hundred
// triangles and brute force would genuinely be fine, but the grid costs thirty
// lines and stops the controller being the thing that has to change when the
// Cathedral proper arrives.

CELL :: f32(4.0) // metres; the environment kit is authored on a 4 m module

Tri :: struct {
	a, b, c: Vec3,
	normal:  Vec3,
	min:     Vec3,
	max:     Vec3,
}

World :: struct {
	tris:    [dynamic]Tri,
	bounds:  rl.BoundingBox,
	// grid
	origin:  Vec3,
	dim:     [3]int,
	cells:   [][dynamic]i32,
	built:   bool,
	// per-query dedup: a triangle straddling cells appears in each of them
	seen:    []u32,
	stamp:   u32,
}

world_destroy :: proc(w: ^World) {
	for &c in w.cells do delete(c)
	delete(w.cells)
	delete(w.seen)
	delete(w.tris)
	w^ = {}
}

// Pulls every triangle out of a model, baked through its transform. raylib
// meshes may be indexed or not, so both layouts are handled.
world_add_model :: proc(w: ^World, m: rl.Model, xform: rl.Matrix) {
	for mi in 0 ..< int(m.meshCount) {
		mesh := m.meshes[mi]
		if mesh.vertices == nil do continue

		vert :: proc(mesh: rl.Mesh, i: int) -> Vec3 {
			return {mesh.vertices[i * 3], mesh.vertices[i * 3 + 1], mesh.vertices[i * 3 + 2]}
		}

		count := int(mesh.triangleCount)
		for t in 0 ..< count {
			i0, i1, i2: int
			if mesh.indices != nil {
				i0 = int(mesh.indices[t * 3])
				i1 = int(mesh.indices[t * 3 + 1])
				i2 = int(mesh.indices[t * 3 + 2])
			} else {
				i0, i1, i2 = t * 3, t * 3 + 1, t * 3 + 2
			}
			a := xf(xform, vert(mesh, i0))
			b := xf(xform, vert(mesh, i1))
			c := xf(xform, vert(mesh, i2))

			// degenerate triangles produce garbage normals and no useful contact
			if linalg.length2(linalg.cross(b - a, c - a)) < 1e-12 do continue

			append(
				&w.tris,
				Tri {
					a = a,
					b = b,
					c = c,
					normal = triangle_normal(a, b, c),
					min = linalg.min(linalg.min(a, b), c),
					max = linalg.max(linalg.max(a, b), c),
				},
			)
		}
	}
	w.built = false
}

@(private)
xf :: proc(m: rl.Matrix, v: Vec3) -> Vec3 {
	return rl.Vector3Transform(v, m)
}

world_build :: proc(w: ^World) {
	if len(w.tris) == 0 {
		w.built = true
		return
	}

	lo := w.tris[0].min
	hi := w.tris[0].max
	for t in w.tris {
		lo = linalg.min(lo, t.min)
		hi = linalg.max(hi, t.max)
	}
	w.bounds = {min = lo, max = hi}
	w.origin = lo

	for axis in 0 ..< 3 {
		n := int((hi[axis] - lo[axis]) / CELL) + 1
		w.dim[axis] = clamp(n, 1, 128)
	}

	for &c in w.cells do delete(c)
	delete(w.cells)
	delete(w.seen)
	w.cells = make([][dynamic]i32, w.dim[0] * w.dim[1] * w.dim[2])
	w.seen = make([]u32, len(w.tris))
	w.stamp = 0

	for t, i in w.tris {
		c0 := cell_coord(w, t.min)
		c1 := cell_coord(w, t.max)
		for z in c0[2] ..= c1[2] {
			for y in c0[1] ..= c1[1] {
				for x in c0[0] ..= c1[0] {
					append(&w.cells[cell_index(w, {x, y, z})], i32(i))
				}
			}
		}
	}
	w.built = true
}

@(private)
cell_coord :: proc(w: ^World, p: Vec3) -> [3]int {
	out: [3]int
	for a in 0 ..< 3 {
		out[a] = clamp(int((p[a] - w.origin[a]) / CELL), 0, w.dim[a] - 1)
	}
	return out
}

@(private)
cell_index :: proc(w: ^World, c: [3]int) -> int {
	return (c[2] * w.dim[1] + c[1]) * w.dim[0] + c[0]
}

// Collects the triangles whose cells overlap the box into `out`, which is
// cleared first. A triangle spanning several cells is added once -- the
// `seen` stamp is what makes the resolver's arithmetic stable, since applying
// the same contact twice in one pass would double the push-out.
query_box :: proc(w: ^World, lo, hi: Vec3, out: ^[dynamic]i32) {
	clear(out)
	if !w.built do return

	w.stamp += 1
	c0 := cell_coord(w, lo)
	c1 := cell_coord(w, hi)
	for z in c0[2] ..= c1[2] {
		for y in c0[1] ..= c1[1] {
			for x in c0[0] ..= c1[0] {
				for idx in w.cells[cell_index(w, {x, y, z})] {
					if w.seen[idx] == w.stamp do continue
					w.seen[idx] = w.stamp
					t := w.tris[idx]
					if t.max.x < lo.x || t.min.x > hi.x do continue
					if t.max.y < lo.y || t.min.y > hi.y do continue
					if t.max.z < lo.z || t.min.z > hi.z do continue
					append(out, idx)
				}
			}
		}
	}
}

Ray_Hit :: struct {
	hit:      bool,
	distance: f32,
	point:    Vec3,
	normal:   Vec3,
}

// Walks the whole triangle list. The camera arm fires one of these per frame,
// so the grid is not worth threading through it yet -- and unlike the capsule
// sweep, a long ray touches most cells anyway.
raycast :: proc(w: ^World, origin, dir: Vec3, max_dist: f32) -> Ray_Hit {
	out := Ray_Hit {
		distance = max_dist,
	}
	d := linalg.normalize0(dir)
	if linalg.length2(d) < 0.5 do return out

	for t in w.tris {
		if dist, ok := ray_triangle(origin, d, t.a, t.b, t.c); ok && dist < out.distance {
			out.hit = true
			out.distance = dist
			out.point = origin + d * dist
			out.normal = t.normal
		}
	}
	return out
}
