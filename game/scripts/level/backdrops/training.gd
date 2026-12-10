extends "res://scripts/level/backdrops/theme_base.gd"
## Training facility: night city of data towers (the original backdrop) with a
## far row of thin antenna spires whose beacons blink slowly.
## HD WORLD exemplar backdrop: fine stars and a low city haze in the sky, spires in
## fractional units (tapered masts, dish rings, guy lines), beacons as soft glows with a
## hot point, and the tower layers of backdrop.gd. Stays darker and lower in contrast
## than the tiles (theme_base.gd rules); no bright horizontal lines.
## Depth: three tower layers in three value steps with atmospheric fade (the farthest
## is closest to the horizon glow and has the fewest lit windows, the nearest is the
## darkest silhouette), a cool horizon glow low on the sky, and beacons kept under
## HdStyle.GLOW_AMBIENT so nothing in the sky competes with shots.

const Towers = preload("res://scripts/level/backdrop.gd")
const SPIRE_W := 768.0

var _spires: Array = []  # [x, top y, width]


func build() -> void:
	var sky := add_sky([[0.0, Color("080f20")], [0.5, Color("12203d")], [0.85, Color("1b2c4f")], [1.0, Color("22365c")]])
	painter(sky, _paint_sky)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var x := 20.0
	while x < SPIRE_W - 30.0:
		_spires.append([roundf(x), roundf(rng.randf_range(28.0, 70.0)), roundf(rng.randf_range(6.0, 12.0))])
		x += rng.randf_range(70.0, 130.0)
	var far := add_layer(Vector2(0.08, 0.03), SPIRE_W, _paint_spires)
	pulse(painter(far, _paint_beacons), 0.15, 0.6, 1.7)
	# [scroll x, scroll y, colour, seed, max tower height, feet y, window rows, lit share]
	# far (hazy, lightest), mid, near (darkest silhouette).
	for spec in [[0.14, 0.04, Color("1c2d52"), 5, 230.0, 296.0, 2.0, 0.05],
			[0.26, 0.07, Color("14233f"), 3, 200.0, 302.0, 3.0, 0.09],
			[0.42, 0.12, Color("0d182d"), 7, 150.0, 312.0, 4.0, 0.14]]:
		var layer := add_layer(Vector2(spec[0], spec[1]), Towers.WIDTH)
		var towers := Towers.new()
		towers.color = spec[2]
		towers.seed_value = spec[3]
		towers.max_height = spec[4]
		towers.base_y = spec[5]
		towers.window_rows = spec[6]
		towers.lit_share = spec[7]
		towers.hero = spec[3] == 3  # the mid layer carries the landmark tower
		layer.add_child(towers)


## Fine stars (fractional sizes, a few with a cross glint) and the city's haze low on
## the sky, in design coordinates over the whole live sky.
func _paint_sky(b: Batch) -> void:
	var area := sky_area(150.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in scaled(70, area, Rect2(0, 0, W, 150)):
		var p := Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y))
		var s := rng.randf_range(0.35, 0.8)
		var a := rng.randf_range(0.25, 0.7) * clampf(1.0 - (p.y - area.position.y) / area.size.y, 0.2, 1.0)
		b.rect(Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s)), Color("cfe6ff", a))
		if i % 17 == 0:
			b.rect(Rect2(p.x - 1.4, p.y - 0.12, 2.8, 0.24), Color("cfe6ff", a * 0.5))
			b.rect(Rect2(p.x - 0.12, p.y - 1.4, 0.24, 2.8), Color("cfe6ff", a * 0.5))
	var c := cover()
	# Horizon glow of the city (cool blue, outside the reserved hues), strongest just
	# above the far towers' feet.
	b.vgradient(Rect2(c.position.x, 90.0, c.size.x, 110.0), Color("4a6ab0", 0.0), Color("4a6ab0", 0.14))
	b.vgradient(Rect2(c.position.x, 200.0, c.size.x, c.end.y - 200.0 + 40.0), Color("4a6ab0", 0.14), Color("4a6ab0", 0.06))


func _paint_spires(b: Batch) -> void:
	var col := Color("0e1b34")
	var rim := Color("1d3358")
	for s in _spires:
		var x: float = s[0]
		var top: float = s[1]
		var w: float = s[2]
		var cx := x + w * 0.5
		# Tapered shaft, rim light on the left.
		b.quad(Vector2(x, BOTTOM), Vector2(x + w * 0.2, top + 18.0), Vector2(x + w * 0.8, top + 18.0),
				Vector2(x + w, BOTTOM), col)
		b.quad(Vector2(x, BOTTOM), Vector2(x + w * 0.2, top + 18.0), Vector2(x + w * 0.2 + 0.5, top + 18.0),
				Vector2(x + 0.5, BOTTOM), rim)
		# Mast and tip.
		b.rect(Rect2(cx - 0.8, top + 6.0, 1.6, 12.0), col)
		b.rect(Rect2(cx - 0.3, top, 0.6, 6.0), col)
		# Dish ring halfway up and guy lines.
		b.rect(Rect2(x - 3.0, top + 44.0, w + 6.0, 2.4), col)
		b.rect(Rect2(x - 3.0, top + 44.0, w + 6.0, 0.5), rim)
		b.line(Vector2(cx, top + 8.0), Vector2(x - 2.5, top + 44.0), Color(col, 0.9), 0.35)
		b.line(Vector2(cx, top + 8.0), Vector2(x + w + 2.5, top + 44.0), Color(col, 0.9), 0.35)


func _paint_beacons(b: Batch) -> void:
	for s in _spires:
		var p := Vector2(s[0] + s[2] * 0.5, s[1] - 0.4)
		glow(b, p, 3.5, Color("9fb8e8", 0.16), 5)
		b.circle(p, 0.55, Color("e6f0ff", 0.65), 12)
