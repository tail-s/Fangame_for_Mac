extends SceneTree
## Pulse Cicada (BIBLE 7.7): stage-specific proofs on the REAL engine (level.gd +
## player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_pulse_cicada_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsules, tank ids, beams, cracks, checkpoints);
## - boost_1 (type E + T, keys IX_BRAVE | IX_DEFENSE | IX_DRILL): each key breaks the
##   breaker panel from the edge of the firing floor and the body dash-jumps the pit into
##   the nook and takes the capsule; every non-key configuration (IX in the other armors
##   with every other weapon, ECHO hovering to the face, SABLE's crush from the firing
##   floor and from the gallery floor under the nook, full-core specials and tag swaps)
##   leaves the panel standing and the capsule untouched, and the nook hatch stays shut;
## - defense_1 (type A + G, keys ECHO_HOVER | SABLE | IX_BRAVE | IX_DRILL | IX_BOOST |
##   IX_ULT): ECHO, Boost IX and Ultimate IX cross the 10-tile hover band alive; SABLE breaks
##   the ceiling plug and kicks up into the vault; Brave / Defense IX and Core Drill break
##   the bay's side crack and climb the riser; IX neutral and Ranger die in the band or
##   stop at its lip, and break neither crack;
## - the transformer tank (type F): only ECHO's crawler passes the pipe;
## - the alcove tank (ANY) replayed on IX, SABLE and ECHO from CP4;
## - the feeder shortcut: gates R, U, X are solid until bodies touch S1, S2, S3 (persist);
## - the default road from CP1 (hold right, jump only at walls) ends at tower 1's foot;
## - respawn safety: IX idles 6 s on every checkpoint with enemies and devices live.
## The last line checks that every test function ran to its end (an aborted function would
## otherwise still print "0 failed").

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Laser = preload("res://scripts/level/laser.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const Pickup = preload("res://scripts/level/pickup.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Replay = preload("res://tools/levels/replay.gd")

const PATH := "res://levels/pulse_cicada.txt"
const T := 16.0

# boost_1: firing floor c74-79 (feet row 14), crack c66 rows 9-16, nook c60-65 rows 9-16.
const FIRING := Vector2i(74, 14)
const NOOK_FACE_X := 67.0 * T
const NOOK_LAND := Vector2i(65, 16)
const GALLERY_UNDER_NOOK := Vector2i(63, 23)
# defense_1: take-off corridor c30-42 (feet 35), band c20-29, landing c17-19, vault c3-16.
const TAKEOFF := Vector2i(34, 35)
const BAND_WEST_X := 20.0 * T
const BAY_UNDER_PLUG := Vector2i(7, 40)
const BAY_EAST := Vector2i(9, 40)
const VAULT_FLOOR_Y := 36.0 * T
# transformer pipe c74-79 r35, hall floor at its west mouth.
const PIPE_WEST := Vector2i(73, 35)
const CHECKPOINTS := [Vector2i(41, 23), Vector2i(84, 36), Vector2i(99, 21), Vector2i(120, 8),
		Vector2i(144, 9), Vector2i(136, 35), Vector2i(166, 35)]

var _pass := 0
var _fail := 0
var _done := 0


func _initialize() -> void:
	InputSetup.register()
	_forget_groups()
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture="):
			await _capture(a.trim_prefix("--capture="))
			quit()
			return
	# `-- --only=boost,vault` runs the tests whose names contain one of the words.
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var tests := ["test_contents", "test_boost_keys", "test_boost_non_keys", "test_vault_band_keys",
			"test_vault_breaker_keys", "test_vault_non_keys", "test_transformer_crawl",
			"test_shortcut_gates", "test_alcove_replay", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_pulse_cicada_test: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
		print("  PASS ", what)
	else:
		_fail += 1
		print("  FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


# --- harness -------------------------------------------------------------------------------------

## The real stage, enemies removed and timed devices off unless kept.
func _stage(keep_devices := false):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = "pulse_cicada"
	lv.condition = func(_req): return false
	root.add_child(lv)
	lv.load_from_file(PATH)
	for c in lv.entities():
		if c.is_in_group("enemy"):
			c.free()
		elif not keep_devices and (c.get_script() == Laser or c.get_script() == ElectricFloor):
			c.set_physics_process(false)
	return lv


## Switch memory lives in the Game autoload (sortie) and in the SAVE (persist=1): a test
## must never write the player's save, and each stage starts with every group closed.
func _forget_groups() -> void:
	var g = root.get_node_or_null("Game")
	if g == null:
		return
	g.save_enabled = false
	g._sortie_groups = {}
	g.data.erase("shortcuts")


func _player(lv, cell: Vector2i, chars: Array, armor := "neutral"):
	var p = Player.new()
	p.scripted = true
	p.position = Vector2(cell.x * T + T / 2.0, (cell.y + 1) * T - 1.0)
	lv.add_child(p)
	p.env = lv
	p.kill_y = lv.pixel_size().y + 48.0
	p.setup_party(chars, 16)
	if chars[0] == "ix":
		p.apply_armor(armor)
	p.god_mode = true
	await _frames(8)
	return p


func _clear(p) -> void:
	p.in_dir = 0
	p.in_jump = false
	p.in_dash = false
	p.in_down = false
	p.in_up = false
	p.in_shoot = false
	p.in_special = false


func _free(lv) -> void:
	lv.queue_free()
	await _frames(3)


func _pickup(lv, id: String):
	for c in lv.entities():
		if c is Pickup and (c.pickup_id == id or c.part_id == id):
			return c
	return null


## The breakable whose rect holds `cell`, or null once it is broken.
func _crack_at(lv, cell: Vector2i):
	var pt := Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)
	for b in lv.breakables:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			var r: Rect2 = b.rect if "rect" in b else Rect2(b.position, Vector2(T, T))
			if r.has_point(pt) or r.has_point(pt - b.position):
				return b
	return null


func _cell_of(p) -> Vector2i:
	return Vector2i(int(p.global_position.x / T), int((p.global_position.y - 1.0) / T))


func _face(p, dir: int) -> void:
	p.in_dir = dir
	await _frames(2)
	p.in_dir = 0
	await _frames(2)


## SABLE's 3-hit combo (run_tests.gd _saber_combo): press in the second half of each swing.
func _saber_combo(p) -> void:
	p.in_shoot = true
	await physics_frame
	p.in_shoot = false
	var presses := 1
	for f in 120:
		await physics_frame
		var a = p.attack
		if presses < 3 and not p.in_shoot and a.swing == presses and a.swing_t > a.swing_len * 0.5:
			p.in_shoot = true
			presses += 1
		else:
			p.in_shoot = false


func _charge_shot(p, frames := 90) -> void:
	p.in_shoot = true
	await _frames(frames)
	p.in_shoot = false
	await _frames(40)


func _drill_shot(p) -> void:
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _frames(60)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(40)


func _got(pk) -> Array:
	var got := [false]
	if pk != null:
		pk.collected.connect(func(_p): got[0] = true)
	return got


## Walks toward x (pixels) on the floor, at most `frames` frames.
func _walk_to(p, x: float, frames := 240) -> void:
	for i in frames:
		var d: float = x - p.global_position.x
		if absf(d) < 2.0:
			break
		p.in_dir = 1 if d > 0.0 else -1
		await physics_frame
	p.in_dir = 0
	await _frames(2)


## Jump and steer toward x until landing. With `rise_to`, rise straight up until the
## feet are above that y first (for a ledge right beside the take-off spot).
func _hop_to(p, x: float, rise_to := INF) -> void:
	p.in_jump = false
	await physics_frame
	p.in_jump = true
	var airborne := false
	for i in 150:
		var d: float = x - p.global_position.x
		if rise_to != INF and p.global_position.y > rise_to:
			p.in_dir = 0
		else:
			p.in_dir = (1 if d > 0.0 else -1) if absf(d) > 2.0 else 0
		await physics_frame
		if i == 16 and rise_to == INF:
			p.in_jump = false
		if not p.is_on_floor():
			airborne = true
		elif airborne:
			break
	_clear(p)
	await _frames(4)


## Repeated wall kicks toward `dir` until standing with the feet above `top_y`.
func _wall_climb(p, dir: int, top_y: float, frames := 420) -> bool:
	p.in_dir = dir
	var hold := 0
	for i in frames:
		await physics_frame
		if p.is_on_floor() and p.global_position.y < top_y:
			break
		if hold > 0:
			hold -= 1
			if hold == 0:
				p.in_jump = false
		elif p.wall_dir != 0 or p.is_on_floor():
			p.in_jump = true
			hold = 10
	_clear(p)
	await _frames(4)
	return p.is_on_floor() and p.global_position.y < top_y


## A dash jump toward `dir` from where the body stands: dash, jump on the next frame,
## keep the direction. `extra` runs once in the air after `extra_at` frames (air dash,
## hover, glide).
func _dash_jump(p, dir: int, extra := "", extra_at := 10, frames := 90) -> void:
	p.in_dir = dir
	p.in_dash = true
	await _frames(2)
	p.in_jump = true
	for i in frames:
		await physics_frame
		if i == extra_at and extra != "":
			match extra:
				"air_dash":
					p.in_dash = false
					await physics_frame
					p.in_dash = true
				"hover":
					p.in_jump = false
					await physics_frame
					p.in_jump = true
				"air_dash_hover":
					p.in_dash = false
					await physics_frame
					p.in_dash = true
					await _frames(14)
					p.in_jump = false
					await physics_frame
					p.in_jump = true
		if i > 4 and p.is_on_floor():
			break
		if p.state == Player.State.DEAD:
			break
	_clear(p)
	await _frames(6)


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage(true)
	await _frames(2)
	_check(lv.meta.get("id") == "pulse_cicada" and lv.meta.get("name") == "PULSE CICADA" and lv.meta.get("order") == "6"
			and lv.meta.get("boss") == "res://scripts/enemies/pulse_cicada.gd" and lv.meta.get("weapon") == "pulse_ring"
			and lv.meta.get("desc") == "초고압 송전 기지 · 약점 CORE DRILL",
			"header values kept (id, name, desc, order, boss, weapon)")
	_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
	_check(lv.width == 200 and lv.height == 44, "200 x 44 (%d x %d)" % [lv.width, lv.height])
	var parts := []
	var tanks := []
	for c in lv.entities():
		if c is Pickup:
			if c.kind == "hp":
				tanks.append(c.pickup_id)
			else:
				parts.append(c.part_id)
	tanks.sort()
	parts.sort()
	_check(parts == ["boost_1", "defense_1"], "two capsule halves: boost_1, defense_1 (%s)" % str(parts))
	_check(tanks == ["pulse_cicada_alcove", "pulse_cicada_transformer"], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(lv.breakables.size() == 3, "three cracks: breaker panel, vault plug, bay side crack (%d)" % lv.breakables.size())
	_check(lv.checkpoints.size() == 7, "7 checkpoints (%d)" % lv.checkpoints.size())
	var three := 0
	for l in lv.lasers:
		if l.segments.size() == 3:
			three += 1
	_check(three >= 1 and lv.lasers.size() >= 12, "beams: %d emitters, the mirror U-beam has 3 segments" % lv.lasers.size())
	_check(lv.persist_groups.has("d") and lv.persist_groups.has("e") and lv.persist_groups.has("f")
			and not lv.persist_groups.has("c") and not lv.persist_groups.has("h"),
			"shortcut groups d, e, f persist; the nook and vault exits do not")
	await _free(lv)
	_done += 1


# --- boost_1: type E + T ---------------------------------------------------------------------------

## From the firing floor edge: break the panel, then the 7-tile dash jump at -2 into the
## nook and a walk to the capsule. Returns [broke, got].
func _boost_attempt_key(p, lv, how: String) -> Array:
	var pk = _pickup(lv, "boost_1")
	var got := _got(pk)
	# Stand at the very edge of the firing floor (the body overhangs it by a few px).
	await _walk_to(p, FIRING.x * T + 1.0, 60)
	await _face(p, -1)
	if how == "drill":
		await _drill_shot(p)
	else:
		await _charge_shot(p)
	var broke: bool = _crack_at(lv, Vector2i(66, 12)) == null
	if broke:
		await _walk_to(p, FIRING.x * T + 3.0, 60)
		await _dash_jump(p, -1)
		p.in_dir = -1
		for i in 120:
			await physics_frame
			if got[0]:
				break
		_clear(p)
	return [broke, got[0]]


func test_boost_keys() -> void:
	for armor in ["brave", "defense"]:
		var lv = _stage()
		var p = await _player(lv, FIRING, ["ix"], armor)
		var r := await _boost_attempt_key(p, lv, "charge")
		_check(r[0], "boost_1 key IX_%s: a full charge from the firing floor breaks the breaker panel" % armor.to_upper())
		_check(r[1], "boost_1 key IX_%s: dash-jumps the pit into the nook and takes the capsule (cell %s)" % [armor.to_upper(), _cell_of(p)])
		await _free(lv)
	var lv2 = _stage()
	var p2 = await _player(lv2, FIRING, ["ix"])
	var r2 := await _boost_attempt_key(p2, lv2, "drill")
	_check(r2[0], "boost_1 key IX_DRILL: Core Drill reaches the panel from the firing floor edge (112 px)")
	_check(r2[1], "boost_1 key IX_DRILL: dash-jumps the pit into the nook and takes the capsule (cell %s)" % _cell_of(p2))
	await _free(lv2)
	_done += 1


## Every shot a configuration has, dash at the face, jumps and kicks at it, special held.
func _non_key_attempts(p, dir: int) -> void:
	await _face(p, dir)
	await _charge_shot(p)
	if p.character == "ix" and p.weapons.size() > 1:
		for wi in p.weapons.size():
			if wi == 0 or p.weapons[wi] == "core_drill":
				continue
			p.weapon_index = wi
			await _frames(10)
			p.in_shoot = true
			await _frames(2)
			p.in_shoot = false
			await _frames(30)
		p.weapon_index = 0
	p.in_dir = dir
	p.in_dash = true
	await _frames(30)
	p.in_dash = false
	for k in 6:
		p.in_jump = true
		await _frames(14)
		p.in_jump = false
		await _frames(4)
	p.in_special = true
	p.in_jump = true
	await _frames(30)
	_clear(p)
	await _frames(40)


func test_boost_non_keys() -> void:
	var nook := Rect2(60.0 * T, 9.0 * T, 7.0 * T, 8.0 * T)
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["echo", ""], ["sable", ""]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, FIRING, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		var got := _got(_pickup(lv, "boost_1"))
		var inside := [false]
		var track := func():
			if nook.has_point(p.global_position - Vector2(0, 4)):
				inside[0] = true
		physics_frame.connect(track)
		if cfg[0] == "sable":
			p.attack.style = 1
			await _face(p, -1)
			await _saber_combo(p)
			await _frames(20)
			p.in_dir = -1
			await _frames(4)
			_clear(p)
			await _saber_combo(p)
			await _frames(20)
		if cfg[0] == "echo":
			# ECHO hovers out over the pit to the face and fires at it.
			await _dash_jump(p, -1, "hover", 12, 50)
		await _non_key_attempts(p, -1)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(_crack_at(lv, Vector2i(66, 12)) != null and not got[0] and not inside[0] and not lv.open_groups.has("c"),
				"boost_1 non-key %s: the panel stands, the capsule is untouched, the body never in the nook" % name)
		await _free(lv)
	# SABLE from the gallery floor right under the nook: crush and air slashes reach 74 px
	# up, the panel's bottom is 112 px above her feet; the hatch switch reacts to bodies.
	var lv3 = _stage()
	var p3 = await _player(lv3, GALLERY_UNDER_NOOK, ["sable"])
	p3.attack.style = 1
	for dir in [-1, 1]:
		await _face(p3, dir)
		await _saber_combo(p3)
		await _frames(20)
		p3.in_jump = true
		await _frames(10)
		p3.in_shoot = true
		await _frames(3)
		p3.in_shoot = false
		await _frames(30)
		p3.in_jump = false
		await _frames(30)
	_check(_crack_at(lv3, Vector2i(66, 12)) != null and not lv3.open_groups.has("c"),
			"boost_1 non-key SABLE from the gallery floor under the nook: panel and hatch stay shut")
	await _free(lv3)
	# Full-core specials and tag swaps from the firing floor edge.
	var specials := [["boost drive", ["ix"], "boost"], ["ultimate nova", ["ix"], "ultimate"],
			["ranger snipe", ["ix"], "ranger"], ["IX+ECHO tag mid-dash", ["ix", "echo"], "neutral"],
			["IX+SABLE tag", ["ix", "sable"], "neutral"]]
	for sp in specials:
		var lv = _stage()
		var p = await _player(lv, FIRING, sp[1], sp[2])
		var got := _got(_pickup(lv, "boost_1"))
		var inside := [false]
		var track := func():
			if nook.has_point(p.global_position - Vector2(0, 4)):
				inside[0] = true
		physics_frame.connect(track)
		await _face(p, -1)
		for k in 3:
			p.set_core(100.0)
			p.swap_cooldown = 0.0
			p.in_dir = -1
			if sp[1].size() > 1:
				p.in_tag = true
				await _frames(3)
				p.in_tag = false
			p.in_special = true
			await _frames(4)
			p.in_special = false
			p.in_shoot = true
			await _frames(3)
			p.in_shoot = false
			await _frames(50)
			_clear(p)
			# back onto the firing floor if the special moved the body
			p.global_position = Vector2(FIRING.x * T + T / 2.0 + 16.0, (FIRING.y + 1) * T - 1.0)
			p.velocity = Vector2.ZERO
			await _frames(10)
		physics_frame.disconnect(track)
		_check(_crack_at(lv, Vector2i(66, 12)) != null and not got[0] and not inside[0],
				"boost_1 non-key %s at full core: the panel stands, the capsule is untouched" % sp[0])
		await _free(lv)
	_done += 1


# --- defense_1: type A + G (and J, and the drill riser) -------------------------------------------------

## The band: from the take-off corridor run west, dash jump off the lip with `extra`, keep
## going west. Returns [crossed alive, died, got].
func _band_attempt(lv, p, extra: String, extra_at: int) -> Array:
	var got := _got(_pickup(lv, "defense_1"))
	p.god_mode = false
	await _walk_to(p, 30.0 * T + 6.0, 120)
	await _dash_jump(p, -1, extra, extra_at, 120)
	# Standing alive on feet row 35 west of the take-off can only be the landing (the band's
	# floor row is the kill zone; its bed is a row lower).
	var crossed: bool = p.state != Player.State.DEAD and p.is_on_floor() and p.global_position.x < BAND_WEST_X + 6.0 \
			and absf(p.global_position.y - 36.0 * T) < 2.0
	if crossed:
		p.god_mode = true
		await _walk_to(p, 10.0 * T + 8.0, 240)
		await _frames(10)
	return [crossed, p.state == Player.State.DEAD, got[0]]


func test_vault_band_keys() -> void:
	var keys := [["ECHO_HOVER", ["echo"], "neutral", "hover", 12], ["IX_BOOST", ["ix"], "boost", "air_dash", 8],
			["IX_ULT", ["ix"], "ultimate", "air_dash_hover", 8]]
	for k in keys:
		var lv = _stage()
		var p = await _player(lv, TAKEOFF, k[1], k[2])
		var r := await _band_attempt(lv, p, k[3], k[4])
		_check(r[0], "defense_1 key %s: crosses the 10-tile hover band alive (cell %s)" % [k[0], _cell_of(p)])
		_check(r[2], "defense_1 key %s: walks on to the capsule" % k[0])
		await _free(lv)
	_done += 1


func test_vault_breaker_keys() -> void:
	# SABLE: the crush (style 1) in the bay under the plug breaks it (the side crack beside
	# it sits in the same box and may go too: both are her keys).
	var lv = _stage()
	var p = await _player(lv, BAY_UNDER_PLUG, ["sable"])
	var got := _got(_pickup(lv, "defense_1"))
	p.attack.style = 1
	await _face(p, -1)
	await _saber_combo(p)
	await _frames(20)
	var plug: bool = _crack_at(lv, Vector2i(6, 36)) == null
	_check(plug, "defense_1 key SABLE: the crush breaks the ceiling plug from the bay floor (side crack %s)"
			% ("broken too" if _crack_at(lv, Vector2i(5, 38)) == null else "standing"))
	await _free(lv)
	# After the plug breaks, anyone climbs the hole: the side crack left standing as the
	# kick wall, IX neutral kicks up it through the hole into the vault.
	lv = _stage()
	p = await _player(lv, BAY_UNDER_PLUG, ["sable"])
	got = _got(_pickup(lv, "defense_1"))
	_crack_at(lv, Vector2i(6, 36)).break_wall()
	await _frames(10)
	p.global_position.x = 6.0 * T + 6.0
	var up := await _wall_climb(p, -1, VAULT_FLOOR_Y + 1.0)
	_check(up, "defense_1 plug hole: SABLE kicks up the side crack's face through the hole into the vault (cell %s)" % _cell_of(p))
	await _hop_to(p, 9.0 * T + 8.0)
	await _walk_to(p, 10.0 * T + 8.0, 200)
	await _frames(10)
	_check(got[0], "defense_1 key SABLE: takes the capsule")
	await _free(lv)
	# IX Brave / Defense charge and Core Drill: the side crack, then the riser.
	for k in [["IX_BRAVE", "brave", "charge"], ["IX_DEFENSE", "defense", "charge"], ["IX_DRILL", "neutral", "drill"]]:
		lv = _stage()
		p = await _player(lv, BAY_EAST, ["ix"], k[1])
		got = _got(_pickup(lv, "defense_1"))
		await _face(p, -1)
		if k[2] == "drill":
			await _walk_to(p, 7.0 * T + 8.0, 60)
			await _face(p, -1)
			await _drill_shot(p)
		else:
			await _charge_shot(p)
		var broke: bool = _crack_at(lv, Vector2i(5, 38)) == null
		_check(broke, "defense_1 key %s: breaks the bay's side crack" % k[0])
		# Into the riser: walk west, hop onto the step, jump up through the opening and
		# step onto the vault floor beside it.
		await _walk_to(p, 5.0 * T + 8.0, 120)
		await _hop_to(p, 4.0 * T)
		await _walk_to(p, 4.0 * T, 30)   # under the opening, clear of its east lip
		var on_step := _cell_of(p)
		await _hop_to(p, 5.0 * T + 8.0, VAULT_FLOOR_Y - 2.0)
		if not (p.is_on_floor() and p.global_position.y <= VAULT_FLOOR_Y + 1.0):
			print("    riser debug %s: on the step at %s, ended at %s" % [k[0], on_step, _cell_of(p)])
		var inside: bool = p.is_on_floor() and p.global_position.y <= VAULT_FLOOR_Y + 1.0
		_check(inside, "defense_1 key %s: climbs the riser into the vault (cell %s)" % [k[0], _cell_of(p)])
		await _walk_to(p, 10.0 * T + 8.0, 200)
		await _frames(10)
		_check(got[0], "defense_1 key %s: takes the capsule" % k[0])
		await _free(lv)
	_done += 1


func test_vault_non_keys() -> void:
	# The band: IX neutral and Ranger dash jump with everything they have.
	for armor in ["neutral", "ranger"]:
		for extra in ["", "air_dash", "hover"]:
			var lv = _stage()
			var p = await _player(lv, TAKEOFF, ["ix"], armor)
			var r := await _band_attempt(lv, p, extra, 8)
			_check(not r[0] and not r[2], "defense_1 non-key IX %s (dash jump%s): never lands across the band alive (%s)"
					% [armor, (" + " + extra) if extra != "" else "", "died in it" if r[1] else "stopped at %s" % _cell_of(p)])
			await _free(lv)
	# The bay: IX neutral and Ranger shoot both cracks with every weapon but the drill and
	# kick up every face; the body never reaches the vault floor.
	for armor in ["neutral", "ranger"]:
		var lv = _stage()
		var p = await _player(lv, BAY_EAST, ["ix"], armor)
		p.weapons = ["buster"] + WeaponShot.ORDER
		var got := _got(_pickup(lv, "defense_1"))
		var high := [false]
		var track := func():
			if p.global_position.y <= VAULT_FLOOR_Y + 1.0 and p.global_position.x < 17.0 * T:
				high[0] = true
		physics_frame.connect(track)
		await _non_key_attempts(p, -1)
		p.global_position = Vector2(BAY_UNDER_PLUG.x * T + 8.0, (BAY_UNDER_PLUG.y + 1) * T - 1.0)
		p.velocity = Vector2.ZERO
		await _frames(4)
		# up at the plug: shots fired with the head against it, then kicks on the bay wall
		for k in 4:
			p.in_jump = true
			await _frames(8)
			p.in_shoot = true
			await _frames(2)
			p.in_shoot = false
			await _frames(20)
			p.in_jump = false
			await _frames(10)
		await _wall_climb(p, -1, VAULT_FLOOR_Y + 1.0, 240)
		physics_frame.disconnect(track)
		_check(_crack_at(lv, Vector2i(6, 36)) != null and _crack_at(lv, Vector2i(5, 38)) != null and not got[0] and not high[0],
				"defense_1 non-key IX %s in the bay: plug and side crack stand, the body never reaches the vault" % armor)
		await _free(lv)
	_done += 1


# --- transformer tank: type F ------------------------------------------------------------------------

func test_transformer_crawl() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, PIPE_WEST, [ch])
		var got := _got(_pickup(lv, "pulse_cicada_transformer"))
		p.in_dir = 1
		await _frames(90)
		p.in_dash = true
		await _frames(30)
		_clear(p)
		await _frames(10)
		_check(not got[0] and p.global_position.x < 74.0 * T + 2.0,
				"transformer: %s at full size stops at the pipe mouth (x %.1f)" % [ch.to_upper(), p.global_position.x])
		await _free(lv)
	var lv2 = _stage()
	var p2 = await _player(lv2, PIPE_WEST, ["echo"])
	var got2 := _got(_pickup(lv2, "pulse_cicada_transformer"))
	var small: bool = p2.set_mini(true)
	p2.in_dir = 1
	for i in 240:
		await physics_frame
		if got2[0]:
			break
	_clear(p2)
	_check(small and got2[0], "transformer key ECHO_CRAWL: the crawler passes the pipe and takes the tank")
	await _free(lv2)
	_done += 1


# --- the feeder shortcut ------------------------------------------------------------------------------

## True while the gate covering `cell` is shut (gates are their own bodies, not tiles).
func _gate_solid(lv, cell: Vector2i) -> bool:
	var pt := Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)
	for g in lv.gates:
		if g.rect.has_point(pt):
			return not g.is_open
	return false


func test_shortcut_gates() -> void:
	var lv = _stage(true)
	await _frames(2)
	_check(_gate_solid(lv, Vector2i(104, 33)) and _gate_solid(lv, Vector2i(107, 33)) and _gate_solid(lv, Vector2i(110, 33)),
			"gates R, U, X fill the feeder duct on a first visit")
	var trips := [["S1", Vector2i(44, 21), "d", Vector2i(104, 33)], ["S2", Vector2i(97, 21), "e", Vector2i(107, 33)],
			["S3", Vector2i(160, 35), "f", Vector2i(110, 33)]]
	for tr in trips:
		var p = await _player(lv, tr[1], ["ix"])
		var target: float = (46.0 if tr[0] == "S1" else (95.0 if tr[0] == "S2" else 158.0)) * T + 8.0
		await _walk_to(p, target, 120)
		await _frames(20)
		_check(lv.open_groups.has(tr[2]) and not _gate_solid(lv, tr[3]),
				"touching %s opens group %s and its duct gate %s" % [tr[0], tr[2], tr[3]])
		p.queue_free()
		await _frames(2)
	_check(lv.persist_groups.has("d") and lv.persist_groups.has("e") and lv.persist_groups.has("f"), "groups d, e, f are persist")
	var cut: int = lv.lasers.filter(func(l): return l.cut).size()
	_check(cut == 2, "S1 also switched the gallery's two cut=d beams off for good (%d cut)" % cut)
	await _free(lv)
	_done += 1


# --- ANY routes: replayed on the real bodies ------------------------------------------------------------

func _replay_to(target: Vector2i, start: Vector2i, id: String, ch: String) -> Dictionary:
	var metrics: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_metrics.json"))
	var phys = Physics.new(metrics)
	var m = LevelMap.load_file(PATH)
	var ck = Checks.new(m, metrics, phys, {"tree": self})
	var res: Dictionary = ck.solve(Config.min_with([]), {}, [start], {"persist_open": false})
	var tn: int = res.planner.node_touching(res, [target], true)
	if tn < 0:
		tn = res.planner.node_touching(res, [target])
	if tn < 0:
		return {"ok": false, "log": ["BASIC_MIN finds no route from %s to %s" % [start, target]], "route": []}
	var route: Array = res.planner.route(res, tn)
	_forget_groups()
	var rp = Replay.new()
	rp.setup(self, PATH, "pulse_cicada", {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
	var pk = _pickup(rp.lv, id)
	if pk != null:
		pk.collected.connect(func(_p): rp.fired = "reward")
	var r: Dictionary = await rp.run(route, [target])
	rp.teardown()
	await _frames(2)
	r["route"] = route
	return r


func test_alcove_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(Vector2i(162, 13), Vector2i(144, 9), "pulse_cicada_alcove", ch)
		_check(r.ok, "pulse_cicada_alcove (ANY): %s drops from CP4 to the east landing and hops into the alcove (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


# --- the default road ------------------------------------------------------------------------------------
## Each body walks right from CP1, jumping only where a wall stops it (the dais, the
## curbs), for 14 s: the one-way hatches and the tunnel lid hold, so it never drops into
## the hall or the tunnel; it touches S1 on the dais and ends at tower 1's foot, stopped
## in the feeder duct by gate U (S2 is up the climb).
func test_default_road() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, Vector2i(41, 23), [ch])
		var lower := [false]
		var hold := 0
		for i in 840:
			p.in_dir = 1
			if hold > 0:
				hold -= 1
				if hold == 0:
					p.in_jump = false
			elif p.is_on_floor() and p.is_on_wall():
				p.in_jump = true
				hold = 14
			await physics_frame
			var c := _cell_of(p)
			if c.x < 73 and c.y >= 28:
				lower[0] = true
		_clear(p)
		await _frames(20)
		var c := _cell_of(p)
		# S1 lies on the dais of this road, so gate R is open: the body stops at gate U.
		_check(not lower[0] and c.x >= 81 and c.x <= 106 and c.y >= 35 and p.is_on_floor() and lv.open_groups.has("d"),
				"default road: %s walks from CP1 over S1, through the gallery and the stairwell to tower 1's foot and the duct (cell %s)" % [ch.to_upper(), c])
		await _free(lv)
	_done += 1


# --- respawn safety: standing on each checkpoint with every enemy and device live -----------------------

func test_checkpoint_idle() -> void:
	for c in CHECKPOINTS:
		_forget_groups()
		var lv = Level.new()
		lv.stage_id = "pulse_cicada"
		lv.condition = func(_req): return false
		root.add_child(lv)
		lv.load_from_file(PATH)
		var p = await _player(lv, c, ["ix"])
		p.god_mode = false
		var hp0: int = p.hp
		await _frames(360)
		_check(p.hp == hp0, "checkpoint %s: 6 s idle with enemies, beams and floors live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_pulse_cicada_test.gd -- --capture=/abs/dir [--view=2940x1846]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD)
## with IX standing at each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_yard_start", Vector2i(6, 23)], ["z1_yard_plinth", Vector2i(22, 20)], ["cp1_gallery_mouth", Vector2i(41, 23)],
	["z2_gallery_dais", Vector2i(46, 21)], ["z2_gallery_beams", Vector2i(58, 23)], ["z2_nook_teaser", Vector2i(63, 23)],
	["z2_ubeam", Vector2i(70, 23)], ["z2_stairwell", Vector2i(75, 27)], ["z2_hall_west", Vector2i(46, 35)],
	["z2_hall_floors", Vector2i(60, 34)], ["z2_hall_block", Vector2i(77, 32)], ["vault_tell_hall", Vector2i(47, 35)],
	["vault_band_takeoff", Vector2i(32, 35)], ["vault_band_landing", Vector2i(18, 35)], ["vault_inside", Vector2i(10, 35)],
	["vault_tunnel", Vector2i(30, 40)], ["vault_bay", Vector2i(9, 40)], ["transformer_pipe", Vector2i(77, 35)],
	["z3_tower_foot_cp2", Vector2i(84, 36)], ["z3_climb_low", Vector2i(91, 30)], ["z3_landing_cp3", Vector2i(99, 21)],
	["z3_climb_high", Vector2i(91, 12)], ["breaker_firing_floor", Vector2i(76, 14)], ["breaker_nook", Vector2i(62, 16)],
	["z3_top_exit", Vector2i(101, 8)], ["z4_wire_car", Vector2i(108, 8)], ["z4_pylon_cp3b", Vector2i(120, 8)],
	["z4_wire_holos", Vector2i(132, 8)], ["z4_trench_west", Vector2i(114, 35)], ["z4_trench_east", Vector2i(130, 35)],
	["z4_duct_gates", Vector2i(112, 35)], ["cp5_trench", Vector2i(136, 35)], ["z5_tower2_cp4", Vector2i(144, 9)],
	["z5_landing_l2", Vector2i(155, 15)], ["alcove_inside", Vector2i(162, 13)], ["z5_landing_l3", Vector2i(146, 21)],
	["z5_l4_crossing", Vector2i(143, 27)], ["z5_bus", Vector2i(151, 29)], ["z5_s3", Vector2i(158, 35)],
	["z6_control_cp6", Vector2i(166, 35)],
]


func _capture(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var Gm = root.get_node("Game")
	Gm.save_enabled = false
	Gm._sortie_groups = {}
	Gm.data.erase("shortcuts")
	Gm.new_game()
	Gm.silent = true
	Gm.pin_window()
	Gm.apply_settings()
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(10)
	Gm.unlock_all()
	Gm.set_party(["ix", "sable"])
	main.start_stage("pulse_cicada")
	await _frames(40)
	var tag := "%dx%d" % [root.get_window().size.x, root.get_window().size.y]
	for sh in SHOTS:
		var p = main.player
		p.scripted = true
		p.god_mode = true
		_clear(p)
		p.global_position = Vector2(sh[1].x * T + T / 2.0, (sh[1].y + 1) * T - 1.0)
		p.velocity = Vector2.ZERO
		p.reset_physics_interpolation()
		var cam: Camera2D = p.get_viewport().get_camera_2d()
		if cam != null:
			cam.reset_smoothing()
		await _frames(45)
		RenderingServer.force_draw(false)
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(dir.path_join("pulse_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
