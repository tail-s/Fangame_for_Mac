# HD WORLD — the contract for the native-resolution world

Target: MacBook Air 13" fullscreen, 2940x1846 device pixels showing 384x241 world
units (**7.66 px per world unit**). Everything below is in **world units (wu)** unless it
says px or texels. The exemplar is the training stage: tileset, spikes, catwalk,
glass, void, night-city backdrop, buster shots (tap / mid / full), muzzle flash,
charge aura, hit spark, explosions, HP / energy pickups, walker, turret, HUD gauges
and weapon emblem. Crops in `docs/hd/` are 100% device pixels unless noted.

Gameplay is frozen: no change to collision, hitboxes, timings, spawns, damage, camera
or map format. HD work is drawing code and art only.

## 1. Study: what draws what (before this track)

| Element | Where | Technique | Density | 1x assumption HD breaks |
|---|---|---|---|---|
| Tiles (wall, trim, back wall, variants, masks) | `level/level.gd` `_draw_tile`, art `art/tiles/*.png` from `tools/bake_tiles.gd` | 16-px atlas, `draw_texture_rect_region` | 1 texel/wu | `Rect2(m*16, v*16, 16, 16)` source rects; nearest filter; no padding |
| Spikes (4 orientations), one-way, panes, void, cover | `level.gd` `_draw_spikes/_draw_catwalk/_draw_pane/_draw_void`, `cover.gd` | `draw_rect` stacks in whole units | 1 px/wu blocks | 1-unit rects, integer offsets |
| Props (lamps, pipes, windows, columns) | `level.gd` back-layer `;B|` | `draw_rect` | 1 px/wu | whole-unit rects |
| Backdrops (9 themes + title) | `level/backdrops/*.gd`, `backdrop.gd`, `depth_props.gd` | `Batch` triangle arrays, one draw per painter | vector | `roundf` positions, 1-unit windows/lines |
| Player / partner sprites | `player/sprite_visual.gd`, `art/characters` | atlas sprites | 2–3 texels/wu, mipmaps off | shimmer when minified (T9) |
| Player shots | `combat/player_shot.gd` | `PixelArt` polygons in whole units | 1 px/wu | `PixelArt` snaps to the unit grid |
| Weapon / enemy shots | `combat/weapon_shot.gd`, `enemy_shot.gd`, `prism_orb.gd`, `shockwave.gd` | `draw_*` + `PixelArt` | 1 px/wu | same |
| Muzzle, charge, dust, smoke strips | `fx/sprite_fx.gd`, `fx/armor_fx.gd`, `art/fx/*.png` | sprite strips | 1 texel/wu | nearest strips |
| Hit spark, explosion, afterimage | `fx/hit_spark.gd`, `fx/explosion.gd`, `fx/afterimage.gd` | `draw_rect` / `PixelArt` | 1 px/wu | whole units |
| Enemies, bosses | `enemies/*.gd` inside the level `Actors` CanvasGroup | flat vector, inked + bevelled by `fx/pixel_shade.gdshader` | vector, but shaded per screen px | the group shader's outline/bevel is the "style" |
| Devices (gate, laser, mover, switch, checkpoint, goal, capsules, crumble, blink) | `level/*.gd` | `draw_rect` | 1 px/wu | whole units |
| Drops | `level/drop.gd` | `draw_rect` | 1 px/wu | whole units |
| HUD | `ui/hud.gd` `_draw_gauges` + parts | `draw_rect` + `PixelArt.tag` letters | 1 px/wu | 1-unit bevels, 3x5 pixel font |
| Menus, cut-in, portraits, title | `ui/*.gd`, `art/portraits` | mixed | mixed | out of scope here (T6) |

Engine facts that matter: gl_compatibility, stretch `canvas_items` + expand,
`default_texture_filter = nearest`, `snap_2d_transforms_to_pixel = on`, physics
interpolation on. Canvas is drawn at device resolution, so vector drawing is already
native; only textures need density.

## 2. Style rules (numbers)

All constants live in `scripts/hd/hd_style.gd` (`HdStyle`). Use them, do not copy values.

- **Outline**: `INK #0a1326`, `OUTLINE 0.5 wu` (≈4 px) around every solid silhouette;
  inner detail lines `DETAIL 0.25`; hairlines `HAIR 0.125` (≈1 px, the minimum).
- **Tones**: 2–3 flat tones per material + one crisp highlight. Light from the upper
  left (`LIGHT (-0.6,-0.8)`): `SHADOW 0.28` darken, `LIGHTEN 0.22`, `HIGHLIGHT 0.6`.
- **Bevel** `0.75`, **cap** (walkable top) `2.0` with a light rim, **corner** radius `1.0`
  where two exposed sides meet.
- **Glow strengths** (alpha of an additive halo): ambient `0.25`, active device `0.45`,
  player shot `0.7`, burst `0.9`; halo radius ≈ `HALO_SCALE 2.6` × the core radius.
- **Ramps** `[deep, mid, light, core]`: `AMBER` (tap / energy-family player shots),
  `CYAN` (mid charge, player tech), `ENEMY` (magenta-red: anything that hurts the player),
  `HEAL`, `ENERGY`, `FIRE` (6 steps, explosions), `STEEL` (5), `BLADE`, `HOT` (spike tips).
- **Readability order** (brightest/most saturated first): player shots and enemy
  shots > hazards (red-hot tips) > pickups > enemies > walkable caps > solid walls >
  back wall > backdrop. Backdrop stays darker and lower-contrast than any tile, no
  bright horizontal lines (they read as floors).
- **Enemy colour rule**: anything that damages the player carries `ENEMY` or `HOT`;
  player-owned energy never uses red.

## 3. Palettes

`scripts/hd/hd_palette.gd` (`HdPalette.P`) holds one dictionary per tileset —
`training, trim, prism_gecko, gravity_albatross, solar_fennec, cryo_narwhal,
terra_pangolin, pulse_cicada, final_eden_core, ice` — with keys
`fill, dark, light, hi, cap, cap_light, cap_dark, accent, back, void, void_edge, glass,
pattern, cap_style`. The eight non-training entries are starting points taken from the
1x colours; T1 owns tuning them. `HD_STAGES` lists the themes whose HD atlas is baked
and switched on; a theme not in it renders exactly as before (1x, nearest).

## 4. Kit API

### Tools side (bake once, commit PNGs)

- `tools/hd/vec_raster.gd` — `VecRaster.new(w_units, h_units, density=8)`: anti-aliased
  CPU rasteriser in world units. `rect, rrect(r, radius|[tl,tr,br,bl]), circle, ring,
  poly, line, polyline, glow(center, inner, outer, col)`, outlined `rect_o / poly_o /
  circle_o`, clipping `clip_rrect / clip_poly / unclip`, gradient fills
  `VecRaster.vgrad(top, bottom, y0, y1)` / `hgrad` (pass instead of a Color), `image()`.
- `tools/hd/atlas.gd` — `Atlas.pack(cells, cols, cell=128, pad=8)` packs cells and
  extrudes every edge 8 texels (stride 144); `Atlas.save(img, "res://art/hd/...png")`
  writes the PNG and its `.import` with `mipmaps/generate=true` (keeps the uid).
- `tools/hd/bake_world.gd` — the training/trim tileset, spikes, catwalk. Run:
  `godot --headless --path game -s res://tools/hd/bake_world.gd` (≈5 s), then
  `godot --headless --path game --import`.

```gdscript
var r := VecRaster.new(16, 16, HdStyle.WORLD_DENSITY)
r.rect_o(Rect2(0, 0, 16, 16), pal.fill, HdStyle.INK, HdStyle.OUTLINE, HdStyle.CORNER)
r.rect(Rect2(0, 0, 16, HdStyle.CAP), VecRaster.vgrad(pal.cap_light, pal.cap, 0, 2))
cells.append(r.image())
```

### Runtime side

- `scripts/hd/hd_tex.gd` — `HdTex.get_tex(path)` returns a cached **CanvasTexture with
  `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`** (HD art filters linearly while 1x art stays
  nearest), `HdTex.tileset(theme)` (null when not HD), `HdTex.cell_src(col, row)`,
  `HdTex.is_hd(tex)`.
- `scripts/hd/hd_draw.gd` — `HdDraw`, static, world units, for anything drawn per frame.
  Every shape is one triangle array with a 0.14-wu feather (≈1 px AA, no MSAA):
  `poly, poly_o(pts, fill, ink, ow)`, `disc, disc_o, ring, line, line_o, rect,
  rrect, rrect_points`, energy `core(pos, r, ramp)`, `streak(tail, head, w, col,
  centre)`, `star(pos, r, waist, col, angle)`, `trail(pts, w, col)`; light
  `glow(pos, radius, col, alpha)`, `glow_line(a, b, radius, col, alpha)` (soft texture);
  `glow_layer(owner, painter, behind)` makes an additive child; `begin()` / `end(ci)`
  batch every shape in between into **one draw command** (no `draw_*` / `glow` inside
  the pair); `actor_art(owner, painter)` / `redraw_art(owner, art)` for anything in the
  level's Actors CanvasGroup (see §6).
- `scripts/fx/hd_fx.gd` — `HdFx`: code-painted replacements for sprite strips listed in
  `HdFx.PAINTED` (`muzzle, muzzle_gold, charge, charge_gold`). `sprite_fx.gd` hides the
  strip (alpha 0, texture kept so tests still identify it) and adds an `HdFx` child.

```gdscript
var _halo: Node2D
func _ready() -> void:
	_halo = HdDraw.glow_layer(self, _draw_halo)
func _draw() -> void:
	HdDraw.begin()
	HdDraw.poly_o(self, BODY, HdStyle.STEEL[2])
	HdDraw.core(self, Vector2.ZERO, 3.0, HdStyle.CYAN)
	HdDraw.end(self)
func _draw_halo(ci: CanvasItem) -> void:
	HdDraw.glow(ci, Vector2.ZERO, 3.0 * HdStyle.HALO_SCALE, HdStyle.CYAN[1], HdStyle.GLOW_SHOT)
func _process(_d: float) -> void:
	queue_redraw(); _halo.queue_redraw()
```

## 5. Textures, import, atlas

- Density: **8 texels/wu** (`WORLD_DENSITY`, `ACTOR_DENSITY`) → a 16-wu tile is a 128-px
  cell. At 7.66 px/wu that is 1.04 texels per device pixel: sharp at fullscreen, and
  mipmaps cover every smaller window.
- Atlas: 128-px cells, **8-texel extruded padding** on every side (stride 144); tileset
  = 16 masks × 4 variants = 2304×576. Source rects come only from `HdTex.cell_src`.
- Import: `compress/mode=0` (lossless), `mipmaps/generate=true`. Filtering is set by
  `HdTex` (CanvasTexture), never by changing the project default.
- Never create Images or textures per frame. Soft glow texture is made once
  (`HdDraw.soft_tex`).
- File places: `art/hd/tiles/<theme>.png`, `art/hd/devices/`, `art/hd/props/`,
  `art/hd/<track folder>/`. Keep each atlas ≤ 4096 px on a side.

## 6. Seams in shared code (how an element switches to HD)

- **Tilesets**: add the theme to `HdPalette.HD_STAGES` after baking
  `art/hd/tiles/<theme>.png`; `level.gd` switches by `_hd` (set in `_build`) and uses
  `_tile_src`. Role-specific HD branches are `_draw_spikes_hd`, `_draw_catwalk_hd`,
  `_draw_pane_hd`, `_draw_void_hd` (theme colours from `_hd_pal`).
- **Sprite strips**: add a name to `HdFx.PAINTED` and a painter case in `hd_fx.gd`.
- **Actors** (enemies, bosses, their shots, drops): the Actors CanvasGroup shader
  outlines and bevels flat art; HD art carries its own, so it is drawn outside the
  group on `ActorsHd` (same depth) via `HdDraw.actor_art(self, _paint)` +
  `HdDraw.redraw_art(self, _art)`; the node keeps its logic/collision/path. Frozen
  tint: `_draw_frozen_on(ci)` (enemy.gd) inside the painter.
- **Player shots**: `player_shot.gd` neutral buster path calls `_draw_hd_buster`; other
  kinds still go through the old path — T3 adds HD per kind.

## 7. Performance budget (measured)

Measured by `tools/hd/hd_shots.gd --hd-set=perf`: 900 frames of the showcase and the
training opening, player running/jumping/shooting, an explosion + hit spark every 6
frames and a drop every 30 (a stress far above normal play), vsync off.
`cpu` = process start to `frame_post_draw` (logic + canvas submission); GPU timer
queries read 0 on gl_compatibility, so GPU time is bounded by `wall` only.
Machine load was high (other agents running Godot), so before and after were run
interleaved; the quietest round (load ≈7–8) is quoted:

| scene, 2940x1846, stress | cpu avg / p95 / p99 | wall avg / p99 | draw calls avg |
|---|---|---|---|
| showcase before | 3.87 / 4.95 / 5.37 ms | 3.97 / 5.67 ms | 389 |
| showcase after | 7.13 / 8.71 / 9.32 ms | 8.26 / 11.86 ms | 563 |
| training before | 3.27 / 4.53 / 5.45 ms | 3.37 / 5.67 ms | 225 |
| training after | 6.36 / 8.55 / 9.41 ms | 7.78 / 12.60 ms | 334 |
| training idle opening after | — | — | 220 |

The added CPU is GDScript building feathered meshes for every live effect (the stress
keeps ≈5 explosions + sparks alive at all times); before batching (`HdDraw` stacks of
polylines + circles) the same scene was 1570 draw calls. 60 fps holds with headroom
(p99 < 10 ms cpu).

Texture memory: 77.6 MB → 91.4 MB (+13.8 MB: training + trim atlases ≈7 MB each with
mipmaps, spikes, catwalk). Repo: `art/hd` 104 KB.

**Budget per track** at 2940x1846 on the stress scene: cpu avg ≤ 10 ms, p99 ≤ 16 ms,
draw calls ≤ 700, +16 MB texture memory per tileset/boss atlas. Rules: one triangle
array per painter where you can (`HdDraw.begin/end`, `Batch`); redraw backdrop
painters only on layout (`backdrop_test test_cost`); no per-frame Image work; no
per-frame `Geometry2D.offset_polygon` on shapes with > 64 points.

**Bloom decision: hand-drawn additive halos, not real bloom.** `use_hdr_2d` +
WorldEnvironment glow (`--hd-bloom`) doubled texture memory (91 → 188 MB), cost the
same CPU, and glowed everything bright (HUD text, caps, the white of the armour) instead
of only energy; the halo look is nearly identical (`docs/hd/halo_vs_bloom.png`,
left halos, right bloom). Use `HdDraw.glow_layer` + `HdDraw.glow`.

## 8. Capture and compare

Before any windowed run create `game/override.cfg` (git-ignored, never commit):

```
[display]
window/size/no_focus=true
window/size/initial_position_type=0
window/size/initial_position=Vector2i(1380, 1010)
```

- Captures: `godot --path game -- --hdshots=/abs/out --view=2940x1846 --hd-set=all`
  (`open`, `showcase`, `scroll`, `perf`; `--hd-bloom` for the bloom comparison). Never
  fullscreen. `--view=1536x864` and `--view=1764x1108` (the "medium" preset) check
  minification.
- Showcase map: `tools/hd/showcase.txt` (every training role, both sides of the
  interior/exterior; not a stage, no `@id`).
- Crops: `godot --headless --path game -s res://tools/hd/crop.gd -- /abs/in.png
  /abs/out.png x y w h [scale]`, side-by-side `-- --pair /abs/a.png /abs/b.png
  /abs/out.png x y w h [scale]`. **Absolute paths only.**
- Before/after: check out the old scripts, capture into another folder, compare pairs
  of the same frame. Look at every capture at 100% before calling it done.

## 9. Do / don't

Do: ink outline on every solid thing; 2–3 tones + highlight; light from the upper left;
fractional-unit positions (no 1-unit blocks); halos on an additive layer; batch shapes;
mipmapped linear textures with padded cells; keep backdrops dark and calm; keep the
1x path working for themes not yet in `HD_STAGES`.

Don't: change collision, timings or the map format; draw HD art inside the Actors
CanvasGroup; use red/magenta for player-owned energy; add bright horizontal lines to
backdrops; create Images per frame; change `default_texture_filter`; commit
`override.cfg`; leave `PixelArt` (unit-grid) drawing in an element you converted.

## 10. Track split (strictly disjoint file ownership)

| Track | Scope | Owns (files / functions) |
|---|---|---|
| T1 | Other eight tilesets + architecture dressing | `tools/hd/bake_world.gd` (new bake functions per theme), `art/hd/tiles/*` (except training/trim), `art/hd/props/*`, `scripts/hd/hd_palette.gd` (non-training entries, `HD_STAGES`), `level.gd` drawing functions: `_draw_tile`, `_tile_src`, `_draw_catwalk*`, `_draw_pane*`, `_draw_void*`, back-layer props (`;B|` lamps/pipes/windows/columns/shelves), `cover.gd` drawing |
| T2 | Devices, hazards, pickups, capsules, doors, checkpoints, goal | `level.gd` `_draw_spikes*` + door/gate drawing; `level/{gate,laser,mover,switch,checkpoint,goal,pickup,crumble_block,blink_platform,breakable,electric_floor,damage_zone,one_way}.gd` `_draw` only; `level/drop.gd` painter; `art/hd/devices/*` |
| T3 | Shots and effects of every weapon and armor, explosions, dust, afterimages | `combat/{player_shot,weapon_shot,shockwave,prism_orb}.gd` drawing, `fx/{hd_fx,hit_spark,explosion,afterimage,sprite_fx,armor_fx}.gd`, `art/fx/*`; in `sprite_visual.gd`: `_draw_barrier, _draw_rush_sparks, _draw_nova_aura, _draw_sky_breaker, _draw_thrusters, _draw_glide_wisps, _draw_claw_ram, _draw_nova_core`, the HD aura block in `_effects`, fist light in `_draw_front` |
| T4 | Enemies + bosses part 1: walker, turret, ceiling_turret, flyer, enemy_shot, fragment_lambda, prism_gecko, gravity_albatross, solar_fennec, cryo_narwhal | those `enemies/*.gd` painters, `combat/enemy_shot.gd`, `enemy.gd` drawing helpers (`_draw_frozen*`), `art/hd/enemies/` |
| T5 | Bosses part 2: terra_pangolin, pulse_cicada, arca, boss_base (shared boss drawing), eclipse hand-off with T8 | those `enemies/*.gd` painters, `art/hd/bosses/` |
| T6 | HUD, menus, portraits, boss cut-in, title art | `ui/*.gd` (all of `hud.gd`), `level/backdrops/title.gd`, `art/portraits/*` |
| T7 | Other stages' backdrops | `level/backdrops/{prism_gecko,gravity_albatross,solar_fennec,cryo_narwhal,terra_pangolin,pulse_cicada,final_eden_core}.gd`, `depth_props.gd` presets except `training` |
| T8 | ECLIPSE at HD | `enemies/eclipse.gd` and its art; asks T5 for `boss_base.gd` changes |
| T9 | Character polish | `art/characters/*` (+ `.import`), sprite part of `player/sprite_visual.gd` (`_draw`, animation/atlas code, not the effect functions above), `player/preview_puppet.gd`, `player/sprite_flash.gdshader` |

Shared files with one owner each: `scripts/hd/hd_style.gd`, `hd_draw.gd`, `hd_tex.gd`,
`tools/hd/{vec_raster,atlas,hd_shots,crop}.gd`, `tools/hd/showcase.txt` → **kit owner
(T1)**; others add constants/functions by asking T1, never edit in parallel. Tests:
each track adds its checks in its **own new test file** `tests/hd_<track>_test.gd`;
`run_tests.gd` is edited only to update checks that assert old texture sizes (say which
in the commit). `main.gd` `--hdshots` branch: kit owner.

T9 notes found while doing this: character atlases are imported with
`mipmaps/generate=false` (shimmer in small windows); X6-style head proportions to be
checked against the design sheet; partner sprites still 1x density next to 8-texel/wu
world art.

## 11. Crops in docs/hd

`tiles_spikes_catwalk.png`, `ceiling_spikes_girder.png`, `shots_tap_mid_full.png`,
`explosion_spark_trim.png`, `drops_walker.png`, `turret_backdrop.png`,
`hud_gauges_emblem.png`, `backdrop_night_city.png` (50%), before/after pairs
`ba_tiles.png`, `ba_fire.png`, `ba_hud.png`, `ba_open.png` (25%), `halo_vs_bloom.png`,
`scroll_subunit.png` (camera offset 0 vs 5 × (0.37, -0.21) wu: no seams), and
minification `min_1536.png`, `min_medium.png`.
