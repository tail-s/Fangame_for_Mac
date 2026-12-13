extends Node2D
## One tile of distant data-tower silhouettes; Parallax2D repeats it sideways.
## Used by the training theme (scripts/level/backdrops/training.gd).
## HD WORLD: drawn at native resolution in fractional world units (no 1-unit blocks):
## each tower a faint vertical gradient with a cool rim light on its lit (left) edge,
## a shadowed right edge, setback crowns with antenna masts, and a grid of thin window
## slits of which a few are lit. Still one triangle array (Batch): one draw call.

const Batch = preload("res://scripts/level/backdrops/batch.gd")
const WIDTH := 384.0

var color := Color("142a47")
## Window light: a pale desaturated blue-white (cyan is reserved for player tech,
## HD_WORLD.md §2.5; tests/hd_kit_test.gd checks it).
var light := Color("aab4dc")
## One HERO tower per tile (the tallest): setbacks, rooftop plant, an antenna with a
## beacon and a lit crown edge, the reference for how much a backdrop landmark carries.
var hero := false
var _hero := -1
var seed_value := 1
var max_height := 200.0
## Screen y of the tower feet (below the bottom edge so they never end in view).
var base_y := 340.0
## Window slit density (0 = none) and how many are lit.
var window_rows := 4.0
var lit_share := 0.22
var _towers: Array[Rect2] = []
## Narrow stepped tops on some towers, so the skyline is not all flat ledges.
var _crowns: Array[Rect2] = []
var _masts: Array = []  # [x, top y, height]
var _seed_windows := 0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_seed_windows = seed_value * 7919
	var x := 0.0
	while x < WIDTH:
		var w := rng.randf_range(18.0, 44.0)
		# Tall enough that tower tops never sit right on the stage floor line.
		var h := rng.randf_range(max_height * 0.6, max_height)
		var r := Rect2(x, base_y - h, w, h)
		_towers.append(r)
		if rng.randf() < 0.5:
			var cw := w * rng.randf_range(0.3, 0.6)
			var ch := rng.randf_range(5.0, 12.0)
			var crown := Rect2(r.position.x + (w - cw) * 0.5, r.position.y - ch, cw, ch)
			_crowns.append(crown)
			if rng.randf() < 0.6:
				_masts.append([crown.get_center().x, crown.position.y, rng.randf_range(6.0, 16.0)])
		x += w + rng.randf_range(4.0, 22.0)
	if hero:
		var best := 0.0
		for i in _towers.size():
			var t := _towers[i]
			if t.size.x >= 26.0 and t.size.y > best and t.end.x < WIDTH - 4.0:
				best = t.size.y
				_hero = i


func _draw() -> void:
	var b := Batch.new()
	var top_c := color.lightened(0.07)
	var rim := color.lerp(light, 0.35)
	for m in _masts:
		b.rect(Rect2(m[0] - 0.25, m[1] - m[2], 0.5, m[2]), color)
		b.rect(Rect2(m[0] - 1.2, m[1] - m[2] * 0.55, 2.4, 0.5), color)
	for r in _crowns:
		b.vgradient(r, top_c, color)
		b.rect(Rect2(r.position, Vector2(0.5, r.size.y)), Color(rim, 0.5))
	for r in _towers:
		b.vgradient(Rect2(r.position, Vector2(r.size.x, minf(r.size.y, 90.0))), top_c, color)
		if r.size.y > 90.0:
			b.rect(Rect2(r.position.x, r.position.y + 90.0, r.size.x, r.size.y - 90.0), color)
		# Rim light (left), shadow (right), roof ledge.
		b.rect(Rect2(r.position, Vector2(0.6, r.size.y)), Color(rim, 0.55))
		b.rect(Rect2(r.end.x - 1.2, r.position.y, 1.2, r.size.y), Color(color.darkened(0.25), 0.8))
		b.rect(Rect2(r.position.x, r.position.y, r.size.x, 0.6), Color(rim, 0.35))
		_windows(b, r)
	if _hero >= 0:
		_hero_tower(b, _towers[_hero])
	b.flush(self)


## The landmark: the tower rises in two setbacks above its roof, each with a lit crown
## edge (rim on top and on the lit left side), rooftop plant boxes, a lattice antenna
## with a soft beacon, and a vertical light seam down the face. Stays within the
## backdrop band: the brightest part is the thin crown edge.
func _hero_tower(b: Batch, r: Rect2) -> void:
	var rim := color.lerp(light, 0.55)
	var top_c := color.lightened(0.09)
	var tiers: Array[Rect2] = [Rect2(r.position.x + r.size.x * 0.12, r.position.y - 16.0, r.size.x * 0.76, 16.0),
			Rect2(r.position.x + r.size.x * 0.27, r.position.y - 30.0, r.size.x * 0.46, 14.0)]
	for t in tiers:
		b.vgradient(t, top_c, color)
		b.rect(Rect2(t.position, Vector2(0.6, t.size.y)), Color(rim, 0.6))
		b.rect(Rect2(t.end.x - 1.0, t.position.y, 1.0, t.size.y), Color(color.darkened(0.25), 0.8))
	# Lit crown edges: the roof and both setbacks, a chamfered corner on the lit side.
	for t: Rect2 in [r, tiers[0], tiers[1]]:
		b.rect(Rect2(t.position.x, t.position.y, t.size.x, 0.5), Color(rim, 0.85))
		b.tri(t.position, t.position + Vector2(2.0, 0), t.position + Vector2(0, 2.0), Color(rim, 0.5))
	# Rooftop plant on the first setback's ledge and on the roof.
	for box: Rect2 in [Rect2(r.position.x + 2.0, r.position.y - 3.0, 4.0, 3.0), Rect2(tiers[0].end.x - 6.0, tiers[0].position.y - 2.4, 4.5, 2.4),
			Rect2(tiers[0].position.x + 1.5, tiers[0].position.y - 1.8, 2.6, 1.8)]:
		b.rect(box, color)
		b.rect(Rect2(box.position, Vector2(box.size.x, 0.4)), Color(rim, 0.5))
	# Lattice antenna on the top tier, guy wires, beacon (soft, under GLOW_AMBIENT).
	var ax := tiers[1].get_center().x
	var at := tiers[1].position.y - 22.0
	b.quad(Vector2(ax - 1.6, tiers[1].position.y), Vector2(ax - 0.3, at), Vector2(ax + 0.3, at), Vector2(ax + 1.6, tiers[1].position.y), color)
	for k in 5:
		var ly := tiers[1].position.y - 4.0 - k * 3.6
		var hw := lerpf(1.5, 0.4, (tiers[1].position.y - ly) / 22.0)
		b.line(Vector2(ax - hw, ly), Vector2(ax + hw, ly - 1.8), Color(rim, 0.35), 0.25)
	b.line(Vector2(ax, at + 4.0), Vector2(tiers[1].position.x - 2.0, tiers[1].position.y), Color(color, 0.9), 0.3)
	b.line(Vector2(ax, at + 4.0), Vector2(tiers[1].end.x + 2.0, tiers[1].position.y), Color(color, 0.9), 0.3)
	b.circle(Vector2(ax, at - 0.6), 2.4, Color(light, 0.1), 12)
	b.circle(Vector2(ax, at - 0.6), 0.6, Color(light.lightened(0.4), 0.8), 10)
	# Light seam down the face (lit share of a strip, broken by floors).
	var sx := r.position.x + r.size.x * 0.5 - 0.3
	var y := r.position.y + 4.0
	while y < base_y - 12.0:
		b.rect(Rect2(sx, y, 0.6, 7.0), Color(light, 0.22))
		y += 9.0


## Window slits in columns: most dim, a few lit (with a faint glow under the slit).
func _windows(b: Batch, r: Rect2) -> void:
	if window_rows <= 0.0:
		return
	var cols := maxi(1, int((r.size.x - 4.0) / 3.2))
	var x0 := r.position.x + (r.size.x - (cols - 1) * 3.2) * 0.5 - 0.4
	var y := r.position.y + 6.0
	var row := 0
	while y < base_y - 10.0:
		for c in cols:
			var hsh := absi(hash(Vector3i(int(r.position.x), row, c) + Vector3i(_seed_windows, 0, 0)))
			var lit := float(hsh % 1000) / 1000.0 < lit_share
			var wx := x0 + c * 3.2
			if lit:
				b.rect(Rect2(wx - 0.4, y - 0.3, 1.6, 2.4), Color(light, 0.12))
				b.rect(Rect2(wx, y, 0.8, 1.8), Color(light.lightened(0.3), 0.55))
			elif hsh % 3 != 0:
				b.rect(Rect2(wx, y, 0.8, 1.8), Color(light, 0.07))
		y += 10.0 / window_rows * 1.6
		row += 1
