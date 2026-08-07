#!/usr/bin/env bash
# asset_build.sh — the one command that turns art_src/ into assets/.
#
#   tools/asset_build.sh                  # everything, incrementally
#   tools/asset_build.sh models fonts     # just those stages
#   tools/asset_build.sh --force audio    # ignore timestamps
#   tools/asset_build.sh --final vo       # VO through ElevenLabs, not scratch TTS
#   tools/asset_build.sh doctor           # what's installed, what's missing
#
# Incremental by mtime: a stage skips any output newer than its input. That
# matters because a full Blender re-export of a character set is minutes, and
# this runs constantly during combat tuning.
#
# Stages run in dependency order; cutscenes read VO durations, and the catalog
# reads whatever landed, so both come last.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

FORCE=0
FINAL=""
STAGES=()
for a in "$@"; do
  case "$a" in
    --force) FORCE=1 ;;
    --final) FINAL="--final" ;;
    -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) STAGES+=("$a") ;;
  esac
done
[[ ${#STAGES[@]} -eq 0 ]] && STAGES=(models levels textures ui fonts audio vo cutscenes catalog)

has_stage() { local s; for s in "${STAGES[@]}"; do [[ "$s" == "$1" ]] && return 0; done; return 1; }
newer() { [[ $FORCE == 1 ]] && return 0; [[ ! -f "$2" || "$1" -nt "$2" ]]; }
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

if has_stage doctor; then
  say "doctor"
  for t in blender ffmpeg ffprobe magick python3; do
    if command -v "$t" >/dev/null; then printf '  ok      %-10s %s\n' "$t" "$(command -v "$t")"
    else printf '  MISSING %-10s\n' "$t"; fi
  done
  kok=/home/lvcky/.local/opt/kokoro/venv/bin/python
  [[ -x $kok ]] && echo "  ok      kokoro     local scratch TTS" || echo "  MISSING kokoro     (scratch VO unavailable)"
  [[ -n ${ELEVENLABS_API_KEY:-} ]] && echo "  ok      eleven     API key present" || echo "  --      eleven     no ELEVENLABS_API_KEY (final VO unavailable)"
  echo
  echo "  kokoro voices: af_* (US f) am_* (US m) bf_/bm_* (UK) + ef/em, ff, hf/hm, if/im, jf/jm, pf/pm, zf/zm"
  echo "  named picks already cast in art_src/audio/vo/voices.tsv"
  exit 0
fi

# --- models ------------------------------------------------------------------
if has_stage models; then
  say "models  art_src/models/**.blend -> assets/models/*.glb"
  n=0
  while IFS= read -r -d '' blend; do
    name="$(basename "${blend%.blend}")"
    out="assets/models/$name.glb"
    newer "$blend" "$out" || continue
    enemy=""
    # An enemy is held to a third of the character budget. Marked by folder,
    # because "is this a boss or trash?" is a design fact, not a filename one.
    [[ "$blend" == *".enemy."* || "$blend" == */enemies/* ]] && enemy="--enemy"
    echo "  blender: $name"
    # PIPESTATUS, not $?: the grep that trims Blender's banner would otherwise
    # swallow a budget failure and the build would sail on with no model.
    blender -b "$blend" --python-exit-code 1 -P tools/export_gltf.py -- \
            --out "$out" $enemy 2>&1 | grep -E '^  |BUDGET|Error' || true
    [[ ${PIPESTATUS[0]} -eq 0 && -f "$out" ]] || {
      echo "  FAILED: $name -- over budget or export error (no glb written)" >&2; exit 1; }
    n=$((n+1))
  done < <(find art_src/models -name '*.blend' -print0 2>/dev/null)
  echo "  $n model(s) exported"
fi

# --- levels ------------------------------------------------------------------
if has_stage levels; then
  say "levels  art_src/models/environment/*.blend -> assets/levels/*.json"
  n=0
  mkdir -p assets/levels
  # A zone's .blend carries its geometry AND its markers -- where the player
  # starts, what is lying about, what is waiting. The geometry half is exported
  # by the models stage above; this is the other half. A .blend with no `zone`
  # property is not a level and is skipped rather than failing the build.
  while IFS= read -r -d '' blend; do
    zone="$(blender -b "$blend" --python-expr \
      'import bpy;z=bpy.context.scene.get("zone");print("ZONE:"+str(z) if z else "ZONE:")' \
      2>/dev/null | sed -n 's/^ZONE://p' | head -1)"
    [[ -n "$zone" ]] || continue
    out="assets/levels/$zone.json"
    newer "$blend" "$out" || continue
    blender -b "$blend" --python-exit-code 1 -P tools/level_build.py -- --out "$out" \
      2>&1 | grep -E '^  |level_build:' || true
    [[ ${PIPESTATUS[0]} -eq 0 ]] || { echo "  FAILED: $zone" >&2; exit 1; }
    n=$((n+1))
  done < <(find art_src/models/environment -name '*.blend' -print0 2>/dev/null)
  echo "  $n level(s)"
fi

# --- textures ----------------------------------------------------------------
if has_stage textures; then
  say "textures  art_src/textures -> assets/textures"
  n=0
  while IFS= read -r -d '' img; do
    base="$(basename "$img")"; stem="${base%.*}"
    # _ao/_rough/_metal are ORM *inputs*; they ship packed, not individually.
    [[ "$stem" == *_ao || "$stem" == *_rough || "$stem" == *_metal ]] && continue
    out="assets/textures/$stem.png"
    newer "$img" "$out" || continue
    python3 tools/textures.py "$img"
    n=$((n+1))
  done < <(find art_src/textures -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.tga' \) -print0 2>/dev/null)
  echo "  $n texture(s)"
fi

# --- ui ----------------------------------------------------------------------
if has_stage ui; then
  say "ui  art_src/ui -> assets/ui"
  n=0
  mkdir -p assets/ui
  # Screen art ships as authored: no ORM packing, no resize. It is a copy for
  # the same reason fonts are -- so the one-way rule holds and nobody hand-drops
  # a logo into assets/ where nothing regenerates it.
  while IFS= read -r -d '' src; do
    out="assets/ui/$(basename "$src")"
    newer "$src" "$out" || continue
    cp "$src" "$out"
    echo "  $(basename "$src")"
    n=$((n+1))
  done < <(find art_src/ui -type f -iname '*.png' -print0 2>/dev/null)
  echo "  $n ui image(s)"
fi

# --- fonts -------------------------------------------------------------------
if has_stage fonts; then
  say "fonts  art_src/fonts -> assets/fonts"
  n=0
  mkdir -p assets/fonts
  # A font needs no conversion, so this stage is a copy -- but it stays a stage
  # so the one-way rule holds and nobody hand-drops a .ttf into assets/.
  # The OFL requires the licence travel with the font, so the .txt ships too;
  # gen_catalog only scans .ttf/.otf, so it stays out of the catalog.
  while IFS= read -r -d '' src; do
    out="assets/fonts/$(basename "$src")"
    newer "$src" "$out" || continue
    cp "$src" "$out"
    echo "  $(basename "$src")"
    n=$((n+1))
  done < <(find art_src/fonts -type f \( -iname '*.ttf' -o -iname '*.otf' -o -iname '*.txt' \) -print0 2>/dev/null)
  echo "  $n font file(s)"
fi

# --- audio -------------------------------------------------------------------
if has_stage audio; then
  say "audio  art_src/audio/{music,sfx} -> assets/audio"
  n=0
  for class in music sfx; do
    ext_out=ogg; [[ $class == sfx ]] && ext_out=wav
    while IFS= read -r -d '' src; do
      stem="$(basename "${src%.*}")"
      out="assets/audio/$class/$stem.$ext_out"
      newer "$src" "$out" || continue
      tools/audio.sh "$class" "$src"
      n=$((n+1))
    done < <(find "art_src/audio/$class" -type f \( -iname '*.wav' -o -iname '*.flac' -o -iname '*.mp3' -o -iname '*.ogg' -o -iname '*.aiff' \) -print0 2>/dev/null)
  done
  echo "  $n audio file(s)"
fi

# --- vo ----------------------------------------------------------------------
if has_stage vo; then
  say "vo  art_src/audio/vo/scripts/*.tsv -> assets/audio/vo/*.ogg"
  shopt -s nullglob
  scripts=(art_src/audio/vo/scripts/*.tsv)
  if [[ ${#scripts[@]} -gt 0 ]]; then
    force=""; [[ $FORCE == 1 ]] && force="--force"
    python3 tools/vo_render.py "${scripts[@]}" $FINAL $force
  else
    echo "  no VO scripts yet"
  fi
  shopt -u nullglob
fi

# --- cutscenes ---------------------------------------------------------------
if has_stage cutscenes; then
  say "cutscenes  art_src/cutscenes/*.tsv -> assets/cutscenes/*.json"
  shopt -s nullglob
  cuts=(art_src/cutscenes/*.tsv)
  if [[ ${#cuts[@]} -gt 0 ]]; then
    python3 tools/cutscene_build.py "${cuts[@]}"
  else
    echo "  no shot lists yet"
  fi
  shopt -u nullglob
fi

# --- catalog -----------------------------------------------------------------
if has_stage catalog; then
  say "catalog  assets/ -> src/assets/catalog.odin"
  python3 tools/gen_catalog.py
fi

say "done"
du -sh assets 2>/dev/null | sed 's/^/  assets: /'
