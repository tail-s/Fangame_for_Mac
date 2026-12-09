extends Area2D
## Switch ('s' = group a, or `; @def <glyph> s group=<g> [persist=1]`, E6): fires its
## group when the player's BODY overlaps it (any character, the ECHO crawler too).
## It sits on the TRIGGER layer and only sees PLAYER bodies, so shots, weapons and
## slashes never fire it (a saber box ignores walls; a shot can fly down a crawl pipe).

const Layers = preload("res://scripts/core/layers.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const TILE := 16.0
const OUTLINE := Color("0a1326")
const STEEL := [Color("161d33"), Color("3c5576"), Color("5f88a8"), Color("b4d4e6")]
const ARMED := [Color("7a1f2b"), Color("e34f5b"), Color("ffb3b8")]
const FIRED := [Color("1d6b4a"), Color("5be39a"), Color("d8ffe9")]

## Cell rectangle (world units).
var rect := Rect2()
var group := "a"
## Set by level.gd: fire_group(group) is called on touch.
var level: Node
var lit := false
var _flash := 0.0
var _t := 0.0


func _ready() -> void:
	collision_layer = Layers.TRIGGER
	collision_mask = Layers.PLAYER
	monitorable = false
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	add_child(cs)
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if lit or not body.is_in_group("player") or level == null:
		return
	level.fire_group.call_deferred(group)


## Its group fired (`effects` false: opened at load, no flash or sound).
func light(effects := true) -> void:
	if lit:
		return
	lit = true
	if effects:
		_flash = 0.5
		Autoloads.sfx("weapon_switch")
		set_physics_process(true)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_t += delta
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		queue_redraw()
	elif lit:
		set_physics_process(false)
	elif int(_t * 4.0) != int((_t - delta) * 4.0):
		queue_redraw()  # the armed lamp blinks slowly


## A floor console: steel housing with a cable into the floor, a lamp on top (red and
## blinking while armed, green once its group fired) and the group letter on a plate.
func _draw() -> void:
	var o := rect.position
	var pal: Array = FIRED if lit else ARMED
	var blink := lit or int(_t * 4.0) % 2 == 0
	# Cable into the floor, then the housing.
	draw_rect(Rect2(o + Vector2(7, 13), Vector2(2, 3)), STEEL[0])
	draw_rect(Rect2(o + Vector2(3, 6), Vector2(10, 8)), OUTLINE)
	draw_rect(Rect2(o + Vector2(4, 7), Vector2(8, 6)), STEEL[1])
	draw_rect(Rect2(o + Vector2(4, 7), Vector2(8, 1)), STEEL[2])
	draw_rect(Rect2(o + Vector2(4, 12), Vector2(8, 1)), STEEL[0])
	# Group plate: one notch per letter step (a = 1), so switches of a group match.
	var steps := clampi(group.unicode_at(0) - 96, 1, 4) if group.length() > 0 else 1
	for i in steps:
		draw_rect(Rect2(o + Vector2(5 + i * 2, 10), Vector2(1, 2)), STEEL[3])
	# Lamp.
	draw_rect(Rect2(o + Vector2(5, 2), Vector2(6, 5)), OUTLINE)
	draw_rect(Rect2(o + Vector2(6, 3), Vector2(4, 3)), pal[1] if blink else pal[0])
	draw_rect(Rect2(o + Vector2(6, 3), Vector2(2, 1)), pal[2] if blink else pal[1])
	if _flash > 0.0:
		var r := 4.0 + (0.5 - _flash) * 20.0
		var c: Color = Color(pal[2], _flash * 1.6)
		draw_rect(Rect2(o + Vector2(8 - r, 4 - 0.5), Vector2(r * 2.0, 1)), c)
		draw_rect(Rect2(o + Vector2(8 - 0.5, 4 - r), Vector2(1, r * 2.0)), c)
