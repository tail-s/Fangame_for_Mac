extends Node2D
## Secret cover (E3): one 4-connected region of `;F|` cells ('%' stage material, '&'
## trim), drawn as solid wall in FRONT of the player, enemies, shots and beams. It has
## no collision. It fades out once the player's body overlaps it and stays faded for
## the rest of that life (a death reloads the level and brings it back). Ranger's reveal
## outlines it in gold.

const FADE_TIME := 0.15
const GOLD := Color("f0b84a")
const GOLD_LIGHT := Color("ffe3a0")
## Above the player, enemies and their effects (explosions and sparks use 20).
const Z := 30

var level: Node
## Region cells (Vector2i -> material "%" or "&").
var cells := {}
## Bounding rectangle of the cells (tiles).
var bounds := Rect2i()
var faded := false
var reveal := false:
	set(value):
		if value != reveal:
			reveal = value
			queue_redraw()
var _fade := 0.0


func _ready() -> void:
	z_index = Z
	add_to_group("secret_cover")


func _physics_process(delta: float) -> void:
	if faded:
		if _fade > 0.0:
			_fade = maxf(_fade - delta, 0.0)
			modulate.a = _fade / FADE_TIME
		else:
			set_physics_process(false)
		return
	if _player_inside():
		uncover()


## Fades out for the rest of this life (the player entered the region).
func uncover() -> void:
	if faded:
		return
	faded = true
	_fade = FADE_TIME
	if level != null:
		level.cover_faded(self)


func _player_inside() -> bool:
	var p = get_tree().get_first_node_in_group("player")
	if p == null or not (p is Node2D):
		return false
	# player.gd BODY_SIZE, or MINI_SIZE for ECHO's crawler.
	var size := Vector2(10, 12) if p.get("mini") == true else Vector2(12, 26)
	var feet: Vector2 = p.global_position - global_position
	var body := Rect2(feet.x - size.x / 2.0 + 1.0, feet.y - size.y + 1.0, size.x - 2.0, size.y - 2.0)
	var t: float = level.TILE if level != null else 16.0
	for y in range(floori(body.position.y / t), floori(body.end.y / t) + 1):
		for x in range(floori(body.position.x / t), floori(body.end.x / t) + 1):
			if cells.has(Vector2i(x, y)):
				return true
	return false


func _draw() -> void:
	if level == null:
		return
	level.draw_cover(self, cells)
	if reveal:
		_draw_outline()


## Ranger's scan: a gold line along the region's edge with bright corner ticks.
func _draw_outline() -> void:
	var t: float = level.TILE
	for c: Vector2i in cells:
		var o := Vector2(c) * t
		var sides := [[Vector2i.UP, Rect2(o, Vector2(t, 1))], [Vector2i.DOWN, Rect2(o + Vector2(0, t - 1), Vector2(t, 1))],
				[Vector2i.LEFT, Rect2(o, Vector2(1, t))], [Vector2i.RIGHT, Rect2(o + Vector2(t - 1, 0), Vector2(1, t))]]
		for s in sides:
			if not cells.has(c + s[0]):
				draw_rect(s[1], GOLD)
		if (c.x + c.y) % 2 == 0:
			draw_rect(Rect2(o + Vector2(t / 2.0 - 1.0, t / 2.0 - 1.0), Vector2(2, 2)), Color(GOLD_LIGHT, 0.7))
