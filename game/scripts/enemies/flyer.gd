extends "res://scripts/enemies/enemy.gd"
## Flyer drone ('y', E8): 2 HP, hovers on a sine patrol along its row, up to 3 tiles each
## way, and ignores gravity. level.gd measures the free span of the row at load
## (`span`), so the patrol never enters a solid, a gate or secret cover. It sleeps
## while the player is far off screen.

## Seconds for one sweep there and back.
@export var period := 3.2
## Sleeps (no motion, no drawing updates) beyond this distance from the player.
@export var wake_range := 420.0

## World x range its body centre may patrol (set by level.gd before _ready).
var span := Vector2.ZERO
## 1 right, -1 left: the way it first moves.
var facing := -1
var _home := Vector2.ZERO
var _t := 0.0


func _init() -> void:
	max_hp = 2
	contact_damage = 2


func _ready() -> void:
	super()
	collision_mask = 0  # it moves on its own path, never by physics
	_home = position
	if span == Vector2.ZERO:
		span = Vector2(position.x, position.x)
	# Start at home, heading the way it faces.
	var mid := (span.x + span.y) * 0.5
	var half := (span.y - span.x) * 0.5
	_t = asin(clampf((position.x - mid) / maxf(half, 0.001), -1.0, 1.0)) * period / TAU if half > 0.0 else 0.0
	if facing < 0 and half > 0.0:
		_t = period * 0.5 - _t


func _physics_process(delta: float) -> void:
	_tick_flash(delta)
	var p = find_player()
	if p == null or (p.global_position - global_position).length() > wake_range:
		return
	if frozen > 0.0:
		frozen = maxf(frozen - delta, 0.0)
		queue_redraw()
		return
	if stun > 0.0:
		stun = maxf(stun - delta, 0.0)
		queue_redraw()
		return
	_t += delta
	var mid := (span.x + span.y) * 0.5
	var half := (span.y - span.x) * 0.5
	var x := mid + half * sin(_t * TAU / period)
	var dx := x - position.x
	if absf(dx) > 0.01:
		facing = 1 if dx > 0.0 else -1
	position = Vector2(x, _home.y + roundf(sin(_t * 2.6) * 2.0))
	queue_redraw()


func _draw() -> void:
	var w := flash > 0.0
	var f := float(facing)
	var hull := Color.WHITE if w else Color("4f3a8a")
	var hull_hi := Color.WHITE if w else Color("8a6fd0")
	var hull_dark := Color.WHITE if w else Color("2c1f55")
	var blade := Color.WHITE if w else Color("b4d4e6")
	# Rotor blades over the hull, alternating each frame of the flap.
	var flap := int(_t * 18.0) % 2 == 0
	var bw := 7.0 if flap else 4.0
	draw_rect(Rect2(-bw - 1.0, -14, bw, 1), blade)
	draw_rect(Rect2(1.0, -14, bw, 1), blade)
	draw_rect(Rect2(-1, -14, 2, 3), hull_dark)
	# Hull: dark belly, body, lit top, a thruster glow under it.
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -6), Vector2(7, -6), Vector2(5, -2), Vector2(-5, -2)]), hull_dark)
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -6), Vector2(-6, -10), Vector2(-2, -12), Vector2(3, -12),
			Vector2(6, -10), Vector2(7, -6)]), hull)
	draw_line(Vector2(-4, -11), Vector2(2, -11.5), hull_hi, 1.0)
	draw_rect(Rect2(-2, -2, 4, 1), Color.WHITE if w else Color("ef9352"))
	draw_rect(Rect2(-1, -1, 2, 1), Color.WHITE if w else Color("f0b84a", 0.7))
	# Sensor eye toward its heading.
	draw_rect(Rect2(Vector2(minf(4.0 * f, 6.0 * f), -9), Vector2(2, 2)), Color.WHITE if w else Color("e34f5b"))
	draw_rect(Rect2(Vector2(5.0 * f if f > 0 else -5.0, -9), Vector2(1, 1)), Color("ffd9dc"))
	_draw_frozen()
