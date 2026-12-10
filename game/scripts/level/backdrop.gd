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
var light := Color("00b8be")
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
	b.flush(self)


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
