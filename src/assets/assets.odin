package assets

import rl "vendor:raylib"

// Every texture the game owns, loaded once at boot and unloaded at shutdown.
// Deliberately a flat named struct rather than a string-keyed map: the asset
// set is known at compile time, so a typo should be a compile error.
Textures :: struct {
	church: rl.Texture2D, // the Church of the First Byte seal (title screen)
}

tex: Textures
loaded: bool

// Assets live outside the source tree, so the path depends on where the binary
// was launched from. Try the layouts we actually ship/run with rather than
// assuming a working directory.
@(private)
load_texture :: proc(rel: cstring) -> rl.Texture2D {
	app := rl.GetApplicationDirectory() // has a trailing separator
	candidates := []cstring {
		rl.TextFormat("%sassets/%s", app, rel), // binary sits beside assets/
		rl.TextFormat("%s../assets/%s", app, rel), // bin/ layout, the usual case
		rl.TextFormat("assets/%s", rel), // launched from the project root
	}
	for path in candidates {
		if rl.FileExists(path) {
			t := rl.LoadTexture(path)
			if t.id != 0 {
				// the seal is 1000x1000 and always drawn smaller; without
				// mipmaps the fine runework aliases badly when downscaled
				rl.GenTextureMipmaps(&t)
				rl.SetTextureFilter(t, .TRILINEAR)
			}
			return t
		}
	}
	rl.TraceLog(.WARNING, rl.TextFormat("ASSET: not found: %s", rel))
	return {}
}

load_all :: proc() {
	tex.church = load_texture("ui/church.png")
	loaded = true
}

unload_all :: proc() {
	if !loaded do return
	if tex.church.id != 0 do rl.UnloadTexture(tex.church)
	tex = {}
	loaded = false
}

// A missing texture must not crash the title screen -- callers draw a text
// fallback instead.
has :: proc(t: rl.Texture2D) -> bool {
	return t.id != 0 && t.width > 0
}

// Draws `t` centred on `center`, scaled so its longest side is `size`.
// The seal is authored on solid black; additive blending drops that black out
// against the dark background instead of stamping a visible square, and makes
// the red rays read as glow.
draw_centered :: proc(t: rl.Texture2D, center: rl.Vector2, size: f32, tint: rl.Color, additive := true) {
	if !has(t) do return
	src := rl.Rectangle{0, 0, f32(t.width), f32(t.height)}
	longest := max(src.width, src.height)
	scale := size / longest
	w, h := src.width * scale, src.height * scale
	dst := rl.Rectangle{center.x - w * 0.5, center.y - h * 0.5, w, h}

	if additive do rl.BeginBlendMode(.ADDITIVE)
	rl.DrawTexturePro(t, src, dst, {0, 0}, 0, tint)
	if additive do rl.EndBlendMode()
}
