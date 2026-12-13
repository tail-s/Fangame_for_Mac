extends Node2D
## Hit spark: a white flash and a spray of short streaks thrown off the spot where a
## blow lands on an ordinary enemy (enemy.gd), flying off the struck side under a
## little gravity. Drawn with the HD kit (scripts/hd/hd_draw.gd); z_index 20
## keeps it above the enemy CanvasGroup's shader.

## Spark ramp, hot to cold.
const TONES := [Color("fffbea"), Color("ffe08a"), Color("f0b84a"), Color("e0782e")]

## Direction the sparks fly (unit vector): off the struck surface, back towards the attacker.
var normal := Vector2.LEFT
## Optional colour instead of the amber ramp (alpha 0 = amber).
var tint := Color(0, 0, 0, 0)
var duration := 0.16
var streaks := 6
## How far the fastest streak gets (px).
var reach := 12.0
var _t := 0.0
var _seed := 0
var _halo: Node2D
var _add: Node2D

const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")


func _ready() -> void:
	z_index = 20
	_seed = hash(Vector2i(position.round()))
	_halo = HdDraw.glow_layer(self, _draw_halo, true)
	_add = HdDraw.glow_layer(self, _draw_add, false)


func _process(delta: float) -> void:
	_t += delta
	if _t >= duration:
		queue_free()
	else:
		queue_redraw()


## Deterministic 0..1 noise per spark (never touches the global RNG).
func _rand(n: int) -> float:
	return float(posmod(hash(_seed + n * 7919), 1000)) / 1000.0


func _tones() -> Array:
	if tint.a > 0.0:
		return [Color.WHITE, tint.lightened(0.45), tint, tint.darkened(0.4)]
	return TONES


## Cached frames over the spark's life (HdDraw.cached), three variants of the spray.
const FRAMES := 10


func _draw() -> void:
	if _halo != null:
		_halo.queue_redraw()
		_add.queue_redraw()
	var k := clampf(_t / duration, 0.0, 0.999)
	var f := int(k * FRAMES)
	var v := _seed % 3
	var tones := _tones()
	var xf := Transform2D(normal.angle(), Vector2.ZERO)
	HdDraw.cached(self, ["spark", tones[1].to_rgba32(), v, f], paint.bind(tones, v, f), xf)


func _draw_add(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	var f := int(k * FRAMES)
	var v := _seed % 3
	var tones := _tones()
	var xf := Transform2D(normal.angle(), Vector2.ZERO)
	HdDraw.cached(ci, ["spark_add", tones[1].to_rgba32(), v, streaks, int(reach), f],
			paint_add.bind(tones, v, f, streaks, reach), xf)


## Frame f of a spark facing +x, opaque part (energy: no ink): the hexagonal flash
## body with a white heart, first 40 % of the life.
static func paint(tones: Array, v: int, f: int) -> void:
	var k := (f + 0.5) / FRAMES
	var ramp := [tones[3], tones[1], tones[0], Color.WHITE]
	if k < 0.4:
		var fl := 1.0 - k / 0.4
		HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, 2.6 * (0.5 + fl), 6, v * 0.4), ramp, 2.6, Vector2.ZERO)


## Additive part (rule E1): flash bloom and glint, a thin bright shock front gone by
## 45 % (no lingering disc), then hot-headed streaks fanning within 60 degrees, sagging
## and cooling.
static func paint_add(tones: Array, v: int, f: int, n: int, far_max: float) -> void:
	var k := (f + 0.5) / FRAMES
	if k < 0.4:
		var fl := 1.0 - k / 0.4
		HdDraw.radial(null, Vector2.ZERO, 4.0 * fl + 2.0, [[0.0, Color(tones[0], fl)], [0.4, Color(tones[1], 0.7 * fl)],
				[1.0, Color(tones[2], 0.0)]])
		HdDraw.star(null, Vector2.ZERO, 5.5 * (0.6 + 0.6 * fl), 0.7, Color(tones[0], fl))
	if k > 0.05 and k < 0.45:
		var kr := (k - 0.05) / 0.4
		HdDraw.ring_grad(null, Vector2.ZERO, 2.5 + 5.0 * kr, 0.8, Color(tones[1], 0.9 * pow(1.0 - kr, 1.5)))
	var ease := 1.0 - (1.0 - k) * (1.0 - k)
	for i in n:
		var r0 := _rnd(v, i)
		var d := Vector2.from_angle((r0 - 0.5) * 2.1)
		var far := far_max * (0.5 + 0.5 * _rnd(v, i + 20))
		var head := d * (2.0 + far * ease)
		var length := 1.2 + 4.5 * (1.0 - k)
		var col: Color = tones[1] if k < 0.35 else tones[mini(1 + int(k * 3.0), 3)]
		HdDraw.streak(null, head - d * length, head, 0.9 * (1.0 - k * 0.5), Color(col, 1.0 - k * k), Color(tones[0], 1.0 - k))


## Every [key, painter] pair of the default (amber, 6 streaks, reach 12) spark, for
## HdDraw.prewarm at stage build.
static func prewarm_entries() -> Array:
	var out := []
	var k1: int = (TONES[1] as Color).to_rgba32()
	for v in 3:
		for f in FRAMES:
			out.append([["spark", k1, v, f], paint.bind(TONES, v, f)])
			out.append([["spark_add", k1, v, 6, 12, f], paint_add.bind(TONES, v, f, 6, 12.0)])
	return out


static func _rnd(v: int, n: int) -> float:
	return float(posmod(hash(v * 131 + n * 7919), 1000)) / 1000.0


func _draw_halo(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	if duration < HdStyle.HALO_MIN_LIFE:
		return
	var tones := _tones()
	if k < 0.5:
		HdDraw.glow(ci, Vector2.ZERO, 7.0 * (0.6 + k), tones[1], HdStyle.GLOW_BURST * pow(1.0 - k / 0.5, 2.0))
