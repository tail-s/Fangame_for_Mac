extends StaticBody2D
## Runtime gate (`; @def <glyph> g group=<g>`, E6): a solid shutter in its own body
## (like an arena door) that opens for good when its switch group fires. Drawn with
## the gate sprite and a cable stub toward the nearest switch of its group. A plain 'g'
## stays a sealed solid that only `@alt` changes.

const Layers = preload("res://scripts/core/layers.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const TEX = preload("res://art/devices/gate.png")
const TILE := 16.0
const OPEN_TIME := 0.35
const CABLE := [Color("0a1326"), Color("3c5576"), Color("f0b84a")]

var rect := Rect2()
var group := "a"
## Side the cable stub leaves from (toward the switch): a unit Vector2i, or zero.
var cable := Vector2i.ZERO
var is_open := false
var _anim := 0.0


func _ready() -> void:
	add_to_group("switch_gate")
	collision_layer = 0 if is_open else Layers.WORLD
	collision_mask = 0
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	add_child(cs)
	set_physics_process(false)


## Opens for good (`effects` false: opened at load, no animation or sound).
func open(effects := true) -> void:
	if is_open:
		return
	is_open = true
	collision_layer = 0
	if effects and is_inside_tree():
		_anim = OPEN_TIME
		Autoloads.sfx("crumble")
		set_physics_process(true)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_anim = maxf(_anim - delta, 0.0)
	queue_redraw()
	if _anim <= 0.0:
		set_physics_process(false)


func _draw() -> void:
	_draw_cable()
	var cols := int(rect.size.x / TILE)
	var n := int(rect.size.y / TILE)
	if is_open and _anim <= 0.0:
		# Open: the shutter's guide rails, faint, and its lip in the ceiling.
		var rail := Color("497593", 0.4)
		draw_rect(Rect2(rect.position.x + 1, rect.position.y, 1, rect.size.y), rail)
		draw_rect(Rect2(rect.end.x - 2, rect.position.y, 1, rect.size.y), rail)
		draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 2), Color("f0b84a", 0.5))
		return
	# Closed, or sliding up into the ceiling while it opens.
	var lift := 0.0 if not is_open else (1.0 - _anim / OPEN_TIME) * rect.size.y
	for cx in cols:
		for i in n:
			var piece := 0 if n == 1 else (1 if i == 0 else (3 if i == n - 1 else 2))
			var y := rect.position.y + i * TILE - lift
			var top := maxf(y, rect.position.y)
			if y + TILE <= rect.position.y:
				continue
			var cut := top - y
			draw_texture_rect_region(TEX, Rect2(rect.position.x + cx * TILE, top, TILE, TILE - cut),
					Rect2(piece * TILE, cut, TILE, TILE - cut))


## A short armoured cable from the gate's frame toward its switch.
func _draw_cable() -> void:
	if cable == Vector2i.ZERO:
		return
	var c := rect.get_center()
	var start := Vector2(c.x + cable.x * rect.size.x / 2.0, rect.position.y + 3.0 if cable.y == 0 else
			(rect.position.y if cable.y < 0 else rect.end.y))
	if cable.y != 0:
		start.x = rect.end.x - 3.0
	var d := Vector2(cable)
	var length := 6.0
	var a := start
	var b := start + d * length
	var r := Rect2(a.min(b) - Vector2(1, 1), (b - a).abs() + Vector2(2, 2))
	draw_rect(r, CABLE[0])
	draw_rect(r.grow(-0.5), CABLE[1])
	draw_rect(Rect2(b - Vector2(1, 1), Vector2(2, 2)), CABLE[2])
