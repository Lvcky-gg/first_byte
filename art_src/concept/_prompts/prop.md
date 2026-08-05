# Prop / weapon prompt

Prepend `style-bible.md`.

```
Object: [NAME] — [what it is for, and who made it].
Made of: [material, forge marks, wear pattern]
History: [the damage on it and what caused it]
Scale: [next to a hand / a person / a building]

Single object, three-quarter view, centred, plain dark neutral background,
even light with one warm rim from the left, no ground plane, no text.
One object only.
```

## Weapons carry the lore

Item descriptions are the genre's story vehicle (see the design bible). Write
the description *before* the art — the sentence tells you what to draw.

```
Weapon: [NAME]
Moveset feel: [heavy/fast/reaching — this decides the silhouette]
Grip: [one-handed, two-handed, held wrong on purpose]
The line: "[the item description that will ship]"
```

## The two classes of object in this world

- **Forged** — made from bare metal by a smith who understood it. Honest
  proportions, visible hammer work, amber where it's still hot.
- **Grafted** — assembled from borrowed parts nobody living can read. Seams that
  don't line up, cable veins, red where something is still running.

Every prop is one or the other, and the player should be able to tell in one
glance. That distinction is the game's whole thesis rendered as an object.

## Budgets

Weapon ≤ 6k tris / 1024px · prop ≤ 5k / 1024 · kit piece ≤ 3k, and kit pieces
share a **trim sheet** — one texture for a whole environment set, not one per
piece. That single decision is what makes a solo-built 3D world possible.
