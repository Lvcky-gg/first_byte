# Zone / environment prompt

Prepend `style-bible.md`, then fill the slots.

```
Location: [ZONE NAME] — [EPITHET].
[FICTION: the two-line description from src/states/levels.odin]

Architecture and material: [what it's built of, what has failed in it]
Light: [the one warm source, and what it fails to reach]
Scale cue: [the thing that tells the viewer how small they are]
Foreground: [what the camera is standing behind]
The heresy made physical: [how this zone's sin shows in the geometry]

Wide 16:9 establishing shot, eye-level, deep atmospheric perspective, no visible
figures, no text.
```

## The eight zones, with their slots pre-filled

Pull `[ZONE NAME]`, `[EPITHET]` and `[FICTION]` from `src/states/levels.odin` —
`tools/new_concept.sh zone <slug>` does it for you. The heresy line is the one
you have to write, and it is the one that makes the image not generic:

| Zone | The heresy made physical |
|---|---|
| `bridge` | a horn too big to sound, and nothing else on the whole span |
| `cathedral` | every load-bearing element is *grafted*, borrowed, held by cable-vine |
| `wilds` | cables thick as tree trunks; the graveyard is made of packages |
| `forge_heart` | the only honest place: bare metal, molten, nothing borrowed |
| `silent_catch` | alarm-bells gagged, warning-runes cold — stone mouths not screaming |
| `leak` | the same corridor, again, and again, never released; tar that never drains |
| `well` | vertical library-shaft, chained tomes, black mirror-water at the bottom |
| `first_byte` | absolute void, a throne of anvils, one white-hot stroke, one cold ring |

## Shot list per zone (what you actually need)

1. **Establishing** — 16:9, the reveal frame. Sells the place.
2. **Landmark** — the thing you navigate by (souls levels are read, not mapped).
3. **Forge/beacon** — the safe point, warm against everything else.
4. **Boss arena** — portrait or 16:9, empty, before the fight.
5. **Material study** — close, unglamorous: what surfaces are made of. This is
   the one the modeller actually uses.
