extends SceneTree
## Level validator (tools/validate_levels.gd, refs/levels/BIBLE.md section 4) on hand-made
## pass / fail maps in tests/level_fixtures/ (no `; @id` line, so they never become
## stages): a gate that needs its key, a gate a wall climber goes around, a 1-tile crawl,
## a trapdoor soft-lock, cross-stage placeholders, arenas, far-side shortcuts, lint
## errors, free-slab reach, the section 3 glyphs, abilities that must stay optional (a
## lift caught or dived, a cracked pillar climbed before it breaks), the lip rule, the
## type H flight stub, a soft-lock whose only exit is a crack, a teased light-lie, crumble
## timing, updrafts that are never descended (a room above one, a goal below one), the
## hiddenness rules (a half-covered room, an open capsule, a capsule without a route), an
## exit crumble before the reward, the route lints on the route that keeps section 2's
## limits, a road without a checkpoint, the replay harness on the real player.gd (and its
## refusal to teleport down an updraft), the CLI's exit code, and the agreement with
## the engine (the glyph table against level.gd / map_format.gd, the engine's lint in
## check 0, the default gate group, fractional mover sweeps, fractional beam reach, flyer
## patrols and the 'j' stand-in, each compared with what level.gd builds, and a format 2
## map of redesign glyphs replayed through a switch gate on the real engine). Every fixture
## asserts the outcome of the checks it was built for; EXPECTED_CHECKS guards against a
## function that aborts silently (a script error would otherwise still print "0 failed").
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/level_validator_test.gd

const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Glyphs = preload("res://tools/levels/glyphs.gd")
const Validator = preload("res://tools/validate_levels.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const Replay = preload("res://tools/levels/replay.gd")
const Level = preload("res://scripts/level/level.gd")
const MapFormat = preload("res://scripts/level/map_format.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const DIR := "res://tests/level_fixtures/"
const EXPECTED_CHECKS := 156

var _pass := 0
var _fail := 0
var metrics := {}
var phys


func _initialize() -> void:
	InputSetup.register()
	_run_all.call_deferred()


func _run_all() -> void:
	metrics = Validator.load_metrics()
	phys = Physics.new(metrics)
	test_metrics_file()
	test_fixtures_are_not_stages()
	test_key_gate()
	test_climbable_gate()
	test_crawl_pipe()
	test_trapdoor_softlock()
	test_cross_stage()
	test_arenas()
	test_shortcuts()
	test_lint()
	test_reach_limits()
	test_boost_core()
	test_gap_limits()
	test_strike_lanes()
	test_long_segment()
	test_new_syntax()
	test_configurations()
	test_lift_is_optional()
	test_crack_pillar()
	test_trap_crack()
	test_lip_rule()
	test_flight_stub()
	test_teased_light_lie()
	test_crumble_timing()
	test_dip_respawn()
	test_exam_without_target()
	test_arena_waiver()
	test_lift_one_way()
	test_hidden_rules()
	test_exit_crumble()
	test_route_lints()
	test_report_text()
	test_report_statuses()
	await test_replay()
	test_cli_replay_checkpoints()
	await test_replay_no_teleport()
	test_cli_exit_code()
	test_run_all_executes_every_check()
	test_glyphs_match_engine()
	test_engine_lint_in_check_0()
	test_gate_default_group()
	test_devices_match_engine()
	await test_engine_glyphs_replay()
	_check(_pass + _fail == EXPECTED_CHECKS, "all %d checks ran (%d)" % [EXPECTED_CHECKS, _pass + _fail])
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _check(ok: bool, msg: String) -> void:
	if ok:
		_pass += 1
		print("  ok   ", msg)
	else:
		_fail += 1
		print("  FAIL ", msg)


func _checks(file: String):
	var m = LevelMap.load_file(DIR + file)
	return Checks.new(m, metrics, phys, {"tree": self})


## Checks on a map given as text (no file: check 0's engine lint still runs).
func _checks_text(text: String):
	return Checks.new(LevelMap.from_text(text), metrics, phys, {})


## The engine's level built from `text` (caller frees it).
func _engine(text: String):
	var lv = Level.new()
	lv.report_errors = false
	lv.load_from_text(text)
	return lv


## Results of check number `n` whose name contains `name` (all when empty).
func _results(ck, n: int, name := "") -> Array:
	return ck.results.filter(func(r): return r.check == n and (name == "" or r.name.contains(name)))


func _statuses(rs: Array) -> Array:
	return rs.map(func(r): return r.status)


func _all(rs: Array, status: String) -> bool:
	return not rs.is_empty() and rs.all(func(r): return r.status == status)


func _any(rs: Array, status: String) -> bool:
	return rs.any(func(r): return r.status == status)


# --- tests -------------------------------------------------------------------------------------

## The metrics data the validator moves with was measured on player.gd and brackets it.
func test_metrics_file() -> void:
	_check(metrics.has("constants") and metrics.has("speeds") and metrics.has("tables"), "level_metrics.json has constants, speeds and tables")
	_check(absf(float(metrics.measured.jump_full_px) - 63.3) < 0.5, "measured full jump %.2f px (~63.3)" % float(metrics.measured.jump_full_px))
	var ok := true
	for k in metrics.get("model_check", {}):
		ok = ok and metrics.model_check[k].ok
	_check(not metrics.get("model_check", {}).is_empty() and ok, "the planner's gap model brackets every measured gap row (%d rows)" % metrics.get("model_check", {}).size())
	var tab: Dictionary = phys.table("jump")
	_check(absf(float(tab.max_apex) - float(metrics.measured.jump_full_px)) < 0.5, "physics.gd integrates the same jump apex (%.2f)" % tab.max_apex)
	var wj: Dictionary = metrics.tables.water_jump_px
	var lg: Dictionary = metrics.tables.lowg_jump_px
	_check(absf(float(wj["1"]) - 79.1) < 1.0 and absf(float(wj["4"]) - 104.2) < 1.0 and absf(float(lg["4"]) - 95.9) < 1.0,
			"zone jump tables are keyed by the real depth (water d1 %s, d4 %s; low gravity d4 %s; bible 79.1 / 104.2 / 95.9)" % [wj["1"], wj["4"], lg["4"]])
	# measure_metrics.gd's gap stages: "ceilN" has exactly N rows of air over the walk row
	# (review round 3: the old construction left N + 1).
	const Measure = preload("res://tools/levels/measure_metrics.gd")
	var rows_ok := true
	for n in [3, 4, 5]:
		var rows: Array = Measure.gap_rows(n, 4, "pit")
		var air := 0
		for y in 14:
			if rows[y][30] == ".":
				air += 1
		rows_ok = rows_ok and air == n and rows[13][30] == "." and rows[14][30] == "#" and rows[14][21] == "."
	_check(rows_ok, "measure_metrics.gd gap stages: ceil3 / ceil4 / ceil5 have 3 / 4 / 5 rows of air, a pit goes through the floor")
	_check(int(metrics.limits.lift_fall_through_max_tiles) == 2 and bool(metrics.measured.brave_dive_descends_lift),
			"measured: a falling body passes lift columns of up to %d tiles; Brave Dive reaches the floor under a 30-tile updraft (%s)" % [int(metrics.limits.lift_fall_through_max_tiles), str(metrics.measured.brave_dive_descends_lift)])


func test_fixtures_are_not_stages() -> void:
	var bad := []
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".txt") and LevelMap.load_file(DIR + f).meta.has("id"):
			bad.append(f)
	_check(bad.is_empty(), "no fixture has an @id line (%s)" % str(bad))


## Type D: a sealed chamber behind a cracked wall. Every key term reaches the capsule,
## no non-key configuration does, and the covered chamber stays hidden.
func test_key_gate() -> void:
	var ck = _checks("key_gate.txt")
	ck.check_lint()
	ck.check_required()
	ck.check_routes()
	ck.check_hidden()
	_check(_all(_results(ck, 0), "warn") or _results(ck, 0).all(func(r): return r.status != "fail"), "key_gate lints clean in format 2 (validator and engine lint)")
	_check(_all(_results(ck, 1), "pass"), "key_gate: BASIC_MIN reaches the goal")
	var reach := _results(ck, 2)
	_check(reach.size() == 4 and _all(reach, "pass"), "key_gate: SABLE, IX_BRAVE, IX_DEFENSE and IX_DRILL each reach the capsule (%s)" % str(_statuses(reach)))
	_check(_all(_results(ck, 3), "pass"), "key_gate: no non-key configuration reaches it (%s)" % _results(ck, 3).map(func(r): return r.msg))
	_check(_all(_results(ck, 4), "pass"), "key_gate: the capsule is covered")


## A "gate" made of height beside a wall face: a wall kicker climbs over (check 3 fails
## with a witness path), and the plain-sight pit is no hidden room either.
func test_climbable_gate() -> void:
	var ck = _checks("climbable.txt")
	ck.check_required()
	ck.check_routes()
	ck.check_hidden()
	_check(_all(_results(ck, 2), "pass"), "climbable: IX_BOOST reaches the capsule")
	var ex := _results(ck, 3)
	_check(_any(ex, "fail") and ex[0].msg.contains("witness"), "climbable: exclusion finds a leak with a witness path")
	_check(_any(_results(ck, 4), "fail"), "climbable: a teased capsule reachable without a gate fails hiddenness")


## Type F: only ECHO's crawler (copy a walker first) fits the 1-tile pipe.
func test_crawl_pipe() -> void:
	var ck = _checks("crawl.txt")
	ck.check_required()
	ck.check_routes()
	ck.check_metrics()
	_check(_all(_results(ck, 2), "pass"), "crawl: BASIC_MIN + ECHO_CRAWL reaches the capsule")
	_check(_all(_results(ck, 3), "pass"), "crawl: no party without ECHO reaches it")
	_check(_all(_results(ck, 8, "crawl pipes"), "pass"), "crawl: the pipe is 1 tall, 10 long, with floored mouths")
	var cfg = Config.min_with([])
	var res: Dictionary = ck.solve(cfg, {}, [ck.start], {"persist_open": false})
	_check(not res.crawl, "crawl: BASIC_MIN alone never crawls")


## Type B gone wrong: a trapdoor into a sealed pit. The crumble is solid from below after
## 4 s, so a body that drops in has no exit: check 5 names the cells.
func test_trapdoor_softlock() -> void:
	var ck = _checks("trapdoor.txt")
	ck.check_required()
	ck.check_softlock()
	var sl := _results(ck, 5)
	var pit: bool = ck.report.softlock.any(func(e): return e.cells.has([9, 13]) or e.cells.has([10, 13]))
	_check(_any(sl, "fail") and pit, "trapdoor: the sealed pit under the crumble is a soft-lock (%s)" % str(ck.report.softlock.map(func(e): return e.cells.slice(0, 3))))
	_check(_all(_results(ck, 1), "pass"), "trapdoor: the required route itself is fine")
	var ck2 = _checks("trapdoor_lethal.txt")
	ck2.check_required()
	ck2.check_softlock()
	var sl2 := _results(ck2, 5)
	_check(not _any(sl2, "fail") and _any(sl2, "warn"), "trapdoor_lethal: a route declared exit=lethal may be left by dying (%s)" % str(_statuses(sl2)))


func test_cross_stage() -> void:
	var ok = _checks("cross_pass.txt")
	ok.check_required()
	ok.check_cross_stage()
	_check(_all(_results(ok, 6), "pass"), "cross_pass: rewards only grow and capsules are literal")
	_check(_results(ok, 1).all(func(r): return r.status == "pass"), "cross_pass: same required corridor in both layouts")
	var bad = _checks("cross_fail.txt")
	bad.check_cross_stage()
	var rs := _results(bad, 6)
	_check(rs.filter(func(r): return r.status == "fail").size() == 2, "cross_fail: a reward lost and a capsule made by @alt both fail (%s)" % str(_statuses(rs)))


func test_arenas() -> void:
	var ok = _checks("arena.txt")
	ok.check_arenas()
	_check(_all(_results(ok, 7), "pass"), "arena: 22 x 11, door column, trigger 2 tiles in, solid shell (%s)" % _results(ok, 7).map(func(r): return r.msg))
	var bad = _checks("arena_bad.txt")
	bad.check_arenas()
	var rs := _results(bad, 7)
	_check(_any(rs, "fail") and rs[0].msg.contains("21x11"), "arena_bad: a 21-wide room breaks the contract")


func test_shortcuts() -> void:
	var ok = _checks("shortcut_pass.txt")
	ok.check_required()
	ok.check_shortcuts()
	_check(_results(ok, 12).size() == 2 and _all(_results(ok, 12), "pass"), "shortcut_pass: the switch is only reachable after the skipped road (both persist states)")
	_check(_all(_results(ok, 1), "pass"), "shortcut_pass: the required route reaches the goal with the persist gate closed")
	var bad = _checks("shortcut_fail.txt")
	bad.check_shortcuts()
	_check(_any(_results(bad, 12), "fail"), "shortcut_fail: a near-side switch opens the shortcut on a first run")


func test_lint() -> void:
	var m = LevelMap.load_file(DIR + "lint_bad.txt")
	var msgs := " | ".join(m.errors().map(func(e): return e.msg))
	_check(msgs.contains("'Q'"), "lint: an unbound free glyph is named")
	_check(msgs.contains("trailing whitespace") and msgs.contains("wide"), "lint: trailing whitespace and a ragged row are named")
	_check(msgs.contains("digit '0'"), "lint: a digit that is no capsule is named")
	var free := Glyphs.free_list()
	_check(free.contains("Q") and free.contains("?") and not free.contains("=") and not free.contains("s"), "glyph registry: Q and ? are free, = and s are fixed (%d free)" % free.length())


## Free slabs: underside 5 tiles is a side kick for BASIC_MIN, 7 tiles is out of reach.
func test_reach_limits() -> void:
	var a = _checks("side_kick.txt")
	a.check_required()
	_check(_all(_results(a, 1), "pass"), "side_kick: BASIC_MIN reaches a slab whose underside is 5 tiles up")
	var b = _checks("too_high.txt")
	b.check_required()
	_check(_any(_results(b, 1), "fail"), "too_high: nothing without flight reaches a slab 7 tiles up")
	var cfg = Config.make(["ix"], ["boost"], false, {}, false)
	var res: Dictionary = b.solve(cfg, {}, [b.start], {})
	var goal: Array = b.target_cells("goal", b.planner_for({}).lay)
	_check(b._touched_any(res, goal), "too_high: Boost flight (adversary) does reach it")


## A gap map for the BASIC_MAX / BASIC_MIN limit tests: walk row 11, floor rows 12-15,
## `air` rows of air above the walk row (0: 10 rows), the gap from column 20: a '^' strip
## ("spike") or a kill zone through the floor ("kz"). `odd` moves the left wall one column
## (the take-off segment's length changes parity), `mirror` flips the map, `enemy` puts a
## turret 6 cells before the gap (a tag-strike source). With `goal` a G beyond the gap (check
## 1), else a capsule behind `keys` (checks 2-3).
static func gap_map(kind: String, air: int, gap: int, odd: bool, mirror: bool, enemy: bool, goal: bool, keys := "ECHO_HOVER|IX_BRAVE|IX_BOOST|IX_ULT") -> String:
	var W := 80
	var rows := []
	for y in 16:
		if y < 2 or y >= 12 or (air > 0 and y < 12 - air):
			rows.append("#".repeat(W))
		else:
			var l := 3 if odd else 2
			rows.append("#".repeat(l) + ".".repeat(W - l - 2) + "##")
	var r: String = rows[11]
	r = r.substr(0, 5) + "P" + r.substr(6)
	if enemy:
		r = r.substr(0, 14) + "t" + r.substr(15)
	r = r.substr(0, 20 + gap + 3) + ("G" if goal else "1") + r.substr(20 + gap + 4)
	rows[11] = r
	if kind == "spike":
		rows[11] = rows[11].substr(0, 20) + "^".repeat(gap) + rows[11].substr(20 + gap)
	else:
		for yy in range(12, 16):
			rows[yy] = rows[yy].substr(0, 20) + "*".repeat(gap) + rows[yy].substr(20 + gap)
	if mirror:
		for i in rows.size():
			var src: String = rows[i]
			var o := ""
			for k in src.length():
				o += src[src.length() - 1 - k]
			rows[i] = o
	var head := "; @format 2\n"
	if not goal:
		head += "; @route r 1 keys=%s type=A hidden=open\n" % keys
	return head + "\n".join(rows)


## BASIC_MAX (the adversary of check 3) crosses at least what the real player.gd crosses
## (tools/level_metrics.json tables.gaps, measured edge-perfect and with coyote dash jumps,
## every release frame)
## in every geometry, whatever the parity of the take-off segment and mirrored (review
## round 3: a pruned source cell cost one tile on even segments). BASIC_MIN (check 1) never
## promises more than IX crosses holding jump, and skims a spike strip (lethal only in its
## bottom 8 px) so 3 spikes under a 3-row ceiling stay a legal required gap.
func test_gap_limits() -> void:
	var g: Dictionary = metrics.tables.gaps
	var cases := [["spike", 3, false, "ceil3"], ["spike", 4, false, "ceil4"], ["spike", 5, false, "ceil5"],
			["kz", 0, false, "pit_open"], ["kz", 3, false, "pit_ceil3"], ["kz", 4, false, "pit_ceil4"], ["kz", 5, false, "pit_ceil5"],
			["kz", 3, true, "pit_ceil3_sable_tag_strike"], ["kz", 4, true, "pit_ceil4_sable_tag_strike"]]
	# Widest gaps the real player.gd crossed in review round 4 with a coyote dash jump (run off
	# the lip, jump 3-4 frames later; scratch real.gd on format 2 kill-zone maps, all four
	# variants): the table must not fall below them again.
	var round4 := {"pit_ceil3": 6, "pit_ceil4": 8, "pit_ceil5": 10, "pit_ceil3_sable_tag_strike": 14, "pit_ceil4_sable_tag_strike": 16}
	for c in cases:
		var real := 0
		if c[2]:
			real = int(g[c[3]][1])
		else:
			real = maxi(int(g[c[3] + "_ix_dash"][1]), int(g[c[3] + "_sable_dash"][1]))
		_check(real >= int(round4.get(c[3], 0)), "tables.gaps %s (%d) covers the real coyote crossing of review round 4 (%d)" % [c[3], real, int(round4.get(c[3], 0))])
		real = maxi(real, int(round4.get(c[3], 0)))
		var bad := []
		for v in [[false, false], [true, false], [false, true], [true, true]]:
			var ck = _checks_text(gap_map(c[0], c[1], real, v[0], v[1], c[2], false))
			ck.check_required()
			ck.check_routes()
			if not _any(_results(ck, 3), "fail"):
				bad.append(("odd" if v[0] else "even") + ("/mirrored" if v[1] else ""))
		_check(bad.is_empty(), "BASIC_MAX crosses the real %s limit %d (%s %d rows%s) in every parity and mirrored (misses: %s)" % [c[3], real, c[0], c[1], ", tag strike armed" if c[2] else "", str(bad)])
	for c in [["spike", 3, "ceil3"], ["spike", 4, "ceil4"], ["kz", 0, "pit_open"], ["kz", 3, "pit_ceil3"]]:
		var hold := int(g[c[2] + "_ix_dash"][0])
		var ck = _checks_text(gap_map(c[0], c[1], hold + 1, false, false, false, true))
		ck.check_required()
		_check(_any(_results(ck, 1), "fail"), "BASIC_MIN does not cross %d (%s %d rows; real IX holding jump: %d)" % [hold + 1, c[0], c[1], hold])
	var sk = _checks_text(gap_map("spike", 3, 3, false, false, false, true))
	sk.check_required()
	_check(_all(_results(sk, 1), "pass"), "BASIC_MIN skims 3 floor spikes under a 3-row ceiling (bible: required gap 3 or less; the strip is the cell's bottom 8 px)")


## BASIC_MIN + IX_BOOST (check 2) counts flight once (rising, or pressed under a ceiling),
## never adds Drive to a flight arc (Drive needs core 100, flight burns it) and has the full
## core only on a launch from a safe floor. Real Boost IX touches the side of a slab 8 tiles
## up only to about 49 tiles out (review round 3, scratch myboost.gd).
func test_boost_core() -> void:
	var far = _checks("boost_far.txt")
	far.check_required()
	far.check_routes()
	_check(_any(_results(far, 2), "fail"), "boost_far: BASIC_MIN + IX_BOOST does not reach a slab 60 tiles out (%s)" % _results(far, 2).map(func(r): return r.msg))
	var mid = _checks("boost_mid.txt")
	mid.check_required()
	mid.check_routes()
	_check(_all(_results(mid, 2), "pass"), "boost_mid: BASIC_MIN + IX_BOOST reaches the slab 40 tiles out (%s)" % _results(mid, 2).map(func(r): return r.msg))
	var pr: Dictionary = Config.min_with(["IX_BOOST"]).profile(metrics)
	_check(pr.hold == 0.0 and pr.bonus == float(metrics.abilities.air_dash_px.boost) and pr.flight_s > 0.0 and pr.special_px == float(metrics.abilities.drive_px),
			"BASIC_MIN + IX_BOOST: no extra hold, air dash as bonus, flight time and Drive kept apart (hold %.2f, bonus %.1f, flight %.3f s, special %.1f)" % [pr.hold, pr.bonus, pr.flight_s, pr.special_px])
	# The same map with the take-off floor made of crumble over a kill zone: no safe floor,
	# no full core, no flight.
	var txt := FileAccess.get_file_as_string(DIR + "boost_mid.txt")
	var lines := txt.split("\n")
	for i in lines.size():
		if lines[i].contains("P"):
			lines[i + 1] = lines[i + 1].substr(0, 3) + "c".repeat(17) + lines[i + 1].substr(20)
			for k in range(2, 5):
				lines[i + k] = lines[i + k].substr(0, 3) + "*".repeat(17) + lines[i + k].substr(20)
			break
	var ck = _checks_text("\n".join(lines))
	ck.check_required()
	ck.check_routes()
	_check(_any(_results(ck, 2), "fail"), "boost_mid from a crumble floor: no 2.5 s of safe standing, so no full core and no flight (%s)" % str(_statuses(_results(ck, 2))))


## Tag-strike arming (BIBLE 4.3 PARTY) by lanes, not just by enemy / emitter cells: a laser
## lane over a take-off 15 tiles from its emitter, and a turret's shot lane (line of sight
## within the shot's range), arm the strike there, so check 3 and the check 8 lint fail.
func test_strike_lanes() -> void:
	var ck = _checks("lane_strike.txt")
	ck.check_required()
	ck.check_routes()
	ck.check_metrics()
	_check(_any(_results(ck, 3), "fail"), "lane_strike: a SABLE parry of the beam lane arms the strike over the gap (check 3 %s)" % str(_statuses(_results(ck, 3))))
	var lint := _results(ck, 8, "strike")
	_check(_any(lint, "fail") and lint[0].msg.contains("beam lane of the emitter (3,10)"), "lane_strike: check 8(f) names the beam lane (%s)" % lint.map(func(r): return r.msg.substr(0, 90)))
	var txt := FileAccess.get_file_as_string(DIR + "lane_strike.txt")
	var rows := txt.split("\n")
	for i in rows.size():
		if not rows[i].begins_with(";"):
			rows[i] = rows[i].replace("R", "#")
	var plain = _checks_text("\n".join(rows))
	plain.check_required()
	plain.check_routes()
	plain.check_metrics()
	_check(_all(_results(plain, 3), "pass") and _all(_results(plain, 8, "strike"), "pass"), "lane_strike without the emitter: nothing arms the strike, the 9-wide band holds (%s, %s)" % [str(_statuses(_results(plain, 3))), str(_statuses(_results(plain, 8, "strike")))])
	for i in rows.size():
		if rows[i].begins_with("##...P"):
			rows[i] = "##.t" + rows[i].substr(4)
	var tur = _checks_text("\n".join(rows))
	tur.check_required()
	tur.check_routes()
	var pl = tur.planner_for({})
	_check(pl.lane_cells.has(Vector2i(18, 11)) and _any(_results(tur, 3), "fail"), "a turret 15 tiles from the take-off: its shot lane reaches it, the strike is armed (check 3 %s)" % str(_statuses(_results(tur, 3))))


## A floor segment of more than 255 cells (bible maps reach 320 wide): the flood packs a
## launch's source index beside its state key, which once had 8 bits. A jump from the far
## end of a 290-cell floor over a 4-wide pit must keep its take-off cell.
func test_long_segment() -> void:
	var rows := []
	for y in 10:
		rows.append("#".repeat(300) if y < 2 or y >= 8 else "##" + ".".repeat(296) + "##")
	rows[7] = rows[7].substr(0, 3) + "P" + rows[7].substr(4)
	rows[7] = rows[7].substr(0, 294) + "G" + rows[7].substr(295)
	for y in [8, 9]:
		rows[y] = rows[y].substr(0, 286) + "*".repeat(4) + rows[y].substr(290)
	var ck = _checks_text("; @format 2\n" + "\n".join(rows))
	ck.check_required()
	var route: Array = ck.required.get("BEFORE", {}).get("route", [])
	var jump: Array = route.filter(func(e): return e.kind.begins_with("jump"))
	_check(_all(_results(ck, 1), "pass") and jump.size() == 1 and jump[0].from.x >= 283 and jump[0].from.x <= 285,
			"a 283-cell floor: BASIC_MIN jumps the pit from its far end (%s)" % str(jump.map(func(e): return "%s->%s" % [e.from, e.to])))


func test_new_syntax() -> void:
	var ck = _checks("new_syntax.txt")
	ck.check_lint()
	ck.check_required()
	ck.check_metrics()
	_check(_results(ck, 0).all(func(r): return r.status != "fail"), "new_syntax: '-', '*', 'A' and @def lint clean in format 2 (validator and engine lint)")
	_check(_all(_results(ck, 1), "pass"), "new_syntax: BASIC_MIN crosses the kill-zone pit")
	var pl = ck.planner_for({})
	pl.build_grid()
	_check(pl.leth[pl.idx(15, 13)] == 1 and pl.owf[pl.idx(7, 9)] == 1 and pl.leth[pl.idx(31, 2)] == 1, "new_syntax: kill zone and ceiling spikes are lethal, '-' is one-way")
	_check(pl.movers.size() == 1 and pl.movers[0].amp == 2 and pl.movers[0].sweep.size() == 7, "new_syntax: the @def mover sweeps amp 2 each way (7 cells)")
	var mv := _results(ck, 8, "mover")
	_check(not mv.is_empty(), "new_syntax: the mover sweep lint ran (%s)" % str(_statuses(mv)))


## Atoms, terms and the maximal non-key configurations of check 3.
func test_configurations() -> void:
	var terms = LevelMap.parse_keys("IX_BOOST+FLAG(cleared:gravity_albatross)")
	_check(terms.size() == 1 and terms[0] == ["IX_BOOST", "FLAG:cleared:gravity_albatross"], "keys parse into OR of AND terms")
	var cfgs: Array = Config.maximal_non_keys(terms, ["cleared:gravity_albatross"], "")
	var flag_no_boost := cfgs.any(func(c): return c.flags.get("cleared:gravity_albatross", false) and not c.armors.has("boost"))
	var boost_no_flag := cfgs.any(func(c): return not c.flags.get("cleared:gravity_albatross", false) and c.armors.has("boost"))
	_check(flag_no_boost and boost_no_flag, "AND term ablation: flag without Boost and Boost without flag are both adversaries (%d configs)" % cfgs.size())
	var cfgs2: Array = Config.maximal_non_keys(LevelMap.parse_keys("SABLE|IX_DEFENSE|IX_DRILL"), [], "brave")
	_check(cfgs2.size() == 1 and cfgs2[0].party == ["ix", "echo"] and not cfgs2[0].armors.has("defense") and not cfgs2[0].armors.has("brave") and not cfgs2[0].drill,
			"SABLE|IX_DEFENSE|IX_DRILL for a brave half: the one adversary is IX+ECHO without Defense, Brave or Drill (%s)" % cfgs2.map(func(c): return c.label()))
	_check(LevelMap.parse_keys("SABLE|NOPE") is String, "an unknown atom is a key error")


## Abilities only add moves (check 3 runs the maximal configurations only): a lift over a
## pit catches a falling body whether or not Brave Dive exists.
func test_lift_is_optional() -> void:
	var ck = _checks("lift_dive.txt")
	ck.check_required()
	ck.check_routes()
	var ex := _results(ck, 3)
	_check(_any(ex, "fail") and ex.any(func(r): return r.msg.contains("lift")), "lift_dive: a non-key party rides the lift to the capsule (%s)" % str(_statuses(ex)))
	var cells: Array = ck.target_cells("2", ck.planner_for({}).lay)
	var brave: Dictionary = ck.solve(Config.make(["ix"], ["brave"], false, {}, false), {}, [ck.start], {})
	var plain: Dictionary = ck.solve(Config.make(["ix"], [], false, {}, false), {}, [ck.start], {})
	_check(ck._touched_any(brave, cells) and ck._touched_any(plain, cells), "lift_dive: IX with Brave reaches it as IX without (the dive is an option)")


## A cracked pillar is a ladder before it is broken: breaking it never loses that reach.
func test_crack_pillar() -> void:
	var ck = _checks("crack_pillar.txt")
	ck.check_required()
	ck.check_routes()
	_check(_any(_results(ck, 3), "fail"), "crack_pillar: non-key parties climb the pillar to the capsule")
	var cells: Array = ck.target_cells("2", ck.planner_for({}).lay)
	var sable: Dictionary = ck.solve(Config.min_with(["SABLE"]), {}, [ck.start], {})
	var brave: Dictionary = ck.solve(Config.min_with(["IX_BRAVE"]), {}, [ck.start], {})
	_check(ck._touched_any(sable, cells) and ck._touched_any(brave, cells) and sable.broken.size() > 0,
			"crack_pillar: BASIC_MIN + SABLE and + IX_BRAVE still reach it though they break the pillar (%s)" % str(sable.log))


## A room left only through a crack: a party without a breaker that drops in is stuck,
## even though SABLE could break the crack from outside (exits use what was open when the
## cell was first reached, nothing new).
func test_trap_crack() -> void:
	var ck = _checks("trap_crack.txt")
	ck.check_required()
	ck.check_softlock()
	var room: bool = ck.report.softlock.any(func(e): return e.cells.has([22, 15]) or e.cells.has([30, 15]))
	_check(_any(_results(ck, 5), "fail") and room, "trap_crack: the room under the trapdoor is a soft-lock (%s)" % str(ck.report.softlock.map(func(e): return e.cells.slice(0, 2))))
	var who: Array = ck.report.softlock[0].entered_by if not ck.report.softlock.is_empty() else []
	_check(who.any(func(l): return l.begins_with("IX+ECHO")), "trap_crack: the report names the parties that get in (%s)" % str(who))


## The measured lip rule: a lip of 4 tiles is passed by an expert wall climber, 5 is not.
func test_lip_rule() -> void:
	var ok = _checks("lip_seal.txt")
	ok.check_required()
	ok.check_routes()
	_check(_all(_results(ok, 2), "pass"), "lip_seal: Boost flight reaches the capsule over the 5-tile lip")
	_check(_all(_results(ok, 3), "pass"), "lip_seal: no non-key configuration passes the 5-tile lip (%s)" % _results(ok, 3).map(func(r): return r.msg.left(160)))
	var bad = _checks("lip4_leak.txt")
	bad.check_required()
	bad.check_routes()
	_check(_any(_results(bad, 3), "fail"), "lip4_leak: a 4-tile lip is passed by a wall climber")


## BIBLE type H: the 2-wide chimney 6 tiles up with its updraft 2 rows in is Boost only.
func test_flight_stub() -> void:
	var ck = _checks("flight_stub.txt")
	ck.check_required()
	ck.check_routes()
	ck.check_hidden()
	_check(_all(_results(ck, 2), "pass"), "flight_stub: BASIC_MIN + IX_BOOST flies into the updraft")
	_check(_all(_results(ck, 3), "pass"), "flight_stub: nothing else reaches it (%s)" % _results(ck, 3).map(func(r): return r.msg.left(160)))
	_check(_all(_results(ck, 4), "pass"), "flight_stub: the chimney room is teased (%s)" % _results(ck, 4).map(func(r): return r.msg.left(160)))


## Type A + T: the room may be seen (through panes); the fake wall into it is the gate and
## must be covered.
func test_teased_light_lie() -> void:
	var ck = _checks("teased.txt")
	ck.check_required()
	ck.check_hidden()
	_check(_all(_results(ck, 4), "pass"), "teased: the light-lie room behind its covered fake wall is teased (%s)" % _results(ck, 4).map(func(r): return r.msg))
	var bare = _checks("teased_bare.txt")
	bare.check_required()
	bare.check_hidden()
	_check(_results(bare, 4).any(func(r): return r.status == "fail" and r.msg.contains("approach passage")), "teased_bare: an uncovered fake wall fails the approach rule")


## A crumble run falls 0.47 s after it is first stood on: 12 tiles are crossed (on, dash,
## jump off), 24 are not, and the walk on it over spikes is a lethal beat.
func test_crumble_timing() -> void:
	var ok = _checks("crumble_ok.txt")
	ok.check_required()
	ok.check_rhythm()
	_check(_all(_results(ok, 1), "pass"), "crumble_ok: BASIC_MIN crosses a 12-tile crumble bridge")
	var lethal: int = ok.report.get("rhythm", {}).get("BEFORE", {}).get("lethal_longest", 0)
	_check(lethal > 0, "crumble_ok: walking the crumble over spikes counts as lethal (longest %d)" % lethal)
	var bad = _checks("crumble_long.txt")
	bad.check_required()
	_check(_any(_results(bad, 1), "fail"), "crumble_long: BASIC_MIN does not walk 24 tiles of crumble")


## Respawn=0 keeps a dropped crumble open (the dip has a way out); a finite respawn closes
## it over the player (a soft-lock).
func test_dip_respawn() -> void:
	var a = _checks("dip_respawn0.txt")
	a.check_required()
	a.check_softlock()
	_check(_all(_results(a, 5), "pass"), "dip_respawn0: the dip under a respawn=0 crumble is left by a wall kick (%s)" % _results(a, 5).map(func(r): return r.msg.left(120)))
	var b = _checks("dip_respawn4.txt")
	b.check_required()
	b.check_softlock()
	_check(_any(_results(b, 5), "fail"), "dip_respawn4: the dip under a respawn=4 crumble is a soft-lock")


func test_exam_without_target() -> void:
	var ck = _checks("exam_no_target.txt")
	ck.check_exams()
	_check(_any(_results(ck, 13), "fail"), "exam_no_target: an @exam whose target is not in the map fails")


## ARCA's ledges (kept tile for tile, B.9 / 7.8) are left to check 7, not failed by 8.
func test_arena_waiver() -> void:
	var m = LevelMap.load_file(Validator.resolve("final_eden_core"))
	var ck = Checks.new(m, metrics, phys, {})
	ck.check_required()
	ck.check_metrics()
	var walked := _results(ck, 8, "walked spaces")
	_check(not walked.is_empty() and not walked.any(func(r): return r.msg.contains("(175-177,17)")) and _any(_results(ck, 8, "arena interior"), "warn"),
			"final_eden_core: the cells under ARCA's ledges are waived to check 7 (%s)" % str(_statuses(walked)))


## Updrafts are never descended (BIBLE 2): a room reached only up an updraft is a
## soft-lock, a goal below one is out of BASIC_MIN reach, and the measured Brave Dive is
## the way down for its key holder.
func test_lift_one_way() -> void:
	var trap = _checks("lift_trap.txt")
	trap.check_required()
	trap.check_softlock()
	var room: bool = trap.report.softlock.any(func(e): return e.cells.has([14, 6]) or e.cells.has([25, 6]))
	_check(_any(_results(trap, 5), "fail") and room, "lift_trap: the room above the updraft is a soft-lock (%s)" % str(trap.report.softlock.map(func(e): return e.cells.slice(0, 2))))
	var down = _checks("lift_down.txt")
	down.check_required()
	_check(_any(_results(down, 1), "fail"), "lift_down: BASIC_MIN does not go down the updraft to the goal")
	var goal: Array = down.target_cells("goal", down.planner_for({}).lay)
	var brave: Dictionary = down.solve(Config.min_with(["IX_BRAVE"]), {}, [down.start], {"persist_open": false})
	var route: Array = brave.planner.route(brave, brave.planner.node_touching(brave, goal)) if brave.planner.node_touching(brave, goal) >= 0 else []
	_check(route.any(func(e): return e.kind == "dive"), "lift_down: BASIC_MIN + IX_BRAVE dives down the updraft (%s)" % str(route.filter(func(e): return e.kind != "walk").map(func(e): return e.kind)))


## Check 4: cover is no wall of a capsule's room; a capsule is never hidden=open; check 2
## names a capsule that has no @route.
func test_hidden_rules() -> void:
	var half = _checks("half_cover.txt")
	half.check_required()
	half.check_hidden()
	_check(_results(half, 4).any(func(r): return r.status == "fail" and r.msg.contains("room is uncovered")), "half_cover: the bare half of the covered chamber fails (%s)" % _results(half, 4).map(func(r): return r.msg.left(140)))
	var op = _checks("capsule_open.txt")
	op.check_required()
	op.check_hidden()
	_check(_results(op, 4).any(func(r): return r.status == "fail" and r.msg.contains("hidden=open")), "capsule_open: a capsule declared hidden=open fails")
	var nr = _checks("no_route.txt")
	nr.check_required()
	nr.check_routes()
	_check(_results(nr, 2).any(func(r): return r.status == "fail" and r.msg.contains("has no @route")) and _any(_results(nr, 3), "skip"),
			"no_route: check 2 fails the capsule without a @route, check 3 says it has nothing to test (%s)" % str(_statuses(_results(nr, 2))))


## Check 8 (h): a crumble the key holder walks between a secret's entrance and its reward.
func test_exit_crumble() -> void:
	var bad = _checks("exit_crumble.txt")
	bad.check_required()
	bad.check_metrics()
	_check(_any(_results(bad, 8, "exit crumbles"), "fail"), "exit_crumble: the crumble floor before the capsule fails (%s)" % _results(bad, 8, "exit crumbles").map(func(r): return r.msg.left(140)))
	var ok = _checks("key_gate.txt")
	ok.check_required()
	ok.check_metrics()
	_check(_all(_results(ok, 8, "exit crumbles"), "pass"), "key_gate: no exit crumble on the way to its capsule")


## Checks 8-9 read the required route that keeps section 2's limits, the gap between each
## rest and the nearest one ahead, and every road around a checkpoint.
func test_route_lints() -> void:
	var oj = _checks("optional_jump.txt")
	oj.check_required()
	oj.check_metrics()
	var long_jump: bool = oj.required.BEFORE.route.any(func(e): return e.kind.begins_with("jump") and absi(e.to.x - e.from.x) >= 9)
	_check(long_jump and _all(_results(oj, 8, "required gaps"), "pass"), "optional_jump: the shortest route dash-jumps the 8-wide pit, yet the gap rule passes (a route within the limits goes through it)")
	var tr = _checks("two_roads.txt")
	tr.check_required()
	tr.check_rhythm()
	_check(_any(_results(tr, 9, "every road"), "fail") and _all(_results(tr, 9, "checkpoint gaps"), "pass"), "two_roads: the upper road without a checkpoint fails (%s)" % _results(tr, 9, "every road").map(func(r): return r.msg.left(140)))
	var tc = _checks("two_roads_cp.txt")
	tc.check_required()
	tc.check_rhythm()
	_check(_all(_results(tc, 9, "every road"), "pass") and _all(_results(tc, 9, "checkpoint gaps"), "pass"), "two_roads_cp: each road with its own checkpoint passes (%s)" % str(_results(tc, 9).map(func(r): return r.status + " " + r.msg.left(160))))
	# A checkpoint the route flies over is no rest (review round 3): the dip fixture.
	var dip = _checks("cp_dip.txt")
	dip.check_required()
	dip.check_rhythm()
	_check(dip.report.required.BEFORE.checkpoints.is_empty(), "cp_dip: check 1 lists no checkpoint passed (the route dash-jumps the dip) (%s)" % str(dip.report.required.BEFORE.checkpoints))
	_check(_any(_results(dip, 9, "route passes its checkpoints"), "fail") and _any(_results(dip, 9, "checkpoint gaps"), "fail") and _any(_results(dip, 9, "every road"), "fail"),
			"cp_dip: check 9 fails the flown-over checkpoint, the 73-cell gap and the road without a checkpoint (%s)" % str(_results(dip, 9).filter(func(r): return r.status == "fail").map(func(r): return r.msg.left(120))))
	var pl = dip.planner_for({})
	var walk := [{"kind": "walk", "from": Vector2i(39, 17), "to": Vector2i(40, 17)}]
	var hop := [{"kind": "jump", "from": Vector2i(36, 13), "to": Vector2i(45, 13), "apex": 40}]
	_check(dip.route_cp_events(walk, pl).passed.size() == 1 and dip.route_cp_events(hop, pl).passed.is_empty() and dip.route_cp_events(hop, pl).jumped.size() == 1,
			"a walk onto a checkpoint passes it; a jump across its column without touching its body slots flies over it")
	_check(Checks.cp_slots(Vector2i(13, 10)) == [Vector2i(13, 10), Vector2i(13, 9), Vector2i(13, 8)], "a checkpoint's body slots: its column, feet rows c.y-2 .. c.y (the 16 x 40 area)")
	# Review round 4: a hop over a checkpoint in its own corridor is not a road around it
	# (cp_flat once failed "every road"), and a jump across a 1x1 pedestal that cannot clear
	# the area is no fly-over (cp_bump1 once failed "flies over"; the planner's apex bound lets
	# it be a hop, a WARN counted as a rest, which the replay confirms or not).
	var flat = _checks("cp_flat.txt")
	flat.check_required()
	flat.check_rhythm()
	_check(_all(_results(flat, 9, "every road"), "pass") and _all(_results(flat, 9, "checkpoint gaps"), "pass") and not _any(_results(flat, 9, "route passes"), "fail"),
			"cp_flat: a checkpoint on the walked floor of a plain corridor passes every road (%s)" % str(_results(flat, 9).filter(func(r): return r.status != "pass").map(func(r): return r.status + " " + r.msg.left(140))))
	var bump = _checks("cp_bump1.txt")
	bump.check_required()
	bump.check_rhythm()
	_check(bump.report.required.BEFORE.checkpoints == ["(36,10)"] and not _any(_results(bump, 9, "route passes"), "fail") and _all(_results(bump, 9, "every road"), "pass") and _all(_results(bump, 9, "checkpoint gaps"), "pass"),
			"cp_bump1: the jump across the pedestal touches the checkpoint (check 1 %s; check 9 %s)" % [str(bump.report.required.BEFORE.checkpoints), str(_results(bump, 9).filter(func(r): return r.status != "pass").map(func(r): return r.status + " " + r.msg.left(140)))])
	var plb = bump.planner_for({})
	var over := [{"kind": "jump", "from": Vector2i(30, 7), "to": Vector2i(42, 7), "apex": 10}]
	var near := [{"kind": "jump", "from": Vector2i(35, 11), "to": Vector2i(44, 11), "apex": 40}]
	var high := [{"kind": "jump", "from": Vector2i(30, 11), "to": Vector2i(44, 11), "apex": 60}]
	_check(bump.route_cp_events(over, plb).jumped.size() == 1 and bump.route_cp_events(near, plb).hopped.is_empty() and bump.route_cp_events(near, plb).passed.size() == 1
			and bump.route_cp_events(high, plb).hopped.size() == 1,
			"fly-over classes: an arc wholly above the area flies over, one that cannot reach its top touches, one that may clear it is a hop (WARN, counted)")


## Report text: a walking leak names its walk; lint cells use the one (x,y) format; the roof
## strip says SKIP when the engine ceiling cannot be measured.
## Status lines say what ran (review round 3): check 2 never prints SKIP beside its own
## failures, check 4 says SKIP when there is nothing to hide, a 1-row space under the map
## top of a format 1 map is "headroom after E1", not a crawl pipe, and beauty warnings name
## their cells.
func test_report_statuses() -> void:
	var rows := ["##################################.."]
	rows.append("##................................##")
	for y in 6:
		rows.append("##................................##")
	rows.append("##.P..........1..................G##")
	rows.append("####################################")
	rows.append("####################################")
	var ck = _checks_text("\n".join(rows))
	ck.check_required()
	ck.check_routes()
	ck.check_hidden()
	ck.check_metrics()
	ck.check_beauty()
	_check(_any(_results(ck, 2), "fail") and not _any(_results(ck, 2), "skip") and _results(ck, 3).any(func(r): return r.status == "skip" and r.msg.contains("see the check 2")),
			"a capsule without @route: check 2 fails it and prints no SKIP; check 3 points at those failures (%s)" % str(_statuses(_results(ck, 2)) + _statuses(_results(ck, 3))))
	var dip = _checks("cp_dip.txt")
	dip.check_required()
	dip.check_hidden()
	_check(_results(dip, 4).size() == 1 and _results(dip, 4)[0].status == "skip", "no capsule or tank: check 4 prints a SKIP line (%s)" % str(_results(dip, 4).map(func(r): return r.msg)))
	var head := _results(ck, 8, "headroom after E1")
	_check(not head.is_empty() and _results(ck, 8, "crawl pipes").is_empty() and head[0].msg.contains("(34-35,0)"), "format 1: one row under the open map top is headroom after E1, not a crawl pipe (%s)" % str(head.map(func(r): return r.msg.left(60))))
	var flat := _results(ck, 11, "flat ceilings")
	_check(not flat.is_empty() and flat[0].msg.contains("(2-"), "beauty warnings name their cells (%s)" % str(flat.map(func(r): return r.msg.left(90))))


func test_report_text() -> void:
	var ck = Checks.new(LevelMap.load_file(DIR + "key_gate.txt"), metrics, phys, {})
	var w: String = ck._witness_text([{"kind": "start", "to": Vector2i(3, 7)}, {"kind": "walk", "from": Vector2i(3, 7), "to": Vector2i(4, 7)},
			{"kind": "walk", "from": Vector2i(4, 7), "to": Vector2i(9, 7)}])
	_check(w == "walk (3,7)->(9,7)", "a walking witness reads %s" % w)
	var m = LevelMap.load_file(DIR + "lint_bad.txt")
	var msgs: Array = m.errors().map(func(e): return e.msg)
	_check(msgs.any(func(t): return t.begins_with("(")) and not msgs.any(func(t): return t.contains("column")), "lint cells are written (x,y) (%s)" % str(msgs.slice(0, 2)))
	ck.check_roof()
	_check(_all(_results(ck, 0, "roof"), "skip"), "roof strip: SKIP without a scene tree to measure the engine ceiling")


## The replay harness drives the real player.gd: the planned key_gate route reaches the
## goal; a route with a step into thin air does not.
func test_replay() -> void:
	var ck = _checks("key_gate.txt")
	ck.check_required()
	var info: Dictionary = ck.required.BEFORE
	var st: Vector2i = ck.start
	var goals: Array = info.planner.marks.get("G", [])
	var rp = Replay.new()
	rp.setup(self, DIR + "key_gate.txt", "fixture", {}, ["ix"], "neutral", Vector2(st.x * 16 + 8, (st.y + 1) * 16), info.planner)
	var r: Dictionary = await rp.run(info.route, goals)
	rp.teardown()
	await physics_frame
	_check(r.ok and r.fired == "goal", "replay: IX walks key_gate's route to the goal (%s)" % str(r.log))
	var broken: Array = info.route.duplicate(true)
	broken.insert(1, {"kind": "jump", "from": st, "to": Vector2i(st.x + 6, st.y - 8), "node_kind": "stand", "mode": 0, "steps": 6})
	var rp2 = Replay.new()
	rp2.setup(self, DIR + "key_gate.txt", "fixture", {}, ["ix"], "neutral", Vector2(st.x * 16 + 8, (st.y + 1) * 16), info.planner)
	var r2: Dictionary = await rp2.run(broken, goals)
	rp2.teardown()
	await physics_frame
	_check(not r2.ok and r2.step == 1, "replay: a step to a cell in the air fails at that step (%s)" % str(r2.log))


## The replay restarts a step only from where the body really was: a planned exit low in
## an updraft (the body is caught near its top) fails instead of being teleported down.
func test_replay_no_teleport() -> void:
	var ck = _checks("lift_down.txt")
	ck.check_required()
	var st := Vector2i(14, 6)
	var route := [{"kind": "start", "to": st, "node_kind": "stand", "mode": 0}]
	for x in range(15, 20):
		route.append({"kind": "walk", "from": Vector2i(x - 1, 6), "to": Vector2i(x, 6), "node_kind": "stand", "mode": 0})
	route.append({"kind": "jump>lift", "from": Vector2i(19, 6), "to": Vector2i(21, 6), "node_kind": "lift", "mode": 0, "steps": 2})
	route.append({"kind": "lift", "from": Vector2i(21, 16), "to": Vector2i(22, 16), "node_kind": "stand", "mode": 0, "steps": 1})
	var rp = Replay.new()
	rp.setup(self, DIR + "lift_down.txt", "fixture", {}, ["ix"], "neutral", Vector2(st.x * 16 + 8, (st.y + 1) * 16), ck.state_planner({}))
	var r: Dictionary = await rp.run(route, ck.planner_for({}).marks.get("G", []))
	rp.teardown()
	await physics_frame
	_check(not r.ok and r.step == 6 and str(r.log).contains("caught"), "replay: the old descend-the-updraft plan fails at its lift step (%s)" % str(r.log))


## The command line: exit 0 when every check passes, 1 on any failure.
func test_cli_exit_code() -> void:
	var exe := OS.get_executable_path()
	var proj := ProjectSettings.globalize_path("res://")
	var out := []
	var ok_code := OS.execute(exe, ["--headless", "--fixed-fps", "60", "--path", proj, "-s", "res://tools/validate_levels.gd", "--", DIR + "clean.txt", "--quiet"], out, true)
	var out2 := []
	var bad_code := OS.execute(exe, ["--headless", "--fixed-fps", "60", "--path", proj, "-s", "res://tools/validate_levels.gd", "--", DIR + "key_gate.txt", "--quiet"], out2, true)
	_check(ok_code == 0 and bad_code == 1, "CLI: clean.txt exits 0, key_gate.txt (no enemies) exits 1 (got %d, %d)" % [ok_code, bad_code])
	# --replay without --fixed-fps: the tool runs itself again at a fixed 60 fps (review
	# round 3: a real-time replay took 110 s on one map) and passes the exit code through.
	var out3 := []
	var t0 := Time.get_ticks_msec()
	var re_code := OS.execute(exe, ["--headless", "--path", proj, "-s", "res://tools/validate_levels.gd", "--", DIR + "clean.txt", "--replay", "--quiet"], out3, true)
	var txt := "".join(out3)
	_check(re_code == 0 and txt.contains("running again with --fixed-fps 60") and txt.contains("clean") and Time.get_ticks_msec() - t0 < 60000,
			"CLI: --replay without --fixed-fps re-runs itself at a fixed 60 fps (exit %d, %d ms)" % [re_code, Time.get_ticks_msec() - t0])


## Review round 4: with --replay the checkpoint lines agree with the real bodies. cp_flat:
## no "replay checkpoints" warning, no check 9 FAIL about roads or fly-overs. cp_bump1: the
## hop over the pedestal checkpoint is confirmed by all three bodies (a check 9 PASS line).
func test_cli_replay_checkpoints() -> void:
	var exe := OS.get_executable_path()
	var proj := ProjectSettings.globalize_path("res://")
	for f in ["cp_flat.txt", "cp_bump1.txt"]:
		var out := []
		OS.execute(exe, ["--headless", "--fixed-fps", "60", "--path", proj, "-s", "res://tools/validate_levels.gd", "--", DIR + f, "--replay"], out, true)
		var txt := "".join(out)
		var lines: Array = Array(txt.split("\n"))
		var bad: Array = lines.filter(func(l): return l.contains("replay checkpoints") or (l.contains("[FAIL]") and (l.contains("flies over") or l.contains("roads that touch") or l.contains("hop over"))))
		var hop_ok: bool = f != "cp_bump1.txt" or txt.contains("the hop over checkpoint (36,10) on the replay: IX, SABLE and ECHO all touch it")
		_check(bad.is_empty() and hop_ok and txt.contains("checkpoints touched [\"(36,"), "--replay on %s: checkpoint lines agree with the real bodies (%s)" % [f, str(bad.map(func(l): return l.strip_edges().left(160)))])


## run_all executes every check function and the summary counts them.
func test_run_all_executes_every_check() -> void:
	var ck = _checks("key_gate.txt")
	ck.run_all()
	_check(ck.executed == Checks.CHECK_COUNT, "run_all executed %d of %d check functions" % [ck.executed, Checks.CHECK_COUNT])
	var s: Dictionary = Validator.summarize(ck)
	_check(s.pass > 0 and s.executed == Checks.CHECK_COUNT, "summary: %s" % str(s))
	# Checks 8-11 read a fixed grid state, not what check 5's union adversary left behind
	# (a broken crack kept standable would make a 2-row ceiling and a bogus crawl pipe).
	_check(_all(_results(ck, 8, "walked spaces"), "pass") and _results(ck, 8, "crawl pipes").is_empty(),
			"run_all: key_gate's 3-tall crack gate is no 2-row space after check 5 ran (%s)" % _results(ck, 8, "walked").map(func(r): return r.msg.left(120)))
	_check(ck.report.has("required") and ck.report.has("routes") and ck.report.has("budget") and ck.report.has("rhythm"), "the JSON report has the 4.5 sections")


# --- agreement with the engine ------------------------------------------------------------------

static func _uniq(items) -> Array:
	var out := []
	for i in items:
		if not out.has(i):
			out.append(i)
	out.sort()
	return out


static func _chars(text: String) -> Array:
	var out := []
	for ch in text:
		out.append(ch)
	return _uniq(out)


func _role_set(role: String) -> Array:
	return _uniq(Glyphs.FIXED.keys().filter(func(g): return Glyphs.role(g) == role))


## The validator's glyph table is the engine's: the same fixed and free glyphs, `@def`
## keys and overlay alphabets, and roles that match level.gd's own tables.
func test_glyphs_match_engine() -> void:
	var fixed: Array = _chars(MapFormat.FIXED + MapFormat.CAPSULES)
	_check(_uniq(Glyphs.FIXED.keys()) == fixed and Glyphs.free_list() == MapFormat.free_glyphs(),
			"glyph registry: the validator's fixed and free glyphs are map_format.gd's (%d fixed, free %s)" % [fixed.size(), Glyphs.free_list()])
	_check(Glyphs.DEF_KEYS == MapFormat.DEF_KEYS and _uniq(Glyphs.COVER_GLYPHS.keys()) == _chars(MapFormat.FRONT_GLYPHS)
			and _uniq(Glyphs.BACK_GLYPHS.keys()) == _chars(MapFormat.BACK_GLYPHS),
			"@def keys and the ;F| / ;B| alphabets are the engine's")
	var solids: Array = _uniq(Level.SOLID_CHARS.filter(func(c): return c != "g"))
	_check(_role_set("solid") == solids and _role_set("gate") == ["g"] and _role_set("cracked") == ["x"],
			"solid roles are level.gd SOLID_CHARS (%s), 'g' a gate, 'x' cracked" % str(solids))
	var lethal: Array = _uniq(Level.SPIKES.keys() + ["*"])
	var zones_ok: bool = _role_set("zone") == _uniq(Level.ZONES.keys())
	for z in Level.ZONES:
		zones_ok = zones_ok and Glyphs.kind(z) == Level.ZONES[z]
	_check(_role_set("lethal") == lethal and zones_ok and _role_set("oneway") == ["-"] and _role_set("crumble") == ["c"]
			and _role_set("holo") == ["O", "o"] and _role_set("mover") == ["m", "n"] and _role_set("switch") == ["s"],
			"lethal roles are level.gd SPIKES + '*', zones are level.gd ZONES, and the device roles match its builders")
	var enemies: Array = _uniq(Glyphs.FIXED.keys().filter(func(g): return Glyphs.kind(g) == "enemy"))
	var dirs_ok := true
	for e in Level.EMITTERS:
		dirs_ok = dirs_ok and Glyphs.EMITTER_DIR.get(e) == Level.EMITTERS[e][0]
	for d in Level.DIRS:
		dirs_ok = dirs_ok and Glyphs.DIR_NAMES.get(d) == Level.DIRS[d]
	var halves_ok: bool = Glyphs.CAPSULE_HALF.size() == ArmorData.CAPSULE_CODES.size()
	for c in ArmorData.CAPSULE_CODES:
		halves_ok = halves_ok and Glyphs.CAPSULE_HALF.get(c) == ArmorData.CAPSULE_CODES[c]
	_check(enemies == _uniq(Level.ENEMIES.keys()) and dirs_ok and _uniq(Glyphs.EMITTER_DIR.keys()) == _uniq(Level.EMITTERS.keys()) and halves_ok,
			"enemy glyphs are level.gd ENEMIES, emitter directions and dir= names are level.gd's, capsule halves are ArmorData's")
	_check(Glyphs.STAND_INS.keys() == ["j"] and Level.ENEMIES["j"][0] == Walker,
			"the one stand-in glyph is 'j', which the engine builds as a walker")


## Check 0 runs the engine's own lint: a map the engine rejects never passes.
func test_engine_lint_in_check_0() -> void:
	var room := "##########\n#........#\n#.P....G.#\n##########"
	# A format 1 map with redesign syntax is a new map that forgot its header.
	var a = _checks_text("; validator test\n" + room.replace("#.P....G.#", "#.P..-.G.#"))
	a.check_lint()
	_check(_any(_results(a, 0, "lint").filter(func(r): return r.name == "lint"), "fail") and _any(_results(a, 0, "engine lint"), "fail"),
			"check 0: a format 1 map using '-' fails in the validator's lint and the engine's (%s)" % str(_statuses(_results(a, 0))))
	# Format 2: a plain emitter has no phase and a wall spike hangs on air; only the
	# engine's lint knows both.
	var b = _checks_text("; @format 2\n##########\n#........#\n#>.......#\n#..[.....#\n#.P....G.#\n##########")
	b.check_lint()
	var eng := _results(b, 0, "engine lint")
	_check(not _any(_results(b, 0, "lint").filter(func(r): return r.name == "lint"), "fail") and _any(eng, "fail")
			and eng[0].msg.contains("phase") and eng[0].msg.contains("'['"),
			"check 0: the engine's lint fails a format 2 map the validator's own lint passes (%s)" % (eng[0].msg.left(160) if not eng.is_empty() else "none"))
	# A legacy map (no redesign syntax): its syntax problems are warnings in both.
	var c = _checks_text("; validator test\n##########\n#........#\n#.P....G.\n##########")
	c.check_lint()
	var c0 := _results(c, 0)
	_check(not _any(c0, "fail") and _any(_results(c, 0, "format"), "warn") and _any(_results(c, 0, "engine lint"), "warn")
			and c.map.lint.any(func(l): return l.msg.contains("ragged") and l.severity == "warning"),
			"check 0: a format 1 map's ragged row is a warning in both lints, with the legacy note (%s)" % str(_statuses(c0)))
	_check(c.report.lint.has("engine"), "the JSON report keeps the engine's lint lines")


## A `@def` of 'g' with no `group=` is a gate of group a (level.gd), not a sealed wall;
## a plain 'g' stays sealed.
func test_gate_default_group() -> void:
	var rows := ["########################", "########################", "##........Q...........##", "##........Q...........##",
			"##........Q...........##", "##.P...s..Q.......G...##", "########################", "########################"]
	var text := "; @format 2\n; @def Q g\n" + "\n".join(rows)
	var ck = _checks_text(text)
	ck.check_lint()
	ck.check_required()
	var pl = ck.planner_for({})
	_check(pl.gates.has("a") and pl.gates.a.size() == 4 and _all(_results(ck, 1), "pass") and not _any(_results(ck, 0), "fail"),
			"a @def gate without group= opens with switch group a: BASIC_MIN walks through it (%s)" % str(_statuses(_results(ck, 1))))
	var lv = _engine(text)
	_check(lv.gates.size() == 1 and lv.gates[0].group == "a" and lv.switches.size() == 1 and lv.switches[0].group == "a",
			"level.gd builds the same: one gate body of group a and its switch")
	lv.free()
	var sealed = _checks_text("; @format 2\n" + "\n".join(rows).replace("Q", "g").replace("s", "."))
	sealed.check_required()
	_check(_any(_results(sealed, 1), "fail") and sealed.planner_for({}).gates.is_empty(), "a plain 'g' is sealed for good")


## Devices the validator models as the engine builds them: a fractional mover amp reaches
## into the next cell (level.gd mover_sweeps), a fractional beam reach rounds up
## (_trace_beam), a flyer patrols up to 3 cells along its row (_flyer_span), and the
## 'j' stand-in patrols like the walker it is.
func test_devices_match_engine() -> void:
	var rows := ["################################", "################################",
			"##............................##", "##............................##",
			"##..#.y.......................##", "##............................##",
			"##E...........................##", "##............................##",
			"##..........RR................##", "##............................##",
			"##.P.....j..................G.##", "################################", "################################"]
	var text := "; @format 2\n; @def R m axis=x amp=1.25 phase=0\n; @def E > reach=2.5 phase=0\n" + "\n".join(rows)
	var ck = _checks_text(text)
	var pl = ck.planner_for({})
	var lv = _engine(text)
	var sweeps: Array = lv.mover_sweeps()
	var eng_cells := []
	if sweeps.size() == 1:
		var r: Rect2i = sweeps[0].sweep
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				eng_cells.append(Vector2i(x, y))
	var val_cells: Array = pl.movers[0].sweep if pl.movers.size() == 1 else []
	_check(not eng_cells.is_empty() and _uniq(val_cells) == _uniq(eng_cells) and val_cells.size() == 6,
			"mover amp 1.25: the validator's sweep is level.gd's, partly covered cells included (%d cells, engine %d)" % [val_cells.size(), eng_cells.size()])
	var tr: Dictionary = ck.trace_beam(pl.lay, pl, Vector2i(2, 6))
	var seg: Array = lv._trace_beam(2, 6, ">").segments
	var eng_end: float = seg[seg.size() - 1][1].x if not seg.is_empty() else -1.0
	_check(tr.cells.size() == 3 and tr.end == "reach" and is_equal_approx(eng_end, (tr.last.x + 1) * 16.0),
			"beam reach 2.5: 3 cells in both (validator ends at %s, engine at x %.0f)" % [str(tr.last), eng_end])
	var span: Vector2 = lv._flyer_span(6, 4)
	var lo := int(roundf((span.x - 7.0) / 16.0))
	var hi := int(roundf((span.y + 7.0) / 16.0)) - 1
	var row4: Array = _uniq(pl.enemy_cells.filter(func(c): return c.y == 4).map(func(c): return c.x))
	_check(row4 == range(lo, hi + 1) and lo == 5 and hi == 9,
			"flyer patrol: the validator's cells %s are level.gd's span %d-%d" % [str(row4), lo, hi])
	_check(pl.walkers.has(Vector2i(9, 10)) and pl.patrol_of.get(Vector2i(12, 10)) == Vector2i(9, 10),
			"'j' patrols its floor like the walker the engine spawns")
	lv.free()


## A format 2 map of redesign glyphs (engine_glyphs.txt): both lints pass it, BASIC_MIN
## finds the route through the switch gate, and the real player.gd walks that route on
## the engine's own switch and gate bodies (the body touch opens the gate).
func test_engine_glyphs_replay() -> void:
	var ck = _checks("engine_glyphs.txt")
	ck.check_lint()
	ck.check_required()
	_check(not _any(_results(ck, 0), "fail") and _all(_results(ck, 1), "pass"),
			"engine_glyphs: both lints pass and BASIC_MIN reaches the goal through the switch gate (%s)" % str(_statuses(_results(ck, 0) + _results(ck, 1))))
	if not ck.required.has("BEFORE"):
		_check(false, "engine_glyphs: no route to replay (IX)")
		_check(false, "engine_glyphs: no route to replay (ECHO)")
		return
	var info: Dictionary = ck.required.BEFORE
	var st: Vector2i = ck.start
	var goals: Array = info.planner.marks.get("G", [])
	for ch in ["ix", "echo"]:
		var rp = Replay.new()
		rp.setup(self, DIR + "engine_glyphs.txt", "fixture", {}, [ch], "neutral", Vector2(st.x * 16 + 8, (st.y + 1) * 16), info.planner)
		var r: Dictionary = await rp.run(info.route, goals)
		var opened: bool = rp.lv.open_groups.has("b") and rp.lv.gates.size() == 1
		rp.teardown()
		await physics_frame
		_check(r.ok and r.fired == "goal" and opened,
				"engine_glyphs: the real player.gd (%s) touches switch b, passes its gate and reaches the goal (%s)" % [ch.to_upper(), str(r.log.slice(r.log.size() - 1))])

