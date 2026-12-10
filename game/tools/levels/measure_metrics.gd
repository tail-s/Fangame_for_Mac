extends SceneTree
## Step 0 of BIBLE 8.1: re-measures traversal on the current player.gd (scripted input,
## headless, fixed 60 fps) in small synthetic stages built by the real level.gd, and
## writes tools/level_metrics.json, which the level validator reads. A re-measure
## updates the validator, not its code.
##
##   godot --headless --fixed-fps 60 --path game -s res://tools/levels/measure_metrics.gd \
##       [-- --out=<path>] [--only=m_lift,m_zones]
##
## Method (refs/levels/abilities.md): place the player, drive the inputs frame by frame,
## record positions / landings / deaths. Searches try every jump-release frame where the
## bible's question is "can anyone do it". Section 8.1 step 0 items this script does not
## measure yet are written under "pending" with the bible's model values (the engine
## builds them since the level engine merged; tests/level_engine_test.gd checks them).

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const WeaponShot = preload("res://scripts/combat/weapon_shot.gd")
const ArmorData = preload("res://scripts/armor/armor_data.gd")
const Laser = preload("res://scripts/level/laser.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const T := 16.0

var out := {}
var _lv = null


func _initialize() -> void:
	InputSetup.register()
	_run.call_deferred()


# --- harness -----------------------------------------------------------------------------------

## A stage from rows (padded), everything but terrain and the probe removed.
func stage(rows: Array):
	if _lv != null and is_instance_valid(_lv):
		_lv.free()
	var w := 0
	for r in rows:
		w = maxi(w, (r as String).length())
	var padded := []
	for r in rows:
		padded.append((r as String).rpad(w, "#" if (r as String).begins_with("#") else "."))
	_lv = Level.new()
	_lv.stage_id = "measure"
	root.add_child(_lv)
	_lv.load_from_text("\n".join(padded))
	for c in _lv.entities():
		if c.is_in_group("enemy"):
			c.free()
		elif c.get_script() == Laser:
			c.set_physics_process(false)
	return _lv


func player(lv, cell: Vector2i, chars := ["ix"], armor := "neutral"):
	var p = Player.new()
	p.scripted = true
	p.position = Vector2(cell.x * T + T / 2.0, (cell.y + 1) * T - 1.0)
	lv.add_child(p)
	p.env = lv
	p.kill_y = lv.pixel_size().y + 48.0
	p.setup_party(chars, 16)
	if chars.has("ix"):
		p.apply_armor(armor)
	for i in 6:
		await physics_frame
	p.set_core(100.0)
	return p


func clear(p) -> void:
	p.in_dir = 0
	p.in_jump = false
	p.in_dash = false
	p.in_down = false
	p.in_shoot = false
	p.in_special = false
	p.in_tag = false


## Runs `prog(p, frame) -> bool` (false = stop) for up to n frames; returns frames run.
func drive(p, n: int, prog: Callable) -> int:
	for f in n:
		if not prog.call(p, f):
			return f
		await physics_frame
		if p.state == Player.State.DEAD:
			return -1
	return n


func dead(p) -> bool:
	return p.state == Player.State.DEAD


# --- measurements -----------------------------------------------------------------------------------

func flat_rows(h := 10) -> Array:
	var rows := []
	for i in h - 2:
		rows.append("#" + ".".repeat(78) + "#")
	rows.append("#".repeat(80))
	rows.append("#".repeat(80))
	return rows


func m_speeds() -> void:
	var sp := {"armor": {}}
	for who in [["ix", "neutral"], ["sable", ""], ["echo", ""], ["ix", "brave"], ["ix", "boost"], ["ix", "defense"],
			["ix", "ranger"], ["ix", "ultimate"]]:
		var lv = stage(flat_rows())
		var p = await player(lv, Vector2i(4, 7), [who[0]], who[1] if who[1] != "" else "neutral")
		var x0: float = p.position.x
		p.in_dir = 1
		for i in 60:
			await physics_frame
		var walk: float = (p.position.x - x0)
		clear(p)
		for i in 10:
			await physics_frame
		x0 = p.position.x
		var vmax := 0.0
		p.in_dir = 1
		p.in_dash = true
		await physics_frame
		var n := 0
		while p.state == Player.State.DASH and n < 120:
			vmax = maxf(vmax, absf(p.velocity.x))
			await physics_frame
			n += 1
		var dash: float = p.position.x - x0
		clear(p)
		var rec := {"walk": snappedf(walk, 0.1), "dash": snappedf(vmax, 0.1), "dash_px": snappedf(dash, 0.1)}
		if who[0] == "ix":
			sp.armor[who[1]] = rec
			if who[1] == "neutral":
				sp["ix"] = rec
		else:
			sp[who[0]] = rec
	out["speeds"] = sp


func m_jump() -> void:
	var lv = stage(flat_rows(14))
	var p = await player(lv, Vector2i(10, 11))
	var y0: float = p.position.y
	var top := y0
	var apex_f := 0
	p.in_jump = true
	for f in 60:
		await physics_frame
		if p.position.y < top:
			top = p.position.y
			apex_f = f + 1
	clear(p)
	for i in 40:
		await physics_frame
	# Tap: one frame of jump.
	var y1: float = p.position.y
	var top2 := y1
	p.in_jump = true
	await physics_frame
	p.in_jump = false
	for f in 40:
		await physics_frame
		top2 = minf(top2, p.position.y)
	out.measured["jump_full_px"] = snappedf(y0 - top, 0.01)
	out.measured["jump_apex_frames"] = apex_f
	out.measured["jump_tap_px"] = snappedf(y1 - top2, 0.01)


func m_kick() -> void:
	# Single wall: climb for 3 s with a closed-loop kick policy.
	var rows := []
	for i in 60:
		rows.append("#" + ".".repeat(20) + "#")
	rows.append("#".repeat(22))
	var lv = stage(rows)
	var p = await player(lv, Vector2i(19, 59))
	var y0: float = p.position.y
	var kicks := 0
	var lock := 0
	p.in_dir = 1
	var press := false
	for f in 180:
		lock -= 1
		if p.is_on_floor():
			p.in_jump = not p.in_jump
		elif p.wall_dir == 1 and lock <= 0 and p.velocity.y > -200.0:
			p.in_jump = false
			press = true
			lock = 10
		elif press:
			p.in_jump = true
			press = false
			kicks += 1
		p.in_dir = 1
		await physics_frame
	var climbed: float = y0 - p.position.y
	out.measured["wall_climb_px_per_s"] = snappedf(climbed / 3.0, 0.1)
	out.measured["wall_kicks_3s"] = kicks
	# One kick from a slide: the rise above the kick point.
	lv = stage(rows)
	p = await player(lv, Vector2i(19, 59))
	p.in_dir = 1
	p.in_jump = true
	for f in 14:
		await physics_frame
	p.in_jump = false
	while p.velocity.y < 0.0:
		await physics_frame
	for f in 6:
		await physics_frame
	var kick_y: float = p.position.y
	p.in_jump = true
	var top := kick_y
	for f in 40:
		p.in_dir = -1 if f < 6 else 0
		await physics_frame
		top = minf(top, p.position.y)
	out.measured["kick_rise_px"] = snappedf(kick_y - top, 0.01)


## Rows of a gap stage: walk row 13, floor rows 14-15, `air` rows of air above the walk
## row (rows 14 - air .. 13; 0 = open: 12 rows), side walls. `floor_kind` "spike": a '^'
## strip in the walk row over a flat floor (same-height lips); "pit": a hole through the
## floor rows (bottomless, the kill-zone analogue). The gap starts at column 20. Static so
## the validator test can check that a "ceilN" stage has N rows of air.
static func gap_rows(air: int, gap: int, floor_kind := "spike") -> Array:
	var rows := []
	for y in 14:
		var solid_above := y < 2 or (air > 0 and y < 14 - air)
		rows.append("#".repeat(70) if solid_above else "#" + ".".repeat(68) + "#")
	rows.append("#".repeat(70))
	rows.append("#".repeat(70))
	if floor_kind == "spike":
		var walk: String = rows[13]
		rows[13] = walk.substr(0, 20) + "^".repeat(gap) + walk.substr(20 + gap)
	else:
		for yy in [14, 15]:
			var r: String = rows[yy]
			rows[yy] = r.substr(0, 20) + ".".repeat(gap) + r.substr(20 + gap)
	return rows


## Widest gap crossed (same-height lips) with `air` rows of air above the walk row (0 =
## open air), trying every jump-release frame and every take-off point 1 px apart from 6 px
## past the edge back (the real body decides which ones survive the spikes or stay on the
## lip); kinds with "strike" also try the frame of the tag. Returns [holding jump, any
## release].
func gap_under(air: int, chars: Array, armor: String, kind: String, floor_kind := "spike") -> Array:
	var best_hold := 0
	var best_any := 0
	# Take-off points (centre x relative to the edge), 1 px apart, edge-perfect first.
	# Coyote take-offs (player.gd F8): run off the lip (dash held) and press jump 1..6 frames
	# after leaving the floor, still a full dash jump within coyote_time; encoded as
	# 100 + frames (review round 4: the take-off is then 14-20 px past the lip).
	var offs: Array = []
	for k in 19:
		offs.append(6.0 - k)
	offs.append_array([-15.0, -18.0])
	for k in range(1, 7):
		offs.append(100.0 + k)
	# Strike: the tag frame 2 frames apart (0 = near the apex); 4 apart missed a tile under 4
	# rows (review round 4: real SABLE + strike crossed 16 there).
	var tag_frames: Array = range(0, 25, 2) if kind.contains("strike") else [0]
	for gap in range(2, 26):
		var ok_hold := false
		var ok_any := false
		for rel in ([999] + range(2, 24)):
			for off in offs:
				for tf in tag_frames:
					var lv = stage(gap_rows(air, gap, floor_kind))
					var p = await player(lv, Vector2i(6, 13), chars, armor)
					var take: float = (1000.0 + off - 100.0) if off >= 100.0 else 20 * T + off
					if await _cross(p, kind, rel, (20 + gap) * T, take, tf):
						ok_any = true
						if rel == 999:
							ok_hold = true
						break
				if ok_any:
					break
			if ok_hold or (ok_any and rel != 999):
				break
		if ok_hold:
			best_hold = gap
		if ok_any:
			best_any = gap
		if not ok_any:
			break
	return [best_hold, best_any]


## One crossing attempt to the right: walk or dash to the take-off point `take_x` (the jump
## is pressed on the frame the centre would pass it), jump (released after `release`
## frames), then the kind's extras: hover, tag (strike armed by a registered hit when the
## kind says "strike"), air dash, at the apex or, for the first one, at jump frame
## `extra_at` when it is not 0.
func _cross(p, kind: String, release: int, land_x: float, take_x: float, extra_at := 0) -> bool:
	var dash := kind.contains("dash")
	p.in_dir = 1
	var guard := 0
	while p.position.x < (20 * T if take_x >= 1000.0 else take_x) - (60.0 if dash else 24.0) and guard < 400:
		await physics_frame
		guard += 1
	p.in_dash = dash
	if take_x >= 1000.0:
		# Coyote: keep running off the lip, jump `frames` frames after leaving the floor.
		var frames := int(take_x) % 1000
		while p.is_on_floor() and guard < 500:
			await physics_frame
			guard += 1
		for k in frames - 1:
			await physics_frame
			if dead(p):
				return false
	else:
		while p.position.x + p.velocity.x / 60.0 < take_x and p.is_on_floor() and guard < 500:
			await physics_frame
			guard += 1
	p.in_jump = true
	var f := 0
	var stage_i := 0   # 0 rising, then the extras in order
	var extras: Array = []
	if kind.contains("hover") and not kind.begins_with("dash hover tag"):
		extras.append("hover")
	if kind.contains("tag"):
		if kind.contains("hover"):
			extras.append("hover")
		extras.append("tag")
	if kind.contains("airdash"):
		extras.append("airdash")
	var waiting := 0
	for i in 260:
		f += 1
		if f == release:
			p.in_jump = false
		p.in_dash = dash and f < 3
		var due: bool = (f >= extra_at) if (extra_at > 0 and stage_i == 0) else (f > 3 and p.velocity.y > -40.0)
		if stage_i < extras.size() and due and waiting <= 0:
			var e: String = extras[stage_i]
			if e == "hover":
				p.in_jump = false
				await physics_frame
				p.in_jump = true
				waiting = 30
			elif e == "tag":
				if kind.contains("strike"):
					p.register_hit()
				p.in_tag = true
				await physics_frame
				p.in_tag = false
				waiting = 2
			elif e == "airdash":
				p.in_dash = true
				await physics_frame
				waiting = 16
			stage_i += 1
		waiting -= 1
		p.in_dir = 1
		await physics_frame
		if dead(p) or p.position.y > 14 * T:
			return false
		if p.is_on_floor() and i > 2 and p.state != Player.State.SPECIAL:
			break
	clear(p)
	for i in 4:
		await physics_frame
	return not dead(p) and p.is_on_floor() and p.position.x >= land_x - 6.0 and p.position.y < 14 * T + 1.0


func m_gaps() -> void:
	var tab := {}
	tab["note"] = ("widest gap crossed, [holding jump, best release frame]. ceilN = N rows of air between the walk row and the ceiling "
			+ "(measure_metrics.gd gap_rows; before 2026-12-10 the stages had N + 1). No prefix: a '^' strip ON a flat floor (same-height lips). "
			+ "pit_: a bottomless hole through the floor, the kill-zone ('*') analogue. Take-offs: on the floor up to 6 px past the lip, 1 px apart, "
			+ "and coyote jumps (run off the lip, jump 1-6 frames later; before review round 4 these were missing and every pit_ceilN row was 1 short).")
	tab["open_ix_walk"] = await gap_under(0, ["ix"], "neutral", "walk")
	tab["open_ix_dash"] = await gap_under(0, ["ix"], "neutral", "dash")
	tab["open_sable_dash"] = await gap_under(0, ["sable"], "neutral", "dash")
	tab["open_defense_walk"] = await gap_under(0, ["ix"], "defense", "walk")
	for c in [3, 4, 5]:
		tab["ceil%d_ix_dash" % c] = await gap_under(c, ["ix"], "neutral", "dash")
		tab["ceil%d_sable_dash" % c] = await gap_under(c, ["sable"], "neutral", "dash")
	tab["ceil3_brave_dash_airdash"] = await gap_under(3, ["ix"], "brave", "dash airdash")
	tab["ceil3_echo_dash_hover"] = await gap_under(3, ["echo"], "neutral", "dash hover")
	# Gate G: tag combos inside a 3-tile band (8.1 step 0).
	tab["ceil3_sable_tag_brave_airdash"] = await gap_under(3, ["sable", "ix"], "brave", "dash tag airdash")
	tab["ceil3_echo_hover_tag_brave_airdash"] = await gap_under(3, ["echo", "ix"], "brave", "dash hover tag airdash")
	# Pits (kill zones): open, under 5 / 4 / 3 rows, and gate G's hit-armed tag strike.
	tab["pit_open_ix_dash"] = await gap_under(0, ["ix"], "neutral", "dash", "pit")
	tab["pit_open_sable_dash"] = await gap_under(0, ["sable"], "neutral", "dash", "pit")
	for c in [3, 4, 5]:
		tab["pit_ceil%d_ix_dash" % c] = await gap_under(c, ["ix"], "neutral", "dash", "pit")
		tab["pit_ceil%d_sable_dash" % c] = await gap_under(c, ["sable"], "neutral", "dash", "pit")
	tab["pit_ceil3_sable_tag_strike"] = await gap_under(3, ["sable", "ix"], "neutral", "dash tag strike", "pit")
	tab["pit_ceil4_sable_tag_strike"] = await gap_under(4, ["sable", "ix"], "neutral", "dash tag strike", "pit")
	out["tables"]["gaps"] = tab


## Feet rise of a held jump from the floor of a zone exactly `d` rows deep (air above):
## rows 24-d..23 are zone, the floor is row 24.
func zone_jump(glyph: String, d: int) -> float:
	var rows := []
	for y in 24:
		if y >= 24 - d:
			rows.append("#" + glyph.repeat(10) + "#")
		else:
			rows.append("#" + ".".repeat(10) + "#")
	rows.append("#".repeat(12))
	var lv = stage(rows)
	var p = await player(lv, Vector2i(5, 23))
	for i in 30:
		await physics_frame
	var y0: float = p.position.y
	var top := y0
	p.in_jump = true
	for f in 200:
		await physics_frame
		top = minf(top, p.position.y)
		if p.velocity.y > 0.0 and f > 4:
			break
	return snappedf(y0 - top, 0.1)


func m_zones() -> void:
	var water := {}
	var lowg := {}
	for d in [1, 2, 3, 4, 6, 8, 10, 12, 16]:
		water[str(d)] = await zone_jump("~", d)
		lowg[str(d)] = await zone_jump("z", d)
	out.tables["water_jump_px"] = water
	out.tables["lowg_jump_px"] = lowg
	# Terminal speeds (fall caps) per zone.
	for z in [["~", "water"], ["z", "lowg"], [".", "air"]]:
		var rows := []
		for y in 60:
			rows.append("#" + z[0].repeat(6) + "#")
		rows.append("########")
		var lv = stage(rows)
		var p = await player(lv, Vector2i(3, 2))
		var vmax := 0.0
		for f in 120:
			await physics_frame
			vmax = maxf(vmax, p.velocity.y)
		out.measured["fall_cap_" + z[1]] = snappedf(vmax, 0.1)


func m_lift() -> void:
	var rows := []
	for y in 30:
		rows.append("#....|....#" if y >= 14 else "#.........#")
	rows.append("###########")
	var lv = stage(rows)
	var p = await player(lv, Vector2i(5, 29))
	p.in_jump = true
	var top: float = p.position.y
	for f in 200:
		await physics_frame
		top = minf(top, p.position.y)
	out.measured["lift_top_px_above_run_held"] = snappedf(14 * T - top, 0.1)
	# Falling into an 8-tile column from 20 tiles up.
	rows = []
	for y in 40:
		rows.append("#....|....#" if y >= 31 else "#.........#")
	rows.append("###########")
	lv = stage(rows)
	p = await player(lv, Vector2i(5, 2))
	var low := 0.0
	for f in 300:
		await physics_frame
		low = maxf(low, p.position.y)
	out.measured["lift8_fall_stop_px_above_floor"] = snappedf(40 * T - low, 0.1)
	# Fall-through: a body falling into a column of n tiles (from 5 and from 18 rows above
	# it) either lands on the floor under it or is caught. The adversary may pass every
	# column no taller than the tallest one fallen through from some height.
	var through := {}
	var thru_max := 0
	for n in [1, 2, 3, 4, 5]:
		var hit := false
		for up in [5, 18]:
			rows = []
			rows.append("#".repeat(11))
			for y in range(1, 40):
				rows.append("#...." + ("|" if y >= 20 and y < 20 + n else ".") + "....#")
			rows.append("#".repeat(11))
			lv = stage(rows)
			p = await player(lv, Vector2i(5, 20 - up))
			var landed := false
			for f in 400:
				await physics_frame
				if p.is_on_floor() and p.position.y > 39 * T:
					landed = true
					break
			hit = hit or landed
		through[str(n)] = hit
		if hit and n == thru_max + 1:
			thru_max = n
	out.measured["lift_fall_through"] = through
	if not out.has("limits"):
		out["limits"] = {}
	out.limits["lift_fall_through_max_tiles"] = thru_max
	# Brave Dive from inside a tall column (bible 8.1 step 0): the dive is a special
	# (State.SPECIAL skips _process_move, so the updraft does not act on it). It counts as
	# descending when the dive itself reaches the floor under the column; the deepest feet
	# are taken while the special runs (afterwards the updraft lifts the body again).
	lv = stage(rows_lift_dive())
	p = await player(lv, Vector2i(5, 2), ["ix"], "brave")
	var ride := 0
	while ride < 240 and not (lv.zone_at(p.position - Vector2(0, 13)) == "lift" and p.velocity.y < 0.0):
		await physics_frame
		ride += 1
	for f in 20:
		await physics_frame
	var feet_at_press: float = p.position.y
	p.set_core(100.0)
	p.in_special = true
	await physics_frame
	p.in_special = false
	var deepest: float = p.position.y
	var floor_in_dive := false
	for f in 120:
		await physics_frame
		if p.state != Player.State.SPECIAL:
			break
		deepest = maxf(deepest, p.position.y)
		if p.is_on_floor() and p.position.y > 39 * T:
			floor_in_dive = true
	out.measured["brave_dive_from_feet_px"] = snappedf(feet_at_press, 0.1)
	# And then out: the same dive with a direction held from the press on. Does the body
	# end on the floor beside the column (a step out before the updraft takes it back)?
	lv = stage(rows_lift_dive())
	p = await player(lv, Vector2i(5, 2), ["ix"], "brave")
	ride = 0
	while ride < 240 and not (lv.zone_at(p.position - Vector2(0, 13)) == "lift" and p.velocity.y < 0.0):
		await physics_frame
		ride += 1
	for f in 20:
		await physics_frame
	p.set_core(100.0)
	p.in_special = true
	await physics_frame
	p.in_special = false
	p.in_dir = 1
	for f in 150:
		await physics_frame
	var outside: bool = p.is_on_floor() and p.position.y > 39 * T and lv.zone_at(p.position - Vector2(0, 13)) != "lift"
	clear(p)
	out.measured["brave_dive_steps_out"] = outside
	out.measured["brave_dive_deepest_feet_px"] = snappedf(deepest, 0.1)
	out.measured["brave_dive_descends_lift"] = floor_in_dive


## A 40-row shaft whose rows 10-39 are a 30-tile updraft over a solid floor (row 40).
func rows_lift_dive() -> Array:
	var rows := []
	for y in 40:
		rows.append("#....|....#" if y >= 10 else "#.........#")
	rows.append("###########")
	return rows


func m_crumble() -> void:
	var lv = stage(["#.........#", "#.........#", "#.........#", "#...ccc...#", "#.........#", "#.........#", "###########"])
	var p = await player(lv, Vector2i(5, 2))
	var f := 0
	while p.is_on_floor() and f < 200:
		await physics_frame
		f += 1
	out.measured["crumble_fall_s"] = snappedf(f / 60.0, 0.01)
	var crumble = null
	for c in lv.get_children():
		if c.get_script() != null and c.get_script().resource_path.ends_with("crumble_block.gd"):
			crumble = c
	var back := 0
	if crumble != null:
		p.position = Vector2(2 * T, 5 * T)
		while crumble.collision_layer == 0 and back < 600:
			await physics_frame
			back += 1
	out.measured["crumble_respawn_s"] = snappedf(back / 60.0, 0.01)


func m_abilities() -> void:
	var ab := {"hover_s": {}, "air_dash_px": {}}
	# Hover time: ECHO and Ultimate, measured as frames at vy == 0 after a mid-air press.
	for who in [["echo", "neutral"], ["ix", "ultimate"]]:
		var lv = stage(flat_rows(30))
		var p = await player(lv, Vector2i(10, 27), [who[0]], who[1])
		p.in_jump = true
		await physics_frame
		while p.velocity.y < 0.0:
			await physics_frame
		p.in_jump = false
		await physics_frame
		p.in_jump = true
		var n := 0
		for f in 90:
			await physics_frame
			if absf(p.velocity.y) < 0.01 and not p.is_on_floor():
				n += 1
		ab.hover_s[who[0] if who[0] == "echo" else "ultimate"] = snappedf(n / 60.0, 0.01)
	# Air dash distance (holds altitude).
	for arm in ["brave", "boost", "ultimate"]:
		var lv = stage(flat_rows(30))
		var p = await player(lv, Vector2i(10, 27), ["ix"], arm)
		p.in_jump = true
		await physics_frame
		while p.velocity.y < 0.0:
			await physics_frame
		var x0: float = p.position.x
		p.in_dir = 1
		p.in_dash = true
		await physics_frame
		while p.air_dashing:
			await physics_frame
		ab.air_dash_px[arm] = snappedf(p.position.x - x0, 0.1)
		clear(p)
	# Boost flight peak at core 100 and 50, glide fall speed.
	for core in [100.0, 50.0]:
		var lv = stage(flat_rows(30))
		var p = await player(lv, Vector2i(10, 27), ["ix"], "boost")
		p.set_core(core)
		var y0: float = p.position.y
		p.in_jump = true
		await physics_frame
		while p.velocity.y < 0.0:
			await physics_frame
		p.in_jump = false
		await physics_frame
		p.in_jump = true
		var top: float = p.position.y
		for f in 120:
			await physics_frame
			top = minf(top, p.position.y)
		ab["flight_peak_px_core%d" % int(core)] = snappedf(y0 - top, 0.1)
		if core == 100.0:
			var vmax := 0.0
			for f in 60:
				await physics_frame
				vmax = maxf(vmax, p.velocity.y)
			ab["glide_fall"] = snappedf(vmax, 0.1)
	# Drive / Nova travel at altitude, tag strike (armed by a registered hit).
	for who in [["ix", "boost", "drive_px"], ["ix", "ultimate", "nova_px"]]:
		var lv = stage(flat_rows(30))
		var p = await player(lv, Vector2i(10, 27), ["ix"], who[1])
		p.set_core(100.0)
		p.in_jump = true
		await physics_frame
		while p.velocity.y < 0.0:
			await physics_frame
		var x0: float = p.position.x
		p.in_dir = 1
		p.in_special = true
		await physics_frame
		p.in_special = false
		while p.state == Player.State.SPECIAL:
			await physics_frame
		ab[who[2]] = snappedf(p.position.x - x0, 0.1)
		clear(p)
	var lv2 = stage(flat_rows(30))
	var p2 = await player(lv2, Vector2i(10, 27), ["ix", "sable"])
	p2.in_jump = true
	await physics_frame
	while p2.velocity.y < 0.0:
		await physics_frame
	var x2: float = p2.position.x
	p2.in_dir = 1
	p2.register_hit()
	p2.in_tag = true
	await physics_frame
	p2.in_tag = false
	while p2.state == Player.State.SPECIAL:
		await physics_frame
	ab["tag_strike_px"] = snappedf(p2.position.x - x2, 0.1)
	# Brave Dive rise from the floor and from a jump apex.
	for from_air in [false, true]:
		var lv = stage(flat_rows(30))
		var p = await player(lv, Vector2i(10, 27), ["ix"], "brave")
		p.set_core(100.0)
		var y0: float = p.position.y
		if from_air:
			p.in_jump = true
			await physics_frame
			while p.velocity.y < 0.0:
				await physics_frame
			y0 = p.position.y
		p.in_special = true
		await physics_frame
		p.in_special = false
		var top: float = p.position.y
		for f in 30:
			await physics_frame
			top = minf(top, p.position.y)
		ab["dive_rise_air_px" if from_air else "dive_rise_floor_px"] = snappedf(y0 - top, 0.1)
	# ECHO crawler: jump on land and from a 3-deep pool floor (8.1 step 0): rows 21-23.
	for glyph in [".", "~"]:
		var rows := []
		for y in 24:
			rows.append("#" + (glyph if y >= 21 else ".").repeat(10) + "#")
		rows.append("#".repeat(12))
		var lv = stage(rows)
		var p = await player(lv, Vector2i(5, 23), ["echo"])
		p.set_mini(true)
		for i in 20:
			await physics_frame
		var y0: float = p.position.y
		var top := y0
		p.in_jump = true
		for f in 90:
			await physics_frame
			top = minf(top, p.position.y)
		ab["crawler_jump_px" if glyph == "." else "crawler_water3_jump_px"] = snappedf(y0 - top, 0.1)
	out["abilities_measured"] = ab


## Breaker shot boxes relative to the feet (px above the feet), standing and crouched.
func m_shots() -> void:
	var bands := {}
	for arm in ["brave", "defense"]:
		for crouch in [false, true]:
			var lv = stage(flat_rows(12))
			var p = await player(lv, Vector2i(10, 9), ["ix"], arm)
			p.in_down = crouch
			await physics_frame
			p.in_shoot = true
			for f in 90:
				await physics_frame
			p.in_shoot = false
			await physics_frame
			var lo := INF
			var hi := -INF
			for c in lv.get_children():
				if c is PlayerShot and c.breaker:
					for cs in c.get_children():
						if cs is CollisionShape2D:
							var r := Rect2(c.global_position + cs.position - cs.shape.size / 2.0, cs.shape.size)
							lo = minf(lo, p.position.y - r.end.y)
							hi = maxf(hi, p.position.y - r.position.y)
			bands["%s%s" % [arm, "_crouch" if crouch else ""]] = [snappedf(lo, 0.1), snappedf(hi, 0.1)]
			clear(p)
	out["shot_bands_measured"] = bands


## Does a breaker reach a cracked block flush in a ceiling 4 tiles above the floor with
## the head pressed against it (BIBLE B.7)? And SABLE's crush reach.
func m_breakers() -> void:
	var plug := {}
	for who in [["brave", "shot"], ["defense", "shot"], ["neutral", "drill"]]:
		var hits := false
		for dx in [0, 1, -1]:
			var rows := ["##########", "##########", "####xx####", "#........#", "#........#", "#........#", "#........#", "##########", "##########"]
			var lv = stage(rows)
			var p = await player(lv, Vector2i(4 + dx, 6), ["ix"], who[0])
			if who[1] == "drill":
				p.weapons = ["buster", "core_drill"]
				p.weapon_index = 1
				p.in_jump = true
				for f in 14:
					await physics_frame
				p.in_shoot = true
				await physics_frame
				p.in_shoot = false
			else:
				p.in_shoot = true
				for f in 85:
					await physics_frame
				p.in_jump = true
				for f in 14:
					await physics_frame
				p.in_shoot = false
			for f in 30:
				await physics_frame
			clear(p)
			if lv.breakables.is_empty() or not is_instance_valid(lv.breakables[0]) or lv.breakables[0].is_queued_for_deletion():
				hits = true
				break
		plug["drill" if who[1] == "drill" else who[0]] = hits
	out["ceiling_plug_measured"] = plug
	# SABLE crush style 3rd slash against a wall face d px ahead of her (2 tiles of x).
	var crush := {}
	for dist in [48, 64, 80, 96]:
		var r2 := []
		for y in 5:
			r2.append("#" + ".".repeat(13) + "xx" + "...#")
		r2.append("#".repeat(20))
		var lv = stage(r2)
		var p = await player(lv, Vector2i(5, 4), ["sable"])
		p.position.x = 14 * T - dist
		for f in 4:
			await physics_frame
		p.attack.style = 1
		# Mash: a press during swings 1 and 2 queues the next; the 3rd (crush) breaks.
		for k in 12:
			p.in_shoot = true
			await physics_frame
			p.in_shoot = false
			for f in 5:
				await physics_frame
		for f in 20:
			await physics_frame
		crush[str(dist)] = lv.breakables.is_empty() or not is_instance_valid(lv.breakables[0]) or lv.breakables[0].is_queued_for_deletion()
	out["crush_face_measured"] = crush


func _run() -> void:
	out = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_metrics.json"))
	if out == null:
		out = {}
	var args := OS.get_cmdline_user_args()
	var path := "res://tools/level_metrics.json"
	for a in args:
		if a.begins_with("--out="):
			path = a.substr(6)
	out["note"] = "measured by tools/levels/measure_metrics.gd on player.gd (headless, 60 fps); see that script"
	out["measured_at"] = Time.get_datetime_string_from_system(true)
	if not out.has("measured"):
		out["measured"] = {}
	if not out.has("tables"):
		out["tables"] = {}
	_constants()
	var steps := [m_speeds, m_jump, m_kick, m_zones, m_lift, m_crumble, m_abilities, m_shots, m_breakers, m_gaps]
	# --only=m_lift,m_zones re-runs some steps and keeps the rest of the file.
	for a in args:
		if a.begins_with("--only="):
			var names: PackedStringArray = a.substr(7).split(",")
			steps = steps.filter(func(c): return names.has(c.get_method()))
	for s in steps:
		var t0 := Time.get_ticks_msec()
		await s.call()
		print("%s done (%d ms)" % [s.get_method(), Time.get_ticks_msec() - t0])
	_derive()
	_pending()
	_model_check()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t", false))
	f.close()
	print("written ", path)
	quit(0)


## Constants the planner integrates with, read from the live scripts.
func _constants() -> void:
	var p = Player.new()
	var c: Dictionary = out.get("constants", {})
	c["tile"] = 16
	c["fps"] = Engine.physics_ticks_per_second
	c["body"] = [Player.BODY_SIZE.x, Player.BODY_SIZE.y]
	c["mini_body"] = [Player.MINI_SIZE.x, Player.MINI_SIZE.y]
	c["gravity"] = p.gravity
	c["jump_velocity"] = p.jump_velocity
	c["jump_cut_velocity"] = p.jump_cut_velocity
	c["max_fall"] = p.max_fall_speed
	c["coyote_time"] = p.coyote_time
	c["jump_buffer_time"] = p.jump_buffer_time
	c["wall_kick_speed"] = p.wall_kick_speed
	c["wall_kick_lock"] = p.wall_kick_lock
	c["wall_probe"] = p.wall_probe
	c["wall_slide_speed"] = p.wall_slide_speed
	c["flight_speed"] = p.flight_speed
	c["flight_cost"] = p.flight_cost
	c["glide_fall"] = p.glide_fall_speed
	c["core_max"] = Player.CORE_MAX
	p.free()
	out["constants"] = c


## Values the validator reads, derived from the measurements above.
func _derive() -> void:
	var c: Dictionary = out.constants
	var m: Dictionary = out.measured
	# Zone multipliers: the fall caps are measured; gravity / jump factors are the literals
	# of player.gd _process_move / _jump (cross-checked by the depth tables).
	c["water"] = {"grav": 0.45, "cap": m.get("fall_cap_water", 120.0), "jump": 1.12}
	c["lowg"] = {"grav": 0.3, "cap": m.get("fall_cap_lowg", 110.0)}
	c["lift"] = {"target": -160.0, "accel": 2200.0}
	c["mini_jump"] = 0.85
	c["mini_walk"] = 110.0
	var ab: Dictionary = out.get("abilities_measured", {})
	var a: Dictionary = out.get("abilities", {})
	a["hover_s"] = ab.get("hover_s", a.get("hover_s"))
	a["air_dash_px"] = ab.get("air_dash_px", a.get("air_dash_px"))
	a["flight_peak_px"] = {"core100": ab.get("flight_peak_px_core100", 138.6), "core50": ab.get("flight_peak_px_core50", 102.3)}
	a["flight_hold_s"] = snappedf(float(c.core_max) / float(c.flight_cost), 0.001)
	a["drive_px"] = ab.get("drive_px", 249.6)
	a["nova_px"] = ab.get("nova_px", 276.0)
	a["tag_strike_px"] = ab.get("tag_strike_px", 101.3)
	a["strike_radius_tiles"] = 12
	out["abilities"] = a
	var br: Dictionary = out.get("breakers", {})
	var sb: Dictionary = out.get("shot_bands_measured", {})
	for arm in ["brave", "defense"]:
		if sb.has(arm) and sb.has(arm + "_crouch") and sb[arm][0] != INF:
			br.shot[arm]["band"] = sb[arm]
			br.shot[arm]["crouch_band"] = sb[arm + "_crouch"]
	var plug: Dictionary = out.get("ceiling_plug_measured", {})
	# BIBLE B.7: until a measurement says otherwise every breaker counts as a plug key
	# for the adversary; the keyed-reachability side uses what was measured.
	br["ceiling_plug_max"] = {"brave": true, "defense": true, "drill": true}
	br["ceiling_plug_min"] = {"brave": plug.get("brave", true), "defense": plug.get("defense", true), "drill": plug.get("drill", true)}
	out["breakers"] = br


## The planner's own prediction of the same-height gap tables (tools/levels/physics.gd
## with the measured constants): BASIC_MIN must not promise more than the real player
## does holding jump, BASIC_MAX must cover the best release frame.
func _model_check() -> void:
	const Physics = preload("res://tools/levels/physics.gd")
	var phys = Physics.new(out)
	var tab: Dictionary = phys.table("jump")
	var lim: Dictionary = out.get("limits", {})
	var gaps: Dictionary = out.tables.get("gaps", {})
	var rows := {}
	for ceil in [0, 3, 4, 5]:
		var A_max: int = int(tab.max_apex) if ceil == 0 else mini(int(tab.max_apex), ceil * 16 - 26)
		for who in [["ix", 210.0], ["sable", 222.6]]:
			var key := ("open_%s_dash" % who[0]) if ceil == 0 else ("ceil%d_%s_dash" % [ceil, who[0]])
			if not gaps.has(key):
				continue
			# Same height: the latest the feet are at take-off height after an apex of A.
			var t_max: float = tab.apex_t[A_max] + tab.fall_t[A_max]
			var t_hold: float = tab.apex_hold[A_max] + tab.fall_t[A_max]
			var max_px: float = who[1] * t_max + 28.0 + 4.0
			var min_px: float = 210.0 * 0.95 * t_hold + float(lim.get("min_allowance_px", 16.0))
			var model_max := int(floor(max_px / 16.0))
			var model_min := int(floor(min_px / 16.0)) - 1
			var meas: Array = gaps[key]
			rows[key] = {"measured_hold": meas[0], "measured_best": meas[1], "model_min": model_min, "model_max": model_max,
					"ok": model_min <= meas[0] and model_max >= meas[1]}
	out["model_check"] = rows
	_findings()


## Where today's measurements differ from the numbers the bible was written with.
func _findings() -> void:
	var f := []
	var g: Dictionary = out.tables.get("gaps", {})
	var m: Dictionary = out.measured
	if g.has("ceil3_ix_dash") and int(g.ceil3_ix_dash[1]) > int(g.ceil3_ix_dash[0]):
		f.append("under a 3-tile ceiling IX dash-jumps %d tiles holding jump but %d with a timed release (bible: 4); BASIC_MAX models the release" % [g.ceil3_ix_dash[0], g.ceil3_ix_dash[1]])
	if g.has("ceil3_sable_tag_brave_airdash"):
		f.append("SABLE dash jump + tag to Brave IX + air dash under a 3-tile ceiling: %s tiles (bible: about 7.6); the tag does not refill the air dash (player.gd air_dashes_left stays at SABLE's 0)" % str(g.ceil3_sable_tag_brave_airdash))
	if g.has("pit_ceil3_sable_tag_strike"):
		f.append("SABLE dash jump + hit-armed tag strike over a pit under 3 rows of air crosses %s tiles (4 rows: %s): a 10-tile band G holds only with no strike source (enemy, patrol, shot lane or timed hazard) within 12 tiles of its take-off (bible rule kept)" % [str(g.pit_ceil3_sable_tag_strike), str(g.get("pit_ceil4_sable_tag_strike"))])
	if g.has("ceil3_echo_dash_hover"):
		f.append("ECHO dash jump + hover under a 3-tile ceiling: %s tiles (bible band 8-12)" % str(g.ceil3_echo_dash_hover))
	if not m.get("brave_dive_descends_lift", true):
		f.append("Brave Dive did not reach the floor under a 30-tile updraft (bible 4.3: it descends lifts); BASIC_MIN + IX_BRAVE gets no dive edge")
	var ft: Dictionary = m.get("lift_fall_through", {})
	if not ft.is_empty() and int(out.limits.get("lift_fall_through_max_tiles", 0)) >= 4:
		f.append("a falling body passes lift columns of up to %d tiles (%s); the bible says columns of 4+ tiles cannot be descended" % [int(out.limits.lift_fall_through_max_tiles), str(ft)])
	if g.has("open_ix_walk") and g.has("open_ix_dash"):
		f.append("tables.gaps open_* are spike strips on a flat floor: walking %s, dash %s tiles (bible section 2 says 4 and 10 for a pit onto a slab); the planner integrates its own pit arcs, these rows only bracket it" % [str(g.open_ix_walk), str(g.open_ix_dash)])
	var plug: Dictionary = out.get("ceiling_plug_measured", {})
	if not plug.is_empty():
		f.append("flush ceiling plug (B.7) with the head against it: Brave shot %s, Defense shot %s, Core Drill %s" % [plug.get("brave"), plug.get("defense"), plug.get("drill")])
	out["findings"] = f


## Section 8.1 step 0 items this script does not measure yet: the validator uses the
## bible's numbers for them. ("needs" names the extension that built them; the engine has
## them all now and tests/level_engine_test.gd checks their behaviour, not these numbers.)
func _pending() -> void:
	out["pending"] = {
		"one_way_wall_probe": {"needs": "E5", "model": "a '-' is standable, passable up and down (drop with down + jump), never a wall face"},
		"one_way_walker_ledge_ray": {"needs": "E5", "model": "walkers treat '-' as floor"},
		"crumble_respawn_0": {"needs": "E4", "model": "respawn=0 stays down until the level reloads; open once dropped through"},
		"crumble_drop_3wide": {"needs": "-", "model": "drop-through measured above (crumble_fall_s); 3-wide runs fall as one body"},
		"switch_state_death_reload": {"needs": "E6", "model": "groups stay open for the sortie (survive death); persist=1 groups load open"},
		"wall_spike_knockback": {"needs": "E7", "model": "'[' / ']' strips kill; a strip must end 96 px above floors within 1 tile of its wall"},
		"dash_kick_below_spike_strip": {"needs": "E7", "model": "a kick from under a strip rises 57.75 px; contacts inside a strip cell are lethal"},
		"kill_zone": {"needs": "E7 + F1", "model": "'*' kills on contact at any speed and during specials"},
	}
	# Where each planner limit comes from (only the fall-through is measured here).
	out["limits_source"] = {
		"lip_max_passable_tiles": "bible section 2 value (abilities.md: 2/616 expert attempts pass a 4-tile lip, 0/616 a 5-tile one); not re-measured by this script",
		"lift_fall_through_max_tiles": "measured (m_lift: tallest column a falling body lands under, from 5 and 18 rows up)",
		"min_allowance_px": "BASIC_MIN model margin (edge-to-edge take-off slack), not a measurement",
	}
	out["design_limits"] = out.get("design_limits", {
		"walked_min_rows": 3, "required_min_rows": 4, "gap_same": 7, "gap_drop2": 8, "gap_ceiling3": 3,
		"gap_ceiling4": 4, "step_up": 3, "blind_drop": 6, "crawl_min": 6, "crawl_max": 16,
		"wall_spike_clear_px": 96, "checkpoint_gap": 60, "cp_door": 8, "cp_safe_cells": 6,
		"nodes_max": 400, "enemies_min": 14, "enemies_max": 30, "enemies_training": 8, "build_ms": 100})
