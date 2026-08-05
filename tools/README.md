# tools/ — the asset pipeline

`art_src/` is authored → `assets/` is generated → `src/assets/catalog.odin` is
derived. Full conventions: `../art_src/README.md`. Per-discipline guidance:
`../.claude/skills/*/SKILL.md`.

| Command | Does |
|---|---|
| `tools/asset_build.sh` | everything, incrementally |
| `tools/asset_build.sh doctor` | what's installed and what's missing |
| `tools/asset_build.sh models textures fonts audio vo cutscenes catalog` | pick stages |
| `tools/asset_build.sh --force <stage>` | ignore mtimes |
| `tools/asset_build.sh --final vo` | ElevenLabs instead of scratch TTS (costs credits) |
| `tools/new_concept.sh <zone\|character\|prop\|ui\|vfx> <subject>` | open a concept bay + brief |
| `tools/promote_concept.sh <img> [--texture <path>]` | approve a frame, optionally ship it |
| `tools/audio.sh <music\|vo\|sfx> <file>` | one file through the audio path |
| `python3 tools/textures.py --orm ao.png rough.png metal.png --out x_orm.png` | pack ORM |
| `python3 tools/gen_catalog.py --check` | fail if the catalog is stale (CI) |

Requires: `blender ffmpeg ffprobe magick python3`, plus the local Kokoro venv for
scratch VO and `$ELEVENLABS_API_KEY` for final VO. No Python packages beyond the
standard library — everything runs through Blender's own interpreter or the CLI
tools.

## Adding a stage

Stages are independent, mtime-gated blocks in `asset_build.sh`, ordered so that
whatever reads durations or scans outputs runs last. A new asset *kind* needs one
entry in `GROUPS` in `gen_catalog.py` and one block here. Nothing else in the
codebase knows about file types.
