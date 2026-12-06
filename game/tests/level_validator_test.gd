extends SceneTree
## Level validator (tools/validate_levels.gd, refs/levels/BIBLE.md section 4) on hand-made
## pass / fail maps in tests/level_fixtures/ (no `; @id` line, so they never become
## stages): a gate that needs its key, a gate a wall climber goes around, a 1-tile crawl,
## a trapdoor soft-lock, cross-stage placeholders, arenas, far-side shortcuts, lint
## errors, free-slab reach and the section 3 glyphs. Every fixture asserts the outcome of
## the checks it was built for; EXPECTED_CHECKS guards against a function that aborts
## silently (a script error would otherwise still print "0 failed").
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/level_validator_test.gd

const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Config = preload("res://tools/levels/config.gd")
const Glyphs = preload("res://tools/levels/glyphs.gd")
const Validator = preload("res://tools/validate_levels.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const DIR := "res://tests/level_fixtures/"
const EXPECTED_CHECKS := 47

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
	_check(_any(sl, "fail") and sl[0].msg.contains("(10,13)") or sl.any(func(r): return r.msg.contains("(9,13)") or r.msg.contains("(10,13)")), "trapdoor: the sealed pit under the crumble is a soft-lock")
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


## run_all executes every check function and the summary counts them.
func test_run_all_executes_every_check() -> void:
	var ck = _checks("key_gate.txt")
	ck.run_all()
	_check(ck.executed == Checks.CHECK_COUNT, "run_all executed %d of %d check functions" % [ck.executed, Checks.CHECK_COUNT])
	var s: Dictionary = Validator.summarize(ck)
	_check(s.pass > 0 and s.executed == Checks.CHECK_COUNT, "summary: %s" % str(s))
	_check(ck.report.has("required") and ck.report.has("routes") and ck.report.has("budget") and ck.report.has("rhythm"), "the JSON report has the 4.5 sections")
