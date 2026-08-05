# UI / HUD / icon prompt

Prepend `style-bible.md`, then **override** its lighting: UI is flat. The palette
stays; the tenebrism does not.

```
Icon: [WHAT IT REPRESENTS].
Form: [the single shape a player recognises in peripheral vision]
Material: etched iron / stamped bronze / burned rune
Add: flat lighting, no perspective, no scene, centred, square, on a plain dark
navy field, bold silhouette, readable at 32 pixels, no text, no border.
```

## The HUD set for the slice

| Element | Note |
|---|---|
| Health bar | bone-white draining to nothing; damage flash in blood-red |
| Stamina bar | amber; the *depleted* state has to be unmistakable at a glance |
| Currency (Bytes) | the counter, plus the death-site marker on the ground |
| Flask charges | discrete pips, not a bar — you count them under pressure |
| Boss bar | wide, bottom, name in bone-white; phase change is visible on it |
| Lock-on reticle | must not hide the enemy's wind-up tell |
| Death screen | one word, held too long |

## Rules that outrank the art

1. **Legible at 32px, at speed, while panicking.** Test at size, not zoomed in.
2. Combat-critical state is **shape and position first, colour second** — never
   colour alone.
3. Amber and red already mean things in this world (alive / hot / running). Don't
   spend them on decoration.
4. Icons ship at 512 max (`ui_` budget) and get mipmapped — see the
   `GenTextureMipmaps` note in `src/assets/assets.odin`; fine runework aliases
   badly without it.

## Fonts

**Settled.** The blocker here — raylib's default font being ASCII-only, so
**Niðavellir** could not render its eth, which is load-bearing lore per ADR-001
— is closed. `fnt_body` (Spectral, OFL) ships in `assets/fonts/`, baked at 64px
over ASCII + Latin-1 Supplement + Latin Extended-A, so ð þ æ ø đ and the macrons
all render. Everything goes through `ui.text_at`; nothing calls raylib's text
procs directly.

Spectral was chosen because it is drawn for screens and holds at 16–18px on a
near-black ground, where the more atmospheric candidates (EB Garamond) go thin.
The Norse/blackletter want is not abandoned — it belongs on a **display** face
used only for zone names and the title, where legibility at HUD size is not a
constraint. Cinzel is the standing candidate; the slot is `fnt_display`, and
`assets.Fonts` takes a second face without anything else changing.
