# The Style Bible — locked look

**Source of truth:** the vault note
`00_Inbox/cofb-souls-like-level-concept-art-gpt-prompts-v1.0.md` (Church of the
First Byte art direction). This file is the repo's working mirror so agents and
scripts don't need the vault mounted. **If the two disagree, the vault wins** —
re-copy §0 rather than editing it here.

Prepend this block to *every* generation. Image models drift within a session;
restating the look each time is the cheapest possible consistency mechanism.

```
Style: a grimdark dark-fantasy environment concept painting, Norse-mythic fused with a
grim industrial techno-priest world — hand-forged iron, oxidized bronze, and stone, not
sci-fi chrome. Rendered as a moody oil painting with heavy chiaroscuro and tenebrism:
one warm light source (a molten forge glow) carving form out of near-total blackness,
deep black negative space swallowing the edges of the frame. Palette is strictly:
dark navy (#141F38) as the ground of the shadows, oxidized bronze (#8C6F45) and gunmetal
(#3A4553) for metal, bone/ash-white (#E9E4D8) for stone and cloth, warm signal amber
(#D9A03C) for the forge and living embers, and blood-red (#B3253B) used ONLY as a rare
earned accent — glowing Norse runes, a live optic, hot binary. No pure black, no pure
white, no neon, no clean modern surfaces. Recurring motifs: glowing red Norse runes and
strings of glowing binary ("0110001010111") etched into iron; the Valknut (three
interlocked triangles) as the faith's holy sigil; a great from-scratch war-horn mounted
as a relic; heavy oxidized cables and coolant-tubes running like veins through the
architecture; anvils and cold forges; chained tomes and iron dataslates; cybernetic
ravens with ember-red eyes. Everything weathered, oil-streaked, ash-dusted, battle-
damaged and sacred. Cinematic, ominous, awe-inducing scale. Environment art, no visible
people unless stated, no UI, no text overlay, no watermark.
```

## The palette, as numbers

| Role | Hex | Where it may appear |
|---|---|---|
| Shadow ground | `#141F38` | everything dark; never pure black |
| Oxidized bronze | `#8C6F45` | fittings, relics, the Horn |
| Gunmetal | `#3A4553` | machinery, plate, structure |
| Bone / ash | `#E9E4D8` | stone, cloth, vellum |
| Signal amber | `#D9A03C` | forge light, live embers |
| Blood-red | `#B3253B` | **rare, earned** — runes, optics, hot binary |

These are the same values the game's UI theme uses (`src/ui/theme.odin`). Concept
art that stays in this range hands off to the engine without a grading fight.

## IP guardrail (BRAND-001)

In the vein of grim techno-religious sci-fi, never wearing another franchise's
trade dress. Lean on **our** icons — Valknut, binary canticles, Gjallarhorn,
ravens, Norse runes. Not the cog-and-skull mark, not any named-setting insignia.
Inspired by, not cosplay of.

## Which tool

| Tool | Good at | Prompt shape |
|---|---|---|
| GPT image gen | environments, obeying long prose direction | prose paragraphs, no flags |
| Midjourney | characters, hero frames, material feel | short phrases + `--ar 16:9 --stylize` |
| Local paintover | fixing what neither got right | — |

The vault holds a Midjourney-tuned character prompt already:
`00_Inbox/cofb-omnissiah-character-midjourney-prompt-v1.0.md`.

## Consistency across a set

Generate one hero frame, approve it, then feed it back as a reference image with
*"match the palette, lighting, and material language of this."* The approved
frame in `_approved/` is the reference — not the last thing you happened to
generate.
