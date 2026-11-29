extends SceneTree
## Armor set check (phase 15: six full-set armors, ArmorData.ARMORS).
## 1) Rules: every armor's stats give exactly the abilities its description names.
## 2) Physics: all armors run side by side on one floor and must keep the jump height
##    and the dash-jump reach the stages are built around ("the basic armor alone can
##    clear every required section", and no armor may fall short of it).
## Run: godot --headless --fixed-fps 60 --path game -s res://tests/armor_combos.gd

const ArmorData = preload("res://scripts/armor/armor_data.gd")
const Player = preload("res://scripts/player/player.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")

const SPACING := 600.0
const SPIKE_GAP := 7 * 16 + 12  # widest required dash-jump gap (+ body width)

var _problems: Array = []


func _initialize() -> void:
	InputSetup.register()
	_run.call_deferred()


func _run() -> void:
	var armors: Array = ArmorData.ARMORS
	_expect(armors.size() == 6, "six armors")
	for armor in armors:
		_check_rules(armor)
	print("rules checked for %d armors" % armors.size())
	await _check_physics(armors)
	if _problems.is_empty():
		print("\nALL %d ARMORS OK" % armors.size())
		quit(0)
	else:
		print("\n%d PROBLEM(S):" % _problems.size())
		for p in _problems:
			print("  - ", p)
		quit(1)


const SPECIAL := {"neutral": "", "brave": "dive", "boost": "drive", "defense": "barrier", "ranger": "snipe",
		"ultimate": "nova"}
const WEAPON := {"brave": "saber", "boost": "rapid", "ranger": "rifle"}
const TAKEN := {"boost": 1.25, "defense": 0.5}


func _check_rules(armor: String) -> void:
	var s := ArmorData.compute(armor)
	var tag := "[%s]" % armor
	for key in ["walk_speed", "dash_speed", "dash_time", "core_regen_ground"]:
		var x: float = s[key]
		_expect(is_finite(x) and x > 0.0, "%s: %s must be positive" % [tag, key])
	var dash_px: float = s.dash_speed * s.dash_time
	_expect(dash_px >= 70.0 and dash_px <= 100.0, "%s: dash length %.0f out of range" % [tag, dash_px])
	_expect(s.special == SPECIAL[armor], "%s: special %s" % [tag, s.special])
	_expect(s.weapon == WEAPON.get(armor, "buster"), "%s: weapon %s" % [tag, s.weapon])
	_expect(is_equal_approx(s.damage_taken, TAKEN.get(armor, 1.0)), "%s: damage taken x%.2f" % [tag, s.damage_taken])
	_expect(s.flight == (armor == "boost") and s.glide == (armor == "boost"), "%s: flight / glide only in Boost" % tag)
	_expect(s.air_dashes == (1 if armor in ["brave", "boost", "ultimate"] else 0), "%s: air dash" % tag)
	_expect(s.reveal == (armor == "ranger"), "%s: reveal only in Ranger" % tag)
	_expect(s.breaker == (armor in ["brave", "defense"]), "%s: breaker only in Brave / Defense" % tag)
	_expect(s.shield == (armor == "defense") and s.knockback == (armor != "defense"), "%s: shield / knockback" % tag)
	_expect(s.dash_chain == (2 if armor == "boost" else 1), "%s: dash chain only in Boost" % tag)
	_expect(s.armor == armor, "%s: stats name their armor" % tag)


func _check_physics(loadouts: Array) -> void:
	var world := Node2D.new()
	root.add_child(world)
	var floor_body := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(SPACING * loadouts.size() + 1000.0, 32)
	cs.shape = shape
	cs.position = Vector2(shape.size.x / 2.0 - 200.0, 116)
	floor_body.add_child(cs)
	world.add_child(floor_body)

	var players := []
	for i in loadouts.size():
		var p = Player.new()
		p.scripted = true
		p.position = Vector2(i * SPACING, 99)
		world.add_child(p)
		p.apply_armor(loadouts[i])
		players.append(p)
	for i in 5:
		await physics_frame

	# Full jump height.
	var y0 := []
	var top := []
	for p in players:
		y0.append(p.position.y)
		top.append(p.position.y)
		p.in_jump = true
	for f in 70:
		await physics_frame
		for i in players.size():
			top[i] = minf(top[i], players[i].position.y)
	for i in players.size():
		var rise: float = y0[i] - top[i]
		_expect(rise > 55.0 and rise < 70.0, "%s: jump height %.0f" % [_tag(loadouts[i]), rise])
		players[i].in_jump = false
	for i in 40:
		await physics_frame

	# Dash jump reach (no air dash / flight used: pure ground dash jump).
	var x0 := []
	for p in players:
		x0.append(p.position.x)
		p.in_dir = 1
		p.in_dash = true
		p.in_jump = true
	await physics_frame
	await physics_frame
	var landed := []
	landed.resize(players.size())
	landed.fill(false)
	for f in 150:
		await physics_frame
		for i in players.size():
			if not landed[i] and players[i].is_on_floor():
				landed[i] = true
				var reach: float = players[i].position.x - x0[i]
				_expect(reach >= SPIKE_GAP, "%s: dash jump reach %.0f < %d" % [_tag(loadouts[i]), reach, SPIKE_GAP])
	for i in players.size():
		_expect(landed[i], "%s: never landed after dash jump" % _tag(loadouts[i]))
	print("physics checked for %d armors" % players.size())
	world.queue_free()
	await process_frame


func _tag(armor: String) -> String:
	return "[%s]" % armor


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_problems.append(message)
