# HD WORLD: who owns which file

Thirteen art tracks redraw the world at native resolution in parallel, each in its own
worktree, never talking to each other. This page says which files each one may change so
that every track finishes by ADDING files or editing files it owns, never a file another
track owns. Track T1a owns this page, the rules file next to it and the checker.

- Machine-readable rules: [`owners.tsv`](owners.tsv) (first match wins; read by the checker).
- Checker: `game/tools/hd/check_owners.sh <track> [base]` prints every file changed since the
  branch left `base` (default `hd-tracks-base`) that the track does not own, with the
  functions or lines that belong to someone else, and exits 1 if there is any.
  `--list` prints the owner of every file (the table at the end of this page);
  `--verify` fails if a file has no owner. Needs git and python3.
- The table at the end is generated: `game/tools/hd/check_owners.sh --list` (regenerate it
  when files are added).

## Owners

| Owner | Scope |
|---|---|
| **T1a** | kit `scripts/hd/{hd_style,hd_draw,hd_tex,hd_palette}.gd` (backward-compatible additions only), `tools/hd/**` except files named for another track, `level_tiles_hd.gd`, `level_chunk.gd`, drawing code of `cover.gd`, `main.gd` `_start_hd_shots` (the `--hdshots` branch), the T1 seam calls in `level.gd`, tilesets training / trim / prism_gecko / gravity_albatross (painter, tile palette, HD and 1x atlas), `art/hd/props/**`, `tools/bake_tiles.gd`, `tests/hd_kit_test.gd`, `tests/hd_template_test.gd`, `tests/hd_t1a_test.gd`, `docs/HD_WORLD.md`, `docs/hd/**` except other tracks' `docs/hd/tracks/<track>*` |
| **T1b** | tilesets solar_fennec, cryo_narwhal, ice: their painter, tile palette, atlases, capture set, test, track doc |
| **T1c** | tilesets terra_pangolin, pulse_cicada, final_eden_core: the same files for them |
| **T2** | `level_devices_hd.gd`, the T2 seam calls in `level.gd`, drawing code of `scripts/level/{gate,laser,mover,switch,checkpoint,goal,pickup,crumble_block,blink_platform,breakable,electric_floor,damage_zone,one_way,drop}.gd`, `palettes/devices_t2.gd`, `art/hd/devices/**`, `art/devices/**`, `tools/bake_devices.gd` |
| **T3** | drawing code of `scripts/combat/{player_shot,weapon_shot,shockwave}.gd`, `scripts/fx/{hd_fx,fx_overlay,hit_spark,explosion,afterimage,sprite_fx,armor_fx}.gd`, `art/fx/**`, `art/hd/fx/**`, `tools/bake_fx.gd`, `palettes/fx_t3.gd`, the two `_fx_overlay` call lines of `sprite_visual.gd` |
| **T4a** | drawing code of `scripts/enemies/{walker,turret,ceiling_turret,flyer,fragment_lambda}.gd`, the drawing helpers of `enemy.gd`, drawing code of `scripts/combat/{enemy_shot,prism_orb}.gd`, `scripts/fx/pixel_shade.gdshader`, `palettes/enemies_t4.gd`, `art/hd/enemies/**`, `art/portraits/fragment.png` |
| **T4b** | drawing code of `prism_gecko.gd`, `gravity_albatross.gd`; `palettes/bosses_t4b.gd`; `art/hd/bosses/{prism_gecko,gravity_albatross}/**`; their portraits |
| **T4c** | the same for `solar_fennec.gd`, `cryo_narwhal.gd` (`palettes/bosses_t4c.gd`) |
| **T5** | the same for `terra_pangolin.gd`, `pulse_cicada.gd` (`palettes/bosses_t5.gd`), and the drawing code and HD hooks of `boss_base.gd` (only T5 edits that file) |
| **T5b** | drawing code of `arca.gd`, `palettes/bosses_t5b.gd`, `art/hd/bosses/arca/**`, `art/portraits/final_eden_core.png` |
| **T6** | `scripts/ui/**` (portrait display: `scripts/ui/portrait.gd`), `scripts/level/backdrops/title.gd`, `art/hd/ui/**`, `palettes/ui_t6.gd` |
| **T7a** | `scripts/level/{backdrop,backdrop_set}.gd`, `scripts/level/backdrops/{batch,painter,theme_base,depth_props,training,prism_gecko,gravity_albatross,solar_fennec}.gd`, `palettes/backdrops_t7.gd`, `tests/backdrop_test.gd`, `art/hd/backdrops/<those stages>/**` |
| **T7b** | `scripts/level/backdrops/{cryo_narwhal,terra_pangolin,pulse_cicada,final_eden_core}.gd`, `palettes/backdrops_t7b.gd`, `art/hd/backdrops/<those stages>/**` |
| **FROZEN** | no track edits it: the logic of every enemy and boss script and of the enemy shots, the 1x drawing bodies `_draw_*_1x` of `level.gd`, `scripts/fx/pixel_art.gd`, the gameplay tests (`run_tests`, `combat_feel_test`, `armor_combos`, `audio_test`, `boss_*_test`) |
| **LEVEL EFFORT** | the level-building effort: `levels/**`, `tools/levels/**`, `tools/{validate_levels.gd,level_metrics.json,level_lint.gd}`, the level tests and fixtures, and the logic of `scripts/level/*.gd` and `player.gd` (frozen for every art track) |
| **CHARACTER EFFORT** | the character effort: `art/characters/**`, `tools/sprites/**`, `tools/{export_rigs,build_figures,bake_characters,preview_kit}.gd`, `scripts/enemies/eclipse.gd`, `art/portraits/eclipse.png`, `scripts/player/{sprite_visual,preview_puppet}.gd` (except T3's two lines), `sprite_flash.gdshader`, `tests/{rig_quality_test,eclipse_rig_test}.gd` |
| **SHARED-LOGIC** | code no art track draws in: audio, core, autoload, armor, story, debug, `main.gd` (but `_start_hd_shots`), the logic of the player's shots, `echo_attack.gd`, `saber_attack.gd`, `balance_report.gd`, `docs/balance.md`, game root files |

Decisions this page adds to the track list (not spelled out there): `art/tiles/<id>.png`
(1x tilesets) go with the tileset's track and `tools/bake_tiles.gd` with T1a;
`tools/level_lint.gd` is level effort; `tools/{bake_characters,preview_kit}.gd` are
character effort; `art/hd/backdrops/<stage>/**` is reserved for the stage's backdrop
track; `art/hd/**` not named here is T1a's; the logic of the enemy shots is FROZEN, the
logic of the player's shots SHARED-LOGIC.

### Rules

1. **First match wins.** For a path, `owners.tsv` rows are tried top to bottom. A whole-file
   row gives the file one owner. A shared file has rows that each own named declarations
   (functions, vars, consts, inner-class functions such as `Icicle._draw`) and ends with a
   whole-file row for the rest, so nothing is unassigned and nothing is owned twice. Blank
   lines and `##` doc comments count with the function below them.
2. **Shared files: name new drawing code so it is yours.** In a file you own per function,
   new functions must be named `_draw*`, `_paint*`, `paint_*`, `prewarm_*` or contain
   `_hd` / start with `hd_` (e.g. `_draw_hd`, `_paint_wing`, `hd_look`,
   `prewarm_entries`); HD consts are `Hd*` (`const HdDraw =
   preload(...)`) and HD vars contain `_hd` (`var _hd_art`). Anything else you touch in a
   shared file is someone else's and the checker lists it.
3. **Logic is frozen.** Collision shapes, hitboxes, timings, spawn points, damage, AI,
   camera: never. If a drawing change seems to need a logic edit (a new node in `_ready`),
   make the HD art lazily from the drawing code instead (`boss_base.hd_art()`,
   `HdDraw.actor_art()` the first time `_draw_hd` runs).
4. **`tests/run_tests.gd` exception** (row marked `!`): a track may change a check that
   asserts the 1x drawing or texture size of an element it converted; name each such check
   in the commit message. `check_owners.sh` still reports it; `--allow-exceptions` turns it
   into a warning once the commit names it.
5. Files outside `game/` belong to no art track.

## File-name conventions (add files, do not register them)

| What | File | Owner |
|---|---|---|
| Capture set | `tools/hd/shots/<track>.gd` (e.g. `t4b.gd`) | the track |
| Baked art module | `tools/hd/bakes/<track>.gd` | the track |
| Tileset painter | `tools/hd/tilesets/<id>.gd` (`extends "res://tools/hd/tilesets/tileset_painter.gd"`) | the tileset's track |
| Tile palette | `scripts/hd/palettes/tiles_<id>.gd` (`const P := {"<id>": {...}}`) | the tileset's track |
| Tileset atlas | `art/hd/tiles/<id>.png` (baked; its existence makes the stage HD) | the tileset's track |
| Track palette | `scripts/hd/palettes/{devices_t2,fx_t3,enemies_t4,bosses_t4b,bosses_t4c,bosses_t5,bosses_t5b,ui_t6,backdrops_t7,backdrops_t7b}.gd` | the track in the name (`enemies_t4` = T4a, `backdrops_t7` = T7a) |
| HD art | `art/hd/{props,devices,fx,enemies,ui}/**`, `art/hd/bosses/<boss>/**`, `art/hd/backdrops/<stage>/**` | T1a, T2, T3, T4a, T6, the boss's track, the backdrop's track |
| Portrait | `art/portraits/<id>.png` | the boss's track (below) |
| Test | `tests/hd_<track>_test.gd` (from `tests/hd_template_test.gd`) | the track |
| Track doc | `docs/hd/tracks/<track>.md` (from `docs/hd/tracks/TEMPLATE.md`), images in `docs/hd/tracks/<track>/` | the track |

Track ids in file names are lower case: `t1a t1b t1c t2 t3 t4a t4b t4c t5 t5b t6 t7a t7b`.

## Seams

### level.gd (no track edits it)

Every drawing role of `scripts/level/level.gd` is a one-line function that calls a seam on
every stage, HD or not; the seam draws HD or calls back the role's 1x body
`_draw_<role>_1x` (FROZEN), which is exactly the code that drew it before. `_build` calls
`_hd_tiles.setup(theme)` (decides `_hd`, picks the HD tileset, trim and ice atlases) and
`_hd_dev.setup(theme)`. `_hd_tiles` / `_hd_dev` exist from construction.

| level.gd role | Seam (owner) | Today |
|---|---|---|
| `_draw_tile` | `level_tiles_hd.draw_tile` (T1a) | HD tiles when the texture is an HD atlas |
| `_draw_ice` | `draw_ice` | 1x (`draw_tile` goes HD once `art/hd/tiles/ice.png` exists) |
| `_draw_fake` | `draw_fake` | 1x |
| `_draw_catwalk` | `draw_catwalk` | HD on HD stages |
| `_draw_pane` | `draw_pane` | HD glass on HD stages, else 1x (`pane_look()`) |
| `draw_cover` | `draw_cover` | 1x |
| `draw_back` | `draw_back` | HD back layer on HD stages |
| `_draw_window_frame` | `draw_window` | HD on HD stages |
| `_draw_prop` | `draw_prop` | HD on HD stages |
| `_draw_void` | `draw_void` | HD vacuum void on HD stages (`void_style()`) |
| `_draw_spikes` | `level_devices_hd.draw_spikes` (T2) | HD on HD stages |
| `_draw_gate` | `draw_gate` | 1x |
| `_draw_mirror` | `draw_mirror` | 1x |
| `_draw_water` | `draw_water` | 1x |
| `_draw_submerged` (cells inside water) | `draw_submerged` | 1x |
| `_draw_lowg` (`z`) | `draw_lowg` | 1x |
| `_draw_lift` (`|`) | `draw_lift` | 1x |
| `_draw_electric_edge` (`e` top strip) | `draw_electric_edge` | 1x |
| `_draw_arena_door` (boss doors, on the level node) | `draw_arena_door` | 1x |

### Tilesets

`tools/hd/tilesets/tileset_painter.gd` (T1a) holds the atlas layout (16 x 6 cells: 64
tiles, `MACROS` row, back-wall cells), the bake loop and the shared helpers (`_tile`,
`_cap`, `_rivet`, `_back_cell`, `_macros`). A tileset is one file
`tools/hd/tilesets/<id>.gd` that extends it and overrides `_pattern(r, variant)` (its
material) and, if it wants, `_macro_piece` / `_macro_base`, `_back_cell`, `_cap`
(`training.gd` panels with macro pieces; `trim.gd` extends training with girders). It
paints with `HdPalette.get_palette(<id>)`, i.e. `scripts/hd/palettes/tiles_<id>.gd`.

    godot --headless --path game -s res://tools/hd/bake_world.gd [-- <id or track> ...]
    godot --headless --path game --import

`bake_world.gd` bakes every tileset it finds to `art/hd/tiles/<id>.png` and runs every
`tools/hd/bakes/<track>.gd` (`func bake(only) -> Dictionary` of res path to Image, saved
with `Atlas.save`; T1a's catwalk, T2's spikes). `--only=tiles,spikes,catwalk` still works.
A stage is HD as soon as `art/hd/tiles/<id>.png` exists (`HdPalette.is_hd`): a tileset
track turns its stages on by adding its painter, palette and baked atlas.

### Palettes

`HdPalette` discovers every `scripts/hd/palettes/*.gd` with a `const P` (no list):
`get_palette(theme)` merges the `tiles_*.gd` tables, `for_track(name, theme)` /
`pick(P, theme)` read a track's table, `tables()`, `themes()`, `hd_stages()`. Every
track's file exists (empty stubs), so lookups never fail. `tests/hd_kit_test.gd` checks
every discovered table against the reserved hues.

### Captures

`tools/hd/hd_shots.gd` (T1a) is plumbing: arguments, set discovery, `frames`, `shot`,
`grab` (paused), `crop`, `view_px`, `place`, `start_showcase`, `boss_room(stage)`,
`save_portrait(id, node)`, the perf stress driver. A set is a file
`tools/hd/shots/<set>.gd` with `func run(hs)` and optional `const IN_ALL` / `const ORDER`.
Foundation sets: `open`, `showcase`, `scroll` (in `all`), `stages`, `screens` (proof),
`portraits` (example portrait bake).

    godot --fixed-fps 60 --path game -- --hdshots=/abs/out --view=2940x1846 --hd-set=all,stages,screens

### Enemies and bosses

Every enemy and boss draws in its own script, so a track adds
`if <hd flag>: _draw_hd(); return` (or `if _boss_draw_hd(white): return`, see below) at the
top of the script's own `_draw` / `_boss_draw` and its painters next to it.

- `scripts/enemies/enemy.gd` (T4a for drawing, logic FROZEN) has no `_draw`; its drawing
  helpers are `_draw_frozen_on(ci)` and `_draw_frozen()` (the Freeze Lance tint). Hit
  flash, stun spark (`_struck` -> `hit_spark.gd`, T3) and death burst (`_die` ->
  `explosion.gd`, T3) are effects, drawn by T3's files. Subclasses override
  `_draw_frozen_on` in their own file when they want another frozen look.
- `scripts/enemies/boss_base.gd` (T5 only) drawing: `_draw` (reduced-flash dim through
  `self_modulate`, the `white` flash flag), `_boss_draw(white)` (1x look, overridden by
  each boss), and the HD hooks added here:
  - `_boss_draw_hd(white) -> bool`: override in the boss's own script; return true when it
    drew (then `_boss_draw` is skipped);
  - `hd_art(painter) -> Node2D`: the boss's HD art node, made on first call with
    `HdDraw.actor_art` (outside the Actors group shader), freed with the boss;
  - `hd_redraw()`: redraws it with the boss's visibility, modulate and flash dim.
  The health bar is the HUD's (T6). The death sequence (`_start_death`,
  `_process_death`) and `fx()` spawn T3's explosions: no drawing in boss_base to change.
- `prism_gecko.gd` extends `CharacterBody2D` (not boss_base) and draws in its own `_draw`:
  T4b adds the hd line there.
- Boss shots defined as inner classes (`Icicle`, `Shard`, `IcePillar`, `Chunk`,
  `ShardShot`, `Beam`, `Field`, `Drone`, `PanelShard`, `BeatHazard`, `ArenaDecor`) are in
  the boss's file; their `_draw*` and `hd_look` belong to the boss's track.
- **Enemy-shot look hook** (`scripts/combat/enemy_shot.gd`, T4a): `hd_look() -> String`
  names the HD painter a shot uses ("pellet" for the plain shot, "" = keep its own 1x
  `_draw`). `_ready` turns HD on when it is not "", and `_draw` calls `_draw_hd`, which
  paints by that name. **`prism_orb.gd` (T4a)** — the Prism Gecko's orb, fired by
  `boss_base.shoot_orb` and `prism_gecko.gd` — overrides `hd_look()` (returns "" today)
  and starts its `_draw` with `if _hd: _draw_hd(); return`, so T4a gives the orb the
  enemy-shot style by editing only its own two files; T4b never edits them. A boss track
  that wants one of its inner shot classes in the enemy-shot style overrides `hd_look()`
  in that class (its own file).

### HD portraits

- **File** `art/portraits/<id>.png`, owned by the boss's track: prism_gecko and
  gravity_albatross T4b, solar_fennec and cryo_narwhal T4c, terra_pangolin and
  pulse_cicada T5, final_eden_core (ARCA) T5b, fragment T4a, eclipse character effort.
- **Pixel size** 1280 x 896: the portrait is 80 x 56 *portrait units* (the window of
  today's 80 x 56 px portraits) at 16 px per unit. Stage select and gallery show it in a
  160 x 112 world-unit panel (1226 x 858 device px at the native 7.66 px per unit), the
  cut-in at 80 x 56 units (613 x 429 px): 1280 x 896 covers both at 1:1 or better.
- **Framing** as today's portraits (`scripts/debug/autoshot.gd --portraits`): the boss's
  origin 40 units from the left and 32 from the top, at world scale (1 world unit = 1
  portrait unit), mirrored so the boss faces right.
- **Opaque** (alpha 1 everywhere): the boss over its own room as the capture renders it,
  on black where nothing is drawn. HUD, player and cut-in are hidden.
- **Bake** from the boss track's own capture set, after its HD painter is in:
  `await hs.boss_room("<stage>")` then `await hs.save_portrait("<id>", hs.main.boss)`;
  run with `--view=2940x1846 --hd-set=<track> --hd-write-portraits` (writes
  `art/portraits/<id>.png` with a mipmapped `.import` through `Atlas.save`; without the
  flag only `<out>/portraits/<id>.png`), then `godot --headless --path game --import`.
  `tools/hd/shots/portraits.gd` is a working example.
- **Display** (T6): `scripts/ui/portrait.gd` lays every portrait out in portrait units,
  so the cut-in, stage select, gallery and the HUD boss emblem (`BOSS_CROP` in portrait
  units) need no edit for a bigger portrait; an 80 x 56 portrait is drawn exactly as
  before (same texture, same rects), a denser one through a mipmapped linear
  CanvasTexture.
- **Memory**: about 6 MB of VRAM each with mipmaps; the stage select and gallery keep
  the ones they have shown (T6 may drop them on leaving the screen).

### Tests

`tests/hd_template_test.gd` (T1a) is the template: copy it to
`tests/hd_<track>_test.gd`, keep the harness (`_check`, the
`"<name>: N passed, M failed"` line, exit code), replace the example checks. It runs as
it is (4 checks). `tests/hd_kit_test.gd` finds palettes and atlases by discovery, so a
track's new palette file and baked atlases are checked without editing it.

### Track docs

`docs/hd/tracks/TEMPLATE.md`: converted elements, decisions, numbers, 100 % crops,
checks. Copy to `docs/hd/tracks/<track>.md`.

## Every file

Generated by `game/tools/hd/check_owners.sh --list` (paths relative to `game/`; `.uid` and
`.import` files follow the file they belong to).

