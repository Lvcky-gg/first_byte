package anim

import "core:math"
import "core:math/linalg"
import "core:strings"
import rl "vendor:raylib"

// B1/B2: glTF clips, sampled and blended, driving GPU skinning.
//
// raylib's own UpdateModelAnimationBones can only pose a model from one clip at
// one whole frame, which is enough to make a character move and not enough to
// make it move well -- a soulslike lives on the transitions. So the pose is
// built here: sampled with sub-frame interpolation, cross-faded between two
// clips, and written into the mesh bone matrices raylib hands to the shader.
//
// The blend happens in LOCAL space. raylib stores frame poses in model space,
// and blending those directly stretches limbs whenever two clips disagree about
// where a joint is -- the classic broken-blend look. Converting to local, mixing
// there, and re-accumulating costs two passes over 22 bones and is correct.

MAX_BONES :: 128

// raylib resamples glTF animations on a fixed 17 ms tick (GLTF_ANIMDELAY), so
// clip playback runs at that rate rather than the 30 fps they were authored at.
// Get this wrong and every clip plays at the wrong speed.
FPS :: f32(1000.0 / 17.0)

Clip_Id :: enum u8 {
	None = 0,
	Idle,
	Walk,
	Run,
	Jump,
	Roll,
	Drink,
	Attack_Light_1,
	Stagger,
	Death,
}

// Must match the action names tools/greybox.py writes into the .blend, and the
// clip filenames tools/mixamo_import.py accepts. A body that predates a clip
// simply does not have it -- `has_clip` is the check, and the greybox blockout
// has no walk.
clip_name := [Clip_Id]string {
	.None           = "",
	.Idle           = "idle",
	.Walk           = "walk",
	.Run            = "run",
	.Jump           = "jump",
	.Roll           = "roll",
	.Drink          = "drink",
	.Attack_Light_1 = "attack_light_1",
	.Stagger        = "stagger",
	.Death          = "death",
}

Rig :: struct {
	anims:      [^]rl.ModelAnimation,
	anim_count: i32,
	index:      [Clip_Id]int, // into anims; -1 when the clip is missing
	bones:      int,
	parents:    []i32,
	bind:       []rl.Transform, // model-space bind pose
	// scratch, all `bones` long
	t0, t1:     []rl.Transform, // the two frames being interpolated
	la, lb:     []rl.Transform, // local pose of each blended clip
	lo:         []rl.Transform, // blended local pose
	gl:         []rl.Transform, // accumulated model-space pose
	loaded:     bool,
}

rig_load :: proc(r: ^Rig, model: rl.Model, path: cstring) -> bool {
	rig_unload(r)
	for id in Clip_Id do r.index[id] = -1

	count: i32
	r.anims = rl.LoadModelAnimations(path, &count)
	r.anim_count = count
	if r.anims == nil || count == 0 do return false

	r.bones = int(model.boneCount)
	if r.bones == 0 || r.bones > MAX_BONES do return false

	for i in 0 ..< int(count) {
		name := strings.trim_right_null(string(r.anims[i].name[:]))
		for id in Clip_Id {
			if id != .None && clip_name[id] == name do r.index[id] = i
		}
	}

	r.parents = make([]i32, r.bones)
	r.bind = make([]rl.Transform, r.bones)
	for i in 0 ..< r.bones {
		r.parents[i] = i32(model.bones[i].parent)
		r.bind[i] = model.bindPose[i]
	}

	r.t0 = make([]rl.Transform, r.bones)
	r.t1 = make([]rl.Transform, r.bones)
	r.la = make([]rl.Transform, r.bones)
	r.lb = make([]rl.Transform, r.bones)
	r.lo = make([]rl.Transform, r.bones)
	r.gl = make([]rl.Transform, r.bones)
	r.loaded = true
	return true
}

rig_unload :: proc(r: ^Rig) {
	if r.loaded {
		rl.UnloadModelAnimations(r.anims, r.anim_count)
		delete(r.parents)
		delete(r.bind)
		delete(r.t0);delete(r.t1)
		delete(r.la);delete(r.lb);delete(r.lo);delete(r.gl)
	}
	r^ = {}
}

has_clip :: proc(r: ^Rig, id: Clip_Id) -> bool {
	return r.loaded && r.index[id] >= 0
}

// Length of a clip in seconds.
clip_length :: proc(r: ^Rig, id: Clip_Id) -> f32 {
	if !has_clip(r, id) do return 0
	return f32(r.anims[r.index[id]].frameCount) / FPS
}

// --- transform algebra -------------------------------------------------------

@(private)
inv_scale :: proc(s: rl.Vector3) -> rl.Vector3 {
	return {
		s.x != 0 ? 1 / s.x : 0,
		s.y != 0 ? 1 / s.y : 0,
		s.z != 0 ? 1 / s.z : 0,
	}
}

@(private)
to_local :: proc(child, parent: rl.Transform) -> rl.Transform {
	inv_rot := 1 / parent.rotation
	is := inv_scale(parent.scale)
	return rl.Transform {
		translation = rl.Vector3RotateByQuaternion(child.translation - parent.translation, inv_rot) * is,
		rotation = inv_rot * child.rotation,
		scale = child.scale * is,
	}
}

@(private)
to_global :: proc(local, parent: rl.Transform) -> rl.Transform {
	return rl.Transform {
		translation = parent.translation +
		rl.Vector3RotateByQuaternion(local.translation * parent.scale, parent.rotation),
		rotation = parent.rotation * local.rotation,
		scale = parent.scale * local.scale,
	}
}

@(private)
lerp_transform :: proc(a, b: rl.Transform, t: f32) -> rl.Transform {
	return rl.Transform {
		translation = linalg.lerp(a.translation, b.translation, t),
		rotation = rl.QuaternionSlerp(a.rotation, b.rotation, t),
		scale = linalg.lerp(a.scale, b.scale, t),
	}
}

// Model-space frame pose -> local pose. Bones are ordered parents-first by the
// glTF loader, but this reads only from `src` so the order does not matter.
@(private)
model_to_local :: proc(r: ^Rig, src: [^]rl.Transform, out: []rl.Transform) {
	for i in 0 ..< r.bones {
		p := r.parents[i]
		out[i] = p < 0 || int(p) >= r.bones ? src[i] : to_local(src[i], src[p])
	}
}

// --- sampling ----------------------------------------------------------------

// Samples one clip at `time` seconds into `out` as a local pose. Loops unless
// `loop` is false, in which case it holds on the last frame.
sample :: proc(r: ^Rig, id: Clip_Id, time: f32, loop: bool, out: []rl.Transform) {
	if !has_clip(r, id) do return
	a := r.anims[r.index[id]]
	n := int(a.frameCount)
	if n <= 0 do return

	ft := time * FPS
	f0, f1: int
	t: f32

	if loop {
		w := math.mod(ft, f32(n))
		if w < 0 do w += f32(n)
		f0 = int(w)
		f1 = (f0 + 1) % n
		t = w - f32(f0)
	} else {
		if ft >= f32(n - 1) {
			f0, f1, t = n - 1, n - 1, 0
		} else {
			f0 = int(ft)
			f1 = min(f0 + 1, n - 1)
			t = ft - f32(f0)
		}
	}

	model_to_local(r, a.framePoses[f0], r.t0)
	model_to_local(r, a.framePoses[f1], r.t1)
	for i in 0 ..< r.bones do out[i] = lerp_transform(r.t0[i], r.t1[i], t)
}

blend_into :: proc(r: ^Rig, a, b: []rl.Transform, w: f32, out: []rl.Transform) {
	for i in 0 ..< r.bones do out[i] = lerp_transform(a[i], b[i], w)
}

// --- clip windows ------------------------------------------------------------

// A span of a clip during which something is true: i-frames on a roll, and
// shortly the active frames of an attack's hitbox.
//
// Expressed as a FRACTION of the clip, never as frame numbers. Frame numbers
// are a property of how the clip happened to be exported -- raylib resamples
// glTF onto a 17 ms tick, so the same animation re-exported at a different
// authoring rate would silently move every window. Fractions survive that.
Window :: struct {
	from: f32, // 0..1 through the clip
	to:   f32,
}

window_active :: proc(progress: f32, w: Window) -> bool {
	return progress >= w.from && progress < w.to
}

// The window in seconds, for tuning readouts -- designers think in frames and
// milliseconds, not fractions.
window_seconds :: proc(r: ^Rig, id: Clip_Id, w: Window) -> (start: f32, dur: f32) {
	len := clip_length(r, id)
	return w.from * len, (w.to - w.from) * len
}

// --- posing ------------------------------------------------------------------

@(private)
trs :: proc(t: rl.Transform) -> rl.Matrix {
	// Odin's rl.Matrix is a real matrix[4,4]f32 and MatrixTranslate writes the
	// offset into the last COLUMN, i.e. column-vector convention (v' = M*v).
	// So the composition is T*R*S -- the reverse of raylib's C row-vector docs,
	// and the shader multiplies boneMatrices[b]*vertex to match.
	return(
		rl.MatrixTranslate(t.translation.x, t.translation.y, t.translation.z) *
		rl.QuaternionToMatrix(t.rotation) *
		rl.MatrixScale(t.scale.x, t.scale.y, t.scale.z) \
	)
}

// Accumulates a local pose to model space and writes the skinning matrices into
// every skinned mesh of `model`, which is what raylib uploads to the shader.
apply :: proc(r: ^Rig, model: rl.Model, local: []rl.Transform) {
	if !r.loaded do return

	for i in 0 ..< r.bones {
		p := r.parents[i]
		r.gl[i] = p < 0 || int(p) >= r.bones ? local[i] : to_global(local[i], r.gl[p])
	}

	for mi in 0 ..< int(model.meshCount) {
		m := model.meshes[mi]
		if m.boneMatrices == nil do continue
		n := min(int(m.boneCount), r.bones)
		for b in 0 ..< n {
			// bind-space vertex -> posed space: undo the bind, then apply the pose
			m.boneMatrices[b] = trs(r.gl[b]) * rl.MatrixInvert(trs(r.bind[b]))
		}
	}
}

// --- sockets ------------------------------------------------------------------
//
// A socket is an ordinary bone that deforms nothing and exists to be attached
// to: `sk_weapon_r` in the hand, `sk_fx_chest` on the sternum. Both greybox and
// the Mixamo importer build them under those names, so gameplay attaches by
// name and never by index -- an index moves the moment a rig is re-exported.

SOCKET_WEAPON_R :: "sk_weapon_r"
SOCKET_FX_CHEST :: "sk_fx_chest"

// -1 when the rig has no such bone. Callers draw nothing rather than guessing.
bone_index :: proc(model: rl.Model, name: string) -> int {
	for i in 0 ..< int(model.boneCount) {
		if strings.trim_right_null(string(model.bones[i].name[:])) == name do return i
	}
	return -1
}

// Where a bone has ended up for the pose that was last applied, in model space.
// Multiply by the character's own world transform to place something in a hand.
//
// Reads `gl`, which `apply` fills -- so this is only meaningful after the frame
// has been posed, and returns identity before the first pose.
socket_matrix :: proc(r: ^Rig, index: int) -> rl.Matrix {
	if !r.loaded || index < 0 || index >= r.bones do return rl.Matrix(1)
	return trs(r.gl[index])
}

// Poses the model from a single clip with no blending. Used by the bind-pose
// fallback and by the verification harness.
pose_single :: proc(r: ^Rig, model: rl.Model, id: Clip_Id, time: f32, loop := true) {
	if !has_clip(r, id) do return
	sample(r, id, time, loop, r.lo)
	apply(r, model, r.lo)
}
