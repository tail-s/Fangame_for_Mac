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
| Player / partner sprites | `player/sprite_visual.gd`, `art/characters` | atlas sprites | 2–3 texels/wu, mipmaps off | shimmer when minified (character effort) |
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

## 2. Spec sheet (numbers)

All constants live in `scripts/hd/hd_style.gd` (`HdStyle`). Use them, never copy values.
Section numbers are referenced from code comments.

### 2.1 Line and form

| # | Rule | Value | Device px at 7.66 px/wu |
|---|---|---|---|
| L1 | Outline (`INK #0a1326`) around every SOLID silhouette | `OUTLINE 0.5` wu | ≈4 px |
| L2 | Inner detail line (seams, panel cuts) | `DETAIL 0.25` | ≈2 px |
| L3 | Hairline (minimum feature) | `HAIR 0.125` | ≈1 px |
| L4 | Bevel / cap (walkable top band) / corner radius | `0.75` / `2.0` / `1.0` | 6 / 15 / 8 px |
| L5 | Anti-aliasing feather of every runtime shape | `HdDraw.AA 0.14` | ≈1 px |
| L6 | Energy (shots, flashes, auras, sparks, explosions) is NEVER inked | — | — |

### 2.2 Tone formulas

Light from the upper left, `LIGHT (-0.6, -0.8)`. Per material: base + 2–3 steps + one
crisp highlight, from `HdStyle.tone(base, step)`:

- shadow `step -1` = `base.darkened(0.28)` = lerp(base, black, 0.28)
- light `step 1` = `base.lightened(0.22)` = lerp(base, white, 0.22)
- highlight `step 2` = `base.lightened(0.6)`; only as a line ≤ `DETAIL` wide or a dot
- Round forms (domes, pickups, enemy shells): lit lobe offset `LIGHT × 0.3 r`, rim
  shadow on the lower right `0.15 r` wide, one specular dot `0.12 r` at `LIGHT × 0.55 r`.

### 2.3 Module grid (architecture)

| # | Rule | Value |
|---|---|---|
| G1 | Tile | 16 wu = 128-px atlas cell |
| G2 | Plate seams | every 8 wu, `DETAIL` wide, lit lip 0.25 below |
| G3 | Rivets | r 0.55 wu, 1.6 wu in from a seam, highlight dot r 0.22 |
| G4 | Variants per mask | 4 (plain 55 %, vent 20 %, bolt strip 15 %, light 10 %) |
| G5 | Macro pieces in wall interiors (atlas row 4) | bay 2×2 (1 in 7 aligned blocks), rib 1×3 (1 in 6), heavy plate 3×2 (1 in 9), light strip 1×2 (1 in 8); only where every cell is interior |
| G6 | Depth shading of interiors | dark overlay `0.14 × (d − 0.5)` per cell of distance d (max 4) from the nearest open cell, vertical gradient |
| G7 | Back wall (atlas row 5) | 4 quiet variants (plain, rib slot, vent, cable), base = back.lerp(fill, 0.1) |
| G8 | Back props | dimmed 35 % toward the back colour, inked, never brighter than the fill |

### 2.4 Value bands (relative luminance of the base tone, `Color.get_luminance`)

| Layer | Band | training | trim |
|---|---|---|---|
| backdrop sky / towers | ≤ `BAND_BACKDROP_MAX 0.16` | 0.03–0.12 | — |
| back wall | ≤ `BAND_BACKWALL_MAX 0.10` | 0.076 | 0.094 |
| solid fill | `BAND_FILL 0.08–0.28`, ≥ back + `FILL_OVER_BACK 0.04` | 0.219 | 0.264 |
| walkable cap | ≥ fill + `CAP_OVER_FILL 0.3` | 0.824 | 0.784 |

`tests/hd_kit_test.gd` checks the bands for every theme in `HdPalette.hd_stages()` (the
themes whose `art/hd/tiles/<id>.png` is baked).

### 2.5 Reserved hues (only these things may use them)

| Name | Ramp mid | Hue | Who may use it |
|---|---|---|---|
| player_amber | `AMBER[1] #ffb43c` | 37° | tap buster, player energy |
| energy | `ENERGY[1] #f0b84a` | 40° | weapon-energy pickup |
| player_cyan | `CYAN[1] #2fe0f0` | 185° | mid charge, player tech, HUD HP |
| heal | `HEAL[1] #17d9cf` | 177° | HP pickup |
| enemy | `ENEMY[1] #ff3d6e` | 345° | anything that damages the player (shots, eyes, sensors) |
| hot | `HOT[1] #ff3b4f` | 354° | hazards (spike tips, void lip, hazard stripes) |

Rule: a stage `cap`, `cap_dark` or `accent` colour (and any `signal*` colour in a track's
palette table) that is saturated (HSV s ≥ 0.35) stays ≥ `RESERVED_HUE_GAP 25°` from every
mid tone above; desaturated ones must have v ≤ 0.88 (white is the heart of every shot).
`cap_light` is a hairline highlight: hue checked, near-white allowed. Red never appears
on architecture as "lights" (trim lamps are green). Shots and pickups share families on
purpose; they differ by material: pickups are SOLID (inked, sit on the ground, glint),
shots are ENERGY (no ink, trail, halo).

### 2.6 Energy recipe

`HdDraw.energy(ci, pts, ramp, size, heart)` paints one energy body; layers, back to front:

1. haze: the shape at 0.92 scale in `ramp[1]` at alpha 0.33, feather 0.55 × size;
2. body: `ramp[1]`, feather 2 × AA;
3. lit inner: 0.68 scale toward the heart (offset `LIGHT × 0.08 size`), `ramp[2]`;
4. heart: 0.36 scale, `ramp[3]` (white), soft edge 0.14 × size;
5. trail: `HdDraw.trail` ribbon `TRAIL_LEN 1.3` × body length, alpha 0 at the tail;
6. sparks and the additive halo (`glow_layer`, radius ≤ `HALO_MAX 16`).

Tiers `ENERGY_TIER` [body length, halo radius, sparks]: tap `[7, 5, 0]` amber prism dart;
mid `[10, 8, 3]` cyan hex gem with a turning partial hex ring; full `[24, 14, 6]` prism
lance with two swept crest blades and six streaks. The buster's signature is the PRISM /
HEX: faceted heads, hex flashes and hex motes (muzzle, spark, aura).
Enemy energy: `ENEMY` ramp, a spinning 8-point star silhouette with a deep `ENEMY[0]`
rim (spiky = harmful), halo r 6.
Explosions: fire puffs without dark rims, opening flash, double shock ring (wide faint +
thin bright), debris streaks 1.5 wide, embers, smoke only after 30 % of the life.

Glow strengths (alpha on the additive layer): ambient `0.25`, active device `0.45`,
shot `0.7`, burst `0.9`; radius = `HALO_SCALE 2.0` × core radius, capped at 16; no halo
for cores under 1.5 wu or lives under 0.1 s. Backdrop beacons stay ≤ ambient.

### 2.7 Enemy detail budget

| | Grunt (walker, turret, flyer) | Mid-boss / boss |
|---|---|---|
| Silhouette parts | 4–7 (legs/body/crown/sensor) | 10–20 |
| Tones per material | 3 + highlight | 3–4 + highlight + rim |
| Inner detail lines | 3–6 seams, 1 vent or grille | panel map, 2–3 vents, emblems |
| Rivets / bolts | 2–6 | per panel |
| Emissive | 1 sensor (`ENEMY`) | sensor + weak point + charge tells |
| Animation frames cached | ≤ 48 per part | ≤ 120 per part |
| Redraw cost (cached) | ≤ 80 µs | ≤ 200 µs |

Example: walker = legs (thigh, piston shin with highlight, inked knee joint, foot pad),
shell, crown, lit highlight, 2 seams with lit lips, vent grille, skirt band with rivets,
sensor housing with visor and eye.

### 2.8 Readability order

Brightest / most saturated first: player shots and enemy shots > hazards > pickups >
enemies > walkable caps > solid walls > back wall > backdrop. Backdrop: three tower
layers in three value steps (far lightest and haziest), a cool horizon glow, no bright
horizontal lines (they read as floors). Kill-zone voids never get a light line on top:
the hazard lip is a red glow hanging DOWN with downward chevrons.

## 3. Palettes

Every colour table is a file in `scripts/hd/palettes/`, and `scripts/hd/hd_palette.gd`
(`HdPalette`) discovers them (any `*.gd` with a `const P`; no list to edit):

- **Tile palettes** `tiles_<id>.gd`, one per tileset — `training, trim, prism_gecko,
  gravity_albatross, solar_fennec, cryo_narwhal, terra_pangolin, pulse_cicada,
  final_eden_core, ice` — each `const P := {"<id>": {...}}` with keys `fill, dark, light,
  hi, cap, cap_light, cap_dark, accent, back, void, void_edge, glass, pattern,
  cap_style` (meanings in `hd_palette.gd`). `HdPalette.get_palette(theme)` merges them
  (unknown themes fall back to training). Each file belongs to its tileset's track.
- **Track tables** `devices_t2, fx_t3, enemies_t4, bosses_t4b, bosses_t4c, bosses_t5,
  bosses_t5b, ui_t6, backdrops_t7, backdrops_t7b`, each `const P := {theme: {...}}`, read
  with `HdPalette.pick(P, theme)` or `HdPalette.for_track("bosses_t4b", theme)` (falls
  back to `"training"`). All exist (empty until the track fills them).

A stage is HD when its tileset atlas `art/hd/tiles/<id>.png` is baked
(`HdPalette.is_hd`, `hd_stages()`); any other theme renders exactly as before (1x,
nearest). Owners: `docs/hd/OWNERS.md`.

## 4. Kit API

### Tools side (bake once, commit PNGs)

- `tools/hd/vec_raster.gd` — `VecRaster.new(w_units, h_units, density=8)`: anti-aliased
  CPU rasteriser in world units. `rect, rrect(r, radius|[tl,tr,br,bl]), circle, ring,
  poly, line, polyline, glow(center, inner, outer, col)`, outlined `rect_o / poly_o /
  circle_o`, clipping `clip_rrect / clip_poly / unclip`, gradient fills
  `VecRaster.vgrad(top, bottom, y0, y1)` / `hgrad`, `image()`, and
  `split(cell_units)` (cut a multi-cell canvas into cell images: macro pieces are
  painted as one picture, then split row by row).
- `tools/hd/atlas.gd` — `Atlas.pack(cells, cols, cell=128, pad=8)` packs and extrudes
  every edge 8 texels (stride 144); `Atlas.save(img, "res://art/hd/...png")` writes the
  PNG and its `.import` with `mipmaps/generate=true`.
- `tools/hd/bake_world.gd` — the bake driver. It finds every tileset painter
  `tools/hd/tilesets/<id>.gd` (extends `tileset_painter.gd`: 16 × 6 cells, rows 0–3
  tiles, row 4 macros `MACROS`, row 5 back wall; the painter overrides `_pattern`,
  `_macro_piece`, `_back_cell`, `_cap`) and bakes it to `art/hd/tiles/<id>.png`, then
  runs every bake module `tools/hd/bakes/<track>.gd` (`bake(only)` returns res path →
  Image: T1a's catwalk, T2's spikes). Run
  `godot --headless --path game -s res://tools/hd/bake_world.gd [-- <id or track> ...]`
  (≈7 s on a quiet machine; `--only=tiles,spikes,catwalk` still works), then
  `godot --headless --path game --import`.
- `tools/hd/hd_bench.gd` — per-painter redraw cost, headless:
  `godot --headless --path game -s res://tools/hd/hd_bench.gd` (µs per redraw, median
  of 120 frames, 20 instances, plus the one-time bake in ms).

### Runtime side

- `scripts/hd/hd_tex.gd` — `HdTex.get_tex(path)`: cached CanvasTexture with
  `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`, tagged with meta `hd_atlas`; `HdTex.is_hd(tex)`
  is true only for those; `HdTex.tileset(theme)` (null when not HD); `HdTex.cell_src`.
- `scripts/hd/hd_draw.gd` — `HdDraw`, static, world units:
  - **`cached(ci, key, painter, xform, modulate)`** — the default for anything redrawn
    every frame. `painter.call()` makes HdDraw shapes (with a null canvas item) ONCE per
    key into an ArrayMesh; later calls are one `draw_mesh` (≈2–5 µs). Animate by
    quantising time to `HdStyle.FX_FPS 30` frames and putting the frame in the key; keep
    floats out of keys (the cache clears itself past 6000 meshes). Painters are
    `static func paint_x(args...)` bound with `.bind()`.
  - shapes: `poly(pts, col, feather)`, `poly_o`, `disc`, `disc_o`, `ring`, `line`,
    `line_o`, `rect`, `rrect`, `rrect_points`, `ngon(pos, r, n, angle, stretch)`,
    `core`, `streak`, `star`, **`trail(pts, w, col)`**, **`energy(pts, ramp, size,
    heart, haze)`** (§2.6).
  - light: `glow`, `glow_line`, `glow_layer(owner, painter, behind)`, `additive()`.
  - `begin(ci)` / `end(ci)`: batch uncached shapes into one draw command; must pair on
    the same canvas item in the same frame (a mismatch is a `push_error` and the stale
    batch is dropped); `cached` inside the pair is an error.
  - `actor_art(owner, painter)` / `redraw_art(owner, art)` (§6).
- `scripts/fx/hd_fx.gd` — `HdFx`: painted replacements for the muzzle / charge strips
  (cached frames: muzzle 6, aura 30 per 1-s loop).
- `scripts/fx/fx_overlay.gd` — T3's seam inside the player visual: the charge aura
  child and the fist light (`update_charge`, `draw_fist`).

```gdscript
const LOOP := 8
func _draw() -> void:
	var f := int(_t * HdStyle.FX_FPS) % LOOP
	HdDraw.cached(self, ["my_orb", f], paint_orb.bind(f), Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO))

static func paint_orb(f: int) -> void:
	HdDraw.trail(null, PackedVector2Array([Vector2(-9, 0), Vector2(0, 0)]), 3.0, HdStyle.CYAN[1])
	HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, 3.0, 6, f * TAU / 48.0), HdStyle.CYAN, 6.0)
```

## 5. Textures, import, atlas

- Density: **8 texels/wu** (`WORLD_DENSITY`, `ACTOR_DENSITY`) → a 16-wu tile is a 128-px
  cell. At 7.66 px/wu that is 1.04 texels per device pixel: sharp at fullscreen, and
  mipmaps cover every smaller window.
- Atlas: 128-px cells, **8-texel extruded padding** on every side (stride 144); tileset
  = 16 columns × 6 rows = 2304×864 (rows 0–3: 16 masks × 4 variants, row 4: macro
  pieces, row 5: back-wall cells). Source rects come only from `HdTex.cell_src`.
- Import: `compress/mode=0` (lossless), `mipmaps/generate=true`. Filtering is set by
  `HdTex` (CanvasTexture), never by changing the project default.
- Never create Images or textures per frame. Soft glow texture is made once
  (`HdDraw.soft_tex`).
- File places: `art/hd/tiles/<theme>.png`, `art/hd/devices/`, `art/hd/props/`,
  `art/hd/<track folder>/`. Keep each atlas ≤ 4096 px on a side.

## 6. Seams in shared code (how an element switches to HD)

- **Level drawing**: `level.gd` keeps every rule about what is where; each drawing role
  is a one-line function that calls a seam on every stage, and the seam either draws HD
  or calls back the role's 1x body `_draw_<role>_1x` (unchanged old code). Architecture
  goes to **`level/level_tiles_hd.gd`** (T1a: `setup` (decides `_hd`, picks the HD
  tileset / trim / ice atlases), `draw_tile`, `draw_ice`, `draw_fake`, `draw_cover`,
  `draw_back`, `draw_window`, `draw_prop`, `draw_void`, `draw_catwalk`, `draw_pane`, lamp
  cones on one additive `HdLights` node right above the back chunks), devices and
  hazards to **`level/level_devices_hd.gd`** (T2: `setup`, `draw_spikes`, `draw_gate`,
  `draw_mirror`, `draw_water`, `draw_submerged`, `draw_lowg`, `draw_lift`,
  `draw_electric_edge`, `draw_arena_door`). Both hold a reference to the level and read
  its helpers (`cell`, `is_solid`, `_looks_solid`, `_surrounded`, `back_glyph`,
  `has_back_wall`, `_codes`, `_back_kind`, `_back_edges`, `back_lines`, `_post_ground`,
  `pane_look`, `void_style`, `_hd`, `_hd_pal`, `_tileset`). The role table is in
  `docs/hd/OWNERS.md`; no track edits `level.gd`.
- **Sprite strips**: add a name to `HdFx.PAINTED` and a painter case in `hd_fx.gd`.
- **Player visual effects**: `sprite_visual.gd` calls `fx_overlay.gd` (T3); the
  character effort owns the rest of `sprite_visual.gd`.
- **Actors** (enemies, bosses, their shots, drops): the Actors CanvasGroup shader
  outlines and bevels flat art; HD art carries its own, so it is drawn outside the
  group on `ActorsHd` via `HdDraw.actor_art(self, _paint)` + `HdDraw.redraw_art(self,
  _art)`. Ordering: ActorsHd is the level child right after `Actors`, so HD actors
  draw over every 1x actor and under the player and the player's shots; among HD
  actors, tree order (spawn order); the art follows its owner's visibility. A node
  that needs to sit above everything else on its own uses `z_index 20` (lifts it out of
  the group shade; enemy shots do this). Frozen tint: `_draw_frozen_on(ci)`.
- **Bosses**: `boss_base.gd` (T5 only) `_draw` asks `_boss_draw_hd(white)` first; a boss
  track overrides it in the boss's own file and draws with `hd_art(painter)` (made once
  with `actor_art`) + `hd_redraw()` (carries the reduced-flash dim). `prism_gecko.gd`
  draws in its own `_draw`.
- **Enemy shots**: `enemy_shot.gd` `hd_look()` names the HD painter a shot uses
  (`"pellet"`; `""` keeps the script's own 1x `_draw`). `prism_orb.gd` and boss inner
  shot classes override it to follow T4a's enemy-shot style without edits elsewhere.
- **Portraits**: `scripts/ui/portrait.gd` (T6) lays portraits out in 80 × 56 portrait
  units whatever their pixel size; HD portraits are 1280 × 896, baked with
  `hd_shots.save_portrait` (spec in `docs/hd/OWNERS.md`).
- **Player shots**: `player_shot.gd` neutral buster path calls `_draw_hd_buster`; other
  kinds still go through the old path — T3 adds HD per kind.

## 7. Performance budget (measured)

**Where the cost was.** The first HD pass doubled frame time in busy scenes. The cause
was CPU, not GPU fill: every shot, spark, explosion, drop, enemy and the HUD rebuilt
its feathered polygons in GDScript in `_draw` every frame (redraws queued from
`_physics_process` are paid in the physics step, which is why the physics monitor
rose). `tools/hd/hd_bench.gd`, µs per redraw (20 instances, median of 120 frames):

| painter | before cache | cached |
|---|---|---|
| HUD (all gauges) | 2357 | 53 |
| walker / turret | 823 / 1022 | 5 / 7 |
| explosion (size 22) | 271 | 3–4 |
| buster tap / mid / full | 158 (full) | 2–10 |
| enemy shot / spark / drop | 40–200 | 3 / 4 / 4.5 |
| muzzle / charge aura | — | 4 / 38 |

One-time bakes: aura ≈ 60 ms over its 30 frames (first charge), HUD 13 ms, others a few ms.
Halos are NOT the cost: `--hd-nohalo` on the stress scene gives wall 5.62 vs 5.44 ms
with halos (same within noise).

**Wall time** (the number that matters), `hd_shots --hd-set=perf`, 2940x1846, vsync
off, 840 measured frames, one scene per process, three builds interleaved (pre-HD =
the game before this track, a0e63dc = first HD pass, now = this commit), mean of 2
rounds where n=2; load average 6–20 from other agents, so ±1 ms is noise.
"stress" adds an explosion + spark every 6 frames and a drop every 30; "natural" is
normal play (running, jumping, firing; the boss fights on their own).

| scene | build | wall avg / p50 / p95 / p99 ms | cpu avg | draw calls | tex MB |
|---|---|---|---|---|---|
| showcase stress | pre-HD | 5.10 / 4.93 / 6.08 / 8.88 | 4.91 | 386 | 77.6 |
| | a0e63dc | 10.91 / 11.11 / 14.32 / 16.27 | 8.72 | 535 | 91.4 |
| | **now** | **5.31 / 5.12 / 6.82 / 8.08** | 5.14 | 570 | 98.2 |
| showcase natural | pre-HD | 4.37 / 4.12 / 5.87 / 7.86 | 4.14 | 372 | 77.6 |
| | a0e63dc | 3.99 / 3.70 / 5.36 / 6.73 | 3.66 | 433 | 91.4 |
| | **now** | **4.46 / 4.22 / 6.15 / 6.95** | 4.38 | 520 | 98.2 |
| boss solar_fennec natural | pre-HD | 3.98 / 3.94 / 5.21 / 5.92 | 3.82 | 495 | 92.6 |
| | a0e63dc | 7.51 / 7.62 / 11.23 / 13.44 | 5.61 | 588 | 92.7 |
| | **now** | **5.60 / 5.41 / 7.96 / 9.24** | 5.22 | 514 | 92.7 |
| boss terra_pangolin natural | pre-HD | 9.53 / 9.15 / 12.32 / 17.80 | 8.77 | 1169 | 93.3 |
| | a0e63dc | 14.96 / 15.25 / 19.24 / 27.10 | 9.02 | 1234 | 93.4 |
| | **now** | **10.52 / 10.19 / 13.79 / 18.01** | 9.41 | 1184 | 93.4 |
| boss terra_pangolin stress | pre-HD | 6.65 / 6.45 / 9.00 / 10.83 | 6.29 | 1193 | 93.3 |
| | a0e63dc | 10.77 / 11.49 / 14.74 / 17.38 | 7.89 | 1340 | 93.4 |
| | **now** | **6.54 / 6.38 / 8.13 / 10.36** | 6.25 | 1228 | 93.4 |

(Boss rooms load their own stage tileset, still 1x: the remaining gap to pre-HD there
is the HD player effects, shots and HUD.) Raw lines: `perf.txt` of each run.

Texture memory depends on the window (the canvas and its buffers scale with it):
showcase pre-HD 77.6 MB → now 98.2 MB at 2940x1846 (+20.6 MB, almost all of it the
training + trim atlases: 2304×864 RGBA with mipmaps ≈ 10 MB each), and 19.7 → 40.3 MB at
1536x864 (the atlases cost the same in any window). Repo: `art/hd` 288 KB, `docs/hd` crops ≈ 2.3 MB.

**Budget per track** (2940x1846): µs per redraw in `hd_bench` — shot / spark / drop
≤ 40, enemy ≤ 80, boss ≤ 200, HUD ≤ 400; wall avg ≤ pre-HD + 1.5 ms and p99 ≤ 16 ms on
the stress showcase and on a boss room of the track's stage, measured interleaved with
the previous commit; ≤ +16 MB texture memory per new atlas. Rules: anything redrawn
every frame goes through `HdDraw.cached` with frame-quantised keys; `begin/end` only
for one-off or layout-time drawing; backdrop painters redraw on layout only
(`backdrop_test test_cost`); no per-frame Image work.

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

- Captures: `godot --fixed-fps 60 --path game -- --hdshots=/abs/out --view=2940x1846
  --hd-set=all` (sets are files in `tools/hd/shots/`, discovered: `open`, `showcase`,
  `scroll` are in `all`; `stages` (every stage's opening screen), `screens` (title, stage
  select, gallery, cut-in, boss room, HUD crops), `portraits` (example HD portrait bake),
  each track's `<track>`; `perf` with `--hd-scenes=`, `--hd-natural`, `--hd-nohalo`;
  `--hd-bloom` for the bloom comparison). `--fixed-fps 60` makes runs repeatable to the
  pixel. Never fullscreen. `--view=1536x864` and `--view=1764x1108` (the "medium"
  preset) check minification.
- Image diff: `godot --headless --path game -s res://tools/hd/img_diff.gd -- /abs/a
  /abs/b [--out=/abs/masks] [--tol=N]` compares every PNG of two capture folders (changed
  pixels, bounding box, largest channel difference; exit 1 if any differ).
- Showcase map: `tools/hd/showcase.txt` (every training role, both sides of the
  interior/exterior; not a stage, no `@id`).
- Crops: `godot --headless --path game -s res://tools/hd/crop.gd -- /abs/in.png
  /abs/out.png x y w h [scale]`, side-by-side `-- --pair /abs/a.png /abs/b.png
  /abs/out.png x y w h [scale]`, reference marks `-- --annotate /abs/in.png /abs/out.png
  "m:x,y,n;a:x0,y0,x1,y1;b:x0,y0,x1,y1,n"` (numbered marker, arrow, measurement
  bracket; legends in §11). **Absolute paths only.**
- Before/after: check out the old scripts, capture into another folder, compare pairs
  of the same frame. Look at every capture at 100% before calling it done.

## 9. Do / don't

Do: ink outline on every solid thing; 2–3 tones + highlight; light from the upper left;
fractional-unit positions (no 1-unit blocks); halos on an additive layer; batch shapes;
mipmapped linear textures with padded cells; keep backdrops dark and calm; keep the
1x path working for themes without a baked tileset.

Don't: change collision, timings or the map format; draw HD art inside the Actors
CanvasGroup; use red/magenta for player-owned energy; add bright horizontal lines to
backdrops; create Images per frame; change `default_texture_filter`; commit
`override.cfg`; leave `PixelArt` (unit-grid) drawing in an element you converted.

## 10. Track split (disjoint file ownership, with seams)

Thirteen tracks; the exact owner of every file (and, in shared files, of every
function) is **`docs/hd/OWNERS.md`** (rules in `docs/hd/owners.tsv`, checked by
`tools/hd/check_owners.sh <track>`). A track finishes by adding files
(`tools/hd/shots/<track>.gd`, `tools/hd/bakes/<track>.gd`, `tools/hd/tilesets/<id>.gd`,
`scripts/hd/palettes/tiles_<id>.gd`, `tests/hd_<track>_test.gd`,
`docs/hd/tracks/<track>.md`, its art folders) or editing files it owns.

| Track | Scope |
|---|---|
| T1a | kit, tools, architecture seam, tilesets training / trim / prism_gecko / gravity_albatross, props, this contract |
| T1b | tilesets solar_fennec, cryo_narwhal, ice |
| T1c | tilesets terra_pangolin, pulse_cicada, final_eden_core |
| T2 | devices, hazards, pickups, capsules, doors, checkpoints, goal (`level_devices_hd.gd`) |
| T3 | shots and effects of every weapon and armor, muzzle, aura, sparks, explosions, dust, afterimages |
| T4a | regular enemies, fragment_lambda, enemy shots and the prism orb |
| T4b | bosses prism_gecko, gravity_albatross |
| T4c | bosses solar_fennec, cryo_narwhal |
| T5 | bosses terra_pangolin, pulse_cicada, shared boss drawing (`boss_base.gd`) |
| T5b | final boss ARCA |
| T6 | HUD, menus, portrait display, cut-in, title art |
| T7a | backdrop engine, backdrops training, prism_gecko, gravity_albatross, solar_fennec |
| T7b | backdrops cryo_narwhal, terra_pangolin, pulse_cicada, final_eden_core |

Frozen for every track: the logic of `level.gd`, `player.gd` and every enemy / boss /
device script, `fx/pixel_art.gd`, `tests/run_tests.gd` (except checks that assert the 1x
drawing or texture size of an element the track converted, named in the commit).
ECLIPSE (`enemies/eclipse.gd`) and the player characters belong to the character effort.

**Character target** (character effort): `ACTOR_DENSITY 8` texels/wu (today 2–3),
mipmaps on with 8-texel extruded padding per frame cell, `LINEAR_WITH_MIPMAPS` via
`HdTex`, ink line `OUTLINE` at that density (4 texels), heads per the design sheet.
Until then the characters are the softest thing on screen (known mixed element).

**Known mixed elements** (1x next to HD until their track lands): character sprites
(character effort), boss portraits and the cut-in (boss tracks, T6), the HUD core-gauge
ticks and boss name text (T6), weapon / armor shots other than the buster (T3), every
enemy except walker and turret (T4a, T4b, T4c, T5, T5b), gates, doors, lasers and other
devices (T2), the other 8 tilesets (T1a, T1b, T1c) and backdrops (T7a, T7b).

## 11. Crops in docs/hd (reference, 100% device pixels unless noted)

Magenta numbered marks are drawn by `crop.gd --annotate`; legends:

- `tiles_spikes_catwalk.png` — 1 walkable cap band (2 wu, light rim; none under the
  spikes); 2 hazard plinth under floor spikes (HOT stripes, replaces the cap);
  3 macro "bay" (2×2) in a wall interior; 4 macro "heavy plate" (3×2); 5 bracket =
  one tile, 16 wu = 123 px; 6 depth shading, interiors darken away from the surface.
- `back_props.png` — 1 lamp fixture (inked hood, lit lens); 2 its additive light cone
  (HdLights layer); 3 pipe flange (pipe dimmed 35 % toward the back wall, no bright
  line); 4 window: glass, mullions, glints, frame only against back wall; 5 back-wall
  cells (row 5: rib slot / vent / cable variants).
- `void_lip.png` — 1 hazard lip: red glow hanging down from the opening, no light line
  on top (it must not read as a ledge); 2 downward chevrons; 3 the backdrop fades into
  the abyss; 4 bracket = the fade, about two cells.
- `shots_tap_mid_full.png` — 1 tap: amber prism dart; 2 mid: cyan hex gem, turning
  partial hex ring, sparks; 3 full: prism lance with two swept crest blades; 4 trail
  ribbons and streaks (no ink anywhere: energy rule §2.6).
- `enemy_shot_turret.png` — 1 enemy pellet: ENEMY ramp, spiky star silhouette, deep
  rim (harm reads as spiky magenta-red); 2 turret sensor, the grunt's one emissive.
- `backdrop_night_city.png` (50 %) — 1 sky with fine stars; 2 far tower layer
  (lightest, haziest); 3 near layer (darkest silhouette); 4 horizon glow; beacons kept
  under GLOW_AMBIENT and clear of the HUD.
- `hud_gauges_emblem.png` — chamfered housings, cached HP / weapon columns, armor gem.
- Unannotated: `ceiling_spikes_girder.png`, `explosion_spark_trim.png`,
  `drops_walker.png`, `turret_backdrop.png` (first pass, kept for comparison),
  before/after pairs `ba_tiles.png`, `ba_fire.png`, `ba_hud.png`, `ba_open.png` (25 %),
  `halo_vs_bloom.png`, `scroll_subunit.png` (camera offset 0 vs 5 × (0.37, -0.21) wu:
  no seams), minification `min_1536.png`, `min_medium.png` (1764x1108).
