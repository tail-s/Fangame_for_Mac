extends SceneTree
## Headless tests for the combat feel pass (phase 16-2): hit strength, the light flinch,
## heavy knockback / knockdown / get-up, invincibility, armor and character rules,
## crouch attacks for all three characters and enemy hit-stun.
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/combat_feel_test.gd

const Player = preload("res://scripts/player/player.gd")
const Walker = preload("res://scripts/enemies/walker.gd")
const Turret = preload("res://scripts/enemies/turret.gd")
const EnemyShot = preload("res://scripts/combat/enemy_shot.gd")
const DamageZone = preload("res://scripts/level/damage_zone.gd")
const HitSpark = preload("res://scripts/fx/hit_spark.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const SpriteVisual = preload("res://scripts/player/sprite_visual.gd")
const SaberAttack = preload("res://scripts/player/saber_attack.gd")
const Fennec = preload("res://scripts/enemies/solar_fennec.gd")
const Arca = preload("res://scripts/enemies/arca.gd")
const Narwhal = preload("res://scripts/enemies/cryo_narwhal.gd")
const Eclipse = preload("res://scripts/enemies/eclipse.gd")
const Lambda = preload("res://scripts/enemies/fragment_lambda.gd")
const Albatross = preload("res://scripts/enemies/gravity_albatross.gd")
const Gecko = preload("res://scripts/enemies/prism_gecko.gd")
const Cicada = preload("res://scripts/enemies/pulse_cicada.gd")
const Pangolin = preload("res://scripts/enemies/terra_pangolin.gd")

const FLOOR := Rect2(-400, 100, 1200, 32)
const LIGHT := Player.Hit.LIGHT
const HEAVY := Player.Hit.HEAVY
const AUTO := Player.Hit.AUTO

var _pass := 0
var _fail := 0


## A crawler only 4 px tall: only a shot that sweeps the floor reaches it.
class FlatCrawler:
	extends "res://scripts/enemies/walker.gd"

	func body_size() -> Vector2:
		return Vector2(14, 4)


## Stand-in stage for `player.env`: 200 px wide, no zones.
class FakeLevel:
	extends RefCounted
	var width := 200.0

	func pixel_size() -> Vector2:
		return Vector2(width, 400.0)

	func zone_at(_pos: Vector2) -> String:
		return ""

	func is_ice_at(_pos: Vector2) -> bool:
		return false


func _initialize() -> void:
	InputSetup.register()
	_run_all.call_deferred()


func _run_all() -> void:
	await test_hit_strength()
	await test_sources()
	await test_zone_direction()
	await test_boss_marks()
	await test_light_flinch()
	await test_heavy_knockback()
	await test_knockback_cancels()
	await test_quick_rise()
	await test_walls()
	await test_ledges_and_pits()
	await test_level_edge()
	await test_invincibility()
	await test_spikes()
	await test_defense_super_armor()
	await test_parry_and_immunity()
	await test_echo_crawler()
	await test_tag()
	await test_crouch_shots()
	await test_crouch_rules()
	await test_crouch_slash()
	await test_enemy_hit_stun()
	await test_blink()
	test_sheets()
	print("\n%d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


# --- hit strength -----------------------------------------------------------------------

## Light or heavy by the HP a hit takes (heavy from 4), unless the caller forces it.
func test_hit_strength() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var got := {}
	for dmg in [1, 2, 3, 4, 6]:
		_reset(p)
		p.take_damage(dmg, p.position.x + 10.0)
		got[dmg] = p.last_hit
	_check(got == {1: LIGHT, 2: LIGHT, 3: LIGHT, 4: HEAVY, 6: HEAVY},
			"damage decides: 1-3 HP light, 4+ HP heavy (%s)" % str(got))
	_reset(p)
	p.take_damage(1, p.position.x + 10.0, HEAVY)
	_check(p.last_hit == HEAVY and p.hurt_phase == Player.Hurt.KNOCKBACK and p.hp == 15,
			"a 1-damage hit forced HEAVY throws the player")
	_reset(p)
	p.take_damage(6, p.position.x + 10.0, LIGHT)
	_check(p.last_hit == LIGHT and p.hurt_phase == Player.Hurt.FLINCH and p.hp == 10,
			"a 6-damage hit forced LIGHT only makes the player flinch")
	# Scaling comes first: Hard (x1.5) and the Boost armor (x1.25).
	_reset(p)
	p.damage_taken_mult = 1.5
	p.take_damage(2, p.position.x + 10.0)
	var hard2: int = p.last_hit
	_reset(p)
	p.take_damage(3, p.position.x + 10.0)
	_check(hard2 == LIGHT and p.last_hit == HEAVY and p.hp == 11,
			"Hard: a 2-damage hit (3 HP) stays light, a 3-damage hit (5 HP) is heavy")
	p.damage_taken_mult = 1.0
	p.apply_armor("boost")
	_reset(p)
	p.take_damage(3, p.position.x + 10.0)
	_check(p.last_hit == HEAVY and p.hp == 12, "Boost armor: 3 damage becomes 4 HP and a heavy hit")
	await _free(w)


## What each kind of damage source asks for, and what really happens on contact.
func test_sources() -> void:
	var w := _world([FLOOR])
	var shot = EnemyShot.new()
	var big = EnemyShot.new()
	big.heavy = true
	var zone = DamageZone.new()
	var slam = DamageZone.new()
	slam.heavy = true
	var foe = Walker.new()
	var plain := Node2D.new()
	var tagged := Node2D.new()
	tagged.set_meta("heavy", true)
	var soft = DamageZone.new()
	soft.heavy = true
	soft.set_meta("heavy", false)
	for n in [shot, big, zone, slam, plain, tagged, soft]:
		w.add_child(n)
	foe.position = Vector2(300, 100)
	w.add_child(foe)
	var asks := [Player.hit_strength_of(shot), Player.hit_strength_of(big), Player.hit_strength_of(zone),
			Player.hit_strength_of(slam), Player.hit_strength_of(foe), Player.hit_strength_of(plain),
			Player.hit_strength_of(tagged), Player.hit_strength_of(soft), Player.hit_strength_of(null)]
	_check(asks == [LIGHT, HEAVY, AUTO, HEAVY, LIGHT, AUTO, HEAVY, LIGHT, AUTO],
			"sources: shot light, heavy shot, zone by damage, heavy zone, small enemy light, meta overrides (%s)"
			% str(asks))
	for n in [shot, big, zone, slam, plain, tagged, soft, foe]:
		n.queue_free()
	await _frames(2)

	# An ordinary shot stays light whatever its damage; a marked one throws.
	var p = await _grounded(w)
	var s = _shot(w, Vector2(40, 85), Vector2(-120, 0), 6)
	await _frames(30)
	_check(p.hp == 10 and p.last_hit == LIGHT and not is_instance_valid(s),
			"an ordinary enemy shot only makes the player flinch, even for 6 damage (hp %d)" % p.hp)
	await _frames(100)
	_reset(p)
	p.position.x = 0.0
	s = _shot(w, Vector2(40, 85), Vector2(-120, 0), 1, true)
	var thrown := false
	for i in 40:
		await physics_frame
		thrown = thrown or p.is_knocked_back()
	_check(p.hp == 15 and thrown and p.position.x < -20.0,
			"a heavy enemy shot throws the player the way it flies (x %.0f)" % p.position.x)
	# A shot coming from behind pushes forward (along its flight), not towards itself,
	# even when its centre is already past the player's when the hit registers.
	await _frames(120)
	_reset(p)
	p.position.x = 0.0
	p.facing = 1
	s = _shot(w, Vector2(2, 85), Vector2(120, 0), 2)
	await _frames(40)
	_check(p.position.x > 3.0, "a shot from behind pushes the player forward (x %.1f)" % p.position.x)
	# Contact with a crawler: light. A damage zone: by damage, or heavy when marked.
	await _frames(120)
	_reset(p)
	p.position.x = 0.0
	foe = Walker.new()
	foe.speed = 0.0
	foe.position = Vector2(4, 100)
	w.add_child(foe)
	await _frames(4)
	_check(p.hp == 14 and p.last_hit == LIGHT and p.hurt_phase == Player.Hurt.FLINCH,
			"touching a crawler is a light hit (hp %d)" % p.hp)
	foe.queue_free()
	var results := []
	for spec in [[3, false], [4, false], [2, true]]:
		await _frames(120)
		_reset(p)
		p.position.x = 0.0
		var z = _zone(w, Rect2(-10, 60, 20, 40), spec[0], spec[1])
		await _frames(4)
		results.append(p.last_hit)
		z.queue_free()
	_check(results == [LIGHT, HEAVY, HEAVY],
			"damage zones: 3 damage light, 4 damage heavy, marked heavy at 2 damage (%s)" % str(results))
	await _free(w)


## A heavy damage zone throws the player away from the zone, whichever way the player
## faces or walks: from the middle line of a pillar / column, from the emitter of a beam
## along the ground.
func test_zone_direction() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	# A 16-px heavy column centred 5 px left of the player's centre: standing facing
	# either way, or walking away from it, the player is thrown right (away from it).
	# Walking into it, the player is thrown away from whichever side of its middle line
	# the body is on when the hit lands.
	var ends := []
	var away_ok := true
	for how in [[-1, 0], [1, 0], [1, 1], [-1, -1]]:
		await _frames(120)
		_reset(p)
		p.position.x = 0.0
		p.facing = how[0]
		p.in_dir = how[1]
		var z = _zone(w, Rect2(-13, 0, 16, 100), 3, true)
		var x_hit := NAN
		for i in 6:
			await physics_frame
			if p.is_hurt() and is_nan(x_hit):
				x_hit = p.position.x
				p.in_dir = 0
		p.in_dir = 0
		z.queue_free()
		var thrown: bool = p.is_knocked_back()
		while p.is_hurt():
			await physics_frame
		ends.append(snappedf(p.position.x, 0.1))
		away_ok = away_ok and thrown and signf(p.position.x - x_hit) == signf(x_hit - -5.0)
	_check(away_ok and ends[0] > 30.0 and ends[1] > 30.0 and ends[2] > 30.0,
			"a pillar beside the player throws it away from the pillar: facing left / right, walking out of it, walking into it (end x %s)"
			% str(ends))
	# A heavy column sweeping in from behind (150 px/s) catches a player running the same
	# way (90 px/s): thrown on ahead of it, not back through it.
	await _frames(120)
	_reset(p)
	p.position.x = 0.0
	p.in_dir = 1
	await _frames(3)
	var sweep = _zone(w, Rect2(-48, 0, 16, 100), 3, true)
	var vx_hit := 0.0
	var beam_at := 0.0
	var body_at := 0.0
	for i in 120:
		sweep.position.x += 150.0 / 60.0
		await physics_frame
		if p.is_hurt():
			vx_hit = p.velocity.x
			beam_at = sweep.position.x - 40.0
			body_at = p.position.x
			break
	p.in_dir = 0
	sweep.queue_free()
	_check(vx_hit > 50.0 and beam_at < body_at,
			"a column sweeping in from behind throws the player on ahead of it (beam %.0f, body %.0f, vx %.0f)"
			% [beam_at, body_at, vx_hit])
	while p.is_hurt():
		await physics_frame
	# A heavy lane along the floor has no side: its emitter (`from_x`) decides; without
	# one the player is pushed back the way it faced away from.
	var pushed := []
	for emitter in [-80.0, 80.0, NAN]:
		await _frames(120)
		_reset(p)
		p.position.x = 0.0
		p.facing = 1
		await _frames(2)
		var lane = _zone(w, Rect2(-100, 92, 200, 8), 3, true)
		lane.from_x = emitter
		await _frames(3)
		pushed.append(signf(p.velocity.x))
		lane.queue_free()
		while p.is_hurt():
			await physics_frame
	_check(pushed == [1.0, -1.0, -1.0],
			"a floor lane throws away from its emitter (left: right, right: left), else backwards (%s)" % str(pushed))
	await _free(w)


## Boss attacks marked heavy: rushes, slams and dives by state; big beams, pillars,
## shrapnel and the charged shot on the objects the boss spawns.
func test_boss_marks() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.god_mode = true
	var by_state := [
		[Fennec, "SOLAR FENNEC", [Fennec.S.DASH], [Fennec.S.IDLE, Fennec.S.DASH_WIND, Fennec.S.SKID]],
		[Narwhal, "CRYO NARWHAL", [Narwhal.S.CHARGE, Narwhal.S.WAVE_SLAM], [Narwhal.S.IDLE, Narwhal.S.SWIM, Narwhal.S.BREATH]],
		[Albatross, "GRAVITY ALBATROSS", [Albatross.S.SWOOP, Albatross.S.DIVE], [Albatross.S.IDLE, Albatross.S.FEATHER]],
		[Pangolin, "TERRA PANGOLIN", [Pangolin.S.ROLL, Pangolin.S.DROP, Pangolin.S.ERUPT], [Pangolin.S.IDLE, Pangolin.S.REAR]],
		[Gecko, "PRISM GECKO", [Gecko.S.DROP, Gecko.S.LEAP], [Gecko.S.IDLE, Gecko.S.RUN, Gecko.S.WALL_FIRE]],
	]
	for row in by_state:
		var b = row[0].new()
		var ok := true
		for st in row[2]:
			b.state = st
			ok = ok and Player.hit_strength_of(b) == HEAVY
		for st in row[3]:
			b.state = st
			ok = ok and Player.hit_strength_of(b) == AUTO
		_check(ok, "%s: touching it in a rush / slam state is heavy, otherwise by damage" % row[1])
		b.free()
	var ecl = Eclipse.new()
	ecl.state = Eclipse.S.MIRROR_RUSH
	ecl._step = 1
	var rush := Player.hit_strength_of(ecl)
	ecl._step = 0
	var wind := Player.hit_strength_of(ecl)
	ecl.state = Eclipse.S.RUN_GUN
	_check(rush == HEAVY and wind == AUTO and Player.hit_strength_of(ecl) == AUTO,
			"ECLIPSE: the mirror rush is heavy only while it dashes")
	# Its charged shot: the big centre shot is heavy, tap shots are not.
	ecl.arena = Rect2(-200, -60, 400, 160)
	ecl.player = p
	ecl.position = Vector2(120, 80)
	w.add_child(ecl)
	await _frames(2)
	ecl.phase2 = true
	ecl._fire_charge(Vector2.LEFT)
	ecl._fire_tap(Vector2.LEFT)
	var shots := {}
	for s in get_nodes_in_group("enemy_shot"):
		shots[s.damage] = shots.get(s.damage, []) + [Player.hit_strength_of(s)]
	_check(shots.get(4, []) == [HEAVY] and shots.get(2, []).size() == 3 and not shots[2].has(HEAVY),
			"ECLIPSE: the charged centre shot is heavy, side and tap shots are light (%s)" % str(shots))
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	ecl.queue_free()
	await _frames(2)

	# Objects spawned by bosses.
	var beam = Arca.Beam.new()
	var field = Arca.Field.new()
	var shard = Arca.PanelShard.new()
	var drone = Arca.Drone.new()
	var pillar = Narwhal.IcePillar.new()
	var icicle = Narwhal.Icicle.new()
	for n in [beam, field, shard, drone, pillar, icicle]:
		w.add_child(n)
	var asks := [Player.hit_strength_of(beam), Player.hit_strength_of(field), Player.hit_strength_of(shard),
			Player.hit_strength_of(drone), Player.hit_strength_of(pillar), Player.hit_strength_of(icicle)]
	_check(asks == [HEAVY, AUTO, HEAVY, LIGHT, HEAVY, LIGHT],
			"ARCA laser and shrapnel, NARWHAL ice pillars heavy; field by damage; drones and icicles light (%s)"
			% str(asks))
	for n in [beam, field, shard, drone, pillar, icicle]:
		n.queue_free()

	var fen = _boss(w, Fennec, p)
	var cic = _boss(w, Cicada, p)
	var lam = _boss(w, Lambda, p)
	await _frames(2)
	var pil = fen._zone(Rect2(0, 0, 20, 100), 3, true)
	var mirage = fen._zone(Rect2(0, 0, 20, 20), 2)
	_check(Player.hit_strength_of(pil) == HEAVY and Player.hit_strength_of(mirage) == AUTO,
			"SOLAR FENNEC: pillar / lance zones are heavy, mirage zones go by damage")
	cic._add_hazard([Rect2(0, 0, 10, 100)], 1.0, 1.0, 3, true)
	cic._add_hazard([Rect2(40, 90, 30, 10)], 1.0, 1.0, 2, false)
	var bolts := []
	for h in cic._hazards:
		bolts.append(Player.hit_strength_of(h))
	_check(bolts == [HEAVY, AUTO], "PULSE CICADA: lightning strikes are heavy, live floor lanes go by damage (%s)" % str(bolts))
	lam._make_beam()
	_check(Player.hit_strength_of(lam._beam) == HEAVY, "FRAGMENT Λ: the lattice lasers are heavy")
	for b in [fen, cic, lam]:
		b.queue_free()
	await _free(w)


# --- light hit ---------------------------------------------------------------------------

func test_light_flinch() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var x0: float = p.position.x
	p.take_damage(2, x0 + 10.0)
	_check(p.is_hurt() and p.hurt_phase == Player.Hurt.FLINCH and p.velocity.x < 0.0 and p.facing == 1,
			"light hit: flinch, pushed away from the source, still facing the same way")
	p.in_dir = 1
	p.in_jump = true
	var frames := 0
	var anims := {}
	while p.is_hurt() and frames < 120:
		await physics_frame
		await process_frame
		frames += 1
		if p.is_hurt():
			anims[p.visual.anim] = true
	p.in_dir = 0
	p.in_jump = false
	var want := int(round(p.hurt_time * 60.0))
	_check(absi(frames - want) <= 1 and p.hurt_time >= 0.2 and p.hurt_time <= 0.3,
			"flinch: no control for %.2f s (%d frames)" % [p.hurt_time, frames])
	var dx: float = p.position.x - x0
	_check(dx < -4.0 and dx > -14.0 and p.is_on_floor(),
			"flinch: a small push (%.1f px), feet stay on the ground, input ignored" % dx)
	_check(anims.keys() == ["hurt"], "flinch plays the \"hurt\" pose (%s)" % str(anims.keys()))
	# From the other side the push goes the other way.
	await _frames(100)
	_reset(p)
	x0 = p.position.x
	p.facing = 1
	p.take_damage(2, x0 - 10.0)
	await physics_frame
	await process_frame
	var turned: bool = p.visual_facing() == -1 and p.visual._rig.scale.x < 0.0 and p.facing == 1
	await _frames(20)
	await process_frame
	_check(p.position.x - x0 > 4.0, "a hit from the left pushes right (%.1f px)" % (p.position.x - x0))
	_check(turned and not p.is_hurt() and p.visual_facing() == 1 and p.visual._rig.scale.x > 0.0,
			"a light hit from behind: the flinch is shown turned to the blow, then the player faces on as before")
	# A held charge survives the flinch; letting go during it drops the charge.
	await _frames(100)
	_reset(p)
	p.in_shoot = true
	await _frames(40)
	p.take_damage(2, p.position.x + 10.0)
	await _frames(20)
	_check(p.charging and p.charge_time > 0.9, "a held charge keeps building through a flinch (%.2f s)" % p.charge_time)
	p.in_shoot = false
	await _free(w)


# --- heavy hit ---------------------------------------------------------------------------

func test_heavy_knockback() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var x0: float = p.position.x
	var y0: float = p.position.y
	p.take_damage(5, x0 + 10.0)
	_check(p.hurt_phase == Player.Hurt.KNOCKBACK and p.velocity.x < 0.0 and p.velocity.y < 0.0 and p.facing == 1,
			"heavy hit: thrown up and away from the source, facing it")
	p.in_dir = 1
	var seen := []
	var anims := []
	var air := 0
	var down := 0
	var getup := 0
	var top := y0
	var frames := 0
	while p.is_hurt() and frames < 200:
		await physics_frame
		await process_frame
		frames += 1
		top = minf(top, p.position.y)
		if not p.is_hurt():
			break
		if seen.is_empty() or seen[-1] != p.hurt_phase:
			seen.append(p.hurt_phase)
		if anims.is_empty() or anims[-1] != p.visual.anim:
			anims.append(p.visual.anim)
		match p.hurt_phase:
			Player.Hurt.KNOCKBACK:
				air += 1
			Player.Hurt.DOWN:
				down += 1
			Player.Hurt.GETUP:
				getup += 1
	p.in_dir = 0
	_check(seen == [Player.Hurt.KNOCKBACK, Player.Hurt.DOWN, Player.Hurt.GETUP],
			"heavy hit runs knockback -> down -> get up (%s)" % str(seen))
	_check(anims == ["knockback", "down", "getup"], "... with the poses knockback, down, getup (%s)" % str(anims))
	_check(frames >= 40 and frames <= 54,
			"control is back after %d frames (%.2f s; air %d, down %d, get up %d), under 0.9 s"
			% [frames, frames / 60.0, air, down, getup])
	var dx: float = p.position.x - x0
	_check(dx < -35.0 and dx > -70.0 and y0 - top > 10.0 and absf(p.position.y - y0) < 0.5,
			"thrown %.0f px back in an arc %.0f px high, landing on the floor" % [-dx, y0 - top])
	_check(p.invuln_timer > p.heavy_invuln_time - 0.05 and p.state == Player.State.NORMAL,
			"the full %.1f s of invincibility is left when control returns (%.2f)" % [p.heavy_invuln_time, p.invuln_timer])
	# From behind: thrown forward, turned to face the source.
	await _frames(120)
	_reset(p)
	x0 = p.position.x
	p.facing = 1
	p.take_damage(5, x0 - 10.0)
	_check(p.facing == -1 and p.velocity.x > 0.0, "a heavy hit from behind throws forward and turns the player round")
	await _frames(70)
	# Harder hits throw a little farther.
	var reach := []
	for dmg in [3, 8]:
		await _frames(120)
		_reset(p)
		p.position.x = 0.0
		p.take_damage(dmg, 10.0, HEAVY)
		await _frames(70)
		reach.append(-p.position.x)
	_check(reach[1] > reach[0] + 4.0 and reach[1] < reach[0] * 1.6,
			"speed scales a little with damage (3 HP: %.0f px, 8 HP: %.0f px)" % reach)
	# In the air: knocked out of a jump, still lands and gets up.
	await _frames(120)
	_reset(p)
	p.in_jump = true
	await _frames(14)
	p.in_jump = false
	p.take_damage(5, p.position.x + 10.0)
	var landed := false
	for i in 120:
		await physics_frame
		landed = landed or p.is_down()
		if not p.is_hurt():
			break
	_check(landed and p.is_on_floor() and not p.is_hurt(), "a heavy hit in mid-air ends on the ground and gets up")
	await _free(w)


## A heavy hit ends flight, hover, dashes, wall slides and charges cleanly.
func test_knockback_cancels() -> void:
	var w := _world([FLOOR, Rect2(60, -100, 16, 200)])
	var p = await _grounded(w)
	# Charge + ground dash.
	p.in_shoot = true
	await _frames(40)
	p.in_dash = true
	await _frames(4)
	var dashing: bool = p.is_dashing() and p.charging
	p.take_damage(5, p.position.x + 10.0)
	_check(dashing and not p.is_dashing() and not p.charging and p.charge_time == 0.0 and not p.dash_momentum,
			"heavy hit ends a dash and drops the charge")
	p.in_shoot = false
	p.in_dash = false
	await _frames(70)
	# Flight (Boost armor).
	await _frames(100)
	_reset(p)
	p.apply_armor("boost")
	p.set_core(100.0)
	p.position.x = -60.0
	p.in_jump = true
	await _frames(12)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	await _frames(6)
	var flying: bool = p.flying
	p.take_damage(5, p.position.x + 10.0)
	await _frames(3)
	_check(flying and not p.flying and p.is_knocked_back() and p.velocity.y > -200.0,
			"heavy hit ends a flight (the jump key still held)")
	p.in_jump = false
	await _frames(90)
	# Air dash (Brave armor).
	await _frames(100)
	_reset(p)
	p.apply_armor("brave")
	p.position.x = -60.0
	p.in_jump = true
	await _frames(12)
	p.in_dash = true
	await _frames(4)
	var air_dash: bool = p.air_dashing
	p.take_damage(5, p.position.x + 10.0)
	_check(air_dash and not p.air_dashing and p.is_knocked_back(), "heavy hit ends an air dash")
	p.in_jump = false
	p.in_dash = false
	await _frames(90)
	# Hover (ECHO).
	await _frames(100)
	p.apply_armor("neutral")
	p.setup_party(["echo"], 16)
	_reset(p)
	p.position.x = -60.0
	p.in_jump = true
	await _frames(12)
	p.in_jump = false
	await _frames(2)
	p.in_jump = true
	await _frames(4)
	var hover: bool = p.hovering
	p.take_damage(5, p.position.x + 10.0)
	_check(hover and not p.hovering and p.is_knocked_back(), "heavy hit ends ECHO's hover")
	p.in_jump = false
	await _frames(90)
	# Wall slide (wall at x = 60).
	await _frames(100)
	p.setup_party(["ix"], 16)
	_reset(p)
	p.position.x = 40.0
	p.in_dir = 1
	p.in_jump = true
	await _frames(20)
	p.in_jump = false
	var sliding := false
	for i in 60:
		await physics_frame
		if p.is_wall_sliding():
			sliding = true
			break
	p.take_damage(5, p.position.x + 10.0)
	var kicked := false
	p.in_jump = true
	for i in 30:
		await physics_frame
		kicked = kicked or (p.velocity.y < -200.0)
	p.in_jump = false
	p.in_dir = 0
	_check(sliding and not p.is_wall_sliding() and not kicked and p.position.x < 50.0,
			"heavy hit knocks the player off a wall slide (no wall kick while thrown)")
	await _free(w)


## The get-up (not the lying phase) can be cut short with a fresh jump or dash press.
func test_quick_rise() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var total := {}
	for how in ["none", "jump", "dash"]:
		await _frames(120)
		_reset(p)
		p.position.x = 0.0
		p.take_damage(5, 10.0)
		var frames := 0
		var early := false
		while p.is_hurt() and frames < 200:
			await physics_frame
			frames += 1
			if p.hurt_phase == Player.Hurt.DOWN and frames % 2 == 0 and how == "jump" and not early:
				# A press while still lying does nothing (it is long gone by the get-up).
				p.in_jump = true
				await physics_frame
				frames += 1
				p.in_jump = false
				early = true
				for i in 7:
					await physics_frame
					frames += 1
					if p.hurt_phase != Player.Hurt.DOWN:
						break
			if p.hurt_phase == Player.Hurt.GETUP and how != "none":
				if how == "jump":
					p.in_jump = true
				else:
					p.in_dash = true
		total[how] = frames
		if how == "jump":
			_check(p.state == Player.State.NORMAL and p.velocity.y < -200.0, "jump during the get-up: up at once, jumping")
		elif how == "dash":
			_check(p.is_dashing(), "dash during the get-up: up at once, dashing")
		p.in_jump = false
		p.in_dash = false
		await _frames(40)
	_check(total["jump"] < total["none"] - 8 and total["dash"] < total["none"] - 8 and total["jump"] >= 30,
			"quick rise skips most of the get-up but not the knockdown (%s frames)" % str(total))
	await _free(w)


## Walls and closed doors stop a thrown body: no tunnelling, it drops down the wall.
func test_walls() -> void:
	# A thick wall, and a door-thin (4 px) one, 26 px behind the player.
	for thick in [16.0, 4.0]:
		var w := _world([FLOOR, Rect2(-32.0 - thick, -100, thick, 200)])
		var p = await _grounded(w)
		p.take_damage(Player.KNOCK_DAMAGE_CAP, 10.0, HEAVY)
		var min_x: float = p.position.x
		var at_wall_air := false
		var anims := []
		var frames := 0
		while p.is_hurt() and frames < 200:
			await physics_frame
			await process_frame
			frames += 1
			min_x = minf(min_x, p.position.x)
			if p.position.x < -25.5 and not p.is_on_floor() and p.is_knocked_back():
				at_wall_air = true
			if p.is_hurt() and (anims.is_empty() or anims[-1] != p.visual.anim):
				anims.append(p.visual.anim)
		_check(min_x >= -26.1 and at_wall_air,
				"a %d px wall stops the hardest throw (x never below %.1f), hitting it in mid-air" % [int(thick), min_x])
		_check(p.is_on_floor() and absf(p.position.y - 100.0) < 0.5 and absf(p.position.x + 26.0) < 0.6
				and frames <= 54, "... the body drops down the wall, lands and gets up (%d frames)" % frames)
		# No room to tumble or lie flat there: upright against the wall, then slumped.
		_check(anims == ["knockback", "hurt", "down_wall", "getup"],
				"... shown slammed upright into the wall and slumped against it, never lying inside it (%s)" % str(anims))
		await _free(w)
	# From further away the pose is decided by real contact and once at landing: upright
	# only while touching the wall, never lying flat and then popping into the slump.
	var bad := []
	var kinds := {}
	for d in range(36, 100, 4):
		var w := _world([FLOOR, Rect2(-16, -100, 16, 200)])
		var p = _player(w, Vector2(float(d), 99))
		await _frames(5)
		p.take_damage(5, float(d) + 10.0)
		var seq := []
		while p.is_hurt():
			await physics_frame
			await process_frame
			if not p.is_hurt():
				break
			var a: String = p.visual.anim
			if a == "hurt" and p.position.x > Player.BODY_SIZE.x / 2.0 + 0.5:
				bad.append("upright %.1f px off the wall (d %d)" % [p.position.x - 6.0, d])
			if seq.is_empty() or seq[-1] != a:
				seq.append(a)
		if seq.has("down") and seq.has("down_wall"):
			bad.append("%s (d %d)" % [str(seq), d])
		kinds[",".join(seq)] = true
		await _free(w)
	_check(bad.is_empty() and kinds.size() >= 2,
			"thrown at a wall from 36-96 px: no pose pops (%s) %s" % [" | ".join(kinds.keys()), str(bad)])


## Thrown off a ledge: tumbles, then recovers in the air; over a pit it dies as usual.
func test_ledges_and_pits() -> void:
	# A platform ending 12 px behind the player, the next floor 150 px below.
	var w := _world([Rect2(-12, 100, 400, 32), Rect2(-400, 250, 400, 32)])
	var p = await _grounded(w)
	p.take_damage(5, 10.0)
	var frames := 0
	while p.is_hurt() and frames < 200:
		await physics_frame
		frames += 1
	var air_recover: bool = not p.is_on_floor() and p.position.y > 101.0 and p.state == Player.State.NORMAL
	_check(air_recover and frames <= int(p.knock_air_time * 60.0) + 2,
			"knocked off a ledge: control returns in mid-air after %d frames (max %.1f s)" % [frames, p.knock_air_time])
	_check(p.invuln_timer > p.heavy_invuln_time - 0.05, "... still with the full invincibility")
	p.in_dir = 1
	await _frames(10)
	_check(p.velocity.x > 0.0, "... and the player can steer again")
	p.in_dir = 0
	await _wait_land(p, 200)
	_check(p.is_on_floor() and p.position.y > 240.0 and p.is_alive(), "... landing below unharmed")
	await _free(w)

	# The same throw over a pit: falling past kill_y kills, invincible or not.
	w = _world([Rect2(-12, 100, 400, 32)])
	p = await _grounded(w)
	p.kill_y = 180.0
	var died := [false]
	p.died.connect(func() -> void: died[0] = true)
	p.take_damage(5, 10.0)
	await _frames(120)
	_check(died[0] and not p.is_alive(), "knocked into a pit: dies as usual")
	await _free(w)

	# Thrown towards a ledge from further away: it never comes to rest over the drop.
	# Landing on the platform it skids to a stop at the edge, slumped sitting when there
	# is no floor for its head to lie on; landing with only the edge of its body on the
	# platform it slips off and recovers in the air.
	var rests := []
	var over := []
	for d in [36, 40, 44, 48, 56, 64, 72, 80]:
		w = _world([Rect2(-float(d), 100, 500, 32), Rect2(-400, 250, 400 - float(d), 32)])
		p = await _grounded(w)
		p.take_damage(5, 10.0)
		var poses := {}
		var worst := -99.0
		while p.is_hurt():
			await physics_frame
			await process_frame
			if p.is_down():
				# How far the feet are past the edge (> 0: over the drop).
				worst = maxf(worst, -float(d) - p.position.x)
				poses[p.visual.anim] = true
				# Lying flat needs floor under the head (LIE_ROOM behind the feet).
				if p.visual.anim == "down" and p.position.x + float(d) < Player.LIE_ROOM + 6.0:
					over.append("lies flat %d px from the edge (d %d)" % [int(p.position.x + d), d])
		if worst > 1.0:
			over.append("rests %.1f px over the edge (d %d)" % [worst, d])
		rests.append("%d:%s" % [d, "air" if poses.is_empty() else ",".join(poses.keys())])
		await _free(w)
	_check(over.is_empty() and rests[0].ends_with("air") and rests[-1].contains("down"),
			"near a ledge the body never lies or rests over the drop (%s) %s" % [" ".join(rests), str(over)])

	# The floor gives way under a lying body: it tumbles again and recovers in the air.
	w = _world([Rect2(-400, 250, 1200, 32)])
	var ledge := StaticBody2D.new()
	ledge.collision_layer = 1
	var lcs := CollisionShape2D.new()
	var lshape := RectangleShape2D.new()
	lshape.size = Vector2(400, 32)
	lcs.shape = lshape
	lcs.position = Vector2(0, 116)
	ledge.add_child(lcs)
	w.add_child(ledge)
	p = await _grounded(w)
	p.take_damage(5, 10.0)
	var seq := []
	var lay_in_air := false
	frames = 0
	while p.is_hurt() and frames < 200:
		await physics_frame
		frames += 1
		if p.is_hurt() and (seq.is_empty() or seq[-1] != p.hurt_phase):
			seq.append(p.hurt_phase)
		if p.hurt_phase == Player.Hurt.DOWN and is_instance_valid(ledge):
			ledge.queue_free()
		if p.is_down() and not p.is_on_floor() and p.position.y > 101.0:
			lay_in_air = true
	_check(seq == [Player.Hurt.KNOCKBACK, Player.Hurt.DOWN, Player.Hurt.KNOCKBACK] and not lay_in_air
			and not p.is_on_floor() and p.state == Player.State.NORMAL,
			"floor gone while lying: tumbles again, control back in mid-air after %d frames (%s)" % [frames, str(seq)])
	await _free(w)

	# Thrown onto lower ground: a longer fall shortens the time on the ground, so control
	# is never lost for longer than on flat ground (knock_max_time).
	var lost := []
	var max_time := 0.0
	for drop in [0, 16, 32, 48]:
		w = _world([Rect2(-12, 100, 400, 32), Rect2(-400, 100 + drop, 388, 32)])
		p = await _grounded(w)
		p.take_damage(5, 10.0)
		frames = 0
		while p.is_hurt() and frames < 200:
			await physics_frame
			frames += 1
		lost.append(frames)
		max_time = p.knock_max_time
		await _free(w)
	_check(lost.max() <= int(round(max_time * 60.0)) + 1 and max_time + 0.07 < 0.9,
			"thrown onto a step 0 / 16 / 32 / 48 px lower: control back within %.2f s (%s frames; + 0.07 s hit-stop)"
			% [max_time, str(lost)])


## A stage edge without a wall: the thrown body stops at it.
func test_level_edge() -> void:
	var w := _world([FLOOR])
	var p = _player(w, Vector2(20, 99))
	var lv := FakeLevel.new()
	p.env = lv
	await _frames(5)
	p.take_damage(8, 30.0)
	var min_x: float = p.position.x
	while p.is_hurt():
		await physics_frame
		min_x = minf(min_x, p.position.x)
	_check(min_x >= Player.BODY_SIZE.x / 2.0 - 0.01, "a throw never leaves the stage on the left (min x %.1f)" % min_x)
	await _frames(100)
	_reset(p)
	p.position.x = 180.0
	p.take_damage(8, 170.0)
	var max_x: float = p.position.x
	while p.is_hurt():
		await physics_frame
		max_x = maxf(max_x, p.position.x)
	_check(max_x <= lv.width - Player.BODY_SIZE.x / 2.0 + 0.01, "... nor on the right (max x %.1f)" % max_x)
	# The Defense armor's braced slide stops there too.
	await _frames(100)
	_reset(p)
	p.apply_armor("defense")
	p.position.x = 8.0
	p.take_damage(8, 20.0)
	min_x = p.position.x
	for i in 40:
		await physics_frame
		min_x = minf(min_x, p.position.x)
	_check(p.last_hit == HEAVY and not p.is_hurt() and min_x >= Player.BODY_SIZE.x / 2.0 - 0.01,
			"... and the Defense armor's braced slide stays inside it (min x %.1f)" % min_x)
	p.apply_armor("neutral")
	await _free(w)


# --- invincibility ------------------------------------------------------------------------

func test_invincibility() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	# Light: invincible from the hit until 1.2 s after the flinch ends.
	p.take_damage(2, p.position.x + 10.0)
	var hp1: int = p.hp
	p.take_damage(2, p.position.x + 10.0)
	var control := -1
	var open := -1
	for i in 200:
		await physics_frame
		if control < 0 and not p.is_hurt():
			control = i
		p.take_damage(1, p.position.x + 10.0)
		if p.hp < hp1:
			open = i
			break
	_check(p.hp == hp1 - 1 and open >= 0, "a second hit during invincibility does nothing; one right after it lands")
	_check(absi(open - int(round(p.invuln_time * 60.0))) <= 2 and absi((open - control) - 72) <= 2,
			"light hit: invincible for %.2f s, 1.2 s of it after control returns (%d / %d frames)"
			% [p.invuln_time, open, open - control])
	# Heavy: the window ends a fixed 1.5 s after getting up, so it cannot be chained.
	await _frames(120)
	_reset(p)
	p.take_damage(5, p.position.x + 10.0)
	hp1 = p.hp
	control = -1
	open = -1
	for i in 400:
		await physics_frame
		if control < 0 and not p.is_hurt():
			control = i
		p.take_damage(5, p.position.x + 10.0)
		if p.hp < hp1:
			open = i
			break
	_check(open >= 0 and control > 0 and absi((open - control) - int(round(p.heavy_invuln_time * 60.0))) <= 2,
			"heavy hit: no second hit while thrown, down or getting up, then %.1f s more (%d frames after control)"
			% [p.heavy_invuln_time, open - control])
	# Enemy shots pass through an invincible player.
	await _frames(150)
	_reset(p)
	p.position.x = 0.0
	p.take_damage(2, 10.0)
	await _frames(20)
	hp1 = p.hp
	var s = _shot(w, Vector2(30, 85), Vector2(-120, 0), 2)
	await _frames(30)
	_check(p.hp == hp1 and is_instance_valid(s) and s.position.x < -10.0,
			"an enemy shot passes through an invincible player")
	s.queue_free()
	await _free(w)


## Spikes kill on touch even during invincibility and during a knockback.
func test_spikes() -> void:
	var w := _world([FLOOR])
	_spikes(w, Rect2(64, 92, 32, 8))
	var p = await _grounded(w)
	p.take_damage(2, p.position.x - 10.0)
	await _frames(20)
	p.in_dir = 1
	var inv_at_death := 0.0
	for i in 90:
		await physics_frame
		if not p.is_alive():
			break
		inv_at_death = p.invuln_timer
	_check(not p.is_alive() and inv_at_death > 0.3, "spikes kill an invincible player (%.2f s left)" % inv_at_death)
	await _free(w)

	w = _world([FLOOR])
	_spikes(w, Rect2(-70, 92, 40, 8))
	p = await _grounded(w)
	p.take_damage(5, 10.0)
	var phase := -1
	for i in 90:
		await physics_frame
		if not p.is_alive():
			break
		phase = p.hurt_phase
	_check(not p.is_alive() and phase == Player.Hurt.KNOCKBACK, "thrown onto spikes: dies during the knockback")
	await _free(w)


# --- armor and character rules --------------------------------------------------------

func test_defense_super_armor() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.apply_armor("defense")
	var x0: float = p.position.x
	p.take_damage(4, x0 + 10.0)
	_check(p.hp == 14 and p.last_hit == LIGHT and p.state == Player.State.NORMAL and not p.is_hurt(),
			"Defense armor: a light hit does not flinch it")
	p.in_dir = 1
	await _frames(10)
	p.in_dir = 0
	_check(p.position.x > x0 + 10.0 and p.invuln_timer > 0.9, "... it keeps walking, invincible for a while")
	await _frames(100)
	_reset(p)
	x0 = p.position.x
	p.take_damage(8, x0 + 10.0)
	var hurt := false
	for i in 30:
		await physics_frame
		hurt = hurt or p.is_hurt()
	var dx: float = p.position.x - x0
	_check(p.hp == 12 and p.last_hit == HEAVY and not hurt and p.is_on_floor(),
			"Defense armor: a heavy hit does not knock it down")
	_check(dx < -5.0 and dx > -20.0, "... it only slides back a little (%.1f px)" % dx)
	_check(p.invuln_timer > p.heavy_invuln_time - 0.6, "... and gets the heavy-hit invincibility")
	# The slide stops at a wall.
	await _free(w)
	w = _world([FLOOR, Rect2(-28, 0, 16, 100)])
	p = await _grounded(w)
	p.apply_armor("defense")
	p.take_damage(8, 10.0)
	await _frames(30)
	_check(p.position.x >= -6.1, "... and never through a wall (x %.1f)" % p.position.x)
	await _free(w)


func test_parry_and_immunity() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["sable"], 16)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	p.take_damage(6, p.position.x + 10.0, HEAVY)
	_check(p.hp == 16 and not p.is_hurt() and p.attack.swing == SaberAttack.Swing.COUNTER,
			"SABLE's parry negates even a heavy hit and counters")
	await _frames(60)
	p.setup_party(["ix"], 16)
	_reset(p)
	p.state = Player.State.SPECIAL
	p.take_damage(6, p.position.x + 10.0, HEAVY)
	var in_special: bool = p.hp == 16 and p.state == Player.State.SPECIAL
	p.state = Player.State.NORMAL
	p.barrier_timer = 1.0
	p.take_damage(6, p.position.x + 10.0, HEAVY)
	var in_barrier: bool = p.hp == 16 and not p.is_hurt()
	p.barrier_timer = 0.0
	p.god_mode = true
	p.take_damage(6, p.position.x + 10.0, HEAVY)
	_check(in_special and in_barrier and p.hp == 16 and not p.is_hurt(),
			"a hit during a special, HEX BARRIER or god mode does nothing")
	p.god_mode = false
	await _free(w)


## ECHO's crawler form only flinches, and never stands up into a low ceiling.
func test_echo_crawler() -> void:
	# A ceiling 24 px (1.5 tiles) over the floor from x = -100 to 100.
	var w := _world([FLOOR, Rect2(-100, 60, 200, 16)])
	var p = _player(w, Vector2(-140, 99))
	p.setup_party(["echo"], 16)
	await _frames(5)
	p.set_mini(true)
	p.in_dir = 1
	await _frames(90)
	p.in_dir = 0
	_check(p.position.x > -80.0 and p.position.x < 80.0, "crawler form is under the 1.5-tile ceiling (x %.0f)" % p.position.x)
	var y0: float = p.position.y
	p.take_damage(8, p.position.x + 10.0, HEAVY)
	_check(p.last_hit == LIGHT and p.hurt_phase == Player.Hurt.FLINCH and p.hp == 8, "crawler form: a heavy hit is only a flinch")
	var stood := false
	for i in 40:
		await physics_frame
		stood = stood or not p.mini
		p.in_down = i % 2 == 0
	p.in_down = false
	_check(not stood and p.mini and absf(p.position.y - y0) < 0.5 and not p.set_mini(false),
			"... and it cannot stand up into the ceiling, hit or not")
	await _free(w)


## A KO still hands over to the partner; a downed character can tag out.
func test_tag() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["ix", "sable"], 16)
	p.take_damage(99, p.position.x + 10.0, HEAVY)
	_check(p.character == "sable" and p.is_alive() and not p.is_hurt() and p.state == Player.State.NORMAL
			and p.invuln_timer > 1.0 and p.hit_blink, "a lethal heavy hit hands over to the partner, who is in control")
	await _frames(120)
	p.heal_full()
	p.setup_party(["ix", "sable"], 16)
	_reset(p)
	p.take_damage(5, p.position.x + 10.0)
	await _frames(3)
	p.in_tag = true
	await _frames(3)
	p.in_tag = false
	_check(p.character == "ix" and p.is_knocked_back(), "no tag while flying through the air")
	var swapped := false
	for i in 60:
		await physics_frame
		if p.is_down():
			# A hit landed just before: a normal tag here would be a TAG COMBO.
			p.register_hit()
			p.in_tag = true
			await _frames(2)
			p.in_tag = false
			swapped = true
			break
	_check(swapped and p.character == "sable" and not p.is_hurt() and p.hp == 16 and p.party[0].hp == 11
			and p.state == Player.State.NORMAL and p.invuln_timer <= 0.3 and not p.hit_blink,
			"knocked down: Tag rescues with the partner (IX keeps 11 HP); like any tag, 0.3 s of invincibility and no combo")
	await _free(w)

	# ECHO goes down in its crawler form: the partner comes in full size and can crouch.
	w = _world([FLOOR])
	p = await _grounded(w)
	p.setup_party(["echo", "ix"], 16)
	p.set_mini(true)
	p.attack.form = "mini"
	p.attack.form_t = 5.0
	p.hp = 1
	p.take_damage(4, p.position.x + 10.0)
	var echo_mod = p._modules["echo"]
	_check(p.character == "ix" and not p.mini and p._body_shape.shape.size == Player.BODY_SIZE
			and p._hurt_shape.shape.size == Player.BODY_SIZE - Vector2(4, 6) and p.walk_speed == 90.0
			and echo_mod.form == "", "ECHO KO'd as a crawler: the partner comes in full size, the form ends")
	p.in_down = true
	await _frames(4)
	var crouched: bool = p.crouching
	p.in_down = false
	await _frames(2)
	_check(crouched and not p.mini and not p.crouching, "... and can crouch (and stand) as usual")
	await _free(w)
	# Inside a 1-tile crawl space there is no room for that: the partner stays ducked in
	# the small body, crawls on and stands up at the first spot with headroom.
	w = _world([FLOOR, Rect2(-60, 68, 120, 16)])
	p = _player(w, Vector2(-100, 99))
	p.setup_party(["echo", "ix"], 16)
	await _frames(5)
	p.set_mini(true)
	p.attack.form = "mini"
	p.attack.form_t = 5.0
	p.in_dir = 1
	await _frames(50)
	p.in_dir = 0
	var inside: bool = p.position.x > -50.0 and p.position.x < 50.0
	p.hp = 1
	p.take_damage(4, p.position.x + 10.0)
	var small_in: bool = p.character == "ix" and p.mini
	p.in_dir = 1
	var stood_at := INF
	for i in 120:
		await physics_frame
		if not p.mini:
			stood_at = p.position.x
			break
	p.in_dir = 0
	_check(inside and small_in and stood_at > 60.0 and stood_at < 70.0 and p._has_headroom(),
			"KO'd in a crawl space: the partner crawls out small and stands up past the ceiling (x %.1f)" % stood_at)
	await _free(w)


# --- crouch attacks -------------------------------------------------------------------

## IX and ECHO: shots from a crouch hit a 12-px crawler, standing tap shots pass over
## it; IX can charge and release while crouched.
func test_crouch_shots() -> void:
	for who in ["ix", "echo"]:
		var hits := []
		for crouch in [false, true]:
			var w := _world([FLOOR])
			var p = await _grounded(w)
			if who == "echo":
				p.setup_party(["echo"], 16)
			var foe = _crawler(w, 60.0)
			p.in_down = crouch
			await _frames(6)
			p.in_shoot = true
			await _frames(2)
			p.in_shoot = false
			await _frames(30)
			hits.append(foe.hp < 99)
			if crouch:
				_check(p.crouching and foe.body_size().y == 12.0, "%s stays crouched while shooting" % who.to_upper())
			await _free(w)
		_check(hits == [false, true], "%s: standing tap shot passes over a 12-px crawler, crouch shot hits it (%s)"
				% [who.to_upper(), str(hits)])
	# Charge and release from a crouch.
	var w := _world([FLOOR])
	var p = await _grounded(w)
	var foe = _crawler(w, 70.0)
	p.in_down = true
	await _frames(6)
	p.in_shoot = true
	await _frames(4)
	foe.hp = 99  # the tap shot that starts the charge already hit
	await _frames(90)
	_check(p.crouching and p.charge_level() == 2, "IX charges to full while crouched")
	p.in_shoot = false
	await _frames(3)
	var full := 0
	for s in get_nodes_in_group("player_shot"):
		if s.level == 2:
			full += 1
	await _frames(30)
	_check(full == 1 and p.crouching and foe.hp <= 96, "... and the charged shot fired from the crouch hits the crawler (hp %d)" % foe.hp)
	await _free(w)
	# ECHO's copy round from a crouch sweeps the ground too: it hits a 4-px-flat crawler
	# that the same round fired standing passes over.
	var copy_hits := []
	for crouch in [false, true]:
		w = _world([FLOOR])
		p = await _grounded(w)
		p.setup_party(["echo"], 16)
		foe = FlatCrawler.new()
		foe.max_hp = 99
		foe.speed = 0.0
		foe.position = Vector2(60, 100)
		w.add_child(foe)
		p.in_down = crouch
		await _frames(6)
		p.in_special = true
		await _frames(2)
		p.in_special = false
		var copy_shots: int = get_nodes_in_group("copy_shot").size()
		await _frames(40)
		copy_hits.append(copy_shots == 1 and foe.hp < 99)
		await _free(w)
	_check(copy_hits == [false, true], "ECHO's copy round: passes over a 4-px crawler standing, hits it from a crouch (%s)"
			% str(copy_hits))


func test_crouch_rules() -> void:
	var w := _world([FLOOR, Rect2(40, 60, 120, 16)])
	var p = await _grounded(w)
	# Turning without walking.
	p.in_down = true
	await _frames(6)
	var x0: float = p.position.x
	var faced := []
	for d in [-1, 1, -1]:
		p.in_dir = d
		await _frames(5)
		faced.append(p.facing)
	p.in_dir = 0
	_check(faced == [-1, 1, -1] and absf(p.position.x - x0) < 0.01 and p.crouching,
			"crouch: facing follows the direction keys without walking")
	# Low hurtbox: a shot at chest height passes over a crouching player.
	p.facing = 1
	var s = _shot(w, Vector2(-60, 80), Vector2(120, 0), 2)
	await _frames(60)
	var ducked: bool = p.hp == 16
	p.in_down = false
	await _frames(10)
	s = _shot(w, Vector2(-60, 80), Vector2(120, 0), 2)
	await _frames(60)
	_check(ducked and p.hp == 14, "crouch: a chest-high shot passes over, and hits once standing")
	# A hit ends the crouch (full hurtbox again).
	await _frames(100)
	_reset(p)
	p.in_down = true
	await _frames(6)
	p.take_damage(2, p.position.x + 10.0)
	_check(not p.crouching and p._hurt_shape.shape.size.y > 18.0, "a hit ends the crouch and restores the hurtbox")
	p.in_down = false
	await _frames(100)
	# A 1.5-tile (24 px) gap: the 26-px body never gets under it — walking, dashing,
	# crouching at the lip or thrown at it — so there is nothing to stand up into.
	_reset(p)
	p.position.x = 0.0
	p.facing = 1
	var max_x := 0.0
	p.in_dir = 1
	await _frames(40)
	max_x = maxf(max_x, p.position.x)
	p.in_dash = true
	await _frames(30)
	max_x = maxf(max_x, p.position.x)
	p.in_dash = false
	p.in_dir = 0
	p.in_down = true
	await _frames(10)
	p.in_down = false
	await _frames(4)
	max_x = maxf(max_x, p.position.x)
	p.take_damage(Player.KNOCK_DAMAGE_CAP, p.position.x - 10.0, HEAVY)
	var thrown: bool = p.is_knocked_back()
	while p.is_hurt():
		await physics_frame
		max_x = maxf(max_x, p.position.x)
	_check(thrown and max_x <= 34.1 and not p.crouching and p._has_headroom(),
			"a 1.5-tile gap is never entered (max x %.1f): standing up always has headroom" % max_x)
	await _free(w)


## SABLE (and IX's Brave blade): a low thrust along the floor from a crouch.
func test_crouch_slash() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.setup_party(["sable"], 16)
	var foe = _crawler(w, 50.0)
	# Something hovering over the crawler, 30 px up: the low thrust passes under it.
	var high = Walker.new()
	high.max_hp = 99
	high.speed = 0.0
	high.position = Vector2(50, 62)
	w.add_child(high)
	var shelf := StaticBody2D.new()
	shelf.collision_layer = 1
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(20, 4)
	cs.shape = shape
	cs.position = Vector2(50, 64)
	shelf.add_child(cs)
	w.add_child(shelf)
	p.in_down = true
	await _frames(8)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	var atk = p.attack
	_check(atk.low and atk.swing == SaberAttack.Swing.DASH and atk.holds_crouch() and atk.locks_movement(),
			"SABLE: attack while crouched starts the crouch slash")
	var box: RectangleShape2D = atk.hitbox.get_child(0).shape
	_check(box.size == SaberAttack.LOW_BOX[0] and atk.hitbox.position == SaberAttack.LOW_BOX[1]
			and atk.hitbox.position.y + box.size.y / 2.0 == 0.0 and atk.hitbox.position.y - box.size.y / 2.0 >= -22.0,
			"... with its own low hitbox along the floor (%s at %s)" % [str(box.size), str(atk.hitbox.position)])
	# Down released, direction and jump pressed mid-slash: stays put and crouched.
	p.in_down = false
	p.in_dir = -1
	p.in_jump = true
	var x0: float = p.position.x
	var held := true
	var pose := {}
	var frames := 0
	while atk.swing != SaberAttack.Swing.NONE and frames < 60:
		await physics_frame
		await process_frame
		frames += 1
		if atk.swing != SaberAttack.Swing.NONE:
			held = held and p.crouching and p.is_on_floor() and p.facing == 1
			pose[p.visual.anim] = true
	p.in_dir = 0
	p.in_jump = false
	_check(held and absf(p.position.x - x0) < 0.01 and frames >= 8 and frames <= 16,
			"... the swordsman stays down and in place until it ends (%d frames)" % frames)
	_check(pose.keys() == ["crouch_slash"], "... in the \"crouch_slash\" pose (%s)" % str(pose.keys()))
	_check(foe.hp == 98 and high.hp == 99, "... it hits the crawler on the floor (hp %d) and passes under what hovers (hp %d)"
			% [foe.hp, high.hp])
	await _frames(6)
	_check(not p.crouching and not atk.low, "... and SABLE stands up afterwards")
	# Standing, the same press is the normal combo.
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	_check(atk.swing == SaberAttack.Swing.COMBO1 and not atk.low, "standing attack is still the combo")
	await _frames(40)
	# Crush style hits harder; IX's Brave blade has the crouch slash too.
	atk.style = 1
	foe.hp = 99
	p.in_down = true
	await _frames(8)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	# Down still held when the slash ends: straight back to the held crouch frame, no
	# bobbing up through the stand-to-crouch frame.
	var held_crouch := int(SpriteVisual.rig("sable").anims.crouch.frames[-1])
	var after := []
	for i in 24:
		await physics_frame
		await process_frame
		if atk.swing == SaberAttack.Swing.NONE:
			after.append(p.visual.frame)
	_check(foe.hp == 97, "crush style: the crouch slash deals 2 (hp %d)" % foe.hp)
	# The crouch slash plays by swing progress over several frames (phase 17): the last
	# one may still show on the frame the swing ends.
	var slash_f: Array = SpriteVisual.rig("sable").anims.crouch_slash.frames.map(func(f) -> int: return int(f))
	var rest := after.filter(func(f: int) -> bool: return not slash_f.has(f))
	_check(not rest.is_empty() and rest.all(func(f: int) -> bool: return f == held_crouch),
			"after a crouch slash with Down held: the held crouch frame at once (%s)" % str(after))
	p.in_down = false
	await _free(w)
	w = _world([FLOOR])
	p = await _grounded(w)
	p.apply_armor("brave")
	foe = _crawler(w, 50.0)
	p.in_down = true
	await _frames(8)
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	var blade_low: bool = p.attack != null and p.attack.low
	await _frames(24)
	_check(blade_low and foe.hp < 99, "IX's Brave blade also slashes low from a crouch (hp %d)" % foe.hp)
	# Switching weapons in the middle of the slash ends it (the blade only runs on the
	# buster slot), so the player is never left stuck in the crouch.
	p.weapons = ["buster", "pulse_ring"]
	p.in_shoot = true
	await _frames(2)
	p.in_shoot = false
	var mid: bool = p.attack.low
	p.in_wnext = true
	await _frames(2)
	p.in_wnext = false
	p.in_down = false
	p.in_dir = 1
	var x1: float = p.position.x
	await _frames(12)
	p.in_dir = 0
	_check(mid and p.current_weapon() == "pulse_ring" and not p.crouching and p.position.x > x1 + 8.0,
			"switching weapons mid-slash ends it: IX stands up and walks")
	await _free(w)


# --- enemies -----------------------------------------------------------------------------

func test_enemy_hit_stun() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w, -60.0)
	p.god_mode = true
	var foe = Walker.new()
	foe.position = Vector2(20, 100)
	w.add_child(foe)
	await _frames(10)
	_check(foe.max_hp == 3 and foe.contact_damage == 2 and foe.velocity.x == -foe.speed,
			"crawler: 3 HP, 2 contact damage, walking towards the player")
	var x0: float = foe.position.x
	foe.take_damage(1, "buster")
	_check(foe.stun > 0.0 and foe.hit_dir == 1.0 and foe.hp == 2, "a hit stuns the crawler and pushes away from the player")
	var sparks := 0
	var spark_ok := false
	for c in w.get_children():
		if c is HitSpark:
			sparks += 1
			spark_ok = c.position.x < foe.position.x and c.position.x > foe.position.x - 8.0 \
					and c.position.y < 100.0 and c.position.y > 88.0 and c.normal.x < 0.0
	_check(sparks == 1 and spark_ok, "... with a spark on the side the blow landed, flying back at the attacker")
	var stunned := 0
	var max_x := x0
	for i in 30:
		await physics_frame
		if foe.stun > 0.0:
			stunned += 1
		max_x = maxf(max_x, foe.position.x)
		if foe.stun <= 0.0 and foe.velocity.x < 0.0:
			break
	_check(stunned >= 6 and stunned <= 10 and max_x - x0 > 1.5 and max_x - x0 < 8.0,
			"crawler hit-stun: stopped for %d frames, pushed back %.1f px" % [stunned, max_x - x0])
	await _frames(3)
	_check(foe.velocity.x == -foe.speed and foe.contact_damage == 2, "... then it walks on")
	# Frozen enemies are not stunned; the killing blow still kills.
	foe.freeze(1.0)
	foe.take_damage(1, "buster")
	_check(foe.stun == 0.0 and foe.hp == 1, "a frozen crawler takes the hit without a stun")
	_check(foe.take_damage(1, "buster"), "the last hit destroys it")
	await _frames(2)

	# Turret: recoil, and its trigger waits out the stun.
	var tur = Turret.new()
	tur.position = Vector2(40, 100)
	tur.fire_interval = 99.0
	w.add_child(tur)
	await _frames(10)
	tur.cooldown = 0.03
	tur.take_damage(1, "buster")
	_check(tur.max_hp == 4 and tur.hp == 3 and tur.stun > 0.0 and tur.hit_dir == 1.0, "turret: 4 HP, a hit stuns it")
	var early := 0
	var frames := 0
	while tur.stun > 0.0 and frames < 30:
		await physics_frame
		frames += 1
		if tur.stun > 0.0:
			early += get_nodes_in_group("enemy_shot").size()
	_check(early == 0 and frames >= 6 and frames <= 10 and absf(tur.position.x - 40.0) < 0.01,
			"turret hit-stun: holds its fire and stays bolted down for %d frames" % frames)
	await _frames(4)
	_check(get_nodes_in_group("enemy_shot").size() == 1, "... then fires the shot it was about to")
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	# Bosses keep super armor: no stun state at all.
	var boss = Fennec.new()
	_check(boss.get("stun") == null and boss.get("hit_stun") == null, "bosses have no hit-stun (flash only)")
	boss.free()
	await _free(w)

	# At the edge of its platform the push never drops a crawler.
	w = _world([Rect2(0, 100, 40, 16), Rect2(-400, 200, 1200, 32)])
	var edge = Walker.new()
	edge.speed = 0.0
	edge.max_hp = 9
	edge.position = Vector2(33, 100)
	w.add_child(edge)
	p = _player(w, Vector2(-60, 199))
	p.god_mode = true
	await _frames(6)
	edge.take_damage(1, "buster")
	var was_stunned: bool = edge.stun > 0.0 and edge.hit_dir == 1.0
	await _frames(20)
	_check(was_stunned and edge.is_on_floor() and absf(edge.position.y - 100.0) < 0.5 and edge.position.x <= 33.5,
			"a crawler at a ledge is stunned but not pushed off it (x %.1f)" % edge.position.x)
	await _free(w)


# --- look ----------------------------------------------------------------------------------

## Invincibility after a hit shows as an on/off flicker of the body once control is
## back (a steady dim with "reduce flashes"); the hit reaction and the white hit flash
## stay solid; effects drawn round the body (slashes, auras) never fade; the short
## windows after a tag, a parry or a special keep the old translucent shimmer.
func test_blink() -> void:
	var w := _world([FLOOR])
	var p = await _grounded(w)
	p.take_damage(2, p.position.x + 10.0)
	var solid := true
	for i in 12:
		await physics_frame
		await process_frame
		if p.is_hurt():
			solid = solid and _body_alpha(p) == 1.0
	_check(solid, "the figure stays solid during the flinch")
	await _frames(6)
	var seen := {}
	var runs := []
	var run := 0
	var last := -1.0
	var node_solid := true
	for i in 36:
		await physics_frame
		await process_frame
		var a: float = _body_alpha(p)
		node_solid = node_solid and p.visual.modulate.a == 1.0
		seen[a] = true
		if a == last:
			run += 1
		else:
			if run > 0:
				runs.append(run)
			run = 1
			last = a
	var keys := seen.keys()
	keys.sort()
	_check(keys == [0.0, 1.0] and runs.size() >= 8 and runs.slice(1).min() >= 2 and runs.slice(1).max() <= 3,
			"invincibility: the whole figure flickers on and off every 2-3 frames (%s)" % str(runs))
	_check(node_solid, "... only the body blinks: the effects the visual draws round it stay solid")
	var game = root.get_node_or_null("Game")
	if game != null:
		game.settings["flashes"] = false
		var dim := {}
		for i in 12:
			await physics_frame
			await process_frame
			dim[_body_alpha(p)] = true
		_check(dim.size() == 1 and dim.keys()[0] > 0.3 and dim.keys()[0] < 0.8,
				"with flashes turned off: a steady dim instead (%s)" % str(dim.keys()))
		# The white flash of a fresh hit: a steady light tint instead of the strobe.
		await _frames(120)
		_reset(p)
		p.take_damage(2, p.position.x + 10.0)
		var tint := {}
		await physics_frame
		for i in 5:
			await process_frame
			tint[snappedf(float(p.visual._mat.get_shader_parameter("amount")), 0.01)] = true
			await physics_frame
		game.settings["flashes"] = true
		_check(tint.keys() == [0.3], "... and the white hit flash is a steady light tint (%s)" % str(tint.keys()))
	else:
		_check(false, "Game autoload missing: cannot test the reduce-flashes look")
	for i in 120:
		await physics_frame
	await process_frame
	_check(p.invuln_timer == 0.0 and _body_alpha(p) == 1.0, "solid again when the invincibility ends")

	# Defense armor (no flinch): the white flash plays out solid before the blinking.
	p.apply_armor("defense")
	_reset(p)
	p.take_damage(8, p.position.x + 10.0)
	var during_flash := []
	var after := {}
	for i in 30:
		await physics_frame
		await process_frame
		if p.hit_flash > 0.0:
			during_flash.append(_body_alpha(p))
		else:
			after[_body_alpha(p)] = true
	_check(not during_flash.is_empty() and during_flash.min() == 1.0 and after.has(0.0),
			"Defense armor: solid under the white flash, then the blink (%s)" % str(during_flash))
	p.apply_armor("neutral")
	await _frames(120)

	# Windows that are not from a hit: never fully invisible.
	p.setup_party(["ix", "sable"], 16)
	_reset(p)
	await _frames(70)
	p.in_tag = true
	var tag_min := 1.0
	var tag_dim := false
	for i in 20:
		await physics_frame
		await process_frame
		p.in_tag = false
		tag_min = minf(tag_min, _body_alpha(p))
		tag_dim = tag_dim or _body_alpha(p) < 1.0
	_check(p.character == "sable" and tag_dim and tag_min >= 0.3, "after a tag: a translucent shimmer, never invisible (min %.2f)" % tag_min)
	await _frames(60)
	p.in_special = true
	await _frames(2)
	p.in_special = false
	p.take_damage(4, p.position.x + 10.0)
	var parry_min := 1.0
	var parry_node := true
	for i in 20:
		await physics_frame
		await process_frame
		parry_min = minf(parry_min, _body_alpha(p))
		parry_node = parry_node and p.visual.modulate.a == 1.0
	_check(p.hp == 16 and parry_min >= 0.3 and parry_node,
			"SABLE's parry counter: the swordsman and the slash stay visible (min %.2f)" % parry_min)
	await _frames(60)
	p.setup_party(["ix"], 16)
	_reset(p)
	p.state = Player.State.SPECIAL
	p._end_special()
	var sp_min := 1.0
	for i in 16:
		await physics_frame
		await process_frame
		sp_min = minf(sp_min, _body_alpha(p))
	_check(sp_min >= 0.3, "the end of a special: never invisible (min %.2f)" % sp_min)
	# Stage clear right after a hit: the victory pose does not blink.
	_reset(p)
	p.take_damage(2, p.position.x + 10.0)
	await _frames(20)
	p.freeze()
	var frozen_min := 1.0
	for i in 20:
		await physics_frame
		await process_frame
		frozen_min = minf(frozen_min, _body_alpha(p))
	_check(frozen_min == 1.0, "frozen for the stage clear: solid")
	await _free(w)


## Alpha of the body drawing (the part rig, composed as one image), which the
## invincibility blink fades.
func _body_alpha(p) -> float:
	return p.visual.body_alpha()


## The part rigs (IX, SABLE, ECHO) and ECLIPSE's baked sheet carry the new animations
## at the end; older frames did not move. Every frame of the shared pose table is there
## (it keeps growing at the end: phase 17 added the attack motions).
func test_sheets() -> void:
	var table_frames: int = load("res://tools/sprites/anims.gd").build().frames.size()
	var old := {"idle": [0, 1, 2, 3, 4, 5], "crouch": [28, 29], "hurt": [36, 37], "victory": [48, 49, 50],
			"warp_in": [51, 52, 53, 54]}
	for id in ["ix", "sable", "echo", "eclipse"]:
		var anims: Dictionary
		var count := 0
		if id == "eclipse":
			var meta: Dictionary = SpriteVisual.sheet(id).meta
			anims = meta.anims
			count = meta.shoulder.size()
		else:
			# Every variant's tables hold every frame.
			var rig: Dictionary = SpriteVisual.rig(id)
			anims = rig.anims
			count = int(rig.frame_count)
			for v in rig.variants:
				var entry: Dictionary = rig.rigs[v]
				if entry.frames.size() != count or entry.shoulder.size() != count or entry.muzzle.size() != count:
					count = -1
		var kept := true
		for name in old:
			var fr := []
			for f in anims[name].frames:
				fr.append(int(f))
			kept = kept and fr == old[name]
		var added := true
		for name in ["knockback", "down", "getup", "crouch_slash", "down_wall"]:
			added = added and anims.has(name) and int(anims[name].frames[0]) >= 55
		_check(kept and added and count == table_frames and count >= 64,
				"%s %s: old frames in place, knockback / down / getup / crouch_slash / down_wall appended (%d frames)"
				% [id, "sheet" if id == "eclipse" else "rig", count])
	var hurt: Dictionary = SpriteVisual.sheet("eclipse").meta.anims.hurt
	_check(hurt.loop and int(hurt.fps) == 12, "the shared \"hurt\" clip still loops at 12 fps for the hidden boss")


# --- helpers -----------------------------------------------------------------------------

func _world(rects: Array) -> Node2D:
	var w := Node2D.new()
	root.add_child(w)
	var body := StaticBody2D.new()
	body.collision_layer = 1
	for r in rects:
		var cs := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = r.size
		cs.shape = shape
		cs.position = r.get_center()
		body.add_child(cs)
	w.add_child(body)
	return w


func _player(w: Node2D, pos: Vector2):
	var p = Player.new()
	p.scripted = true
	p.position = pos
	w.add_child(p)
	return p


func _grounded(w: Node2D, x := 0.0):
	var p = _player(w, Vector2(x, 99))
	await _frames(5)
	return p


## Full HP, no invincibility, standing: ready for the next hit.
func _reset(p) -> void:
	p.heal_full()
	p.invuln_timer = 0.0
	p.hit_blink = false
	p.hit_flash = 0.0
	p.state = Player.State.NORMAL
	p.hurt_phase = Player.Hurt.NONE
	p.velocity = Vector2.ZERO


func _crawler(w: Node2D, x: float):
	var foe = Walker.new()
	foe.max_hp = 99
	foe.speed = 0.0
	foe.position = Vector2(x, 100)
	w.add_child(foe)
	return foe


func _shot(w: Node2D, pos: Vector2, vel: Vector2, damage: int, heavy := false):
	var s = EnemyShot.new()
	s.position = pos
	s.velocity = vel
	s.damage = damage
	s.heavy = heavy
	s.life = 6.0
	w.add_child(s)
	return s


func _zone(w: Node2D, rect: Rect2, damage: int, heavy: bool):
	var z = DamageZone.new()
	z.damage = damage
	z.heavy = heavy
	z.collision_layer = 32
	z.collision_mask = 0
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	z.add_child(cs)
	w.add_child(z)
	return z


func _spikes(w: Node2D, rect: Rect2) -> void:
	var spikes := Area2D.new()
	spikes.add_to_group("hazard")
	spikes.collision_layer = 32
	spikes.monitoring = false
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	spikes.add_child(cs)
	w.add_child(spikes)


func _boss(w: Node2D, script, p):
	var b = script.new()
	b.arena = Rect2(-200, -60, 400, 160)
	b.player = p
	b.position = Vector2(120, 60)
	w.add_child(b)
	return b


func _wait_land(p, limit := 150) -> void:
	for i in limit:
		if p.is_on_floor():
			return
		await physics_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _free(w: Node) -> void:
	for s in get_nodes_in_group("player_shot"):
		s.queue_free()
	for s in get_nodes_in_group("enemy_shot"):
		s.queue_free()
	w.queue_free()
	await process_frame
	await physics_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)
