# HD WORLD — the contract for the native-resolution world

Target: MacBook Air 13" fullscreen, 2940x1846 device pixels showing 384x241 world
units (**7.66 px per world unit**). Everything below is in **world units (wu)** unless it
says px or texels. The exemplar is the training stage: tileset, spikes, catwalk,
glass, void, night-city backdrop, buster shots (tap / mid / full), muzzle flash,
charge aura, hit spark, explosions, HP / energy pickups, walker, turret, HUD gauges
and weapon emblem. Crops in `docs/hd/` are 100% device pixels unless noted; §11 lists
them with legends. **Copy the crops in §11, nothing else**: there are no older
reference pictures in the tree, and anything that disagrees with a number in §2 is wrong.

Gameplay is frozen: no change to collision, hitboxes, timings, spawns, damage, camera
or map format. HD work is drawing code and art only.

## 1. Study: what draws what (before this track)

| Element | Where | Technique | Density | 1x assumption HD breaks |
|---|---|---|---|---|
| Tiles (wall, trim, back wall, variants, masks) | `level/level.gd` `_draw_tile`, art `art/tiles/*.png` from `tools/bake_tiles.gd` | 16-px atlas, `draw_texture_rect_region` | 1 texel/wu | `Rect2(m*16, v*16, 16, 16)` source rects; nearest filter; no padding |
| Spikes (4 orientations), one-way, panes, void, cover | `level.gd` `_draw_spikes/_draw_catwalk/_draw_pane/_draw_void`, `cover.gd` | `draw_rect` stacks in whole units | 1 px/wu blocks | 1-unit rects, integer offsets |
| Gates, mirrors, water, ice | `level.gd` `_draw_gate/_draw_mirror/_draw_water/_draw_ice` | 16-px textures / `draw_rect` | 1 px/wu | whole units |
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
| L6 | Energy (shots, flashes, auras, sparks, explosions, smoke) is NEVER inked | — | — |
| L7 | Exposed edges of a solid mass get the L1 ink line whether they face open sky or the back wall | — | — |

L7 in practice: the back wall is nearly as dark as ink (luminance ≤ 0.10), so where a
mass meets the back wall the ink line merges into it; the edge then reads by the value
step fill → back (≥ `FILL_OVER_BACK 0.04`, training 0.14) and by the bevel (lit on top
and left edges, shadow on bottom and right). Against open sky the ink line shows. Never
lighten the back wall, and never draw a light line along an edge, to "show" the ink.
The back wall itself is not solid: it carries no outer ink, only `DETAIL` seams.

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
| G3 | Rivets | r 0.55 wu, highlight dot r 0.22; ONLY on detail variants (vent, bold, light), two per cell, at the plate corners beside the mid seam. Plain cells (60 %) and the base of every macro carry none |
| G4 | Variants per mask (atlas rows 0–3) | plain 60 %, vent 20 %, bold 10 % (bolt strip / corner gusset), light 10 %, by a hash of the cell |
| G5 | Macro pieces in wall interiors (atlas row 4), tried in this order, first fit wins | heavy plate 3×2 (1 in 7 aligned blocks), rib 1×3 (1 in 5), light strip 1×2 (1 in 8), service bay 2×2 (1 in 10); only where every cell is interior |
| G6 | Depth shading of interiors | dark overlay `0.14 × (d − 0.5)` per cell of distance d (max 4) from the nearest open cell, vertical gradient |
| G7 | Back wall (atlas row 5) | 4 quiet variants (plain, rib slot, vent, cable), base = back.lerp(fill, 0.1) |
| G8 | Back props | dimmed 35 % toward the back colour, inked, never brighter than the fill |
| G9 | Decoration never reads as gameplay | no full-cell X brace anywhere (an X-braced crate reads "breakable"); the bold variant is never next to another bold cell (left or above); a recess is never darker than `fill.darkened(0.28)` and always has a lit frame (a dark hole in solid ground reads as a tunnel) |

### 2.4 Value bands (relative luminance of the base tone, `Color.get_luminance`)

| Layer | Band |
|---|---|
| backdrop sky / towers | ≤ `BAND_BACKDROP_MAX 0.16` (training 0.03–0.12) |
| back wall | ≤ `BAND_BACKWALL_MAX 0.10` |
| solid fill | `BAND_FILL 0.08–0.28`, ≥ back + `FILL_OVER_BACK 0.04` |
| walkable cap | ≥ fill + `CAP_OVER_FILL 0.3` |

Every theme's starting data is inside the bands (`tests/hd_kit_test.gd` checks ALL
themes in `HdPalette.P`, not only the baked ones):

| theme | back | fill | cap | fill hue / sat |
|---|---|---|---|---|
| training | 0.077 | 0.219 | 0.824 | 215° 0.68 |
| trim | 0.094 | 0.264 | 0.784 | 220° 0.34 |
| prism_gecko | 0.065 | 0.160 | 0.538 | 249° 0.56 |
| gravity_albatross | 0.097 | 0.218 | 0.812 | 221° 0.38 |
| solar_fennec | 0.094 | 0.272 | 0.814 | 18° 0.31 |
| cryo_narwhal | 0.095 | 0.255 | 0.733 | 214° 0.59 |
| terra_pangolin | 0.098 | 0.207 | 0.540 | 23° 0.29 |
| pulse_cicada | 0.078 | 0.188 | 0.847 | 223° 0.42 |
| final_eden_core | 0.038 | 0.100 | 0.612 | 252° 0.58 |
| ice | 0.095 | 0.275 | 0.719 | 213° 0.60 |

### 2.5 Reserved hues (only these things may use them)

| Name | Ramp mid | Hue | Who may use it |
|---|---|---|---|
| player_amber | `AMBER[1] #ffb43c` | 37° | tap buster, player energy |
| energy | `ENERGY[1] #f0b84a` | 40° | weapon-energy pickup |
| player_cyan | `CYAN[1] #2fe0f0` | 185° | mid charge, player tech, HUD HP |
| heal | `HEAL[1] #17d9cf` | 177° | HP pickup |
| enemy | `ENEMY[1] #ff3d6e` | 345° | anything that damages the player (shots, eyes, sensors) |
| hot | `HOT[1] #ff3b4f` | 354° | hazards (spike tips, void lip, hazard stripes) |

Rule: a saturated (HSV s ≥ 0.35) colour stays ≥ `RESERVED_HUE_GAP 25°` from every mid
tone above; desaturated ones must have v ≤ 0.88 (white is the heart of every shot).
Checked by `tests/hd_kit_test.gd` for: each stage's `fill`, `cap`, `cap_dark`, `accent`;
every key of a track table (`scripts/hd/palettes/*.gd`) starting with `signal`,
`window`, `beacon`, `cap`, `accent`, `trim`; the training towers' window light
(`backdrop.gd`) and every theme's 2.5D prop light (`depth_props.gd PRESETS`), where
near-white is allowed because they are dim. `cap_light` is a hairline highlight: hue
checked, near-white allowed. Allowed saturated hue ranges, in short: 65°–152° and
210°–320°. Red never appears on architecture as "lights" (trim lamps are green). The
kill-zone lip is ALWAYS `HOT` (no palette key: harm reads the same on every stage).
Shots and pickups share families on purpose; they differ by material: pickups are SOLID
(inked, sit on the ground, glint), shots are ENERGY (no ink, trail, halo).

### 2.6 Energy and effects

`HdDraw.energy(ci, pts, ramp, size, heart)` paints the OPAQUE part of one energy body,
back to front: body `ramp[1]` (feather 2 × AA) → lit inner, 0.68 scale toward the heart
(offset `LIGHT × 0.08 size`), `ramp[2]` → heart, 0.36 scale, `ramp[3]` (white), soft
edge 0.14 × size. Everything translucent goes on the additive layer (E1):
`HdDraw.haze` (the silhouette at 0.92 scale in `ramp[1]`, feather 0.55 × size,
alpha 0.45–0.6), `HdDraw.trail` ribbons (`TRAIL_LEN 1.3` × body length, alpha 0 at the
tail), streaks, motes, rings, and the halo.

Numbered rules (code comments cite them):

| # | Rule |
|---|---|
| E1 | **Every energy layer under 0.6 alpha is ADDITIVE** (haze, ribbons, streaks, motes, rings, bloom, the whole charge aura). Alpha-blended low-alpha amber over the navy wall turns khaki/grey. In code: the opaque part is `HdDraw.cached(self, ...)` on the node; the translucent part is `HdDraw.cached(layer, ...)` inside the painter of `HdDraw.glow_layer(self, painter, false)`; the halo is `glow_layer(self, painter, true)` (behind). |
| E2 | Translucent tints use the LIGHT end of the ramp (`ramp[2]`, `ramp[3]`); `ramp[1]` only at ≥ 0.6 alpha (wide ribbons, haze). Sparks and streaks: head `ramp[3]`/white, tail `ramp[2]` (energy) or the deep fire tone (debris). |
| E3 | A dim warm additive layer over navy still reads grey: whatever is still on screen after 40 % of an effect's life is either bright (≥ 0.6) or gone. No lingering translucent discs or rings; burst halos are gone at half life. |
| E4 | Halo = `HdDraw.glow`: colour `ramp[1]`, falloff of `HdDraw.soft_tex` (1 → 0.55 at 25 % of the radius → 0.14 at 60 % → 0 at the rim, about quadratic), alpha = a glow level below, radius `HALO_SCALE 2.0` × core radius, capped at `HALO_MAX 16`; none for cores under 1.5 wu or lives under 0.1 s. |
| E5 | Fire puff = cel layers, not a smooth blob: rim disc r at fire(heat + 2.2), body 0.78 r at fire(heat + 1.4) offset `LIGHT × 0.15 r`, lit lobe 0.5 r at fire(heat + 0.6) offset `LIGHT × 0.32 r`, white heart (0.1–0.3 r, offset 0.42 r) while heat < 1.1; soft edges 0.12 r + 0.15; heat = 2.7 × the puff's own life (white → yellow → orange → red). `fire()` samples `HdStyle.FIRE` smoothly. Normal blend. |
| E6 | Smoke is LIGHTER than the back wall (`SMOKE_T` `#3c384e` shadow, `#5a5470` base, `#8c86a2` lit lobe; desaturated violet-grey), same cel layers as fire (base 0.8 r, lit lobe 0.42 r at 0.32 r toward LIGHT), normal blend, translucent; smoke darker than the wall vanishes on navy. |
| E7 | No reticles: never a thin ring with ticks, or with rays ending on it. Rings stay inside the ray heads and vanish first. |

Buster tiers `ENERGY_TIER` [body length, halo radius, sparks]: tap `[7, 5, 0]` amber
prism dart; mid `[10, 8, 3]` cyan hex gem with a turning partial hex ring; full
`[24, 14, 6]` prism lance with two swept crest blades and six streaks. The buster's
signature is the PRISM / HEX: faceted heads, hex flashes and hex motes (muzzle, spark,
aura). Enemy energy: `ENEMY` ramp, a spinning 8-point star silhouette with a deep
`ENEMY[0]` rim (spiky = harmful), halo r 6, ribbon trail on the additive layer.

Glow levels (alpha at the halo's centre): ambient `0.25`, active device / pickup
`0.45`, shot `0.7`, burst `0.9`. Backdrop beacons stay ≤ ambient.

**Effect timing** (k = 0..1 over the life; frames are cached meshes, `HdStyle.FX_FPS 30`
for loops; "add" = additive layer, "norm" = normal blend):

| Effect | Life | Cached frames | Timeline (k) and curves | Layers |
|---|---|---|---|---|
| Buster shot | until hit | 1 body + 8-frame loop (0.27 s) | ribbon wobble sin(2π f/8) | body norm; haze, ribbons, streaks, hex ring, motes, glint add; halo add r 5 / 8 / 14 at 0.7 (full: + glow line r 5 at 0.4) |
| Muzzle flash | 3 strip frames at 18 fps ≈ 0.17 s | 6 | hex body until k 0.7, shrinks 35 %; cone + 4 rays grow ×(0.8 + 0.5k), fade 1 − k | body norm; bloom, cone, rays, sparks add; halo r 6.5 (full 9) × (0.8 + 0.4k), 0.7 × (1 − k) |
| Charge aura | loop 1 s | 30 (+30 glint frames at full) | rings turn 1 (mid) / 2 (full) turns per s, opposite ways; ground glow pulses 2 / 4 Hz, alpha 0.32 + 0.18p / 0.5 + 0.3p; motes 7 / 10 converge (r 19 → 3, ease-in); rising particles 6 / 9; full adds side flares and a crown glint ("reduce flashes" turns the glint off) | all add (E1); halo r 13 / 16 at 0.2 / 0.3 + 0.1 pulse. Scaled so the ground ring sits on the feet (`HdFx.AURA_FEET 17.5`, `fx_overlay.gd`) |
| Hit spark (enemy struck) | 0.16 s | 10 × 3 variants | flash k < 0.4 (hex body + bloom + 4-point glint); thin ring k 0.05–0.45 (0.8 wu fade inward, r 2.5 → 7.5, alpha 0.9 (1 − kr)^1.5); 6 streaks within ±60°, heads ease-out 1 − (1 − k)², reach 12 | body norm; rest add; halo r 4.2 → 7.7, 0.9 (1 − k/0.5)², gone at 0.5 |
| Shot impact burst (size ≤ 7) | 0.15–0.2 s | 24 × 3 variants per tint | flash k < 0.35; bloom + glint k < 0.3; ring k 0.03–0.25 r (0.45 → 1.05) size; 6 rays to (0.6 + 1.2–2.0 ease) size | as hit spark; halo r min(1.8 size, 16), gone at 0.45 |
| Blast (size 8–22) | 0.35 s (enemy death) | 24 × 3 variants, built at size 16 and scaled | flash k < 0.12 (radial white → yellow r 1.2 size + 4-point star 1.5 size); puffs 5 starting 0.06 apart, grow ease-out over their first third, shrink smoothstep(0.4, 0.92); heart bleed (add, 1.5 r) while heat < 1.8; wide ring k < 0.2 (fire[2], 0.4 (1 − kr)², radius (0.45 + 1.25 ease) size) and thin ring k < 0.16 (fire[1], 1 − kr³, 1 wu, radius (0.5 + 1.4 ease) size), ease = 1 − (1 − k)²; 8 debris streaks fading smoothstep(0.45, 0.7), 1.5 ± 0.45 wide, lengths (0.12–0.52) size × (1 − 0.6k), white head / deep tail, gravity 0.6 size k²; 7 embers after 0.3, cooling, flicker 1 frame in 4; 4 smoke puffs from 0.22 + 0.07 i, rising 0.85 size, r 0.2 → 0.46 size, alpha 0.95 smoothstep(0, 0.18) (1 − sk^1.6) | puffs + smoke norm (E5, E6); flash, bleed, rings, debris, embers add; halo r min(1.5 size, 16), 0.9 (1 − k/0.5)², gone at 0.5 |
| Big burst (`big`) | 0.9 s | 24 × 3 | as blast with 7 puffs (0.05 apart, reach × 1.25), 10 debris, 10 embers, 6 smoke puffs | as blast |

**Explosion size tiers** (`explosion.gd size`; a blast's puffs reach about 1 × size
from the centre, its rings about 0.9 × size before they vanish): shot impact 5–7 (sparks, no fire), breakable block 9, enemy death
12 (default), heavy enemy / boss attack 14–22, boss or player death `big` (30). New
explosions pick a tier; no other sizes.

**Pickups** (SOLID, inked, `drop.gd`): HP pill 10 × 7.6 wu (radius 3.2), energy cell
8.4 × 9 wu plus a 5.2 × 2 cap; they sit on the ground (no bob); a 4-point glint
(r 1.8) crosses the body during the first third of every 1-s loop; halo r 7–8 at
`GLOW_ACTIVE` × (0.75 + 0.25 pulse), 1 Hz; blink (visible / hidden every 1/12 s) in the last 2 s of its 7-s life.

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

Example (`docs/hd/walker_pickups.png`): walker = faceted carapace in three tones with
two seams (ink line + lit lip), vent grille, riveted skirt band, sensor housing with
visor and eye; an inked belly housing with two hip discs; four legs (the far pair a
tone darker, offset back), each an inked thigh plate with a lit top edge and shadowed
underside, an inked knee joint (disc, lit cap, pin), a piston shin (inked sleeve +
rod with a highlight line) and an inked foot pad whose sole is the ground line when
planted. 12 leg frames × hit flash = 24 meshes. Turret = base, dome, eye and ONE
barrel mesh per recoil step turned by its transform (mirrored when it points left so
its lit edge stays on top): 14 meshes, not one per aim. Rotate by transform anything
whose shading survives rotation; bake per angle only what does not.

### 2.8 Readability order

Brightest / most saturated first: player shots and enemy shots > hazards > pickups >
enemies > walkable caps > solid walls > back wall > backdrop. Backdrop: three tower
layers in three value steps (far lightest and haziest), a cool horizon glow, no bright
horizontal lines (they read as floors), lit windows pale blue-white `#aab4dc` (never
cyan), one hero landmark per backdrop tile (setbacks, rooftop plant, lattice antenna
with a soft beacon, a lit crown edge as its brightest part). Kill-zone voids never get
a light line on top: the hazard lip is a `HOT` glow hanging DOWN with downward chevrons.

## 3. Palettes

`scripts/hd/hd_palette.gd` (`HdPalette.P`) holds one dictionary per tileset —
`training, trim, prism_gecko, gravity_albatross, solar_fennec, cryo_narwhal,
terra_pangolin, pulse_cicada, final_eden_core, ice` — with keys
`fill, dark, light, hi, cap, cap_light, cap_dark, accent, back, void, glass, pattern,
cap_style` (no `void_edge`: the lip is always `HOT`). The file is T1's. Every other
track keeps its own colour table in `scripts/hd/palettes/<area>_t<N>.gd`
(`devices_t2, fx_t3, enemies_t4, bosses_t5, ui_t6, backdrops_t7`, each
`const P := {theme: {...}}`) and reads it with `HdPalette.pick(P, theme)` (falls back
to `"training"`). `HD_STAGES` lists the themes whose HD atlas is baked; any other theme
renders exactly as before (1x, nearest). The table in §2.4 is the current data; it is
legal (bands and hues), so a track restyling a stage starts from a passing test.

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
- `tools/hd/bake_world.gd` — training/trim tilesets (16 × 6 cells: rows 0–3 tiles,
  row 4 macros `MACROS`, row 5 back wall), spikes (hazard plinth), catwalk. Run
  `godot --headless --path game -s res://tools/hd/bake_world.gd` (≈6 s), then
  `godot --headless --path game --import`.
- `tools/hd/hd_bench.gd` — per-painter redraw cost, headless:
  `godot --headless --path game -s res://tools/hd/hd_bench.gd` (µs per redraw, median
  of 120 frames, 20 instances, plus the one-time bake in ms).

### Runtime side

- `scripts/hd/hd_tex.gd` — `HdTex.get_tex(path)`: cached CanvasTexture with
  `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`, tagged with meta `hd_atlas`; `HdTex.is_hd(tex)`
  is true only for those; `HdTex.tileset(theme)` (null when not HD); `HdTex.cell_src`;
  `HdTex.retain(keep)` drops cached tileset atlases not in `keep` (called at stage
  build, so only the current stage's tileset, trim and ice atlases stay resident).
- `scripts/hd/hd_draw.gd` — `HdDraw`, static, world units:
  - **`cached(ci, key, painter, xform, modulate)`** — the default for anything redrawn
    every frame. `painter.call()` makes HdDraw shapes (with a null canvas item) ONCE per
    key into an ArrayMesh; later calls are one `draw_mesh` (≈2–5 µs). Animate by
    quantising time to `HdStyle.FX_FPS 30` frames and putting the frame in the key; keep
    floats out of keys. Past `MESH_CACHE_MAX 6000` meshes the least recently drawn
    quarter is dropped (LRU, never a clear-all). Painters are `static func paint_x(args...)`
    bound with `.bind()`.
  - **prewarm**: `prewarm(entries)` queues `[key, painter]` pairs, `prewarm_step(usec)`
    bakes until the budget is spent, `is_cached(key)`, `cache_size()`.
  - shapes: `poly(pts, col, feather)`, `poly_o`, `disc`, `disc_o`, `ring`, `line`,
    `line_o`, `rect`, `rrect`, `rrect_points`, `ngon(pos, r, n, angle, stretch)`,
    `core`, `streak(tail, head, w, col, centre)`, `star`, **`trail(pts, w, col)`**,
    **`strip(pts, w, col, closed)`** (constant-width band with no overlaps: safe on the
    additive layer), `arc_pts(pos, rx, ry, a0, a1, tilt)`, **`radial(pos, r, stops,
    squash)`** (radial gradient disc, `stops = [[t, Color], ...]`), **`ring_grad(pos, r,
    inner, col, outer)`** (soft shock front), **`energy(pts, ramp, size, heart)`**,
    **`haze(pts, ramp, size, alpha)`** (§2.6).
  - light: `glow`, `glow_line`, `glow_layer(owner, painter, behind)`, `additive()`.
  - `begin(ci)` / `end(ci)`: batch uncached shapes into one draw command; must pair on
    the same canvas item in the same frame (a mismatch is a `push_error` and the stale
    batch is dropped); `cached` inside the pair is an error.
  - `actor_art(owner, painter)` / `redraw_art(owner, art)` (§6).
- `scripts/hd/hd_prewarm.gd` — `HdPrewarm.attach(level)` (level.gd calls it at the
  end of `_build`): queues every painter in `SOURCES` (player effects, explosions,
  sparks, enemy pellets, drops) and in `ENEMY_SOURCES` for enemy scripts the map
  spawns, bakes them 3 ms per frame, frees itself, and calls `HdTex.retain`. A script
  joins by giving `static func prewarm_entries() -> Array` (exactly the keys it draws)
  and one line in a table.
- `scripts/fx/hd_fx.gd` — `HdFx`: painted replacements for the muzzle / charge strips
  (cached frames: muzzle 6, aura 30 per 1-s loop).
- `scripts/fx/fx_overlay.gd` — T3's seam inside the player visual: the charge aura
  child (scaled to the figure) and the fist light (`update_charge`, `draw_fist`).

```gdscript
const LOOP := 8
var _add: Node2D

func _ready() -> void:
	_add = HdDraw.glow_layer(self, _draw_add, false)   # E1: translucent layers

func _draw() -> void:
	_add.queue_redraw()
	var f := int(_t * HdStyle.FX_FPS) % LOOP
	var xf := Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO)
	HdDraw.cached(self, ["my_orb"], paint_orb, xf)                          # opaque body

func _draw_add(ci: CanvasItem) -> void:
	var f := int(_t * HdStyle.FX_FPS) % LOOP
	HdDraw.cached(ci, ["my_orb_add", f], paint_orb_add.bind(f), Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO))

static func paint_orb() -> void:
	HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, 3.0, 6), HdStyle.CYAN, 3.0)

static func paint_orb_add(f: int) -> void:
	HdDraw.trail(null, PackedVector2Array([Vector2(-9, 0), Vector2(0, 0)]), 3.0, Color(HdStyle.CYAN[1], 0.8))
	HdDraw.haze(null, HdDraw.ngon(Vector2.ZERO, 3.0, 6, f * TAU / 48.0), HdStyle.CYAN, 3.0, 0.5)

static func prewarm_entries() -> Array:   # + one line in HdPrewarm.SOURCES
	var out := [[["my_orb"], paint_orb]]
	for f in LOOP:
		out.append([["my_orb_add", f], paint_orb_add.bind(f)])
	return out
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

- **Level drawing**: `level.gd` keeps every rule about what is where and, behind `_hd`
  (set in `_build` when `HdTex.tileset(theme)` exists), only delegates one line per
  role: architecture to **`level/level_tiles_hd.gd`** (T1: `draw_tile`, `draw_back`,
  `draw_window`, `draw_prop`, `draw_void`, `draw_catwalk`, `draw_pane`, lamp cones on
  one additive `HdLights` node right above the back chunks), devices and hazards to
  **`level/level_devices_hd.gd`** (T2: `draw_spikes`; `draw_gate`, `draw_mirror`,
  `draw_water` are already called by level.gd and return false = "not converted, draw
  the 1x art"; T2 draws and returns true). Ice cells go through `draw_tile` with the
  `ice` atlas as soon as T1 bakes `art/hd/tiles/ice.png` and adds `ice` to
  `HD_STAGES`. **No track edits level.gd.** Both seam files hold a reference to the
  level and read its helpers (`cell`, `is_solid`, `_looks_solid`, `_surrounded`,
  `back_glyph`, `has_back_wall`, `_codes`, `_back_kind`, `_back_edges`, `back_lines`,
  `_post_ground`, `_hd_pal`, `_tileset`).
- **Sprite strips**: add a name to `HdFx.PAINTED` and a painter case in `hd_fx.gd`.
- **Player visual effects**: `sprite_visual.gd` calls `fx_overlay.gd` (T3); T9 owns the
  rest of `sprite_visual.gd`.
- **Actors** (enemies, bosses, their shots, drops): the Actors CanvasGroup shader
  outlines and bevels flat art; HD art carries its own, so it is drawn outside the
  group on `ActorsHd` via `HdDraw.actor_art(self, _paint)` + `HdDraw.redraw_art(self,
  _art)`. Ordering: ActorsHd is the level child right after `Actors`, so HD actors
  draw over every 1x actor and under the player and the player's shots; among HD
  actors, tree order (spawn order); the art follows its owner's visibility. A node
  that needs to sit above everything else on its own uses `z_index 20` (lifts it out of
  the group shade; enemy shots and explosions do this). Frozen tint: `_draw_frozen_on(ci)`.
- **Player shots**: `player_shot.gd` neutral buster path calls `_draw_hd_buster`; other
  kinds still go through the old path — T3 adds HD per kind.
- **Prewarm**: one line per painter script in `hd_prewarm.gd` `SOURCES` /
  `ENEMY_SOURCES` (append only; each track adds its own lines).

## 7. Performance budget (measured)

**Where the cost was.** The first HD pass (f070d69) doubled frame time in busy
scenes. The cause was CPU, not GPU fill: every shot, spark, explosion, drop, enemy and
the HUD rebuilt its feathered polygons in GDScript in `_draw` every frame.
`tools/hd/hd_bench.gd`, µs per redraw (20 instances, median of 120 frames):

| painter | first HD pass (f070d69), uncached | now, cached (load avg 35–40) |
|---|---|---|
| HUD (all gauges) | 2357 | 192 (53 on a quiet machine) |
| walker / turret | 823 / 1022 | 9 / 16 |
| explosion (size 9 / 22) | 271 (22) | 5 / 6 |
| buster tap / mid / full | 158 (full) | 8 / 9 / 8 |
| enemy shot / hit spark / drop | 40–200 | 4 / 5 / 8 |
| muzzle / charge aura | — | 18 / 22 |

Halos are NOT the cost: `--hd-nohalo` on the stress scene gave wall 5.62 vs 5.44 ms
with halos (same within noise; previous round).

**Mesh bakes and prewarm.** A cached mesh bakes the first time its key is drawn:
0.02–1.7 ms each on a quiet machine (walker 1.7, full aura 1.3, blast 0.7; several
times that under load). `HdPrewarm` bakes the whole stage set at load instead:
711 shared meshes (buster, muzzles, both auras, blast and spark variants, enemy
pellets, drops; 330,041 vertices ≈ 8 MB of vertex buffers at 24 B per vertex) plus
24 walker and 14 turret meshes when the map spawns them. Measured on a quiet machine
(previous round, 749 meshes): ≈ 0.26–0.28 s in all, the worst single mesh 2.4 ms, so at
3 ms per frame the set is ready ≈ 90 frames (1.5 s) after the stage loads, during the
"READY" banner. Under load average 40 (other agents on all 10 cores) the same set took
4.6 s and single bakes stalled 100–400 ms (the OS descheduled the process; the
vertex counts were unchanged): a bake can then still land in a frame, which is why the
prewarm runs at load at all. The biggest families: full aura 60 meshes / 116k
vertices, mid aura 30 / 49k, blast 72 + 72 / 102k, spark burst 144 + 144 / 32k.
The cache holds at most `MESH_CACHE_MAX 6000` meshes (LRU, quarter evicted); a stage
uses under 800, so eviction only happens across many stages and never mid-fight.

**Atlas residency.** `HdTex.retain` at every stage build keeps only the current
stage's tileset, the trim atlas and the ice atlas: at most 3 × 2304×864 RGBA + mipmaps
≈ 3 × 10.6 MB = **32 MB resident** for the world, whatever the play order. Loading an
atlas (PNG decode + mipmaps + upload) costs 35–610 ms under load avg 40 (it happens
in `_build`, while the stage loads, before the first frame); budget ≤ 150 ms per atlas on a quiet
machine, so keep atlases ≤ 2304×864 or split them.

**Wall time**, `hd_shots --hd-set=perf`, 2940x1846, vsync off, 840 measured frames after
the stage's prewarm has finished, one scene per process, pre-HD and now interleaved
(n = rounds averaged). **This round ran under load average 40–69 (other agents on all
10 cores)**, so every number is about 1.7–1.9× the quiet-machine value and ±1.5 ms is noise;
compare rows of the same scene, not across tables. "stress" adds an explosion + spark
every 6 frames and a drop every 30; "natural" is normal play (running, jumping, firing;
the boss fights on their own).

| scene | build | wall avg / p50 / p95 / p99 ms | cpu avg | draw calls | tex MB | runs: wall avg of each |
|---|---|---|---|---|---|---|
| showcase stress | pre-HD (a0e63dc) | 9.62 / 8.57 / 15.85 / 22.76 | 9.01 | 378 | 77.6 | 4: 8.58, 8.60, 12.38, 8.94 |
|  | **now** | **11.71 / 10.35 / 19.74 / 33.70** | 11.03 | 542 | 98.2 | 4: 10.02, 12.16, 15.19, 9.48 |
|  | now, `--hd-nohalo` | 10.93 / 10.27 / 14.76 / 25.51 | 10.38 | 514 | 98.1 | 2: 11.53, 10.33 |
| showcase natural | pre-HD (a0e63dc) | 9.93 / 8.64 / 17.77 / 30.15 | 9.22 | 363 | 77.6 | 2: 10.99, 8.87 |
|  | **now** | **10.41 / 9.88 / 14.48 / 24.13** | 9.98 | 516 | 98.2 | 2: 11.52, 9.30 |
| boss solar_fennec natural | pre-HD (a0e63dc) | 10.06 / 9.44 / 14.81 / 21.26 | 8.79 | 496 | 92.7 | 2: 11.18, 8.94 |
|  | **now** | **10.38 / 9.71 / 16.54 / 23.12** | 9.19 | 510 | 92.7 | 2: 11.97, 8.79 |
| boss terra_pangolin stress | pre-HD (a0e63dc) | 14.09 / 13.01 / 20.52 / 37.51 | 12.09 | 1166 | 93.3 | 2: 16.10, 12.08 |
|  | **now** | **12.04 / 11.54 / 16.25 / 19.98** | 11.01 | 1206 | 93.4 | 2: 12.52, 11.57 |

Reading it: on the stress showcase now is +2.1 ms on the mean and +1.8 ms on p50 over
pre-HD, but the four runs of each build overlap (8.6–12.4 vs 9.5–15.2 ms) and the run
with the highest load (round 3, load 65–69) carries most of the gap; scaled to a quiet
machine that is about +1 ms, inside the +1.5 ms budget below, and the previous round
measured +0.2 ms on a quieter machine. Halos are not the cost (`--hd-nohalo` is within
noise of now). Natural play and the boss rooms are within noise of pre-HD (terra
stress came out faster). **Re-measure on a quiet machine before T3 adds effects.**

Prewarm in these runs: 35–72 frames (0.24–1.08 s) of the showcase scene were still baking
when measuring would have started (the rest baked while the scene was set up); the boss
rooms were done before.

Previous round, quieter machine (load average 6–20), same method but measuring from the
first frame, with the first HD pass (f070d69, before mesh caching) as a third build:

| scene | pre-HD (a0e63dc) | first HD pass (f070d69) | f44630d |
|---|---|---|---|
| showcase stress | 5.10 / 4.93 / 6.08 / 8.88 | 10.91 / 11.11 / 14.32 / 16.27 | 5.31 / 5.12 / 6.82 / 8.08 |
| showcase natural | 4.37 / 4.12 / 5.87 / 7.86 | 3.99 / 3.70 / 5.36 / 6.73 | 4.46 / 4.22 / 6.15 / 6.95 |
| boss solar_fennec natural | 3.98 / 3.94 / 5.21 / 5.92 | 7.51 / 7.62 / 11.23 / 13.44 | 5.60 / 5.41 / 7.96 / 9.24 |
| boss terra_pangolin natural | 9.53 / 9.15 / 12.32 / 17.80 | 14.96 / 15.25 / 19.24 / 27.10 | 10.52 / 10.19 / 13.79 / 18.01 |
| boss terra_pangolin stress | 6.65 / 6.45 / 9.00 / 10.83 | 10.77 / 11.49 / 14.74 / 17.38 | 6.54 / 6.38 / 8.13 / 10.36 |

(Boss rooms load their own stage tileset, still 1x: the gap to pre-HD there is the HD
player effects, shots and HUD.) Raw lines: `perf.txt` of each run.

**Where the remaining gap is.** Draw calls: showcase 380 → 550 (each explosion and spark
is three canvas items: opaque body, additive layer, halo; every HD actor is drawn on
`ActorsHd` outside the batched group). The GDScript side of the effects is small
(`hd_bench`: one of each painter 317 µs in all under load, ≈ 140 µs on the quieter machine of the previous round).

**Texture memory** depends on the window (the canvas and its buffers scale with it):
showcase pre-HD 77.6 MB → now 98.2 MB at 2940x1846 (+20.6 MB: the training + trim
atlases, 2304×864 RGBA with mipmaps ≈ 10.6 MB each); the atlases cost the same in any
window. Boss rooms: +0.1 MB (their tilesets are still 1x).

**Repository.** Files at this commit: `art/hd` 4 PNGs, 134 KB (training 60 KB, trim
66 KB, spikes 5 KB, catwalk 3 KB); `docs/hd` 24 crops, 3.5 MB; code, tests and this document:
62 text files changed over a0e63dc, +5,643 / −286 lines. The branch's history adds 8.9 MB of blobs over a0e63dc (7.2 MB of it is
`docs/hd` crops re-captured in several rounds); squash the branch when it lands to keep
only the final 3.6 MB.

**Budget per track** (2940x1846, measured interleaved with the previous commit on the
same machine, quiet if possible):

| | budget |
|---|---|
| redraw cost (`hd_bench`, quiet machine) | shot / spark / drop ≤ 40 µs, enemy ≤ 80, boss ≤ 200, HUD ≤ 400 |
| frame | wall avg ≤ pre-HD + 1.5 ms and p99 ≤ 16 ms (quiet machine) on the stress showcase and on a boss room of the track's stage |
| draw calls (whole frame) | stress showcase ≤ 650, terra_pangolin room ≤ 1300 |
| draw calls per element | effect / shot / pickup ≤ 3 canvas items (opaque, additive, halo); enemy ≤ 3 + 1 per extra moving part; boss ≤ 12; HUD ≤ 30 in all; backdrop ≤ 1 per painter layer, ≤ 12 per backdrop; architecture: the chunked tile layers and one `HdLights` node, never one item per tile |
| textures | ≤ 16 MB per new atlas; world resident ≤ 32 MB (§7 atlas residency); a track's own atlases ≤ 16 MB resident |
| prewarm | ≤ 2 ms per mesh (quiet), ≤ 300 meshes per enemy kind, whole stage set ≤ 1,500,000 vertices (`hd_kit_test`) |

Rules: anything redrawn every frame goes through `HdDraw.cached` with frame-quantised
keys and is prewarmed; share `HdDraw.additive()` (one material keeps batches together);
`begin/end` only for one-off or layout-time drawing; backdrop painters redraw on layout
only (`backdrop_test test_cost`); no per-frame Image work.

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
  (`open`, `showcase`, `fx`, `scroll`, `perf` with `--hd-scenes=`, `--hd-natural`,
  `--hd-nohalo`; `--hd-bloom` for the bloom comparison; `--hd-nohelp` hides the HUD's
  control help line for clean reference crops). Never fullscreen. `--view=1536x864` and
  `--view=1764x1108` (the "medium" preset, the smallest window on the target) check
  minification. The `perf` set needs a window (run headless it never finishes); run
  one scene per process and interleave the builds being compared.
- Showcase map: `tools/hd/showcase.txt` (every training role, both sides of the
  interior/exterior; not a stage, no `@id`). Effect sheet: `tools/hd/fx_sheet.txt`
  (`--hd-set=fx`: the blast at 7 points of its life, the big burst at 4, sparks, walker
  frames, drops, the full and mid charge auras, over plain back wall). A track adds its
  own rows to the fx set for the effects it converts.
- Crops: `godot --headless --path game -s res://tools/hd/crop.gd -- /abs/in.png
  /abs/out.png x y w h [scale]`, side-by-side `-- --pair /abs/a.png /abs/b.png
  /abs/out.png x y w h [scale]`, reference marks `-- --annotate /abs/in.png /abs/out.png
  "m:x,y,n;a:x0,y0,x1,y1;b:x0,y0,x1,y1,n"` (numbered marker, arrow, measurement
  bracket; legends in §11). **Absolute paths only.**
- Before/after: extract the previous commit (`git archive <commit> game | tar -x -C
  /scratch/dir`), import it, capture the same set, compare pairs of the same frame. Look
  at every capture at 100% before calling it done.

## 9. Do / don't

Do: ink outline on every solid thing; 2–3 tones + highlight; light from the upper left;
fractional-unit positions (no 1-unit blocks); translucent energy on the additive layer
(E1); halos on the additive layer; cached meshes with frame-quantised keys, prewarmed;
mipmapped linear textures with padded cells; keep backdrops dark and calm; keep the
1x path working for themes not yet in `HD_STAGES`; pick explosion sizes from the tiers.

Don't: change collision, timings or the map format; draw HD art inside the Actors
CanvasGroup; use red/magenta for player-owned energy; alpha-blend low-alpha energy
(it greys out); leave translucent discs or rings on screen past 40 % of an effect's life;
draw reticle-like rings (E7); draw smoke darker than the wall; add bright horizontal
lines to backdrops; put full-cell X braces or dark holes in solid ground (G9); create
Images per frame; change `default_texture_filter`; commit `override.cfg`; leave
`PixelArt` (unit-grid) drawing in an element you converted; edit `level.gd`.

## 10. Track split (disjoint file ownership, with seams)

Every file (or, in the shared files at the bottom, every named function or table) has
ONE owner. Tracks do not talk to each other, so nobody waits for anybody: a track that
needs a helper writes it as a private static function in a file it owns. The kit
(`scripts/hd/hd_style.gd`, `hd_draw.gd`, `hd_tex.gd`) is FROZEN for every track during
the parallel phase; after the tracks land, T1 promotes helpers two or more tracks wrote
into the kit in one merge commit.

| Track | Scope | Owns |
|---|---|---|
| T1 kit + architecture | other eight tilesets, back layer, voids, catwalks, panes, cover, ice atlas; the kit after the merge | `scripts/hd/{hd_style,hd_draw,hd_tex,hd_palette,hd_prewarm}.gd` (frozen during the parallel phase except `hd_palette.gd` and the prewarm tables, see below), `tools/hd/*` (`vec_raster, atlas, bake_world, hd_shots, crop, hd_bench`, `showcase.txt`, `fx_sheet.txt`), `scripts/level/level_tiles_hd.gd`, `level/level_chunk.gd`, `level/cover.gd` drawing, `art/hd/tiles/*`, `art/hd/props/*`, `tests/hd_kit_test.gd`, `main.gd` `--hdshots` branch |
| T2 devices + hazards | spikes, gates, doors, mirrors, water, lasers, movers, switches, checkpoints, goal, capsules, crumble/blink/breakable, electric floor, drops | `scripts/level/level_devices_hd.gd`, `level/{gate,laser,mover,switch,checkpoint,goal,pickup,crumble_block,blink_platform,breakable,electric_floor,damage_zone,one_way,drop}.gd` drawing, `palettes/devices_t2.gd`, `art/hd/devices/*`, `tests/hd_t2_test.gd` |
| T3 shots + effects | every weapon and armor shot of the PLAYER, muzzle, aura, sparks, explosions, dust, afterimages | `combat/{player_shot,weapon_shot,shockwave}.gd` drawing, `fx/{hd_fx,fx_overlay,hit_spark,explosion,afterimage,sprite_fx,armor_fx}.gd`, `art/fx/*`, `palettes/fx_t3.gd`, `tests/hd_t3_test.gd` |
| T4 enemies + bosses 1 | walker, turret, ceiling_turret, flyer, fragment_lambda, prism_gecko, gravity_albatross, solar_fennec, cryo_narwhal, EVERY enemy projectile | those `enemies/*.gd` painters, `enemies/enemy.gd` drawing helpers, `combat/{enemy_shot,prism_orb}.gd` (prism_orb extends enemy_shot: enemy energy has one owner), `fx/pixel_shade.gdshader`, `palettes/enemies_t4.gd`, `art/hd/enemies/*`, `tests/hd_t4_test.gd` |
| T5 bosses 2 | terra_pangolin, pulse_cicada, arca, shared boss drawing | those `enemies/*.gd` painters, **`enemies/boss_base.gd` (only T5 edits it)**, `palettes/bosses_t5.gd`, `art/hd/bosses/*`, `tests/hd_t5_test.gd` |
| T6 UI | HUD, menus, portraits, boss cut-in, title art | `ui/*.gd` (all of `hud.gd`), `level/backdrops/title.gd`, `art/portraits/*`, `palettes/ui_t6.gd`, `tests/hd_t6_test.gd` |
| T7 backdrops | every stage backdrop and the backdrop engine | `level/backdrops/*.gd` except `title.gd` (including `batch.gd`, `painter.gd`, `theme_base.gd`, `training.gd`, `depth_props.gd`), `level/backdrop.gd`, `level/backdrop_set.gd`, `palettes/backdrops_t7.gd`, `tests/backdrop_test.gd` |
| T8 ECLIPSE | final boss at HD | `enemies/eclipse.gd` and its art (`art/characters/eclipse/*`) |
| T9 characters | player / partner sprites | `art/characters/*` except `eclipse/` (+ `.import`), `player/sprite_visual.gd` except the two `_fx_overlay` call lines, `player/preview_puppet.gd`, `player/sprite_flash.gdshader` |

Shared files, owned per function or table:

- `level/level.gd`: frozen for every track (logic belongs to the level-building effort;
  the HD seams are already in place: `_build` HD block, `_draw_tile`, `draw_back`,
  `_draw_void`, `_draw_catwalk`, `_draw_pane`, `_draw_spikes`, `_draw_gate`,
  `_draw_mirror`, `_draw_water`, the `HdPrewarm.attach` line).
- `enemies/enemy.gd`: T4 owns the drawing helpers (`_draw_frozen_on`, shading helpers);
  T5 and T8 CALL them, never edit them; a boss that needs a variant writes its own.
- `scripts/hd/hd_prewarm.gd`: T1 owns the code; `SOURCES` / `ENEMY_SOURCES` are append-only
  tables where each track adds the lines for its own scripts (one line each).
- `scripts/hd/hd_palette.gd`: T1 only. Other tracks: their `palettes/*_t<N>.gd`.
- `tests/run_tests.gd`: frozen except `test_*` functions that assert texture sizes or
  1x drawing of an element the track converted; each track edits only those it names in
  its commit. New checks go in `tests/hd_<track>_test.gd`.
- `fx/pixel_art.gd`: frozen (1x paths still use it; converted elements stop calling it).
- `player/sprite_visual.gd`: T9, except the two `_fx_overlay` lines (T3).
- `tools/hd/hd_shots.gd`: T1; a track that needs a capture row adds it in its own
  test or asks for it in its report (the fx set is a reference, not a gate).

**T9 character polish** (noticed in the captures; `docs/hd/ix_100.png`):
1. IX is the softest thing on screen: 2–3 texels/wu magnified with linear filtering,
   so outlines are 3–4 px of blur next to crisp 4-px world ink. Target: `ACTOR_DENSITY 8`
   texels/wu, mipmaps on with 8-texel extruded padding per frame cell,
   `LINEAR_WITH_MIPMAPS` via `HdTex`, ink `OUTLINE` at that density (4 texels).
2. Heads: the helmet is a round dome with big round eyes; the art direction is an
   angular helmet with a V brow and narrowed, scowling eyes (design sheet). Measure head
   and face size against the sheet at sprite scale.
3. Armour highlights are soft blobs; the world uses crisp `DETAIL` highlight lines on
   lit edges (§2.2): match that on shoulder, chest and shin plates.
4. SABLE / ECHO (vector, rasterised by `hd_raster.gd`) to the same density and ink.
5. Afterimages and the hit flash read the character atlas: check them at the new
   density (T3 owns afterimage.gd; T9 hands over the frame API unchanged).

**Known mixed elements** (1x next to HD until their track lands): character sprites
(T9), boss portraits and the cut-in (T6), the HUD core-gauge ticks and boss name text
(T6), weapon / armor shots other than the buster (T3), every enemy except walker and
turret (T4/T5), gates, doors, lasers and other devices (T2), the other 8 tilesets (T1)
and backdrops (T7).

## 11. Crops in docs/hd (reference, 100% device pixels unless noted)

Magenta numbered marks are drawn by `crop.gd --annotate`; legends:

| file | what | marks |
|---|---|---|
| `tiles_spikes_catwalk.png` | showcase A, 1000×1006 at 100%: walls, cap, spikes, catwalk, bay, aura, three buster tiers, HP pill | 1 walkable cap band (bracket: its 15-px thickness) · 2 hazard plinth with HOT stripes under the spike row · 3 service bay: framed lit panel, inset never darker than fill.darkened(0.28) (G9) · 4 catwalk deck + truss · 5 rivets only on detail variants (G3) · 6 vent variant · 7 depth shading in deep interiors (G6) · 8 pickup glint |
| `ground_macros.png` | ground interior, 1600×500: plain cells without rivets, macro pieces, bolt strips, no X braces | — |
| `back_props.png` | back wall, lamps with additive cones, pipe run, glass pane | — |
| `void_lip.png` | kill-zone void: HOT lip glow hanging down with downward chevrons, no light line on top; drops above | — |
| `shots_tap_mid_full.png` | tap dart, mid hex gem, full lance (opaque body + additive haze/ribbons/streaks) | — |
| `enemy_shot_turret.png` | enemy star pellet (deep rim, additive trail), turret with transform-rotated barrel | — |
| `explosion_life.png` | blast (size 14) at k = 0.03 / 0.1 / 0.2 / 0.35 / 0.5 / 0.7 / 0.88 | 1 flash + star · 2 shock rings + debris start · 3 white-hot cel puffs · 4 yellow, rings gone · 5 orange cooling, debris falling · 6 red puffs, smoke rising lighter than the wall · 7 smoke + embers only |
| `explosion_big.png` | big burst at k = 0.05 / 0.2 / 0.45 / 0.75, 50% | — |
| `sparks.png` | hit spark (left 4) and impact burst size 5 (right 4) at k = 0.05 / 0.3 / 0.55 / 0.8: ring inside the ray heads, gone first (E7) | — |
| `charge_aura.png` | full (gold) vs mid (cyan) aura on IX, all additive, ground ring on the feet | — |
| `walker_detail.png` | walker at 300% (nearest zoom of the 100% capture) | 1 lit facet + seam with lit lip · 2 vent grille · 3 riveted skirt band · 4 sensor housing, visor, ENEMY eye · 5 inked knee joint with lit cap and pin · 6 foot pad, sole on the ground line · 7 inked belly housing |
| `walker_pickups.png` | walker leg frames 0 / 3 / 6, hit flash, HP pill, energy cell, 100% | — |
| `hud_gauges_emblem.png` | HUD gauges, portrait frame, weapon emblem | — |
| `backdrop_night_city.png` | training backdrop, 50%: three tower layers, pale `#aab4dc` windows, hero tower with lattice antenna and beacon | — |
| `halo_vs_bloom.png` | left hand-drawn halos (shipping), right `--hd-bloom` | — |
| `scroll_subunit.png` | scroll frames 0 and 5 (sub-unit camera steps): no seams, no bleeding | — |
| `min_1536.png`, `min_medium.png` | showcase at 1536×864 and 1764×1108 (mipmapped minification) | — |
| `ix_100.png` | IX at 100% next to the world (T9 polish list, §10) | — |
| `ba_open.png` | before / after, training opening, whole screen at 50% | — |
| `ba_tiles.png`, `ba_fire.png`, `ba_hud.png` | before / after at 100%: walls and cap; shots and effects; HUD | — |
| `ba_fx.png` | before / after, the blast life row at 50% | — |
