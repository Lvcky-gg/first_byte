---
name: model-pipeline
description: 3D models and animation for BARE METAL — Blender authoring rules, rigging and animation-clip conventions, glTF export, triangle/bone/texture budgets, PBR texture packing, and how a mesh reaches Odin. Use when creating, exporting, debugging or budgeting any 3D asset, rig, or animation clip.
---

# Models and animation

Read `asset-pipeline` first.

## Where things live

```
art_src/models/characters/  chr_*.blend   (enemies: put them in an enemies/ subfolder)
art_src/models/environment/ env_*.blend
art_src/models/props/       prp_*.blend
art_src/models/weapons/     wpn_*.blend
art_src/textures/           source maps ->  assets/textures/*.png
```

One `.blend` per subject. The filename is the identifier all the way to Odin.

## Blender rules (the exporter assumes these)

- **1 unit = 1 metre.** Player ≈ 1.8 m. Apply all transforms (Ctrl+A) before
  export — an unapplied scale becomes a wrong collision capsule.
- **Z-up in Blender.** The exporter converts to Y-up; don't pre-rotate.
- **-Y is forward.** Character faces −Y so the glTF forward is +Z.
- Origin at the feet, centred, for anything that stands on ground.
- Hidden objects are excluded (`use_visible`) — hidden means work-in-progress.
- Modifiers are baked (`export_apply`), and the budget check evaluates them, so
  a subdivision surface cannot sneak past.
- Cameras and lights are never exported. Those are engine-side.

## Rigging

- **≤ 64 bones.** A design needing every cable individually animated needs a
  different design, not more bones.
- Deform bones only in the export; control/IK bones are fine, they get sampled
  out (`export_force_sampling`).
- One armature per character.
- Attachment points (weapon hand, hit-VFX sockets) are **named bones**, e.g.
  `sk_weapon_r`, `sk_fx_chest`. Gameplay attaches by name; renaming one silently
  detaches a weapon at runtime.

## Animation clips

Each Blender **action** exports as a named glTF animation. Name them
`<state>` or `<state>_<variant>`, lowercase: `idle`, `run`, `roll`,
`attack_light_1`, `attack_heavy`, `stagger`, `death`.

Frame data is authored in engine, not in Blender: startup / active / recovery,
hitbox windows and i-frames are tunable at runtime (slice card C1). What Blender
owns is the *motion*; what the engine owns is *when it hurts*. Keep clips at a
constant frame rate and don't rely on Blender's scene FPS matching the game's.

Root motion vs in-place is still undecided for the slice — soulslike lunges
usually want root motion. Whichever is chosen, keep it consistent across every
clip of a character or blending breaks.

## Export

Normally just run the build:

```bash
tools/asset_build.sh models          # every stale .blend
tools/asset_build.sh --force models  # all of them
```

One file directly:

```bash
blender -b art_src/models/characters/chr_grafted_cantor.blend \
        -P tools/export_gltf.py -- --out assets/models/chr_grafted_cantor.glb
```

The exporter prints `tris / max texture / bones / actions` and **exits 1 on a
budget violation**. If it fails, decimate or re-categorise — do not raise the
budget without a reason recorded in the vault.

## Textures

```bash
python3 tools/textures.py art_src/textures/chr_cantor_albedo.png
python3 tools/textures.py --orm ao.png rough.png metal.png --out chr_cantor_orm.png
```

ORM packs occlusion→R, roughness→G, metallic→B: one sampler instead of three.
Files ending `_ao` / `_rough` / `_metal` are skipped by the build — they are
ORM *inputs*, they never ship on their own.

Environment kit pieces share a **trim sheet**: one texture per environment set,
not one per piece. That single decision is what makes a solo-built 3D world
feasible at all.

## Loading in Odin

```odin
path := assets.Model_Path[.Chr_Grafted_Cantor]
```

Resolve it through the same launch-location search `src/assets/assets.odin` uses
(the binary may run from `bin/` or the project root). raylib's `LoadModel` /
`LoadModelAnimations` read `.glb` via cgltf.

## Two things worth knowing before you scale up

- Per DDI-DR-009 the character controller is **hand-rolled and kinematic** —
  collision geometry is your job to keep clean. Prefer simple, closed,
  non-self-intersecting collision meshes; the visual mesh is not the collider.
- Content cost is the dominant line for a solo 3D soulslike (~3× the 2D
  equivalent, accepted in ADR-001). The slice deliberately carries **one boss and
  ~2 trash enemies**. If asked to model a third enemy for the slice, say so.
