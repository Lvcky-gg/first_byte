---
name: sfx-pipeline
description: Sound effects for BARE METAL — the slice's SFX list, variation sets, surface-dependent footsteps, hit feedback as a combined effect, and converting sounds into the game. Use when creating, sourcing, editing or implementing any non-music, non-voice audio.
---

# SFX

Read `asset-pipeline` first.

## Naming and variation sets

```
art_src/audio/sfx/sfx_<subject>_<variant>_<NN>.wav  ->  assets/audio/sfx/*.wav
```

The `_NN` is not decoration. **Every repeated combat sound needs 3–5 variants**
(`sfx_sword_swing_heavy_01..04`) picked at random at play time. A single sword
sound is the fastest way to make a game feel cheap, and you notice it within
about ninety seconds of play.

## The slice's list

| Group | Sounds |
|---|---|
| Swings | light / heavy / roll-cancel, 4 variants each |
| Impacts | flesh, metal, stone, shield — 4 each |
| Player | footsteps **per surface** (stone, ash, metal grate, water), roll, land, hurt, death |
| Stamina | the depletion thud — this one is gameplay feedback, not flavour |
| Flask | uncork, drink, empty-click |
| World | fog gate, shortcut lever, illusory wall, item pickup |
| Beacon | rest, level-up, the ambient loop near a Forge |
| UI | move, confirm, back, boss-name sting, death sting |
| Ambience | per zone, looping bed |

Footsteps are surface-dependent (Tier 4 of the build requirements), so the
surface has to be queryable from the character controller. That's an engine
dependency worth flagging early rather than discovering during audio pass.

## Hit feedback is not a sound

Hit spark + **hitstop** + screen shake + impact SFX fire as one event. The audio
is maybe a third of what the player perceives as "the hit". Author the timing in
engine first (slice card C2), then fit the sound to the timing. The reverse
produces a gorgeous sound on a limp hit.

## Build

```bash
tools/asset_build.sh audio
```

→ `.wav`, mono, 16-bit, 48 kHz, **−20 LUFS**, −1 dBTP.

WAV and resident on purpose: `LoadSound` keeps it decoded in memory so there is
no decode latency on a frame-critical impact. Mono because SFX get positioned in
the world — a pre-baked stereo image fights spatialisation.

Ambience beds are the exception: long, looping, and better as streamed `.ogg`.
Put those in `art_src/audio/music/` as `mus_<zone>_ambient` rather than fighting
the sfx conventions.

## In Odin

```odin
assets.Sfx_Path[.Sfx_Sword_Swing_Heavy_01]
```

For variation sets, index the enum range at random rather than hand-writing a
switch — the catalog orders them predictably by name.

## Sourcing

Record it, synthesise it, or use a library — but note the licence in the vault
for anything not made in-house. Foley is cheap here: the whole palette is iron,
stone, cloth, fire and chain, all of which exist in a kitchen and a garage.
