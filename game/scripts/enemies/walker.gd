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
# with a visor and the red eye; four legs (two near, two far a tone darker) on an inked
# belly housing, each an inked thigh plate from a hip disc, an inked knee joint, a
# piston shin (sleeve + rod with a highlight) and a foot pad standing on the ground line
# (y = 0) whenever the foot is planted.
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
const SKIRT_Y := -6.2


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


func _paint(ci: CanvasItem) -> void:
	var w := flash > 0.0
	var lf := int(fposmod(_t * 12.0, TAU) / TAU * LEG_FRAMES) % LEG_FRAMES
	if not w:
		HdDraw.glow(ci, Vector2(9.7 * dir, -8.8), 4.0, EYE[1], HdStyle.GLOW_AMBIENT + 0.1)
	HdDraw.cached(ci, ["walker", lf, w], paint_body.bind(lf, w), Transform2D(0.0, Vector2(dir, 1), 0.0, Vector2.ZERO))
	_draw_frozen_on(ci)


## Every [key, painter] pair (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := []
	for lf in LEG_FRAMES:
		for w in [false, true]:
			out.append([["walker", lf, w], paint_body.bind(lf, w)])
	return out


## One leg: hip on the belly -> knee out and down -> foot pad on the ground line.
## `side` -1 back, 1 front; `far` = the leg pair on the far side (a tone darker, offset
## back, drawn before the body). `step` -1..1 is the stride phase (a raised foot lifts 1.5 units).
## Parts (HD_WORLD.md §2.7): inked thigh plate with a lit top edge and a shadowed
## underside, inked knee joint (disc, lit cap, pin), piston shin (inked sleeve + rod
## with a highlight line), inked foot pad whose sole is y = 0 when planted.
static func _leg(side: float, step: float, far: bool, c: Callable) -> void:
	var ink := HdStyle.INK
	var lift := maxf(0.0, -step) * 1.5
	var sh := 0.6 if far else 0.0
	var hip := Vector2(side * 4.4 + sh, SKIRT_Y + 0.5)
	var knee := Vector2(side * 8.4 + step * 0.6 + sh, -3.9 - lift * 0.4)
	var foot := Vector2(side * 9.2 + step * 1.8 + sh, -lift)
	var dk := 0.3 if far else 0.0
	var t0: Color = LEG[0].darkened(dk)
	var t1: Color = LEG[1].lerp(LEG[2], 0.35).darkened(dk)
	var t2: Color = LEG[2].darkened(dk)
	var t3: Color = LEG[3].darkened(dk)
	# Thigh: a tapered armour plate, inked; lit upper edge, shadowed underside.
	var d := (knee - hip).normalized()
	var n := Vector2(-d.y, d.x) * signf(side if side != 0.0 else 1.0)
	var thigh := PackedVector2Array([hip - n * 1.35, knee - n * 1.0, knee + n * 1.0, hip + n * 1.35])
	HdDraw.poly_o(null, thigh, c.call(t1), ink, 0.45)
	HdDraw.poly(null, PackedVector2Array([hip + n * 0.35, knee + n * 0.2, knee + n * 1.0, hip + n * 1.35]), c.call(t0.lerp(t1, 0.4)))
	HdDraw.line(null, hip - n * 0.85 + d * 0.5, knee - n * 0.55 - d * 0.6, HdStyle.DETAIL, c.call(t3))
	# Shin: inked sleeve below the knee, then the piston rod to the foot.
	var ds := foot + Vector2(0, -1.0) - knee
	var mid := knee + ds * 0.55
	HdDraw.line_o(null, mid - ds.normalized() * 0.4, foot + Vector2(0, -0.9), 0.85, c.call(t2), ink, 0.35)
	HdDraw.line(null, mid + Vector2(-0.18, 0.1), foot + Vector2(-0.18, -1.0), HdStyle.HAIR * 1.4, c.call(t3))
	HdDraw.line_o(null, knee, mid, 1.9, c.call(t1), ink, 0.45)
	HdDraw.line(null, knee + ds * 0.12 + Vector2(-0.5, 0), mid + Vector2(-0.5, 0), HdStyle.HAIR * 1.6, c.call(t2))
	HdDraw.rect(null, Rect2(mid.x - 1.15, mid.y - 0.35, 2.3, 0.5), c.call(ink))
	# Knee joint: inked disc, lit cap upper left, dark pin.
	HdDraw.disc_o(null, knee, 1.25, c.call(t2), ink, 0.45)
	HdDraw.disc(null, knee + Vector2(-0.3, -0.35), 0.6, c.call(t3))
	HdDraw.disc(null, knee + Vector2(0.15, 0.15), 0.38, c.call(t0))
	# Foot pad: inked wedge, sole on the ground line when planted, lit top edge.
	var pad := PackedVector2Array([foot + Vector2(-1.9, 0), foot + Vector2(2.1, 0), foot + Vector2(1.4, -1.3),
			foot + Vector2(-1.3, -1.3)])
	HdDraw.poly_o(null, pad, c.call(t1), ink, 0.45)
	HdDraw.line(null, foot + Vector2(-1.1, -1.12), foot + Vector2(1.2, -1.12), HdStyle.DETAIL, c.call(t3))
	HdDraw.rect(null, Rect2(foot.x - 1.9, foot.y - 0.35, 4.0, 0.35), c.call(t0))


## The walker facing +x at leg frame lf (white silhouette when `w`, the hit flash).
static func paint_body(lf: int, w: bool) -> void:
	var ink := HdStyle.INK
	var c := func(col: Color) -> Color: return Color.WHITE if w else col
	var ph := lf * TAU / LEG_FRAMES
	# Far legs first (a tone darker, offset back), then the belly housing the hips sit
	# on; the near legs go over the belly, under the carapace's skirt.
	_leg(-1.0, sin(ph + PI), true, c)
	_leg(1.0, sin(ph + 4.2 + PI), true, c)
	var belly := HdDraw.rrect_points(Rect2(-6.6, SKIRT_Y - 0.4, 13.0, 2.3), 0.8)
	HdDraw.poly_o(null, belly, c.call(LEG[0].lerp(LEG[1], 0.4)), ink, 0.45)
	HdDraw.line(null, Vector2(-5.8, SKIRT_Y + 1.4), Vector2(5.8, SKIRT_Y + 1.4), HdStyle.HAIR, c.call(LEG[1]))
	_leg(-1.0, sin(ph), false, c)
	_leg(1.0, sin(ph + 4.2), false, c)
	for hx in [-4.4, 4.4]:
		HdDraw.disc_o(null, Vector2(hx, SKIRT_Y + 0.5), 1.05, c.call(LEG[2]), ink, 0.4)
		HdDraw.disc(null, Vector2(hx - 0.25, SKIRT_Y + 0.25), 0.4, c.call(LEG[3]))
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
