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
# Detail budget (HD_WORLD.md §2.8, grunt): an armoured shell in three tones with two
# panel seams, a riveted skirt band, a vent grille and a lit edge; a sensor housing with
# a visor and the red eye; three legs, each thigh + piston shin + inked knee joint +
# foot pad. One cached mesh per leg frame, facing and hit flash (HdDraw.cached).
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
var _art: Node2D
const SHELL := [Color("2e1d5c"), Color("4b2f8f"), Color("6d4cc0"), Color("a58cf0"), Color("e2d8ff")]
const LEG := [Color("27314f"), Color("4a5a86"), Color("8da0c8")]
const EYE := [Color("8e1430"), Color("ff3b4f"), Color("ffd0d6")]
## Leg animation frames per stride (the stride is 12 rad/s: about 0.52 s).
const LEG_FRAMES := 12


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var lf := int(fposmod(_t * 12.0, TAU) / TAU * LEG_FRAMES) % LEG_FRAMES
	if not w:
		HdDraw.glow(ci, Vector2(9.6 * dir, -6.2), 4.0, EYE[1], HdStyle.GLOW_AMBIENT + 0.1)
	HdDraw.cached(ci, ["walker", lf, w], paint_body.bind(lf, w), Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO))
	_draw_frozen_on(ci)


## The walker facing +x at leg frame lf (white silhouette when `w`, the hit flash).
static func paint_body(lf: int, w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	var ph := lf * TAU / LEG_FRAMES
	# Legs: far leg darker (behind), thigh, piston shin, knee joint, foot pad.
	for i in 3:
		var hip := Vector2(-5.0 + i * 5.0, -4.6)
		var step := sin(ph + i * 2.1)
		var knee := hip + Vector2(1.6 + step * 1.2, -1.6)
		var foot := Vector2(hip.x + step * 2.0 - 0.3, -0.5 - maxf(0.0, -step) * 1.5)
		var tone: Color = LEG[1] if i != 1 else LEG[0].lerp(LEG[1], 0.5)
		HdDraw.line_o(null, hip, knee, 1.4, c.call(tone), ink, 0.45)
		HdDraw.line_o(null, knee, foot, 1.0, c.call(tone), ink, 0.45)
		HdDraw.line(null, knee.lerp(foot, 0.15), knee.lerp(foot, 0.8), 0.35, c.call(LEG[2]))
		HdDraw.disc_o(null, knee, 0.85, c.call(LEG[2]), ink, 0.4)
		HdDraw.disc(null, knee + Vector2(-0.25, -0.25), 0.3, c.call(Color.WHITE))
		HdDraw.poly_o(null, HdDraw.rrect_points(Rect2(foot.x - 1.2, foot.y - 0.5, 2.4, 0.9), 0.3), c.call(LEG[0]), ink, 0.4)
	# Shell: ink silhouette, belly shadow, body, lit crown, highlight crescent.
	var dome := PackedVector2Array()
	for k in 13:
		var a := PI + k * PI / 12.0
		dome.append(Vector2(cos(a) * 9.0, -4.0 + sin(a) * 8.0))
	dome.append(Vector2(8.6, -3.0))
	dome.append(Vector2(-8.6, -3.0))
	HdDraw.poly_o(null, dome, c.call(SHELL[1]), ink, HdStyle.OUTLINE)
	var body := PackedVector2Array()
	for k in 13:
		var a := PI + k * PI / 12.0
		body.append(Vector2(cos(a) * 8.2, -4.6 + sin(a) * 7.0))
	HdDraw.poly(null, body, c.call(SHELL[2]))
	var crown := PackedVector2Array()
	for k in 9:
		var a := PI * 1.12 + k * PI * 0.55 / 8.0
		crown.append(Vector2(cos(a) * 7.0 - 0.6, -5.0 + sin(a) * 6.0))
	crown.append(Vector2(-1.0, -8.0))
	HdDraw.poly(null, crown, c.call(SHELL[3]))
	HdDraw.line(null, Vector2(-5.5, -9.4), Vector2(-2.0, -11.2), 0.55, c.call(SHELL[4]))
	# Panel seams (ink line with a lit lip on the side facing the light).
	for sx in [-3.2, 2.6]:
		var top := Vector2(sx, -4.0 - sqrt(maxf(0.0, 1.0 - sx * sx / 81.0)) * 8.0 + 0.4)
		HdDraw.line(null, top, Vector2(sx - 0.5, -4.4), HdStyle.DETAIL, c.call(SHELL[0]))
		HdDraw.line(null, top + Vector2(-0.3, 0.3), Vector2(sx - 0.8, -4.6), HdStyle.HAIR, c.call(SHELL[3]))
	# Vent grille on the back slope.
	for k in 3:
		var y := -8.6 + k * 1.2
		HdDraw.line(null, Vector2(-7.2 + k * 0.35, y), Vector2(-4.8 + k * 0.2, y - 0.5), 0.5, c.call(SHELL[0]))
	# Skirt band with rivets.
	HdDraw.rect(null, Rect2(-8.6, -4.6, 17.2, 1.6), c.call(SHELL[0]))
	HdDraw.rect(null, Rect2(-8.6, -4.6, 17.2, 0.4), c.call(SHELL[2]))
	for rx in [-6.5, -2.0, 2.5]:
		HdDraw.disc(null, Vector2(rx, -3.75), 0.4, c.call(SHELL[3]))
	# Sensor housing: inked block, lit top, dark visor slot holding the eye.
	var head := PackedVector2Array([Vector2(5.4, -3.4), Vector2(11.0, -3.4), Vector2(11.0, -8.4), Vector2(7.2, -9.6)])
	HdDraw.poly_o(null, head, c.call(LEG[0]), ink, 0.45)
	HdDraw.poly(null, PackedVector2Array([Vector2(6.2, -7.8), Vector2(7.3, -8.9), Vector2(10.4, -7.9),
			Vector2(10.4, -7.2)]), c.call(LEG[1]))
	HdDraw.poly(null, HdDraw.rrect_points(Rect2(7.4, -7.1, 3.4, 2.0), 0.5), c.call(ink))
	HdDraw.disc(null, Vector2(9.6, -6.1), 1.15, c.call(EYE[1]))
	HdDraw.disc(null, Vector2(9.9, -6.45), 0.45, c.call(EYE[2]))
	HdDraw.line(null, Vector2(6.0, -4.4), Vector2(10.4, -4.4), HdStyle.HAIR, c.call(LEG[2]))
