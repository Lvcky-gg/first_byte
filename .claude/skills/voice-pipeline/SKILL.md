---
name: voice-pipeline
description: Voice-over for BARE METAL — writing VO line scripts, casting characters to voices, rendering scratch takes with the local Kokoro TTS, final takes with ElevenLabs, and normalising them into the game. Use for any narration, boss monologue, NPC line, item-description read, or trailer VO.
---

# Voice

Read `asset-pipeline` first.

## The two-backend rule

| Backend | When | Cost |
|---|---|---|
| **Kokoro** (local, 54 voices) | default — every line, the day it's written | free, offline, instant |
| **ElevenLabs** (`--final`) | when the line is locked | credits, needs `ELEVENLABS_API_KEY` |

Scratch takes exist so timing, subtitle length, cutscene pacing and mix can be
tested years before a real performance exists. Never leave a written line
unvoiced because the final take isn't affordable yet.

Only lines whose **text or casting changed** re-render (hash sidecars in
`.asset_cache/vo/`), so `--final` never silently re-bills the whole script.

## Write the script

`art_src/audio/vo/scripts/<name>.tsv` — tab-separated, `#` comments allowed:

```
id                      character   direction                 text
vo_cantor_intro_01      cantor      strained, still singing   Grace is a load-bearing thing.
```

- `id` starts with `vo_` and becomes the Odin enum (`assets.Vo_Path[.Vo_Cantor_Intro_01]`).
- `direction` is for the human performer and for you when re-reading in a year;
  it is never spoken.
- `text` is what gets synthesised.

## Casting

`art_src/audio/vo/voices.tsv` maps character → kokoro voice, ElevenLabs voice id,
speed. Already cast: `narrator bm_george` · `cantor am_fenrir` ·
`mastersmith am_onyx` · `omnissiah am_echo` · `keeper bf_emma` · `smith bm_lewis` ·
`merchant am_puck`. Add a row before writing that character's first line; the
renderer refuses to guess.

`tools/asset_build.sh doctor` lists the voice families. Cast a character the same
day you design them — hearing bad casting early kills it cheaply.

## Render

```bash
tools/asset_build.sh vo                                    # all scripts, scratch
tools/asset_build.sh --final vo                            # ElevenLabs
python3 tools/vo_render.py <script>.tsv --only vo_cantor_intro_01
python3 tools/vo_render.py <script>.tsv --dry-run
```

Output: `assets/audio/vo/<id>.ogg`, mono, 48 kHz, normalised to −16 LUFS through
the same `tools/audio.sh` path as every other audio asset — so a real recorded
take drops in unchanged.

## Writing for TTS (learned the hard way on Gjallarhorn)

- Space out acronyms: `H T T P`, `C S R F` — otherwise the model tries to
  pronounce them.
- `<break time="0.8s" />` for pacing, and it only works on **eleven_multilingual_v2
  or turbo v2.5**. v3 ignores break tags (use `[pause]` audio tags there). The
  default model id is set accordingly; override with `ELEVENLABS_MODEL`.
- Never paste raw identifiers, URLs or ports — punctuation is read literally.
- Norse names mangle. Respell for the model: Gjallarhorn → `Gyal-ar-horn`,
  Mímir → `Mee-meer`, Niðavellir → `Nith-a-vell-eer`. Keep the correct spelling
  in the subtitle text, the respelling in the synthesis text, if they must differ.
- Stability 45–55 on ElevenLabs; lower wanders on long runs.

The vault's `03_Projects/Gjallarhorn - Demo VO (ElevenLabs).md` is the worked
example, including a pronunciation-fix table.

## Where VO carries the story

This is a FromSoft-shaped game: a large fraction of the lore lives in **item
descriptions**, not dialogue. Boss monologues are short and load-bearing. Before
writing lines, read `00_Inbox/cofb-souls-like-story-and-level-design-v1.0.md` in
the vault so the voice matches the canon rather than inventing beside it.
