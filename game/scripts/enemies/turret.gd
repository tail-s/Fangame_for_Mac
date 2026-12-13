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


## Recoil steps the cached barrel meshes are made for. The barrel is ONE mesh per recoil
## step and flash, turned to the aim by its transform (and mirrored when it points left,
## so its lit edge stays on top); the dome and the eye are one mesh each: 14 meshes in
## all instead of one per aim (HD_WORLD.md §7, prewarm).
const KICK_STEPS := 4
const PIVOT := Vector2(0, -9)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var kick := stun / maxf(hit_stun, 0.01)
	var ks := clampi(int(round(kick * (KICK_STEPS - 1))), 0, KICK_STEPS - 1)
	var aim_v := aim.normalized() if aim.length_squared() > 0.0001 else Vector2.LEFT
	HdDraw.cached(ci, ["turret_base", w], paint_base.bind(w))
	var kq := float(ks) / (KICK_STEPS - 1)
	var off := Vector2(hit_dir * 2.0 * kq, -kq)
	if not w:
		HdDraw.glow(ci, off + Vector2(0, -8) + aim_v * 2.5, 4.5, EYE[1], HdStyle.GLOW_AMBIENT + 0.1)
	var flip := -1.0 if aim_v.x < 0.0 else 1.0
	HdDraw.cached(ci, ["turret_barrel", ks, w], paint_barrel.bind(kq, w),
			Transform2D(aim_v.angle(), Vector2(1.0, flip), 0.0, off + PIVOT))
	HdDraw.cached(ci, ["turret_dome", w], paint_dome.bind(w), Transform2D(0.0, off))
	HdDraw.cached(ci, ["turret_eye", w], paint_eye.bind(w), Transform2D(0.0, off + Vector2(0, -8) + aim_v * 2.5))
	_draw_frozen_on(ci)


## Every [key, painter] pair (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := []
	for w in [false, true]:
		out.append([["turret_base", w], paint_base.bind(w)])
		out.append([["turret_dome", w], paint_dome.bind(w)])
		out.append([["turret_eye", w], paint_eye.bind(w)])
		for ks in KICK_STEPS:
			out.append([["turret_barrel", ks, w], paint_barrel.bind(float(ks) / (KICK_STEPS - 1), w)])
	return out


static func paint_base(w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	# Bolted base: trapezoid with a lit top strip and two bolts.
	var base := PackedVector2Array([Vector2(-9, -0.3), Vector2(9, -0.3), Vector2(7, -5), Vector2(-7, -5)])
	HdDraw.poly_o(null, base, c.call(STEEL_T[1]), ink, HdStyle.OUTLINE)
	HdDraw.poly(null, PackedVector2Array([Vector2(-7, -5), Vector2(7, -5), Vector2(7.5, -3.8), Vector2(-7.5, -3.8)]), c.call(STEEL_T[2]))
	HdDraw.rect(null, Rect2(-8.6, -1.4, 17.2, 1.1), c.call(STEEL_T[0]))
	for bx in [-5.5, 5.5]:
		HdDraw.disc(null, Vector2(bx, -2.6), 0.6, c.call(STEEL_T[0]))
		HdDraw.disc(null, Vector2(bx - 0.15, -2.75), 0.3, c.call(STEEL_T[3]))
	HdDraw.line(null, Vector2(-3.0, -2.6), Vector2(3.0, -2.6), HdStyle.DETAIL, c.call(STEEL_T[0]))


## Barrel along +x from the pivot (0, 0), lit edge on top; `kick` 0..1 pulls it in.
static func paint_barrel(kick: float, w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	var tip := Vector2(10.0 - 3.0 * kick, 0)
	HdDraw.line_o(null, Vector2.ZERO, tip, 3.0, c.call(STEEL_T[1]), ink, 0.45)
	HdDraw.line(null, Vector2(3.0, -0.6), tip + Vector2(-1.0, -0.6), 0.6, c.call(STEEL_T[3]))
	HdDraw.disc_o(null, tip, 1.9, c.call(STEEL_T[2]), ink, 0.4)
	HdDraw.disc(null, tip, 1.0, ink)


## Dome: ink disc, shaded body, lit cap off towards the light, highlight arc.
static func paint_dome(w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	HdDraw.disc_o(null, Vector2(0, -7), 5.5, c.call(DOME[0]), ink, HdStyle.OUTLINE)
	HdDraw.disc(null, Vector2(-0.6, -7.8), 4.6, c.call(DOME[1]))
	HdDraw.disc(null, Vector2(-1.4, -9.0), 2.8, c.call(DOME[2]))
	var arc := PackedVector2Array()
	for i in 7:
		arc.append(Vector2(0, -7) + Vector2.from_angle(PI * 1.08 + i * PI * 0.37 / 6.0) * 4.3)
	for i in 6:
		HdDraw.line(null, arc[i], arc[i + 1], 0.6, c.call(DOME[3]))
	HdDraw.rect(null, Rect2(-5.5, -7.4, 11.0, 0.6), c.call(DOME[0].darkened(0.3)))


## Sensor eye (drawn where the aim points, over the dome).
static func paint_eye(w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	HdDraw.disc_o(null, Vector2.ZERO, 1.6, c.call(EYE[1]), ink, 0.35)
	HdDraw.disc(null, Vector2(-0.45, -0.5), 0.55, c.call(EYE[2]))
