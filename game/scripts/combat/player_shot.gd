extends Area2D
## Player projectile.
## kind "buster": IX's buster. level 0 = tap shot, 1 = mid charge, 2 = full charge.
##   A full charge passes through enemies it destroys (all enemies with Vanguard ARM).
##   Armor flags: breaker (breaks cracked walls), homing (tap shots curve toward a
##   close enemy), spread pieces (Aero ARM: three smaller shots).
## kind "echo": ECHO's rapid-fire pistol round (any direction).
## kind "copy": ECHO's copy round — destroying an enemy with it copies its data.

const Layers = preload("res://scripts/core/layers.gd")
const Explosion = preload("res://scripts/fx/explosion.gd")
const PixelArt = preload("res://scripts/fx/pixel_art.gd")
const ArmorFx = preload("res://scripts/fx/armor_fx.gd")
const Autoloads = preload("res://scripts/core/autoloads.gd")
const HdDraw = preload("res://scripts/hd/hd_draw.gd")
const HdStyle = preload("res://scripts/hd/hd_style.gd")

## Hit sizes per charge level: wider than the drawn shots so they suit the 2x
## characters, but a tap shot stays thin, so a crawler on the floor needs a crouch
## shot (player.gd crouching) or a charged one.
const SIZES := [Vector2(9, 4), Vector2(14, 8), Vector2(28, 20)]
const HOMING_RANGE := 72.0

var kind := "buster"
var level := 0
var dir := 1
var velocity := Vector2.ZERO
var damage := 1
var pierce := false
var pierce_all := false
var breaker := false
var homing := false
## Ultimate Armor full charge: stronger and leaves a lingering plasma orb.
var plasma := false
var small := false
## IX's ARM armor family (scripts/fx/armor_fx.gd): sets the look of charged shots.
##   vanguard: crimson claw wave; aero: white-blue wind lances; ultimate: gold / violet bolt.
var family := "neutral"
## Ranger armor rifle: 0 bolt, 1 piercing bolt, 2 sniper beam, 3 LOCK-ON SNIPE special.
var rifle := -1
var life := 1.3
## Extra hit depth below the bullet, enemies only (px). IX is drawn taller than the
## game's targets were sized for: its shots leave the drawn muzzle, above the old shot
## line, and this keeps everything that line could hit in reach. The level itself only
## stops the visible bullet. Set before the shot enters the tree.
var reach := 0.0
var _start := Vector2.ZERO
var source = null
var _t := 0.0
var _hit := {}
var _done := false
## The shot's own hit box (F3 asks the space what else it overlaps).
var _box: CollisionShape2D
## HD halo layer (additive) of the plain buster shots (_draw_hd_buster).
var _halo: Node2D


func setup(lv: int, d: int, angle := 0.0, spread_piece := false) -> void:
	kind = "buster"
	level = clampi(lv, 0, 2)
	dir = d
	small = spread_piece
	var speed := 300.0
	match level:
		0:
			damage = 1
		1:
			speed = 330.0
			damage = 1 if small else 2
		_:
			speed = 360.0
			damage = 2 if small else 4
			pierce = true
	velocity = Vector2(cos(angle) * dir, sin(angle)) * speed


## Ranger armor: turns a buster shot of `lv` into a rifle bolt / sniper beam.
func make_rifle(lv: int) -> void:
	rifle = lv
	match lv:
		0:
			velocity *= 1.8
			pierce = true
			life = 0.8
		1:
			velocity *= 2.0
			pierce_all = true
			damage = 3
			life = 0.8
		2:
			velocity = Vector2(dir * 1500.0, 0.0)
			pierce_all = true
			damage = 5
			life = 0.4
		_:
			level = 2
			velocity = Vector2(dir * 1700.0, 0.0)
			pierce_all = true
			damage = 10
			life = 0.45


## ECHO rounds: "echo" (rapid fire) or "copy" (copy round), fired along `aim`.
func setup_vector(k: String, aim: Vector2, src) -> void:
	kind = k
	source = src
	level = 0
	dir = 1 if aim.x >= 0.0 else -1
	if k == "copy":
		velocity = aim.normalized() * 210.0
		damage = 2
		life = 1.0
	else:
		velocity = aim.normalized() * 340.0
		damage = 1
		life = 0.9


func _ready() -> void:
	collision_layer = Layers.PLAYER_SHOT
	collision_mask = Layers.WORLD | Layers.ENEMY
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	match kind:
		"echo":
			rect.size = Vector2(8, 5)
			add_to_group("echo_shot")
		"copy":
			rect.size = Vector2(9, 9)
			add_to_group("copy_shot")
		_:
			rect.size = SIZES[level] * (0.7 if small else 1.0)
			if rifle >= 3:
				rect.size = Vector2(30, 26)  # LOCK-ON SNIPE: the wide beam
			if level == 0:
				add_to_group("player_shot_small")
	cs.shape = rect
	add_child(cs)
	_box = cs
	if kind == "buster":
		_halo = HdDraw.glow_layer(self, _draw_hd_halo, true)
	add_to_group("player_shot")
	_start = position
	body_entered.connect(_on_body_entered)
	if reach > 0.0:
		var low := Area2D.new()
		low.collision_layer = 0
		low.collision_mask = Layers.ENEMY
		var lcs := CollisionShape2D.new()
		var lrect := RectangleShape2D.new()
		lrect.size = Vector2(rect.size.x, rect.size.y + reach)
		lcs.shape = lrect
		lcs.position = Vector2(0, reach * 0.5)
		low.add_child(lcs)
		add_child(low)
		low.body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if homing:
		_steer(delta)
	position += velocity * delta
	_t += delta
	life -= delta
	if life <= 0.0:
		_leave_plasma()
		queue_free()
	queue_redraw()


func _leave_plasma() -> void:
	if not plasma:
		return
	plasma = false
	var orb = load("res://scripts/combat/weapon_shot.gd").new()
	orb.setup("plasma", dir, source)
	orb.position = position
	get_parent().add_child.call_deferred(orb)


func _steer(delta: float) -> void:
	var best = null
	var best_d := HOMING_RANGE
	for e in get_tree().get_nodes_in_group("enemy"):
		var c: Vector2 = e.global_position + Vector2(0, -8)
		var off: Vector2 = c - global_position
		if off.x * dir > 0.0 and off.length() < best_d:
			best = c
			best_d = off.length()
	if best != null:
		var want := clampf((best.y - global_position.y) * 5.0, -140.0, 140.0)
		velocity.y = move_toward(velocity.y, want, 900.0 * delta)


func _on_body_entered(body: Node) -> void:
	if _done:
		return
	if body.is_in_group("enemy"):
		if _hit.has(body):
			return
		_hit[body] = true
		var killed: bool = body.take_damage(damage + (1 if plasma else 0), kind)
		if source != null and is_instance_valid(source):
			source.register_hit()
			if kind == "copy" and killed:
				source.on_copy_kill(body.get("copy_kind"))
		if not (pierce_all or (pierce and killed)):
			_impact()
	elif body.is_in_group("breakable"):
		if breaker:
			body.break_wall()
		_impact()
	else:
		_impact()


## F3: a breaker shot breaks every cracked wall its box overlaps before it stops, not
## only the first one the physics step reports (two walls side by side, a wall and the
## plug above it).
func _break_overlapping() -> void:
	if _box == null or _box.shape == null or not is_inside_tree():
		return
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = _box.shape
	q.transform = _box.global_transform
	q.collision_mask = Layers.WORLD
	q.collide_with_areas = false
	for hit in get_world_2d().direct_space_state.intersect_shape(q, 16):
		var other = hit.get("collider")
		if other != null and other.is_in_group("breakable"):
			other.break_wall()


func _impact() -> void:
	_done = true
	if breaker:
		_break_overlapping()
	_leave_plasma()
	var fx := Explosion.new()
	fx.size = 5.0
	fx.duration = 0.15
	fx.tint = _spark_color()
	fx.position = position + Vector2(dir * 4, 0)
	get_parent().add_child(fx)
	queue_free()


## Hit-spark colour for the impact burst (visual only).
func _spark_color() -> Color:
	match kind:
		"echo":
			return GREEN[1]
		"copy":
			return VIOLET[1]
	if level > 0 and family != "neutral":
		return ArmorFx.energy(family)[1]
	return CYAN[1] if level == 1 else Color(0, 0, 0, 0)


# --- drawing ----------------------------------------------------------------------
# Pixel sprites built once (PixelArt cache), authored facing right and mirrored for
# dir < 0. Colour identity: tap shot amber, mid charge cyan, full charge flickers
# amber / cyan, ECHO rounds green, copy rounds purple / green. Charged shots from an
# armored ARM take that armor's look (see _draw_armored).

const AMBER := [Color("b4661c"), Color("f0b84a"), Color("ffe08a"), Color("fff6d8")]
const CYAN := [Color("17869a"), Color("3de0ee"), Color("a6f6fb"), Color("ffffff")]
const GREEN := [Color("2a8c60"), Color("5ad19a"), Color("b8f4d7"), Color("ffffff")]
const VIOLET := [Color("7a52c4"), Color("b78af3"), Color("e2d2ff"), Color("ffffff")]
const RED := [Color("9a2637"), Color("e34f5b"), Color("ff9f9b")]
const FULL_POLY := [Vector2(11, 0), Vector2(2, -7), Vector2(-11, -5), Vector2(-6, 0),
		Vector2(-11, 5), Vector2(2, 7)]


func _draw() -> void:
	if kind == "echo":
		_draw_echo()
		return
	if kind == "copy":
		_draw_copy()
		return
	# "Reduce flashes": charged shots hold one colour instead of strobing.
	var flick := int(_t * 30.0) % 2 if Autoloads.flashes() else 0
	if rifle >= 2:
		_draw_beam()
		return
	if level == 0 and family in ["boost", "ranger"]:
		_draw_round()
		return
	if level > 0 and family != "neutral" and ArmorFx.ENERGY.has(family):
		_draw_armored(flick)
		return
	_draw_hd_buster(flick)
	if breaker:
		_draw_breaker_ring(5.0 if small else 7.0)


## 1x pixel version of the plain buster shots (kept for reference; _draw uses the HD one).
func _draw_pixel_buster(flick: int) -> void:
	var key := "buster%d%s" % [level, "s" if small else ""]
	var tex: Texture2D
	match level:
		0:
			tex = PixelArt.cached(key, func() -> Image: return _tap_image(small))
		1:
			key += str(flick)
			tex = PixelArt.cached(key, func() -> Image: return _mid_image(small, flick))
		_:
			key += str(flick)
			tex = PixelArt.cached(key, func() -> Image: return _full_image(small, AMBER if flick == 0 else CYAN))
	var size := tex.get_size()
	# Anchor: the bright head sits on the shot's origin.
	var anchor := Vector2(size.x - roundf(size.y * 0.5) - 1.0, roundf(size.y * 0.5))
	if level == 2:
		anchor = (size * 0.5).floor()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(dir, 1))
	draw_texture(tex, -anchor)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if breaker:
		_draw_breaker_ring(5.0 if small else 7.0)


## Breaker ring: a red ring with four bright teeth turning around the shot (a breaker
## shot without an armor look; Vanguard ARM shots show their claw instead).
func _draw_breaker_ring(r: float) -> void:
	PixelArt.ring(self, Vector2.ZERO, r - 0.6, r + 0.5, Color(RED[1], 0.55))
	for i in 4:
		var p := (Vector2.from_angle(_t * 9.0 * dir + i * TAU / 4.0) * r).round()
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), RED[0])
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(1, 1)), RED[2])


func _draw_echo() -> void:
	var tex := PixelArt.cached("echo_round", func() -> Image:
		var img := PixelArt.blank(5, 5)
		PixelArt.glow_ellipse(img, Vector2(2.5, 2.5), Vector2(2.6, 2.6), GREEN)
		return img)
	# Tracer: a fading streak behind the round, light near the head.
	var back := -velocity.normalized()
	for i in range(1, 7):
		var col: Color = GREEN[2] if i < 3 else (GREEN[1] if i < 5 else GREEN[0])
		draw_rect(Rect2((back * (i + 1.5)).round(), Vector2(1, 1)), Color(col, 0.95 - i * 0.12))
	draw_texture(tex, Vector2(-2, -2))


func _draw_copy() -> void:
	var purple := int(_t * 20.0) % 2 == 0
	var tex := PixelArt.cached("copy_round%d" % int(purple), func() -> Image:
		var tones: Array = VIOLET if purple else GREEN
		var img := PixelArt.blank(11, 11)
		var c := Vector2(5.5, 5.5)
		for y in 11:
			for x in 11:
				var d := Vector2(x + 0.5, y + 0.5) - c
				var l := d.length()
				if l > 5.6 or l < 3.2:
					continue
				var col: Color = tones[1]
				if l > 4.9 or d.x + d.y > 3.0:
					col = tones[0]
				elif d.x + d.y < -2.5:
					col = tones[2]
				img.set_pixel(x, y, col)
		# Data core: a white diamond with a lit edge.
		for p in [Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 5), Vector2i(6, 5), Vector2i(5, 6)]:
			img.set_pixel(p.x, p.y, Color.WHITE)
		img.set_pixel(6, 6, tones[2])
		return img)
	draw_texture(tex, Vector2(-5, -5))
	var g := (Vector2.from_angle(_t * 14.0) * 4.5).round()
	draw_rect(Rect2(g, Vector2(1, 1)), Color.WHITE)
	# Data bits trailing the copy round, alternating violet / green.
	var back := -velocity.normalized()
	for i in 3:
		var off := Vector2(0, -1.0 if (i + int(_t * 12.0)) % 2 == 0 else 1.0)
		draw_rect(Rect2((back * (8.0 + i * 3.0) + off).round(), Vector2(1, 1)),
				Color((VIOLET if i % 2 == 0 else GREEN)[2], 0.9 - i * 0.25))


## Tap shot: amber pellet with a short glow trail.
static func _tap_image(is_small: bool) -> Image:
	var pal := {"a": AMBER[1], "d": AMBER[0], "y": AMBER[2], "w": AMBER[3], "t": Color(AMBER[2], 0.4),
			"u": Color(AMBER[1], 0.55)}
	if is_small:
		return PixelArt.from_rows([
			"...aaa.",
			"tuaywwa",
			"tuayywd",
			"...ddd.",
		], pal)
	return PixelArt.from_rows([
		"....aaaa..",
		"...aywwwa.",
		"ttaywwwwwa",
		"uuayywwwyd",
		"...dyyyyd.",
		"....dddd..",
	], pal)


## Mid charge: cyan orb with a flickering comet tail.
static func _mid_image(is_small: bool, phase: int, tones: Array = CYAN) -> Image:
	var r := Vector2(3.5, 3.0) if is_small else Vector2(5.0, 4.0)
	var tail := 5 if is_small else 8
	var w := int(r.x * 2.0) + tail
	var h := int(r.y * 2.0)
	var img := PixelArt.blank(w, h)
	var mid := h / 2
	for x in tail + 2:
		var k := float(x + 1) / float(tail + 2)
		var half := 2 if k > 0.55 and not is_small else 1
		for y in range(mid - half, mid + half):
			if k < 0.45 and (x + y + phase) % 2 == 0:
				continue
			var col: Color = tones[0]
			if k > 0.7 and absf(y - mid + 0.5) < 1.0:
				col = tones[2]
			elif k > 0.4:
				col = tones[1]
			img.set_pixel(x, y, Color(col, 0.35 + 0.6 * k))
	PixelArt.glow_ellipse(img, Vector2(tail + r.x, r.y), r, tones)
	return img


## Full charge: swallow-tail plasma bolt in rim / mid / light bands around a white core.
static func _full_image(is_small: bool, tones: Array) -> Image:
	var k := 0.7 if is_small else 1.0
	var poly := PackedVector2Array()
	for p in FULL_POLY:
		poly.append(p * k)
	var w := int(ceil(22.0 * k)) + 2
	var h := int(ceil(14.0 * k)) + 2
	var img := PixelArt.blank(w, h)
	var c := (Vector2(w, h) * 0.5).floor()
	var core := Vector2(3.0, 0.0) * k
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5) - c
			if not Geometry2D.is_point_in_polygon(p, poly):
				continue
			var d := 99.0
			for i in poly.size():
				var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
				d = minf(d, p.distance_to(q))
			var cd := p.distance_to(core)
			# Bands from the edge in; upper edges catch the light.
			var col: Color = tones[2]
			if cd < 3.0 * k:
				col = tones[3]
			elif cd < 4.4 * k:
				col = tones[2]
			elif d < 1.0:
				col = tones[0] if p.y > -2.0 * k else tones[1]
			elif d < 2.6 * k:
				col = tones[1] if p.y > -3.0 * k else tones[2]
			img.set_pixel(x, y, col)
	return img


# --- armored charged shots ------------------------------------------------------------

const ULT_VIOLET := [Color("5c4296"), Color("8a6cc8"), Color("c8b4f0"), Color("ffffff")]


func _draw_armored(flick: int) -> void:
	var tones: Array = ArmorFx.energy(family)
	var tex: Texture2D
	var anchor: Vector2
	match family:
		"vanguard", "brave":
			if level == 1:
				tex = PixelArt.cached("%s_mid%d%d" % [family, int(small), flick], func() -> Image:
					return _mid_image(small, flick, tones))
				anchor = Vector2(tex.get_width() - roundf(tex.get_height() * 0.5) - 1.0, roundf(tex.get_height() * 0.5))
			else:
				tex = PixelArt.cached("%s_claw%d%d" % [family, int(small), flick], func() -> Image:
					return _claw_image(small, tones, ArmorFx.accent(family), flick))
				anchor = (tex.get_size() * 0.5).floor()
		"aero", "ranger":
			var ang := snappedf(atan2(velocity.y, absf(velocity.x)), 0.01)
			tex = PixelArt.cached("%s_lance%d%d%s" % [family, level, flick, str(ang)], func() -> Image:
				return _lance_image(level, ang, tones, ArmorFx.GOLD, flick))
			anchor = (tex.get_size() * 0.5).floor()
		"boost", "defense":
			if level == 1:
				tex = PixelArt.cached("%s_mid%d%d" % [family, int(small), flick], func() -> Image:
					return _mid_image(small, flick, tones))
				anchor = Vector2(tex.get_width() - roundf(tex.get_height() * 0.5) - 1.0, roundf(tex.get_height() * 0.5))
			else:
				tex = PixelArt.cached("%s_full%d%d" % [family, int(small), flick], func() -> Image:
					return _full_image(small, tones if flick == 0 else ArmorFx.accent(family)))
				anchor = (tex.get_size() * 0.5).floor()
		_:
			if level == 1:
				tex = PixelArt.cached("u_mid%d%d" % [int(small), flick], func() -> Image:
					return _mid_image(small, flick, tones))
				anchor = Vector2(tex.get_width() - roundf(tex.get_height() * 0.5) - 1.0, roundf(tex.get_height() * 0.5))
			else:
				# Gold bolt with a violet rim; the alternate frame turns violet with a gold core.
				var gold_bolt := [ULT_VIOLET[0], tones[1], tones[2], tones[3]]
				var violet_bolt := [Color("3a2860"), ULT_VIOLET[1], ULT_VIOLET[2], tones[2]]
				tex = PixelArt.cached("u_full%d%d" % [int(small), flick], func() -> Image:
					return _full_image(small, gold_bolt if flick == 0 else violet_bolt))
				anchor = (tex.get_size() * 0.5).floor()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(dir, 1))
	draw_texture(tex, -anchor)
	if family == "vanguard" and level == 2:
		# Gold sparks shed behind the claw.
		for i in 3:
			var k := fmod(_t * 6.0 + i * 0.33, 1.0)
			var sp := Vector2(-6.0 - k * 10.0, (i - 1) * 5.0 + sin(_t * 20.0 + i) * 1.5).round()
			draw_rect(Rect2(sp, Vector2.ONE), Color(ArmorFx.GOLD[2], 1.0 - k))
	elif family == "ultimate" and level == 2:
		# Violet plasma motes orbiting the bolt.
		for i in 2:
			var m := (Vector2.from_angle(_t * 12.0 + i * PI) * Vector2(9.0, 5.0)).round()
			draw_rect(Rect2(m, Vector2(1, 1)), ULT_VIOLET[2])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Boost rapid round (green) / Ranger rifle bolt (cyan): a short bright dart.
func _draw_round() -> void:
	var tones: Array = ArmorFx.energy(family)
	var length := 9.0 if family == "ranger" else 5.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(dir, 1))
	draw_rect(Rect2(-length, -1.5, length + 2.0, 3.0), Color(tones[0], 0.9))
	draw_rect(Rect2(-length + 2.0, -1.0, length, 2.0), tones[1])
	draw_rect(Rect2(-1.0, -1.0, 3.0, 2.0), tones[3])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Ranger sniper beam: a bright line from where it was fired to its head, with a
## glowing head; it fades as it travels.
func _draw_beam() -> void:
	var tones: Array = ArmorFx.energy(family)
	var back := _start - position
	var fade := clampf(life / 0.4, 0.0, 1.0)
	var w := 13.0 if rifle >= 3 else 4.0
	if rifle >= 3:
		# LOCK-ON SNIPE: a wide glow, rings sliding down the beam and a burst at the head.
		draw_line(back, Vector2.ZERO, Color(tones[1], 0.22 * fade), w + 12.0)
	draw_line(back, Vector2.ZERO, Color(tones[0], 0.5 * fade), w + 4.0)
	draw_line(back, Vector2.ZERO, Color(tones[1], 0.85 * fade), w)
	draw_line(back, Vector2.ZERO, Color(tones[3], fade), maxf(w - 5.0 if rifle >= 3 else w - 3.0, 1.0))
	if rifle >= 3:
		var along := back.length()
		for i in 6:
			var q := fmod(_t * 5.0 + i / 6.0, 1.0)
			var x := -float(dir) * q * along
			var r := w * 0.5 + 3.0 + q * 4.0
			draw_line(Vector2(x, -r), Vector2(x, r), Color(tones[2], 0.7 * (1.0 - q) * fade), 1.0)
		for d in [Vector2(1, 0), Vector2(0, 1), Vector2(0.7, 0.7), Vector2(0.7, -0.7)]:
			var rr := w * 1.4 + 3.0 * sin(_t * 50.0)
			draw_line(-d * rr, d * rr, Color(tones[3], fade), 1.0)
	draw_circle(Vector2.ZERO, w * 0.9, tones[2])
	draw_circle(Vector2.ZERO, w * 0.5, tones[3])


## Vanguard full charge: an energy crescent raking forward with three talon streaks
## behind it (the claw's slash thrown as a wave). Facing right.
static func _claw_image(is_small: bool, tones: Array, acc: Array, phase: int) -> Image:
	var k := 0.7 if is_small else 1.0
	var w := int(ceil(24.0 * k)) + 1
	var h := int(ceil(20.0 * k)) + 1
	var img := PixelArt.blank(w, h)
	var c := (Vector2(w, h) * 0.5).floor()
	var mid: Color = tones[1] if phase == 0 else acc[1]
	for y in h:
		for x in w:
			var p := (Vector2(x + 0.5, y + 0.5) - c) / k
			var outer := p.distance_to(Vector2(-4.0, 0.0))
			var inner := p.distance_to(Vector2(-8.5, 0.0))
			var col := Color(0, 0, 0, 0)
			if outer <= 10.0 and inner > 9.6 and p.x > -4.0:
				var depth := 10.0 - outer  # 0 at the leading edge
				if depth < 1.0:
					col = tones[3] if absf(p.y) < 3.0 else tones[2]
				elif depth < 2.2:
					col = tones[2] if p.y < 2.0 else mid
				else:
					col = mid if p.y < 4.0 else tones[0]
			else:
				# Talon streaks at y = -5, 0, 5, fading towards the tail.
				for row in [-5.0, 0.0, 5.0]:
					var sx := 4.0 - absf(row) * 0.5
					if p.x < sx and p.x > -12.0 and absf(p.y - row - p.x * row * 0.02) < 0.75:
						var t := (p.x + 12.0) / (sx + 12.0)
						if t < 0.35 and (x + y + phase) % 2 == 0:
							continue
						col = tones[0] if t < 0.4 else (mid if t < 0.8 else tones[2])
			if col.a > 0.0:
				img.set_pixel(x, y, col)
	return img


## Aero charged shot: a white-blue wind lance with a gold head, rasterised along
## `angle` (radians, facing right) so the spread lances stay pixel-clean.
static func _lance_image(lv: int, angle: float, tones: Array, gold: Array, phase: int) -> Image:
	# `phase` shifts the dotted tail trail so it shimmers.
	var length := 18.0 if lv >= 2 else 12.0
	var half := 2.6 if lv >= 2 else 1.7
	var head := 5.0 if lv >= 2 else 4.0
	var d := Vector2.from_angle(angle)
	var n := Vector2(-d.y, d.x)
	var w := int(ceil(absf(d.x) * length + half * 2.0)) + 6
	var h := int(ceil(absf(d.y) * length + half * 2.0)) + 6
	var img := PixelArt.blank(w, h)
	var c := (Vector2(w, h) * 0.5).floor()
	for y in h:
		for x in w:
			var q := Vector2(x + 0.5, y + 0.5) - c
			var u := q.dot(d)
			var v := absf(q.dot(n))
			if u > length * 0.5 or u < -length * 0.5 - 3.0:
				continue
			var col := Color(0, 0, 0, 0)
			if u > length * 0.5 - head:
				var hw := (length * 0.5 - u) / head * (half + 0.6)
				if v <= hw:
					col = tones[3] if v < hw * 0.45 else gold[1]
					if v > hw - 0.8 and q.dot(n) > 0.0:
						col = gold[0]
			elif u >= -length * 0.5:
				var t := (u + length * 0.5) / (length - head)
				var hw := half * (0.35 + 0.65 * t)
				if v <= hw:
					if v < 0.6:
						col = tones[3] if t > 0.3 else tones[2]
					elif v < hw - 0.9:
						col = tones[2]
					else:
						col = tones[1] if q.dot(n) < 0.0 else tones[0]
			elif absf(q.dot(n)) < 0.6 and (int(-u) + phase) % 2 == 0:
				# Dotted wind trail off the tail.
				col = Color(tones[2], 0.7)
			if col.a > 0.0:
				img.set_pixel(x, y, col)
	return img


# --- HD buster shots (HD WORLD exemplar) ------------------------------------------------------
# The buster family's signature is the PRISM: hexagonal facets like IX's crest gem.
# tap = amber prism dart with a short ribbon; mid = cyan hex gem inside a turning hex
# ring with a split trail; full = faceted prism lance between two swept crest blades,
# a white-hot heart, a long ribbon and sparks shed behind. Energy is never inked
# (HD_WORLD.md §2.6). Two cached meshes per frame: the opaque body (body -> lit inner ->
# white heart) in normal blend, and everything translucent (haze, ribbons, streaks,
# motes, the hex ring, the glint) on the ADDITIVE halo layer (rule E1: under 0.6 alpha
# energy is additive, so it brightens the wall behind it instead of greying it), plus
# the soft halo. HdDraw.cached per frame (HdStyle.FX_FPS): a few microseconds a shot.
# Drawn facing right around the shot's origin, mirrored for dir < 0.

const HD_LOOP := 8


func _hd_ramp(flick: int) -> Array:
	match level:
		0:
			return HdStyle.AMBER
		1:
			return HdStyle.CYAN
	return HdStyle.AMBER if flick == 0 else HdStyle.CYAN


func _draw_hd_buster(flick: int) -> void:
	if _halo != null:
		_halo.queue_redraw()
	var ramp := _hd_ramp(flick)
	var k := 0.7 if small else 1.0
	var xf := Transform2D(0.0, Vector2(dir * k, k), 0.0, Vector2.ZERO)
	HdDraw.cached(self, ["buster", level, ramp == HdStyle.CYAN], paint_buster.bind(level, ramp, 0), xf)


## Every [key, painter] pair the buster draws (HdDraw.prewarm at stage build).
static func prewarm_entries() -> Array:
	var out := []
	for lv in 3:
		for cyan in ([false] if lv == 0 else ([true] if lv == 1 else [false, true])):
			var ramp: Array = HdStyle.CYAN if cyan else HdStyle.AMBER
			out.append([["buster", lv, cyan], paint_buster.bind(lv, ramp, 0)])
			for f in HD_LOOP:
				out.append([["buster_add", lv, cyan, f], paint_buster_add.bind(lv, ramp, f)])
	return out


## Opaque body of a buster shot (level 0..2, frame 0..HD_LOOP-1), normal blend; static
## so previews and tests can bake it too.
static func paint_buster(lv: int, ramp: Array, _f: int) -> void:
	match lv:
		0:
			HdDraw.energy(null, _tap_dart(), ramp, 2.4)
			HdDraw.line(null, Vector2(-1.9, -1.15), Vector2(1.6, -1.35), 0.32, Color(ramp[3], 0.85))
		1:
			HdDraw.energy(null, HdDraw.ngon(Vector2.ZERO, 4.2, 6, 0.0, Vector2(1.2, 1.0)), ramp, 4.2,
					Vector2(0.9, 0))
		_:
			for side in [-1.0, 1.0]:
				HdDraw.energy(null, _full_blade(side), ramp, 3.2, Vector2(-4.0, 6.0 * side))
			HdDraw.energy(null, _full_prism(), ramp, 7.0, Vector2(3.0, -0.4))
			# Facet lines on the lit half.
			HdDraw.line(null, Vector2(-4.2, -3.6), Vector2(5.2, -4.6), 0.4, Color(ramp[3], 0.8))
			HdDraw.line(null, Vector2(5.2, -4.6), Vector2(11.5, -0.6), 0.4, Color(ramp[3], 0.7))


## Translucent layers of a buster shot, for the ADDITIVE halo layer: haze around the
## body, ribbons, streaks and motes tinted ramp[2] / ramp[3] (never ramp[1] at low alpha),
## the turning hex ring of the mid shot, the glint on the full shot's heart.
static func paint_buster_add(lv: int, ramp: Array, f: int) -> void:
	var ph := f * TAU / HD_LOOP
	var wob := sin(ph)
	match lv:
		0:
			HdDraw.trail(null, PackedVector2Array([Vector2(-14, 0), Vector2(-9, 0.25 * wob), Vector2(-5, -0.15 * wob),
					Vector2(-1, 0)]), 3.4, Color(ramp[1], 0.9))
			HdDraw.trail(null, PackedVector2Array([Vector2(-10, 0), Vector2(-5, 0), Vector2(-1, 0)]), 1.2, Color(ramp[3], 0.8))
			HdDraw.haze(null, _tap_dart(), ramp, 2.4, 0.5)
		1:
			for i in 3:
				var y := (i - 1) * 1.9
				var pts := PackedVector2Array()
				for j in 6:
					var x := -18.0 + j * 3.0 + absf(i - 1) * 2.0
					pts.append(Vector2(x, y * (0.4 + 0.12 * j) + sin(ph + j * 0.9 + i) * 0.35 * absf(i - 1)))
				HdDraw.trail(null, pts, 3.0 - absf(i - 1) * 1.2, Color(ramp[2 if i == 1 else 3], 0.9 if i == 1 else 0.7))
			HdDraw.haze(null, HdDraw.ngon(Vector2.ZERO, 4.2, 6, 0.0, Vector2(1.2, 1.0)), ramp, 4.2, 0.6)
			# Turning hex ring: three alternate edges (rotates one sixth per loop).
			var ring := HdDraw.ngon(Vector2.ZERO, 6.4, 6, ph / 6.0 + PI / 6.0, Vector2(1.15, 1.0))
			for e in [0, 2, 4]:
				HdDraw.line(null, ring[e], ring[(e + 1) % 6], 0.6, Color(ramp[2], 0.95))
			for i in 3:
				var sx := -6.0 - float((f * 2 + i * 5) % 11)
				HdDraw.poly(null, HdDraw.ngon(Vector2(sx, (i - 1) * 2.6), 0.6, 4), Color(ramp[3], 0.95))
		_:
			HdDraw.trail(null, PackedVector2Array([Vector2(-42, 0), Vector2(-30, 0.6 * wob), Vector2(-20, -0.4 * wob),
					Vector2(-11, 0), Vector2(-2, 0)]), 12.0, Color(ramp[1], 0.75))
			HdDraw.trail(null, PackedVector2Array([Vector2(-34, 0), Vector2(-20, 0.3 * wob), Vector2(-9, 0),
					Vector2(0, 0)]), 4.8, Color(ramp[2], 0.95))
			HdDraw.trail(null, PackedVector2Array([Vector2(-24, 0), Vector2(-12, 0), Vector2(0, 0)]), 1.6, Color(ramp[3], 0.9))
			for i in 6:
				var run := float((f * 3 + i * 7) % 22)
				var y := (float(i % 3) - 1.0) * 5.5 + (2.0 if i >= 3 else -2.0) * (run / 22.0)
				var head := Vector2(-9.0 - run, y)
				var a := 1.0 - run / 26.0
				HdDraw.streak(null, head - Vector2(6.0 - run * 0.1, 0), head, 1.4, Color(ramp[2], a), Color(ramp[3], a))
			for side in [-1.0, 1.0]:
				HdDraw.haze(null, _full_blade(side), ramp, 3.2, 0.45)
			HdDraw.haze(null, _full_prism(), ramp, 7.0, 0.5)
			HdDraw.star(null, Vector2(4.0, -0.4), 8.0 + 1.4 * wob, 0.8, Color(ramp[3], 0.95), ph * 0.25)


static func _tap_dart() -> PackedVector2Array:
	return PackedVector2Array([Vector2(4.6, 0), Vector2(1.8, -2.0), Vector2(-2.8, -1.8),
			Vector2(-4.0, 0), Vector2(-2.8, 1.8), Vector2(1.8, 2.0)])


static func _full_blade(side: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(2.0, 2.4 * side), Vector2(-6.5, 9.5 * side),
			Vector2(-13.0, 10.5 * side), Vector2(-6.0, 3.2 * side)])


static func _full_prism() -> PackedVector2Array:
	return PackedVector2Array([Vector2(14.0, 0), Vector2(5.5, -6.6), Vector2(-5.0, -5.4),
			Vector2(-8.5, 0), Vector2(-5.0, 5.4), Vector2(5.5, 6.6)])


func _draw_hd_halo(ci: CanvasItem) -> void:
	if kind != "buster" or rifle >= 2 or (level == 0 and family in ["boost", "ranger"]) \
			or (level > 0 and family != "neutral" and ArmorFx.ENERGY.has(family)):
		return
	var flick := int(_t * 30.0) % 2 if Autoloads.flashes() else 0
	var ramp := _hd_ramp(flick)
	var k := 0.7 if small else 1.0
	var tier: Array = HdStyle.ENERGY_TIER[level]
	var r: float = minf(tier[1] * k, HdStyle.HALO_MAX)
	HdDraw.glow(ci, Vector2(1.0 * dir, 0) * k, r, ramp[1], HdStyle.GLOW_SHOT)
	if level == 2:
		HdDraw.glow_line(ci, Vector2(-26.0 * dir, 0) * k, Vector2(2.0 * dir, 0) * k, 5.0 * k, ramp[1], 0.4)
	var f := int(_t * HdStyle.FX_FPS) % HD_LOOP
	HdDraw.cached(ci, ["buster_add", level, ramp == HdStyle.CYAN, f], paint_buster_add.bind(level, ramp, f),
			Transform2D(0.0, Vector2(dir * k, k), 0.0, Vector2.ZERO))


## Capsule outline (a pellet) centred on `c`, half-length `hl`, half-height `hh`.
static func _capsule(c: Vector2, hl: float, hh: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 9:
		out.append(c + Vector2(hl - hh, 0) + Vector2.from_angle(-PI * 0.5 + i * PI / 8.0) * hh)
	for i in 9:
		out.append(c - Vector2(hl - hh, 0) + Vector2.from_angle(PI * 0.5 + i * PI / 8.0) * hh)
	return out
