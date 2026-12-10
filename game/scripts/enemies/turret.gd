extends "res://scripts/enemies/enemy.gd"
## Dome turret: tracks the player within range and fires aimed shots. A hit jolts the
## dome and barrel back and holds its aim and trigger for the hit-stun.

const EnemyShot = preload("res://scripts/combat/enemy_shot.gd")

@export var fire_interval := 1.8
@export var sight := 170.0
@export var shot_speed := 110.0

var aim := Vector2.LEFT
var cooldown := 1.0


func _init() -> void:
	max_hp = 4
	copy_kind = "turret"


func _physics_process(delta: float) -> void:
	_tick_flash(delta)
	if _tick_frozen(delta):
		return
	if _tick_stun(delta):
		return
	_apply_gravity(delta)
	velocity.x = 0.0
	move_and_slide()
	queue_redraw()
	var p = find_player()
	if p == null:
		return
	var muzzle := global_position + Vector2(0, -9)
	var to: Vector2 = p.global_position + Vector2(0, -13) - muzzle
	if to.length() > sight:
		return
	var want := to.normalized()
	want.y = minf(want.y, 0.2)  # cannot aim far below the horizon
	aim = aim.slerp(want.normalized(), 0.12)
	cooldown -= delta
	if cooldown <= 0.0:
		cooldown = fire_interval
		var shot := EnemyShot.new()
		shot.velocity = aim * shot_speed
		shot.position = muzzle + aim * 9.0 - get_parent().global_position
		get_parent().add_child(shot)


# HD WORLD drawing (scripts/hd/): inked, cel-shaded at native resolution, drawn
# outside the Actors group (HdDraw.actor_art) so its shader leaves it as drawn.
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const PS := 1.0
var _art: Node2D
const STEEL_T := [Color("18223c"), Color("2c3a62"), Color("4a5d8f"), Color("8ea4c8")]
const DOME := [Color("4f6894"), Color("7f9cc4"), Color("b5cde6"), Color("eef7ff")]
const EYE := [Color("8e1430"), Color("ff3b4f"), Color("ffd0d6")]


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var ink := Color(HdStyle.INK, PS)
	var c := func(col: Color) -> Color: return Color(1, 1, 1, PS) if w else Color(col, PS)
	# Bolted base: trapezoid with a lit top strip and two bolts.
	var base := PackedVector2Array([Vector2(-9, -0.3), Vector2(9, -0.3), Vector2(7, -5), Vector2(-7, -5)])
	HdDraw.poly_o(ci, base, c.call(STEEL_T[1]), ink, HdStyle.OUTLINE)
	HdDraw.poly(ci, PackedVector2Array([Vector2(-7, -5), Vector2(7, -5), Vector2(7.5, -3.8), Vector2(-7.5, -3.8)]), c.call(STEEL_T[2]))
	ci.draw_rect(Rect2(-8.6, -1.4, 17.2, 1.1), c.call(STEEL_T[0]))
	for bx in [-5.5, 5.5]:
		HdDraw.disc(ci, Vector2(bx, -2.6), 0.6, c.call(STEEL_T[0]))
		HdDraw.disc(ci, Vector2(bx - 0.15, -2.75), 0.3, c.call(STEEL_T[3]))
	# Hit recoil: dome and barrel jolt away from the blow, the barrel kicks back in.
	var kick := stun / maxf(hit_stun, 0.01)
	ci.draw_set_transform(Vector2(hit_dir * 2.0 * kick, -kick))
	# Barrel along the aim, behind the dome; muzzle ring.
	var pivot := Vector2(0, -9)
	var tip := pivot + aim * (10.0 - 3.0 * kick)
	HdDraw.line_o(ci, pivot, tip, 3.0, c.call(STEEL_T[1]), ink, 0.45)
	HdDraw.line(ci, pivot + aim * 3.0 + aim.orthogonal() * 0.6, tip - aim + aim.orthogonal() * 0.6, 0.6, c.call(STEEL_T[3]))
	HdDraw.disc_o(ci, tip, 1.9, c.call(STEEL_T[2]), ink, 0.4)
	HdDraw.disc(ci, tip, 1.0, ink)
	# Dome: ink disc, shaded body, lit cap off towards the light, highlight arc.
	HdDraw.disc_o(ci, Vector2(0, -7), 5.5, c.call(DOME[0]), ink, HdStyle.OUTLINE)
	HdDraw.disc(ci, Vector2(-0.6, -7.8), 4.6, c.call(DOME[1]))
	HdDraw.disc(ci, Vector2(-1.4, -9.0), 2.8, c.call(DOME[2]))
	ci.draw_arc(Vector2(0, -7), 4.3, PI * 1.08, PI * 1.45, 8, c.call(DOME[3]), 0.6, true)
	ci.draw_rect(Rect2(-5.5, -7.4, 11.0, 0.6), c.call(DOME[0].darkened(0.3)))
	# Sensor eye follows the aim.
	var eye := Vector2(0, -8) + aim * 2.5
	if not w:
		HdDraw.glow(ci, eye, 4.5, EYE[1], 0.35)
	HdDraw.disc_o(ci, eye, 1.6, c.call(EYE[1]), ink, 0.35)
	HdDraw.disc(ci, eye + Vector2(-0.45, -0.5), 0.55, c.call(EYE[2]))
	ci.draw_set_transform(Vector2.ZERO)
	_draw_frozen_on(ci)
