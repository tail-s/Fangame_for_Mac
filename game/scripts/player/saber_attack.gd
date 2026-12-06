extends RefCounted
## SABLE's saber (original character in the GDD's saber role, §6).
## Ground 3-hit combo, air slash, dash lunge, wall slash, crouch slash, and a parry
## (special) that turns a blocked hit into a counter slash. Slashes also cut enemy shots.
## Styles (weapon prev / next):
##   0 섬광류 flash   — fast swings, two air slashes per jump
##   1 파쇄류 crush   — slow heavy swings, the 3rd hit breaks cracked walls
##   2 반격류 counter — long parry window, strong counter

const Autoloads = preload("res://scripts/core/autoloads.gd")

const Layers = preload("res://scripts/core/layers.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const ArmorFx = preload("res://scripts/fx/armor_fx.gd")

enum Swing { NONE, COMBO1, COMBO2, COMBO3, AIR, DASH, WALL, COUNTER }

## Styles 0-2 are SABLE's; 3 is IX's Brave armor beam saber (ix_mode).
const STYLE_NAMES := ["섬광류", "파쇄류", "반격류", "브레이브"]
const STYLE_SPEED := [0.8, 1.25, 1.0, 0.85]
const COMBO_DAMAGE := [[1, 1, 2], [2, 2, 3], [1, 1, 2], [2, 2, 3]]
const PARRY_WINDOW := [0.18, 0.18, 0.35, 0.0]
const BASE_LEN := {
	Swing.COMBO1: 0.22, Swing.COMBO2: 0.22, Swing.COMBO3: 0.32, Swing.AIR: 0.28,
	Swing.DASH: 0.26, Swing.WALL: 0.24, Swing.COUNTER: 0.3,
}
## [hitbox size, offset in facing-right space]: the slash crescents
## (sprite_visual.gd SLASH) are drawn at the scale of the big X5/X6-era saber trails —
## an arc about as tall as the swordsman, from over the head round to the ground in
## front — and the boxes cover them, down to the floor so small enemies are hit.
const BOX := {
	Swing.COMBO1: [Vector2(58, 62), Vector2(26, -31)],
	Swing.COMBO2: [Vector2(56, 58), Vector2(25, -29)],
	Swing.COMBO3: [Vector2(66, 74), Vector2(29, -37)],
	Swing.AIR: [Vector2(92, 92), Vector2(0, -28)],
	Swing.DASH: [Vector2(70, 32), Vector2(38, -17)],
	Swing.WALL: [Vector2(54, 54), Vector2(24, -28)],
	Swing.COUNTER: [Vector2(74, 68), Vector2(27, -34)],
}
## Crouch slash (attack while crouching): a low thrust along the floor, 2 px to 66 px
## ahead and from the floor up to 22 px, so it sweeps crawlers and passes under
## anything hovering. It is drawn with the dash thrust (the swing reports as
## Swing.DASH with `low` set), one hit of the style's first combo damage.
const LOW_BOX := [Vector2(64, 22), Vector2(34, -11)]
const LOW_LEN := 0.24
## Forward step during the first part of a ground slash (px/s), so combos drive in.
const LUNGE := {Swing.COMBO1: 70.0, Swing.COMBO2: 60.0, Swing.COMBO3: 130.0, Swing.COUNTER: 90.0}

var p
var style := 0
## IX's Brave armor: fixed Brave style, no parry (V is the armor special), no style cycling.
var ix_mode := false:
	set(v):
		ix_mode = v
		if v:
			style = 3
var swing := Swing.NONE
## The current Swing.DASH is the crouch slash (low hitbox, the swordsman stays down).
var low := false
var swing_t := 0.0
var swing_len := 0.0
var parry_t := 0.0
var queued := false
var air_used := 0
var hitbox: Area2D

var _box: RectangleShape2D
var _parry_cd := 0.0
var _hits := {}


func _init(player) -> void:
	p = player
	hitbox = Area2D.new()
	hitbox.collision_layer = Layers.PLAYER_SHOT
	hitbox.collision_mask = Layers.ENEMY | Layers.ENEMY_SHOT | Layers.WORLD
	var cs := CollisionShape2D.new()
	_box = RectangleShape2D.new()
	_box.size = Vector2(2, 2)
	cs.shape = _box
	hitbox.add_child(cs)
	p.add_child(hitbox)


func status_text() -> String:
	return "BRAVE SABER" if ix_mode else "SABER · %s" % STYLE_NAMES[style]


func cycle(step: int) -> void:
	if ix_mode:
		return
	style = (style + step + 3) % 3
	p.notice.emit("검술: %s" % STYLE_NAMES[style])


func locks_movement() -> bool:
	return (swing in [Swing.COMBO1, Swing.COMBO2, Swing.COMBO3, Swing.COUNTER] or holds_crouch()) \
			and p.is_on_floor()


## True during a crouch slash: the player stays crouched until it ends, even if Down
## is released.
func holds_crouch() -> bool:
	return low and swing == Swing.DASH


## Forward speed of the swordsman during a ground slash (player.gd applies facing);
## none once an enemy is right in front, so the step never walks into it.
func lunge() -> float:
	if not LUNGE.has(swing) or swing_len <= 0.0:
		return 0.0
	var k := swing_t / swing_len
	if k >= 0.4:
		return 0.0
	var f: int = p.visual_facing()
	for e in p.get_tree().get_nodes_in_group("enemy"):
		if not (e is Node2D):
			continue
		var d: Vector2 = (e as Node2D).global_position - p.global_position
		if d.x * f > -4.0 and absf(d.x) < 30.0 and absf(d.y) < 40.0:
			return 0.0
	return LUNGE[swing] * (1.0 - k / 0.4)


func deactivate() -> void:
	swing = Swing.NONE
	low = false
	parry_t = 0.0
	queued = false


func on_copy_kill(_kind) -> void:
	pass


## Called by the player when a hit is about to land. Returns true if parried.
func try_parry() -> bool:
	if ix_mode or parry_t <= 0.0:
		return false
	parry_t = 0.0
	_start(Swing.COUNTER)
	p.invuln_timer = maxf(p.invuln_timer, 0.4)
	Autoloads.sfx("parry")
	p.notice.emit("PARRY!")
	return true


func update(delta: float) -> void:
	parry_t = maxf(parry_t - delta, 0.0)
	_parry_cd = maxf(_parry_cd - delta, 0.0)
	if p.is_on_floor() or p.is_wall_sliding():
		air_used = 0
	if not ix_mode and p.special_pressed and _parry_cd <= 0.0 and swing == Swing.NONE:
		parry_t = PARRY_WINDOW[style]
		_parry_cd = 0.5
	if swing != Swing.NONE:
		swing_t += delta
		var k := swing_t / swing_len
		if k >= 0.2 and k <= 0.75:
			_apply_hits()
		if p.shoot_pressed and swing in [Swing.COMBO1, Swing.COMBO2]:
			queued = true
		if swing_t >= swing_len:
			var next := Swing.NONE
			if queued and swing in [Swing.COMBO1, Swing.COMBO2] and p.is_on_floor():
				next = swing + 1
			swing = Swing.NONE
			low = false
			if next != Swing.NONE:
				_start(next)
	elif p.shoot_pressed:
		if p.is_wall_sliding():
			_start(Swing.WALL)
		elif not p.is_on_floor():
			if air_used < (2 if style == 0 else 1):
				_start(Swing.AIR)
		elif p.is_dashing():
			_start(Swing.DASH)
		elif p.crouching:
			_start(Swing.DASH, true)
		else:
			_start(Swing.COMBO1)


func damage() -> int:
	if low:
		return COMBO_DAMAGE[style][0]
	match swing:
		Swing.COMBO1, Swing.COMBO2, Swing.COMBO3:
			return COMBO_DAMAGE[style][swing - 1]
		Swing.AIR:
			return 1 if style == 0 else 2
		Swing.COUNTER:
			return 4 if style == 2 else 3
	return 2


## Starts swing `s`; `crouched` makes a Swing.DASH the crouch slash.
func _start(s: int, crouched := false) -> void:
	Autoloads.sfx("saber_heavy" if s in [Swing.COMBO3, Swing.COUNTER, Swing.DASH] and not crouched else "saber")
	swing = s
	low = crouched
	swing_t = 0.0
	queued = false
	_hits.clear()
	if s == Swing.AIR:
		air_used += 1
	swing_len = (LOW_LEN if low else BASE_LEN[s]) * STYLE_SPEED[style]
	var box: Array = LOW_BOX if low else BOX[s]
	_box.size = box[0]
	var f: int = p.visual_facing()
	hitbox.position = Vector2(box[1].x * f, box[1].y)
	p.shoot_pose_timer = swing_len


func _apply_hits() -> void:
	for b in hitbox.get_overlapping_bodies():
		if _hits.has(b):
			continue
		if b.is_in_group("enemy"):
			_hits[b] = true
			b.take_damage(damage(), "saber")
			p.register_hit()
			if swing in [Swing.COMBO3, Swing.COUNTER, Swing.AIR]:
				p.get_tree().call_group("shaker", "shake", 1.5, 0.12)
			_spark(ArmorFx.saber(style)[1], 7.0)
			if style == 1:
				_spark(ArmorFx.saber(style)[2], 5.0, Vector2(0, -6))
		elif b.is_in_group("breakable") and style == 1 and swing == Swing.COMBO3 and _in_sight(b):
			_hits[b] = true
			b.break_wall()
	for a in hitbox.get_overlapping_areas():
		if a.is_in_group("enemy_shot"):
			var fresh: bool = not a.is_queued_for_deletion()
			a.hit()
			if fresh:
				_spark(Color.WHITE, 5.0, a.global_position - hitbox.global_position)


## F4: the crush breaks a cracked wall only with a clear line from the swordsman's
## chest to some part of it: a slash box reaches through solids, a crush must not.
func _in_sight(wall: Node2D) -> bool:
	var rect: Rect2 = wall.get("rect") if wall.get("rect") != null else Rect2()
	if rect.size == Vector2.ZERO:
		return true
	rect = wall.get_global_transform() * rect
	var from: Vector2 = p.global_position + Vector2(0, -13)
	var space: PhysicsDirectSpaceState2D = p.get_world_2d().direct_space_state
	var inner := rect.grow(-1.0)
	var near := from.clamp(inner.position, inner.end)
	# The nearest point, and the wall's centre line at chest height and at its ends.
	var aims := [near, Vector2(near.x, clampf(from.y, inner.position.y, inner.end.y)),
			Vector2(near.x, inner.position.y), Vector2(near.x, inner.end.y)]
	for to in aims:
		var q := PhysicsRayQueryParameters2D.create(from, to, Layers.WORLD, [wall.get_rid()])
		if space.intersect_ray(q).is_empty():
			return true
	return false


## Hit spark in the sword style's colour at the slash (visual only).
func _spark(tint: Color, size: float, offset := Vector2.ZERO) -> void:
	var host: Node = p.get_parent()
	if host == null:
		return
	var fx := Explosion.new()
	fx.size = size
	fx.duration = 0.18
	fx.tint = tint
	host.add_child(fx)
	fx.global_position = hitbox.global_position + offset
