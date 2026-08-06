---
name: local-generation-pipeline
description: Local asset generation for BARE METAL and similar projects — start locally hosted generators from ~/MODELS/, generate outputs, stage them safely, and port approved assets into art_src/ so the asset pipeline can build them. Use when working with Hunyuan3D-2 or any other self-hosted model.
---

# Local generation pipeline

Read `asset-pipeline` first.

## What this skill is for

Use this when the asset starts in a locally hosted model under `~/MODELS/` and needs to make the trip into the repo as a real asset. This covers the full handoff:

1. Start the local generator.
2. Generate candidate outputs.
3. Review and select the approved result.
4. Port the approved asset into `art_src/`.
5. Rebuild the generated asset outputs.

Keep model runtimes and checkpoints in `~/MODELS/`. Keep repo assets in `art_src/` and generated outputs in `assets/`.

## Operating rule

Never hand-edit `assets/` or `src/assets/catalog.odin`. Those are generated. The model produces source material or staging output; the pipeline turns that into ship-ready assets.

## Startup

Use the launcher that belongs to the model in `~/MODELS/`.

- If the model directory has its own README, follow that first.
- If there is a repo-local wrapper script or compose file, use that instead of inventing a new launcher.
- Keep startup commands outside the game repo unless the model itself is vendored here.

Examples of things you may be starting:

- a local 3D generator like Hunyuan3D-2
- a text-to-image or image-to-image model used for concept art
- a local conversion service that turns generated output into a portable format

## Generate

Generate into a staging location, not directly into `assets/`.

Good staging locations:

- `~/MODELS/_runs/<model>/...`
- `.asset_cache/<model>/...`
- a temp working directory outside the repo

The staging output is disposable until it is reviewed and ported.

## Port in

After approval, move the asset into the right authored source folder:

- meshes, rigs, and animations -> `art_src/models/...`
- source textures -> `art_src/textures/...`
- concept art or reference boards -> `art_src/concept/...`
- cutscene source frames -> `art_src/concept/...` or `art_src/cutscenes/...` depending on whether they are still being painted or already in shot-list form
- audio source -> `art_src/audio/...`

Use the existing naming contract. The filename is the identifier all the way through the build.

## Finish the handoff

After porting the source asset:

```bash
tools/asset_build.sh <stage>
tools/asset_build.sh catalog
```

Pick the narrowest stage that covers the new asset, then rebuild the catalog if the asset surface changed.

## What to watch for

- If the model emits a file type the pipeline does not support yet, stop and route it through the existing conversion tools instead of copying it into `assets/`.
- If the generated asset needs manual cleanup, treat the cleanup as a source-file task in `art_src/`, not a runtime-file task in `assets/`.
- If a local model has a stable startup or export command that gets reused, record it in the vault so the next run does not rediscover it.

## Hunyuan3D-2 note

Hunyuan3D-2 lives in `~/MODELS/` and should be treated as a local generator, not a repo dependency. Use it to produce candidate 3D outputs, then normalize and port the approved result through the model pipeline before rebuilding assets.
