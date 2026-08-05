#!/usr/bin/env bash
# Usage: ./build.sh [run|release]
set -euo pipefail
cd "$(dirname "$0")"

OUT=bin/bare_metal
mkdir -p bin

case "${1:-debug}" in
  release)
    odin build src -out:"$OUT" -o:speed
    ;;
  run)
    odin build src -out:"$OUT" -debug
    exec "$OUT"
    ;;
  *)
    odin build src -out:"$OUT" -debug
    ;;
esac
