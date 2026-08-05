#!/usr/bin/env bash
# audio.sh — one source of truth for how audio reaches the game.
#
#   tools/audio.sh music art_src/audio/music/mus_cathedral_explore.wav
#   tools/audio.sh vo    art_src/audio/vo/vo_cantor_phase2_01.wav
#   tools/audio.sh sfx   art_src/audio/sfx/sfx_sword_swing_heavy_03.wav
#
# Loudness is normalised per class so nothing has to be "fixed with the volume
# slider later": mixing is a build step, not a runtime apology.
#
#   music  -18 LUFS  ogg q5 stereo   streamed (LoadMusicStream)
#   vo     -16 LUFS  ogg q4 mono     streamed
#   sfx    -20 LUFS  wav s16 mono    resident (LoadSound), peak-capped -1 dBTP
#
# ffmpeg's loudnorm is run single-pass; that is accurate enough for game audio
# and keeps the build fast. Re-run with FB_TWOPASS=1 for a mastering pass.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
class="${1:?usage: audio.sh <music|vo|sfx> <infile> [outdir]}"
src="${2:?missing input file}"
name="$(basename "${src%.*}")"

case "$class" in
  music) lufs=-18; out="${3:-$ROOT/assets/audio/music}/$name.ogg"; ch=2; codec=ogg; q=5 ;;
  vo)    lufs=-16; out="${3:-$ROOT/assets/audio/vo}/$name.ogg";    ch=1; codec=ogg; q=4 ;;
  sfx)   lufs=-20; out="${3:-$ROOT/assets/audio/sfx}/$name.wav";   ch=1; codec=wav; q=0 ;;
  *) echo "audio.sh: unknown class '$class' (music|vo|sfx)" >&2; exit 2 ;;
esac

mkdir -p "$(dirname "$out")"
filter="loudnorm=I=$lufs:TP=-1.0:LRA=11"

if [[ "${FB_TWOPASS:-0}" == 1 ]]; then
  # Measure, then apply the measured values -- tighter, ~2x slower.
  meas=$(ffmpeg -hide_banner -nostats -i "$src" -af "${filter}:print_format=json" \
                -f null - 2>&1 | sed -n '/^{/,/^}/p')
  get() { printf '%s' "$meas" | grep "\"$1\"" | head -1 | sed 's/.*: *"\([^"]*\)".*/\1/'; }
  filter="$filter:measured_I=$(get input_i):measured_TP=$(get input_tp)"
  filter="$filter:measured_LRA=$(get input_lra):measured_thresh=$(get input_thresh)"
  filter="$filter:linear=true"
fi

case "$codec" in
  ogg) ffmpeg -hide_banner -loglevel error -y -i "$src" \
         -af "$filter" -ar 48000 -ac "$ch" -c:a libvorbis -q:a "$q" "$out" ;;
  wav) ffmpeg -hide_banner -loglevel error -y -i "$src" \
         -af "$filter" -ar 48000 -ac "$ch" -c:a pcm_s16le "$out" ;;
esac

dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out")
printf '  %-40s %s  %.2fs  %s\n' "$name" "$class" "$dur" \
       "$(du -h "$out" | cut -f1)"
