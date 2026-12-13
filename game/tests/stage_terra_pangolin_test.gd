extends SceneTree
## Terra Pangolin (BIBLE 7.6): stage-specific proofs on the REAL engine (level.gd +
## player.gd, scripted input, headless, fixed 60 fps).
##
##   godot --headless --fixed-fps 60 --path game -s res://tests/stage_terra_pangolin_test.gd
##   (add `-- --only=brave2,eclipse` to run the tests whose names contain one of the words)
##
## What the validator only models, this file drives on the real bodies:
## - the map's contents (header values, capsules, tank ids, cracks, checkpoints, cars, the
##   four @alt placeholders and the switch hatch);
## - brave_2 (type D, keys SABLE | IX_DEFENSE | IX_DRILL; Brave is the armor it completes):
##   every key breaks the veiled crack from the station dip; every non-key body (IX in the
##   other armors with every other weapon, ECHO, ECHO's crawler, SABLE in the non-crush
##   styles, full-core Drive / Nova / snipe / tag swaps) leaves it standing; the key holder
##   then walks the collapsed tunnel (crumble exam), takes the capsule and leaves by the
##   cabin switch and the hatch shaft (no exit by dying);
## - the hatch Q: solid until a BODY touches switch S inside the cabin; shots, slashes and
##   the drill at the hatch from the station floor do nothing; group c is not persist;
## - ECLIPSE (b, keys SABLE | IX_BRAVE | IX_DEFENSE | IX_DRILL): the same crack proofs at the
##   sunken track bed, then the switchback down to the hidden door and back up;
## - terra_pangolin_depot (type F, ECHO_CRAWL): ECHO's crawler crosses the parked car's pipe
##   and takes the tank; IX, SABLE and a standing ECHO stop at the mouth;
## - boost_2 (I + A, FLAG(cleared:pulse_cicada)): before the pulse clear the hatch L in the
##   first trench's floor holds every body; after it, IX, SABLE and ECHO each drop through
##   it from CP2, ride the powered service line, pass the light-lie and take the capsule,
##   and climb back out through the hatch;
## - terra_pangolin_gallery (open, ANY): replayed from CP1b over the deck and both slabs;
## - the stalactites over span C: a tap jump on a car is safe, a full jump kills;
## - the default road through the split chamber (main line, CP2) and respawn safety
##   (IX idles 6 s on every checkpoint with enemies and devices live).
## The last line checks that every test function ran to its end (an aborted function would
## otherwise still print "0 failed").

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Laser = preload("res://scripts/level/laser.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const Pickup = preload("res://scripts/level/pickup.gd")
const Mover = preload("res://scripts/level/mover.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Replay = preload("res://tools/levels/replay.gd")

const PATH := "res://levels/terra_pangolin.txt"
const ID := "terra_pangolin"
const T := 16.0
const PULSE := "cleared:pulse_cicada"

# --- cells of the map (BIBLE 7.6 as built) ---------------------------------------------------
const P_CELL := Vector2i(4, 24)
## CP1 (station arch), CP1b (gallery landing), CP-bed (track bed, by the hidden door),
## CP2 (rejoin), CP3 (pylon P2), CP4 (loading dock by the boss door).
const CHECKPOINTS := [Vector2i(38, 24), Vector2i(66, 22), Vector2i(81, 28), Vector2i(113, 22), Vector2i(146, 24), Vector2i(195, 23)]
## brave_2: dip floor in front of the veiled crack (c22-23, r26-28); feet on row 28.
const DIP_NEAR := Vector2i(20, 28)
const DIP_FAR := Vector2i(17, 28)
const BRAVE2_CRACK := Vector2i(22, 26)
const BRAVE2_FACE_X := 22.0 * T
const BRAVE2_CAPSULE := Vector2i(42, 38)
const HATCH_SWITCH := Vector2i(31, 38)
const STATION_EXIT := Vector2i(6, 24)
## ECLIPSE: the track bed in front of its cracked west wall (c71-72, r26-28), approached
## from the east (facing left).
const BED_NEAR := Vector2i(73, 28)
const BED_FAR := Vector2i(75, 28)
const ECLIPSE_CRACK := Vector2i(71, 26)
const ECLIPSE_FACE_X := 73.0 * T
const ECLIPSE_TRIGGER := Vector2i(88, 39)
const ARENA_FLOOR := Vector2i(92, 39)
const BED_EXIT := Vector2i(77, 28)
## Depot pipe through the parked car (c185-190, r24), tank at (187,24).
const PIPE_WEST := Vector2i(184, 24)
const PIPE_EAST_X := 191.0 * T
const PIPE_MOUTH_X := 185.0 * T
const DEPOT_TANK := "terra_pangolin_depot"
## boost_2: the hatch L in the first trench's floor (c121-122, r29-30).
const TRENCH_FLOOR := Vector2i(121, 28)
const HATCH_L_TOP := 29.0 * T
const BOOST2_CAPSULE := Vector2i(188, 34)
const SERVICE_EXIT := Vector2i(116, 24)
## Gallery tank (open).
const GALLERY_TANK := Vector2i(103, 13)
## Span C (stalactites over the counter-moving cars): the west car's home cell, the pylon.
const SPAN_C_CAR_CELL := Vector2i(173, 25)
const P3_CELL := Vector2i(169, 24)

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
	var tests := ["test_contents", "test_brave2_keys", "test_brave2_non_keys", "test_brave2_echo_crawl",
			"test_brave2_route_and_exit", "test_hatch_gate", "test_eclipse_keys", "test_eclipse_non_keys",
			"test_eclipse_walk", "test_depot_crawl", "test_boost2_before", "test_boost2_after",
			"test_gallery_replay", "test_stalactites", "test_default_road", "test_checkpoint_idle"]
	var ran := 0
	for t in tests:
		if not only.is_empty() and only.filter(func(w): return t.contains(w)).is_empty():
			continue
		ran += 1
		await call(t)
	_check(_done == ran, "all %d test functions run ran to their end (%d did)" % [ran, _done])
	print("\nstage_terra_pangolin_test: %d passed, %d failed" % [_pass, _fail])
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

## The real stage (BEFORE layout unless `after`), enemies removed and timed devices off
## unless `keep` (they would only add damage).
func _stage(keep := false, after := false, path := PATH):
	_forget_groups()
	var lv = Level.new()
	lv.stage_id = ID
	lv.condition = func(req): return after and req == PULSE
	root.add_child(lv)
	lv.load_from_file(path)
	if not keep:
		for c in lv.entities():
			if c.is_in_group("enemy"):
				c.free()
			elif c.get_script() == Laser or c.get_script() == ElectricFloor:
				c.set_physics_process(false)
	return lv


## Switch memory lives in the Game autoload (sortie) and in the SAVE (persist=1): a test
## must never write the player's save.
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


## The cracked wall that covers `cell`, if it still stands.
func _crack(lv, cell: Vector2i):
	var pt := Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)
	for b in lv.breakables:
		if is_instance_valid(b) and not b.is_queued_for_deletion() and b.rect.has_point(pt):
			return b
	return null


func _face(p, dir: int) -> void:
	p.in_dir = dir
	await _frames(2)
	p.in_dir = 0
	await _frames(2)


## SABLE's 3-hit combo: press in the second half of each swing.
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


## Walks toward `dir` for a while; true once the body is past `x` (in that direction).
func _walk_past(p, dir: int, x: float, frames := 150) -> bool:
	p.in_dir = dir
	var ok := false
	for i in frames:
		await physics_frame
		if (dir > 0 and p.global_position.x > x) or (dir < 0 and p.global_position.x < x):
			ok = true
			break
	_clear(p)
	return ok


## One non-key attempt set facing `dir`: buster charge, every weapon but Core Drill, dash into
## the face, six jumps and wall kicks on the crack's own face, special held.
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


## Full-core specials and tag swaps into a face at `dir`.
func _special_attempts(p, dir: int, tag: bool) -> Dictionary:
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
		if tag:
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
	return {"swaps": swaps[0], "used": used[0]}


# --- planner / replay ---------------------------------------------------------------------------

## The 2 x 3 cells of a crack whose top-left cell is `c0`.
func _crack_cells(c0: Vector2i) -> Array:
	var out := []
	for dy in 3:
		for dx in 2:
			out.append(Vector2i(c0.x + dx, c0.y + dy))
	return out


## The planner's route on the map from `start` to `target` (layout `met`, party BASIC_MIN +
## `term`), replayed on the real player.gd with body `ch`. `broken`: crack cells (top-left)
## broken on the real level before the replay starts (the key proofs are separate tests;
## the replay only walks). A walk step between two timed platforms is replayed as a hop.
func _replay_to(met: Dictionary, target: Vector2i, start: Vector2i, ch: String, reward := "", term: Array = [], broken: Array = []) -> Dictionary:
	var metrics: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_metrics.json"))
	var phys = Physics.new(metrics)
	var m = LevelMap.load_file(PATH)
	var ck = Checks.new(m, metrics, phys, {"tree": self})
	var res: Dictionary = ck.solve(Config.min_with(term), met, [start], {"persist_open": false})
	var tn: int = res.planner.node_touching(res, [target], true)
	if tn < 0:
		tn = res.planner.node_touching(res, [target])
	if tn < 0:
		return {"ok": false, "log": ["the planner finds no route from %s to %s" % [start, target]], "route": [], "hops": 0, "alive": false}
	var route: Array = res.planner.route(res, tn)
	_forget_groups()
	var rp = Replay.new()
	rp.setup(self, PATH, ID, met, [ch], "neutral", Vector2(start.x * 16 + 8, (start.y + 1) * 16), ck.state_planner(met))
	for c0 in broken:
		var w = _crack(rp.lv, c0)
		if w != null:
			w.break_wall()
	var hops := 0
	for i in route.size():
		var e: Dictionary = route[i]
		if e.kind != "walk" or not e.has("from"):
			continue
		var pa: Dictionary = rp._platform(e.from)
		var pb: Dictionary = rp._platform(e.to)
		if (not pa.is_empty() or not pb.is_empty()) and str(pa) != str(pb):
			e.kind = "jump"
			e["node_kind"] = "stand"
			hops += 1
	if reward != "":
		var pk = _pickup(rp.lv, reward)
		if pk != null:
			pk.collected.connect(func(_p): rp.fired = "reward")
	var r: Dictionary = await rp.run(route, [target])
	r["alive"] = rp.p.is_alive() if is_instance_valid(rp.p) else false
	r["opened"] = rp.lv.open_groups.keys() if is_instance_valid(rp.lv) else []
	rp.teardown()
	await _frames(2)
	r["route"] = route
	r["hops"] = hops
	return r


func _tail(r: Dictionary) -> String:
	if r.ok:
		return ""
	return "; " + "; ".join(r.log.slice(maxi(0, r.log.size() - 2)))


# --- contents ------------------------------------------------------------------------------------

func test_contents() -> void:
	for after in [false, true]:
		var lv = _stage(true, after)
		await _frames(2)
		var lname := "AFTER" if after else "BEFORE"
		if not after:
			_check(lv.meta.get("id") == ID and lv.meta.get("name") == "TERRA PANGOLIN" and lv.meta.get("order") == "5"
					and lv.meta.get("boss") == "res://scripts/enemies/terra_pangolin.gd" and lv.meta.get("weapon") == "core_drill"
					and lv.meta.get("hidden_boss") == "res://scripts/enemies/eclipse.gd" and lv.meta.get("hidden_id") == "eclipse"
					and lv.meta.get("hidden_require") == "bosses:3" and lv.meta.get("desc", "").contains("FREEZE LANCE"),
					"header values kept (id, name, order, desc, boss, weapon, hidden boss)")
			_check(lv.format == 2 and lv.problems.filter(func(pr): return pr.error).is_empty(), "format 2, no lint errors")
			_check(lv.width == 222 and lv.height == 46, "size 222 x 46 (%d x %d)" % [lv.width, lv.height])
		var parts := []
		var tanks := []
		var movers := 0
		for c in lv.entities():
			if c is Pickup:
				if c.kind == "hp":
					tanks.append(c.pickup_id)
				else:
					parts.append(c.part_id)
			elif c is Mover:
				movers += 1
		parts.sort()
		tanks.sort()
		_check(parts == ["boost_2", "brave_2"], "%s: two capsule halves, brave_2 and boost_2 (literal in both layouts) %s" % [lname, str(parts)])
		_check(tanks == ["terra_pangolin_depot", "terra_pangolin_gallery"], "%s: two HP tanks with stable ids %s" % [lname, str(tanks)])
		_check(movers == (8 if after else 5), "%s: maglev cars %d (5 on the line, +3 powered service cars after the pulse clear)" % [lname, movers])
		if not after:
			_check(lv.breakables.size() == 2, "two cracked walls (brave_2's veiled crack, ECLIPSE's wall) (%d)" % lv.breakables.size())
			_check(lv.checkpoints.size() == CHECKPOINTS.size(), "%d checkpoints (%d)" % [CHECKPOINTS.size(), lv.checkpoints.size()])
			_check(lv.switches.size() == 1 and lv.gates.size() == 1 and lv.persist_groups.is_empty(),
					"one switch and one gate (the cabin hatch, group c), nothing persists")
			_check(lv.has_arena("hidden") and lv.has_boss(), "main and hidden arenas")
		await _free(lv)
	_done += 1


# --- brave_2: type D at the station dip --------------------------------------------------------

func test_brave2_keys() -> void:
	var lv = _stage()
	var p = await _player(lv, DIP_NEAR, ["sable"])
	await _face(p, 1)
	p.attack.style = 1
	await _saber_combo(p)
	await _frames(20)
	var broke: bool = _crack(lv, BRAVE2_CRACK) == null
	_check(broke, "brave_2 key SABLE: the crush breaks the veiled crack from the dip floor")
	_check(broke and await _walk_past(p, 1, (BRAVE2_CRACK.x + 2) * T), "brave_2 key SABLE: walks into the collapsed tunnel")
	await _free(lv)
	lv = _stage()
	p = await _player(lv, DIP_FAR, ["ix"], "defense")
	await _face(p, 1)
	await _charge_shot(p)
	broke = _crack(lv, BRAVE2_CRACK) == null
	_check(broke, "brave_2 key IX_DEFENSE: a full charge breaks the crack")
	_check(broke and await _walk_past(p, 1, (BRAVE2_CRACK.x + 2) * T), "brave_2 key IX_DEFENSE: walks into the tunnel")
	await _free(lv)
	lv = _stage()
	p = await _player(lv, DIP_FAR, ["ix"])
	await _face(p, 1)
	await _drill_shot(p)
	broke = _crack(lv, BRAVE2_CRACK) == null
	_check(broke, "brave_2 key IX_DRILL: Core Drill breaks the crack")
	_check(broke and await _walk_past(p, 1, (BRAVE2_CRACK.x + 2) * T), "brave_2 key IX_DRILL: walks into the tunnel")
	await _free(lv)
	_done += 1


func test_brave2_non_keys() -> void:
	await _crack_non_keys("brave_2", DIP_FAR, BRAVE2_CRACK, BRAVE2_FACE_X, 1, ["neutral", "boost", "ranger", "ultimate"], 26.0)
	_done += 1


## Every non-key body against the crack at `crack` (face at `face_x`, approached toward
## `dir`): it stands and the body never gets past the face (rows below `row_top`).
func _crack_non_keys(name: String, start: Vector2i, crack: Vector2i, face_x: float, dir: int, armors: Array, row_top: float) -> void:
	var configs := []
	for a in armors:
		configs.append(["ix", a])
	configs += [["echo", ""], ["sable", "flash"], ["sable", "counter"]]
	for cfg in configs:
		var lv = _stage()
		var p = await _player(lv, start, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		if cfg[0] == "sable":
			p.attack.style = 0 if cfg[1] == "flash" else 2
		var far := [-INF if dir > 0 else INF]
		var track := func():
			if p.global_position.y > row_top * T:
				far[0] = maxf(far[0], p.global_position.x) if dir > 0 else minf(far[0], p.global_position.x)
		physics_frame.connect(track)
		await _non_key_attempts(p, dir)
		physics_frame.disconnect(track)
		var nm: String = cfg[0].to_upper() + (" " + cfg[1] if cfg[1] != "" else "")
		var past: bool = far[0] > face_x + 1.0 if dir > 0 else far[0] < face_x - 1.0
		if cfg[0] == "sable":
			_check(_crack(lv, crack) != null, "%s: SABLE %s style alone does not break the crack (crush is the key)" % [name, cfg[1]])
		else:
			_check(_crack(lv, crack) != null and not past,
					"%s non-key %s: crack stands, body never past the face (reach x %.1f, face %.1f)" % [name, nm, far[0], face_x])
		await _free(lv)
	var specials := [["boost drive", ["ix"], "boost"], ["ultimate nova", ["ix"], "ultimate"],
			["ranger snipe", ["ix"], "ranger"], ["IX+ECHO tag mid-dash", ["ix", "echo"], "neutral"],
			["IX boost+ECHO tag with special", ["ix", "echo"], "boost"]]
	for sp in specials:
		var lv = _stage()
		var p = await _player(lv, start, sp[1], sp[2])
		var far := [-INF if dir > 0 else INF]
		var track := func():
			if p.global_position.y > row_top * T:
				far[0] = maxf(far[0], p.global_position.x) if dir > 0 else minf(far[0], p.global_position.x)
		physics_frame.connect(track)
		var r: Dictionary = await _special_attempts(p, dir, sp[1].size() > 1)
		physics_frame.disconnect(track)
		var acted: bool = r.swaps > 0 if sp[1].size() > 1 else r.used > 0
		var past: bool = far[0] > face_x + 1.0 if dir > 0 else far[0] < face_x - 1.0
		_check(acted and _crack(lv, crack) != null and not past,
				"%s non-key %s at full core: %s, crack stands (reach x %.1f, face %.1f)"
				% [name, sp[0], ("%d tag swaps" % r.swaps) if sp[1].size() > 1 else ("special fired (%d frames)" % r.used), far[0], face_x])
		await _free(lv)


## ECHO's crawler (10 x 12) at the crack: no 1-tile gap exists around it.
func test_brave2_echo_crawl() -> void:
	var lv = _stage()
	var p = await _player(lv, DIP_FAR, ["echo"])
	var small: bool = p.set_mini(true)
	var far := [-INF]
	var track := func(): far[0] = maxf(far[0], p.global_position.x)
	physics_frame.connect(track)
	p.in_dir = 1
	await _frames(90)
	p.in_dash = true
	await _frames(30)
	p.in_dash = false
	await _frames(30)
	physics_frame.disconnect(track)
	_clear(p)
	await _frames(10)
	_check(small and p.mini, "ECHO is in the crawler form")
	_check(_crack(lv, BRAVE2_CRACK) != null and far[0] >= BRAVE2_FACE_X - 10.0 and far[0] <= BRAVE2_FACE_X + 1.0,
			"brave_2 non-key ECHO crawler: walks and dashes up to the crack and stops there (reach x %.1f, face %.1f)" % [far[0], BRAVE2_FACE_X])
	await _free(lv)
	_done += 1


## The key holder behind the broken crack: the collapsed tunnel's crumble span over the kill
## pocket, the shaft, the capsule; then the way out: switch S, the return tunnel, the hatch
## shaft, the station. The crack is broken on the real level first (the keys are proven
## above); IX, SABLE and ECHO bodies walk (the breaker only opens the wall).
func test_brave2_route_and_exit() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to({}, BRAVE2_CAPSULE, DIP_NEAR, ch, "brave_2", ["SABLE"], [BRAVE2_CRACK])
		_check(r.ok and r.alive, "brave_2: %s crosses the tunnel's crumble span over the kill pocket and takes the capsule (%d steps, %d hops%s)"
				% [ch.to_upper(), r.route.size(), r.hops, _tail(r)])
		r = await _replay_to({}, STATION_EXIT, BRAVE2_CAPSULE, ch)
		_check(r.ok and r.alive and r.opened.has("c"), "brave_2 exit: %s touches switch S, walks the return tunnel and climbs the hatch shaft to the station (%d steps%s)"
				% [ch.to_upper(), r.route.size(), _tail(r)])
	_done += 1


func test_hatch_gate() -> void:
	var lv = _stage()
	await _frames(2)
	_check(not lv.open_groups.has("c") and not lv.persist_groups.has("c"), "hatch Q closed on load, group c is not persist")
	# From the station floor: stand on it, slash, charge and drill at it: nothing opens.
	var p = await _player(lv, Vector2i(8, 24), ["sable"])
	p.attack.style = 1
	p.in_down = true
	await _saber_combo(p)
	_clear(p)
	await _frames(20)
	p.queue_free()
	await _frames(2)
	p = await _player(lv, Vector2i(9, 24), ["ix"], "defense")
	p.in_down = true
	await _charge_shot(p)
	await _drill_shot(p)
	_clear(p)
	await _frames(20)
	var y0: float = p.global_position.y
	_check(not lv.open_groups.has("c") and absf(y0 - 25.0 * T) < 2.0, "hatch Q: standing on it, slashes, a charge and the drill from the station floor do not open it")
	p.queue_free()
	await _frames(2)
	# A body on switch S opens it.
	p = await _player(lv, HATCH_SWITCH + Vector2i(2, 0), ["ix"])
	p.in_dir = -1
	for i in 90:
		await physics_frame
		if lv.open_groups.has("c"):
			break
	_clear(p)
	_check(lv.open_groups.has("c"), "a body on switch S (cabin) opens group c, the hatch")
	await _free(lv)
	_done += 1


# --- ECLIPSE ---------------------------------------------------------------------------------------

func test_eclipse_keys() -> void:
	var cases := [["sable", "neutral", "crush"], ["ix", "brave", "charge"], ["ix", "defense", "charge"], ["ix", "neutral", "drill"]]
	for cs in cases:
		var lv = _stage()
		var p = await _player(lv, BED_NEAR if cs[0] == "sable" else BED_FAR, [cs[0]], cs[1])
		await _face(p, -1)
		if cs[2] == "crush":
			p.attack.style = 1
			await _saber_combo(p)
			await _frames(20)
		elif cs[2] == "charge":
			await _charge_shot(p)
		else:
			await _drill_shot(p)
		var broke: bool = _crack(lv, ECLIPSE_CRACK) == null
		var nm: String = "SABLE" if cs[0] == "sable" else ("IX_DRILL" if cs[2] == "drill" else "IX_" + cs[1].to_upper())
		_check(broke and await _walk_past(p, -1, ECLIPSE_CRACK.x * T), "ECLIPSE key %s: breaks the track bed's west wall and walks behind it" % nm)
		await _free(lv)
	_done += 1


func test_eclipse_non_keys() -> void:
	await _crack_non_keys("ECLIPSE", BED_FAR, ECLIPSE_CRACK, ECLIPSE_FACE_X, -1, ["neutral", "boost", "ranger", "ultimate"], 26.0)
	_done += 1


## Behind the broken wall: the covered switchback (E1, the pillar shaft, the crumble span
## over the kill pocket, the second pillar shaft) down to door d and the trigger, and back up
## to the track bed (no exit by dying), for every body.
func test_eclipse_walk() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to({}, ECLIPSE_TRIGGER, BED_NEAR, ch, "", ["SABLE"], [ECLIPSE_CRACK])
		_check(r.ok and r.alive, "ECLIPSE: %s walks the switchback down to the hidden door and the trigger (%d steps%s)" % [ch.to_upper(), r.route.size(), _tail(r)])
		r = await _replay_to({}, BED_EXIT, ARENA_FLOOR, ch, "", ["SABLE"], [ECLIPSE_CRACK])
		_check(r.ok and r.alive, "ECLIPSE: %s climbs back from the arena to the track bed (%d steps%s)" % [ch.to_upper(), r.route.size(), _tail(r)])
	_done += 1


# --- depot crawl pipe ------------------------------------------------------------------------------

func test_depot_crawl() -> void:
	var lv = _stage()
	var p = await _player(lv, PIPE_WEST, ["echo"])
	var tank = _pickup(lv, DEPOT_TANK)
	var got := [false]
	tank.collected.connect(func(_pk): got[0] = true)
	var small: bool = p.set_mini(true)
	p.in_dir = 1
	for i in 400:
		await physics_frame
		if p.global_position.x > PIPE_EAST_X + 8.0:
			break
	_clear(p)
	await _frames(20)
	_check(small and got[0] and p.global_position.x > PIPE_EAST_X, "depot key ECHO_CRAWL: the crawler crosses the parked car's pipe and takes the tank (x %.1f)" % p.global_position.x)
	await _free(lv)
	for cfg in [["ix", "neutral"], ["ix", "ultimate"], ["sable", "neutral"], ["echo", "standing"]]:
		lv = _stage()
		p = await _player(lv, PIPE_WEST, [cfg[0]], cfg[1] if cfg[0] == "ix" else "neutral")
		tank = _pickup(lv, DEPOT_TANK)
		var hit := [false]
		tank.collected.connect(func(_pk): hit[0] = true)
		var far := [-INF]
		var track := func():
			if p.global_position.y > 23.5 * T:
				far[0] = maxf(far[0], p.global_position.x)
		physics_frame.connect(track)
		p.in_dir = 1
		p.in_down = true
		await _frames(60)
		p.in_dash = true
		await _frames(30)
		p.in_dash = false
		p.in_down = false
		for k in 3:
			p.in_jump = true
			await _frames(10)
			p.in_jump = false
			await _frames(6)
		await _frames(30)
		physics_frame.disconnect(track)
		_clear(p)
		await _frames(10)
		_check(not hit[0] and far[0] < PIPE_MOUTH_X + 10.0, "depot non-key %s %s: crouch, dash and jumps into the pipe mouth, the tank stays (reach x %.1f, mouth %.1f)"
				% [cfg[0].to_upper(), cfg[1], far[0], PIPE_MOUTH_X])
		await _free(lv)
	_done += 1


# --- boost_2: the powered service line ----------------------------------------------------------

## Before the pulse clear the hatch L is a sealed gate in the trench floor: standing on it,
## drop-through presses, dashes, every weapon and full-core specials leave every body on
## the trench floor.
func test_boost2_before() -> void:
	for cfg in [["ix", "boost"], ["ix", "ultimate"], ["sable", "neutral"], ["echo", "neutral"]]:
		var lv = _stage(false, false)
		var p = await _player(lv, TRENCH_FLOOR, [cfg[0]], cfg[1])
		if cfg[0] == "ix":
			p.weapons = ["buster"] + WeaponShot.ORDER
		var low := [-INF]
		var track := func(): low[0] = maxf(low[0], p.global_position.y)
		physics_frame.connect(track)
		for k in 4:
			p.in_down = true
			p.in_jump = true
			await _frames(12)
			_clear(p)
			await _frames(8)
		p.in_down = true
		await _drill_shot(p)
		await _charge_shot(p)
		_clear(p)
		await _non_key_attempts(p, 1)
		await _special_attempts(p, -1, false)
		physics_frame.disconnect(track)
		_check(low[0] <= HATCH_L_TOP + 1.0, "boost_2 before the pulse clear: %s %s stays on the sealed hatch L (lowest feet y %.1f, hatch top %.1f)" % [cfg[0].to_upper(), cfg[1], low[0], HATCH_L_TOP])
		await _free(lv)
	_done += 1


func test_boost2_after() -> void:
	var met := {PULSE: true}
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to(met, BOOST2_CAPSULE, CHECKPOINTS[3], ch, "boost_2")
		_check(r.ok and r.alive, "boost_2 after the pulse clear: %s goes from CP2 through the hatch, rides the three powered cars, passes the light-lie and takes the capsule (%d steps, %d hops%s)"
				% [ch.to_upper(), r.route.size(), r.hops, _tail(r)])
		r = await _replay_to(met, SERVICE_EXIT, BOOST2_CAPSULE, ch)
		_check(r.ok and r.alive, "boost_2 exit: %s rides back, climbs the ledge through the hatch and leaves the trench (%d steps%s)" % [ch.to_upper(), r.route.size(), _tail(r)])
	_done += 1


# --- the open gallery tank ------------------------------------------------------------------------

func test_gallery_replay() -> void:
	for ch in ["ix", "sable", "echo"]:
		var r := await _replay_to({}, GALLERY_TANK, CHECKPOINTS[1], ch, "terra_pangolin_gallery")
		_check(r.ok and r.alive, "terra_pangolin_gallery (open): %s climbs to the works deck and the high gallery and crosses both slabs to the tank (%d steps%s)"
				% [ch.to_upper(), r.route.size(), _tail(r)])
	_done += 1


# --- span C: the stalactites over the counter-moving cars -----------------------------------------

func _car_at(lv, cell: Vector2i):
	var pt := Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)
	for c in lv.entities():
		if c is Mover:
			var sw: Rect2 = Rect2(c._base, c.rect.size).grow_individual(c.amplitude, 0, c.amplitude, 0)
			if sw.grow(0.5).has_point(pt):
				return c
	return null


func test_stalactites() -> void:
	for kind in ["tap", "full"]:
		var lv = _stage()
		var car = _car_at(lv, SPAN_C_CAR_CELL)
		var p = await _player(lv, P3_CELL, ["ix"])
		p.god_mode = false
		# Wait for the west car at the pylon, step on, ride a moment, then jump.
		for i in 300:
			await physics_frame
			if car.position.x <= 170.0 * T + 2.0:
				break
		p.in_dir = 1
		await _frames(12)
		p.in_dir = 0
		await _frames(8)
		var on_car: bool = p.is_on_floor() and p.global_position.x > 170.0 * T and p.global_position.y < 25.0 * T + 1.0
		p.in_jump = true
		await _frames(1 if kind == "tap" else 20)
		p.in_jump = false
		await _frames(50)
		if kind == "tap":
			_check(car != null and on_car and p.is_alive(), "span C: a tap jump on the car stays under the stalactites (alive, feet y %.1f)" % p.global_position.y)
		else:
			_check(car != null and on_car and not p.is_alive(), "span C: a full jump on the car meets the stalactites (dead)")
		await _free(lv)
	_done += 1


# --- the default road and respawn safety ----------------------------------------------------------

## From CP1b each body holds right: off the landing into the track bed (touching CP-bed),
## up the step block, along the main line over the curbs, up the rejoin step to CP2. Jump
## only where a wall stops the body.
func test_default_road() -> void:
	for ch in ["ix", "sable", "echo"]:
		var lv = _stage()
		var p = await _player(lv, CHECKPOINTS[1], [ch])
		var touched := {}
		for cp in lv.checkpoints:
			var cell := Vector2i(int(cp.position.x / T), int((cp.position.y - 1.0) / T))
			cp.reached.connect(func(_pos): touched[cell] = true)
		p.in_dir = 1
		var hold := 0
		for i in 1500:
			await physics_frame
			if hold > 0:
				hold -= 1
				if hold == 0:
					p.in_jump = false
			elif p.is_on_floor() and p.is_on_wall():
				p.in_jump = true
				hold = 16
			if touched.has(CHECKPOINTS[3]):
				break
		_clear(p)
		_check(touched.has(CHECKPOINTS[2]) and touched.has(CHECKPOINTS[3]),
				"default road: %s holds right from CP1b through the track bed (CP-bed %s) and the main line to CP2 %s (x %.1f)"
				% [ch.to_upper(), touched.has(CHECKPOINTS[2]), touched.has(CHECKPOINTS[3]), p.global_position.x])
		await _free(lv)
	_done += 1


func test_checkpoint_idle() -> void:
	for c in CHECKPOINTS:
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
		_check(p.hp == hp0 and p.is_alive(), "checkpoint %s: 6 s idle with enemies and cars live costs no HP (%d -> %d)" % [c, hp0, p.hp])
		await _free(lv)
	_done += 1


# --- captures (windowed, not a test) ----------------------------------------------------------------
## `godot --path game -s res://tests/stage_terra_pangolin_test.gd -- --capture=/abs/dir [--view=2940x1846]
## [--after]` (needs game/override.cfg, see BUILDERS.md): the real game with IX standing at
## each listed cell, one PNG per zone, tell and secret interior.
const SHOTS := [
	["z1_spawn", Vector2i(4, 24)], ["z1_crumble_teach", Vector2i(12, 24)], ["z1_dip_tell", Vector2i(18, 28)],
	["z1_platform", Vector2i(28, 22)], ["cp1_arch", Vector2i(38, 24)],
	["brave2_tunnel_span", Vector2i(27, 28)], ["brave2_cabin", Vector2i(40, 38)], ["brave2_return", Vector2i(18, 38)],
	["brave2_hatch_shaft", Vector2i(9, 30)],
	["z2_spans", Vector2i(47, 24)], ["z2_turret_niche", Vector2i(51, 24)], ["z2_sunken_span", Vector2i(56, 24)],
	["cp1b_landing", Vector2i(66, 22)],
	["eclipse_tell_track_bed", Vector2i(75, 28)], ["cpbed", Vector2i(81, 28)], ["z3_main_line", Vector2i(90, 24)],
	["z3_main_east", Vector2i(102, 24)], ["z3_deck_west", Vector2i(76, 19)], ["z3_deck_walker", Vector2i(92, 19)],
	["z3_high_gallery", Vector2i(88, 13)], ["z3_gallery_tank", Vector2i(103, 13)], ["cp2_rejoin", Vector2i(113, 22)],
	["eclipse_behind_crack", Vector2i(68, 28)], ["eclipse_pillar_shaft", Vector2i(64, 33)], ["eclipse_span", Vector2i(69, 33)],
	["eclipse_door", Vector2i(83, 39)], ["eclipse_arena", Vector2i(96, 39)],
	["z4_trench_car1", Vector2i(116, 24)], ["z4_trench_hatch", Vector2i(123, 28)], ["z4_p1_glass", Vector2i(131, 24)],
	["z4_span_a", Vector2i(138, 24)], ["cp3_p2", Vector2i(146, 24)], ["z4_signal_box", Vector2i(153, 22)],
	["z4_span_b", Vector2i(161, 24)], ["z4_p3", Vector2i(168, 24)], ["z4_span_c_stalactites", Vector2i(175, 24)],
	["z5_depot_walker", Vector2i(184, 24)], ["z5_car_roof", Vector2i(187, 21)], ["depot_pipe", Vector2i(188, 24)],
	["cp4_dock", Vector2i(195, 23)], ["boss_room", Vector2i(200, 24)],
	["service_ledge", Vector2i(121, 31)], ["service_line_a", Vector2i(146, 34)], ["service_line_b", Vector2i(161, 34)],
	["boost2_tell", Vector2i(179, 34)], ["boost2_cabin", Vector2i(187, 34)],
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
	Gm.set_party(["ix", "sable"])
	if after and not Gm.data["cleared"].has("pulse_cicada"):
		Gm.data["cleared"].append("pulse_cicada")
	main.start_stage(ID)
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
		img.save_png(dir.path_join("terra_%s_%s.png" % [sh[0], tag]))
		print("capture: ", sh[0])
