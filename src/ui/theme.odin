package ui

import "core:math"
import rl "vendor:raylib"

// Palette follows the art direction of the Church seal: near-black cable-dark,
// bone-white for the Church, molten bronze for the forge, and the seal's dried
// blood red. Teal is reserved -- Mimir's Well is the only water and the only
// teal in the game, so nothing else may use COL_TEAL.
COL_INK :: rl.Color{10, 9, 11, 255} // void / background
COL_ASH :: rl.Color{26, 24, 28, 255} // panel
COL_ASH_TEXT :: rl.Color{110, 104, 100, 255} // dim label
COL_BONE :: rl.Color{224, 216, 200, 255} // primary text, Church stone
COL_BONE_DIM :: rl.Color{140, 133, 122, 255}
COL_EMBER :: rl.Color{198, 92, 36, 255} // selection, dying fire
COL_HOT :: rl.Color{255, 178, 78, 255} // live forge fire, highlight
COL_TEAL :: rl.Color{58, 140, 140, 255} // Mimir's Well ONLY
COL_BLOOD :: rl.Color{122, 32, 34, 255} // danger, Debt, the seal's red rays

// The default raylib font is ASCII-only (codepoints 32..126). Canon spellings
// that carry the eth ("Nidavellir" with the d-stroke) cannot render until a
// real font with Latin Extended-A is loaded. The eth is load-bearing lore --
// the shibboleth doors turn on it -- so this must be revisited.
FONT_SPACING :: 2.0

text_at :: proc(s: cstring, pos: rl.Vector2, size: f32, col: rl.Color, spacing: f32 = FONT_SPACING) {
	rl.DrawTextEx(rl.GetFontDefault(), s, pos, size, spacing, col)
}

text_small :: proc(s: cstring, pos: rl.Vector2, col: rl.Color) {
	text_at(s, pos, 16, col, 1)
}

text_width :: proc(s: cstring, size: f32, spacing: f32 = FONT_SPACING) -> f32 {
	return rl.MeasureTextEx(rl.GetFontDefault(), s, size, spacing).x
}

text_centered :: proc(s: cstring, cx, y, size: f32, col: rl.Color, spacing: f32 = FONT_SPACING) {
	text_at(s, {cx - text_width(s, size, spacing) * 0.5, y}, size, col, spacing)
}

// Largest size at or below `size` that still fits in `max_w`. The window is
// resizable and tiling compositors hand us tall narrow frames, so headings that
// assume a 1280px-wide window get clipped without this.
text_fit_size :: proc(s: cstring, size, max_w: f32, spacing: f32 = FONT_SPACING) -> f32 {
	w := text_width(s, size, spacing)
	if w <= max_w || w <= 0 do return size
	return size * (max_w / w)
}

screen_size :: proc() -> rl.Vector2 {
	return {f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}
}

// True when the frame is wide enough to put art beside text instead of above it.
is_wide :: proc() -> bool {
	ss := screen_size()
	return ss.x / ss.y >= 1.25
}

// A slow breath, 0..1, for embers and idle glow.
pulse :: proc(t: f32, speed: f32 = 1) -> f32 {
	return (math.sin_f32(t * speed) + 1) * 0.5
}

fade_col :: proc(c: rl.Color, a: f32) -> rl.Color {
	out := c
	out.a = u8(clamp(a, 0, 1) * f32(c.a))
	return out
}

// Darkens the edges of the screen. Cheap, and it does most of the work of
// making a flat-shaded placeholder read as a Souls interior.
draw_vignette :: proc(strength: f32 = 0.85) {
	ss := screen_size()
	w, h := i32(ss.x), i32(ss.y)
	bands :: 48
	step := max(h / (bands * 2), 1)
	for i in 0 ..< i32(bands) {
		t := f32(i) / bands
		col := rl.Color{0, 0, 0, u8((1 - t) * (1 - t) * strength * 255)}
		rl.DrawRectangle(0, i * step, w, step, col)
		rl.DrawRectangle(0, h - (i + 1) * step, w, step, col)
		rl.DrawRectangle(i * step, 0, step, h, col)
		rl.DrawRectangle(w - (i + 1) * step, 0, step, h, col)
	}
}

// Thin rule used to separate title from body, Souls menu style.
draw_rule :: proc(x, y, w: f32, col: rl.Color) {
	rl.DrawRectangleV({x, y}, {w, 1}, col)
}
