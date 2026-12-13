extends RefCounted
## HD WORLD drawing of a level's architecture (track T1a owns this file): tiles with
## macro pieces and depth shading, the back layer (back wall, props, windows, contact
## shadows), kill-zone voids, catwalks and glass panes, for stages whose tileset is
## baked at HD (HdPalette.is_hd: art/hd/tiles/<id>.png exists). level.gd keeps every rule
## about WHAT is where and calls in here for every architecture role, one line each, on
## every stage (docs/hd/OWNERS.md "level.gd seams"); a role this file does not draw at HD
## calls back level.gd's 1x body (`lv._draw_<role>_1x`), which draws exactly what the game
## drew before HD. Nothing in this file changes collision, the map or the camera.
## Devices and hazards are level_devices_hd.gd (T2).
##
## Roles (level.gd function -> here): _build -> setup, _draw_tile -> draw_tile,
## _draw_ice -> draw_ice, _draw_fake -> draw_fake, _draw_catwalk -> draw_catwalk,
## _draw_pane -> draw_pane, draw_cover -> draw_cover, draw_back -> draw_back,
## _draw_window_frame -> draw_window, _draw_prop -> draw_prop, _draw_void -> draw_void.
##
## Atlas rows (tools/hd/tilesets/tileset_painter.gd): 0..3 tiles (column = exposed-side mask, row =
## variant), 4 macro pieces (MACROS), 5 back-wall cells.

const HdTex = preload("res://scripts/hd/hd_tex.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")

const TILE := 16
const ROW_MACRO := 4
const ROW_BACK := 5
## Macro pieces: [name, cols, rows, first atlas column, 1-in-N chance per aligned block]
## (the layout of tools/hd/tilesets/tileset_painter.gd MACROS, plus the frequency). A piece is placed only where
## every one of its cells is a wall interior (no exposed side), on a grid aligned to its
## own size, chosen by a hash of the block: frequency rules in HD_WORLD.md §2.3.
const MACROS := [["bay", 2, 2, 0, 7], ["rib", 1, 3, 4, 6], ["plate", 3, 2, 7, 9], ["strip", 1, 2, 13, 8]]
## Depth shading of wall interiors: alpha of the dark overlay per cell of distance from
## the nearest exposed surface (1..DEPTH_MAX), so the cap band stays the brightest
## walkable read and deep rock recedes.
const DEPTH_STEP := 0.14
const DEPTH_MAX := 4
const DEPTH_TINT := Color(0.01, 0.02, 0.06)
## Lamp light (additive, on the level's HdLights layer): colour and alpha at the lens.
const LAMP := Color("d8f0ff")
const LAMP_ALPHA := 0.2

var lv: Node2D
var _lights: Node2D
var _lamps: Array = []


func _init(level: Node2D) -> void:
	lv = level


## Called by level._build before anything is built: the stage draws HD when its tileset
## is baked; then its trim and ice cells use their HD atlases too when those are baked.
func setup(theme: String) -> void:
	var hd_set := HdTex.tileset(theme)
	lv._hd = hd_set != null
	if not lv._hd:
		return
	lv._tileset = hd_set
	lv._hd_pal = HdPalette.get_palette(theme)
	var hd_trim := HdTex.tileset(lv.meta.get("trim", "trim"))
	if hd_trim != null:
		lv._trim_tiles = hd_trim
	var hd_ice := HdTex.tileset("ice")
	if hd_ice != null:
		lv._ice_tiles = hd_ice


## The additive layer for every lamp cone of the level, right above the back layer.
## Made on the first lamp (a level without lamps gets none) and added deferred, since
## lamps are found while chunks draw.
func _ensure_lights() -> void:
	if _lights != null or not is_instance_valid(lv):
		return
	_lights = Node2D.new()
	_lights.name = "HdLights"
	_lights.material = HdDraw.additive()
	_lights.draw.connect(_draw_lights)
	lv.add_child.call_deferred(_lights)
	lv.move_child.call_deferred(_lights, lv.back_chunks.size())


# --- tiles -------------------------------------------------------------------------------

## One tile of an HD set at `pos`: mask from the neighbours (as the 1x set), the cap
## suppressed under floor spikes (their hazard plinth sits there instead), macro pieces
## in wall interiors of the stage tileset, and the depth overlay.
func draw_tile(ci: CanvasItem, tex: Texture2D, x: int, y: int, pos: Vector2) -> void:
	if not (lv._hd and HdTex.is_hd(tex)):
		lv._draw_tile_1x(tex, x, y, pos)
		return
	var up_open: bool = not lv._looks_solid(x, y - 1) and lv.cell(x, y - 1) != "*" and lv.cell(x, y - 1) != "^"
	var m := (1 if up_open else 0) | (2 if not lv._looks_solid(x + 1, y) else 0) \
			| (4 if not lv._looks_solid(x, y + 1) else 0) | (8 if not lv._looks_solid(x - 1, y) else 0)
	var hsh := absi((x * 73856093) ^ (y * 19349663)) % 20
	var v := 0 if hsh < 11 else (1 if hsh < 15 else (2 if hsh < 18 else 3))
	var src := HdTex.cell_src(m, v)
	if m == 0 and tex == lv._tileset:
		var mc := _macro_cell(x, y)
		if mc >= 0:
			src = HdTex.cell_src(mc, ROW_MACRO)
	ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), src)
	if m == 0:
		var d := _depth(x, y)
		var d2 := _depth(x, y + 1)
		if d > 0:
			var a0 := DEPTH_STEP * (d - 0.5)
			var a1 := DEPTH_STEP * maxf(d2 - 0.5, d - 0.5)
			ci.draw_polygon(PackedVector2Array([pos, pos + Vector2(TILE, 0), pos + Vector2(TILE, TILE), pos + Vector2(0, TILE)]),
					PackedColorArray([Color(DEPTH_TINT, a0), Color(DEPTH_TINT, a0), Color(DEPTH_TINT, a1), Color(DEPTH_TINT, a1)]))


## Cells to the nearest non-solid cell (0..DEPTH_MAX), by rings like level._surrounded.
func _depth(x: int, y: int) -> int:
	if not lv._looks_solid(x, y):
		return 0
	for r in range(1, DEPTH_MAX + 1):
		if not lv._surrounded(x, y, r):
			return r - 1
	return DEPTH_MAX


## Atlas column of the macro piece covering interior cell (x, y), or -1.
func _macro_cell(x: int, y: int) -> int:
	for m in MACROS:
		var w: int = m[1]
		var h: int = m[2]
		var ax := x - posmod(x, w)
		var ay := y - posmod(y, h)
		var hb := absi(hash(Vector3i(ax, ay, w * 7 + h)))
		if hb % int(m[4]) != 0:
			continue
		var ok := true
		for cy in h:
			for cx in w:
				if not _interior(ax + cx, ay + cy):
					ok = false
					break
			if not ok:
				break
		if ok:
			return int(m[3]) + (y - ay) * w + (x - ax)
	return -1


func _interior(x: int, y: int) -> bool:
	if lv.cell(x, y) != "#" and lv.cell(x, y) != "e":
		return false
	return lv._looks_solid(x, y - 1) and lv._looks_solid(x + 1, y) and lv._looks_solid(x, y + 1) \
			and lv._looks_solid(x - 1, y) and lv.cell(x, y - 1) != "^"


## Ice block 'i': a tile of the ice set (lv._ice_tiles, HD when art/hd/tiles/ice.png is
## baked and the stage is HD; draw_tile picks the path).
func draw_ice(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_ice_1x(x, y, pos)


## Fake tile 'f': solid ground until revealed, then the 1x gold scan box (not HD yet).
func draw_fake(_ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	lv._draw_fake_1x(x, y, pos)


## Secret cover cells (cover.gd): wall tiles of the stage set ('%') or trim ('&').
func draw_cover(ci: CanvasItem, cells: Dictionary) -> void:
	lv._draw_cover_1x(ci, cells)


# --- back layer ----------------------------------------------------------------------------

## The back layer of `r` (LevelChunk with `back`): back-wall cells (already at their
## value band), the void, the lighter ':' panels, contact shadows under the solids and
## the cut edge where the backdrop shows, then windows and props.
func draw_back(ci: CanvasItem, r: Rect2i) -> void:
	if not lv._hd:
		lv._draw_back_1x(ci, r)
		return
	var codes: PackedByteArray = lv._codes
	var kind: PackedByteArray = lv._back_kind
	var width: int = lv.width
	if codes.size() != width * lv.height or width == 0:
		return
	var star := 42  # '*'
	var walls: bool = kind.size() == width * lv.height
	var tex: Texture2D = lv._tileset
	if walls:
		for y in range(r.position.y, r.end.y):
			var row := y * width
			for x in range(r.position.x, r.end.x):
				if kind[row + x] > 0 and codes[row + x] != star:
					var hsh := absi((x * 73856093) ^ (y * 19349663)) % 20
					var v := 0 if hsh < 12 else (1 if hsh < 15 else (2 if hsh < 18 else 3))
					ci.draw_texture_rect_region(tex, Rect2(x * TILE, y * TILE, TILE, TILE), HdTex.cell_src(v, ROW_BACK))
	if lv._spans.has("*"):
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if codes[y * width + x] == star:
					lv._draw_void(x, y, Vector2(x * TILE, y * TILE))
	if not walls:
		return
	# ':' panels: a touch lighter, with a seam on the top and left.
	for y in range(r.position.y, r.end.y):
		var row := y * width
		for x in range(r.position.x, r.end.x):
			var i := row + x
			if kind[i] != 2 or codes[i] == star:
				continue
			var pos := Vector2(x * TILE, y * TILE)
			ci.draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(1, 1, 1, 0.025))
			ci.draw_rect(Rect2(pos, Vector2(TILE, HdStyle.DETAIL)), Color(0, 0, 0.05, 0.4))
			ci.draw_rect(Rect2(pos, Vector2(HdStyle.DETAIL, TILE)), Color(0, 0, 0.05, 0.4))
	# Contact shadows (soft, 3 units, fading away from the solid) and the cut edge.
	var edges: PackedByteArray = lv._back_edges
	var sh := Color(0.0, 0.0, 0.04, 0.45)
	var clear := Color(sh, 0.0)
	for y in range(r.position.y, r.end.y):
		var row := y * width
		for x in range(r.position.x, r.end.x):
			var i := row + x
			if kind[i] == 0 or codes[i] == star:
				continue
			var e := edges[i]
			if e == 0:
				continue
			var pos := Vector2(x * TILE, y * TILE)
			for side in 4:
				if e & (1 << side):
					var q := _side_quad(pos, side, 3.5)
					ci.draw_polygon(q, PackedColorArray([sh, sh, clear, clear]))
				elif e & (16 << side):
					var q2 := _side_quad(pos, side, 0.6)
					ci.draw_colored_polygon(q2, Color(0.0, 0.0, 0.03, 0.9))
	for y in range(r.position.y, r.end.y):
		if not lv.back_lines.has(y):
			continue
		var line: String = lv.back_lines[y]
		for x in range(r.position.x, mini(r.end.x, line.length())):
			var b := line[x]
			if b == "_":
				draw_window(ci, x, y, Vector2(x * TILE, y * TILE))
			elif b in ["T", "L", "=", "!", "S"] and codes[y * width + x] != star \
					and not (lv.is_solid(x, y) and lv.cell(x, y) != "W"):
				draw_prop(ci, b, x, y, Vector2(x * TILE, y * TILE))


## Quad along side `side` (0 up, 1 right, 2 down, 3 left) of a cell, `t` deep, listed
## edge first (two points on the cell edge, then the two inner points).
static func _side_quad(pos: Vector2, side: int, t: float) -> PackedVector2Array:
	match side:
		0:
			return PackedVector2Array([pos, pos + Vector2(TILE, 0), pos + Vector2(TILE, t), pos + Vector2(0, t)])
		1:
			return PackedVector2Array([pos + Vector2(TILE, 0), pos + Vector2(TILE, TILE), pos + Vector2(TILE - t, TILE), pos + Vector2(TILE - t, 0)])
		2:
			return PackedVector2Array([pos + Vector2(TILE, TILE), pos + Vector2(0, TILE), pos + Vector2(0, TILE - t), pos + Vector2(TILE, TILE - t)])
	return PackedVector2Array([pos + Vector2(0, TILE), pos, pos + Vector2(t, 0), pos + Vector2(t, TILE)])


## `;B|` window '_': glass over the backdrop (tint, a reflection gradient, glints),
## mullions splitting the cell into four panes, and an inked steel frame where it meets
## back wall: lintel, jambs and a deep sill with a lit top.
func draw_window(ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	if not lv._hd:
		lv._draw_window_frame_1x(x, y, pos)
		return
	var glass: Color = lv._hd_pal.get("glass", Color("8cc8ff"))
	var s: Array = HdStyle.STEEL
	var h := absi((x * 73856093) ^ (y * 19349663))
	ci.draw_polygon(PackedVector2Array([pos, pos + Vector2(TILE, 0), pos + Vector2(TILE, TILE), pos + Vector2(0, TILE)]),
			PackedColorArray([Color(glass, 0.16), Color(glass, 0.12), Color(glass, 0.05), Color(glass, 0.08)]))
	HdDraw.begin(ci)
	if h % 2 == 0:
		HdDraw.poly(ci, PackedVector2Array([pos + Vector2(1, 15), pos + Vector2(10, 2), pos + Vector2(12.5, 2), pos + Vector2(3.5, 15)]), Color(1, 1, 1, 0.07))
	HdDraw.line(ci, pos + Vector2(10.5, 14), pos + Vector2(14.5, 8.5), 0.4, Color(1, 1, 1, 0.14))
	# Mullions (only between window cells: at the cell's own middle).
	HdDraw.rect(ci, Rect2(pos + Vector2(7.6, 0), Vector2(0.8, TILE)), Color(HdStyle.INK, 0.85))
	HdDraw.rect(ci, Rect2(pos + Vector2(0, 7.6), Vector2(TILE, 0.8)), Color(HdStyle.INK, 0.85))
	HdDraw.rect(ci, Rect2(pos + Vector2(7.6, 0), Vector2(0.25, TILE)), Color(s[3], 0.6))
	var sides := [[Vector2i.UP, Rect2(0, 0, TILE, 1.6)], [Vector2i.RIGHT, Rect2(TILE - 1.6, 0, 1.6, TILE)],
			[Vector2i.DOWN, Rect2(0, TILE - 2.6, TILE, 2.6)], [Vector2i.LEFT, Rect2(0, 0, 1.6, TILE)]]
	for sd in sides:
		var d: Vector2i = sd[0]
		if lv.back_glyph(x + d.x, y + d.y) == "_" or not lv.has_back_wall(x + d.x, y + d.y):
			continue
		var fr: Rect2 = sd[1]
		fr.position += pos
		HdDraw.rect(ci, fr.grow(0.25), HdStyle.INK)
		HdDraw.rect(ci, fr, s[1])
		if d == Vector2i.DOWN:
			HdDraw.rect(ci, Rect2(fr.position, Vector2(fr.size.x, 0.6)), s[3])
		elif d == Vector2i.LEFT:
			HdDraw.rect(ci, Rect2(fr.end.x - 0.4, fr.position.y, 0.4, fr.size.y), s[2])
		elif d == Vector2i.UP:
			HdDraw.rect(ci, Rect2(fr.position.x, fr.end.y - 0.4, fr.size.x, 0.4), s[2])
	HdDraw.end(ci)


## Back props, drawn on the back wall and kept below the solids' value (dimmed steel):
## T column, L lamp (fixture here, its light cone on the additive HdLights layer),
## = pipe, ! cable, S shelf with crates or a sign plate.
func draw_prop(ci: CanvasItem, b: String, x: int, y: int, pos: Vector2) -> void:
	if not lv._hd:
		lv._draw_prop_1x(b, x, y, pos)
		return
	var s: Array = HdStyle.STEEL
	var ink := HdStyle.INK
	var dim := func(c: Color) -> Color: return c.lerp(Color("0b1428"), 0.35)
	HdDraw.begin(ci)
	match b:
		"T":
			var r := Rect2(pos.x + 4.5, pos.y, 7.0, TILE)
			HdDraw.rect(ci, r.grow_individual(HdStyle.OUTLINE, 0, HdStyle.OUTLINE, 0), ink)
			HdDraw.rect(ci, r, dim.call(s[2]))
			HdDraw.rect(ci, Rect2(r.position.x, r.position.y, 1.0, TILE), dim.call(s[3]))
			HdDraw.rect(ci, Rect2(r.end.x - 1.4, r.position.y, 1.4, TILE), dim.call(s[1]))
			HdDraw.rect(ci, Rect2(r.position.x + 3.3, r.position.y, HdStyle.DETAIL, TILE), Color(ink, 0.5))
			for by in [4.0, 12.0]:
				HdDraw.disc(ci, pos + Vector2(6.3, by), 0.45, dim.call(s[1]))
				HdDraw.disc(ci, pos + Vector2(6.2, by - 0.1), 0.22, dim.call(s[4]))
			for end in [0, 1]:
				var open: bool = lv.back_glyph(x, y - 1) != "T" if end == 0 else lv.back_glyph(x, y + 1) != "T"
				if open:
					var fy := pos.y if end == 0 else pos.y + TILE - 2.5
					HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 2.5, fy - 0.5, 11.0, 3.5), 0.6), ink)
					HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 3.0, fy, 10.0, 2.5), 0.4), dim.call(s[2]))
					HdDraw.rect(ci, Rect2(pos.x + 3.2, fy + 0.2, 9.6, 0.45), dim.call(s[3]))
		"L":
			# Fixture: an inked hood on a short stem, a lit lens; the cone is additive.
			HdDraw.rect(ci, Rect2(pos.x + 7.2, pos.y, 1.6, 1.4), ink)
			var hood := PackedVector2Array([pos + Vector2(3.5, 1.2), pos + Vector2(12.5, 1.2), pos + Vector2(14.0, 4.2), pos + Vector2(2.0, 4.2)])
			HdDraw.poly_o(ci, hood, dim.call(s[2]), ink, 0.45)
			HdDraw.poly(ci, PackedVector2Array([pos + Vector2(3.8, 1.5), pos + Vector2(12.2, 1.5), pos + Vector2(12.6, 2.3), pos + Vector2(3.4, 2.3)]), dim.call(s[3]))
			HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 3.6, pos.y + 4.0, 8.8, 1.3), 0.6), LAMP.darkened(0.2))
			HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 4.4, pos.y + 4.1, 6.0, 0.6), 0.3), Color.WHITE)
			_add_lamp(pos)
		"=":
			# Pipe: inked, three tones and a soft highlight kept dim (no bright horizontal
			# line on the back layer), a flange every third cell, a bracket on others.
			HdDraw.rect(ci, Rect2(pos.x, pos.y + 6.0, TILE, 5.0), ink)
			HdDraw.rect(ci, Rect2(pos.x, pos.y + 6.5, TILE, 4.0), dim.call(s[2]))
			HdDraw.rect(ci, Rect2(pos.x, pos.y + 6.9, TILE, 1.0), dim.call(s[3]))
			HdDraw.rect(ci, Rect2(pos.x, pos.y + 9.4, TILE, 1.1), dim.call(s[1]))
			if posmod(x, 3) == 0:
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 6.0, pos.y + 4.8, 3.0, 7.4), 0.5), ink)
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 6.5, pos.y + 5.3, 2.0, 6.4), 0.4), dim.call(s[3]))
			elif posmod(x, 3) == 2:
				HdDraw.rect(ci, Rect2(pos.x + 7.0, pos.y + 10.5, 2.0, 5.5), ink)
				HdDraw.rect(ci, Rect2(pos.x + 7.4, pos.y + 10.8, 1.2, 5.2), dim.call(s[2]))
			if lv.back_glyph(x - 1, y) != "=":
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x - 0.5, pos.y + 4.5, 3.0, 8.0), 0.5), ink)
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x, pos.y + 5.0, 2.0, 7.0), 0.4), dim.call(s[3]))
			if lv.back_glyph(x + 1, y) != "=":
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + TILE - 2.5, pos.y + 4.5, 3.0, 8.0), 0.5), ink)
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + TILE - 2.0, pos.y + 5.0, 2.0, 7.0), 0.4), dim.call(s[2]))
		"!":
			HdDraw.rect(ci, Rect2(pos.x + 6.9, pos.y, 2.2, TILE), ink)
			HdDraw.rect(ci, Rect2(pos.x + 7.3, pos.y, 1.4, TILE), dim.call(Color("3a3f52")))
			HdDraw.rect(ci, Rect2(pos.x + 7.4, pos.y, 0.35, TILE), dim.call(Color("6a7590")))
			if (x + y) % 3 == 0:
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 5.5, pos.y + 6.0, 5.0, 2.4), 0.5), ink)
				HdDraw.poly(ci, HdDraw.rrect_points(Rect2(pos.x + 6.0, pos.y + 6.4, 4.0, 1.6), 0.3), dim.call(s[3]))
		"S":
			if (x * 3 + y) % 2 == 0:
				# Shelf on two brackets with an inked steel crate and a smaller case.
				HdDraw.rect(ci, Rect2(pos.x, pos.y + 11.0, TILE, 1.8), ink)
				HdDraw.rect(ci, Rect2(pos.x, pos.y + 11.4, TILE, 1.0), dim.call(s[3]))
				for bx in [2.0, 13.0]:
					HdDraw.poly(ci, PackedVector2Array([pos + Vector2(bx, 12.8), pos + Vector2(bx + 1.2, 12.8), pos + Vector2(bx + 1.2, 15.5)]), ink)
				_crate(ci, Rect2(pos.x + 1.5, pos.y + 5.0, 6.0, 6.0), dim.call(Color("4a5d7a")), dim)
				_crate(ci, Rect2(pos.x + 8.5, pos.y + 7.5, 5.5, 3.5), dim.call(Color("3e5a52")), dim)
			else:
				# Sign plate: inked, bevelled, a pale arrow pictogram.
				var plate := Rect2(pos.x + 2.0, pos.y + 4.0, 12.0, 7.5)
				HdDraw.poly_o(ci, HdDraw.rrect_points(plate, 0.8), dim.call(Color("1f4a52")), ink, 0.45)
				HdDraw.rect(ci, Rect2(plate.position.x + 0.6, plate.position.y + 0.4, plate.size.x - 1.2, 0.5), dim.call(Color("4f8a90")))
				var c := plate.get_center()
				HdDraw.poly(ci, PackedVector2Array([c + Vector2(-4, -0.8), c + Vector2(1, -0.8), c + Vector2(1, -2.4), c + Vector2(4, 0),
						c + Vector2(1, 2.4), c + Vector2(1, 0.8), c + Vector2(-4, 0.8)]), dim.call(Color("d7edf3")))
				for bx in [plate.position.x + 1.2, plate.end.x - 1.2]:
					HdDraw.disc(ci, Vector2(bx, c.y), 0.35, dim.call(s[1]))
	HdDraw.end(ci)


func _crate(ci: CanvasItem, r: Rect2, col: Color, dim: Callable) -> void:
	HdDraw.poly_o(ci, HdDraw.rrect_points(r, 0.4), col, HdStyle.INK, 0.4)
	HdDraw.rect(ci, Rect2(r.position + Vector2(0.4, 0.3), Vector2(r.size.x - 0.8, 0.45)), col.lightened(0.25))
	HdDraw.rect(ci, Rect2(r.position.x + 0.3, r.end.y - 0.7, r.size.x - 0.6, 0.5), col.darkened(0.3))
	HdDraw.line(ci, r.position + Vector2(0.8, 1.0), r.end - Vector2(0.8, 1.0), 0.3, col.darkened(0.35))
	HdDraw.line(ci, Vector2(r.end.x - 0.8, r.position.y + 1.0), Vector2(r.position.x + 0.8, r.end.y - 1.0), 0.3, col.darkened(0.35))


func _add_lamp(pos: Vector2) -> void:
	if not _lamps.has(pos):
		_lamps.append(pos)
		_ensure_lights()
		_lights.queue_redraw()


## Lamp cones on the additive layer: a soft trapezoid fading down over two cells and a
## small bloom at the lens.
func _draw_lights() -> void:
	for pos: Vector2 in _lamps:
		var top_l := pos + Vector2(3.8, 5.0)
		var top_r := pos + Vector2(12.2, 5.0)
		var reach := 30.0
		var bot_l := pos + Vector2(-5.0, 5.0 + reach)
		var bot_r := pos + Vector2(21.0, 5.0 + reach)
		_lights.draw_polygon(PackedVector2Array([top_l, top_r, bot_r, bot_l]),
				PackedColorArray([Color(LAMP, LAMP_ALPHA), Color(LAMP, LAMP_ALPHA), Color(LAMP, 0.0), Color(LAMP, 0.0)]))
		HdDraw.glow(_lights, pos + Vector2(8.0, 4.6), 6.0, LAMP, HdStyle.GLOW_AMBIENT)


# --- void, catwalk, pane -------------------------------------------------------------------

## Kill zone ("vacuum") at HD: the backdrop fades into the abyss over the first cells
## (alpha gradient by depth, a cold haze band), faint motes, and where the surface is
## open a HAZARD LIP: a red glow hanging DOWN from the opening with small downward
## chevrons, never a light line on top (that would read as a ledge).
func draw_void(ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	if not lv._hd or lv.void_style() != "vacuum":
		lv._draw_void_1x(x, y, pos)
		return
	var void_c: Color = lv._hd_pal.get("void", Color("04050b"))
	var edge: Color = lv._hd_pal.get("void_edge", HdStyle.HOT[1])
	var d := 0
	while d < 3 and lv.cell(x, y - d - 1) == "*":
		d += 1
	var top: bool = lv.cell(x, y - 1) != "*" and not lv.is_solid(x, y - 1)
	var under_solid: bool = lv.cell(x, y - 1) != "*" and lv.is_solid(x, y - 1)
	var stops := [0.45, 0.82, 0.96, 1.0]
	var a0: float = stops[d] if (top or d > 0) else 1.0
	var a1: float = stops[mini(d + 1, 3)] if (top or d > 0) else 1.0
	if under_solid:
		a0 = 1.0
		a1 = 1.0
	var quad := PackedVector2Array([pos, pos + Vector2(TILE, 0), pos + Vector2(TILE, TILE), pos + Vector2(0, TILE)])
	ci.draw_polygon(quad, PackedColorArray([Color(void_c, a0), Color(void_c, a0), Color(void_c, a1), Color(void_c, a1)]))
	if d <= 1 and not under_solid and (top or d > 0):
		# Cold haze: rises over the first cell and fades over the second (continuous
		# across the cell edge, so no band shows).
		var hz := edge.lerp(Color("2a3050"), 0.75)
		var h0 := 0.0 if d == 0 else 0.1
		var h1 := 0.1 if d == 0 else 0.0
		ci.draw_polygon(quad, PackedColorArray([Color(hz, h0), Color(hz, h0), Color(hz, h1), Color(hz, h1)]))
	var h := absi((x * 73856093) ^ (y * 19349663))
	if h % 3 == 0:
		HdDraw.disc(ci, pos + Vector2(2.5 + h % 11, 3.5 + (h >> 5) % 10), 0.3, Color(edge.lerp(Color.WHITE, 0.5), 0.35))
	if top:
		var hot := Color(edge, 0.55)
		ci.draw_polygon(PackedVector2Array([pos, pos + Vector2(TILE, 0), pos + Vector2(TILE, 6.0), pos + Vector2(0, 6.0)]),
				PackedColorArray([hot, hot, Color(edge, 0.0), Color(edge, 0.0)]))
		ci.draw_rect(Rect2(pos, Vector2(TILE, 0.35)), Color(edge.darkened(0.4), 0.9))
		var cx := pos.x + 8.0
		HdDraw.poly(ci, PackedVector2Array([Vector2(cx - 2.4, pos.y + 3.0), Vector2(cx, pos.y + 5.2), Vector2(cx + 2.4, pos.y + 3.0),
				Vector2(cx + 2.4, pos.y + 4.0), Vector2(cx, pos.y + 6.2), Vector2(cx - 2.4, pos.y + 4.0)]), Color(edge.lightened(0.3), 0.55))


## Catwalk: the baked deck and truss, then the ends (same rules as the 1x one: a wall
## bracket against a solid, else a post down to the ground within POST_REACH).
func draw_catwalk(ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	if not lv._hd:
		lv._draw_catwalk_1x(x, y, pos)
		return
	var tex := HdTex.get_tex("res://art/hd/props/catwalk.png")
	ci.draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), HdTex.cell_src(0, 0))
	var s: Array = HdStyle.STEEL
	var ow := HdStyle.OUTLINE
	for side in [-1, 1]:
		var nx: int = x + side
		if lv.cell(nx, y) == "-":
			continue
		var ex: float = pos.x + (0.0 if side < 0 else TILE)
		if lv.is_solid(nx, y):
			var inx: float = ex - side * 3.5
			HdDraw.line_o(ci, Vector2(ex - side * 0.6, pos.y + 8.5), Vector2(inx, pos.y + 4.2), 1.0, s[2])
			HdDraw.poly_o(ci, HdDraw.rrect_points(Rect2(ex - (1.6 if side > 0 else 0.0), pos.y - 0.2, 1.6, 9.8), 0.4), s[2])
			ci.draw_rect(Rect2(ex - (1.6 if side > 0 else 0.0) + 0.3, pos.y + 0.4, 0.4, 8.6), s[3])
		else:
			var cx: float = ex - side * 1.4
			var ground: int = lv._post_ground(x, y)
			var length := float(ground * TILE) - 4.0 if ground > 0 else 6.0
			var top := pos.y + 4.0
			HdDraw.poly_o(ci, HdDraw.rrect_points(Rect2(cx - 0.9, top, 1.8, length), 0.3), s[2])
			ci.draw_rect(Rect2(cx - 0.9 + (0.25 if side > 0 else 0.95), top + 0.3, 0.45, length - 0.6), s[3])
			if ground > 0:
				HdDraw.poly_o(ci, HdDraw.rrect_points(Rect2(cx - 2.2, pos.y + ground * TILE - 1.4, 4.4, 1.4), 0.3), s[3])
			ci.draw_rect(Rect2(ex - (ow if side > 0 else 0.0), pos.y, ow, 4.6), HdStyle.INK)


## Glass pane: tinted glass over the cell's back layer, a soft reflection gradient, a
## diagonal glint on some cells, and a steel frame with an ink line where the pane ends.
func draw_pane(ci: CanvasItem, x: int, y: int, pos: Vector2) -> void:
	if not lv._hd or lv.pane_look() != "glass":
		lv._draw_pane_1x(x, y, pos)
		return
	var glass: Color = lv._hd_pal.get("glass", Color("8cc8ff"))
	var h := absi((x * 73856093) ^ (y * 19349663))
	var cell_rect := Rect2(pos, Vector2(TILE, TILE))
	ci.draw_rect(cell_rect, Color(glass, 0.14))
	ci.draw_rect(Rect2(pos, Vector2(TILE, 5)), Color(glass, 0.08))
	if h % 3 == 0:
		HdDraw.poly(ci, PackedVector2Array([pos + Vector2(2, 14), pos + Vector2(11, 3), pos + Vector2(13.5, 3),
				pos + Vector2(4.5, 14)]), Color(1, 1, 1, 0.13))
		HdDraw.line(ci, pos + Vector2(9.5, 13), pos + Vector2(14, 7.5), 0.6, Color(1, 1, 1, 0.16))
	var s: Array = HdStyle.STEEL
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if lv.cell(x + d.x, y + d.y) == "W":
			continue
		var r := Rect2(pos, Vector2(TILE, 2))
		match d:
			Vector2i.DOWN:
				r = Rect2(pos + Vector2(0, TILE - 2), Vector2(TILE, 2))
			Vector2i.LEFT:
				r = Rect2(pos, Vector2(2, TILE))
			Vector2i.RIGHT:
				r = Rect2(pos + Vector2(TILE - 2, 0), Vector2(2, TILE))
		ci.draw_rect(r, HdStyle.INK)
		ci.draw_rect(r.grow(-0.4), s[2])
		ci.draw_rect(Rect2(r.position + Vector2(0.4, 0.4), Vector2(r.size.x - 0.8, 0.35) if d.y != 0 else Vector2(0.35, r.size.y - 0.8)), s[3])
