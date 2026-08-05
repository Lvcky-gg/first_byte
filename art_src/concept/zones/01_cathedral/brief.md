# Concept brief — The Vendored Cathedral

**the Fall, made architecture**

> Bone-white and rotting. Every load-bearing thing grafted with borrowed machinery, held up by cable-vines.

**Boss:** the Grafted Cantor

## Drop zone

Put every generation and paintover in this folder. Keep the rejects — a set
reads as a set only when you can see what you turned down. Name them
`<subject>_<NN>.png`.

When one is right:

    tools/promote_concept.sh art_src/concept/<this folder>/<file>.png

That copies it to `_approved/` and (with `--texture <name>`) bakes a runtime
texture for a cutscene frame, loading screen or menu plate.

## Prompt

Prepend the style bible, then fill the slots below. The bible is restated every
generation on purpose — image models drift within a session.

- Style bible: `art_src/concept/_prompts/style-bible.md`
- Slot templates: `art_src/concept/_prompts/`

Use `_prompts/zone.md`. Ask for 16:9 landscape establishing shots; switch to portrait for the boss-arena hero frame.

## Notes

- Silhouette first: if it doesn't read as a black shape at thumbnail size, no
  amount of rendering saves it.
- Palette discipline is the whole look. Blood-red is *rare and earned*.

## Decisions

_(what changed and why, as the set converges — this is the part worth keeping)_
