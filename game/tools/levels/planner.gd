extends RefCounted
## Grid planner of the level validator (BIBLE 4.3). Positions are "body slots": the
## column the 12 px wide body is in and the row its feet are in (the 26 px body needs
## that row and the one above free; ECHO's crawler only its own row).
##
## Movement is a graph of LAUNCHES: a floor segment (walk anywhere on it, then jump or
## run off), a wall contact (a kick), a lift run, a drop through a one-way / crumble
## floor. Each launch floods the cells its arc can reach under a relaxation of the real
## physics that is exact in the vertical direction and free in the horizontal one
## (player.gd has no air inertia): a path is a rising part then a falling part; a cell
## at height h on the way down is reachable iff the horizontal travel so far D satisfies
##     D <= v * (apex_t[A] + fall_t[A - h] + hold) + bonus
## where A is the highest point of the path (bounded by the cells, so ceilings count),
## apex_t / fall_t come from physics.gd, v is the air speed (dash momentum), `hold` is
## hover / flight time and `bonus` is altitude-holding travel (air dash, Drive, Nova,
## tag strike). On the way UP only D <= v * apex_t[A] holds: hover, air dash and the
## specials stop the rise (player.gd sets velocity.y = 0), so they belong to the fall.
## A body pressed under a ceiling for more than `lip_max` columns has bonked and falls
## from A (the measured lip rule: lips of 1-4 tiles passable by experts, 5+ never).
## Landings, wall contacts and lifts reached become new launches.
##
## Fixpoint state (cracks broken, switch groups opened, respawn-0 crumbles dropped):
## BASIC_MAX keeps every opened body as a "ghost" (passable AND still standable and
## kickable: the player chooses when to break or touch), so reach only grows with
## abilities (check 3 runs the maximal configurations only). BASIC_MIN opens bodies for
## real and keeps the union of the reach of every iteration (nothing reached before a
## break is lost).
##
## BASIC_MIN timing devices: a crumble run is left within `crumble_reach` cells of the end
## stepped on (it falls 0.47 s after the first touch, measured) and never landed on again
## from itself; every lift column ends a BASIC_MIN arc, and a falling body is caught only
## if the updraft stops it before its centre leaves the column (or on the column's floor)
## and nothing lethal lies in that sink.
##
## Lifts are one-way up (BIBLE 2: columns of 4+ tiles cannot be descended): a lift node is
## a body riding one run that entered it at a given row, and it leaves at that row or
## above; inside an updraft no move goes down (a body that leaves the column and comes
## back from the side is caught again where it re-enters). Descents: BASIC_MAX falls
## through columns up to the measured fall-through height and dives through any column
## with Brave; BASIC_MIN + IX_BRAVE has a straight-down dive edge from the lift node to
## the column's floor (measured: the dive ignores the updraft).
## BASIC_MAX uses the generous side of every approximation (the adversary of checks 3,
## 5, 13); BASIC_MIN the conservative side plus margins (required routes, check 1-2),
## and the replay harness confirms its routes on the real player.gd.

const Glyphs = preload("res://tools/levels/glyphs.gd")
const Physics = preload("res://tools/levels/physics.gd")
## Engine defaults and tables the planner reads (an undefined mover's amplitude, a
## crumble's shake and respawn, the cells a flyer's patrol stops at).
const Mover = preload("res://scripts/level/mover.gd")
const Crumble = preload("res://scripts/level/crumble_block.gd")
const Level = preload("res://scripts/level/level.gd")

const T := 16
const RISE := 0
const FALL := 1
const DUCKS := 6
const NORMAL := 0
const MINI := 1

var lay
var metrics := {}
var phys
var W := 0
var H := 0

# --- static analysis of the layout ---------------------------------------------------------
## Merged cracked-wall rectangles (level.gd _merge_rects order) and their cells.
var x_rects: Array = []
var x_rect_of := PackedInt32Array()
## Crumble runs: [{rect: Rect2i, respawn: float}]
var crumbles: Array = []
var crumble_of := PackedInt32Array()
## group -> [Vector2i] switch cells / gate cells; group -> persist flag.
var switches := {}
var gates := {}
var persist_groups := {}
## Mover runs: [{cells: [Vector2i], sweep: [Vector2i], axis: "x"|"y", amp: float tiles}]
var movers: Array = []
var lift_runs: Array = []   # [{x, top, bottom}]
var lift_of := PackedInt32Array()
var walkers: Array = []
var flyers: Array = []
var enemy_cells: Array = []
## Patrol cell -> the walker / flyer spawn that patrols it (messages name the spawn).
var patrol_of := {}
var hazard_cells: Array = []
## Cells where a hit can be registered away from an enemy (BIBLE 4.3 PARTY: "an enemy-shot
## lane or timed hazard touching the approach (a SABLE parry arms it)"): every laser / vent
## beam lane (traced through mirrors, up to reach=, through openable stops: the generous
## side), the cell above an electric floor, and turret shot lanes (cells in line of sight
## of a turret within its shot's range). Each is a tag-strike source like an enemy cell.
var lane_cells: Array = []
## lane cell -> the emitter / turret it belongs to (messages name the source).
var lane_of := {}
var marks := {}   # glyph -> [Vector2i]

# --- dynamic state (fixpoint) -----------------------------------------------------------------
var broken := {}
var open_groups := {}
var open_crumbles := {}
var forbid := {}       # cell index -> true (body may not enter: @shortcut skip rects)
var removed := {}      # cell index -> true (forced air: @exam via surfaces)
var x_always_solid := false
## Ghosts (BASIC_MAX fixpoint): opened but still solid-or-air. Keys as broken /
## open_groups / open_crumbles.
var ghost_x := {}
var ghost_groups := {}
var ghost_crumbles := {}
## Knowledge entrances closed (hiddenness check 4): fake 'f' cells are solid and no
## crumble is dropped through.
var fake_solid := false
var crumble_through := true

# --- grid flags ------------------------------------------------------------------------------
var blk := PackedByteArray()
var std := PackedByteArray()
var kick := PackedByteArray()
var kickd := PackedByteArray()   # timed faces (holograms, movers): BASIC_MAX only
var leth := PackedByteArray()
var zone := PackedByteArray()      # 0 none, 1 water, 2 lowg, 3 lift
var owf := PackedByteArray()
var crum := PackedInt32Array()     # crumble run id + 1 while solid
var gho := PackedInt32Array()      # ghost id + 1 (drop-through sets)
var ghost_keys: Array = []         # ghost id -> stable key ("x12", "ga", "c3")
var ghost_cells: Array = []        # ghost id -> [cell idx]
var _ghost_ids := {}
var ftop := [PackedInt32Array(), PackedInt32Array()]   # per body mode: feet top px, -1 invalid
## Skim slots over floor spikes: a '^' cell is lethal only in its bottom 8 px (level.gd), so a
## body whose feet stay above that strip may pass through the cell. Per body mode: feet top
## px of such a slot (-1: none). The flood lets a path through them (never a landing, a
## wall contact or a lift entry); everything else still sees the cell as lethal.
var skim := [PackedInt32Array(), PackedInt32Array()]
const SPIKE_STRIP := 8
## Source index bits in a flood bucket entry (a launch's sources: one floor segment, at
## most the map width; asserted in flood()).
const SRC_BITS := 16
const SRC_MASK := (1 << SRC_BITS) - 1
var strike := PackedByteArray()
var grid_version := 0

# --- flood scratch ---------------------------------------------------------------------------
var _stamp := PackedInt32Array()
var _bestA := PackedInt32Array()
## Steps (columns travelled) of the state that set _bestA (BASIC_MAX dominance is Pareto
## in apex and steps: a higher apex reached later does not dominate an earlier source).
var _bestS := PackedInt32Array()
var _bestE := PackedInt32Array()
var _cstamp := PackedInt32Array()
var _bestEh := PackedInt32Array()
var _src := PackedInt32Array()
var _par := PackedInt32Array()
var _chf := PackedInt32Array()    # best contact feet bound evaluated per cell and flood
var _chs := PackedInt32Array()
var _flood_id := 0


func _init(layout, met: Dictionary, physics) -> void:
	lay = layout
	metrics = met
	phys = physics
	W = lay.width
	H = lay.height
	_analyse()


func idx(x: int, y: int) -> int:
	return y * W + x


func inside(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H


func g(x: int, y: int) -> String:
	return lay.g(x, y)


# --- static analysis -----------------------------------------------------------------------------

func _analyse() -> void:
	x_rect_of.resize(W * H)
	x_rect_of.fill(-1)
	crumble_of.resize(W * H)
	crumble_of.fill(-1)
	lift_of.resize(W * H)
	lift_of.fill(-1)
	# Cracked walls: greedy merge like level.gd (horizontal runs, stacked identical spans).
	var open := {}
	for y in H + 1:
		var spans := {}
		if y < H:
			var x := 0
			while x < W:
				if g(x, y) == "x":
					var x0 := x
					while x < W and g(x, y) == "x":
						x += 1
					spans[Vector2i(x0, x)] = true
				else:
					x += 1
		var next := {}
		for key in open:
			if spans.has(key):
				var r: Rect2i = open[key]
				r.size.y += 1
				next[key] = r
			else:
				x_rects.append(open[key])
		for key in spans:
			if not next.has(key):
				next[key] = Rect2i(key.x, y, key.y - key.x, 1)
		open = next
	for i in x_rects.size():
		var r: Rect2i = x_rects[i]
		for yy in range(r.position.y, r.end.y):
			for xx in range(r.position.x, r.end.x):
				x_rect_of[idx(xx, yy)] = i
	# Crumble runs (one object per horizontal run of the same glyph).
	for y in H:
		var x := 0
		while x < W:
			if g(x, y) == "c":
				var x0 := x
				var dg = lay.defglyph.get(Vector2i(x, y), "c")
				while x < W and g(x, y) == "c" and lay.defglyph.get(Vector2i(x, y), "c") == dg:
					x += 1
				var pr: Dictionary = lay.p(x0, y)
				# Measured: the default run falls `crumble_fall_s` after the first touch, a
				# little before its shake time (crumble_block.gd SHAKE); a `delay=` run is
				# taken to fall that much early too.
				var fall := float(metrics.get("measured", {}).get("crumble_fall_s", Crumble.SHAKE))
				var run := {"rect": Rect2i(x0, y, x - x0, 1), "respawn": float(pr.get("respawn", str(Crumble.RESPAWN))),
						"delay": float(pr.get("delay", str(Crumble.SHAKE))) - (Crumble.SHAKE - fall)}
				for xx in range(x0, x):
					crumble_of[idx(xx, y)] = crumbles.size()
				crumbles.append(run)
			else:
				x += 1
	# Movers: horizontal runs of 'm' / 'n' (or their @def glyphs).
	for y in H:
		var x := 0
		while x < W:
			var gg := g(x, y)
			if gg == "m" or gg == "n":
				var x0 := x
				var dg = lay.defglyph.get(Vector2i(x, y), gg)
				while x < W and g(x, y) == gg and lay.defglyph.get(Vector2i(x, y), gg) == dg:
					x += 1
				var pr: Dictionary = lay.p(x0, y)
				var axis: String = pr.get("axis", "x" if gg == "m" else "y")
				var amp := float(pr.get("amp", str(Mover.AMPLITUDE / T)))
				var cells := []
				var sweep := []
				for xx in range(x0, x):
					cells.append(Vector2i(xx, y))
				# Every cell the run's rect touches while it moves +-amp: level.gd
				# mover_sweeps() / _cells_of (a half-tile amp reaches into the next cell).
				if axis == "x":
					for xx in range(floori(x0 - amp + 0.001), ceili(x + amp - 0.001)):
						sweep.append(Vector2i(xx, y))
				else:
					for yy in range(floori(y - amp + 0.001), ceili(y + 1 + amp - 0.001)):
						for xx in range(x0, x):
							sweep.append(Vector2i(xx, yy))
				movers.append({"cells": cells, "sweep": sweep, "axis": axis, "amp": amp, "glyph": dg})
			else:
				x += 1
	# Switches, gates, markers, enemies, hazards.
	for y in H:
		for x in W:
			var gg := g(x, y)
			var pr: Dictionary = lay.p(x, y)
			match gg:
				"s":
					var grp: String = pr.get("group", "a")
					if not switches.has(grp):
						switches[grp] = []
					switches[grp].append(Vector2i(x, y))
					if pr.get("persist", "0") == "1":
						persist_groups[grp] = true
				"g":
					var grp := gate_group(x, y)
					if grp != "":
						if not gates.has(grp):
							gates[grp] = []
						gates[grp].append(Vector2i(x, y))
						if pr.get("persist", "0") == "1":
							persist_groups[grp] = true
				"w", "j":
					# 'j' (E10 hopper) is a walker in the engine until E10 lands.
					walkers.append(Vector2i(x, y))
					enemy_cells.append(Vector2i(x, y))
				"y":
					flyers.append(Vector2i(x, y))
					enemy_cells.append(Vector2i(x, y))
				"t", "r":
					enemy_cells.append(Vector2i(x, y))
				">", "<", "v", "u", "e":
					hazard_cells.append(Vector2i(x, y))
			if Glyphs.kind(gg) in ["spawn", "checkpoint", "goal", "trigger", "door", "arena", "capsule", "tank", "enemy"]:
				if not marks.has(gg):
					marks[gg] = []
				marks[gg].append(Vector2i(x, y))
	# Lift runs.
	for x in W:
		var y := 0
		while y < H:
			if g(x, y) == "|":
				var y0 := y
				while y < H and g(x, y) == "|":
					y += 1
				for yy in range(y0, y):
					lift_of[idx(x, yy)] = lift_runs.size()
				lift_runs.append({"x": x, "top": y0, "bottom": y - 1})
			else:
				y += 1
	# Flyers patrol up to 3 cells each way along their row (level.gd _flyer_span).
	for fc in flyers:
		for dir in [-1, 1]:
			for k in range(1, 4):
				var c := Vector2i(fc.x + dir * k, fc.y)
				if not _flyer_free(c.x, c.y):
					break
				enemy_cells.append(c)
				patrol_of[c] = fc
	_strike_lanes()
	# Walker patrols count as strike sources along their floor run.
	for wc in walkers:
		var r: int = wc.y
		for dir in [-1, 1]:
			var xx: int = wc.x
			while inside(xx + dir, r) and not _solidish(xx + dir, r) and _solidish(xx + dir, r + 1):
				xx += dir
				enemy_cells.append(Vector2i(xx, r))
				patrol_of[Vector2i(xx, r)] = wc


## Beam lanes, electric floor tops and turret shot lanes (lane_cells), from the layout as
## loaded, generous: openable stops (gates with a group, cracks, crumble, doors, movers)
## let a lane through, since a player may open them first.
func _strike_lanes() -> void:
	var seen := {}
	for at in hazard_cells:
		var gg := g(at.x, at.y)
		if gg == "e":
			var up := Vector2i(at.x, at.y - 1)
			if inside(up.x, up.y) and not seen.has(up):
				seen[up] = true
				lane_cells.append(up)
				lane_of[up] = at
			continue
		for c in trace_beam(at, true).cells:
			if not seen.has(c):
				seen[c] = true
				lane_cells.append(c)
				lane_of[c] = at
	# Turret shots fly straight for their life (enemy_shot.gd), aimed at a player within
	# sight: any cell in line of sight within shot range can be the parry point.
	var Turret = load("res://scripts/enemies/turret.gd")
	var EShot = load("res://scripts/combat/enemy_shot.gd")
	var t = Turret.new()
	var sh = EShot.new()
	var rng_px: float = float(t.shot_speed) * float(sh.life)
	t.free()
	sh.free()
	var rt := int(ceil(rng_px / T))
	for at in enemy_cells:
		var gg := g(at.x, at.y)
		if gg != "t" and gg != "r":
			continue
		for yy in range(maxi(0, at.y - rt), mini(H, at.y + rt + 1)):
			for xx in range(maxi(0, at.x - rt), mini(W, at.x + rt + 1)):
				var c := Vector2i(xx, yy)
				if seen.has(c) or Vector2(xx - at.x, yy - at.y).length() * T > rng_px:
					continue
				if _static_solid(xx, yy) or not _sight(at, c):
					continue
				seen[c] = true
				lane_cells.append(c)
				lane_of[c] = at


## Solid for strike lanes: never opens (plain solid, emitters, sealed gates).
func _static_solid(x: int, y: int) -> bool:
	if not inside(x, y):
		return true
	var gg := g(x, y)
	var role := Glyphs.role(gg)
	return role == "solid" or (role == "gate" and gate_group(x, y) == "")


## Straight line of non-solid cells between the centres of a and b (Bresenham).
func _sight(a: Vector2i, b: Vector2i) -> bool:
	var dx := absi(b.x - a.x)
	var dy := -absi(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	var x := a.x
	var y := a.y
	while true:
		if (x != a.x or y != a.y) and _static_solid(x, y):
			return false
		if x == b.x and y == b.y:
			return true
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return true


## The cells an emitter's beam lights (level.gd _trace: stops at solids, gates and
## BEAM_STOPS, turns at mirrors, ends after reach= cells). `generous`: closed openable
## stops (gates with a group, cracks, crumble, doors, movers) do not stop it.
func trace_beam(at: Vector2i, generous := false) -> Dictionary:
	var gg := g(at.x, at.y)
	var pr: Dictionary = lay.p(at.x, at.y)
	var d: Vector2i = Glyphs.EMITTER_DIR.get(gg, Vector2i.ZERO)
	if pr.has("dir"):
		d = Glyphs.DIR_NAMES.get(pr.dir, d)
	var reach := int(ceilf(float(pr.get("reach", "400"))))
	var pos := at
	var cells := []
	var mirrors := []
	var end := "edge"
	if d == Vector2i.ZERO:
		return {"cells": cells, "mirrors": mirrors, "end": end, "last": at}
	for i in 400:
		pos += d
		if not inside(pos.x, pos.y):
			end = "edge"
			break
		var c := g(pos.x, pos.y)
		if generous:
			if _static_solid(pos.x, pos.y):
				end = "solid"
				break
		elif Glyphs.role(c) in ["solid", "gate"] or c in Level.BEAM_STOPS:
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


## A cell a flyer's patrol may cross (level.gd _flyer_span): not solid, not a beam stop
## (crack, door, crumble, mover home), no gate, no fake tile, no cover.
func _flyer_free(x: int, y: int) -> bool:
	if not inside(x, y) or lay.covered(x, y):
		return false
	var gg := g(x, y)
	return not Glyphs.role(gg) in ["solid", "gate"] and not gg in Level.BEAM_STOPS and gg != "f"


## The switch group of the gate at (x, y), "" for a sealed one. As in level.gd: a plain
## 'g' never opens (an `@alt` target); a `@def` of 'g' opens with its `group=`, group a
## when it names none.
func gate_group(x: int, y: int) -> String:
	if g(x, y) != "g" or not lay.defglyph.has(Vector2i(x, y)):
		return ""
	return str(lay.p(x, y).get("group", "a"))


func _solidish(x: int, y: int) -> bool:
	if not inside(x, y):
		return true
	return Glyphs.role(g(x, y)) in ["solid", "cracked", "gate", "crumble", "holo", "oneway"]


# --- grid ----------------------------------------------------------------------------------------

## Rebuilds the flags from the layout and the dynamic state.
func build_grid() -> void:
	grid_version += 1
	var n := W * H
	for arr in [blk, std, kick, kickd, leth, zone, owf, strike]:
		arr.resize(n)
		arr.fill(0)
	crum.resize(n)
	crum.fill(0)
	gho.resize(n)
	gho.fill(0)
	ghost_keys = []
	ghost_cells = []
	_ghost_ids = {}
	for y in H:
		for x in W:
			var i := idx(x, y)
			if removed.has(i):
				continue
			var gg := g(x, y)
			match Glyphs.role(gg):
				"solid":
					blk[i] = 1; std[i] = 1; kick[i] = 1
				"cracked":
					var ri := x_rect_of[i]
					if x_always_solid or not broken.has(ri):
						if not x_always_solid and ghost_x.has(ri):
							std[i] = 1; kick[i] = 1
							_ghost(i, "x%d" % ri)
						else:
							blk[i] = 1; std[i] = 1; kick[i] = 1
				"gate":
					var grp := gate_group(x, y)
					if grp == "" or not open_groups.has(grp):
						if grp != "" and ghost_groups.has(grp):
							std[i] = 1; kick[i] = 1
							_ghost(i, "g" + grp)
						else:
							blk[i] = 1; std[i] = 1; kick[i] = 1
				"lethal":
					leth[i] = 1
				"oneway":
					std[i] = 1; owf[i] = 1
				"crumble":
					var cid := crumble_of[i]
					if not open_crumbles.has(cid):
						if ghost_crumbles.has(cid):
							std[i] = 1; kick[i] = 1
							_ghost(i, "c%d" % cid)
						else:
							blk[i] = 1; std[i] = 1; kick[i] = 1
							crum[i] = cid + 1
				"holo":
					std[i] = 1; kickd[i] = 1
				"zone":
					zone[i] = {"~": 1, "z": 2, "|": 3}[gg]
				"air":
					if fake_solid and Glyphs.kind(gg) == "fake":
						blk[i] = 1; std[i] = 1; kick[i] = 1
	for mv in movers:
		for c in mv.sweep:
			if inside(c.x, c.y) and blk[idx(c.x, c.y)] == 0:
				std[idx(c.x, c.y)] = 1
				kickd[idx(c.x, c.y)] = 1
	for i in forbid:
		leth[i] = 1
	# Body slots and the highest feet position in each (px), per body mode.
	for mode in [NORMAL, MINI]:
		var ft: PackedInt32Array = ftop[mode]
		ft.resize(n)
		ft.fill(-1)
		for y in H:
			for x in W:
				if not _free(x, y):
					continue
				if mode == NORMAL:
					if y < 1 or not _free(x, y - 1):
						continue
					ft[idx(x, y)] = T * y if (y >= 2 and _free(x, y - 2)) else T * y + 10
				else:
					ft[idx(x, y)] = T * y if (y >= 1 and _free(x, y - 1)) else T * y + 12
		ftop[mode] = ft
		var sk: PackedInt32Array = skim[mode]
		sk.resize(n)
		sk.fill(-1)
		for y in range(1, H):
			for x in W:
				var i := idx(x, y)
				if g(x, y) != "^" or forbid.has(i) or removed.has(i) or blk[i] == 1:
					continue
				var top := -1
				if mode == NORMAL:
					if _free(x, y - 1):
						top = T * y if (y >= 2 and _free(x, y - 2)) else T * y + 10
				else:
					top = T * y if _free(x, y - 1) else T * y + 12
				if top >= 0 and top < T * y + SPIKE_STRIP:
					sk[i] = top
		skim[mode] = sk
	# Wall faces are ladders (BIBLE 2: wall kick on any solid face, unlimited): the top row
	# of the continuous climbable run beside each slot.
	for mode in [NORMAL, MINI]:
		for sdi in 2:
			var sd := -1 if sdi == 0 else 1
			var top := PackedInt32Array()
			top.resize(n)
			top.fill(-1)
			for x in W:
				var run_top := -1
				for y in H:
					if _climbable(mode, x, y, sd):
						if run_top < 0:
							run_top = y
						top[idx(x, y)] = run_top
					else:
						run_top = -1
			ctop[mode * 2 + sdi] = top
	# Tag strike sources (enemy spawns and patrols, timed hazards, beam / shot lanes) within
	# the radius.
	var rad := int(metrics.abilities.strike_radius_tiles)
	var src := strike_sources()
	for c in src:
		for yy in range(maxi(0, c.y - rad), mini(H, c.y + rad + 1)):
			for xx in range(maxi(0, c.x - rad), mini(W, c.x + rad + 1)):
				strike[idx(xx, yy)] = 1
	if _cstamp.size() != n:
		_cstamp.resize(n)
		_cstamp.fill(0)
		_chf.resize(n)
		_chs.resize(n)
		_chs.fill(0)
	var states := n * 2 * DUCKS * 2
	if _stamp.size() != states:
		_stamp.resize(states)
		_stamp.fill(0)
		_bestA.resize(states)
		_bestS.resize(states)
		_bestE.resize(states)
		_bestEh.resize(states)
		_src.resize(states)
		_par.resize(states)


var ctop := [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]


## Every cell where a hit can be registered (tag strike arming, BIBLE 4.3 PARTY).
func strike_sources() -> Array:
	var src := enemy_cells.duplicate()
	src.append_array(hazard_cells)
	src.append_array(lane_cells)
	return src


## Text for a strike source cell: the lane's emitter / turret when it is a lane cell.
func strike_source_text(c: Vector2i) -> String:
	if lane_of.has(c) and not enemy_cells.has(c) and not hazard_cells.has(c):
		var at: Vector2i = lane_of[c]
		var kind := "shot lane of the turret" if g(at.x, at.y) in ["t", "r"] else ("electric floor" if g(at.x, at.y) == "e" else "beam lane of the emitter")
		return "%s (%s %s)" % [cell_text(c), kind, cell_text(at)]
	return cell_text(c)


func _ghost(i: int, key: String) -> void:
	if not _ghost_ids.has(key):
		_ghost_ids[key] = ghost_keys.size()
		ghost_keys.append(key)
		ghost_cells.append([])
	var gid: int = _ghost_ids[key]
	gho[i] = gid + 1
	ghost_cells[gid].append(i)


## The body in slot (x, y) touches a kickable face on side `sd`.
func _climbable(mode: int, x: int, y: int, sd: int) -> bool:
	var fx := x + sd
	if fx < 0 or fx >= W or ftop[mode][idx(x, y)] < 0:
		return false
	if kick[idx(fx, y)] == 1:
		return true
	if y >= 1 and kick[idx(fx, y - 1)] == 1:
		return mode == NORMAL or ftop[mode][idx(x, y)] == T * y
	return mode == NORMAL and y >= 2 and ftop[mode][idx(x, y)] == T * y and kick[idx(fx, y - 2)] == 1


## Kick feet (px) at the top of the climbable run of contact (x, y, sd), or -1.
func ladder_kick(mode: int, x: int, y: int, sd: int, pr: Dictionary) -> Array:
	var top: int = ctop[mode * 2 + (0 if sd < 0 else 1)][idx(x, y)]
	if top < 0:
		return [y, -1]
	var ft: int = ftop[mode][idx(x, top)]
	var fx := x + sd
	var body_h := 26 if mode == NORMAL else 12
	var rows := [top, top - 1]
	if ft == T * top:
		rows.append(top - 2)
	var qtop := -1
	for q in rows:
		if q >= 0 and kick[idx(fx, q)] == 1:
			qtop = q if qtop < 0 else mini(qtop, q)
	if qtop < 0:
		return [top, -1]
	if pr.base == "min":
		return [top, mini(T * top + T, T * qtop + T + body_h - 1)]
	var kf := maxi(ft, T * qtop + 1)
	if kf >= T * qtop + T + body_h or kf > T * top + T:
		return [top, -1]
	return [top, kf]


func _free(x: int, y: int) -> bool:
	if not inside(x, y):
		return false
	var i := idx(x, y)
	return blk[i] == 0 and leth[i] == 0


func slot_ok(mode: int, x: int, y: int) -> bool:
	return inside(x, y) and ftop[mode][idx(x, y)] >= 0


## A body standing in slot (x, y) (feet on the top of row y + 1).
func stand(mode: int, x: int, y: int) -> bool:
	return slot_ok(mode, x, y) and y + 1 < H and std[idx(x, y + 1)] == 1


# --- one launch ----------------------------------------------------------------------------------

## Floods the cells one launch can reach. `l`:
##   sources: [Vector2i], feet0: int px, kind: "jump"|"kick"|"drop"|"lift"|"mini",
##   mode: NORMAL|MINI, phase: RISE|FALL, own_lift: lift run id to ignore, pass: {idx: true}
## Returns {land: {idx: [steps, A, src]}, contact: {key: feet}, lift: {run: [x, y]},
##          touch: {idx: true}}
func flood(l: Dictionary, pr: Dictionary, trace := false) -> Dictionary:
	_flood_id += 1
	var fid := _flood_id
	var mode: int = l.get("mode", NORMAL)
	var kind: String = l.kind
	var zone_name := _launch_zone(l, pr)
	var tkind := kind
	if mode == MINI and kind == "jump":
		tkind = "mini"
	var tab: Dictionary = phys.table(tkind, zone_name, pr.glide)
	# BASIC_MIN holds jump (no release timing under ceilings): hold-and-bonk apex times.
	var apex_key := "apex_hold" if pr.base == "min" else "apex_t"
	var apex_t: PackedFloat32Array = tab[apex_key]
	var fall_t: PackedFloat32Array = tab.fall_t
	var flight: float = pr.flight_px if kind in ["jump", "kick"] and mode == NORMAL else 0.0
	# BASIC_MIN core (Boost flight, Drive, Nova): the core is full (100) only on a floor
	# launch from a safe floor (2.5 s of standing refills the spawn's 50; core_regen_air is
	# 0 for Boost); any other launch may follow a flight that burnt it, so it gets none.
	# Flight time is spent rising (in _tup above the jump apex) or pressed under a ceiling
	# (the rest of it, as hold); Drive / Nova need the full core, so they never share an arc
	# with flight.
	var core_full: bool = pr.base == "max" or (kind == "jump" and mode == NORMAL and _safe_floor_any(l.sources))
	if pr.base == "min" and not core_full:
		flight = 0.0
	var flight_s: float = float(pr.get("flight_s", 0.0)) if core_full else 0.0
	var special_px: float = float(pr.get("special_px", 0.0)) if core_full else 0.0
	var flight_v := float(metrics.constants.flight_speed)
	var acap := int(floor(tab.max_apex + flight - pr.h_margin))
	if pr.dive and kind in ["jump", "kick"]:
		acap += 2
	var v: float = (pr.v_air if mode == NORMAL else maxf(pr.v_air, float(metrics.constants.mini_walk))) * pr.v_scale
	if kind == "lift" and pr.base == "min":
		v = pr.v_walk * pr.v_scale
	var hold: float = pr.hold - pr.t_margin
	var bonus: float = pr.bonus + (4.0 if pr.base == "max" else 0.0)
	var allowance: float = pr.allowance
	# BASIC_MAX coyote dash jump (player.gd F8, review round 4): a body that dashes off the
	# lip may still jump as a full dash jump for coyote_time (4 airborne frames at 60 fps,
	# sinking about 2.5 px). The take-off is then up to that many frames of dash travel past
	# the last floor cell; one frame more covers the sink (the arc starts lower, so it lasts
	# slightly longer). Floor launches only (a kick or a lift has no coyote time), and only
	# off an end of the take-off floor into a free body slot: running off onto a '^' strip
	# (the strip is on the walk row) or into a wall gives no coyote frames.
	if maxk_launch(pr, kind) and _coyote_end(l.sources, mode):
		allowance += coyote_px(v_launch(pr, mode))
	var feet0: int = l.feet0
	var own_lift: int = l.get("own_lift", -1)
	# The row a lift launch leaves its own column from (feet row of the body slot).
	var own_row: int = l.get("own_row", H)
	var run_own: Dictionary = lift_runs[own_lift] if own_lift >= 0 else {}
	var thru: Dictionary = l.get("pass", {})
	var ft: PackedInt32Array = ftop[mode]
	var skm: PackedInt32Array = skim[mode]
	# A skim cell's lowest feet: above the spike strip (BASIC_MIN keeps its margin too).
	var skim_low := SPIKE_STRIP + int(pr.h_margin)
	var lip_max: int = pr.lip_max
	var fall_through := int(metrics.limits.lift_fall_through_max_tiles)
	# Tag strike: armed where a strike source is near any source cell.
	if pr.strike > 0.0:
		for s in l.sources:
			if inside(s.x, s.y) and strike[idx(s.x, s.y)] == 1:
				bonus += pr.strike
				break
	var jmax := apex_t.size() - 1
	var maxk: bool = pr.base == "max"
	var lift_g := float(metrics.constants.gravity)
	var lift_cap := float(metrics.constants.max_fall)
	var lift_acc := float(metrics.constants.lift.accel)
	# On the way up only the rise time counts (hover, air dash and specials end a rise);
	# BASIC_MAX keeps a 4 px slack there.
	var rise_slack := 4.0 if maxk else 0.0
	# BASIC_MIN in water / low gravity: a cell whose body centre is outside the launch's
	# zone is timed with the normal-gravity tables (falling there is faster, so that bound
	# is the conservative one), and its height capped by the normal jump.
	var zcode: int = {"normal": 0, "water": 1, "lowg": 2}[zone_name]
	var zrule: bool = pr.base == "min" and zcode != 0
	var tab_n: Dictionary = phys.table(tkind, "normal", pr.glide) if zrule else tab
	var apex_n: PackedFloat32Array = tab_n[apex_key]
	var fall_n: PackedFloat32Array = tab_n.fall_t
	var jmax_n := apex_n.size() - 1
	var acap_n := int(floor(tab_n.max_apex + flight - pr.h_margin)) + (2 if pr.dive and kind in ["jump", "kick"] else 0)
	# BASIC_MIN also keeps a per-path clock E (frames): the earliest time the body can be
	# in a state. A vertical move advances it to the profile's earliest arrival there, a
	# horizontal step adds 16 px / v; it must stay within the latest time the body can be
	# at that height. (The plain travel bound would let a body that rose and fell back in
	# a shaft use that time to move sideways afterwards.)
	var timed: bool = pr.base == "min"
	var up_t: PackedFloat32Array = tab.up_t
	var up_n: PackedFloat32Array = tab_n.up_t
	var fps := float(metrics.constants.fps)
	var step_f := T / v * fps if v > 0.0 else 9999.0
	var hold_eff: float = pr.hold + (bonus / v if v > 0.0 else 0.0)
	var special_s: float = special_px / v if v > 0.0 else 0.0
	var kside: int = l.get("side", 0)
	var kick_back_f := 2 * int(ceil(float(metrics.constants.wall_kick_lock) * fps))
	# Bucket entries: (state key << SRC_BITS) | source index, then the packed (A, Eh, E).
	var buckets := [PackedInt64Array()]
	var out_land := {}
	var out_contact := {}
	var out_lift := {}
	var touch := {}
	var touch_list := PackedInt32Array()
	var has_thru := not thru.is_empty()
	if has_thru:
		# Drop-through: the dropped floor cells are air for this launch, so the body slots
		# under them (which count them as head rows) open too.
		ft = ft.duplicate()
		var body_rows := 2 if mode == NORMAL else 1
		for ti in thru:
			var tx: int = ti % W
			var ty: int = ti / W
			for yy in range(ty, mini(H, ty + 3)):
				var ok := true
				for k in body_rows:
					var cy := yy - k
					if cy < 0 or (not thru.has(idx(tx, cy)) and not _free(tx, cy)):
						ok = false
				if not ok:
					continue
				var above := yy - body_rows
				var free_above := above >= 0 and (thru.has(idx(tx, above)) or _free(tx, above))
				if mode == NORMAL:
					ft[idx(tx, yy)] = T * yy if free_above else T * yy + 10
				else:
					ft[idx(tx, yy)] = T * yy if free_above else T * yy + 12
	var trace_par := {}
	var n := W * H
	var src_cells := {}
	assert(l.sources.size() <= SRC_MASK, "flood: more launch sources than the bucket packing holds")
	for si in l.sources.size():
		var s: Vector2i = l.sources[si]
		var si_idx := idx(s.x, s.y)
		src_cells[si_idx] = true
		var ok := inside(s.x, s.y) and (ft[si_idx] >= 0 or thru.has(si_idx))
		if not ok:
			continue
		var key: int = ((si_idx * 2 + int(l.phase)) * DUCKS) * 2 + mode
		_stamp[key] = fid
		_bestA[key] = 0
		_bestS[key] = 0
		_bestE[key] = 0
		_bestEh[key] = 0
		_src[key] = si
		_par[key] = -1
		buckets[0].append((key << SRC_BITS) | si)
		buckets[0].append(0)
	var steps := 0
	while steps < buckets.size():
		var bucket: PackedInt64Array = buckets[steps]
		var bi := 0
		while bi < bucket.size():
			var k0: int = bucket[bi]
			var ae: int = bucket[bi + 1]
			bi += 2
			pops += 1
			var key := k0 >> SRC_BITS
			var srcid := k0 & SRC_MASK
			var A := ae >> 22
			var Eh := (ae >> 11) & 2047
			var E := ae & 2047
			# BASIC_MAX: skip a state only when a recorded one is higher AND no later (Pareto
			# in apex and steps; a source cell at steps 0 is never lost to a neighbour's
			# higher state one column later).
			if not timed and _stamp[key] == fid and _bestA[key] > A and _bestS[key] <= steps:
				continue
			var m_ := key & 1
			var rest := key >> 1
			var duck := rest % DUCKS
			rest /= DUCKS
			var phase := rest & 1
			var ci := rest >> 1
			var x := ci % W
			var y := ci / W
			var first_visit := _cstamp[ci] != fid
			if first_visit:
				_cstamp[ci] = fid
				touch_list.append(ci)
				if mode == NORMAL and y >= 1:
					touch_list.append(ci - W)
			# Lift: the updraft takes over. BASIC_MAX: a falling body may also pass a short
			# column, or a Brave Dive cut through any column (both are options, never forced).
			# BASIC_MIN: every column ends the arc; a falling body is caught only if the
			# updraft stops it before its centre leaves the column. A launch from a lift rides
			# its own column freely at and above the row it leaves from; below that row the
			# column catches it again (an updraft is never descended by falling in it: a
			# vertical move down its own column is not expanded, see below, so only a body
			# that left the column and came back from the side gets here).
			var lift_hold := false
			if zone[ci] == 3 or (mode == NORMAL and y >= 1 and zone[ci - W] == 3):
				var lrow := y if zone[ci] == 3 else y - 1
				var lid := lift_of[idx(x, lrow)]
				if lid != own_lift or y > own_row:
					var run: Dictionary = lift_runs[lid]
					var caught := true
					if not maxk and phase == FALL:
						var fallen := float(maxi(0, A - (feet0 - (T * y + T))))
						var vy := minf(sqrt(2.0 * lift_g * fallen), lift_cap)
						var sink := vy * vy / (2.0 * maxf(1.0, lift_acc - lift_g))
						var low_feet: float = float(T * y + T) + sink + float(pr.h_margin)
						# Caught if the centre stays in the column, or the column stands on a floor
						# (the body sinks onto it and the updraft lifts it again: measured on the
						# gravity lift field, every armor), and nothing lethal is in the way.
						var floored: bool = run.bottom + 1 < H and std[idx(x, run.bottom + 1)] == 1
						caught = floored or low_feet - 13.0 < float(T * (run.bottom + 1))
						for yy in range(y, mini(H, int(floor((low_feet - 1.0) / T)) + 1)):
							if inside(x, yy) and leth[idx(x, yy)] == 1:
								caught = false
					if caught and (not out_lift.has(lid) or out_lift[lid][0].y < y):
						out_lift[lid] = [Vector2i(x, y), srcid]
					if not _lift_pass(run, maxk, phase, pr, fall_through):
						continue
				elif not _lift_pass(run_own, maxk, phase, pr, fall_through):
					# Riding its own column: the updraft holds the body (no move down).
					lift_hold = true
			# The foot of an updraft is no landing (it lifts the body): a dive or fall-through
			# that reaches it was recorded as a lift entry above.
			var on_skim := skm[ci] >= 0 and ft[ci] < 0
			var is_stand := y + 1 < H and std[ci + W] == 1 and not (has_thru and thru.has(ci + W)) and lift_at(mode, x, y) < 0 and not on_skim
			# A launch's own cells (steps 0, no rise yet) can still be walked off.
			var at_source := steps == 0 and A == 0 and src_cells.has(ci)
			if is_stand and not at_source:
				var prev = out_land.get(ci)
				if prev == null or prev[0] > steps or (prev[0] == steps and prev[1] < A):
					out_land[ci] = [steps, A, srcid]
					if trace:
						trace_par[ci] = key
				if phase == FALL:
					continue
			# Wall contacts. The highest feet of the body in this cell: the cell top while the
			# body can still rise (bounded by the launch's apex), else the path's own apex A
			# (a falling or bonked body never gets above the height it already had).
			var ftop_px: int = ft[ci] if ft[ci] >= 0 else T * y
			var can_rise: bool = phase == RISE and duck <= lip_max
			var hi_feet := maxi(ftop_px, feet0 - (acap if can_rise else A))
			var eval_contacts := false
			if on_skim:
				pass
			elif _chs[ci] != fid or hi_feet < _chf[ci]:
				_chs[ci] = fid
				_chf[ci] = hi_feet
				eval_contacts = true
			for sd in ([-1, 1] if eval_contacts else []):
				var fx: int = x + sd
				if fx < 0 or fx >= W:
					continue
				# The body (feet in [hi_feet, cell bottom]) overlaps a face row q while its feet
				# are in (16q, 16q + 16 + body height). BASIC_MAX kicks from the highest such
				# point, BASIC_MIN from the lowest (conservative).
				var body_h := 26 if mode == NORMAL else 12
				var kf := -1
				var rows := [y, y - 1, y - 2] if mode == NORMAL else [y, y - 1]
				for q in rows:
					if q < 0 or not (kick[idx(fx, q)] == 1 or (maxk and kickd[idx(fx, q)] == 1)):
						continue
					var lo := maxi(hi_feet, T * q + 1)
					var hi := mini(T * y + T, T * q + T + body_h - 1)
					if lo > hi:
						continue
					if pr.base == "min":
						kf = maxi(kf, hi)
					else:
						kf = lo if kf < 0 else mini(kf, lo)
				if kf < 0:
					continue
				# Climb the face to the top of its run (a ladder), kick from there.
				var lk := ladder_kick(mode, x, y, sd, pr)
				var cy: int = y
				if lk[1] >= 0 and lk[0] < y:
					cy = lk[0]
					kf = mini(kf, lk[1]) if pr.base == "max" else lk[1]
				var ck := (((cy * W + x) * 2 + (1 if sd > 0 else 0)) * 2) + mode
				if not out_contact.has(ck) or out_contact[ck][0] > kf:
					out_contact[ck] = [kf, srcid]
			# Expansion.
			var travel_next := maxf(0.0, (steps + 1) * T - allowance)
			var travel_now := maxf(0.0, steps * T - allowance)
			for dir in (5 if timed else 3):
				# dir 0: up (rise only) / down (fall only); 1, 2: left / right; 3, 4: the
				# diagonals up-or-down + left / right (timed BASIC_MIN only: a falling body
				# crosses a row and a column at once, both corner slots must be free).
				var ni: int
				var ny := y
				var vert := dir == 0 or dir >= 3
				var dxs := 0 if dir == 0 else (-1 if dir == 1 or dir == 3 else 1)
				if vert:
					ny = y - 1 if phase == RISE else y + 1
					if ny < 0 or ny >= H:
						continue
					# A body standing on a floor (a launch's own cell, walked off sideways)
					# never falls through it: a one-way or a hologram under the feet holds it
					# unless this launch drops through (thru, already excluded from is_stand).
					if phase == FALL and is_stand:
						continue
					if lift_hold and phase == FALL:
						continue
				var nx: int = x + dxs
				if nx < 0 or nx >= W:
					continue
				ni = ny * W + nx
				var n_skim := ft[ni] < 0 and skm[ni] >= 0
				if ft[ni] < 0 and not n_skim and not (has_thru and thru.has(ni)):
					continue
				if dir >= 3:
					var c1 := y * W + nx
					var c2 := ny * W + x
					if (ft[c1] < 0 and skm[c1] < 0 and not (has_thru and thru.has(c1))) or (ft[c2] < 0 and skm[c2] < 0 and not (has_thru and thru.has(c2))):
						continue
				var tr: float = travel_now if dir == 0 else travel_next
				# Tables for the target cell (BASIC_MIN zone rule).
				var a_t := apex_t
				var f_t := fall_t
				var u_t := up_t
				var jm := jmax
				var ac := acap
				var at := acap + int(pr.h_margin)
				if zrule:
					var zc := zone[ni - W] if mode == NORMAL and ny >= 1 else zone[ni]
					if zc != zcode:
						a_t = apex_n
						f_t = fall_n
						u_t = up_n
						jm = jmax_n
						ac = acap_n
						at = acap_n + int(pr.h_margin)
				var hlow := feet0 - (T * ny + T)
				if n_skim:
					hlow = feet0 - (T * ny + T - skim_low)
				# Horizontal step on the MIN clock (the first step is edge to edge: free).
				# Two clocks: E = time of the last event (row or column crossing), Eh = time of
				# the last column crossing. Columns are crossed at most every 16 px / v, rows at
				# the profile's earliest arrival; every crossing must fit the row's window.
				var horiz: bool = dir != 0
				var E2 := E
				var Eh2 := Eh
				if horiz and timed:
					var pace := int(ceil(step_f)) if steps + 1 > int(allowance / T) else 0
					# A kick pushes away from the face for wall_kick_lock: the first crossing
					# back toward the face's side pays the push and the return.
					if kind == "kick" and Eh == 0 and dxs == kside:
						pace += kick_back_f
					E2 = maxi(E, Eh + pace)
				var ph := phase
				var d2 := duck
				if phase == RISE:
					if hlow > ac:
						continue
					if vert and duck > lip_max:
						continue
					if horiz:
						var headblk := (y < 2 or not _free(x, y - 2)) if mode == NORMAL else (y < 1 or not _free(x, y - 1))
						d2 = mini(duck + (1 if headblk else 0), DUCKS - 1)
					if d2 > lip_max:
						# Pressed under a ceiling longer than a lip pass: the jump has bonked.
						# A sideways step is now part of the fall from A; no more rising.
						if vert:
							continue
						ph = FALL
				if ph == RISE:
					if timed and n_skim and horiz:
						# Entering a skim cell sideways: the feet must already be above the strip.
						E2 = maxi(E2, int(ceil(_up(u_t, a_t, hlow, jm, flight) * fps - 0.001)))
					var htop := feet0 - (ft[ni] if ft[ni] >= 0 else (skm[ni] if n_skim else T * ny))
					var A2 := maxi(A, mini(htop, at))
					# A lip pass (BASIC_MAX, lip_max columns pressed under an overhang) is the
					# measured expert sequence (kick lower, rise under the lip, touch its tip):
					# its first lip_max + 1 columns are not timed here.
					var lip_pass: bool = d2 > 0 and steps + (1 if horiz else 0) <= lip_max + 1
					if timed:
						if vert:
							E2 = maxi(E2, int(ceil(_up(u_t, a_t, hlow, jm, flight) * fps - 0.001)))
						if E2 > int(floor(_tup(a_t, mini(htop, at), jm, flight) * fps + 0.001)):
							continue
						if horiz:
							Eh2 = E2
					elif not lip_pass and tr > v * maxf(0.0, _tup(a_t, mini(htop, ac), jm, flight)) + rise_slack:
						continue
					_push(buckets, steps + (1 if horiz else 0), ((ni * 2 + RISE) * DUCKS + d2) * 2 + mode, A2, E2, Eh2, fid, srcid, key, trace, timed)
				else:
					if n_skim and A < hlow:
						continue
					var d := clampi(A - hlow, 0, f_t.size() - 1)
					if timed:
						if vert:
							var htop2 := feet0 - (ft[ni] if ft[ni] >= 0 else (skm[ni] if n_skim else T * ny))
							var dd := clampi(A - htop2, 0, f_t.size() - 1)
							E2 = maxi(E2, int(ceil((_up(u_t, a_t, A, jm, flight) + f_t[dd]) * fps - 0.001)))
						# Core: the flight time not spent rising to A, or Drive / Nova (no flight).
						var core_s := maxf(maxf(0.0, flight_s - maxf(0.0, float(A - jm)) / flight_v), special_s if A <= jm else 0.0)
						if E2 > int(floor((_tup(a_t, A, jm, flight) + hold_eff + core_s + f_t[d]) * fps + 0.001)):
							continue
						if horiz:
							Eh2 = E2
					elif tr > v * maxf(0.0, _tup(a_t, A, jm, flight) + hold + f_t[d]) + bonus:
						continue
					_push(buckets, steps + (1 if horiz else 0), ((ni * 2 + FALL) * DUCKS) * 2 + mode, A, E2, Eh2, fid, srcid, key, trace, timed)
			if phase == RISE:
				# turn into the fall
				_push(buckets, steps, ((ci * 2 + FALL) * DUCKS) * 2 + mode, A, E, Eh, fid, srcid, key, trace, timed)
		steps += 1
	for tc in touch_list:
		touch[tc] = true
	var res := {"land": out_land, "contact": out_contact, "lift": out_lift, "touch": touch}
	if trace:
		res["par"] = trace_par
		res["fid"] = fid
	return res


## Some end of a floor launch's sources (a row of cells) runs off into a free body slot.
func _coyote_end(sources: Array, mode: int) -> bool:
	var ft: PackedInt32Array = ftop[mode]
	var have := {}
	for s in sources:
		have[s] = true
	for s in sources:
		for dx in [-1, 1]:
			var nb := Vector2i(s.x + dx, s.y)
			if have.has(nb) or not inside(nb.x, nb.y):
				continue
			if ft[idx(nb.x, nb.y)] >= 0 and leth[idx(nb.x, nb.y)] == 0:
				return true
	return false


func maxk_launch(pr: Dictionary, kind: String) -> bool:
	return pr.base == "max" and kind == "jump"


func v_launch(pr: Dictionary, mode: int) -> float:
	return (pr.v_air if mode == NORMAL else maxf(pr.v_air, float(metrics.constants.mini_walk))) * pr.v_scale


## Horizontal px a coyote jump gains (see flood): ceil(coyote_time * fps) frames at v.
func coyote_px(v: float) -> float:
	var fps := float(metrics.constants.fps)
	return v * ceilf(float(metrics.constants.get("coyote_time", 0.0)) * fps - 0.001) / fps


## Some source of a floor launch stands on a safe floor: plain solid (not crumble, mover,
## hologram, one-way or electric floor), where 2.5 s of standing refills the core.
func _safe_floor_any(sources: Array) -> bool:
	for s in sources:
		if not inside(s.x, s.y + 1):
			continue
		var fi := idx(s.x, s.y + 1)
		if blk[fi] == 1 and crum[fi] == 0 and leth[idx(s.x, s.y)] == 0 and Glyphs.role(g(s.x, s.y + 1)) == "solid" and g(s.x, s.y + 1) != "e":
			return true
	return false


## A falling body passes lift column `run` instead of being caught: BASIC_MAX only, a
## column no taller than the measured fall-through or a Brave Dive (an option, never
## forced). BASIC_MIN dives by the explicit straight-down edge of the lift node (reach()).
func _lift_pass(run: Dictionary, maxk: bool, phase: int, pr: Dictionary, fall_through: int) -> bool:
	if not maxk or phase != FALL:
		return false
	return run.bottom - run.top + 1 <= fall_through or pr.dive


## Feet row of the floor a Brave Dive from row `row` of lift column x lands on (straight
## down, through the updraft), or -1 when it ends in something lethal or off the map.
func _dive_landing(x: int, row: int, mode: int) -> int:
	for y in range(row, H):
		if not slot_ok(mode, x, y) or leth[idx(x, y)] == 1:
			return -1
		if stand(mode, x, y):
			return y
	return -1


## Earliest time the feet reach height h on the way up (BASIC_MIN clock): the full-hold
## jump table, above its apex Boost flight from the apex (the conservative order).
func _up(up_t: PackedFloat32Array, apex_t: PackedFloat32Array, h: int, jmax: int, flight: float) -> float:
	var hh := maxi(h, 0)
	if hh < up_t.size() and up_t[hh] < 900.0:
		return up_t[hh]
	if flight > 0.0:
		return _tup(apex_t, hh, jmax, flight)
	return 999.0


func _tup(apex_t: PackedFloat32Array, A: int, jmax: int, flight: float) -> float:
	if A <= jmax:
		return apex_t[maxi(A, 0)]
	return apex_t[jmax] + (A - jmax) / float(metrics.constants.flight_speed)


func _push(buckets: Array, s: int, key: int, A: int, E: int, Eh: int, fid: int, srcid: int, parent: int, trace: bool, timed: bool) -> void:
	A = clampi(A, 0, 511)
	E = clampi(E, 0, 2047)
	Eh = clampi(Eh, 0, 2047)
	if _stamp[key] == fid:
		if timed:
			# Keep a state that is higher (more time left) or earlier (more time to move).
			if _bestA[key] >= A and _bestE[key] <= E and _bestEh[key] <= Eh:
				return
			_bestA[key] = maxi(_bestA[key], A)
			_bestE[key] = mini(_bestE[key], E)
			_bestEh[key] = mini(_bestEh[key], Eh)
		else:
			# Dominated only by a recorded state at least as high (2 px slack) and no later.
			if _bestA[key] + 2 >= A and _bestS[key] <= s:
				return
			if A > _bestA[key] or s < _bestS[key]:
				_bestA[key] = A
				_bestS[key] = s
	else:
		_stamp[key] = fid
		_bestA[key] = A
		_bestS[key] = s
		_bestE[key] = E
		_bestEh[key] = Eh
	_src[key] = srcid
	_par[key] = parent
	while buckets.size() <= s:
		buckets.append(PackedInt64Array())
	buckets[s].append((key << SRC_BITS) | srcid)
	buckets[s].append((A << 22) | (Eh << 11) | E)


## Zone whose vertical table a launch uses. BASIC_MAX: the most generous zone within the
## launch's reach box; BASIC_MIN: the launch cell's own zone, normal if any column cell
## above it is normal (conservative).
func _launch_zone(l: Dictionary, pr: Dictionary) -> String:
	var s: Vector2i = l.sources[0]
	if pr.base == "min":
		var zc := zone[idx(s.x, s.y)] if inside(s.x, s.y) else 0
		if zc == 0 or zc == 3:
			return "normal"
		for yy in range(maxi(0, s.y - 6), s.y + 1):
			if zone[idx(s.x, yy)] != zc:
				return "normal"
		return "water" if zc == 1 else "lowg"
	var best := "normal"
	var rx := 14
	for src in l.sources:
		for yy in range(maxi(0, src.y - 14), mini(H, src.y + 14)):
			for xx in range(maxi(0, src.x - rx), mini(W, src.x + rx + 1)):
				var zc := zone[idx(xx, yy)]
				if zc == 2:
					return "lowg"
				if zc == 1:
					best = "water"
		break
	return best


## Cell path (body slot cells, launch to landing) of a traced flood.
func trace_path(res: Dictionary, landing_ci: int) -> Array:
	var out := []
	if not res.has("par") or not res.par.has(landing_ci):
		return out
	var key: int = res.par[landing_ci]
	var guard := 0
	while key >= 0 and guard < 4000:
		guard += 1
		var rest := (key >> 1) / DUCKS
		var ci := rest >> 1
		var c := Vector2i(ci % W, ci / W)
		if out.is_empty() or out[out.size() - 1] != c:
			out.append(c)
		if _stamp[key] != res.fid:
			break
		key = _par[key]
	out.reverse()
	return out


# --- segments ------------------------------------------------------------------------------------

## Per body mode: segment id per stand cell (-1 none) and the cells of each segment.
var seg_of := [PackedInt32Array(), PackedInt32Array()]
var seg_cells := [[], []]


## The lift run a body in slot (x, y) is inside (feet or head row in an updraft), or -1.
func lift_at(mode: int, x: int, y: int) -> int:
	if not inside(x, y):
		return -1
	if zone[idx(x, y)] == 3:
		return lift_of[idx(x, y)]
	if mode == NORMAL and y >= 1 and zone[idx(x, y - 1)] == 3:
		return lift_of[idx(x, y - 1)]
	return -1


## Floor runs a body can walk and take off from (the foot of an updraft is none: it lifts).
func build_segments() -> void:
	for mode in [NORMAL, MINI]:
		var so := PackedInt32Array()
		so.resize(W * H)
		so.fill(-1)
		var cells := []
		for y in H:
			var x := 0
			while x < W:
				if stand(mode, x, y) and lift_at(mode, x, y) < 0:
					# A crumble run under the feet is its own segment (BASIC_MIN times it).
					var fc := _floor_crum(x, y)
					var run := []
					while x < W and stand(mode, x, y) and lift_at(mode, x, y) < 0 and _floor_crum(x, y) == fc:
						so[idx(x, y)] = cells.size()
						run.append(Vector2i(x, y))
						x += 1
					cells.append(run)
				else:
					x += 1
		seg_of[mode] = so
		seg_cells[mode] = cells


func _floor_crum(x: int, y: int) -> int:
	return crum[idx(x, y + 1)] if y + 1 < H else 0


## BASIC_MIN on a crumble run (it falls `delay` s after it is stood on): the number of
## cells a body that steps on at one end can still take off from (dash from the run's
## edge, 2 frames of margin; the body's centre starts about 14 px before the first cell's
## centre).
func crumble_reach(cid: int, pr: Dictionary) -> int:
	var delay := float(crumbles[cid].delay)
	var v: float = pr.v_air * pr.v_scale
	var px := (delay - float(pr.t_margin)) * v - 14.0
	return maxi(1, int(floor(px / T)) + 1)


## BASIC_MIN walk edge (x, y) -> (x + dx, y) over crumble: only the first `crumble_reach`
## cells from the end it entered by, and off the far end only if the whole run fits.
func _crumble_walk_ok(x: int, y: int, dx: int, pr: Dictionary) -> bool:
	var fc := _floor_crum(x, y)
	if fc == 0:
		return true
	var r: Rect2i = crumbles[fc - 1].rect
	var kc := crumble_reach(fc - 1, pr)
	var tc := _floor_crum(x + dx, y)
	var walked := (x + dx - r.position.x) if dx > 0 else (r.end.x - 1 - (x + dx))
	if tc == fc:
		return walked < kc
	return walked <= kc


# --- global search -------------------------------------------------------------------------------

## Node ids: stand cell mode*N + ci; contact 2N + ((ci*2+side)*2+mode); lift 6N +
## ((run*H + entry row)*2 + mode). A lift node is a body riding one run that entered it at
## that row: it leaves at that row or above, never lower (an updraft is not descended).
func nid_stand(mode: int, ci: int) -> int:
	return mode * W * H + ci


func node_kind(nid: int) -> String:
	var n := W * H
	if nid < 2 * n:
		return "stand"
	if nid < 6 * n:
		return "contact"
	return "lift"


## {cell: Vector2i, mode: int} of a node (contacts: the body cell; lifts: the entry cell).
func node_cell(nid: int) -> Dictionary:
	var n := W * H
	if nid < 2 * n:
		var ci := nid % n
		return {"cell": Vector2i(ci % W, ci / W), "mode": nid / n}
	if nid < 6 * n:
		var k := nid - 2 * n
		var ci := k >> 2
		return {"cell": Vector2i(ci % W, ci / W), "mode": k & 1, "side": 1 if ((k >> 1) & 1) else -1}
	var k := nid - 6 * n
	var lid := (k >> 1) / H
	var row := (k >> 1) % H
	var run: Dictionary = lift_runs[lid]
	return {"cell": Vector2i(run.x, row), "mode": k & 1, "lift": lid, "entry": row}


func nid_lift(lid: int, row: int, mode: int) -> int:
	return 6 * W * H + (lid * H + row) * 2 + mode


var _flood_cache := {}
var _touch_acc := {}
var flood_count := 0
var pops := 0


var _merged := {}


func _cached_flood(key: String, l: Dictionary, pr: Dictionary) -> Dictionary:
	var r: Dictionary
	if _flood_cache.has(key):
		r = _flood_cache[key]
	else:
		r = flood(l, pr)
		flood_count += 1
		var x0 := W
		var y0 := H
		var x1 := -1
		var y1 := -1
		for ti in r.touch:
			var tx: int = ti % W
			var ty: int = ti / W
			x0 = mini(x0, tx); x1 = maxi(x1, tx); y0 = mini(y0, ty); y1 = maxi(y1, ty)
		for s in l.sources:
			x0 = mini(x0, s.x); x1 = maxi(x1, s.x); y0 = mini(y0, s.y); y1 = maxi(y1, s.y)
		r["bbox"] = Rect2i(x0 - 2, y0 - 3, x1 - x0 + 5, y1 - y0 + 6)
		_flood_cache[key] = r
	if not _merged.has(key):
		_merged[key] = true
		for ti in r.touch:
			_touch_acc[ti] = true
	return r


## Drops cached floods whose region saw a cell change between two grid builds.
func _invalidate(before: Dictionary) -> void:
	var changed := []
	for name in ["blk", "std", "kick", "leth", "owf", "zone"]:
		var a: PackedByteArray = before[name]
		var b: PackedByteArray = get(name)
		for i in a.size():
			if a[i] != b[i]:
				changed.append(Vector2i(i % W, i / W))
	var ca: PackedInt32Array = before.crum
	for i in ca.size():
		if ca[i] != crum[i]:
			changed.append(Vector2i(i % W, i / W))
	if changed.is_empty():
		return
	for k in _flood_cache.keys():
		var bb: Rect2i = _flood_cache[k].bbox
		for c in changed:
			if bb.has_point(c):
				_flood_cache.erase(k)
				break


func _snapshot() -> Dictionary:
	return {"blk": blk.duplicate(), "std": std.duplicate(), "kick": kick.duplicate(), "leth": leth.duplicate(),
			"owf": owf.duplicate(), "zone": zone.duplicate(), "crum": crum.duplicate()}


static func sig_of(pr: Dictionary) -> String:
	return "%s|%.1f|%.1f|%d|%.3f|%.1f|%.1f|%s|%.1f|%s|%s|%.3f|%.2f|%.1f|%s|%s|%s|%s|%s|%.3f|%.1f" % [pr.base, pr.v_air, pr.allowance,
			pr.lip_max, pr.hold, pr.bonus, pr.strike, pr.glide, pr.flight_px, pr.dive, pr.crawl, pr.t_margin,
			pr.v_scale, pr.h_margin, pr.crush, pr.crush_los, ",".join(pr.shots), pr.drill, str(pr.plug),
			float(pr.get("flight_s", 0.0)), float(pr.get("special_px", 0.0))]


## Reachability of one profile from `starts` (stand cells, NORMAL body) on the current
## grid. Returns {dist: {nid: cost}, par: {nid: [prev nid, edge info]}, kick: {contact nid:
## feet px}}.
## `pen` (optional) is an extra cost for an edge into a stand or contact node, given its
## edge info:
## a large one per broken design limit makes the search find the route with the fewest
## limit breaks first (checks 8-9 read the required route that way).
func reach(pr: Dictionary, starts: Array, crawl := false, adj = null, stop := {}, stop_all := {}, ban := {}, pen := Callable()) -> Dictionary:
	var sig := sig_of(pr)
	var n := W * H
	var dist := {}
	var par := {}
	var kickf := {}
	var done := {}
	var got_all := {}
	var buckets := [[]]
	for s in starts:
		if stand(NORMAL, s.x, s.y) and lift_at(NORMAL, s.x, s.y) < 0:
			var nid := nid_stand(NORMAL, idx(s.x, s.y))
			dist[nid] = 0
			par[nid] = [-1, {"kind": "start", "to": s}]
			buckets[0].append(nid)
	var cost := 0
	while cost < buckets.size():
		var b: Array = buckets[cost]
		var bi := 0
		while bi < b.size():
			var nid: int = b[bi]
			bi += 1
			var kind := node_kind(nid)
			if dist.get(nid, 1 << 30) < cost:
				continue
			if stop.has(nid):
				return {"dist": dist, "par": par, "kick": kickf, "stopped": nid}
			if stop_all.has(nid) and not got_all.has(nid):
				got_all[nid] = true
				if got_all.size() == stop_all.size():
					return {"dist": dist, "par": par, "kick": kickf, "stopped": nid}
			if done.has(nid):
				if kind == "contact" and kickf[nid] < done[nid] - 1:
					pass
				else:
					continue
			var edges := []   # [target nid, cost, info, extra]
			if kind == "stand":
				done[nid] = 1
				var mode := nid / n
				var ci := nid % n
				var x := ci % W
				var y := ci / W
				var min_crum: bool = pr.base == "min"
				for dx in [-1, 1]:
					if stand(mode, x + dx, y) and (not min_crum or _crumble_walk_ok(x, y, dx, pr)):
						# Walking into the foot of an updraft: it lifts the body (a lift node).
						var wl := lift_at(mode, x + dx, y)
						if wl >= 0:
							edges.append([nid_lift(wl, y, mode), 1, {"kind": "walk>lift", "from": Vector2i(x, y), "to": Vector2i(x + dx, y)}, y])
						else:
							edges.append([nid_stand(mode, ci + dx), 1, {"kind": "walk", "from": Vector2i(x, y), "to": Vector2i(x + dx, y)}])
				if crawl:
					var other := 1 - mode
					if stand(other, x, y):
						edges.append([nid_stand(other, ci), 2, {"kind": "morph", "from": Vector2i(x, y), "to": Vector2i(x, y)}])
				var sid: int = seg_of[mode][ci]
				if sid < 0:
					continue
				var cells: Array = seg_cells[mode][sid]
				if min_crum and _floor_crum(x, y) > 0:
					# BASIC_MIN takes off from a crumble cell only where it stands.
					cells = [Vector2i(x, y)]
				var segkey := "%d/%d/%d/%d|%s" % [mode, cells[0].x, y, cells.size(), sig]
				var fl := _cached_flood("seg" + segkey, {"sources": cells, "feet0": T * y + T, "kind": "jump",
						"mode": mode, "phase": RISE}, pr)
				_edges_from(fl, cells, ci, mode, edges, "jump")
				var drops := _drop_sets(cells)
				for dk in drops:
					var dl: Dictionary = drops[dk]
					var fd := _cached_flood("drop%s/%s" % [dk, segkey], {"sources": dl.sources, "feet0": T * y + T,
							"kind": "drop", "mode": mode, "phase": FALL, "pass": dl.pass}, pr)
					_edges_from(fd, dl.sources, ci, mode, edges, "drop")
				var fc := _floor_crum(x, y)
				if min_crum and fc > 0:
					# The run falls while the body is in the air: no landing back on it.
					edges = edges.filter(func(e): return e[2].kind == "walk" or e[2].kind == "morph" \
							or node_kind(e[0]) != "stand" or _floor_crum((e[0] % n) % W, (e[0] % n) / W) != fc)
			elif kind == "contact":
				var kf: int = kickf[nid]
				done[nid] = kf
				var info := node_cell(nid)
				var c: Vector2i = info.cell
				var fl := _cached_flood("kick%d/%d|%s" % [nid, kf, sig], {"sources": [c], "feet0": kf, "kind": "kick",
						"mode": info.mode, "phase": RISE, "side": info.side}, pr)
				_edges_from(fl, [c], idx(c.x, c.y), info.mode, edges, "kick")
			else:
				var info := node_cell(nid)
				var lid: int = info.lift
				var run: Dictionary = lift_runs[lid]
				var entry: int = info.entry
				done[nid] = entry
				if pr.dive and pr.base == "min":
					# Brave Dive (BASIC_MIN + IX_BRAVE): straight down the column to its floor,
					# ignoring the updraft (player.gd SPECIAL skips _process_move; measured).
					# It lands on the column's floor; a direction held through the dive steps it
					# out beside the column before the updraft takes it back (measured).
					var dv := _dive_landing(run.x, entry, info.mode)
					var outs := []
					if dv >= 0 and lift_at(info.mode, run.x, dv) < 0:
						outs.append(run.x)
					elif dv >= 0 and bool(metrics.measured.get("brave_dive_steps_out", false)):
						for ddx in [-1, 1]:
							if stand(info.mode, run.x + ddx, dv) and lift_at(info.mode, run.x + ddx, dv) < 0:
								outs.append(run.x + ddx)
					for ox in outs:
						edges.append([nid_stand(info.mode, idx(ox, dv)), dv - entry + 3, {"kind": "dive",
								"from": Vector2i(run.x, entry), "to": Vector2i(ox, dv)}])
				for q in range(run.top, entry + 1):
					var c := Vector2i(run.x, q)
					# Held jump rides the feet to 2 px above the column's top (measured); BASIC_MIN
					# keeps a few px of margin.
					var f0: int = T * q + 13
					if q == run.top:
						# Riding with jump held, the feet reach the column's top edge (measured).
						f0 = T * q + (4 if pr.base == "min" else 0) - int(metrics.measured.get("lift_top_px_above_run_held", 2.0))
					var fl := _cached_flood("lift%d/%d/%d|%s" % [lid, q, info.mode, sig], {"sources": [c],
							"feet0": f0, "kind": "lift", "mode": info.mode, "phase": RISE, "own_lift": lid, "own_row": q}, pr)
					_edges_from(fl, [c], idx(c.x, c.y), info.mode, edges, "lift")
			if not ban.is_empty():
				edges = edges.filter(func(e): return not ban.has("%d>%d" % [nid, e[0]]))
			if adj != null:
				var lst: Array = adj.get(nid, [])
				for e in edges:
					lst.append(e[0])
				adj[nid] = lst
			for e in edges:
				var tn: int = e[0]
				var nc: int = cost + maxi(1, int(e[1]))
				var tk := node_kind(tn)
				if pen.is_valid() and tk != "lift":
					nc += int(pen.call(e[2]))
				var improved := false
				if tk == "contact":
					var kf2: int = e[3]
					if not kickf.has(tn) or kickf[tn] > kf2 + 1:
						kickf[tn] = kf2
						improved = done.has(tn)
				if not improved and dist.has(tn) and dist[tn] <= nc:
					continue
				if not dist.has(tn) or dist[tn] > nc:
					dist[tn] = nc
					par[tn] = [nid, e[2]]
				else:
					nc = maxi(nc, dist[tn])
				while buckets.size() <= nc:
					buckets.append([])
				buckets[nc].append(tn)
		cost += 1
	return {"dist": dist, "par": par, "kick": kickf}


## Graph edges of a flood leaving source cell `ci` (only edges whose best source is that
## cell, so the walk to the take-off cell belongs to the route).
func _edges_from(fl: Dictionary, sources: Array, ci: int, mode: int, edges: Array, how: String) -> void:
	var n := W * H
	var x0 := ci % W
	var y0 := ci / W
	var multi := sources.size() > 1
	for lc in fl.land:
		var rec: Array = fl.land[lc]
		var src: Vector2i = sources[rec[2]]
		if multi and idx(src.x, src.y) != ci:
			continue
		var ly: int = lc / W
		edges.append([nid_stand(mode, lc), rec[0] + absi(ly - y0) + 3, {"kind": how, "from": src,
				"to": Vector2i(lc % W, ly), "steps": rec[0], "apex": rec[1]}])
	for ck in fl.contact:
		var rec: Array = fl.contact[ck]
		var src: Vector2i = sources[rec[1]]
		if multi and idx(src.x, src.y) != ci:
			continue
		var cc := Vector2i((ck >> 2) % W, (ck >> 2) / W)
		edges.append([2 * n + ck, absi(cc.x - x0) + absi(cc.y - y0) + 5, {"kind": how + ">kick", "from": src, "to": cc}, rec[0]])
	for lid in fl.lift:
		var rec: Array = fl.lift[lid]
		var src: Vector2i = sources[rec[1]]
		if multi and idx(src.x, src.y) != ci:
			continue
		var at: Vector2i = rec[0]
		edges.append([nid_lift(lid, at.y, mode), absi(at.x - x0) + absi(at.y - y0) + 3, {"kind": how + ">lift", "from": src, "to": at}, at.y])


## The route to node `target` as a list of steps {kind, from, to, node, node_kind, side,
## feet, mode} from the start (kind "start") to the target.
func route(res: Dictionary, target: int) -> Array:
	var out := []
	var nid := target
	var guard := 0
	while nid >= 0 and res.par.has(nid) and guard < 100000:
		guard += 1
		var p: Array = res.par[nid]
		var info: Dictionary = p[1].duplicate()
		var nc := node_cell(nid)
		info["node"] = nid
		info["node_kind"] = node_kind(nid)
		info["mode"] = nc.mode
		if nc.has("side"):
			info["side"] = nc.side
			info["feet"] = res.kick.get(nid, -1)
		if nc.has("lift"):
			info["lift"] = nc.lift
		out.append(info)
		nid = p[0]
	out.reverse()
	return out


## Cheapest reached node whose body overlaps any cell of `cells` (stand nodes first).
func node_touching(res: Dictionary, cells: Array, stand_only := false) -> int:
	var want := {}
	for c in cells:
		if inside(c.x, c.y):
			want[idx(c.x, c.y)] = true
	var best := -1
	var best_cost := 1 << 30
	for nid in res.dist:
		var k := node_kind(nid)
		if stand_only and k != "stand":
			continue
		if k == "lift":
			continue
		var nc := node_cell(nid)
		var c: Vector2i = nc.cell
		var hit: bool = want.has(idx(c.x, c.y)) or (nc.mode == NORMAL and c.y >= 1 and want.has(idx(c.x, c.y - 1)))
		if hit and res.dist[nid] < best_cost:
			best = nid
			best_cost = res.dist[nid]
	return best


## Drop-through launches of a segment: one per crumble run under it, one for its one-way
## cells. key -> {sources: [Vector2i], pass: {idx: true}}
func _drop_sets(cells: Array) -> Dictionary:
	var out := {}
	for c in cells:
		if c.y + 1 >= H:
			continue
		var fi := idx(c.x, c.y + 1)
		if crum[fi] > 0:
			if not crumble_through:
				continue
			var cid := crum[fi] - 1
			var k := "c%d" % cid
			if not out.has(k):
				var ps := {}
				var r: Rect2i = crumbles[cid].rect
				for xx in range(r.position.x, r.end.x):
					ps[idx(xx, r.position.y)] = true
				out[k] = {"sources": [], "pass": ps}
			out[k].sources.append(c)
		elif gho[fi] > 0:
			# A ghost floor (opened this life, BASIC_MAX) can be dropped through.
			var gid := gho[fi] - 1
			var k := "h" + str(ghost_keys[gid])
			if not out.has(k):
				var ps := {}
				for gi in ghost_cells[gid]:
					ps[gi] = true
				out[k] = {"sources": [], "pass": ps}
			out[k].sources.append(c)
		elif owf[fi] == 1:
			if not out.has("o"):
				out["o"] = {"sources": [], "pass": {}}
			out["o"].sources.append(c)
			out["o"].pass[fi] = true
	return out


## A fixed grid state for reading the map (lints, the replay): what a BASIC_MIN life had
## opened ({x: {rect}, g: {group}, c: {crumble}}, e.g. solve()'s final_state), nothing
## else: no ghosts, no forbidden or removed cells, fake walls as air. Builds the grid and
## the floor runs.
func apply_state(state := {}) -> void:
	broken = state.get("x", {}).duplicate()
	open_groups = state.get("g", {}).duplicate()
	open_crumbles = state.get("c", {}).duplicate()
	ghost_x = {}
	ghost_groups = {}
	ghost_crumbles = {}
	forbid = {}
	removed = {}
	x_always_solid = false
	fake_solid = false
	crumble_through = true
	build_grid()
	build_segments()


## Reachability with the fixpoint over switches, breakers, the crawler and respawn-0
## crumbles. opts: persist_open, open_groups (Array), forbid / removed ({idx: true}),
## x_solid, no_breakers, no_switches, no_crumble_drops, no_crumble_through, broken ({rect:
## true}, open for good), state ({x: {rect}, g: {group}, c: {crumble}}: opened earlier in
## this life; ghosts for BASIC_MAX, open for BASIC_MIN), fake_solid, all_starts, adj, stop
## (any node), stop_all (every node), ban ({"from>to": true} edges skipped), penalty
## (Callable(edge info) -> extra cost of an edge into a stand node), max_iter.
## Returns the reach (BASIC_MAX: the last iteration, a superset of the earlier ones;
## BASIC_MIN: the union of every iteration, first path wins) plus touch, log, broken /
## open_groups (everything opened), crawl, first_iter {nid: iteration that first reached
## it} and iter_state [{x, g, c}] (what was open when each iteration started).
func solve(pr: Dictionary, starts: Array, opts := {}) -> Dictionary:
	var maxk: bool = pr.base == "max"
	broken = opts.get("broken", {}).duplicate()
	open_groups = {}
	open_crumbles = {}
	ghost_x = {}
	ghost_groups = {}
	ghost_crumbles = {}
	forbid = opts.get("forbid", {})
	removed = opts.get("removed", {})
	x_always_solid = opts.get("x_solid", false)
	fake_solid = opts.get("fake_solid", false)
	if opts.get("persist_open", false):
		for grp in persist_groups:
			open_groups[grp] = true
	for grp in opts.get("open_groups", []):
		open_groups[grp] = true
	# What this life has opened: BASIC_MAX keeps it standable too (ghost).
	var ox: Dictionary = ghost_x if maxk else broken
	var og: Dictionary = ghost_groups if maxk else open_groups
	var oc: Dictionary = ghost_crumbles if maxk else open_crumbles
	var st: Dictionary = opts.get("state", {})
	for k in st.get("x", {}):
		ox[k] = st.x[k]
	for k in st.get("g", {}):
		og[k] = true
	for k in st.get("c", {}):
		oc[k] = true
	var crawl := false
	var res := {}
	var total := {"dist": {}, "par": {}, "kick": {}, "touch": {}}
	var first_iter := {}
	var first_par := {}
	var first_kick := {}
	var iter_state := []
	var log := []
	var want_adj: bool = opts.get("adj", false)
	if want_adj:
		total["adj"] = {}
	crumble_through = not opts.get("no_crumble_through", false)
	_flood_cache.clear()
	var snap := {}
	for it in int(opts.get("max_iter", 12)):
		iter_state.append({"x": ox.duplicate(), "g": og.duplicate(), "c": oc.duplicate()})
		build_grid()
		if not snap.is_empty():
			_invalidate(snap)
		snap = _snapshot()
		build_segments()
		if opts.get("all_starts", false):
			starts = []
			for yy in H:
				for xx in W:
					if stand(NORMAL, xx, yy):
						starts.append(Vector2i(xx, yy))
		_touch_acc = {}
		_merged = {}
		var adj = {} if want_adj else null
		# stop_all: stop once every listed node has been reached (in any iteration).
		var rest := {}
		for nid in opts.get("stop_all", {}):
			if not first_iter.has(nid):
				rest[nid] = true
		if it > 0 and opts.has("stop_all") and rest.is_empty():
			break
		res = reach(pr, starts, crawl, adj, opts.get("stop", {}), rest, opts.get("ban", {}), opts.get("penalty", Callable()))
		if adj != null:
			res["adj"] = adj
		var touch := _touch_acc
		for nid in res.dist:
			var info := node_cell(nid)
			var c: Vector2i = info.cell
			touch[idx(c.x, c.y)] = true
			if info.mode == NORMAL and c.y >= 1:
				touch[idx(c.x, c.y - 1)] = true
			if not first_iter.has(nid):
				first_iter[nid] = it
		res["touch"] = touch
		if not maxk:
			_merge_reach(total, res)
		else:
			# Witnesses show the first path that reached a node (often before any break).
			for nid in res.dist:
				if not first_par.has(nid):
					first_par[nid] = res.par[nid]
					if res.kick.has(nid):
						first_kick[nid] = res.kick[nid]
		var cur: Dictionary = res if maxk else total
		if res.has("stopped"):
			total["stopped"] = res.stopped
			break
		var changed := false
		if pr.crawl and not crawl and _copy_walker_reached(cur):
			crawl = true
			changed = true
			log.append("crawler: a walker can be copied")
		if not opts.get("no_switches", false):
			for grp in switches:
				if open_groups.has(grp) or og.has(grp):
					continue
				for c in switches[grp]:
					if cur.touch.has(idx(c.x, c.y)):
						og[grp] = true
						changed = true
						log.append("switch group %s fired at %s" % [grp, cell_text(c)])
						break
		if not opts.get("no_breakers", false) and not x_always_solid:
			for ri in x_rects.size():
				if broken.has(ri) or ox.has(ri):
					continue
				var how := can_break(ri, cur, pr)
				if how != "":
					ox[ri] = how
					changed = true
					log.append("cracked wall %s broken: %s" % [_rect_text(x_rects[ri]), how])
		if not opts.get("no_crumble_drops", false):
			for cid in crumbles.size():
				if open_crumbles.has(cid) or oc.has(cid) or float(crumbles[cid].respawn) > 0.0:
					continue
				var r: Rect2i = crumbles[cid].rect
				for xx in range(r.position.x, r.end.x):
					if cur.dist.has(nid_stand(NORMAL, idx(xx, r.position.y - 1))):
						oc[cid] = true
						changed = true
						log.append("respawn-0 crumble %s dropped" % _rect_text(r))
						break
		if not changed:
			break
	if not maxk:
		res = total
	res["log"] = log
	var all_x := broken.duplicate()
	for k in ghost_x:
		all_x[k] = ghost_x[k]
	res["broken"] = all_x
	var all_g := open_groups.duplicate()
	for k in ghost_groups:
		all_g[k] = true
	res["open_groups"] = all_g
	res["crawl"] = crawl
	res["first_iter"] = first_iter
	res["iter_state"] = iter_state
	res["final_state"] = {"x": ox.duplicate(), "g": og.duplicate(), "c": oc.duplicate()}
	if maxk:
		res["first_par"] = first_par
		res["first_kick"] = first_kick
	return res


## The first path that reached `target` (BASIC_MAX: earliest fixpoint iteration).
func first_route(res: Dictionary, target: int) -> Array:
	if not res.has("first_par"):
		return route(res, target)
	return route({"par": res.first_par, "kick": res.first_kick}, target)


## BASIC_MIN union of iterations: nodes keep the first path that reached them.
func _merge_reach(total: Dictionary, res: Dictionary) -> void:
	for nid in res.dist:
		if not total.dist.has(nid):
			total.dist[nid] = res.dist[nid]
			total.par[nid] = res.par[nid]
			if res.kick.has(nid):
				total.kick[nid] = res.kick[nid]
	for t in res.touch:
		total.touch[t] = true
	if res.has("adj") and total.has("adj"):
		for a in res.adj:
			var lst: Array = total.adj.get(a, [])
			for b in res.adj[a]:
				if not lst.has(b):
					lst.append(b)
			total.adj[a] = lst


static func cell_text(c: Vector2i) -> String:
	return "(%d,%d)" % [c.x, c.y]


static func _rect_text(r: Rect2i) -> String:
	return "(%d,%d)-(%d,%d)" % [r.position.x, r.position.y, r.end.x - 1, r.end.y - 1]


## ECHO's copy round (210 px, 2 hits) reaches a walker from a reached stand cell on its row.
func _copy_walker_reached(res: Dictionary) -> bool:
	for wc in walkers:
		for dx in range(-13, 14):
			var x: int = wc.x + dx
			var y: int = wc.y
			if not inside(x, y) or not res.dist.has(nid_stand(NORMAL, idx(x, y))):
				continue
			var clear := true
			for xx in range(mini(x, wc.x) + 1, maxi(x, wc.x)):
				if blk[idx(xx, y)] == 1 or (y >= 1 and blk[idx(xx, y - 1)] == 1):
					clear = false
					break
			if clear:
				return true
	return false


## Reached stand cells as [Vector2i, mode].
func reached_stands(res: Dictionary) -> Array:
	var out := []
	var n := W * H
	for nid in res.dist:
		if nid < 2 * n:
			out.append([Vector2i((nid % n) % W, (nid % n) / W), nid / n])
	return out


func is_reached_stand(res: Dictionary, c: Vector2i, mode := NORMAL) -> bool:
	return inside(c.x, c.y) and res.dist.has(nid_stand(mode, idx(c.x, c.y)))


## "" or how cracked rectangle `ri` can be broken from what `res` reached.
func can_break(ri: int, res: Dictionary, pr: Dictionary) -> String:
	var r: Rect2i = x_rects[ri]
	var px := Rect2(r.position.x * T, r.position.y * T, r.size.x * T, r.size.y * T)
	var br: Dictionary = metrics.breakers
	var maxmode: bool = pr.base == "max"
	var stands := reached_stands(res)
	if pr.crush:
		var cr: Dictionary = br.crush
		var ahead: float = float(cr.ahead_px) + float(cr.lunge_px)
		for s in stands:
			if s[1] != NORMAL:
				continue
			var c: Vector2i = s[0]
			var F := float(T * c.y + T)
			for f in [-1, 1]:
				var cx: float = c.x * T + (14.0 if f > 0 else 2.0)
				var box := Rect2(cx - float(cr.behind_px), F - float(cr.up_px), float(cr.behind_px) + ahead, float(cr.up_px))
				if f < 0:
					box.position.x = cx - ahead
				if box.intersects(px) and (not pr.crush_los or _los(c, r)):
					return "SABLE crush from %s" % cell_text(c)
	var bands := []   # [name, lo px above feet, hi px above feet, range px, jump extension px]
	var jump_ext: float = pr.jump_shot_rows * T if maxmode else 0.0
	for sname in pr.shots:
		var sh: Dictionary = br.shot[sname]
		bands.append([sname, float(sh.band[0]), float(sh.band[1]), float(sh.range_px), 0.0])
		bands.append([sname + " crouched", float(sh.crouch_band[0]), float(sh.crouch_band[1]), float(sh.range_px), 0.0])
		if maxmode:
			bands.append([sname + " from a jump", float(sh.band[0]), float(sh.band[1]), float(sh.range_px), jump_ext])
	if pr.drill:
		var dr: Dictionary = br.drill
		bands.append(["drill", float(dr.band[0]), float(dr.band[1]), float(dr.reach_px), 0.0])
		if maxmode:
			bands.append(["drill from a jump", float(dr.band[0]), float(dr.band[1]), float(dr.reach_px), jump_ext])
	if bands.is_empty():
		return ""
	var feet_list := []   # [cell, feet px]
	for s in stands:
		if s[1] == NORMAL:
			feet_list.append([s[0], T * s[0].y + T])
	if maxmode:
		for nid in res.kick:
			var info := node_cell(nid)
			if info.mode == NORMAL:
				feet_list.append([info.cell, int(res.kick[nid])])
	# Per row of the wall: the columns a horizontal shot along that row reaches it from.
	var lanes := {}   # row -> [[lo, hi, face_x], ...]
	for q in range(r.position.y, r.end.y):
		var ls := []
		var x := r.position.x - 1
		while x >= 0 and blk[idx(x, q)] == 0:
			x -= 1
		if x + 1 <= r.position.x - 1:
			ls.append([x + 1, r.position.x - 1, r.position.x])
		x = r.end.x
		while x < W and blk[idx(x, q)] == 0:
			x += 1
		if r.end.x <= x - 1:
			ls.append([r.end.x, x - 1, r.end.x - 1])
		lanes[q] = ls
	for b in bands:
		for fl in feet_list:
			var c: Vector2i = fl[0]
			var F: float = fl[1]
			var hi: float = b[2]
			if b[4] > 0.0:
				# From a jump: only as high as the shooter can rise through free cells.
				hi += minf(b[4], _headroom(c.x, F))
			var q0 := maxi(int(floor((F - hi) / T)), r.position.y)
			var q1 := mini(int(floor((F - b[1] - 0.01) / T)), r.end.y - 1)
			for q in range(q0, q1 + 1):
				for ln in lanes[q]:
					if c.x >= ln[0] and c.x <= ln[1] and absf((ln[2] - c.x) * T) <= b[3] + 8.0:
						return "%s at %s" % [b[0], cell_text(c)]
		# Flush ceiling plug (type J): the shot box reaches above a head pressed to it.
		var bkey: String = b[0].split(" ")[0]
		if pr.plug.get(bkey, false):
			var rise := float(metrics.measured.jump_full_px)
			for fl in feet_list:
				var c: Vector2i = fl[0]
				var F: float = fl[1]
				# First blocked row over the head, and the feet when the head presses it.
				var q := int(floor((F - 26.0 - 0.5) / T))
				while q >= 0 and _free(c.x, q):
					q -= 1
				if q < 0:
					continue
				var Fp := float(q * T + T) + 26.0
				if F - Fp > rise:
					continue
				for dx in [-1, 0, 1]:
					if inside(c.x + dx, q) and x_rect_of[idx(c.x + dx, q)] == ri and Fp - b[2] < float(q * T + T):
						return "%s into the ceiling plug at %s" % [b[0], cell_text(c)]
	return ""


## Free px above the head of a body in column x with its feet at F (up to 8 rows).
func _headroom(x: int, F: float) -> float:
	var head := F - 26.0
	var q := int(floor((head - 0.5) / T))
	var stop_q := q - 8
	while q >= 0 and q > stop_q and _free(x, q):
		q -= 1
	if q <= stop_q:
		return 999.0
	return maxf(0.0, head - float(q * T + T))


## A straight row or column of non-solid cells between the body (cell c) and rect r.
func _los(c: Vector2i, r: Rect2i) -> bool:
	for yy in range(r.position.y, r.end.y):
		for xx in range(r.position.x, r.end.x):
			if yy >= c.y - 4 and yy <= c.y:
				var ok := true
				for k in range(mini(c.x, xx) + 1, maxi(c.x, xx)):
					var ii := idx(k, yy)
					if blk[ii] == 1 and x_rect_of[ii] < 0:
						ok = false
						break
				if ok:
					return true
			if xx == c.x and yy < c.y:
				var ok := true
				for k in range(yy + 1, c.y):
					var ii := idx(xx, k)
					if blk[ii] == 1 and x_rect_of[ii] < 0:
						ok = false
						break
				if ok:
					return true
	return false
