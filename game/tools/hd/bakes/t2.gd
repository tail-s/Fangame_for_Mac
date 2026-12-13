extends RefCounted
## Bake module of track T2 (devices, hazards): tools/hd/bake_world.gd discovers every
## tools/hd/bakes/<track>.gd and saves what bake() returns (res path -> Image, through
## Atlas.save: PNG + mipmapped .import). Only T2 edits this file.
##   art/hd/devices/spikes.png  one cell, spikes pointing up from a plate on the cell's
##                              bottom edge (level_devices_hd.gd rotates it for A [ ]).

const VecRaster = preload("res://tools/hd/vec_raster.gd")
const Atlas = preload("res://tools/hd/atlas.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")

const T := 16.0
const D := HdStyle.WORLD_DENSITY
const INK := HdStyle.INK
const OW := HdStyle.OUTLINE


## `only`: the --only= names of bake_world.gd ("" = everything); this module answers to
## "spikes" and "t2".
func bake(only := "") -> Dictionary:
	var out := {}
	if only == "" or "spikes" in only or "t2" in only:
		out["res://art/hd/devices/spikes.png"] = Atlas.pack([_spikes()], 1, int(T * D))
	return out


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

