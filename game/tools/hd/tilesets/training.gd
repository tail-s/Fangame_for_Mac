extends "res://tools/hd/tilesets/tileset_painter.gd"
## Tileset "training" (track T1a): steel plate panels in the training palette
## (scripts/hd/palettes/tiles_training.gd), the four macro pieces of the wall interiors
## and the default back wall. Baked by tools/hd/bake_world.gd to art/hd/tiles/training.png
## (pipeline and atlas layout: tileset_painter.gd).


func _pattern(r, variant: int) -> void:
	_panel(r, variant)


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


# --- macro pieces (row 4) ------------------------------------------------------------------
# Large-scale structure for wall interiors (HD_WORLD.md §2.3 module grid): each piece is
# authored on one canvas of several cells over the plain plate pattern (so its border
# joins the neighbours), then split (tileset_painter.gd _macros, layout MACROS).

func _macro_base(r) -> void:
	_panel(r, 0)


func _macro_piece(r, piece: String) -> void:
	match piece:
		"bay":
			_macro_bay(r)
		"rib":
			_macro_rib(r)
		"plate":
			_macro_plate(r)
		"strip":
			_macro_strip(r)


## 2 x 2 machinery bay: inked recess, two pipes with flanges and a riser, a gauge, a
## grille and a status light (accent).
func _macro_bay(r) -> void:
	var bay := Rect2(3.0, 3.0, 26.0, 26.0)
	r.rrect(bay.grow(OW), 1.6, INK)
	r.rrect(bay, 1.2, VecRaster.vgrad(_p.dark.darkened(0.45), _p.dark.darkened(0.2), 3.0, 29.0))
	r.rect(Rect2(bay.position.x, bay.position.y, bay.size.x, 1.0), INK, 0.55)
	r.rect(Rect2(bay.position.x, bay.position.y, 0.8, bay.size.y), INK, 0.4)
	r.rect(Rect2(bay.position.x, bay.end.y - 0.4, bay.size.x, 0.4), _p.light, 0.5)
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

