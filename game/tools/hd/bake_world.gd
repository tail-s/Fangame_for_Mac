extends SceneTree
## Bakes the HD WORLD textures (tools only, deterministic):
##   godot --headless --path game -s res://tools/hd/bake_world.gd [-- --only=tiles,spikes,catwalk]
##   godot --headless --path game --import        (always afterwards)
##
## Outputs (128 texels per 16-unit tile, HdStyle.WORLD_DENSITY = 8; ATLAS_PAD extruded):
##   art/hd/tiles/<theme>.png   16 x 4 cells like the 1x sets: column = exposed-side mask
##                              (1 up, 2 right, 4 down, 8 left), row = surface variant
##                              (0 plain, 1..3 details). Themes: HdPalette.HD_STAGES.
##   art/hd/devices/spikes.png  one cell, spikes pointing up from a plate on the cell's
##                              bottom edge (level.gd rotates it for A [ ]).
##   art/hd/props/catwalk.png   one cell, the one-way deck and truss (continuous left /
##                              right; level.gd draws the ends, brackets and posts).
## Every tile is drawn with the same rules (HD_WORLD.md "Tiles"): ink silhouette on
## exposed sides only, rounded outer corners where two exposed sides meet, the interior
## pattern (identical in every column so neighbours join), bevels inside exposed edges,
## and the floor cap on top surfaces.

const VecRaster = preload("res://tools/hd/vec_raster.gd")
const Atlas = preload("res://tools/hd/atlas.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")

const T := 16.0
const D := HdStyle.WORLD_DENSITY
const INK := HdStyle.INK
const OW := HdStyle.OUTLINE

var _p := {}


func _init() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	var t0 := Time.get_ticks_msec()
	if only == "" or "tiles" in only:
		for theme in HdPalette.HD_STAGES:
			_p = HdPalette.get_palette(theme)
			var cells := []
			for variant in 4:
				for mask in 16:
					cells.append(_tile(mask, variant))
			Atlas.save(Atlas.pack(cells, 16, int(T * D)), "res://art/hd/tiles/%s.png" % theme)
	if only == "" or "spikes" in only:
		Atlas.save(Atlas.pack([_spikes()], 1, int(T * D)), "res://art/hd/devices/spikes.png")
	if only == "" or "catwalk" in only:
		_p = HdPalette.get_palette("training")
		Atlas.save(Atlas.pack([_catwalk()], 1, int(T * D)), "res://art/hd/props/catwalk.png")
	print("bake_world: %d ms" % (Time.get_ticks_msec() - t0))
	quit()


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
	match _p.pattern:
		"girder":
			_girder(r, variant)
		_:
			_panel(r, variant)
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


## "panel": two steel plates per cell (16 x 8), lit top / left edges, shadowed seams,
## four rivets; variants add a vent, a hatch with a status light, a conduit.
func _panel(r, variant: int) -> void:
	r.rect(Rect2(0, 0, T, T), _p.fill)
	for py in [0.0, 8.0]:
		# Plate shading: lit top band, dark lower band, seams.
		r.rect(Rect2(0, py, T, 0.5), _p.light)
		r.rect(Rect2(0, py, T, HdStyle.HAIR), _p.hi, 0.6)
		r.rect(Rect2(0, py + 6.75, T, 1.0), _p.dark, 0.7)
		r.rect(Rect2(0, py + 7.75, T, HdStyle.DETAIL), INK, 0.75)
	r.rect(Rect2(0, 0, HdStyle.HAIR * 3.0, T), _p.light, 0.8)
	r.rect(Rect2(T - HdStyle.DETAIL, 0, HdStyle.DETAIL, T), INK, 0.6)
	for c in [Vector2(2.2, 2.4), Vector2(13.8, 2.4), Vector2(2.2, 10.4), Vector2(13.8, 10.4)]:
		_rivet(r, c)
	match variant:
		1:
			# Vent: inset slot with four slats.
			r.rrect(Rect2(4.5, 2.0, 7.0, 4.0), 0.6, INK, 0.9)
			r.rrect(Rect2(4.75, 2.25, 6.5, 3.5), 0.5, _p.dark)
			for k in 4:
				var y := 2.6 + k * 0.85
				r.rect(Rect2(5.0, y, 6.0, 0.35), _p.light)
				r.rect(Rect2(5.0, y + 0.35, 6.0, 0.2), INK, 0.6)
		2:
			# Hatch with a status light.
			r.rrect(Rect2(4.5, 9.4, 7.0, 4.6), 0.5, INK, 0.85)
			r.rrect(Rect2(4.75, 9.65, 6.5, 4.1), 0.4, _p.dark)
			r.rect(Rect2(4.75, 9.65, 6.5, 0.4), _p.light)
			r.glow(Vector2(8, 11.7), 0.4, 3.2, _p.accent, 0.35)
			r.rrect(Rect2(6.4, 11.1, 3.2, 1.2), 0.5, _p.accent.darkened(0.25))
			r.rrect(Rect2(6.6, 11.2, 2.8, 0.55), 0.3, _p.accent.lightened(0.55))
		3:
			# Conduit across the upper plate with two clamps.
			r.rect(Rect2(0, 3.6, T, 2.2), INK, 0.9)
			r.rect(Rect2(0, 3.85, T, 1.7), _p.light)
			r.rect(Rect2(0, 3.85, T, 0.45), _p.hi, 0.7)
			r.rect(Rect2(0, 5.1, T, 0.45), _p.dark)
			for cx in [4.0, 11.0]:
				r.rrect(Rect2(cx - 0.8, 3.2, 1.6, 3.0), 0.3, INK)
				r.rrect(Rect2(cx - 0.55, 3.45, 1.1, 2.5), 0.25, _p.dark.lerp(_p.light, 0.5))


## "girder": one riveted plate per cell; variants: seam, cross brace, warning light.
func _girder(r, variant: int) -> void:
	r.rect(Rect2(0, 0, T, T), _p.fill)
	r.rect(Rect2(0, 0, T, 0.75), _p.light)
	r.rect(Rect2(0, 0, T, HdStyle.HAIR), _p.hi, 0.7)
	r.rect(Rect2(0, 0, 0.6, T), _p.light, 0.8)
	r.rect(Rect2(0, T - 1.0, T, 1.0), _p.dark)
	r.rect(Rect2(T - 0.75, 0, 0.75, T), _p.dark)
	r.rect(Rect2(T - HdStyle.DETAIL, 0, HdStyle.DETAIL, T), INK, 0.7)
	r.rect(Rect2(0, T - HdStyle.DETAIL, T, HdStyle.DETAIL), INK, 0.7)
	match variant:
		1:
			r.rect(Rect2(0.6, 7.6, T - 1.35, HdStyle.DETAIL), INK, 0.8)
			r.rect(Rect2(0.6, 7.85, T - 1.35, 0.4), _p.light)
		2:
			for seg in [[Vector2(2.5, 2.5), Vector2(13.5, 13.5)], [Vector2(13.5, 2.5), Vector2(2.5, 13.5)]]:
				r.line(seg[0], seg[1], 1.6, INK, 0.85)
				r.line(seg[0], seg[1], 1.0, _p.light)
				r.line(seg[0] + Vector2(0, -0.2), seg[1] + Vector2(0, -0.2), 0.3, _p.hi, 0.6)
		3:
			r.rrect(Rect2(5.5, 5.5, 5.0, 5.0), 1.0, INK)
			r.rrect(Rect2(6.0, 6.0, 4.0, 4.0), 0.8, _p.dark)
			r.glow(Vector2(8, 8), 0.5, 3.0, _p.accent, 0.4)
			r.circle(Vector2(8, 8), 1.2, _p.accent)
			r.circle(Vector2(7.6, 7.6), 0.45, _p.accent.lightened(0.6))
	for c in [Vector2(2.2, 2.2), Vector2(13.8, 2.2), Vector2(2.2, 13.8), Vector2(13.8, 13.8)]:
		_rivet(r, c)


func _rivet(r, c: Vector2) -> void:
	r.circle(c + Vector2(0.15, 0.2), 0.65, INK, 0.6)
	r.circle(c, 0.55, _p.dark.lerp(_p.light, 0.4))
	r.circle(c - Vector2(0.15, 0.15), 0.3, _p.hi)


# --- devices / props ---------------------------------------------------------------------

## Two blades on a bolted plate along the cell's bottom edge, pointing up; red-hot tips.
func _spikes() -> Image:
	var r := VecRaster.new(T, T, D)
	var b: Array = HdStyle.BLADE
	var hot: Array = HdStyle.HOT
	# Plate (drawn first: the blades stand on it).
	for x0 in [0.75, 8.25]:
		var base := [Vector2(x0, 13.0), Vector2(x0 + 7.0, 13.0)]
		var tip := Vector2(x0 + 3.5, 2.2)
		var tri := PackedVector2Array([base[0], tip, base[1]])
		r.poly_o(tri, b[1], INK, OW)
		# Lit left face, shadowed right face, ridge.
		r.poly(PackedVector2Array([base[0], tip, Vector2(tip.x, 13.0)]), b[2])
		r.poly(PackedVector2Array([Vector2(tip.x, 13.0), tip, base[1]]), b[1])
		r.line(tip + Vector2(0, 0.6), Vector2(tip.x, 12.6), HdStyle.DETAIL, b[0], 0.7)
		r.line(tip + Vector2(-0.5, 1.6), base[0] + Vector2(1.0, -0.4), HdStyle.HAIR * 1.5, b[3], 0.8)
		# Hot tip: red cap over the top third, glow.
		r.glow(tip + Vector2(0, 1.6), 0.3, 3.2, hot[1], 0.45)
		r.clip_poly(tri)
		r.poly(PackedVector2Array([Vector2(tip.x - 2.2, 6.0), tip, Vector2(tip.x + 2.2, 6.0)]), hot[1])
		r.poly(PackedVector2Array([Vector2(tip.x - 2.2, 6.0), tip, Vector2(tip.x, 6.0)]), hot[2])
		r.rect(Rect2(tip.x - 2.5, 5.7, 5.0, 0.3), hot[0])
		r.unclip()
		r.line(tip, tip + Vector2(0, 0.01), 0.7, Color.WHITE, 0.9)
	r.rrect(Rect2(0, 12.6, T, 3.4), [0.6, 0.6, 0.0, 0.0], INK)
	r.rrect(Rect2(0.5, 13.1, T - 1.0, 2.9), [0.4, 0.4, 0.0, 0.0], HdStyle.STEEL[2])
	r.rect(Rect2(0.5, 13.1, T - 1.0, 0.5), HdStyle.STEEL[3])
	r.rect(Rect2(0.5, 15.2, T - 1.0, 0.8), HdStyle.STEEL[1])
	for x in [2.0, 8.0, 14.0]:
		r.circle(Vector2(x, 14.4), 0.5, HdStyle.STEEL[1])
		r.circle(Vector2(x - 0.12, 14.28), 0.25, HdStyle.STEEL[4])
	return r.image()


## Catwalk deck over a truss (cell top 9 units); continuous left and right.
func _catwalk() -> Image:
	var r := VecRaster.new(T, T, D)
	var s: Array = HdStyle.STEEL
	# Truss: top chord under the deck, bottom chord, two diagonals (a W per cell).
	var pts := [Vector2(0, 4.2), Vector2(4, 8.4), Vector2(8, 4.2), Vector2(12, 8.4), Vector2(16, 4.2)]
	for i in pts.size() - 1:
		r.line(pts[i], pts[i + 1], 1.3, INK)
	r.rect(Rect2(0, 7.6, T, 1.7), INK)
	for i in pts.size() - 1:
		r.line(pts[i], pts[i + 1], 0.6, s[2])
	r.rect(Rect2(0, 8.0, T, 0.9), s[2])
	r.rect(Rect2(0, 8.0, T, 0.3), s[3])
	# Deck: ink frame, tread plate, lit top edge with the cap colour (stand-on cue).
	r.rect(Rect2(0, 0, T, 4.6), INK)
	r.rect(Rect2(0, OW, T, 3.6), s[2])
	r.rect(Rect2(0, OW, T, 1.0), _p.cap)
	r.rect(Rect2(0, OW, T, 0.35), _p.cap_light)
	r.rect(Rect2(0, OW + 1.0, T, 0.25), _p.cap_dark)
	for k in 4:
		var x := 1.0 + k * 4.0
		r.rrect(Rect2(x, 2.2, 2.6, 0.7), 0.3, s[1])
		r.rect(Rect2(x + 0.2, 2.2, 2.2, 0.2), s[3], 0.7)
	r.rect(Rect2(0, 3.5, T, 0.6), s[1])
	return r.image()
