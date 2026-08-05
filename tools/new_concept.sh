#!/usr/bin/env bash
# new_concept.sh — open a concept-art bay for a subject.
#
#   tools/new_concept.sh zone cathedral
#   tools/new_concept.sh character grafted_cantor
#   tools/new_concept.sh prop anvil_cold
#   tools/new_concept.sh ui flask_charge
#   tools/new_concept.sh vfx ember_spark
#
# Creates the drop folder, and writes a brief.md that already contains the
# locked style bible plus the subject's own prompt slots -- filled from
# src/states/levels.odin for zones, so the art brief and the shipped fiction
# can't drift apart.
#
# Then: generate/paint, drop images in the folder, and when one is right,
#   tools/promote_concept.sh <folder>/<file>.png
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONCEPT="$ROOT/art_src/concept"
kind="${1:?usage: new_concept.sh <zone|character|prop|ui|vfx> <subject>}"
subject="${2:?missing subject slug (snake_case)}"

case "$kind" in
  zone)      dir="$CONCEPT/zones" ;;
  character) dir="$CONCEPT/characters" ;;
  prop)      dir="$CONCEPT/props" ;;
  ui)        dir="$CONCEPT/ui" ;;
  vfx)       dir="$CONCEPT/vfx" ;;
  *) echo "new_concept.sh: unknown kind '$kind'" >&2; exit 2 ;;
esac

# Zones already have numbered folders matching the descent order; reuse the
# existing one rather than making a second home for the same place.
if [[ "$kind" == zone ]]; then
  existing="$(find "$dir" -maxdepth 1 -type d -name "*_$subject" | head -1)"
  bay="${existing:-$dir/$subject}"
else
  bay="$dir/$subject"
fi
mkdir -p "$bay"
brief="$bay/brief.md"

if [[ -f "$brief" ]]; then
  echo "brief already exists: ${brief#$ROOT/}"
  exit 0
fi

# Pull the zone's shipped fiction straight out of the level table.
name=""; epithet=""; fiction=""; boss=""
if [[ "$kind" == zone ]]; then
  levels="$ROOT/src/states/levels.odin"
  block=$(awk -v want="$subject" '
    tolower($0) ~ "^\t\\." want " = \\{" {on=1}
    on {print}
    on && /^\t\},/ {exit}' "$levels" 2>/dev/null || true)
  field() { printf '%s' "$block" | grep -m1 "$1 = " | sed 's/.*= "\(.*\)",/\1/'; }
  [[ -n "$block" ]] && { name=$(field name); epithet=$(field epithet)
                         fiction=$(field fiction); boss=$(field boss); }
fi

{
  echo "# Concept brief — ${name:-$subject}"
  echo
  [[ -n "$epithet" ]] && echo "**$epithet**"
  [[ -n "$fiction" ]] && { echo; echo "> $fiction"; }
  [[ -n "$boss" ]]    && { echo; echo "**Boss:** $boss"; }
  cat <<'EOF'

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

EOF
  case "$kind" in
    zone)      echo "Use \`_prompts/zone.md\`. Ask for 16:9 landscape establishing shots; switch to portrait for the boss-arena hero frame." ;;
    character) echo "Use \`_prompts/character.md\`. Ask for a full-body T-pose-ish orthographic sheet *and* a dramatic hero frame — the sheet is what gets modelled, the hero frame is what sells it." ;;
    prop)      echo "Use \`_prompts/prop.md\`. Neutral three-quarter view on a dark ground, one prop per frame." ;;
    ui)        echo "Use \`_prompts/ui.md\`. Flat, legible at 32px, no scene lighting." ;;
    vfx)       echo "Use \`_prompts/vfx.md\`. On pure black, for additive blending." ;;
  esac
  cat <<'EOF'

## Notes

- Silhouette first: if it doesn't read as a black shape at thumbnail size, no
  amount of rendering saves it.
- Palette discipline is the whole look. Blood-red is *rare and earned*.

## Decisions

_(what changed and why, as the set converges — this is the part worth keeping)_
EOF
} > "$brief"

echo "bay:   ${bay#$ROOT/}"
echo "brief: ${brief#$ROOT/}"
