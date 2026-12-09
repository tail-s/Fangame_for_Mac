extends "res://scripts/enemies/turret.gd"
## Ceiling turret ('r', E8): the dome turret hung under a solid. Its origin is the
## bottom of the hanging body (the cell's top + 12); it never falls and aims into the
## lower half-plane only.


func _init() -> void:
	super()
	aim = Vector2.DOWN


func _ready() -> void:
	super()
	collision_mask = 0  # bolted to the ceiling


func _physics_process(delta: float) -> void:
	_tick_flash(delta)
	if frozen > 0.0:
		frozen = maxf(frozen - delta, 0.0)
		queue_redraw()
		return
	if stun > 0.0:
		stun = maxf(stun - delta, 0.0)
		queue_redraw()
		return
	queue_redraw()
	var p = find_player()
	if p == null:
		return
	var muzzle := global_position + Vector2(0, -3)
	var to: Vector2 = p.global_position + Vector2(0, -13) - muzzle
	if to.length() > sight:
		return
	# Angles in the lower half-plane only (0 right .. PI left, through straight down),
	# eased linearly, so the barrel never swings up through the ceiling side. A target
	# above the horizon is not fired at (it would mean shooting up through catwalks).
	var want := clampf(atan2(maxf(to.y, 0.0), to.x), 0.0, PI)
	var now := clampf(atan2(maxf(aim.y, 0.0), aim.x), 0.0, PI)
	aim = Vector2.from_angle(lerpf(now, want, 0.12))
	cooldown -= delta
	if cooldown <= 0.0 and to.y >= -4.0:
		cooldown = fire_interval
		var shot := EnemyShot.new()
		shot.velocity = aim * shot_speed
		shot.position = muzzle + aim * 9.0 - get_parent().global_position
		get_parent().add_child(shot)


func _draw() -> void:
	var w := flash > 0.0
	var steel := Color.WHITE if w else Color("2c3a62")
	var steel_hi := Color.WHITE if w else Color("4a5d8f")
	var bolt := Color.WHITE if w else Color("8ea4c8")
	# Bolted mount against the ceiling (y -12), a lit lower strip.
	draw_colored_polygon(PackedVector2Array([Vector2(-9, -12), Vector2(9, -12), Vector2(7, -7), Vector2(-7, -7)]), steel)
	draw_rect(Rect2(-7, -8, 14, 1), steel_hi)
	for bx in [-6.0, 5.0]:
		draw_rect(Rect2(bx, -10, 1, 1), bolt)
	var kick := stun / maxf(hit_stun, 0.01)
	draw_set_transform(Vector2(roundf(hit_dir * 2.0 * kick), roundf(kick)))
	var pivot := Vector2(0, -3)
	var tip := pivot + aim * (10.0 - 3.0 * kick)
	draw_line(pivot, tip, Color.WHITE if w else Color("1c2a4a"), 4.0)
	draw_line(pivot + aim * 3.0, tip - aim * 1.0, Color.WHITE if w else Color("3a4f80"), 2.0)
	draw_circle(tip, 2.2, Color.WHITE if w else Color("101b36"))
	# Dome hanging under the mount.
	var dome := Color.WHITE if w else Color("9fb8d6")
	var dome_dark := Color.WHITE if w else Color("6b84ad")
	draw_circle(Vector2(0, -5), 5.5, dome_dark)
	draw_colored_polygon(PackedVector2Array([Vector2(-5.5, -5), Vector2(-4.5, -1.5), Vector2(-1.5, 0.4),
			Vector2(2, 0.3), Vector2(4.8, -2), Vector2(5.5, -4.5), Vector2(2, -3.5), Vector2(-3, -3.8)]), dome_dark.lerp(dome, 0.5))
	draw_line(Vector2(-3.5, -9), Vector2(0, -9.6), Color.WHITE if w else Color("d7edf3"), 1.0)
	var eye := Vector2(0, -4) + aim * 2.5
	draw_circle(eye, 1.8, Color.WHITE if w else Color("e34f5b"))
	draw_rect(Rect2(eye + Vector2(-0.5, -1.2), Vector2(1, 1)), Color("ffd9dc"))
	draw_set_transform(Vector2.ZERO)
	_draw_frozen()
