#!/usr/bin/env bash
# Usage: ./build.sh [run|release|game|watch]
#
#   (none)    build the hot-reload host and the game library
#   run       build both, then run
#   game      rebuild ONLY the game library -- a running host picks it up
#   watch     rebuild the game library whenever an .odin file changes
#   release   one static binary, no hot reload, no shared library
#
# The game lives in a shared library (src/game); the host (src/host) is a loader
# that owns nothing but the loop. ADR-001 wanted this before combat work starts,
# because combat feel only emerges through fast iteration.
#
# RAYLIB_SHARED is what makes it work: host and library both link the one
# libraylib.so, so raylib's window and GL state are a single copy. Linked
# statically they would get one each, and the window would die on every reload.
set -euo pipefail
cd "$(dirname "$0")"

HOST=bin/bare_metal
GAME=bin/game.so
SHARED=-define:RAYLIB_SHARED=true
mkdir -p bin

# Both binaries link libraylib dynamically, so a copy has to live beside them.
# Odin already puts $ORIGIN on the RUNPATH, so a copy in bin/ is all it takes --
# no linker flags, and bin/ stays self-contained without depending on the Odin
# install being present at runtime.
RAYLIB_SO="$(odin root)/vendor/raylib/linux/libraylib.so.550"
[[ -f bin/libraylib.so.550 && bin/libraylib.so.550 -nt "$RAYLIB_SO" ]] || cp "$RAYLIB_SO" bin/

build_game() {
  # Link to a temp name and move it into place: `mv` within a filesystem is
  # atomic, so the host can never observe a half-written library.
  odin build src/game -build-mode:dll -out:"$GAME.tmp" -debug $SHARED
  mv "$GAME.tmp" "$GAME"
}

build_host() {
  odin build src/host -out:"$HOST" -debug $SHARED
}

case "${1:-debug}" in
  release)
    # No hot reload in a release build: one binary, raylib static, nothing to
    # load at runtime and nothing to go missing on someone else's machine.
    odin build src -out:"$HOST" -o:speed
    ;;
  game)
    build_game
    echo "  $GAME rebuilt -- a running host will pick it up"
    ;;
  watch)
    command -v inotifywait >/dev/null || {
      echo "watch needs inotify-tools (pacman -S inotify-tools)" >&2; exit 1; }
    build_game
    echo "  watching src/ -- rebuilding $GAME on change, Ctrl-C to stop"
    while inotifywait -qq -r -e close_write,move,create --include '\.odin$' src; do
      # Saving mid-edit is normal, so a failed build must not kill the watcher
      # or the running game -- it just prints and waits for the next save.
      if build_game; then
        printf '  \033[32mreloaded\033[0m  %s\n' "$(date +%H:%M:%S)"
      else
        printf '  \033[31mbuild failed\033[0m  %s -- host keeps running\n' "$(date +%H:%M:%S)"
      fi
    done
    ;;
  run)
    build_game
    build_host
    exec "$HOST"
    ;;
  *)
    build_game
    build_host
    ;;
esac
