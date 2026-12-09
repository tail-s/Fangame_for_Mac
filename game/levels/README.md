# Stage files

Each stage is one text file in this folder. `main.gd` lists every `*.txt` here that
has an `; @id` line, sorted by `@order`. Lines starting with `;` are comments (or
header and overlay lines, below); the rest is the map, one character per 16 px tile,
top row first. The parser and the lint are `scripts/level/map_format.gd`; the builder
is `scripts/level/level.gd`.

## Format 1 and format 2

Every map written before the level redesign is **format 1** and keeps its behaviour:
rows may differ in length, plain emitters take their phase from scan order, the 80 px
strip above row 0 is walkable, there is no automatic back wall, and lint problems are
only warnings.

`; @format 2` opts a map into the strict rules (every new map uses it):

- Lint problems are **errors**: the parser's are pushed to the log when the map loads;
  the lint tool also checks the built map (device phases, mover sweeps, switch groups,
  spikes and ceiling turrets against their solid, the `@sky_floor` seam, windows) and
  exits non-zero on any error.
- The roof is **sealed** flush with row 0 (underside y = 0): nothing walks or flies
  above the map.
- Nothing depends on scan order: every emitter, mover, hologram and electric floor is
  a `@def` glyph with an explicit `phase=` (a plain `>` cannot carry one: the lint
  rejects it; at run time a device without a phase starts at 0).
- The **back wall** is on by default (`@back auto`).

Both formats: off-map neighbours count as solid for tile masks and depth shade, so walls
run on past the screen edge; the map border below is the kill plane (map height + 48 px).

Lint: `godot --headless --path game -s res://tools/level_lint.gd [-- <stage id | /abs/file.txt> ...]`
(a map with `@alt` lines is linted in both layouts; prints the free glyphs). Today's
eight maps lint with no errors; the only warnings are training's seven capsule digits
(`2`-`8`, no capsule may live in training after the redesign), and each of them gets a
note that it is a format 1 (legacy) map. A map without `; @format 2` that uses any
redesign syntax (`@def`, `;F|`, `;B|`, or a glyph of `- A [ ] * s y r j = W`) is an
error even in format 1: it is a new map that forgot the header.

The level validator (`godot --headless --path game -s res://tools/validate_levels.gd
[-- <stage id | file.txt> ...]`, BIBLE section 4) reads the glyphs as this file defines
them (`tools/levels/glyphs.gd` takes its glyph set and `@def` keys from `map_format.gd`,
and `tests/level_validator_test.gd` compares its roles with `level.gd`), and its check 0
runs this lint on both layouts.

Authoring rules the lint enforces in format 2: no blank or ragged rows, no trailing
whitespace, header lines at column 0, every glyph fixed or bound, one role per glyph,
no digit other than the capsules `1`-`8` and none in training or Eden, overlay lines
directly under a map row and no wider than the map, `^` on a solid below, `A` and `r`
under a solid above, `[` / `]` against a solid on their left / right (off the map
counts as solid).

## Metadata (`; @key value`)

| key | meaning |
|---|---|
| `id` | unique stage id (also the save-file clear flag, tileset, backdrop, music, tank-id prefix) |
| `name` | stage-select title (English, upper case) |
| `desc` | one-line Korean description under the title |
| `order` | sort order on stage select |
| `boss` | `res://` path of the boss script spawned at `K` (see `scripts/enemies/boss_base.gd`) |
| `weapon` | IX special weapon id unlocked when the boss is defeated |
| `hidden_boss` | script spawned at `Y` when `hidden_require` is met |
| `hidden_id` | clear flag for the hidden boss (`eclipse`, `fragment`) |
| `hidden_require` | `bosses:N` (N stage bosses beaten) and/or `+eclipse` |
| `require` | stage locked on stage select until met (same syntax) |
| `final` | `true` for the final stage (its clear plays the ending) |
| `alt` | repeatable: `<glyph> <requirement> <before> <after>` — every `<glyph>` (a free glyph) becomes `<after>` when the requirement is met, otherwise `<before>` (GDD §5-4 cross-stage changes). `<before>` / `<after>` are one glyph each: a fixed glyph or a `@def` glyph |
| `change` | repeatable: `<requirement> <text>` — Korean note shown on stage select (▲) and as a toast on entry when met |
| `format` | `2` for the strict format (above) |
| `def` | repeatable: `<glyph> <base> key=value ...` — glyph definitions (below) |
| `back` | `auto` (default in format 2) or `off`: the automatic back wall |
| `trim` | theme of the atlas for `=` and `&` cover (default `trim`, riveted girders) |
| `sky_floor` | last row that may be exterior sky (default 27) |
| `route`, `shortcut`, `exam`, `beam`, `lethal_budget`, `checkpoint_gap` | read by the validator (`tools/validate_levels.gd`, BIBLE section 4); the engine ignores them |

Requirements: `bosses:N`, `cleared:<stage id>`, `+eclipse` / `+fragment`, joined with `+`.
Cross-stage rule: nothing may exist only in the *before* layout (a boss clear must never
take a reward away), and the required route must not change.

## Tiles (fixed glyphs)

| char | tile |
|---|---|
| `.` | empty |
| `#` | solid (stage material) |
| `=` | trim: solid, drawn from the trim atlas (`@trim`); joins `#` seamlessly |
| `W` | pane: solid, drawn as glass / ice / grille over its own cell's back layer; it shows the sky only where it looks out (a neighbour is exterior), never another cell |
| `-` | one-way catwalk: stood on from above, passed from below, Down + jump drops through; shots, beams and the wall probe ignore it; walkers walk it and turn at its ends |
| `^` | floor spikes (lethal strip: the cell's bottom 8 px, inset 2 px) |
| `A` | ceiling spikes (top 8 px, inset 2 px), hung under the solid above |
| `[` / `]` | wall spikes on the solid to the LEFT / RIGHT (the 8 px next to it, inset 2 px top and bottom) |
| `*` | kill zone: the whole cell is lethal, non-solid, drawn as the stage's void |
| `x` | cracked wall — breaks to Brave / Defense charge shots, Core Drill, SABLE's crush 3rd slash (with line of sight) |
| `f` | fake tile — looks solid, no collision; Ranger IX shows it |
| `o` / `O` | hologram platforms, phase A / B (alternate every 1.2 s) |
| `>` `<` `v` | laser emitters (solid) firing right / left / down |
| `u` | heat vent (solid) firing a flame column up |
| `/` `\` | mirrors that bend laser / flame beams |
| `~` | water — floaty jumps, slow fall |
| `z` | low-gravity zone |
| `\|` | updraft lift — pushes the player up |
| `i` | ice (solid) — slippery ground |
| `e` | electric floor (solid) — charges on a beat and hurts on top |
| `g` | sealed gate (solid) — an `@alt` placeholder target; a `@def` of `g` is a switch gate (below) |
| `s` | switch, group `a` (a `@def` of `s` sets another group) |
| `c` | crumbling floor — falls 0.5 s after you stand on it, returns after 4 s |
| `m` / `n` | moving platform run: slides left-right / bobs up-down (±48 px, 3.2 s) |
| `P` | player spawn |
| `C` | checkpoint (also opens the armor lab with ↑) |
| `G` | goal (stage clear without a boss) |
| `w` / `t` | walker / turret enemy (feet on the cell's bottom edge) |
| `y` | flyer: 2 HP, hovers on a patrol along its row (up to 3 tiles each way, stopping at solids, gates and cover), no gravity, sleeps far off screen |
| `r` | ceiling turret: hung under the solid above, aims into the lower half-plane only and holds fire at a player above its muzzle |
| `j` | hopper (E10, not built yet: spawns a walker, the lint says so) |
| `1`-`8` | armor capsules: brave_1, defense_1, brave_2, defense_2, boost_1, ranger_1, boost_2, ranger_2 |
| `+` | HP-up tank (save id `<stage>_hp_<x>_<y>` unless a `@def` gives `id=`; see "Saves follow the maps") |
| `B` `D` `K` | boss room: trigger, door (closes behind the player), boss spawn |
| `b` `d` `Y` | hidden boss room: trigger, door, spawn |

Every other printable glyph (except digits, space and `;`) is **free**: the letters
`E F H I J L M N Q R S T U V X Z a h k l p q`, the punctuation `! " $ % & ' ( ) , : ? @ _ { }`
and the backtick (the lint tool prints the list).
A file binds a free glyph either with `@def` or as an `@alt` placeholder, one role per
file. A free glyph used without a binding is a lint error (it would be air).

## Glyph definitions (`; @def <glyph> <base> key=value ...`)

Resolved after `@alt`, so a placeholder may turn into a defined glyph. Cells of one
definition form their own devices (two definitions of one base never merge).

| base | keys |
|---|---|
| `m` `n` movers | `axis=x\|y`, `amp=<tiles>` (±), `period=<s>`, `phase=<s>`, `look=ice` (drawing only: a mover is never slippery) |
| `>` `<` `v` `u` lasers, vents | `dir=up\|down\|left\|right`, `on=` `off=` `warn=` (s), `phase=<s>`, `reach=<tiles>` (the beam ends in open air), `cut=<group>` |
| `o` `O` holograms | `group=`, `phase=<s>`, `period=<s>` |
| `e` electric floor | `group=`, `phase=<s>`, `on=` `off=` `warn=`, `cut=<group>` |
| `c` crumble | `delay=<s>` (shake), `respawn=<s>` (`0`: stays down until the level reloads) |
| `w` `t` `y` `r` `j` enemies | `facing=left\|right` |
| `s` switch | `group=<name>`, `persist=1` |
| `g` gate | `group=<name>`, `persist=1` |
| `+` tank | `id=<stage>_<name>` (a stable save id) |

An unknown key, a bad value or a glyph bound twice is a lint error. Phases are seconds
into the cycle at load; a cycle starts with its off time.

**Switches and gates (E6).** A switch fires its group when the player's BODY overlaps
it (any character, the ECHO crawler too); shots, weapons and slashes never do. Then
every gate of the group opens and every device with `cut=<group>` stops, for the rest
of the sortie: the state survives a death and a retry, a stage start or R clears it.
A group declared `persist=1` (on its switch or gate) is also saved
(`shortcuts: {stage: [groups]}`) and loads open on every later visit. A gate is its own
body, drawn with the gate sprite and a cable stub toward its nearest switch; it should
fill its corridor from the floor to a solid ceiling. Beams stop at closed gates; when
a gate opens during play every beam is traced again, so a beam that stopped on it goes
on through (and hits whoever stands in the new stretch).

## Overlay lines

Written directly under their map row, no wider than the map; unlisted cells are `.`.
Their glyphs are their own namespaces (they never clash with the main grid).

- `;F|` **secret cover** (E3): `%` stage material, `&` trim. Each 4-connected region is
  drawn as wall in front of the player, enemies, shots and beams, with no collision. It
  fades in 0.15 s once the player's body overlaps it and stays faded for that life (a
  death brings it back). Ranger IX outlines it in gold. Never over walked floors.
- `;B|` **back wall** (E2b): `.` automatic, `,` plain wall, `:` panel wall, `_` window
  (backdrop shows; not below `@sky_floor`), and props drawn over the wall: `T` column,
  `L` lamp, `=` pipe or rail, `!` cable, `S` shelf or sign.

**Automatic back wall (E2a).** An air cell is *exterior* (the backdrop shows) when it is
4-connected through air to row 0 without leaving rows 0..`@sky_floor`. Only air carries
the flood: solids and cover stop it, and so do cracked walls `x`, fake tiles `f`, gates
`g`, boss doors `D` `d`, crumble `c`, holograms `o` `O` and mover homes `m` `n`. Each of
those shows the sky in its own cell only when it touches exterior air itself (a crumble
span in an outdoor slab, a cracked boulder in the open); a room reached only through
one of them stays an interior. A pane `W` touching exterior air looks out, and passes
that on to the panes it touches (a window of any thickness looks out whole). Every
other air cell and every pane that does not look out gets a back wall (darkened stage
tiles, with a contact shadow along the solids and fake tiles around it, never along
cover: the room behind a cover looks like any other once it fades). An open doorway
into a building lets the sky in: close it with a gate or force walls with `;B|` `,`.
The back layer is worked out once per load and drawn in a few batches per chunk: on
a 320 × 64 map load plus the first frame take about 95 ms with it (86 ms without), on
a 230 × 46 map about 47 ms (43 ms without).

## Saves follow the maps (F5)

Every load makes the save follow the current maps, whatever its version (game.gd
`_follow_maps`), and a second load changes nothing:

- a tile-keyed tank id (`<stage>_hp_<x>_<y>`) that its stage's map no longer places is
  dropped: when a tank moves, or a rewritten map gives its tanks stable `id=` ids, the
  old id goes and the new tank can be taken once;
- the HP bonus is recounted, +2 per collected tank;
- a best time set on an older format of its stage's map is dropped (records carry the
  map format they were set on).

While a stage's map is unchanged nothing of it changes, so the code can ship before the
new maps. Give every tank of a format 2 map an `id=` and never reuse an id for a tank
in a different place.

## Boss rooms

The boss room is the empty area around `K` (or `Y`), bounded by solid tiles and the
door column (a cross probe along K's row and column, not a flood fill). Make it 22 × 11
tiles inside, with solid floor under it, a ceiling above, 3+ solid rows above and below
and 2+ solid columns beyond, one 4-tall door column; keep K's row and column free.

## Metrics (for level design; BIBLE section 2 has the full table)

| quantity | value |
|---|---|
| tile / view | 16 px; 24 × 15 tiles fullscreen (384 × 241), 24 × 13.5 in a 16:9 window |
| body | 12 × 26 px for everyone; ECHO crawler 10 × 12; sprites about 48 px tall |
| corridors | 1 tile = crawl only; 3 tiles = minimum walked space; 4 = minimum required corridor; no 2-tile spaces |
| full jump | 63.3 px (3.96 tiles): required step up 3 tiles at most |
| gaps | walking 4 tiles; dash jump 10 open (required gaps 7 or less, 8 only with a 2+ tile drop); under a 3-tile ceiling 4, under 4 tiles 5 |
| wall kick | any solid face, unlimited: height is gated only by a closed ceiling, a lip of 5+ tiles or lethal tiles |
| hazards | spikes, wall and ceiling spikes, kill zones and the map bottom kill always (through i-frames and rush specials); lasers, vents and electric floors deal 3 and are timing hazards, never gates |
| crumble | falls 0.5 s after being stood on, back after 4 s (it waits while the player is inside); solid from below |
| breakers | SABLE crush: wall face up to 80 px ahead, overhead underside up to 72 px, with line of sight; Brave / Defense charge: band 16-38 px above the feet; Core Drill 128 px |
| movers | amp = (span − width) / 2; the sweep plus 2 rows above it stays clear (lint) |
| wall spikes | a `[` / `]` strip ends at least 96 px above every floor within 1 tile of its wall |
| camera | whole-map limits; feet 28 px below to 26 px above the view centre: blind drops 6 tiles or less |
| checkpoints | solid floor, 3 tiles headroom, 2 clear floored tiles on the left |

Every required path must be clearable with the neutral frame and any character;
armor parts / partners only open optional routes (GDD v0.2 §4-1).
