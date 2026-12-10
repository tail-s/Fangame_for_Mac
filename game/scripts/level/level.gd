extends Node2D
## Builds a stage from an ASCII map. The file format (header lines, map rows, the `;F|`
## and `;B|` overlay lines, `; @def` glyph definitions, the lint) is map_format.gd; the
## full tile legend, the header keys and the metrics are in levels/README.md.
## Solid tiles are merged into as few collision rectangles as possible and drawn from
## baked atlases (tools/bake_tiles.gd) in cached chunks; devices are their own nodes.
##
## The level does not touch save data itself, with one exception: switch groups (E6)
## are remembered in Game for the sortie and, when declared `persist=1`, in the save.
## The caller passes `collected` ids and the `reveal` flag, and listens to the signals.

signal pickup_collected(pickup)
## kind: "main" (B / D / K markers) or "hidden" (b / d / Y markers).
signal boss_triggered(kind: String)
## A switch group fired (E6): its gates opened and its `cut` devices stopped.
signal group_opened(group: String)

const TILE := 16
const Layers = preload("res://scripts/core/layers.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const MapFormat = preload("res://scripts/level/map_format.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const Turret = preload("res://scripts/enemies/turret.gd")
const Flyer = preload("res://scripts/enemies/flyer.gd")
const CeilingTurret = preload("res://scripts/enemies/ceiling_turret.gd")
const PIXEL_SHADE = preload("res://scripts/fx/pixel_shade.gdshader")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const Checkpoint = preload("res://scripts/level/checkpoint.gd")
const Goal = preload("res://scripts/level/goal.gd")
const Breakable = preload("res://scripts/level/breakable.gd")
const BlinkPlatform = preload("res://scripts/level/blink_platform.gd")
const Laser = preload("res://scripts/level/laser.gd")
const Pickup = preload("res://scripts/level/pickup.gd")
const Crumble = preload("res://scripts/level/crumble_block.gd")
const Mover = preload("res://scripts/level/mover.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const OneWay = preload("res://scripts/level/one_way.gd")
const Switch = preload("res://scripts/level/switch.gd")
const Gate = preload("res://scripts/level/gate.gd")
const Cover = preload("res://scripts/level/cover.gd")
const LevelChunk = preload("res://scripts/level/level_chunk.gd")
const HdTex = preload("res://scripts/hd/hd_tex.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")
## Tiles are drawn in CHUNK x CHUNK blocks so off-screen blocks are culled.
const CHUNK := 16
const TILESET_DIR := "res://art/tiles/"

const C_FILL := Color("1c375b")
const C_PANEL := Color("142a47")
const C_EDGE := Color("00b8be")
const C_SPIKE := Color("d7edf3")
const C_SPIKE_TIP := Color("e34f5b")

## Emitter char -> [direction, style]
const EMITTERS := {
	">": [Vector2i.RIGHT, "laser"], "<": [Vector2i.LEFT, "laser"],
	"v": [Vector2i.DOWN, "laser"], "u": [Vector2i.UP, "flame"],
}
## `dir=` values of an emitter `@def`.
const DIRS := {"up": Vector2i.UP, "down": Vector2i.DOWN, "left": Vector2i.LEFT, "right": Vector2i.RIGHT}
## Map chars that are solid for collision (cracked walls, doors, crumbling and
## moving blocks have their own bodies; so do switch gates, E6). '=' is trim and 'W'
## a pane (E2): plain solids with their own look.
const SOLID_CHARS := ["#", ">", "<", "v", "u", "i", "e", "g", "=", "W"]
## Non-solid zones the player reacts to (see player.gd _zone_effects).
const ZONES := {"~": "water", "z": "lowg", "|": "lift"}
const ARENA_MARKERS := {
	"main": {"trigger": "B", "door": "D", "spawn": "K"},
	"hidden": {"trigger": "b", "door": "d", "spawn": "Y"},
}
## Spike glyph -> the side of its cell the 8 px lethal strip lies on (E7): '^' on the
## floor, 'A' under a ceiling, '[' against a wall on its left, ']' on its right.
const SPIKES := {"^": Vector2i.DOWN, "A": Vector2i.UP, "[": Vector2i.LEFT, "]": Vector2i.RIGHT}
## Enemy glyph -> [script, placement] (E8). "feet": feet on the cell's bottom edge;
## "air": hovering in the cell; "ceiling": hung under the solid above. 'j' (hopper,
## E10) is not built yet and spawns a walker.
const ENEMIES := {
	"w": [Walker, "feet"], "t": [Turret, "feet"], "y": [Flyer, "air"],
	"r": [CeilingTurret, "ceiling"], "j": [Walker, "feet"],
}
## Above this many table enemies, those far from the player stop processing (E8).
const SLEEP_ABOVE := 60
## Non-solid cells a beam stops at (their home cells).
const BEAM_STOPS := ["x", "D", "d", "c", "m", "n"]
## Non-solid cells the exterior flood does not pass (E2a): cracked walls, fake tiles,
## gates and boss doors close a building; crumble, holograms and mover homes are not
## air either. Each of them shows the sky only when it touches exterior air itself (a
## crumble span in an outdoor slab, a cracked boulder in the open), so a room reached
## only through one of them stays an interior.
const FLOOD_STOPS := ["x", "f", "g", "D", "d", "c", "o", "O", "m", "n"]
## Kill-zone look per stage (E7: the stage's themed void).
const VOIDS := {
	"training": "shredder", "prism_gecko": "data", "gravity_albatross": "vacuum",
	"solar_fennec": "molten", "cryo_narwhal": "vacuum", "terra_pangolin": "magnetic",
	"pulse_cicada": "bus", "final_eden_core": "data",
}
## Pane look per stage (E2: glass, ice or grille).
const PANES := {"cryo_narwhal": "ice", "terra_pangolin": "grille", "gravity_albatross": "grille",
		"pulse_cicada": "grille"}

var stage_id := ""
var collected: Array = []
## `; @key value` header lines (id, name, desc, order, boss, weapon, ...).
var meta := {}
## Map rows with every glyph resolved to its base glyph (after `@alt` and `@def`).
var rows := PackedStringArray()
var width := 0
var height := 0
## 1: a map from before the redesign (today's behaviour); 2: `; @format 2`.
var format := 1
## Lint problems found while parsing ([{"error": bool, "text": String}], map_format.gd).
var problems: Array = []
## A format 2 map pushes its parse errors to the log (the lint tool turns this off).
var report_errors := true
var spawn := Vector2.ZERO
var checkpoints: Array = []
var goal: Area2D = null
var solid_rects: Array[Rect2i] = []
var breakables: Array = []
var lasers: Array = []
## Device nodes by kind (E5, E6, E3).
var one_ways: Array = []
var switches: Array = []
var gates: Array = []
var covers: Array = []
## Switch groups open now, and those declared `persist=1` (E6).
var open_groups := {}
var persist_groups := {}
## `;B|` lines (row -> text) and the cells of `;F|` cover (Vector2i -> "%" or "&").
var back_lines := {}
var cover_cells := {}
## E2: automatic back wall on (`; @back auto`, default in format 2) and the last row
## that may be exterior (sky).
var back_auto := false
var sky_floor := MapFormat.SKY_FLOOR
## kind -> {"rect": Rect2 (inner arena), "camera": Rect2, "spawn": Vector2,
##          "door": StaticBody2D, "door_rect": Rect2, "closed": bool}
## "camera" is the lock rect of the 384x216 design view; the view is not always that
## size, so the stage camera asks arena_camera(kind, view) instead.
var arenas := {}
var reveal := false
var chunks: Array = []
## Back-wall chunks (E2), drawn behind the tile chunks.
var back_chunks: Array = []
## Canvas item the tile helpers draw on (the chunk being drawn).
var _ci: CanvasItem
var actors: CanvasGroup
var _tileset: Texture2D
var _ice_tiles: Texture2D
var _trim_tiles: Texture2D
## HD WORLD (scripts/hd/): the stage's tileset is baked at HD, so its trim, spikes,
## catwalks, panes and void are drawn with the HD kit too. Stages not converted yet keep
## every 1x drawing path exactly as before.
var _hd := false
var _hd_pal := {}
static var _tilesets := {}
## `func(req: String) -> bool` used for `; @alt` / `; @change` lines (GDD §5-4
## cross-stage changes). Unset = every requirement unmet (original layout).
var condition := Callable()
## `; @change` texts whose requirement is met for this load.
var active_changes: Array = []

# Main-arena shortcuts kept for older code / tests.
var boss_spawn := Vector2.INF
var boss_arena := Rect2()
var boss_camera := Rect2()

## Rows after `@alt` with defined glyphs in place, and the `@def` table (E4).
var _src := PackedStringArray()
var _defs := {}
## glyph -> {row: [Vector2i(x0, x1) spans]}: plain glyphs by base, defined ones by
## their own glyph (so two definitions of one base never merge).
var _spans := {}
## Cells of switch gates (Vector2i -> group): 'g' in `rows` but not solid tiles.
var _gate_cells := {}
## group -> devices to stop when it fires (`cut=`).
var _cut := {}
## Per cell: 1 = exterior (no back wall, E2a).
var _exterior := PackedByteArray()
## Per cell, filled once by _build (E2): the back layer to draw, 0 none, 1 wall, 2
## panel wall; and its edges, bits 0-3 a contact shadow on side up / right / down /
## left (a solid there), bits 4-7 a cut edge (the backdrop shows there). The draw only
## reads these, so a reload does no neighbour queries for the back layer.
var _back_kind := PackedByteArray()
var _back_edges := PackedByteArray()
## Glyph code of every cell (_code_grid), for the back-layer draw.
var _codes := PackedByteArray()
## Cover cell -> its Cover node.
var _cover_of := {}
## The reveal asked for (Ranger armor worn); `reveal` is it while IX is active (F7).
var _reveal_wanted := false
var _sleep_clock := 0.0


## Stage list from every `*.txt` in `dir` with an `@id`, sorted by `@order`.
static func load_registry(dir: String) -> Array:
	var out := []
	for file in DirAccess.get_files_at(dir):
		if not file.ends_with(".txt"):
			continue
		var path := dir.path_join(file)
		var m := parse_meta(FileAccess.get_file_as_string(path))
		if not m.has("id"):
			continue
		m["path"] = path
		m["order"] = int(m.get("order", "99"))
		out.append(m)
	out.sort_custom(func(a, b): return a.order < b.order)
	return out


## Repeatable keys (`alt`, `change`, `def` and the validator's `route`, `shortcut`,
## `exam`, `beam`) are collected into arrays (`alts`, `changes`, ...); every other key
## keeps its last value.
static func parse_meta(text: String) -> Dictionary:
	return MapFormat.parse_meta(text)


## `; @change <requirement> <text>` lines of a stage whose requirement `check` meets.
static func changes_met(m: Dictionary, check: Callable) -> Array:
	var out := []
	for line in m.get("changes", []):
		var space: int = line.find(" ")
		if space > 0 and check.is_valid() and check.call(line.substr(0, space)):
			out.append(line.substr(space + 1).strip_edges())
	return out


func load_from_file(path: String) -> void:
	load_from_text(FileAccess.get_file_as_string(path))


func load_from_text(text: String) -> void:
	var parsed := MapFormat.parse(text, condition)
	meta = parsed.meta
	format = parsed.format
	problems = parsed.problems
	rows = parsed.rows
	_src = parsed.src
	_defs = parsed.defs
	back_lines = parsed.back
	cover_cells = {}
	for r in parsed.front:
		var line: String = parsed.front[r]
		for x in line.length():
			if line[x] == "%" or line[x] == "&":
				cover_cells[Vector2i(x, r)] = line[x]
	active_changes = changes_met(meta, condition)
	height = rows.size()
	width = parsed.width
	var sky := str(meta.get("sky_floor", ""))
	sky_floor = int(sky) if sky.is_valid_int() else MapFormat.SKY_FLOOR
	back_auto = str(meta.get("back", "auto" if format >= 2 else "off")) == "auto"
	if format >= 2 and report_errors:
		for pr in problems:
			if pr.error:
				push_error("map %s: %s" % [meta.get("id", "?"), pr.text])
	_build()


## Every lint problem of this map: the parser's and the built map's (map_format.gd).
func lint() -> Array:
	var out := problems.duplicate()
	MapFormat.lint_level(self, out)
	return out


func pixel_size() -> Vector2:
	return Vector2(width * TILE, height * TILE)


## Base glyph of a cell ('.' outside the map).
func cell(x: int, y: int) -> String:
	if y < 0 or y >= height or x < 0:
		return "."
	var r := rows[y]
	return r[x] if x < r.length() else "."


func cell_at(pos: Vector2) -> String:
	return cell(floori(pos.x / TILE), floori(pos.y / TILE))


## Glyph of a cell as written after `@alt` (a `@def` glyph stays itself).
func src_cell(x: int, y: int) -> String:
	if y < 0 or y >= _src.size() or x < 0:
		return "."
	var r := _src[y]
	return r[x] if x < r.length() else "."


## `@def` parameters of a cell's glyph ({} for a plain glyph).
func params_at(x: int, y: int) -> Dictionary:
	var g := src_cell(x, y)
	return _defs[g].params if _defs.has(g) else {}


func has_glyph(ch: String) -> bool:
	for r in rows:
		if r.contains(ch):
			return true
	return false


## Solid map tile. A switch gate (E6) is not: it is its own body, like a boss door.
func is_solid(x: int, y: int) -> bool:
	var c := cell(x, y)
	if not SOLID_CHARS.has(c):
		return false
	return c != "g" or _gate_cells.is_empty() or not _gate_cells.has(Vector2i(x, y))


## "water", "lowg", "lift" or "" for the tile at a world position.
func zone_at(pos: Vector2) -> String:
	return ZONES.get(cell_at(pos), "")


func is_ice_at(pos: Vector2) -> bool:
	return cell_at(pos) == "i"


## The reveal of the worn armor (Ranger). It applies only while IX is the active
## character (F7: player.gd calls refresh_reveal() on every tag).
func set_reveal(value: bool) -> void:
	_reveal_wanted = value
	refresh_reveal()


func refresh_reveal() -> void:
	var value := _reveal_wanted
	var p = _player()
	if value and p != null and p.get("character") != null and p.character != "ix":
		value = false
	if value == reveal:
		return
	reveal = value
	for b in breakables:
		if is_instance_valid(b):
			b.reveal = value
	for c in covers:
		c.reveal = value
	for c in chunks:
		c.queue_redraw()


func has_boss() -> bool:
	return has_arena("main")


func has_arena(kind: String) -> bool:
	return arenas.has(kind) and arenas[kind].has("rect")


## Seals an arena behind the player.
func close_door(kind := "main") -> void:
	if not arenas.has(kind) or arenas[kind].closed:
		return
	arenas[kind].closed = true
	if arenas[kind].door != null:
		arenas[kind].door.collision_layer = Layers.WORLD
	queue_redraw()


## Reopens an arena door (after a hidden boss, so the player can leave).
func open_door(kind := "main") -> void:
	if not arenas.has(kind):
		return
	arenas[kind].closed = false
	if arenas[kind].door != null:
		arenas[kind].door.collision_layer = 0
	queue_redraw()


# --- switch groups (E6) -------------------------------------------------------------

## Fires a switch group: its gates open and its `cut` devices stop for the rest of the
## sortie (Game remembers it like the checkpoint: it survives a death, a stage start or
## R clears it). A group declared `persist=1` is also saved and loads open on every
## later visit.
func fire_group(group: String) -> void:
	if open_groups.has(group):
		return
	_open_group(group, true)
	_retrace_beams()
	var g := Autoloads.node("Game")
	if g != null and g.has_method("remember_group"):
		g.remember_group(stage_id, group, persist_groups.has(group))
	group_opened.emit(group)


func _open_group(group: String, effects: bool) -> void:
	open_groups[group] = true
	for gate in gates:
		if gate.group == group:
			gate.open(effects)
	for s in switches:
		if s.group == group:
			s.light(effects)
	for d in _cut.get(group, []):
		d.stop()


## Groups open at load: fired earlier in this sortie, or saved shortcuts.
func _remembered_groups() -> Array:
	var g := Autoloads.node("Game")
	if g == null or not g.has_method("sortie_groups"):
		return []
	var out: Array = g.sortie_groups(stage_id).duplicate()
	for group in g.shortcut_groups(stage_id):
		if persist_groups.has(group) and not out.has(group):
			out.append(group)
	return out


## group -> first switch cell.
func switch_groups() -> Dictionary:
	var out := {}
	for s in switches:
		if not out.has(s.group):
			out[s.group] = Vector2i(s.rect.position / TILE)
	return out


## group -> first gate cell.
func gate_groups() -> Dictionary:
	var out := {}
	for gate in gates:
		if not out.has(gate.group):
			out[gate.group] = Vector2i(gate.rect.position / TILE)
	return out


## group -> first cell of a device with `cut=` that group.
func cut_groups() -> Dictionary:
	var out := {}
	for group in _cut:
		for d in _cut[group]:
			var at := Vector2i.ZERO
			if d.get("emitter_rect") != null:
				at = Vector2i(d.emitter_rect.position / TILE)
			elif d.get("rects") != null and not d.rects.is_empty():
				at = Vector2i(d.rects[0].position / TILE)
			out[group] = at
			break
	return out


# --- one-way catwalks (E5) ----------------------------------------------------------

## Down + jump on a catwalk (player.gd): lets `body` drop through every catwalk under
## its feet. False (nothing happens) when it stands on anything else, even partly.
func drop_through(body: PhysicsBody2D, half_width := 6.0) -> bool:
	var feet: Vector2 = body.global_position - global_position
	var under: Array = one_ways.filter(func(w): return w.carries(feet, half_width))
	if under.is_empty():
		return false
	var space := get_world_2d().direct_space_state
	for dx in [-half_width + 1.0, 0.0, half_width - 1.0]:
		var q := PhysicsPointQueryParameters2D.new()
		q.position = global_position + feet + Vector2(dx, 2.0)
		q.collision_mask = Layers.WORLD
		if not space.intersect_point(q, 1).is_empty():
			return false
	for w in under:
		w.let_through(body)
	return true


# --- secret cover (E3) --------------------------------------------------------------

## A cover region faded: the tiles around it lose the joints they had with it. The back
## layer does not change (its shading never counted the cover).
func cover_faded(c) -> void:
	var r: Rect2i = c.bounds.grow(1)
	for ch in chunks:
		if ch.cells.intersects(r):
			ch.queue_redraw()


func _cover_solid(x: int, y: int) -> bool:
	if _cover_of.is_empty():
		return false
	var c = _cover_of.get(Vector2i(x, y))
	return c != null and not c.faded


# --- back wall (E2) -----------------------------------------------------------------

## Exterior (sky behind it): air 4-connected through air to row 0 within rows
## 0..@sky_floor, and the FLOOD_STOPS cells and panes that touch such air. Panes pass
## it on to the panes they touch, so a window of any thickness looks out whole.
func is_exterior(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= width or y >= height or _exterior.is_empty():
		return false
	return _exterior[y * width + x] == 1


## The `;B|` glyph of a cell ('.' when none).
func back_glyph(x: int, y: int) -> String:
	var line: String = back_lines.get(y, "")
	return line[x] if x >= 0 and x < line.length() else "."


## True where the back layer draws a wall behind the cell: `;B|` ',' or ':' anywhere,
## never under '_', else (automatic back wall on) any non-solid or pane cell that is
## not exterior.
func has_back_wall(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= width or y >= height or _back_kind.size() != width * height:
		return false
	return _back_kind[y * width + x] > 0


## Glyph codes of every cell, row-major ('.' past a short row): byte reads for the
## whole-map passes of the back layer.
func _code_grid() -> PackedByteArray:
	var out := PackedByteArray()
	for y in height:
		var buf := rows[y].to_ascii_buffer()
		if buf.size() > width:
			buf.resize(width)
		while buf.size() < width:
			buf.append(46)
		out.append_array(buf)
	return out


## 1 for every glyph code in `chars` (a 128-entry table).
static func _code_table(chars: Array) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(128)
	for ch in chars:
		t[ch.unicode_at(0)] = 1
	return t


## is_solid() for every cell (switch gates are not).
func _solid_grid(codes: PackedByteArray) -> PackedByteArray:
	var solid := PackedByteArray()
	solid.resize(codes.size())
	var table := _code_table(SOLID_CHARS)
	for i in codes.size():
		solid[i] = table[codes[i] & 127]
	for c: Vector2i in _gate_cells:
		solid[c.y * width + c.x] = 0
	return solid


## E2a exterior flood (see is_exterior). Under cover is inside the rock: never exterior.
func _compute_exterior(codes: PackedByteArray, solid: PackedByteArray) -> void:
	_exterior = PackedByteArray()
	if not back_auto or width == 0:
		return
	var n := width * height
	_exterior.resize(n)
	var stops := _code_table(FLOOD_STOPS)
	var open := PackedByteArray()
	open.resize(n)
	for i in n:
		open[i] = 1 if solid[i] == 0 and stops[codes[i] & 127] == 0 else 0
	var covered := PackedByteArray()
	covered.resize(n)
	for c: Vector2i in cover_cells:
		if c.x >= 0 and c.x < width and c.y >= 0 and c.y < height:
			open[c.y * width + c.x] = 0
			covered[c.y * width + c.x] = 1
	var last := mini(sky_floor, height - 1)
	var todo := PackedInt32Array()
	for x in width:
		if open[x] == 1:
			_exterior[x] = 1
			todo.append(x)
	while not todo.is_empty():
		var i: int = todo[todo.size() - 1]
		todo.remove_at(todo.size() - 1)
		var x := i % width
		var y := i / width
		if x > 0 and _exterior[i - 1] == 0 and open[i - 1] == 1:
			_exterior[i - 1] = 1
			todo.append(i - 1)
		if x < width - 1 and _exterior[i + 1] == 0 and open[i + 1] == 1:
			_exterior[i + 1] = 1
			todo.append(i + 1)
		if y > 0 and _exterior[i - width] == 0 and open[i - width] == 1:
			_exterior[i - width] = 1
			todo.append(i - width)
		if y < last and _exterior[i + width] == 0 and open[i + width] == 1:
			_exterior[i + width] = 1
			todo.append(i + width)
	# Stops and panes touching exterior air show the sky in their own cell.
	var air := _exterior.duplicate()
	var pane := 87  # 'W'
	var panes := PackedInt32Array()
	for i in n:
		var c := codes[i]
		if (stops[c & 127] == 0 or solid[i] == 1) and c != pane or covered[i] == 1:
			continue
		var x := i % width
		var y := i / width
		if (x > 0 and air[i - 1] == 1) or (x < width - 1 and air[i + 1] == 1) \
				or (y > 0 and air[i - width] == 1) or (y < height - 1 and air[i + width] == 1):
			_exterior[i] = 1
			if c == pane:
				panes.append(i)
	while not panes.is_empty():
		var i: int = panes[panes.size() - 1]
		panes.remove_at(panes.size() - 1)
		var x := i % width
		var y := i / width
		for j in [i - 1 if x > 0 else -1, i + 1 if x < width - 1 else -1, i - width if y > 0 else -1,
				i + width if y < last else -1]:
			if j >= 0 and codes[j] == pane and _exterior[j] == 0:
				_exterior[j] = 1
				panes.append(j)


## The back layer of every cell (`_back_kind`, `_back_edges`). Contact shadows come
## from solids and fake tiles only, never from cover: the cover hides the back layer
## while it stands, and the room behind it must look like any other room once it fades.
func _compute_back(codes: PackedByteArray, solid: PackedByteArray) -> void:
	var n := width * height
	_back_kind = PackedByteArray()
	_back_kind.resize(n)
	_back_edges = PackedByteArray()
	_back_edges.resize(n)
	var pane := 87  # 'W'
	if back_auto:
		for i in n:
			if (solid[i] == 0 or codes[i] == pane) and _exterior[i] == 0:
				_back_kind[i] = 1
	for y: int in back_lines:
		if y < 0 or y >= height:
			continue
		var line: String = back_lines[y]
		for x in mini(line.length(), width):
			match line[x]:
				"_":
					_back_kind[y * width + x] = 0
				",":
					_back_kind[y * width + x] = 1
				":":
					_back_kind[y * width + x] = 2
	var shade := solid.duplicate()
	var fake := 102  # 'f'
	for i in n:
		if codes[i] == fake:
			shade[i] = 1
	for y in height:
		for x in width:
			var i := y * width + x
			if _back_kind[i] == 0:
				continue
			var e := 0
			if y == 0 or shade[i - width] == 1:
				e |= 1
			elif _back_kind[i - width] == 0:
				e |= 16
			if x == width - 1 or shade[i + 1] == 1:
				e |= 2
			elif _back_kind[i + 1] == 0:
				e |= 32
			if y == height - 1 or shade[i + width] == 1:
				e |= 4
			elif _back_kind[i + width] == 0:
				e |= 64
			if x == 0 or shade[i - 1] == 1:
				e |= 8
			elif _back_kind[i - 1] == 0:
				e |= 128
			_back_edges[i] = e


# --- E4 mover rule (lint) -----------------------------------------------------------

## Each mover: own run, swept body cells, and its rider's space (2 rows above every
## swept cell), as cell rectangles, with its amplitude (px).
func mover_sweeps() -> Array:
	var out := []
	for g in _glyphs_for("m") + _glyphs_for("n"):
		var base: String = _base_of(g)
		var p: Dictionary = _defs[g].params if _defs.has(g) else {}
		var vertical: bool = p.get("axis", "y" if base == "n" else "x") == "y"
		var amp: float = p.get("amp", Mover.AMPLITUDE / TILE) * TILE
		for r in _runs(g):
			var px := Rect2(Vector2(r.position) * TILE, Vector2(r.size) * TILE)
			if vertical:
				px = px.grow_individual(0, amp, 0, amp)
			else:
				px = px.grow_individual(amp, 0, amp, 0)
			var sweep := _cells_of(px)
			var space := _cells_of(px.grow_individual(0, 2 * TILE, 0, 0))
			out.append({"own": r, "sweep": sweep, "space": space, "amp": amp})
	return out


func _cells_of(px: Rect2) -> Rect2i:
	var a := Vector2i(floori(px.position.x / TILE + 0.001), floori(px.position.y / TILE + 0.001))
	var b := Vector2i(ceili(px.end.x / TILE - 0.001), ceili(px.end.y / TILE - 0.001))
	return Rect2i(a, b - a)


# --- build ----------------------------------------------------------------------

func _build() -> void:
	var theme: String = meta.get("id", "training")
	_tileset = tileset(theme)
	_ice_tiles = tileset("ice")
	_trim_tiles = tileset(meta.get("trim", "trim"))
	var hd_set := HdTex.tileset(theme)
	_hd = hd_set != null
	if _hd:
		_tileset = hd_set
		_hd_pal = HdPalette.get_palette(theme)
		var hd_trim := HdTex.tileset(meta.get("trim", "trim"))
		if hd_trim != null:
			_trim_tiles = hd_trim
	_index_spans()
	# Switch groups open at load (E6): known before anything is built, so beams pass
	# opened gates, gates start open and cut devices start off.
	persist_groups = {}
	for g in _defs:
		if _defs[g].base in ["s", "g"] and _defs[g].params.get("persist", false):
			persist_groups[_defs[g].params.get("group", "a")] = true
	open_groups = {}
	for group in _remembered_groups():
		open_groups[group] = true
	for g in _glyphs_for("g"):
		if g != "g":
			for r in _merge_rects(g):
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						_gate_cells[Vector2i(x, y)] = _defs[g].params.get("group", "a")
	var back_layer := back_auto or not back_lines.is_empty() or _spans.has("*") or _spans.has("W")
	_exterior = PackedByteArray()
	_back_kind = PackedByteArray()
	_back_edges = PackedByteArray()
	_codes = PackedByteArray()
	if back_layer and width > 0:
		_codes = _code_grid()
		var solid := _solid_grid(_codes)
		_compute_exterior(_codes, solid)
		_compute_back(_codes, solid)
	for layer in ([1, 0] if back_layer else [0]):
		for cy in range(0, height, CHUNK):
			for cx in range(0, width, CHUNK):
				var chunk := LevelChunk.new()
				chunk.level = self
				chunk.back = layer == 1
				chunk.cells = Rect2i(cx, cy, mini(CHUNK, width - cx), mini(CHUNK, height - cy))
				add_child(chunk)
				(back_chunks if layer == 1 else chunks).append(chunk)
	solid_rects = []
	for ch in SOLID_CHARS:
		for g in _glyphs_for(ch):
			if not (ch == "g" and g != "g"):
				solid_rects.append_array(_merge_rects(g))
	var body := StaticBody2D.new()
	body.name = "Solids"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	for r in solid_rects:
		body.add_child(_rect_shape(_px(r)))
	if format >= 2:
		# Sealed roof (E1): flush with row 0, so nothing walks or flies above the map.
		body.add_child(_rect_shape(Rect2(-TILE, -TILE * 2, (width + 2) * TILE, TILE * 2)))
	else:
		# Invisible ceiling 5 tiles above the map: full jumps from the top rows still
		# work, but flight / lifts cannot carry the player off the top of the stage.
		body.add_child(_rect_shape(Rect2(-TILE, -TILE * 6, (width + 2) * TILE, TILE)))
	add_child(body)

	for ch in SPIKES:
		for r in _merge_rects(ch):
			_add_hazard(_spike_strip(_px(r), SPIKES[ch]))
	for r in _merge_rects("*"):
		_add_hazard(_px(r))

	for r in _merge_rects("x"):
		var wall := Breakable.new()
		wall.rect = _px(r)
		add_child(wall)
		breakables.append(wall)

	for base in ["o", "O"]:
		for g in _glyphs_for(base):
			var rects := _merge_rects(g)
			if rects.is_empty():
				continue
			var p := _params(g)
			var blink := BlinkPlatform.new()
			blink.phase_b = base == "O"
			blink.period = p.get("period", BlinkPlatform.PERIOD)
			blink.phase = p.get("phase", 0.0)
			for r in rects:
				blink.rects.append(_px(r))
			add_child(blink)

	for g in _glyphs_for("c"):
		var p := _params(g)
		for r in _runs(g):
			var crumble := Crumble.new()
			crumble.rect = _px(r)
			crumble.delay = p.get("delay", Crumble.SHAKE)
			crumble.respawn = p.get("respawn", Crumble.RESPAWN)
			add_child(crumble)
	for base in ["m", "n"]:
		for g in _glyphs_for(base):
			var p := _params(g)
			var vertical: bool = p.get("axis", "y" if base == "n" else "x") == "y"
			for r in _runs(g):
				var mover := Mover.new()
				mover.rect = _px(r)
				mover.axis = Vector2.UP if vertical else Vector2.RIGHT
				mover.amplitude = p.get("amp", Mover.AMPLITUDE / TILE) * TILE
				mover.period = p.get("period", Mover.PERIOD)
				mover.phase = p.get("phase", 0.0)
				mover.ice = p.get("look", "") == "ice"
				add_child(mover)
	for g in _glyphs_for("e"):
		var electric := _merge_rects(g)
		if electric.is_empty():
			continue
		var p := _params(g)
		var floor_node := ElectricFloor.new()
		floor_node.phase_offset = p.get("phase", 0.0)
		floor_node.off_time = p.get("off", ElectricFloor.OFF_TIME)
		floor_node.warn_time = p.get("warn", ElectricFloor.WARN_TIME)
		floor_node.on_time = p.get("on", ElectricFloor.ON_TIME)
		for r in electric:
			floor_node.rects.append(_px(r))
		add_child(floor_node)
		_add_cut(p, floor_node)
	for r in _runs("-"):
		var walk := OneWay.new()
		walk.rect = _px(r)
		add_child(walk)
		one_ways.append(walk)

	for kind in ARENA_MARKERS:
		_build_arena_door(kind)

	_make_actors()  # above the tiles, below the player
	var laser_index := 0
	for y in height:
		var row := rows[y]
		for x in row.length():
			var c := row[x]
			if c == "." or c == "#":
				continue
			var feet := Vector2(x * TILE + TILE / 2.0, (y + 1) * TILE)
			if EMITTERS.has(c):
				_add_laser(x, y, c, laser_index)
				laser_index += 1
			elif ArmorData.CAPSULE_CODES.has(c):
				var part: String = ArmorData.CAPSULE_CODES[c]
				if not collected.has(part):
					_add_pickup("part", part, part, feet)
			elif ENEMIES.has(c):
				_add_enemy(c, x, y)
			match c:
				"P":
					spawn = feet
				"C":
					var cp := Checkpoint.new()
					_place(cp, feet)
					checkpoints.append(cp)
				"G":
					goal = Goal.new()
					_place(goal, feet)
				"+":
					var id: String = MapFormat.tank_id(stage_id, params_at(x, y), x, y)
					if not collected.has(id):
						_add_pickup("hp", "", id, feet)
				"K", "Y":
					var kind := "main" if c == "K" else "hidden"
					_compute_arena(kind, x, y)
				"s":
					var sw := Switch.new()
					sw.rect = Rect2(x * TILE, y * TILE, TILE, TILE)
					sw.group = params_at(x, y).get("group", "a")
					sw.level = self
					add_child(sw)
					switches.append(sw)
	if has_arena("main"):
		boss_spawn = arenas.main.spawn
		boss_arena = arenas.main.rect
		boss_camera = arenas.main.camera
	for kind in ARENA_MARKERS:
		for r in _merge_rects(ARENA_MARKERS[kind].trigger):
			var trig := Area2D.new()
			trig.collision_layer = Layers.TRIGGER
			trig.collision_mask = Layers.PLAYER
			trig.monitorable = false
			var px := _px(r)
			trig.add_child(_rect_shape(Rect2(px.position.x, px.position.y - TILE * 3, px.size.x, px.size.y + TILE * 3)))
			trig.body_entered.connect(_on_arena_trigger.bind(kind))
			add_child(trig)
	_build_gates()
	_build_covers()
	for group in open_groups.keys():
		_open_group(group, false)
	queue_redraw()


## Runtime gates (E6): one body per merged block of a defined 'g' glyph.
func _build_gates() -> void:
	for g in _glyphs_for("g"):
		if g == "g":
			continue
		var group: String = _params(g).get("group", "a")
		for r in _merge_rects(g):
			var gate := Gate.new()
			gate.rect = _px(r)
			gate.group = group
			gate.cable = _toward_switch(gate.rect.get_center(), group)
			add_child(gate)
			gates.append(gate)


## Unit step from `from` toward the nearest switch of `group` (zero when it has none).
func _toward_switch(from: Vector2, group: String) -> Vector2i:
	var best := INF
	var d := Vector2.ZERO
	for s in switches:
		if s.group == group and from.distance_to(s.rect.get_center()) < best:
			best = from.distance_to(s.rect.get_center())
			d = s.rect.get_center() - from
	if best == INF:
		return Vector2i.ZERO
	if absf(d.x) >= absf(d.y):
		return Vector2i(int(signf(d.x)), 0)
	return Vector2i(0, int(signf(d.y)))


## Secret cover (E3): one node per 4-connected region of `;F|` cells.
func _build_covers() -> void:
	var seen := {}
	for start: Vector2i in cover_cells:
		if seen.has(start):
			continue
		var cells := {}
		var todo: Array[Vector2i] = [start]
		seen[start] = true
		var lo := start
		var hi := start
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			cells[c] = cover_cells[c]
			lo = lo.min(c)
			hi = hi.max(c)
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var n: Vector2i = c + d
				if cover_cells.has(n) and not seen.has(n):
					seen[n] = true
					todo.append(n)
		var cover := Cover.new()
		cover.level = self
		cover.cells = cells
		cover.bounds = Rect2i(lo, hi - lo + Vector2i.ONE)
		cover.reveal = reveal
		for c in cells:
			_cover_of[c] = cover
		covers.append(cover)
	# Added after the actors and devices so it draws over them as well.
	for cover in covers:
		add_child(cover)


func _add_hazard(rect: Rect2) -> void:
	var hazard := Area2D.new()
	hazard.add_to_group("hazard")
	hazard.collision_layer = Layers.HAZARD
	hazard.collision_mask = 0
	hazard.monitoring = false
	hazard.add_child(_rect_shape(rect))
	add_child(hazard)


## The lethal 8 px strip of a spike rect on side `side`, inset 2 px at both ends (E7).
static func _spike_strip(px: Rect2, side: Vector2i) -> Rect2:
	match side:
		Vector2i.UP:
			return Rect2(px.position.x + 2, px.position.y, px.size.x - 4, 8)
		Vector2i.LEFT:
			return Rect2(px.position.x, px.position.y + 2, 8, px.size.y - 4)
		Vector2i.RIGHT:
			return Rect2(px.end.x - 8, px.position.y + 2, 8, px.size.y - 4)
	return Rect2(px.position.x + 2, px.end.y - 8, px.size.x - 4, 8)


## Enemies from the glyph table (E8), with `facing=` from their `@def`.
func _add_enemy(c: String, x: int, y: int) -> void:
	var entry: Array = ENEMIES[c]
	var e: Node2D = entry[0].new()
	var right: bool = params_at(x, y).get("facing", "left") == "right"
	var pos := Vector2(x * TILE + TILE / 2.0, (y + 1) * TILE)
	match entry[1]:
		"air":
			pos.y = y * TILE + 14.0
			e.span = _flyer_span(x, y)
			e.facing = 1 if right else -1
		"ceiling":
			pos.y = y * TILE + 12.0
			if params_at(x, y).has("facing"):
				e.aim = Vector2(0.6 if right else -0.6, 0.8)
		_:
			if e.get("dir") != null:
				e.dir = 1 if right else -1
			elif e.get("aim") != null:
				e.aim = Vector2.RIGHT if right else Vector2.LEFT
	add_actor(e, pos)


## World x range a flyer's centre patrols: up to 3 free cells each way along its row,
## stopping at anything solid, a gate, a crawl block or cover (never through them).
func _flyer_span(x: int, y: int) -> Vector2:
	var free := func(cx: int) -> bool:
		var c := cell(cx, y)
		return cx >= 0 and cx < width and not is_solid(cx, y) and not BEAM_STOPS.has(c) and c != "g" \
				and c != "f" and not cover_cells.has(Vector2i(cx, y))
	var lo := x
	while lo > x - 3 and free.call(lo - 1):
		lo -= 1
	var hi := x
	while hi < x + 3 and free.call(hi + 1):
		hi += 1
	return Vector2(lo * TILE + 7.0, (hi + 1) * TILE - 7.0)


func _build_arena_door(kind: String) -> void:
	var door_rects := _merge_rects(ARENA_MARKERS[kind].door)
	if door_rects.is_empty():
		return
	var door := StaticBody2D.new()
	door.collision_layer = 0
	door.collision_mask = 0
	for r in door_rects:
		door.add_child(_rect_shape(_px(r)))
	add_child(door)
	var entry: Dictionary = arenas.get(kind, {})
	entry["door"] = door
	entry["door_rect"] = _px(door_rects[0])
	entry["closed"] = false
	arenas[kind] = entry


func _add_pickup(kind: String, part: String, id: String, pos: Vector2) -> void:
	var p := Pickup.new()
	p.kind = kind
	p.part_id = part
	p.pickup_id = id
	p.collected.connect(func(pk) -> void: pickup_collected.emit(pk))
	_place(p, pos)


## An emitter at (x, y) with base glyph `c`. Its direction, timing, phase and reach
## come from its `@def` (E4). Format 1 maps keep today's phase for plain emitters:
## its index in row-major scan order x 1.1 s; format 2 maps never depend on that order.
func _add_laser(x: int, y: int, c: String, index: int) -> void:
	var p := params_at(x, y)
	var laser := Laser.new()
	laser.style = EMITTERS[c][1]
	laser.emitter_rect = Rect2(x * TILE, y * TILE, TILE, TILE)
	laser.phase_offset = p.get("phase", index * 1.1 if format < 2 else 0.0)
	laser.off_time = p.get("off", Laser.OFF_TIME)
	laser.warn_time = p.get("warn", Laser.WARN_TIME)
	laser.on_time = p.get("on", Laser.ON_TIME)
	var t := _trace_beam(x, y, c)
	laser.segments = t.segments
	laser.open_end = t.open_end
	add_child(laser)
	lasers.append(laser)
	_add_cut(p, laser)


## The beam path of the emitter at (x, y): segments from mirror to mirror until a solid,
## a beam stop, a closed gate, the map edge or `reach=` tiles.
func _trace_beam(x: int, y: int, c: String) -> Dictionary:
	var p := params_at(x, y)
	var d: Vector2i = DIRS.get(p.get("dir", ""), EMITTERS[c][0])
	var segments := []
	var open_end := false
	var reach: int = int(ceilf(p.get("reach", 400.0)))
	var pos := Vector2i(x, y)
	var start := _cell_center(pos) + Vector2(d) * (TILE / 2.0)
	var steps := 0
	while steps < 400:
		steps += 1
		pos += d
		var cc := cell(pos.x, pos.y)
		if pos.x < 0 or pos.x >= width or pos.y < 0 or pos.y >= height:
			segments.append([start, _cell_center(pos - d) + Vector2(d) * (TILE / 2.0)])
			break
		if is_solid(pos.x, pos.y) or cc in BEAM_STOPS or (cc == "g" and not open_groups.has(_gate_cells.get(pos, ""))):
			segments.append([start, _cell_center(pos) - Vector2(d) * (TILE / 2.0)])
			break
		if steps > reach:
			# `reach=` tiles: a tell beam ends in open air.
			segments.append([start, _cell_center(pos) - Vector2(d) * (TILE / 2.0)])
			open_end = true
			break
		if cc == "/" or cc == "\\":
			segments.append([start, _cell_center(pos)])
			start = _cell_center(pos)
			if cc == "/":
				d = Vector2i(-d.y, -d.x)
			else:
				d = Vector2i(d.y, d.x)
	return {"segments": segments, "open_end": open_end}


## A group opened during play: beams that stopped on one of its gates go on through.
func _retrace_beams() -> void:
	for laser in lasers:
		var at := Vector2i(laser.emitter_rect.position / TILE)
		var t := _trace_beam(at.x, at.y, cell(at.x, at.y))
		if t.segments != laser.segments:
			laser.retrace(t.segments, t.open_end)


func _add_cut(p: Dictionary, device: Node) -> void:
	if p.has("cut"):
		if not _cut.has(p.cut):
			_cut[p.cut] = []
		_cut[p.cut].append(device)


## Arena: the empty area around the spawn marker, bounded by solids / doors.
func _compute_arena(kind: String, kx: int, ky: int) -> void:
	var blocked := func(cx: int, cy: int) -> bool:
		return is_solid(cx, cy) or cell(cx, cy) in ["D", "d"] or cx < 0 or cx >= width \
				or cy < 0 or cy >= height
	var x0 := kx
	while not blocked.call(x0 - 1, ky):
		x0 -= 1
	var x1 := kx
	while not blocked.call(x1 + 1, ky):
		x1 += 1
	var y0 := ky
	while not blocked.call(kx, y0 - 1):
		y0 -= 1
	var y1 := ky
	while not blocked.call(kx, y1 + 1):
		y1 += 1
	var rect := Rect2(x0 * TILE, y0 * TILE, (x1 - x0 + 1) * TILE, (y1 - y0 + 1) * TILE)
	var entry: Dictionary = arenas.get(kind, {"door": null, "door_rect": Rect2(), "closed": false})
	entry["rect"] = rect
	entry["camera"] = _arena_lock(rect, ARENA_VIEW)
	entry["spawn"] = Vector2(kx * TILE + TILE / 2.0, ky * TILE + TILE / 2.0)
	arenas[kind] = entry


## The view boss rooms were designed for: a 22x11-tile arena plus its walls fills it.
const ARENA_VIEW := Vector2(384, 216)


## Camera lock rect for a boss arena seen through a view of `view` world units (the
## live Game.view_size(), which is taller than the design view in fullscreen and
## wider in a wide window). The arena keeps the framing of the design view: centred
## sideways, its floor at least two tiles above the bottom edge. A taller view shows
## more rows above the room, or below its floor where the rows above are open level
## (a corridor with enemies walking in it): of the placements between the two, the
## one showing the least open level outside the room wins, a tie keeps the rows
## above. The rect is kept inside the map, so a room close to the map top shows the
## extra rows below its floor instead.
func arena_camera(kind: String, view := ARENA_VIEW) -> Rect2:
	if not has_arena(kind):
		return Rect2(Vector2.ZERO, pixel_size())
	var lock := _arena_lock(arenas[kind].rect, view)
	var room := pixel_size() - view
	# A view larger than the whole map (never on a 16:10 screen) is centred on it.
	lock.position.x = clampf(lock.position.x, 0.0, room.x) if room.x >= 0.0 else room.x * 0.5
	lock.position = lock.position.floor()
	if room.y < 0.0:
		lock.position.y = floorf(room.y * 0.5)
		return lock
	var top := lock.position.y
	var extra := maxf(view.y - ARENA_VIEW.y, 0.0)
	var best := clampf(top, 0.0, room.y)
	if extra > 0.0:
		# The open area changes slope only where an edge of the view crosses a tile
		# row, so those shifts (and both ends) are the only candidates.
		var lo := best
		var hi := clampf(top + extra, 0.0, room.y)
		var open := _open_rows(lock.position.x, view.x, lo, hi + view.y)
		var best_open := _open_area(open, lo, best, view.y)
		var ys := [hi]
		for edge: float in [0.0, view.y]:
			var y: float = ceilf((lo + edge) / TILE) * TILE - edge
			while y < hi:
				ys.append(y)
				y += TILE
		ys.sort()
		for y: float in ys:
			var area := _open_area(open, lo, y, view.y)
			if area < best_open - 0.5:
				best = y
				best_open = area
	lock.position.y = floorf(best)
	return lock


## Open (see-through) width of each tile row from world y `y0` to `y1`, within the
## columns from x to x + width: rows where the view would show level instead of wall.
func _open_rows(x: float, width: float, y0: float, y1: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var row0 := floori(y0 / TILE)
	for row in range(row0, ceili(y1 / TILE)):
		var w := 0.0
		for col in range(floori(x / TILE), ceili((x + width) / TILE)):
			if not _walls_view(col, row):
				w += minf(x + width, (col + 1) * TILE) - maxf(x, col * TILE)
		out.append(w)
	return out


## Open area (world units squared) a view of height `h` at world y `y` shows, from
## rows measured by _open_rows() starting at world y `y0`.
func _open_area(open: PackedFloat32Array, y0: float, y: float, h: float) -> float:
	var row0 := floori(y0 / TILE)
	var area := 0.0
	for i in open.size():
		var r0 := float((row0 + i) * TILE)
		var cover := minf(y + h, r0 + TILE) - maxf(y, r0)
		if cover > 0.0:
			area += cover * open[i]
	return area


## A tile the camera cannot see through: solid, a boss door, or off the map.
func _walls_view(x: int, y: int) -> bool:
	return is_solid(x, y) or cell(x, y) in ["D", "d"] or x < 0 or x >= width or y < 0 or y >= height


func _arena_lock(rect: Rect2, view: Vector2) -> Rect2:
	return Rect2(Vector2(rect.get_center().x - view.x / 2.0, rect.end.y + TILE * 2 - view.y), view)


func _on_arena_trigger(body: Node, kind: String) -> void:
	if body.is_in_group("player") and has_arena(kind) and not arenas[kind].closed:
		# Deferred: listeners add physics bodies, which is not allowed mid-flush.
		boss_triggered.emit.call_deferred(kind)


# --- spans and merging ------------------------------------------------------------

## One pass over the map: horizontal runs per glyph and row. A defined glyph (E4) is
## indexed under its own glyph, a plain one under its base, so devices of two
## definitions never merge into one body.
func _index_spans() -> void:
	_spans = {}
	_gate_cells = {}
	for y in height:
		var r := rows[y]
		var s := _src[y] if y < _src.size() else r
		var n := r.length()
		var x := 0
		while x < n:
			var key := s[x] if x < s.length() and _defs.has(s[x]) else r[x]
			var x0 := x
			x += 1
			while x < n and (s[x] if x < s.length() and _defs.has(s[x]) else r[x]) == key:
				x += 1
			if key == ".":
				continue
			if not _spans.has(key):
				_spans[key] = {}
			if not _spans[key].has(y):
				_spans[key][y] = []
			_spans[key][y].append(Vector2i(x0, x))


## The glyphs whose cells resolve to `base`: the base itself and every `@def` of it.
func _glyphs_for(base: String) -> Array:
	var out := [base]
	for g in _defs:
		if _defs[g].base == base:
			out.append(g)
	return out


func _base_of(g: String) -> String:
	return _defs[g].base if _defs.has(g) else g


func _params(g: String) -> Dictionary:
	return _defs[g].params if _defs.has(g) else {}


## Greedy merge: horizontal runs of glyph `ch`, then stacked runs with identical spans.
func _merge_rects(ch: String) -> Array[Rect2i]:
	var done: Array[Rect2i] = []
	var by_row: Dictionary = _spans.get(ch, {})
	if by_row.is_empty():
		return done
	var open := {}
	for y in height + 1:
		var spans := {}
		for span in by_row.get(y, []):
			spans[span] = true
		var next_open := {}
		for key in open:
			if spans.has(key):
				var r: Rect2i = open[key]
				r.size.y += 1
				next_open[key] = r
			else:
				done.append(open[key])
		for key in spans:
			if not next_open.has(key):
				next_open[key] = Rect2i(key.x, y, key.y - key.x, 1)
		open = next_open
	return done


## Horizontal runs only (each run is its own object: crumbling / moving blocks).
func _runs(ch: String) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	var by_row: Dictionary = _spans.get(ch, {})
	var ys := by_row.keys()
	ys.sort()
	for y in ys:
		for span in by_row[y]:
			out.append(Rect2i(span.x, y, span.y - span.x, 1))
	return out


func _px(r: Rect2i) -> Rect2:
	return Rect2(Vector2(r.position) * TILE, Vector2(r.size) * TILE)


func _cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE + TILE / 2.0, c.y * TILE + TILE / 2.0)


func _place(node: Node2D, pos: Vector2) -> void:
	node.position = pos
	add_child(node)


## Enemies, bosses and everything they spawn live in `actors`, a CanvasGroup
## whose shader gives the vector drawing a pixel-art outline and edge shading.
func add_actor(node: Node2D, pos := Vector2.INF) -> void:
	if pos != Vector2.INF:
		node.position = pos
	_make_actors()
	actors.add_child(node)


## Level children plus everything inside the actor layer (enemies, bosses).
func entities() -> Array:
	var out: Array = get_children()
	if actors != null:
		out.append_array(actors.get_children())
	return out


func _make_actors() -> void:
	if actors != null:
		return
	actors = CanvasGroup.new()
	actors.name = "Actors"
	var mat := ShaderMaterial.new()
	mat.shader = PIXEL_SHADE
	actors.material = mat
	add_child(actors)
	_fit_actors()
	Autoloads.on_view_changed(_fit_actors)


## pixel_shade's outline (ACTOR_LINE world units) and bevel reach.
const ACTOR_LINE := 0.5


## The actor group is drawn into a buffer as big as its children's bounds plus
## fit_margin DEVICE pixels, and the outline reaches ACTOR_LINE world units past the
## shapes: on a dense screen a fixed margin would cut the outline's outer pixels where
## it touches those bounds (measured: 4 of 6 px left at 12 px per unit).
func _fit_actors() -> void:
	if actors == null or not is_instance_valid(actors):
		return
	var game := Autoloads.node("Game")
	var ppu: float = game.px_per_unit() if game != null else 4.0
	actors.fit_margin = maxf(4.0, ceilf(ACTOR_LINE * ppu) + 1.0)


func _rect_shape(rect: Rect2) -> CollisionShape2D:
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	return cs


func _player():
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("player")


## E8: with more than SLEEP_ABOVE table enemies, those far from the player stop
## processing until it comes near (checked four times a second).
func _physics_process(delta: float) -> void:
	_sleep_clock -= delta
	if _sleep_clock > 0.0 or actors == null:
		return
	_sleep_clock = 0.25
	var list: Array = actors.get_children().filter(func(e): return e.is_in_group("enemy") and _is_table_enemy(e))
	var p = _player()
	if p == null:
		return
	var far := 640.0
	for e in list:
		var sleep: bool = list.size() > SLEEP_ABOVE and (e.global_position - p.global_position).length() > far
		var mode := Node.PROCESS_MODE_DISABLED if sleep else Node.PROCESS_MODE_INHERIT
		if e.process_mode != mode:
			e.process_mode = mode


func _is_table_enemy(e: Node) -> bool:
	var s = e.get_script()
	for entry in ENEMIES.values():
		if s == entry[0]:
			return true
	return false


# --- drawing ----------------------------------------------------------------------

## Stage-device sprites for the cells drawn below (tools/bake_devices.gd). Held as
## constants: a texture loaded inside _draw would be freed while still on screen.
const SPIKES_TEX = preload("res://art/devices/spikes.png")
const MIRROR_TEX = preload("res://art/devices/mirror.png")
const GATE_TEX = preload("res://art/devices/gate.png")
const DOOR_TEX = preload("res://art/devices/door.png")
## Device steel (the family of tools/bake_devices.gd), deep -> light.
const STEEL := [Color("0a1326"), Color("161d33"), Color("3c5576"), Color("5f88a8"), Color("b4d4e6")]

## Draws the tiles of `r` onto `ci` (called from LevelChunk._draw).
func draw_cells(ci: CanvasItem, r: Rect2i) -> void:
	_ci = ci
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := cell(x, y)
			var pos := Vector2(x * TILE, y * TILE)
			if c != "~" and not is_solid(x, y) and _in_water(x, y):
				_ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(0.2, 0.5, 0.85, 0.28))
			match c:
				"#", "e":
					_draw_solid(x, y, pos)
				"=":
					_draw_tile(_trim_tiles, x, y, pos)
				"W":
					_draw_pane(x, y, pos)
				"g":
					if is_solid(x, y):
						_draw_gate(x, y, pos)
				"i":
					_draw_ice(x, y, pos)
				"^", "A", "[", "]":
					_draw_spikes(pos, SPIKES[c])
				"-":
					_draw_catwalk(x, y, pos)
				"f":
					_draw_fake(x, y, pos)
				"/", "\\":
					_draw_mirror(pos, c == "/")
				"~":
					_draw_water(x, y, pos)
				"z":
					# Low gravity: sparse violet motes (a small star or a dot).
					if (x + y) % 3 == 0:
						var hz := absi((x * 73856093) ^ (y * 19349663))
						var mp := pos + Vector2(4 + hz % 8, 4 + (hz >> 3) % 8)
						if hz % 2 == 0:
							_ci.draw_rect(Rect2(mp - Vector2(1, 0), Vector2(3, 1)), Color("b78af3", 0.3))
							_ci.draw_rect(Rect2(mp - Vector2(0, 1), Vector2(1, 3)), Color("b78af3", 0.3))
							_ci.draw_rect(Rect2(mp, Vector2(1, 1)), Color("e2d4ff", 0.6))
						else:
							_ci.draw_rect(Rect2(mp, Vector2(1, 1)), Color("b78af3", 0.5))
							_ci.draw_rect(Rect2(mp + Vector2(0, 2), Vector2(1, 2)), Color("b78af3", 0.18))
				"|":
					# Updraft: light column between two rails, upward chevrons.
					var lift := Color("71dedf")
					_ci.draw_rect(Rect2(pos + Vector2(4, 0), Vector2(8, TILE)), Color(lift, 0.14))
					for rx in [3, 12]:
						_ci.draw_rect(Rect2(pos + Vector2(rx, 0), Vector2(1, TILE)), Color(lift, 0.45))
						_ci.draw_rect(Rect2(pos + Vector2(rx, 6), Vector2(1, 3)), Color("d7edf3", 0.6))
					for chev in [[3.0, 0.7], [10.0, 0.3]]:
						var cy: float = chev[0]
						for k in 4:
							_ci.draw_rect(Rect2(pos + Vector2(7 - k, cy + k), Vector2(1, 2)), Color("d7edf3", chev[1]))
							_ci.draw_rect(Rect2(pos + Vector2(8 + k, cy + k), Vector2(1, 2)), Color("d7edf3", chev[1]))
					_ci.draw_rect(Rect2(pos + Vector2(7, 2), Vector2(2, 1)), Color(1, 1, 1, 0.75))


## Arena doors (the tiles themselves are drawn by the chunks).
func _draw() -> void:
	for kind in arenas:
		var a: Dictionary = arenas[kind]
		if a.get("door") == null:
			continue
		var r: Rect2 = a.door_rect
		if a.closed:
			# Blast shutter (DOOR_TEX cells: single / top / middle / bottom).
			var n := int(r.size.y / TILE)
			for cx in range(int(r.position.x), int(r.end.x), TILE):
				for i in n:
					var piece := 0 if n == 1 else (1 if i == 0 else (3 if i == n - 1 else 2))
					draw_texture_rect_region(DOOR_TEX, Rect2(cx, r.position.y + i * TILE, TILE, TILE),
							Rect2(piece * TILE, 0, TILE, TILE))
		else:
			# Open: the shutter's guide rails, faint, with ticks every half tile.
			var rail := Color("497593", 0.4)
			draw_rect(Rect2(r.position.x + 1, r.position.y, 1, r.size.y), rail)
			draw_rect(Rect2(r.end.x - 2, r.position.y, 1, r.size.y), rail)
			draw_rect(Rect2(r.position.x + 1, r.position.y, r.size.x - 2, 2), Color("497593", 0.5))
			var yy := r.position.y + 4.0
			while yy < r.end.y:
				draw_rect(Rect2(r.position.x + 2, yy, 2, 1), rail)
				draw_rect(Rect2(r.end.x - 4, yy, 2, 1), rail)
				yy += 8.0


func _draw_solid(x: int, y: int, pos: Vector2) -> void:
	_draw_tile(_tileset, x, y, pos)
	if cell(x, y) == "e" and not _looks_solid(x, y - 1):
		_ci.draw_rect(Rect2(pos + Vector2(0, 1), Vector2(TILE, 2)), Color("efcf5f"))


## One tile from a baked tileset (tools/bake_tiles.gd): the column is the mask of
## exposed sides (1 up, 2 right, 4 down, 8 left), the row a surface variant picked
## from the position (plain most of the time).
func _draw_tile(tex: Texture2D, x: int, y: int, pos: Vector2) -> void:
	# Under a kill zone the wall goes on down into the void: no floor cap there.
	var m := (1 if not _looks_solid(x, y - 1) and cell(x, y - 1) != "*" else 0) | (2 if not _looks_solid(x + 1, y) else 0) \
			| (4 if not _looks_solid(x, y + 1) else 0) | (8 if not _looks_solid(x - 1, y) else 0)
	var hsh := absi((x * 73856093) ^ (y * 19349663)) % 20
	var v := 0 if hsh < 11 else (1 if hsh < 15 else (2 if hsh < 18 else 3))
	_ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), _tile_src(tex, m, v))
	# Deep inside a wall: darker, so the surfaces read first.
	if m == 0:
		var depth := 1 if _surrounded(x, y, 1) else 0
		if depth == 1 and _surrounded(x, y, 2):
			depth = 2
		if depth > 0:
			_ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(0.02, 0.03, 0.09, 0.2 * depth))


## Source rect of atlas cell (col, row): the 16-px grid of a 1x set or the padded grid
## of an HD one (HdTex).
static func _tile_src(tex: Texture2D, col: int, row: int) -> Rect2:
	if HdTex.is_hd(tex):
		return HdTex.cell_src(col, row)
	return Rect2(col * TILE, row * TILE, TILE, TILE)


func _surrounded(x: int, y: int, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if (absi(dx) == r or absi(dy) == r) and not _looks_solid(x + dx, y + dy):
				return false
	return true


## Tileset for a stage theme (falls back to the training set).
static func tileset(theme: String) -> Texture2D:
	var path := TILESET_DIR + theme + ".png"
	if not ResourceLoader.exists(path):
		path = TILESET_DIR + "training.png"
	if not _tilesets.has(path):
		_tilesets[path] = load(path)
	return _tilesets[path]


## A non-water cell that sits inside a body of water (water above, or on both sides).
func _in_water(x: int, y: int) -> bool:
	return cell(x, y - 1) == "~" or (cell(x - 1, y) == "~" and cell(x + 1, y) == "~")


func _draw_ice(x: int, y: int, pos: Vector2) -> void:
	_draw_tile(_ice_tiles, x, y, pos)


func _draw_water(x: int, y: int, pos: Vector2) -> void:
	_ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(0.2, 0.5, 0.85, 0.28))
	if cell(x, y - 1) != "~":
		# Surface: bright rim with wave crests and troughs, a lit band under it.
		_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color(0.7, 0.9, 1.0, 0.6))
		_ci.draw_rect(Rect2(pos + Vector2(0, 1), Vector2(TILE, 1)), Color(0.55, 0.8, 1.0, 0.25))
		for k in 4:
			var wave := (x * 4 + k) % 5
			if wave == 0:
				_ci.draw_rect(Rect2(pos + Vector2(k * 4, 0), Vector2(3, 1)), Color(0.93, 0.99, 1.0, 0.9))
			elif wave == 3:
				_ci.draw_rect(Rect2(pos + Vector2(k * 4 + 1, 1), Vector2(2, 1)), Color(0.85, 0.95, 1.0, 0.45))
	else:
		# Deep water: an occasional caustic glint.
		var hw := absi((x * 73856093) ^ (y * 19349663))
		if hw % 3 == 0:
			_ci.draw_rect(Rect2(pos + Vector2(2 + hw % 10, 3 + (hw >> 4) % 10), Vector2(3, 1)), Color(0.6, 0.85, 1.0, 0.18))


## Fake tiles look like solid ground unless Vanguard HEAD reveals them.
func _draw_fake(x: int, y: int, pos: Vector2) -> void:
	if reveal:
		# Scanned void: faint gold fill, dashed frame, solid corner brackets, a pixel X.
		var g := Color("f0b84a")
		_ci.draw_rect(Rect2(pos + Vector2(1, 1), Vector2(TILE - 2, TILE - 2)), Color(g, 0.08))
		for i in range(4, 12, 4):
			_ci.draw_rect(Rect2(pos + Vector2(i, 1), Vector2(2, 1)), Color(g, 0.6))
			_ci.draw_rect(Rect2(pos + Vector2(i, 14), Vector2(2, 1)), Color(g, 0.6))
			_ci.draw_rect(Rect2(pos + Vector2(1, i), Vector2(1, 2)), Color(g, 0.6))
			_ci.draw_rect(Rect2(pos + Vector2(14, i), Vector2(1, 2)), Color(g, 0.6))
		for c in [Vector2(1, 1), Vector2(12, 1), Vector2(1, 12), Vector2(12, 12)]:
			_ci.draw_rect(Rect2(pos + Vector2(c.x, 1.0 if c.y < 8 else 14.0), Vector2(3, 1)), Color(g, 0.9))
			_ci.draw_rect(Rect2(pos + Vector2(1.0 if c.x < 8 else 14.0, c.y), Vector2(1, 3)), Color(g, 0.9))
		for i in 6:
			_ci.draw_rect(Rect2(pos + Vector2(5 + i, 5 + i), Vector2(1, 1)), Color(g, 0.55))
			_ci.draw_rect(Rect2(pos + Vector2(10 - i, 5 + i), Vector2(1, 1)), Color(g, 0.55))
	else:
		_draw_solid(x, y, pos)


## What tiles join with: solids, unrevealed fake tiles and standing cover. Off the map
## everything counts as solid (E1), so walls run on past the edge of the screen.
func _looks_solid(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= width or y >= height:
		return true
	return is_solid(x, y) or (cell(x, y) == "f" and not reveal) or _cover_solid(x, y)


## Sealed gate: solid until a cross-stage change opens it (see `; @alt`).
func _draw_gate(x: int, y: int, pos: Vector2) -> void:
	# Gold posts, shutter slats with a hazard band; the top cell carries the lock.
	var top := cell(x, y - 1) != "g"
	var bottom := cell(x, y + 1) != "g"
	var piece := (0 if bottom else 1) if top else (3 if bottom else 2)
	_ci.draw_texture_rect_region(GATE_TEX, Rect2(pos, Vector2(TILE, TILE)),
			Rect2(piece * TILE, 0, TILE, TILE))


## Two steel spikes with red tips on a bolted base, turned so the base sits on the
## solid the strip is attached to (E7: floor, ceiling, left or right wall).
func _draw_spikes(pos: Vector2, side: Vector2i) -> void:
	if _hd:
		_draw_spikes_hd(pos, side)
		return
	if side == Vector2i.DOWN:
		_ci.draw_texture(SPIKES_TEX, pos)
		return
	var angle := PI if side == Vector2i.UP else (PI / 2.0 if side == Vector2i.LEFT else -PI / 2.0)
	_ci.draw_set_transform(pos + Vector2(TILE, TILE) / 2.0, angle)
	_ci.draw_texture(SPIKES_TEX, -Vector2(TILE, TILE) / 2.0)
	_ci.draw_set_transform(Vector2.ZERO)


func _draw_mirror(pos: Vector2, slash: bool) -> void:
	# Reflector plate on the diagonal, clamped at both ends.
	_ci.draw_texture_rect_region(MIRROR_TEX, Rect2(pos, Vector2(TILE, TILE)),
			Rect2((0 if slash else 1) * TILE, 0, TILE, TILE))


## Catwalk (E5): a steel deck across the top of the cell over a light truss. At an end
## against a wall a bracket holds it; at a free end a post runs down to the ground when
## there is ground within POST_REACH cells, else the truss just ends in a short cap.
func _draw_catwalk(x: int, y: int, pos: Vector2) -> void:
	if _hd:
		_draw_catwalk_hd(x, y, pos)
		return
	_ci.draw_rect(Rect2(pos, Vector2(TILE, 4)), STEEL[0])
	_ci.draw_rect(Rect2(pos + Vector2(0, 0), Vector2(TILE, 1)), STEEL[4])
	_ci.draw_rect(Rect2(pos + Vector2(0, 1), Vector2(TILE, 2)), STEEL[3])
	for k in range(2, TILE, 4):
		_ci.draw_rect(Rect2(pos + Vector2(k, 1), Vector2(1, 2)), STEEL[2])
	# Truss under the deck: a chord and diagonals.
	_ci.draw_rect(Rect2(pos + Vector2(0, 8), Vector2(TILE, 1)), Color(STEEL[2], 0.9))
	for k in 4:
		_ci.draw_rect(Rect2(pos + Vector2(1 + k, 4 + k), Vector2(1, 1)), Color(STEEL[2], 0.9))
		_ci.draw_rect(Rect2(pos + Vector2(14 - k, 4 + k), Vector2(1, 1)), Color(STEEL[2], 0.9))
	for side in [-1, 1]:
		var nx: int = x + side
		if cell(nx, y) == "-":
			continue
		var ex: float = pos.x + (0.0 if side < 0 else TILE - 2.0)
		if is_solid(nx, y):
			# Wall bracket.
			_ci.draw_rect(Rect2(ex, pos.y, 2, 7), STEEL[1])
			_ci.draw_rect(Rect2(ex, pos.y + 4, 2, 1), STEEL[3])
		else:
			var ground := _post_ground(x, y)
			var length := float(ground * TILE - 3) if ground > 0 else 6.0
			_ci.draw_rect(Rect2(ex, pos.y + 3, 2, length), STEEL[1])
			_ci.draw_rect(Rect2(ex + (1.0 if side < 0 else 0.0), pos.y + 3, 1, length), STEEL[2])
			if ground > 0:
				# Foot plate on the ground.
				_ci.draw_rect(Rect2(ex - 1.0, pos.y + ground * TILE - 1.0, 4, 1), STEEL[3])


## Cells a free catwalk post may reach down to the ground.
const POST_REACH := 6
## Cells a post may pass on its way down (anything else ends it in the air).
const POST_THROUGH := [".", "z", "|", "~", "P", "C", "G", "w", "t", "y", "j", "+", "s"]


## Rows from the catwalk at (x, y) down to the top of the ground under it (0: none
## within POST_REACH, or something other than air in the way).
func _post_ground(x: int, y: int) -> int:
	for k in range(1, POST_REACH + 1):
		if y + k >= height:
			return 0
		if is_solid(x, y + k):
			return k
		if not cell(x, y + k) in POST_THROUGH:
			return 0
	return 0


## Pane (E2): a solid drawn as glass, ice or a grille over its own cell's back layer
## (which shows the sky when the pane looks out). Framed where it meets anything but
## another pane.
func _draw_pane(x: int, y: int, pos: Vector2) -> void:
	var look: String = PANES.get(meta.get("id", ""), "glass")
	if _hd and look == "glass":
		_draw_pane_hd(x, y, pos)
		return
	var cell_rect := Rect2(pos, Vector2(TILE, TILE))
	var h := absi((x * 73856093) ^ (y * 19349663))
	match look:
		"ice":
			_ci.draw_rect(cell_rect, Color(0.75, 0.9, 1.0, 0.34))
			for i in 3:
				var fx := float(2 + (h >> (i * 3)) % 12)
				var fy := float(2 + (h >> (i * 3 + 9)) % 12)
				_ci.draw_rect(Rect2(pos + Vector2(fx, fy), Vector2(2, 1)), Color(1, 1, 1, 0.55))
			for k in 6:
				_ci.draw_rect(Rect2(pos + Vector2(3 + k, 12 - k * 2), Vector2(1, 2)), Color(0.9, 0.97, 1.0, 0.35))
		"grille":
			_ci.draw_rect(cell_rect, Color(0.1, 0.14, 0.22, 0.25))
			for bx in range(1, TILE, 5):
				_ci.draw_rect(Rect2(pos + Vector2(bx, 0), Vector2(2, TILE)), STEEL[1])
				_ci.draw_rect(Rect2(pos + Vector2(bx, 0), Vector2(1, TILE)), STEEL[2])
			_ci.draw_rect(Rect2(pos + Vector2(0, 7), Vector2(TILE, 2)), STEEL[1])
			_ci.draw_rect(Rect2(pos + Vector2(0, 7), Vector2(TILE, 1)), STEEL[3])
		_:
			_ci.draw_rect(cell_rect, Color(0.55, 0.8, 1.0, 0.16))
			if h % 3 == 0:
				for k in 7:
					_ci.draw_rect(Rect2(pos + Vector2(3 + k, 11 - k), Vector2(1, 1)), Color(1, 1, 1, 0.4))
				for k in 3:
					_ci.draw_rect(Rect2(pos + Vector2(8 + k, 12 - k), Vector2(1, 1)), Color(1, 1, 1, 0.25))
			_ci.draw_rect(Rect2(pos + Vector2(1, 1), Vector2(TILE - 2, 1)), Color(1, 1, 1, 0.12))
	# Frame where the pane ends.
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if cell(x + d.x, y + d.y) == "W":
			continue
		var r := Rect2(pos, Vector2(TILE, 2))
		match d:
			Vector2i.DOWN:
				r = Rect2(pos + Vector2(0, TILE - 2), Vector2(TILE, 2))
			Vector2i.LEFT:
				r = Rect2(pos, Vector2(2, TILE))
			Vector2i.RIGHT:
				r = Rect2(pos + Vector2(TILE - 2, 0), Vector2(2, TILE))
		_ci.draw_rect(r, STEEL[1])
		_ci.draw_rect(r.grow(-0.5), STEEL[2])


## Secret cover (E3, called from Cover._draw): its cells as wall, the stage material
## for '%' and trim for '&', joined with the walls around it.
func draw_cover(ci: CanvasItem, cells: Dictionary) -> void:
	_ci = ci
	for c: Vector2i in cells:
		_draw_tile(_trim_tiles if cells[c] == "&" else _tileset, c.x, c.y, Vector2(c) * TILE)


# --- back layer (E2) ------------------------------------------------------------------

## Draws the back layer of `r` onto `ci` (LevelChunk with `back` set): the automatic
## back wall, `;B|` walls, windows and props, and the themed void of kill zones. It
## reads what _compute_back stored and draws in passes (every wall texture, then the
## darkening as one rect per run, then edges and props), so a chunk is a few batches.
func draw_back(ci: CanvasItem, r: Rect2i) -> void:
	_ci = ci
	if _codes.size() != width * height or width == 0:
		return
	var star := 42  # '*'
	var walls := _back_kind.size() == width * height
	if walls:
		for y in range(r.position.y, r.end.y):
			var row := y * width
			for x in range(r.position.x, r.end.x):
				if _back_kind[row + x] > 0 and _codes[row + x] != star:
					var hsh := absi((x * 73856093) ^ (y * 19349663)) % 20
					var v := 0 if hsh < 11 else (1 if hsh < 15 else (2 if hsh < 18 else 3))
					_ci.draw_texture_rect_region(_tileset, Rect2(x * TILE, y * TILE, TILE, TILE),
							_tile_src(_tileset, 0, v))
	if _spans.has("*"):
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if _codes[y * width + x] == star:
					_draw_void(x, y, Vector2(x * TILE, y * TILE))
	if not walls:
		return
	# Darkened to a back wall (':' a lighter panel tone): one rect per run of a tone.
	var tones := [Color(), Color(0.03, 0.04, 0.1, 0.72), Color(0.03, 0.04, 0.1, 0.6)]
	for y in range(r.position.y, r.end.y):
		var row := y * width
		var x := r.position.x
		while x < r.end.x:
			var k := _back_kind[row + x]
			if k == 0 or _codes[row + x] == star:
				x += 1
				continue
			var x0 := x
			while x < r.end.x and _back_kind[row + x] == k and _codes[row + x] != star:
				x += 1
			_ci.draw_rect(Rect2(x0 * TILE, y * TILE, (x - x0) * TILE, TILE), tones[k])
	# Panel seams; contact shadows under the solids around a room (3 px), and the wall's
	# cut edge where the backdrop shows (1 px).
	var shadow := Color(0.0, 0.0, 0.04, 0.3)
	var cut := Color(0.0, 0.0, 0.03, 0.85)
	for y in range(r.position.y, r.end.y):
		var row := y * width
		for x in range(r.position.x, r.end.x):
			var i := row + x
			if _back_kind[i] == 0 or _codes[i] == star:
				continue
			var pos := Vector2(x * TILE, y * TILE)
			if _back_kind[i] == 2:
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color(0.0, 0.0, 0.05, 0.45))
				_ci.draw_rect(Rect2(pos, Vector2(1, TILE)), Color(0.0, 0.0, 0.05, 0.45))
				_ci.draw_rect(Rect2(pos + Vector2(1, 1), Vector2(TILE - 1, 1)), Color(1, 1, 1, 0.05))
			var e := _back_edges[i]
			if e == 0:
				continue
			for side in 4:
				var thick := 0.0
				var c := shadow
				if e & (1 << side):
					thick = 3.0
				elif e & (16 << side):
					thick = 1.0
					c = cut
				else:
					continue
				match side:
					0:
						_ci.draw_rect(Rect2(pos, Vector2(TILE, thick)), c)
					1:
						_ci.draw_rect(Rect2(pos + Vector2(TILE - thick, 0), Vector2(thick, TILE)), c)
					2:
						_ci.draw_rect(Rect2(pos + Vector2(0, TILE - thick), Vector2(TILE, thick)), c)
					3:
						_ci.draw_rect(Rect2(pos, Vector2(thick, TILE)), c)
	for y in range(r.position.y, r.end.y):
		if not back_lines.has(y):
			continue
		var line: String = back_lines[y]
		for x in range(r.position.x, mini(r.end.x, line.length())):
			var b := line[x]
			if b == "_":
				_draw_window_frame(x, y, Vector2(x * TILE, y * TILE))
			elif b in ["T", "L", "=", "!", "S"] and _codes[y * width + x] != star \
					and not (is_solid(x, y) and cell(x, y) != "W"):
				_draw_prop(b, x, y, Vector2(x * TILE, y * TILE))


## `;B|` window '_' (E2b): a steel frame where it meets back wall (lintel, jambs and a
## deeper sill with a lit top), its inner edge lit.
func _draw_window_frame(x: int, y: int, pos: Vector2) -> void:
	# side: [neighbour, frame rect, lit inner edge, its colour]
	var sides := [
		[Vector2i.UP, Rect2(0, 0, TILE, 2), Rect2(0, 1, TILE, 1), STEEL[2]],
		[Vector2i.RIGHT, Rect2(TILE - 2, 0, 2, TILE), Rect2(TILE - 2, 0, 1, TILE), STEEL[2]],
		[Vector2i.DOWN, Rect2(0, TILE - 3, TILE, 3), Rect2(0, TILE - 3, TILE, 1), STEEL[3]],
		[Vector2i.LEFT, Rect2(0, 0, 2, TILE), Rect2(1, 0, 1, TILE), STEEL[2]],
	]
	for s in sides:
		var d: Vector2i = s[0]
		if back_glyph(x + d.x, y + d.y) == "_" or not has_back_wall(x + d.x, y + d.y):
			continue
		var frame: Rect2 = s[1]
		var lit: Rect2 = s[2]
		_ci.draw_rect(Rect2(pos + frame.position, frame.size), STEEL[1])
		_ci.draw_rect(Rect2(pos + lit.position, lit.size), s[3])


## Kill zone (E7): the stage's themed void, solid dark with its pattern and a hot edge
## where its surface is open.
func _draw_void(x: int, y: int, pos: Vector2) -> void:
	var style: String = VOIDS.get(meta.get("id", ""), "vacuum")
	if _hd and style == "vacuum":
		_draw_void_hd(x, y, pos)
		return
	var h := absi((x * 73856093) ^ (y * 19349663))
	var top := cell(x, y - 1) != "*" and not is_solid(x, y - 1)
	var cell_rect := Rect2(pos, Vector2(TILE, TILE))
	match style:
		"shredder":
			_ci.draw_rect(cell_rect, Color("12151d"))
			for k in 4:
				var bx := pos.x + k * 4 + ((y * 2) % 4)
				_ci.draw_rect(Rect2(bx, pos.y + 4, 1, 10), Color("3a4152"))
			if top:
				for k in 4:
					_ci.draw_colored_polygon(PackedVector2Array([pos + Vector2(k * 4, 6), pos + Vector2(k * 4 + 2, 0),
							pos + Vector2(k * 4 + 4, 6)]), Color("8a93a6"))
				_ci.draw_rect(Rect2(pos + Vector2(0, 6), Vector2(TILE, 1)), Color("e34f5b"))
		"molten":
			_ci.draw_rect(cell_rect, Color("4a1408"))
			_ci.draw_rect(Rect2(pos + Vector2(0, 6), Vector2(TILE, 10)), Color("2c0a06"))
			_ci.draw_rect(Rect2(pos + Vector2(2 + h % 10, 4 + (h >> 4) % 8), Vector2(3, 1)), Color("ef9352", 0.7))
			if top:
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 3)), Color("f0b84a"))
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color("fff0b0"))
				_ci.draw_rect(Rect2(pos + Vector2(0, 3), Vector2(TILE, 2)), Color("d0602e"))
		"magnetic":
			_ci.draw_rect(cell_rect, Color("1b1230"))
			for k in 3:
				var ly := pos.y + 3 + k * 5
				var off := float((x + k) % 2) * 3.0
				_ci.draw_rect(Rect2(pos.x + off, ly, 5, 1), Color("b78af3", 0.6))
				_ci.draw_rect(Rect2(pos.x + off + 8, ly, 5, 1), Color("71dedf", 0.45))
			if top:
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color("e2d4ff"))
				_ci.draw_rect(Rect2(pos + Vector2(0, 1), Vector2(TILE, 1)), Color("b78af3", 0.6))
		"bus":
			_ci.draw_rect(cell_rect, Color("141a28"))
			_ci.draw_rect(Rect2(pos + Vector2(3, 0), Vector2(2, TILE)), Color("8a6d2a"))
			_ci.draw_rect(Rect2(pos + Vector2(11, 0), Vector2(2, TILE)), Color("8a6d2a"))
			var zx := pos.x + 5.0
			for k in 4:
				_ci.draw_rect(Rect2(zx + (k % 2) * 3.0, pos.y + 2 + k * 3, 3, 1), Color("fff3a8", 0.8))
			if top:
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 2)), Color("efcf5f"))
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color("fff3a8"))
		"data":
			_ci.draw_rect(cell_rect, Color("0c0a1c"))
			for k in 3:
				var dx := float(1 + (h >> (k * 4)) % 12)
				var dy := float(1 + (h >> (k * 4 + 2)) % 12)
				_ci.draw_rect(Rect2(pos + Vector2(dx, dy), Vector2(2, 2)), Color("3de0ee", 0.35 + 0.15 * k))
			if top:
				for k in range(0, TILE, 2):
					_ci.draw_rect(Rect2(pos + Vector2(k, (k / 2 + x) % 2), Vector2(1, 1)), Color("c8fbff"))
				_ci.draw_rect(Rect2(pos + Vector2(0, 2), Vector2(TILE, 1)), Color("b78af3", 0.7))
		_:
			_ci.draw_rect(cell_rect, Color("05060c"))
			if h % 3 == 0:
				_ci.draw_rect(Rect2(pos + Vector2(2 + h % 11, 3 + (h >> 5) % 10), Vector2(1, 1)), Color(0.8, 0.9, 1.0, 0.5))
			if top:
				_ci.draw_rect(Rect2(pos, Vector2(TILE, 1)), Color("8fd8ff"))
				_ci.draw_rect(Rect2(pos + Vector2(0, 1), Vector2(TILE, 2)), Color("8fd8ff", 0.25))


## `;B|` props (E2b), drawn dim over the back wall: column, lamp, pipe or rail, cable,
## shelf or sign.
func _draw_prop(b: String, x: int, y: int, pos: Vector2) -> void:
	var dim := Color(0.55, 0.6, 0.7)
	match b:
		"T":
			_ci.draw_rect(Rect2(pos + Vector2(4, 0), Vector2(8, TILE)), STEEL[0])
			_ci.draw_rect(Rect2(pos + Vector2(5, 0), Vector2(6, TILE)), STEEL[1])
			_ci.draw_rect(Rect2(pos + Vector2(6, 0), Vector2(1, TILE)), STEEL[2] * dim)
			if back_glyph(x, y - 1) != "T":
				_ci.draw_rect(Rect2(pos + Vector2(3, 0), Vector2(10, 2)), STEEL[2] * dim)
			if back_glyph(x, y + 1) != "T":
				_ci.draw_rect(Rect2(pos + Vector2(3, TILE - 2), Vector2(10, 2)), STEEL[2] * dim)
		"L":
			# Lamp: housing at the top of the cell, a warm cone down the cell.
			_ci.draw_colored_polygon(PackedVector2Array([pos + Vector2(5, 3), pos + Vector2(11, 3),
					pos + Vector2(15, TILE), pos + Vector2(1, TILE)]), Color("f0b84a", 0.1))
			_ci.draw_rect(Rect2(pos + Vector2(4, 0), Vector2(8, 3)), STEEL[0])
			_ci.draw_rect(Rect2(pos + Vector2(5, 1), Vector2(6, 2)), Color("ffe3a0"))
			_ci.draw_rect(Rect2(pos + Vector2(6, 3), Vector2(4, 1)), Color("f0b84a", 0.6))
		"=":
			_ci.draw_rect(Rect2(pos + Vector2(0, 6), Vector2(TILE, 5)), STEEL[0])
			_ci.draw_rect(Rect2(pos + Vector2(0, 7), Vector2(TILE, 3)), STEEL[1])
			_ci.draw_rect(Rect2(pos + Vector2(0, 7), Vector2(TILE, 1)), STEEL[2] * dim)
			if back_glyph(x - 1, y) != "=":
				_ci.draw_rect(Rect2(pos + Vector2(0, 5), Vector2(3, 7)), STEEL[2] * dim)
		"!":
			_ci.draw_rect(Rect2(pos + Vector2(7, 0), Vector2(2, TILE)), STEEL[0])
			_ci.draw_rect(Rect2(pos + Vector2(7, 0), Vector2(1, TILE)), Color("8a6d2a"))
			if (x + y) % 3 == 0:
				_ci.draw_rect(Rect2(pos + Vector2(6, 6), Vector2(4, 2)), STEEL[2] * dim)
		"S":
			if (x * 3 + y) % 2 == 0:
				# Shelf with two crates.
				_ci.draw_rect(Rect2(pos + Vector2(0, 11), Vector2(TILE, 2)), STEEL[2] * dim)
				_ci.draw_rect(Rect2(pos + Vector2(2, 6), Vector2(5, 5)), Color("6b4f36") * dim)
				_ci.draw_rect(Rect2(pos + Vector2(9, 8), Vector2(5, 3)), Color("3c5576") * dim)
			else:
				# Sign plate with an arrow.
				_ci.draw_rect(Rect2(pos + Vector2(2, 4), Vector2(12, 7)), STEEL[0])
				_ci.draw_rect(Rect2(pos + Vector2(3, 5), Vector2(10, 5)), Color("8a6d2a") * dim)
				_ci.draw_rect(Rect2(pos + Vector2(5, 7), Vector2(5, 1)), Color("f0b84a"))
				_ci.draw_rect(Rect2(pos + Vector2(9, 6), Vector2(1, 3)), Color("f0b84a"))


# --- HD WORLD drawing (stages whose tileset is HD: HdPalette.HD_STAGES) ---------------------

## Spikes: the baked HD cell (pointing up from the cell's bottom), turned for the other
## sides like the 1x sprite.
func _draw_spikes_hd(pos: Vector2, side: Vector2i) -> void:
	var tex := HdTex.get_tex("res://art/hd/devices/spikes.png")
	var angle: float = {Vector2i.DOWN: 0.0, Vector2i.UP: PI, Vector2i.LEFT: PI * 0.5, Vector2i.RIGHT: -PI * 0.5}[side]
	_ci.draw_set_transform(pos + Vector2(TILE, TILE) / 2.0, angle)
	_ci.draw_texture_rect_region(tex, Rect2(-Vector2(TILE, TILE) / 2.0, Vector2(TILE, TILE)), HdTex.cell_src(0, 0))
	_ci.draw_set_transform(Vector2.ZERO)


## Catwalk: the baked deck and truss, then the ends (same rules as the 1x one: a wall
## bracket against a solid, else a post down to the ground within POST_REACH).
func _draw_catwalk_hd(x: int, y: int, pos: Vector2) -> void:
	var tex := HdTex.get_tex("res://art/hd/props/catwalk.png")
	_ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), HdTex.cell_src(0, 0))
	var s: Array = HdStyle.STEEL
	var ow := HdStyle.OUTLINE
	for side in [-1, 1]:
		var nx: int = x + side
		if cell(nx, y) == "-":
			continue
		var ex: float = pos.x + (0.0 if side < 0 else TILE)
		if is_solid(nx, y):
			# Wall bracket: a plate on the wall and a strut under the deck.
			var inx: float = ex - side * 3.5
			HdDraw.line_o(_ci, Vector2(ex - side * 0.6, pos.y + 8.5), Vector2(inx, pos.y + 4.2), 1.0, s[2])
			HdDraw.poly_o(_ci, HdDraw.rrect_points(Rect2(ex - (1.6 if side > 0 else 0.0), pos.y - 0.2, 1.6, 9.8), 0.4), s[2])
			_ci.draw_rect(Rect2(ex - (1.6 if side > 0 else 0.0) + 0.3, pos.y + 0.4, 0.4, 8.6), s[3])
		else:
			# Deck end cap, then a post (or a short stub) under it.
			var cx: float = ex - side * 1.4
			var ground := _post_ground(x, y)
			var length := float(ground * TILE) - 4.0 if ground > 0 else 6.0
			var top := pos.y + 4.0
			HdDraw.poly_o(_ci, HdDraw.rrect_points(Rect2(cx - 0.9, top, 1.8, length), 0.3), s[2])
			_ci.draw_rect(Rect2(cx - 0.9 + (0.25 if side > 0 else 0.95), top + 0.3, 0.45, length - 0.6), s[3])
			if ground > 0:
				HdDraw.poly_o(_ci, HdDraw.rrect_points(Rect2(cx - 2.2, pos.y + ground * TILE - 1.4, 4.4, 1.4), 0.3), s[3])
			_ci.draw_rect(Rect2(ex - (ow if side > 0 else 0.0), pos.y, ow, 4.6), HdStyle.INK)


## Glass pane: tinted glass over the cell's back layer, a soft reflection gradient, a
## diagonal glint on some cells, and a steel frame with an ink line where the pane ends.
func _draw_pane_hd(x: int, y: int, pos: Vector2) -> void:
	var glass: Color = _hd_pal.get("glass", Color("8cc8ff"))
	var h := absi((x * 73856093) ^ (y * 19349663))
	var cell_rect := Rect2(pos, Vector2(TILE, TILE))
	_ci.draw_rect(cell_rect, Color(glass, 0.14))
	_ci.draw_rect(Rect2(pos, Vector2(TILE, 5)), Color(glass, 0.08))
	if h % 3 == 0:
		HdDraw.poly(_ci, PackedVector2Array([pos + Vector2(2, 14), pos + Vector2(11, 3), pos + Vector2(13.5, 3),
				pos + Vector2(4.5, 14)]), Color(1, 1, 1, 0.13))
		HdDraw.line(_ci, pos + Vector2(9.5, 13), pos + Vector2(14, 7.5), 0.6, Color(1, 1, 1, 0.16))
	var s: Array = HdStyle.STEEL
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if cell(x + d.x, y + d.y) == "W":
			continue
		var r := Rect2(pos, Vector2(TILE, 2))
		match d:
			Vector2i.DOWN:
				r = Rect2(pos + Vector2(0, TILE - 2), Vector2(TILE, 2))
			Vector2i.LEFT:
				r = Rect2(pos, Vector2(2, TILE))
			Vector2i.RIGHT:
				r = Rect2(pos + Vector2(TILE - 2, 0), Vector2(2, TILE))
		_ci.draw_rect(r, HdStyle.INK)
		_ci.draw_rect(r.grow(-0.4), s[2])
		_ci.draw_rect(Rect2(r.position + Vector2(0.4, 0.4), Vector2(r.size.x - 0.8, 0.35) if d.y != 0 else Vector2(0.35, r.size.y - 0.8)), s[3])


## Kill zone ("vacuum"): a deep gradient void with faint motes, and a glowing edge line
## where its surface is open (the danger line reads on every backdrop).
func _draw_void_hd(x: int, y: int, pos: Vector2) -> void:
	var void_c: Color = _hd_pal.get("void", Color("05060c"))
	var edge: Color = _hd_pal.get("void_edge", Color("8fd8ff"))
	var h := absi((x * 73856093) ^ (y * 19349663))
	var top := cell(x, y - 1) != "*" and not is_solid(x, y - 1)
	_ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), void_c)
	if h % 3 == 0:
		HdDraw.disc(_ci, pos + Vector2(2.5 + h % 11, 3.5 + (h >> 5) % 10), 0.35, Color(edge, 0.45))
	if top:
		_ci.draw_rect(Rect2(pos, Vector2(TILE, 5)), Color(edge, 0.08))
		_ci.draw_rect(Rect2(pos, Vector2(TILE, 2)), Color(edge, 0.18))
		_ci.draw_rect(Rect2(pos, Vector2(TILE, 0.6)), edge)
		_ci.draw_rect(Rect2(pos, Vector2(TILE, 0.25)), Color(1, 1, 1, 0.8))
