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


## Cached planner.solve(); `cfg` is a Config, `sopts` the planner options.
func solve(cfg, met: Dictionary, starts: Array, sopts := {}) -> Dictionary:
	var pr: Dictionary = cfg.profile(metrics)
	var key := "%s|%s|%s|%s|%s|%s|%s" % [lkey(met), Planner.sig_of(pr), str(starts), str(sopts.get("persist_open", false)),
			str(sopts.get("forbid", {}).keys().hash()) + "/" + str(sopts.get("removed", {}).keys().hash()) + "/" + str(sopts.get("no_breakers", false)) + "/" + str(sopts.get("adj", false)),
			str(sopts.get("open_groups", [])), str(sopts.get("broken", {}).keys())]
	if _solves.has(key):
		return _solves[key]
	var pl = planner_for(met)
	var res: Dictionary = pl.solve(pr, starts, sopts)
	res["planner"] = pl
	res["profile"] = pr
	_solves[key] = res
	return res


static func cell_txt(c: Vector2i) -> String:
	return "(%d,%d)" % [c.x, c.y]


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
	executed += 1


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


func _route_checkpoints(steps: Array, pl) -> Array:
	var cps: Array = pl.marks.get("C", [])
	var out := []
	for e in steps:
		if e.has("to") and cps.has(e.to) and not out.has(cell_txt(e.to)):
			out.append(cell_txt(e.to))
	return out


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
				_add(2, "keyed reachability", "pass", "@route %s: BASIC_MIN + %s reaches %s" % [r.name, tname, r.target])
			else:
				_add(2, "keyed reachability", "fail", "@route %s: BASIC_MIN + %s does NOT reach %s %s" % [r.name, tname, r.target, cell_txt(cells[0])])
		# Check 3.
		var any := false
		for term in r.keys:
			if term == ["ANY"]:
				any = true
		if any:
			entry.exclusion = {"status": "n/a (keys ANY)"}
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
					witness = _steps_json(res.planner.route(res, tn))
				leaks.append({"config": cfg.label(), "witness": witness, "log": res.log})
				_add(3, "exclusion", "fail", "@route %s: non-key configuration %s reaches %s; witness %s; fixpoint %s" % [r.name, cfg.label(), r.target, _witness_text(witness), str(res.log)])
		if leaks.is_empty():
			_add(3, "exclusion", "pass", "@route %s: none of %d maximal non-key configurations reaches %s" % [r.name, cfgs.size(), r.target])
			entry.exclusion = {"status": "pass", "configs": cfgs.map(func(c): return c.label())}
		else:
			entry.exclusion = {"status": "fail", "leaks": leaks}
		report.routes.append(entry)
	executed += 1


func _touched_any(res: Dictionary, cells: Array) -> bool:
	var pl = res.planner
	for c in cells:
		if pl.inside(c.x, c.y) and res.touch.has(pl.idx(c.x, c.y)):
			return true
	return false


func _witness_text(w: Array) -> String:
	var bits := []
	for s in w:
		if s.kind == "walk":
			continue
		bits.append("%s %s->%s" % [s.kind, s.get("from", ""), s.get("to", "")])
	if bits.size() > 12:
		bits = bits.slice(bits.size() - 12)
	return " | ".join(bits)


# --- check 4: hiddenness ------------------------------------------------------------------------

func check_hidden() -> void:
	report["hidden"] = []
	var pl = planner_for({})
	var lay = pl.lay
	if route_cells.is_empty():
		_add(4, "hiddenness", "skip", "no required route found (check 1), hiddenness not evaluated")
		executed += 1
		return
	var declared := {}
	for r in map.routes:
		if r.ok:
			declared[r.target] = r.hidden if r.hidden != "" else ("covered" if Glyphs.CAPSULE_HALF.has(r.target) else "")
	var targets := []
	for d in Glyphs.CAPSULE_HALF:
		for c in lay.cells_of(d):
			targets.append([d, c, declared.get(d, "covered")])
	for t in declared:
		if not Glyphs.CAPSULE_HALF.has(t):
			for c in target_cells(t, lay):
				targets.append([t, c, declared[t]])
	for c in lay.cells_of("+"):
		_add(4, "hiddenness", "warn", "HP tank '+' at %s has no stable id and no @route (declare hidden=open or a route)" % cell_txt(c))
	var view := _view_set(pl)
	var route_set := {}
	for c in route_cells:
		route_set[c] = true
		route_set[c - Vector2i(0, 1)] = true
	for t in targets:
		var what: String = t[0]
		var c: Vector2i = t[1]
		var mode: String = t[2]
		if mode == "open" or mode == "":
			report.hidden.append({"target": what, "cell": [c.x, c.y], "mode": mode, "status": "n/a"})
			continue
		# Room: air around the target not crossing cover or a taxonomy gate.
		var room := _room(pl, c, mode == "covered")
		var exposed_path := false
		for rc in room:
			if route_set.has(rc):
				exposed_path = true
				break
		var visible := []
		for rc in room:
			if not lay.covered(rc.x, rc.y) and view.has(rc):
				visible.append(rc)
		var ok := not exposed_path and (mode == "teased" or visible.is_empty())
		var why := []
		if exposed_path:
			why.append("a path from the required route reaches it without crossing %s" % ("cover or a gate" if mode == "covered" else "a gate"))
		if mode == "covered" and not visible.is_empty():
			why.append("%d uncovered room cells are in view of the route, e.g. %s" % [visible.size(), cell_txt(visible[0])])
		report.hidden.append({"target": what, "cell": [c.x, c.y], "mode": mode, "status": "pass" if ok else "fail", "why": why})
		if ok:
			_add(4, "hiddenness", "pass", "%s at %s is %s" % [what, cell_txt(c), mode])
		else:
			_add(4, "hiddenness", "fail", "%s at %s is not %s: %s" % [what, cell_txt(c), mode, "; ".join(why)])
	executed += 1


## Cells inside the view rect of any required-route stand state.
func _view_set(pl) -> Dictionary:
	var out := {}
	for s in route_cells:
		for y in range(maxi(0, s.y - VIEW_ROWS), mini(pl.H, s.y + VIEW_ROWS + 1)):
			for x in range(maxi(0, s.x - VIEW_COLS), mini(pl.W, s.x + VIEW_COLS + 1)):
				out[Vector2i(x, y)] = true
	return out


## 4-connected non-solid cells around `c`, stopping at taxonomy gates (cracked walls,
## gates, crumble, @alt cells, 1-tall crawl passages) and, if `stop_cover`, at cover.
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
			var role := Glyphs.role(lay.g(n.x, n.y))
			if role in ["solid", "cracked", "gate", "crumble"]:
				continue
			if lay.alt_cells.has(n):
				continue
			if stop_cover and lay.covered(n.x, n.y):
				continue
			# A 1-tall passage cell (crawl pipe) is a gate.
			var up_s: bool = not pl.inside(n.x, n.y - 1) or Glyphs.role(lay.g(n.x, n.y - 1)) in ["solid", "cracked", "gate"]
			var dn_s: bool = not pl.inside(n.x, n.y + 1) or Glyphs.role(lay.g(n.x, n.y + 1)) in ["solid", "cracked", "gate"]
			if up_s and dn_s:
				continue
			todo.append(n)
	return out


# --- check 5: exits and soft-locks ------------------------------------------------------------

## One configuration with every character's abilities at once: reaches a superset of
## what any real party reaches (used to find cells to examine; failures are then
## attributed to the real parties that reach them).
func _union_config(met: Dictionary, persist: bool):
	return Config.make(["ix", "sable", "echo"], Config.ARMORS, true, met, persist)


func _party_max_configs(met: Dictionary, persist: bool) -> Array:
	var out := []
	for p in [["ix", "sable"], ["ix", "echo"], ["sable", "echo"]]:
		out.append(Config.make(p, Config.ARMORS, true, met, persist))
	return out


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
	for met in layouts:
		var pl = planner_for(met)
		var st := _start_cell(pl)
		var persist_states := [false]
		if not pl.persist_groups.is_empty():
			persist_states.append(true)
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
			var cfgs := [Config.min_with([]), _union_config(met, persist)]
			var min_exit := {}
			var fwd := {}
			var bad := {}
			for cfg in cfgs:
				var res := solve(cfg, met, [st], {"persist_open": persist})
				# Exits keep the cracks this configuration broke but break nothing new (a
				# death re-seals them), never crawl, and work for each character alone (a
				# partner can be downed inside). BASIC_MIN is within every character, so a
				# cell BASIC_MIN can leave is safe for all; the rest are searched forward.
				var bkeys: Array = res.broken.keys()
				bkeys.sort()
				var bk := str(bkeys)
				if not min_exit.has(bk):
					min_exit[bk] = _exit_set(pl, met, persist, "min", res.broken, safe)
				var can: Dictionary = min_exit[bk]
				var chars: Array = cfg.party if cfg.base == "max" else ["min"]
				if cfg.base == "max":
					chars = ["ix", "sable", "echo"]
				for s in pl.reached_stands(res):
					if s[1] != 0:
						continue
					var nid: int = pl.nid_stand(0, pl.idx(s[0].x, s[0].y))
					checked += 1
					if can.has(nid):
						continue
					var sid: int = pl.seg_of[0][pl.idx(s[0].x, s[0].y)] if pl.seg_of[0].size() > 0 else -1
					for ch in chars:
						var fk := "%s|%s|%s" % [ch, bk, str(s[0]) if sid < 0 else "seg%d" % sid]
						if not fwd.has(fk):
							fwd[fk] = _exits_forward(pl, met, persist, ch, res.broken, s[0], safe_nids)
						if not fwd[fk]:
							if not bad.has(s[0]):
								bad[s[0]] = []
							var who := "%s alone" % ch.to_upper() if ch != "min" else "BASIC_MIN"
							if not bad[s[0]].has(who):
								bad[s[0]].append(who)
			var cells: Array = bad.keys()
			cells.sort()
			# Name the real parties that reach each failing cell.
			if not cells.is_empty():
				for pc in _party_max_configs(met, persist):
					var pres := solve(pc, met, [st], {"persist_open": persist})
					for cc in cells:
						if pres.dist.has(pl.nid_stand(0, pl.idx(cc.x, cc.y))):
							bad[cc].append("reached by " + pc.label())
			# A route declared exit=lethal may be left by dying: its room is exempt.
			var lethal_ok := {}
			for r in map.routes:
				if r.ok and r.exit == "lethal":
					for tc in target_cells(r.target, pl.lay):
						for rc in _room(pl, tc, false):
							lethal_ok[rc] = r.name
			for c in cells:
				if lethal_ok.has(c):
					_add(5, "exit and soft-lock", "warn", "stand cell %s is left only by dying, allowed by @route %s exit=lethal" % [cell_txt(c), lethal_ok[c]])
					continue
				found += 1
				if found <= 12:
					_add(5, "exit and soft-lock", "fail", "%s%s: stand cell %s has no exit without dying (no new breaker, no crawl, one character) for %s" % ["AFTER" if not met.is_empty() else "BEFORE", " persist open" if persist else "", cell_txt(c), "; ".join(bad[c])])
				report.softlock.append({"layout": lkey(met), "persist": persist, "cell": [c.x, c.y], "by": bad[c]})
	if found == 0:
		_add(5, "exit and soft-lock", "pass", "all %d reached stand states can walk, jump or climb back to a checkpoint, the required route or a trigger" % checked)
	elif found > 12:
		_add(5, "exit and soft-lock", "fail", "%d more soft-locked cells (see the JSON report)" % (found - 12))
	executed += 1


## Stand nodes from which BASIC_MIN reaches a safe cell (all-start graph, searched back).
func _exit_set(pl, met: Dictionary, persist: bool, ch: String, broken_set: Dictionary, safe: Dictionary) -> Dictionary:
	var pr: Dictionary = Config.min_with([]).profile(metrics)
	pl.broken = broken_set.duplicate()
	pl.build_grid()
	pl.build_segments()
	var all_starts := []
	for y in pl.H:
		for x in pl.W:
			if pl.stand(0, x, y):
				all_starts.append(Vector2i(x, y))
	var res: Dictionary = pl.solve(pr, all_starts, {"persist_open": persist, "no_breakers": true, "broken": broken_set, "adj": true})
	return _backward(pl, res.adj, safe)


## Can `ch` alone (no new breaks, no crawl) get from `from` to a safe node?
func _exits_forward(pl, met: Dictionary, persist: bool, ch: String, broken_set: Dictionary, from: Vector2i, safe_nids: Dictionary) -> bool:
	var cfg = Config.min_with([]) if ch == "min" else Config.make([ch], Config.ARMORS if ch == "ix" else [], false, met, persist)
	var pr: Dictionary = cfg.profile(metrics)
	pr.crawl = false
	var res: Dictionary = pl.solve(pr, [from], {"persist_open": persist, "no_breakers": true, "broken": broken_set, "stop": safe_nids})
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

func check_arenas() -> void:
	var pl = planner_for({})
	var lay = pl.lay
	var any := false
	report["arenas"] = {}
	for kind in ["main", "hidden"]:
		var mk := "K" if kind == "main" else "Y"
		var trig := "B" if kind == "main" else "b"
		var door := "D" if kind == "main" else "d"
		var ks: Array = lay.cells_of(mk)
		if ks.is_empty():
			continue
		any = true
		if ks.size() > 1:
			_add(7, "arena contract", "fail", "%d %s markers (one per kind; a later one overwrites the earlier)" % [ks.size(), mk])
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
		var w := x1 - x0 + 1
		var h := y1 - y0 + 1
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
		for x in range(x0, x1 + 1):
			for dy in range(1, 4):
				if not _solid(lay, x, y0 - dy):
					probs.append("row %d above the arena not solid at column %d (3 solid rows wanted)" % [y0 - dy, x])
					break
				if not _solid(lay, x, y1 + dy):
					probs.append("row %d below the arena not solid at column %d (3 solid rows wanted)" % [y1 + dy, x])
					break
		for y in range(y0, y1 + 1):
			for dx in range(1, 3):
				if not _solid(lay, x1 + dx, y):
					probs.append("column %d beyond the arena not solid at row %d (2 solid columns wanted)" % [x1 + dx, y])
					break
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
