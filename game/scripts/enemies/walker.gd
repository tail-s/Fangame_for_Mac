extends "res://scripts/enemies/enemy.gd"
## Crawler drone: patrols a platform and turns at walls and ledges. A hit stops it
## for a moment and shoves it back a few pixels (never off its platform).

@export var speed := 30.0
## Start speed of the shove a hit gives it (px/s, fading over the hit-stun).
@export var hit_push := 55.0

var dir := -1
var _t := 0.0


func _init() -> void:
	copy_kind = "mini"


func _physics_process(delta: float) -> void:
	_t += delta
	_tick_flash(delta)
	if _tick_frozen(delta):
		return
	if _tick_stun(delta, hit_push if is_on_floor() and _ground_ahead(hit_dir) else 0.0):
		return
	_apply_gravity(delta)
	velocity.x = dir * speed
	move_and_slide()
	if is_on_wall() or (is_on_floor() and not _ground_ahead(dir)):
		dir = -dir
	queue_redraw()


## Floor under the leading edge when moving to side `d` (-1 / 1).
func _ground_ahead(d: float) -> bool:
	var from := global_position + Vector2(d * 9.0, -2.0)
	var query := PhysicsRayQueryParameters2D.create(from, from + Vector2(0, 10), Layers.WORLD | Layers.PLATFORM)
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


# HD WORLD drawing (scripts/hd/): inked, cel-shaded at native resolution, drawn
# outside the Actors group (HdDraw.actor_art) so its shader leaves it as drawn.
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const PS := 1.0
var _art: Node2D
const SHELL := [Color("2e1d5c"), Color("4b2f8f"), Color("6d4cc0"), Color("a58cf0"), Color("e2d8ff")]
const LEG := [Color("27314f"), Color("4a5a86"), Color("8da0c8")]
const EYE := [Color("8e1430"), Color("ff3b4f"), Color("ffd0d6")]


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var f := float(dir)
	var ink := Color(HdStyle.INK, PS)
	var c := func(col: Color) -> Color: return Color(1, 1, 1, PS) if w else Color(col, PS)
	HdDraw.begin()  # one draw command for the whole body
	# Three jointed legs (side view), alternating steps: ink under, steel over.
	for i in 3:
		var hip := Vector2((-5.0 + i * 5.0) * f, -5.0)
		var step := sin(_t * 12.0 + i * 2.1)
		var knee := hip + Vector2((1.5 + step * 1.2) * f, -1.8)
		var foot := Vector2(hip.x + (step * 2.0 - 0.5) * f, -0.4 - maxf(0.0, -step) * 1.5)
		HdDraw.line_o(ci, hip, knee, 1.2, c.call(LEG[1]), ink, 0.4)
		HdDraw.line_o(ci, knee, foot, 1.0, c.call(LEG[1]), ink, 0.4)
		HdDraw.disc_o(ci, knee, 0.8, c.call(LEG[2]), ink, 0.35)
		HdDraw.line(ci, foot - Vector2(0.9, 0), foot + Vector2(0.9, 0), 0.7, c.call(LEG[0]))
	# Domed shell: silhouette in ink, shadow belly, body, lit crown, highlight crescent.
	var dome := PackedVector2Array()
	for k in 13:
		var a := PI + k * PI / 12.0
		dome.append(Vector2(cos(a) * 9.0, -4.0 + sin(a) * 8.0))
	dome.append(Vector2(8.6, -3.0))
	dome.append(Vector2(-8.6, -3.0))
	HdDraw.poly_o(ci, dome, c.call(SHELL[1]), ink, HdStyle.OUTLINE)
	var body := PackedVector2Array()
	for k in 13:
		var a := PI + k * PI / 12.0
		body.append(Vector2(cos(a) * 8.2, -4.6 + sin(a) * 7.0))
	HdDraw.poly(ci, body, c.call(SHELL[2]))
	var crown := PackedVector2Array()
	for k in 9:
		var a := PI * 1.12 + k * PI * 0.55 / 8.0
		crown.append(Vector2(cos(a) * 7.0 - 0.6, -5.0 + sin(a) * 6.0))
	crown.append(Vector2(-1.0, -8.0))
	HdDraw.poly(ci, crown, c.call(SHELL[3]))
	HdDraw.line(ci, Vector2(-5.5, -9.4), Vector2(-2.0, -11.2), 0.55, c.call(SHELL[4]))
	# Segment seams and the belly band.
	for sx in [-3.0, 2.5]:
		HdDraw.line(ci, Vector2(sx, -11.0 - absf(sx) * -0.1), Vector2(sx - 0.6, -4.2), HdStyle.DETAIL, c.call(SHELL[0]))
	HdDraw.rect(ci, Rect2(-8.6, -4.6, 17.2, 1.6), c.call(SHELL[0]))
	HdDraw.rect(ci, Rect2(-8.6, -4.6, 17.2, 0.4), c.call(SHELL[2]))
	# Sensor head at the front, red eye with its own glint and a soft glow.
	var head := PackedVector2Array([Vector2(5.5 * f, -3.6), Vector2(10.6 * f, -3.6), Vector2(10.6 * f, -8.2),
			Vector2(7.2 * f, -9.4)])
	HdDraw.poly_o(ci, head, c.call(LEG[0]), ink, 0.45)
	HdDraw.poly(ci, PackedVector2Array([Vector2(6.4 * f, -7.6), Vector2(7.3 * f, -8.6), Vector2(10.0 * f, -7.7),
			Vector2(10.0 * f, -7.0)]), c.call(LEG[1]))
	HdDraw.end(ci)
	if not w:
		HdDraw.glow(ci, Vector2(9.0 * f, -6.0), 4.0, EYE[1], 0.35)
	HdDraw.begin()
	HdDraw.disc(ci, Vector2(9.0 * f, -6.0), 1.35, c.call(EYE[1]))
	HdDraw.disc(ci, Vector2(9.3 * f, -6.4), 0.5, c.call(EYE[2]))
	HdDraw.end(ci)
	_draw_frozen_on(ci)
