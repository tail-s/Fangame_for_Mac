extends "res://tools/hd/tilesets/training.gd"
## Tileset "trim" (track T1a): the girder plates of '=' trim cells in the trim palette
## (scripts/hd/palettes/tiles_trim.gd). Everything else (macro row, back wall) is the
## training painter's, in trim colours. Baked to art/hd/tiles/trim.png.


func _pattern(r, variant: int) -> void:
	_girder(r, variant)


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

