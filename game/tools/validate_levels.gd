extends SceneTree
## Level validator (refs/levels/BIBLE.md section 4): reachability of the required route
## with BASIC_MIN, keyed routes, exclusion of every non-key configuration, hiddenness,
## soft-locks, cross-stage rules, the arena contract, the metrics lint, rhythm, budget,
## shortcuts, exams and beams, for the map syntax the engine builds (levels/README.md;
## check 0 also runs the engine's own lint, scripts/level/map_format.gd).
##
##   godot --headless --path game -s res://tools/validate_levels.gd -- \
##       [stage ids or map paths] [--replay] [--json=<path>] [--png=<dir>] [--quiet]
##
## Add --fixed-fps 60 before --path when using --replay: without it the headless loop
## paces physics in real time (about 25x slower), so the tool runs itself again with
## --fixed-fps 60 and prints that run's output when it ends.
## No ids: every levels/*.txt with an @id. --replay drives the real player.gd along the
## BASIC_MIN route for IX (neutral), SABLE and ECHO alone; a step the real body cannot do
## is banned and the route planned again (up to 3 times, each listed in the result and the
## disproved edge logged as a BASIC_MIN model finding). Without --replay check 1 says
## that the confirmation replay did not run.
## --png writes one picture per stage (tools/levels/render.gd). Exit code 1 on any failure.
## Movement numbers come from tools/level_metrics.json (tools/levels/measure_metrics.gd).

const LevelMap = preload("res://tools/levels/level_map.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Checks = preload("res://tools/levels/checks_lint.gd")
const Replay = preload("res://tools/levels/replay.gd")
const Render = preload("res://tools/levels/render.gd")
const Level = preload("res://scripts/level/level.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const METRICS := "res://tools/level_metrics.json"


func _initialize() -> void:
	InputSetup.register()
	_run.call_deferred()


static func load_metrics() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(METRICS))


## Stage id or path -> map path.
static func resolve(arg: String) -> String:
	if arg.ends_with(".txt"):
		return arg if arg.begins_with("res://") or arg.begins_with("/") else "res://" + arg
	for s in Level.load_registry("res://levels"):
		if s.id == arg or s.path.get_file().get_basename() == arg:
			return s.path
	return ""


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ids := []
	var replay := false
	var quiet := false
	var json_path := ""
	var png_dir := ""
	var relaunched := false
	for a in args:
		if a == "--relaunched":
			relaunched = true
		elif a == "--replay":
			replay = true
		elif a == "--quiet":
			quiet = true
		elif a.begins_with("--json="):
			json_path = a.substr(7)
		elif a.begins_with("--png="):
			png_dir = a.substr(6)
		else:
			ids.append(a)
	if ids.is_empty():
		for s in Level.load_registry("res://levels"):
			ids.append(s.id)
	if replay:
		await _check_pacing()
		if real_time and not relaunched:
			# The replay would run in real time (about 25x slower): run again with
			# --fixed-fps 60 and pass its output and exit code through.
			quit(_relaunch_fixed_fps(args))
			return
	if png_dir != "":
		var abs_dir := ProjectSettings.globalize_path(png_dir) if png_dir.begins_with("res://") or png_dir.begins_with("user://") else png_dir
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var metrics := load_metrics()
	var phys = Physics.new(metrics)
	var out := {}
	var any_fail := false
	var lines := []
	for arg in ids:
		var path := resolve(arg)
		if path == "" or not FileAccess.file_exists(path):
			print("unknown stage or file: %s" % arg)
			any_fail = true
			continue
		var t0 := Time.get_ticks_msec()
		var m = LevelMap.load_file(path)
		var ck = Checks.new(m, metrics, phys, {"tree": self})
		ck.run_all()
		if replay:
			await _replay_layouts(ck, path)
		else:
			ck._add(1, "replay", "skip", "confirmation replay on the real player.gd not run (add --replay)")
		if png_dir != "":
			var png := png_dir.path_join(ck.id + ".png")
			if Render.render(ck, png):
				print("picture: %s" % png)
			else:
				print("picture FAILED: %s could not be written" % png)
		var ms := Time.get_ticks_msec() - t0
		var summary := summarize(ck)
		summary["ms"] = ms
		out[ck.id] = {"path": path, "summary": summary, "results": _jsonable(ck.results), "report": _jsonable(ck.report)}
		if not quiet:
			print(format_report(ck, path, ms))
		lines.append("%-18s %s" % [ck.id, _summary_line(summary)])
		if summary.fail > 0:
			any_fail = true
	print("\n== level validator summary ==")
	for l in lines:
		print(l)
	if json_path != "":
		var f := FileAccess.open(json_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(out, "\t"))
			f.close()
			print("JSON report: %s" % json_path)
	quit(1 if any_fail else 0)


static func summarize(ck) -> Dictionary:
	var s := {"pass": 0, "fail": 0, "warn": 0, "skip": 0, "executed": ck.executed}
	for r in ck.results:
		s[r.status] += 1
	return s


static func _summary_line(s: Dictionary) -> String:
	return "%s  pass %d  fail %d  warn %d  skip %d  (checks executed %d, %d ms)" % ["FAIL" if s.fail > 0 else "ok  ",
			s.pass, s.fail, s.warn, s.skip, s.executed, s.get("ms", 0)]


static func format_report(ck, path: String, ms: int) -> String:
	var out := ["", "== %s (%s) ==" % [ck.id, path]]
	var names := {0: "lint and sealed roof (E1)", 1: "required route", 2: "keyed reachability", 3: "exclusion", 4: "hiddenness",
			5: "exit / soft-lock", 6: "cross-stage", 7: "arena contract", 8: "metrics lint", 9: "rhythm",
			10: "budget", 11: "beauty (warnings)", 12: "shortcuts", 13: "exams", 14: "beams"}
	for n in range(0, 15):
		var rs: Array = ck.results.filter(func(r): return r.check == n)
		if rs.is_empty():
			continue
		out.append("  %d %s" % [n, names[n]])
		for r in rs:
			out.append("    [%s] %s" % [r.status.to_upper(), r.msg])
	out.append("  -> " + _summary_line(summarize(ck).merged({"ms": ms})))
	return "\n".join(out)


## Converts Vector2i etc. into JSON-friendly values.
static func _jsonable(v):
	match typeof(v):
		TYPE_VECTOR2I, TYPE_VECTOR2:
			return [v.x, v.y]
		TYPE_RECT2I:
			return [v.position.x, v.position.y, v.size.x, v.size.y]
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = _jsonable(v[k])
			return d
		TYPE_ARRAY:
			var a := []
			for x in v:
				a.append(_jsonable(x))
			return a
		TYPE_OBJECT:
			return str(v)
	return v


## Physics ticks are fixed 1/60 s either way, but without --fixed-fps the headless loop
## paces them in real time (Engine.time_scale would change the physics step, so it is not
## an option): same result, about 25x slower. Timed before any check runs, so no backlog
## of catch-up frames hides it.
var real_time := false


## Runs this tool again with --fixed-fps 60 (same arguments, the project path made
## absolute because Godot changed into it) and prints what it printed. Returns its exit code.
func _relaunch_fixed_fps(user_args: PackedStringArray) -> int:
	# Godot keeps only the arguments it did not consume (not --headless or --path).
	var eargs := ["--fixed-fps", "60"]
	if DisplayServer.get_name() == "headless":
		eargs.append("--headless")
	var cl := OS.get_cmdline_args()
	var i := 0
	while i < cl.size():
		var a: String = cl[i]
		if a == "--path" and i + 1 < cl.size():
			eargs.append_array(["--path", ProjectSettings.globalize_path("res://")])
			i += 2
			continue
		if a.begins_with("--path="):
			eargs.append("--path=" + ProjectSettings.globalize_path("res://"))
		elif a == "--fixed-fps" and i + 1 < cl.size():
			i += 2
			continue
		elif a != "--":
			eargs.append(a)
		i += 1
	if not eargs.has("--path") and not eargs.any(func(x): return str(x).begins_with("--path=")):
		eargs.append_array(["--path", ProjectSettings.globalize_path("res://")])
	eargs.append("--")
	eargs.append_array(user_args)
	eargs.append("--relaunched")
	print("note: --replay without --fixed-fps 60 would run in real time (about 25x slower); running again with --fixed-fps 60 (output follows when it ends)")
	var output := []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray(eargs), output, true)
	for o in output:
		printraw(o)
	return code


func _check_pacing() -> void:
	for i in 3:
		await process_frame
	var t0 := Time.get_ticks_msec()
	for i in 30:
		await physics_frame
	real_time = Time.get_ticks_msec() - t0 > 300
	if real_time:
		print("note: --replay without --fixed-fps 60: physics runs in real time (same result, about 25x slower). Put --fixed-fps 60 before --path for a fast replay.")


func _replay_layouts(ck, path: String) -> void:
	# The engine builds every glyph the validator knows (a 'j' hopper as a walker, and
	# the replay removes enemies anyway), so every map is replayed.
	var findings := {}   # disproved BASIC_MIN edge -> [layout ch, ...]
	for name in ck.required:
		var info: Dictionary = ck.required[name]
		var met: Dictionary = {} if name == "BEFORE" else ck.met_after()
		var pl = ck.state_planner(met)
		var goals: Array = pl.marks.get("B", pl.marks.get("G", []))
		var st: Vector2i = ck.start
		for ch in ["ix", "sable", "echo"]:
			var r: Dictionary = await replay_with_replans(ck, path, name, met, ch, info, goals, st)
			var tight: Array = r.log.filter(func(l): return l.contains("needed variant"))
			var steps: int = r.route.size()
			var replans: Array = r.replans
			var rp_txt := ("; re-planned around: " + "; ".join(replans)) if not replans.is_empty() else ""
			for e in replans:
				if not findings.has(e):
					findings[e] = []
				findings[e].append("%s %s" % [name, ch.to_upper()])
			var rep_req: Dictionary = ck.report.get("required", {}).get(name, {})
			if not rep_req.has("replayed_checkpoints"):
				rep_req["replayed_checkpoints"] = {}
			rep_req.replayed_checkpoints[ch] = r.get("checkpoints", [])
			if r.ok:
				var cp_txt := "; checkpoints touched %s" % str(r.get("checkpoints", [])) if not ck.state_planner(met).marks.get("C", []).is_empty() else ""
				ck._add(1, "replay", "pass", "%s %s: the real player.gd reaches the %s along the %s route (%d steps, %d retried%s)%s%s" % [name, ch.to_upper(), Replay.fired_name(r.fired), "re-planned" if not replans.is_empty() else "planned", steps, tight.size(), (": " + "; ".join(tight.slice(0, 4))) if not tight.is_empty() else "", rp_txt, cp_txt])
				# The model's "checkpoints passed" (check 1) must be touched by the real body.
				# Both directions (review round 4): a checkpoint the model counts that the body
				# missed, and one the body touched that the model does not count (checks 1 and 9
				# then call it flown over or off the route: read this line before moving it).
				if replans.is_empty():
					var missed: Array = rep_req.get("checkpoints", []).filter(func(c): return not r.get("checkpoints", []).has(c))
					if not missed.is_empty():
						ck._add(1, "replay checkpoints", "warn", "%s %s: check 1 counts %s as passed, but the real body did not touch %s on the replay" % [name, ch.to_upper(), str(rep_req.get("checkpoints", [])), str(missed)])
					var extra: Array = r.get("checkpoints", []).filter(func(c): return not rep_req.get("checkpoints", []).has(c))
					if not extra.is_empty():
						ck._add(1, "replay checkpoints", "warn", "%s %s: the real body touched %s on the replay, which check 1 does not count as passed (%s): the model's arc is coarser than the body's; check 9's fly-over / gap lines for it are on the stingy side" % [name, ch.to_upper(), str(extra), str(rep_req.get("checkpoints", []))])
				if not replans.is_empty():
					# The route the real body took (the report keeps both).
					var rep: Dictionary = ck.report.get("required", {}).get(name, {})
					if not rep.has("replayed_route"):
						rep["replayed_route"] = {}
					rep.replayed_route[ch] = ck._steps_json(r.route)
			else:
				ck._add(1, "replay", "fail", "%s %s: replay stopped at step %d/%d: %s%s" % [name, ch.to_upper(), r.step, steps, "; ".join(r.log.slice(r.log.size() - 1)), rp_txt])
		# Checkpoints check 9 counted from a hop (route_cp_events "hopped"): what the bodies did.
		var hop: Array = ck.report.get("rhythm", {}).get(name, {}).get("hopped_checkpoints", [])
		var rcp: Dictionary = ck.report.get("required", {}).get(name, {}).get("replayed_checkpoints", {})
		for c in hop:
			var who: Array = ["ix", "sable", "echo"].filter(func(x): return rcp.get(x, []).has(c))
			var hst := "pass" if who.size() == 3 else ("fail" if who.is_empty() else "warn")
			var how := "IX, SABLE and ECHO all touch it" if who.size() == 3 else ("no real body touches it: it is no rest on this road, and the checkpoint gaps above count it wrongly" if who.is_empty() else "touched by %s only" % str(who.map(func(x): return x.to_upper())))
			ck._add(9, "route passes its checkpoints", hst, "%sthe hop over checkpoint %s on the replay: %s" % [(name + ": ") if ck.required.size() > 1 else "", c, how])
	for e in findings:
		ck._add(1, "BASIC_MIN model finding", "warn", "the planner's BASIC_MIN admits %s, which the replay could not do on the real player.gd with any of its input variants (%s): a model gap or a controller limit; the replay took another route (kept in the JSON report), checks 8-9 read the planned ones" % [e, ", ".join(findings[e])])
	ck.executed += 1


## One character along the BASIC_MIN route; when a step fails on the real player.gd the
## planner is asked again without that edge (up to 3 times) before the replay fails, so a
## tight edge the model allowed is told apart from a map that cannot be crossed.
func replay_with_replans(ck, path: String, lname: String, met: Dictionary, ch: String, info: Dictionary, goals: Array, st: Vector2i) -> Dictionary:
	const Config = preload("res://tools/levels/config.gd")
	var route: Array = info.route
	var bans := {}
	var replans := []
	var r := {}
	for attempt in 4:
		var rp = Replay.new()
		rp.setup(self, path, ck.id, met, [ch], "neutral", Vector2(st.x * 16 + 8, (st.y + 1) * 16), ck.state_planner(met))
		r = await rp.run(route, goals)
		rp.teardown()
		await physics_frame
		if r.ok or attempt == 3:
			break
		var i: int = r.step
		if i <= 0 or i >= route.size() or not route[i].has("node") or not route[i - 1].has("node"):
			break
		var key := "%d>%d" % [route[i - 1].node, route[i].node]
		if bans.has(key):
			break
		bans[key] = true
		var e: Dictionary = route[i]
		var what := "%s %s->%s" % [e.kind, ck._pt(e.get("from")), ck._pt(e.get("to"))]
		var res: Dictionary = ck.solve(Config.min_with([]), met, [st], {"persist_open": false, "ban": bans.duplicate()})
		var cells: Array = ck._goal_cells(res.planner, res.planner.lay)
		var tn: int = res.planner.node_touching(res, cells, true)
		if tn < 0:
			tn = res.planner.node_touching(res, cells)
		if tn < 0:
			replans.append("%s (no other BASIC_MIN route)" % what)
			break
		replans.append(what)
		route = res.planner.route(res, tn)
	r["route"] = route
	r["replans"] = replans
	return r
