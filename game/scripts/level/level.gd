extends Node2D
## Builds a stage from an ASCII map. The full tile legend and the `; @key value`
## metadata header are documented in levels/README.md.
## Placeholder until real tile art exists: solid tiles are merged into as few
## collision rectangles as possible and drawn with draw_* calls.
##
## The level does not touch save data: the caller passes `collected` ids and the
## `reveal` flag, and listens to the signals below.

signal pickup_collected(pickup)
## kind: "main" (B / D / K markers) or "hidden" (b / d / Y markers).
signal boss_triggered(kind: String)

const TILE := 16
const Layers = preload("res://scripts/core/layers.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const Turret = preload("res://scripts/enemies/turret.gd")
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
const LevelChunk = preload("res://scripts/level/level_chunk.gd")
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
## Map chars that are solid for collision (cracked walls, doors, crumbling and
## moving blocks have their own bodies).
const SOLID_CHARS := ["#", ">", "<", "v", "u", "i", "e", "g"]
## Non-solid zones the player reacts to (see player.gd _zone_effects).
const ZONES := {"~": "water", "z": "lowg", "|": "lift"}
const ARENA_MARKERS := {
	"main": {"trigger": "B", "door": "D", "spawn": "K"},
	"hidden": {"trigger": "b", "door": "d", "spawn": "Y"},
}

var stage_id := ""
var collected: Array = []
## `; @key value` header lines (id, name, desc, order, boss, weapon, ...).
var meta := {}
var rows := PackedStringArray()
var width := 0
var height := 0
var spawn := Vector2.ZERO
var checkpoints: Array = []
var goal: Area2D = null
var solid_rects: Array[Rect2i] = []
var breakables: Array = []
var lasers: Array = []
## kind -> {"rect": Rect2 (inner arena), "camera": Rect2, "spawn": Vector2,
##          "door": StaticBody2D, "door_rect": Rect2, "closed": bool}
## "camera" is the lock rect of the 384x216 design view; the view is not always that
## size, so the stage camera asks arena_camera(kind, view) instead.
var arenas := {}
var reveal := false
var chunks: Array = []
## Canvas item the tile helpers draw on (the chunk being drawn).
var _ci: CanvasItem
## `func(req: String) -> bool` used for `; @alt` / `; @change` lines (GDD §5-4
## cross-stage changes). Unset = every requirement unmet (original layout).
var actors: CanvasGroup
var _tileset: Texture2D
var _ice_tiles: Texture2D
static var _tilesets := {}
var condition := Callable()
## `; @change` texts whose requirement is met for this load.
var active_changes: Array = []

# Main-arena shortcuts kept for older code / tests.
var boss_spawn := Vector2.INF
var boss_arena := Rect2()
var boss_camera := Rect2()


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


## Repeatable keys `alt` and `change` are collected into the arrays `alts` and
## `changes` (one entry per line); every other key keeps its last value.
static func parse_meta(text: String) -> Dictionary:
	var out := {"alts": [], "changes": []}
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("; @"):
			var body := line.substr(3)
			var space := body.find(" ")
			if space > 0:
				var key := body.substr(0, space)
				var value := body.substr(space + 1).strip_edges()
				if key == "alt" or key == "change":
					out[key + "s"].append(value)
				else:
					out[key] = value
	return out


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
	meta = parse_meta(text)
	rows.clear()
	for raw in text.split("\n"):
		var line := raw.trim_suffix("\r")
		if line.begins_with(";"):
			continue
		rows.append(line)
	while rows.size() > 0 and rows[rows.size() - 1].strip_edges().is_empty():
		rows.remove_at(rows.size() - 1)
	_apply_alts()
	active_changes = changes_met(meta, condition)
	height = rows.size()
	width = 0
	for r in rows:
		width = maxi(width, r.length())
	_build()


## `; @alt <char> <requirement> <before> <after>`: every <char> in the map
## becomes <after> when the requirement is met, otherwise <before>.
func _apply_alts() -> void:
	for line in meta.get("alts", []):
		var bits: PackedStringArray = line.split(" ", false)
		if bits.size() < 4 or bits[0].length() != 1:
			push_warning("bad @alt line: " + line)
			continue
		var met: bool = condition.is_valid() and condition.call(bits[1])
		var to: String = bits[3] if met else bits[2]
		for i in rows.size():
			rows[i] = rows[i].replace(bits[0], to)


func pixel_size() -> Vector2:
	return Vector2(width * TILE, height * TILE)


func cell(x: int, y: int) -> String:
	if y < 0 or y >= height or x < 0:
		return "."
	var r := rows[y]
	return r[x] if x < r.length() else "."


func cell_at(pos: Vector2) -> String:
	return cell(floori(pos.x / TILE), floori(pos.y / TILE))


func is_solid(x: int, y: int) -> bool:
	return SOLID_CHARS.has(cell(x, y))


## "water", "lowg", "lift" or "" for the tile at a world position.
func zone_at(pos: Vector2) -> String:
	return ZONES.get(cell_at(pos), "")


func is_ice_at(pos: Vector2) -> bool:
	return cell_at(pos) == "i"


func set_reveal(value: bool) -> void:
	reveal = value
	for b in breakables:
		if is_instance_valid(b):
			b.reveal = value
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


# --- build ----------------------------------------------------------------------

func _build() -> void:
	_tileset = tileset(meta.get("id", "training"))
	_ice_tiles = tileset("ice")
	for cy in range(0, height, CHUNK):
		for cx in range(0, width, CHUNK):
			var chunk := LevelChunk.new()
			chunk.level = self
			chunk.cells = Rect2i(cx, cy, mini(CHUNK, width - cx), mini(CHUNK, height - cy))
			add_child(chunk)
			chunks.append(chunk)
	solid_rects = []
	for ch in SOLID_CHARS:
		solid_rects.append_array(_merge_rects(ch))
	var body := StaticBody2D.new()
	body.name = "Solids"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	for r in solid_rects:
		body.add_child(_rect_shape(_px(r)))
	# Invisible ceiling 5 tiles above the map: full jumps from the top rows still
	# work, but flight / lifts cannot carry the player off the top of the stage.
	body.add_child(_rect_shape(Rect2(-TILE, -TILE * 6, (width + 2) * TILE, TILE)))
	add_child(body)

	for r in _merge_rects("^"):
		var hazard := Area2D.new()
		hazard.add_to_group("hazard")
		hazard.collision_layer = Layers.HAZARD
		hazard.collision_mask = 0
		hazard.monitoring = false
		var px := _px(r)
		hazard.add_child(_rect_shape(Rect2(px.position.x + 2, px.end.y - 8, px.size.x - 4, 8)))
		add_child(hazard)

	for r in _merge_rects("x"):
		var wall := Breakable.new()
		wall.rect = _px(r)
		add_child(wall)
		breakables.append(wall)

	for pair in [["o", false], ["O", true]]:
		var rects := _merge_rects(pair[0])
		if rects.is_empty():
			continue
		var blink := BlinkPlatform.new()
		blink.phase_b = pair[1]
		for r in rects:
			blink.rects.append(_px(r))
		add_child(blink)

	for r in _runs("c"):
		var crumble := Crumble.new()
		crumble.rect = _px(r)
		add_child(crumble)
	for pair in [["m", Vector2.RIGHT], ["n", Vector2.UP]]:
		for r in _runs(pair[0]):
			var mover := Mover.new()
			mover.rect = _px(r)
			mover.axis = pair[1]
			add_child(mover)
	var electric := _merge_rects("e")
	if not electric.is_empty():
		var floor_node := ElectricFloor.new()
		for r in electric:
			floor_node.rects.append(_px(r))
		add_child(floor_node)

	for kind in ARENA_MARKERS:
		_build_arena_door(kind)

	_make_actors()  # above the tiles, below the player
	var laser_index := 0
	for y in height:
		for x in width:
			var c := cell(x, y)
			var feet := Vector2(x * TILE + TILE / 2.0, (y + 1) * TILE)
			if EMITTERS.has(c):
				_add_laser(x, y, EMITTERS[c][0], EMITTERS[c][1], laser_index)
				laser_index += 1
			elif ArmorData.CAPSULE_CODES.has(c):
				var part: String = ArmorData.CAPSULE_CODES[c]
				if not collected.has(part):
					_add_pickup("part", part, part, feet)
			match c:
				"P":
					spawn = feet
				"w":
					add_actor(Walker.new(), feet)
				"t":
					add_actor(Turret.new(), feet)
				"C":
					var cp := Checkpoint.new()
					_place(cp, feet)
					checkpoints.append(cp)
				"G":
					goal = Goal.new()
					_place(goal, feet)
				"+":
					var id := "%s_hp_%d_%d" % [stage_id, x, y]
					if not collected.has(id):
						_add_pickup("hp", "", id, feet)
				"K", "Y":
					var kind := "main" if c == "K" else "hidden"
					_compute_arena(kind, x, y)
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
	queue_redraw()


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


func _add_laser(x: int, y: int, d: Vector2i, style: String, index: int) -> void:
	var laser := Laser.new()
	laser.style = style
	laser.emitter_rect = Rect2(x * TILE, y * TILE, TILE, TILE)
	laser.phase_offset = index * 1.1
	var pos := Vector2i(x, y)
	var start := _cell_center(pos) + Vector2(d) * (TILE / 2.0)
	var guard := 0
	while guard < 400:
		guard += 1
		pos += d
		var c := cell(pos.x, pos.y)
		if pos.x < 0 or pos.x >= width or pos.y < 0 or pos.y >= height:
			laser.segments.append([start, _cell_center(pos - d) + Vector2(d) * (TILE / 2.0)])
			break
		if is_solid(pos.x, pos.y) or c in ["x", "D", "d", "c", "m", "n"]:
			laser.segments.append([start, _cell_center(pos) - Vector2(d) * (TILE / 2.0)])
			break
		if c == "/" or c == "\\":
			laser.segments.append([start, _cell_center(pos)])
			start = _cell_center(pos)
			if c == "/":
				d = Vector2i(-d.y, -d.x)
			else:
				d = Vector2i(d.y, d.x)
	add_child(laser)
	lasers.append(laser)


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


## Greedy merge: horizontal runs of `ch`, then stacked runs with identical spans.
func _merge_rects(ch: String) -> Array[Rect2i]:
	var done: Array[Rect2i] = []
	var open := {}
	for y in height + 1:
		var spans := {}
		if y < height:
			for span in _row_spans(ch, y):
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
	for y in height:
		for span in _row_spans(ch, y):
			out.append(Rect2i(span.x, y, span.y - span.x, 1))
	return out


func _row_spans(ch: String, y: int) -> Array:
	var spans := []
	var x := 0
	while x < width:
		if cell(x, y) == ch:
			var x0 := x
			while x < width and cell(x, y) == ch:
				x += 1
			spans.append(Vector2i(x0, x))
		else:
			x += 1
	return spans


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


# --- drawing ----------------------------------------------------------------------

## Stage-device sprites for the cells drawn below (tools/bake_devices.gd). Held as
## constants: a texture loaded inside _draw would be freed while still on screen.
const SPIKES_TEX = preload("res://art/devices/spikes.png")
const MIRROR_TEX = preload("res://art/devices/mirror.png")
const GATE_TEX = preload("res://art/devices/gate.png")
const DOOR_TEX = preload("res://art/devices/door.png")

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
				"g":
					_draw_gate(x, y, pos)
				"i":
					_draw_ice(x, y, pos)
				"^":
					_draw_spikes(pos)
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
	var m := (1 if not _looks_solid(x, y - 1) else 0) | (2 if not _looks_solid(x + 1, y) else 0) \
			| (4 if not _looks_solid(x, y + 1) else 0) | (8 if not _looks_solid(x - 1, y) else 0)
	var hsh := absi((x * 73856093) ^ (y * 19349663)) % 20
	var v := 0 if hsh < 11 else (1 if hsh < 15 else (2 if hsh < 18 else 3))
	_ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), Rect2(m * TILE, v * TILE, TILE, TILE))
	# Deep inside a wall: darker, so the surfaces read first.
	if m == 0:
		var depth := 1 if _surrounded(x, y, 1) else 0
		if depth == 1 and _surrounded(x, y, 2):
			depth = 2
		if depth > 0:
			_ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(0.02, 0.03, 0.09, 0.2 * depth))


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


func _looks_solid(x: int, y: int) -> bool:
	var c := cell(x, y)
	return is_solid(x, y) or (c == "f" and not reveal)


## Sealed gate: solid until a cross-stage change opens it (see `; @alt`).
func _draw_gate(x: int, y: int, pos: Vector2) -> void:
	# Gold posts, shutter slats with a hazard band; the top cell carries the lock.
	var top := cell(x, y - 1) != "g"
	var bottom := cell(x, y + 1) != "g"
	var piece := (0 if bottom else 1) if top else (3 if bottom else 2)
	_ci.draw_texture_rect_region(GATE_TEX, Rect2(pos, Vector2(TILE, TILE)),
			Rect2(piece * TILE, 0, TILE, TILE))


func _draw_spikes(pos: Vector2) -> void:
	# Two steel spikes with red tips on a bolted base.
	_ci.draw_texture(SPIKES_TEX, pos)


func _draw_mirror(pos: Vector2, slash: bool) -> void:
	# Reflector plate on the diagonal, clamped at both ends.
	_ci.draw_texture_rect_region(MIRROR_TEX, Rect2(pos, Vector2(TILE, TILE)),
			Rect2((0 if slash else 1) * TILE, 0, TILE, TILE))
