extends Area2D
## Small capsule dropped by enemies: "hp" heals 3, "energy" refills 6 weapon energy.

const Autoloads = preload("res://scripts/core/autoloads.gd")

const Layers = preload("res://scripts/core/layers.gd")
const PixelArt = preload("res://scripts/fx/pixel_art.gd")

var kind := "hp"
var life := 7.0
var _t := 0.0
var _vy := -80.0
var _landed := false


func _ready() -> void:
	collision_layer = Layers.TRIGGER
	collision_mask = Layers.PLAYER
	monitorable = false
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(10, 10)
	cs.shape = rect
	cs.position = Vector2(0, -5)
	add_child(cs)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_t += delta
	if _t >= life:
		queue_free()
		return
	if not _landed:
		_vy = minf(_vy + 600.0 * delta, 240.0)
		var step := Vector2(0, _vy * delta)
		var query := PhysicsRayQueryParameters2D.create(global_position, global_position + step + Vector2(0, 1), Layers.WORLD)
		var hit := get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or _vy < 0.0:
			global_position += step
		else:
			global_position = hit.position
			_landed = true
	queue_redraw()


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player") or is_queued_for_deletion():
		return
	if kind == "hp":
		body.heal(3)
	else:
		body.add_weapon_energy(6.0)
	Autoloads.sfx("pickup")
	queue_free()


# Drops spawn inside the enemy CanvasGroup, so they are drawn pre-shaded with their
# own outline. HP: teal pill with a white cross. Energy: amber cell with a bolt.
const PAL := {
	"o": Color("0d1429"), "w": Color("ffffff"), "s": Color("c9dbe6"), "m": Color("7d9bb3"),
	"t": Color("7cf3ec"), "T": Color("00b8be"), "D": Color("00737e"),
	"y": Color("ffe5a3"), "Y": Color("f0b84a"), "A": Color("a8651c"),
}
const HP_ROWS := [
	"..oooooo..",
	".ottTTTTo.",
	"ottTTwTTDo",
	"otTTwwwTDo",
	"oTTTTwTTDo",
	"oTTTTTTDDo",
	".oDDDDDDo.",
	"..oooooo..",
]
const ENERGY_ROWS := [
	"...oooo...",
	"..osmmmo..",
	".oyyyYYAo.",
	".oyYYYwAo.",
	".oyYYwwAo.",
	".oywwwwAo.",
	".oYwwYYAo.",
	".oYwYYAAo.",
	"..oAAAAo..",
	"...oooo...",
]


const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")


## HD WORLD drawing: HP = teal glass pill with a white cross, energy = amber cell with a
## bolt. Inked, drawn outside the Actors group (HdDraw.actor_art), a soft halo and a glint.
var _art: Node2D


func _draw() -> void:
	if _art == null:
		_art = HdDraw.actor_art(self, _paint)
	HdDraw.redraw_art(self, _art)


## Animation frames of the cached body (one 1 s loop at HdStyle.FX_FPS).
const LOOP := 30


func _paint(ci: CanvasItem) -> void:
	if life - _t < 2.0 and int(_t * 12.0) % 2 == 0:
		return
	var hp := kind == "hp"
	var ramp: Array = HdStyle.HEAL if hp else HdStyle.ENERGY
	var f := int(_t * HdStyle.FX_FPS) % LOOP
	var pulse := 0.5 + 0.5 * sin(f * TAU / LOOP)
	var c := Vector2(0, -4.5) if hp else Vector2(0, -5.5)
	HdDraw.glow(ci, c, 7.0 + pulse, ramp[1], HdStyle.GLOW_ACTIVE * (0.75 + 0.25 * pulse))
	HdDraw.cached(ci, ["drop", hp, f], paint_body.bind(hp, f))


## Every [key, painter] pair (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := []
	for hp in [true, false]:
		for f in LOOP:
			out.append([["drop", hp, f], paint_body.bind(hp, f)])
	return out


## HP = teal glass pill with a white cross, energy = amber cell with a bolt: SOLID
## pickups, so inked (HD_WORLD.md §2.6: shots are not, pickups are), plus a travelling
## glint on a third of the loop.
static func paint_body(hp: bool, f: int) -> void:
	var ink := HdStyle.INK
	var ramp: Array = HdStyle.HEAL if hp else HdStyle.ENERGY
	var c := Vector2(0, -4.5) if hp else Vector2(0, -5.5)
	if hp:
		var body := Rect2(-5.0, -8.2, 10.0, 7.6)
		HdDraw.poly_o(null, HdDraw.rrect_points(body, 3.2), ramp[0], ink, HdStyle.OUTLINE)
		HdDraw.poly(null, HdDraw.rrect_points(Rect2(-4.6, -8.0, 9.2, 6.2), 2.9), ramp[1])
		HdDraw.poly(null, HdDraw.rrect_points(Rect2(-3.8, -7.6, 5.0, 2.0), 1.0), ramp[2])
		for off in [Vector2(0.35, 0.35), Vector2.ZERO]:
			var col: Color = ramp[0].darkened(0.3) if off != Vector2.ZERO else ramp[3]
			HdDraw.rect(null, Rect2(c + off + Vector2(-0.8, -2.6), Vector2(1.6, 5.2)), col)
			HdDraw.rect(null, Rect2(c + off + Vector2(-2.6, -0.8), Vector2(5.2, 1.6)), col)
	else:
		var cap := Rect2(-2.6, -11.2, 5.2, 2.0)
		HdDraw.poly_o(null, HdDraw.rrect_points(cap, 0.6), HdStyle.STEEL[3], ink, 0.4)
		var body := Rect2(-4.2, -9.6, 8.4, 9.0)
		HdDraw.poly_o(null, HdDraw.rrect_points(body, 1.6), ramp[0], ink, HdStyle.OUTLINE)
		HdDraw.poly(null, HdDraw.rrect_points(Rect2(-3.8, -9.2, 7.0, 8.0), 1.3), ramp[1])
		HdDraw.poly(null, HdDraw.rrect_points(Rect2(-3.4, -8.8, 1.6, 7.0), 0.7), ramp[2])
		HdDraw.poly(null, PackedVector2Array([c + Vector2(0.9, -4.0), c + Vector2(-2.0, 0.6), c + Vector2(-0.1, 0.6),
				c + Vector2(-0.9, 4.0), c + Vector2(2.0, -0.8), c + Vector2(0.1, -0.8)]), ramp[3])
	if f < LOOP / 3:
		var g := float(f) / (LOOP / 3)
		HdDraw.star(null, c + Vector2(-3.0 + g * 6.0, -2.4), 1.8, 0.35, Color.WHITE)
