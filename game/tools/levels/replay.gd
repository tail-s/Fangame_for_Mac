extends RefCounted
## Replay harness (BIBLE 4.4 check 1): drives the REAL player.gd (scripted input,
## headless, fixed 60 fps) through a stage along the BASIC_MIN route the planner found,
## one planner step at a time, and reports whether the boss trigger / goal fires.
##
## Each step is executed by a small closed-loop controller (walk to a cell, jump or run
## off toward a landing, climb a wall face by kicks, kick away to a landing, ride a lift).
## A step is first tried from where the previous one ended; if it lands elsewhere or dies,
## the player is put back where the body REALLY was when the step began (position,
## velocity, the mover it stood on, how deep it had ridden its lift: never a planned cell
## it did not reach) and the next input variant is tried (walk jump, jump-then-steer, dash
## jump, ...). Every such retry is counted and listed, so a green replay with retries says
## which edges are tight. A walk ends on the planned floor run, and a lift is left only at
## or above the height the updraft caught the body at.
##
## Enemies are removed and timed hazards (lasers, vents, electric floors) switched off:
## the replay proves the terrain route. Spikes, kill zones and pits still kill.

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Laser = preload("res://scripts/level/laser.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const T := 16.0

var tree: SceneTree
var lv
var p
var planner
var fired := ""
## Checkpoints the real body touched (checkpoint.gd `reached`), in order, as (x,y) texts.
var checkpoints_fired: Array = []
var log: Array = []
var retries := 0
var frames := 0
## Deepest feet (px) of the current lift ride (-INF while not riding one): an updraft is
## left at or above the height it caught the body at.
var _lift_low := -INF


func setup(scene_tree: SceneTree, path: String, stage_id: String, met: Dictionary, chars: Array,
		armor: String, start_feet: Vector2, pl) -> void:
	tree = scene_tree
	planner = pl
	lv = Level.new()
	lv.stage_id = stage_id
	lv.condition = func(req): return met.get(req, false)
	tree.root.add_child(lv)
	lv.load_from_file(path)
	lv.boss_triggered.connect(func(kind): fired = kind)
	if lv.goal != null:
		lv.goal.reached.connect(func(): fired = "goal")
	for cp in lv.checkpoints:
		var cell := Vector2i(int(floor(cp.position.x / T)), int(floor((cp.position.y - 1.0) / T)))
		cp.reached.connect(func(_pos): checkpoints_fired.append(_c(cell)))
	for c in lv.entities():
		if c.is_in_group("enemy"):
			c.queue_free()
		elif c.get_script() == Laser or c.get_script() == ElectricFloor:
			c.set_physics_process(false)
	p = Player.new()
	p.scripted = true
	p.position = start_feet - Vector2(0, 1)
	lv.add_child(p)
	p.env = lv
	p.kill_y = lv.pixel_size().y + 48.0
	p.setup_party(chars, 16)
	if chars[0] == "ix":
		p.apply_armor(armor)
	p.god_mode = false


func teardown() -> void:
	if is_instance_valid(lv):
		lv.queue_free()


## Debugging: print the body every few frames while step `trace_step` runs.
var trace_step := -1
var _cur_step := -1


func _frame() -> void:
	await tree.physics_frame
	frames += 1
	if _cur_step == trace_step and trace_step >= 0 and frames % 3 == 0:
		print("  f%d feet %s vel %s zone %s floor %s dead %s dir %d jump %s" % [frames, p.global_position.round(), p.velocity.round(),
				lv.zone_at(p.global_position - Vector2(0, 13)), p.is_on_floor(), _dead(), p.in_dir, p.in_jump])


func _feet() -> Vector2:
	return p.global_position


func _clear() -> void:
	p.in_dir = 0
	p.in_jump = false
	p.in_dash = false
	p.in_down = false
	p.in_shoot = false
	p.in_special = false


func _dead() -> bool:
	return p.state == Player.State.DEAD


## Puts the player back at `feet` with `vel` (a retry after a failed step).
func _teleport(feet: Vector2, vel := Vector2.ZERO) -> void:
	_clear()
	if _dead():
		p.state = Player.State.NORMAL
		for c in p.party:
			c.hp = c.max_hp
		p.hp = p.max_hp
		p.visual.visible = true
	p.state = Player.State.NORMAL
	p.position = feet - Vector2(0, 1)
	p.velocity = vel
	p.dash_momentum = false
	p.invuln_timer = 0.0
	await _frame()


func _settle(limit := 90) -> bool:
	for i in limit:
		if _dead():
			return false
		if p.is_on_floor() and absf(p.velocity.y) < 1.0:
			return true
		await _frame()
	return p.is_on_floor()


## Presses jump: released for one frame, then held.
func _press_jump() -> void:
	p.in_jump = false
	await _frame()
	p.in_jump = true


## Dash and jump pressed on the same frame with no direction: a vertical jump that keeps
## dash momentum (player.gd starts the dash, then _jump() reads state == DASH).
func _dash_jump_up() -> void:
	p.in_jump = false
	p.in_dash = false
	p.in_dir = 0
	await _frame()
	p.in_jump = true
	p.in_dash = true
	await _frame()
	p.in_dash = false


func _cell_x(c: Vector2i) -> float:
	return c.x * T + T / 2.0


func _stand_feet(c: Vector2i) -> Vector2:
	return Vector2(_cell_x(c), (c.y + 1) * T)


## The stand cell the player occupies (feet on a floor).
func _cell_now() -> Vector2i:
	var f := _feet()
	return Vector2i(floori(f.x / T), floori((f.y - 1.0) / T))


func _same_segment(a: Vector2i, b: Vector2i, mode: int) -> bool:
	if a == b:
		return true
	if not planner.inside(a.x, a.y) or not planner.inside(b.x, b.y):
		return false
	var sa: int = planner.seg_of[mode][planner.idx(a.x, a.y)]
	return sa >= 0 and sa == planner.seg_of[mode][planner.idx(b.x, b.y)]


## The mover the player stands on, or null.
func _mover_under():
	var pt := _feet() + Vector2(0, 2)
	for node in lv.get_children():
		if node.get_script() == Mover:
			var r := Rect2(node.position, node.rect.size)
			if r.grow(1.0).has_point(pt):
				return node
	return null


## Walks to the stand cell `to`; true only if the body ends on its floor run (or on the
## mover that sweeps it), not merely in its column after falling to a lower floor.
func walk_to(to: Vector2i, mode := 0) -> bool:
	var tx := _cell_x(to)
	# 1.2 px a frame at the slowest walk, plus time to wait for timed floors.
	var budget := int(absf(tx - _feet().x) / 1.2) + 900
	for i in budget:
		if _dead():
			return false
		var mv = _mover_under() if p.is_on_floor() else null
		if mv != null:
			# Riding: step off when a real floor is ahead toward the target, otherwise walk
			# only inside the platform and let it carry us.
			if absf(tx - _feet().x) < 3.0:
				p.in_dir = 0
				return _landed(to, mode)
			var dir := int(signf(tx - _feet().x))
			var probe := _feet() + Vector2(dir * 9.0, 3.0)
			var on_it := Rect2(mv.position, mv.rect.size).grow(1.0).has_point(probe)
			if not on_it and _physical_floor_at(probe):
				p.in_dir = dir
			else:
				var left: float = mv.position.x + 6.0
				var right: float = mv.position.x + mv.rect.size.x - 6.0
				var dm := clampf(tx, left, right) - _feet().x
				p.in_dir = 0 if absf(dm) < 2.0 else int(signf(dm))
			await _frame()
			continue
		var d := tx - _feet().x
		var on_crumble: bool = p.is_on_floor() and lv.cell_at(_feet() + Vector2(0, 2)) == "c"
		if absf(d) < (6.0 if on_crumble else 1.2):
			p.in_dir = 0
			p.in_dash = false
			# On a crumble the next step must leave at once (it falls 0.47 s after the first
			# touch); elsewhere let the body come to rest.
			if on_crumble:
				return _landed(to, mode)
			for k in 3:
				await _frame()
			if not p.is_on_floor():
				await _settle()
			return _landed(to, mode)
		p.in_dir = int(signf(d))
		# A timed floor ahead (mover sweep, hologram): wait at the edge until a body is there.
		if p.is_on_floor() and not _floor_ahead_ready(int(signf(d))):
			p.in_dir = 0
			await _frame()
			continue
		# Crumbling floor falls 0.47 s after it is stood on: dash across it, all the way to
		# the take-off cell (BASIC_MIN times crumble runs at dash speed).
		var under: String = lv.cell_at(_feet() + Vector2(0, 2))
		var crumble_ahead: bool = under == "c" or lv.cell_at(_feet() + Vector2(signf(d) * 12.0, 2)) == "c"
		p.in_dash = crumble_ahead and absf(d) > 6.0 and (i % 24) != 0
		await _frame()
	p.in_dir = 0
	p.in_dash = false
	return false


## A body (static solid, crumble, one-way, mover, solid hologram) is under `pt` now.
func _physical_floor_at(pt: Vector2) -> bool:
	var g: String = lv.cell_at(pt)
	if lv.is_solid(floori(pt.x / T), floori(pt.y / T)) or g in ["c", "-", "x"]:
		return true
	for node in lv.get_children():
		if node.get_script() == Mover and Rect2(node.position, node.rect.size).grow(1.0).has_point(pt):
			return true
		if node.get_script() == BlinkPlatform and node.solid:
			for r in node.rects:
				if r.has_point(pt):
					return true
	return false


## False while the floor just ahead of the body is a timed platform that is not there.
func _floor_ahead_ready(dir: int) -> bool:
	var f := _feet()
	var probe := Vector2(f.x + dir * 8.0, f.y + 3.0)
	var c := Vector2i(floori(probe.x / T), floori(probe.y / T))
	if not planner.inside(c.x, c.y) or planner.blk[planner.idx(c.x, c.y)] == 1:
		return true
	if planner.std[planner.idx(c.x, c.y)] == 0:
		return true   # no floor at all: a planned run-off, not a wait
	var under = _holo_under()
	for node in lv.get_children():
		if node.get_script() == Mover:
			if Rect2(node.position, node.rect.size).grow(1.0).has_point(probe):
				return true
		elif node.get_script() == BlinkPlatform:
			for r in node.rects:
				if r.has_point(probe):
					# Walking on along the hologram it stands on: waiting would only let it fade.
					return node == under or (node.solid and node._time_left_on() > 0.5)
	# A one-way or crumble floor ahead is physical; only sweeps / holograms wait.
	var g: String = lv.cell(c.x, c.y)
	return g == "-" or g == "c" or g == "#"


## The hologram the body stands on, or null.
func _holo_under():
	if not p.is_on_floor():
		return null
	var pt := _feet() + Vector2(0, 2)
	for node in lv.get_children():
		if node.get_script() == BlinkPlatform:
			for r in node.rects:
				if r.grow(1.0).has_point(pt):
					return node
	return null


## Before entering lift column `e.to.x` well below the body: fall in the air column beside
## it (on the approach side) first. An updraft catches a body the moment it enters, so
## entering early means entering high, and a planned exit below that height would be out
## of reach. The body only has to get as deep as the exit row (`exit_feet`), never deeper
## than the planned entry row (which may sit just over spikes).
func _fall_beside(e: Dictionary, exit_feet: float) -> void:
	if not e.has("from"):
		return
	var side := signi(e.from.x - e.to.x)
	var bx: int = e.to.x + side
	var entry_feet := minf(float((e.to.y + 1) * T) - 2.0, exit_feet + 12.0)
	if side == 0 or _feet().y >= entry_feet - 24.0:
		return
	if not planner.inside(bx, e.to.y) or planner.zone[planner.idx(bx, e.to.y)] == 3 or planner.blk[planner.idx(bx, e.to.y)] == 1:
		return
	var cx := _cell_x(Vector2i(bx, e.to.y))
	for i in 300:
		if _dead():
			return
		var f := _feet()
		# Steering one column across takes about 6 frames: start that early.
		if f.y + maxf(0.0, p.velocity.y) * 0.12 + 6.0 >= entry_feet:
			return
		if p.is_on_floor() and i > 6:
			return
		var d := cx - f.x
		p.in_dir = 0 if absf(d) < 2.0 else int(signf(d))
		await _frame()


## One airborne move toward the stand cell `to`. variant: walk | rise | dash | dashrise | off.
func air_to(to: Vector2i, variant: String, mode: int) -> bool:
	var tx := _cell_x(to)
	var tf := (to.y + 1) * T
	var dir := int(signf(tx - _feet().x))
	var jumped := false
	if variant == "dashrise" and p.is_on_floor():
		await _dash_jump_up()
		jumped = true
	elif variant.begins_with("dash"):
		p.in_dash = false
		p.in_dir = dir if dir != 0 else p.facing
		await _frame()
		p.in_dash = true
		await _frame()
	if jumped:
		pass
	elif variant == "off":
		# Walk (or keep walking) off the edge toward the target, no jump.
		for i in 120:
			p.in_dir = dir if dir != 0 else p.facing
			await _frame()
			if not p.is_on_floor():
				break
	elif p.is_on_floor():
		await _press_jump()
	var air := 0
	var plat := _platform(to)
	for i in 400:
		if _dead():
			return false
		var f := _feet()
		var rising: bool = p.velocity.y < -10.0
		var hold_h: bool = variant.ends_with("rise") and rising and f.y > tf - 2.0
		if plat.has("mover"):
			tx = plat.mover.position.x + plat.mover.rect.size.x / 2.0
		var d := tx - f.x
		p.in_dir = 0 if (hold_h or absf(d) < 2.0) else int(signf(d))
		if i > 2:
			p.in_dash = false if not variant.begins_with("dash") else p.in_dash
		await _frame()
		if not p.is_on_floor():
			air += 1
		elif air > 0 or i > 6:
			break
	_clear()
	if not await _settle():
		return false
	return _landed(to, mode)


## On the planned landing: its floor run, or (a mover's swept cell) on that mover at
## whatever height it is now.
func _landed(to: Vector2i, mode: int) -> bool:
	if _same_segment(_cell_now(), to, mode):
		return true
	var plat := _platform(to)
	return plat.has("mover") and _mover_under() == plat.mover


## Climbs the face on `side` beside cell `c` until the feet are at `kf` px or above.
func climb_to(c: Vector2i, side: int, kf: float, variant := "walk") -> bool:
	var lock := 0
	var col_x := _cell_x(c)
	var rising := false
	for i in 900:
		if _dead():
			return false
		var f := _feet()
		if p.is_on_floor() and f.y <= kf + 4.0 and absf(col_x - f.x) <= 12.0:
			# Already standing at the kick height by the face (a faster body can land on
			# the face's top corner): the next step leaves from here.
			return true
		if p.is_on_floor():
			# Jump (dash jump when far) toward the column beside the face; the "rise"
			# variants go straight up first (out from under a lip next to the face).
			var far := absf(col_x - f.x) > 40.0
			p.in_dir = int(signf(col_x - f.x)) if absf(col_x - f.x) > 2.0 else side
			if variant.ends_with("rise"):
				rising = true
				if variant.begins_with("dash"):
					await _dash_jump_up()
				else:
					p.in_dir = 0
					await _press_jump()
				await _frame()
				continue
			if far or variant.begins_with("dash"):
				p.in_dash = false
				await _frame()
				p.in_dash = true
				await _frame()
			await _press_jump()
			await _frame()
			p.in_dash = false
			continue
		if rising:
			if p.velocity.y < -60.0 and p.wall_dir != side:
				p.in_dir = 0
				p.in_jump = true
				await _frame()
				continue
			rising = false
		if p.wall_dir == side:
			if f.y <= kf + 4.0:
				return true
			if lock <= 0 and p.velocity.y > -200.0:
				p.in_dir = side
				await _press_jump()
				lock = 10
				await _frame()
				continue
		lock -= 1
		# Steer to the column beside the face, then press into it.
		p.in_dir = int(signf(col_x - f.x)) if absf(col_x - f.x) > 3.0 else side
		p.in_jump = true
		await _frame()
	return false


## From a wall contact: kick away and steer to the stand cell `to`.
func kick_to(to: Vector2i, side: int, variant: String, mode: int) -> bool:
	var tx := _cell_x(to)
	var tf := (to.y + 1) * T
	p.in_dash = variant.begins_with("dash")
	await _press_jump()
	var air := 0
	for i in 400:
		if _dead():
			return false
		var f := _feet()
		var rising: bool = p.velocity.y < -10.0
		var hold_h: bool = variant.ends_with("rise") and rising and f.y > tf - 2.0
		var d := tx - f.x
		if p.wall_lock_timer > 0.0:
			p.in_dir = -side
		else:
			p.in_dir = 0 if (hold_h or absf(d) < 2.0) else int(signf(d))
		await _frame()
		if not p.is_on_floor():
			air += 1
		elif air > 3:
			break
	_clear()
	if not await _settle():
		return false
	return _landed(to, mode)


## True while the body is in an updraft; keeps the deepest feet of the ride.
func _track_lift() -> bool:
	var in_lift: bool = lv.zone_at(_feet() - Vector2(0, 13)) == "lift"
	if in_lift:
		_lift_low = maxf(_lift_low, _feet().y)
	elif p.is_on_floor():
		_lift_low = -INF
	return in_lift


## Why the last ride_lift failed ("" when it did not fail on the catch rule).
var lift_fail := ""


## Steers into lift column `x` and rides it up until the feet reach `row_feet` px. Fails
## when that height is below where the updraft caught the body (an updraft is never
## descended; the planner leaves a lift only at or above its entry row).
func ride_lift(x: int, row_feet: float) -> bool:
	var cx := x * T + T / 2.0
	lift_fail = ""
	for i in 600:
		if _dead():
			return false
		var f := _feet()
		var d := cx - f.x
		# Inside the updraft: stop steering (the column catches the body; steering on
		# toward the planned column only carries it deeper over what lies below).
		var in_lift := _track_lift()
		p.in_dir = 0 if absf(d) < (8.0 if in_lift else 2.0) else int(signf(d))
		p.in_jump = true
		if p.is_on_floor() and i % 20 == 0:
			await _press_jump()
		# Riding, the body may leave at any height between the deepest point the updraft let
		# it sink to and the top; a planned exit below that point is not reachable.
		var riding := _lift_low > -INF
		var deep_enough := riding and _lift_low + 8.0 >= row_feet
		if riding and in_lift and p.velocity.y < 0.0 and not deep_enough:
			lift_fail = "the planned exit (feet %d px) is below where the updraft caught the body (deepest feet %d px)" % [int(row_feet), int(_lift_low)]
			return false
		if deep_enough and f.y <= row_feet + 4.0 and (absf(d) < 6.0 or (in_lift and absf(d) < 12.0)):
			return true
		await _frame()
	return false


## Runs `route` (planner.route()) and reports {ok, retries, steps, log, fired}.
func run(route: Array, goal_cells: Array) -> Dictionary:
	await _frame()
	await _settle()
	var i := 0
	var n := route.size()
	while i < n:
		var e: Dictionary = route[i]
		_cur_step = i
		var kind: String = e.kind
		var mode: int = e.get("mode", 0)
		if kind == "start":
			i += 1
			continue
		if mode != 0 or kind == "morph":
			log.append("step %d %s: crawler steps are not replayed" % [i, kind])
			return _result(false, i)
		if kind == "walk":
			var last := i
			while last + 1 < n and route[last + 1].kind == "walk":
				last += 1
			if not await walk_to(route[last].to, mode):
				log.append("step %d walk to %s failed (the body ended at %s)" % [i, _c(route[last].to), _c(_cell_now())])
				return _result(false, i)
			i = last + 1
			continue
		var prev: Dictionary = route[i - 1]
		if prev.get("node_kind", "stand") != "lift":
			_lift_low = -INF   # not riding a lift at this step's start
		var ok := false
		var tries := []
		var target_kind: String = e.node_kind
		var launch: String = kind.split(">")[0]
		var variants := ["walk", "rise", "dash", "dashrise", "off"]
		# Long gaps want the dash first; a landing well above the take-off wants to rise
		# first (so the body clears the ledge's corner before steering over it).
		var far: bool = int(e.get("steps", 0)) >= 5
		var up: bool = e.has("from") and e.has("to") and e.to.y <= e.from.y - 2
		if far and up:
			variants = ["dashrise", "dash", "rise", "walk", "off"]
		elif far:
			variants = ["dash", "dashrise", "walk", "rise", "off"]
		elif up:
			variants = ["rise", "walk", "dashrise", "dash", "off"]
		if launch == "kick":
			variants = variants.filter(func(s): return s != "off")
		elif launch == "lift" or launch == "drop":
			variants = ["walk", "rise"]
		# Where the body really is now: every retry starts from here.
		var snap := _snapshot()
		var why := ""
		for vi in variants.size():
			var v: String = variants[vi]
			if vi > 0:
				retries += 1
				await _restart_from(snap, prev)
			tries.append(v)
			if target_kind == "stand":
				if launch == "jump":
					await _wait_platforms(e.from, e.to)
					ok = await air_to(e.to, v, mode)
				elif launch == "kick":
					ok = await kick_to(e.to, prev.side, v, mode)
				elif launch == "lift":
					ok = await ride_lift(e.from.x, e.from.y * T + 13.0)
					if ok:
						if v == "rise":
							await ride_lift(e.from.x, (e.to.y + 1) * T - 4.0)
						ok = await _steer_land(e.to, mode)
				elif launch == "drop":
					ok = await _drop_to(e.to, v, mode)
			elif target_kind == "contact":
				if launch == "kick":
					# Kick off one face to reach another (or the same one higher up).
					p.in_dash = v.begins_with("dash")
					await _press_jump()
					for k in 8:
						await _frame()
				elif launch == "jump" and not p.is_on_floor():
					pass
				ok = await climb_to(e.to, e.side, float(e.feet), v)
			elif target_kind == "lift":
				var ex: int = e.to.x
				if launch == "jump" and p.is_on_floor():
					p.in_dir = int(signf(_cell_x(e.to) - _feet().x))
					if v.begins_with("dash") or absf(_cell_x(e.to) - _feet().x) > 64.0:
						p.in_dash = false
						await _frame()
						p.in_dash = true
						await _frame()
					await _press_jump()
					p.in_dash = false
				elif launch == "kick":
					await _press_jump()
				# Ride to the row the next step leaves from (or the top of the run).
				var exit_row: int = route[i + 1].from.y if i + 1 < n else int(e.to.y)
				await _fall_beside(e, exit_row * T + 13.0)
				ok = await ride_lift(ex, exit_row * T + 13.0)
			if not ok and lift_fail != "":
				why = lift_fail
			if ok:
				break
		if not ok:
			log.append("step %d %s %s->%s failed (tried %s)%s" % [i, kind, _c(e.get("from")), _c(e.get("to")), ",".join(tries), (": " + why) if why != "" else ""])
			return _result(false, i)
		if tries.size() > 1:
			log.append("step %d %s %s->%s needed variant %s" % [i, kind, _c(e.get("from")), _c(e.to), tries[tries.size() - 1]])
		i += 1
	# Last stretch: walk onto the trigger / goal if it has not fired yet.
	for k in 120:
		if fired != "":
			break
		if goal_cells.is_empty():
			break
		var g: Vector2i = goal_cells[0]
		var d := _cell_x(g) - _feet().x
		p.in_dir = 0 if absf(d) < 1.0 else int(signf(d))
		await _frame()
	for k in 4:
		await _frame()
	return _result(fired != "", n)


func _drop_to(to: Vector2i, variant: String, mode: int) -> bool:
	# Stand still until the crumble under the feet falls (or press down + jump on a
	# one-way platform), then steer to the landing.
	# On a one-way catwalk the floor never goes by itself: Down + jump (player.gd E5).
	if p.is_on_floor() and lv.has_method("drop_through") \
			and not lv.one_ways.filter(func(w): return w.carries(p.global_position - lv.global_position, 6.0)).is_empty():
		p.in_dir = 0
		p.in_down = true
		await _press_jump()
		for k in 4:
			await _frame()
		p.in_jump = false
		p.in_down = false
	for i in 90:
		if not p.is_on_floor():
			break
		p.in_dir = 0
		await _frame()
	return await air_to(to, "off" if variant == "walk" else "rise", mode) if p.is_on_floor() else await _steer_land(to, mode)


func _steer_land(to: Vector2i, mode: int) -> bool:
	var tx := _cell_x(to)
	for i in 400:
		if _dead():
			return false
		var d := tx - _feet().x
		p.in_dir = 0 if absf(d) < 2.0 else int(signf(d))
		await _frame()
		if p.is_on_floor():
			break
	_clear()
	if not await _settle():
		return false
	return _landed(to, mode)


const BlinkPlatform = preload("res://scripts/level/blink_platform.gd")
const Mover = preload("res://scripts/level/mover.gd")


## The hologram (BlinkPlatform) or mover whose body can be the floor of stand cell `c`.
func _platform(c: Vector2i) -> Dictionary:
	var pt := Vector2(_cell_x(c), (c.y + 1) * T + T / 2.0)
	for node in lv.get_children():
		if node.get_script() == BlinkPlatform:
			for r in node.rects:
				if r.grow(0.5).has_point(pt):
					return {"holo": node}
		elif node.get_script() == Mover:
			var r: Rect2 = node.rect
			var sweep := r.grow_individual(48.0 * absf(node.axis.x), 48.0 * absf(node.axis.y),
					48.0 * absf(node.axis.x), 48.0 * absf(node.axis.y))
			if sweep.grow(0.5).has_point(pt):
				return {"mover": node}
	return {}


## Before a jump between timed platforms: wait for a phase that lets the landing hold.
## Holograms: land on a solid one (same phase: leave with >= 0.85 s left; other phase:
## leave just before ours switches off). Movers: wait until the target mover is close.
func _wait_platforms(from: Vector2i, to: Vector2i) -> void:
	var src := _platform(from)
	var dst := _platform(to)
	var riding = _mover_under()
	if riding != null and (src.has("mover") or not src.has("holo")):
		# On a mover: ride until it is as close to the landing as it gets.
		var best := INF
		for k in 240:
			var dist := absf(_feet().x - _cell_x(to)) + absf(_feet().y - (to.y + 1) * T) * 0.5
			if dist > best + 0.5 and best < INF:
				break
			best = minf(best, dist)
			p.in_dir = 0
			await _frame()
	if dst.has("holo"):
		var d = dst.holo
		for k in 180:
			if src.has("holo") and src.holo != d:
				if src.holo._time_left_on() <= 0.35:
					break
			elif d.solid and d._time_left_on() >= 0.85:
				break
			elif src.has("holo") and src.holo == d:
				break
			p.in_dir = 0
			await _frame()
	elif dst.has("mover"):
		var mv = dst.mover
		var best := INF
		for k in 220:
			var mc: Vector2 = mv.position + mv.rect.size / 2.0
			var dist := absf(mc.x - _cell_x(to)) + absf(mv.position.y - (to.y + 1) * T)
			if dist < 10.0 or (dist > best + 0.5 and best < 40.0):
				break
			best = minf(best, dist)
			p.in_dir = 0
			await _frame()


## The body as it really is (a retry restarts from here, never from a planned cell).
func _snapshot() -> Dictionary:
	var on_floor: bool = p.is_on_floor()
	var holo = null
	if on_floor:
		var plat := _platform(_cell_now())
		if plat.has("holo"):
			holo = plat.holo
	return {"pos": _feet(), "vel": p.velocity, "floor": on_floor, "mover": _mover_under() if on_floor else null,
			"holo": holo, "lift_low": _lift_low}


## Back to snapshot `snap` (prev = the step that reached it).
func _restart_from(snap: Dictionary, prev: Dictionary) -> void:
	var pk: String = prev.get("node_kind", "stand")
	if pk == "stand" and snap.floor:
		if snap.mover != null and is_instance_valid(snap.mover):
			# It stood on that mover: back on the mover, where the mover is now.
			var mv = snap.mover
			await _teleport(Vector2(mv.position.x + mv.rect.size.x / 2.0, mv.position.y))
		else:
			if snap.holo != null and is_instance_valid(snap.holo):
				for k in 180:
					if snap.holo.solid and snap.holo._time_left_on() > 0.6:
						break
					await _frame()
			await _teleport(snap.pos)
		await _settle()
	else:
		# A wall contact or a lift ride: the same position and velocity.
		await _teleport(snap.pos, snap.vel)
	_lift_low = snap.lift_low


static func _c(v) -> String:
	if v is Vector2i:
		return "(%d,%d)" % [v.x, v.y]
	return "?"


## What fired, in the report's words.
static func fired_name(kind: String) -> String:
	return {"main": "boss trigger", "hidden": "hidden boss trigger", "goal": "goal"}.get(kind, kind)


func _result(ok: bool, step: int) -> Dictionary:
	return {"ok": ok, "step": step, "retries": retries, "log": log.duplicate(), "fired": fired, "frames": frames,
			"checkpoints": checkpoints_fired.duplicate()}
