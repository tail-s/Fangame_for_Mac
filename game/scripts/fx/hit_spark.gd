extends Node2D
## Hit spark: a white flash and a spray of short streaks thrown off the spot where a
## blow lands on an ordinary enemy (enemy.gd), flying off the struck side under a
## little gravity. Drawn pixel by pixel like the small Explosion sparks; z_index 20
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


func _ready() -> void:
	z_index = 20
	_seed = hash(Vector2i(position.round()))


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
	var k := clampf(_t / duration, 0.0, 0.999)
	var tones := _tones()
	# Impact flash: a white core with a short cross, gone after the first third.
	if k < 0.34:
		draw_rect(Rect2(-1, -1, 3, 3), tones[0])
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_rect(Rect2(d * 2.0, Vector2.ONE), tones[1])
	# Streaks: fan out within about 60 degrees of `normal`, ease out and sag.
	var ease := 1.0 - (1.0 - k) * (1.0 - k)
	for i in streaks:
		var d := Vector2.from_angle(normal.angle() + (_rand(i) - 0.5) * 2.1)
		var far := reach * (0.5 + 0.5 * _rand(i + 20))
		var head := d * (2.0 + far * ease) + Vector2(0, 5.0 * k * k)
		var length := 1 + int(round(3.0 * (1.0 - k)))
		for n in length:
			var col: Color = tones[0] if n == 0 and k < 0.5 else tones[mini(1 + n, 3)]
			draw_rect(Rect2((head - d * float(n)).round(), Vector2.ONE), col)
