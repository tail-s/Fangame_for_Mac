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
## refusal to teleport down an updraft) and the CLI's exit code. Every fixture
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
const DIR := "res://tests/level_fixtures/"
const EXPECTED_CHECKS := 90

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
	await test_replay()
	await test_replay_no_teleport()
	test_cli_exit_code()
	test_run_all_executes_every_check()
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
	_check(_all(_results(ck, 0), "warn") or _results(ck, 0).all(func(r): return r.status != "fail"), "key_gate lints clean (only extension warnings)")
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


func test_new_syntax() -> void:
	var ck = _checks("new_syntax.txt")
	ck.check_lint()
	ck.check_required()
	ck.check_metrics()
	_check(_results(ck, 0).all(func(r): return r.status != "fail"), "new_syntax: '-', '*', 'A' and @def lint as extensions, not errors")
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
	_check(_all(_results(tc, 9, "every road"), "pass") and _all(_results(tc, 9, "checkpoint gaps"), "pass"), "two_roads_cp: each road with its own checkpoint passes (%s)" % _results(tc, 9, "checkpoint gaps").map(func(r): return r.msg.left(160)))
	var hop := {"kind": "jump", "from": Vector2i(10, 10), "to": Vector2i(16, 10), "apex": 60, "node_kind": "stand"}
	_check(Checks.step_box(hop).intersects(Checks.checkpoint_area(Vector2i(13, 10))) and not Checks.step_box(hop).intersects(Checks.checkpoint_area(Vector2i(13, 14))),
			"a hop over a checkpoint's floor passes it (swept body box over its 16 x 40 area); one in a pit below does not")


## Report text: a walking leak names its walk; lint cells use the one (x,y) format; the roof
## strip says SKIP when the engine ceiling cannot be measured.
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
