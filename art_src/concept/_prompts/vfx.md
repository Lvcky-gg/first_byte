# VFX prompt

Prepend `style-bible.md`, then override the background: VFX source art is
generated **on pure black** so it can be blended additively without a matte.

```
Effect texture: [WHAT IT IS] — [what it does in one word: sparks / smear / burst].
Form: [the shape of the energy, not the object that made it]
Colour: [amber for forge/ember, blood-red for rune/live, ash-grey for dust]

Single element, centred, on a pure black background, no object, no scene,
soft falloff at the edges, square, no text.
```

For a flipbook, ask for a grid: *"a 4x4 sprite sheet grid of this effect over
time, evenly spaced cells, same scale in every cell, pure black background."*
Grids come back uneven often enough that it's worth checking cell alignment
before you build on one.

## The slice's effect list

| Effect | Reads as | Colour |
|---|---|---|
| Hit spark | the hit *landed* — this is game feel, not decoration | amber |
| Weapon trail | arc and reach of the swing | bone-white smear |
| Blood | damage taken, contrasted against the palette | blood-red, sparing |
| Dust / ash | footfalls, impacts, the world being old | ash-grey |
| Ember drift | ambient life in the Forge-Heart | amber |
| Rune flare | a shibboleth reading, a gate opening | blood-red |
| Death dissolve | enemies leaving | ash + ember |

## Hit feedback is systems, not art

Hit spark, hitstop, screen shake and the impact SFX fire together. The texture is
maybe a fifth of what the player perceives as "the hit". Author the timing in
engine (slice card C2), then make the art fit the timing — the other way round
produces a beautiful effect on a limp hit.

Runtime: `vfx_` textures are 512 max, and they're additive — bake the glow *into*
the texture, don't expect the blend mode to invent it.
