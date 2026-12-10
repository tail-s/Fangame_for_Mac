extends RefCounted
## The checks of BIBLE 4.4 for one stage file. Each check appends results
## {check: int, name, status: "pass"|"fail"|"warn"|"skip", msg, data} and the JSON
## report sections of 4.5. `executed` counts every check function that ran to its end
## (tests/level_validator_test.gd compares it with its guard).

const LevelMap = preload("res://tools/levels/level_map.gd")
const Planner = preload("res://tools/levels/planner.gd")
const Physics = preload("res://tools/levels/physics.gd")
const Config = preload("res://tools/levels/config.gd")
const Glyphs = preload("res://tools/levels/glyphs.gd")
## The engine's level builder (check 0 runs its lint).
const EngineLevel = preload("res://scripts/level/level.gd")

const T := 16
const VIEW_COLS := 14
const VIEW_ROWS := 10

var map
var metrics := {}
var phys
var id := ""
var results: Array = []
var report := {}
var executed := 0
var opts := {}
var arena_ref := {}
var _planners := {}
var _state_planners := {}
var _solves := {}
## Filled by check 1: {layout key: {res, route, planner}} and the route stand cells.
var required := {}
var route_cells: Array = []
var route_steps: Array = []
var start := Vector2i(-1, -1)


func _init(level_map, met: Dictionary, physics, options := {}) -> void:
	map = level_map
	metrics = met
	phys = physics
	opts = options
	id = map.meta.get("id", map.path.get_file().get_basename())
	if FileAccess.file_exists("res://tools/levels/arena_reference.json"):
		arena_ref = JSON.parse_string(FileAccess.get_file_as_string("res://tools/levels/arena_reference.json"))


func _add(check: int, name: String, status: String, msg: String, data := {}) -> void:
	results.append({"check": check, "name": name, "status": status, "msg": msg, "data": data})


func failed() -> bool:
	for r in results:
		if r.status == "fail":
			return true
	return false


# --- layouts, planners, cached solves ---------------------------------------------------------

func all_flags() -> Array:
	return map.alt_requirements()


func met_after() -> Dictionary:
	var m := {}
	for r in all_flags():
		m[r] = true
	return m


func lkey(met: Dictionary) -> String:
	var ks := []
	for k in met:
		if met[k]:
			ks.append(k)
	ks.sort()
	return ",".join(ks)


func planner_for(met: Dictionary):
	var k := lkey(met)
	if not _planners.has(k):
		_planners[k] = Planner.new(map.layout(met), metrics, phys)
	return _planners[k]


## A planner of layout `met` in a fixed state: the BASIC_MIN state check 1 ended with in
## that layout (no ghosts, no breaks; the switch gates and respawn-0 crumbles its route
## opened). The shared planner_for() grid holds whatever the last solve left, so every
## check that reads the grid directly (8-11, 14, shortcut start cells) and the replay
## read it from here instead.
func state_planner(met: Dictionary):
	var k := lkey(met)
	if not _state_planners.has(k):
		var name := "AFTER" if not met.is_empty() else "BEFORE"
		var st := {}
		if required.has(name):
			st = required[name].res.get("final_state", {})
		var pl = Planner.new(planner_for(met).lay, metrics, phys)
		pl.apply_state(st)
		_state_planners[k] = pl
	return _state_planners[k]


## Cached planner.solve(); `cfg` is a Config, `sopts` the planner options.
func solve(cfg, met: Dictionary, starts: Array, sopts := {}) -> Dictionary:
	var pr: Dictionary = cfg.profile(metrics)
	var key := "%s|%s|%s|%s" % [lkey(met), Planner.sig_of(pr), str(starts).hash(), _opts_key(sopts)]
	if _solves.has(key):
		return _solves[key]
	var pl = planner_for(met)
	var res: Dictionary = pl.solve(pr, starts, sopts)
	res["planner"] = pl
	res["profile"] = pr
	_solves[key] = res
	return res


static func _opts_key(o: Dictionary) -> String:
	var ks := o.keys()
	ks.sort()
	var out := []
	for k in ks:
		var v = o[k]
		if typeof(v) == TYPE_CALLABLE:
			continue   # keyed by its "penalty_tag" option instead
		if typeof(v) == TYPE_DICTIONARY or typeof(v) == TYPE_ARRAY:
			out.append("%s=%d" % [k, str(v).hash()])
		else:
			out.append("%s=%s" % [k, str(v)])
	return ",".join(out)


static func cell_txt(c: Vector2i) -> String:
	return "(%d,%d)" % [c.x, c.y]


## A cell given as Vector2i or [x, y], in the report's one format "(x,y)".
static func _pt(v) -> String:
	if v is Vector2i:
		return cell_txt(v)
	if v is Array and v.size() == 2:
		return "(%d,%d)" % [int(v[0]), int(v[1])]
	return "?"


## Cells a body must overlap to count as "at" a target.
func target_cells(target: String, lay) -> Array:
	var out := []
	if target == "goal":
		for c in lay.cells_of("G"):
			out.append(c)
			out.append(c - Vector2i(0, 1))
	elif target == "b" or target == "B":
		for c in lay.cells_of(target):
			for dy in 4:
				out.append(c - Vector2i(0, dy))
	elif target.begins_with("switch:"):
		var grp := target.substr(7)
		for y in lay.height:
			for x in lay.width:
				if lay.g(x, y) == "s" and lay.p(x, y).get("group", "a") == grp:
					out.append(Vector2i(x, y))
	elif target.length() == 1 and Glyphs.CAPSULE_HALF.has(target):
		out = lay.cells_of(target)
	elif target.length() == 1 and map.defs.has(target):
		for c in lay.defglyph:
			if lay.defglyph[c] == target:
				out.append(c)
	else:
		# A tank id given by its `id=` value.
		for g in map.defs:
			if map.defs[g].params.get("id", "") == target:
				for c in lay.defglyph:
					if lay.defglyph[c] == g:
						out.append(c)
	return out


func _start_cell(pl) -> Vector2i:
	var ps: Array = pl.marks.get("P", [])
	return ps[0] if not ps.is_empty() else Vector2i(-1, -1)


func _goal_cells(pl, lay) -> Array:
	var cells := target_cells("B", lay)
	if cells.is_empty():
		cells = target_cells("goal", lay)
	return cells


# --- check 0 / E1: lint -----------------------------------------------------------------------

func check_lint() -> void:
	var errs: Array = map.errors()
	var warns: Array = map.lint.filter(func(l): return l.severity == "warning")
	report["lint"] = {"errors": errs, "warnings": warns}
	if errs.is_empty():
		_add(0, "lint", "pass", "no lint errors (%d warnings)" % warns.size())
	else:
		var lines := []
		for e in errs.slice(0, 8):
			lines.append("line %d: %s" % [e.line, e.msg])
		_add(0, "lint", "fail", "%d lint errors: %s" % [errs.size(), "; ".join(lines)], {"errors": errs})
	for w in warns:
		_add(0, "lint", "warn", ("line %d: " % w.line if w.line > 0 else "") + w.msg)
	if map.format < 2:
		_add(0, "format", "warn", "format 1 (legacy) map: its syntax problems are warnings, the engine keeps the walkable strip above row 0 (see the roof check) and scan-order laser phases; a redesigned map starts with '; @format 2'")
	_engine_lint()
	executed += 1


## The engine's own lint (scripts/level/map_format.gd, what tools/level_lint.gd prints) on
## the BEFORE and AFTER layouts: the validator never passes a map the engine rejects
## (device phases, spikes and ceiling turrets against their solid, mover sweeps, switch
## groups, `@def` values, the `@sky_floor` seam, ...).
func _engine_lint() -> void:
	if map.source.is_empty():
		_add(0, "engine lint", "skip", "no map text to hand to the engine")
		return
	var layouts := [Callable()]
	if not all_flags().is_empty():
		layouts.append(func(_req: String) -> bool: return true)
	var seen := {}
	var errs := []
	var warns := []
	for cond in layouts:
		var lv = EngineLevel.new()
		lv.stage_id = str(map.meta.get("id", ""))
		lv.condition = cond
		lv.report_errors = false
		lv.load_from_text(map.source)
		for p in lv.lint():
			if seen.has(p.text):
				continue
			seen[p.text] = true
			(errs if p.error else warns).append(p.text)
		lv.free()
	report.lint["engine"] = {"errors": errs, "warnings": warns}
	if not errs.is_empty():
		_add(0, "engine lint", "fail", "the engine's lint (map_format.gd) finds %d errors: %s" % [errs.size(), "; ".join(errs.slice(0, 6))], {"errors": errs})
	elif not warns.is_empty():
		_add(0, "engine lint", "warn", "the engine's lint (map_format.gd) finds %d warnings: %s" % [warns.size(), "; ".join(warns.slice(0, 6))])
	else:
		_add(0, "engine lint", "pass", "the engine's lint (map_format.gd) finds nothing")


# --- check 1: required route --------------------------------------------------------------------

func check_required() -> void:
	var layouts := [{}]
	if not all_flags().is_empty():
		layouts.append(met_after())
	var min_cfg = Config.min_with([])
	var corridors := []
	report["required"] = {}
	for met in layouts:
		var name := "AFTER" if not met.is_empty() else "BEFORE"
		var pl = planner_for(met)
		start = _start_cell(pl)
		if start.x < 0:
			_add(1, "required route", "fail", "%s: no spawn P" % name)
			continue
		var goal: Array = _goal_cells(pl, pl.lay)
		if goal.is_empty():
			_add(1, "required route", "fail", "%s: no boss trigger B and no goal G" % name)
			continue
		var res := solve(min_cfg, met, [start], {"persist_open": false})
		var tn: int = res.planner.node_touching(res, goal, true)
		if tn < 0:
			tn = res.planner.node_touching(res, goal)
		if tn < 0:
			_add(1, "required route", "fail", "%s: P %s cannot reach %s with BASIC_MIN (every persist group closed); reached %d nodes" % [name, cell_txt(start), "the boss trigger" if not target_cells("B", pl.lay).is_empty() else "the goal", res.dist.size()], {"reach": res.dist.size()})
			report.required[name] = {"reached": false}
			continue
		var steps: Array = res.planner.route(res, tn)
		var length := _path_length(steps)
		required[name] = {"res": res, "route": steps, "planner": res.planner, "target": tn}
		var cps := _route_checkpoints(steps, pl)
		report.required[name] = {"reached": true, "length": length, "steps": steps.size(),
				"checkpoints": cps, "route": _steps_json(steps)}
		_add(1, "required route", "pass", "%s: BASIC_MIN reaches %s from P %s, path length %d, %d steps, checkpoints passed %s" % [name, "B" if not target_cells("B", pl.lay).is_empty() else "G", cell_txt(start), length, steps.size(), str(cps)])
		corridors.append(_corridor(steps))
		if name == "BEFORE":
			route_steps = steps
			route_cells = _route_stand_cells(steps)
	# Same collision along both found corridors in both layouts.
	if layouts.size() == 2 and required.size() == 2:
		var a = planner_for(layouts[0])
		var b = planner_for(layouts[1])
		var diffs := []
		for cor in corridors:
			for c in cor:
				var ca := _collision_class(a.lay, c)
				var cb := _collision_class(b.lay, c)
				if ca != cb:
					diffs.append("%s %s>%s" % [cell_txt(c), ca, cb])
		if diffs.is_empty():
			_add(1, "required corridor", "pass", "the required corridor has the same collision BEFORE and AFTER")
		else:
			_add(1, "required corridor", "fail", "required corridor collision differs between layouts: %s" % ", ".join(diffs.slice(0, 10)))
	# The grid states of the lints follow what this check found.
	_state_planners.clear()
	executed += 1


func _steps_json(steps: Array) -> Array:
	var out := []
	for e in steps:
		var item := {"kind": e.kind}
		if e.has("from"):
			item["from"] = [e.from.x, e.from.y]
		if e.has("to"):
			item["to"] = [e.to.x, e.to.y]
		out.append(item)
	return out


## Columns + rows along the route (section 2 "path length").
func _path_length(steps: Array) -> int:
	var n := 0
	for e in steps:
		if e.has("from") and e.has("to"):
			n += absi(e.to.x - e.from.x) + absi(e.to.y - e.from.y)
	return n


func _route_stand_cells(steps: Array) -> Array:
	var out := []
	for e in steps:
		if e.get("node_kind", "stand") == "stand" and e.has("to") and e.get("mode", 0) == 0:
			out.append(e.to)
	return out


## Checkpoints a route certainly passes, in order (cell texts; see route_cp_events).
func _route_checkpoints(steps: Array, pl) -> Array:
	return route_cp_events(steps, pl).passed.map(func(ev): return cell_txt(ev[0]))


## Body slots (feet cells) whose body overlaps checkpoint c's 16 x 40 area (checkpoint.gd,
## standing on the C cell's floor): column c.x, feet rows c.y - 2 .. c.y (a body with its
## feet higher misses the area's top; a neighbouring column's 12 px body misses its 16 px).
static func cp_slots(c: Vector2i) -> Array:
	return [c, c - Vector2i(0, 1), c - Vector2i(0, 2)]


## Where a route meets each checkpoint (the 16 x 40 area standing on the C cell's floor),
## judged from the planner's steps, never from a rectangle:
##   "passed" [[cell, step index]]: a step starts or ends in one of its body slots (walk
##     steps are cell by cell, so a walk across it always does), or a step crosses its column
##     with an arc that cannot clear the area: the highest the feet get on that step (its
##     take-off cell's feet minus the step's apex A, an upper bound on the height) stays
##     below the area's top;
##   "hopped" [[cell, step index]] (also in "passed"): the step takes off and lands at the
##     checkpoint's floor row or lower, crosses the column, and its arc could clear the area
##     or touch it (a hop in the checkpoint's own corridor; the
##     planned arc touches it, a player who jumps higher on purpose skips it): counted as a
##     rest, reported as a WARN, and the replay says whether the real bodies touched it;
##   "jumped" [[cell, step index]]: the step crosses the column (open air above the C cell,
##     up to the first solid, 24 rows) and every point of its arc there is above the area
##     (its lower end, take-off or landing feet, is at or above the area's top), or the arc
##     could clear it and the step comes from (or goes to) a floor above the checkpoint's:
##     the route flies over it (stingy), it is no rest.
## A checkpoint in none of these lies on another road.
func route_cp_events(steps: Array, pl) -> Dictionary:
	var cps: Array = pl.marks.get("C", [])
	var passed := []
	var jumped := []
	var hopped := []
	var done := {}
	for i in steps.size():
		var e: Dictionary = steps[i]
		if not e.has("to"):
			continue
		for c in cps:
			if done.has(c):
				continue
			var sl := cp_slots(c)
			if sl.has(e.to) or (e.has("from") and sl.has(e.from)):
				done[c] = true
				passed.append([c, i])
	for c in cps:
		if done.has(c):
			continue
		var top: int = c.y
		while top - 1 >= 0 and top - 1 > c.y - 24 and pl.inside(c.x, top - 1) and pl.blk[pl.idx(c.x, top - 1)] == 0:
			top -= 1
		var area_top: int = (c.y + 1) * 16 - 40
		for i in steps.size():
			var e: Dictionary = steps[i]
			if not (e.has("from") and e.has("to")):
				continue
			if c.x < mini(e.from.x, e.to.x) or c.x > maxi(e.from.x, e.to.x):
				continue
			var apex := float(e.get("apex", 0))
			var hi := mini(e.from.y, e.to.y) - 2 - int(ceil(apex / T))
			var lo := maxi(e.from.y, e.to.y)
			if not (hi <= c.y and lo >= top):
				continue
			# Feet (px, y down). A floor jump takes off with its feet on the from cell's floor;
			# any other launch (kick, lift, drop) somewhere in the from cell: its top.
			var base_feet: int = (e.from.y + 1) * 16 if String(e.kind).begins_with("jump") else e.from.y * 16
			var highest := float(base_feet) - apex
			var lowest: int = maxi((e.from.y + 1) * 16, (e.to.y + 1) * 16)
			if lowest <= area_top:
				jumped.append([c, i])
			elif highest > float(area_top):
				passed.append([c, i])
			elif mini(e.from.y, e.to.y) >= c.y:
				passed.append([c, i])
				hopped.append([c, i])
			else:
				# Ambiguous from above (a jump down from a higher floor across the column): the
				# body may pass anywhere over the area; stingy, no rest (the replay line says
				# if the real bodies touched it).
				jumped.append([c, i])
			break
	passed.sort_custom(func(a, b): return a[1] < b[1])
	return {"passed": passed, "jumped": jumped, "hopped": hopped}


## Cells a route moves through: every step's box from its take-off to its landing, body
## height plus the floor row.
func _corridor(steps: Array) -> Array:
	var seen := {}
	for e in steps:
		if not (e.has("from") and e.has("to")):
			continue
		var x0 := mini(e.from.x, e.to.x)
		var x1 := maxi(e.from.x, e.to.x)
		var y0 := mini(e.from.y, e.to.y) - 2
		var y1 := maxi(e.from.y, e.to.y) + 1
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				seen[Vector2i(x, y)] = true
	return seen.keys()


func _collision_class(lay, c: Vector2i) -> String:
	var g: String = lay.g(c.x, c.y)
	if g == "":
		return "out"
	var role := Glyphs.role(g)
	match role:
		"solid", "cracked", "gate":
			return "solid"
		"crumble", "oneway", "holo", "mover":
			return role
		"lethal":
			return "lethal"
		"zone":
			return Glyphs.kind(g)
	return "air"


# --- check 2 / 3: keyed reachability and exclusion ---------------------------------------------

func _term_met(term: Array) -> Dictionary:
	var met := {}
	for a in term:
		if a.begins_with("FLAG:"):
			met[a.substr(5)] = true
	return met


func check_routes() -> void:
	report["routes"] = []
	var missing := _missing_routes()
	var declared: Array = map.routes.filter(func(r): return r.ok)
	if declared.is_empty():
		if missing == 0:
			_add(2, "keyed reachability", "skip", "no @route and no capsule or HP tank with an id")
			_add(3, "exclusion", "skip", "no @route")
		else:
			_add(3, "exclusion", "skip", "no @route declared (see the check 2 failures)")
	for r in map.routes:
		if not r.ok:
			continue
		var entry := {"name": r.name, "target": r.target, "keys": r.keys_text, "type": r.type,
				"hidden": r.hidden, "exit": r.exit, "reach": {}, "exclusion": {}}
		# Check 2.
		for term in r.keys:
			var met := _term_met(term)
			var pl = planner_for(met)
			var cells := target_cells(r.target, pl.lay)
			var tname := "+".join(term)
			if cells.is_empty():
				_add(2, "keyed reachability", "fail", "@route %s: target %s is not in the map (layout %s)" % [r.name, r.target, lkey(met)])
				entry.reach[tname] = false
				continue
			var st := _start_cell(pl)
			var res := solve(Config.min_with(term), met, [st], {"persist_open": false})
			var tn: int = res.planner.node_touching(res, cells)
			var ok := tn >= 0 or _touched_any(res, cells)
			entry.reach[tname] = ok
			if ok:
				var way := ""
				if not entry.has("exit_path"):
					entry["exit_path"] = _exit_path(pl, met, res, cells)
					way = "; way back: " + entry.exit_path
				_add(2, "keyed reachability", "pass", "@route %s: BASIC_MIN + %s reaches %s%s" % [r.name, tname, r.target, way])
			else:
				_add(2, "keyed reachability", "fail", "@route %s: BASIC_MIN + %s does NOT reach %s %s" % [r.name, tname, r.target, cell_txt(cells[0])])
		# Check 3.
		var any := false
		for term in r.keys:
			if term == ["ANY"]:
				any = true
		if any:
			entry.exclusion = {"status": "n/a (keys ANY)"}
			_add(3, "exclusion", "skip", "@route %s: keys ANY (knowledge only), nothing to exclude" % r.name)
			report.routes.append(entry)
			continue
		var banned := ""
		if Glyphs.CAPSULE_HALF.has(r.target):
			banned = Config.HALF_ARMOR[Glyphs.CAPSULE_HALF[r.target]]
		var cfgs: Array = Config.maximal_non_keys(r.keys, all_flags(), banned)
		var leaks := []
		for cfg in cfgs:
			var met := {}
			for f in cfg.flags:
				if cfg.flags[f]:
					met[f] = true
			var pl = planner_for(met)
			var cells := target_cells(r.target, pl.lay)
			if cells.is_empty():
				continue
			var st := _start_cell(pl)
			var res := solve(cfg, met, [st], {"persist_open": true})
			var tn: int = res.planner.node_touching(res, cells)
			if tn >= 0 or _touched_any(res, cells):
				var witness := []
				if tn >= 0:
					witness = _steps_json(res.planner.first_route(res, tn))
				leaks.append({"config": cfg.label(), "witness": witness, "log": res.log})
				var opened: String = ("; opened first: " + "; ".join(res.log)) if not res.log.is_empty() else ""
				_add(3, "exclusion", "fail", "@route %s: non-key configuration %s reaches %s; witness %s%s" % [r.name, cfg.label(), r.target, _witness_text(witness), opened])
		if leaks.is_empty():
			_add(3, "exclusion", "pass", "@route %s: none of %d maximal non-key configurations reaches %s" % [r.name, cfgs.size(), r.target])
			entry.exclusion = {"status": "pass", "configs": cfgs.map(func(c): return c.label())}
		else:
			entry.exclusion = {"status": "fail", "leaks": leaks}
		report.routes.append(entry)
	executed += 1


## Every capsule digit and every HP tank with a stable id needs a @route (its keys and
## its exclusion are tested only through one): check 2 fails each one that has none.
func _missing_routes() -> int:
	var targets := {}
	for r in map.routes:
		if r.ok:
			targets[r.target] = true
	var lays := [planner_for({}).lay]
	if not all_flags().is_empty():
		lays.append(planner_for(met_after()).lay)
	var said := {}
	for lay in lays:
		for d in Glyphs.CAPSULE_HALF:
			for c in lay.cells_of(d):
				if not targets.has(d) and not said.has(d):
					said[d] = true
					_add(2, "keyed reachability", "fail", "capsule %s at %s has no @route: its keys and its exclusion are never tested (declare `; @route <name> %s keys=... type=...`)" % [d, cell_txt(c), d])
		for c in lay.cells_of("+"):
			if not lay.defglyph.has(c):
				continue
			var gl: String = lay.defglyph[c]
			var tid := str(lay.p(c.x, c.y).get("id", ""))
			if tid == "" or targets.has(tid) or targets.has(gl) or said.has(tid):
				continue
			said[tid] = true
			_add(2, "keyed reachability", "fail", "HP tank %s at %s has no @route (declare one with target %s, hidden=open if it is in plain sight)" % [tid, cell_txt(c), tid])
	return said.size()


## The way back from a route's target (BIBLE 4.5 "exit path"): plain IX movement from
## the stand cell nearest the target to a checkpoint, the required route or a trigger,
## with what the key holder had opened. "" when the target has no stand cell nearby.
func _exit_path(pl, met: Dictionary, res: Dictionary, cells: Array) -> String:
	var sn: int = pl.node_touching(res, cells, true)
	if sn < 0:
		return "no stand cell at the target (reached in the air)"
	var from: Vector2i = pl.node_cell(sn).cell
	var safe_nids := {}
	for c in route_cells + pl.marks.get("C", []) + _goal_cells(pl, pl.lay):
		if pl.inside(c.x, c.y):
			safe_nids[pl.nid_stand(0, pl.idx(c.x, c.y))] = true
	if safe_nids.has(sn):
		return "%s is on the required route" % cell_txt(from)
	var state := _state_at(res, sn)
	var xres := solve(_exit_config(met, false), met, [from], {"persist_open": false, "no_breakers": true, "state": state, "stop": safe_nids})
	var stop: int = xres.get("stopped", -1)
	if stop < 0:
		for nid in safe_nids:
			if xres.dist.has(nid):
				stop = nid
				break
	if stop < 0:
		return "none: plain IX movement from %s reaches no checkpoint, route cell or trigger" % cell_txt(from)
	var w := _witness_text(_steps_json(pl.route(xres, stop)))
	return "from %s to %s: %s" % [cell_txt(from), cell_txt(pl.node_cell(stop).cell), w if w != "" else "walk"]


func _touched_any(res: Dictionary, cells: Array) -> bool:
	var pl = res.planner
	for c in cells:
		if pl.inside(c.x, c.y) and res.touch.has(pl.idx(c.x, c.y)):
			return true
	return false


func _witness_text(w: Array) -> String:
	var bits := []
	for s in w:
		if s.kind == "walk" or s.kind == "start":
			continue
		bits.append("%s %s->%s" % [s.kind, _pt(s.get("from")), _pt(s.get("to"))])
	if bits.is_empty():
		# A pure walk: say where it goes.
		var walks: Array = w.filter(func(s): return s.kind == "walk")
		if not walks.is_empty():
			return "walk %s->%s" % [_pt(walks[0].get("from")), _pt(walks[walks.size() - 1].get("to"))]
	if bits.size() > 12:
		bits = bits.slice(bits.size() - 12)
	return " | ".join(bits)


# --- check 4: hiddenness ------------------------------------------------------------------------

## "Every path from a required-route cell to the target crosses a gate of the taxonomy
## (or, for covered, a cover cell)" is a movement question: the plain movement of every
## character (BASIC_MAX speeds and tables, lips 1-4, kicks; no ability, so no keyed gate
## opens), with the knowledge entrances closed (fake 'f' walls solid, no crumble dropped
## through, no switch touched), from every required-route cell. Covered also forbids
## cover cells. Reaching the target that way means a path without a gate.
func _ungated_reach(pl, met: Dictionary, rcells: Array, forbid_cover: bool) -> Dictionary:
	var forbid := {}
	if forbid_cover:
		for y in pl.H:
			for x in pl.W:
				if pl.lay.covered(x, y):
					forbid[pl.idx(x, y)] = true
	var starts := []
	for c in rcells:
		if pl.inside(c.x, c.y):
			starts.append(c)
	return solve(Config.plain_of(["ix", "sable", "echo"], met, false), met, starts, {"persist_open": false,
			"no_switches": true, "no_breakers": true, "no_crumble_drops": true, "no_crumble_through": true,
			"fake_solid": true, "forbid": forbid})


## The layouts check 1 found a route in, in order (BEFORE, AFTER).
func _found_layouts() -> Array:
	var out := []
	for name in ["BEFORE", "AFTER"]:
		if required.has(name):
			out.append(name)
	return out


## Declared hiddenness per target (capsules default to covered).
func _declared_hidden() -> Dictionary:
	var declared := {}
	for r in map.routes:
		if r.ok:
			declared[r.target] = r.hidden if r.hidden != "" else ("covered" if Glyphs.CAPSULE_HALF.has(r.target) else "")
	return declared


## BIBLE 4.4.4 on every layout check 1 found a route in: capsules are covered or teased
## (open is for HP tanks only, declared explicitly); every capsule and id= tank has a route.
func check_hidden() -> void:
	report["hidden"] = []
	var names := _found_layouts()
	if names.is_empty():
		_add(4, "hiddenness", "skip", "no required route found (check 1), hiddenness not evaluated")
		executed += 1
		return
	var declared := _declared_hidden()
	for lname in names:
		var met: Dictionary = met_after() if lname == "AFTER" else {}
		var pfx: String = (lname + ": ") if names.size() > 1 else ""
		var pl = planner_for(met)
		var lay = pl.lay
		var rcells := _route_stand_cells(required[lname].route)
		var targets := []   # [name, [cells], mode]
		for d in Glyphs.CAPSULE_HALF:
			for c in lay.cells_of(d):
				targets.append([d, [c], declared.get(d, "covered")])
		for t in declared:
			if not Glyphs.CAPSULE_HALF.has(t):
				var cells := target_cells(t, lay)
				if not cells.is_empty():
					targets.append([t, cells, declared[t]])
		for c in lay.cells_of("+"):
			if not lay.defglyph.has(c):
				_add(4, "hiddenness", "warn", pfx + "HP tank '+' at %s has no stable id and no @route (declare hidden=open or a route)" % cell_txt(c))
		if targets.is_empty():
			_add(4, "hiddenness", "skip", pfx + "no capsule, HP tank or declared target to hide")
			continue
		var view := _view_set(pl, rcells)
		for t in targets:
			var what: String = t[0]
			var tcells: Array = t[1]
			var c: Vector2i = tcells[0]
			var mode: String = t[2]
			if mode == "open" and Glyphs.CAPSULE_HALF.has(what):
				report.hidden.append({"layout": lname, "target": what, "cell": [c.x, c.y], "mode": mode, "status": "fail",
						"why": ["hidden=open is for HP tanks only"]})
				_add(4, "hiddenness", "fail", pfx + "capsule %s at %s is declared hidden=open: a capsule is covered or teased (BIBLE 4.4.4); only HP tanks may be open" % [what, cell_txt(c)])
				continue
			if mode == "open" or mode == "":
				report.hidden.append({"layout": lname, "target": what, "cell": [c.x, c.y], "mode": mode, "status": "n/a"})
				if mode == "open":
					_add(4, "hiddenness", "pass", pfx + "%s at %s is declared open (an HP tank in sight, reached by skill)" % [what, cell_txt(c)])
				continue
			var why := []
			# Path part.
			var res := _ungated_reach(pl, met, rcells, mode == "covered")
			var tn: int = pl.node_touching(res, tcells)
			if tn >= 0 or _touched_any(res, tcells):
				var w := _witness_text(_steps_json(pl.first_route(res, tn))) if tn >= 0 else ""
				why.append("plain movement reaches it from the required route without crossing %s%s" % ["cover or a gate" if mode == "covered" else "a gate", (" (path: %s)" % w) if w != "" else ""])
			# The room: air around the target through cover, up to solids, gates, cracks,
			# crumble, fake walls and crawl cells (cover is no wall: a half-covered chamber
			# shows its bare half).
			var room := _room(pl, c, false)
			if mode == "covered":
				var visible := []
				for rc in room:
					if not lay.covered(rc.x, rc.y) and view.has(rc):
						visible.append(rc)
				if not visible.is_empty():
					var shown: Vector2i = c if visible.has(c) else visible[0]
					if shown == c:
						why.append("it is uncovered and in view of route cell %s" % cell_txt(_seer(c, rcells)))
					else:
						why.append("its room is uncovered and in view of the route (%s, seen from route cell %s)" % [_cells_text(visible, 3), cell_txt(_seer(shown, rcells))])
			else:
				# Teased: the approach passage itself is covered (fake walls and crawl pipes at
				# the room's edge).
				var bare := []
				for rc in room:
					for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
						var q: Vector2i = rc + d
						if not pl.inside(q.x, q.y) or bare.has(q) or room.has(q):
							continue
						if (Glyphs.kind(lay.g(q.x, q.y)) == "fake" or _crawl_cell(pl, q)) and not lay.covered(q.x, q.y):
							bare.append(q)
				if not bare.is_empty():
					why.append("its approach passage is not covered at %s" % _cells_text(bare, 4))
			var ok := why.is_empty()
			report.hidden.append({"layout": lname, "target": what, "cell": [c.x, c.y], "mode": mode, "status": "pass" if ok else "fail", "why": why})
			if ok:
				_add(4, "hiddenness", "pass", pfx + "%s at %s is %s" % [what, cell_txt(c), mode])
			else:
				_add(4, "hiddenness", "fail", pfx + "%s at %s is not %s: %s" % [what, cell_txt(c), mode, "; ".join(why)])
	executed += 1


## A required-route stand cell whose view rect holds `c`.
func _seer(c: Vector2i, rcells: Array) -> Vector2i:
	for s in rcells:
		if absi(s.x - c.x) <= VIEW_COLS and absi(s.y - c.y) <= VIEW_ROWS:
			return s
	return Vector2i(-1, -1)


## A 1-tall passage cell (crawl pipe): air with solid directly above and below.
func _crawl_cell(pl, n: Vector2i) -> bool:
	var lay = pl.lay
	if Glyphs.role(lay.g(n.x, n.y)) in ["solid", "cracked", "gate", "crumble"]:
		return false
	var up_s: bool = not pl.inside(n.x, n.y - 1) or Glyphs.role(lay.g(n.x, n.y - 1)) in ["solid", "cracked", "gate"]
	var dn_s: bool = not pl.inside(n.x, n.y + 1) or Glyphs.role(lay.g(n.x, n.y + 1)) in ["solid", "cracked", "gate"]
	return up_s and dn_s


## Cells inside the view rect of any required-route stand state.
func _view_set(pl, rcells: Array) -> Dictionary:
	var out := {}
	for s in rcells:
		for y in range(maxi(0, s.y - VIEW_ROWS), mini(pl.H, s.y + VIEW_ROWS + 1)):
			for x in range(maxi(0, s.x - VIEW_COLS), mini(pl.W, s.x + VIEW_COLS + 1)):
				out[Vector2i(x, y)] = true
	return out


## 4-connected non-solid cells around `c`, stopping at taxonomy gates (cracked walls,
## gates, crumble, @alt cells, fake 'f' walls, 1-tall crawl passages) and, if
## `stop_cover`, at cover.
func _room(pl, c: Vector2i, stop_cover: bool) -> Array:
	var lay = pl.lay
	var seen := {c: true}
	var todo := [c]
	var out := []
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		out.append(p)
		if out.size() > 4000:
			break
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = p + d
			if seen.has(n) or not pl.inside(n.x, n.y):
				continue
			seen[n] = true
			var gl: String = lay.g(n.x, n.y)
			var role := Glyphs.role(gl)
			if role in ["solid", "cracked", "gate", "crumble"] or Glyphs.kind(gl) == "fake":
				continue
			if lay.alt_cells.has(n):
				continue
			if stop_cover and lay.covered(n.x, n.y):
				continue
			if _crawl_cell(pl, n):
				continue
			todo.append(n)
	return out


# --- check 5: exits and soft-locks ------------------------------------------------------------

## One configuration with every character's abilities at once: reaches a superset of
## what any real party reaches (finds the cells to examine; each is then confirmed with
## the real parties that reach it).
func _union_config(met: Dictionary, persist: bool):
	return Config.make(["ix", "sable", "echo"], Config.ARMORS, true, met, persist)


func _party_max_configs(met: Dictionary, persist: bool) -> Array:
	var out := []
	for p in [["ix", "sable"], ["ix", "echo"], ["sable", "echo"]]:
		out.append(Config.make(p, Config.ARMORS, true, met, persist))
	return out


## Exits (BIBLE 4.4.5) are walked with the plain movement of IX: every party holds IX or
## ECHO (ECHO's plain movement is IX's, SABLE's is faster), a partner can be downed
## inside, and no exit may need a breaker or the atom that opened the entrance, so no
## ability counts. What the life had opened when the cell was first reached (cracks,
## switch gates, respawn-0 crumbles) stays open; nothing new is broken.
func _exit_config(met: Dictionary, persist: bool):
	return Config.plain_of(["ix"], met, persist)


static func _state_key(state: Dictionary) -> String:
	var bits := []
	for k in ["x", "g", "c"]:
		var ks: Array = state.get(k, {}).keys()
		ks.sort()
		bits.append("%s%s" % [k, str(ks)])
	return "".join(bits)


func check_softlock() -> void:
	report["softlock"] = []
	if route_cells.is_empty():
		_add(5, "exit and soft-lock", "skip", "no required route, soft-locks not evaluated")
		executed += 1
		return
	var layouts := [{}]
	if not all_flags().is_empty():
		layouts.append(met_after())
	var found := 0
	var checked := 0
	var lines := 0
	for met in layouts:
		var pl = planner_for(met)
		var st := _start_cell(pl)
		var persist_states := [false]
		if not pl.persist_groups.is_empty():
			persist_states.append(true)
		var lname := ("AFTER" if not met.is_empty() else "BEFORE") if layouts.size() > 1 else "BEFORE"
		for persist in persist_states:
			# Safe nodes: checkpoints, the required route, the boss / goal triggers.
			var safe := {}
			for c in route_cells:
				safe[c] = true
			for c in pl.marks.get("C", []):
				safe[c] = true
			for c in _goal_cells(pl, pl.lay) + target_cells("b", pl.lay):
				safe[c] = true
			var safe_nids := {}
			for c in safe:
				if pl.inside(c.x, c.y):
					safe_nids[pl.nid_stand(0, pl.idx(c.x, c.y))] = true
			var cache := {"min": {}, "fwd": {}}
			# 1. Candidates: cells the union reaches that the plain IX cannot leave with what
			# the union had opened when it first got there.
			var ures := solve(_union_config(met, persist), met, [st], {"persist_open": persist})
			var cand := []
			for s in pl.reached_stands(ures):
				if s[1] != 0:
					continue
				checked += 1
				var nid: int = pl.nid_stand(0, pl.idx(s[0].x, s[0].y))
				if not _can_exit(pl, met, persist, ures, nid, s[0], safe, safe_nids, cache):
					cand.append(s[0])
			if cand.is_empty():
				continue
			# 2. Real parties (each with its own fixpoint state at the cell) confirm and name.
			var stuck := {}   # cell -> [party labels]
			var witness := {}
			var want := {}
			for c in cand:
				want[pl.nid_stand(0, pl.idx(c.x, c.y))] = true
			for pc in _party_max_configs(met, persist):
				# Searched only until every candidate is reached (or the search ends).
				var pres := solve(pc, met, [st], {"persist_open": persist, "stop_all": want})
				for c in cand:
					var nid: int = pl.nid_stand(0, pl.idx(c.x, c.y))
					if not pres.dist.has(nid):
						continue
					if _can_exit(pl, met, persist, pres, nid, c, safe, safe_nids, cache):
						continue
					if not stuck.has(c):
						stuck[c] = []
						witness[c] = _witness_text(_steps_json(pl.first_route(pres, nid)))
					stuck[c].append(pc.label())
			# A route declared exit=lethal may be left by dying: its room is exempt.
			var lethal_ok := {}
			for r in map.routes:
				if r.ok and r.exit == "lethal":
					for tc in target_cells(r.target, pl.lay):
						for rc in _room(pl, tc, false):
							lethal_ok[rc] = r.name
			var waived := []
			var cells := []
			for c in stuck:
				if lethal_ok.has(c):
					waived.append(c)
				else:
					cells.append(c)
			if not waived.is_empty():
				_add(5, "exit and soft-lock", "warn", "%s%s: %s left only by dying, allowed by @route %s exit=lethal" % [lname, " persist open" if persist else "", _cells_text(waived), lethal_ok[waived[0]]])
			for region in _regions(cells):
				found += region.size()
				var first: Vector2i = region[0]
				var who: Array = stuck[first]
				report.softlock.append({"layout": lkey(met), "persist": persist, "cells": region.map(func(c): return [c.x, c.y]),
						"entered_by": who, "entry": witness[first]})
				lines += 1
				if lines <= 12:
					_add(5, "exit and soft-lock", "fail", "%s%s: soft-lock at %s. stuck: plain IX / ECHO movement finds no exit to a checkpoint, the route or a trigger (no new break, no crawl, no ability); enters: %s; entry path: %s" % [lname, " persist open" if persist else "", _cells_text(region), ", ".join(who), witness[first]])
	if found == 0:
		_add(5, "exit and soft-lock", "pass", "all %d reached stand states can walk, jump or climb back to a checkpoint, the required route or a trigger" % checked)
	elif lines > 12:
		_add(5, "exit and soft-lock", "fail", "%d more soft-lock regions (see the JSON report)" % (lines - 12))
	executed += 1


## Does the plain IX get from stand node `nid` (reached in `res`) to a safe node, with
## what `res` had opened when it first reached that node?
func _can_exit(pl, met: Dictionary, persist: bool, res: Dictionary, nid: int, cell: Vector2i, safe: Dictionary, safe_nids: Dictionary, cache: Dictionary) -> bool:
	var state := _state_at(res, nid)
	var skey := _state_key(state)
	if not cache.min.has(skey):
		cache.min[skey] = _exit_set(pl, persist, state, safe)
	var ms: Dictionary = cache.min[skey]
	if ms.set.has(nid):
		return true
	# Cells of one walkable run (on that state's grid) share the forward answer.
	var sid: int = ms.seg[pl.idx(cell.x, cell.y)]
	var fk := "%s|%s" % [skey, str(cell) if sid < 0 else "seg%d" % sid]
	if not cache.fwd.has(fk):
		cache.fwd[fk] = _exits_forward(pl, met, persist, state, cell, safe_nids)
	return cache.fwd[fk]


## What the life had opened when `res` first reached `nid`: cracks and switch gates as at
## the start of that fixpoint iteration; respawn-0 crumbles as at its end (the path that
## reached the cell may have dropped through one, and it stays open).
static func _state_at(res: Dictionary, nid: int) -> Dictionary:
	var it: int = res.first_iter.get(nid, 0)
	var n: int = res.iter_state.size()
	var st: Dictionary = res.iter_state[mini(it, n - 1)].duplicate()
	st["c"] = res.iter_state[it + 1].c if it + 1 < n else res.final_state.c
	return st


## Stand nodes from which BASIC_MIN reaches a safe cell with the life's state as it is
## (no switch, break or crumble drop): an all-start graph searched backward. BASIC_MIN
## is within every character, so these are safe for all; the rest are searched forward.
func _exit_set(pl, persist: bool, state: Dictionary, safe: Dictionary) -> Dictionary:
	var pr: Dictionary = Config.min_with([]).profile(metrics)
	var res: Dictionary = pl.solve(pr, [], {"persist_open": persist, "no_breakers": true, "no_switches": true,
			"no_crumble_drops": true, "state": state, "adj": true, "all_starts": true, "max_iter": 1})
	return {"set": _backward(pl, res.adj, safe), "seg": pl.seg_of[0].duplicate()}


## Can the plain IX (no ability, no new breaks) get from `from` to a safe node? Switches
## it touches on the way open their gates (switches inside the region).
func _exits_forward(pl, met: Dictionary, persist: bool, state: Dictionary, from: Vector2i, safe_nids: Dictionary) -> bool:
	var pr: Dictionary = _exit_config(met, persist).profile(metrics)
	var res: Dictionary = pl.solve(pr, [from], {"persist_open": persist, "no_breakers": true, "state": state, "stop": safe_nids})
	if res.has("stopped"):
		return true
	for nid in safe_nids:
		if res.dist.has(nid):
			return true
	return false


## Nodes from which a safe stand cell is reachable (reverse search over `adj`).
func _backward(pl, adj: Dictionary, safe: Dictionary) -> Dictionary:
	var rev := {}
	for a in adj:
		for b in adj[a]:
			if not rev.has(b):
				rev[b] = []
			rev[b].append(a)
	var out := {}
	var todo := []
	for c in safe:
		if pl.inside(c.x, c.y):
			for mode in [0, 1]:
				var nid: int = pl.nid_stand(mode, pl.idx(c.x, c.y))
				out[nid] = true
				todo.append(nid)
	while not todo.is_empty():
		var n: int = todo.pop_back()
		for p in rev.get(n, []):
			if not out.has(p):
				out[p] = true
				todo.append(p)
	return out


## Cells grouped into 8-connected regions (each sorted, regions in reading order).
static func _regions(cells: Array) -> Array:
	var left := {}
	for c in cells:
		left[c] = true
	var out := []
	var order := cells.duplicate()
	order.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c in order:
		if not left.has(c):
			continue
		var reg := []
		var todo := [c]
		left.erase(c)
		while not todo.is_empty():
			var p: Vector2i = todo.pop_back()
			reg.append(p)
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					var q: Vector2i = p + Vector2i(dx, dy)
					if left.has(q):
						left.erase(q)
						todo.append(q)
		reg.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
		out.append(reg)
	return out


## "(14-19,19), (20,18)": cells as horizontal runs in the one coordinate format.
static func _cells_text(cells: Array, limit := 8) -> String:
	var by_row := {}
	for c in cells:
		if not by_row.has(c.y):
			by_row[c.y] = []
		by_row[c.y].append(c.x)
	var out := []
	var rows := by_row.keys()
	rows.sort()
	for y in rows:
		var xs: Array = by_row[y]
		xs.sort()
		var a: int = xs[0]
		var b: int = xs[0]
		for i in range(1, xs.size() + 1):
			if i < xs.size() and xs[i] == b + 1:
				b = xs[i]
				continue
			out.append("(%d,%d)" % [a, y] if a == b else "(%d-%d,%d)" % [a, b, y])
			if i < xs.size():
				a = xs[i]
				b = xs[i]
	if out.size() > limit:
		return ", ".join(out.slice(0, limit)) + " and %d more" % (out.size() - limit)
	return ", ".join(out)


# --- check 6: cross-stage ----------------------------------------------------------------------

func rewards(lay) -> Array:
	var out := []
	for d in Glyphs.CAPSULE_HALF:
		for c in lay.cells_of(d):
			out.append(Glyphs.CAPSULE_HALF[d])
	for c in lay.cells_of("+"):
		if lay.defglyph.has(c):
			out.append(str(lay.p(c.x, c.y).get("id", "%s_hp_%d_%d" % [id, c.x, c.y])))
		else:
			out.append("%s_hp_%d_%d" % [id, c.x, c.y])
	out.sort()
	return out


func check_cross_stage() -> void:
	if map.alts.is_empty():
		_add(6, "cross-stage", "skip", "no @alt lines")
		executed += 1
		return
	var before = planner_for({}).lay
	var after = planner_for(met_after()).lay
	var rb := rewards(before)
	var ra := rewards(after)
	var lost := []
	for r in rb:
		if not ra.has(r):
			lost.append(r)
	report["cross_stage"] = {"before": rb, "after": ra}
	if lost.is_empty():
		_add(6, "cross-stage", "pass", "rewards BEFORE %s are all in AFTER %s" % [str(rb), str(ra)])
	else:
		_add(6, "cross-stage", "fail", "rewards only in the BEFORE layout: %s" % str(lost))
	var digit_alt := []
	for a in map.alts:
		for g in [a.before, a.after]:
			if Glyphs.CAPSULE_HALF.has(g):
				digit_alt.append("@alt %s -> %s (line %d)" % [a.glyph, g, a.line])
	if digit_alt.is_empty():
		_add(6, "cross-stage", "pass", "capsule digits are literal in the grid (no @alt produces one)")
	else:
		_add(6, "cross-stage", "fail", "capsules produced by @alt (the gallery hint cannot see them): %s" % ", ".join(digit_alt))
	executed += 1


# --- check 7: arena contract ----------------------------------------------------------------------

## The interior rectangle of the K (main) / Y (hidden) arena, flooded from the marker
## along its row and column to the first solid, gate or door cell ({} when absent).
func arena_rect(lay, kind: String) -> Dictionary:
	var mk := "K" if kind == "main" else "Y"
	var door := "D" if kind == "main" else "d"
	var ks: Array = lay.cells_of(mk)
	if ks.is_empty():
		return {}
	var k: Vector2i = ks[0]
	var blocked := func(x: int, y: int) -> bool:
		var g: String = lay.g(x, y)
		return g == "" or Glyphs.role(g) in ["solid", "gate"] or g == door or g == "D" or g == "d"
	var x0 := k.x
	while not blocked.call(x0 - 1, k.y):
		x0 -= 1
	var x1 := k.x
	while not blocked.call(x1 + 1, k.y):
		x1 += 1
	var y0 := k.y
	while not blocked.call(k.x, y0 - 1):
		y0 -= 1
	var y1 := k.y
	while not blocked.call(k.x, y1 + 1):
		y1 += 1
	return {"marker": k, "count": ks.size(), "rect": Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)}


func check_arenas() -> void:
	var pl = planner_for({})
	var lay = pl.lay
	var any := false
	report["arenas"] = {}
	for kind in ["main", "hidden"]:
		var mk := "K" if kind == "main" else "Y"
		var trig := "B" if kind == "main" else "b"
		var door := "D" if kind == "main" else "d"
		var ar := arena_rect(lay, kind)
		if ar.is_empty():
			continue
		any = true
		if ar.count > 1:
			_add(7, "arena contract", "fail", "%d %s markers (one per kind; a later one overwrites the earlier)" % [ar.count, mk])
		var k: Vector2i = ar.marker
		var rect: Rect2i = ar.rect
		var x0 := rect.position.x
		var y0 := rect.position.y
		var x1 := rect.end.x - 1
		var y1 := rect.end.y - 1
		var w := rect.size.x
		var h := rect.size.y
		var probs := []
		if w != 22 or h != 11:
			probs.append("interior %dx%d (contract 22x11)" % [w, h])
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var g: String = lay.g(x, y)
				if Glyphs.role(g) in ["solid", "cracked", "gate", "crumble"] and not (map.id == "final_eden_core" or _ref_interior_has(kind, x - x0, y - y0, g)):
					probs.append("solid %s inside at %s" % [g, cell_txt(Vector2i(x, y))])
				if g == "-":
					probs.append("one-way platform inside at %s" % cell_txt(Vector2i(x, y)))
				if lay.covered(x, y):
					probs.append("cover inside at %s" % cell_txt(Vector2i(x, y)))
				if lay.back[y * lay.width + x] != 0 and lay.back[y * lay.width + x] != 46:
					probs.append("back prop inside at %s" % cell_txt(Vector2i(x, y)))
		# Shell: cells beyond the map edge count as solid, like the planner (E1 seals the
		# roof; the map's sides and bottom end the world). One line per side.
		var holes := {"above": [], "below": [], "beyond": []}
		for x in range(x0, x1 + 1):
			for dy in range(1, 4):
				if not _shell_solid(lay, x, y0 - dy):
					holes.above.append(Vector2i(x, y0 - dy))
				if not _shell_solid(lay, x, y1 + dy):
					holes.below.append(Vector2i(x, y1 + dy))
		for y in range(y0, y1 + 1):
			for dx in range(1, 3):
				if not _shell_solid(lay, x1 + dx, y):
					holes.beyond.append(Vector2i(x1 + dx, y))
		if not holes.above.is_empty():
			probs.append("3 solid rows above the arena wanted; open at %s" % _cells_text(holes.above, 4))
		if not holes.below.is_empty():
			probs.append("3 solid rows below the arena wanted; open at %s" % _cells_text(holes.below, 4))
		if not holes.beyond.is_empty():
			probs.append("2 solid columns beyond the arena wanted; open at %s" % _cells_text(holes.beyond, 4))
		# Door: one column, 4 tall, at the floor, just left of the interior.
		var doors: Array = lay.cells_of(door)
		var cols := {}
		for d in doors:
			cols[d.x] = true
		if doors.size() != 4 or cols.size() != 1 or not cols.has(x0 - 1):
			probs.append("door: %d '%s' cells in %d columns (one 4-tall column at x %d wanted)" % [doors.size(), door, cols.size(), x0 - 1])
		else:
			var bottom := -1
			for d in doors:
				bottom = maxi(bottom, d.y)
			if bottom != y1:
				probs.append("door bottom at row %d, floor-level row is %d" % [bottom, y1])
		# Trigger: 2-3 tiles inside (cryo: today's 1, ARCA: today's 6 as a full-height column).
		var ref: Dictionary = arena_ref.get("stages", {}).get(map.id, {}).get(kind, {})
		var trigs: Array = lay.cells_of(trig)
		var allowed := [2, 3]
		var full_height := false
		if map.id == "cryo_narwhal" and kind == "main":
			allowed = [1]
		if map.id == "final_eden_core" and kind == "main":
			allowed = [6]
			full_height = true
		var tcols := {}
		for t in trigs:
			tcols[t.x - x0] = (tcols.get(t.x - x0, 0)) + 1
		if trigs.is_empty():
			probs.append("no trigger '%s'" % trig)
		for tc in tcols:
			if not allowed.has(tc):
				probs.append("trigger column %d tiles inside (allowed %s)" % [tc, str(allowed)])
			if full_height and tcols[tc] < h:
				probs.append("ARCA trigger column is %d tall, the waiver B.9 wants the full height %d" % [tcols[tc], h])
		if not ref.is_empty():
			var sp: Array = ref.spawn
			if k.x - x0 != int(sp[0]) or k.y - y0 != int(sp[1]):
				probs.append("%s at arena-local (%d,%d), today (%d,%d)" % [mk, k.x - x0, k.y - y0, int(sp[0]), int(sp[1])])
			if (map.id in ["final_eden_core", "cryo_narwhal"]) and kind == "main":
				var interior := []
				for y in range(y0, y1 + 1):
					var row := ""
					for x in range(x0, x1 + 1):
						var g: String = lay.g(x, y)
						row += "." if g in ["K", "B"] else g
					interior.append(row)
				var today := []
				for row in ref.interior:
					today.append((row as String).replace("K", ".").replace("B", "."))
				if interior != today:
					probs.append("interior differs from today's (ARCA ledges / Narwhal water band must stay identical)")
		report.arenas[kind] = {"rect": [x0, y0, w, h], "problems": probs}
		if probs.is_empty():
			_add(7, "arena contract", "pass", "%s arena %dx%d at %s keeps the contract" % [kind, w, h, cell_txt(Vector2i(x0, y0))])
		else:
			_add(7, "arena contract", "fail", "%s arena at %s: %s" % [kind, cell_txt(Vector2i(x0, y0)), "; ".join(probs.slice(0, 6))], {"problems": probs})
	if not any:
		_add(7, "arena contract", "skip", "no boss arena (K / Y)")
	executed += 1


func _ref_interior_has(kind: String, lx: int, ly: int, g: String) -> bool:
	var ref: Dictionary = arena_ref.get("stages", {}).get(map.id, {}).get(kind, {})
	if ref.is_empty() or ly >= ref.interior.size():
		return false
	var row: String = ref.interior[ly]
	return lx < row.length() and row[lx] == g


static func _solid(lay, x: int, y: int) -> bool:
	var g: String = lay.g(x, y)
	return g != "" and Glyphs.role(g) in ["solid", "cracked", "gate"]


## Arena shell: like _solid, and outside the map counts as solid (the planner's rule).
static func _shell_solid(lay, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= lay.width or y >= lay.height:
		return true
	return _solid(lay, x, y)
