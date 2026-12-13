extends SceneTree
## Training facility (BIBLE 7.1): stage-specific proofs on the REAL engine (level.gd +
## player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_training_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, no capsule, two tank ids, one crack, one crumble
##   run, the shortcut switch and gate, checkpoints, exactly 8 enemies);
## - training_cubby (L3, keys SABLE | IX_BRAVE | IX_DEFENSE | IX_DRILL | ECHO_CRAWL): every
##   breaker opens the crack from the hall bay and the body walks in to the tank; ECHO's
##   real crawler form crawls the pipe from the final shaft's foot to the tank and touches
##   the switch; every non-key configuration (IX solo in neutral / Boost / Ranger /
##   Ultimate with every other weapon, the specials at full core) leaves the crack and gate
##   Q standing, from the hall side AND from the pipe mouth (dash, charge, wall kicks on the
##   crack's face and on the gate's face);
## - the gate Q opened from inside: solid until a BODY touches switch J (shots along the
##   pipe do nothing), group b is not persist;
## - training_wall (L1, light-lie, ANY): IX, SABLE and ECHO reach it from CP1 along the
##   validator's BASIC_MIN route, replayed by tools/levels/replay.gd;
## - L2 trapdoor: from the deck end a dash jump lands in the dead-end bay, the crumble
##   drops the body down its shaft onto the lab corridor; L4: the turret behind the final
##   shaft's west wall fires out through the fake tiles at a climber, and the room is
##   reached by a kick jump across the shaft;
## - the default road: holding right from the deck end and from CP3 ends on the final
##   shaft's lid at the climbing wall (the hall and the shaft foot are Down + jump);
## - respawn safety: 6 s idle on each checkpoint with every enemy live costs no HP.
## The last line checks that every test function ran to its end (an aborted function would
## otherwise still print "0 failed").

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Pickup = preload("res://scripts/level/pickup.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Replay = preload("res://tools/levels/replay.gd")
const Mover = preload("res://scripts/level/mover.gd")

const PATH := "res://levels/test_stage.txt"
const T := 16.0
## Checkpoints (feet cells): CP1 tower door, CP2 portal to the deck, CP3 lab platform.
const CPS := [Vector2i(52, 16), Vector2i(70, 9), Vector2i(114, 17)]
## L3: the hall bay in front of the crack (c111-112, r20-22), the cubby, the pipe mouth.
const BAY_NEAR := Vector2i(110, 22)
const BAY_FAR := Vector2i(107, 22)
const CUBBY_TANK := Vector2i(115, 22)
const CRACK_FACE_X := 111.0 * T    # the crack's hall-side (west) face
const PIPE_MOUTH := Vector2i(127, 22)
const GATE_FACE_X := 126.0 * T     # gate Q's and the pipe's east end (shaft side)
## L1: the yard floor in front of the fake wall (c50-51, r20-22) and the tank.
const WALL_TANK := Vector2i(53, 22)
## L2: the deck end, the bay's lip and its crumble run (c112-114, r9).
const DECK_END := Vector2i(104, 9)
## L4: the room behind the shaft's west wall (f c125, r10-12) and its turret.
const L4_TURRET := Vector2i(124, 12)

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
	# `-- --only=cubby,idle` runs the tests whose names contain one of the words.
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var tests := ["test_contents", "test_cubby_keys", "test_cubby_echo_crawl", "test_cubby_non_keys",
			"test_pipe_side_non_keys", "test_shortcut_gate", "test_wall_replay", "test_trapdoor",
			"test_l4_shot_from_the_wall", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_training_test: %d passed, %d failed" % [_pass, _fail])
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

## The real stage; enemies removed unless the test is about them.
func _stage(keep_enemies := false):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = "training"
	lv.condition = func(_req): return false
	root.add_child(lv)
	lv.load_from_file(PATH)
	if not keep_enemies:
		for c in lv.entities():
			if c.is_in_group("enemy"):
				c.free()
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
	p.in_tag = false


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


func _crack(lv):
	for b in lv.breakables:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			return b
	return null


## Feet in rows 20-22 (the crack, cubby, pipe and gate rows; the lab corridor above has its
## feet on row 17).
func _in_cubby_rows(p) -> bool:
	return p.global_position.y > 20.0 * T and p.global_position.y <= 23.0 * T + 1.0 and p.global_position.x > CRACK_FACE_X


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


## Walks in direction `dir` and reports whether the tank was taken.
func _walk_in(p, tank, dir := 1, frames := 150) -> bool:
	var got := [false]
	if tank != null:
		tank.collected.connect(func(_pk): got[0] = true)
	p.in_dir = dir
	for i in frames:
		await physics_frame
		if got[0]:
			break
	_clear(p)
	return got[0]


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage(true)
	await _frames(2)
	_check(lv.meta.get("id") == "training" and lv.meta.get("name") == "TRAINING FACILITY" and lv.meta.get("order") == "0"
			and lv.meta.get("desc") == "훈련 시설 · 숨은 통로 훈련",
			"header values (id training, name, order 0, desc without a capsule count)")
	_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
	_check(lv.width == 150 and lv.height == 28, "150 x 28 (%d x %d)" % [lv.width, lv.height])
	var parts := []
	var tanks := []
	var enemies := 0
	for c in lv.entities():
		if c is Pickup:
			if c.kind == "hp":
				tanks.append(c.pickup_id)
			else:
				parts.append(c.part_id)
		elif c.is_in_group("enemy"):
			enemies += 1
	tanks.sort()
	_check(parts.is_empty(), "no capsule in training (%s)" % str(parts))
	_check(tanks == ["training_cubby", "training_wall"], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(enemies == 8, "exactly 8 enemies (%d)" % enemies)
	_check(lv.breakables.size() == 1, "one cracked wall (the cubby)")
	_check(lv.checkpoints.size() == CPS.size(), "%d checkpoints (%d)" % [CPS.size(), lv.checkpoints.size()])
	_check(lv.switches.size() == 1 and lv.gates.size() == 1 and not lv.persist_groups.has("b"),
			"one switch and one gate, group b not persist (opened from inside each life)")
	var crumbles := 0
	for y in lv.height:
		for x in lv.width:
			if lv.rows[y][x] == "c":
				crumbles += 1
	_check(crumbles == 3, "one crumble run of 3 (the trapdoor, %d cells)" % crumbles)
	_check(lv.goal != null, "goal G on the roof")
	await _free(lv)
	_done += 1


# --- training_cubby (L3): D + F + K --------------------------------------------------------------

func test_cubby_keys() -> void:
	# SABLE: the crush (style 1) third slash, standing at the crack's face in the hall bay.
	var lv = _stage()
	var p = await _player(lv, BAY_NEAR, ["sable"])
	await _face(p, 1)
	p.attack.style = 1
	await _saber_combo(p)
	await _frames(20)
	var broke: bool = _crack(lv) == null
	_check(broke, "cubby key SABLE: the crush breaks the crack from the hall bay")
	_check(broke and await _walk_in(p, _pickup(lv, "training_cubby")), "cubby key SABLE: walks in and takes the tank")
	await _free(lv)
	# IX with Brave / Defense: a full charge from the bay floor.
	for armor in ["brave", "defense"]:
		lv = _stage()
		p = await _player(lv, BAY_FAR, ["ix"], armor)
		await _face(p, 1)
		await _charge_shot(p)
		broke = _crack(lv) == null
		_check(broke, "cubby key IX_%s: a full charge breaks the crack" % armor.to_upper())
		_check(broke and await _walk_in(p, _pickup(lv, "training_cubby")), "cubby key IX_%s: walks in and takes the tank" % armor.to_upper())
		await _free(lv)
	# IX with Core Drill.
	lv = _stage()
	p = await _player(lv, BAY_FAR, ["ix"])
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _face(p, 1)
	await _frames(60)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(40)
	broke = _crack(lv) == null
	_check(broke, "cubby key IX_DRILL: Core Drill breaks the crack (weapon %d)" % p.weapon_index)
	_check(broke and await _walk_in(p, _pickup(lv, "training_cubby")), "cubby key IX_DRILL: walks in and takes the tank")
	await _free(lv)
	_done += 1


## ECHO's real crawler form (set_mini, what the crawler key does) at the final shaft's foot:
## it crawls west through the 1-tall pipe under gate Q, takes the tank and touches switch J,
## which opens Q (the exit is opened from inside: nobody crawls back).
func test_cubby_echo_crawl() -> void:
	var lv = _stage()
	var p = await _player(lv, PIPE_MOUTH, ["echo"])
	var small: bool = p.set_mini(true)
	var got := [false]
	_pickup(lv, "training_cubby").collected.connect(func(_pk): got[0] = true)
	p.in_dir = -1
	for i in 600:
		await physics_frame
		if lv.open_groups.has("b") and got[0]:
			break
	_clear(p)
	await _frames(30)
	_check(small and p.mini, "ECHO is in the crawler form at the pipe mouth")
	_check(got[0], "cubby key ECHO_CRAWL: the crawler crawls the pipe and takes the tank (cell %s)" % _cell(p))
	_check(lv.open_groups.has("b") and _crack(lv) != null, "the crawler touches switch J: gate Q opens, the crack still stands")
	# Back to full size and out through the opened corridor to the shaft foot.
	p.set_mini(false)
	await _frames(10)
	p.in_dir = 1
	await _frames(240)
	_clear(p)
	await _frames(10)
	_check(p.global_position.x > GATE_FACE_X, "ECHO walks out east through the opened gate to the shaft foot (x %.1f)" % p.global_position.x)
	await _free(lv)
	_done += 1


## One non-key attempt set: every shot it has (buster charge, every weapon but Core Drill),
## dash into the face, jump and wall-kick on the face, special held.
func _non_key_attempts(p, dir: int) -> void:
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


## Full-core specials into the face with a dash chain (Boost Drive, Ultimate Nova, Ranger's
## snipe), four times.
func _special_attempts(p, dir: int) -> int:
	var used := [0]
	var track := func():
		if p.core < 50.0:
			used[0] += 1
	physics_frame.connect(track)
	await _face(p, dir)
	for k in 4:
		p.set_core(100.0)
		p.in_dir = dir
		p.in_dash = true
		await _frames(6)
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
	return used[0]


## The only non-key party is IX alone without a breaker: SABLE (crush) and ECHO (crawler)
## are keys, so every tag partner already holds one.
func test_cubby_non_keys() -> void:
	var configs := ["neutral", "boost", "ranger", "ultimate"]
	for armor in configs:
		var lv = _stage()
		var p = await _player(lv, BAY_FAR, ["ix"], armor)
		p.weapons = ["buster"] + WeaponShot.ORDER
		var got := [false]
		_pickup(lv, "training_cubby").collected.connect(func(_pk): got[0] = true)
		var max_x := [-INF]
		var track := func():
			if p.global_position.y > 19.0 * T and p.global_position.x < GATE_FACE_X:
				max_x[0] = maxf(max_x[0], p.global_position.x)
		physics_frame.connect(track)
		await _non_key_attempts(p, 1)
		physics_frame.disconnect(track)
		_check(_crack(lv) != null and not got[0] and max_x[0] < CRACK_FACE_X + 1.0 and not lv.open_groups.has("b"),
				"cubby non-key IX %s (every weapon but the drill): crack stands, tank untouched, body never past the face (max x %.1f, face %.1f)"
				% [armor, max_x[0], CRACK_FACE_X])
		await _free(lv)
	for sp in [["boost drive", "boost"], ["ultimate nova", "ultimate"], ["ranger snipe", "ranger"]]:
		var lv = _stage()
		var p = await _player(lv, BAY_FAR, ["ix"], sp[1])
		var got := [false]
		_pickup(lv, "training_cubby").collected.connect(func(_pk): got[0] = true)
		var max_x := [-INF]
		var track := func():
			if p.global_position.y > 19.0 * T and p.global_position.x < GATE_FACE_X:
				max_x[0] = maxf(max_x[0], p.global_position.x)
		physics_frame.connect(track)
		var used: int = await _special_attempts(p, 1)
		physics_frame.disconnect(track)
		_check(used > 0 and _crack(lv) != null and not got[0] and max_x[0] < CRACK_FACE_X + 1.0,
				"cubby non-key IX %s at full core: special fired (core spent %d frames), crack stands, tank untouched (max x %.1f)"
				% [sp[0], used, max_x[0]])
		await _free(lv)
	# SABLE in another style still holds the key (she can switch to crush): this only shows
	# that the crush is what breaks the crack.
	for style in [0, 2]:
		var lv = _stage()
		var p = await _player(lv, BAY_NEAR, ["sable"])
		p.attack.style = style
		await _face(p, 1)
		await _saber_combo(p)
		await _frames(20)
		_check(_crack(lv) != null, "cubby: SABLE style %d alone does not break the crack (crush is the key)" % style)
		await _free(lv)
	_done += 1


## From the final shaft's foot: the pipe mouth is 1 tile tall under the gate's face. IX
## without a breaker dashes, shoots and wall-kicks on the gate's face; ECHO in its normal
## form does the same (the crawler is its key, proven above). Nobody passes the face.
func test_pipe_side_non_keys() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["sable", ""], ["echo", ""]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, PIPE_MOUTH + Vector2i(2, 0), [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		var got := [false]
		_pickup(lv, "training_cubby").collected.connect(func(_pk): got[0] = true)
		var inside := [0]
		var min_x := [INF]
		var track := func():
			if _in_cubby_rows(p):
				min_x[0] = minf(min_x[0], p.global_position.x)
				if p.global_position.x < GATE_FACE_X:
					inside[0] += 1
		physics_frame.connect(track)
		await _non_key_attempts(p, -1)
		if cfg[0] == "ix" and cfg[1] != "neutral":
			await _special_attempts(p, -1)
		physics_frame.disconnect(track)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(not got[0] and not lv.open_groups.has("b") and inside[0] == 0,
				"pipe side non-key %s (normal form): gate Q stays shut, the body never enters the pipe or the cubby (min x at rows 20-22 east of the crack %.1f, gate face %.1f)"
				% [name, min_x[0], GATE_FACE_X])
		await _free(lv)
	_done += 1


# --- the gate opened from inside --------------------------------------------------------------------

func test_shortcut_gate() -> void:
	var lv = _stage()
	await _frames(2)
	_check(not lv.open_groups.has("b") and not lv.persist_groups.has("b"), "gate Q closed at load, group b not persist")
	# Shots along the pipe from the shaft foot (buster charge and every weapon) never fire J.
	var p = await _player(lv, PIPE_MOUTH + Vector2i(1, 0), ["ix"])
	p.weapons = ["buster"] + WeaponShot.ORDER
	await _face(p, -1)
	await _charge_shot(p)
	for wi in range(1, p.weapons.size()):
		p.weapon_index = wi
		await _frames(10)
		p.in_shoot = true
		await _frames(2)
		p.in_shoot = false
		await _frames(30)
	_check(not lv.open_groups.has("b"), "shots and weapons fired along the pipe do not fire switch J (body touch only)")
	await _free(lv)
	# A body inside the cubby touches J: Q opens and IX walks out east to the shaft foot.
	lv = _stage()
	p = await _player(lv, Vector2i(114, 22), ["ix"])
	p.in_dir = -1
	for i in 60:
		await physics_frame
		if lv.open_groups.has("b"):
			break
	_clear(p)
	await _frames(30)
	_check(lv.open_groups.has("b"), "touching switch J from inside opens gate Q")
	p.in_dir = 1
	await _frames(300)
	_clear(p)
	await _frames(10)
	_check(p.global_position.x > GATE_FACE_X + T, "IX walks out of the cubby through the opened corridor (x %.1f)" % p.global_position.x)
	await _free(lv)
	_done += 1


# --- ANY routes: replayed on the real bodies --------------------------------------------------------

## `room` (cells): with no reward to take, the replay counts as done once the body's feet
## cell is inside it.
func _replay_to(target: Vector2i, start: Vector2i, id: String, ch: String, room := Rect2i()) -> Dictionary:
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
	rp.setup(self, PATH, "training", {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
	var pk = _pickup(rp.lv, id)
	if pk != null:
		pk.collected.connect(func(_p): rp.fired = "reward")
	var watch := func():
		if room.size != Vector2i.ZERO and is_instance_valid(rp.p) and room.has_point(_cell(rp.p)):
			rp.fired = "room"
	physics_frame.connect(watch)
	var r: Dictionary = await rp.run(route, [target])
	physics_frame.disconnect(watch)
	rp.teardown()
	await _frames(2)
	r["route"] = route
	return r


func test_wall_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(WALL_TANK, CPS[0], "training_wall", ch)
		_check(r.ok, "training_wall (ANY): %s drops from CP1 into the yard, walks through the walker's wall and takes the tank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


# --- L2 trapdoor -----------------------------------------------------------------------------------

## From the deck end: a dash jump over the drop lands on the bay's lip, a step puts the body
## on the crumble, standing still drops it down the shaft onto the lab corridor (feet r17).
func test_trapdoor() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, DECK_END, [ch])
		p.in_dir = 1
		p.in_dash = true
		await physics_frame
		p.in_jump = true
		var landed := false
		for k in 90:
			await physics_frame
			if k > 16:
				p.in_jump = false
			if k > 4 and p.is_on_floor():
				landed = true
				break
		_clear(p)
		await _frames(4)
		var on_lip := _cell(p)
		# Walk to the middle of the crumble run (c113), then stand still.
		p.in_dir = 1
		for k in 60:
			await physics_frame
			if p.global_position.x >= 113.0 * T + T / 2.0:
				break
		_clear(p)
		await _frames(120)
		var end := _cell(p)
		_check(landed and on_lip.y == 8 and on_lip.x >= 111 and on_lip.x <= 114,
				"trapdoor: %s dash-jumps from the deck end into the bay (cell %s)" % [ch.to_upper(), on_lip])
		_check(end.y == 17 and end.x >= 111 and end.x <= 116 and p.is_on_floor(),
				"trapdoor: %s stands still on the crumble and drops down the shaft onto the lab corridor (cell %s)" % [ch.to_upper(), end])
		await _free(lv)
	_done += 1


# --- L4 shot from the wall -------------------------------------------------------------------------

## The turret stands in the covered room behind the final shaft's west wall: a climber on the
## east wall draws its fire, and the shots fly out through the fake tiles into the shaft.
## The room is reached by a kick jump from the east wall across the shaft.
func test_l4_shot_from_the_wall() -> void:
	var lv = _stage(true)
	var turret = null
	for c in lv.entities():
		if c.is_in_group("enemy") and Vector2i(int(c.position.x / T), int((c.position.y - 1.0) / T)) == L4_TURRET:
			turret = c
		elif c.is_in_group("enemy"):
			c.free()
	_check(turret != null, "a turret stands in the L4 room at %s" % L4_TURRET)
	var p = await _player(lv, Vector2i(132, 11), ["ix"])
	p.god_mode = true
	# Hold a climber against the east wall at row 11 for 4 s (pinned: a real climber kicks
	# up past this height again and again).
	var hold := Vector2(132.0 * T + T / 2.0, 12.0 * T - 1.0)
	var out := [0]
	var track := func():
		p.global_position = hold
		p.velocity = Vector2.ZERO
		for n in get_nodes_in_group("enemy_shot"):
			if n.global_position.x > 126.0 * T:
				out[0] += 1
	physics_frame.connect(track)
	await _frames(240)
	physics_frame.disconnect(track)
	_clear(p)
	_check(out[0] > 0, "L4 tell: the hidden turret's shots fly out of the west wall into the shaft (%d shot-frames)" % out[0])
	await _free(lv)
	# The room: from the east wall a kick jump west (dash) crosses the shaft into the fake tiles.
	var reached := false
	for tries in 3:
		lv = _stage()
		p = await _player(lv, Vector2i(126, 11), ["ix"])
		p.in_dir = -1
		await _frames(60)
		_clear(p)
		reached = _cell(p).x <= 124
		await _free(lv)
		if reached:
			break
	_check(reached, "L4: a body pressing into the west wall at rows 10-12 passes the fake tiles into the room")
	# The way a player gets there: BASIC_MIN from CP3 (up the east wall, a kick jump across
	# the shaft into the fake tiles), replayed on each body.
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(Vector2i(122, 12), CPS[2], "", ch, Rect2i(118, 8, 7, 5))
		_check(r.ok, "L4 (ANY): %s climbs from CP3, kick-jumps across the final shaft into the fake tiles and stands in the room (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


# --- the default road ------------------------------------------------------------------------------

## Holding right (never Down) from the deck end and from CP3: every body walks off the deck
## onto ledge W1, the lid, the lab platform, past CP3 and across the final shaft's lid to the
## climbing wall, where it stops (cell (132,17)). Down + jump on the shaft lid drops to the foot.
func test_default_road() -> void:
	for start in [Vector2i(100, 9), CPS[2]]:
		for ch in ["ix", "sable", "echo"]:
			var lv = _stage()
			var p = await _player(lv, start, [ch])
			p.in_dir = 1
			await _frames(420 if start.x == 100 else 240)
			_clear(p)
			await _frames(20)
			var cell := _cell(p)
			_check(cell == Vector2i(132, 17) and p.is_on_floor(),
					"default road: %s holds right from %s and stops on the shaft lid at the climbing wall (cell %s)" % [ch.to_upper(), start, cell])
			if start == CPS[2]:
				p.in_down = true
				p.in_jump = true
				await _frames(6)
				_clear(p)
				await _frames(60)
				cell = _cell(p)
				_check(cell.y == 22, "shaft lid: %s drops to the shaft foot with Down + jump (cell %s)" % [ch.to_upper(), cell])
			await _free(lv)
	_done += 1


# --- respawn safety --------------------------------------------------------------------------------
## A death reloads the level with its enemies (main.gd), so the respawn cell must not be in
## a turret's line: IX idles 6 s on each checkpoint, nothing removed, god mode off.
func test_checkpoint_idle() -> void:
	for c in CPS:
		var lv = _stage(true)
		var p = await _player(lv, c, ["ix"])
		p.god_mode = false
		var hp0: int = p.hp
		await _frames(360)
		_check(p.hp == hp0, "checkpoint %s: 6 s idle with every enemy live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_training_test.gd -- --capture=/abs/dir [--view=2940x1846]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD)
## with IX standing at each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_range_spawn", Vector2i(4, 22)], ["z1_range_mid", Vector2i(14, 22)], ["z1_step_door", Vector2i(26, 20)],
	["z2_yard_dip", Vector2i(36, 24)], ["z2_catwalk_a", Vector2i(41, 19)], ["z2_catwalk_b", Vector2i(47, 16)],
	["l1_tell_yard", Vector2i(44, 22)], ["cp1_tower_door", Vector2i(52, 16)], ["z3_balcony", Vector2i(57, 16)],
	["z3_shaft_foot", Vector2i(61, 22)], ["z3_rest", Vector2i(63, 13)], ["cp2_portal", Vector2i(70, 9)],
	["z4_deck", Vector2i(74, 9)], ["z4_plinth_a", Vector2i(82, 7)], ["z4_plinth_b", Vector2i(96, 7)],
	["z4_deck_end", Vector2i(103, 9)], ["l2_bay", Vector2i(111, 8)], ["z5_ledge_w1", Vector2i(106, 13)],
	["z5_lid", Vector2i(108, 17)], ["z5_hall_west", Vector2i(70, 22)], ["z5_hall_dais", Vector2i(86, 22)],
	["z5_hall_east", Vector2i(100, 22)], ["l3_crack_bay", Vector2i(109, 22)], ["l3_cubby", Vector2i(115, 22)],
	["l3_pipe_mouth", Vector2i(128, 22)], ["cp3_lab", Vector2i(114, 17)], ["l2_shaft_below", Vector2i(116, 17)],
	["z6_corridor", Vector2i(122, 17)], ["z6_lid", Vector2i(131, 17)], ["l4_tell_climb", Vector2i(132, 10), true],
	["z6_roof", Vector2i(136, 5)], ["z6_goal", Vector2i(144, 4)],
	# Secret interiors last: entering a cover fades it for the rest of the life.
	["l1_inside", Vector2i(53, 22)], ["l4_inside", Vector2i(121, 12)],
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
	main.start_stage("training")
	await _frames(40)
	var tag := "%dx%d" % [root.get_window().size.x, root.get_window().size.y]
	# `--shots=a,b` captures only the shots whose names contain one of the words.
	var pick: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			pick = a.trim_prefix("--shots=").split(",")
	for sh in SHOTS:
		if not pick.is_empty() and pick.filter(func(w): return sh[0].contains(w)).is_empty():
			continue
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
		# A third element pins the body in the air (a climber on a wall).
		for k in 45:
			if sh.size() > 2:
				p.global_position = Vector2(sh[1].x * T + T / 2.0, (sh[1].y + 1) * T - 1.0)
				p.velocity = Vector2.ZERO
			await physics_frame
		RenderingServer.force_draw(false)
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(dir.path_join("training_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
