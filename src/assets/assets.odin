package assets

import rl "vendor:raylib"

// Every texture the game owns, loaded once at boot and unloaded at shutdown.
// Deliberately a flat named struct rather than a string-keyed map: the asset
// set is known at compile time, so a typo should be a compile error.
Textures :: struct {
	church: rl.Texture2D, // the Church of the First Byte seal (title screen)
	studio: rl.Texture2D, // Irish Red Ales logo (studio screen, before the menu)
}

// Every font the game owns. One face for now; a display face would slot in
// beside it as `display` without anything else here changing.
Fonts :: struct {
	body: rl.Font,
}

// Everything the asset system owns, in one struct so the hot-reload host can
// hold it across a rebuild. A reloaded DLL gets its globals zeroed, and these
// are GPU handles -- losing them would leak the textures and blank the screen.
Store :: struct {
	tex:    Textures,
	fonts:  Fonts,
	loaded: bool,
}

// Standalone builds (and the test harnesses) never call `bind`, so the pointer
// starts at a static fallback and everything works with no host at all.
@(private)
fallback: Store
store := &fallback

bind :: proc "contextless" (s: ^Store) {
	store = s
}

// Assets live outside the source tree, so the path depends on where the binary
// was launched from. Try the layouts we actually ship/run with rather than
// assuming a working directory.
// Public because data-driven content resolves its own assets: a cutscene shot
// list names frames and VO lines as strings, and those can only be looked up at
// runtime. Everything known at compile time still goes through the catalog.
resolve :: proc(rel: cstring) -> (cstring, bool) {
	app := rl.GetApplicationDirectory() // has a trailing separator
	candidates := []cstring {
		rl.TextFormat("%sassets/%s", app, rel), // binary sits beside assets/
		rl.TextFormat("%s../assets/%s", app, rel), // bin/ layout, the usual case
		rl.TextFormat("assets/%s", rel), // launched from the project root
	}
	for path in candidates {
		if rl.FileExists(path) do return path, true
	}
	rl.TraceLog(.WARNING, rl.TextFormat("ASSET: not found: %s", rel))
	return "", false
}

// Returns a zeroed texture when the file is absent -- callers use `has` and
// draw something else. Cutscene frames are routinely missing while a shot list
// is being timed against VO long before the art exists.
load_texture :: proc(rel: cstring) -> rl.Texture2D {
	path, ok := resolve(rel)
	if ok {
		t := rl.LoadTexture(path)
		if t.id != 0 {
			// the seal is 1000x1000 and always drawn smaller; without
			// mipmaps the fine runework aliases badly when downscaled
			rl.GenTextureMipmaps(&t)
			rl.SetTextureFilter(t, .TRILINEAR)
		}
		return t
	}
	return {}
}

// The glyph set baked into the atlas. ASCII alone is what the raylib default
// font gives, and it cannot spell Niðavellir -- the eth is load-bearing lore,
// since the shibboleth doors turn on whether you can read it. Latin-1
// Supplement carries ð þ æ ø; Latin Extended-A carries đ and the macrons.
@(private)
FONT_RANGES :: [?][2]rune {
	{0x0020, 0x007E}, // ASCII printable
	{0x00A0, 0x00FF}, // Latin-1 Supplement -- eth, thorn, ash, o-slash
	{0x0100, 0x017F}, // Latin Extended-A  -- d-stroke, macrons, ogoneks
	{0x2010, 0x201F}, // dashes and real quotes
	{0x2026, 0x2026}, // ellipsis
}

// raylib bakes one bitmap atlas at a fixed size and scales it per draw. 64 sits
// just under the largest text in the game (the 72px title, scaled up 1.1x and
// none the worse) while keeping the atlas cheap for body text scaled down.
@(private)
FONT_BAKE_SIZE :: 64

@(private)
load_font :: proc(rel: cstring, size: i32) -> rl.Font {
	path, ok := resolve(rel)
	if !ok do return {}

	cps: [dynamic]rune
	defer delete(cps)
	for r in FONT_RANGES {
		for c := r[0]; c <= r[1]; c += 1 do append(&cps, c)
	}

	f := rl.LoadFontEx(path, size, raw_data(cps), i32(len(cps)))
	if !rl.IsFontValid(f) {
		rl.TraceLog(.WARNING, rl.TextFormat("ASSET: font failed to load: %s", rel))
		return {}
	}
	// body text is drawn as small as 16px off a 64px atlas; without a smooth
	// filter that downscale is visibly crunchy
	rl.SetTextureFilter(f.texture, .BILINEAR)
	return f
}

// Loaded and unloaded per-scene rather than at boot: VO is per-cutscene and
// there is no reason to hold every line in memory for a whole session.
load_sound :: proc(rel: cstring) -> rl.Sound {
	path, ok := resolve(rel)
	if !ok do return {}
	return rl.LoadSound(path)
}

has_sound :: proc(s: rl.Sound) -> bool {
	return s.frameCount > 0
}

load_all :: proc() {
	store.tex.church = load_texture(Ui_Path[.Church])
	store.tex.studio = load_texture(Ui_Path[.Ui_Studio_Irish_Red_Ales])
	store.fonts.body = load_font(Font_Path[.Fnt_Body], FONT_BAKE_SIZE)
	store.loaded = true
}

unload_all :: proc() {
	if !store.loaded do return
	if store.tex.church.id != 0 do rl.UnloadTexture(store.tex.church)
	if store.tex.studio.id != 0 do rl.UnloadTexture(store.tex.studio)
	if store.fonts.body.texture.id != 0 do rl.UnloadFont(store.fonts.body)
	store.tex = {}
	store.fonts = {}
	store.loaded = false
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
