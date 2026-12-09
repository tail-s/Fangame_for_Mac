extends SceneTree
## Level engine extensions (levels redesign, BIBLE section 3) and the fixes they rely on:
## E1 lint / strict parser / sealed roof, E2a back wall / trim / panes, E2b `;B|` props,
## E3 secret cover, E4 `@def`, E5 one-way catwalks, E6 switches / gates / shortcuts,
## E7 spike orientations and kill zones, E8 flyer and ceiling turret; F1-F5, F7, F8.
## Each check uses a small inline map. EXPECTED_CHECKS guards against a test function
## that errors and silently stops (it would still print "0 failed").
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/level_engine_test.gd

const Level = preload("res://scripts/level/level.gd")
const MapFormat = preload("res://scripts/level/map_format.gd")
const Player = preload("res://scripts/player/player.gd")
const PlayerShot = preload("res://scripts/combat/player_shot.gd")
const Mover = preload("res://scripts/level/mover.gd")
const Laser = preload("res://scripts/level/laser.gd")
const BlinkPlatform = preload("res://scripts/level/blink_platform.gd")
const ElectricFloor = preload("res://scripts/level/electric_floor.gd")
const Crumble = preload("res://scripts/level/crumble_block.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const Flyer = preload("res://scripts/enemies/flyer.gd")
const CeilingTurret = preload("res://scripts/enemies/ceiling_turret.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")

const EXPECTED_CHECKS := 75
const T := 16.0

var _pass := 0
var _fail := 0
var game: Node


func _initialize() -> void:
	InputSetup.register()
	game = root.get_node("Game")
	game.save_enabled = false
	game.new_game()
	_run_all.call_deferred()


func _run_all() -> void:
	test_lint()
	test_lint_on_built_maps()
	test_free_glyphs_and_legacy_maps()
	await test_sealed_roof()
	test_def_parameters()
	test_laser_phase_and_dir()
	test_device_groups()
	await test_crumble_respawn()
	test_mover_lint()
	await test_spike_strips()
	await test_lethal_contact()
	await test_one_way()
	await test_switch_body_only()
	await test_switch_memory()
	await test_beam_through_opened_gate()
	await test_cover()
	test_back_wall()
	test_back_wall_rooms()
	test_back_overlay()
	await test_flyer_and_ceiling_turret()
	await test_ceiling_turret_above()
	await test_enemy_sleep()
	await test_f2_switch_on()
	await test_f3_breaker()
	await test_f4_crush_sight()
	test_f5_save_follows_maps()
	await test_f7_reveal_and_hover()
	await test_f8_coyote_dash()
	_check(_pass + _fail == EXPECTED_CHECKS, "all %d checks ran (%d)" % [EXPECTED_CHECKS, _pass + _fail])
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


# --- E1 ------------------------------------------------------------------------------

const BAD_MAP := """; @id training
; @format 2
; @alt Q cleared:x g .
; @def Q m amp=1
; @def E m bogus=1
; @alt Z cleared:x
; @def F + id=other_tank
#E?#
;F|....................%
#..#
  ; @name indented
##
#9.1

#.	#
; comment
;B|..
#..#
"""


func test_lint() -> void:
	# Trailing spaces on map row 1 (written here: editors strip them from the constant).
	var text := BAD_MAP.replace("#..#\n  ; @name", "#..#  \n  ; @name")
	var parsed := MapFormat.parse(text)
	var errors: Array = parsed.problems.filter(func(p): return p.error).map(func(p): return p.text)
	var want := {
		"free glyph": "free glyph '?' used without a @def or @alt binding at (2,0)",
		"trailing": "trailing whitespace on map row 1",
		"header": "header line not at column 0",
		"ragged": "map row 3 is 2 wide",
		"digit": "digit '9' is not a capsule at (1,4)",
		"capsule in training": "capsule digit '1' in training",
		"blank": "map row 5 is blank",
		"unknown glyph": "unknown glyph '\\t' at (2,6)",
		"two roles": "'Q' is both an @alt placeholder and a @def glyph",
		"unknown key": "unknown key 'bogus' for base 'm'",
		"malformed alt": "malformed @alt 'Z cleared:x'",
		"overlay": ";B| line is not directly under a map row",
		"overlay width": ";F| line under map row 0 is 21 wide",
		"tank id": "tank id 'other_tank' does not start with 'training_'",
	}
	var missing := []
	for key in want:
		if errors.filter(func(e): return e.contains(want[key])).is_empty():
			missing.append(key)
	_check(missing.is_empty(), "E1 lint: a format 2 map fails with every problem named (missing %s)" % str(missing))
	var legacy := MapFormat.parse(text.replace("; @format 2\n", ""))
	_check(legacy.problems.size() == parsed.problems.size() and legacy.problems.all(func(p): return not p.error),
			"E1 lint: an old map gets the same %d problems as warnings, never errors" % legacy.problems.size())


const ATTACH_BAD := """; @format 2
#######
#.....#
#.A.[.#
#.r...#
#..]..#
#######
"""


## lint_level: attachment of spikes and ceiling turrets (E7 / E8), explicit phases in
## format 2 (E4), redesign syntax in a map that forgot `; @format 2`.
func test_lint_on_built_maps() -> void:
	var bad = _level(ATTACH_BAD)
	var errors: Array = bad.lint().filter(func(p): return p.error).map(func(p): return p.text)
	var want := ["'A' at (2,2) has no solid above", "'[' at (4,2) has no solid on its left",
			"'r' at (2,3) has no solid above", "']' at (3,4) has no solid on its right"]
	var missing: Array = want.filter(func(w): return errors.filter(func(e): return e.contains(w)).is_empty())
	var good = _level(SPIKE_MAP)
	var clean: Array = good.lint().filter(func(p): return p.text.contains("to hang on"))
	_check(missing.is_empty() and clean.is_empty(),
			"E7/E8 lint: a floating 'A', a swapped '[' / ']' and a floating 'r' are errors (missing %s)" % str(missing))
	bad.free()
	good.free()
	var plain = _level("; @format 2\n.....\n>....\n#####\n")
	var phased = _level("; @format 2\n; @def L > phase=0\n.....\nL....\n#####\n")
	var phase_err: Array = plain.lint().filter(func(p): return p.error and p.text.contains("has no explicit phase"))
	_check(not phase_err.is_empty() and phased.lint().filter(func(p): return p.text.contains("phase")).is_empty(),
			"E4 lint: a plain emitter in a format 2 map is an error (every clocked device is a @def with phase=)")
	plain.free()
	phased.free()
	var forgot = _level("#......#\n#..--..#\n########\n")
	var legacy: Array = forgot.lint().filter(func(p): return p.error and p.text.contains("start it with '; @format 2'"))
	_check(forgot.format == 1 and not legacy.is_empty(),
			"E1 lint: a map that uses redesign syntax without '; @format 2' fails the lint")
	forgot.free()


func test_free_glyphs_and_legacy_maps() -> void:
	var free := MapFormat.free_glyphs()
	_check(free.contains("E") and free.contains("?") and not free.contains("A") and not free.contains("W")
			and not free.contains("s") and not free.contains("=") and not free.contains("1"),
			"E1 registry: free glyphs exclude every fixed glyph and digit (%s)" % free)
	var bad := []
	for meta in Level.load_registry("res://levels"):
		var lv = Level.new()
		lv.stage_id = meta.id
		lv.load_from_file(meta.path)
		if lv.format != 1 or lv.lint().any(func(p): return p.error) or lv.back_auto or not lv.back_chunks.is_empty():
			bad.append(meta.id)
		lv.free()
	_check(bad.is_empty(), "every existing map loads as format 1: no lint errors, no back layer (bad %s)" % str(bad))


const ROOF_MAP := """; @format 2
#..#
#..#
#..#
#..#
####
"""


## E1: the invisible ceiling sits flush with row 0 in format 2 (old maps keep the
## walkable strip above it).
func test_sealed_roof() -> void:
	var tops := []
	for text in [ROOF_MAP, ROOF_MAP.replace("; @format 2\n", "")]:
		var lv = _level(text)
		var p = await _put(lv, 1, 3)
		p.in_jump = true
		var top := INF
		for i in 50:
			p.velocity.y = -300.0
			await physics_frame
			top = minf(top, p.position.y - Player.BODY_SIZE.y)
		tops.append(top)
		await _drop(lv)
	_check(tops[0] >= -0.5 and tops[1] < -20.0,
			"E1 sealed roof: a climb out of a row-0 shaft stops at y=0 (head %.1f), old maps go on (%.1f)" % tops)
	var lv2 = _level(ROOF_MAP)
	_check(lv2._looks_solid(-1, 2) and lv2._looks_solid(2, 9),
			"E1: off-map neighbours count as solid for tile masks")
	await _drop(lv2)


# --- E4 ------------------------------------------------------------------------------

const DEF_MAP := """; @id defs
; @format 2
; @def M m axis=y amp=2 period=4 phase=1 look=ice
; @def R w facing=right
; @def H + id=defs_vault
........
........
...MM...
........
.R.w.H..
########
"""


func test_def_parameters() -> void:
	var lv = _level(DEF_MAP, "defs")
	var mover = _first(lv, Mover)
	_check(mover != null and mover.amplitude == 32.0 and mover.period == 4.0 and mover.phase == 1.0
			and mover.axis == Vector2.UP and mover.ice,
			"E4 @def mover: axis, amp (tiles), period, phase and look=ice")
	var dirs := []
	for e in lv.actors.get_children():
		if e is Walker:
			dirs.append(e.dir)
	dirs.sort()
	var ids: Array = lv.get_children().filter(func(c): return c.get("pickup_id") != null).map(func(c): return c.pickup_id)
	_check(dirs == [-1, 1] and ids == ["defs_vault"],
			"E4 facing=right walker and F5 stable tank id from id= (%s, %s)" % [str(dirs), str(ids)])
	lv.queue_free()


const PHASE_MAP := """; @format 2
; @def L > phase=0.7
.......
#L.....
.......
"""
const PHASE_MAP_PLUS := """; @format 2
; @def L > phase=0.7
#>.....
#L.....
.......
"""
const UP_MAP := """; @format 2
; @def U > dir=up reach=3 phase=0
.......
.......
.......
.......
.......
...U...
#######
"""


func test_laser_phase_and_dir() -> void:
	var at := func(lv, cell: Vector2i):
		for l in lv.lasers:
			if Vector2i(l.emitter_rect.position / T) == cell:
				return l.phase_offset
		return -1.0
	var a = _level(PHASE_MAP)
	var b = _level(PHASE_MAP_PLUS)
	var old_a = _level(PHASE_MAP.replace("; @format 2\n", "").replace("L.", ">."))
	var old_b = _level(PHASE_MAP_PLUS.replace("; @format 2\n", "").replace("#L", "#>"))
	_check(at.call(a, Vector2i(1, 1)) == 0.7 and at.call(b, Vector2i(1, 1)) == 0.7
			and at.call(old_a, Vector2i(1, 1)) == 0.0 and is_equal_approx(at.call(old_b, Vector2i(1, 1)), 1.1),
			"E4 phase: inserting an emitter re-times nothing in format 2 (old maps keep scan order)")
	for lv in [a, b, old_a, old_b]:
		lv.queue_free()
	var up = _level(UP_MAP)
	var seg: Array = up.lasers[0].segments[0] if up.lasers.size() == 1 else [Vector2.ZERO, Vector2.ZERO]
	_check(seg[0] == Vector2(56, 80) and seg[1] == Vector2(56, 32) and up.lasers[0]._facing_row() == 3,
			"E4 dir=up turns a '>' laser upward and reach=3 ends it after 3 tiles (%s)" % str(seg))
	up.queue_free()


const GROUP_MAP := """; @format 2
; @def H o group=b phase=0.6
; @def E e group=c phase=0.3
; @def F e group=d phase=1.1
oo..HH..
........
eeEE..FF
########
"""


func test_device_groups() -> void:
	var lv = _level(GROUP_MAP)
	var holo: Array = lv.get_children().filter(func(c): return c is BlinkPlatform).map(func(c): return c.phase)
	var elec: Array = lv.get_children().filter(func(c): return c is ElectricFloor).map(func(c): return c.phase_offset)
	holo.sort()
	elec.sort()
	_check(holo == [0.0, 0.6], "E4 hologram groups: one node per definition with its phase %s" % str(holo))
	_check(elec.size() == 3 and elec[1] == 0.3 and elec[2] == 1.1, "E4 electric floors gain groups and phases %s" % str(elec))
	lv.queue_free()


const CRUMBLE_MAP := """; @format 2
; @def k c respawn=0 delay=0.2
#......#
#......#
#..kk..#
#......#
########
"""


func test_crumble_respawn() -> void:
	var lv = _level(CRUMBLE_MAP)
	var p = await _put(lv, 3, 1)
	await _frames(40)
	var fell: bool = p.position.y > 3 * T + 1.0
	await _frames(300)
	var c = _first(lv, Crumble)
	_check(fell and c.gone_for_good and c.collision_layer == 0 and p.is_on_floor() and absf(p.position.y - 4 * T) < 0.5,
			"E4 crumble delay=0.2 respawn=0: falls and stays down until reload")
	await _drop(lv)


const MOVER_LINT := """; @format 2
; @def M m amp=%s phase=0 period=3
#..........#
#..........#
#..........#
#..MM......#
#..........#
############
"""


func test_mover_lint() -> void:
	var too_far = _level(MOVER_LINT % "3")
	var fits = _level(MOVER_LINT % "1")
	var hit: Array = too_far.lint().filter(func(p): return p.text.contains("sweeps into '#'"))
	var clean: Array = fits.lint().filter(func(p): return p.text.contains("sweeps"))
	_check(not hit.is_empty() and hit[0].error and clean.is_empty(),
			"E4 mover rule: a sweep into the wall is a lint error, amp=1 in the same run is clean")
	too_far.queue_free()
	fits.queue_free()


# --- E7 / F1 ---------------------------------------------------------------------------

const SPIKE_MAP := """; @format 2
#####
#AA.#
#[.]#
#.*.#
#^..#
#####
"""


func test_spike_strips() -> void:
	var lv = _level(SPIKE_MAP)
	var got := []
	for h in lv.get_children():
		if h is Area2D and h.is_in_group("hazard"):
			var cs: CollisionShape2D = h.get_child(0)
			got.append(Rect2(cs.position - cs.shape.size / 2.0, cs.shape.size))
	var want := [Rect2(18, 16, 28, 8), Rect2(16, 34, 8, 12), Rect2(56, 34, 8, 12), Rect2(32, 48, 16, 16),
			Rect2(18, 72, 12, 8)]
	_check(want.all(func(r): return got.has(r)) and got.size() == want.size(),
			"E7 strips: 'A' top, '[' left, ']' right (8 px, inset 2), '*' whole cell, '^' bottom %s" % str(got))
	await _drop(lv)


const CEILING_SPIKES := """; @format 2
#######
#AAAAA#
#.....#
#.....#
#.....#
#######
"""
const WALL_SPIKES := """; @format 2
#######
#.....#
#.....#
#[....#
#[....#
#######
"""
const PIT := """; @format 2
#........#
#........#
#........#
#........#
"""
const KILL_FIELD := """; @format 2
############
#..........#
#..........#
#......*...#
#......*...#
############
"""


func test_lethal_contact() -> void:
	var lv = _level(CEILING_SPIKES)
	var p = await _put(lv, 3, 4)
	p.invuln_timer = 1.0
	p.in_jump = true
	await _frames(40)
	_check(p.state == Player.State.DEAD, "E7 + F1: ceiling spikes kill a jumping player through i-frames")
	await _drop(lv)
	lv = _level(WALL_SPIKES)
	p = await _put(lv, 3, 4)
	p.in_dir = -1
	await _frames(40)
	_check(p.state == Player.State.DEAD, "E7: wall spikes '[' kill a player pressed against them")
	await _drop(lv)
	lv = _level(KILL_FIELD)
	p = await _put(lv, 2, 4)
	p.apply_armor("boost")
	p.set_core(100.0)
	p.in_dir = 1
	p.in_special = true
	await _frames(2)
	p.in_special = false
	var rushing: bool = p.state == Player.State.SPECIAL
	await _frames(40)
	_check(rushing and p.state == Player.State.DEAD, "E7 + F1: a kill zone kills during a rush special (Boost Drive)")
	await _drop(lv)
	# A pit (the map bottom) during a special and through i-frames: Brave's dive.
	lv = _level(PIT)
	p = await _put(lv, 4, 1)
	p.kill_y = lv.pixel_size().y + 48.0
	p.apply_armor("brave")
	p.set_core(100.0)
	p.invuln_timer = 3.0
	p.in_special = true
	await _frames(2)
	p.in_special = false
	var diving: bool = p.state == Player.State.SPECIAL
	await _frames(60)
	_check(diving and p.state == Player.State.DEAD, "F1: the map bottom kills during a special and through i-frames")
	await _drop(lv)


# --- E5 ------------------------------------------------------------------------------

const CATWALK := """; @format 2
#..........#
#..........#
#..........#
#..........#
#...----...#
#..........#
#..........#
############
"""


func test_one_way() -> void:
	var lv = _level(CATWALK)
	_check(lv._post_ground(4, 4) == 3 and lv._post_ground(4, 1) == 0,
			"E5 art: a free catwalk end's post reaches the ground 3 rows down (none where a catwalk is in the way)")
	var p = await _put(lv, 5, 1)
	await _frames(40)
	_check(p.is_on_floor() and absf(p.position.y - 4 * T) < 0.5, "E5: a falling player lands on the catwalk (y %.1f)" % p.position.y)
	p.in_down = true
	await _frames(2)
	p.in_jump = true
	var top: float = p.position.y
	for i in 50:
		await physics_frame
		top = minf(top, p.position.y)
	p.in_jump = false
	p.in_down = false
	_check(absf(p.position.y - 7 * T) < 0.5 and top >= 4 * T - 0.5,
			"E5: down + jump drops through without a hop (y %.1f, top %.1f)" % [p.position.y, top])
	await _frames(5)
	p.in_jump = true
	await _frames(70)
	p.in_jump = false
	await _frames(20)
	_check(p.is_on_floor() and absf(p.position.y - 4 * T) < 0.5,
			"E5: a jump from below passes up through it and lands on top (y %.1f)" % p.position.y)
	# Beside the catwalk's end, in the air at its height: no wall to kick.
	p.global_position = Vector2(4 * T - 7.0, 4 * T + 10.0)
	_check(p._probe_wall() == 0, "E5: the wall probe finds no wall at a catwalk's end")
	var shot := PlayerShot.new()
	shot.setup(1, 1)
	shot.position = Vector2(2 * T, 4 * T + 2.0)
	lv.add_child(shot)
	await _frames(20)
	_check(is_instance_valid(shot) and not shot.is_queued_for_deletion() and shot.position.x > 8 * T,
			"E5: shots pass through a catwalk")
	var w := Walker.new()
	lv.add_actor(w, Vector2(5.5 * T, 4 * T))
	var x_lo := INF
	var x_hi := -INF
	var y_hi := -INF
	for i in 400:
		await physics_frame
		x_lo = minf(x_lo, w.position.x)
		x_hi = maxf(x_hi, w.position.x)
		y_hi = maxf(y_hi, w.position.y)
	_check(y_hi < 4 * T + 1.0 and x_lo >= 4 * T and x_hi <= 8 * T and x_hi - x_lo > 20.0,
			"E5: a walker patrols the catwalk and turns at its ends (x %.0f-%.0f, lowest %.1f)" % [x_lo, x_hi, y_hi])
	await _drop(lv)


# --- E6 ------------------------------------------------------------------------------

const SWITCH_MAP := """; @id e6
; @format 2
; @def J s group=b
; @def Q g group=b
; @def L v phase=0 off=0.3 warn=0.1 on=1 cut=b
############
#L.......Q.#
#........Q.#
#.....J..Q.#
############
"""


func test_switch_body_only() -> void:
	game.clear_checkpoint()
	var lv = _level(SWITCH_MAP, "e6")
	# A level 1 shot (14 x 8) across the switch cell, clear of the floor; it must reach
	# past the switch for the check to mean anything.
	var shot := PlayerShot.new()
	shot.setup(1, 1)
	shot.position = Vector2(3 * T, 3 * T + 6.0)
	lv.add_child(shot)
	var far := 0.0
	for i in 25:
		await physics_frame
		if is_instance_valid(shot):
			far = maxf(far, shot.position.x)
	_check(far > 7 * T and lv.open_groups.is_empty(),
			"E6: a shot through the switch fires nothing (it flew on to x %.0f)" % far)
	var p = await _put(lv, 3, 3)
	p.setup_party(["sable"], 16)
	p.facing = 1
	await _frames(2)
	await _saber_combo(p)
	_check(lv.open_groups.is_empty() and p.position.x + 6.0 < 6 * T,
			"E6: a saber slash over the switch fires nothing (body short of it at x %.0f)" % p.position.x)
	var gate = lv.gates[0] if lv.gates.size() == 1 else null
	var laser = lv.lasers[0]
	p.in_dir = 1
	await _frames(40)
	p.in_dir = 0
	await _frames(3)
	var was_on := false
	for i in 90:
		await physics_frame
		was_on = was_on or laser.is_on()
	_check(lv.open_groups.has("b") and gate != null and gate.is_open and gate.collision_layer == 0
			and lv.switches[0].lit and laser.cut and not was_on and game.sortie_groups("e6").has("b"),
			"E6: body touch fires group b: gate opens, the cut laser stops, the sortie remembers it")
	p.in_dir = 1
	await _frames(60)
	_check(p.position.x > 9 * T, "E6: the player walks through the opened gate (x %.0f)" % p.position.x)
	await _drop(lv)


const PERSIST_MAP := """; @id e6p
; @format 2
; @def J s group=b persist=1
; @def Q g group=b
; @def N s group=c
; @def R g group=c
############
#.NJ...Q.R.#
############
"""


func test_switch_memory() -> void:
	game.clear_checkpoint()
	var lv = _level(SWITCH_MAP, "e6")
	_check(not lv.gates[0].is_open, "E6: a stage start (R, new sortie) closes the gate again")
	lv.fire_group("b")
	await _drop(lv)
	lv = _level(SWITCH_MAP, "e6")
	_check(lv.gates[0].is_open and lv.gates[0].collision_layer == 0 and lv.lasers[0].cut,
			"E6: the open state survives a death (reload in the same sortie)")
	await _drop(lv)
	game.clear_checkpoint()
	lv = _level(PERSIST_MAP, "e6p")
	lv.fire_group("b")
	lv.fire_group("c")
	_check(game.shortcut_groups("e6p") == ["b"], "E6 persist=1: only the shortcut group goes to the save (%s)"
			% str(game.shortcut_groups("e6p")))
	await _drop(lv)
	game.clear_checkpoint()
	lv = _level(PERSIST_MAP, "e6p")
	var open: Array = lv.gates.filter(func(g): return g.is_open).map(func(g): return g.group)
	_check(open == ["b"], "E6: after a new sortie the shortcut loads open, the other gate closed (%s)" % str(open))
	await _drop(lv)
	# The shortcut survives quitting: a save written and read back by a fresh Game.
	var GameScript = load("res://scripts/autoload/game.gd")
	var path := "user://level_engine_test_save.json"
	var g1 = GameScript.new()
	g1.save_path = path
	g1.new_game()
	g1.remember_group("e6p", "b", true)
	g1.remember_group("e6p", "c", false)
	var g2 = GameScript.new()
	g2.save_path = path
	g2.new_game()
	_check(g2.load_game() and g2.shortcut_groups("e6p") == ["b"] and g2.sortie_groups("e6p").is_empty(),
			"E6: a persist group survives quitting and reloading the save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	g1.free()
	g2.free()


const GATE_BEAM := """; @id e6l
; @format 2
; @def J s group=b
; @def Q g group=b
; @def L > phase=0 off=0.2 warn=0.1 on=5
############
#....Q.....#
L....Q.....#
#.J..Q.....#
############
"""


## E6 with beams: a beam that stopped on a gate goes on through it once the gate opens
## during play, and hits a player standing still in the new stretch.
func test_beam_through_opened_gate() -> void:
	game.clear_checkpoint()
	var lv = _level(GATE_BEAM, "e6l")
	var laser = lv.lasers[0]
	var end_before: float = laser.segments[-1][1].x
	var p = await _put(lv, 8, 3)
	var hp0: int = p.hp
	await _frames(40)
	var safe: bool = p.hp == hp0 and laser.is_on()
	lv.fire_group("b")
	var end_after: float = laser.segments[-1][1].x
	await _frames(20)
	_check(end_before == 5 * T and end_after == 11 * T and safe and p.hp < hp0,
			"E6: an opened gate lets its beam through (end x %.0f -> %.0f) and it hits a player standing there (hp %d -> %d)"
			% [end_before, end_after, hp0, p.hp])
	await _drop(lv)
	game.clear_checkpoint()


# --- E3 ------------------------------------------------------------------------------

const COVER_MAP := """; @format 2
############
#..........#
#..........#
;F|........%%%
#..........#
;F|........%%%
############
"""


func test_cover() -> void:
	var lv = _level(COVER_MAP)
	var c = lv.covers[0] if lv.covers.size() == 1 else null
	_check(c != null and c.cells.size() == 6 and c.z_index > 0 and lv._looks_solid(10, 3) and not lv.is_solid(10, 3),
			"E3: one cover region of 6 cells, drawn above the player, solid-looking, no collision")
	# The back wall under the cover is shaded as if there were no cover: no contact
	# shadows between covered cells (no tile grid once it fades), the wall's own shadow
	# at the room's edge.
	_check(lv.has_back_wall(9, 2) and lv._back_edges[2 * lv.width + 9] == 0 and lv._back_edges[2 * lv.width + 10] == 2,
			"E3 + E2: covered cells get no contact shadows from the cover (edges %d, %d)"
			% [lv._back_edges[2 * lv.width + 9], lv._back_edges[2 * lv.width + 10]])
	lv.set_reveal(true)
	_check(c.reveal, "E3: Ranger's reveal outlines the cover")
	lv.set_reveal(false)
	var p = await _put(lv, 2, 3)
	p.in_dir = 1
	var entered := -1
	for i in 120:
		await physics_frame
		if entered < 0 and p.position.x + 5.0 > 8 * T:
			entered = i
		if entered >= 0 and i - entered > 13:
			break
	_check(c.faded and c.modulate.a < 0.01 and not lv._looks_solid(10, 3),
			"E3: walking in fades the cover in under 0.2 s")
	p.in_dir = -1
	await _frames(40)
	_check(c.faded, "E3: it stays faded after leaving (for the rest of that life)")
	await _drop(lv)
	lv = _level(COVER_MAP)
	_check(not lv.covers[0].faded and lv._looks_solid(10, 3), "E3: a reload (death) brings the cover back")
	await _drop(lv)


# --- E2a / E2b -------------------------------------------------------------------------

const BACK_MAP := """; @format 2
; @sky_floor 4
#....#######
#....#.....#
;B|..,.....
#....#.....#
;B|........_
#....W.....#
#....==#####
#..........#
#..........#
;B|.._
############
"""


func test_back_wall() -> void:
	var lv = _level(BACK_MAP)
	_check(lv.is_exterior(2, 0) and lv.is_exterior(2, 4) and not lv.is_exterior(2, 5) and lv.has_back_wall(2, 5)
			and lv.has_back_wall(7, 1) and not lv.has_back_wall(3, 3),
			"E2a: open air above @sky_floor is exterior, enclosed rooms and everything below it get back wall")
	_check(lv.is_solid(5, 3) and lv.is_exterior(5, 3) and not lv.has_back_wall(5, 3) and lv.is_solid(5, 4)
			and lv.cell(6, 4) == "=", "E2a: panes and trim are solids; a pane that looks out shows the sky")
	var area := 0
	for r in lv.solid_rects:
		area += r.size.x * r.size.y
	var tiles := 0
	for y in lv.height:
		for x in lv.width:
			if lv.is_solid(x, y):
				tiles += 1
	_check(area == tiles and not lv.back_chunks.is_empty() and lv.back_auto,
			"E2a: merged collision covers every solid incl. '=' and 'W'; the back layer is built")
	var seam: Array = lv.lint().filter(func(p): return p.text.contains("@sky_floor 4: open sky sits on back wall"))
	_check(not seam.is_empty() and not seam[0].error, "E2a lint: the sky meeting back wall at @sky_floor is reported")
	lv.queue_free()
	var old = _level(BACK_MAP.replace("; @format 2\n", ""))
	var opted = _level(BACK_MAP.replace("; @format 2\n", "; @back auto\n"))
	_check(not old.back_auto and not old.has_back_wall(7, 1) and opted.back_auto and opted.has_back_wall(7, 1),
			"E2a: old maps draw no back wall unless they opt in with @back auto")
	old.queue_free()
	opted.queue_free()


const ROOFS := """; @format 2
; @def Q g group=b
; @def J s group=b
; @def H o phase=0
; @def M m amp=0 phase=0
.....................
.#cc#.#HH#.#MM#.#QQ#.
.#..#.#..#.#..#.#..#.
.####.####.####.####.
..........J..........
##c######............
#.......#............
#########............
"""
const THICK_PANE := """; @format 2
.......
.#####.
.WW..#.
.WW..#.
.#####.
"""


## E2a: the exterior flood passes only air. A room roofed with crumble, holograms, a
## mover's home or a switch gate stays an interior (back wall); those cells show the
## sky only when they touch open air themselves. A thick pane looks out whole.
func test_back_wall_rooms() -> void:
	var lv = _level(ROOFS)
	var rooms := [Vector2i(2, 2), Vector2i(7, 2), Vector2i(12, 2), Vector2i(17, 2), Vector2i(3, 6)]
	var inside: Array = rooms.filter(func(c): return lv.has_back_wall(c.x, c.y) and not lv.is_exterior(c.x, c.y))
	_check(inside.size() == rooms.size(),
			"E2a: rooms under crumble, holograms, a mover home or a gate keep their back wall (%d of %d)"
			% [inside.size(), rooms.size()])
	_check(lv.is_exterior(2, 1) and not lv.has_back_wall(2, 1) and lv.is_exterior(7, 1) and lv.is_exterior(17, 1)
			and lv.is_exterior(2, 5) and not lv.has_back_wall(2, 5) and lv.is_exterior(5, 4),
			"E2a: crumble, holograms and gates touching open air show the sky in their own cell")
	lv.queue_free()
	var pane = _level(THICK_PANE)
	_check(pane.is_exterior(1, 2) and pane.is_exterior(2, 3) and not pane.has_back_wall(2, 2)
			and pane.has_back_wall(3, 2) and not pane.is_exterior(4, 3),
			"E2a: a 2-thick pane looks out in both columns; the room behind it is inside")
	pane.queue_free()


func test_back_overlay() -> void:
	var lv = _level(BACK_MAP)
	_check(lv.back_glyph(2, 1) == "," and lv.is_exterior(2, 1) and lv.has_back_wall(2, 1),
			"E2b: ';B|' ',' forces a wall in the open")
	_check(lv.back_glyph(8, 2) == "_" and not lv.has_back_wall(8, 2) and lv.has_back_wall(7, 2),
			"E2b: '_' makes a window in a back wall")
	var window: Array = lv.lint().filter(func(p): return p.text.contains("window '_' under map row 6 is below @sky_floor 4"))
	_check(not window.is_empty() and window[0].error, "E2b lint: a window below @sky_floor is rejected")
	lv.queue_free()


# --- E8 ------------------------------------------------------------------------------

const ENEMY_MAP := """; @format 2
############
#.r........#
#..........#
#..##.y....#
#..........#
#..........#
############
"""


func test_flyer_and_ceiling_turret() -> void:
	var lv = _level(ENEMY_MAP)
	var p = await _put(lv, 6, 5)
	p.god_mode = true
	var fly = _first_actor(lv, Flyer)
	var tur = _first_actor(lv, CeilingTurret)
	_check(fly != null and fly.span == Vector2(5 * T + 7.0, 10 * T - 7.0) and tur != null,
			"E8: the flyer's patrol is the free span of its row, up to the walls")
	var x_lo := INF
	var x_hi := -INF
	var y_lo := INF
	var y_hi := -INF
	var inside_solid := false
	var tur_y: float = tur.position.y
	for i in 240:
		await physics_frame
		x_lo = minf(x_lo, fly.position.x)
		x_hi = maxf(x_hi, fly.position.x)
		y_lo = minf(y_lo, fly.position.y)
		y_hi = maxf(y_hi, fly.position.y)
		for dx in [-7.0, 7.0]:
			if lv.is_solid(floori((fly.position.x + dx) / T), floori((fly.position.y - 6.0) / T)):
				inside_solid = true
	_check(x_hi - x_lo > 40.0 and y_hi - y_lo <= 4.5 and not inside_solid,
			"E8 flyer: hovers along its patrol without gravity or touching solids (x %.0f-%.0f, y %.0f-%.0f)"
			% [x_lo, x_hi, y_lo, y_hi])
	_check(tur.position.y == tur_y and tur.aim.y > -0.25, "E8 ceiling turret: hangs without falling and aims below")
	var first: bool = fly.take_damage(1)
	_check(not first and fly.take_damage(1), "E8 flyer: 2 HP")
	await _drop(lv)
	var covered = _level(ENEMY_MAP.replace("#..##.y....#\n", "#..##.y....#\n;F|.........%\n"))
	_check(_first_actor(covered, Flyer).span.y == 9 * T - 7.0, "E8 flyer: its patrol stops at secret cover")
	await _drop(covered)


const TURRET_BELOW := """; @format 2
#########
#.......#
#..###..#
#...r...#
#.......#
#########
"""


## E8: the ceiling turret aims only into the lower half-plane: a player standing on
## the slab it hangs from (above it) is never shot at, and the barrel stays level.
func test_ceiling_turret_above() -> void:
	var lv = _level(TURRET_BELOW)
	var p = await _put(lv, 4, 1)
	p.god_mode = true
	var tur = _first_actor(lv, CeilingTurret)
	var up := 0
	var shots := 0
	var lowest := 1.0
	for i in 180:
		await physics_frame
		lowest = minf(lowest, tur.aim.y)
		for s in get_nodes_in_group("enemy_shot"):
			shots += 1
			if s.velocity.y < 0.0:
				up += 1
	_check(up == 0 and shots == 0 and lowest >= 0.0,
			"E8 ceiling turret: holds fire at a player above it, aim never above level (%d shot-frames, aim y %.2f)"
			% [shots, lowest])
	p.position = Vector2(5 * T + 8.0, 5 * T)
	await _frames(150)
	_check(tur.aim.y > 0.2, "E8 ceiling turret: turns down toward a player below (aim %s)" % str(tur.aim))
	await _drop(lv)


func test_enemy_sleep() -> void:
	var row := "#" + "w..".repeat(70) + "#"
	var text := "; @format 2\n%s\n%s\n%s\n" % [".".repeat(row.length()), row, "#".repeat(row.length())]
	var lv = _level(text)
	var p = await _put(lv, 2, 1)
	p.god_mode = true
	await _frames(30)
	var walkers: Array = lv.actors.get_children().filter(func(e): return e is Walker)
	var asleep: int = walkers.filter(func(e): return e.process_mode == Node.PROCESS_MODE_DISABLED).size()
	var near_awake: bool = walkers.filter(func(e): return e.position.x < 300.0).all(func(e): return e.process_mode != Node.PROCESS_MODE_DISABLED)
	_check(walkers.size() == 70 and asleep > 20 and near_awake,
			"E8: above 60 enemies the far ones sleep (%d of %d), the near ones run" % [asleep, walkers.size()])
	await _drop(lv)


# --- F2 / F3 / F4 ---------------------------------------------------------------------

const LASER_STILL := """; @format 2
; @def L > phase=0 off=0.5 warn=0.2 on=1
#######
#.....#
L.....#
#.....#
#######
"""
const SHOCK_STILL := """; @format 2
; @def E e phase=0 off=0.4 warn=0.2 on=0.8
#######
#.....#
#.....#
#EEEEE#
"""


func test_f2_switch_on() -> void:
	for text in [LASER_STILL, SHOCK_STILL]:
		var lv = _level(text)
		var p = await _put(lv, 3, 2 if text == SHOCK_STILL else 3)
		var hp0: int = p.hp
		await _frames(30)
		var before: int = p.hp
		await _frames(40)
		_check(before == hp0 and p.hp < hp0, "F2: %s hits a player standing still when it switches on (hp %d -> %d)"
				% ["a laser" if text == LASER_STILL else "an electric floor", hp0, p.hp])
		await _drop(lv)


const TWO_WALLS := """; @format 2
##########
#........#
#......x.#
#......xx#
##########
"""


func test_f3_breaker() -> void:
	var broke := []
	for breaker in [true, false]:
		var lv = _level(TWO_WALLS)
		var walls: Array = lv.breakables.duplicate()
		var shot := PlayerShot.new()
		shot.setup(2, 1)
		shot.breaker = breaker
		shot.position = Vector2(2 * T, 3 * T)
		lv.add_child(shot)
		await _frames(30)
		broke.append(walls.filter(func(w): return not is_instance_valid(w) or w.is_queued_for_deletion()).size())
		await _drop(lv)
	_check(broke == [2, 0], "F3: one breaker shot breaks both walls it overlaps (breaker, plain: %s)" % str(broke))


const CRUSH_MAP := """; @format 2
##########
#........#
#........#
#...#x...#
#...#x...#
##########
"""


func test_f4_crush_sight() -> void:
	var broken := []
	for text in [CRUSH_MAP, CRUSH_MAP.replace("#x", ".x")]:
		var lv = _level(text)
		var wall = lv.breakables[0]
		var p = await _put(lv, 2, 4)
		p.setup_party(["sable"], 16)
		p.attack.style = 1
		p.facing = 1
		await _frames(2)
		await _saber_combo(p)
		broken.append(not is_instance_valid(wall) or wall.is_queued_for_deletion())
		await _drop(lv)
	_check(broken == [false, true], "F4: the crush breaks a cracked wall only in sight, never through a solid %s" % str(broken))


# --- F5 ------------------------------------------------------------------------------

const FUTURE_PRISM := """; @id prism_gecko
; @format 2
; @def H + id=prism_gecko_vault
; @def L + id=prism_gecko_lab
#H.L#
#####
"""
const FUTURE_TRAINING := """; @id training
#...#
#####
"""


## F5: the save follows the maps on every load, whatever its version. While a stage's
## map is unchanged nothing of it changes; once its map gives stable tank ids, its old
## tile-keyed ids and older best times go, the HP bonus is recounted, and a second load
## changes nothing.
func test_f5_save_follows_maps() -> void:
	var GameScript = load("res://scripts/autoload/game.gd")
	var path := "user://level_engine_test_migrate.json"
	# A version 1 save as the old code wrote it: two tanks today's maps still place,
	# one stale tile id (no tank there), and a bonus that does not match.
	_write_json(path, {"version": 1, "unlocked": ["brave_1", "ranger_2"], "cleared": ["training"],
			"collected": ["prism_gecko_hp_130_16", "terra_pangolin_hp_91_9", "prism_gecko_hp_3_3"], "hp_bonus": 8,
			"records": {"training": {"best": 61.5, "nodmg": true}}, "party": ["ix", "echo"]})
	var g = GameScript.new()
	g.save_path = path
	g.new_game()
	var ok: bool = g.load_game()
	_check(ok and g.data.collected == ["prism_gecko_hp_130_16", "terra_pangolin_hp_91_9"] and g.data.hp_bonus == 4
			and g.max_hp() == 20 and g.record("training").get("best") == 61.5 and g.data.shortcuts.is_empty()
			and g.is_unlocked("brave_1") and g.is_cleared("training") and g.party() == ["ix", "echo"],
			"F5: a version 1 save keeps the tanks today's maps place and its best times, drops a stale tile id, recounts the bonus (%s, %d)"
			% [str(g.data.collected), g.data.hp_bonus])
	var written = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(typeof(written) == TYPE_DICTIONARY and int(written.get("version", 0)) == 2 and written.has("shortcuts"),
			"F5: the save is written back as version 2")
	g.free()
	# The maps change: prism_gecko becomes a format 2 map with stable tank ids, training
	# stays format 1 (terra_pangolin has no map in this set: kept as it is).
	var dir := "user://le_future_maps"
	DirAccess.make_dir_recursive_absolute(dir)
	_write_text(dir.path_join("prism_gecko.txt"), FUTURE_PRISM)
	_write_text(dir.path_join("training.txt"), FUTURE_TRAINING)
	# A save written between the two releases: version 2, today's tile ids, and the
	# new stable tank already taken once.
	_write_json(path, {"version": 2, "collected": ["prism_gecko_hp_130_16", "terra_pangolin_hp_91_9", "prism_gecko_vault"],
			"hp_bonus": 6, "records": {"prism_gecko": {"best": 80.0, "nodmg": false}, "training": {"best": 50.0, "nodmg": false}},
			"shortcuts": {"prism_gecko": ["b", 3]}})
	var g2 = GameScript.new()
	g2.save_path = path
	g2.maps_dir = dir
	g2.new_game()
	ok = g2.load_game()
	_check(ok and g2.data.collected == ["terra_pangolin_hp_91_9", "prism_gecko_vault"] and g2.max_hp() == 20
			and g2.record("prism_gecko").is_empty() and g2.record("training").get("best") == 50.0
			and g2.shortcut_groups("prism_gecko") == ["b"],
			"F5: once a map has stable ids, its old tile ids and older best time go, the rest stays (%s, max hp %d)"
			% [str(g2.data.collected), g2.max_hp()])
	g2.collect("prism_gecko_lab")
	g2.add_hp_bonus(GameScript.TANK_HP)
	g2.record_clear("prism_gecko", 95.0, true)
	g2.save_game()
	var g3 = GameScript.new()
	g3.save_path = path
	g3.maps_dir = dir
	g3.new_game()
	ok = g3.load_game()
	_check(ok and g3.data.collected == g2.data.collected and g3.max_hp() == 22 and g3.record("prism_gecko").get("best") == 95.0
			and g3.record("prism_gecko").get("map") == 2,
			"F5: the next load changes nothing (new tank and best time on the new map kept, max hp %d)" % g3.max_hp())
	g2.free()
	g3.free()
	for f in ["prism_gecko.txt", "training.txt"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write_json(path: String, value) -> void:
	_write_text(path, JSON.stringify(value))


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


# --- F7 / F8 ---------------------------------------------------------------------------

const FLAT := """; @format 2
################
#..............#
#..............#
#..............#
#######........#
#..............#
################
"""


func test_f7_reveal_and_hover() -> void:
	var lv = _level(FLAT)
	var p = await _put(lv, 3, 3)
	p.setup_party(["ix", "sable"], 16)
	p.apply_armor("ultimate")
	lv.set_reveal(true)
	var with_ix: bool = lv.reveal
	p.swap()
	var with_sable: bool = lv.reveal
	var hover: float = p.hover_left
	p.swap()
	_check(with_ix and not with_sable and lv.reveal, "F7: the stage reveal shows only while IX is active")
	_check(hover == 0.0, "F7: a tag out of Ultimate IX gives SABLE no hover (%.2f)" % hover)
	await _drop(lv)


func test_f8_coyote_dash() -> void:
	var lv = _level(FLAT)
	var p = await _put(lv, 3, 3)
	p.in_dir = 1
	p.in_dash = true
	var jumped := false
	for i in 60:
		await physics_frame
		if not jumped and not p.is_on_floor() and p.velocity.y >= 0.0:
			p.in_jump = true
			jumped = true
		elif jumped and p.velocity.y < 0.0:
			break
	await _frames(2)
	_check(jumped and p.velocity.y < 0.0 and p.dash_momentum and absf(p.velocity.x - p.dash_speed) < 1.0,
			"F8: a coyote jump after dashing off a ledge keeps the dash speed (vx %.0f)" % p.velocity.x)
	p.in_jump = false
	p.in_dash = false
	await _drop(lv)


# --- helpers -------------------------------------------------------------------------

func _level(text: String, stage := "") -> Node2D:
	var lv = Level.new()
	lv.stage_id = stage
	root.add_child(lv)
	lv.load_from_text(text)
	return lv


func _put(lv: Node2D, cx: int, cy: int):
	var p = Player.new()
	p.scripted = true
	p.position = Vector2(cx * T + T / 2.0, (cy + 1) * T)
	p.env = lv
	lv.add_child(p)
	await _frames(3)
	return p


func _first(lv: Node, script: Script):
	for c in lv.get_children():
		if c.get_script() == script:
			return c
	return null


func _first_actor(lv: Node, script: Script):
	for c in lv.actors.get_children():
		if c.get_script() == script:
			return c
	return null


## SABLE's three-hit combo (run_tests.gd _saber_combo).
func _saber_combo(p) -> void:
	p.in_shoot = true
	await physics_frame
	p.in_shoot = false
	var presses := 1
	for f in 120:
		await physics_frame
		var a = p.attack
		if presses < 3 and not p.in_shoot and a.swing == presses and a.swing_t > a.swing_len * 0.5:
			p.in_shoot = true
			presses += 1
		else:
			p.in_shoot = false


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _drop(lv: Node) -> void:
	for s in get_nodes_in_group("player_shot"):
		s.queue_free()
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	lv.queue_free()
	await process_frame
	await physics_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)
