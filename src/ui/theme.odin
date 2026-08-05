package ui

import "core:math"
import "core:strings"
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

// raylib's spacing is a flat pixel gap, so the 2.0 that suited a 46px heading
// in the default font read as wide-set capitals under 18px body text once a
// real serif landed. The default now tracks the size instead; call sites that
// want a deliberate Souls-menu airiness still pass their own value.
FONT_SPACING :: -1.0 // sentinel: track the size
FONT_TRACKING :: 0.06

@(private)
spacing_for :: proc(size, spacing: f32) -> f32 {
	return spacing < 0 ? size * FONT_TRACKING : spacing
}

// The face every string in the game is drawn with. `ui` stays a leaf package --
// it never imports `assets` -- so main hands the loaded font down at boot with
// set_font. Until it does (and if the file is ever missing) this falls back to
// raylib's built-in font, which is ASCII-only and cannot spell Niðavellir.
@(private)
font: rl.Font

set_font :: proc(f: rl.Font) {
	font = f
}

@(private)
face :: proc() -> rl.Font {
	return rl.IsFontValid(font) ? font : rl.GetFontDefault()
}

text_at :: proc(s: cstring, pos: rl.Vector2, size: f32, col: rl.Color, spacing: f32 = FONT_SPACING) {
	rl.DrawTextEx(face(), s, pos, size, spacing_for(size, spacing), col)
}

text_small :: proc(s: cstring, pos: rl.Vector2, col: rl.Color) {
	text_at(s, pos, 16, col, 1)
}

text_width :: proc(s: cstring, size: f32, spacing: f32 = FONT_SPACING) -> f32 {
	return rl.MeasureTextEx(face(), s, size, spacing_for(size, spacing)).x
}

text_centered :: proc(s: cstring, cx, y, size: f32, col: rl.Color, spacing: f32 = FONT_SPACING) {
	text_at(s, {cx - text_width(s, size, spacing) * 0.5, y}, size, col, spacing)
}

// The fiction strings are whole sentences and the frame is resizable, so the
// screens that show them need real word wrapping rather than a trusted line
// break. Greedy: fill a line until the next word would overflow.
MAX_WRAP_LINES :: 24

@(private)
wrap :: proc(s: cstring, max_w, size, spacing: f32, out: ^[MAX_WRAP_LINES]string) -> int {
	text := string(s)
	n, line_start, last_space := 0, 0, -1

	for i := 0; i <= len(text); i += 1 {
		at_end := i == len(text)
		if !at_end && text[i] != ' ' do continue

		candidate := strings.clone_to_cstring(text[line_start:i], context.temp_allocator)
		too_wide := rl.MeasureTextEx(face(), candidate, size, spacing_for(size, spacing)).x > max_w

		if too_wide && last_space > line_start {
			if n < MAX_WRAP_LINES {
				out[n] = text[line_start:last_space]
				n += 1
			}
			line_start = last_space + 1
			last_space = -1
			i -= 1 // re-examine this break with the shorter line
			continue
		}
		if at_end {
			if line_start < len(text) && n < MAX_WRAP_LINES {
				out[n] = text[line_start:]
				n += 1
			}
			break
		}
		last_space = i
	}
	return n
}

// Draws `s` wrapped to `max_w`, stepping `line_h` per line. Returns lines used.
text_wrapped :: proc(
	s: cstring,
	pos: rl.Vector2,
	max_w, size, line_h: f32,
	col: rl.Color,
	spacing: f32 = FONT_SPACING,
) -> int {
	lines: [MAX_WRAP_LINES]string
	n := wrap(s, max_w, size, spacing, &lines)
	for i in 0 ..< n {
		text_at(
			strings.clone_to_cstring(lines[i], context.temp_allocator),
			{pos.x, pos.y + f32(i) * line_h},
			size,
			col,
			spacing,
		)
	}
	return n
}

// How tall `text_wrapped` will be, for laying out what comes after it.
wrapped_lines :: proc(s: cstring, max_w, size: f32, spacing: f32 = FONT_SPACING) -> int {
	lines: [MAX_WRAP_LINES]string
	return wrap(s, max_w, size, spacing, &lines)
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
