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

## Fonts, and a live blocker

The zone list contains **Niðavellir**. raylib's default font is ASCII-only, so
the eth cannot render — and the eth is load-bearing lore (the shibboleth doors
turn on it, per ADR-001). A real font with Latin Extended-A goes in
`assets/fonts/` before that content lands. Pick one with a Norse/blackletter
flavour that still reads at HUD size; those two wants fight, so test early.
