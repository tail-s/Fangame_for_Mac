extends SceneTree
## Solar Fennec (BIBLE 7.4, level redesign): stage-specific proofs on the REAL engine
## (level.gd + player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_solar_fennec_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsule, tank ids, cracks, checkpoints, devices,
##   the four cross-stage @alt placeholders);
## - defense_2 (type D + I, keys SABLE | IX_BRAVE | IX_DRILL | FLAG(cleared:cryo_narwhal)):
##   every key breaks the veiled crack from the niche, rides the riser into the exchanger
##   room and takes the capsule across the cold path; after the CRYO NARWHAL clear the
##   coolant duct is open and ECHO (no key at all) walks in from CP3; every non-key
##   configuration (IX in each other armor with every weapon, ECHO, ECHO crawling, SABLE in
##   the other styles, dash, wall kicks on the crack's face, full-core specials, tag swaps)
##   leaves the crack standing; the closed grille and the exit chute's crumble cap hold
##   against kicks and specials too;
## - solar_fennec_plug (type J, keys SABLE | IX_BRAVE | IX_DEFENSE | IX_DRILL): every key
##   breaks the ceiling plug from the bay and takes the tank; every non-key leaves it;
## - solar_fennec_cistern (type A, ANY): IX, SABLE and ECHO each reach the tank from CP1
##   along the validator's BASIC_MIN route, replayed by tools/levels/replay.gd;
## - the shortcut: gate Q is solid until a body touches switch J, group b is persist;
## - the default road: holding right from CP2 or CP2b ends on the receiver-shaft floor;
## - respawn safety: 6 s idle on every checkpoint with enemies and beams live.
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
const BlinkPlatform = preload("res://scripts/level/blink_platform.gd")
const Mover = preload("res://scripts/level/mover.gd")

const PATH := "res://levels/solar_fennec.txt"
const T := 16.0
const CRYO := "cleared:cryo_narwhal"
## defense_2, mouth A: feet cell in the veil niche (the crack c96-97 rows 18-20 on its
## west), and on the mouth-A ledge two tiles further east.
const NICHE := Vector2i(99, 20)
const LEDGE_A := Vector2i(101, 20)
const CRACK_FACE_X := 98.0 * T
## The exchanger room: the riser arrives on the east floor (feet 13, c90-93); the cold
## path's crumble steps (feet 12) and the capsule on the west floor.
const EAST_FLOOR := Vector2i(90, 13)
const STEPS := [Vector2i(87, 12), Vector2i(83, 12), Vector2i(79, 13)]
const CAPSULE := Vector2i(80, 13)
## Mouth B: the step block beside the grille (feet 12) and the grille's shaft-side face.
const STEP := Vector2i(100, 12)
const GRILLE_FACE_X := 100.0 * T
## The exit chute (c76-78 rows 15-17) seen from span 1 in the pump hall (feet 21).
const CHUTE_BELOW := Vector2i(77, 21)
## solar_fennec_plug: the bay's raised floor (feet 17) under the plug (c169-170, row 13).
const BAY := Vector2i(169, 17)
const BAY_EAST := Vector2i(171, 17)
const PLUG_Y := 14.0 * T   # the plug's underside
## Checkpoints, west to east.
const CPS := [Vector2i(40, 23), Vector2i(71, 19), Vector2i(102, 27), Vector2i(103, 13), Vector2i(130, 7),
		Vector2i(162, 7), Vector2i(138, 19), Vector2i(182, 19), Vector2i(194, 33)]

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
	# `-- --only=defense,plug` runs the tests whose names contain one of the words.
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var tests := ["test_contents", "test_defense_keys", "test_defense_non_keys", "test_defense_echo_crawl",
			"test_defense_other_faces", "test_defense_flag", "test_plug_keys", "test_plug_non_keys",
			"test_cistern_replay", "test_shortcut_gate", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_solar_fennec_test: %d passed, %d failed" % [_pass, _fail])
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

## The real stage, enemies removed and timed beams off (they would only add damage).
## `after`: the layout after the CRYO NARWHAL clear (the coolant duct open).
func _stage(keep_devices := false, after := false):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = "solar_fennec"
	lv.condition = func(req): return after and req == CRYO
	root.add_child(lv)
	lv.load_from_file(PATH)
	for c in lv.entities():
		if c.is_in_group("enemy"):
			c.free()
		elif not keep_devices and (c.get_script() == Laser or c.get_script() == ElectricFloor):
			c.set_physics_process(false)
	return lv


## Switch memory lives in the Game autoload (sortie) and in the SAVE (persist=1): a test
## must never write the player's save, and each stage starts with group b closed.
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


func _cell(p) -> Vector2i:
	return Vector2i(int(p.global_position.x / T), int((p.global_position.y - 1.0) / T))


func _pickup(lv, id: String):
	for c in lv.entities():
		if c is Pickup and (c.pickup_id == id or c.part_id == id):
			return c
	return null


## The cracked wall whose rect holds `cell` (null once it is broken).
func _crack_at(lv, cell: Vector2i):
	var pt := Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)
	for b in lv.breakables:
		if is_instance_valid(b) and not b.is_queued_for_deletion() and b.rect.has_point(pt):
			return b
	return null


func _defense_crack(lv):
	return _crack_at(lv, Vector2i(97, 19))


func _plug(lv):
	return _crack_at(lv, Vector2i(169, 13))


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


func _drill(p) -> void:
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _frames(60)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(40)


## A hop to a feet cell (a crumble step, a ledge): waits for a timed platform under it,
## dash-jumps long hops, steers onto the cell.
func _hop(lv, p, to: Vector2i) -> bool:
	var plat = _platform_at(lv, to)
	var feet_y := (to.y + 1) * T
	for k in 300:
		if plat is BlinkPlatform:
			if plat.solid and plat._time_left_on() >= 0.7:
				break
		elif plat is Mover:
			var cx: float = plat.position.x + plat.rect.size.x / 2.0
			if absf(cx - p.global_position.x) < 3.8 * T:
				break
		else:
			break
		await physics_frame
	var tx := to.x * T + T / 2.0
	if absf(tx - p.global_position.x) > 3.5 * T:
		p.in_dir = int(signf(tx - p.global_position.x))
		p.in_dash = true
		await physics_frame
	p.in_jump = true
	var air := 0
	for k in 120:
		if plat is Mover:
			tx = plat.position.x + plat.rect.size.x / 2.0
		var d: float = tx - p.global_position.x
		p.in_dir = 0 if absf(d) < 2.0 else int(signf(d))
		await physics_frame
		if k > 14:
			p.in_jump = false
		if not p.is_on_floor():
			air += 1
		elif air > 3:
			break
	_clear(p)
	await _frames(4)
	return p.is_on_floor() and absf(p.global_position.y - feet_y) < 6.0 and p.hp > 0


func _platform_at(lv, cell: Vector2i):
	var pt := Vector2(cell.x * T + T / 2.0, (cell.y + 1) * T + T / 2.0)
	for n in lv.get_children():
		if n is BlinkPlatform:
			for r in n.rects:
				if r.grow(0.5).has_point(pt):
					return n
		elif n is Mover:
			var sw: Rect2 = n.rect.grow_individual(n.amplitude, 0, n.amplitude, 0) if n.axis.x != 0.0 else n.rect
			if sw.grow(0.5).has_point(pt):
				return n
	return null


## From the broken crack: walk west into the riser's updraft, ride it up and step off onto
## the exchanger room's east floor. True when the body stands there.
func _ride_riser(p) -> bool:
	p.in_dir = -1
	for i in 400:
		await physics_frame
		if p.is_on_floor() and p.global_position.y < 14.0 * T + 1.0 and p.global_position.x < 94.0 * T:
			break
	_clear(p)
	await _frames(10)
	var c := _cell(p)
	return c.y == 13 and c.x >= 90 and c.x <= 93 and p.is_on_floor()


## The cold path from the east floor: the two crumble steps, then the west floor and the
## capsule. True when the capsule was taken.
func _cold_path(lv, p) -> bool:
	var cap = _pickup(lv, "defense_2")
	var got := [false]
	if cap != null:
		cap.collected.connect(func(_pk): got[0] = true)
	# Start from the east floor's west edge.
	p.in_dir = -1
	for i in 60:
		await physics_frame
		if p.global_position.x < EAST_FLOOR.x * T + 10.0:
			break
	_clear(p)
	await _frames(4)
	for to in STEPS:
		if not await _hop(lv, p, to):
			break
	p.in_dir = 1
	await _frames(10)
	_clear(p)
	await _frames(10)
	return got[0]


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage(true)
	await _frames(2)
	_check(lv.meta.get("id") == "solar_fennec" and lv.meta.get("name") == "SOLAR FENNEC" and lv.meta.get("order") == "3"
			and lv.meta.get("boss") == "res://scripts/enemies/solar_fennec.gd" and lv.meta.get("weapon") == "heat_mirage"
			and lv.meta.get("desc") == "사막 태양열 발전소 · 약점 GRAVITY WING",
			"header values kept (id, name, desc, order, boss, weapon)")
	_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
	var parts := []
	var tanks := []
	for c in lv.entities():
		if c is Pickup:
			if c.kind == "hp":
				tanks.append(c.pickup_id)
			else:
				parts.append(c.part_id)
	tanks.sort()
	_check(parts == ["defense_2"], "one capsule half: defense_2 (%s)" % str(parts))
	_check(tanks == ["solar_fennec_cistern", "solar_fennec_plug"], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(lv.breakables.size() == 2 and _defense_crack(lv) != null and _plug(lv) != null,
			"two cracked walls: the veiled crack and the ceiling plug (%d)" % lv.breakables.size())
	_check(lv.checkpoints.size() == CPS.size(), "%d checkpoints (%d)" % [CPS.size(), lv.checkpoints.size()])
	var mirrors := 0
	for y in lv.height:
		for x in lv.width:
			if lv.rows[y][x] == "/" or lv.rows[y][x] == "\\":
				mirrors += 1
	_check(mirrors >= 10 and lv.lasers.size() >= 20, "bent heat: %d mirrors, %d emitters" % [mirrors, lv.lasers.size()])
	_check(lv.switches.size() == 1 and lv.gates.size() == 1 and lv.persist_groups.has("b"),
			"one shortcut switch and gate, group b persist")
	_check(lv.width >= 200 and lv.width <= 230 and lv.height == 40, "size %d x %d (BIBLE 200-230 x 40)" % [lv.width, lv.height])
	_check(lv.is_solid(99, 11) and lv.has_boss() and lv.arenas.size() >= 1, "grille closed on a first visit, boss arena built")
	await _free(lv)
	# After the CRYO NARWHAL clear: the grille is open, the five optional vents are rock,
	# the rewards and the walked geometry are the same.
	var before = _stage(true)
	var after = _stage(true, true)
	await _frames(2)
	var diff := []
	for y in before.height:
		for x in before.width:
			if before.rows[y][x] != after.rows[y][x]:
				diff.append(Vector2i(x, y))
	var opened: bool = not after.is_solid(99, 10) and not after.is_solid(99, 11) and not after.is_solid(99, 12)
	_check(opened and diff.size() == 3 + 5, "after cryo: grille open (3 cells), 5 vents cooled to rock (%d cells differ)" % diff.size())
	_check(after.lasers.size() == before.lasers.size() - 5, "after cryo: 5 fewer emitters (%d -> %d)" % [before.lasers.size(), after.lasers.size()])
	await _free(before)
	await _free(after)
	_done += 1


# --- defense_2: type D (veiled crack) -----------------------------------------------------------------

func test_defense_keys() -> void:
	# SABLE: the crush (style 1), standing in the niche.
	var lv = _stage()
	var p = await _player(lv, NICHE, ["sable"])
	await _face(p, -1)
	p.attack.style = 1
	await _saber_combo(p)
	await _frames(20)
	var broke: bool = _defense_crack(lv) == null
	_check(broke, "defense_2 key SABLE: the crush breaks the veiled crack from the niche")
	var inside: bool = broke and await _ride_riser(p)
	_check(inside, "defense_2 key SABLE: rides the riser into the exchanger room (cell %s)" % _cell(p))
	_check(inside and await _cold_path(lv, p), "defense_2 key SABLE: crosses the cold path and takes the capsule (cell %s)" % _cell(p))
	await _free(lv)
	# IX with Brave: a full charge from the mouth-A ledge.
	lv = _stage()
	p = await _player(lv, LEDGE_A, ["ix"], "brave")
	await _face(p, -1)
	await _charge_shot(p)
	broke = _defense_crack(lv) == null
	_check(broke, "defense_2 key IX_BRAVE: a full charge breaks the crack from the ledge")
	inside = broke and await _ride_riser(p)
	_check(inside and await _cold_path(lv, p), "defense_2 key IX_BRAVE: riser, cold path, capsule (cell %s)" % _cell(p))
	await _free(lv)
	# IX with Core Drill.
	lv = _stage()
	p = await _player(lv, LEDGE_A, ["ix"])
	await _face(p, -1)
	await _drill(p)
	broke = _defense_crack(lv) == null
	_check(broke, "defense_2 key IX_DRILL: Core Drill breaks the crack (weapon %d)" % p.weapon_index)
	inside = broke and await _ride_riser(p)
	_check(inside and await _cold_path(lv, p), "defense_2 key IX_DRILL: riser, cold path, capsule (cell %s)" % _cell(p))
	await _free(lv)
	_done += 1


## One non-key attempt set against a face on the body's left: every shot it has (buster
## charge, every weapon but Core Drill), dash into the face, jumps and wall kicks on it,
## hover / special held.
func _non_key_attempts(p, dir := -1) -> void:
	await _face(p, dir)
	await _charge_shot(p)
	if "weapons" in p and p.weapons.size() > 1:
		for wi in p.weapons.size():
			if p.weapons[wi] == "core_drill" or wi == 0:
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


## Full-core specials and tag swaps against a face: Boost Drive and Ultimate Nova with a
## dash chain, Ranger's snipe, IX tagging ECHO in mid-dash (with and without Boost).
const SPECIALS := [["boost drive", ["ix"], "boost"], ["ultimate nova", ["ix"], "ultimate"],
		["ranger snipe", ["ix"], "ranger"], ["IX+ECHO tag mid-dash", ["ix", "echo"], "neutral"],
		["IX boost+ECHO tag with special", ["ix", "echo"], "boost"]]


func _special_attempts(p, dir := -1) -> Array:
	var a0 := [p.active]
	var swaps := [0]
	var used := [0]
	var track := func():
		if p.active != a0[0]:
			swaps[0] += 1
			a0[0] = p.active
		if p.core < 50.0:
			used[0] += 1
	physics_frame.connect(track)
	await _face(p, dir)
	for k in 4:
		p.set_core(100.0)
		p.swap_cooldown = 0.0
		p.in_dir = dir
		p.in_dash = true
		await _frames(6)
		if p.party.size() > 1:
			p.in_tag = true
			await _frames(3)
			p.in_tag = false
		p.in_special = true
		await _frames(4)
		p.in_special = false
		p.in_shoot = true
		await _frames(3)
		p.in_shoot = false
		await _frames(24)
		p.in_dash = false
		p.in_jump = true
		await _frames(12)
		p.in_jump = false
		await _frames(40)
	_clear(p)
	await _frames(60)
	physics_frame.disconnect(track)
	return [swaps[0], used[0]]


func test_defense_non_keys() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["echo", ""],
			["sable", "flash"], ["sable", "counter"]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, NICHE, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		if cfg[0] == "sable":
			p.attack.style = 0 if cfg[1] == "flash" else 2
		var cap = _pickup(lv, "defense_2")
		var got := [false]
		cap.collected.connect(func(_pk): got[0] = true)
		# Leftmost x the body reaches at the crack's rows (feet rows 18-20).
		var min_x := [INF]
		var track := func():
			if p.global_position.y > 18.0 * T and p.global_position.y < 21.0 * T + 1.0:
				min_x[0] = minf(min_x[0], p.global_position.x)
		physics_frame.connect(track)
		await _non_key_attempts(p)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		if cfg[0] == "sable":
			_check(_defense_crack(lv) != null, "defense_2: SABLE %s style alone does not break the crack (crush is the key)" % cfg[1])
		else:
			_check(_defense_crack(lv) != null and not got[0] and min_x[0] > CRACK_FACE_X - 1.0,
					"defense_2 non-key %s: crack stands, capsule untouched, body never past the face (min x %.1f, face %.1f)" % [name, min_x[0], CRACK_FACE_X])
		await _free(lv)
	for sp in SPECIALS:
		var lv = _stage()
		var p = await _player(lv, NICHE, sp[1], sp[2])
		var cap = _pickup(lv, "defense_2")
		var got := [false]
		cap.collected.connect(func(_pk): got[0] = true)
		var min_x := [INF]
		var track := func():
			if p.global_position.y > 18.0 * T and p.global_position.y < 21.0 * T + 1.0:
				min_x[0] = minf(min_x[0], p.global_position.x)
		physics_frame.connect(track)
		var r: Array = await _special_attempts(p)
		physics_frame.disconnect(track)
		var acted: bool = r[0] > 0 if sp[1].size() > 1 else r[1] > 0
		_check(acted and _defense_crack(lv) != null and not got[0] and min_x[0] > CRACK_FACE_X - 1.0,
				"defense_2 non-key %s at full core: %s, crack stands (min x %.1f, face %.1f)"
				% [sp[0], ("%d tag swaps" % r[0]) if sp[1].size() > 1 else ("special fired (core spent %d frames)" % r[1]), min_x[0], CRACK_FACE_X])
		await _free(lv)
	_done += 1


## ECHO's crawler (10 x 12) in the niche: no 1-tile gap leads past the crack.
func test_defense_echo_crawl() -> void:
	var lv = _stage()
	var p = await _player(lv, NICHE, ["echo"])
	var small: bool = p.set_mini(true)
	var min_x := [INF]
	var track := func(): min_x[0] = minf(min_x[0], p.global_position.x)
	physics_frame.connect(track)
	p.in_dir = -1
	await _frames(90)
	p.in_dash = true
	await _frames(30)
	p.in_dash = false
	await _frames(30)
	physics_frame.disconnect(track)
	_clear(p)
	await _frames(10)
	_check(small and p.mini, "ECHO is in the crawler form")
	_check(_defense_crack(lv) != null and min_x[0] <= CRACK_FACE_X + 10.0 and min_x[0] > CRACK_FACE_X - 1.0,
			"defense_2 non-key ECHO crawler: walks and dashes up to the crack and stops there (min x %.1f, face %.1f)" % [min_x[0], CRACK_FACE_X])
	await _free(lv)
	_done += 1


## The room's other faces on a first visit: the closed grille beside CP3 (attacked from the
## step) and the exit chute's crumble cap (attacked from span 1 in the pump hall) hold
## against every non-key and against kicks, dashes and full-core specials.
func test_defense_other_faces() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ultimate"], ["echo", ""]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, STEP, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		var min_x := [INF]
		var track := func():
			if p.global_position.y > 10.0 * T and p.global_position.y < 13.0 * T + 1.0:
				min_x[0] = minf(min_x[0], p.global_position.x)
		physics_frame.connect(track)
		await _non_key_attempts(p)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(lv.is_solid(99, 11) and min_x[0] > GRILLE_FACE_X - 1.0,
				"grille (first visit) vs %s: closed, body never past it (min x %.1f, face %.1f)" % [name, min_x[0], GRILLE_FACE_X])
		await _free(lv)
	for sp in SPECIALS:
		var lv = _stage()
		var p = await _player(lv, STEP, sp[1], sp[2])
		var min_x := [INF]
		var track := func():
			if p.global_position.y > 10.0 * T and p.global_position.y < 13.0 * T + 1.0:
				min_x[0] = minf(min_x[0], p.global_position.x)
		physics_frame.connect(track)
		await _special_attempts(p)
		physics_frame.disconnect(track)
		_check(min_x[0] > GRILLE_FACE_X - 1.0, "grille (first visit) vs %s: body never past it (min x %.1f)" % [sp[0], min_x[0]])
		await _free(lv)
	# The chute: jumps, kicks and specials from span 1 never lift a body past the cap.
	for cfg in [["ix", "boost"], ["sable", "neutral"], ["echo", ""]]:
		var lv = _stage()
		var p = await _player(lv, CHUTE_BELOW, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		var min_y := [INF]
		var track := func(): min_y[0] = minf(min_y[0], p.global_position.y)
		physics_frame.connect(track)
		for k in 8:
			p.set_core(100.0)
			p.in_dir = -1 if k % 2 == 0 else 1
			p.in_jump = true
			await _frames(16)
			p.in_jump = false
			p.in_special = true
			await _frames(20)
			p.in_special = false
			await _frames(20)
		_clear(p)
		await _frames(30)
		physics_frame.disconnect(track)
		_check(min_y[0] > 15.0 * T, "exit chute vs %s: the crumble cap holds from below (highest feet y %.1f, cap %.1f)" % [cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else ""), min_y[0], 15.0 * T])
		await _free(lv)
	_done += 1


# --- defense_2: type I (coolant duct after the CRYO NARWHAL clear) ------------------------------------

## After the clear the grille is open: ECHO (no breaker, no key) walks from CP3 onto the
## step, through the duct into the exchanger room, and takes the capsule.
func test_defense_flag() -> void:
	var lv = _stage(false, true)
	var p = await _player(lv, Vector2i(103, 13), ["echo"])
	p.in_dir = -1
	for i in 30:
		await physics_frame
	p.in_jump = true
	await _frames(10)
	p.in_jump = false
	for i in 200:
		await physics_frame
		if p.is_on_floor() and p.global_position.x < 94.0 * T and p.global_position.y < 14.0 * T + 1.0:
			break
	_clear(p)
	await _frames(10)
	var c := _cell(p)
	var inside: bool = c.y == 13 and c.x >= 90 and c.x <= 93
	_check(inside, "defense_2 FLAG(cleared:cryo_narwhal): ECHO walks from CP3 through the open grille into the room (cell %s)" % c)
	_check(inside and await _cold_path(lv, p), "defense_2 FLAG: ECHO crosses the cold path and takes the capsule (cell %s)" % _cell(p))
	await _free(lv)
	_done += 1


# --- solar_fennec_plug: type J ---------------------------------------------------------------------

## From the bay: after the plug is broken, jump straight up into the hole; the tank sits in
## the cavity right over the plug's east cell, so the head takes it at the top of the jump.
func _plug_enter(lv, p) -> bool:
	var tank = _pickup(lv, "solar_fennec_plug")
	var got := [false]
	if tank != null:
		tank.collected.connect(func(_pk): got[0] = true)
	for k in 3:
		p.global_position = Vector2(BAY.x * T + T, (BAY.y + 1) * T - 1.0)
		p.velocity = Vector2.ZERO
		await _frames(6)
		p.in_jump = true
		await _frames(30)
		p.in_jump = false
		await _frames(20)
		if got[0]:
			break
	_clear(p)
	return got[0]


func test_plug_keys() -> void:
	var lv = _stage()
	var p = await _player(lv, BAY, ["sable"])
	await _face(p, 1)
	p.attack.style = 1
	await _saber_combo(p)
	await _frames(20)
	var broke: bool = _plug(lv) == null
	_check(broke, "plug key SABLE: the crush breaks the ceiling plug from the bay floor")
	_check(broke and await _plug_enter(lv, p), "plug key SABLE: jumps into the cavity and takes the tank")
	await _free(lv)
	for armor in ["brave", "defense"]:
		lv = _stage()
		p = await _player(lv, BAY, ["ix"], armor)
		p.in_up = true
		p.in_jump = true
		await _frames(10)
		p.in_jump = false
		p.in_shoot = true
		await _frames(90)
		p.in_jump = true
		await _frames(8)
		p.in_shoot = false
		await _frames(30)
		_clear(p)
		await _frames(30)
		broke = _plug(lv) == null
		_check(broke, "plug key IX_%s: a full charge from a jump breaks the plug" % armor.to_upper())
		_check(broke and await _plug_enter(lv, p), "plug key IX_%s: takes the tank" % armor.to_upper())
		await _free(lv)
	lv = _stage()
	p = await _player(lv, BAY, ["ix"])
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _frames(60)
	for k in 8:
		p.global_position = Vector2((BAY.x + (k % 2)) * T + T / 2.0, (BAY.y + 1) * T - 1.0)
		await _face(p, 1 if k % 4 < 2 else -1)
		p.in_up = true
		p.in_jump = true
		await _frames(14 + 3 * (k / 2))
		p.in_shoot = true
		await _frames(2)
		p.in_shoot = false
		await _frames(40)
		_clear(p)
		await _frames(20)
		if _plug(lv) == null:
			break
	# Measured (BIBLE 5 J "until measured"): Core Drill flies level from the muzzle and
	# never overlaps a flush ceiling plug, at any height of the jump, facing either way.
	# The @route keeps IX_DRILL (the validator counts every breaker as a key until the
	# model learns this); IX holding the drill still has the buster charge of Brave or
	# Defense when it wears them.
	_check(_plug(lv) != null, "plug: IX with Core Drill alone cannot break the flush plug (measured, 8 jumps at 4 heights)")
	await _free(lv)
	_done += 1


func test_plug_non_keys() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["echo", ""]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, BAY, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		var tank = _pickup(lv, "solar_fennec_plug")
		var got := [false]
		tank.collected.connect(func(_pk): got[0] = true)
		# Highest feet under the plug's columns (c168-171; elsewhere the deck ceiling is solid
		# slab, and a flight that leaves the bay is not at the plug).
		var min_y := [INF]
		var track := func():
			if p.global_position.x > 168.0 * T and p.global_position.x < 172.0 * T:
				min_y[0] = minf(min_y[0], p.global_position.y)
		physics_frame.connect(track)
		# Shots straight up from jumps, then hover / flight / kicks under the plug.
		p.in_up = true
		await _non_key_attempts(p, 1)
		for k in 6:
			p.set_core(100.0)
			p.in_jump = true
			await _frames(8)
			p.in_special = true
			await _frames(30)
			p.in_special = false
			p.in_jump = false
			p.in_shoot = true
			await _frames(3)
			p.in_shoot = false
			await _frames(30)
		_clear(p)
		await _frames(30)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(_plug(lv) != null and not got[0] and min_y[0] > PLUG_Y,
				"plug non-key %s: plug stands, tank untouched, feet never above its underside (min y %.1f, plug %.1f)" % [name, min_y[0], PLUG_Y])
		await _free(lv)
	_done += 1


# --- ANY routes: replayed on the real bodies --------------------------------------------------------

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
		return {"ok": false, "log": ["BASIC_MIN finds no route from %s to %s" % [start, target]], "route": [], "hops": 0}
	var route: Array = res.planner.route(res, tn)
	_forget_groups()
	var rp = Replay.new()
	rp.setup(self, PATH, "solar_fennec", {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
	# A walk from one timed platform onto another (the slider) is replayed as a hop that
	# waits for its landing (Replay._wait_platforms), the way a player crosses it.
	var hops := 0
	for i in route.size():
		var e: Dictionary = route[i]
		if e.kind != "walk" or not e.has("from"):
			continue
		var a: Dictionary = rp._platform(e.from)
		var b: Dictionary = rp._platform(e.to)
		if (not a.is_empty() or not b.is_empty()) and str(a) != str(b):
			e.kind = "jump"
			e["node_kind"] = "stand"
			hops += 1
	var pk = _pickup(rp.lv, id)
	if pk != null:
		pk.collected.connect(func(_p): rp.fired = "reward")
	var r: Dictionary = await rp.run(route, [target])
	rp.teardown()
	await _frames(2)
	r["route"] = route
	r["hops"] = hops
	return r


func test_cistern_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(Vector2i(66, 23), CPS[0], "solar_fennec_cistern", ch)
		_check(r.ok, "solar_fennec_cistern (ANY): %s rides the pit-2 slider from CP1, drops into the trench, walks through the light-lie and takes the tank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


# --- shortcut --------------------------------------------------------------------------------------

func test_shortcut_gate() -> void:
	var lv = _stage()
	await _frames(2)
	_check(not lv.open_groups.has("b") and lv.persist_groups.has("b"), "gate Q closed on a first visit, group b persist")
	_check(lv.gates.size() == 1 and int(lv.gates[0].rect.position.x / T) == 126, "gate Q stands in the shaft's east wall (c126)")
	# A body at the shaft foot cannot pass the closed gate.
	var p = await _player(lv, Vector2i(124, 27), ["ix"])
	p.in_dir = 1
	await _frames(60)
	_clear(p)
	_check(p.global_position.x < 126.0 * T, "closed gate Q stops a body at the shaft foot (x %.1f)" % p.global_position.x)
	p.queue_free()
	await _frames(2)
	# Touching switch J at the crown's west end opens it.
	p = await _player(lv, Vector2i(126, 7), ["ix"])
	p.in_dir = 1
	for i in 90:
		await physics_frame
		if lv.open_groups.has("b"):
			break
	_clear(p)
	await _frames(30)
	_check(lv.open_groups.has("b"), "touching switch J opens group b (gate Q at the shaft foot)")
	p.queue_free()
	await _frames(2)
	p = await _player(lv, Vector2i(124, 27), ["ix"])
	p.in_dir = 1
	await _frames(60)
	_clear(p)
	_check(p.global_position.x > 127.0 * T, "open gate Q lets a body onto the service stair (x %.1f)" % p.global_position.x)
	await _free(lv)
	_done += 1


# --- the default road: walking on is the climb ------------------------------------------------------
## Each body holds right: from CP2 across (or through) the crumbling spans and the sump lift
## into the receiver shaft; from CP2b along the shaft floor. Both end on the shaft floor
## (the climb's foot), never past the closed gate Q.
func test_default_road() -> void:
	for ch in ["ix", "sable", "echo"]:
		for start in [CPS[1], CPS[2]]:
			var lv = _stage()
			var p = await _player(lv, start, [ch])
			p.in_dir = 1
			await _frames(720 if start == CPS[1] else 240)
			_clear(p)
			await _frames(30)
			var c := _cell(p)
			_check(c.y == 27 and c.x >= 100 and c.x <= 125 and p.is_on_floor(),
					"default road: %s holding right from %s ends on the receiver-shaft floor (cell %s)" % [ch.to_upper(), start, c])
			await _free(lv)
	_done += 1


# --- respawn safety: standing on each checkpoint with every enemy and device live ---------------------
## A death reloads the level with its enemies (main.gd), so the respawn cell must not be in
## a turret's line or a flame: IX idles 6 s on each checkpoint, nothing removed, god mode off.
func test_checkpoint_idle() -> void:
	for c in CPS:
		_forget_groups()
		var lv = Level.new()
		lv.stage_id = "solar_fennec"
		lv.condition = func(_req): return false
		root.add_child(lv)
		lv.load_from_file(PATH)
		var p = await _player(lv, c, ["ix"])
		p.god_mode = false
		var hp0: int = p.hp
		await _frames(360)
		_check(p.hp == hp0, "checkpoint %s: 6 s idle with enemies and beams live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_solar_fennec_test.gd -- --capture=/abs/dir [--view=2940x1846] [--after]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD)
## with IX standing at each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_start_teach", Vector2i(6, 22)], ["z1_dune_twists", Vector2i(16, 21)], ["z1_pit1", Vector2i(24, 21)],
	["z1_cp1", Vector2i(40, 23)], ["z1_pit2", Vector2i(46, 23)], ["z1_trench_tower", Vector2i(58, 21)],
	["cistern_tell", Vector2i(61, 23)], ["cistern_inside", Vector2i(66, 23)],
	["z2_vestibule_cp2", Vector2i(71, 19)], ["z2_spans", Vector2i(80, 23)], ["z2_sump", Vector2i(81, 35)],
	["z2_passage", Vector2i(95, 27)], ["z3_foot_cp2b", Vector2i(102, 27)], ["z3_island", Vector2i(112, 26)],
	["defense_tell_ledge_a", Vector2i(102, 20)], ["defense_niche", Vector2i(99, 20)],
	["defense_riser", Vector2i(95, 16)], ["defense_room_east", Vector2i(92, 13)], ["defense_cold_path", Vector2i(86, 12)],
	["defense_capsule", Vector2i(79, 13)], ["z3_g1", Vector2i(114, 20)], ["z3_cp3_grille", Vector2i(103, 13)],
	["z3_g2", Vector2i(110, 9)], ["z3_exit_e2", Vector2i(123, 7)], ["z4_switch_cp4", Vector2i(130, 7)],
	["z4_trough1", Vector2i(141, 9)], ["z4_block1", Vector2i(146, 7)], ["z4_trough2", Vector2i(151, 9)],
	["z4_cp4b", Vector2i(162, 7)], ["z4_dais", Vector2i(170, 5)], ["z4_crown_end", Vector2i(177, 7)],
	["deck_stair_q", Vector2i(128, 27)], ["deck_a", Vector2i(140, 19)], ["deck_b_turret", Vector2i(155, 19)],
	["deck_cp4c", Vector2i(165, 19)], ["plug_bay_tell", Vector2i(170, 17)], ["plug_inside", Vector2i(171, 12)],
	["z5_flue_top", Vector2i(183, 7)], ["z5_e1", Vector2i(188, 13)], ["z5_cp4d", Vector2i(182, 19)],
	["z5_e2", Vector2i(187, 24)], ["z5_antechamber_cp5", Vector2i(194, 33)], ["boss_room", Vector2i(203, 33)],
]


func _capture(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var after := OS.get_cmdline_user_args().has("--after")
	var Gm = root.get_node("Game")
	Gm.save_enabled = false
	Gm.new_game()
	Gm.silent = true
	Gm.pin_window()
	Gm.apply_settings()
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(10)
	Gm.unlock_all()
	if after:
		Gm.mark_cleared("cryo_narwhal")
	Gm.set_party(["ix", "sable"])
	main.start_stage("solar_fennec")
	await _frames(40)
	var tag := "%dx%d%s" % [root.get_window().size.x, root.get_window().size.y, "_after" if after else ""]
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
		img.save_png(dir.path_join("solar_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
