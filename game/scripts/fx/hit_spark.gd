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

const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")


func _ready() -> void:
	z_index = 20
	_seed = hash(Vector2i(position.round()))
	_halo = HdDraw.glow_layer(self, _draw_halo, true)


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


func _draw() -> void:
	if _halo != null:
		_halo.queue_redraw()
	var k := clampf(_t / duration, 0.0, 0.999)
	var tones := _tones()
	# Impact flash: a white four-point star with a hot disc, gone after the first third.
	if k < 0.34:
		var f := 1.0 - k / 0.34
		HdDraw.star(self, Vector2.ZERO, 5.5 * (0.6 + 0.6 * f), 0.9, Color(tones[1], f), normal.angle())
		HdDraw.disc(self, Vector2.ZERO, 2.0 * f + 0.6, Color(tones[0], f))
	# Streaks: fan out within about 60 degrees of `normal`, ease out and sag; each a
	# tapered sliver, hot at the head.
	var ease := 1.0 - (1.0 - k) * (1.0 - k)
	for i in streaks:
		var d := Vector2.from_angle(normal.angle() + (_rand(i) - 0.5) * 2.1)
		var far := reach * (0.5 + 0.5 * _rand(i + 20))
		var head := d * (2.0 + far * ease) + Vector2(0, 5.0 * k * k)
		var length := 1.0 + 4.0 * (1.0 - k)
		var col: Color = tones[0] if k < 0.35 else tones[mini(1 + int(k * 3.0), 3)]
		HdDraw.streak(self, head - d * length, head, 0.9 * (1.0 - k * 0.5), col)


func _draw_halo(ci: CanvasItem) -> void:
	var k := clampf(_t / duration, 0.0, 0.999)
	var tones := _tones()
	HdDraw.glow(ci, Vector2.ZERO, 9.0 * (0.6 + k), tones[1], HdStyle.GLOW_BURST * (1.0 - k))
