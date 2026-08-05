---
name: cutscene-pipeline
description: Cutscenes for BARE METAL — shot lists, VO-derived timing, still-frame sequences played in-engine, and rendering the same shot list to an mp4 for trailers. Use when authoring, timing, building or implementing any cutscene, intro, boss-intro, ending, or marketing cut.
---

# Cutscenes

Read `asset-pipeline` first.

## The format decision

**A cutscene is data the game plays, not a video file.** raylib ships no video
decoder, and adding one to play a 90-second intro is the wrong trade for this
project. So: still frames (the concept art you are painting anyway) + VO + music
+ captions, cross-faded by the engine.

That buys: any resolution, skippable, re-timeable without re-encoding, tiny on
disk, one small engine state — and the frames double as marketing art. It costs
camera motion, which a From-style intro barely uses anyway.

`--video` renders the same shot list to mp4 through ffmpeg **for trailers and
store pages only**. The game never loads it.

## Write the shot list

`art_src/cutscenes/cut_<name>.tsv`:

```
shot  image                      dur  vo                       music         caption
01    cut_prologue_01_horn.png   -    vo_narrator_prologue_01  mus_prologue  The Horn hangs un-sounded.
02    cut_prologue_02_nave.png   3.5
```

- `dur` of `-` or empty means **as long as the VO takes** — read from the
  rendered `.ogg` (+0.45 s of air). Re-record a line and the cutscene re-times
  itself. This is why VO must build before cutscenes.
- `image` is relative to `assets/textures/cutscenes/`.
- A missing image or VO line is a warning, not an error: shot lists get written
  before the art exists, and a cutscene with placeholder frames is still worth
  timing.

## Get the frames in

```bash
tools/promote_concept.sh art_src/concept/zones/01_cathedral/nave_04.png \
  --texture cutscenes/cut_prologue_02_nave.png
```

Letterboxes to 1920×1080 and lands in `assets/textures/cutscenes/`.

## Build

```bash
tools/asset_build.sh vo cutscenes catalog       # the usual order
python3 tools/cutscene_build.py art_src/cutscenes/cut_prologue.tsv --video
```

Output `assets/cutscenes/cut_prologue.json`: shots with resolved image paths,
seconds, vo id, music id, caption, plus `total_seconds`. Reachable as
`assets.Cutscene_Path[.Cut_Prologue]`.

The trailer mp4 lands in `.asset_cache/cutscenes/` — deliberately outside
`assets/`, because it is not a game asset.

## Implementing the player (engine side)

A cutscene state needs: current shot index, elapsed time, cross-fade between
consecutive textures, one VO `Sound`/stream per shot fired at shot start, a music
stream started once and left running across shots, caption text drawn in the
existing UI theme, and **skip on any input**. Souls players skip cutscenes; make
it instant and make it work on the first frame.

Captions are not optional — they are the accessibility floor, and this game's VO
is full of proper nouns nobody can spell by ear.

## What to cut

Keep them few and short. This genre tells its story through item descriptions and
environmental storytelling, not cinematics; a cutscene here should mark a
threshold — the Fall, the descent, a boss's first appearance, the ending. If asked
to write a five-minute exposition intro, say that the world's own canon argues
against it, then write the best short one.
