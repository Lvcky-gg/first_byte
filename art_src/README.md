# art_src — authoring sources

Nothing in here is loaded by the game. This is where humans and agents *work*;
`../assets/` is where the build *lands*. The one-way rule:

    art_src/  --(tools/asset_build.sh)-->  assets/  --(tools/gen_catalog.py)-->  src/assets/catalog.odin

Never hand-edit anything under `assets/`. It is generated and will be overwritten.

## Layout

| Path | Holds | Becomes |
|---|---|---|
| `concept/` | concept art, prompts, refs, mood boards | nothing (reference only) |
| `models/` | `.blend` files — one per subject | `assets/models/*.glb` |
| `textures/` | high-res source maps, `.kra`/`.xcf` | `assets/textures/*.png` |
| `fonts/` | `.ttf`/`.otf` + their licences | `assets/fonts/*.ttf` (copied) |
| `audio/vo/scripts/` | VO line scripts (`.tsv`) | `assets/audio/vo/*.ogg` |
| `audio/vo/` | rendered/recorded takes | ″ |
| `audio/music/` | stems, project files, renders | `assets/audio/music/*.ogg` |
| `audio/sfx/` | raw recordings and renders | `assets/audio/sfx/*.wav` |
| `cutscenes/` | shot lists (`.tsv`), storyboards | `assets/cutscenes/*.json` |

## Naming — one convention everywhere

`<category>_<subject>[_<variant>][_<NN>]`, `snake_case`, ASCII only.

| Prefix | For | Example |
|---|---|---|
| `chr_` | characters, enemies, bosses | `chr_grafted_cantor` |
| `env_` | environment / modular kit pieces | `env_cathedral_pillar_a` |
| `prp_` | props | `prp_anvil_cold` |
| `wpn_` | weapons | `wpn_forge_hammer` |
| `vfx_` | particle textures, flipbooks | `vfx_ember_spark` |
| `ui_` | HUD, menus, icons | `ui_flask_charge` |
| `vo_` | voice lines | `vo_cantor_phase2_01` |
| `mus_` | music | `mus_cathedral_explore` |
| `sfx_` | sound effects | `sfx_sword_swing_heavy_03` |
| `cut_` | cutscenes | `cut_prologue` |
| `fnt_` | fonts, named by role not by typeface | `fnt_body`, `fnt_display` |

Zone slugs (must match `src/states/levels.odin`): `bridge`, `cathedral`, `wilds`,
`forge_heart`, `silent_catch`, `leak`, `well`, `first_byte`.

The filename is the identifier. `chr_grafted_cantor.blend` exports to
`chr_grafted_cantor.glb` and reaches Odin as `assets.Model_Id.Chr_Grafted_Cantor`.
Rename the source, and the compile breaks at every use site — which is the point.

## Budgets (checked by the build, not aspirational)

| Asset | Tris | Textures | Bones |
|---|---|---|---|
| Boss | ≤ 40k | 2048 | ≤ 64 |
| Player | ≤ 35k | 2048 | ≤ 64 |
| Trash enemy | ≤ 15k | 1024 | ≤ 64 |
| Weapon | ≤ 6k | 1024 | — |
| Prop | ≤ 5k | 1024 | — |
| Kit piece | ≤ 3k | 1024 (trim sheet) | — |

Audio: 48 kHz everywhere. Music `.ogg` stereo (streamed), VO `.ogg` mono,
SFX `.wav` 16-bit mono (loaded whole, low latency).

## Big files and git

`art_src/` is **not committed** by default — see `../.gitignore`. `.blend` files,
layered art and audio stems are large and churn every save; they belong in a
backup/sync target, not in the game's history. `assets/` *is* committed: it is
small, generated, and the build needs it.

If you later want art_src in-repo, install `git-lfs` and un-ignore it — the
`.gitattributes` LFS patterns are already written.
