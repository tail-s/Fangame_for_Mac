extends SceneTree
## Prism Gecko (BIBLE 7.2, the pilot of the level redesign): stage-specific proofs on the
## REAL engine (level.gd + player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_prism_gecko_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsule, tank ids, beams, cracked wall, checkpoints);
## - prism_gecko_vault (type D, keys SABLE | IX_BRAVE | IX_DEFENSE | IX_DRILL): every key
##   breaks the crack from the sump floor and the body walks in to the tank; every non-key
##   configuration (IX in each other armor with every other weapon, ECHO, ECHO crawling,
##   dash, wall kicks on the crack's own face) leaves the crack standing and the tank
##   untouched;
## - brave_1 (type A + T, ANY) and prism_gecko_alcove (type A, ANY): IX, SABLE and ECHO
##   each reach the reward from the nearest checkpoint along the validator's BASIC_MIN route,
##   replayed by tools/levels/replay.gd (enemies removed, timed beams off);
## - the shortcut: gate Q is solid until a body touches switch J, and group b is persist.
## The last line checks that every test function ran to its end (an aborted function would
## otherwise still print "0 failed").

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Laser = preload("res://scripts/level/laser.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const Breakable = preload("res://scripts/level/breakable.gd")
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

const PATH := "res://levels/prism_gecko.txt"
const T := 16.0
## Sump floor in front of the vault crack (c73-74, r34-36): feet cells on row 36.
const SUMP_NEAR := Vector2i(75, 36)
const SUMP_FAR := Vector2i(78, 36)
const VAULT_TANK := Vector2i(71, 36)
const VAULT_FACE_X := 75.0 * T   # the crack's sump-side face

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
	# `-- --only=vault,alcove` runs the tests whose names contain one of the words.
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var tests := ["test_contents", "test_vault_keys", "test_vault_non_keys", "test_vault_echo_crawl",
			"test_shortcut_gate", "test_brave_1_replay", "test_alcove_replay", "test_bridge_replay",
			"test_oneway_drop_model", "test_well_foot_default", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_prism_gecko_test: %d passed, %d failed" % [_pass, _fail])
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
func _stage(keep_devices := false):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = "prism_gecko"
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


func _pickup(lv, id: String):
	for c in lv.entities():
		if c is Pickup and (c.pickup_id == id or c.part_id == id):
			return c
	return null


func _crack(lv):
	for b in lv.breakables:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			return b
	return null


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


## Walks left into the vault and reports whether the tank was taken.
func _walk_in(p, tank) -> bool:
	var got := [false]
	if tank != null:
		tank.collected.connect(func(_pk): got[0] = true)
	p.in_dir = -1
	for i in 150:
		await physics_frame
		if got[0]:
			break
	_clear(p)
	return got[0]


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage(true)
	await _frames(2)
	_check(lv.meta.get("id") == "prism_gecko" and lv.meta.get("name") == "PRISM GECKO" and lv.meta.get("order") == "1"
			and lv.meta.get("boss") == "res://scripts/enemies/prism_gecko.gd" and lv.meta.get("weapon") == "refraction_beam",
			"header values kept (id, name, order, boss, weapon)")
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
	_check(parts == ["brave_1"], "one capsule half: brave_1 (%s)" % str(parts))
	_check(tanks == ["prism_gecko_alcove", "prism_gecko_vault"], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(lv.breakables.size() == 1, "one cracked wall (the vault)")
	_check(lv.checkpoints.size() >= 7, "7+ checkpoints (%d)" % lv.checkpoints.size())
	var mirrors := 0
	for y in lv.height:
		for x in lv.width:
			if lv.rows[y][x] == "/" or lv.rows[y][x] == "\\":
				mirrors += 1
	_check(mirrors >= 7 and lv.lasers.size() >= 10, "bent beams: %d mirrors, %d emitters" % [mirrors, lv.lasers.size()])
	_check(lv.switches.size() == 1 and lv.gates.size() == 1 and lv.persist_groups.has("b"),
			"one shortcut switch and gate, group b persist")
	await _free(lv)
	_done += 1


# --- prism_gecko_vault: type D ---------------------------------------------------------------------

func test_vault_keys() -> void:
	# SABLE: the crush (style 1) third slash, standing at the crack's face.
	var lv = _stage()
	var p = await _player(lv, SUMP_NEAR, ["sable"])
	await _face(p, -1)
	p.attack.style = 1
	await _saber_combo(p)
	await _frames(20)
	var broke: bool = _crack(lv) == null
	_check(broke, "vault key SABLE: the crush breaks the crack from the sump floor")
	_check(broke and await _walk_in(p, _pickup(lv, "prism_gecko_vault")), "vault key SABLE: walks in and takes the tank")
	await _free(lv)
	# IX with Brave / Defense: a full charge from the sump floor.
	for armor in ["brave", "defense"]:
		lv = _stage()
		p = await _player(lv, SUMP_FAR, ["ix"], armor)
		await _face(p, -1)
		await _charge_shot(p)
		broke = _crack(lv) == null
		_check(broke, "vault key IX_%s: a full charge breaks the crack" % armor.to_upper())
		_check(broke and await _walk_in(p, _pickup(lv, "prism_gecko_vault")), "vault key IX_%s: walks in and takes the tank" % armor.to_upper())
		await _free(lv)
	# IX with Core Drill (weapon 5).
	lv = _stage()
	p = await _player(lv, SUMP_FAR, ["ix"])
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _face(p, -1)
	await _frames(60)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(40)
	broke = _crack(lv) == null
	_check(broke, "vault key IX_DRILL: Core Drill breaks the crack (weapon %d)" % p.weapon_index)
	_check(broke and await _walk_in(p, _pickup(lv, "prism_gecko_vault")), "vault key IX_DRILL: walks in and takes the tank")
	await _free(lv)
	_done += 1


## One non-key attempt set: every shot it has (buster charge, every weapon but Core Drill),
## dash into the face, jump and wall-kick on the crack's own face, hover / special.
func _non_key_attempts(p) -> void:
	await _face(p, -1)
	await _charge_shot(p)
	if p.has_method("apply_armor") and "weapons" in p and p.weapons.size() > 1:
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
	# Dash into the face, then jump at it and kick off it for a while, special held.
	p.in_dir = -1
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


func test_vault_non_keys() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["echo", ""], ["sable", "flash"], ["sable", "counter"]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, SUMP_FAR, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		if cfg[0] == "sable":
			# SABLE without the crush style is no breaker: only style 1 (crush) is a key.
			p.attack.style = 0 if cfg[1] == "flash" else 2
		var tank = _pickup(lv, "prism_gecko_vault")
		var got := [false]
		tank.collected.connect(func(_pk): got[0] = true)
		# Leftmost x the body reaches at the vault's rows (feet below row 33): the vault
		# (c70-72) and the crack (c73-74) lie left of the face.
		var min_x := [INF]
		var track := func():
			if p.global_position.y > 34.0 * T:
				min_x[0] = minf(min_x[0], p.global_position.x)
		physics_frame.connect(track)
		await _non_key_attempts(p)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		if cfg[0] == "sable":
			# A SABLE in another style still holds the key (she can switch to crush), so
			# this only shows that the crush is what breaks it.
			_check(_crack(lv) != null, "vault: SABLE %s style alone does not break the crack (crush is the key)" % cfg[1])
		else:
			_check(_crack(lv) != null and not got[0] and min_x[0] > VAULT_FACE_X - 1.0,
					"vault non-key %s: crack stands, tank untouched, body never past the face (min x %.1f, face %.1f)" % [name, min_x[0], VAULT_FACE_X])
		await _free(lv)
	# Full-core specials and tag swaps: Boost Drive and Ultimate Nova into the face with a
	# dash chain, Ranger's snipe, and IX tagging ECHO in mid-dash (with and without Boost).
	var specials := [["boost drive", ["ix"], "boost"], ["ultimate nova", ["ix"], "ultimate"],
			["ranger snipe", ["ix"], "ranger"], ["IX+ECHO tag mid-dash", ["ix", "echo"], "neutral"],
			["IX boost+ECHO tag with special", ["ix", "echo"], "boost"]]
	for sp in specials:
		var lv = _stage()
		var p = await _player(lv, SUMP_FAR, sp[1], sp[2])
		var tank = _pickup(lv, "prism_gecko_vault")
		var got := [false]
		tank.collected.connect(func(_pk): got[0] = true)
		var min_x := [INF]
		var a0 := [p.active]
		var swaps := [0]
		var used := [0]
		var track := func():
			if p.global_position.y > 34.0 * T:
				min_x[0] = minf(min_x[0], p.global_position.x)
			if p.active != a0[0]:
				swaps[0] += 1
				a0[0] = p.active
			if p.core < 50.0:
				used[0] += 1
		physics_frame.connect(track)
		await _face(p, -1)
		for k in 4:
			p.set_core(100.0)
			p.swap_cooldown = 0.0
			p.in_dir = -1
			p.in_dash = true
			await _frames(6)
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
			await _frames(24)
			p.in_dash = false
			p.in_jump = true
			await _frames(12)
			p.in_jump = false
			await _frames(40)
		_clear(p)
		await _frames(60)
		physics_frame.disconnect(track)
		var acted: bool = swaps[0] > 0 if sp[1].size() > 1 else used[0] > 0
		_check(acted and _crack(lv) != null and not got[0] and min_x[0] > VAULT_FACE_X - 1.0,
				"vault non-key %s at full core: %s, crack stands, tank untouched (min x %.1f, face %.1f)"
				% [sp[0], ("%d tag swaps" % swaps[0]) if sp[1].size() > 1 else ("special fired (core spent %d frames)" % used[0]), min_x[0], VAULT_FACE_X])
		await _free(lv)
	_done += 1


## ECHO's crawler (10 x 12) against the crack and the vault's rock: no 1-tile gap exists.
## The body really enters the small form (set_mini, what the crawler key does) and then
## walks and dashes into the face; the test asserts that it moved up to the face.
func test_vault_echo_crawl() -> void:
	var lv = _stage()
	var p = await _player(lv, SUMP_FAR, ["echo"])
	var tank = _pickup(lv, "prism_gecko_vault")
	var got := [false]
	tank.collected.connect(func(_pk): got[0] = true)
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
	_check(_crack(lv) != null and not got[0] and min_x[0] <= VAULT_FACE_X + 10.0 and min_x[0] > VAULT_FACE_X - 1.0,
			"vault non-key ECHO crawler: walks and dashes up to the crack and stops there (min x %.1f, face %.1f)" % [min_x[0], VAULT_FACE_X])
	await _free(lv)
	_done += 1


# --- shortcut --------------------------------------------------------------------------------------

func test_shortcut_gate() -> void:
	var lv = _stage()
	await _frames(2)
	var gate = lv.gates[0]
	var sw = lv.switches[0]
	var gcell := Vector2i(int(gate.position.x / T), int(gate.position.y / T)) if "position" in gate else Vector2i.ZERO
	_check(not lv.open_groups.has("b"), "gate Q closed on a first visit")
	var p = await _player(lv, Vector2i(124, 12), ["ix"])
	p.in_dir = 1
	for i in 90:
		await physics_frame
		if lv.open_groups.has("b"):
			break
	_clear(p)
	await _frames(30)
	_check(lv.open_groups.has("b"), "touching switch J opens group b (the service-corridor gate)")
	await _free(lv)
	_done += 1


# --- ANY routes: replayed on the real bodies --------------------------------------------------------

var _ck = null


func _planner():
	if _ck == null:
		var metrics: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_metrics.json"))
		_ck = Checks.new(LevelMap.load_file(PATH), metrics, Physics.new(metrics), {"tree": self})
	return _ck.state_planner({})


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
	rp.setup(self, PATH, "prism_gecko", {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
	# The planner writes a step from one timed platform onto another (bridge holograms,
	# the mover) as a walk, and the replay merges consecutive walks into one, which walks
	# blindly across the timing. Such a step is replayed as a hop that waits for its landing
	# (Replay._wait_platforms), the way a player crosses it.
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


func test_brave_1_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(Vector2i(39, 4), Vector2i(72, 30), "brave_1", ch)
		_check(r.ok, "brave_1 (ANY): %s climbs the well, passes the light-lie and the shelf exam and takes the capsule (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


func test_alcove_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		# From CP3b on the atrium floor: the east stair of catwalks, the balcony, the fake
		# wall beside it, the tank.
		var r := await _replay_to(Vector2i(167, 12), Vector2i(131, 30), "prism_gecko_alcove", ch)
		_check(r.ok, "prism_gecko_alcove (ANY): %s climbs the east stair, walks through the balcony's light-lie and takes the tank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


## The upper road's bridge (not required: the floor road is): from CP3 over the holograms,
## the mover and the last holograms to the balcony, hop by hop, each hop waiting for its
## landing the way a player does: a hologram must be solid with 0.7 s left, the mover must
## be at the end of its sweep nearest the take-off. The replay controller merges walks over
## timed platforms (see contract notes), so this test drives the hops itself.
func test_bridge_replay() -> void:
	var hops := [Vector2i(134, 12), Vector2i(137, 12), Vector2i(140, 12), Vector2i(142, 12), Vector2i(151, 12), Vector2i(157, 12)]
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, Vector2i(131, 12), [ch])
		p.god_mode = false
		var ok := true
		var log := []
		for to in hops:
			if not await _hop(lv, p, to):
				ok = false
				log.append("hop to %s failed (feet %s)" % [to, p.global_position])
				break
		_check(ok, "bridge: %s crosses holograms and mover from CP3 to the balcony%s" % [ch.to_upper(), (": " + "; ".join(log)) if not log.is_empty() else ""])
		await _free(lv)
	_done += 1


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


func _hop(lv, p, to: Vector2i) -> bool:
	var plat = _platform_at(lv, to)
	var feet_y := (to.y + 1) * T
	# Wait for the landing (at most one full cycle and a bit).
	for k in 300:
		if plat is BlinkPlatform:
			if plat.solid and plat._time_left_on() >= 0.7:
				break
		elif plat is Mover:
			var cx: float = plat.position.x + plat.rect.size.x / 2.0
			# Leave as the platform reaches the end of its sweep nearest the take-off.
			if absf(cx - p.global_position.x) < 3.8 * T:
				break
		else:
			break
		await physics_frame
	var tx := to.x * T + T / 2.0
	if absf(tx - p.global_position.x) > 3.5 * T:
		# A long hop is a dash jump.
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
	if plat is Mover:
		# Ride to the east end of the sweep before the next hop.
		var best := -INF
		for k in 240:
			var x: float = p.global_position.x
			if x < best - 0.5:
				break
			best = maxf(best, x)
			await physics_frame
	return p.is_on_floor() and absf(p.global_position.y - feet_y) < 6.0 and p.hp > 0


# --- the well foot: walking on is the well, dropping is the basement --------------------------------
## Each body, from CP2 holding right for 3 s (the reviewer's run that used to fall into the
## sump), stays on the sump lid in front of the closed gate Q; Down + jump on the lid then
## drops it into the sump (the basement road is a choice).
func test_well_foot_default() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, Vector2i(72, 30), [ch])
		p.in_dir = 1
		await _frames(180)
		_clear(p)
		await _frames(20)
		var cell := Vector2i(int(p.global_position.x / T), int((p.global_position.y - 1.0) / T))
		_check(cell.y == 30 and cell.x >= 84 and cell.x <= 87 and p.is_on_floor(),
				"well foot: %s walks right from CP2 onto the lid and stops at gate Q (cell %s)" % [ch.to_upper(), cell])
		p.in_down = true
		p.in_jump = true
		await _frames(6)
		_clear(p)
		await _frames(60)
		cell = Vector2i(int(p.global_position.x / T), int((p.global_position.y - 1.0) / T))
		_check(cell.y == 36, "well foot: %s drops through the lid into the sump with Down + jump (cell %s)" % [ch.to_upper(), cell])
		await _free(lv)
	_done += 1


# --- respawn safety: standing on each checkpoint with every enemy and device live ---------------------
## A death reloads the level with its enemies (main.gd), so the respawn cell must not be in
## a turret's line: IX idles 6 s on each checkpoint, nothing removed, god mode off.
func test_checkpoint_idle() -> void:
	var cps := [Vector2i(33, 30), Vector2i(72, 30), Vector2i(90, 12), Vector2i(90, 36), Vector2i(123, 30),
			Vector2i(130, 12), Vector2i(131, 30), Vector2i(170, 30)]
	for c in cps:
		_forget_groups()
		var lv = Level.new()
		lv.stage_id = "prism_gecko"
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


# --- validator fix: a one-way floor under a launch ------------------------------------------------
## The sump lid is a one-way catwalk wall to wall. Before the pilot's fix the planner let a
## launch's own cells "walk off" downward THROUGH the one-way under them (a jump that falls
## through the catwalk, which the real body never does), and the replay's drop step only
## waited for the floor to go (crumble) instead of pressing Down + jump on a one-way.
## Fixture: a catwalk spanning a closed room, the goal on the floor below it.
const ONEWAY_FIXTURE := """; @format 2
####################
#..................#
#..................#
#..................#
#..P...............#
#------------------#
#..................#
#..................#
#.........G........#
####################"""


func test_oneway_drop_model() -> void:
	var path := "user://prism_gecko_oneway_fixture.txt"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(ONEWAY_FIXTURE + "\n")
	f.close()
	var metrics: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_metrics.json"))
	var m = LevelMap.load_file(path)
	var ck = Checks.new(m, metrics, Physics.new(metrics), {"tree": self})
	var res: Dictionary = ck.solve(Config.min_with([]), {}, [Vector2i(3, 4)], {"persist_open": false})
	var tn: int = res.planner.node_touching(res, [Vector2i(10, 8)], true)
	var route: Array = res.planner.route(res, tn) if tn >= 0 else []
	var down := route.filter(func(e): return e.has("from") and e.has("to") and e.from.y == 4 and e.to.y > 5)
	_check(not route.is_empty() and not down.is_empty() and down.all(func(e): return e.kind == "drop"),
			"one-way: BASIC_MIN leaves the catwalk only by dropping through it (%s)" % ", ".join(down.map(func(e): return "%s %s->%s" % [e.kind, e.from, e.to])))
	_forget_groups()
	var rp = Replay.new()
	rp.setup(self, path, "", {}, ["ix"], "neutral", Vector2(3 * 16 + 8, 5 * 16), ck.state_planner({}))
	var r: Dictionary = await rp.run(route, [Vector2i(10, 8)])
	rp.teardown()
	await _frames(2)
	_check(r.ok, "one-way: the replay drops IX through the catwalk (Down + jump) to the goal below%s" % (("; " + "; ".join(r.log)) if not r.ok else ""))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_prism_gecko_test.gd -- --capture=/abs/dir [--view=2940x1846]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD)
## with IX standing at each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_lobby", Vector2i(12, 30)], ["z1_teach_beam", Vector2i(21, 30)], ["cp1_arch", Vector2i(33, 30)],
	["z2_gallery_floor", Vector2i(46, 30)], ["z2_gallery_r21", Vector2i(50, 20)],
	["z2_teaser_r16", Vector2i(46, 15)], ["z3_landing_cp2", Vector2i(72, 30)],
	["z3_tell_w2", Vector2i(71, 20)], ["z3_well_e2", Vector2i(86, 14)], ["z3_well_exit_cp2b", Vector2i(90, 12)],
	["brave1_passage", Vector2i(62, 11)], ["brave1_room_east", Vector2i(52, 11)], ["brave1_exam", Vector2i(33, 11)],
	["brave1_capsule", Vector2i(39, 4)], ["vault_tell_sump", Vector2i(79, 36)], ["vault_inside", Vector2i(71, 36)],
	["z4_upper_a", Vector2i(101, 12)], ["z4_upper_b", Vector2i(114, 12)], ["z4_switch", Vector2i(125, 12)],
	["z4_middle_a", Vector2i(104, 22)], ["z4_middle_shaft", Vector2i(119, 22)],
	["z4_corridor_gate_far_side", Vector2i(96, 30)], ["z4_corridor_east", Vector2i(117, 30)], ["z4_corridor_cp", Vector2i(123, 30)],
	["z1_reading_pit", Vector2i(10, 32)], ["z2_trench", Vector2i(43, 32)], ["z3_lid_q_closed", Vector2i(85, 30)],
	["z4b_basement_cp2c", Vector2i(90, 36)], ["z4b_basement_b", Vector2i(112, 36)],
	["z5_bridge_cp3", Vector2i(130, 12)], ["z5_bridge_pier", Vector2i(140, 12)], ["z5_balcony", Vector2i(157, 12)],
	["alcove_tell", Vector2i(152, 18)], ["alcove_inside", Vector2i(165, 12)],
	["z5_gatehouse_cp3b", Vector2i(131, 30)], ["z5_atrium_floor", Vector2i(144, 30)], ["z5_stair", Vector2i(152, 24)],
	["z6_colonnade", Vector2i(163, 30)], ["z6_portal_cp4", Vector2i(170, 30)],
]


func _capture(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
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
	Gm.set_party(["ix", "sable"])
	main.start_stage("prism_gecko")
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
		img.save_png(dir.path_join("prism_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
