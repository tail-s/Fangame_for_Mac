extends StaticBody2D
## One-way catwalk ('-', one body per horizontal run, E5): solid from above only, on
## the PLATFORM layer, which the player and enemies stand on and shots, beams and the
## player's wall probe ignore. Down + jump drops through (level.gd drop_through()).
## Drawn by the tile chunks (level.gd _draw_catwalk()).

const Layers = preload("res://scripts/core/layers.gd")
## Collision thickness at the top of the cell (px).
const THICK := 4.0
## A body that drops through ignores the catwalk this long (it falls well clear).
const DROP_TIME := 0.3

var rect := Rect2()
## body -> seconds left of its drop-through.
var _through := {}


func _ready() -> void:
	add_to_group("one_way")
	collision_layer = Layers.PLATFORM
	collision_mask = 0
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(rect.size.x, THICK)
	cs.shape = shape
	cs.position = Vector2(rect.get_center().x, rect.position.y + THICK / 2.0)
	cs.one_way_collision = true
	add_child(cs)
	set_physics_process(false)


## True when `feet` (a body's bottom centre) stands on this catwalk.
func carries(feet: Vector2, half_width: float) -> bool:
	return absf(feet.y - rect.position.y) <= 1.5 and feet.x + half_width > rect.position.x \
			and feet.x - half_width < rect.end.x


## Lets `body` fall through for DROP_TIME seconds.
func let_through(body: PhysicsBody2D) -> void:
	if not _through.has(body):
		body.add_collision_exception_with(self)
	_through[body] = DROP_TIME
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	for body in _through.keys():
		_through[body] -= delta
		if _through[body] <= 0.0 or not is_instance_valid(body):
			if is_instance_valid(body):
				body.remove_collision_exception_with(self)
			_through.erase(body)
	if _through.is_empty():
		set_physics_process(false)
