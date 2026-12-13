extends SceneTree
## Cryo Narwhal (BIBLE 7.5): stage-specific proofs on the REAL engine (level.gd +
## player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_cryo_narwhal_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsule, tank ids, the crack, switch and hatch);
## - ranger_1 (types F + E + T, keys ECHO_CRAWL | IX_BRAVE | IX_DEFENSE | IX_DRILL):
##   ECHO copies the pump-room walker, crawls the pipe and takes the capsule; IX in Brave or
##   Defense (full charge) or with Core Drill breaks the cracked wall from the firing ledge
##   across the trench and swims in; every non-key configuration (IX in each other armor
##   with every other weapon, SABLE in every style, ECHO, ECHO in the crawler form, dash,
##   wall kicks on the crack's own face, full-core specials, tag swaps) leaves the crack
##   standing and the capsule untouched, and no full-size body enters the pipe;
## - the lab's exit: hatch Q is solid until a body touches switch Z (shots do nothing), and
##   IX, SABLE and ECHO climb out through it to the east bank;
## - cryo_narwhal_mast (IX_BOOST): Boost flight from the canopy floor lands on the slab;
##   jumps, dash jumps, ECHO hover, Nova, Drive and tag strikes stay below it and survive;
## - cryo_narwhal_roof (ANY): IX, SABLE and ECHO replay the validator's BASIC_MIN route;
## - the default road (hold right from CP2, CP3 and CP4) and respawn safety (6 s idle on
##   every checkpoint with enemies live).
## Tests never write the save (Game.save_enabled = false, switch memory cleared, save.json's
## modification time compared at the end). The last line checks that every test function
## ran to its end (an aborted function would otherwise still print "0 failed").

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Pickup = preload("res://scripts/level/pickup.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Replay = preload("res://tools/levels/replay.gd")

const PATH := "res://levels/cryo_narwhal.txt"
const ID := "cryo_narwhal"
const T := 16.0
const SAVE := "user://save.json"

## Checkpoints (feet cells), P first.
const CPS := [Vector2i(48, 11), Vector2i(71, 31), Vector2i(81, 21), Vector2i(82, 35), Vector2i(117, 23),
		Vector2i(151, 14), Vector2i(175, 40)]
## The firing ledge across the trench (c162-164, floor r33): feet cells on row 32.
const LEDGE := Vector2i(163, 32)
## The cracked wall c154 rows 30-32: its trench-side face.
const CRACK_FACE_X := 155.0 * T
const LAB_TOP_Y := 30.0 * T
const CAPSULE := Vector2i(140, 32)
const SWITCH := Vector2i(151, 32)
## The pump room floor (r33) west of the pipe mouth (c126, r32).
const PUMP := Vector2i(120, 32)
const PIPE_MOUTH_X := 126.0 * T
## The mast canopy: slab c31-33 row 4, tank (32,3); launch cells beside the slab.
const MAST_TANK := Vector2i(32, 3)
const MAST_LAUNCH := [Vector2i(29, 11), Vector2i(35, 11), Vector2i(32, 11)]
const SLAB_TOP_Y := 4.0 * T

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
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var save_t0 := FileAccess.get_modified_time(SAVE) if FileAccess.file_exists(SAVE) else -1
	var tests := ["test_contents", "test_lab_keys", "test_lab_non_keys", "test_lab_echo_crawl",
			"test_pipe_full_size", "test_hatch", "test_mast_boost", "test_mast_non_keys",
			"test_roof_replay", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	var save_t1 := FileAccess.get_modified_time(SAVE) if FileAccess.file_exists(SAVE) else -1
	_check(save_t0 == save_t1, "the save file was not written (mtime %d -> %d)" % [save_t0, save_t1])
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_cryo_narwhal_test: %d passed, %d failed" % [_pass, _fail])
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

## The real stage; enemies removed unless `keep` names their glyph cells to keep.
func _stage(keep := []):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = ID
	lv.condition = func(_req): return false
	root.add_child(lv)
	lv.load_from_file(PATH)
	for c in lv.entities():
		if c.is_in_group("enemy"):
			var cell := Vector2i(int(c.position.x / T), int((c.position.y - 1.0) / T))
			if not keep.has(cell):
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


func _cell_of(p) -> Vector2i:
	return Vector2i(int(p.global_position.x / T), int((p.global_position.y - 1.0) / T))


func _face(p, dir: int) -> void:
	p.in_dir = dir
	await _frames(2)
	p.in_dir = 0
	await _frames(2)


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


func _collected(pk) -> Array:
	var got := [false]
	if pk != null:
		pk.collected.connect(func(_p): got[0] = true)
	return got


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage()
	await _frames(2)
	_check(lv.meta.get("id") == ID and lv.meta.get("name") == "CRYO NARWHAL" and lv.meta.get("order") == "4"
			and lv.meta.get("boss") == "res://scripts/enemies/cryo_narwhal.gd" and lv.meta.get("weapon") == "freeze_lance"
			and lv.meta.get("desc") == "극지 심해 기지 · 약점 HEAT MIRAGE",
			"header values kept (id, name, desc, order, boss, weapon)")
	_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
	_check(lv.width == 210 and lv.height == 44, "size 210 x 44 (%d x %d)" % [lv.width, lv.height])
	var parts := []
	var tanks := []
	for c in lv.entities():
		if c is Pickup:
			if c.kind == "hp":
				tanks.append(c.pickup_id)
			else:
				parts.append(c.part_id)
	tanks.sort()
	_check(parts == ["ranger_1"], "one capsule half: ranger_1 (%s)" % str(parts))
	_check(tanks == ["cryo_narwhal_mast", "cryo_narwhal_roof"], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(lv.breakables.size() == 1, "one cracked wall (the lab's trench wall)")
	var cps: Array = lv.checkpoints.map(func(cp): return Vector2i(int(cp.position.x / T), int((cp.position.y - 1.0) / T)))
	cps.sort()
	var want := CPS.duplicate()
	want.sort()
	_check(cps == want, "7 checkpoints where the chapter puts them (%s)" % str(cps))
	_check(lv.switches.size() == 1 and lv.gates.size() == 1 and lv.persist_groups.is_empty(),
			"one switch and one hatch (group c), nothing persist (a descent has no shortcut)")
	await _free(lv)
	_done += 1


# --- ranger_1: the cracked wall from the firing ledge (type E) ---------------------------------------

## From the firing ledge: dash-jump west across the 7 tiles of water into the broken wall's
## opening and walk on to the capsule (the switch on the way opens the hatch).
func _swim_in(p, got: Array) -> bool:
	for attempt in 3:
		p.in_dir = -1
		p.in_dash = true
		await physics_frame
		p.in_jump = true
		await _frames(8)
		p.in_jump = false
		for i in 240:
			await physics_frame
			if got[0] or (p.is_on_floor() and p.global_position.x < CRACK_FACE_X - 4.0):
				break
		p.in_dash = false
		if p.global_position.x < CRACK_FACE_X:
			break
	p.in_dir = -1
	for i in 360:
		await physics_frame
		if got[0]:
			break
	_clear(p)
	return got[0]


func test_lab_keys() -> void:
	for armor in ["brave", "defense"]:
		var lv = _stage()
		var p = await _player(lv, LEDGE, ["ix"], armor)
		await _face(p, -1)
		await _charge_shot(p)
		var broke: bool = _crack(lv) == null
		_check(broke, "ranger_1 key IX_%s: a full charge from the firing ledge breaks the crack 7 tiles away" % armor.to_upper())
		var got := _collected(_pickup(lv, "ranger_1"))
		_check(broke and await _swim_in(p, got), "ranger_1 key IX_%s: swims in and takes the capsule (at %s)" % [armor.to_upper(), _cell_of(p)])
		await _free(lv)
	var lv = _stage()
	var p = await _player(lv, LEDGE, ["ix"])
	p.weapons = ["buster"] + WeaponShot.ORDER
	p.weapon_index = WeaponShot.ORDER.find("core_drill") + 1
	await _face(p, -1)
	await _frames(60)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	await _frames(60)
	var broke: bool = _crack(lv) == null
	_check(broke, "ranger_1 key IX_DRILL: Core Drill from the firing ledge breaks the crack (weapon %d)" % p.weapon_index)
	var got := _collected(_pickup(lv, "ranger_1"))
	_check(broke and await _swim_in(p, got), "ranger_1 key IX_DRILL: swims in and takes the capsule (at %s)" % _cell_of(p))
	await _free(lv)
	_done += 1


## Every shot a body has (buster charge, every weapon but Core Drill), then the same at the
## crack's face (dash-jump over the water to it, kick off it, attack while sliding).
func _non_key_attempts(p) -> void:
	await _face(p, -1)
	await _charge_shot(p)
	if p.character == "sable":
		await _saber_combo(p)
	if p.character == "ix" and p.weapons.size() > 1:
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
	# Over the water to the face: dash jump, then kick off the crack's face repeatedly
	# (every kick ends with a slash / shot and a charge release against it).
	p.in_dir = -1
	p.in_dash = true
	await physics_frame
	p.in_jump = true
	await _frames(10)
	p.in_jump = false
	p.in_dash = false
	for k in 8:
		await _frames(10)
		p.in_jump = true
		await _frames(10)
		p.in_jump = false
		p.in_shoot = true
		await _frames(3)
		p.in_shoot = false
		if p.character == "sable":
			await _saber_combo(p)
	p.in_special = true
	p.in_jump = true
	await _frames(30)
	_clear(p)
	await _frames(40)


func _track_lab(p, best: Array) -> Callable:
	var f := func():
		if p.global_position.y > LAB_TOP_Y:
			best[0] = minf(best[0], p.global_position.x)
	physics_frame.connect(f)
	return f


func test_lab_non_keys() -> void:
	var configs := [["ix", "neutral"], ["ix", "boost"], ["ix", "ranger"], ["ix", "ultimate"], ["echo", ""],
			["sable", "flash"], ["sable", "crush"], ["sable", "counter"]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, LEDGE, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		if cfg[0] == "sable":
			p.attack.style = {"flash": 0, "crush": 1, "counter": 2}[cfg[1]]
		var got := _collected(_pickup(lv, "ranger_1"))
		var min_x := [INF]
		var f := _track_lab(p, min_x)
		await _non_key_attempts(p)
		physics_frame.disconnect(f)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(_crack(lv) != null and not got[0] and min_x[0] > CRACK_FACE_X - 1.0,
				"ranger_1 non-key %s: crack stands, capsule untouched, body never past the face (min x %.1f, face %.1f)" % [name, min_x[0], CRACK_FACE_X])
		await _free(lv)
	var specials := [["boost drive", ["ix"], "boost"], ["ultimate nova", ["ix"], "ultimate"],
			["ranger snipe", ["ix"], "ranger"], ["IX+ECHO tag mid-dash", ["ix", "echo"], "neutral"],
			["IX+SABLE tag mid-dash", ["ix", "sable"], "neutral"],
			["IX boost+ECHO tag with special", ["ix", "echo"], "boost"]]
	for sp in specials:
		var lv = _stage()
		var p = await _player(lv, LEDGE, sp[1], sp[2])
		var got := _collected(_pickup(lv, "ranger_1"))
		var min_x := [INF]
		var a0 := [p.active]
		var swaps := [0]
		var used := [0]
		var track := func():
			if p.global_position.y > LAB_TOP_Y:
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
			await _frames(60)
		_clear(p)
		await _frames(60)
		physics_frame.disconnect(track)
		var acted: bool = swaps[0] > 0 if sp[1].size() > 1 else used[0] > 0
		_check(acted and _crack(lv) != null and not got[0] and min_x[0] > CRACK_FACE_X - 1.0,
				"ranger_1 non-key %s at full core: %s, crack stands, capsule untouched (min x %.1f)"
				% [sp[0], ("%d tag swaps" % swaps[0]) if sp[1].size() > 1 else ("special fired (core spent %d frames)" % used[0]), min_x[0]])
		await _free(lv)
	# ECHO in the crawler form at the crack: the crack is a full wall, no 1-tile gap.
	var lv = _stage()
	var p = await _player(lv, LEDGE, ["echo"])
	var small: bool = p.set_mini(true)
	var got := _collected(_pickup(lv, "ranger_1"))
	var min_x := [INF]
	var f := _track_lab(p, min_x)
	p.in_dir = -1
	p.in_dash = true
	await physics_frame
	p.in_jump = true
	await _frames(8)
	p.in_jump = false
	await _frames(120)
	physics_frame.disconnect(f)
	_clear(p)
	await _frames(20)
	_check(small and _crack(lv) != null and not got[0] and min_x[0] > CRACK_FACE_X - 1.0,
			"ranger_1 non-key ECHO crawler at the crack: no way in (min x %.1f)" % min_x[0])
	await _free(lv)
	_done += 1


# --- ranger_1: the pipe from the pump room (type F) ----------------------------------------------------

## ECHO shoots the pump-room walker with the copy round, takes its crawler form and crawls
## the covered pipe into the lab to the capsule.
func test_lab_echo_crawl() -> void:
	var lv = _stage([Vector2i(124, 32)])
	var walker = null
	for c in lv.entities():
		if c.get_script() == Walker:
			walker = c
	var p = await _player(lv, PUMP, ["echo"])
	var got := _collected(_pickup(lv, "ranger_1"))
	await _face(p, 1)
	for k in 12:
		if p.attack.copy != "":
			break
		p.in_down = true
		await _frames(4)
		p.in_special = true
		await _frames(3)
		p.in_special = false
		await _frames(50)
	p.in_down = false
	var copied: bool = p.attack.copy == "mini"
	_check(walker != null and copied, "ECHO copies the pump-room walker with the copy round (copy %s)" % p.attack.copy)
	p.in_special = true
	await _frames(3)
	p.in_special = false
	await _frames(10)
	_check(p.mini, "ECHO takes the crawler form")
	p.in_dir = 1
	for i in 600:
		await physics_frame
		if got[0]:
			break
		if p.global_position.x > 139.0 * T:
			p.in_dir = -1
	_clear(p)
	_check(got[0], "ranger_1 key ECHO_CRAWL: the crawler crosses the pipe and takes the capsule (at %s)" % _cell_of(p))
	await _free(lv)
	_done += 1


## No full-size body enters the 1-tall pipe: walking, dashing, crouching and jumping at the
## mouth leave every body in the pump room.
func test_pipe_full_size() -> void:
	for cfg in [["ix", "neutral"], ["ix", "boost"], ["ix", "ultimate"], ["sable", ""], ["echo", ""]]:
		var lv = _stage()
		var p = await _player(lv, PUMP, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		var max_x := [-INF]
		var f := func(): max_x[0] = maxf(max_x[0], p.global_position.x)
		physics_frame.connect(f)
		p.in_dir = 1
		await _frames(60)
		p.in_dash = true
		await _frames(30)
		p.in_dash = false
		p.in_down = true
		await _frames(30)
		p.in_down = false
		for k in 3:
			p.in_jump = true
			await _frames(10)
			p.in_jump = false
			await _frames(30)
		p.in_dash = true
		p.in_special = true
		await _frames(30)
		physics_frame.disconnect(f)
		_clear(p)
		await _frames(10)
		var name: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		_check(max_x[0] < PIPE_MOUTH_X + 2.0, "pipe: full-size %s stays out of the pipe (max x %.1f, mouth %.1f)" % [name, max_x[0], PIPE_MOUTH_X])
		await _free(lv)
	_done += 1


# --- the lab's exit: switch Z and hatch Q ------------------------------------------------------------

func _gate_open(lv) -> bool:
	return lv.open_groups.has("c")


func test_hatch() -> void:
	# From the seabed above, Q holds a body (solid) before the switch.
	var lv = _stage()
	var p = await _player(lv, Vector2i(145, 27), ["ix"])
	await _frames(60)
	_check(not _gate_open(lv) and p.is_on_floor() and _cell_of(p).y == 27, "hatch Q is solid from above on a first visit (body at %s)" % _cell_of(p))
	await _free(lv)
	# Shots and slashes at the switch do nothing.
	for ch in ["ix", "echo", "sable"]:
		lv = _stage()
		p = await _player(lv, Vector2i(147, 32), [ch])
		await _face(p, 1)
		if ch == "sable":
			await _saber_combo(p)
		else:
			await _charge_shot(p)
			for k in 6:
				p.in_shoot = true
				await _frames(3)
				p.in_shoot = false
				await _frames(8)
		await _frames(30)
		_check(not _gate_open(lv), "switch Z: %s's shots / slashes from 3 tiles do not open the hatch" % ch.to_upper())
		await _free(lv)
	# A body touches it (the crawler too), then climbs out through Q to the bank.
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(Vector2i(151, 14), Vector2i(148, 32), "", ch)
		_check(r.ok and r.get("opened", false), "lab exit: %s touches switch Z, climbs out through hatch Q and reaches the bank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	lv = _stage()
	p = await _player(lv, Vector2i(149, 32), ["echo"])
	p.set_mini(true)
	p.in_dir = 1
	for i in 90:
		await physics_frame
		if _gate_open(lv):
			break
	_clear(p)
	_check(_gate_open(lv), "switch Z: the crawler's body opens the hatch")
	await _free(lv)
	_done += 1


# --- cryo_narwhal_mast: the flight slab (IX_BOOST) ---------------------------------------------------

## Jump, then a second press in the air starts the flight; drifts onto the slab once the
## feet are above its top.
func _boost_flight(p, slab_x: float) -> void:
	p.in_jump = true
	await _frames(16)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	for i in 120:
		await physics_frame
		if p.global_position.y < SLAB_TOP_Y - 4.0:
			p.in_dir = int(signf(slab_x - p.global_position.x)) if absf(slab_x - p.global_position.x) > 2.0 else 0
		if p.is_on_floor() and i > 20:
			break
	p.in_jump = false
	p.in_dir = 0
	await _frames(40)


func test_mast_boost() -> void:
	for start in [MAST_LAUNCH[0], MAST_LAUNCH[1]]:
		var lv = _stage()
		var p = await _player(lv, start, ["ix"], "boost")
		p.god_mode = false
		p.set_core(100.0)
		var got := _collected(_pickup(lv, "cryo_narwhal_mast"))
		await _boost_flight(p, MAST_TANK.x * T + T / 2.0)
		_check(got[0] and p.hp == p.max_hp, "mast: Boost flight from the canopy floor at %s lands on the slab and takes the tank, no spike touched (hp %d)" % [start, p.hp])
		await _free(lv)
	_done += 1


func test_mast_non_keys() -> void:
	var configs := [["ix", "neutral", "jump"], ["ix", "neutral", "dash jump"], ["ix", "brave", "air dash"],
			["ix", "ultimate", "air dash + hover"], ["sable", "", "dash jump"], ["echo", "", "hover"],
			["ix", "ultimate", "nova"], ["ix", "boost", "drive (no flight)"], ["ix+echo", "neutral", "tag strike"]]
	for cfg in configs:
		for start in MAST_LAUNCH:
			var chars: Array = ["ix", "echo"] if cfg[0] == "ix+echo" else [cfg[0]]
			var lv = _stage()
			var p = await _player(lv, start, chars, cfg[1] if chars[0] == "ix" else "neutral")
			p.god_mode = false
			var got := _collected(_pickup(lv, "cryo_narwhal_mast"))
			var top := [INF]
			var f := func(): top[0] = minf(top[0], p.global_position.y)
			physics_frame.connect(f)
			var dir := 1 if start.x < MAST_TANK.x else -1
			match cfg[2]:
				"jump":
					p.in_jump = true
					await _frames(30)
				"dash jump":
					p.in_dir = dir
					p.in_dash = true
					await physics_frame
					p.in_jump = true
					await _frames(30)
				"air dash", "air dash + hover":
					p.in_jump = true
					await _frames(18)
					p.in_dash = true
					p.in_dir = dir
					await _frames(12)
					p.in_jump = false
					await physics_frame
					p.in_jump = true
					await _frames(30)
				"hover":
					p.in_jump = true
					await _frames(18)
					p.in_jump = false
					await physics_frame
					p.in_jump = true
					p.in_dir = dir
					await _frames(50)
				"nova", "drive (no flight)":
					p.set_core(100.0)
					p.in_jump = true
					await _frames(14)
					p.in_dir = dir
					p.in_special = true
					await _frames(4)
					p.in_special = false
					await _frames(40)
				"tag strike":
					p.swap_cooldown = 0.0
					p.in_jump = true
					await _frames(14)
					p.in_dir = dir
					p.in_tag = true
					await _frames(3)
					p.in_tag = false
					p.in_shoot = true
					await _frames(30)
			_clear(p)
			await _frames(60)
			physics_frame.disconnect(f)
			var name: String = "%s %s" % [cfg[0].to_upper(), (cfg[1] + " ") if cfg[1] != "" and cfg[1] != "neutral" else ""]
			_check(not got[0] and top[0] > SLAB_TOP_Y and p.hp == p.max_hp and p.is_alive(),
					"mast non-key %s%s from %s: stays below the slab and survives (top y %.1f, slab top %.1f, hp %d)"
					% [name, cfg[2], start, top[0], SLAB_TOP_Y, p.hp])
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
		return {"ok": false, "log": ["BASIC_MIN finds no route from %s to %s" % [start, target]], "route": []}
	var route: Array = res.planner.route(res, tn)
	_forget_groups()
	var rp = Replay.new()
	rp.setup(self, PATH, ID, {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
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
	if id != "":
		var pk = _pickup(rp.lv, id)
		if pk != null:
			pk.collected.connect(func(_p): rp.fired = "reward")
	var r: Dictionary = await rp.run(route, [target])
	r["opened"] = rp.lv.open_groups.has("c")
	rp.teardown()
	await _frames(2)
	r["route"] = route
	r["hops"] = hops
	return r


func test_roof_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		# From CP3 back into the tank's dry air, up the east wall into the roof corridor,
		# the dash jump over the spikes to the tank.
		var r := await _replay_to(Vector2i(104, 14), CPS[4], "cryo_narwhal_roof", ch)
		_check(r.ok, "cryo_narwhal_roof (ANY): %s climbs into the roof corridor and takes the tank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))) if not r.ok else ""])
	_done += 1


# --- the default road --------------------------------------------------------------------------------
## Each body holds right for 3 s from the checkpoint before each branch: from CP2 it sinks
## into the crawlway (the lower road) and stops at the bulkhead sill; from CP3 it walks over
## the lid (not into the pump room) and stops at the reservoir's west bank; from CP4 it walks
## off the bank onto shelf A and on down to shelf B (the trench descent).
func test_default_road() -> void:
	for ch in ["ix", "sable", "echo"]:
		for case in [[CPS[1], "CP2", func(c): return c.y == 35 and c.x >= 86 and c.x <= 89],
				[CPS[4], "CP3", func(c): return c.y == 23 and c.x >= 122 and c.x <= 124],
				[CPS[5], "CP4", func(c): return c.y == 27 and c.x >= 167 and c.x <= 172]]:
			var lv = _stage()
			var p = await _player(lv, case[0], [ch])
			p.god_mode = false
			p.in_dir = 1
			await _frames(180)
			_clear(p)
			for i in 180:
				await physics_frame
				if p.is_on_floor():
					break
			await _frames(10)
			var cell := _cell_of(p)
			_check(case[2].call(cell) and p.is_on_floor() and p.is_alive() and p.hp == p.max_hp,
					"default road: %s holds right from %s and ends on the road (cell %s, hp %d)" % [ch.to_upper(), case[1], cell, p.hp])
			await _free(lv)
	_done += 1


# --- respawn safety --------------------------------------------------------------------------------------
## A death reloads the level with its enemies (main.gd), so the respawn cell must not be in a
## turret's line or a flyer's reach: IX idles 6 s on each checkpoint, nothing removed, god
## mode off.
func test_checkpoint_idle() -> void:
	for c in CPS:
		_forget_groups()
		var lv = Level.new()
		lv.stage_id = ID
		lv.condition = func(_req): return false
		root.add_child(lv)
		lv.load_from_file(PATH)
		var p = await _player(lv, c, ["ix"])
		p.god_mode = false
		var hp0: int = p.hp
		await _frames(360)
		_check(p.hp == hp0 and p.is_alive(), "checkpoint %s: 6 s idle with enemies live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_cryo_narwhal_test.gd -- --capture=/abs/dir [--view=2940x1846]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD) with
## IX standing at each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_spawn", Vector2i(4, 10)], ["z1_ice_run", Vector2i(12, 13)], ["z1_canopy", Vector2i(30, 11)],
	["mast_slab", Vector2i(32, 3)], ["z1_notch", Vector2i(37, 11)], ["cp1_rim", Vector2i(48, 11)],
	["z2_pool_deck1", Vector2i(57, 17)], ["z2_pool_deck2", Vector2i(60, 23)], ["z2_pool_floor", Vector2i(62, 31)],
	["cp2_airlock", Vector2i(71, 31)], ["z3_lift_top", Vector2i(79, 21)], ["cp2b_deck", Vector2i(81, 21)],
	["z3_deck_wells", Vector2i(93, 19)], ["z3_deck_door", Vector2i(100, 21)],
	["cp2c_crawlway", Vector2i(82, 35)], ["z3_crawl_spikes", Vector2i(95, 35)],
	["tank_glass_lower", Vector2i(100, 35)], ["tank_inside", Vector2i(107, 24)], ["tank_floor", Vector2i(111, 35)],
	["roof_corridor", Vector2i(110, 14)], ["roof_tank", Vector2i(104, 14)],
	["cp3_sill", Vector2i(117, 23)], ["pump_room_tell", Vector2i(121, 32)],
	["z4_reservoir_west", Vector2i(127, 20)], ["z4_floes", Vector2i(136, 17)], ["z4_portholes", Vector2i(140, 20)],
	["z4_e1_step", Vector2i(147, 17)], ["cp4_bank", Vector2i(151, 14)],
	["lab_inside_capsule", Vector2i(141, 32)], ["lab_switch", Vector2i(150, 32)], ["lab_hatch_seabed", Vector2i(145, 27)],
	["z5_shelf_a", Vector2i(163, 20)], ["z5_shelf_b", Vector2i(170, 27)], ["crack_tell_ledge", Vector2i(163, 32)],
	["z5_grille", Vector2i(161, 40)], ["cp5_dry_lock", Vector2i(175, 40)], ["boss_room", Vector2i(185, 40)],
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
	main.start_stage(ID)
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
		img.save_png(dir.path_join("cryo_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
