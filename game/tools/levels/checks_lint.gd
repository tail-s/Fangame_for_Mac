extends "res://tools/levels/checks.gd"
## BIBLE 4.4 checks 8-14 (metrics lint, rhythm, budget, beauty warnings, shortcuts,
## exams, beams) and the E1 roof-strip check, on top of checks.gd (1-7).

const Level = preload("res://scripts/level/level.gd")


## Every check, in order; report["timing_ms"] says where the time went.
const ORDER := ["check_lint", "check_required", "check_routes", "check_hidden", "check_softlock",
		"check_cross_stage", "check_arenas", "check_metrics", "check_rhythm", "check_budget", "check_roof",
		"check_beauty", "check_shortcuts", "check_exams", "check_beams"]
## The number of check functions run_all executes (tests guard on it).
const CHECK_COUNT := 15


func run_all() -> void:
	report["timing_ms"] = {}
	for fn in ORDER:
		if opts.get("skip", []).has(fn):
			continue
		var t0 := Time.get_ticks_msec()
		call(fn)
		report.timing_ms[fn] = Time.get_ticks_msec() - t0


func _limits() -> Dictionary:
	return metrics.get("design_limits", {})


## Free rows above a stand cell's floor (the body slot row upward), to the first solid
## or lethal cell.
func _clearance(pl, c: Vector2i) -> int:
	var n := 0
	var y := c.y
	while y >= 0 and pl.inside(c.x, y) and pl.blk[pl.idx(c.x, y)] == 0 and pl.leth[pl.idx(c.x, y)] == 0:
		n += 1
		y -= 1
		if n > 12:
			break
	return n


## Groups cells into "(x0-x1,y)" runs for short messages (the report's one format).
static func _runs_text(cells: Array, limit := 8) -> String:
	return _cells_text(cells, limit)


## The layouts check 1 found a route in: [[name, info, prefix]] ("" prefix with one).
func _route_layouts() -> Array:
	var out := []
	for name in ["BEFORE", "AFTER"]:
		if required.has(name):
			out.append([name, required[name], ""])
	if out.size() > 1:
		for o in out:
			o[2] = o[0] + ": "
	return out


## Arena interiors (check 7 keeps them as the contract says; ARCA's ledges and the
## Narwhal band stay tile for tile, BIBLE B.9 / 7.8): left out of the space rules.
func _arena_cells(lay) -> Dictionary:
	var out := {}
	for kind in ["main", "hidden"]:
		var ar := arena_rect(lay, kind)
		if ar.is_empty():
			continue
		var r: Rect2i = ar.rect
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				out[Vector2i(x, y)] = kind
	return out


# --- check 8: metrics lint ---------------------------------------------------------------------

func check_metrics() -> void:
	if required.is_empty():
		_add(8, "metrics lint", "skip", "no required route, metrics lint not evaluated")
		executed += 1
		return
	for lo in _route_layouts():
		_metrics_layout(lo[0], lo[1], lo[2])
	executed += 1


func _met_of(lname: String) -> Dictionary:
	return met_after() if lname == "AFTER" else {}


# --- the required route under section 2's limits ---------------------------------------------

## One violation costs more than any route on a map: the search finds the route with the
## fewest section-2 breaks first, then the shortest.
const LIMIT_PENALTY := 4096


## What a required-route step breaks of section 2: {gap, step, drop: "" or text, zone}.
## Gaps: columns between take-off and landing with no floor on the rows the jump spans,
## limited by the ceiling over them (counted only where the arc stayed under it).
## Jumps and wall kicks, to a floor or to a wall contact, are all gap crossings: every
## column from take-off to arrival without a floor on the rows spanned counts (a contact's
## own column is over no floor), so a far wall or a kick is no way around the limit.
func _edge_problem(pl, e: Dictionary) -> Dictionary:
	var lim := _limits()
	var out := {"gap": "", "step": "", "drop": "", "zone": false}
	if not (e.has("from") and e.has("to")) or e.kind == "walk" or e.kind == "morph" or e.kind == "start":
		return out
	var to_contact: bool = e.kind.ends_with(">kick")
	var dh: int = e.from.y - e.to.y   # + = up
	var lamp := func(): return _lamp_near(pl.lay, e.to)
	if _zone_at(pl, e.from) != 0 or _zone_at(pl, e.to) != 0:
		# Water and low gravity have their own depth tables (section 2 "mechanic only").
		out.zone = true
		if -dh > int(lim.get("blind_drop", 6)) and not lamp.call():
			out.drop = "%s->%s drop %d tiles" % [cell_txt(e.from), cell_txt(e.to), -dh]
		return out
	if -dh > int(lim.get("blind_drop", 6)) and not lamp.call() and not to_contact:
		out.drop = "%s->%s drop %d tiles" % [cell_txt(e.from), cell_txt(e.to), -dh]
	if not (e.kind.begins_with("jump") or e.kind.begins_with("kick")):
		return out
	if dh > int(lim.get("step_up", 3)) and not e.kind.contains("kick"):
		out.step = "%s->%s step up %d tiles (limit %d)" % [cell_txt(e.from), cell_txt(e.to), dh, int(lim.get("step_up", 3))]
	if absi(e.to.x - e.from.x) + 1 <= int(lim.get("gap_ceiling3", 3)):
		return out
	var gap := 0
	var ceil := 99
	var over := []
	var top_row := mini(e.from.y, e.to.y)
	var bot_row := maxi(e.from.y, e.to.y)
	var feet_top: float = float(e.from.y * T + T) - float(e.get("apex", 0))
	for x in range(mini(e.from.x, e.to.x), maxi(e.from.x, e.to.x) + 1):
		var floored := false
		for y in range(top_row, bot_row + 1):
			if pl.stand(0, x, y):
				floored = true
		if floored:
			continue
		gap += 1
		if not pl.slot_ok(0, x, top_row):
			continue
		var cl := _clearance(pl, Vector2i(x, top_row))
		var ob := top_row - cl   # first blocked row above
		var otop := ob
		while otop - 1 >= 0 and pl.blk[pl.idx(x, otop - 1)] == 1:
			otop -= 1
		if ob >= 0 and feet_top <= float(otop * T) + 0.5:
			over.append(Vector2i(x, ob))
			continue
		ceil = mini(ceil, cl)
	var lim_gap := int(lim.get("gap_same", 7))
	if dh <= -2:
		lim_gap = int(lim.get("gap_drop2", 8))
	if ceil <= 3:
		lim_gap = int(lim.get("gap_ceiling3", 3))
	elif ceil == 4:
		lim_gap = int(lim.get("gap_ceiling4", 4))
	if gap > lim_gap:
		out.gap = "%s->%s gap %d (limit %d, %s)%s" % [cell_txt(e.from), cell_txt(e.to), gap, lim_gap,
				"open air" if ceil == 99 else "ceiling %d rows" % ceil,
				(" (the arc passes over the obstacle at %s)" % _cells_text(over, 2)) if not over.is_empty() else ""]
	return out


## Stand cells under fewer than 4 rows (required corridors), arena interiors left out.
func _low4(pl) -> Dictionary:
	var k := "low4|%d" % pl.get_instance_id()
	if _lint_cache.has(k):
		return _lint_cache[k]
	var lim := _limits()
	var arena := _arena_cells(pl.lay)
	var out := {}
	for y in pl.H:
		for x in pl.W:
			if pl.stand(0, x, y) and not arena.has(Vector2i(x, y)) and _clearance(pl, Vector2i(x, y)) < int(lim.get("required_min_rows", 4)):
				out[pl.idx(x, y)] = true
	_lint_cache[k] = out
	return out


var _lint_cache := {}


## Number of section-2 rules an edge into a stand cell or a wall contact breaks (gap, step
## up, blind drop, landing under fewer than 4 rows).
func _edge_breaks(pl, low4: Dictionary, e: Dictionary) -> int:
	var n := 0
	if not e.kind.ends_with(">kick") and e.has("to") and pl.inside(e.to.x, e.to.y) and low4.has(pl.idx(e.to.x, e.to.y)):
		n += 1
	var pb := _edge_problem(pl, e)
	for k in ["gap", "step", "drop"]:
		if pb[k] != "":
			n += 1
	return n


## The BASIC_MIN route P -> trigger that breaks section 2's limits the fewest times (then
## the shortest): every break left on it is one no route within the limits avoids.
## {reached, route, breaks: [text]}.
func _limited_route(lname: String) -> Dictionary:
	var k := "limited|" + lname
	if _lint_cache.has(k):
		return _lint_cache[k]
	var met := _met_of(lname)
	var spl = state_planner(met)
	var low4 := _low4(spl)
	var pen := func(e: Dictionary) -> int: return LIMIT_PENALTY * _edge_breaks(spl, low4, e)
	var pl = planner_for(met)
	var pr: Dictionary = Config.min_with([]).profile(metrics)
	var res: Dictionary = pl.solve(pr, [_start_cell(pl)], {"persist_open": false, "penalty": pen})
	var goal: Array = _goal_cells(pl, pl.lay)
	var tn: int = pl.node_touching(res, goal, true)
	if tn < 0:
		tn = pl.node_touching(res, goal)
	var out := {"reached": tn >= 0, "route": [], "breaks": 0}
	if tn >= 0:
		out.route = pl.route(res, tn)
		out.breaks = int(res.dist[tn]) / LIMIT_PENALTY
	_lint_cache[k] = out
	return out


func _metrics_layout(lname: String, info: Dictionary, pfx: String) -> void:
	var lim := _limits()
	var pl = state_planner(_met_of(lname))
	var lay = pl.lay
	var res: Dictionary = info.res
	# Section 2's route rules (corridor height, gaps, drops) are read off the BASIC_MIN
	# route that breaks them the fewest times, not off the shortest one (which favours
	# optional long dash jumps): what is left on it no route within the limits avoids.
	var lr := _limited_route(lname)
	var steps: Array = lr.route if lr.reached else info.route
	var rcells := _route_stand_cells(steps)
	report.required[lname]["limited_route"] = {"steps": steps.size(), "length": _path_length(steps), "breaks": lr.breaks,
			"route": _steps_json(steps)}
	var rnote := " (on the BASIC_MIN route that keeps section 2's limits where any route can: %d steps, length %d)" % [steps.size(), _path_length(steps)]
	var arena := _arena_cells(lay)
	var waived := []
	# (a) walked spaces 3+ tall; crawl pipes exactly 1 tall, horizontal, mouths on a floor.
	var low := []
	var seen := {}
	for s in pl.reached_stands(res):
		if s[1] == 0:
			seen[s[0]] = true
	# Every walkable stand cell of the map, not only the reached ones, for the 2-tall rule.
	for y in pl.H:
		for x in pl.W:
			if pl.stand(0, x, y):
				seen[Vector2i(x, y)] = true
	for c in seen:
		if _clearance(pl, c) < int(lim.get("walked_min_rows", 3)):
			if arena.has(c):
				waived.append(c)
			else:
				low.append(c)
	if low.is_empty():
		_add(8, "walked spaces 3+ tall", "pass", pfx + "every walked space is 3 rows tall or more")
	else:
		_add(8, "walked spaces 3+ tall", "fail", pfx + "%d stand cells under a 2-row ceiling (the 48 px sprite shows through the tiles): %s" % [low.size(), _runs_text(low)])
	var pipes := []
	for y in pl.H:
		var x := 0
		while x < pl.W:
			if pl.stand(1, x, y) and not pl.stand(0, x, y):
				var x0 := x
				while x < pl.W and pl.stand(1, x, y) and not pl.stand(0, x, y):
					x += 1
				pipes.append([x0, x - 1, y])
			else:
				x += 1
	for p in pipes:
		var probs := []
		var n: int = p[1] - p[0] + 1
		if n < int(lim.get("crawl_min", 6)) or n > int(lim.get("crawl_max", 16)):
			probs.append("%d long (type F: 6-16)" % n)
		for end in [p[0] - 1, p[1] + 1]:
			if not pl.stand(0, end, p[2]):
				probs.append("mouth at (%d,%d) is not a floor a standing body reaches" % [end, p[2]])
		var msg := pfx + "crawl pipe (%d-%d,%d)" % [p[0], p[1], p[2]]
		if probs.is_empty():
			_add(8, "crawl pipes", "pass", msg + " is 1 tall with floored mouths")
		else:
			_add(8, "crawl pipes", "warn", msg + ": " + "; ".join(probs))
	# (b) required corridors 4+ tall.
	var low4 := []
	for c in rcells:
		if _clearance(pl, c) < int(lim.get("required_min_rows", 4)):
			if arena.has(c):
				if not waived.has(c):
					waived.append(c)
			else:
				low4.append(c)
	if low4.is_empty():
		_add(8, "required corridors 4+ tall", "pass", pfx + "the required route is 4 rows tall everywhere" + rnote)
	else:
		_add(8, "required corridors 4+ tall", "fail", pfx + "%d required-route cells under 4 rows that no route avoids: %s" % [low4.size(), _runs_text(low4)])
	if not waived.is_empty():
		_add(8, "arena interior waiver", "warn", pfx + "%d low cells inside the boss arena are left to check 7, which keeps the interior as today (ARCA ledges / Narwhal band, BIBLE B.9 and 7.8): %s" % [waived.size(), _runs_text(waived)])
	# (c) required gaps, (d) blind drops.
	var gaps := []
	var drops := []
	var zone_steps := 0
	for e in steps:
		if not (e.has("from") and e.has("to")) or e.kind == "walk" or not e.get("node_kind", "") in ["stand", "contact"]:
			continue
		var pb := _edge_problem(pl, e)
		if pb.zone:
			zone_steps += 1
		if pb.gap != "":
			gaps.append(pb.gap)
		if pb.step != "":
			gaps.append(pb.step)
		if pb.drop != "":
			drops.append(pb.drop)
	var znote := (" (%d steps in water / low gravity use their depth tables, not section 2's gaps)" % zone_steps) if zone_steps > 0 else ""
	_add(8, "required gaps", "pass" if gaps.is_empty() else "fail", pfx + ("required gaps within section 2" + znote + rnote if gaps.is_empty() else "no route within section 2 avoids: " + "; ".join(gaps.slice(0, 8))))
	_add(8, "blind drops", "pass" if drops.is_empty() else "fail", pfx + ("no required drop over 6 tiles without a lamp line" if drops.is_empty() else "no route avoids: " + "; ".join(drops.slice(0, 8))))
	# (e) 1-tile holes in walked floors (a 1-wide updraft shaft's mouth is no hole).
	var holes := []
	for y in pl.H:
		for x in range(1, pl.W - 1):
			if pl.stand(0, x - 1, y) and pl.stand(0, x + 1, y) and not pl.stand(0, x, y) and pl.slot_ok(0, x, y) \
					and y + 1 < pl.H and pl.std[pl.idx(x, y + 1)] == 0 and pl.inside(x, y + 2) and pl.std[pl.idx(x - 1, y + 1)] == 1 \
					and pl.zone[pl.idx(x, y + 1)] != 3:
				holes.append(Vector2i(x, y + 1))
	_add(8, "1-tile floor holes", "pass" if holes.is_empty() else "fail", pfx + ("no 1-tile hole in a walked floor" if holes.is_empty() else "1-tile holes swallow every body: %s" % _runs_text(holes)))
	# (f) strike sources near type G take-offs.
	for r in map.routes:
		if r.ok and r.type.contains("G"):
			var near := _g_band_strikes(pl)
			_add(8, "type G strike sources", "pass" if near.is_empty() else "fail", pfx + ("@route %s: no strike source within 12 tiles of a hover-band take-off" % r.name if near.is_empty() else "@route %s: strike sources near the band: %s" % [r.name, ", ".join(near.slice(0, 6))]))
	# (g) trapdoors: crumble over cover, not on the route, not on a walker patrol.
	var route_set := {}
	for c in rcells:
		route_set[c] = true
	for cr in pl.crumbles:
		var rect: Rect2i = cr.rect
		var trap := false
		for x in range(rect.position.x, rect.end.x):
			if lay.covered(x, rect.position.y + 1):
				trap = true
		if not trap:
			continue
		var probs := []
		for x in range(rect.position.x, rect.end.x):
			if route_set.has(Vector2i(x, rect.position.y - 1)):
				probs.append("on the required route")
				break
		for ec in pl.walkers:
			if ec.y == rect.position.y - 1:
				probs.append("on the row of walker %s" % cell_txt(ec))
				break
		_add(8, "trapdoors", "pass" if probs.is_empty() else "fail", pfx + "trapdoor %s %s" % [Planner._rect_text(rect), "is off the route and the walker line" if probs.is_empty() else ", ".join(probs)])
	# (h) exit crumbles not between a route's entrance and its reward.
	_exit_crumbles(lname, pl, pfx)
	# (i) wall-spike strips end 96 px above floors within 1 tile of their wall.
	var spike_bad := []
	for y in pl.H:
		for x in pl.W:
			var g: String = lay.g(x, y)
			if (g == "[" or g == "]") and lay.g(x, y + 1) != g:
				var strip_bottom: int = y * T + T - 2
				var cols := [x, x + (1 if g == "[" else -1)]
				for cx in cols:
					for fy in range(y, pl.H):
						if pl.stand(0, cx, fy):
							var floor_top := fy * T + T
							if floor_top - strip_bottom < int(lim.get("wall_spike_clear_px", 96)):
								spike_bad.append("strip ending at (%d,%d) is %d px above the floor at %s" % [x, y, floor_top - strip_bottom, cell_txt(Vector2i(cx, fy))])
							break
	if not spike_bad.is_empty():
		_add(8, "wall spikes", "fail", pfx + "; ".join(spike_bad.slice(0, 6)))
	# (j) mover sweeps.
	var mover_bad := []
	var sweeps := {}
	for i in pl.movers.size():
		for c in pl.movers[i].sweep:
			sweeps[c] = i
	var patrol := {}
	for c in pl.enemy_cells:
		patrol[c] = true
	for i in pl.movers.size():
		var mv: Dictionary = pl.movers[i]
		var hit := []
		for c in mv.sweep:
			for dy in range(0, 3):
				var q: Vector2i = c - Vector2i(0, dy)
				if not pl.inside(q.x, q.y):
					continue
				var g: String = lay.g(q.x, q.y)
				var own: bool = mv.cells.has(q)
				if not own and Glyphs.role(g) in ["solid", "cracked", "gate", "crumble"]:
					hit.append("solid %s" % cell_txt(q))
				elif dy > 0 and sweeps.get(q, i) != i:
					hit.append("mover %d's sweep %s" % [sweeps[q], cell_txt(q)])
				elif dy > 0 and patrol.has(q):
					hit.append("enemy %s's patrol at %s" % [cell_txt(pl.patrol_of.get(q, q)), cell_txt(q)])
		if not hit.is_empty():
			mover_bad.append("mover %s (%s, amp %s): %s" % [cell_txt(mv.cells[0]), mv.axis, str(mv.amp), ", ".join(hit.slice(0, 3))])
	if pl.movers.size() > 0:
		_add(8, "mover sweeps", "pass" if mover_bad.is_empty() else "fail", pfx + ("%d mover sweeps are clear (2 rows of rider room)" % pl.movers.size() if mover_bad.is_empty() else "; ".join(mover_bad.slice(0, 6))))
	# (k) zones touching another zone.
	var touch := []
	for y in pl.H:
		for x in pl.W:
			var z: int = pl.zone[pl.idx(x, y)]
			if z == 0:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var n: Vector2i = Vector2i(x, y) + d
				if pl.inside(n.x, n.y):
					var z2: int = pl.zone[pl.idx(n.x, n.y)]
					if z2 != 0 and z2 != z:
						touch.append(Vector2i(x, y))
	if not touch.is_empty():
		_add(8, "zones", "warn", pfx + "zones of different kinds touch at %s" % _cells_text(touch, 8))


## BIBLE 4.4.8 (h): a crumble run the key holder's path stands on after it leaves the
## required route (its entrance) and before the reward is an exit crumble in the wrong
## place (a walker needs 0.67 s to clear a 3-run). Not counted: the run the path drops
## through (that is the entrance, e.g. a trapdoor), bridges whose drop is lethal (route
## crumbles over a kill zone), and the reward's own floor. Evaluated once per stage, each
## term in the layout it implies.
func _exit_crumbles(lname: String, pl, pfx: String) -> void:
	if lname != _route_layouts()[0][0]:
		return
	var routes: Array = map.routes.filter(func(r): return r.ok)
	if routes.is_empty():
		return
	for r in routes:
		var found := {}   # run id -> [term, entrance cell]
		var checked := 0
		for term in r.keys:
			var met := _term_met(term)
			var tpl = planner_for(met)
			var cells := target_cells(r.target, tpl.lay)
			if cells.is_empty():
				continue
			var res := solve(Config.min_with(term), met, [_start_cell(tpl)], {"persist_open": false})
			var tn: int = tpl.node_touching(res, cells)
			if tn < 0:
				continue
			checked += 1
			var steps: Array = tpl.route(res, tn)
			var spl = state_planner(met)
			var lname2 := "AFTER" if not met.is_empty() and required.has("AFTER") else "BEFORE"
			var rset := {}
			if required.has(lname2):
				for c in _route_stand_cells(required[lname2].route):
					rset[c] = true
			var ent := 0
			for i in steps.size():
				if steps[i].get("node_kind", "stand") == "stand" and steps[i].has("to") and rset.has(steps[i].to):
					ent = i
			var dropped := {}
			for i in range(ent + 1, steps.size()):
				var e: Dictionary = steps[i]
				if e.kind.begins_with("drop") and e.has("from"):
					var cid: int = _crumble_under(spl, e.from)
					if cid >= 0:
						dropped[cid] = true
			for i in range(ent + 1, steps.size()):
				var e: Dictionary = steps[i]
				var stood := []
				if e.has("from") and (e.kind == "walk" or steps[i - 1].get("node_kind", "stand") == "stand"):
					stood.append(e.from)
				if e.has("to") and e.get("node_kind", "stand") == "stand" and i < steps.size() - 1:
					stood.append(e.to)
				for c in stood:
					var cid: int = _crumble_under(spl, c)
					if cid >= 0 and not dropped.has(cid) and not found.has(cid) and _crumble_is_exit(spl, cid):
						found[cid] = ["+".join(term), steps[ent].get("to", _start_cell(tpl)), Planner._rect_text(spl.crumbles[cid].rect)]
		if checked == 0:
			continue
		if found.is_empty():
			_add(8, "exit crumbles", "pass", pfx + "@route %s: no exit crumble between its entrance and its reward" % r.name)
		else:
			var bits := []
			for cid in found:
				bits.append("%s (path of %s from the entrance %s)" % [found[cid][2], found[cid][0], cell_txt(found[cid][1])])
			_add(8, "exit crumbles", "fail", pfx + "@route %s: exit crumble between its entrance and its reward: %s (exit crumbles sit beyond the reward)" % [r.name, "; ".join(bits)])


## The crumble run under stand cell `c` (its floor), or -1.
static func _crumble_under(pl, c: Vector2i) -> int:
	if not pl.inside(c.x, c.y + 1):
		return -1
	return pl.crumble_of[pl.idx(c.x, c.y + 1)]


## A crumble run whose drop-through lands on a floor somewhere (an exit), not one whose
## every column falls into something lethal or off the map (a bridge).
static func _crumble_is_exit(pl, cid: int) -> bool:
	var r: Rect2i = pl.crumbles[cid].rect
	for x in range(r.position.x, r.end.x):
		var y := r.position.y + 1
		while y < pl.H:
			var i: int = pl.idx(x, y)
			if pl.leth[i] == 1:
				break
			if pl.std[i] == 1:
				return true
			y += 1
	return false


## Zone code (1 water, 2 low gravity, 0 otherwise) at a standing body's centre row.
func _zone_at(pl, c: Vector2i) -> int:
	if not pl.inside(c.x, c.y):
		return 0
	var z: int = pl.zone[pl.idx(c.x, c.y)]
	return z if z == 1 or z == 2 else 0


func _lamp_near(lay, c: Vector2i) -> bool:
	for y in range(maxi(0, c.y - 8), c.y + 1):
		for x in range(c.x - 2, c.x + 3):
			if x >= 0 and x < lay.width and lay.back[y * lay.width + x] == 76:   # 'L'
				return true
	return false


func _g_band_strikes(pl) -> Array:
	var out := []
	var lay = pl.lay
	for y in pl.H:
		for x in pl.W:
			if lay.g(x, y) != "*":
				continue
			# A kill zone under a ceiling of 3-4 rows: a hover band cell; its lips are the
			# stand cells left and right on the band's row.
			var ceil := 0
			var yy: int = y - 1
			while yy >= 0 and pl.blk[pl.idx(x, yy)] == 0:
				ceil += 1
				yy -= 1
			if ceil > 4:
				continue
			for c in pl.enemy_cells + pl.hazard_cells:
				if absi(c.x - x) <= 12 and absi(c.y - y) <= 12:
					out.append("%s near band cell %s" % [cell_txt(c), cell_txt(Vector2i(x, y))])
	return out


# --- check 9: rhythm ------------------------------------------------------------------------------

func check_rhythm() -> void:
	if required.is_empty():
		_add(9, "rhythm", "skip", "no required route")
		executed += 1
		return
	report["rhythm"] = {}
	for lo in _route_layouts():
		_rhythm_layout(lo[0], lo[1], lo[2])
	executed += 1


func _rhythm_layout(lname: String, info: Dictionary, pfx: String) -> void:
	var lim := _limits()
	var met := _met_of(lname)
	var pl = state_planner(met)
	var lay = pl.lay
	var res: Dictionary = info.res
	var gap_max := int(map.meta.get("checkpoint_gap", str(lim.get("checkpoint_gap", 60))))
	var cps: Array = pl.marks.get("C", [])
	# Rests in the order BASIC_MIN reaches them: P, the checkpoints by distance, the trigger.
	var order := []
	var unreached := []
	for c in cps:
		var nid: int = pl.nid_stand(0, pl.idx(c.x, c.y))
		if res.dist.has(nid):
			order.append([int(res.dist[nid]), c])
		else:
			unreached.append(c)
	order.sort_custom(func(x, y): return x[0] < y[0])
	var rests := [["P", _start_cell(pl)]]
	for o in order:
		rests.append([cell_txt(o[1]), o[1]])
	rests.append(["trigger", null])
	if not unreached.is_empty():
		_add(9, "checkpoint gaps", "fail", pfx + "checkpoints BASIC_MIN does not reach from P: %s" % _cells_text(unreached))
	# Checkpoint gaps (section 2): from each rest, the shortest BASIC_MIN path to the
	# nearest rest ahead of it (farther from P; the trigger is ahead of all). Parallel
	# roads with a checkpoint each give each road its own leg.
	var legs := []    # [rest index, leg]
	var gaps := []
	var too_long := []
	var total := 0
	for i in rests.size() - 1:
		var best := {}
		var best_j := -1
		for j in range(i + 1, rests.size()):
			var leg := _leg(lname, res, rests[i][1], rests[j][1], [])
			if leg.reached and (best.is_empty() or leg.length < best.length):
				best = leg
				best_j = j
		var nm := "%s->%s" % [rests[i][0], rests[best_j][0] if best_j >= 0 else "?"]
		if best.is_empty():
			too_long.append("%s: no BASIC_MIN path to any rest ahead" % rests[i][0])
			continue
		legs.append([i, best])
		total += best.length
		gaps.append("%s %d" % [nm, best.length])
		if best.length > gap_max:
			too_long.append("%s %d" % [nm, best.length])
	report.rhythm[lname] = {"route_length": total, "rests": rests.map(func(r): return r[0]), "gaps": gaps}
	_add(9, "checkpoint gaps", "pass" if too_long.is_empty() else "fail", pfx + ("gaps from each rest to the nearest one ahead, shortest BASIC_MIN path (limit %d): %s" % [gap_max, ", ".join(gaps)] if too_long.is_empty() else "gaps over %d: %s (all: %s)" % [gap_max, ", ".join(too_long), ", ".join(gaps)]))
	# Alternative roads (section 2 / 8.2.5 "on every road"): from each rest to a later one
	# while passing none of the checkpoints between them; such a road must be within the
	# gap too, or carry its own checkpoint.
	var bypass := []
	var long_bypass := []
	for i in rests.size():
		for j in range(i + 2, rests.size()):
			var avoid := []
			for k in range(i + 1, j):
				avoid.append(rests[k][1])
			var leg := _leg(lname, res, rests[i][1], rests[j][1], avoid)
			if not leg.reached:
				continue
			var nm := "%s->%s around %s %d" % [rests[i][0], rests[j][0], ", ".join(avoid.map(func(c): return cell_txt(c))), leg.length]
			bypass.append(nm)
			if leg.length > gap_max:
				long_bypass.append(nm)
	report.rhythm[lname]["bypass_roads"] = bypass
	if not long_bypass.is_empty():
		_add(9, "checkpoint on every road", "fail", pfx + "roads that pass no checkpoint for more than %d: %s (each needs its own checkpoint)" % [gap_max, "; ".join(long_bypass.slice(0, 6))])
	elif bypass.is_empty():
		_add(9, "checkpoint on every road", "pass", pfx + ("every BASIC_MIN road from P to the trigger passes every checkpoint" if order.size() > 0 else "no checkpoint to bypass"))
	else:
		_add(9, "checkpoint on every road", "pass", pfx + "roads around checkpoints are within the gap: %s" % "; ".join(bypass.slice(0, 6)))
	# A checkpoint within 8 tiles of each boss door.
	for door in ["D", "d"]:
		var dcells: Array = lay.cells_of(door)
		if dcells.is_empty():
			continue
		var ok := false
		for c in cps:
			for d in dcells:
				if maxi(absi(c.x - d.x), absi(c.y - d.y)) <= int(lim.get("cp_door", 8)):
					ok = true
		_add(9, "checkpoint by the door", "pass" if ok else "fail", pfx + ("a checkpoint within 8 tiles of door '%s' %s" % [door, cell_txt(dcells[0])] if ok else "no checkpoint within 8 tiles of door '%s' %s" % [door, cell_txt(dcells[0])]))
	# Per leg: the safe run after its checkpoint, enemies near its first 12 cells, lethal
	# sequences (a checkpoint is a rest, so sequences are counted inside legs).
	var longest := 0
	for lg in legs:
		var leg: Dictionary = lg[1]
		var from_cp: bool = lg[0] > 0
		var cp_name: String = rests[lg[0]][0]
		var pos := 0
		var lethal_steps := []   # [start length, end length, step]
		var cells_after := []    # [length, cell]
		for e in leg.route:
			if not (e.has("from") and e.has("to")):
				continue
			var len_step: int = absi(e.to.x - e.from.x) + absi(e.to.y - e.from.y)
			if _lethal_step(pl, e):
				lethal_steps.append([pos, pos + len_step, e])
			pos += len_step
			cells_after.append([pos, e.to])
		if from_cp and not lethal_steps.is_empty():
			var ls: Array = lethal_steps[0]
			if ls[0] < int(lim.get("cp_safe_cells", 6)):
				_add(9, "safe run after a checkpoint", "fail", pfx + "checkpoint %s: first lethal beat after %d cells (6 wanted), the step %s %s->%s" % [cp_name, ls[0], ls[2].kind, cell_txt(ls[2].from), cell_txt(ls[2].to)])
		if from_cp:
			var near := {}   # enemy spawn -> nearest route cell it comes within 4 tiles of
			for ca in cells_after:
				if ca[0] > 0 and ca[0] <= 12:
					for ec in pl.enemy_cells:
						if maxi(absi(ec.x - ca[1].x), absi(ec.y - ca[1].y)) <= 4:
							var spawn: Vector2i = pl.patrol_of.get(ec, ec)
							if not near.has(spawn):
								near[spawn] = [ec, ca[1]]
			if not near.is_empty():
				var bits := []
				for spawn in near:
					var pc: Vector2i = near[spawn][0]
					bits.append(("%s %s" % [_enemy_name(lay, spawn), cell_txt(spawn)]) + ((" (patrols to %s)" % cell_txt(pc)) if pc != spawn else "") + " near route cell %s" % cell_txt(near[spawn][1]))
				_add(9, "no enemy after a checkpoint", "fail", pfx + "checkpoint %s: enemies within 4 tiles of its first 12 route cells: %s" % [cp_name, "; ".join(bits.slice(0, 4))])
		var run_start := -1
		var run_end := -1
		for ls in lethal_steps:
			if run_start < 0 or ls[0] > run_end:
				run_start = ls[0]
			run_end = ls[1]
			longest = maxi(longest, run_end - run_start)
	report.rhythm[lname]["lethal_longest"] = longest
	if map.meta.has("lethal_budget"):
		var budget := int(map.meta.lethal_budget)
		_add(9, "lethal budget", "pass" if longest <= budget else "fail", pfx + "longest lethal sequence %d (budget %d)" % [longest, budget])
	else:
		_add(9, "lethal budget", "warn", pfx + "no @lethal_budget declared; longest lethal sequence on the route is %d" % longest)
	# Checkpoint cells.
	for c in cps:
		var probs := []
		var fg: String = lay.g(c.x, c.y + 1)
		if Glyphs.role(fg) != "solid":
			probs.append("floor below is '%s' (solid wanted)" % fg)
		if _clearance(pl, c) < 3:
			probs.append("%d rows of headroom (3 wanted)" % _clearance(pl, c))
		for dx in [1, 2]:
			if not pl.stand(0, c.x - dx, c.y):
				probs.append("cell %s on its left is not clear floor" % cell_txt(Vector2i(c.x - dx, c.y)))
		_add(9, "checkpoint cell", "pass" if probs.is_empty() else "fail", pfx + "checkpoint %s %s" % [cell_txt(c), "has a solid floor, headroom and 2 clear tiles on its left" if probs.is_empty() else ": " + "; ".join(probs)])


## The shortest BASIC_MIN path from rest `from` to rest `to` (a checkpoint cell, or null
## for the boss trigger / goal) that never crosses the corridor of a checkpoint in `avoid`
## (the air column over it), starting with what check 1's life had opened when it reached
## `from`.
## {reached, length (columns + rows), route}.
func _leg(lname: String, res0: Dictionary, from: Vector2i, to, avoid: Array) -> Dictionary:
	var key := "leg|%s|%s|%s|%s" % [lname, str(from), str(to), str(avoid)]
	if _lint_cache.has(key):
		return _lint_cache[key]
	var met := _met_of(lname)
	var pl = planner_for(met)
	var state := {}
	var fn: int = pl.nid_stand(0, pl.idx(from.x, from.y))
	if res0.has("first_iter") and res0.first_iter.has(fn):
		state = _state_at(res0, fn)
	# Avoiding a checkpoint means not crossing its corridor at all: its column from the
	# floor up to the ceiling (a hop over the 40 px area in the same corridor still passes
	# it, in practice and for a road).
	var spl = state_planner(met)
	var forbid := {}
	for c in avoid:
		var y: int = c.y
		while y >= 0 and y > c.y - 24 and spl.inside(c.x, y) and spl.blk[spl.idx(c.x, y)] == 0:
			forbid[spl.idx(c.x, y)] = true
			y -= 1
	var sopts := {"persist_open": false, "state": state}
	if not forbid.is_empty():
		sopts["forbid"] = forbid
	var goal := []
	var tid := -1
	if to == null:
		goal = _goal_cells(pl, pl.lay)
	else:
		tid = pl.nid_stand(0, pl.idx(to.x, to.y))
		sopts["stop"] = {tid: true}
	var r := solve(Config.min_with([]), met, [from], sopts)
	var tn := -1
	if to == null:
		tn = pl.node_touching(r, goal, true)
		if tn < 0:
			tn = pl.node_touching(r, goal)
	elif r.dist.has(tid):
		tn = tid
	var out := {"reached": tn >= 0, "length": 0, "route": []}
	if tn >= 0:
		out.route = pl.route(r, tn)
		out.length = _path_length(out.route)
	_lint_cache[key] = out
	return out


static func _enemy_name(lay, c: Vector2i) -> String:
	return {"w": "walker", "t": "turret", "y": "flyer", "r": "ceiling turret", "j": "hopper"}.get(lay.g(c.x, c.y), "enemy")


## A route step where a miss is lethal: some column under its span falls into a lethal
## cell or out of the map before a floor; walking on a timed floor (crumble, hologram,
## mover) over such a drop too (the scan starts under that floor).
func _lethal_step(pl, e: Dictionary) -> bool:
	var x0 := mini(e.from.x, e.to.x)
	var x1 := maxi(e.from.x, e.to.x)
	var y0 := mini(e.from.y, e.to.y)
	if e.kind == "walk":
		var fg: String = pl.lay.g(e.to.x, e.to.y + 1)
		if not Glyphs.role(fg) in ["crumble", "holo", "mover"] and not _in_sweep(pl, Vector2i(e.to.x, e.to.y + 1)):
			return false
		x0 = e.to.x
		x1 = e.to.x
		y0 = e.to.y + 2
	for x in range(x0, x1 + 1):
		var y := y0
		while true:
			if y >= pl.H:
				return true
			var i: int = pl.idx(x, y)
			if pl.leth[i] == 1:
				return true
			if pl.blk[i] == 1 and not Glyphs.role(pl.lay.g(x, y)) in ["crumble"]:
				break
			if y > y0 and pl.std[i] == 1 and not Glyphs.role(pl.lay.g(x, y)) in ["holo", "mover", "crumble"]:
				break
			y += 1
	return false


func _in_sweep(pl, c: Vector2i) -> bool:
	for mv in pl.movers:
		if mv.sweep.has(c):
			return true
	return false


# --- check 10: budget -----------------------------------------------------------------------------

var build_ms := -1.0
## Px between the engine's invisible ceiling and row 0 (-1 until measured).
var roof_gap_px := -1.0


## Builds the stage with the real level.gd once (needs the scene tree): the build time
## and where its invisible ceiling sits (E1). False when it cannot be built here.
func _build_level() -> bool:
	if build_ms >= 0.0:
		return true
	if opts.get("tree") == null or not FileAccess.file_exists(map.path):
		return false
	var tree: SceneTree = opts.tree
	var lv = Level.new()
	lv.stage_id = id
	tree.root.add_child(lv)
	var t0 := Time.get_ticks_usec()
	lv.load_from_file(map.path)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	roof_gap_px = 0.0
	for ch in lv.get_children():
		if ch is StaticBody2D and ch.name == "Solids":
			var last = ch.get_child(ch.get_child_count() - 1)
			var sh: RectangleShape2D = last.shape
			var bottom: float = last.position.y + sh.size.y / 2.0
			roof_gap_px = maxf(0.0, -bottom)
	lv.free()
	return true


func check_budget() -> void:
	report["budget"] = {}
	var layouts := [{}]
	if not all_flags().is_empty():
		layouts.append(met_after())
	var lim := _limits()
	for met in layouts:
		var lname := "AFTER" if not met.is_empty() else "BEFORE"
		var pfx := (lname + ": ") if layouts.size() > 1 else ""
		var pl = planner_for(met)
		var lay = pl.lay
		var counts := {}
		counts["emitters"] = 0
		for g in [">", "<", "v", "u"]:
			counts.emitters += lay.cells_of(g).size()
		counts["electric_groups"] = _groups(lay, "e")
		counts["hologram_groups"] = _groups(lay, "o") + _groups(lay, "O")
		counts["crumble_runs"] = pl.crumbles.size()
		counts["movers"] = pl.movers.size()
		counts["cracked"] = pl.x_rects.size()
		counts["switch_gates"] = pl.gates.size()
		var sw := 0
		for grp in pl.switches:
			sw += pl.switches[grp].size()
		counts["switches"] = sw
		var enemies := 0
		for g in ["w", "t", "y", "r", "j"]:
			enemies += lay.cells_of(g).size()
		counts["enemies"] = enemies
		var pickups: int = lay.cells_of("+").size()
		for d in Glyphs.CAPSULE_HALF:
			pickups += lay.cells_of(d).size()
		counts["pickups"] = pickups
		counts["checkpoints"] = lay.cells_of("C").size()
		counts["cover_regions"] = _cover_regions(lay)
		var nodes := 0
		for k in counts:
			nodes += counts[k]
		counts["total"] = nodes
		report.budget[lname] = counts
		_add(10, "node budget", "pass" if nodes <= int(lim.get("nodes_max", 400)) else "fail", pfx + "%d level nodes (limit %d): %s" % [nodes, int(lim.get("nodes_max", 400)), str(counts)])
		var emin := int(lim.get("enemies_min", 14))
		var emax := int(lim.get("enemies_max", 30))
		if id == "training":
			emin = int(lim.get("enemies_training", 8))
			emax = emin
		_add(10, "enemy count", "pass" if enemies >= emin and enemies <= emax else "fail", pfx + "%d enemies (%s)" % [enemies, ("%d-%d" % [emin, emax]) if emin != emax else ("exactly %d" % emin)])
	# Real build time with level.gd, and where its invisible ceiling sits (E1).
	if _build_level():
		report.budget["build_ms"] = build_ms
		_add(10, "build time", "pass" if build_ms < float(lim.get("build_ms", 100)) else "fail", "level.gd builds the stage in %.1f ms (limit %d)" % [build_ms, int(lim.get("build_ms", 100))])
	else:
		_add(10, "build time", "skip", "level.gd build not timed (no scene tree here)")
	_add(10, "perfcheck", "skip", "frame time is measured by scripts/debug/flow_check.gd --perfcheck (limit 8 ms)")
	executed += 1


func _groups(lay, g: String) -> int:
	var groups := {}
	for c in lay.cells_of(g):
		groups[str(lay.p(c.x, c.y).get("group", "-"))] = true
	return groups.size()


func _cover_regions(lay) -> int:
	var seen := {}
	var n := 0
	for y in lay.height:
		for x in lay.width:
			var c := Vector2i(x, y)
			if not lay.covered(x, y) or seen.has(c):
				continue
			n += 1
			var todo := [c]
			seen[c] = true
			while not todo.is_empty():
				var p: Vector2i = todo.pop_back()
				for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var q: Vector2i = p + d
					if lay.covered(q.x, q.y) and not seen.has(q):
						seen[q] = true
						todo.append(q)
	return n


# --- E1 roof strip ------------------------------------------------------------------------------

func check_roof() -> void:
	var pl = planner_for({})
	if not _build_level():
		_add(0, "roof strip (E1)", "skip", "the engine ceiling was not measured (level.gd needs the scene tree)")
		executed += 1
		return
	if roof_gap_px <= 0.0:
		_add(0, "roof strip (E1)", "pass", "the engine ceiling is flush with row 0")
		executed += 1
		return
	# Where can an adversary stand or kick at row 0-1 next to a solid that reaches row 0?
	var spots := []
	for cfg in [_union_config({}, false)]:
		var res := solve(cfg, {}, [_start_cell(pl)], {"persist_open": false})
		for nid in res.dist:
			var info: Dictionary = pl.node_cell(nid)
			var c: Vector2i = info.cell
			if c.y <= 2 and info.mode == 0:
				for dx in [-1, 0, 1]:
					if pl.inside(c.x + dx, 0) and Glyphs.role(pl.lay.g(c.x + dx, 0)) in ["solid", "gate", "cracked"]:
						if not spots.has(c):
							spots.append(c)
	if spots.is_empty():
		_add(0, "roof strip (E1)", "pass", "no reachable wall reaches row 0 (engine ceiling %d px above the map)" % int(roof_gap_px))
	else:
		_add(0, "roof strip (E1)", "fail", "the engine's invisible ceiling is %d px above row 0, so a body that climbs to row 0 walks on the roof out of view; reachable at %s (E1 moves the ceiling flush)" % [int(roof_gap_px), _runs_text(spots, 6)])
	executed += 1


# --- check 11: beauty lints (warnings) -------------------------------------------------------------

func check_beauty() -> void:
	var pl = state_planner({})
	var lay = pl.lay
	var flat := 0
	for y in pl.H:
		var run := 0
		var last := -1
		for x in pl.W:
			if not pl.stand(0, x, y):
				run = 0
				last = -1
				continue
			var cl := _clearance(pl, Vector2i(x, y))
			if cl == last and cl < 12:
				run += 1
				if run == 12:
					flat += 1
			else:
				run = 0
			last = cl
	if flat > 0:
		_add(11, "flat ceilings", "warn", "%d flat ceilings longer than 12 columns over walked floor" % flat)
	var bare := 0
	for sy in range(0, pl.H, 15):
		for sx in range(0, pl.W, 24):
			var air := false
			var dressed := false
			for y in range(sy, mini(sy + 15, pl.H)):
				for x in range(sx, mini(sx + 24, pl.W)):
					var g: String = lay.g(x, y)
					if g == "." and y > int(map.meta.get("sky_floor", "27")):
						air = true
					if g in ["=", "W"] or (lay.back[y * lay.width + x] != 0 and lay.back[y * lay.width + x] != 46):
						dressed = true
			if air and not dressed:
				bare += 1
	if bare > 0:
		_add(11, "interior screens", "warn", "%d interior 24x15 screens below @sky_floor have no prop, window, pane or trim" % bare)
	_add(11, "landmark", "warn", "landmark visibility from two zones is not declared in the map syntax; not checked")
	executed += 1


# --- check 12: shortcuts ------------------------------------------------------------------------------

func check_shortcuts() -> void:
	if map.shortcuts.is_empty():
		_add(12, "shortcuts", "skip", "no @shortcut")
		executed += 1
		return
	for s in map.shortcuts:
		if not s.ok:
			continue
		for persist in [false, true]:
			var pl = state_planner({})
			var forbid := {}
			for r in s.skip:
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						if pl.inside(x, y):
							forbid[pl.idx(x, y)] = true
			var near: Vector2i = s.near
			while near.y < pl.H and not pl.stand(0, near.x, near.y):
				near.y += 1
			# "Both persist states": the OTHER persist groups closed or open; the shortcut's
			# own groups are what is being proven, so they start closed.
			var others := []
			if persist:
				for grp in pl.persist_groups:
					if not s.groups.has(grp):
						others.append(grp)
			var leaked := []
			for cfg in _party_max_configs({}, false):
				var res := solve(cfg, {}, [near], {"persist_open": false, "open_groups": others, "forbid": forbid, "no_switches": false})
				var free_groups := 0
				for grp in s.groups:
					var hit := false
					for c in pl.switches.get(grp, []):
						if res.touch.has(pl.idx(c.x, c.y)):
							hit = true
					if not hit:
						free_groups += 1
				if free_groups == 0:
					leaked.append(cfg.label())
			if leaked.is_empty():
				_add(12, "shortcuts", "pass", "@shortcut %s (persist %s): from %s, without the skipped content, some group of %s has no reachable switch" % [s.name, "open" if persist else "closed", cell_txt(near), str(s.groups)])
			else:
				_add(12, "shortcuts", "fail", "@shortcut %s (persist %s): every group of %s can be switched from %s without the skipped content by %s" % [s.name, "open" if persist else "closed", str(s.groups), cell_txt(near), ", ".join(leaked)])
	executed += 1


# --- check 13: exams --------------------------------------------------------------------------------

func check_exams() -> void:
	if map.exams.is_empty():
		_add(13, "exams", "skip", "no @exam")
		executed += 1
		return
	for e in map.exams:
		if not e.ok:
			continue
		var pl = planner_for({})
		var removed := {}
		for r in e.via:
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					if pl.inside(x, y):
						removed[pl.idx(x, y)] = true
		var cells := target_cells(e.target, pl.lay)
		var entry: Vector2i = e.entry
		if cells.is_empty():
			_add(13, "exams", "fail", "@exam %s: target %s is not in the map (a capsule digit, an id= tank, b, switch:<group> or goal)" % [e.name, e.target])
			continue
		var leaked := []
		for p in [["ix", "sable"], ["ix", "echo"], ["sable", "echo"]]:
			var cfg = Config.make(p, [], false, {}, true)
			var res := solve(cfg, {}, [entry], {"persist_open": true, "removed": removed})
			if res.planner.node_touching(res, cells) >= 0 or _touched_any(res, cells):
				leaked.append(cfg.label())
		_add(13, "exams", "pass" if leaked.is_empty() else "fail", "@exam %s: without its surfaces %s is out of BASIC_MAX reach from %s" % [e.name, e.target, cell_txt(entry)] if leaked.is_empty() else "@exam %s: %s reaches %s without the exam surfaces" % [e.name, ", ".join(leaked), e.target])
	executed += 1


# --- check 14: beams --------------------------------------------------------------------------------

## The cells a beam passes and the mirrors it turns at ([cell, glyph]), like level.gd
## _trace_beam: E4 `dir=` / `reach=` (a fractional reach rounds up), stopped by solids,
## gates (closed: the validator traces the layout as loaded) and level.gd BEAM_STOPS.
func trace_beam(lay, pl, at: Vector2i) -> Dictionary:
	var g: String = lay.g(at.x, at.y)
	var pr: Dictionary = lay.p(at.x, at.y)
	var d: Vector2i = Glyphs.EMITTER_DIR.get(g, Vector2i.ZERO)
	if pr.has("dir"):
		d = Glyphs.DIR_NAMES.get(pr.dir, d)
	var reach := int(ceilf(float(pr.get("reach", "400"))))
	var pos := at
	var cells := []
	var mirrors := []
	var end := "edge"
	for i in 400:
		pos += d
		if not pl.inside(pos.x, pos.y):
			end = "edge"
			break
		var c: String = lay.g(pos.x, pos.y)
		if Glyphs.role(c) in ["solid", "gate"] or c in Level.BEAM_STOPS:
			end = "solid"
			break
		cells.append(pos)
		if c == "/" or c == "\\":
			mirrors.append([pos, c])
			d = Vector2i(-d.y, -d.x) if c == "/" else Vector2i(d.y, d.x)
		if cells.size() >= reach:
			end = "reach"
			break
	return {"cells": cells, "mirrors": mirrors, "end": end, "last": cells[cells.size() - 1] if not cells.is_empty() else at}


func check_beams() -> void:
	var pl = state_planner({})
	var lay = pl.lay
	var n := 0
	var declared := {}
	for b in map.beams:
		if not b.ok:
			continue
		declared[b.emitter] = true
		n += 1
		var tr := trace_beam(lay, pl, b.emitter)
		if not Glyphs.EMITTER_DIR.has(lay.g(b.emitter.x, b.emitter.y)):
			_add(14, "beams", "fail", "@beam at %s: no emitter there" % cell_txt(b.emitter))
			continue
		var ok: bool = tr.mirrors.size() >= b.mirrors.size()
		for i in mini(b.mirrors.size(), tr.mirrors.size()):
			if tr.mirrors[i][0] != b.mirrors[i][0] or tr.mirrors[i][1] != b.mirrors[i][1]:
				ok = false
		var got := []
		for m in tr.mirrors:
			got.append("%s%s" % [cell_txt(m[0]), m[1]])
		_add(14, "beams", "pass" if ok else "fail", "@beam %s lights %s in order" % [cell_txt(b.emitter), ", ".join(got)] if ok else "@beam %s: declared %d mirrors, traced %s" % [cell_txt(b.emitter), b.mirrors.size(), ", ".join(got)])
	# Beams that end in the air (reach=) inside a walked corridor must be declared.
	var walked := {}
	if required.has("BEFORE"):
		for s in pl.reached_stands(required.BEFORE.res):
			walked[s[0]] = true
			walked[s[0] - Vector2i(0, 1)] = true
	for g in Glyphs.EMITTER_DIR:
		for at in lay.cells_of(g):
			var tr := trace_beam(lay, pl, at)
			if tr.end == "reach" and walked.has(tr.last) and not declared.has(at):
				_add(14, "beams", "fail", "emitter %s: its beam ends in the air at %s inside a walked corridor (declare it with @beam)" % [cell_txt(at), cell_txt(tr.last)])
	if n == 0:
		_add(14, "beams", "skip", "no @beam")
	executed += 1
