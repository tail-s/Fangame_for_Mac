extends RefCounted
## Bake module of track T1a (architecture props): tools/hd/bake_world.gd discovers every
## tools/hd/bakes/<track>.gd and saves what bake() returns (res path -> Image, through
## Atlas.save). Only T1a edits this file.
##   art/hd/props/catwalk.png   one cell, the one-way deck and truss (continuous left /
##                              right; level_tiles_hd.gd draws the ends, brackets, posts).

const VecRaster = preload("res://tools/hd/vec_raster.gd")
const Atlas = preload("res://tools/hd/atlas.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const HdPalette = preload("res://scripts/hd/hd_palette.gd")

const T := 16.0
const D := HdStyle.WORLD_DENSITY
const INK := HdStyle.INK
const OW := HdStyle.OUTLINE

var _p := {}


## `only`: the --only= names of bake_world.gd ("" = everything); this module answers to
## "catwalk" and "t1a".
func bake(only := "") -> Dictionary:
	var out := {}
	if only == "" or "catwalk" in only or "t1a" in only:
		_p = HdPalette.get_palette("training")
		out["res://art/hd/props/catwalk.png"] = Atlas.pack([_catwalk()], 1, int(T * D))
	return out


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
