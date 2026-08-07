package states

import "../app"
import "../assets"
import "../ui"
import "core:math"
import rl "vendor:raylib"

// Set dressing, and the little light some of it gives off.
//
// Placement is a table like `pickups` and `spawns`, for the same reason: where
// a thing stands is content, and content is a row.
//
// There is no lighting pass yet (that is F1), so a "light" here is not a light.
// It is a bright additive core, a soft halo, and a pool on the floor -- three
// cheap things that together read as a flame in a dark room. When real lighting
// lands this becomes an actual point light and the fakery comes out.

Prop_Light :: struct {
	// Where the flame sits relative to the prop's origin, in game space.
	//
	// Measured off the model's own texture rather than guessed -- the bright
	// warm texels are the flame, and their centroid is where it is. That came
	// out as (-0.02, 0.36, 0.87) in BLENDER space, and the conversion to Y-up is
	// (x, z, -y), not (x, z, y): getting that backwards put the halo on the
	// wrong end of the anvil at a third of the height, which the render showed
	// immediately and the numbers did not.
	at:     Vec3,
	colour: rl.Color,
	// Radius of the halo. The floor pool is drawn at twice this.
	size:   f32,
}

Prop :: struct {
	model: assets.Model_Id,
	pos:   Vec3,
	yaw:   f32, // degrees
	light: Prop_Light, // a zeroed `size` means it gives off nothing
}

MAX_ZONE_PROPS :: 16

Zone_Props :: struct {
	list:  [MAX_ZONE_PROPS]Prop,
	count: int,
}

props := [app.State_Id]Zone_Props {
	.Bridge = {
		count = 1,
		list = {
			// Beside the beacon, turned to face the way the player arrives. A
			// forge fixture at the rest point is the fiction doing its job.
			0 = {
				model = .Prp_Anvil,
				pos = {4.2, 0, 8.4},
				yaw = -35,
				light = {
					at = {-0.02, 0.87, -0.36},
					colour = {255, 176, 92, 255},
					size = 0.34,
				},
			},
			1 ..< MAX_ZONE_PROPS = {},
		},
	},
	.None = {},
	.Splash = {},
	.Main_Menu = {},
	.Inventory = {},
	.Options = {},
	.Pause = {},
	.Save_Slots = {},
	.Class_Select = {},
	.Creation = {},
	.Cutscene = {},
	.Cathedral = {},
	.Wilds = {},
	.Forge_Heart = {},
	.Silent_Catch = {},
	.Leak = {},
	.Well = {},
	.First_Byte = {},
}

// One loaded model per prop slot. Props are few and mostly unique, so there is
// no sharing to be had and a model each keeps the drawing straightforward.
Prop_Models :: struct {
	model:  [MAX_ZONE_PROPS]rl.Model,
	loaded: [MAX_ZONE_PROPS]bool,
	count:  int,
}

props_load :: proc(pm: ^Prop_Models, zone: app.State_Id) {
	pm^ = {}
	z := props[zone]
	pm.count = z.count
	for i in 0 ..< z.count {
		path, ok := assets.resolve(assets.Model_Path[z.list[i].model])
		if !ok do continue
		pm.model[i] = rl.LoadModel(path)
		pm.loaded[i] = pm.model[i].meshCount > 0
	}
}

props_unload :: proc(pm: ^Prop_Models) {
	for i in 0 ..< MAX_ZONE_PROPS {
		if pm.loaded[i] do rl.UnloadModel(pm.model[i])
	}
	pm^ = {}
}

// A candle is never steady. Two sine waves at unrelated rates plus a slower
// swell: cheap, deterministic (so it does not jitter differently every frame at
// a different frame rate) and close enough to a guttering flame.
@(private = "file")
flicker :: proc(t: f32, seed: f32) -> f32 {
	a := math.sin((t + seed) * 11.3)
    b := math.sin((t + seed) * 27.7)
	swell := math.sin((t + seed) * 2.1)
	return 0.82 + 0.10 * a + 0.05 * b + 0.06 * swell
}

props_draw :: proc(pm: ^Prop_Models, zone: app.State_Id, time: f32) {
	z := props[zone]
	for i in 0 ..< min(z.count, MAX_ZONE_PROPS) {
		p := z.list[i]
		if pm.loaded[i] {
			rl.DrawModelEx(pm.model[i], p.pos, {0, 1, 0}, p.yaw, {1, 1, 1}, rl.WHITE)
		}
		if p.light.size <= 0 do continue

		// The light position has to follow the prop's own rotation, or a turned
		// anvil keeps its candle where the unturned one had it.
		rad := p.yaw * rl.DEG2RAD
		s, c := math.sin(rad), math.cos(rad)
		off := Vec3 {
			p.light.at.x * c + p.light.at.z * s,
			p.light.at.y,
			-p.light.at.x * s + p.light.at.z * c,
		}
		at := p.pos + off
		f := flicker(time, f32(i) * 3.7)

		rl.BeginBlendMode(.ADDITIVE)
		// The flame itself: small and near-white, so it reads as the source.
		rl.DrawSphere(at, 0.030 * f, rl.Color{255, 236, 205, 255})
		// Halo, in two shells rather than one so it falls off instead of ending.
		rl.DrawSphere(at, p.light.size * 0.45 * f, ui.fade_col(p.light.colour, 0.30))
		rl.DrawSphere(at, p.light.size * f, ui.fade_col(p.light.colour, 0.11))
		// The pool it throws on the floor. Flat and wide; this is the part that
		// actually sells it as a light rather than a glowing dot.
		pool := p.light.size * 2.4 * f
		rl.DrawCylinderEx(
			{at.x, 0.012, at.z},
			{at.x, 0.020, at.z},
			pool,
			pool,
			14,
			ui.fade_col(p.light.colour, 0.07),
		)
		rl.EndBlendMode()
	}
}
