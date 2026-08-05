---
name: asset-pipeline
description: The BARE METAL asset pipeline spine — naming, folder contract, budgets, the build command, and how assets reach Odin code. Load this before creating, converting, or referencing ANY game asset (model, texture, audio, VO, cutscene, concept art, font), and before writing Odin that loads one. Other asset skills (concept-art, model-pipeline, voice-pipeline, music-pipeline, sfx-pipeline, cutscene-pipeline) assume this one.
---

# BARE METAL — asset pipeline

One rule: **`art_src/` is authored, `assets/` is generated, `src/assets/catalog.odin` is derived.**
Never hand-edit `assets/` or `catalog.odin`. Both are rebuilt from source and your
edit will vanish.

```
art_src/  --tools/asset_build.sh-->  assets/  --tools/gen_catalog.py-->  src/assets/catalog.odin
```

## The build

```bash
tools/asset_build.sh                 # everything, incremental (mtime-based)
tools/asset_build.sh models textures # single stages
tools/asset_build.sh --force audio   # ignore timestamps
tools/asset_build.sh --final vo      # ElevenLabs instead of scratch TTS (costs credits)
tools/asset_build.sh doctor          # what's installed
```

Stages, in order: `models textures audio vo cutscenes catalog`. Cutscenes read VO
durations and the catalog reads the results, so those two always run last.

## Naming — the identifier IS the filename

`<prefix>_<subject>[_<variant>][_NN]`, `snake_case`, ASCII.
`chr_` `env_` `prp_` `wpn_` `vfx_` `ui_` `vo_` `mus_` `sfx_` `cut_`

`chr_grafted_cantor.blend` → `assets/models/chr_grafted_cantor.glb` →
`assets.Model_Path[.Chr_Grafted_Cantor]`.

Zone slugs must match `src/states/levels.odin`: `bridge cathedral wilds
forge_heart silent_catch leak well first_byte`.

## Referencing an asset from Odin

Never write an asset path as a string literal in gameplay code. Use the
generated catalog:

```odin
path := assets.Model_Path[.Chr_Grafted_Cantor]
```

A missing asset is then a compile error, not a black texture in front of a
player. This extends the rule already stated in `src/assets/assets.odin`
("the asset set is known at compile time, so a typo should be a compile error").

After adding assets: run `tools/asset_build.sh catalog`, then build.

## Budgets (enforced — the export fails, it doesn't warn)

| | tris | texture | bones |
|---|---|---|---|
| Boss | 40k | 2048 | 64 |
| Player | 35k | 2048 | 64 |
| Trash enemy | 15k | 1024 | 64 |
| Weapon | 6k | 1024 | — |
| Prop | 5k | 1024 | — |
| Kit piece | 3k | 1024 (trim sheet) | — |

Audio: 48 kHz. Music `.ogg` stereo −18 LUFS · VO `.ogg` mono −16 LUFS ·
SFX `.wav` mono −20 LUFS, −1 dBTP ceiling. Loudness is a build step; do not
"fix it with the volume slider later".

## Runtime formats and why

- **`.glb`** — one file, `vendor:cgltf` reads it, Y-up already converted.
- **`.png`** — `stb_image`. GPU-compressed formats (KTX2/BC7) are a later
  optimisation with an obvious slot in `tools/textures.py`.
- **`.ogg`** streamed for music/VO, **`.wav`** resident for SFX (latency).
- **Cutscenes are JSON data, not video.** raylib has no video decoder; adding
  one to play an intro is the wrong trade. See the `cutscene-pipeline` skill.

## When adding a new asset kind

Add it to `GROUPS` in `tools/gen_catalog.py` and to the stage list in
`tools/asset_build.sh`. Nothing else knows about file types.

## Leave knowledge behind

Art-direction decisions, casting, and pipeline changes belong in the vault:
`/home/lvcky/Documents/obsidian/Brain/03_Projects/BARE METAL/`. The pipeline spec
lives at `03_Projects/BARE METAL/asset-pipeline.md`; format decisions are
`ADR-002`.
