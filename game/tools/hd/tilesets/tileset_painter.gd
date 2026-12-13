extends RefCounted
## HD WORLD tileset painter base (tools only; track T1a owns this file). One subclass per
## tileset lives next to it as tools/hd/tilesets/<id>.gd and is owned by that tileset's
## track (docs/hd/OWNERS.md); tools/hd/bake_world.gd finds every such file and bakes it
## to art/hd/tiles/<id>.png. A stage turns HD when that PNG exists (HdPalette.is_hd), so
## a track switches its tileset on by ADDING files: its painter here, its palette
## scripts/hd/palettes/tiles_<id>.gd and the baked atlas.
##
## Atlas (128 texels per 16-unit tile, HdStyle.WORLD_DENSITY = 8; ATLAS_PAD extruded),
## 16 x 6 cells:
##   rows 0..3  like the 1x sets: column = exposed-side mask (1 up, 2 right, 4 down,
##              8 left), row = surface variant (0 plain, 1..3 details)
##   row 4      MACRO pieces for wall interiors (MACROS: several cells each, placed by
##              scripts/level/level_tiles_hd.gd by position hash)
##   row 5      BACK WALL cells, 4 variants, already at back-wall value
## Every tile is drawn with the same rules (HD_WORLD.md "Tiles"): ink silhouette on
## exposed sides only, rounded outer corners where two exposed sides meet, the interior
## pattern (identical in every column so neighbours join), bevels inside exposed edges,
## and the floor cap on top surfaces.
##
## A subclass overrides _pattern(r, variant) (the material, required), and when it wants
## _macro_piece(r, name) / _macro_base(r) (row 4: default plain cells), _back_cell(variant)
## (row 5) and _cap(...). The
## palette is `_p` (HdPalette.get_palette(id): fill, dark, light, hi, cap, cap_light,
## cap_dark, accent, back, void, glass, pattern, cap_style).

const VecRaster = preload("res://tools/hd/vec_raster.gd")
const Atlas = preload("res://tools/hd/atlas.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")

const T := 16.0
const D := HdStyle.WORLD_DENSITY
const INK := HdStyle.INK
const OW := HdStyle.OUTLINE
const COLS := 16
const ROWS := 6
const DIR := "res://tools/hd/tilesets/"
const OUT_DIR := "res://art/hd/tiles/"

## Tileset id (= the theme / stage id, the file name).
var id := ""
var _p := {}


## Every tileset painter in DIR: id -> script (tileset_painter.gd itself excluded).
static func discover() -> Dictionary:
	var out := {}
	for f in ResourceLoader.list_directory(DIR):
		if f.ends_with(".gd") and f != "tileset_painter.gd":
			out[f.get_basename()] = load(DIR + f)
	return out


func setup(theme: String) -> void:
	id = theme
	_p = HdPalette.get_palette(theme)


func out_path() -> String:
	return OUT_DIR + id + ".png"


## The whole atlas image (COLS x ROWS cells, padded by Atlas.pack).
func bake() -> Image:
	var cells := []
	for variant in 4:
		for mask in 16:
			cells.append(_tile(mask, variant))
	var macro := _macros()
	while macro.size() < COLS:
		macro.append(_empty())
	cells.append_array(macro)
	for variant in 4:
		cells.append(_back_cell(variant))
	while cells.size() < COLS * ROWS:
		cells.append(_empty())
	return Atlas.pack(cells, COLS, int(T * D))


func _empty() -> Image:
	return Image.create(int(T * D), int(T * D), false, Image.FORMAT_RGBA8)


# --- tiles -------------------------------------------------------------------------------

func _tile(mask: int, variant: int) -> Image:
	var up := mask & 1 != 0
	var right := mask & 2 != 0
	var down := mask & 4 != 0
	var left := mask & 8 != 0
	var r := VecRaster.new(T, T, D)
	var cr := HdStyle.CORNER
	var radii := [cr if up and left else 0.0, cr if up and right else 0.0,
			cr if down and right else 0.0, cr if down and left else 0.0]
	var cell := Rect2(0, 0, T, T)
	# Silhouette in ink; the content is clipped OUTLINE inside it on exposed sides.
	r.rrect(cell, radii, INK)
	var inner := Rect2(cell.position + Vector2(OW if left else 0.0, OW if up else 0.0), cell.size)
	inner.size -= Vector2((OW if left else 0.0) + (OW if right else 0.0), (OW if up else 0.0) + (OW if down else 0.0))
	r.clip_rrect(inner, radii.map(func(v): return maxf(v - OW, 0.0)))
	_pattern(r, variant)
	# Bevels inside exposed edges: lit left, shadowed right and bottom.
	var bw := HdStyle.BEVEL
	if left:
		r.rect(Rect2(inner.position.x, 0, bw, T), _p.light, 0.85)
		r.rect(Rect2(inner.position.x, 0, HdStyle.HAIR * 2.0, T), _p.hi, 0.55)
	if right:
		r.rect(Rect2(inner.end.x - bw, 0, bw, T), _p.dark, 0.9)
	if down:
		r.rect(Rect2(0, inner.end.y - bw * 1.5, T, bw * 1.5), _p.dark, 0.95)
		r.rect(Rect2(0, inner.end.y - bw * 1.5, T, HdStyle.HAIR), INK, 0.5)
	if up:
		_cap(r, inner, left, right)
	r.unclip()
	return r.image()


## The material's interior pattern for one cell (the same in every mask column, so
## neighbours join). Required.
func _pattern(r, _variant: int) -> void:
	r.rect(Rect2(0, 0, T, T), _p.fill)
	push_error("tileset %s: _pattern() not implemented" % id)


## Floor cap: the stand-on colour. A raised strip with a crisp top highlight, a darker
## lower lip and an ink line under it; a lit end where it turns down a side.
func _cap(r, inner: Rect2, left: bool, right: bool) -> void:
	var y0 := inner.position.y
	var ch := HdStyle.CAP
	r.rect(Rect2(0, y0, T, ch), VecRaster.vgrad(_p.cap_light.lerp(_p.cap, 0.35), _p.cap, y0, y0 + ch))
	r.rect(Rect2(0, y0, T, HdStyle.HAIR * 3.0), _p.cap_light)
	r.rect(Rect2(0, y0 + ch - HdStyle.DETAIL, T, HdStyle.DETAIL), _p.cap_dark)
	r.rect(Rect2(0, y0 + ch, T, HdStyle.DETAIL), INK, 0.85)
	# Shadow the cap throws on the wall just under it.
	r.rect(Rect2(0, y0 + ch + HdStyle.DETAIL, T, 0.75), _p.dark, 0.6)
	if left:
		r.rect(Rect2(inner.position.x, y0, HdStyle.DETAIL * 2.0, ch), _p.cap_light, 0.9)
	if right:
		r.rect(Rect2(inner.end.x - HdStyle.DETAIL * 2.0, y0, HdStyle.DETAIL * 2.0, ch), _p.cap_dark)


func _rivet(r, c: Vector2) -> void:
	r.circle(c + Vector2(0.15, 0.2), 0.65, INK, 0.6)
	r.circle(c, 0.55, _p.dark.lerp(_p.light, 0.4))
	r.circle(c - Vector2(0.15, 0.15), 0.3, _p.hi)


# --- macro pieces (row 4) ------------------------------------------------------------------
## The macro layout every tileset shares with the runtime (scripts/level/level_tiles_hd.gd
## MACROS places the pieces in wall interiors by position hash and adds the frequencies):
## [name, cols, rows, first atlas column]. A tileset without macro art still fills these
## cells (with its plain pattern), so a placed piece never shows a hole.
const MACROS := [["bay", 2, 2, 0], ["rib", 1, 3, 4], ["plate", 3, 2, 7], ["strip", 1, 2, 13]]


## Row 4: macro piece cells in atlas order, row by row of each piece.
func _macros() -> Array:
	var out := []
	for m in MACROS:
		var r := VecRaster.new(T * m[1], T * m[2], D)
		for cy in m[2]:
			for cx in m[1]:
				r.origin = Vector2(cx * T, cy * T)
				_macro_base(r)
		r.origin = Vector2.ZERO
		_macro_piece(r, m[0])
		# Cells in atlas order: row by row of the piece.
		var parts := r.split(T)
		for p in parts:
			out.append(p)
	return out


## The plain material under a macro piece, one cell at r.origin. Default: _pattern(r, 0).
func _macro_base(r) -> void:
	_pattern(r, 0)


## Paints macro piece `piece` (a MACROS name) over its base cells. Default: nothing.
func _macro_piece(_r, _piece: String) -> void:
	pass


# --- back wall (row 5) ---------------------------------------------------------------------
# The automatic back wall at its own value band (HdStyle.BAND_BACKWALL_MAX): darker and
# less saturated than the solid fill, low contrast, big quiet panels, no bright
# horizontal line (it would read as a floor). Variants: plain, vertical rib slot,
# dim vent, cable run.

func _back_cell(variant: int) -> Image:
	var r := VecRaster.new(T, T, D)
	var base: Color = _p.back.lerp(_p.fill, 0.1)
	var lo: Color = base.darkened(0.3)
	var hi: Color = base.lerp(_p.fill, 0.35)
	r.rect(Rect2(0, 0, T, T), base)
	# One quiet panel per cell: recessed seam frame, faint lit top-left lip.
	r.rect(Rect2(0, 0, T, 0.5), lo)
	r.rect(Rect2(0, 0, 0.5, T), lo)
	r.rect(Rect2(0, 0.5, T, HdStyle.HAIR), hi, 0.5)
	r.rect(Rect2(0.5, 0, HdStyle.HAIR, T), hi, 0.5)
	r.rect(Rect2(0, T - 1.2, T, 1.2), lo, 0.45)
	match variant:
		1:
			r.rrect(Rect2(7.0, 1.5, 2.0, 13.0), 0.8, lo, 0.45)
			r.rect(Rect2(7.2, 1.8, 0.3, 12.4), hi, 0.3)
		2:
			for k in 3:
				r.rect(Rect2(4.0, 5.0 + k * 1.6, 8.0, 0.7), lo)
		3:
			r.line(Vector2(11.5, 0), Vector2(11.5, T), 1.2, lo)
			r.line(Vector2(11.2, 0), Vector2(11.2, T), 0.3, hi, 0.5)
			r.rrect(Rect2(10.4, 6.5, 2.2, 1.6), 0.3, lo.darkened(0.3))
	for c in [Vector2(2.0, 2.0), Vector2(14.0, 2.0)]:
		r.circle(c, 0.4, lo)
		r.circle(c - Vector2(0.1, 0.1), 0.2, hi)
	return r.image()
