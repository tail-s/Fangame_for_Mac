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
# Detail budget (HD_WORLD.md §2.7, grunt): a faceted armour carapace in three tones with
# two panel seams, a riveted skirt band, a vent grille and a lit edge; a sensor housing
# with a visor and the red eye; three legs, each an inked thigh plate coming out from
# under the skirt, an inked knee joint, a piston shin (sleeve + rod with a highlight)
# and a foot pad standing on the ground line (y = 0) whenever the foot is planted.
# One cached mesh per leg frame and hit flash, mirrored by facing (HdDraw.cached).
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
var _art: Node2D
const SHELL := [Color("2e1d5c"), Color("4b2f8f"), Color("6d4cc0"), Color("a58cf0"), Color("e2d8ff")]
const LEG := [Color("27314f"), Color("4a5a86"), Color("8da0c8"), Color("c8d6ee")]
const EYE := [Color("8e1430"), Color("ff3b4f"), Color("ffd0d6")]
## Leg animation frames per stride (the stride is 12 rad/s: about 0.52 s).
const LEG_FRAMES := 12
## Underside of the carapace (the skirt band's lower edge), units above the feet.
const SKIRT_Y := -5.6


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var lf := int(fposmod(_t * 12.0, TAU) / TAU * LEG_FRAMES) % LEG_FRAMES
	if not w:
		HdDraw.glow(ci, Vector2(9.7 * dir, -8.2), 4.0, EYE[1], HdStyle.GLOW_AMBIENT + 0.1)
	HdDraw.cached(ci, ["walker", lf, w], paint_body.bind(lf, w), Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO))
	_draw_frozen_on(ci)


## Every [key, painter] pair (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := []
	for lf in LEG_FRAMES:
		for w in [false, true]:
			out.append([["walker", lf, w], paint_body.bind(lf, w)])
	return out


## One leg: hip under the skirt -> knee -> foot on the ground. `side` -1 back, 1 front,
## 0 the far middle leg (darker, drawn first). `step` -1..1 is the stride phase.
static func _leg(side: float, step: float, far: bool, c: Callable) -> void:
	var ink := HdStyle.INK
	var lift := maxf(0.0, -step) * 1.5
	var hip := Vector2(side * 4.2 + (0.6 if far else 0.0), SKIRT_Y - 0.6)
	var foot := Vector2(side * 7.6 + step * 1.6 + (1.0 if far else 0.0), -lift)
	var knee := Vector2(side * 7.0 + step * 0.7 + (1.2 if far else 0.0) + (0.0 if side != 0.0 else 2.0), -3.6 - lift * 0.5)
	var t0: Color = LEG[0].darkened(0.25) if far else LEG[0]
	var t1: Color = LEG[0].lerp(LEG[1], 0.45) if far else LEG[1]
	var t2: Color = LEG[1].lerp(LEG[2], 0.4) if far else LEG[2]
	# Thigh: a tapered armour plate, inked, with a lit upper edge.
	var d := (knee - hip).normalized()
	var n := Vector2(-d.y, d.x)
	var thigh := PackedVector2Array([hip + n * 1.3, knee + n * 0.85, knee - n * 0.85, hip - n * 1.3])
	HdDraw.poly_o(null, thigh, c.call(t1), ink, 0.45)
	HdDraw.line(null, hip + n * 0.85 + d * 0.4, knee + n * 0.45 - d * 0.5, HdStyle.DETAIL, c.call(t2))
	# Shin: sleeve from the knee, then the piston rod down to the foot (highlight line).
	var ds := (foot - knee)
	var mid := knee + ds * 0.5
	HdDraw.line_o(null, mid, foot + Vector2(0, -0.6), 0.7, c.call(t2.lerp(LEG[3], 0.3)), ink, 0.35)
	HdDraw.line_o(null, knee, mid, 1.5, c.call(t1), ink, 0.45)
	HdDraw.line(null, knee + ds * 0.08 + Vector2(-0.35, 0), mid + Vector2(-0.35, 0), HdStyle.HAIR * 1.5, c.call(t2))
	HdDraw.line(null, mid + Vector2(-0.15, 0.2), foot + Vector2(-0.15, -0.8), HdStyle.HAIR, c.call(LEG[3]))
	# Knee joint: inked disc, lit cap, pin.
	HdDraw.disc_o(null, knee, 1.0, c.call(t2), ink, 0.4)
	HdDraw.disc(null, knee + Vector2(0.2, 0.2), 0.45, c.call(t0))
	HdDraw.disc(null, knee + Vector2(-0.3, -0.3), 0.28, c.call(LEG[3]))
	# Foot pad: inked wedge whose sole is the ground line when planted.
	var pad := PackedVector2Array([foot + Vector2(-1.5, 0), foot + Vector2(1.7, 0), foot + Vector2(1.1, -1.1),
			foot + Vector2(-1.1, -1.1)])
	HdDraw.poly_o(null, pad, c.call(t0), ink, 0.4)
	HdDraw.line(null, foot + Vector2(-0.9, -0.95), foot + Vector2(0.9, -0.95), HdStyle.HAIR, c.call(t2))


## The walker facing +x at leg frame lf (white silhouette when `w`, the hit flash).
static func paint_body(lf: int, w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	var ph := lf * TAU / LEG_FRAMES
	# Far middle leg first, then back and front legs (all under the skirt).
	_leg(0.0, sin(ph + 2.1), true, c)
	_leg(-1.0, sin(ph), false, c)
	_leg(1.0, sin(ph + 4.2), false, c)
	# Carapace: faceted armour shell, inked; body tone, a lit upper-left facet, crown
	# highlight line.
	var y0 := SKIRT_Y - 1.0
	var shell := PackedVector2Array([Vector2(-9.0, y0), Vector2(-8.6, y0 - 3.0), Vector2(-6.0, y0 - 5.6),
			Vector2(2.0, y0 - 6.2), Vector2(6.2, y0 - 4.6), Vector2(8.6, y0 - 1.6), Vector2(8.6, y0)])
	HdDraw.poly_o(null, shell, c.call(SHELL[1]), ink, HdStyle.OUTLINE)
	HdDraw.poly(null, PackedVector2Array([Vector2(-8.1, y0 - 0.4), Vector2(-7.8, y0 - 2.8), Vector2(-5.6, y0 - 5.0),
			Vector2(1.8, y0 - 5.6), Vector2(5.7, y0 - 4.2), Vector2(7.9, y0 - 1.4), Vector2(7.9, y0 - 0.4)]), c.call(SHELL[2]))
	HdDraw.poly(null, PackedVector2Array([Vector2(-7.8, y0 - 2.8), Vector2(-5.6, y0 - 5.0), Vector2(1.8, y0 - 5.6),
			Vector2(0.6, y0 - 3.6), Vector2(-5.0, y0 - 3.1)]), c.call(SHELL[3]))
	HdDraw.line(null, Vector2(-5.4, y0 - 4.75), Vector2(1.4, y0 - 5.3), HdStyle.DETAIL, c.call(SHELL[4]))
	HdDraw.line(null, Vector2(-7.5, y0 - 2.7), Vector2(-5.4, y0 - 4.75), HdStyle.DETAIL, c.call(SHELL[4]))
	# Panel seams (ink line with a lit lip on the side facing the light).
	for seam in [[Vector2(-2.6, y0 - 5.5), Vector2(-3.2, y0 - 0.4)], [Vector2(3.6, y0 - 5.4), Vector2(3.0, y0 - 0.4)]]:
		HdDraw.line(null, seam[0], seam[1], HdStyle.DETAIL, c.call(SHELL[0]))
		HdDraw.line(null, seam[0] + Vector2(-0.3, 0.1), seam[1] + Vector2(-0.3, 0), HdStyle.HAIR, c.call(SHELL[3]))
	# Vent grille on the back slope.
	for k in 3:
		var y := y0 - 3.6 + k * 1.0
		HdDraw.line(null, Vector2(-7.0 + k * 0.3, y), Vector2(-4.6 + k * 0.2, y - 0.3), 0.45, c.call(SHELL[0]))
	# Skirt band with rivets.
	HdDraw.rect(null, Rect2(-9.0, y0, 17.6, 1.4), c.call(SHELL[0]))
	HdDraw.rect(null, Rect2(-9.0, y0, 17.6, 0.35), c.call(SHELL[2]))
	HdDraw.rect(null, Rect2(-9.0, y0 + 1.4, 17.6, HdStyle.DETAIL), c.call(ink))
	for rx in [-6.5, -2.0, 2.5]:
		HdDraw.disc(null, Vector2(rx, y0 + 0.8), 0.38, c.call(SHELL[3]))
	# Sensor housing: inked block, lit top, dark visor slot holding the eye.
	var hy := y0 + 0.9
	var head := PackedVector2Array([Vector2(5.4, hy), Vector2(11.0, hy), Vector2(11.0, hy - 4.8), Vector2(7.2, hy - 6.0)])
	HdDraw.poly_o(null, head, c.call(LEG[0]), ink, 0.45)
	HdDraw.poly(null, PackedVector2Array([Vector2(6.2, hy - 4.3), Vector2(7.3, hy - 5.3), Vector2(10.4, hy - 4.3),
			Vector2(10.4, hy - 3.7)]), c.call(LEG[1]))
	HdDraw.poly(null, HdDraw.rrect_points(Rect2(7.4, hy - 3.5, 3.4, 2.0), 0.5), c.call(ink))
	HdDraw.disc(null, Vector2(9.7, hy - 2.5), 1.1, c.call(EYE[1]))
	HdDraw.disc(null, Vector2(10.0, hy - 2.85), 0.42, c.call(EYE[2]))
	HdDraw.line(null, Vector2(6.0, hy - 0.8), Vector2(10.4, hy - 0.8), HdStyle.HAIR, c.call(LEG[2]))
