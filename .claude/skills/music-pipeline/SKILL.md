---
name: music-pipeline
description: Music for BARE METAL — the per-zone score plan, layered/stem-based boss tracks, loop points, mixing targets, and getting a track from a render into the game. Use when composing, sourcing, editing, converting, or implementing music.
---

# Music

Read `asset-pipeline` first.

## Naming and layout

```
art_src/audio/music/mus_<zone>_<role>[_<layer>].wav   ->  assets/audio/music/*.ogg
```

Roles: `explore`, `boss`, `boss_p2`, `ambient`, `menu`, `credits`.
Zone slugs match `src/states/levels.odin`.

Examples: `mus_cathedral_explore.wav`, `mus_cathedral_boss.wav`,
`mus_cathedral_boss_p2.wav`, `mus_forge_heart_ambient.wav`.

## Genre convention, and why it matters here

Souls games are **mostly silent while exploring** and overwhelming at bosses.
Music is a signal that something has changed, so wall-to-wall score destroys the
mechanism. Exploration tracks should be sparse or absent; the Forge-Heart hub
earns a warm one because it is the safe place.

Per-zone starting points, from the design bible:

| Zone | Sound |
|---|---|
| bridge | one held tone; the horn not being sounded |
| cathedral | rotted choral grandeur — borrowed liturgy, out of tune |
| wilds | no melody; the hum of machinery nobody can read |
| forge_heart | the only warmth in the game — hammer rhythm, dwarven, alive |
| silent_catch | near-silence used as threat; what should be a bell, gagged |
| leak | a phrase that repeats and never resolves, accreting |
| well | vast reverb, water, chained pages |
| first_byte | a single voice, no instruments — nothing imported |

## Layers (the boss-track pattern)

Author phase two as a **separate stem at the same tempo and key**, not a
different piece: `mus_x_boss.ogg` + `mus_x_boss_p2.ogg`. The engine cross-fades
on phase transition, so the drums can drop in on the exact beat the boss changes
form. Render each layer full-length; do not pre-mix them.

## Loops

Render **exact loops** — trim to the bar, at the sample. Vorbis adds encoder
padding, so an obvious "gap" at the loop point is normal until loop points are
handled explicitly in the mixer; keep the source `.wav` so the loop can be
re-derived.

## Build

```bash
tools/asset_build.sh audio
```

→ `.ogg`, stereo, 48 kHz, **−18 LUFS**, −1 dBTP. Music sits below VO (−16) by
design so lines cut through without ducking automation.

Mix at conversational volume, not loud. A boss track mixed at 2am at full volume
will be unbearable in the game.

## In Odin

```odin
assets.Music_Path[.Mus_Cathedral_Boss]   // LoadMusicStream, streamed not resident
```

Music streams; SFX are resident. Don't load a 4-minute track with `LoadSound`.

## Sourcing

Composing it, licensing it, or generating it are all fine — but if a track is
licensed or AI-generated, record **where it came from and under what licence**
in the vault (`03_Projects/BARE METAL/`). A shipped game needs that provenance,
and reconstructing it later is miserable.
