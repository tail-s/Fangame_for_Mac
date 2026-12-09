extends RefCounted
## ECHO's kit (original character in the GDD's copy-gunner role, §6).
## Hold shoot: rapid fire in 8 directions (up / down aims); aiming level the two
## pistols take turns (`hand`), aiming up or diagonally both hands hold the near one
## (sprite_visual.gd poses the far arm to match). Special: fire a copy
## round; an enemy destroyed by it leaves copy data, and the next special press
## turns ECHO into that form for a while:
##   mini   (from walkers) — small body that fits 1-tile gaps, no shooting
##   turret (from turrets) — 3-way rapid fire

const Autoloads = preload("res://scripts/core/autoloads.gd")

const PlayerShot = preload("res://scripts/combat/player_shot.gd")

const COPY_NAMES := {"mini": "소형체", "turret": "터렛 사격"}
const FORM_TIME := 8.0
const MAX_SHOTS := 6
## Aiming level the two pistols take turns (a pause this long starts again with the
## near one); aiming up or diagonally both hands hold the near pistol.
const ALT_RESET := 0.35
## A far-pistol shot leaves along its own barrel's line, but at most this far (units)
## from where the near pistol's shot would leave: a shot must still hit what stands right
## in front. The far pistol is drawn with its muzzle just there (sprite_visual.gd
## FAR_LEAD), so its shots and flash leave the barrel they are seen to.
const SPAWN_SLACK := 1.0

var p
var copy := ""
var form := ""
var form_t := 0.0
var _fire_cd := 0.0
var _copy_cd := 0.0
## Pistol that fired last: 0 = near (the aiming arm), 1 = far (sprite_visual.gd draws
## its flash and recoil there).
var hand := 0
var _since_shot := 99.0


func _init(player) -> void:
	p = player


func status_text() -> String:
	if form != "":
		return "%s  %.0fs" % [COPY_NAMES[form], form_t]
	if copy != "":
		return "COPY: %s (V 변신)" % COPY_NAMES[copy]
	return "PISTOLS · V 복제탄"


func cycle(_step: int) -> void:
	pass


func locks_movement() -> bool:
	return false


func try_parry() -> bool:
	return false


## ECHO shoots from a crouch without committing to it (see saber_attack.gd).
func holds_crouch() -> bool:
	return false


func deactivate() -> void:
	if form == "turret":
		form = ""


## ECHO is KO'd in a copy form (player.gd _leave_character()): the form ends with it.
func drop_form() -> void:
	form = ""
	form_t = 0.0


func on_copy_kill(kind: String) -> void:
	if COPY_NAMES.has(kind):
		copy = kind


func update(delta: float) -> void:
	_fire_cd -= delta
	_copy_cd -= delta
	_since_shot += delta
	if form != "":
		form_t -= delta
		if form_t <= 0.0 or p.special_pressed:
			_end_form()
	elif p.special_pressed:
		if copy != "":
			_begin_form(copy)
			copy = ""
		elif _copy_cd <= 0.0:
			_fire_copy_round()
	if form == "mini":
		return
	if p.in_shoot and _fire_cd <= 0.0:
		_fire()


func aim() -> Vector2:
	var f: int = p.visual_facing()
	if p.in_up:
		return Vector2(f, -1).normalized() if p.in_dir != 0 else Vector2(0, -1)
	if p.in_down and not p.is_on_floor():
		return Vector2(f, 1).normalized() if p.in_dir != 0 else Vector2(0, 1)
	return Vector2(f, 0)


## Barrel end of the pistol arm (local to the player) for an aim: the pistol arm's
## tip (rig.json, sprite_visual.gd pistol_tip()) turned to the aim from the near
## shoulder of the frame on screen, so shots leave the drawn barrel. `far`: a shot of
## the far pistol, from its drawn muzzle, kept within SPAWN_SLACK of the near one's.
func muzzle(dir: Vector2, far := false) -> Vector2:
	var f: int = p.visual_facing()
	var d := Vector2(dir.x * f, dir.y)
	var m := Vector2(-3.0, -21.0) + d * 12.0
	if p.visual != null and p.visual.has_method("pistol_tip"):
		m = p.visual.pistol_tip(d)
		if far:
			var u := d.normalized()
			var off: Vector2 = p.visual.pistol_tip(d, true) - m
			var along := off.dot(u)
			m += u * clampf(along, -SPAWN_SLACK, SPAWN_SLACK) + (off - u * along).limit_length(SPAWN_SLACK)
	return Vector2(m.x * f, m.y)


func _fire() -> void:
	if p.get_tree().get_nodes_in_group("echo_shot").size() >= MAX_SHOTS:
		return
	var dir := aim()
	# Level: the pistols take turns; otherwise both hands on the near one.
	hand = 1 - hand if absf(dir.y) < 0.01 and _since_shot < ALT_RESET else 0
	_since_shot = 0.0
	var spread := [-0.18, 0.0, 0.18] if form == "turret" else [0.0]
	for a in spread:
		var shot := PlayerShot.new()
		shot.setup_vector("echo", dir.rotated(a), p)
		shot.position = p.clear_point(Vector2(0, -15), muzzle(dir, hand == 1), 3.0)
		# Level shots keep the old shot line (15 px up) in reach, like IX's (player_shot.gd);
		# from a crouch they sweep the ground in front.
		if absf(dir.y) < 0.01:
			var floor_y: float = p.position.y - (2.0 if p.crouching else 15.0)
			shot.reach = maxf(floor_y - shot.position.y, 0.0)
		p.get_parent().add_child(shot)
	_fire_cd = 0.14 if form == "turret" else 0.09
	Autoloads.sfx("shoot", 1.25)
	p.shoot_pose_timer = 0.2


func _fire_copy_round() -> void:
	hand = 0
	_since_shot = 0.0
	var shot := PlayerShot.new()
	shot.setup_vector("copy", Vector2(p.visual_facing(), 0), p)
	shot.position = p.clear_point(Vector2(0, -15), muzzle(Vector2(p.visual_facing(), 0)), 5.0)
	# Like the pistol shots: the old shot line stays in reach, and from a crouch the
	# round sweeps the ground (a crawler is what it most often copies).
	var floor_y: float = p.position.y - (2.0 if p.crouching else 15.0)
	shot.reach = maxf(floor_y - shot.position.y, 0.0)
	p.get_parent().add_child(shot)
	_copy_cd = 0.8
	Autoloads.sfx("shoot_mid", 1.1)
	p.shoot_pose_timer = 0.3


func _begin_form(kind: String) -> void:
	form = kind
	form_t = FORM_TIME
	if kind == "mini":
		p.set_mini(true)
	p.notice.emit("변신: %s" % COPY_NAMES[kind])


func _end_form() -> void:
	if form == "mini" and not p.set_mini(false):
		form_t = 0.3  # no room to stand up yet: retry shortly
		return
	form = ""
