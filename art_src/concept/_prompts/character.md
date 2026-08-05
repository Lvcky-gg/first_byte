# Character / enemy / boss prompt

Prepend `style-bible.md`. Two frames per character, and they do different jobs.

## A — the model sheet (what gets built)

```
Character: [NAME] — [ONE-LINE THESIS].
Body: [proportions, height relative to a human, what's wrong with it]
Wearing: [material, layers, what's grafted on and what's forged]
Carrying: [weapon, relic, tool — and how it's held when idle]
Face/head: [or what replaces it]
Silhouette read: [the shape you'd recognise as a black cutout at 40px]

Full-body character design sheet, front and three-quarter view, arms slightly
away from the body, neutral stance, even flat lighting so every surface is
legible, plain dark neutral background, no dramatic shadow, no ground plane,
no text, no callouts.
```

Flat lighting matters: the hero frame's chiaroscuro is *unmodellable*.

## B — the hero frame (what sells it)

```
[SAME CHARACTER DESCRIPTION]
Moment: [the instant before it attacks / the tell / the phase change]
Light: forge glow from below and behind, face mostly lost to shadow
Environment hint: [barely-visible arena]

Dramatic portrait, low camera angle, cinematic, 16:9, no text.
```

## Slots for the bosses on the descent

| Boss | Thesis | The shape |
|---|---|---|
| the Grafted Cantor | still singing to grace, fused to a borrowed organ | priest + machinery, then priest *torn free* |
| THE DEPENDENCY | a golem of a thousand borrowed parts | bloated, feeder-cables into the walls |
| the Mastersmith's Anvil | the forge itself as an opponent | mass over reach |
| the Silent Catch | the thing that swallows the alarm | mouths that don't open |
| the Leak | never releases anything it takes | accretes as the fight goes on |
| the Stringly-Typed | meaning without type; a shape that won't hold one | reads wrong at every glance |
| the Omnissiah | the First Byte, authored by nobody | one white-hot stroke, one cold ring |

Phase two is a **different silhouette**, not a recolour. Generate both.

## What the pipeline needs from you

- Sheet frame → `art_src/models/characters/chr_<name>.blend` reference.
- Bone budget is 64. A character that needs cables individually animated needs
  a different design, not more bones.
- Cast the voice at the same time: add the character to
  `art_src/audio/vo/voices.tsv` and render a scratch line the same day. Hearing
  it early kills bad casting cheaply.
