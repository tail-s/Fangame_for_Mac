extends SceneTree
## GRAVITY ALBATROSS: stage layout, main-line route checks and boss fight (headless).
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/boss_gravity_albatross_test.gd

const Level = preload("res://scripts/level/level.gd")
const Player = preload("res://scripts/player/player.gd")
const Albatross = preload("res://scripts/enemies/gravity_albatross.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")

const STAGE := "res://levels/gravity_albatross.txt"
const T := 16.0

var _pass := 0
var _fail := 0


func _initialize() -> void:
	InputSetup.register()
	_run_all.call_deferred()


func _run_all() -> void:
	await test_stage_layout()
	await test_low_gravity_route()
	await test_lift_route()
	await test_mover_route()
	await test_relay_needs_flight()
	await test_relay_and_boss_doors()
	await test_fight()
	await test_weakness_and_death()
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


# --- stage ---------------------------------------------------------------------------
## The map is BIBLE 7.3 (212 x 46): dock, keel bay (low gravity), gantry (lifts and bobbing
## platforms), hull deck / hold 2, stern shaft, hangar. Secrets and checkpoints are proved
## in tests/stage_gravity_albatross_test.gd; these checks drive the main line's devices.

func test_stage_layout() -> void:
	var lv = _level()
	var m: Dictionary = lv.meta
	_check(m.get("id") == "gravity_albatross" and m.get("name") == "GRAVITY ALBATROSS"
			and m.get("order") == "2" and m.get("desc", "").contains("REFRACTION BEAM"),
			"metadata: id / name / order / desc")
	_check(m.get("boss") == "res://scripts/enemies/gravity_albatross.gd" and m.get("weapon") == "gravity_wing",
			"metadata: boss script and Gravity Wing reward")
	_check(m.get("hidden_boss") == "res://scripts/enemies/fragment_lambda.gd" and m.get("hidden_id") == "fragment"
			and m.get("hidden_require") == "bosses:6+eclipse", "metadata: hidden boss FRAGMENT")
	_check(lv.has_boss(), "stage has a boss room")
	_check(lv.boss_arena.size == Vector2(352, 176), "main arena is 22 x 11 tiles (%s)" % str(lv.boss_arena.size))
	_check(lv.has_arena("hidden") and lv.arenas.hidden.rect.size == Vector2(352, 176),
			"hidden arena (b / d / Y) is 22 x 11 tiles")
	_check(lv.arenas.main.door != null and lv.arenas.hidden.door != null, "both arenas have a door")
	_check(lv.width == 212 and lv.height == 46, "stage size %dx%d (BIBLE 7.3: 212 x 46)" % [lv.width, lv.height])
	_check(lv.spawn != Vector2.ZERO and lv.checkpoints.size() == 8, "spawn and 8 checkpoints (%d)" % lv.checkpoints.size())
	var parts := []
	var hp_tanks := 0
	var movers := {"m": 0, "n": 0}
	for c in lv.entities():
		if c.get("part_id") != null and c.get("kind") == "part":
			parts.append(c.part_id)
		elif c.get("kind") == "hp":
			hp_tanks += 1
		elif c is AnimatableBody2D:
			movers["m" if c.axis == Vector2.RIGHT else "n"] += 1
	_check(parts == ["ranger_2"], "Ranger armor capsule 2/2 (GDD §4-4) %s" % str(parts))
	_check(hp_tanks == 2, "two optional HP-ups (crate pipe, relay) (%d)" % hp_tanks)
	_check(movers.m >= 1 and movers.n >= 2, "moving platforms: %d slide, %d bob" % [movers.m, movers.n])
	var zones := {"lowg": 0, "lift": 0}
	for y in lv.height:
		for x in lv.width:
			var z: String = lv.zone_at(Vector2(x * T + 8.0, y * T + 8.0))
			if zones.has(z):
				zones[z] += 1
	_check(zones.lowg > 400 and zones.lift > 30, "low-g zones and updraft lifts (%s)" % str(zones))
	var reg: Array = Level.load_registry("res://levels")
	var ids := reg.map(func(s): return s.id)
	_check(ids.has("gravity_albatross") and ids.find("gravity_albatross") > ids.find("prism_gecko"),
			"registry lists the stage after Prism Gecko %s" % str(ids))
	await _free(lv)


# --- routes (neutral IX, no armor) ------------------------------------------------------

## Keel bay: the 6-tile teach block only low gravity climbs, then the free girders over the
## vacuum shredder up to CP2's ledge.
func test_low_gravity_route() -> void:
	var lv = _level()
	var p = await _put(lv, Vector2(28 * T + 8.0, 41 * T))
	var ok: bool = await _hop(p, 32 * T + 8.0, 41 * T)
	ok = ok and await _hop(p, 35 * T + 8.0, 35 * T)
	_check(ok, "low gravity: a jump climbs the 6-tile teach block (top r35)")
	ok = ok and await _hop(p, 42 * T + 8.0, 34 * T)
	# G3 hangs up and back over G1: rise past its edge first, then drift onto it.
	ok = ok and await _hop(p, 39 * T + 8.0, 27 * T, 26 * T)
	ok = ok and await _hop(p, 46 * T + 8.0, 24 * T, 23 * T)
	_check(ok and p.is_alive(), "low gravity: girders G1 and G3 over the shredder reach CP2's ledge")
	await _free(lv)


## Gantry, first half: from CP2 through the airlock hatch (switch under the feet) into lift A,
## which carries IX up beside tower T1 onto its top.
func test_lift_route() -> void:
	var lv = _level()
	var p = await _put(lv, Vector2(50 * T + 8.0, 24 * T))
	var on_top := false
	for i in 360:
		p.in_dir = 1
		await physics_frame
		if not p.is_alive():
			break
		if p.is_on_floor() and absf(p.position.y - 19 * T) < 1.0 and p.position.x > 62 * T:
			on_top = true
			break
	p.in_dir = 0
	_check(on_top and lv.open_groups.has("k"), "the airlock hatch opens and lift A carries IX onto tower T1")
	await _free(lv)


## Gantry, second half: bobbing platform n1 from T1 up to lift B, lift B beside tower T2, then
## T2's arm and a jump down onto the hull deck at CP3.
func test_mover_route() -> void:
	var lv = _level()
	var n1 = _mover(lv, 65, 17)
	if n1 == null:
		_check(false, "gantry mover n1 found")
		await _free(lv)
		return
	var p = await _put(lv, Vector2(62 * T + 8.0, 19 * T))
	await _wait_phase(n1, -0.9, false)
	for i in 60:
		p.in_dir = 1 if p.position.x < n1.position.x + 24.0 else 0
		await physics_frame
	p.in_dir = 0
	await _frames(4)
	var boarded: bool = p.is_on_floor() and p.position.x > 65 * T
	await _wait_phase(n1, 0.9, true)
	var on_t2: bool = await _hop(p, 72 * T + 8.0, 8 * T)
	_check(boarded and on_t2, "bobbing n1 lifts IX to lift B, which carries it onto tower T2")
	var on_deck: bool = await _hop(p, 75 * T + 8.0, 8 * T)
	on_deck = on_deck and await _hop(p, 82 * T + 8.0, 12 * T)
	_check(on_deck and p.is_alive(), "T2's arm and a jump down reach the hull deck")
	await _free(lv)


## The FRAGMENT chimney hangs out of reach of a plain jump; Boost flight reaches it once the
## hatch is open (after this stage's boss, `; @alt`).
func test_relay_needs_flight() -> void:
	var under := Vector2(173 * T, 41 * T)
	var lv = _level()
	var p = await _put(lv, under)
	var touched := false
	var rise := 0.0
	for i in 70:
		p.in_jump = i < 40
		p.in_dir = 0
		await physics_frame
		rise = maxf(rise, under.y - p.position.y)
		if lv.zone_at(p.position + Vector2(0, -13)) == "lift":
			touched = true
	_check(not touched and rise > 55.0, "neutral jump (%.0f px) cannot reach the chimney's updraft" % rise)
	await _free(lv)
	lv = _level(true)
	p = await _put(lv, under)
	p.apply_armor("boost")
	p.set_core(100.0)
	p.in_jump = true
	await _frames(18)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	var up := false
	for i in 240:
		await physics_frame
		if p.position.y < 17 * T:
			up = true
			break
	p.in_jump = false
	_check(up, "Boost flight reaches the chimney's updraft and rides it into the relay")
	p.in_dir = -1
	var landed := false
	for i in 120:
		await physics_frame
		if p.is_on_floor() and absf(p.position.y - 20 * T) < 1.0:
			landed = true
			break
	p.in_dir = 0
	_check(landed, "the relay floor is walkable beside the chimney")
	await _free(lv)


## Relay (after layout): float over the spike strip into the hidden room (its trigger fires),
## then the crumble at the relay's west end drops down the return chute into the hangar,
## and the hangar leads on into the main boss room.
func test_relay_and_boss_doors() -> void:
	var lv = _level(true)
	var kinds := []
	lv.boss_triggered.connect(func(kind: String) -> void: kinds.append(kind))
	var p = await _put(lv, Vector2(175 * T + 8.0, 20 * T))
	var ok: bool = await _hop(p, 183 * T, 20 * T)
	for i in 120:
		p.in_dir = 1
		await physics_frame
		if kinds.has("hidden"):
			break
	p.in_dir = 0
	await _frames(3)
	_check(ok and kinds == ["hidden"], "relay: low-g float over the spikes, hidden room trigger fires")
	p.position = Vector2(166 * T + 8.0, 20 * T - 1.0)
	p.velocity = Vector2.ZERO
	await _frames(4)
	var down := false
	for i in 500:
		p.in_dir = -1 if p.position.x > 163 * T + 8.0 else 0
		await physics_frame
		if p.is_on_floor() and p.position.y > 38 * T:
			down = true
			break
	p.in_dir = 0
	_check(down and p.position.x < 165 * T, "the relay's crumble drops down the return chute into the hangar")
	p.position = Vector2(178 * T + 8.0, 41 * T - 1.0)
	await _frames(4)
	for i in 160:
		p.in_dir = 1
		await physics_frame
		if kinds.has("main"):
			break
	p.in_dir = 0
	await _frames(3)
	_check(kinds == ["hidden", "main"], "hangar checkpoint -> boss door -> main trigger fires")
	await _free(lv)


# --- boss ------------------------------------------------------------------------------

func test_fight() -> void:
	var lv = _level()
	var arena: Rect2 = lv.boss_arena
	var p = await _put(lv, Vector2(arena.position.x + 60.0, arena.end.y - 1.0))
	var b = _boss(lv, p)
	var seen := {}
	var inside := true
	var pulled := false
	var dived := false
	for i in 900:
		await physics_frame
		p.invuln_timer = 1.0  # keep the player alive; we only watch the boss
		p.in_dir = 1 if (i / 90) % 2 == 0 else -1
		if Albatross.PATTERN_STATES.has(b.state):
			seen[b.state] = true
		pulled = pulled or b.pulling
		dived = dived or b.state == Albatross.S.DIVE
		if not arena.grow(1.0).has_point(b.position):
			inside = false
		if i == 420:
			b.take_damage(17)
			_check(b.phase2, "boss enters phase 2 after 17 damage (hp %d)" % b.hp)
	_check(seen.size() >= 3, "boss cycles through %d attack patterns %s" % [seen.size(), str(seen.keys())])
	_check(pulled, "gravity well pulls the player")
	_check(inside, "boss stays inside its arena")
	await _free(lv)


func test_weakness_and_death() -> void:
	var lv = _level()
	var arena: Rect2 = lv.boss_arena
	var p = await _put(lv, Vector2(arena.position.x + 60.0, arena.end.y - 1.0))
	var b = _boss(lv, p)
	for i in 90:
		p.invuln_timer = 1.0
		await physics_frame
	_check(b.active, "intro ends, boss is active")
	b.state = Albatross.S.FEATHER
	b.take_damage(2, "buster")
	_check(b.hp == 30 and b.state == Albatross.S.FEATHER, "buster deals plain damage, no stagger")
	b._invuln = 0.0
	var hp0: int = b.hp
	b.take_damage(3, "refraction_beam")
	_check(hp0 - b.hp == ceili(3 * b.weak_mult) and b.state == Albatross.S.STAGGER and b.staggers == 1,
			"Refraction Beam: x%.1f damage (%d) and a stagger" % [b.weak_mult, hp0 - b.hp])
	b._invuln = 0.0
	b.state = Albatross.S.FEATHER
	hp0 = b.hp
	b.take_damage(3, "refraction_beam")
	_check(hp0 - b.hp == ceili(3 * b.weak_mult) and b.staggers == 1 and b.state == Albatross.S.FEATHER,
			"weakness stagger respects the cooldown (no stun lock)")
	for i in 160:
		p.invuln_timer = 1.0
		await physics_frame
	b._invuln = 0.0
	b.take_damage(1, "refraction_beam")
	_check(b.staggers == 2, "stagger available again after the cooldown")
	var done := [false]
	b.defeated.connect(func() -> void: done[0] = true)
	b._invuln = 0.0
	b.take_damage(99)
	for i in 150:
		p.invuln_timer = 1.0
		await physics_frame
	_check(done[0] and not is_instance_valid(b), "lethal damage plays the death sequence and emits defeated")
	await _free(lv)


# --- helpers ------------------------------------------------------------------------------

## after = true: every `; @alt` / `; @change` requirement met (boss already beaten).
func _level(after := false):
	# Tests never write the save; switch memory (airlock k, stern hatch s) starts closed.
	var g = root.get_node_or_null("Game")
	if g != null:
		g.save_enabled = false
		g._sortie_groups = {}
		g.data.erase("shortcuts")
	var lv = Level.new()
	lv.stage_id = "gravity_albatross"
	if after:
		lv.condition = func(_r): return true
	root.add_child(lv)
	lv.load_from_file(STAGE)
	for c in lv.entities():
		if c.is_in_group("enemy"):
			c.queue_free()
	return lv


func _put(lv, feet: Vector2):
	var p = Player.new()
	p.scripted = true
	p.position = feet - Vector2(0, 1)
	lv.add_child(p)
	p.env = lv
	await _frames(4)
	return p


func _boss(lv, p):
	var b = Albatross.new()
	b.arena = lv.boss_arena
	b.position = lv.boss_spawn
	b.player = p
	lv.add_child(b)
	return b


## Jumps (full hold) and steers toward x; true once standing at floor height y. With
## `clear_y`, it rises straight up until the feet are above that height before steering.
func _hop(p, x: float, y: float, clear_y := INF) -> bool:
	p.in_jump = false
	await physics_frame
	p.in_jump = true
	var risen := clear_y == INF
	for i in 420:
		var dx: float = x - p.position.x
		risen = risen or p.position.y < clear_y
		p.in_dir = 0 if absf(dx) < 3.0 or not risen else int(signf(dx))
		await physics_frame
		if not p.is_alive():
			break
		if i > 4 and p.is_on_floor() and absf(p.position.y - y) < 1.0 and absf(dx) < 12.0:
			p.in_jump = false
			p.in_dir = 0
			return true
	p.in_jump = false
	p.in_dir = 0
	return false


func _mover(lv, cx: int, cy: int):
	for c in lv.entities():
		if c is AnimatableBody2D and c.rect.position == Vector2(cx * T, cy * T):
			return c
	return null


## -1 .. 1 along the mover's axis (1 = right end / top).
func _phase(mover) -> float:
	return (mover.position - mover.rect.position).dot(mover.axis) / 48.0


func _wait_phase(mover, value: float, above: bool) -> void:
	for i in 400:
		await physics_frame
		var ph := _phase(mover)
		if (above and ph > value) or (not above and ph < value):
			return


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _free(node: Node) -> void:
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	node.queue_free()
	await process_frame
	await physics_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)
