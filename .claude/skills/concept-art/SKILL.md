---
name: concept-art
description: Make, direct, organise and approve BARE METAL concept art — zones, characters, bosses, props, weapons, UI, VFX. Use when asked to write image-generation prompts, art-direct a subject, set up somewhere to drop concept art, pick between generations, or turn approved art into a runtime texture (cutscene frame, loading screen, menu plate). Covers the locked Church of the First Byte style bible and palette.
---

# Concept art

Read `asset-pipeline` first for naming and folders.

## Open a bay for a subject

```bash
tools/new_concept.sh zone cathedral        # pulls fiction from src/states/levels.odin
tools/new_concept.sh character grafted_cantor
tools/new_concept.sh prop anvil_cold
tools/new_concept.sh ui flask_charge
tools/new_concept.sh vfx ember_spark
```

Creates `art_src/concept/<kind>/<subject>/` plus a `brief.md` that already
contains the subject's fiction and points at the right prompt template. **That
folder is the drop zone** — every generation and paintover goes there, rejects
included. A set reads as a set only when you can see what was turned down.

## Write the prompt

1. Prepend `art_src/concept/_prompts/style-bible.md` **verbatim, every time.**
   Image models drift within a session; restating the look is the whole
   consistency mechanism.
2. Fill the slots from the matching template:
   `zone.md` · `character.md` · `prop.md` · `ui.md` · `vfx.md`.
3. GPT image gen wants prose paragraphs; Midjourney wants short phrases plus
   `--ar 16:9 --stylize`. Same bible, different shape.

The palette is strict and shared with `src/ui/theme.odin`: navy `#141F38`,
bronze `#8C6F45`, gunmetal `#3A4553`, bone `#E9E4D8`, amber `#D9A03C`, and
blood-red `#B3253B` **rare and earned only**.

IP guardrail (BRAND-001): our icons — Valknut, binary canticles, Gjallarhorn,
ravens, Norse runes. Never another franchise's trade dress.

## Judge generations

- **Silhouette first.** If it doesn't read as a black shape at thumbnail size,
  rendering won't save it. Squint, or actually threshold it in `magick`.
- Does it obey the palette, or did the model sneak in teal/neon/clean chrome?
- For characters: is the *phase-two* silhouette different, not just recoloured?
- For zones: is this zone's heresy visible in the geometry, or is it generic
  dark fantasy?

## Approve — approving is a decision, so record it

```bash
tools/promote_concept.sh art_src/concept/zones/01_cathedral/cathedral_07.png
```

Copies to `_approved/` under a stable name and appends to
`_approved/INDEX.md` (date, approved name, source). Everything downstream —
modelling reference, cutscene frames, marketing — reads from `_approved/`, never
from a generation folder, so a stray re-roll can't quietly become canon.

To lock a set: approve one hero frame, then feed *that* back as the reference
image with "match the palette, lighting, and material language of this."

## Ship a frame into the game

```bash
tools/promote_concept.sh <img> --texture cutscenes/cut_prologue_02_nave.png
tools/asset_build.sh catalog
```

Letterboxes to 16:9 at 1920 wide and lands in `assets/textures/`, reachable as
`assets.Texture_Path[.Cutscenes_Cut_Prologue_02_Nave]`.

## Sources already in the vault

- `00_Inbox/cofb-souls-like-level-concept-art-gpt-prompts-v1.0.md` — the style
  bible's source of truth, plus level prompts. **If it disagrees with the repo
  mirror, the vault wins.**
- `00_Inbox/cofb-omnissiah-character-midjourney-prompt-v1.0.md` — final boss.
- `00_Inbox/cofb-souls-like-story-and-level-design-v1.0.md` §8 — zone-by-zone
  fiction, enemies, gimmicks, bosses. Read the zone's section before art-directing it.
