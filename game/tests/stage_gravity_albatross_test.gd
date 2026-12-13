extends SceneTree
## Gravity Albatross (BIBLE 7.3): stage-specific proofs on the REAL engine (level.gd +
## player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_gravity_albatross_test.gd
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsule, tank ids, checkpoints, switches, gates, @alt);
## - gravity_albatross_crate (type F, key ECHO_CRAWL): ECHO's crawler walks through the crate
##   pipe, takes the tank and leaves by the east mouth; every non-key configuration (IX in
##   each armor, SABLE, ECHO standing, tag swaps, dashes, kicks on the crate's faces, Boost
##   flight and specials at full core) never enters the pipe and leaves the tank;
## - ranger_2 (type B + K, ANY): IX, SABLE and ECHO each reach the capsule from CP3b along the
##   validator's BASIC_MIN route (trapdoor, girder exam, kick shaft), replayed by
##   tools/levels/replay.gd (enemies removed);
## - the well exit: gate Q is solid from the stern shaft until a body touches switch J, and
##   the kick shaft's foot leads out along the bottom corridor through Q once it has;
## - gravity_albatross_relay and FRAGMENT `b` (type I + H, IX_BOOST + FLAG(cleared:...)): Boost
##   flight with the flag reaches the relay, takes the tank and fires the hidden arena; the
##   flag without Boost (IX neutral / Brave dive / Ultimate air dash / Defense / Ranger, ECHO
##   hover, SABLE, IX+ECHO tag hover) never enters the chimney's updraft; Boost without the
##   flag stops under the sealed hatch;
## - the default road from CP2: hold right, the airlock hatch opens and lift A carries each
##   body onto gantry tower T1 (the signature climb starts on its own);
## - respawn safety: IX idles 6 s on every checkpoint with enemies live and loses no HP.
## The last line checks that every test function ran to its end (an aborted function would
## otherwise still print "0 failed"). Tests never write the save.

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

const PATH := "res://levels/gravity_albatross.txt"
const T := 16.0
## Crate pipe c16-22 on row 40 (floor r41), tank at (19,40); mouths at c15 and c23.
const PIPE_X0 := 16
const PIPE_X1 := 22
const CRATE_TANK := "gravity_albatross_crate"
const PIPE_WEST := Vector2i(13, 40)
const PIPE_EAST := Vector2i(23, 40)
## Ballast Well: capsule (95,34) on the slab's top, switch J (106,33) at the kick shaft's top,
## exit corridor c107-149 r38-40 along the bottom to gate Q (c150 r38-40) onto the shaft floor.
const CAPSULE := Vector2i(95, 34)
const CP3B := Vector2i(106, 27)
const SHAFT_FLOOR := Vector2i(152, 40)
## FRAGMENT flight stub: chimney c172-173 (updraft r15-32, hatch r33-34), hangar floor r41.
const UNDER_CHIMNEY := Vector2i(172, 40)
const RELAY_TANK := "gravity_albatross_relay"
const CHIMNEY_LIFT_BOTTOM := 33.0 * T   # bottom edge of the lowest updraft cell (r32)
const CHECKPOINTS := [Vector2i(28, 40), Vector2i(50, 23), Vector2i(85, 11), Vector2i(106, 27),
		Vector2i(130, 11), Vector2i(153, 27), Vector2i(153, 40), Vector2i(183, 40)]

var _pass := 0
var _fail := 0
var _done := 0
var _save_mtime := 0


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
	_save_mtime = _save_time()
	# `-- --only=crate,relay` runs the tests whose names contain one of the words.
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var tests := ["test_contents", "test_crate_key", "test_crate_non_keys", "test_well_exit",
			"test_ranger_2_replay", "test_relay_key", "test_relay_flag_without_boost",
			"test_relay_boost_without_flag", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_save_time() == _save_mtime, "the user's save file was not written (mtime %d)" % _save_mtime)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_gravity_albatross_test: %d passed, %d failed" % [_pass, _fail])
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


func _save_time() -> int:
	var path := ProjectSettings.globalize_path("user://save.json")
	return FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0


# --- harness -------------------------------------------------------------------------------------

## The real stage. `after`: every @alt / @change requirement met (this boss beaten, so the
## hangar hatches are open; hidden_require is met too). Enemies removed unless `enemies`.
func _stage(after := false, enemies := false):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = "gravity_albatross"
	lv.condition = func(_req): return after
	root.add_child(lv)
	lv.load_from_file(PATH)
	if not enemies:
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
	if "in_tag" in p:
		p.in_tag = false


func _free(lv) -> void:
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	lv.queue_free()
	await _frames(3)


func _pickup(lv, id: String):
	for c in lv.entities():
		if c is Pickup and (c.pickup_id == id or c.part_id == id):
			return c
	return null


func _cell_of(p) -> Vector2i:
	return Vector2i(int(floor(p.global_position.x / T)), int(floor((p.global_position.y - 1.0) / T)))


func _face(p, dir: int) -> void:
	p.in_dir = dir
	await _frames(2)
	p.in_dir = 0
	await _frames(2)


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	var lv = _stage(false, true)
	await _frames(2)
	_check(lv.meta.get("id") == "gravity_albatross" and lv.meta.get("name") == "GRAVITY ALBATROSS" and lv.meta.get("order") == "2"
			and lv.meta.get("boss") == "res://scripts/enemies/gravity_albatross.gd" and lv.meta.get("weapon") == "gravity_wing"
			and lv.meta.get("desc", "").contains("REFRACTION BEAM"),
			"header values kept (id, name, order, boss, weapon, desc)")
	_check(lv.meta.get("hidden_boss") == "res://scripts/enemies/fragment_lambda.gd" and lv.meta.get("hidden_id") == "fragment"
			and lv.meta.get("hidden_require") == "bosses:6+eclipse", "hidden boss header kept (FRAGMENT, bosses:6+eclipse)")
	_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
	_check(lv.width == 212 and lv.height == 46, "size 212 x 46 (%dx%d)" % [lv.width, lv.height])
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
	_check(parts == ["ranger_2"], "one capsule half: ranger_2 (%s)" % str(parts))
	_check(tanks == [CRATE_TANK, RELAY_TANK], "two HP tanks with stable ids (%s)" % str(tanks))
	_check(enemies >= 14 and enemies <= 30, "enemies within the 14-30 budget (%d)" % enemies)
	var cps := []
	for cp in lv.checkpoints:
		cps.append(Vector2i(int(floor(cp.position.x / T)), int(floor((cp.position.y - 1.0) / T))))
	_check(cps.size() == CHECKPOINTS.size() and CHECKPOINTS.all(func(c): return cps.has(c)),
			"%d checkpoints where the tests expect them (%s)" % [cps.size(), str(cps)])
	_check(lv.switches.size() == 3 and lv.gates.size() == 3 and lv.persist_groups.is_empty(),
			"three switch gates (airlock k, stern hatch s, well exit c), none persist")
	_check(lv.has_boss() and lv.boss_arena.size == Vector2(352, 176), "main arena 22 x 11 tiles")
	await _free(lv)
	# The hatches: sealed before this boss is beaten, open after; nothing else changes.
	var a = _stage(false)
	var b = _stage(true)
	var diff := []
	for y in a.height:
		for x in a.width:
			if a.cell(x, y) != b.cell(x, y):
				diff.append(Vector2i(x, y))
	var want := []
	for y in [33, 34]:
		for x in [172, 173]:
			want.append(Vector2i(x, y))
	for x in [162, 163, 164]:
		want.append(Vector2i(x, 34))
	_check(diff.size() == want.size() and want.all(func(c): return diff.has(c)),
			"@alt opens only the chimney hatch (172-173, r33-34) and the chute hatch (162-164, r34): %s" % str(diff))
	_check(b.has_arena("hidden") and b.arenas.hidden.rect.size == Vector2(352, 176), "hidden arena 22 x 11 tiles (after)")
	await _free(a)
	await _free(b)
	_done += 1


# --- gravity_albatross_crate: type F, ECHO_CRAWL ---------------------------------------------------

## Whether the body is inside the pipe this frame: feet on the dock floor row, centre between
## the pipe's mouths.
func _in_pipe(p) -> bool:
	var x: float = p.global_position.x
	return p.global_position.y > 40.5 * T and x > PIPE_X0 * T + 2.0 and x < (PIPE_X1 + 1) * T - 2.0


func test_crate_key() -> void:
	var lv = _stage()
	var p = await _player(lv, PIPE_WEST, ["echo"])
	var tank = _pickup(lv, CRATE_TANK)
	var got := [false]
	tank.collected.connect(func(_pk): got[0] = true)
	var small: bool = p.set_mini(true)
	var inside := [false]
	var track := func(): inside[0] = inside[0] or _in_pipe(p)
	physics_frame.connect(track)
	p.in_dir = 1
	for i in 240:
		await physics_frame
		if p.global_position.x > (PIPE_X1 + 1) * T + 6.0:
			break
	physics_frame.disconnect(track)
	_clear(p)
	await _frames(10)
	_check(small and p.mini, "crate key: ECHO is in the crawler form")
	_check(inside[0] and got[0], "crate key ECHO_CRAWL: the crawler walks into the pipe and takes the tank")
	_check(p.global_position.x > (PIPE_X1 + 1) * T and _cell_of(p).y == 40,
			"crate key: the crawler leaves by the east mouth onto the dock floor (cell %s), no crawl back" % _cell_of(p))
	await _free(lv)
	_done += 1


## Every move a non-key body has at the pipe mouth: walk and dash in, crouch, jump and kick on
## the crate's face, specials and flight at full core, a tag swap in mid-dash.
func _crate_attempts(p, dir: int) -> void:
	await _face(p, dir)
	p.in_dir = dir
	await _frames(40)
	p.in_down = true
	await _frames(20)
	p.in_down = false
	p.in_dash = true
	await _frames(30)
	p.in_dash = false
	for k in 5:
		p.in_jump = true
		await _frames(14)
		p.in_jump = false
		await _frames(4)
	for k in 3:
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
		p.in_dash = false
		p.in_down = true
		await _frames(30)
		p.in_down = false
		p.in_jump = true
		await _frames(12)
		p.in_jump = false
		await _frames(2)
		p.in_jump = true
		await _frames(30)
		p.in_jump = false
		await _frames(30)
	_clear(p)
	await _frames(30)


func test_crate_non_keys() -> void:
	var configs := [[["ix"], "neutral"], [["ix"], "boost"], [["ix"], "ultimate"], [["ix"], "brave"],
			[["ix"], "defense"], [["ix"], "ranger"], [["sable"], "neutral"], [["echo"], "neutral"],
			[["ix", "sable"], "boost"]]
	for cfg in configs:
		for side in [[PIPE_WEST, 1], [PIPE_EAST, -1]]:
			var lv = _stage()
			var p = await _player(lv, side[0], cfg[0], cfg[1])
			var tank = _pickup(lv, CRATE_TANK)
			var got := [false]
			tank.collected.connect(func(_pk): got[0] = true)
			var inside := [false]
			var track := func(): inside[0] = inside[0] or _in_pipe(p)
			physics_frame.connect(track)
			await _crate_attempts(p, side[1])
			physics_frame.disconnect(track)
			var name: String = "+".join(cfg[0]).to_upper() + (" " + cfg[1] if cfg[0][0] == "ix" else "")
			_check(not inside[0] and not got[0] and not p.mini,
					"crate non-key %s from the %s mouth: never inside the pipe, tank untouched" % [name, "west" if side[1] > 0 else "east"])
			await _free(lv)
	_done += 1


# --- well exit: switch J opens gate Q ---------------------------------------------------------------

func test_well_exit() -> void:
	# From the stern shaft, Q is a locked hatch until J fires.
	var lv = _stage()
	await _frames(2)
	_check(not lv.open_groups.has("c"), "gate Q closed on a first visit")
	var p = await _player(lv, SHAFT_FLOOR, ["ix"])
	var min_x := [INF]
	var track := func(): min_x[0] = minf(min_x[0], p.global_position.x)
	physics_frame.connect(track)
	p.in_dir = -1
	await _frames(40)
	p.in_dash = true
	await _frames(20)
	p.in_dash = false
	for k in 4:
		p.in_jump = true
		await _frames(14)
		p.in_jump = false
		await _frames(4)
	_clear(p)
	await _frames(20)
	physics_frame.disconnect(track)
	_check(not lv.open_groups.has("c") and min_x[0] > 151.0 * T, "from the shaft, Q stays shut and the body stays out (min x %.1f)" % min_x[0])
	await _free(lv)
	# From the top of the kick shaft (J): drop to the shore, walk the bottom corridor, out through Q.
	for ch in ["ix", "sable", "echo"]:
		lv = _stage()
		p = await _player(lv, Vector2i(106, 33), [ch])
		p.in_dir = 1
		var out := false
		for i in 900:
			# Walk east; hop the corridor's two stair steps at its east end.
			p.in_jump = p.global_position.x > 143.0 * T and (i % 40) < 20
			await physics_frame
			if p.global_position.x > 151.0 * T + 4.0:
				out = true
				break
		_clear(p)
		await _frames(10)
		_check(lv.open_groups.has("c") and out and _cell_of(p).y == 40,
				"well exit: %s fires J at the kick shaft's top, drops to the shore, walks the corridor and its stair out through Q onto the shaft floor (cell %s)" % [ch.to_upper(), _cell_of(p)])
		await _free(lv)
	_done += 1


# --- ranger_2: ANY, replayed on the real bodies -------------------------------------------------------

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
	rp.setup(self, PATH, "gravity_albatross", {}, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner({}))
	var pk = _pickup(rp.lv, id)
	if pk != null:
		pk.collected.connect(func(_p): rp.fired = "reward")
	var r: Dictionary = await rp.run(route, [target])
	rp.teardown()
	await _frames(2)
	r["route"] = route
	return r


func test_ranger_2_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(CAPSULE, CP3B, "ranger_2", ch)
		_check(r.ok, "ranger_2 (ANY): %s walks into the floating bay, rides the trapdoor down, crosses the girder exam, climbs the kick shaft and takes the capsule (%d steps%s)"
				% [ch.to_upper(), r.route.size(), ("; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 3)))) if not r.ok else ""])
	_done += 1


# --- gravity_albatross_relay and FRAGMENT: IX_BOOST + FLAG(cleared:gravity_albatross) -----------------

## A full Boost flight from the hangar floor under the chimney: jump, then a second press
## holds flight until the updraft takes over.
func _boost_flight(p) -> void:
	p.set_core(100.0)
	p.in_jump = true
	await _frames(18)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	await _frames(150)
	p.in_jump = false


func test_relay_key() -> void:
	var lv = _stage(true)
	var kinds := []
	lv.boss_triggered.connect(func(kind): kinds.append(kind))
	var p = await _player(lv, UNDER_CHIMNEY, ["ix"], "boost")
	var tank = _pickup(lv, RELAY_TANK)
	var got := [false]
	tank.collected.connect(func(_pk): got[0] = true)
	var in_lift := [false]
	var track := func(): in_lift[0] = in_lift[0] or lv.zone_at(p.global_position + Vector2(0, -13)) == "lift"
	physics_frame.connect(track)
	await _boost_flight(p)
	# Ride to the top, then step west onto the relay floor and walk to the tank.
	for i in 120:
		await physics_frame
		if p.global_position.y < 17.0 * T:
			break
	p.in_dir = -1
	for i in 240:
		await physics_frame
		if got[0]:
			break
	_clear(p)
	physics_frame.disconnect(track)
	_check(in_lift[0] and got[0] and _cell_of(p).y == 19,
			"relay key IX Boost + flag: flight from the hangar floor enters the chimney's updraft, rides it up and takes the relay tank (cell %s)" % _cell_of(p))
	# East over the chimney, the spikes (low gravity) and into the FRAGMENT room.
	p.global_position = Vector2(175 * T + 8.0, 20 * T - 1.0)
	p.velocity = Vector2.ZERO
	p.god_mode = false
	var hp0: int = p.hp
	await _frames(10)
	p.in_dir = 1
	p.in_jump = true
	for i in 300:
		await physics_frame
		if i == 40:
			p.in_jump = false
		if kinds.has("hidden"):
			break
	_clear(p)
	_check(kinds.has("hidden") and p.is_alive() and p.hp == hp0,
			"relay: a low-gravity jump over the spike strip (god mode off, no HP lost) reaches the FRAGMENT door and the hidden arena fires (%s)" % str(kinds))
	await _free(lv)
	_done += 1


## The strongest moves without Boost under the chimney: full jump, jump + hover or air dash,
## specials at the apex (Brave Dive, Ultimate Nova), a tag swap into ECHO's hover, and dash
## jumps. Returns [entered the updraft, lowest feet y].
func _chimney_attempts(lv, p) -> Array:
	var in_lift := [false]
	var top := [INF]
	var track := func():
		in_lift[0] = in_lift[0] or lv.zone_at(p.global_position + Vector2(0, -13)) == "lift"
		top[0] = minf(top[0], p.global_position.y)
	physics_frame.connect(track)
	var home := Vector2(UNDER_CHIMNEY.x * T + T, (UNDER_CHIMNEY.y + 1) * T - 1.0)
	for k in 6:
		p.global_position = home
		p.velocity = Vector2.ZERO
		p.set_core(100.0)
		p.swap_cooldown = 0.0
		await _frames(6)
		if k == 5:
			# Dash jump toward the chimney from 3 tiles away.
			p.global_position = home - Vector2(3 * T, 0)
			p.in_dir = 1
			p.in_dash = true
			await _frames(4)
		p.in_jump = true
		await _frames(22)
		p.in_jump = false
		await _frames(1)
		match k:
			1:  # second press: hover (ECHO) or flight (Boost: not here)
				p.in_jump = true
				await _frames(60)
				p.in_jump = false
			2:  # air dash
				p.in_dash = true
				await _frames(12)
				p.in_dash = false
			3:  # special at the apex (Brave Dive, Ultimate Nova, Drive...)
				p.in_special = true
				await _frames(4)
				p.in_special = false
			4:  # tag swap at the apex, then the new body's second press
				if "in_tag" in p:
					p.in_tag = true
					await _frames(3)
					p.in_tag = false
				p.in_jump = true
				await _frames(60)
				p.in_jump = false
		_clear(p)
		await _frames(60)
	physics_frame.disconnect(track)
	return [in_lift[0], top[0]]


func test_relay_flag_without_boost() -> void:
	var configs := [[["ix"], "neutral"], [["ix"], "brave"], [["ix"], "ultimate"], [["ix"], "defense"],
			[["ix"], "ranger"], [["echo"], "neutral"], [["sable"], "neutral"], [["ix", "echo"], "ultimate"]]
	for cfg in configs:
		var lv = _stage(true)
		var kinds := []
		lv.boss_triggered.connect(func(kind): kinds.append(kind))
		var p = await _player(lv, UNDER_CHIMNEY, cfg[0], cfg[1])
		var tank = _pickup(lv, RELAY_TANK)
		var got := [false]
		tank.collected.connect(func(_pk): got[0] = true)
		var r: Array = await _chimney_attempts(lv, p)
		var name: String = "+".join(cfg[0]).to_upper() + (" " + cfg[1] if cfg[0][0] == "ix" else "")
		_check(not r[0] and not got[0] and not kinds.has("hidden") and r[1] > CHIMNEY_LIFT_BOTTOM + 13.0,
				"relay non-key %s with the flag: never in the chimney's updraft (highest feet %.0f, lift bottom %.0f), tank untouched"
				% [name, r[1], CHIMNEY_LIFT_BOTTOM])
		await _free(lv)
	_done += 1


func test_relay_boost_without_flag() -> void:
	for armor in ["boost", "ultimate"]:
		var lv = _stage(false)
		var p = await _player(lv, UNDER_CHIMNEY, ["ix"], armor)
		var tank = _pickup(lv, RELAY_TANK)
		var got := [false]
		tank.collected.connect(func(_pk): got[0] = true)
		var top := [INF]
		var track := func(): top[0] = minf(top[0], p.global_position.y)
		physics_frame.connect(track)
		if armor == "boost":
			await _boost_flight(p)
		else:
			await _chimney_attempts(lv, p)
		await _frames(60)
		physics_frame.disconnect(track)
		_check(not got[0] and top[0] > 35.0 * T, "relay non-key IX %s without the flag: the sealed hatch stops the body under the hangar ceiling (highest feet %.0f)" % [armor, top[0]])
		await _free(lv)
	_done += 1


# --- default road: CP2 into the gantry ---------------------------------------------------------------
## Holding right from CP2, each body opens the airlock hatch (switch k under its feet), walks
## into lift A and is carried up beside tower T1 onto its top (feet r18): the signature climb
## starts by itself. The input stops once the body stands on T1.
func test_default_road() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, Vector2i(50, 23), [ch])
		p.god_mode = false
		p.in_dir = 1
		var on_t1 := false
		for i in 360:
			await physics_frame
			if p.is_on_floor() and _cell_of(p).y == 18 and p.global_position.x >= 62.0 * T:
				on_t1 = true
				break
			if not p.is_alive():
				break
		_clear(p)
		await _frames(20)
		_check(on_t1 and p.is_alive() and lv.open_groups.has("k"),
				"default road: %s holds right from CP2, the hatch opens and lift A carries it onto tower T1 (cell %s)" % [ch.to_upper(), _cell_of(p)])
		await _free(lv)
	_done += 1


# --- respawn safety: standing on each checkpoint with every enemy live ------------------------------
func test_checkpoint_idle() -> void:
	for c in CHECKPOINTS:
		var lv = _stage(false, true)
		var p = await _player(lv, c, ["ix"])
		p.god_mode = false
		var hp0: int = p.hp
		await _frames(360)
		_check(p.hp == hp0, "checkpoint %s: 6 s idle with enemies live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_gravity_albatross_test.gd -- --capture=/abs/dir [--view=2940x1846]`
## (needs game/override.cfg, see BUILDERS.md): the real game (main.tscn, backdrop, HUD)
## with the player standing at each listed cell, one PNG per zone, tell and secret interior.
## A third field "after" loads the stage with this boss beaten (hatches open); "mini" puts
## ECHO's crawler there (the crate pipe).
const SHOTS := [
	["z1_dock_start", Vector2i(6, 40)], ["z1_trolley_step", Vector2i(7, 39)], ["crate_tell_mouth", Vector2i(13, 40)],
	["crate_inside", Vector2i(19, 40), "mini"], ["z1_crate_top", Vector2i(19, 36)], ["cp1_airlock", Vector2i(28, 40)],
	["z2_keel_teach", Vector2i(32, 40)], ["z2_keel_block", Vector2i(35, 34)], ["z2_girder_g1", Vector2i(42, 33)],
	["z2_girder_g3", Vector2i(39, 26)], ["cp2_ledge", Vector2i(50, 23)],
	["z3_gantry_pad", Vector2i(58, 23)], ["z3_tower_t1", Vector2i(62, 18)], ["z3_tower_t2", Vector2i(72, 7)],
	["z3_arm", Vector2i(76, 7)],
	["z4_deck_cp3", Vector2i(85, 11)], ["z4_deck_gap1", Vector2i(93, 11)], ["z4_deck_pocket", Vector2i(115, 11)],
	["z4_deck_cp4", Vector2i(130, 11)], ["z4_deck_hatch", Vector2i(147, 11)],
	["ranger2_tell_bay", Vector2i(92, 27)], ["ranger2_bay_inside", Vector2i(88, 26)], ["z4_hold_cp3b", Vector2i(106, 27)],
	["z4_hold_crate", Vector2i(114, 24)], ["z4_hold_catwalk", Vector2i(125, 27)], ["z4_hold_east", Vector2i(144, 27)],
	["well_pad", Vector2i(86, 42)], ["well_exam", Vector2i(94, 40)], ["well_capsule", Vector2i(95, 34)],
	["well_corridor", Vector2i(128, 40)], ["well_gate_shaft_side", Vector2i(152, 40)],
	["z5_shaft_top", Vector2i(152, 11)], ["z5_shaft_l2", Vector2i(157, 16)], ["z5_cp4b", Vector2i(153, 27)],
	["z5_shaft_floor", Vector2i(156, 40)],
	["z6_hangar", Vector2i(166, 40)], ["relay_tell_chimney", Vector2i(172, 40)], ["cp6", Vector2i(183, 40)],
	["relay_tell_chimney_after", Vector2i(172, 40), "after"], ["relay_inside", Vector2i(167, 19), "after"],
	["relay_spikes", Vector2i(176, 19), "after"], ["fragment_door", Vector2i(183, 19), "after"],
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
	var tag := "%dx%d" % [root.get_window().size.x, root.get_window().size.y]
	for after in [false, true]:
		_forget_groups()
		if after and not Gm.data["cleared"].has("gravity_albatross"):
			# Never saved: save_enabled is false (mark_cleared would call save_game).
			Gm.data["cleared"].append("gravity_albatross")
		Gm.set_party(["echo", "ix"] if not after else ["ix", "sable"])
		main.start_stage("gravity_albatross")
		await _frames(40)
		for sh in SHOTS:
			if (sh.size() > 2 and sh[2] == "after") != after:
				continue
			var p = main.player
			p.scripted = true
			p.god_mode = true
			_clear(p)
			if sh.size() > 2 and sh[2] == "mini":
				p.set_mini(true)
			elif p.mini:
				p.set_mini(false)
			p.global_position = Vector2(sh[1].x * T + T / 2.0, (sh[1].y + 1) * T - 1.0)
			p.velocity = Vector2.ZERO
			p.reset_physics_interpolation()
			var cam: Camera2D = p.get_viewport().get_camera_2d()
			if cam != null:
				cam.reset_smoothing()
			await _frames(45)
			RenderingServer.force_draw(false)
			var img := root.get_viewport().get_texture().get_image()
			img.save_png(dir.path_join("gravity_%s_%s.png" % [sh[0], tag]))
			print("capture: ", sh[0])
