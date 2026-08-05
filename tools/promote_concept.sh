#!/usr/bin/env bash
# promote_concept.sh — mark a concept frame as canon, optionally ship it.
#
#   tools/promote_concept.sh art_src/concept/zones/01_cathedral/cathedral_07.png
#   tools/promote_concept.sh <img> --texture cutscenes/cut_prologue_02_nave.png
#
# Approving art is a decision, so it leaves a trace: the frame is copied to
# _approved/ under a stable name and recorded in _approved/INDEX.md. Everything
# downstream (modelling reference, cutscene frames, marketing) reads from
# _approved/, never from a generation folder, so a stray re-roll can't quietly
# become the canonical look.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPROVED="$ROOT/art_src/concept/_approved"
img="${1:?usage: promote_concept.sh <image> [--texture <assets/textures rel path>]}"
shift || true

tex=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --texture) tex="${2:?--texture needs a path}"; shift 2 ;;
    *) echo "promote_concept.sh: unknown arg '$1'" >&2; exit 2 ;;
  esac
done

[[ -f "$img" ]] || { echo "no such image: $img" >&2; exit 1; }
mkdir -p "$APPROVED"

# Name the approved copy after the bay it came from, not the generator's
# filename: art_src/concept/zones/01_cathedral/x_07.png -> 01_cathedral__x_07.png
rel="${img#$ROOT/}"
bay="$(basename "$(dirname "$img")")"
dest="$APPROVED/${bay}__$(basename "$img")"
cp -n "$img" "$dest" || { echo "already approved: ${dest#$ROOT/}"; }

index="$APPROVED/INDEX.md"
[[ -f "$index" ]] || printf '# Approved concept art\n\nEvery frame that counts as canon, and where it came from.\n\n| date | approved as | source |\n|---|---|---|\n' > "$index"
grep -q "$(basename "$dest")" "$index" || \
  printf '| %s | `%s` | `%s` |\n' "$(date +%F)" "$(basename "$dest")" "$rel" >> "$index"

echo "approved: ${dest#$ROOT/}"

if [[ -n "$tex" ]]; then
  python3 "$ROOT/tools/textures.py" --concept "$dest" --out "$tex"
  echo "shipped:  assets/textures/$tex"
  echo "run tools/asset_build.sh catalog to pick it up in Odin"
fi
