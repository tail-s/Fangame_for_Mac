extends SceneTree
## Bakes the HD WORLD textures (tools only, deterministic):
##   godot --headless --path game -s res://tools/hd/bake_world.gd [-- --only=tiles,spikes,catwalk]
##   godot --headless --path game --import        (always afterwards)
##
## Outputs (128 texels per 16-unit tile, HdStyle.WORLD_DENSITY = 8; ATLAS_PAD extruded):
##   art/hd/tiles/<theme>.png   16 x 6 cells. Rows 0..3 like the 1x sets: column =
##                              exposed-side mask (1 up, 2 right, 4 down, 8 left), row =
##                              surface variant (0 plain, 1..3 details). Row 4: MACRO
##                              pieces for wall interiors (MACROS: several cells each,
##                              level_tiles_hd.gd places them by position hash). Row 5:
##                              BACK WALL cells, 4 variants, already at back-wall value.
##                              Themes: HdPalette.HD_STAGES.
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
			var macro := _macros()
			while macro.size() < 16:
				macro.append(Image.create(int(T * D), int(T * D), false, Image.FORMAT_RGBA8))
			cells.append_array(macro)
			for variant in 4:
				cells.append(_back_cell(variant))
			while cells.size() < 16 * 6:
				cells.append(Image.create(int(T * D), int(T * D), false, Image.FORMAT_RGBA8))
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
	# Rivets (G3) only on detail variants, and only at the plate corners beside the
	# mid seam: the plain plate (55 % of cells, and the base of every macro) is quiet.
	if variant > 0:
		for c in [Vector2(2.2, 6.4), Vector2(13.8, 6.4)]:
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
			# Corner gusset: a short diagonal knee brace in the lower-left corner (never a
			# full-cell X: an X-braced crate reads as "breakable", §2.3 G9).
			var gus := PackedVector2Array([Vector2(1.0, 8.0), Vector2(1.0, 14.6), Vector2(7.6, 14.6)])
			r.poly_o(gus, _p.fill.lerp(_p.light, 0.3), INK, HdStyle.DETAIL)
			r.line(Vector2(1.6, 9.2), Vector2(6.4, 14.0), 0.3, _p.hi, 0.6)
			r.line(Vector2(1.0, 8.0), Vector2(7.6, 14.6), 0.9, INK, 0.85)
			r.line(Vector2(1.3, 8.0), Vector2(7.9, 14.6), 0.4, _p.light)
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


# --- macro pieces (row 4) ------------------------------------------------------------------
# Large-scale structure for wall interiors (HD_WORLD.md §2.3 module grid): each piece is
# authored on one canvas of several cells over the plain plate pattern (so its border
# joins the neighbours), then split. MACROS lists [name, cols, rows, first atlas column];
# scripts/level/level_tiles_hd.gd reads the same table.
const MACROS := [["bay", 2, 2, 0], ["rib", 1, 3, 4], ["plate", 3, 2, 7], ["strip", 1, 2, 13]]


func _macros() -> Array:
	var out := []
	for m in MACROS:
		var r := VecRaster.new(T * m[1], T * m[2], D)
		for cy in m[2]:
			for cx in m[1]:
				r.origin = Vector2(cx * T, cy * T)
				_panel(r, 0)
		r.origin = Vector2.ZERO
		match m[0]:
			"bay":
				_macro_bay(r)
			"rib":
				_macro_rib(r)
			"plate":
				_macro_plate(r)
			"strip":
				_macro_strip(r)
		# Cells in atlas order: row by row of the piece.
		var parts := r.split(T)
		for p in parts:
			out.append(p)
	return out


## 2 x 2 machinery bay: inked recess, two pipes with flanges and a riser, a gauge, a
## grille and a status light (accent).
func _macro_bay(r) -> void:
	# A framed service panel, not a hole: a raised lit frame (light top / left, shadow
	# bottom / right) around an inset no darker than fill.darkened(0.28) (§2.3 G5).
	var frame := Rect2(2.0, 2.0, 28.0, 28.0)
	r.rrect(frame.grow(OW), 2.0, INK)
	r.rrect(frame, 1.6, _p.fill.lerp(_p.light, 0.35))
	r.rect(Rect2(frame.position.x, frame.position.y, frame.size.x, 0.5), _p.hi, 0.7)
	r.rect(Rect2(frame.position.x, frame.position.y, 0.5, frame.size.y), _p.hi, 0.5)
	r.rect(Rect2(frame.position.x, frame.end.y - 0.8, frame.size.x, 0.8), _p.dark)
	r.rect(Rect2(frame.end.x - 0.8, frame.position.y, 0.8, frame.size.y), _p.dark)
	var bay := Rect2(3.5, 3.5, 25.0, 25.0)
	r.rrect(bay.grow(HdStyle.DETAIL), 1.2, INK)
	r.rrect(bay, 1.0, VecRaster.vgrad(_p.fill.darkened(0.28), _p.fill.darkened(0.16), 3.5, 28.5))
	r.rect(Rect2(bay.position.x, bay.position.y, bay.size.x, 0.8), _p.dark, 0.8)
	r.rect(Rect2(bay.position.x, bay.end.y - 0.4, bay.size.x, 0.4), _p.light, 0.6)
	for c in [Vector2(3.0, 3.0), Vector2(29.0, 3.0), Vector2(3.0, 29.0), Vector2(29.0, 29.0)]:
		_rivet(r, c)
	for py in [10.0, 16.5]:
		r.line(Vector2(3.5, py), Vector2(28.5, py), 3.4, INK)
		r.line(Vector2(3.5, py), Vector2(28.5, py), 2.4, _p.light.lerp(_p.fill, 0.35))
		r.line(Vector2(3.5, py - 0.55), Vector2(28.5, py - 0.55), 0.45, _p.hi, 0.7)
		r.line(Vector2(3.5, py + 0.75), Vector2(28.5, py + 0.75), 0.5, _p.dark)
		for fx in [8.5, 21.0]:
			r.rrect(Rect2(fx - 0.9, py - 2.3, 1.8, 4.6), 0.4, INK)
			r.rrect(Rect2(fx - 0.55, py - 1.95, 1.1, 3.9), 0.3, _p.light)
	r.line(Vector2(24.5, 16.5), Vector2(24.5, 28.5), 3.0, INK)
	r.line(Vector2(24.5, 16.5), Vector2(24.5, 28.5), 2.0, _p.light.lerp(_p.fill, 0.35))
	r.line(Vector2(24.0, 17.0), Vector2(24.0, 28.5), 0.4, _p.hi, 0.6)
	# Gauge.
	r.circle_o(Vector2(10.0, 23.0), 3.0, _p.fill.darkened(0.3), INK, OW)
	r.circle(Vector2(10.0, 23.0), 2.4, _p.hi.lerp(Color.WHITE, 0.2))
	for k in 5:
		var a := PI * 0.8 + k * PI * 1.4 / 4.0
		r.line(Vector2(10, 23) + Vector2.from_angle(a) * 1.7, Vector2(10, 23) + Vector2.from_angle(a) * 2.2, 0.25, INK)
	r.line(Vector2(10.0, 23.0), Vector2(11.4, 21.6), 0.35, INK)
	r.circle(Vector2(10.0, 23.0), 0.45, INK)
	# Grille and status light.
	for k in 4:
		r.rect(Rect2(14.5, 21.5 + k * 1.4, 6.0, 0.6), INK, 0.85)
		r.rect(Rect2(14.5, 21.5 + k * 1.4 - 0.3, 6.0, 0.3), _p.light, 0.6)
	r.glow(Vector2(18.0, 6.0), 0.3, 2.6, _p.accent, 0.35)
	r.rrect(Rect2(16.2, 5.3, 3.6, 1.4), 0.5, INK)
	r.rrect(Rect2(16.5, 5.55, 3.0, 0.9), 0.4, _p.accent)
	r.rrect(Rect2(16.8, 5.65, 1.6, 0.35), 0.2, _p.accent.lightened(0.6))


## 1 x 3 structural rib: a raised beam with a lit left edge, bolts every 6 units and
## bracket plates at both ends.
func _macro_rib(r) -> void:
	var beam := Rect2(4.5, 0.0, 7.0, 48.0)
	r.rect(Rect2(beam.position.x - OW, 0, beam.size.x + OW * 2.0, 48.0), INK)
	r.rect(beam, _p.light.lerp(_p.fill, 0.55))
	r.rect(Rect2(beam.position.x, 0, 1.0, 48.0), _p.light)
	r.rect(Rect2(beam.position.x, 0, HdStyle.HAIR * 2.0, 48.0), _p.hi, 0.7)
	r.rect(Rect2(beam.end.x - 1.4, 0, 1.4, 48.0), _p.dark)
	r.rect(Rect2(8.0, 0, HdStyle.DETAIL, 48.0), _p.dark, 0.6)
	for y in range(5, 46, 6):
		_rivet(r, Vector2(6.3, y))
		_rivet(r, Vector2(9.7, y + 3.0))
	for y0 in [0.0, 44.5]:
		r.rrect(Rect2(2.0, y0, 12.0, 3.5), 0.6, INK)
		r.rrect(Rect2(2.5, y0 + 0.5, 11.0, 2.5), 0.4, _p.light.lerp(_p.fill, 0.3))
		r.rect(Rect2(2.5, y0 + 0.5, 11.0, 0.5), _p.hi, 0.6)


## 3 x 2 heavy plate: a chamfered raised armour plate with a bevel, bolt rows top and
## bottom and two recessed slots with a status light.
func _macro_plate(r) -> void:
	var pts := PackedVector2Array([Vector2(4, 2), Vector2(44, 2), Vector2(46, 4), Vector2(46, 28), Vector2(44, 30),
			Vector2(4, 30), Vector2(2, 28), Vector2(2, 4)])
	r.poly_o(pts, _p.fill.lerp(_p.light, 0.25), INK, OW)
	r.clip_poly(pts)
	r.rect(Rect2(0, 2, 48, 1.0), _p.light)
	r.rect(Rect2(0, 2, 48, HdStyle.HAIR * 2.0), _p.hi, 0.8)
	r.rect(Rect2(2, 0, 1.0, 32), _p.light, 0.8)
	r.rect(Rect2(0, 28.6, 48, 1.4), _p.dark)
	r.rect(Rect2(44.8, 0, 1.2, 32), _p.dark, 0.9)
	r.unclip()
	for x in range(7, 44, 6):
		_rivet(r, Vector2(x, 4.6))
		_rivet(r, Vector2(x, 27.2))
	for sx in [9.0, 26.0]:
		r.rrect(Rect2(sx, 11.0, 13.0, 3.0), 0.8, INK, 0.9)
		r.rrect(Rect2(sx + 0.3, 11.3, 12.4, 2.4), 0.6, _p.dark.darkened(0.3))
		r.rect(Rect2(sx + 0.3, 13.3, 12.4, 0.35), _p.light, 0.5)
	for k in 5:
		r.rect(Rect2(10.0 + k * 2.4, 18.5, 1.2, 4.0), _p.dark, 0.9)
		r.rect(Rect2(10.0 + k * 2.4, 18.5, 1.2, 0.35), _p.light, 0.6)
	r.glow(Vector2(36.0, 20.5), 0.3, 2.8, _p.accent, 0.35)
	r.circle_o(Vector2(36.0, 20.5), 1.1, _p.accent, INK, 0.4)
	r.circle(Vector2(35.7, 20.2), 0.4, _p.accent.lightened(0.6))


## 1 x 2 vertical light strip in an inked housing (accent glow), brackets at the ends.
func _macro_strip(r) -> void:
	r.rrect(Rect2(4.5, 2.0, 7.0, 28.0), 1.2, INK)
	r.rrect(Rect2(5.0, 2.5, 6.0, 27.0), 0.9, _p.dark.darkened(0.35))
	r.glow(Vector2(8.0, 16.0), 1.0, 6.0, _p.accent, 0.25)
	r.rrect(Rect2(6.6, 4.5, 2.8, 23.0), 1.2, _p.accent.darkened(0.25))
	r.rrect(Rect2(7.0, 5.0, 2.0, 22.0), 0.9, _p.accent)
	r.rrect(Rect2(7.2, 5.5, 0.7, 21.0), 0.35, _p.accent.lightened(0.6))
	for y0 in [1.0, 28.5]:
		r.rrect(Rect2(3.5, y0, 9.0, 2.5), 0.5, INK)
		r.rrect(Rect2(4.0, y0 + 0.4, 8.0, 1.7), 0.4, _p.light.lerp(_p.fill, 0.4))
		_rivet(r, Vector2(5.2, y0 + 1.25))
		_rivet(r, Vector2(10.8, y0 + 1.25))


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
	# Hazard plinth (never the walkable cap colour): an inked plate with dark / hot
	# diagonal stripes, so the base of a spike row reads as danger too.
	r.rrect(Rect2(0, 12.6, T, 3.4), [0.6, 0.6, 0.0, 0.0], INK)
	var plate := Rect2(0.5, 13.1, T - 1.0, 2.9)
	r.rrect(plate, [0.4, 0.4, 0.0, 0.0], hot[0].darkened(0.35))
	r.clip_rrect(plate, [0.4, 0.4, 0.0, 0.0])
	for k in range(-2, 9):
		var x := k * 2.4
		r.poly(PackedVector2Array([Vector2(x, 16.0), Vector2(x + 1.2, 16.0), Vector2(x + 4.1, 13.1), Vector2(x + 2.9, 13.1)]), hot[0])
	r.rect(Rect2(0, 13.1, T, 0.45), HdStyle.STEEL[3], 0.8)
	r.rect(Rect2(0, 15.4, T, 0.6), INK, 0.5)
	r.unclip()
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
