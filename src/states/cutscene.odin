package states

import "../app"
import "../assets"
import "../ui"
import "core:encoding/json"
import "core:os"
import "core:strings"
import rl "vendor:raylib"

// The in-engine cutscene player. ADR-002 decided a cutscene is *data*, not
// video: still frames, VO, captions and cross-fades, with shot durations
// derived from the rendered VO by tools/cutscene_build.py.
//
// The frames are allowed to be missing. That is the pipeline working as
// designed -- a shot list is timed against scratch VO long before any art
// exists -- so a shot with no image draws a legible placeholder rather than a
// black hole, and the sequence still plays at exactly the right length.

@(private = "file")
CROSS_FADE :: 0.6

// Mirrors the JSON that cutscene_build.py emits. Field names must match.
@(private = "file")
Shot_Data :: struct {
	shot:    string,
	image:   string,
	seconds: f32,
	vo:      string,
	music:   string,
	caption: string,
}

@(private = "file")
Cut_Data :: struct {
	id:            string,
	total_seconds: f32,
	shots:         []Shot_Data,
}

// Holds its own copies of every string it shows. The parsed JSON is decoded
// into the temp allocator and is gone by the next frame, so retaining the
// decoded `string`s here would leave them dangling -- which is exactly what a
// shot list that had parsed correctly still drew as blank text.
@(private = "file")
Shot :: struct {
	seconds:   f32,
	start:     f32, // seconds into the cut
	label:     cstring, // shot number, shown only on a missing frame
	image:     cstring, // the frame the pipeline is still waiting for
	caption_c: cstring,
	frame:     rl.Texture2D, // zeroed when the art does not exist yet
	voice:     rl.Sound,
}

@(private = "file")
MAX_SHOTS :: 32

@(private)
Cut_State :: struct {
	shots:   [MAX_SHOTS]Shot,
	count:   int,
	index:   int,
	elapsed: f32,
	total:   f32,
	loaded:  bool,
	spoke:   bool, // whether the current shot's VO has been triggered
	// where to go when the cut finishes. Set before entering.
	next:    app.State_Id,
	// What cutscene_queue asked for. In the store rather than as file globals,
	// so a hot reload cannot forget which cut was queued mid-transition.
	pending_cut:  assets.Cutscene_Id,
	pending_next: app.State_Id,
}

// Set by whoever sends the player into a cut, so the same state serves the
// prologue, a boss intro and an ending. Read by cutscene_enter, which is why
// the destination is stashed here rather than passed.
@(private)
cutscene_queue :: proc(id: assets.Cutscene_Id, next: app.State_Id) {
	cut.pending_cut = id
	cut.pending_next = next
}

// `pending_cut`/`pending_next` live in the store rather than as file globals,
// because a hot reload would otherwise forget which cut was queued mid-fade.

cutscene_enter :: proc(g: ^app.Game) {
	queued, dest := cut.pending_cut, cut.pending_next
	cut^ = {}
	cut.pending_cut, cut.pending_next = queued, dest
	cut.next = cut.pending_next
	cut.index = 0
	cut.elapsed = 0
	cut.spoke = false

	defer cut.loaded = true

	path, ok := assets.resolve(assets.Cutscene_Path[cut.pending_cut])
	if !ok do return
	raw, rerr := os.read_entire_file(string(path), context.temp_allocator)
	if rerr != nil do return

	data: Cut_Data
	if json.unmarshal(raw, &data, json.DEFAULT_SPECIFICATION, context.temp_allocator) != nil {
		rl.TraceLog(.WARNING, "CUTSCENE: shot list did not parse")
		return
	}

	t: f32 = 0
	for sd in data.shots {
		if cut.count >= MAX_SHOTS do break
		s := Shot {
			seconds   = sd.seconds,
			start     = t,
			label     = strings.clone_to_cstring(sd.shot),
			image     = strings.clone_to_cstring(sd.image),
			caption_c = strings.clone_to_cstring(sd.caption),
		}

		if sd.image != "" {
			s.frame = assets.load_texture(s.image)
		}
		// VO is named as data, so it resolves through the catalog's name lookup
		// rather than by building a path -- a line that no longer exists is a
		// silent shot, not a wrong file.
		if sd.vo != "" {
			if id, found := assets.vo_by_name(sd.vo); found {
				s.voice = assets.load_sound(assets.Vo_Path[id])
			}
		}

		cut.shots[cut.count] = s
		cut.count += 1
		t += max(sd.seconds, 0.1)
	}
	cut.total = t
}

cutscene_exit :: proc(g: ^app.Game) {
	for i in 0 ..< cut.count {
		s := &cut.shots[i]
		if assets.has(s.frame) do rl.UnloadTexture(s.frame)
		if assets.has_sound(s.voice) {
			rl.StopSound(s.voice)
			rl.UnloadSound(s.voice)
		}
		if s.label != nil do delete(s.label)
		if s.image != nil do delete(s.image)
		if s.caption_c != nil do delete(s.caption_c)
	}
	queued, dest := cut.pending_cut, cut.pending_next
	cut^ = {}
	cut.pending_cut, cut.pending_next = queued, dest
}

@(private = "file")
finish :: proc(g: ^app.Game) {
	next := cut.next
	if next == .None do next = .Bridge
	// the descent proper begins here, so the slot gets its first real write
	g.world.location = next
	app.autosave(g)
	app.goto_state(g, next)
}

cutscene_update :: proc(g: ^app.Game, dt: f32) {
	if !app.accepts_input(g) do return

	// Skippable, always and immediately. Souls players skip cutscenes; a player
	// who cannot is being punished for replaying.
	if ui.nav_confirm() || ui.nav_back() {
		finish(g)
		return
	}

	if cut.count == 0 {
		finish(g)
		return
	}

	cut.elapsed += dt

	// advance shots by elapsed time, not by counting, so a long frame cannot
	// desync the captions from the VO
	for cut.index + 1 < cut.count && cut.elapsed >= cut.shots[cut.index + 1].start {
		cut.index += 1
		cut.spoke = false
	}

	if !cut.spoke {
		cut.spoke = true
		if v := cut.shots[cut.index].voice; assets.has_sound(v) {
			rl.PlaySound(v)
		}
	}

	if cut.elapsed >= cut.total do finish(g)
}

// A shot with no art still has to read as that shot. Draws the frame number and
// the filename the pipeline is waiting for, over the zone wash -- unmistakably
// a placeholder, and useful while the shot list is being timed.
@(private = "file")
draw_placeholder :: proc(s: Shot, a: f32, g: ^app.Game) {
	ss := ui.screen_size()
	rl.DrawRectangleV({0, 0}, ss, ui.fade_col(rl.Color{22, 20, 24, 255}, a))

	cx := ss.x * 0.5
	cy := ss.y * 0.42
	r := min(ss.x, ss.y) * 0.13
	// a slow ring, so a still placeholder is not mistaken for a hang
	rl.DrawRing(
		{cx, cy},
		r,
		r + 1.5,
		0,
		360 * ui.pulse(g.time, 0.35),
		64,
		ui.fade_col(ui.COL_EMBER, 0.35 * a),
	)
	ui.text_centered(
		rl.TextFormat("SHOT %s", s.label),
		cx,
		cy - 14,
		26,
		ui.fade_col(ui.COL_BONE_DIM, a),
		4,
	)
	if s.image != nil && s.image != "" {
		ui.text_centered(s.image, cx, cy + 22, 15, ui.fade_col(rl.Color{100, 94, 90, 255}, a), 1)
	}
}

@(private = "file")
draw_shot :: proc(s: Shot, a: f32, g: ^app.Game) {
	if a <= 0 do return
	if assets.has(s.frame) {
		ss := ui.screen_size()
		// cover the frame, cropping rather than letterboxing
		sw, sh := f32(s.frame.width), f32(s.frame.height)
		scale := max(ss.x / sw, ss.y / sh)
		w, h := sw * scale, sh * scale
		rl.DrawTexturePro(
			s.frame,
			{0, 0, sw, sh},
			{(ss.x - w) * 0.5, (ss.y - h) * 0.5, w, h},
			{0, 0},
			0,
			ui.fade_col(rl.WHITE, a),
		)
	} else {
		draw_placeholder(s, a, g)
	}
}

cutscene_draw :: proc(g: ^app.Game) {
	ss := ui.screen_size()
	rl.ClearBackground(rl.BLACK)

	if cut.count == 0 {
		ui.text_centered("...", ss.x * 0.5, ss.y * 0.5, 24, ui.COL_ASH_TEXT)
		return
	}

	s := cut.shots[cut.index]
	into := cut.elapsed - s.start
	a := clamp(into / CROSS_FADE, 0, 1)

	// the outgoing shot stays under the incoming one for the length of the fade
	if cut.index > 0 && a < 1 {
		draw_shot(cut.shots[cut.index - 1], 1, g)
	}
	draw_shot(s, a, g)

	ui.draw_vignette(1.0)

	// --- caption ---
	if s.caption_c != nil && s.caption_c != "" {
		cw := min(ss.x * 0.7, 860)
		cx := ss.x * 0.5 - cw * 0.5
		cy := ss.y * 0.78
		// captions fade in behind the frame and back out before the cut, so
		// they never pop on or hang past their shot
		ca := clamp(into / (CROSS_FADE * 0.8), 0, 1) * clamp((s.seconds - into) / 0.4, 0, 1)
		ui.text_wrapped(s.caption_c, {cx, cy}, cw, 26, 34, ui.fade_col(ui.COL_BONE, ca))
	}

	// --- progress + skip ---
	// a hairline of the whole cut, so skipping is an informed choice
	pw := ss.x * 0.24
	px := ss.x * 0.5 - pw * 0.5
	py := ss.y - 44
	rl.DrawRectangleV({px, py}, {pw, 1}, rl.Color{40, 38, 36, 255})
	rl.DrawRectangleV(
		{px, py},
		{pw * clamp(cut.elapsed / max(cut.total, 0.001), 0, 1), 1},
		ui.fade_col(ui.COL_EMBER, 0.8),
	)
	ui.text_centered("[ENTER] skip", ss.x * 0.5, py + 12, 15, {84, 80, 76, 255}, 1)
}
