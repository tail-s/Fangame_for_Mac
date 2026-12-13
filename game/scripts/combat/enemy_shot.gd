extends Area2D
## Enemy projectile. The player's hurtbox detects it and calls hit().

const Layers = preload("res://scripts/core/layers.gd")
const PixelArt = preload("res://scripts/fx/pixel_art.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")
const SELF_PATH := "res://scripts/combat/enemy_shot.gd"

var velocity := Vector2.ZERO
var damage := 2
## A heavy shot throws the player (big charged shots, shrapnel of a blast); ordinary
## shots only make the player flinch, whatever their damage.
var heavy := false
var life := 3.0
var _hd := false
var _halo: Node2D
var _hd_age := 0.0


func _ready() -> void:
	add_to_group("enemy_shot")
	collision_layer = Layers.ENEMY_SHOT
	collision_mask = Layers.WORLD
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 3.0
	cs.shape = circle
	add_child(cs)
	body_entered.connect(func(_body: Node) -> void: hit())
	# HD pellet (only this script: subclasses keep their own drawing). z_index lifts it
	# out of the Actors group's pixel_shade (it carries its own look) and above the
	# player: enemy shots are first in the readability order.
	if get_script().resource_path == SELF_PATH:
		_hd = true
		z_index = 20
		_halo = HdDraw.glow_layer(self, _draw_halo, true)


func hit() -> void:
	if not is_queued_for_deletion():
		queue_free()


## Hit strength for player.gd (Hit values): 1 = HEAVY, 0 = LIGHT.
func hit_strength() -> int:
	return 1 if heavy else 0


func _physics_process(delta: float) -> void:
	position += velocity * delta
	life -= delta
	_hd_age += delta
	if life <= 0.0:
		queue_free()
	queue_redraw()


# Red energy pellet, 7 px plus its own 1 px outline (it lives in the enemy
# CanvasGroup and is drawn pre-shaded, so pixel_shade leaves it as drawn).
# The hot core pulses between white and pink.
const TONES := [Color("8e1d31"), Color("e34f5b"), Color("ff9c9c"), Color("fff0ee")]
const OUTLINE := Color("0d1429")


func _draw() -> void:
	if _hd:
		_draw_hd()
		return
	var pulse := int(life * 16.0) % 2
	var tex := PixelArt.cached("enemy_shot%d" % pulse, func() -> Image:
		var img := PixelArt.blank(9, 9)
		var tones: Array = TONES.duplicate()
		if pulse == 1:
			tones[3] = tones[2]
		PixelArt.glow_ellipse(img, Vector2(4.5, 4.5), Vector2(3.6, 3.6), tones)
		return PixelArt.outline(img, OUTLINE))
	draw_texture(tex, Vector2(-4, -4), Color(1, 1, 1, PixelArt.PRESHADED))


# --- HD enemy pellet (HD WORLD exemplar) ------------------------------------------------------
# How an ENEMY shot differs from the player's (HD_WORLD.md §2.6): the ENEMY ramp
# (magenta-red), a spiky turning silhouette (a four-point star, never the player's
# smooth hex prism), and a DEEP RIM of ENEMY[0] where player energy has only haze; still
# no ink (it is energy). Short ribbon trail against the flight direction, magenta halo.
const HD_LOOP := 8


func _draw_hd() -> void:
	if _halo != null:
		_halo.queue_redraw()
	var f := int(_hd_age * HdStyle.FX_FPS) % HD_LOOP
	var ang := velocity.angle() if velocity.length_squared() > 0.01 else 0.0
	HdDraw.cached(self, ["eshot", f], paint_pellet.bind(f), Transform2D(ang, Vector2.ZERO))


## Every [key, painter] pair (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := [[["eshot_trail"], paint_trail]]
	for f in HD_LOOP:
		out.append([["eshot", f], paint_pellet.bind(f)])
	return out


## Frame f of the pellet, flying toward +x.
static func paint_pellet(f: int) -> void:
	var e: Array = HdStyle.ENEMY
	var spin := f * (PI * 0.5) / HD_LOOP
	var star := PackedVector2Array()
	for i in 8:
		star.append(Vector2.from_angle(spin + i * PI * 0.25) * (4.4 if i % 2 == 0 else 2.2))
	HdDraw.disc(null, Vector2.ZERO, 3.4, Color(e[0], 0.9), 0.8)
	HdDraw.poly(null, star, e[0])
	HdDraw.disc(null, Vector2.ZERO, 2.7, e[1])
	HdDraw.disc(null, Vector2(-0.35, -0.35), 1.75, e[2], 0.5)
	HdDraw.disc(null, Vector2(-0.4, -0.4), 0.95, e[3], 0.4)


func _draw_halo(ci: CanvasItem) -> void:
	var tier: Array = HdStyle.ENERGY_TIER[0]
	HdDraw.glow(ci, Vector2.ZERO, tier[1] * 1.2, HdStyle.ENEMY[1], HdStyle.GLOW_SHOT)
	# Ribbon trail on the additive layer (rule E1), against the flight direction.
	var ang := velocity.angle() if velocity.length_squared() > 0.01 else 0.0
	HdDraw.cached(ci, ["eshot_trail"], paint_trail, Transform2D(ang, Vector2.ZERO))


static func paint_trail() -> void:
	var e: Array = HdStyle.ENEMY
	HdDraw.trail(null, PackedVector2Array([Vector2(-11, 0), Vector2(-6, 0), Vector2(-3, 0), Vector2(0, 0)]),
			3.6, Color(e[1], 0.9))
	HdDraw.trail(null, PackedVector2Array([Vector2(-7, 0), Vector2(-3, 0), Vector2(0, 0)]), 1.2, Color(e[2], 0.8))
